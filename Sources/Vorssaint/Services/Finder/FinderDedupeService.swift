// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

final class FinderDedupeService: ObservableObject {
    static let shared = FinderDedupeService()
    @Published private(set) var registrationFailed = false
    private let hotkey = QuickToolHotkey(id: 92)
    private var panel: NSPanel?
    private var cleanup: Task<Void, Never>?
    private var timer: Timer?
    private var knownIDs: Set<Int>?
    private var enabled: Bool {
        AppFeature.finderDedupe.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.finderDedupeEnabled)
    }

    private init() {
        hotkey.onPress = { [weak self] in self?.run() }
    }

    func syncWithPreferences() {
        let role = GlobalShortcutRole.finderDedupe
        registrationFailed = !hotkey.sync(enabled: enabled, shortcut: role.savedShortcut, storageKey: role.storageKey)
        guard enabled else { suspend(); return }
        if !UserDefaults.standard.bool(forKey: DefaultsKey.finderDedupeAutomatic) {
            stopWatching()
        } else if timer == nil {
            let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
                self?.run(automatic: true)
            }
            timer.tolerance = 0.3
            self.timer = timer
            run(automatic: true)
        }
    }

    private func stopWatching() {
        guard timer != nil else { return }
        cleanup?.cancel()
        timer?.invalidate()
        timer = nil
        knownIDs = nil
    }

    func suspend() {
        stopWatching()
        cleanup?.cancel()
        hotkey.unregister()
        panel?.orderOut(nil)
        panel = nil
    }

    private func run(automatic: Bool = false) {
        guard enabled, cleanup == nil, automatic ? timer != nil : hotkey.isRegistered else { return }
        let previous = automatic ? knownIDs : nil
        cleanup = Task.detached(priority: .userInitiated) {
            let result = Result { () -> (Set<Int>, Int) in
                let engine = try FinderDuplicateEngine()
                if automatic {
                    let ids = Set(try engine.ids())
                    guard let previous, !ids.isSubset(of: previous) else { return (ids, 0) }
                }
                let records = try engine.scan()
                let count = try engine.clean(records, existing: previous)
                return (Set(records.map(\.id)), count)
            }
            await MainActor.run {
                self.cleanup = nil
                guard !Task.isCancelled, self.enabled, !automatic || self.timer != nil else { return }
                let text = FeatureStrings.finderDedupe(L10n.shared.language)
                switch result {
                case .success(let (ids, count)):
                    if self.timer != nil { self.knownIDs = ids }
                    guard count > 0 || !automatic,
                          UserDefaults.standard.bool(forKey: DefaultsKey.finderDedupeShowHUD) else { return }
                    self.show(count == 0 ? text.none : String(format: text.closed, count))
                case .failure(let error):
                    let denied = [-1743, -1744].contains((error as NSError).code)
                    if automatic {
                        self.knownIDs = nil
                        guard denied else { return }
                        self.stopWatching()
                        UserDefaults.standard.set(false, forKey: DefaultsKey.finderDedupeAutomatic)
                    }
                    self.show(denied ? text.permission : text.check)
                }
            }
        }
    }

    private func show(_ message: String) {
        panel?.orderOut(nil)
        let view = NSHostingView(rootView: Text(message).font(.headline)
            .padding(.horizontal, 18).padding(.vertical, 12).background(.regularMaterial, in: Capsule()))
        let size = view.fittingSize
        let screen = NSScreen.pointerVisibleFrame
        let frame = NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 14,
                           width: size.width, height: size.height)
        let hud = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        hud.level = .statusBar
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.ignoresMouseEvents = true
        hud.hidesOnDeactivate = false
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hud.contentView = view
        hud.orderFrontRegardless()
        panel = hud
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self, weak hud] in
            guard let self, self.panel === hud else { return }
            self.panel?.orderOut(nil)
            self.panel = nil
        }
    }
}
