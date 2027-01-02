// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct SecondDockView: View {
    @ObservedObject var service: SecondDockService
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(spacing: SecondDockSupport.spacing) {
            ForEach(service.items) { item in
                let name = Self.name(of: item.app.url)
                Button { service.open(item) } label: {
                    VStack(spacing: 2) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.app.url.path))
                            .resizable()
                            .frame(width: service.tileSize, height: service.tileSize)
                        Circle()
                            .fill(.primary.opacity(item.isRunning ? 0.7 : 0))
                            .frame(width: 4, height: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityValue(item.isRunning ? FeatureStrings.secondDock(l10n.language).running : "")
            }
        }
        .padding(.horizontal, SecondDockSupport.padding)
        .padding(.top, SecondDockSupport.padding)
        .padding(.bottom, 4)
        .background(HUDBackdrop(cornerRadius: 16))
        .fixedSize()
    }

    private static func name(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
