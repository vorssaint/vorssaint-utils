// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct OpenRouterBudgetSettings: View {
    @ObservedObject private var service = OpenRouterBudgetService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var key = ""

    var body: some View {
        let text = FeatureStrings.openRouterBudget(l10n.language)
        VStack(alignment: .leading, spacing: 8) {
            Text("OpenRouter").font(.subheadline.weight(.medium))
            Text(text.explanation).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if service.connected {
                Button(text.disconnect) { key = ""; service.disconnect() }
            } else {
                SecureField(text.apiKey, text: $key).textFieldStyle(.roundedBorder)
                    .onSubmit { connect() }
                HStack(spacing: 8) {
                    Button(text.connect) { connect() }
                        .disabled(key.isEmpty || service.checking || !service.isEnabled)
                    if service.connecting { ProgressView().controlSize(.small) }
                }
            }
            if let failure = service.failure {
                Text(text.error(failure)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: service.connected) { _, _ in key = "" }
        .onDisappear { key = ""; service.cancelConnection() }
    }

    private func connect() {
        guard service.isEnabled, !service.checking else { return }
        let candidate = key
        key = ""
        service.connect(candidate)
    }
}
