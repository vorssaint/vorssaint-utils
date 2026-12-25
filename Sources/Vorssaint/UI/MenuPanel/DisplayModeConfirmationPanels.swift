// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The prompt that answers a resolution trial: one panel at the top of every
/// screen, so it can be read whichever screen still shows a picture. Return
/// and Escape act only while a panel has focus; keys typed in other apps
/// never answer it. The panels follow the screens for as long as the trial is
/// open, so a screen that comes back shows the prompt again.
final class DisplayModeConfirmationPanels {
    static let shared = DisplayModeConfirmationPanels()

    private let confirmation: DisplayModeConfirmation
    private var panels: [NSPanel] = []
    /// The visible frames the panels were placed for, one per panel.
    private var placedFrames: [NSRect] = []
    private var subscription: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var isCheckScheduled = false

    init(confirmation: DisplayModeConfirmation = .shared) {
        self.confirmation = confirmation
    }

    /// Starts following trials, and undoes one a previous run left open.
    /// Called once at launch. Screens are watched all the time, since a
    /// display unplugged during a trial is put right when it returns; with no
    /// trial saved that is one settings lookup.
    func install() {
        guard subscription == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in self?.scheduleScreenCheck() }
        confirmation.recover(online: Self.onlineDisplayIDs())
        subscription = confirmation.$pending
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] open in
                guard let self else { return }
                if open {
                    self.showPanels()
                } else {
                    self.closePanels()
                    // Another display can have come back while this trial was
                    // open, still showing one that was never answered.
                    self.confirmation.recover(online: Self.onlineDisplayIDs())
                }
            }
    }

    /// The notification arrives inside the display transaction that caused it,
    /// such as another display being switched on, and undoing a trial opens a
    /// transaction of its own. The next turn of the main queue is outside.
    private func scheduleScreenCheck() {
        guard !isCheckScheduled else { return }
        isCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.isCheckScheduled = false
            self?.screensChanged()
        }
    }

    /// The trial's own mode change lands here too: the panels move to the
    /// new screen size. HDR ramps post this in storms with no change at all,
    /// and replacing a panel then would swallow a click on its buttons.
    private func screensChanged() {
        confirmation.displaysChanged(online: Self.onlineDisplayIDs())
        guard confirmation.isPending else { return }
        let frames = NSScreen.screens.map(\.visibleFrame)
        guard frames != placedFrames else { return }
        guard frames.count == panels.count else { return showPanels() }
        placedFrames = frames
        for (panel, visible) in zip(panels, frames) {
            panel.setFrame(Self.frame(for: panel.frame.size, in: visible), display: true)
        }
    }

    private func showPanels() {
        // Rebuilding for another set of screens keeps focus where it is:
        // someone who went back to typing must not answer with Return.
        let takesFocus = panels.isEmpty || panels.contains(where: \.isKeyWindow)
        closePanels()
        for screen in NSScreen.screens {
            let host = NSHostingView(rootView: DisplayModeConfirmationView(confirmation: confirmation))
            let visible = screen.visibleFrame
            let frame = Self.frame(for: host.fittingSize, in: visible)
            let panel = ConfirmationPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                          backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            // Above an open island, where the change may have been picked.
            panel.level = NSWindow.Level(rawValue: NotchPanel.normalLevel.rawValue + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.hidesOnDeactivate = false
            panel.contentView = host
            panel.orderFrontRegardless()
            panels.append(panel)
            placedFrames.append(visible)
        }
        // The screen with the menu bar comes first.
        if takesFocus { panels.first?.makeKey() }
    }

    private static func frame(for size: NSSize, in visible: NSRect) -> NSRect {
        NSRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 24,
               width: size.width, height: size.height)
    }

    private func closePanels() {
        let closing = panels
        panels.removeAll()
        placedFrames.removeAll()
        for panel in closing {
            panel.orderOut(nil)
            panel.close()
        }
    }

    private static func onlineDisplayIDs() -> Set<CGDirectDisplayID> {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Set(ids.prefix(Int(count)))
    }
}

/// Takes focus without bringing the app forward, so Return and Escape reach
/// the prompt's buttons.
private final class ConfirmationPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct DisplayModeConfirmationView: View {
    @ObservedObject var confirmation: DisplayModeConfirmation
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let strings = FeatureStrings.brightness(l10n.language)
        let failed = confirmation.revertFailed
        let fraction = CGFloat(confirmation.remainingSeconds) / CGFloat(DisplayModeConfirmation.seconds)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 3)
                    if failed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else {
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: confirmation.remainingSeconds)
                        Text("\(confirmation.remainingSeconds)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                }
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.modeConfirmTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(failed ? strings.modeConfirmRevertFailed
                         : strings.modeConfirmCountdown(confirmation.remainingSeconds))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(strings.modeConfirmRevert) { confirmation.revert() }
                    .keyboardShortcut(.cancelAction)
                Button(strings.modeConfirmKeep) { confirmation.keep() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }
}
