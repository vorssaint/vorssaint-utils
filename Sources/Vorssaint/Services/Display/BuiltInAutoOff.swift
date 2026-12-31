// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// Turns the built-in display off while a chosen external monitor is
/// connected, after a short countdown that can keep it on, and back on when
/// that monitor leaves (issue #4042). It drives the same app-only switch as
/// the power button, so the button's safeguards (never the last display,
/// never with the lid closed) and its restoration at quit apply unchanged.
/// Main thread only.
final class BuiltInAutoOff: ObservableObject {
    static let shared = BuiltInAutoOff()
    static let countdownSeconds = 7
    static let undoSeconds = 10.0

    private var subscription: AnyCancellable?
    /// Monitors whose rule a person overrode for this connection.
    private var kept = Set<String>()
    /// The built-in display this rule turned off, so only it is turned back on.
    private var switchedOffByRule = false
    /// The switch was asked for and the displays have not shown it yet.
    private var awaitingOff = false
    private var countdown: Countdown?
    private var undo: BuiltInAutoOffNotice?

    private init() {}

    func start() {
        guard subscription == nil else { return }
        subscription = BrightnessService.shared.$displays
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.evaluate($0) }
    }

    func stop() {
        subscription = nil
        stopNotices()
        kept = []
        switchedOffByRule = false
        awaitingOff = false
    }

    private var rules: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.builtInAutoOffDisplays) ?? [])
    }

    func turnsOffBuiltIn(with display: BrightnessDisplay) -> Bool {
        display.nameKey.map(rules.contains) ?? false
    }

    func setTurnsOffBuiltIn(_ enabled: Bool, with display: BrightnessDisplay) {
        guard let key = display.nameKey else { return }
        objectWillChange.send()
        var updated = rules
        if enabled { updated.insert(key) } else { updated.remove(key) }
        UserDefaults.standard.set(updated.sorted(), forKey: DefaultsKey.builtInAutoOffDisplays)
        kept.remove(key)
        evaluate(BrightnessService.shared.displays)
    }

    private func evaluate(_ displays: [BrightnessDisplay]) {
        guard let builtIn = displays.first(where: \.isBuiltIn) else { return }
        let externals = Set(displays.filter { !$0.isBuiltIn && $0.isActive }.compactMap(\.nameKey))
        kept.formIntersection(externals)
        let pending = BrightnessService.shared.isDisplayPending(builtIn.id)
        if awaitingOff, !pending {
            awaitingOff = false
            if builtIn.isActive {
                // The switch was refused (last display, closed lid). Do not
                // keep asking for this connection.
                kept.formUnion(externals.intersection(rules))
            } else {
                switchedOffByRule = true
                showUndo()
            }
        } else if switchedOffByRule, builtIn.isActive, !pending {
            // Turned back on from the power button, or by the restoration
            // when no other display was left: that choice stands.
            switchedOffByRule = false
            kept.formUnion(externals.intersection(rules))
            closeUndo()
        }
        guard !awaitingOff, !pending else { return }

        switch BrightnessSupport.builtInAutoOff(
            rules: rules, activeExternals: externals, kept: kept,
            builtInActive: builtIn.isActive, switchedOffByRule: switchedOffByRule,
            mirroring: CGDisplayIsInMirrorSet(builtIn.id) != 0,
            lidClosed: BrightnessService.lidClosed()) {
        case .turnOff:
            startCountdown(on: builtIn.id, triggers: externals.intersection(rules))
        case .turnOn:
            cancelCountdown()
            closeUndo()
            switchedOffByRule = false
            BrightnessService.shared.toggleDisplay(builtIn)
        case .none:
            // Only a real reason ends a running countdown: the monitor left,
            // or its rule was kept or removed. A rebuild passing through
            // leaves it to the check when the countdown ends.
            if externals.intersection(rules).subtracting(kept).isEmpty { cancelCountdown() }
        }
    }

    private func startCountdown(on id: CGDirectDisplayID, triggers: Set<String>) {
        guard countdown == nil else { return }
        let countdown = Countdown(dimming: id, seconds: Self.countdownSeconds) { [weak self] outcome in
            guard let self else { return }
            self.countdown = nil
            switch outcome {
            case .kept:
                self.kept.formUnion(triggers)
                return
            case .noScreen:
                // Never switch off without the warning; the next display
                // change asks again.
                return
            case .elapsed:
                break
            }
            // Decide again on what is connected now, not on what was.
            let displays = BrightnessService.shared.displays
            guard let builtIn = displays.first(where: \.isBuiltIn) else { return }
            let externals = Set(displays.filter { !$0.isBuiltIn && $0.isActive }.compactMap(\.nameKey))
            guard BrightnessSupport.builtInAutoOff(
                rules: self.rules, activeExternals: externals, kept: self.kept,
                builtInActive: builtIn.isActive, switchedOffByRule: self.switchedOffByRule,
                mirroring: CGDisplayIsInMirrorSet(builtIn.id) != 0,
                lidClosed: BrightnessService.lidClosed()) == .turnOff,
                BrightnessService.shared.canToggleDisplay(builtIn) else { return }
            self.awaitingOff = true
            BrightnessService.shared.toggleDisplay(builtIn)
        }
        // Registered before showing: the countdown can end from inside `show`.
        self.countdown = countdown
        countdown.show()
    }

    private func cancelCountdown() {
        countdown?.close()
        countdown = nil
    }

    func stopNotices() {
        cancelCountdown()
        closeUndo()
    }

    /// After the switch, the screens still on offer a way straight back.
    private func showUndo() {
        closeUndo()
        let undo = BuiltInAutoOffNotice()
        self.undo = undo
        undo.show(avoiding: BrightnessService.shared.displays.first(where: \.isBuiltIn)?.id,
                  BuiltInAutoOffNoticeView(mode: .undone, action: { [weak self] in
            self?.closeUndo()
            // Turning it back on reads as a person's choice for this
            // connection (see `evaluate`), so the rule does not fire again.
            if let builtIn = BrightnessService.shared.displays.first(where: \.isBuiltIn) {
                BrightnessService.shared.toggleDisplay(builtIn)
            }
        }))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoSeconds) { [weak self, weak undo] in
            guard let self, let undo, self.undo === undo else { return }
            self.closeUndo()
        }
    }

    private func closeUndo() {
        undo?.close()
        undo = nil
    }
}

