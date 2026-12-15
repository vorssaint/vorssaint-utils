// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct DictationSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var controller = DictationController.shared
    @ObservedObject private var permissions = Permissions.shared
    @StateObject private var model: DictationSettingsModel

    @AppStorage(DefaultsKey.dictationEnabled) private var enabled = false
    @AppStorage(DefaultsKey.dictationEngine) private var engineRaw = DictationEngineKind.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationLanguage) private var languageRaw = DictationLanguage.automatic.storageValue
    @AppStorage(DefaultsKey.dictationCorrectionEnabled) private var correctionEnabled = true
    @AppStorage(DefaultsKey.dictationActivationMode) private var activationRaw = DictationActivationMode.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationPlaySounds) private var playsSounds = true
    @AppStorage(DefaultsKey.dictationMaxRecordingSeconds) private var maxSeconds = DictationPreferences.defaultMaxRecordingSeconds
    @State private var pendingDelete: WhisperModelDescriptor?

    init(model: DictationSettingsModel? = nil) {
        _model = StateObject(wrappedValue: model ?? DictationSettingsModel(
            models: WhisperModelStore.shared, appleSpeech: AppleSpeechEngine.shared, corrector: FoundationModelsCorrector.shared))
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var engine: DictationEngineKind { .sanitized(engineRaw) }
    private var language: DictationLanguage { DictationLanguage(storageValue: languageRaw) }
    private var activation: DictationActivationMode { .sanitized(activationRaw) }

    var body: some View {
        Form {
            generalSection
            engineSection
            if engine == .whisper { modelsSection }
            languageSection
            optionsSection
            permissionsSection
        }
        .formStyle(.grouped)
        .onAppear { model.refresh(language: language) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh(language: language)
        }
        .confirmationDialog(
            pendingDelete.map { String(format: strings.deleteConfirmTitleFormat, $0.displayName) } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { descriptor in
            Button(strings.deleteButton, role: .destructive) { model.models?.delete(descriptor.id) }
            Button(strings.cancelButton, role: .cancel) {}
        } message: { _ in Text(strings.deleteConfirmMessage) }
    }

    private var generalSection: some View {
        let note = switch activation {
        case .holdOrTap: strings.activationHoldOrTapCaption
        case .holdOnly: strings.activationHoldOnlyCaption
        case .tapOnly: strings.activationTapOnlyCaption
        }
        return Section {
            caption(strings.pageCaption)
            Toggle(strings.enableTitle, isOn: $enabled).onChange(of: enabled) { _, _ in controller.syncWithPreferences() }
            ShortcutPreferenceRow(role: .dictation, isEnabled: enabled, label: strings.shortcutLabel) { controller.syncWithPreferences() }
            if enabled, controller.shortcutRegistrationFailed {
                Text(l10n.s.shortcutUnavailable).font(.caption).foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.activationLabel, selection: syncedBinding(get: { activation }, set: { activationRaw = $0.rawValue })) {
                    Text(strings.activationHoldOrTap).tag(DictationActivationMode.holdOrTap)
                    Text(strings.activationHoldOnly).tag(DictationActivationMode.holdOnly)
                    Text(strings.activationTapOnly).tag(DictationActivationMode.tapOnly)
                }
                .pickerStyle(.segmented)
                caption(note)
            }
            .disabled(!enabled)
        }
    }

    private var engineSection: some View {
        Section(strings.engineSectionTitle) {
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.engineLabel, selection: Binding(
                    get: { engine },
                    set: { engineRaw = $0.rawValue; controller.syncWithPreferences(); model.refresh(language: language) }
                )) {
                    Text(strings.engineApple).tag(DictationEngineKind.apple)
                    Text(strings.engineWhisper).tag(DictationEngineKind.whisper)
                }
                .pickerStyle(.radioGroup)
                caption(engine == .apple ? strings.engineAppleCaption : strings.engineWhisperCaption)
            }
            if engine == .apple { appleStatusRow }
        }
        .disabled(!enabled)
    }

    private var appleStatusRow: some View {
        let status = model.appleStatus
        let (symbol, color): (String, Color) = switch status {
        case .ready: ("checkmark.circle.fill", .green)
        case .checking, .installing: ("arrow.down.circle", .secondary)
        case .needsInstall: ("arrow.down.circle.fill", .accentColor)
        case .failed, .unsupported: ("exclamationmark.circle.fill", .orange)
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(strings.appleStatusLabel)
                Spacer()
                switch status {
                case .checking: ProgressView().controlSize(.small)
                case .ready: Text(strings.appleModelReady).font(.caption).foregroundStyle(.green)
                case .needsInstall: Text(strings.appleModelNeedsInstall).font(.caption).foregroundStyle(.secondary)
                case .installing:
                    HStack(spacing: 8) {
                        Text(DictationSettingsSupport.appleStatusText(status, strings: strings, language: l10n.language))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Button(strings.cancelButton) { model.appleSpeech?.cancelInstall() }.controlSize(.small)
                    }
                case .failed, .unsupported: EmptyView()
                }
            }
            if case .installing(let p) = status { ProgressView(value: p) }
            switch status {
            case .failed, .unsupported:
                Text(DictationSettingsSupport.appleStatusText(status, strings: strings, language: l10n.language))
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            case .ready(let legacy) where legacy: caption(strings.appleLegacyCaption)
            case .needsInstall, .installing: caption(strings.appleInstallCaption)
            default: EmptyView()
            }
            if status.showsInstallButton {
                Button(DictationSettingsSupport.appleInstallTitle(status, strings: strings)) { model.appleSpeech?.startInstall() }
                    .controlSize(.small)
            }
        }
    }

    private var modelsSection: some View {
        let store = model.models
        let catalog = store?.catalog ?? []
        let compatMap = store?.compatibilities(language: language) ?? [:]
        let worstSpeed = catalog.map(\.speedRank).max() ?? 1
        let worstAccuracy = catalog.map(\.accuracyRank).max() ?? 1
        return Section(strings.modelsSectionTitle) {
            if let prompt = DictationSettingsSupport.whisperPromptText(model.whisperPrompt, strings: strings) {
                Label(prompt, systemImage: "arrow.down.circle")
                    .font(.callout).foregroundStyle(Color.accentColor).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(catalog) { descriptor in
                modelRow(descriptor, state: store?.state(for: descriptor.id) ?? .notInstalled,
                         compat: compatMap[descriptor.id], selectedID: store?.selectedModelID,
                         worstSpeed: worstSpeed, worstAccuracy: worstAccuracy)
            }
            caption(strings.modelsSourceCaption)
        }
        .disabled(!enabled)
    }

    private func modelRow(_ descriptor: WhisperModelDescriptor, state: WhisperModelInstallState,
                          compat: WhisperModelCompatibility?, selectedID: String?,
                          worstSpeed: Int, worstAccuracy: Int) -> some View {
        let onDisk = state == .installed, isSelected = onDisk && selectedID == descriptor.id
        let canDownload = !onDisk && !state.isBusy && (compat?.canRun ?? true)
        let facts = [
            String(format: strings.modelSizeFormat, DictationSettingsSupport.fileSizeText(descriptor.sizeBytes)),
            String(format: strings.modelMemoryFormat, DictationSettingsSupport.fileSizeText(descriptor.requiredMemoryBytes)),
            descriptor.isMultilingual ? strings.modelMultilingual : strings.modelEnglishOnly,
            descriptor.quantization != .none ? strings.modelCompressed : nil,
        ].compactMap { $0 }.joined(separator: " · ")
        let badgeColor: Color = switch compat {
        case .recommended: .accentColor; case .slow: .orange; case .incompatible: .secondary; default: .green
        }
        return HStack(alignment: .top, spacing: 10) {
            Button { model.models?.select(descriptor.id) } label: {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .buttonStyle(.borderless).disabled(!onDisk)
            .accessibilityLabel(isSelected ? strings.modelInUse : strings.modelUseButton)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(descriptor.displayName).fontWeight(.medium)
                    Text(DictationSettingsSupport.compatibilityBadgeText(compat, strings: strings))
                        .font(.caption2.weight(.semibold)).foregroundStyle(badgeColor)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(badgeColor.opacity(0.14)))
                    if isSelected { Text(strings.modelInUse).font(.caption).foregroundStyle(.green) }
                }
                caption(facts)
                HStack(spacing: 14) {
                    meterView(strings.modelSpeedLabel, DictationSettingsSupport.meterLevel(rank: descriptor.speedRank, worstRank: worstSpeed))
                    meterView(strings.modelAccuracyLabel, DictationSettingsSupport.meterLevel(rank: descriptor.accuracyRank, worstRank: worstAccuracy))
                }
                if let reason = DictationSettingsSupport.compatibilityReasonText(compat, strings: strings) {
                    Text(reason).font(.caption)
                        .foregroundStyle(compat?.canRun == false ? Color.orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch state {
                case .downloading:
                    HStack(spacing: 8) {
                        ProgressView(value: state.fraction)
                        Text(String(format: strings.downloadingFormat, DictationSettingsSupport.percentText(state.fraction, language: l10n.language)))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                    }
                case .verifying: HStack(spacing: 8) { ProgressView().controlSize(.small); caption(strings.verifyingDownload) }
                case .failed(let err):
                    Text(DictationSettingsSupport.storeErrorText(err, strings: strings))
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                case .notInstalled, .installed: EmptyView()
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                switch state {
                case .downloading, .verifying: Button(strings.cancelButton) { model.models?.cancelDownload(descriptor.id) }
                case .installed:
                    if !isSelected { Button(strings.modelUseButton) { model.models?.select(descriptor.id) } }
                    Button { pendingDelete = descriptor } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help(strings.deleteButton).accessibilityLabel(strings.deleteButton)
                case .notInstalled, .failed:
                    Button(strings.downloadButton) { model.models?.download(descriptor.id) }.disabled(!canDownload)
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    private func meterView(_ title: String, _ level: Int) -> some View {
        HStack(spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(1...DictationSettingsSupport.meterSteps, id: \.self) { step in
                    Capsule().fill(step <= level ? Color.accentColor : .secondary.opacity(0.25)).frame(width: 9, height: 4)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue("\(level)/\(DictationSettingsSupport.meterSteps)")
    }

    private var languageSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.languageLabel, selection: Binding(
                    get: { language.storageValue },
                    set: {
                        let next = DictationLanguage(storageValue: $0)
                        languageRaw = next.storageValue; controller.syncWithPreferences(); model.refreshApple(language: next)
                    }
                )) {
                    ForEach(DictationSettingsSupport.languageOptions(
                        engine: engine, appleLocaleIdentifiers: model.appleLocaleIdentifiers,
                        current: language, strings: strings, language: l10n.language)) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
                if language.isAutomatic {
                    caption(engine == .apple ? strings.languageAutomaticAppleCaption : strings.languageAutomaticWhisperCaption)
                }
                if DictationSettingsSupport.languageNoteShowsEnglishOnly(engine: engine, selectedModel: model.models?.selectedModel, language: language) {
                    Text(strings.languageEnglishOnlyNote).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(!enabled)
    }

    private var optionsSection: some View {
        let explanation = DictationSettingsSupport.correctorExplanation(model.correctorAvailability, strings: strings)
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.correctionToggle, isOn: explanation == nil ? syncedBinding(get: { correctionEnabled }, set: { correctionEnabled = $0 }) : .constant(false))
                    .disabled(explanation != nil)
                caption(explanation ?? strings.correctionCaption)
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.soundsToggle, isOn: $playsSounds).onChange(of: playsSounds) { _, _ in controller.syncWithPreferences() }
                caption(strings.soundsCaption)
            }
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.maxDurationLabel, selection: syncedBinding(
                    get: { DictationPreferences.sanitizedMaxRecordingSeconds(maxSeconds) }, set: { maxSeconds = $0 }
                )) {
                    ForEach(DictationSettingsSupport.maxDurationOptions(current: maxSeconds), id: \.self) { seconds in
                        Text(DictationSettingsSupport.durationText(seconds: seconds, language: l10n.language)).tag(seconds)
                    }
                }
                .pickerStyle(.menu)
                caption(strings.maxDurationCaption)
            }
        }
        .disabled(!enabled)
    }

    @ViewBuilder
    private var permissionsSection: some View {
        let needsMic = permissions.microphone != .granted, needsAx = !permissions.accessibility
        let speechStatus = engine == .apple ? model.speechPermission : nil
        let needsSpeech = speechStatus != nil && speechStatus != .granted
        if enabled, needsMic || needsAx || needsSpeech {
            Section(l10n.s.permissionRequired) {
                caption(strings.permissionsCaption)
                if needsMic { PermissionRow(kind: .microphone) }
                if needsSpeech, let status = speechStatus { speechPermissionRow(status) }
                if needsAx { PermissionRow(kind: .accessibility) }
            }
        }
    }

    private func speechPermissionRow(_ status: DictationAuthorization) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                Text(strings.speechPermissionName); Spacer()
                Text(l10n.s.permissionMissing).font(.caption).foregroundStyle(.orange)
            }
            caption(strings.speechPermissionCaption)
            HStack(spacing: 8) {
                if status == .undetermined { Button(l10n.s.permissionRequest) { model.requestSpeechPermission() } }
                Button(l10n.s.permissionOpenSettings) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .controlSize(.small)
        }
    }

    private func syncedBinding<T>(get: @escaping () -> T, set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: get, set: { set($0); controller.syncWithPreferences() })
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
