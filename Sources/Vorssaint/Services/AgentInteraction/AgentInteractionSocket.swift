// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum AgentInteractionError: LocalizedError {
    case unavailable, unsafePath, alreadyRunning, invalidConfiguration, helperMissing
    var errorDescription: String? {
        switch self {
        case .unavailable: return "The local agent connection could not be started."
        case .unsafePath: return "The agent integration folder must be a private folder owned by this user, without symbolic links."
        case .alreadyRunning: return "Another copy of this Vorssaint variant already handles agent requests."
        case .invalidConfiguration: return "The agent's integration settings could not be safely updated. Check that its configuration is a regular, valid JSON file."
        case .helperMissing: return "The agent hook helper is missing from this application. Rebuild or update the app."
        }
    }
}

enum AgentInteractionPaths {
    static var variant: String {
        #if VORSSAINT_DEVELOPMENT
        return "developer"
        #else
        return "release"
        #endif
    }
    static func directory(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".vorssaint-agent-hooks", isDirectory: true)
    }
    static func socket(in directory: URL) -> URL { directory.appendingPathComponent("\(variant).sock") }

    static func prepareDirectory(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT, mkdir(url.path, 0o700) == 0, lstat(url.path, &info) == 0 else {
                throw AgentInteractionError.unsafePath
            }
        }
        guard info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFDIR,
              (info.st_mode & 0o077) == 0 else { throw AgentInteractionError.unsafePath }
    }
}

/// A private, same-user Unix socket. Frames are one JSON object plus a newline.
/// All connection state is confined to one serial queue. Prompt bodies never
/// become files, logs, preferences, URLs or notification-center payloads.
final class AgentInteractionSocket {
    typealias Receiver = (Data, Connection) -> Void
    private let queue = DispatchQueue(label: "com.vorssaint.agent-interaction")
    private let directory: URL
    private let socketURL: URL
    private var listener: DispatchSourceRead?
    private var descriptor: Int32 = -1
    private var lockDescriptor: Int32 = -1
    private var connections: [UUID: Connection] = [:]
    var receive: Receiver?
    var disconnected: ((UUID) -> Void)?

    init(directory: URL = AgentInteractionPaths.directory()) {
        self.directory = directory
        self.socketURL = AgentInteractionPaths.socket(in: directory)
    }

