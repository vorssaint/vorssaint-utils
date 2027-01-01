// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A non-activating panel takes the keyboard without pulling the whole app to
/// the front, which a background app cannot do reliably, so Esc still works.
private final class LowBatteryScreenWindow: NSPanel {
    var onPressBegan: (() -> Void)?
    var onPressEnded: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        let escape: UInt16 = 53
        switch event.type {
        case .leftMouseDown:
            onPressBegan?()
        case .leftMouseUp:
            onPressEnded?()
        case .keyDown:
            if event.keyCode == escape, !event.isARepeat { onPressBegan?() }
        case .keyUp:
            if event.keyCode == escape { onPressEnded?() }
        default:
            super.sendEvent(event)
        }
    }
}

final class LowBatteryScreenModel: ObservableObject {
    @Published var stage = LowBatteryScreenStage.warning
    @Published var percent = 0
    @Published var minutesLeft: Int?
    @Published var holding = false
    @Published var strings = LowBatteryScreenStrings.localized(.enUS)
    var locale = Locale.current

    /// The time left, when macOS has an estimate. The percent itself sits
    /// inside the battery drawing.
    var detail: String? {
        guard let minutesLeft else { return nil }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = minutesLeft >= 60 ? [.hour, .minute] : [.minute]
        guard let duration = formatter.string(from: TimeInterval(minutesLeft * 60)) else { return nil }
        return String(format: strings.timeLeftFormat, duration)
    }
}

/// Covers every display with the dimmed screen and turns clicks and Esc into
/// a dismiss request. Main thread only.
final class LowBatteryScreenOverlay {
    let model = LowBatteryScreenModel()
    var onDismiss: (() -> Void)?

    private var windows: [LowBatteryScreenWindow] = []
    private var shownAt = Date.distantPast
    private var holdWork: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?

    private(set) var isVisible = false

    func show(stage: LowBatteryScreenStage, percent: Int, minutesLeft: Int?, language: AppLanguage) {
        if model.stage != stage { cancelHold() }
        model.stage = stage
        model.percent = percent
        model.minutesLeft = minutesLeft
        model.strings = LowBatteryScreenStrings.localized(language)
        model.locale = Locale(identifier: language.rawValue)
        guard !isVisible else { return }

        isVisible = true
        shownAt = Date()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.rebuild()
        }
        buildWindows()
        for window in windows {
            window.alphaValue = 0
            window.orderFrontRegardless()
        }
        windows.first?.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            windows.forEach { $0.animator().alphaValue = 1 }
        }
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        cancelHold()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        let closing = windows
        windows = []
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            closing.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: {
            closing.forEach { $0.orderOut(nil) }
        })
    }

    private func buildWindows() {
        windows = NSScreen.screens.map { screen in
            let window = LowBatteryScreenWindow(contentRect: screen.frame,
                                                styleMask: [.borderless, .nonactivatingPanel],
                                                backing: .buffered, defer: false)
            window.isFloatingPanel = true
            window.hidesOnDeactivate = false
            window.becomesKeyOnlyIfNeeded = false
            window.setFrame(screen.frame, display: false)
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            window.onPressBegan = { [weak self] in self?.pressBegan() }
            window.onPressEnded = { [weak self] in self?.cancelHold() }

            let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.appearance = NSAppearance(named: .darkAqua)

            let host = NSHostingView(rootView: LowBatteryScreenView(model: model))
            host.sizingOptions = []
            host.frame = blur.bounds
            host.autoresizingMask = [.width, .height]
            blur.addSubview(host)
            window.contentView = blur
            return window
        }
    }

    private func rebuild() {
        guard isVisible else { return }
        windows.forEach { $0.orderOut(nil) }
        buildWindows()
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
    }

    private func pressBegan() {
        // Ignore a click or keystroke already under way when the screen appeared.
        guard isVisible, Date().timeIntervalSince(shownAt) > 0.8 else { return }
        guard model.stage == .block else {
            onDismiss?()
            return
        }
        guard holdWork == nil else { return }
        model.holding = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            holdWork = nil
            model.holding = false
            onDismiss?()
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + LowBatteryScreenPolicy.holdSeconds, execute: work)
    }

    private func cancelHold() {
        holdWork?.cancel()
        holdWork = nil
        model.holding = false
    }
}

