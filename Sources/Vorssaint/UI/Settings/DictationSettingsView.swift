// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The Dictation settings page: the switch and shortcut, the engine (Apple's
/// on-device recognizer or a downloaded Whisper model), the language, the
/// correction pass, sounds, the recording limit and the permissions it
/// needs. What each part shows is decided in `DictationSettingsSupport`; the
/// services behind it come through `DictationSettingsModel`.
struct DictationSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var controller = DictationController.shared
    @ObservedObject private var permissions = Permissions.shared
    @StateObject private var model: DictationSettingsModel

    @AppStorage(DefaultsKey.dictationEnabled) private var enabled = false
    @AppStorage(DefaultsKey.dictationEngine) private var engineRaw = DictationEngineKind.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationLanguage) private var languageRaw = DictationLanguage.automatic.storageValue
    @AppStorage(DefaultsKey.dictationCorrectionEnabled) private var correctionEnabled = true
    @AppStorage(DefaultsKey.dictationActivationMode) private var activationRaw =
        DictationActivationMode.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationPlaySounds) private var playsSounds = true
    @AppStorage(DefaultsKey.dictationMaxRecordingSeconds) private var maxSeconds =
        DictationPreferences.defaultMaxRecordingSeconds
    @State private var pendingDelete: WhisperModelDescriptor?

    init() {
        _model = StateObject(wrappedValue: .live())
    }

    init(model: DictationSettingsModel) {
        _model = StateObject(wrappedValue: model)
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var engine: DictationEngineKind { .sanitized(engineRaw) }
    private var language: DictationLanguage { DictationLanguage(storageValue: languageRaw) }
    private var activation: DictationActivationMode { .sanitized(activationRaw) }

    var body: some View {
        Form {
            generalSection
            engineSection
            if engine == .whisper {
                modelsSection
            }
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
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { descriptor in
            Button(strings.deleteButton, role: .destructive) { model.delete(descriptor.id) }
            Button(strings.cancelButton, role: .cancel) {}
        } message: { _ in
            Text(strings.deleteConfirmMessage)
        }
    }

    // MARK: Switch, shortcut and activation

    private var generalSection: some View {
        Section {
            caption(strings.pageCaption)
            Toggle(strings.enableTitle, isOn: $enabled)
                .onChange(of: enabled) { _, _ in
                    controller.syncWithPreferences()
                }
            ShortcutPreferenceRow(role: .dictation, isEnabled: enabled, label: strings.shortcutLabel) {
                controller.syncWithPreferences()
            }
            if enabled, controller.shortcutRegistrationFailed {
                Text(l10n.s.shortcutUnavailable)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.activationLabel, selection: activationBinding) {
                    Text(strings.activationHoldOrTap).tag(DictationActivationMode.holdOrTap)
                    Text(strings.activationHoldOnly).tag(DictationActivationMode.holdOnly)
                    Text(strings.activationTapOnly).tag(DictationActivationMode.tapOnly)
                }
                .pickerStyle(.segmented)
                caption(activationCaption)
            }
            .disabled(!enabled)
        }
    }

    private var activationCaption: String {
        switch activation {
        case .holdOrTap: return strings.activationHoldOrTapCaption
        case .holdOnly: return strings.activationHoldOnlyCaption
        case .tapOnly: return strings.activationTapOnlyCaption
        }
    }

    // MARK: Engine

    private var engineSection: some View {
        Section(strings.engineSectionTitle) {
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.engineLabel, selection: engineBinding) {
                    Text(strings.engineApple).tag(DictationEngineKind.apple)
                    Text(strings.engineWhisper).tag(DictationEngineKind.whisper)
                }
                .pickerStyle(.radioGroup)
                caption(engine == .apple ? strings.engineAppleCaption : strings.engineWhisperCaption)
            }
            if engine == .apple {
                appleStatusRow
            }
        }
        .disabled(!enabled)
    }

    private var appleStatusRow: some View {
        let status = model.appleStatus
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                appleStatusIcon(status)
                Text(strings.appleStatusLabel)
                Spacer()
                appleStatusTrailing(status)
            }
            if case .installing(let progress) = status {
                ProgressView(value: progress)
            }
            switch status {
            case .failed, .unsupported:
                Text(DictationSettingsSupport.appleStatusText(status, strings: strings, language: l10n.language))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            case .ready(let legacy):
                if legacy { caption(strings.appleLegacyCaption) }
            case .needsInstall, .installing:
                caption(strings.appleInstallCaption)
            case .checking:
                EmptyView()
            }
            if status.showsInstallButton {
                Button(DictationSettingsSupport.appleInstallTitle(status, strings: strings)) {
                    model.installAppleModel()
                }
                .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func appleStatusIcon(_ status: DictationAppleStatus) -> some View {
        switch status {
        case .ready:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .checking, .installing:
            Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
        case .needsInstall:
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
        case .failed, .unsupported:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private func appleStatusTrailing(_ status: DictationAppleStatus) -> some View {
        switch status {
        case .checking:
            ProgressView().controlSize(.small)
        case .ready:
            Text(strings.appleModelReady).font(.caption).foregroundStyle(.green)
        case .needsInstall:
            Text(strings.appleModelNeedsInstall).font(.caption).foregroundStyle(.secondary)
        case .installing:
            HStack(spacing: 8) {
                Text(DictationSettingsSupport.appleStatusText(status, strings: strings, language: l10n.language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button(strings.cancelButton) { model.cancelAppleInstall() }
                    .controlSize(.small)
            }
        case .failed, .unsupported:
            EmptyView()
        }
    }

    // MARK: Whisper models

    private var modelsSection: some View {
        Section(strings.modelsSectionTitle) {
            if let prompt = DictationSettingsSupport.whisperPromptText(model.whisperPrompt, strings: strings) {
                Label(prompt, systemImage: "arrow.down.circle")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.modelRows(language: language, strings: strings, appLanguage: l10n.language)) { row in
                modelRow(row)
            }
            caption(strings.modelsSourceCaption)
        }
        .disabled(!enabled)
    }

    private func modelRow(_ row: DictationModelRow) -> some View {
        let installed = row.status == .installed
        return HStack(alignment: .top, spacing: 10) {
            Button {
                model.select(row.id)
            } label: {
                Image(systemName: row.isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(row.isSelected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .disabled(!installed)
            .accessibilityLabel(row.isSelected ? strings.modelInUse : strings.modelUseButton)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(row.name).fontWeight(.medium)
                    DictationModelBadgeView(text: DictationSettingsSupport.badgeText(row.badge, strings: strings),
                                            badge: row.badge)
                    if row.isSelected {
                        Text(strings.modelInUse)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                Text(modelFacts(row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    DictationMeterView(title: strings.modelSpeedLabel, level: row.speedLevel)
                    DictationMeterView(title: strings.modelAccuracyLabel, level: row.accuracyLevel)
                }
                if let reason = row.reasonText {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(row.badge == .incompatible ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                modelStatusLine(row.status)
            }
            Spacer(minLength: 8)
            modelActions(row)
        }
        .padding(.vertical, 2)
    }

    private func modelFacts(_ row: DictationModelRow) -> String {
        var facts = [row.sizeText, row.memoryText, row.languagesText]
        if row.isCompressed { facts.append(strings.modelCompressed) }
        return facts.joined(separator: " · ")
    }

    @ViewBuilder
    private func modelStatusLine(_ status: DictationModelInstallStatus) -> some View {
        switch status {
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: DictationSettingsSupport.clampedFraction(progress))
                Text(String(format: strings.downloadingFormat,
                            DictationSettingsSupport.percentText(progress, language: l10n.language)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
            }
        case .verifying:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                caption(strings.verifyingDownload)
            }
        case .failed(let failure):
            Text(DictationSettingsSupport.downloadFailureText(failure, strings: strings))
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case .notInstalled, .installed:
            EmptyView()
        }
    }

    @ViewBuilder
    private func modelActions(_ row: DictationModelRow) -> some View {
        HStack(spacing: 6) {
            switch row.status {
            case .downloading, .verifying:
                Button(strings.cancelButton) { model.cancelDownload(row.id) }
            case .installed:
                if !row.isSelected {
                    Button(strings.modelUseButton) { model.select(row.id) }
                }
                Button {
                    pendingDelete = model.model(id: row.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help(strings.deleteButton)
                .accessibilityLabel(strings.deleteButton)
            case .notInstalled, .failed:
                Button(strings.downloadButton) { model.download(row.id) }
                    .disabled(!row.canDownload)
            }
        }
        .controlSize(.small)
    }

    // MARK: Language

    private var languageSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.languageLabel, selection: languageBinding) {
                    ForEach(DictationSettingsSupport.languageOptions(
                        engine: engine,
                        appleLocaleIdentifiers: model.appleLocaleIdentifiers,
                        current: language,
                        strings: strings,
                        language: l10n.language)) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
                if language.isAutomatic {
                    caption(engine == .apple ? strings.languageAutomaticAppleCaption
                                             : strings.languageAutomaticWhisperCaption)
                }
                if DictationSettingsSupport.languageNoteShowsEnglishOnly(engine: engine,
                                                                         selectedModel: model.selectedModel,
                                                                         language: language) {
                    Text(strings.languageEnglishOnlyNote)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(!enabled)
    }

    // MARK: Correction, sounds and length

    private var optionsSection: some View {
        let explanation = DictationSettingsSupport.correctorExplanation(model.correctorAvailability, strings: strings)
        let correctionUsable = explanation == nil
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.correctionToggle, isOn: correctionUsable ? correctionBinding : .constant(false))
                    .disabled(!correctionUsable)
                if let explanation {
                    caption(explanation)
                } else {
                    caption(strings.correctionCaption)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.soundsToggle, isOn: $playsSounds)
                    .onChange(of: playsSounds) { _, _ in controller.syncWithPreferences() }
                caption(strings.soundsCaption)
            }
            VStack(alignment: .leading, spacing: 4) {
                Picker(strings.maxDurationLabel, selection: maxSecondsBinding) {
                    ForEach(DictationSettingsSupport.maxDurationOptions(current: maxSeconds), id: \.self) { seconds in
                        Text(DictationSettingsSupport.durationText(seconds: seconds, language: l10n.language))
                            .tag(seconds)
                    }
                }
                .pickerStyle(.menu)
                caption(strings.maxDurationCaption)
            }
        }
        .disabled(!enabled)
    }

    // MARK: Permissions

    @ViewBuilder
    private var permissionsSection: some View {
        let needsMicrophone = permissions.microphone != .granted
        let needsAccessibility = !permissions.accessibility
        let needsSpeech = DictationSettingsSupport.showsSpeechPermission(engine: engine,
                                                                         status: model.speechPermission)
            && model.speechPermission != .authorized
        if enabled, needsMicrophone || needsAccessibility || needsSpeech {
            Section(l10n.s.permissionRequired) {
                caption(strings.permissionsCaption)
                if needsMicrophone {
                    PermissionRow(kind: .microphone)
                }
                if needsSpeech {
                    DictationSpeechPermissionRow(status: model.speechPermission,
                                                 name: strings.speechPermissionName,
                                                 caption: strings.speechPermissionCaption,
                                                 request: model.requestSpeechPermission)
                }
                if needsAccessibility {
                    PermissionRow(kind: .accessibility)
                }
            }
        }
    }

    // MARK: Bindings

    private var activationBinding: Binding<DictationActivationMode> {
        Binding(get: { activation }, set: { value in
            activationRaw = value.rawValue
            controller.syncWithPreferences()
        })
    }

    private var engineBinding: Binding<DictationEngineKind> {
        Binding(get: { engine }, set: { value in
            engineRaw = value.rawValue
            controller.syncWithPreferences()
            model.refresh(language: language)
        })
    }

    private var languageBinding: Binding<String> {
        Binding(get: { language.storageValue }, set: { value in
            languageRaw = DictationLanguage(storageValue: value).storageValue
            controller.syncWithPreferences()
            model.refreshApple(language: DictationLanguage(storageValue: value))
        })
    }

    private var correctionBinding: Binding<Bool> {
        Binding(get: { correctionEnabled }, set: { value in
            correctionEnabled = value
            controller.syncWithPreferences()
        })
    }

    private var maxSecondsBinding: Binding<Int> {
        Binding(get: {
            DictationSettingsSupport.maxDurationOptions(current: maxSeconds).contains(maxSeconds)
                ? maxSeconds : DictationPreferences.defaultMaxRecordingSeconds
        }, set: { value in
            maxSeconds = value
            controller.syncWithPreferences()
        })
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A model's verdict as a small colored capsule.
private struct DictationModelBadgeView: View {
    let text: String
    let badge: DictationModelBadge

    private var color: Color {
        switch badge {
        case .recommended: return .accentColor
        case .works: return .green
        case .slow: return .orange
        case .incompatible: return .secondary
        }
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// "Speed ●●●○○": a relative rating out of `DictationSettingsSupport.meterSteps`.
private struct DictationMeterView: View {
    let title: String
    let level: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(1...DictationSettingsSupport.meterSteps, id: \.self) { step in
                    Capsule()
                        .fill(step <= level ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(width: 9, height: 4)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(level)/\(DictationSettingsSupport.meterSteps)")
    }
}

/// The Speech Recognition permission, which `PermissionRow` does not cover:
/// only the Apple engine's older recognizer asks for it. Drawn the same way.
private struct DictationSpeechPermissionRow: View {
    @ObservedObject private var l10n = L10n.shared
    let status: DictationSpeechPermissionStatus
    let name: String
    let caption: String
    let request: () -> Void

    private var granted: Bool { status == .authorized || status == .notRequired }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(granted ? .green : .orange)
                Text(name)
                Spacer()
                Text(granted ? l10n.s.permissionGranted : l10n.s.permissionMissing)
                    .font(.caption)
                    .foregroundStyle(granted ? .green : .orange)
            }
            if !granted {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if status == .notDetermined {
                        Button(l10n.s.permissionRequest, action: request)
                    }
                    Button(l10n.s.permissionOpenSettings) {
                        if let url = URL(string:
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                .controlSize(.small)
            }
        }
    }
}
