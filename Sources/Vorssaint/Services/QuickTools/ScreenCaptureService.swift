// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Shared state for the chooser. Every overlay panel observes the same value,
/// so changing a mode on one display updates the controls on all displays.
final class ScreenCaptureSelectionOptions: ObservableObject {
    let availableTools: [ScreenCaptureTool]
    let showsCaptureMenu: Bool
    /// The selection was opened by the Copy text shortcut, so confirming
    /// text reads OCR only. Switching to QR still reads the code.
    let dedicatedTextCapture: Bool
    let controlsInNotch: Bool
    var hasFocusedControl = false
    var onPresentationReady: (() -> Void)?
    var onSelectionProgressChange: ((Bool) -> Void)?
    var onCaptureControlsSurfaceChange: ((CGRect, CGFloat) -> Void)?
    let recorderAudio = RecorderSelectionAudioOptions()
    @Published private(set) var selectedTool: ScreenCaptureTool
    @Published var offersRepeatLastRegion = false
    var onSelectionChange: (() -> Void)?
    var canSelectTool: ((ScreenCaptureTool) -> Bool)?
    var onStartAudio: (() -> Void)?

    init(availableTools: [ScreenCaptureTool], selectedTool: ScreenCaptureTool,
         showsCaptureMenu: Bool, controlsInNotch: Bool = false,
         dedicatedTextCapture: Bool = false) {
        precondition(availableTools.contains(selectedTool))
        self.availableTools = availableTools
        self.selectedTool = selectedTool
        self.showsCaptureMenu = showsCaptureMenu
        self.controlsInNotch = controlsInNotch
        self.dedicatedTextCapture = dedicatedTextCapture
    }

    func select(_ tool: ScreenCaptureTool) {
        guard availableTools.contains(tool), selectedTool != tool,
              canSelectTool?(tool) ?? true else { return }
        selectedTool = tool
        onSelectionChange?()
    }
}

/// One selection surface for every capture tool. Each tool has its own
/// shortcut; the feature services own what happens after selection.
final class ScreenCaptureService: ObservableObject {
    static let shared = ScreenCaptureService()

    /// The tools whose own shortcut could not be registered, so each tool's
    /// settings can say so.
    @Published private(set) var toolShortcutRegistrationFailures: Set<ScreenCaptureTool> = []

    /// Tool IDs are persisted independently of chooser order.
    private let toolHotkeys = Dictionary(uniqueKeysWithValues: ScreenCaptureTool.allCases.map {
        ($0, QuickToolHotkey(id: $0.carbonHotkeyID))
    })
    private var selection: ScreenshotSelectionController?
    private var options: ScreenCaptureSelectionOptions?
    private var countdown: DispatchWorkItem?
    private var countdownTools: [ScreenCaptureTool]?
    private var countdownRemaining = 0

    var canStartAudioCapture: Bool {
        selection == nil && countdown == nil && !ScreenshotSelectionController.isSessionOnScreen
            && !ScreenshotService.shared.hasActiveCapture
    }

    var protectedWindowIDs: Set<CGWindowID> {
        selection?.protectedWindowIDs ?? []
    }

    private init() {
        for (tool, hotkey) in toolHotkeys {
            hotkey.onPress = { [weak self] in self?.capture(initial: tool, fromShortcut: true) }
        }
    }

    func syncWithPreferences() {
        let availableTools = ScreenCaptureTool.available()
        guard !availableTools.isEmpty else {
            toolShortcutRegistrationFailures = []
            toolHotkeys.values.forEach { $0.unregister() }
            cancelSelection()
            return
        }
        if let activeTools = options?.availableTools ?? countdownTools,
           ScreenshotSupport.captureAvailabilityChanged(activeTools: activeTools,
                                                        availableTools: availableTools) {
            cancelSelection()
        }
        syncToolShortcuts(availableTools: availableTools, defaults: UserDefaults.standard)
    }