/// White ink on a dimmed screen, whatever the system appearance: it is the
/// screen, dimmed. The only hue is the last sliver of charge in the block.
private enum LowBatteryScreenStyle {
    static let ink = Color.white
    static let quiet = Color.white.opacity(0.62)
    static let faint = Color.white.opacity(0.4)
    static let line = Color.white.opacity(0.16)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.38)
    static let dimWarning = 0.6
    static let dimBlock = 0.84
    static let headline: CGFloat = 28
    static let detail: CGFloat = 15
    static let hint: CGFloat = 13
    static let holdWidth: CGFloat = 132
    static let holdHeight: CGFloat = 2
    static let bottomEdge: CGFloat = 64
    static let calm = Animation.spring(response: 0.35, dampingFraction: 0.85)
}

/// Why the screen is dimmed, what to do now, and the way back in.
private struct LowBatteryScreenView: View {
    @ObservedObject var model: LowBatteryScreenModel
    private typealias S = LowBatteryScreenStyle

    private var blocked: Bool { model.stage == .block }

    var body: some View {
        ZStack {
            Color.black.opacity(blocked ? S.dimBlock : S.dimWarning)

            VStack(spacing: 0) {
                LowBatteryMark(percent: model.percent, charge: blocked ? S.danger : S.ink,
                               label: String(format: model.strings.percentLeftFormat, model.percent))
                    .padding(.bottom, 20)
                Text(model.strings.headline)
                    .font(.system(size: S.headline, weight: .bold))
                    .tracking(-S.headline * 0.025)
                    .foregroundStyle(S.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let detail = model.detail {
                    Text(detail)
                        .font(.system(size: S.detail))
                        .monospacedDigit()
                        .foregroundStyle(S.quiet)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 32)

            VStack(spacing: 12) {
                Spacer(minLength: 0)
                if blocked {
                    Text(model.strings.plugIn)
                        .font(.system(size: S.hint, weight: .medium))
                        .foregroundStyle(S.quiet)
                    LowBatteryHoldBar(holding: model.holding)
                    Text(model.strings.holdHint)
                        .font(.system(size: S.hint))
                        .foregroundStyle(S.faint)
                } else {
                    Text(model.strings.dismissHint)
                        .font(.system(size: S.hint))
                        .foregroundStyle(S.faint)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .padding(.bottom, S.bottomEdge)
        }
        .animation(S.calm, value: model.stage)
        .animation(S.calm, value: model.percent)
        .ignoresSafeArea()
    }
}

/// An empty battery with the little charge that is left and, in the empty
/// part, the percent. Laid out on an 84 × 38 sketch.
private struct LowBatteryMark: View {
    var percent: Int
    var charge: Color
    var label: String

    private let width: CGFloat = 84
    private let height: CGFloat = 38
    private let inset: CGFloat = 5
    /// The charge never takes more than this share, so the percent has room.
    private let maxChargeShare: CGFloat = 0.35
    private let percentSize: CGFloat = 15

    var body: some View {
        let room = width - inset * 2
        let share = min(CGFloat(max(percent, 0)) / 100, maxChargeShare)
        HStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(LowBatteryScreenStyle.ink, lineWidth: 2)
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(charge)
                        .frame(width: max(7, room * share))
                    Text("\(percent)%")
                        .font(.system(size: percentSize, weight: .bold))
                        .monospacedDigit()
                        .tracking(-percentSize * 0.025)
                        .foregroundStyle(LowBatteryScreenStyle.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity)
                }
                .padding(inset)
            }
            .frame(width: width, height: height)

            Capsule()
                .fill(LowBatteryScreenStyle.ink)
                .frame(width: 3.5, height: 13)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

/// A thin line that fills while Esc or the mouse is held down.
private struct LowBatteryHoldBar: View {
    var holding: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(LowBatteryScreenStyle.line)
            Capsule().fill(LowBatteryScreenStyle.ink)
                .frame(width: holding ? LowBatteryScreenStyle.holdWidth : 0)
                .animation(holding ? .linear(duration: LowBatteryScreenPolicy.holdSeconds) : LowBatteryScreenStyle.calm,
                           value: holding)
        }
        .frame(width: LowBatteryScreenStyle.holdWidth, height: LowBatteryScreenStyle.holdHeight)
    }
}
