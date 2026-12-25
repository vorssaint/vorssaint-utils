// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Cloud speech provider and model pickers shown when Speech recognition is set to Cloud AI.
struct DictationCloudSpeechSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var cloudStore = CloudAIStore.shared
    @ObservedObject private var controller = DictationController.shared

    @AppStorage(DefaultsKey.dictationCloudSpeechProvider) private var providerRaw = CloudAIProvider.defaultSpeech.rawValue
    @AppStorage(DefaultsKey.dictationCloudSpeechModel) private var modelID = ""
    @AppStorage(DefaultsKey.dictationCloudCustomBaseURL) private var customBaseURL = ""

    private var strings: DictationCloudStrings { FeatureStrings.dictationCloud(l10n.language) }
    private var provider: CloudAIProvider { .sanitizedSpeech(providerRaw) }

    var body: some View {
        let isConfigured = CloudAIEndpoint.isConfigured(
            provider: provider,
            hasAPIKey: cloudStore.configuredProviders.contains(provider),
            customBaseURL: customBaseURL)
        VStack(alignment: .leading, spacing: 8) {
            Picker(strings.providerLabel, selection: Binding(
                get: { provider },
                set: { next in
                    providerRaw = next.rawValue
                    if !modelID.isEmpty, !next.speechModels.contains(modelID) {
                        modelID = ""
                    }
                    controller.syncWithPreferences()
                }
            )) {
                ForEach(CloudAIProvider.speechProviders) { option in
                    Text(DictationSettingsSupport.cloudProviderName(option, strings: strings)).tag(option)
                }
            }
            .pickerStyle(.menu)

            DictationCloudModelPicker(
                presets: provider.speechModels,
                defaultModel: provider.defaultSpeechModel ?? "",
                modelID: $modelID,
                strings: strings,
                onSync: { controller.syncWithPreferences() })

            if !isConfigured {
                Label(strings.configurePrompt, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Cloud language model provider and model pickers shown when Language model is set to Cloud AI.
struct DictationCloudCorrectorSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var cloudStore = CloudAIStore.shared
    @ObservedObject private var controller = DictationController.shared

    @AppStorage(DefaultsKey.dictationCloudCorrectorProvider) private var providerRaw = CloudAIProvider.defaultText.rawValue
    @AppStorage(DefaultsKey.dictationCloudCorrectorModel) private var modelID = ""
    @AppStorage(DefaultsKey.dictationCloudCustomBaseURL) private var customBaseURL = ""

    private var strings: DictationCloudStrings { FeatureStrings.dictationCloud(l10n.language) }
    private var provider: CloudAIProvider { .sanitized(providerRaw, default: .defaultText) }

    var body: some View {
        let isConfigured = CloudAIEndpoint.isConfigured(
            provider: provider,
            hasAPIKey: cloudStore.configuredProviders.contains(provider),
            customBaseURL: customBaseURL)
        VStack(alignment: .leading, spacing: 8) {
            Picker(strings.providerLabel, selection: Binding(
                get: { provider },
                set: { next in
                    providerRaw = next.rawValue
                    if !modelID.isEmpty, !next.textModels.contains(modelID) {
                        modelID = ""
                    }
                    controller.syncWithPreferences()
                }
            )) {
                ForEach(CloudAIProvider.allCases) { option in
                    Text(DictationSettingsSupport.cloudProviderName(option, strings: strings)).tag(option)
                }
            }
            .pickerStyle(.menu)

            DictationCloudModelPicker(
                presets: provider.textModels,
                defaultModel: provider.defaultTextModel,
                modelID: $modelID,
                strings: strings,
                onSync: { controller.syncWithPreferences() })

            if !isConfigured {
                Label(strings.configurePrompt, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Preset model menu with an inline Custom option so users can enter any newer model ID.
private struct DictationCloudModelPicker: View {
    static let customTag = "__vorssaint_custom_model__"

    let presets: [String]
    let defaultModel: String
    @Binding var modelID: String
    let strings: DictationCloudStrings
    let onSync: () -> Void

    @State private var usingCustom = false

    private var effectiveModel: String {
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultModel : trimmed
    }

    private var isCustomSelected: Bool {
        usingCustom || (!effectiveModel.isEmpty && !presets.contains(effectiveModel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(strings.modelLabel, selection: Binding(
                get: { isCustomSelected ? Self.customTag : effectiveModel },
                set: { choice in
                    if choice == Self.customTag {
                        usingCustom = true
                        if modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            modelID = defaultModel
                        }
                    } else {
                        usingCustom = false
                        modelID = choice == defaultModel ? "" : choice
                    }
                    onSync()
                }
            )) {
                ForEach(presets, id: \.self) { preset in
                    Text(preset).tag(preset)
                }
                Divider()
                Text(strings.customModelOption).tag(Self.customTag)
            }
            .pickerStyle(.menu)

            if isCustomSelected {
                TextField(strings.customModelPlaceholder, text: $modelID)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: modelID) { _, _ in onSync() }
            }
        }
        .onChange(of: presets) { _, next in
            if modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || next.contains(modelID) {
                usingCustom = false
            }
        }
    }
}

/// Shared Cloud AI connections list where API keys (stored in Keychain) and optional
/// OpenAI-compatible base URLs are managed and tested once for both speech and correction.
struct DictationCloudConnectionsSection: View {
    let isEnabled: Bool

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var cloudStore = CloudAIStore.shared

    private var strings: DictationCloudStrings { FeatureStrings.dictationCloud(l10n.language) }

    var body: some View {
        Section(strings.connectionsSectionTitle) {
            Text(strings.connectionsCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(CloudAIProvider.allCases) { provider in
                DictationCloudProviderRow(provider: provider, strings: strings)
            }
        }
        .disabled(!isEnabled)
    }
}

private struct DictationCloudProviderRow: View {
    enum TestState: Equatable {
        case idle
        case testing
        case succeeded
        case failed(String)
    }

    let provider: CloudAIProvider
    let strings: DictationCloudStrings

    @ObservedObject private var cloudStore = CloudAIStore.shared
    @ObservedObject private var controller = DictationController.shared
    @AppStorage(DefaultsKey.dictationCloudCustomBaseURL) private var customBaseURL = ""

    @State private var expanded = false
    @State private var keyInput = ""
    @State private var testState: TestState = .idle
    @State private var saveError: String?
    @State private var testTask: Task<Void, Never>?

    private var hasKey: Bool { cloudStore.configuredProviders.contains(provider) }

    private var isConfigured: Bool {
        CloudAIEndpoint.isConfigured(
            provider: provider,
            hasAPIKey: hasKey,
            customBaseURL: customBaseURL)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if provider == .custom {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(strings.baseURLLabel).font(.caption).foregroundStyle(.secondary)
                        TextField(strings.baseURLPlaceholder, text: $customBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: customBaseURL) { _, _ in
                                testState = .idle
                                controller.syncWithPreferences()
                            }
                        if !customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           CloudAIEndpoint.validatedCustomBaseURL(customBaseURL) == nil {
                            Text(strings.errorInvalidBaseURL)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(strings.baseURLCaption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(strings.apiKeyLabel).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SecureField(provider.apiKeyPlaceholder, text: $keyInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveKey() }
                        Button(strings.saveButton) { saveKey() }
                            .controlSize(.small)
                            .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if hasKey {
                            Button(strings.removeButton, role: .destructive) { removeKey() }
                                .controlSize(.small)
                        }
                    }
                    if hasKey {
                        Text(strings.apiKeySavedHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let saveError {
                        Text(saveError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Button { runConnectionTest() } label: {
                        Text(testState == .testing ? strings.testingConnection : strings.testConnectionButton)
                    }
                    .controlSize(.small)
                    .disabled(testState == .testing || !canTest)

                    switch testState {
                    case .idle:
                        EmptyView()
                    case .testing:
                        ProgressView().controlSize(.small)
                    case .succeeded:
                        Label(strings.connectionSucceeded, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    case .failed(let message):
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 2)
        } label: {
            HStack(spacing: 8) {
                Text(DictationSettingsSupport.cloudProviderName(provider, strings: strings))
                    .fontWeight(.medium)
                capabilitiesView
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Image(systemName: isConfigured ? "checkmark.circle.fill" : "circle")
                        .font(.caption)
                        .foregroundStyle(isConfigured ? .green : .secondary)
                    Text(isConfigured ? strings.statusConnected : strings.statusNotConfigured)
                        .font(.caption)
                        .foregroundStyle(isConfigured ? .green : .secondary)
                }
            }
        }
        .onDisappear {
            testTask?.cancel()
            testTask = nil
        }
    }

    private var canTest: Bool {
        guard CloudAIEndpoint.baseURL(for: provider, customBaseURL: customBaseURL) != nil else { return false }
        let draft = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !draft.isEmpty { return true }
        return isConfigured
    }

    private var capabilitiesView: some View {
        HStack(spacing: 4) {
            if provider.supportsSpeech {
                capabilityBadge(strings.capabilitySpeech)
            }
            if provider.supportsText {
                capabilityBadge(strings.capabilityText)
            }
        }
    }

    private func capabilityBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.secondary.opacity(0.14)))
    }

    private func saveKey() {
        let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try cloudStore.saveAPIKey(trimmed, for: provider)
            keyInput = ""
            saveError = nil
            testState = .idle
            controller.syncWithPreferences()
        } catch {
            saveError = strings.errorKeychainSaveFailed
        }
    }

    private func removeKey() {
        do {
            try cloudStore.removeAPIKey(for: provider)
            keyInput = ""
            saveError = nil
            testState = .idle
            controller.syncWithPreferences()
        } catch {
            saveError = strings.errorKeychainSaveFailed
        }
    }

    private func runConnectionTest() {
        testTask?.cancel()
        guard let baseURL = CloudAIEndpoint.baseURL(for: provider, customBaseURL: customBaseURL) else {
            testState = .failed(strings.errorInvalidBaseURL)
            return
        }
        let draft = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = draft.isEmpty ? cloudStore.apiKey(for: provider) : draft
        if CloudAIEndpoint.requiresAPIKey(for: provider, customBaseURL: customBaseURL),
           key?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            testState = .failed(strings.errorNotConfigured)
            return
        }
        testState = .testing
        let provider = self.provider
        let strings = self.strings
        testTask = Task {
            do {
                try await CloudAIClient.shared.testConnection(
                    provider: provider, baseURL: baseURL, apiKey: key)
                guard !Task.isCancelled else { return }
                testState = .succeeded
            } catch let error as CloudAIError {
                guard !Task.isCancelled else { return }
                testState = .failed(DictationSettingsSupport.cloudErrorText(error, strings: strings))
            } catch {
                guard !Task.isCancelled else { return }
                testState = .failed(strings.errorRequestFailed)
            }
        }
    }
}