/// The countdown before the built-in display goes dark, shown on a screen
/// that stays on, so it is still there when the built-in display is not.
private final class Countdown {
    enum Outcome { case elapsed, kept, noScreen }

    private let dimming: CGDirectDisplayID
    private var remaining: Int
    private let finish: (Outcome) -> Void
    private let notice = BuiltInAutoOffNotice()
    private var timer: Timer?
    private var closed = false

    init(dimming: CGDirectDisplayID, seconds: Int, finish: @escaping (Outcome) -> Void) {
        self.dimming = dimming
        self.remaining = seconds
        self.finish = finish
    }

    func show() {
        guard notice.show(avoiding: dimming, view) else {
            closed = true
            finish(.noScreen)
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.remaining -= 1
            if self.remaining <= 0 { self.end(.elapsed) } else { self.notice.update(self.view) }
        }
    }

    func close() {
        closed = true
        timer?.invalidate()
        timer = nil
        notice.close()
    }

    private var view: BuiltInAutoOffNoticeView {
        BuiltInAutoOffNoticeView(mode: .countdown(remaining), action: { [weak self] in self?.end(.kept) })
    }

    private func end(_ outcome: Outcome) {
        guard !closed else { return }
        close()
        finish(outcome)
    }
}

/// One card, on the screen with the pointer, where a person is looking. The
/// panel takes clicks without activating the app, so the window a person is
/// typing in keeps focus.
final class BuiltInAutoOffNotice {
    private var hosts: [NSHostingController<BuiltInAutoOffNoticeView>] = []
    private var panels: [NSPanel] = []

    /// `avoiding` is a display going dark. Returns false when no screen is left.
    @discardableResult
    func show(avoiding avoided: CGDirectDisplayID? = nil, _ view: BuiltInAutoOffNoticeView) -> Bool {
        close()
        let number = { (screen: NSScreen) in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        }
        let candidates = NSScreen.screens.filter { avoided == nil || number($0) != avoided }
        let pointer = NSScreen.withMouse.flatMap { screen in candidates.first { $0 == screen } }
        for screen in [pointer ?? candidates.first].compactMap({ $0 }) {
            let host = NSHostingController(rootView: view)
            let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.level = .statusBar
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            panel.contentViewController = host
            // Sized once: only the number changes, so the card stays put.
            let size = host.view.fittingSize
            panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2,
                                  y: screen.frame.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
            hosts.append(host)
            panels.append(panel)
        }
        return !panels.isEmpty
    }

    func update(_ view: BuiltInAutoOffNoticeView) {
        hosts.forEach { $0.rootView = view }
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        hosts = []
    }
}

struct BuiltInAutoOffNoticeView: View {
    enum Mode: Equatable {
        case countdown(Int)
        case undone
    }

    @ObservedObject private var l10n = L10n.shared
    let mode: Mode
    let action: () -> Void

    var body: some View {
        let strings = FeatureStrings.brightness(l10n.language)
        VStack(spacing: 16) {
            Image(systemName: mode == .undone ? "laptopcomputer.slash" : "laptopcomputer")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.secondary)
            switch mode {
            case .countdown(let seconds):
                Text(strings.builtInAutoOffCountdown)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("\(seconds)")
                    .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.default, value: seconds)
                Button(strings.builtInAutoOffKeepOn, action: action)
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.extraLarge)
                    .buttonStyle(.borderedProminent)
            case .undone:
                Text(strings.builtInAutoOffDone)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                // Drawn by hand: a prominent button turns grey in a panel
                // that is never the key window.
                Button(action: action) {
                    Label(strings.builtInAutoOffUndo, systemImage: "arrow.uturn.backward")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(Color.green, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 360)
        .padding(.vertical, 28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