    func start() throws {
        try queue.sync {
            guard listener == nil else { return }
            try AgentInteractionPaths.prepareDirectory(directory)
            let lockURL = directory.appendingPathComponent("\(AgentInteractionPaths.variant).lock")
            let lockFD = Darwin.open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard lockFD >= 0 else { throw AgentInteractionError.unsafePath }
            guard flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
                Darwin.close(lockFD)
                throw AgentInteractionError.alreadyRunning
            }
            var succeeded = false
            defer { if !succeeded { Darwin.close(lockFD) } }
            var old = stat()
            if lstat(socketURL.path, &old) == 0 {
                guard old.st_uid == getuid(), old.st_mode & S_IFMT == S_IFSOCK else { throw AgentInteractionError.unsafePath }
                guard unlink(socketURL.path) == 0 else { throw AgentInteractionError.unavailable }
            } else if errno != ENOENT { throw AgentInteractionError.unavailable }
            let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw AgentInteractionError.unavailable }
            defer { if !succeeded { Darwin.close(fd); unlink(socketURL.path) } }
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            let bytes = Array(socketURL.path.utf8) + [0]
            guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw AgentInteractionError.unavailable }
            withUnsafeMutableBytes(of: &address.sun_path) { target in target.copyBytes(from: bytes) }
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard bound == 0, chmod(socketURL.path, 0o600) == 0, listen(fd, 16) == 0 else { throw AgentInteractionError.unavailable }
            lockDescriptor = lockFD
            descriptor = fd
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptConnections() }
            source.setCancelHandler { Darwin.close(fd) }
            listener = source
            succeeded = true
            source.resume()
        }
    }

    func stop() {
        queue.sync {
            guard listener != nil else { return }
            for connection in Array(connections.values) { connection.finishOnQueue(AgentInteractionProtocol.fallback) }
            listener?.cancel()
            listener = nil
            descriptor = -1
            unlink(socketURL.path)
            if lockDescriptor >= 0 { Darwin.close(lockDescriptor); lockDescriptor = -1 }
        }
    }

    private func acceptConnections() {
        // Bound one wake-up as well as the total connections, so malformed
        // clients cannot monopolize the queue and starve explicit responses.
        for _ in 0..<64 {
            let fd = accept(descriptor, nil, nil)
            guard fd >= 0 else { return }
            var uid = uid_t(), gid = gid_t()
            guard connections.count < 64, getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
                Darwin.close(fd)
                continue
            }
            _ = fcntl(fd, F_SETFL, O_NONBLOCK)
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            var noSignal: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
            _ = setsockopt(fd, SOL_SOCKET, SO_SNDLOWAT, &noSignal, socklen_t(MemoryLayout<Int32>.size))
            let connection = Connection(descriptor: fd, queue: queue)
            connections[connection.id] = connection
            connection.onFrame = { [weak self, weak connection] data in
                guard let self, let connection else { return }
                if let receive = self.receive { receive(data, connection) }
                else { connection.finishOnQueue(AgentInteractionProtocol.fallback) }
            }
            connection.onClose = { [weak self] id in
                self?.connections.removeValue(forKey: id)
                self?.disconnected?(id)
            }
            connection.start()
        }
    }

    final class Connection {
        let id = UUID()
        private let descriptor: Int32
        private let queue: DispatchQueue
        private var source: DispatchSourceRead?
        private var writer: DispatchSourceWrite?
        private var timer: DispatchSourceTimer?
        private var buffer = Data()
        private var delivered = false
        private var finished = false
        private var finishing = false
        private var outgoing = Data()
        private var sentBytes = 0
        fileprivate var onFrame: ((Data) -> Void)?
        fileprivate var onClose: ((UUID) -> Void)?

        fileprivate init(descriptor: Int32, queue: DispatchQueue) { self.descriptor = descriptor; self.queue = queue }

        fileprivate func start() {
            let fd = descriptor
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.read() }
            source.setCancelHandler { Darwin.close(fd) }
            self.source = source
            source.resume()
            deadline(after: 2)
        }

        private func deadline(after seconds: TimeInterval) {
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + seconds)
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                if self.finishing { self.close() }
                else { self.finishOnQueue(AgentInteractionProtocol.fallback) }
            }
            self.timer = timer
            timer.resume()
        }

        private func read() {
            guard !finished else { return }
            var bytes = [UInt8](repeating: 0, count: 8192)
            while true {
                let count = recv(descriptor, &bytes, bytes.count, 0)
                if count == 0 { close(); return }
                if count < 0 {
                    if errno != EAGAIN && errno != EINTR { close() }
                    return
                }
                if finishing { close(); return }
                // One request per connection; extra data cannot replace a
                // request after the user has seen it.
                guard !delivered else { finishOnQueue(AgentInteractionProtocol.fallback); return }
                buffer.append(contentsOf: bytes.prefix(count))
                guard buffer.count <= AgentInteractionProtocol.maximumBytes + 1 else {
                    finishOnQueue(AgentInteractionProtocol.fallback); return
                }
                if let newline = buffer.firstIndex(of: 10) {
                    guard newline == buffer.index(before: buffer.endIndex) else {
                        finishOnQueue(AgentInteractionProtocol.fallback); return
                    }
                    let frame = Data(buffer[..<newline])
                    buffer.removeAll(keepingCapacity: false)
                    delivered = true
                    deadline(after: AgentInteractionProtocol.responseTimeout)
                    onFrame?(frame)
                    return
                }
            }
        }

        func finish(_ response: Data = AgentInteractionProtocol.fallback) {
            queue.async { [self] in finishOnQueue(response) }
        }

        fileprivate func finishOnQueue(_ response: Data?) {
            guard !finished, !finishing else { return }
            guard let response else { close(); return }
            finishing = true
            buffer.removeAll(keepingCapacity: false)
            onFrame = nil
            outgoing = response + Data([10])
            sentBytes = 0
            deadline(after: 2)
            let writer = DispatchSource.makeWriteSource(fileDescriptor: descriptor, queue: queue)
            // Keep an in-flight response alive even while its server stops.
            // close() cancels/releases the writer and breaks this ownership.
            writer.setEventHandler { [self] in write() }
            self.writer = writer
            writer.resume()
            write()
        }

        private func write() {
            guard !finished, finishing else { return }
            while sentBytes < outgoing.count {
                let count = outgoing.withUnsafeBytes { bytes in
                    send(descriptor, bytes.baseAddress!.advanced(by: sentBytes), min(1024, bytes.count - sentBytes), 0)
                }
                if count < 0 && errno == EINTR { continue }
                if count < 0 && errno == EAGAIN { return }
                guard count > 0 else { close(); return }
                sentBytes += count
            }
            close()
        }

        private func close() {
            guard !finished else { return }
            finished = true
            timer?.cancel(); timer = nil
            writer?.cancel(); writer = nil
            shutdown(descriptor, SHUT_RDWR)
            source?.cancel(); source = nil
            buffer.removeAll(keepingCapacity: false)
            outgoing.removeAll(keepingCapacity: false)
            onFrame = nil
            onClose?(id)
            onClose = nil
        }
    }
}
