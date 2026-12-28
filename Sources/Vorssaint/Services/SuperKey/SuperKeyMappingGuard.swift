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
        // A successful setter alone cannot authorize removing a mapping.
        // Stop at the first inconclusive write and keep the original table.
        var unconfirmed: PendingWrite?

        struct PendingWrite: Codable {
            let id: UInt64
            let original: [SuperKeyMapping]
        }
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

        struct Save {
            let commit: (Ownership, () -> Bool) -> Bool

            func callAsFunction(_ value: Ownership, after confirm: () -> Bool = { true }) -> Bool {
                commit(value, confirm)
            }
        }

        /// Keep the directory lease throughout an activation. A second app
        /// instance must not mistake a live mapping for an orphan. The kernel
        /// releases the lease on exit, including when the guard takes over.
        func withLock<T>(forActivation: Bool = false,
                         _ body: (UUID, Ownership?, Save) -> T) -> T? {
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

            var fd = openat(folder, name, O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            defer { if fd >= 0 { close(fd) } }
            var recorded = Set<UInt64>()
            let save = Save { value, confirm in
                guard value.boot == boot, let data = try? JSONEncoder().encode(value),
                      data.count <= Self.limit else { return false }
                if value.ids.isEmpty && value.unconfirmed == nil {
                    if unlinkat(folder, name, 0) == 0 || errno == ENOENT {
                        if fd >= 0 { close(fd) }
                        fd = -1
                        recorded = []
                        return true
                    }
                } else {
                    let temporary = UUID().uuidString
                    let file = openat(folder, temporary, O_CREAT | O_RDWR | O_EXCL | O_CLOEXEC, 0o600)
                    if file >= 0 {
                        if data.withUnsafeBytes({ write(file, $0.baseAddress, $0.count) }) == data.count,
                           confirm(), renameat(folder, temporary, folder, name) == 0 {
                            if fd >= 0 { close(fd) }
                            fd = file
                            recorded = value.ids
                            return true
                        }
                        if unlinkat(folder, temporary, 0) != 0 { _ = ftruncate(file, 0) }
                        close(file)
                    }
                }
                // Losing directory write permission must not leave stale
                // authority for the child. Invalidate the already verified
                // file first. A failed rewrite can never regrant a retired ID.
                guard fd >= 0, value.ids.isStrictSubset(of: recorded),
                      fstat(fd, &info) == 0, info.st_nlink == 1, ftruncate(fd, 0) == 0,
                      data.withUnsafeBytes({ pwrite(fd, $0.baseAddress, $0.count, 0) }) == data.count
                else { return false }
                recorded = value.ids
                return true
            }

            guard fd >= 0 else { return errno == ENOENT ? body(boot, nil, save) : nil }
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, info.st_uid == getuid(), info.st_mode & 0o077 == 0,
                  info.st_size > 0, info.st_size <= Self.limit else { return nil }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            guard let data = try? file.read(upToCount: Self.limit + 1), data.count == info.st_size,
                  let saved = try? JSONDecoder().decode(Ownership.self, from: data),
                  saved.boot == boot,
                  !saved.ids.contains(0), !saved.ids.contains(UInt64.max) else { return nil }
            recorded = saved.ids
            if let pending = saved.unconfirmed {
                guard pending.id != 0, pending.id != UInt64.max, !recorded.contains(pending.id),
                      !pending.original.contains(where: { $0.source == saved.source.usage }) else { return nil }
            }
            if recorded.isEmpty && saved.unconfirmed == nil {
                _ = unlinkat(folder, name, 0)
                return body(boot, nil, save)
            }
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
                if let pending = saved.unconfirmed {
                    let client = access([pending.id])
                    let expected = SuperKeySupport.mappings(enablingSuperKey: true,
                                                            existing: pending.original, source: saved.source)
                    // Never transfer an unconfirmed write to a different
                    // service or to a table that another writer has changed.
                    var next = saved
                    if client.departed(pending.id) {
                        next.unconfirmed = nil
                    } else if let table = client.readback(for: pending.id) {
                        if SuperKeySupport.mappingsMatch(table, expected) { next.ids.insert(pending.id) }
                        next.unconfirmed = nil
                    }
                    if next.unconfirmed == nil {
                        guard save(next) else { return nil }
                        saved = next
                    }
                }
                return clearPerKeyboard(source: saved.source, ownedIDs: saved.ids, using: access(saved.ids),
                                        refresh: { access([$0]) }) { ids in
                    saved.ids = ids
                    return save(saved)
                }
            }
            let remaining = attempt() ?? attempt()
            return remaining?.isEmpty == true && saved.unconfirmed == nil
        } ?? false
    }

    /// A missing property is normal on an unmapped keyboard. It is not
    /// positive evidence that an earlier confirmed mapping disappeared.
    enum Table {
        case absent
        case value([SuperKeyMapping])

        var mappings: [SuperKeyMapping] {
            if case .value(let table) = self { return table }
            return []
        }

        static func read(_ property: Any?) -> Table? {
            guard let property else { return .absent }
            return SuperKeySupport.parseMappings(property: property).map(Table.value)
        }
    }

    struct KeyboardAccess<Keyboard> {
        let keyboards: () -> [(keyboard: Keyboard, id: UInt64)]?
        let table: (Keyboard) -> Table?
        let write: (Keyboard, [SuperKeyMapping]) -> Bool
        let departed: (UInt64) -> Bool
        var isKeyboard: (Keyboard) -> Bool = { _ in false }

        func confirmedTable(_ keyboard: Keyboard, afterWrite: Bool = false) -> Table? {
            let current = table(keyboard)
            switch current {
            case .absent: return table(keyboard)
            case nil where afterWrite: return table(keyboard)
            default: return current
            }
        }

        func readback(for id: UInt64) -> [SuperKeyMapping]? {
            guard let entry = listed(confirming: [id])?.first(where: { $0.id == id }),
                  isKeyboard(entry.keyboard),
                  case .value(let actual) = confirmedTable(entry.keyboard, afterWrite: true) else { return nil }
            return actual
        }

        // A second enumeration replaces the entire snapshot. It may
        // contain a conflict or omit a service from the first list.
        func listed(confirming ownedIDs: Set<UInt64>) -> [(keyboard: Keyboard, id: UInt64)]? {
            guard let first = snapshot() else { return nil }
            return ownedIDs.isSubset(of: first.map(\.id)) ? first : snapshot()
        }

        fileprivate func snapshot() -> [(keyboard: Keyboard, id: UInt64)]? {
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
                Table.read(IOHIDServiceClientCopyProperty(keyboard, SuperKeySupport.userMappingProperty as CFString))
            },
            write: { keyboard, mappings in
                IOHIDServiceClientSetProperty(
                    keyboard,
                    SuperKeySupport.userMappingProperty as CFString,
                    SuperKeySupport.mappingProperty(mappings) as CFArray
                )
            },
            departed: serviceDeparted,
            isKeyboard: { primaryKeyboard($0) == true }
        )
    }

    /// An incomplete HID snapshot is not a disconnect. Only retire a
    /// missing service when its registry entry has also disappeared.
    private static func serviceDeparted(_ id: UInt64) -> Bool {
        var iterator: io_iterator_t = 0
        guard let match = IORegistryEntryIDMatching(id),
              IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        if service == 0 { return IOIteratorIsValid(iterator) != 0 }
        IOObjectRelease(service)
        return false
    }

    private static func primaryKeyboard(_ service: IOHIDServiceClient) -> Bool? {
        guard IOHIDServiceClientConformsTo(
            service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)
        ) != 0 else { return false }
        guard let page = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber,
              let usage = IOHIDServiceClientCopyProperty(service, kIOHIDPrimaryUsageKey as CFString) as? NSNumber
        else { return nil }
        return page.uint32Value == UInt32(kHIDPage_GenericDesktop) && usage.uint32Value == UInt32(kHIDUsage_GD_Keyboard)
    }

    static func validatedRegistryID(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              let id = UInt64(exactly: number), id != 0, id != UInt64.max else { return nil }
        return id
    }

    private static func keyboardServices(
        using client: IOHIDEventSystemClient, ownedIDs: Set<UInt64>?
    ) -> [(keyboard: IOHIDServiceClient, id: UInt64)]? {
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else {
            return nil
        }
        func registryID(_ service: IOHIDServiceClient) -> UInt64? {
            validatedRegistryID(IOHIDServiceClientGetRegistryID(service))
        }
        var keyboards: [(keyboard: IOHIDServiceClient, id: UInt64)] = []
        for service in services {
            // An already identified service may lose its classification.
            // Unrelated missing metadata cannot block a targeted clear.
            if let ownedIDs {
                if let id = registryID(service), ownedIDs.contains(id) { keyboards.append((service, id)) }
                continue
            }
            guard let keyboard = primaryKeyboard(service) else { return nil }
            if keyboard {
                guard let id = registryID(service) else { return nil }
                keyboards.append((service, id))
            }
        }
        return keyboards
    }

    /// Retire each claim as soon as a valid table shows it is gone,
    /// even when a different keyboard refuses the clear.
    static func clearPerKeyboard<Keyboard>(source: SuperKeySource, ownedIDs: Set<UInt64>,
                                           using access: KeyboardAccess<Keyboard>,
                                           refresh: (UInt64) -> KeyboardAccess<Keyboard>? = { _ in nil },
                                           save: (Set<UInt64>) -> Bool = { _ in true }) -> Set<UInt64>? {
        guard let keyboards = access.listed(confirming: ownedIDs) else { return nil }
        var pending = ownedIDs
        let pair = SuperKeyMapping(source: source.usage, destination: SuperKeySupport.triggerUsage)
        for entry in keyboards where pending.contains(entry.id) {
            var client = access
            var keyboard = entry.keyboard
            guard var table = client.confirmedTable(keyboard) else { continue }
            if case .absent = table {
                // Verify the same keyboard through an independent client
                // before a missing property can retire its claim. Never
                // carry a confirmed absence into another session.
                guard let fresh = refresh(entry.id),
                      let match = fresh.snapshot()?.first(where: { $0.id == entry.id }),
                      fresh.isKeyboard(match.keyboard),
                      let observed = fresh.confirmedTable(match.keyboard) else { continue }
                client = fresh
                keyboard = match.keyboard
                table = observed
            }
            defer { withExtendedLifetime(client) {} }
            if table.mappings.contains(pair) {
                guard case .value(let current) = client.table(keyboard) else { continue }
                if current.contains(pair) {
                    let wanted = current.filter { $0 != pair }
                    let accepted = client.write(keyboard, wanted)
                    switch client.confirmedTable(keyboard) {
                    case .value(let actual) where !actual.contains(pair): break
                    case .absent where accepted && wanted.isEmpty: break
                    default: continue
                    }
                }
            }
            pending.remove(entry.id)
            guard save(pending) else { return ownedIDs }
        }
        let gone = pending.subtracting(keyboards.map(\.id)).filter(access.departed)
        if !gone.isEmpty {
            pending.subtract(gone)
            guard save(pending) else { return ownedIDs }
        }
        return pending
    }
}
