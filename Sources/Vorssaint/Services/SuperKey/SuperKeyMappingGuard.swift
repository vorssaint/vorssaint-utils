// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import HIDEventSystem
import IOKit
import IOKit.hidsystem

/// Keeps the selected key recoverable if the app is killed before normal
/// termination can remove its HID mapping. A tiny shell waits on a pipe owned
/// by the app, then replaces itself with this executable's cleanup mode when
/// the pipe closes. The kernel closes it on both ordinary exit and SIGKILL.
enum SuperKeyMappingGuard {
    static let cleanupArgument = "--super-key-mapping-cleanup"
    private static let commandTimeout: TimeInterval = 5

    final class Handle {
        let source: SuperKeySource
        let token = UUID()

        private let process: Process
        private let input: FileHandle
        private let finished: DispatchSemaphore

        fileprivate init?(source: SuperKeySource) {
            guard let executable = Bundle.main.executableURL?.path else { return nil }

            let process = Process()
            let inputPipe = Pipe()
            let finished = DispatchSemaphore(value: 0)
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [
                "-c",
                "IFS= read -r _; exec \"$1\" \"$2\" \"$3\" \"$4\"",
                "sh", executable, cleanupArgument, source.rawValue, token.uuidString,
            ]
            process.standardInput = inputPipe
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in finished.signal() }

            do {
                try process.run()
            } catch {
                try? inputPipe.fileHandleForWriting.close()
                return nil
            }

            self.source = source
            self.process = process
            self.input = inputPipe.fileHandleForWriting
            self.finished = finished
        }

