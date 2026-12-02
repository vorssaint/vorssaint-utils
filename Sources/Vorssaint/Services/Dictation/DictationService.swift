// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import Foundation

/// Live session chrome for the dictation HUD. Kept separate from
/// `DictationService`'s settings-facing publishes so partial transcripts do not
/// rebuild the settings form on every helper line.
final class DictationSessionUI: ObservableObject {
    @Published var phase: DictationSupport.SessionPhase = .idle
    @Published var partialText = ""
}

/// Global dictation: hold or toggle a shortcut, speak, then paste into the
/// focused app. Inference stays on-device via the DictationHelper (WhisperKit)
/// process.
final class DictationService: ObservableObject {
    static let shared = DictationService()

    let sessionUI = DictationSessionUI()

    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var modelState: DictationSupport.ModelState = .unloaded
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var activeDownloadVariant: DictationSupport.ModelChoice?
    @Published private(set) var downloadedVariants: Set<DictationSupport.ModelChoice> = []
    @Published private(set) var loadedVariant: DictationSupport.ModelChoice?

    var phase: DictationSupport.SessionPhase { sessionUI.phase }
    var partialText: String { sessionUI.partialText }

    private let hotkey = QuickToolHotkey(id: 90)
    private let helper = DictationHelperClient()
    private var pressStartedAt: Date?
    private var sessionTask: Task<Void, Never>?
    private var localCancelMonitor: Any?
    private var globalCancelMonitor: Any?
    private var promptedForAccessibility = false
    private var promptedForMicrophone = false
    private var preparedVariant: DictationSupport.ModelChoice?

    private init() {
        hotkey.onPress = { [weak self] in self?.handlePress() }
        hotkey.onRelease = { [weak self] in self?.handleRelease() }
        helper.onModelState = { [weak self] state in
            // Helper IO runs off the main actor; publishing from that tiny
            // cooperative stack overflows while SwiftUI rebuilds settings.
            Task { @MainActor in
                guard let self else { return }
                self.modelState = state
                if case .downloading(let progress) = state {
                    self.downloadProgress = progress
                }
                if case .ready = state {
                    self.refreshDownloadedVariants()
                }
            }
        }
        helper.onPartialText = { [weak self] text in
            Task { @MainActor in
                guard let self, self.sessionUI.partialText != text else { return }
                self.setPartialText(text)
            }
        }
        refreshDownloadedVariants()
    }

    private func setPhase(_ phase: DictationSupport.SessionPhase) {
        sessionUI.phase = phase
        DictationHUD.refresh(using: self)
    }

    private func setPartialText(_ text: String) {
        sessionUI.partialText = text
        DictationHUD.refresh(using: self)
    }