    /// A tool's own shortcut opens the same chooser already on that mode. A
    /// tool whose feature is not installed leaves its combination free for
    /// whatever else wants it.
    private func syncToolShortcuts(availableTools: [ScreenCaptureTool],
                                   defaults: UserDefaults) {
        var failures: Set<ScreenCaptureTool> = []
        for (tool, hotkey) in toolHotkeys {
            let keys = tool.dedicatedShortcut
            let enabled = availableTools.contains(tool) && defaults.bool(forKey: keys.enabledKey)
            guard let shortcut = keys.role.assignedShortcut(storedValue: defaults.string(forKey:)) else {
                hotkey.unregister()
                continue
            }
            if enabled, tool == .audioRecording,
               GlobalShortcutRole.conflict(for: shortcut, excluding: keys.role) != nil
                || audioShortcutConflictTitle(shortcut, defaults: defaults) != nil
                || shortcut.conflictsWithSystemShortcut(for: keys.role) {
                hotkey.unregister()
                failures.insert(tool)
                continue
            }
            if !hotkey.sync(enabled: enabled, shortcut: shortcut, storageKey: keys.role.storageKey) {
                failures.insert(tool)
            }
        }
        toolShortcutRegistrationFailures = failures
    }

    func audioShortcutConflictTitle(_ shortcut: GlobalShortcut, defaults: UserDefaults = .standard) -> String? {
        if AppFeature.commandBar.isAvailable,
           CommandBarRowShortcuts.decode(defaults.string(forKey: DefaultsKey.commandBarRowShortcuts))
            .values.contains(shortcut) {
            return FeatureStrings.commandBar(L10n.shared.language).pageTitle
        }
        guard AppFeature.windowLayout.isAvailable else { return nil }
        return WindowLayoutService.shared.shortcutConflictTitle(shortcut)
    }

    func suspend() {
        toolHotkeys.values.forEach { $0.unregister() }
        cancelSelection()
    }

    /// Opens the same chooser from every feature surface. A feature-specific
    /// button merely picks the initial mode; the person can switch before
    /// selecting anything.
    func capture(initial preferred: ScreenCaptureTool? = nil, fromShortcut: Bool = false) {
        if preferred == .scrolling, ScreenshotService.shared.finishScrollingCaptureIfActive() { return }
        let recorder = ScreenRecorderService.shared
        if preferred == .audioRecording, fromShortcut {
            recorder.toggleAudioRecording()
            return
        }
        if preferred == .recording, AppFeature.screenRecorder.isAvailable,
           recorder.stopOrCancelActiveCapture() {
            return
        }
        guard !ScreenshotService.shared.hasActiveCapture, !cancelCountdownIfActive() else { return }
        let duringRecording = recorder.hasActiveCapture
        if duringRecording {
            guard let preferred, preferred.opensDuringRecording(fromShortcut: fromShortcut) else { return }
        }
        guard selection == nil, !ScreenshotSelectionController.isSessionOnScreen else { return }

        let available = ScreenCaptureTool.available()
        guard !available.isEmpty else { return }
        let preferredTool = preferred.flatMap { available.contains($0) ? $0 : nil }
            ?? (available.contains(.screenshot) ? .screenshot : available[0])
        if duringRecording, preferredTool != preferred { return }
        let showsCaptureMenu = preferredTool.showsCaptureMenu(fromShortcut: fromShortcut)
        let selected = ScreenshotSupport.toolForCaptureMenu(
            selected: preferredTool, available: available, showsMenu: showsCaptureMenu,
            screenRecordingAllowed: Permissions.shared.screenRecording,
            accessibilityAllowed: Permissions.shared.accessibility)
        // The digit keys switch tools even with the menu hidden, so a
        // selection that runs over a recording offers only its own tool.
        let tools = duringRecording ? [selected] : available

        if selected.requiresScreenSelection, !Permissions.shared.screenRecording {
            // Color sampling itself needs no capture permission, so its
            // direct action keeps the native path when capture access is off.
            if selected == .color {
                ColorSamplerService.shared.pickNative()
            } else {
                Permissions.shared.requestScreenRecording()
            }
            return
        }
        if selected == .recording,
           !ScreenRecorderService.shared.prepareForSelection() {
            return
        }

        // Only the Copy text shortcut forces OCR. Every other text capture
        // still honors Read QR codes, which is the combined mode.
        let dedicatedTextCapture = fromShortcut && selected == .text
        let delay = selected == .screenshot || selected == .scrolling
            ? ScreenshotSupport.sanitizedDelay(
                UserDefaults.standard.integer(forKey: DefaultsKey.screenshotDelay))
            : 0
        performAfterDelay(delay, tools: tools) { [weak self] in
            self?.beginSelection(tools: tools, selected: selected,
                                 showsCaptureMenu: showsCaptureMenu,
                                 dedicatedTextCapture: dedicatedTextCapture)
        }
    }

