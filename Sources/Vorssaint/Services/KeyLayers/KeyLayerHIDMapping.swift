// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Writes, confirms and removes the layer keys in the keyboard mapping table.
/// Blocking: call it off the main thread. Every call holds
/// `HIDMappingTableLock`, which the Super Key takes too.
enum KeyLayerHIDMapping {
    typealias Result = KeyLayerMappingResult

    private static let hidutil = "/usr/bin/hidutil"
    /// Every service that carries a keyboard usage, not only those whose
    /// primary usage is keyboard (`--matching keyboard`). QMK keyboards such as
    /// the Keychron Q11 send their full-rollover reports, modifiers included,
    /// through a second interface whose primary usage is mouse; the plain match
    /// never mapped a layer key pressed there (hardware test, 2026-11-28).
    private static let allKeyboards = #"{"DeviceUsagePage":1,"DeviceUsage":6}"#
    /// The internal keyboard only.
    private static let builtInKeyboard = #"{"PrimaryUsagePage":1,"PrimaryUsage":6,"Built-In":true}"#
    private static let commandTimeout: TimeInterval = 5

    /// The exact entries this feature wrote and may take out again. Written
    /// before any table write, so a crash mid-write still leaves them known.
    private static var owned: [KeyLayerOwnedEntry] {
        get { KeyLayerHIDMappingSupport.decodeOwned(UserDefaults.standard.string(forKey: DefaultsKey.keyLayersMappedEntries)) }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: DefaultsKey.keyLayersMappedEntries)
            } else {
                UserDefaults.standard.set(KeyLayerHIDMappingSupport.encodeOwned(newValue),
                                          forKey: DefaultsKey.keyLayersMappedEntries)
            }
        }
    }

    /// Entries still in the table after a failed clear, so the tap can keep
    /// treating them as layer keys instead of leaving dead keys.
    static var ownedEntries: [KeyLayerOwnedEntry] { owned }

    /// Applies the requests, or leaves none of our entries behind: a layer key
    /// mapped to a function key nobody listens for is a dead key.
    static func apply(_ requests: [KeyLayerHIDRequest]) -> Result {
        HIDMappingTableLock.withLock {
            let result = applyLocked(requests)
            if case .applied = result { return result }
            _ = clearLocked()
            return result
        }
    }

    private static func applyLocked(_ requests: [KeyLayerHIDRequest]) -> Result {
        guard let report = get() else { return .systemRefused }
        let foreign: [SuperKeyMapping]
        switch KeyLayerHIDMappingSupport.foreignMappings(in: report, owned: owned.map(\.mapping)) {
        case .noKeyboard: return .noKeyboard
        case .inconsistent: return .inconsistent
        case .unreadable: return .systemRefused
        case .consistent(let mappings): foreign = mappings
        }
        let conflicts = KeyLayerHIDMappingSupport.conflictingSources(requests, foreign: foreign)
        guard conflicts.isEmpty else { return .conflict(conflicts) }
        let assigned = KeyLayerHIDMappingSupport.assign(requests, foreign: foreign)
        var entries = assigned.map(\.entry)
        let keyCodes = Dictionary(uniqueKeysWithValues: assigned.compactMap { pair -> (UUID, UInt16)? in
            KeyLayerHIDMappingSupport.keyCode(forDestination: pair.entry.destination).map { (pair.request.layerID, $0) }
        })
        // Write-ahead: until readback confirms, both the old and the new
        // entries count as ours, so a crash in between can clear either.
        owned = (owned + entries.map(\.owned)).uniqued()
        var tables = KeyLayerHIDMappingSupport.tables(foreign: foreign, entries: entries)
        // Skip the write only when one table serves every keyboard. With a
        // built-in-only entry the report can't say which keyboard is built in,
        // so "every keyboard holds the built-in table" (left by an earlier
        // widened write) would read as already applied and never narrow.
        let alreadyApplied = SuperKeySupport.mappingsMatch(tables.all, tables.builtIn)
            && KeyLayerHIDMappingSupport.reportConfirms(report, tables: tables)
        if !alreadyApplied {
            guard write(tables) else { return .systemRefused }
            guard var readback = get() else { return .systemRefused }
            if !KeyLayerHIDMappingSupport.reportConfirms(readback, tables: tables),
               entries.contains(where: { $0.scope == .builtIn }) {
                // No keyboard took the built-in table: this Mac has none.
                entries = KeyLayerHIDMappingSupport.widenedBuiltIn(entries)
                tables = KeyLayerHIDMappingSupport.tables(foreign: foreign, entries: entries)
                guard write(tables), let again = get() else { return .systemRefused }
                readback = again
            }
            guard KeyLayerHIDMappingSupport.reportConfirms(readback, tables: tables) else { return .systemRefused }
        }
        owned = entries.map(\.owned)
        return .applied(keyCodes)
    }

    private static func write(_ tables: (all: [SuperKeyMapping], builtIn: [SuperKeyMapping])) -> Bool {
        guard set(tables.all, matching: allKeyboards) else { return false }
        if SuperKeySupport.mappingsMatch(tables.all, tables.builtIn) { return true }
        return set(tables.builtIn, matching: builtInKeyboard)
    }

    /// Takes out every entry this feature wrote and nothing else.
    @discardableResult
    static func clear() -> Bool {
        HIDMappingTableLock.withLock { clearLocked() }
    }

    private static func clearLocked() -> Bool {
        let mine = owned.map(\.mapping)
        guard !mine.isEmpty else { return true }
        guard let report = get() else { return false }
        let tables = SuperKeySupport.mappingTables(report, property: SuperKeySupport.userMappingProperty)
        guard tables.contains(where: { $0.contains(where: mine.contains) }) else {
            owned = []
            return true
        }
        switch KeyLayerHIDMappingSupport.foreignMappings(in: report, owned: mine) {
        case .noKeyboard:
            return false
        case .inconsistent, .unreadable:
            // Keyboards differ in someone else's entries: one write would copy
            // one keyboard's table onto the others. Ownership stays recorded so
            // the next clear (a later launch, a resync) tries again.
            return false
        case .consistent(let foreign):
            guard set(foreign, matching: allKeyboards), let readback = get(),
                  KeyLayerHIDMappingSupport.reportConfirms(readback, tables: (foreign, foreign))
            else { return false }
            owned = []
            return true
        }
    }

    private static func get() -> String? {
        let result = run(["property", "--matching", allKeyboards,
                          "--get", SuperKeySupport.userMappingProperty])
        return result.status == 0 ? result.output : nil
    }

    private static func set(_ mappings: [SuperKeyMapping], matching: String) -> Bool {
        run(["property", "--matching", matching,
             "--set", SuperKeySupport.mappingArgument(mappings)]).status == 0
    }

    private static func run(_ arguments: [String]) -> (status: Int32, output: String) {
        let result = BoundedProcessRunner.run(hidutil, arguments, timeout: commandTimeout,
                                              maxOutputBytes: 4 * 1024 * 1024)
        return (result.timedOut ? -1 : result.status, String(decoding: result.output, as: UTF8.self))
    }
}

