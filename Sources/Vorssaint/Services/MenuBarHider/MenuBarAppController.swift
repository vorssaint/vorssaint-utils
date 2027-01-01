// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Hides whole apps with the system's own "Allow in the Menu Bar" switches,
/// which works the same on every display and leaves no gap. macOS 27 drops the
/// wide separators the classic layout depends on.
///
/// The switches outlive this process, so every app switched off is journaled
/// first and switched back on when the bar opens or the app quits. A guard
/// process does it after a crash, and the next launch covers a power loss.
final class MenuBarAppController: ObservableObject {
    static let shared = MenuBarAppController()
    static var supported: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 }
    /// Granting the folder is what turns this on. Until then, and after the
    /// access is removed, the separators stay.
    static var active: Bool {
        supported && MenuBarAppAccess.isGranted && UserDefaults.standard.bool(forKey: DefaultsKey.menuBarHiderByApp)
    }

    enum Problem {
        case access, format, write

        init(_ error: Error) {
            switch error {
            case MenuBarAppList.Failure.unsupported: self = .format
            case is MenuBarAppList.Failure: self = .write
            default:
                let error = error as NSError
                self = error.domain == NSCocoaErrorDomain && (3840...3852).contains(error.code) ? .format : .access
            }
        }
    }

    struct Entry: Identifiable, Equatable {
        let id: String
        let members: [String]
        /// Off without us: the user's own choice, never undone on its own.
        let isOffInSystem: Bool
    }

    /// An entry as Settings and the toggle's menu present it.
    struct Row: Identifiable {
        let entry: Entry
        let name: String
        let icon: NSImage
        let isRunning: Bool
        var id: String { entry.id }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var systemIcons: [MenuBarSystemIcon] = []
    @Published private(set) var selection: [String: String]
    @Published private(set) var hasAccess = MenuBarAppAccess.isGranted
    @Published private(set) var problem: Problem?

    private let queue = DispatchQueue(label: "com.vorssaint.menu-bar.apps", qos: .userInitiated)
    private var generation = 0
    private var lastTarget: Set<String>?
    private var lastState = MenuBarHiderSupport.DisplayState.showAll
    private var stopped = false
    /// Confined to the queue. Once started it waits for as long as the app runs.
    private var recoveryGuard: MenuBarAppGuard?

    private init() {
        selection = UserDefaults.standard.dictionary(forKey: DefaultsKey.menuBarHiderApps) as? [String: String] ?? [:]
    }

    /// Open apps first, then the system's icons. macOS also remembers apps that
    /// are long gone; those are left out.
    var rows: [Row] { appRows + systemRows }

    private var systemRows: [Row] {
        let strings = FeatureStrings.menuBarByApp(L10n.shared.language)
        return systemIcons.map { icon in
            Row(entry: Entry(id: icon.id, members: [], isOffInSystem: false), name: strings.name(of: icon),
                icon: icon.image, isRunning: true)
        }
    }

    private var appRows: [Row] {
        entries.compactMap { entry -> Row? in
            guard let url = Self.location(of: entry.id) else { return nil }
            // A helper inside the app adds nothing to its name.
            let others = entry.members.dropFirst().compactMap(Self.location).filter { !$0.path.hasPrefix(url.path + "/") }
            var names: [String] = []
            for name in ([url] + others).map(Self.name) where !names.contains(name) { names.append(name) }
            return Row(entry: entry, name: names.joined(separator: " + "), icon: NSWorkspace.shared.icon(forFile: url.path),
                       isRunning: entry.members.contains(where: Self.isRunning))
        }.sorted {
            $0.isRunning != $1.isRunning ? $0.isRunning
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func location(of id: String) -> URL? {
        guard let program = MenuBarAppList.program(id) else {
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                ?? NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
        }
        guard FileManager.default.fileExists(atPath: program.path) else { return nil }
        // An app that is not signed is listed by the executable inside it.
        let contents = program.deletingLastPathComponent().deletingLastPathComponent()
        let app = contents.deletingLastPathComponent()
        return contents.lastPathComponent == "Contents" && app.pathExtension == "app" ? app : program
    }

    private static func name(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func isRunning(_ id: String) -> Bool {
        guard let program = MenuBarAppList.program(id) else {
            return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        }
        return NSWorkspace.shared.runningApplications.contains { $0.executableURL?.path == program.path }
    }

    // MARK: - State

    /// Called on every layout pass; only a different set of apps does any work.
    func show(_ state: MenuBarHiderSupport.DisplayState) {
        lastState = state
        // The toggle's menu needs the list even when nothing is hidden yet.
        refresh(force: Self.active && lastTarget == nil)
    }

    /// Reads the switches again, for the list in Settings.
    func reload() { refresh(force: true) }

    func choose(_ mode: String?, for id: String) {
        selection[id] = mode
        UserDefaults.standard.set(selection, forKey: DefaultsKey.menuBarHiderApps)
        refresh(force: false)
    }

    /// Takes over a switch that was already off, at the user's request.
    func showAgain(_ id: String) {
        queue.async { try? Self.save(Self.owned.union([id])) }
        refresh(force: true)
    }

    private func refresh(force: Bool) {
        guard !stopped else { return }
        let target = Self.active ? MenuBarAppSelection.hidden(
            selection, state: lastState,
            alwaysEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.menuBarHiderAlwaysHiddenEnabled)) : []
        guard force || target != lastTarget else { return }
        lastTarget = target
        generation += 1
        run(target, generation: generation, checks: 3, force: force)
    }

    private func run(_ target: Set<String>, generation: Int, checks: Int, force: Bool) {
        let chosen = Set(selection.keys)
        queue.async { [weak self] in
            // Leave the folder alone unless there is something to do in it.
            guard Self.isPending || (MenuBarAppAccess.isGranted && (force || !target.isEmpty)) else { return }
            if !target.isEmpty, self?.recoveryGuard?.isWaiting != true { self?.recoveryGuard = MenuBarAppGuard() }
            // Each half runs even when the other one fails.
            let icons = Result { try Self.applySystem(target) }
            let listed = (try? icons.get()).map { Self.listed($0, chosen: chosen) }
            let result = Result { () -> (MenuBarAppTransaction.Outcome?, Bool) in
                let needsApps = !Self.owned.isEmpty || MenuBarAppAccess.isGranted
                let apps = needsApps ? try Self.apply(target) : nil
                return (apps, try icons.get().changed || apps?.changed == true)
            }
            DispatchQueue.main.async {
                guard let self, self.generation == generation, !self.stopped else { return }
                if let listed, listed != self.systemIcons { self.systemIcons = listed }
                switch result {
                case .success(let (apps, changed)):
                    self.problem = nil
                    if let apps { self.publish(apps) }
                    guard changed, checks > 0 else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                        guard let self, self.generation == generation, !self.stopped else { return }
                        self.run(target, generation: generation, checks: checks - 1, force: false)
                    }
                case .failure(let error):
                    self.problem = Problem(error)
                    // Let the next toggle try again.
                    self.lastTarget = nil
                }
            }
        }
    }

    private func publish(_ outcome: MenuBarAppTransaction.Outcome) {
        let next = outcome.list.switches.map { id, isOn in
            Entry(id: id, members: outcome.list.members(of: id), isOffInSystem: !isOn && !outcome.owned.contains(id))
        }.sorted { $0.id < $1.id }
        if next != entries { entries = next }
    }

    // MARK: - Access

    @MainActor
    func requestAccess(message: String, prompt: String) {
        guard MenuBarAppAccess.request(message: message, prompt: prompt) else { return }
        hasAccess = true
        UserDefaults.standard.set(true, forKey: DefaultsKey.menuBarHiderByApp)
        MenuBarHiderService.shared.syncWithPreferences()
        reload()
    }

    /// Puts every icon back before giving up the folder that allows it.
    func removeAccess() {
        generation += 1
        let token = generation
        queue.async {
            let result = Result { try Self.restoreAndConfirm() }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                if case .failure(let error) = result {
                    self.problem = Problem(error)
                    self.lastTarget = nil
                    return
                }
                MenuBarAppAccess.forget()
                self.hasAccess = false
                self.problem = nil
                self.entries = []
                self.systemIcons = []
                self.lastTarget = nil
                MenuBarHiderService.shared.syncWithPreferences()
            }
        }
    }

    // MARK: - Recovery

    /// Undoes a previous session that did not get to quit. While the hider runs
    /// its own first layout pass does this without flashing the icons.
    func recoverAtLaunch() {
        guard Self.isPending else { return }
        let hiderRuns = Self.active && AppFeature.menuBarHider.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.menuBarHiderEnabled)
        if !hiderRuns { refresh(force: true) }
    }

    /// Bounded, so a folder the system is slow to open cannot hold up a quit or
    /// a shutdown. The journal covers whatever is left undone.
    func stop() {
        stopped = true
        let done = DispatchSemaphore(value: 0)
        queue.async {
            _ = try? Self.restore()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
    }

    /// Puts every icon back before the journal or the folder access goes, and
    /// waits for the change. False when some switches may still be off.
    static func restoreForRemoval() -> Bool {
        shared.queue.sync { (try? restoreAndConfirm()) != nil }
    }

    /// The guard's own process, once the app that started it is gone. An app
    /// opened since then has the journal and decides for itself.
    static func runCleanupIfRequestedAndExit() {
        guard CommandLine.arguments.contains(MenuBarAppGuard.cleanupArgument) else { return }
        guard let parent = MenuBarAppGuard.parent(in: CommandLine.arguments),
              let bundle = Bundle.main.bundleIdentifier else { exit(EXIT_FAILURE) }
        for _ in 0..<4 {
            let reopened = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
                .contains { ![parent, getpid()].contains($0.processIdentifier) }
            // Look again after a change or a failure, as the app itself does.
            if reopened || (try? restore()) == false { exit(EXIT_SUCCESS) }
            Thread.sleep(forTimeInterval: 2)
        }
        exit(isPending ? EXIT_FAILURE : EXIT_SUCCESS)
    }

    /// For paths with no later launch to undo a stale value.
    private static func restoreAndConfirm() throws {
        guard try restore() else { return }
        Thread.sleep(forTimeInterval: 2)
        _ = try restore()
    }

    /// The system icons come first: they do not depend on the folder.
    private static func restore() throws -> Bool {
        let icons = Result { try !systemOwned.isEmpty && applySystem([]).changed }
        let apps = try !owned.isEmpty && apply([]).changed
        return try icons.get() || apps
    }

    // MARK: - Storage, on the serial queue

    private static var owned: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.menuBarHiderOwned) ?? [])
    }

    private static var systemOwned: [String: Int] {
        UserDefaults.standard.dictionary(forKey: DefaultsKey.menuBarHiderSystemOwned) as? [String: Int] ?? [:]
    }

    private static var isPending: Bool { !owned.isEmpty || !systemOwned.isEmpty }

    private static func applySystem(_ target: Set<String>) throws -> MenuBarSystemTransaction.Outcome {
        try MenuBarSystemTransaction(read: MenuBarSystemStore.read, write: MenuBarSystemStore.write, journal: { values in
            let defaults = UserDefaults.standard
            if values.isEmpty { defaults.removeObject(forKey: DefaultsKey.menuBarHiderSystemOwned) }
            else { defaults.set(values, forKey: DefaultsKey.menuBarHiderSystemOwned) }
            guard defaults.synchronize() else { throw MenuBarAppList.Failure.unavailable }
        }).apply(hidden: target, owned: systemOwned)
    }

    /// Icons in the bar, plus the chosen ones that only appear at times.
    private static func listed(_ outcome: MenuBarSystemTransaction.Outcome, chosen: Set<String>) -> [MenuBarSystemIcon] {
        MenuBarSystemIcon.allCases.filter { icon in
            if outcome.owned[icon.rawValue] != nil { return true }
            guard let value = outcome.values[icon] else {
                return icon == .focus || chosen.contains(icon.id) || MenuBarSystemStore.wasDrawn(icon)
            }
            return value & MenuBarSystemIcon.shownBit != 0
        }
    }

    private static func save(_ ids: Set<String>) throws {
        let defaults = UserDefaults.standard
        if ids.isEmpty { defaults.removeObject(forKey: DefaultsKey.menuBarHiderOwned) }
        else { defaults.set(ids.sorted(), forKey: DefaultsKey.menuBarHiderOwned) }
        guard defaults.synchronize() else { throw MenuBarAppList.Failure.unavailable }
    }

    private static func apply(_ target: Set<String>) throws -> MenuBarAppTransaction.Outcome {
        let transaction = MenuBarAppTransaction(read: MenuBarAppAccess.read, write: MenuBarAppAccess.write, journal: save)
        do {
            return try transaction.apply(hidden: target, owned: owned)
        } catch MenuBarAppList.Failure.changed {
            // The system registers apps as they launch. Start from its new list.
            return try transaction.apply(hidden: target, owned: owned)
        }
    }
}

private extension MenuBarSystemIcon {
    var image: NSImage {
        let symbol: String
        switch self {
        case .wifi: symbol = "wifi"
        // Only AppKit offers the Bluetooth symbol.
        case .bluetooth: return NSImage(named: NSImage.bluetoothTemplateName) ?? NSImage()
        case .sound: symbol = "speaker.wave.2.fill"
        case .airDrop: symbol = "dot.radiowaves.left.and.right"
        case .focus: symbol = "moon.fill"
        case .nowPlaying: symbol = "play.circle"
        case .userSwitcher: symbol = "person.crop.circle"
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
    }
}
