// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The floating permission guide: a small non-activating card that appears
/// when a permission request sends the person to System Settings, walks them
/// through the three steps and notices the grant by itself (the app's
/// permission refresh already observes it). The trip to System Settings and
/// back is where most people give up; this card keeps them company.
///
/// Nothing exists while the card is hidden: the window, the hosting view and
/// the Combine subscription are created on show and released on dismiss.
final class PermissionGuideOverlay {
    static let shared = PermissionGuideOverlay()

    /// Onboarding walks the person through permissions with its own UI, so
    /// the floating card stays out of its way.
    static var suppressed = false

    private var panel: NSPanel?
    private var grantWatcher: AnyCancellable?
    private var dismissWork: DispatchWorkItem?
    private var staleWork: DispatchWorkItem?
    private let pollingDemandID = UUID()

    private init() {}

    func show(for kind: PermissionKind) {
        guard !Self.suppressed else { return }
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: false)
        dismissWork?.cancel()
        dismissWork = nil
        staleWork?.cancel()
        staleWork = nil
        grantWatcher = nil
        panel?.orderOut(nil)
        panel = nil

        let language = L10n.shared.language
        let guide = FeatureStrings.permissionGuide(language)
        let scoped = kind == .accessibility && Permissions.supportsScopedAccess
        let steps: [String]
        let permissionName: String
        if kind == .accessibility {
            let presentation = AccessibilityPermissionNaming.currentPresentation(
                language: language,
                localizedLegacy: L10n.shared.s.permissionAccessibility,
                scope: Permissions.shared.accessibilityScope,
                guide: guide)
            steps = presentation.steps
            permissionName = presentation.name
        } else {
            steps = guide.steps(for: .accessibility)
            permissionName = L10n.shared.s.permissionScreenRecording
        }
        let model = PermissionGuideModel()
        let view = PermissionGuideCard(guide: guide, steps: steps,
                                       permissionName: permissionName,
                                       kind: kind, model: model,
                                       onStartOver: { Permissions.shared.startOver(kind) },
                                       onRelaunch: { appDelegate()?.relaunchApp() }) { [weak self] in
            self?.dismiss()
        }
        // Granting an override may take longer than the legacy list toggle.
        // Every path gets a timeout so the card never waits forever.
        let stale = DispatchWorkItem { model.stale = true }
        staleWork = stale
        DispatchQueue.main.asyncAfter(
            deadline: .now() + PermissionGuideTiming.staleInterval(isAccessibility: kind == .accessibility,
                                                                   scoped: scoped),
            execute: stale)

        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? .zero
        let frame = NSRect(x: visible.maxX - size.width - 20,
                           y: visible.maxY - size.height - 20,
                           width: size.width, height: size.height)

        // Non-activating, so System Settings keeps focus while the card
        // floats above it; joins every Space so the trip back finds it.
        let panel = OverlayPanel(contentRect: frame,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: true)

        if kind == .accessibility {
            // Observe the full scope, not just isGranted: partial -> full is
            // also a real change while the card is still on screen.
            grantWatcher = Permissions.shared.$accessibilityScope
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] scope in
                    guard scope != .missing else { return }
                    model.partial = scope == .partial
                    model.granted = true
                    model.stale = false
                    self?.staleWork?.cancel()
                    // Granted is the end of the wait either way, so the fast
                    // polling this card asked for stops here, whether the card
                    // leaves or stays.
                    if let self { Permissions.shared.setActivePermissionSurface(self.pollingDemandID, visible: false) }
                    self?.scheduleDismiss()
                }
        } else {
            grantWatcher = Permissions.shared.$screenRecording
                .removeDuplicates()
                .filter { $0 }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    model.partial = false
                    model.granted = true
                    model.stale = false
                    self?.staleWork?.cancel()
                    if let self { Permissions.shared.setActivePermissionSurface(self.pollingDemandID, visible: false) }
                    // Screen Recording applies to a fresh process only, so the
                    // card stays with a Relaunch button instead of leaving.
                }
        }
    }

    /// The success beat stays on screen for a moment, then the card leaves.
    private func scheduleDismiss() {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func dismiss() {
        dismissWork?.cancel()
        dismissWork = nil
        staleWork?.cancel()
        staleWork = nil
        grantWatcher = nil
        panel?.orderOut(nil)
        panel = nil
        Permissions.shared.setActivePermissionSurface(pollingDemandID, visible: false)
    }
}

/// The card's mutable state: `granted` flips once when the grant arrives;
/// `stale` once the wait has gone on long enough that the usual cause is an
/// entry left by an earlier copy of the app.
private final class PermissionGuideModel: ObservableObject {
    @Published var granted = false
    @Published var partial = false
    @Published var stale = false
}

private struct PermissionGuideCard: View {
    let guide: PermissionGuideStrings
    let steps: [String]
    let permissionName: String
    let kind: PermissionKind
    @ObservedObject var model: PermissionGuideModel
    let onStartOver: () -> Void
    let onRelaunch: () -> Void
    let onClose: () -> Void

    private var scoped: Bool { kind == .accessibility && Permissions.supportsScopedAccess }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: kind == .accessibility
                        ? AccessibilityPermissionNaming.currentSymbolName
                        : "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(guide.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(permissionName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(guide.closeHelp)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(steps.indices, id: \.self) { index in
                    stepRow(index + 1, steps[index])
                }
            }

            HStack(spacing: 7) {
                if model.granted {
                    Image(systemName: model.partial ? "circle.lefthalf.filled" : "checkmark.circle.fill")
                        .foregroundStyle(model.partial ? .orange : .green)
                    Text(model.partial ? guide.partial : guide.granted)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.partial ? .orange : .green)
                    if kind == .screenRecording {
                        Spacer(minLength: 8)
                        Button(guide.relaunch, action: onRelaunch)
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                    Text(guide.waiting)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 2)

            if model.granted, model.partial {
                Text(guide.partialHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if scoped, !model.granted {
                Button(L10n.shared.s.permissionOpenSettings) { Permissions.shared.openAccessibilitySettings() }
                    .controlSize(.small)
            }
            if model.stale, !model.granted {
                VStack(alignment: .leading, spacing: 6) {
                    Text(scoped ? guide.overrideStaleHint : guide.staleHint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(guide.startOver, action: onStartOver)
                        .controlSize(.small)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
        )
        .animation(.easeOut(duration: 0.2), value: model.granted)
        .animation(.easeOut(duration: 0.2), value: model.partial)
        .animation(.easeOut(duration: 0.2), value: model.stale)
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.accentColor))
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