private extension Array where Element == KeyLayerOwnedEntry {
    func uniqued() -> [KeyLayerOwnedEntry] {
        reduce(into: []) { result, mapping in if !result.contains(mapping) { result.append(mapping) } }
    }
}

/// Clears the layer keys if the app is killed before it can. Same design as
/// `SuperKeyMappingGuard`: a tiny shell waits on a pipe the app owns and runs
/// this executable's cleanup mode when the pipe closes, which the kernel does
/// on every exit, SIGKILL included.
enum KeyLayerMappingGuard {
    static let cleanupArgument = "--key-layers-mapping-cleanup"

    final class Handle {
        private let process: Process
        private let input: FileHandle
        private let finished = DispatchSemaphore(value: 0)

        fileprivate init?() {
            guard let executable = Bundle.main.executableURL?.path else { return nil }
            let process = Process()
            let inputPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "IFS= read -r _; exec \"$1\" \"$2\"",
                                 "sh", executable, KeyLayerMappingGuard.cleanupArgument]
            process.standardInput = inputPipe
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let finished = self.finished
            process.terminationHandler = { _ in finished.signal() }
            do {
                try process.run()
            } catch {
                try? inputPipe.fileHandleForWriting.close()
                return nil
            }
            self.process = process
            self.input = inputPipe.fileHandleForWriting
        }

        /// Asks the guard to clear now and waits a bounded time for it.
        @discardableResult
        func stop() -> Bool {
            try? input.close()
            var done = finished.wait(timeout: .now() + 6) == .success
            if !done {
                process.terminate()
                done = finished.wait(timeout: .now() + 0.5) == .success
            }
            if !done {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 0.5)
            }
            return done && process.terminationStatus == EXIT_SUCCESS
        }
    }

    static func start() -> Handle? { Handle() }

    /// Runs before NSApplication exists, when the guard sees its parent gone.
    static func runIfRequestedAndExit() {
        guard CommandLine.arguments.contains(cleanupArgument) else { return }
        exit(KeyLayerHIDMapping.clear() ? EXIT_SUCCESS : EXIT_FAILURE)
    }
}