    func syncWithPreferences() {
        let available = AppFeature.dictation.isAvailable
        let enabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.dictationShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.dictationShortcut,
                                            fallback: .dictationDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.dictationShortcut)
        refreshDownloadedVariants()
        objectWillChange.send()
        if !available {
            resetIdle(unloadHelper: true)
        }
    }

    func suspend() {
        hotkey.unregister()
        DictationHUD.hide()
    }

    /// Downloads and/or loads a specific model. When `download` is true this is
    /// an explicit user action from settings.
    func prepareModel(_ choice: DictationSupport.ModelChoice? = nil, download: Bool) {
        let variant = choice ?? selectedVariant
        if download {
            activeDownloadVariant = variant
            downloadProgress = 0
        }
        Task {
            do {
                try await prepareModelIfNeeded(variant, download: download)
                refreshDownloadedVariants()
                QuickToolHUD.show(icon: "checkmark.circle",
                                  message: FeatureStrings.dictation(L10n.shared.language).modelReady)
            } catch {
                QuickToolHUD.show(icon: "exclamationmark.triangle",
                                  message: error.localizedDescription)
            }
            if activeDownloadVariant == variant {
                activeDownloadVariant = nil
            }
        }
    }

    /// Marks `choice` as the active dictation model and loads it when already on disk.
    /// Pass `loadIfPresent: false` when a download of the same model is about to start.
    func selectModel(_ choice: DictationSupport.ModelChoice, loadIfPresent: Bool = true) {
        UserDefaults.standard.set(choice.rawValue, forKey: DefaultsKey.dictationModelVariant)
        objectWillChange.send()
        guard loadIfPresent else {
            preparedVariant = nil
            loadedVariant = nil
            return
        }
        if isModelDownloaded(choice) {
            prepareModel(choice, download: false)
        } else {
            preparedVariant = nil
            loadedVariant = nil
            modelState = .unloaded
        }
    }

    func clearDownloadedModels() {
        Task {
            await helper.unload()
            helper.shutdown()
            let root = DictationSupport.modelDownloadBase()
            try? FileManager.default.removeItem(at: root)
            _ = DictationSupport.modelDownloadBase()
            preparedVariant = nil
            loadedVariant = nil
            activeDownloadVariant = nil
            modelState = .unloaded
            refreshDownloadedVariants()
            QuickToolHUD.show(icon: "trash",
                              message: FeatureStrings.dictation(L10n.shared.language).modelsCleared)
        }
    }

    var selectedVariant: DictationSupport.ModelChoice {
        DictationSupport.ModelChoice.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.dictationModelVariant))
    }

    var languageMode: DictationSupport.LanguageMode {
        DictationSupport.LanguageMode.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.dictationLanguageMode))
    }

    var activationMode: DictationSupport.ActivationMode {
        DictationSupport.ActivationMode.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.dictationActivationMode))
    }

    func currentLanguagePreference(
        appLanguage: AppLanguage = L10n.shared.language
    ) -> (code: String?, detectLanguage: Bool) {
        DictationSupport.languagePreference(
            mode: languageMode,
            appLanguage: appLanguage,
            model: selectedVariant)
    }

    func isModelDownloaded(_ choice: DictationSupport.ModelChoice) -> Bool {
        downloadedVariants.contains(choice)
            || DictationSupport.isModelDownloaded(choice, under: DictationSupport.modelDownloadBase())
    }

    var isModelDownloaded: Bool {
        isModelDownloaded(selectedVariant)
    }

    func refreshDownloadedVariants() {
        downloadedVariants = DictationSupport.downloadedVariants(
            under: DictationSupport.modelDownloadBase())
    }

    func detail(for choice: DictationSupport.ModelChoice,
                strings: DictationFeatureStrings) -> String {
        switch choice {
        case .tinyEn: return strings.modelTinyEnDetail
        case .baseEn: return strings.modelBaseEnDetail
        case .smallEn: return strings.modelSmallEnDetail
        case .mediumEn: return strings.modelMediumEnDetail
        case .tiny: return strings.modelTinyDetail
        case .base: return strings.modelBaseDetail
        case .small: return strings.modelSmallDetail
        case .medium: return strings.modelMediumDetail
        case .largeTurbo: return strings.modelLargeTurboDetail
        case .large: return strings.modelLargeDetail
        }
    }

    func title(for choice: DictationSupport.ModelChoice,
               strings: DictationFeatureStrings) -> String {
        switch choice {
        case .tinyEn: return strings.modelTinyEn
        case .baseEn: return strings.modelBaseEn
        case .smallEn: return strings.modelSmallEn
        case .mediumEn: return strings.modelMediumEn
        case .tiny: return strings.modelTiny
        case .base: return strings.modelBase
        case .small: return strings.modelSmall
        case .medium: return strings.modelMedium
        case .largeTurbo: return strings.modelLargeTurbo
        case .large: return strings.modelLarge
        }
    }

    /// Stops an active toggle/hold session and inserts the transcript when useful.
    func stopAndCommitFromUI() {
        endSession(commit: true)
    }

    // MARK: - Hotkey

    private func handlePress() {
        guard AppFeature.dictation.isAvailable else { return }

        switch activationMode {
        case .hold:
            guard phase == .idle || isFailed(phase) else { return }
            beginSession()
        case .toggle:
            switch phase {
            case .listening, .preparing:
                endSession(commit: true)
            case .idle, .failed:
                beginSession()
            case .finalizing, .inserting:
                break
            }
        }
    }

    private func handleRelease() {
        guard activationMode == .hold else { return }
        guard pressStartedAt != nil else { return }
        endSession(commit: true)
    }

    private func beginSession() {
        guard AXIsProcessTrusted() else {
            if promptedForAccessibility {
                NSSound.beep()
            } else {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            return
        }

        let strings = FeatureStrings.dictation(L10n.shared.language)
        switch Permissions.shared.microphone {
        case .granted:
            break
        case .undetermined:
            if !promptedForMicrophone {
                promptedForMicrophone = true
                Permissions.shared.requestMicrophone()
            }
            QuickToolHUD.show(icon: "mic.slash", message: strings.micNeeded)
            return
        case .denied, .unknown:
            QuickToolHUD.show(icon: "mic.slash", message: strings.micNeeded)
            return
        }

        pressStartedAt = Date()
        setPartialText("")
        setPhase(.preparing)
        installCancelMonitor()

        sessionTask?.cancel()
        sessionTask = Task { @MainActor in
            do {
                try await prepareModelIfNeeded(selectedVariant, download: false)
                guard !Task.isCancelled, pressStartedAt != nil else { return }
                let preference = currentLanguagePreference()
                try await helper.startStreaming(
                    languageCode: preference.code,
                    detectLanguage: preference.detectLanguage)
                guard !Task.isCancelled, pressStartedAt != nil else {
                    _ = await helper.stopAndFinalize()
                    return
                }
                setPhase(.listening)
            } catch {
                let message: String
                if case DictationHelperError.remote(let remote) = error,
                   remote.localizedCaseInsensitiveContains("not downloaded")
                    || remote.localizedCaseInsensitiveContains("model") {
                    message = strings.modelNeeded
                } else {
                    message = error.localizedDescription
                }
                setPhase(.failed(message))
                DictationHUD.hide()
                QuickToolHUD.show(icon: "exclamationmark.triangle", message: message)
                pressStartedAt = nil
                tearDownCancelMonitor()
            }
        }
    }

    private func endSession(commit: Bool) {
        guard pressStartedAt != nil || phase == .listening || phase == .preparing else { return }
        let held = Date().timeIntervalSince(pressStartedAt ?? Date())
        pressStartedAt = nil
        tearDownCancelMonitor()

        sessionTask?.cancel()
        sessionTask = Task { @MainActor in
            setPhase(.finalizing)
            let transcript = await helper.stopAndFinalize()
            let cleaned = DictationSupport.cleanedTranscript(transcript)
            setPartialText(cleaned)
            let strings = FeatureStrings.dictation(L10n.shared.language)

            guard commit,
                  DictationSupport.shouldCommit(holdDuration: held, transcript: cleaned) else {
                setPhase(.idle)
                DictationHUD.hide()
                if commit, held < DictationSupport.minimumHoldDuration {
                    QuickToolHUD.show(icon: "mic", message: strings.holdLonger)
                }
                return
            }

            setPhase(.inserting)
            _ = TransientPaste.shared.paste(cleaned)
            setPhase(.idle)
            DictationHUD.hide()
            QuickToolHUD.show(icon: "text.cursor", message: strings.inserting)
        }
    }

    private func cancelSession() {
        pressStartedAt = nil
        tearDownCancelMonitor()
        sessionTask?.cancel()
        sessionTask = Task { @MainActor in
            _ = await helper.stopAndFinalize()
            setPartialText("")
            setPhase(.idle)
            DictationHUD.hide()
            QuickToolHUD.show(icon: "xmark",
                              message: FeatureStrings.dictation(L10n.shared.language).cancelled)
        }
    }

    private func resetIdle(unloadHelper: Bool) {
        sessionTask?.cancel()
        sessionTask = nil
        pressStartedAt = nil
        tearDownCancelMonitor()
        setPhase(.idle)
        setPartialText("")
        DictationHUD.hide()
        if unloadHelper {
            Task { await helper.unload() }
            helper.shutdown()
            preparedVariant = nil
            loadedVariant = nil
            activeDownloadVariant = nil
            modelState = .unloaded
        }
    }

    // MARK: - Model

    @discardableResult
    private func prepareModelIfNeeded(_ variant: DictationSupport.ModelChoice,
                                      download: Bool) async throws -> Bool {
        if preparedVariant == variant, case .ready = modelState, !download {
            loadedVariant = variant
            return true
        }
        try await helper.prepare(
            variant: variant,
            downloadBase: DictationSupport.modelDownloadBase(),
            download: download)
        preparedVariant = variant
        loadedVariant = variant
        modelState = .ready
        refreshDownloadedVariants()
        return true
    }

    // MARK: - Escape to cancel

    private func installCancelMonitor() {
        tearDownCancelMonitor()
        localCancelMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor in self?.cancelSession() }
                return nil
            }
            return event
        }
        // Hold sessions often run while another app is focused; global Escape
        // still cancels without activating Vorssaint.
        globalCancelMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor in self?.cancelSession() }
            }
        }
    }

    private func tearDownCancelMonitor() {
        if let localCancelMonitor {
            NSEvent.removeMonitor(localCancelMonitor)
            self.localCancelMonitor = nil
        }
        if let globalCancelMonitor {
            NSEvent.removeMonitor(globalCancelMonitor)
            self.globalCancelMonitor = nil
        }
    }

    private func isFailed(_ phase: DictationSupport.SessionPhase) -> Bool {
        if case .failed = phase { return true }
        return false
    }
}
