// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct LiteLLMGatewaySettings: View {
    @AppStorage(DefaultsKey.notchAgentsLiteLLMGateway) private var configuration = ""
    @ObservedObject private var l10n = L10n.shared
    @State private var name = ""
    @State private var base = ""
    @State private var key = ""
    @State private var connection: Task<Void, Never>?
    private var testing: Bool { connection != nil }
    @State private var failed = false
    private var text: LiteLLMStrings { LiteLLMStrings.forLanguage(l10n.language) }

    var body: some View {
        DisclosureGroup("LiteLLM") {
            VStack(alignment: .leading, spacing: 8) {
                if configuration.isEmpty {
                    TextField(text.name, text: $name)
                    TextField("https://gateway.example.com", text: $base)
                        .accessibilityLabel("URL")
                    SecureField(text.key, text: $key)
                    Button(text.connect) {
                        guard let endpoint = LiteLLMGateway.endpoint(base: base) else { return }
                        let gateway = LiteLLMGateway(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                     endpoint: endpoint, key: key.trimmingCharacters(in: .whitespacesAndNewlines))
                        failed = false
                        connection = Task {
                            defer { if !Task.isCancelled { connection = nil } }
                            do {
                                let reading = try await gateway.fetch()
                                try Task.checkCancellation()
                                let id = try gateway.save()
                                LiteLLMBudgetCache.shared.store((gateway.name, reading), for: id)
                                configuration = id
                                key = ""
                                NotchService.shared.syncWithPreferences()
                            } catch { if !Task.isCancelled { failed = true } }
                        }
                    }
                    .disabled(testing || LiteLLMGateway.endpoint(base: base) == nil || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if testing { ProgressView().controlSize(.small) }
                } else {
                    Button(text.disconnect) {
                        do {
                            try LiteLLMGateway.remove(configuration)
                            LiteLLMBudgetCache.shared = LiteLLMBudgetCache()
                            configuration = ""
                            failed = false
                            NotchService.shared.syncWithPreferences()
                        } catch { failed = true }
                    }
                }
                if failed { Text(text.failure).font(.caption).foregroundStyle(.orange) }
            }
            .disabled(testing)
        }
        .onDisappear { cancelConnection() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
            if event.object is SettingsWindow { cancelConnection() }
        }
    }

    private func cancelConnection() {
        connection?.cancel()
        connection = nil
    }
}
