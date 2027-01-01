// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchAgentSessionsView: View {
    let size: CGSize
    @ObservedObject private var interaction = AgentInteractionService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.notchSettingsPreview) private var preview
    @State private var codexInstalled = false
    @State private var openingSession: AgentSessionKey?
    @State private var openingRequest = UUID()
    @State private var openFailure: (session: AgentSessionKey, result: AgentSessionOpenResult)?

    private var text: AgentSessionStrings { FeatureStrings.agentSessions(l10n.language) }

    var body: some View {
        Group {
            if interaction.sessions.isEmpty {
                VStack(spacing: 10) {
                    NotchEmptyView(symbol: "rectangle.stack", message: text.empty)
                    Text(text.setupHint).font(.system(size: 11)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(interaction.sessions) { session in
                                if preview {
                                    rowContent(session, now: context.date, canOpen: false)
                                        .accessibilityElement(children: .combine)
                                } else {
                                    sessionRow(session, now: context.date)
                                }
                            }
                        }
                        .padding(6) // Keep the first, last and side glows inside the scroll viewport.
                    }
                    .scrollIndicators(.automatic)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .onAppear { if !preview { codexInstalled = CodexDesktopJump.applicationURL != nil } }
    }

    @ViewBuilder private func sessionRow(_ session: AgentSessionSnapshot, now: Date) -> some View {
        let canOpen = interaction.canFocusSession(session, codexInstalled: codexInstalled)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if canOpen {
                    Button {
                        let request = UUID()
                        openingRequest = request
                        openingSession = session.key
                        openFailure = nil
                        interaction.focusSession(session.key) { result in
                            guard openingRequest == request else { return }
                            openingSession = nil
                            if result != .opened { openFailure = (session.key, result) }
                        }
                    } label: {
                        rowContent(session, now: now, canOpen: true)
                            .modifier(NotchSessionHover(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(openingSession == session.key)
                    .accessibilityHint(text.open)
                    .help(text.open)
                } else {
                    rowContent(session, now: now, canOpen: false)
                }
                if session.needsAttention && (!canOpen || openFailure?.session == session.key) {
                    NotchIconButton(symbol: "checkmark", title: FeatureStrings.notchNotifications(l10n.language).dismiss) {
                        interaction.acknowledgeSession(session.key)
                    }
                }
            }
            if let openFailure, openFailure.session == session.key {
                if openFailure.result == .automationDenied {
                    let terminal = session.origin.terminal == "Apple_Terminal" ? "Terminal" : "iTerm2"
                    Text(String(format: text.automationDenied, terminal))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Button(l10n.s.permissionOpenSettings) { Permissions.shared.openAutomationSettings() }
                        .buttonStyle(.link).font(.system(size: 10))
                } else if openFailure.result == .accessibilityDenied {
                    Text(l10n.s.windowMaximizeNeedsAccessibility)
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Button(l10n.s.permissionOpenSettings) { Permissions.shared.openAccessibilitySettings() }
                        .buttonStyle(.link).font(.system(size: 10))
                } else {
                    Text(text.unavailable)
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func rowContent(_ session: AgentSessionSnapshot, now: Date, canOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                NotchAgentGlyph(provider: session.provider, size: 12, working: session.status == .working)
                Text(session.displayTitle)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(AgentFormat.clock(max(0, now.timeIntervalSince(session.startedAt))))
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                if openingSession == session.key {
                    ProgressView().controlSize(.mini).accessibilityLabel(text.open)
                }
            }
            HStack(spacing: 5) {
                Text(session.sourceLabel)
                if !session.project.isEmpty, !session.title.isEmpty { Text("· " + session.project).lineLimit(1) }
                Spacer(minLength: 4)
                Text(String((session.sessionID.hasPrefix("desktop/") ? String(session.sessionID.suffix(36)) : session.sessionID).prefix(8))).monospaced().lineLimit(1)
            }
            .font(.system(size: 9)).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                if session.needsAttention {
                    Image(systemName: "bell.fill")
                        .accessibilityLabel(text.needsAttention)
                } else {
                    Circle().fill(tint(session)).frame(width: 5, height: 5)
                }
                Text(session.presence == .stale ? text.unknown : text.status(session.status))
                if !session.detail.isEmpty, session.status == .working {
                    Text("· " + session.detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(tint(session))
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NotchControlSurface(cornerRadius: 10, selected: session.needsAttention, interactive: canOpen))
        .overlay {
            if session.needsAttention {
                NotchSessionCardGlow(color: session.provider.tint)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tint(_ session: AgentSessionSnapshot) -> Color {
        if session.presence == .stale { return .secondary }
        if session.needsAttention { return session.provider.tint }
        switch session.status {
        case .working, .waiting: return session.provider.tint
        case .completed: return .green
        case .idle, .unknown: return .secondary
        }
    }
}

/// The closed island briefly makes room for one completed session below the camera.
struct NotchCompletedSessionView: View {
    let notice: NotchNotice
    let provider: AgentProvider
    let geometry: NotchGeometry
    let open: () -> Void
    let dismiss: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 9) {
                    NotchAgentMark(provider: provider, size: 15)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(.system(size: 12, weight: .semibold)).truncationMode(.middle)
                        Text(notice.detail).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 10)
                .frame(maxHeight: .infinity)
                .modifier(NotchSessionHover(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(notice.accessibilityText)
            .accessibilityHint(FeatureStrings.agentSessions(l10n.language).open)
            NotchIconButton(symbol: "xmark", title: l10n.s.menuClose, action: dismiss)
        }
        .padding(.trailing, 5)
        .overlay { NotchSessionCardGlow(color: provider.tint).allowsHitTesting(false).accessibilityHidden(true) }
        .padding(.horizontal, NotchLayout.horizontalInset)
        .padding(.bottom, 8)
        .padding(.top, geometry.safeContentTop)
        .frame(width: geometry.peek.width, height: geometry.peek.height)
    }
}

private struct NotchSessionCardGlow: View {
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let lineWidth: CGFloat = contrast == .increased ? 2 : 1.5
        outline.strokeBorder(color.opacity(contrast == .increased ? 1 : 0.7), lineWidth: lineWidth)
            .shadow(color: color.opacity(0.8), radius: 3)
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        let head = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6
                        let tail = head - 0.16
                        let path = outline.inset(by: lineWidth / 2)
                        let stroke = StrokeStyle(lineWidth: lineWidth + 0.5, lineCap: .round)
                        ZStack {
                            path.trim(from: max(0, tail), to: head).stroke(style: stroke)
                            if tail < 0 {
                                // Continue across the seam while the head starts the next lap.
                                path.trim(from: 1 + tail, to: 1).stroke(style: stroke)
                            }
                        }
                        .foregroundStyle(color)
                        .brightness(0.22)
                        .shadow(color: color, radius: 2)
                        .opacity(0.8 + 0.2 * cos(head * 2 * .pi))
                    }
                }
            }
    }
}

private struct NotchSessionHover: ViewModifier {
    let cornerRadius: CGFloat
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(hovered ? Color.white.opacity(0.18) : .clear, in: shape)
            .overlay {
                if hovered {
                    shape.strokeBorder(.white.opacity(contrast == .increased ? 0.85 : 0.55), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: hovered)
    }
}
