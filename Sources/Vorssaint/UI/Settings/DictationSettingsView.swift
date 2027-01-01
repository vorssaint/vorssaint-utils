// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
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
    @AppStorage(DefaultsKey.dictationCorrector) private var correctorRaw = DictationCorrectorKind.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationCorrectionPrompt) private var correctionGuide = ""
    @AppStorage(DefaultsKey.dictationLiveTranscription) private var liveTranscription = false
    @AppStorage(DefaultsKey.dictationSpeechKeepLoaded) private var speechKeepLoadedRaw = DictationKeepLoaded.speechDefault.rawValue
    @AppStorage(DefaultsKey.dictationCorrectorKeepLoaded) private var correctorKeepLoadedRaw = DictationKeepLoaded.correctorDefault.rawValue
    @AppStorage(DefaultsKey.dictationActivationMode) private var activationRaw = DictationActivationMode.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationMicrophone) private var microphoneUID = ""
    @State private var microphones: [DictationMicrophone.Device] = []
    @State private var editingEmptyGuide = false
    @State private var microphoneTesting = false
    @State private var transcriptionTesting = false
    @State private var choosingLanguages = false
    @State private var modelQuery = ""
    @State private var modelFilterLanguagesOverride: [String]?
    @State private var modelSort: WhisperModelSort = .recommended
    @State private var modelDownloadedOnly = false
    @State private var modelVendor: DictationModelVendor?
    @State private var modelRowHeights: [String: CGFloat] = [:]
    @AppStorage(DefaultsKey.dictationHUDPosition) private var hudPositionRaw = DictationHUDPosition.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationSoundTheme) private var soundThemeRaw = DictationSoundTheme.defaultValue.rawValue
    @AppStorage(DefaultsKey.dictationCloudSpeechProvider) private var cloudSpeechProviderRaw = CloudAIProvider.defaultSpeech.rawValue
    @AppStorage(DefaultsKey.dictationCloudSpeechModel) private var cloudSpeechModel = ""
    @AppStorage(DefaultsKey.dictationCloudCustomBaseURL) private var cloudCustomBaseURL = ""
    @State private var pendingDelete: WhisperModelDescriptor?

    init(model: DictationSettingsModel? = nil) {
        _model = StateObject(wrappedValue: model ?? DictationSettingsModel(
            models: WhisperModelStore.shared, appleSpeech: AppleSpeechEngine.shared, corrector: FoundationModelsCorrector.shared))
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var cloudStrings: DictationCloudStrings { FeatureStrings.dictationCloud(l10n.language) }
    private var engine: DictationEngineKind { .sanitized(engineRaw) }
    private var languages: [DictationLanguage] { [DictationLanguage](storageValue: languageRaw) }
    /// The primary language, which Apple speech uses.
    private var language: DictationLanguage { languages.first ?? .automatic }
    private var activation: DictationActivationMode { .sanitized(activationRaw) }

    var body: some View {
        Form {
            generalSection
            languageSection
            engineSection
            languageModelSection
            DictationCloudConnectionsSection(isEnabled: enabled)
            if correctionEnabled { correctionPromptSection }
            permissionsSection
        }
        .formStyle(.grouped)
        .onAppear {
            CloudAIStore.shared.refresh()
            model.refresh(language: language)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            CloudAIStore.shared.refresh()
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
                    Text(strings.activationHoldOnly).tag(DictationActivationMode.holdOnly)
                    Text(strings.activationTapOnly).tag(DictationActivationMode.tapOnly)
                }
                .pickerStyle(.segmented)
                caption(note)
            }
            .disabled(!enabled)
            Picker(strings.microphoneLabel, selection: $microphoneUID) {
                Text(strings.microphoneSystemDefault).tag("")
                ForEach(microphones) { Text($0.name).tag($0.id) }
                if !microphoneUID.isEmpty, !microphones.contains(where: { $0.id == microphoneUID }) {
                    Text(strings.microphoneDisconnected).tag(microphoneUID)
                }
            }
            .pickerStyle(.menu)
            .disabled(!enabled)
            .onAppear { microphones = DictationMicrophone.available() }
            .onReceive(NotificationCenter.default.publisher(for: .AVCaptureDeviceWasConnected)) { _ in microphones = DictationMicrophone.available() }
            .onReceive(NotificationCenter.default.publisher(for: .AVCaptureDeviceWasDisconnected)) { _ in microphones = DictationMicrophone.available() }
            DictationMicrophoneTestRow(microphoneUID: microphoneUID, isEnabled: enabled && !controller.phase.isBusy,
                                       active: $microphoneTesting) {
                microphones = DictationMicrophone.available()
            }
            .disabled(transcriptionTesting)
            Group {
                Picker(strings.hudPositionLabel, selection: syncedBinding(
                    get: { DictationHUDPosition.sanitized(hudPositionRaw) }, set: { hudPositionRaw = $0.rawValue }
                )) {
                    ForEach(DictationHUDPosition.allCases, id: \.self) { position in
                        Text(strings.hudPositionName(for: position)).tag(position)
                    }
                }
                .pickerStyle(.menu)
                VStack(alignment: .leading, spacing: 4) {
                    Picker(strings.soundsLabel, selection: syncedBinding(
                        get: { DictationSoundTheme.sanitized(soundThemeRaw) },
                        set: { soundThemeRaw = $0.rawValue; DictationController.playSound(.start, theme: $0) }
                    )) {
                        ForEach(DictationSoundTheme.allCases, id: \.self) { Text(strings.soundThemeName(for: $0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    caption(strings.soundsCaption)
                }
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
                    Text(cloudStrings.engineCloud).tag(DictationEngineKind.cloud)
                }
                .pickerStyle(.radioGroup)
                caption(engineCaption)
            }
            if engine == .apple { appleStatusRow }
            if engine == .cloud { DictationCloudSpeechSettings() }
            liveTranscriptionRow
            if engine == .whisper {
                keepLoadedRow(selection: syncedBinding(
                    get: { DictationKeepLoaded.sanitized(speechKeepLoadedRaw, default: .speechDefault) },
                    set: { speechKeepLoadedRaw = $0.rawValue }))
            }
            DictationTranscriptionTestRow(engine: engine, isEnabled: enabled && !controller.phase.isBusy,
                                          active: $transcriptionTesting)
                .disabled(microphoneTesting)
                .id([microphoneUID, languageRaw,
                     engine == .whisper ? model.models?.selectedModelID ?? "" : "",
                     engine == .cloud ? "\(cloudSpeechProviderRaw)|\(cloudSpeechModel)|\(cloudCustomBaseURL)" : ""])
            if engine == .whisper { modelsSection }
        }
        .disabled(!enabled)
    }

    private var engineCaption: String {
        switch engine {
        case .apple: return strings.engineAppleCaption
        case .whisper: return strings.engineWhisperCaption
        case .cloud: return cloudStrings.engineCloudCaption
        }
    }

    private func keepLoadedRow(selection: Binding<DictationKeepLoaded>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(strings.keepLoadedLabel, selection: selection) {
                ForEach(DictationKeepLoaded.allCases, id: \.self) {
                    Text(DictationSettingsSupport.keepLoadedText($0, language: l10n.language)).tag($0)
                }
            }
            .pickerStyle(.menu)
            caption(selection.wrappedValue == .never ? strings.keepLoadedNeverCaption : strings.keepLoadedCaption)
        }
    }

    /// Apple always streams; a local model only when it's marked Live.
    private var liveTranscriptionRow: some View {
        let note = DictationSettingsSupport.liveTranscriptionNote(
            engine: engine, selectedModel: model.models?.selectedModel, strings: strings, cloud: cloudStrings)
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(strings.liveTranscriptionToggle, isOn: note == nil
                   ? syncedBinding(get: { liveTranscription }, set: { liveTranscription = $0 }) : .constant(false))
                .disabled(note != nil)
            if let note {
                Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                caption(strings.liveTranscriptionCaption)
            }
        }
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
        let supportedCatalogLanguages = WhisperModelCatalog.languageIdentities(in: catalog)
        let orderedCatalogLanguages = DictationSettingsSupport.orderCatalogLanguages(
            supportedCatalogLanguages, dictationLanguages: languages, language: l10n.language)
        let defaultFilterLanguages = languages.compactMap(WhisperModelCatalog.languageIdentity)
            .reduce(into: [String]()) { if supportedCatalogLanguages.contains($1), !$0.contains($1) { $0.append($1) } }
        let activeFilterLanguages = modelFilterLanguagesOverride ?? defaultFilterLanguages
        let activeDictationLanguages = activeFilterLanguages.map { DictationLanguage(identifier: $0) }
        let accuracyLanguage = DictationSettingsSupport.accuracyLanguage(
            filterLanguages: activeFilterLanguages, dictationLanguages: languages)
        let verdicts = store?.compatibilities(languages: activeDictationLanguages) ?? [:]
        let orderedForBadge = WhisperModelCatalog.ordered(
            catalog.filter { activeFilterLanguages.allSatisfy($0.languages.contains) },
            languages: activeDictationLanguages,
            compatibilities: verdicts) { store?.benchmark(for: $0) }
        let compatMap = WhisperModelCatalog.recommendingFirst(orderedForBadge, compatibilities: verdicts)
        let matches = DictationSettingsSupport.filterAndSortModels(
            catalog,
            search: modelQuery,
            filterLanguages: activeFilterLanguages,
            vendor: modelVendor,
            downloadedOnly: modelDownloadedOnly,
            sort: modelSort,
            accuracyLanguage: accuracyLanguage,
            selectedID: store?.selectedModelID,
            state: { store?.state(for: $0) ?? .notInstalled },
            compatibilities: verdicts,
            benchmark: { store?.benchmark(for: $0) },
            appLanguage: l10n.language)
        // T3 keeps the active model reachable even when a search or language filter hides it.
        let shown = DictationSettingsSupport.includingActiveModel(matches,
            active: store?.selectedModelIsInstalled == true ? store?.selectedModel : nil)
        let gradedLanguages = activeFilterLanguages.isEmpty
            ? (languages.isEmpty ? ["en"] : languages.compactMap(WhisperModelCatalog.languageIdentity))
            : activeFilterLanguages
        return Group {
            Text(strings.modelsSectionTitle).font(.headline)
            if let prompt = DictationSettingsSupport.whisperPromptText(model.whisperPrompt, strings: strings) {
                Label(prompt, systemImage: "arrow.down.circle")
                    .font(.callout).foregroundStyle(Color.accentColor).fixedSize(horizontal: false, vertical: true)
            }
            if !activeDictationLanguages.isEmpty {
                caption(String(format: strings.modelsRecommendedForFormat,
                               DictationSettingsSupport.languagesText(activeDictationLanguages, language: l10n.language)))
            }
            DictationModelCatalogToolbar(
                search: $modelQuery,
                languages: orderedCatalogLanguages,
                selectedLanguages: activeFilterLanguages,
                onSelectLanguages: { modelFilterLanguagesOverride = $0 },
                vendors: DictationSettingsSupport.vendorChoices(catalog.map(WhisperModelCatalog.vendor(of:)), strings: strings),
                vendor: $modelVendor,
                sort: $modelSort,
                accuracyLanguage: accuracyLanguage,
                downloadedOnly: $modelDownloadedOnly,
                strings: strings,
                appLanguage: l10n.language
            )
            if matches.isEmpty {
                Text(strings.modelNoMatches)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            if !shown.isEmpty {
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, descriptor in
                            if index > 0 { Divider() }
                            modelRow(descriptor, state: store?.state(for: descriptor.id) ?? .notInstalled,
                                     compat: compatMap[descriptor.id], selectedID: store?.selectedModelID,
                                     benchmark: store?.benchmark(for: descriptor),
                                     gradedLanguages: gradedLanguages)
                                .padding(.vertical, 6)
                                .background(GeometryReader { proxy in
                                    Color.clear.preference(key: ModelRowHeightsKey.self, value: [descriptor.id: proxy.size.height])
                                })
                        }
                    }
                    .padding(.trailing, shown.count > Self.visibleModelRows ? 12 : 0)
                    .containsScroll()
                }
                .frame(height: modelListHeight(shown))
                // The grouped form adds 10 pt above the list, on top of the row padding.
                .padding(.top, -10)
                .onPreferenceChange(ModelRowHeightsKey.self) { modelRowHeights.merge($0) { $1 } }
            }
            caption(strings.modelsSourceCaption)
            if store?.benchmarks.isEmpty == false { caption(strings.modelBenchmarksCaption) }
        }
        .disabled(!enabled)
        .onAppear { store?.loadBenchmarks() }
    }

    private static let visibleModelRows = 6

    /// Tall enough for the first six rows; the rest scroll.
    private func modelListHeight(_ shown: [WhisperModelDescriptor]) -> CGFloat {
        let visible = shown.prefix(Self.visibleModelRows)
        let rows = visible.reduce(CGFloat(0)) { $0 + (modelRowHeights[$1.id] ?? 56) }
        return rows + CGFloat(max(visible.count - 1, 0))
    }

    private func modelRow(_ descriptor: WhisperModelDescriptor, state: WhisperModelInstallState,
                          compat: WhisperModelCompatibility?, selectedID: String?,
                          benchmark: WhisperBenchmark?,
                          gradedLanguages: [String]) -> some View {
        let onDisk = state == .installed, isSelected = onDisk && selectedID == descriptor.id
        let canDownload = !onDisk && !state.isBusy && (compat?.canRun ?? true)
        let badgeColor: Color = switch compat {
        case .recommended: .accentColor; case .slow: .orange; case .incompatible: .secondary; default: .green
        }
        return HStack(alignment: .top, spacing: 10) {
            if onDisk {
                Button { model.models?.select(descriptor.id) } label: {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isSelected ? strings.modelInUse : strings.modelUseButton)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(descriptor.displayName).fontWeight(.medium)
                    DictationVendorLabel(vendor: WhisperModelCatalog.vendor(of: descriptor), strings: strings)
                    Text(DictationSettingsSupport.compatibilityBadgeText(compat, strings: strings))
                        .font(.caption2.weight(.semibold)).foregroundStyle(badgeColor)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(badgeColor.opacity(0.14)))
                    if descriptor.supportsStreaming {
                        Label(strings.modelLiveBadge, systemImage: "waveform")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().strokeBorder(Color.secondary.opacity(0.4)))
                    }
                    if isSelected { Text(strings.modelInUse).font(.caption).foregroundStyle(.green) }
                }
                statsLine(descriptor, benchmark: benchmark, gradedLanguages: gradedLanguages)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let note = DictationSettingsSupport.unsupportedLanguagesText(descriptor, languages: languages, strings: strings, language: l10n.language) {
                    Text(note).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if let reason = DictationSettingsSupport.compatibilityReasonText(compat, strings: strings, language: l10n.language) {
                    Text(reason).font(.caption)
                        .foregroundStyle(compat?.canRun == false ? Color.orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch state {
                case .verifying: HStack(spacing: 8) { ProgressView().controlSize(.small); caption(strings.verifyingDownload) }
                case .failed(let err):
                    Text(DictationSettingsSupport.storeErrorText(err, strings: strings))
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                case .notInstalled, .installed, .downloading: EmptyView()
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                switch state {
                case .downloading:
                    DictationDownloadProgress(
                        fraction: state.fraction,
                        remaining: model.models?.remainingSeconds(for: descriptor.id),
                        language: l10n.language,
                        cancel: { model.models?.cancelDownload(descriptor.id) }
                    )
                case .verifying: ProgressView().controlSize(.small)
                case .installed:
                    if !isSelected { Button(strings.modelUseButton) { model.models?.select(descriptor.id) } }
                    Button { pendingDelete = descriptor } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help(strings.deleteButton).accessibilityLabel(strings.deleteButton)
                case .notInstalled, .failed:
                    Button { model.models?.download(descriptor.id) } label: { Image(systemName: "arrow.down.circle").font(.title3).foregroundStyle(.primary) }
                        .buttonStyle(.plain).disabled(!canDownload)
                        .help(strings.downloadButton).accessibilityLabel(strings.downloadButton)
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    /// "Spanish A (3.8% error) · 7.34 s / 30 s · 🌐 99 · 1.5 GB", like T3 Code's model list: the grade
    /// for each filtered/selected language (English when automatic), then speed, languages and size.
    private func statsLine(_ descriptor: WhisperModelDescriptor, benchmark: WhisperBenchmark?,
                           gradedLanguages: [String]) -> Text {
        let graded = (gradedLanguages.isEmpty ? ["en"] : gradedLanguages).compactMap { code in
            benchmark?.errorPercent[code].map { (code, $0) }
        }
        var parts = graded.map { code, error in
            Text(DictationSettingsSupport.languageName(code, language: l10n.language) + " ")
                + Text(WhisperBenchmarks.grade(errorPercent: error)).bold().foregroundStyle(.primary)
                + Text(" (" + String(format: strings.modelErrorFormat, error.formatted(.number.precision(.fractionLength(0...2))) + "%") + ")")
        }
        if let seconds = benchmark?.secondsPer30s {
            parts.append(Text(seconds.formatted(.number.precision(.fractionLength(2))) + " s").bold().foregroundStyle(.primary) + Text(" / 30 s"))
        }
        let langCount = benchmark?.languageCount ?? descriptor.languages.count
        if langCount > 1 { parts.append(Text(Image(systemName: "globe")) + Text(" \(langCount)")) }
        parts.append(Text(DictationSettingsSupport.fileSizeText(descriptor.sizeBytes)))
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(" · ") + $1 }
    }

    private var languageSection: some View {
        let options = DictationSettingsSupport.languageOptions(
            engine: engine, appleLocaleIdentifiers: model.appleLocaleIdentifiers, selected: languages, language: l10n.language)
        return Section(strings.languagesLabel) {
            if languages.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(strings.languageAutomatic)
                    caption(engine == .apple ? strings.languageAutomaticAppleCaption : strings.languageAutomaticWhisperCaption)
                }
            } else {
                DictationLanguageOrder(languages: languages, strings: strings, language: l10n.language,
                                       removeLabel: l10n.s.actionRemove, onChange: setLanguages)
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { choosingLanguages.toggle() } label: {
                    Label(strings.addLanguageButton, systemImage: "plus")
                }
                .controlSize(.small)
                .popover(isPresented: $choosingLanguages, arrowEdge: .bottom) {
                    DictationLanguagePopover(languages: options.map(\.id), selectedLanguages: languages.map(\.storageValue),
                                              resetLabel: strings.languageAutomatic, strings: strings,
                                              appLanguage: l10n.language) { ids in
                        setLanguages(ids.map { DictationLanguage(identifier: $0) })
                    }
                }
                if languages.count > 1 {
                    caption(strings.languageOrderHint)
                    caption(engine == .apple ? strings.appleMultipleCaption : strings.whisperMultipleCaption)
                }
                if DictationSettingsSupport.languageNoteShowsEnglishOnly(engine: engine, selectedModel: model.models?.selectedModel, languages: languages) {
                    Text(strings.languageEnglishOnlyNote).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            DictationVocabularyRows()
        }
        .disabled(!enabled)
    }

    private func setLanguages(_ next: [DictationLanguage]) {
        languageRaw = next.storageValue
        modelFilterLanguagesOverride = nil
        controller.syncWithPreferences()
        model.refreshApple(language: next.first ?? .automatic)
    }

    private var languageModelSection: some View {
        let corrector = DictationCorrectorKind.sanitized(correctorRaw)
        let explanation = DictationSettingsSupport.correctorExplanation(
            model.correctorAvailability, strings: strings, cloud: cloudStrings)
        return Section(strings.languageModelSectionTitle) {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.correctionToggle, isOn: syncedBinding(get: { correctionEnabled }, set: { correctionEnabled = $0 }))
                caption(strings.correctionCaption)
            }
            if correctionEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(strings.engineLabel, selection: syncedBinding(
                        get: { corrector }, set: { correctorRaw = $0.rawValue }
                    )) {
                        Text(strings.correctorAppleIntelligence).tag(DictationCorrectorKind.appleIntelligence)
                        Text(strings.correctorLocal).tag(DictationCorrectorKind.local)
                        Text(cloudStrings.correctorCloud).tag(DictationCorrectorKind.cloud)
                    }
                    .pickerStyle(.radioGroup)
                    if corrector == .appleIntelligence, let explanation {
                        Text(explanation).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    } else {
                        caption(correctorCaption(for: corrector))
                    }
                }
                if corrector == .local {
                    keepLoadedRow(selection: syncedBinding(
                        get: { DictationKeepLoaded.sanitized(correctorKeepLoadedRaw, default: .correctorDefault) },
                        set: { correctorKeepLoadedRaw = $0.rawValue }))
                    DictationLanguageModelList()
                } else if corrector == .cloud {
                    DictationCloudCorrectorSettings()
                }
            }
        }
        .disabled(!enabled)
    }

    private func correctorCaption(for corrector: DictationCorrectorKind) -> String {
        switch corrector {
        case .appleIntelligence: return strings.correctorAppleCaption
        case .local: return strings.correctorLocalCaption
        case .cloud: return cloudStrings.correctorCloudCaption
        }
    }

    private var correctionPromptSection: some View {
        Section(strings.correctionPromptTitle) {
            TextEditor(text: Binding(
                get: { correctionGuide.isEmpty && !editingEmptyGuide ? DictationCorrectionPrompt.defaultGuide : correctionGuide },
                set: {
                    editingEmptyGuide = $0.isEmpty
                    correctionGuide = $0 == DictationCorrectionPrompt.defaultGuide ? "" : $0
                }
            ))
            .font(.callout)
            .frame(minHeight: 220)
            .onDisappear { editingEmptyGuide = false }
            HStack(alignment: .top) {
                caption(strings.correctionPromptCaption)
                Spacer()
                Button(strings.correctionPromptReset) {
                    editingEmptyGuide = false
                    correctionGuide = ""
                }
                .disabled(correctionGuide.isEmpty && !editingEmptyGuide)
            }
        }
        .disabled(!enabled)
    }

    @ViewBuilder
    private var permissionsSection: some View {
        let needsMic = permissions.microphone != .granted
        let needsAx = !permissions.accessibility
        let needsSpeech = engine == .apple
            && (model.appleSpeech?.usesLegacyRecognizer ?? false)
            && permissions.speechRecognition != .granted
        if enabled, needsMic || needsAx || needsSpeech {
            Section(l10n.s.permissionRequired) {
                caption(strings.permissionsCaption)
                if needsMic { PermissionRow(kind: .microphone) }
                if needsSpeech { PermissionsPortalSections(hub: FeatureStrings.hub(l10n.language), visiblePermissions: [.speechRecognition]) }
                if needsAx { PermissionRow(kind: .accessibility) }
            }
        }
    }

    private func syncedBinding<T>(get: @escaping () -> T, set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: get, set: { set($0); controller.syncWithPreferences() })
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ModelRowHeightsKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Both model lists show the time beside the cancel control and the percentage beneath it.
struct DictationDownloadProgress: View {
    let fraction: Double
    let remaining: TimeInterval?
    let language: AppLanguage
    let cancel: () -> Void