    /// The direct full-screen shortcut and the chooser share one countdown.
    /// Pressing either while the other is waiting cancels the pending action.
    func performAfterDelay(_ delay: Int, tools: [ScreenCaptureTool]? = nil, action: @escaping () -> Void) {
        guard delay > 0 else {
            action()
            return
        }
        countdownRemaining = delay
        countdownTools = tools
        tickCountdown(action: action)
    }

    private func tickCountdown(action: @escaping () -> Void) {
        guard countdownRemaining > 0 else {
            countdown = nil
            countdownTools = nil
            action()
            return
        }
        QuickToolHUD.showCountdown(countdownRemaining)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.countdownRemaining -= 1
            self.tickCountdown(action: action)
        }
        countdown = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func beginSelection(tools: [ScreenCaptureTool], selected: ScreenCaptureTool,
                               showsCaptureMenu: Bool, dedicatedTextCapture: Bool) {
        guard selection == nil, !ScreenshotSelectionController.isSessionOnScreen else { return }
        let options = ScreenCaptureSelectionOptions(availableTools: tools,
                                                    selectedTool: selected,
                                                    showsCaptureMenu: showsCaptureMenu,
                                                    controlsInNotch: NotchSupport.routesCaptureControls() && NotchService.shared.acceptsSystemFeedback,
                                                    dedicatedTextCapture: dedicatedTextCapture)
        options.canSelectTool = { [weak self] tool in
            guard tool.requiresScreenSelection else { return true }
            if !Permissions.shared.screenRecording {
                self?.cancelSelection()
                if tool == .color { ColorSamplerService.shared.pickNative() }
                else { Permissions.shared.requestScreenRecording() }
                return false
            }
            if tool == .recording, !Permissions.shared.accessibility {
                self?.cancelSelection()
                Permissions.shared.requestAccessibility()
                return false
            }
            return true
        }
        options.onStartAudio = { [weak self, weak options] in
            guard let self, let options, self.options === options,
                  options.selectedTool == .audioRecording, options.recorderAudio.hasSource else { return }
            self.cancelSelection()
            let audio = options.recorderAudio
            ScreenRecorderService.shared.recordAudio(systemAudio: audio.systemAudio, microphone: audio.microphone)
        }
        self.options = options
        startSelection(options: options)
    }

    private func startSelection(options: ScreenCaptureSelectionOptions) {
        guard selection == nil, !ScreenshotSelectionController.isSessionOnScreen,
              self.options === options else { return }
        let defaults = UserDefaults.standard
        let policy = ScreenshotSupport.unifiedCapturePolicy(
            for: options.selectedTool,
            screenshotFreeze: defaults.bool(forKey: DefaultsKey.screenshotFreeze),
            screenshotIncludePointer: defaults.bool(forKey: DefaultsKey.screenshotIncludePointer),
            screenshotHideVorssaintWindows: defaults.bool(
                forKey: DefaultsKey.screenshotHideVorssaintWindows))
        let controller = ScreenshotSelectionController(
            freeze: policy.freeze,
            includePointer: policy.includePointer,
            showLastRegion: defaults.bool(forKey: DefaultsKey.screenshotShowLastRegion),
            hideVorssaintWindows: policy.hideVorssaintWindows,
            protectedWindowIDs: { [weak options] in
                var windows: Set<CGWindowID> = []
                if AppFeature.screenshot.isAvailable {
                    // The tool can still change while the selection is up, so it
                    // is read here rather than captured. A session on its way out
                    // leaves no tool, and keeps both kinds out.
                    let tool = options?.selectedTool
                    windows = ScreenshotService.shared.protectedWindowIDsForCapture(
                        honoursVisibilityPreference: tool != nil && tool != .recording)
                }
                // The island follows its own preference even without the
                // screenshot feature, and the capture controls it turns into
                // never belong in the pixels.
                if NotchSupport.isEnabled() { windows.formUnion(NotchService.shared.protectedWindowIDs) }
                return windows
            },
            purpose: FeatureStrings.screenshot(L10n.shared.language).screenCaptureTitle,
            mode: policy.usesGeometry ? .geometry : .image,
            supportsScrollingCapture: options.availableTools.contains(.screenshot),
            screenCaptureOptions: options)
        if options.controlsInNotch {
            connectCaptureControlsSurface(options, controller: controller)
            options.onPresentationReady = { [weak self, weak options] in
                guard let self, let options, self.options === options else { return }
                NotchService.shared.presentCaptureControls(options) { [weak self] in self?.cancelSelection() }
            }
        }
        selection = controller
        controller.begin { [weak self, weak controller, weak options] outcome in
            guard let self, let controller, let options,
                  self.selection === controller else { return }
            NotchService.shared.endCaptureControls()
            options.onPresentationReady = nil
            options.onCaptureControlsSurfaceChange = nil
            self.selection = nil
            self.options = nil
            self.route(outcome, selected: options.selectedTool,
                       dedicatedTextCapture: options.dedicatedTextCapture,
                       recorderAudio: options.recorderAudio)
        }
    }

