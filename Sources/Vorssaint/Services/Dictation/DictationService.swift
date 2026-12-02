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
    /// Hold mode: user released while still preparing. Finish as soon as listening starts
    /// instead of aborting — that abort was killing back-to-back dictation.
    private var finishWhenReady = false
    private var sessionTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var localCancelMonitor: Any?
    private var globalCancelMonitor: Any?
    private var promptedForAccessibility = false
    private var promptedForMicrophone = false
    private var preparedVariant: DictationSupport.ModelChoice?
    /// Coalesces helper progress so Settings is not rebuilt dozens of times a second.
    private var pendingHelperState: DictationSupport.ModelState?
    private var helperStateFlushScheduled = false

    private init() {
        hotkey.onPress = { [weak self] in self?.handlePress() }
        hotkey.onRelease = { [weak self] in self?.handleRelease() }
        helper.onModelState = { [weak self] state in
            // Helper IO runs off the main actor; publishing every WhisperKit
            // progress tick freezes Settings while SwiftUI rebuilds the form.
            Task { @MainActor in
                self?.enqueueHelperState(state)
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

    @MainActor
    private func enqueueHelperState(_ state: DictationSupport.ModelState) {
        switch state {
        case .downloading(let progress):
            // Keep the latest fraction; drop intermediate ticks until flush.
            pendingHelperState = .downloading(progress: progress)
            guard !helperStateFlushScheduled else { return }
            helperStateFlushScheduled = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 100_000_000) // 10 Hz max
                self.helperStateFlushScheduled = false
                guard let pending = self.pendingHelperState else { return }
                self.pendingHelperState = nil
                self.applyHelperState(pending)
            }
        default:
            pendingHelperState = nil
            helperStateFlushScheduled = false
            applyHelperState(state)
        }
    }

    @MainActor
    private func applyHelperState(_ state: DictationSupport.ModelState) {
        // Never walk the SpeechModels tree from helper state ticks — that
        // refresh + @Published setter contended with SwiftUI and froze Settings
        // right after a download finished.
        if case .downloading(let progress) = state {
            if case .downloading = modelState {
                // Stay in downloading; only nudge the progress bar.
            } else if modelState != state {
                modelState = state
            }
            if abs(downloadProgress - progress) >= 0.005 || progress >= 1 || progress <= 0 {
                downloadProgress = progress
            }
            return
        }
        if modelState != state {
            modelState = state
        }
        // Mark the in-flight download complete without a directory scan.
        if case .downloaded = state, let variant = activeDownloadVariant,
           !downloadedVariants.contains(variant) {
            downloadedVariants.insert(variant)
        }
    }

    private func setPhase(_ phase: DictationSupport.SessionPhase) {
        sessionUI.phase = phase
        DictationHUD.refresh(using: self)
    }

    private func setPartialText(_ text: String) {
        sessionUI.partialText = text
        DictationHUD.refresh(using: self)
    }

    private var isModelReady: Bool {
        guard helper.isRunning, preparedVariant == selectedVariant else { return false }
        if case .ready = modelState { return true }
        return false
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
            prewarmTask?.cancel()
            prewarmTask = nil
            resetIdle(unloadHelper: true)
        } else if enabled {
            prewarmSelectedModelIfPossible()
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
        Task { @MainActor in
            do {
                try await prepareModelIfNeeded(variant, download: download)
                refreshDownloadedVariants()
                QuickToolHUD.show(icon: "checkmark.circle",
                                  message: FeatureStrings.dictation(L10n.shared.language).modelReady)
            } catch is CancellationError {
                // Ignore.
            } catch DictationHelperError.cancelled {
                // Ignore.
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
        Task { @MainActor in
            prewarmTask?.cancel()
            prewarmTask = nil
            helper.abort()
            preparedVariant = nil
            loadedVariant = nil
            activeDownloadVariant = nil
            modelState = .unloaded
            let root = DictationSupport.modelDownloadBase()
            try? FileManager.default.removeItem(at: root)
            _ = DictationSupport.modelDownloadBase()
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

    var automaticPunctuation: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.dictationAutomaticPunctuation)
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
        // Settings evaluates this per row on every redraw — never hit the disk
        // here. `refreshDownloadedVariants()` is the only filesystem pass.
        downloadedVariants.contains(choice)
    }

    var isModelDownloaded: Bool {
        isModelDownloaded(selectedVariant)
    }

    func refreshDownloadedVariants() {
        let root = DictationSupport.modelDownloadBase()
        // Disk walk off the main actor; only publish when the set actually changes.
        Task.detached(priority: .utility) { [weak self] in
            let found = DictationSupport.downloadedVariants(under: root)
            await MainActor.run { [weak self] in
                guard let service = self, service.downloadedVariants != found else { return }
                service.downloadedVariants = found
            }
        }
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

    /// HUD Stop / Cancel. Preparing always cancels; listening commits in toggle.
    func stopFromUI() {
        if DictationSupport.hudActionCommitsTranscript(
            phase: phase, activation: activationMode) {
            endSession(commit: true)
        } else {
            cancelSession()
        }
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
            case .listening:
                endSession(commit: true)
            case .preparing:
                cancelSession()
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
        if DictationSupport.shouldDeferHoldReleaseUntilReady(
            phase: phase, activation: activationMode) {
            // Keep loading; stop as soon as listening starts. Aborting here
            // unloaded the model and made the next hold fail the same way.
            finishWhenReady = true
            return
        }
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

        guard isModelDownloaded(selectedVariant) else {
            QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.modelNeeded)
            return
        }

        finishWhenReady = false
        pressStartedAt = Date()
        setPartialText("")
        setPhase(.preparing)
        installCancelMonitor()

        // A session prepare must not race a background prewarm on the same helper.
        prewarmTask?.cancel()
        prewarmTask = nil
        sessionTask?.cancel()
        sessionTask = Task { @MainActor in
            do {
                // Prefer the prewarmed model; this is a no-op when already ready.
                try await prepareModelIfNeeded(selectedVariant, download: false)
                guard !Task.isCancelled, pressStartedAt != nil || finishWhenReady else { return }
                let preference = currentLanguagePreference()
                try await helper.startStreaming(
                    languageCode: preference.code,
                    detectLanguage: preference.detectLanguage)
                guard !Task.isCancelled else {
                    _ = await helper.stopAndFinalize()
                    return
                }
                // Hold was released while preparing — close out without a cancel toast.
                if pressStartedAt == nil && !finishWhenReady {
                    _ = await helper.stopAndFinalize()
                    setPhase(.idle)
                    DictationHUD.hide()
                    return
                }
                setPhase(.listening)
                if finishWhenReady {
                    endSession(commit: true)
                }
            } catch is CancellationError {
                finishCancelled(showToast: false)
            } catch DictationHelperError.cancelled {
                finishCancelled(showToast: false)
            } catch {
                let message: String
                if case DictationHelperError.timeout = error {
                    message = strings.prepareTimedOut
                } else if case DictationHelperError.remote(let remote) = error,
                          remote.localizedCaseInsensitiveContains("not downloaded")
                            || remote.localizedCaseInsensitiveContains("model") {
                    message = strings.modelNeeded
                } else {
                    message = error.localizedDescription
                }
                failSession(message: message)
            }
        }
    }

    private func endSession(commit: Bool) {
        guard pressStartedAt != nil || phase == .listening || finishWhenReady else { return }
        let started = pressStartedAt ?? Date()
        let held = Date().timeIntervalSince(started)
        pressStartedAt = nil
        finishWhenReady = false
        tearDownCancelMonitor()

        sessionTask?.cancel()
        sessionTask = Task { @MainActor in
            setPhase(.finalizing)
            let transcript = await helper.stopAndFinalize()
            let cleaned = DictationSupport.cleanedTranscript(
                transcript, automaticPunctuation: automaticPunctuation)
            setPartialText(cleaned)
            let strings = FeatureStrings.dictation(L10n.shared.language)

            guard commit,
                  DictationSupport.shouldCommit(holdDuration: held,
                                                transcript: cleaned,
                                                automaticPunctuation: automaticPunctuation) else {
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
        finishWhenReady = false
        let needsHardAbort = DictationSupport.shouldHardAbortHelperOnCancel(
            phase: phase, modelReady: isModelReady)
        pressStartedAt = nil
        tearDownCancelMonitor()
        sessionTask?.cancel()
        sessionTask = nil
        // Idle immediately so the next press is accepted right away.
        setPartialText("")
        setPhase(.idle)
        DictationHUD.hide()
        QuickToolHUD.show(icon: "xmark",
                          message: FeatureStrings.dictation(L10n.shared.language).cancelled)

        if needsHardAbort {
            // Only kill the helper when prepare is actually stuck/in-flight.
            helper.abort(reason: .cancelled)
            preparedVariant = nil
            loadedVariant = nil
            modelState = .unloaded
            prewarmSelectedModelIfPossible()
            return
        }

        Task { @MainActor in
            if helper.isRunning {
                _ = await helper.stopAndFinalize()
            }
        }
    }

    private func finishCancelled(showToast: Bool) {
        finishWhenReady = false
        pressStartedAt = nil
        tearDownCancelMonitor()
        setPartialText("")
        setPhase(.idle)
        DictationHUD.hide()
        if showToast {
            QuickToolHUD.show(icon: "xmark",
                              message: FeatureStrings.dictation(L10n.shared.language).cancelled)
        }
    }

    private func failSession(message: String) {
        finishWhenReady = false
        pressStartedAt = nil
        tearDownCancelMonitor()
        helper.abort(reason: .cancelled)
        preparedVariant = nil
        loadedVariant = nil
        setPhase(.failed(message))
        DictationHUD.hide()
        QuickToolHUD.show(icon: "exclamationmark.triangle", message: message)
        // Failed sessions must return to a startable state.
        setPhase(.idle)
        prewarmSelectedModelIfPossible()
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
            helper.abort()
            preparedVariant = nil
            loadedVariant = nil
            activeDownloadVariant = nil
            modelState = .unloaded
        }
    }

    // MARK: - Model

    private func prewarmSelectedModelIfPossible() {
        let variant = selectedVariant
        guard isModelDownloaded(variant) else { return }
        if preparedVariant == variant, case .ready = modelState { return }
        prewarmTask?.cancel()
        prewarmTask = Task { @MainActor in
            do {
                try await prepareModelIfNeeded(variant, download: false)
            } catch {
                // Prewarm is best-effort; the next hold shows a real error.
            }
        }
    }

    @discardableResult
    private func prepareModelIfNeeded(_ variant: DictationSupport.ModelChoice,
                                      download: Bool) async throws -> Bool {
        if helper.isRunning, preparedVariant == variant, case .ready = modelState, !download {
            loadedVariant = variant
            return true
        }
        try await helper.prepare(
            variant: variant,
            downloadBase: DictationSupport.modelDownloadBase(),
            download: download)
        preparedVariant = variant
        if loadedVariant != variant {
            loadedVariant = variant
        }
        if case .ready = modelState {
            // Helper already published ready; avoid a second Settings rebuild.
        } else {
            modelState = .ready
        }
        if download, !downloadedVariants.contains(variant) {
            downloadedVariants.insert(variant)
        }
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