    var body: some View {
        let strings = FeatureStrings.dictation(language)
        let percent = DictationSettingsSupport.percentText(fraction, language: language)
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                if let remaining {
                    Text(DictationSettingsSupport.remainingText(remaining, strings: strings, language: language))
                }
                Button(action: cancel) { downloadRing(fraction) }
                    .buttonStyle(.plain)
                    .help(strings.cancelButton)
                    .accessibilityLabel(strings.cancelButton)
                    .accessibilityValue(percent)
            }
            Text(percent).accessibilityHidden(true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .fixedSize()
    }

    private func downloadRing(_ fraction: Double) -> some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.35), lineWidth: 2)
            Circle().trim(from: 0, to: max(fraction, 0.02))
                .stroke(.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: fraction)
            RoundedRectangle(cornerRadius: 1.5).fill(.primary).frame(width: 6, height: 6)
        }
        .frame(width: 18, height: 18)
    }
}

/// Keep the saved order stable while dragging. Only a completed drop changes the speech engine.
private struct DictationLanguageOrder: View {
    let languages: [DictationLanguage]
    let strings: DictationStrings
    let language: AppLanguage
    let removeLabel: String
    let onChange: ([DictationLanguage]) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: Drag?
    private let rowHeight: CGFloat = 34

    private struct Drag {
        let choice: DictationLanguage
        let translation: CGFloat
    }