    private func connectCaptureControlsSurface(_ options: ScreenCaptureSelectionOptions,
                                               controller: ScreenshotSelectionController) {
        options.onCaptureControlsSurfaceChange = { [weak self, weak options, weak controller] screenFrame, surfaceHeight in
            guard let self, let options, let controller,
                  self.options === options, self.selection === controller else { return }
            controller.placeFullScreenControlBelowNotch(
                screenFrame: screenFrame,
                surfaceHeight: surfaceHeight)
        }
    }

    private func route(_ outcome: ScreenshotSelectionController.Outcome,
                       selected: ScreenCaptureTool,
                       dedicatedTextCapture: Bool,
                       recorderAudio: RecorderSelectionAudioOptions) {
        guard ScreenshotSupport.captureRouteIsAuthorized(selected: selected) else { return }
        switch outcome {
        case .captured(let capture):
            switch selected {
            case .screenshot:
                ScreenshotService.shared.receiveUnifiedCapture(capture)
            case .qr:
                ScreenTextService.shared.receiveQRCapture(capture)
            case .text:
                if selected.textCaptureRead(dedicatedTextShortcut: dedicatedTextCapture) == .text {
                    ScreenTextService.shared.receiveDedicatedTextCapture(capture)
                } else {
                    ScreenTextService.shared.receiveUnifiedCapture(capture)
                }
            case .recording, .audioRecording, .color, .scrolling:
                showFailure(for: selected)
            }
        case .region(let region):
            guard selected == .recording else {
                showFailure(for: selected)
                return
            }
            ScreenRecorderService.shared.record(region,
                                                audioOptions: recorderAudio)
        case .scrollingRegion(let region):
            guard selected == .screenshot || selected == .scrolling else {
                showFailure(for: selected)
                return
            }
            ScreenshotService.shared.receiveUnifiedScrollingRegion(region)
        case .color(let color):
            guard selected == .color else {
                showFailure(for: selected)
                return
            }
            ColorSamplerService.shared.receiveUnifiedColor(color)
        case .cancelled:
            break
        case .failed:
            showFailure(for: selected)
        }
    }

    private func showFailure(for tool: ScreenCaptureTool) {
        if tool == .recording {
            let strings = FeatureStrings.recorder(L10n.shared.language)
            QuickToolHUD.show(icon: "record.circle", message: strings.recordFailed)
        } else {
            let strings = FeatureStrings.screenshot(L10n.shared.language)
            QuickToolHUD.show(icon: "camera.viewfinder", message: strings.captureFailed)
        }
    }

    @discardableResult
    func cancelCountdownIfActive() -> Bool {
        guard let work = countdown else { return false }
        work.cancel()
        countdown = nil
        countdownTools = nil
        countdownRemaining = 0
        return true
    }

    private func cancelSelection() {
        NotchService.shared.endCaptureControls()
        options?.onPresentationReady = nil
        options?.onCaptureControlsSurfaceChange = nil
        cancelCountdownIfActive()
        selection?.cancel()
        selection = nil
        options = nil
    }
}