        /// Closing the pipe asks the guard to clean now. The app has already
        /// attempted the same clear; this bounded second pass covers a failed
        /// command without ever holding termination indefinitely.
        func stop() -> Bool {
            try? input.close()
            var didFinish = finished.wait(
                timeout: .now() + SuperKeyMappingGuard.commandTimeout + 1
            ) == .success
            if !didFinish {
                process.terminate()
                didFinish = finished.wait(timeout: .now() + 0.5) == .success
            }
            if !didFinish {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 0.5)
            }
            return didFinish && process.terminationStatus == EXIT_SUCCESS
        }
    }

    static func start(source: SuperKeySource) -> Handle? {
        Handle(source: source)
    }

    /// Registry entry IDs identify service instances across processes only
    /// within one boot. Never match by model, serial number or table contents.
    struct Ownership: Codable {
        let boot: UUID
        let token: UUID
        let source: SuperKeySource
        var ids: Set<UInt64>
    }

    /// Confined to the mapping queue, or to the standalone cleanup process.
    final class Store {
        let directory: URL?
        let boot: UUID?
        private var lease: Int32?

        deinit { endActivation() }

        func endActivation() {
            if let lease { close(lease) }
            lease = nil
        }

        init(directory: URL? = PrivateFileStore.containerURL?.appendingPathComponent("SuperKey", isDirectory: true),
             boot: UUID? = bootSession()) {
            self.directory = directory
            self.boot = boot
        }

        private static func bootSession() -> UUID? {
            var bytes = [CChar](repeating: 0, count: 37)
            var size = bytes.count
            guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0,
                  size == bytes.count, bytes.last == 0 else { return nil }
            return UUID(uuidString: String(cString: bytes))
        }

        // A malformed or inaccessible journal must never disable a later boot.
        private var name: String? { boot.map { "SuperKeyMapping-\($0.uuidString).json" } }
        private static let limit = 16 * 1024

        var url: URL? {
            guard let directory, let name else { return nil }
            return directory.appendingPathComponent(name, isDirectory: false)
        }

        var hasPending: Bool {
            guard let url else { return false }
            var info = stat()
            return lstat(url.path, &info) == 0 || errno != ENOENT
        }

        /// Keep the directory lease throughout an activation. A second app
        /// instance must not mistake a live mapping for an orphan. The kernel
        /// releases the lease on exit, including when the guard takes over.
        func withLock<T>(forActivation: Bool = false,
                         _ body: (UUID, Ownership?, (Ownership) -> Bool) -> T) -> T? {
            guard let directory, let boot, let name else { return nil }
            if !FileManager.default.fileExists(atPath: directory.path),
               !PrivateFileStore.createDirectory(at: directory, container: directory) { return nil }
            let folder = lease ?? open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard folder >= 0 else { return nil }
            defer { if lease == nil { close(folder) } }
            var info = stat()
            guard fstat(folder, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o022 == 0,
                  lease != nil || flock(folder, LOCK_EX | LOCK_NB) == 0 else { return nil }
            if forActivation { lease = folder }

            func save(_ value: Ownership) -> Bool {
                guard value.boot == boot else { return false }
                if value.ids.isEmpty { return unlinkat(folder, name, 0) == 0 || errno == ENOENT }
                guard let data = try? JSONEncoder().encode(value), data.count <= Self.limit else { return false }
                let temporary = UUID().uuidString
                let file = openat(folder, temporary, O_CREAT | O_WRONLY | O_EXCL | O_CLOEXEC, 0o600)
                guard file >= 0 else { return false }
                defer { close(file) }
                guard data.withUnsafeBytes({ write(file, $0.baseAddress, $0.count) }) == data.count,
                      renameat(folder, temporary, folder, name) == 0 else {
                    unlinkat(folder, temporary, 0)
                    return false
                }
                return true
            }

            let fd = openat(folder, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { return errno == ENOENT ? body(boot, nil, save) : nil }
            defer { close(fd) }
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, info.st_uid == getuid(), info.st_mode & 0o077 == 0,
                  info.st_size > 0, info.st_size <= Self.limit else { return nil }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            guard let data = try? file.read(upToCount: Self.limit + 1), data.count == info.st_size,
                  let saved = try? JSONDecoder().decode(Ownership.self, from: data),
                  saved.boot == boot, !saved.ids.isEmpty,
                  !saved.ids.contains(0), !saved.ids.contains(UInt64.max) else { return nil }
            return body(boot, saved, save)
        }
    }

    /// Runs before NSApplication is created when the waiting guard observes
    /// that its parent disappeared. Older guards only supplied a source, which
    /// cannot authorize a write to any particular keyboard.
    static func runIfRequestedAndExit() {
        let arguments = CommandLine.arguments
        guard arguments.contains(cleanupArgument) else { return }
        guard let request = cleanupRequest(in: arguments) else { exit(EXIT_FAILURE) }
        exit(clear(store: Store(), token: request.token, source: request.source,
                   access: systemKeyboards) ? EXIT_SUCCESS : EXIT_FAILURE)
    }

    static func cleanupRequest(in arguments: [String]) -> (source: SuperKeySource, token: UUID)? {
        guard let index = arguments.firstIndex(of: cleanupArgument),
              arguments.indices.contains(index + 2),
              let source = SuperKeySource(rawValue: arguments[index + 1]),
              let token = UUID(uuidString: arguments[index + 2]) else { return nil }
        return (source, token)
    }

    static func clear<Keyboard>(store: Store, token: UUID?, source: SuperKeySource?,
                                access: (Set<UInt64>?) -> KeyboardAccess<Keyboard>) -> Bool {
        guard store.hasPending else { return true }
        return store.withLock { _, saved, save in
            guard var saved, token == nil || saved.token == token,
                  source == nil || saved.source == source else { return true }
            func attempt() -> Set<UInt64>? {
                clearPerKeyboard(source: saved.source, ownedIDs: saved.ids, using: access(saved.ids))
            }
            guard let remaining = attempt() ?? attempt() else { return false }
            saved.ids = remaining
            return save(saved) && remaining.isEmpty
        } ?? false
    }

    /// Shared by activation and both cleanup paths, including in simulations.
    struct KeyboardAccess<Keyboard> {
        /// Every keyboard with its registry ID, or nil when they cannot be listed.
        let keyboards: () -> [(keyboard: Keyboard, id: UInt64)]?
        /// The mapping table a keyboard holds, or nil when it cannot be read.
        let table: (Keyboard) -> [SuperKeyMapping]?
        let write: (Keyboard, [SuperKeyMapping]) -> Bool

        // An absent property normally means an empty table. Confirm it
        // before a plan or a readback can retire an existing claim.
        func confirmedTable(_ keyboard: Keyboard) -> [SuperKeyMapping]? {
            let current = table(keyboard)
            return current?.isEmpty == true ? table(keyboard) : current
        }

        /// Only retry missing owned services. A new arrival on the second
        /// list was never part of this operation and cannot inherit a claim.
        func listed(confirming ownedIDs: Set<UInt64>) -> [(keyboard: Keyboard, id: UInt64)]? {
            guard let first = snapshot() else { return nil }
            let missing = ownedIDs.subtracting(first.map(\.id))
            guard !missing.isEmpty else { return first }
            guard let second = snapshot() else { return nil }
            return first + second.filter { missing.contains($0.id) }
        }

        private func snapshot() -> [(keyboard: Keyboard, id: UInt64)]? {
            guard let entries = keyboards() else { return nil }
            var seen = Set<UInt64>()
            for entry in entries {
                guard entry.id != 0, entry.id != UInt64.max, seen.insert(entry.id).inserted else { return nil }
            }
            return entries
        }
    }

    static func systemKeyboards(_ ownedIDs: Set<UInt64>?) -> KeyboardAccess<IOHIDServiceClient> {
        // The services read and write properties through their client's
        // connection, so the closures keep it alive.
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return KeyboardAccess(
            keyboards: { keyboardServices(using: client, ownedIDs: ownedIDs) },
            table: { keyboard in
                SuperKeySupport.parseMappings(property: IOHIDServiceClientCopyProperty(
                    keyboard, SuperKeySupport.userMappingProperty as CFString
                ))
            },
            write: { keyboard, mappings in
                IOHIDServiceClientSetProperty(
                    keyboard,
                    SuperKeySupport.userMappingProperty as CFString,
                    SuperKeySupport.mappingProperty(mappings) as CFArray
                )
            }
        )
    }

    private static func keyboardServices(
        using client: IOHIDEventSystemClient, ownedIDs: Set<UInt64>?
    ) -> [(keyboard: IOHIDServiceClient, id: UInt64)]? {
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else {
            return nil
        }
        var keyboards: [(keyboard: IOHIDServiceClient, id: UInt64)] = []
        for service in services where IOHIDServiceClientConformsTo(
            service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)
        ) != 0 {
            // A known service was already classified on activation. Missing
            // primary usage metadata on a different device must not prevent
            // restoring this one.
            if let ownedIDs {
                guard let id = IOHIDServiceClientGetRegistryID(service) as? NSNumber else { return nil }
                if ownedIDs.contains(id.uint64Value) { keyboards.append((service, id.uint64Value)) }
                continue
            }
            guard let page = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber,
                  let usage = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsageKey as CFString) as? NSNumber
            else { return nil }
            if page.uint32Value == UInt32(kHIDPage_GenericDesktop),
               usage.uint32Value == UInt32(kHIDUsage_GD_Keyboard) {
                guard let id = IOHIDServiceClientGetRegistryID(service) as? NSNumber else { return nil }
                keyboards.append((service, id.uint64Value))
            }
        }
        return keyboards
    }

    /// Return only the IDs that still need recovery. A different keyboard's
    /// unreadable table must never prevent a legitimate clear on this one.
    static func clearPerKeyboard<Keyboard>(source: SuperKeySource, ownedIDs: Set<UInt64>,
                                           using access: KeyboardAccess<Keyboard>) -> Set<UInt64>? {
        guard let keyboards = access.listed(confirming: ownedIDs) else { return nil }
        var pending = Set<UInt64>()
        for entry in keyboards where ownedIDs.contains(entry.id) {
            guard let table = access.confirmedTable(entry.keyboard) else {
                pending.insert(entry.id)
                continue
            }
            let wanted = SuperKeySupport.mappings(enablingSuperKey: false, existing: table,
                                                  ownedSource: source)
            guard wanted != table else { continue }
            pending.insert(entry.id)
            _ = access.write(entry.keyboard, wanted)
        }
        guard !pending.isEmpty, let present = access.listed(confirming: pending) else { return pending }
        // A disconnected service took its mapping with it. Recheck the exact
        // entry, so unrelated changes don't keep a stale claim alive.
        return Set(present.compactMap { entry in
            guard pending.contains(entry.id) else { return nil }
            guard let table = access.confirmedTable(entry.keyboard) else { return entry.id }
            return table.contains(SuperKeyMapping(source: source.usage, destination: SuperKeySupport.triggerUsage))
                ? entry.id : nil
        })
    }
}