    private func reordered(_ drag: Drag) -> [DictationLanguage] {
        guard let index = languages.firstIndex(of: drag.choice) else { return languages }
        let steps = Int((drag.translation / rowHeight).rounded())
        return DictationSettingsSupport.movingLanguage(drag.choice, to: index + steps, in: languages)
    }

    var body: some View {
        let preview = drag.map(reordered) ?? languages
        VStack(spacing: 0) {
            ForEach(Array(languages.enumerated()), id: \.element) { index, choice in
                let position = preview.firstIndex(of: choice) ?? index
                let moving = drag?.choice == choice
                let displacement = CGFloat(position - index) * rowHeight
                row(choice, index: index, position: position)
                    .frame(height: rowHeight)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(moving ? 0.14 : 0)))
                    .offset(y: moving ? drag?.translation ?? 0 : displacement)
                    .zIndex(moving ? 1 : 0)
                    .animation(moving || reduceMotion ? nil : .easeOut(duration: 0.14), value: position)
            }
        }
    }

    private func row(_ choice: DictationLanguage, index: Int, position: Int) -> some View {
        let name = DictationSettingsSupport.languageName(choice.storageValue, language: language)
        return HStack(spacing: 8) {
            if languages.count > 1 {
                grip(for: choice, at: index)
                    .accessibilityLabel(name)
                    .accessibilityValue("\(position + 1) / \(languages.count)")
            }
            Text(name)
            if position == 0, languages.count > 1 {
                Text(strings.primaryLanguageBadge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.2)))
            }
            Spacer()
            Button { onChange(DictationSettingsSupport.toggling(choice, in: languages)) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(removeLabel) \(name)")
        }
    }

    private func grip(for choice: DictationLanguage, at index: Int) -> some View {
        func move(to target: Int) {
            let next = DictationSettingsSupport.movingLanguage(choice, to: target, in: languages)
            if next != languages { onChange(next) }
        }

        return VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2) {
                    Circle().frame(width: 3, height: 3)
                    Circle().frame(width: 3, height: 3)
                }
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: 22, height: 28)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($drag) { value, state, _ in
                let lower = -CGFloat(index) * rowHeight
                let upper = CGFloat(languages.count - 1 - index) * rowHeight
                state = Drag(choice: choice, translation: min(max(value.translation.height, lower), upper))
            }
            .onEnded { value in
                let next = reordered(Drag(choice: choice, translation: value.translation.height))
                if next != languages { onChange(next) }
            })
        .focusable()
        .onMoveCommand { direction in
            if direction == .up { move(to: index - 1) }
            if direction == .down { move(to: index + 1) }
        }
        .help(strings.languageOrderHint)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { direction in
            move(to: index + (direction == .increment ? -1 : 1))
        }
        .contextMenu {
            Button(strings.makePrimaryButton) { move(to: 0) }.disabled(index == 0)
        }
    }
}
