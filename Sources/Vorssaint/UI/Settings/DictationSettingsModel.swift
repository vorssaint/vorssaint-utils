// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// The live state behind the Dictation settings page: the services' current
/// answers, refreshed when the page appears and whenever a service changes,
/// and the actions the page's buttons take. Each service is optional, so the
/// page still draws (with nothing to list) when one is not wired in.
///
/// Values the services publish are read through, never copied, so a redraw
/// after a service's change always sees the new value. Only the Apple
/// engine's answers, which take a moment to work out, are kept here.
@MainActor
final class DictationSettingsModel: ObservableObject {
    let models: (any DictationModelListing)?
    let appleSpeech: (any DictationAppleSpeechStatusProviding)?
    let corrector: (any DictationTextCorrector)?

    /// Nil while the first answer is being worked out.
    @Published private(set) var appleAvailability: DictationEngineAvailability?
    /// Empty until known.
    @Published private(set) var appleLocaleIdentifiers: [String] = []
    @Published private(set) var speechPermission: DictationSpeechPermissionStatus = .notRequired
    @Published private(set) var correctorAvailability: DictationCorrectorAvailability = .unknown

    private var cancellables: Set<AnyCancellable> = []
    private var appleTask: Task<Void, Never>?
    private var appleLanguage: DictationLanguage = .automatic
    private var lastAppleActivity: DictationAppleInstallActivity = .idle

    init(models: (any DictationModelListing)?,
         appleSpeech: (any DictationAppleSpeechStatusProviding)?,
         corrector: (any DictationTextCorrector)?) {
        self.models = models
        self.appleSpeech = appleSpeech
        self.corrector = corrector
        models?.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        appleSpeech?.objectWillChange
            .sink { [weak self] _ in
                guard let self else { return }
                self.objectWillChange.send()
                // The new value lands after this call returns; look once it
                // has. Progress alone does not change what the engine says.
                Task { @MainActor [weak self] in self?.appleActivityChanged() }
            }
            .store(in: &cancellables)
        lastAppleActivity = appleSpeech?.installActivity ?? .idle
    }

    // MARK: Refreshing

    /// Rereads every service, for when the page appears, the app comes back
    /// to the front or the language changes.
    func refresh(language: DictationLanguage) {
        models?.refresh()
        correctorAvailability = corrector?.availability() ?? .unknown
        speechPermission = appleSpeech?.speechPermission() ?? .notRequired
        refreshApple(language: language)
    }

    /// Asks the Apple engine again what it can do for `language`.
    func refreshApple(language: DictationLanguage) {
        // The last answer was for another language: show the check under
        // way rather than that language's status.
        if language != appleLanguage { appleAvailability = nil }
        appleLanguage = language
        appleTask?.cancel()
        guard let appleSpeech else {
            appleAvailability = nil
            appleLocaleIdentifiers = []
            return
        }
        let loadLocales = appleLocaleIdentifiers.isEmpty
        appleTask = Task { [weak self] in
            let availability = await appleSpeech.availability(for: language)
            let locales = loadLocales ? await appleSpeech.supportedLocaleIdentifiers() : nil
            guard !Task.isCancelled, let self else { return }
            self.appleAvailability = availability
            if let locales { self.appleLocaleIdentifiers = locales }
            self.speechPermission = appleSpeech.speechPermission()
        }
    }

    private func appleActivityChanged() {
        guard let activity = appleSpeech?.installActivity else { return }
        let previous = lastAppleActivity
        lastAppleActivity = activity
        switch (previous, activity) {
        case (.installing, .installing): return
        default:
            if previous != activity { refreshApple(language: appleLanguage) }
        }
    }

    // MARK: Apple engine

    var appleStatus: DictationAppleStatus {
        DictationSettingsSupport.appleStatus(
            availability: appleAvailability,
            activity: appleSpeech?.installActivity ?? .idle,
            usesLegacyRecognizer: appleSpeech?.usesLegacyRecognizer ?? false)
    }

    var usesLegacyRecognizer: Bool { appleSpeech?.usesLegacyRecognizer ?? false }

    func installAppleModel() {
        appleSpeech?.startInstall()
    }

    func cancelAppleInstall() {
        appleSpeech?.cancelInstall()
    }

    func requestSpeechPermission() {
        guard let appleSpeech else { return }
        Task { [weak self] in
            _ = await appleSpeech.requestSpeechPermission()
            self?.speechPermission = appleSpeech.speechPermission()
        }
    }

    // MARK: Whisper models

    var hasModelStore: Bool { models != nil }

    var selectedModel: WhisperModelDescriptor? {
        guard let models, let id = models.selectedModelID else { return nil }
        return models.catalog.first { $0.id == id }
    }

    func modelRows(language: DictationLanguage, strings: DictationStrings,
                   appLanguage: AppLanguage) -> [DictationModelRow] {
        guard let models else { return [] }
        return DictationSettingsSupport.modelRows(
            catalog: models.catalog,
            statuses: statuses(models),
            compatibilities: models.compatibilities(language: language),
            selectedID: models.selectedModelID,
            strings: strings,
            language: appLanguage)
    }

    var whisperPrompt: DictationWhisperPrompt {
        guard let models else { return .downloadOne }
        return DictationSettingsSupport.whisperPrompt(selectedID: models.selectedModelID,
                                                      statuses: statuses(models))
    }

    func model(id: String) -> WhisperModelDescriptor? {
        models?.catalog.first { $0.id == id }
    }

    func download(_ id: String) { models?.startDownload(id) }
    func cancelDownload(_ id: String) { models?.cancelDownload(id) }
    func select(_ id: String) { models?.select(id) }
    func delete(_ id: String) { models?.delete(id) }

    private func statuses(_ models: any DictationModelListing) -> [String: DictationModelInstallStatus] {
        Dictionary(uniqueKeysWithValues: models.catalog.map { ($0.id, models.installStatus(for: $0.id)) })
    }
}
