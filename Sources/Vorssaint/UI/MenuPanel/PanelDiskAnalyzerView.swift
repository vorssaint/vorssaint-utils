// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Disk Analyzer hosted in the Utilities section of the menu panel / island.
struct PanelDiskAnalyzerView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = DiskAnalyzerService.shared
    @Environment(\.notchPresentation) private var inNotch
    @Environment(\.diskAnalyzerIslandViewportHeight) private var islandViewportHeight

    var onClose: () -> Void

    private var strings: DiskAnalyzerFeatureStrings { FeatureStrings.diskAnalyzer(l10n.language) }

    private var showsResults: Bool {
        if case .ready = service.phase { return service.root != nil }
        return false
    }

    private var resultsBodyHeight: CGFloat {
        DiskAnalyzerSupport.islandResultsBodyHeight(forViewport: islandViewportHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            DiskAnalyzerWorkspaceView(compact: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // At least the intrinsic map + list; grows when the island opens taller
        // so the treemap uses the extra space. Scroll only if still too short.
        .frame(height: inNotch && showsResults ? resultsBodyHeight : nil, alignment: .top)
        .onAppear {
            PanelInteractionState.shared.viewKeepsPopoverOpen = true
            // Scan completion can land before this host exists, and island
            // growth recreates it — re-assert the tall results silhouette.
            if inNotch { service.syncIslandPresentation() }
        }
        .onChange(of: showsResults) { _, ready in
            guard inNotch, ready else { return }
            service.syncIslandPresentation()
        }
        .onDisappear {
            // Island growth recreates this view; only tear down when Utilities
            // actually closed the tool.
            guard !service.isPresentedInUtilities else { return }
            PanelInteractionState.shared.viewKeepsPopoverOpen = false
            if service.phase == .scanning {
                service.cancel()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(strings.pageTitle, systemImage: "square.grid.3x3.fill")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button {
                SettingsRouter.shared.page = .diskAnalyzer
                appDelegate()?.openSettingsWindow()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(l10n.s.menuSettings)
            .accessibilityLabel(l10n.s.menuSettings)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(l10n.s.uninstallerCancel)
        }
    }
}
