// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Persistent dictation overlay: stays up while preparing, listening, or
/// transcribing so the user always knows whether Vorssaint is capturing or
/// turning speech into text. Brief outcomes still use `QuickToolHUD`.
enum DictationHUD {
    private static var panel: OverlayPanel?

    static func refresh(using service: DictationService) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { refresh(using: service) }
            return
        }
        guard shouldPresent(service.phase) else {
            hide()
            return
        }
        let panel = ensurePanel(service: service)
        // Preparing always exposes Cancel; listening exposes Stop in toggle mode.
        // Otherwise stay click-through so the HUD does not steal focus from typing.
        let needsClicks: Bool = {
            switch service.phase {
            case .preparing: return true
            case .listening: return service.activationMode == .toggle
            default: return false
            }
        }()
        panel.ignoresMouseEvents = !needsClicks
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let screen = NSScreen.pointerVisibleFrame
        panel.setFrame(
            NSRect(x: screen.midX - size.width / 2,
                   y: screen.maxY - size.height - 24,
                   width: size.width,
                   height: size.height),
            display: true)
        panel.orderFrontRegardless()
    }

    static func hide() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { hide() }
            return
        }
        panel?.orderOut(nil)
    }

    static var currentWindowNumber: Int? {
        panel?.isVisible == true ? panel?.windowNumber : nil
    }

    private static func shouldPresent(_ phase: DictationSupport.SessionPhase) -> Bool {
        switch phase {
        case .preparing, .listening, .finalizing, .inserting:
            return true
        case .idle, .failed:
            return false
        }
    }

    private static func ensurePanel(service: DictationService) -> OverlayPanel {
        if let panel {
            return panel
        }
        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        let host = NSHostingController(rootView: DictationHUDView(service: service))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }
}

struct DictationHUDView: View {
    @ObservedObject var service: DictationService
    @ObservedObject private var session: DictationSessionUI
    @ObservedObject private var l10n = L10n.shared

    init(service: DictationService) {
        self.service = service
        self.session = service.sessionUI
    }

    private var strings: DictationFeatureStrings { FeatureStrings.dictation(l10n.language) }
    private var isToggle: Bool { service.activationMode == .toggle }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if showsTranscript {
                transcriptBlock
            }
            footer
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 340, alignment: .leading)
        .background(HUDBackdrop(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.16), value: session.phase)
        .animation(.easeOut(duration: 0.12), value: session.partialText)
    }

    private var header: some View {
        HStack(spacing: 10) {
            statusGlyph
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if showsActionButton {
                Button(actionButtonTitle) {
                    DictationService.shared.stopFromUI()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.escape, modifiers: [])
            } else if showsBusyIndicator {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var statusGlyph: some View {
        TimelineView(.animation(minimumInterval: 0.35, paused: session.phase != .listening)) { context in
            let pulse = session.phase == .listening
                && Int(context.date.timeIntervalSinceReferenceDate / 0.35) % 2 == 0
            ZStack {
                Circle()
                    .fill(accent.opacity(pulse ? 0.28 : 0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var transcriptBlock: some View {
        Text(displayTranscript)
            .font(.system(size: 13))
            .foregroundStyle(.primary)
            .lineLimit(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
    }

    private var footer: some View {
        Text(hint)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }

    private var title: String {
        switch session.phase {
        case .preparing: return strings.hudPreparingTitle
        case .listening: return strings.hudListeningTitle
        case .finalizing: return strings.hudProcessingTitle
        case .inserting: return strings.hudInsertingTitle
        case .idle, .failed: return strings.pageTitle
        }
    }

    private var subtitle: String {
        switch session.phase {
        case .preparing: return strings.hudPreparingSubtitle
        case .listening:
            return session.partialText.isEmpty
                ? strings.hudListeningSubtitle
                : strings.hudListeningLiveSubtitle
        case .finalizing: return strings.hudProcessingSubtitle
        case .inserting: return strings.hudInsertingSubtitle
        case .idle, .failed: return ""
        }
    }

    private var hint: String {
        switch session.phase {
        case .listening:
            return isToggle ? strings.hudListeningHintToggle : strings.hudListeningHint
        case .preparing:
            return isToggle ? strings.hudPreparingHintToggle : strings.hudPreparingHint
        case .finalizing: return strings.hudProcessingHint
        case .inserting: return strings.hudInsertingHint
        case .idle, .failed: return ""
        }
    }

    private var iconName: String {
        switch session.phase {
        case .preparing: return "arrow.down.circle"
        case .listening: return "mic.fill"
        case .finalizing: return "waveform"
        case .inserting: return "text.cursor"
        case .idle, .failed: return "waveform.badge.mic"
        }
    }

    private var accent: Color {
        switch session.phase {
        case .listening: return .red
        case .finalizing: return .orange
        case .inserting: return .accentColor
        case .preparing: return .accentColor
        case .idle, .failed: return .secondary
        }
    }

    private var showsBusyIndicator: Bool {
        switch session.phase {
        case .finalizing, .inserting: return true
        case .preparing, .listening, .idle, .failed: return false
        }
    }

    private var showsActionButton: Bool {
        switch session.phase {
        case .preparing: return true
        case .listening: return isToggle
        default: return false
        }
    }

    private var actionButtonTitle: String {
        session.phase == .preparing ? strings.hudCancel : strings.hudStop
    }

    private var showsTranscript: Bool {
        switch session.phase {
        case .listening, .finalizing:
            return !session.partialText.isEmpty
        default:
            return false
        }
    }

    private var displayTranscript: String {
        let text = session.partialText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? strings.hudWaitingForSpeech : text
    }
}
