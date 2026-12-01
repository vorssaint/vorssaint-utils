// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Carbon.HIToolbox
import CoreAudio
import SwiftUI

/// A quick mirror before video calls: a small floating panel with the live
/// camera image, summoned from the panel, the quick panel or a global
/// shortcut. The capture session exists only while the panel is on screen,
/// so the camera light and every resource die the moment it closes.
final class CameraPreviewService: ObservableObject {
    static let shared = CameraPreviewService()

    enum PreviewState {
        case idle, waitingPermission, starting, running, denied, noCamera, unavailable
    }

    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var state: PreviewState = .idle
    @Published private(set) var devices: [AVCaptureDevice] = []
    @Published private(set) var selectedDeviceID: String?
    @Published private(set) var isEmbeddedPresented = false
    /// Lit while the optional microphone ring hears sound.
    @Published private(set) var micPicksUpSound = false
    private var captureGeneration = UUID()
    private var sessionRequest: CameraPreviewRequest?
    private var sessionObservers: [NSObjectProtocol] = []
    private var micMeter: CameraMicMeter?
    /// True while a listening mirror follows the system input.
    private var followsDefaultInput = false
    /// The microphone the ring samples; nil while the default input has no
    /// capture device yet, so a later connection retries.
    private var micDeviceUID: String?

    /// The session is created on show and destroyed on hide. The view builds
    /// its preview layer from it while the panel is up.
    private(set) var session: AVCaptureSession?

    private let hotkey = QuickToolHotkey(id: 16)
    /// startRunning blocks for a moment, so every session mutation happens
    /// here and only state lands back on the main thread.
    private let sessionQueue = DispatchQueue(label: "com.vorssaint.utils.camera-preview")
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var localClickMonitor: Any?
    private var outsideClickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var deviceObservers: [NSObjectProtocol] = []
    /// When the permission dialog resolves, the app that was frontmost
    /// before it reactivates a beat later; that activation must not count
    /// as the user clicking away from a mirror they just allowed.
    private var permissionResolvedAt: Date?

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    func syncWithPreferences() {
        let available = AppFeature.cameraPreview.isAvailable
        let enabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.cameraPreviewShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.cameraPreviewShortcut,
                                            fallback: .cameraPreviewDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.cameraPreviewShortcut)
        if !available {
            hide()
        } else if !NotchCameraSupport.isEnabled() {
            hideEmbedded()
        }
    }

    func suspend() {
        hotkey.unregister()
        hide()
    }

    var isVisible: Bool {
        panel?.isVisible == true
    }

    private var isPresented: Bool { isVisible || isEmbeddedPresented }

    var keepsNotchPermissionPrompt: Bool {
        isEmbeddedPresented && (state == .waitingPermission
            || permissionResolvedAt.map { Date().timeIntervalSince($0) < 1 } == true)
    }

    /// The notch calls this only from its explicit camera button. Ownership
    /// transfers from the floating mirror; the two never capture together.
    func showEmbedded() {
        let notch = NotchService.shared
        guard SessionActivity.shared.isActive,
            NotchCameraSupport.canPresent(expanded: notch.expanded, selected: notch.selected,
            appPanel: notch.showingAppPanel, captureControls: notch.captureControls != nil),
            !isEmbeddedPresented else { return }
        hide()
        isEmbeddedPresented = true
        beginCapture()
    }

    func hideEmbedded() {
        guard isEmbeddedPresented else { return }
        hide()
    }

    func toggle() {
        if isPresented {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard AppFeature.cameraPreview.isAvailable, SessionActivity.shared.isActive else { return }
        if showInNotchIfEnabled() { return }
        guard !isVisible else { return }
        hideEmbedded()
        let panel = ensurePanel()
        installMonitors(for: panel)
        position(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.13
            panel.animator().alphaValue = 1
        }
        beginCapture()
    }

    @discardableResult
    func showInNotchIfEnabled() -> Bool {
        guard SessionActivity.shared.isActive, NotchCameraSupport.isEnabled() else { return false }
        let notch = NotchService.shared
        notch.open(.camera)
        guard NotchCameraSupport.canPresent(expanded: notch.expanded, selected: notch.selected,
            appPanel: notch.showingAppPanel, captureControls: notch.captureControls != nil) else { return false }
        showEmbedded()
        return isEmbeddedPresented
    }

    func hide() {
        captureGeneration = UUID()
        isEmbeddedPresented = false
        permissionResolvedAt = nil
        removeMonitors()
        removeDeviceObservers()
        stopSession()
        panel?.orderOut(nil)
        state = .idle
        devices = []
        selectedDeviceID = nil
    }

    // MARK: - Capture

    private func beginCapture() {
        captureGeneration = UUID()
        let generation = captureGeneration
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            state = .waitingPermission
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    Permissions.shared.refresh()
                    guard let self, self.isPresented, self.captureGeneration == generation else { return }
                    self.permissionResolvedAt = Date()
                    // The system dialog appears mid fade-in and was observed
                    // leaving the panel stuck transparent; the resolution is
                    // the moment the mirror must be fully there.
                    self.panel?.alphaValue = 1
                    if granted {
                        self.startSession()
                    } else {
                        self.state = .denied
                    }
                }
            }
        case .denied, .restricted:
            state = .denied
        @unknown default:
            state = .denied
        }
    }

    private func startSession() {
        guard isPresented else { return }
        // A session may still be alive when a queued permission callback or
        // a device replug lands here; two running sessions would fight over
        // the camera, so the old one always stops first.
        stopSession()
        state = .starting
        installDeviceObservers()
        refreshDevices()
        guard let device = preferredDevice() else {
            state = .noCamera
            return
        }
        selectedDeviceID = device.uniqueID
        // Watch first, so a switch while the session starts is not missed. A
        // ring that cannot follow the system input does not listen at all.
        let listens = CameraMicActivitySupport.listens(
            microphoneAuthorized: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
            && watchDefaultInput()
        let microphone = listens ? Self.defaultInputMicrophone() : nil
        let meter = microphone.map { _ in makeMicMeter() }
        micMeter = meter
        micDeviceUID = microphone?.uniqueID
        let session = AVCaptureSession()
        let request = CameraPreviewRequest()
        sessionRequest = request
        self.session = session
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            sessionObservers.append(NotificationCenter.default.addObserver(forName: name, object: session,
                queue: .main) { [weak self] _ in
                    guard let self, self.isPresented, self.session === session else { return }
                    self.stopSession()
                    self.state = .unavailable
                })
        }
        sessionQueue.async { [weak self] in
            guard !request.isCancelled else { return }
            session.beginConfiguration()
            if session.canSetSessionPreset(.medium) { session.sessionPreset = .medium }
            if let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
            }
            let hasInput = !session.inputs.isEmpty
            var micAttached = true
            if hasInput, let microphone, let meter {
                micAttached = meter.attach(microphone, to: session)
            }
            session.commitConfiguration()
            if hasInput, !request.isCancelled {
                session.startRunning()
            }
            let isRunning = hasInput && session.isRunning
            DispatchQueue.main.async {
                guard let self, self.isPresented, self.session === session else { return }
                self.state = isRunning ? .running : .unavailable
                if !isRunning { self.stopSession() }
                else {
                    // A failed attach and a default that changed or
                    // registered while starting get one more look.
                    if !micAttached, self.micMeter === meter { self.micMeter = nil; self.micDeviceUID = nil }
                    self.followDefaultInput()
                }
            }
        }
    }

    private func stopSession() {
        sessionObservers.forEach(NotificationCenter.default.removeObserver)
        sessionObservers.removeAll()
        sessionRequest?.cancel(); sessionRequest = nil
        unwatchDefaultInput()
        micMeter = nil
        micDeviceUID = nil
        micPicksUpSound = false
        guard let session else { return }
        self.session = nil
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
            for input in session.inputs {
                session.removeInput(input)
            }
        }
    }

    /// The microphone ring switch changed: an open mirror restarts its
    /// session so turning the ring off releases the microphone right away.
    /// A start still in flight read the old value, so it restarts too.
    func micActivityPreferenceChanged() {
        guard isPresented, state == .running || state == .starting else { return }
        startSession()
    }

    private func makeMicMeter() -> CameraMicMeter {
        CameraMicMeter { [weak self] meterID, active in
            DispatchQueue.main.async {
                // A late buffer from a closed session or a replaced
                // microphone must not light the ring.
                guard let self, self.micMeter?.id == meterID, self.micPicksUpSound != active else { return }
                self.micPicksUpSound = active
            }
        }
    }

    private static let defaultInputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    /// A plain function and the shared instance as context, so removal names
    /// exactly the listener that was added.
    private static let defaultInputListener: AudioObjectPropertyListenerProc = { _, _, _, context in
        guard let context else { return noErr }
        let service = Unmanaged<CameraPreviewService>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { service.followDefaultInput() }
        return noErr
    }

    /// Unretained is safe: the service is a single instance that lives as
    /// long as the app.
    private var listenerContext: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    private func watchDefaultInput() -> Bool {
        guard !followsDefaultInput else { return true }
        var address = Self.defaultInputAddress
        followsDefaultInput = AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject),
            &address, Self.defaultInputListener, listenerContext) == noErr
        return followsDefaultInput
    }

    private func unwatchDefaultInput() {
        guard followsDefaultInput else { return }
        followsDefaultInput = false
        var address = Self.defaultInputAddress
        AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject),
            &address, Self.defaultInputListener, listenerContext)
    }

    /// The system's default input as a capture device, matched by its HAL UID.
    /// No stand-in: a device AVFoundation has not registered yet stays nil.
    private static func defaultInputMicrophone() -> AVCaptureDevice? {
        defaultInputUID().flatMap { AVCaptureDevice(uniqueID: $0) }
    }

    private static func defaultInputUID() -> String? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var defaultAddress = defaultInputAddress
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddress,
                                         0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    /// The system input moved, or a device arrived, while the mirror listens.
    /// The ring follows the current default and starts dark, so it never
    /// vouches for a microphone the call will not use.
    private func followDefaultInput() {
        guard isPresented, followsDefaultInput else { return }
        // A start still in flight may attach the old device, so it starts over.
        guard state == .running, let session, let request = sessionRequest else {
            if state == .starting { startSession() }
            return
        }
        let microphone = Self.defaultInputMicrophone()
        guard microphone?.uniqueID != micDeviceUID else { return }
        let oldMeter = micMeter
        let meter = microphone.map { _ in makeMicMeter() }
        micMeter = meter
        micDeviceUID = microphone?.uniqueID
        micPicksUpSound = false
        sessionQueue.async {
            guard !request.isCancelled else { return }
            session.beginConfiguration()
            oldMeter?.detach(from: session)
            let attached = microphone.flatMap { microphone in meter.map { $0.attach(microphone, to: session) } } ?? true
            session.commitConfiguration()
            // A failed attach is retried by the next input or device event.
            if !attached {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.micMeter === meter else { return }
                    self.micMeter = nil
                    self.micDeviceUID = nil
                }
            }
        }
    }

    func retryCapture() {
        guard isPresented, state == .unavailable else { return }
        beginCapture()
    }

    func selectCamera(_ device: AVCaptureDevice) {
        activateCamera(device, rememberChoice: true)
    }

    private func activateCamera(_ device: AVCaptureDevice, rememberChoice: Bool) {
        guard device.uniqueID != selectedDeviceID else { return }
        selectedDeviceID = device.uniqueID
        if rememberChoice {
            // The system remembers this choice per app, so the next preview
            // opens on the same camera without a key of our own. Only an
            // explicit pick may land here: a fallback after a disconnect
            // would overwrite the remembered camera with a stand-in.
            AVCaptureDevice.userPreferredCamera = device
        }
        guard let session, let request = sessionRequest else { return }
        sessionQueue.async { [weak self] in
            guard !request.isCancelled else { return }
            session.beginConfiguration()
            // Only the camera changes; the microphone input stays.
            let isVideo = { (input: AVCaptureInput) in input.ports.contains { $0.mediaType == .video } }
            for input in session.inputs where isVideo(input) {
                session.removeInput(input)
            }
            if let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
            }
            session.commitConfiguration()
            let hasInput = session.inputs.contains(where: isVideo)
            let isRunning = hasInput && session.isRunning
            DispatchQueue.main.async {
                guard let self, self.isPresented, self.session === session else { return }
                self.state = isRunning ? .running : .unavailable
                if !isRunning { self.stopSession() }
            }
        }
    }

    private func refreshDevices() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        devices = discovery.devices
    }

    private func preferredDevice() -> AVCaptureDevice? {
        if let preferred = AVCaptureDevice.userPreferredCamera,
           devices.contains(where: { $0.uniqueID == preferred.uniqueID }) {
            return preferred
        }
        return devices.first
    }

    /// Cameras coming and going (a Continuity iPhone arriving, a USB camera
    /// unplugged) only matter while the panel is up, so the observers live
    /// exactly as long as it does.
    private func installDeviceObservers() {
        guard deviceObservers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSNotification.Name.AVCaptureDeviceWasConnected,
                     NSNotification.Name.AVCaptureDeviceWasDisconnected] {
            deviceObservers.append(center.addObserver(forName: name, object: nil,
                                                      queue: .main) { [weak self] _ in
                self?.handleDevicesChanged()
            })
        }
    }

    private func removeDeviceObservers() {
        for observer in deviceObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        deviceObservers = []
    }

    private func handleDevicesChanged() {
        guard isPresented else { return }
        refreshDevices()
        let selectedStillHere = devices.contains { $0.uniqueID == selectedDeviceID }
        switch state {
        case .running, .starting:
            if !selectedStillHere {
                if let fallback = devices.first {
                    activateCamera(fallback, rememberChoice: false)
                } else {
                    stopSession()
                    state = .noCamera
                }
            }
        case .noCamera:
            if !devices.isEmpty {
                startSession()
            }
        case .idle, .waitingPermission, .denied, .unavailable:
            break
        }
        // AVFoundation may register a new default microphone only after the
        // HAL announced it.
        if state == .running { followDefaultInput() }
    }

    // MARK: - Panel

    /// Borderless panels refuse key status by default; the preview needs it
    /// so Esc closes it without a click.
    private final class KeyablePreviewPanel: OverlayPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyablePreviewPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
                                        styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered,
                                        defer: false)
        panel.title = "Vorssaint"
        panel.isReleasedWhenClosed = false
        // A mirror is something the user drags next to the meeting window.
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: CameraPreviewView())
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    /// Near the top center of the screen with the mouse, where the camera
    /// sits, so the eyes stay close to the lens while checking the image.
    private func position(_ panel: NSPanel) {
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize ?? NSSize(width: 320, height: 240)
        let screen = NSScreen.pointerVisibleFrame
        let x = screen.midX - size.width / 2
        let y = screen.maxY - size.height - 48
        panel.setFrame(NSRect(x: max(screen.minX + 16, min(x, screen.maxX - size.width - 16)),
                              y: max(screen.minY + 16, y),
                              width: size.width,
                              height: size.height),
                       display: true,
                       animate: false)
    }

    // MARK: - Monitors

    /// While the system permission prompt may be up, an outside click or the
    /// prompt's own activation must not tear the panel down mid-question.
    private var dismissesOnOutsideInteraction: Bool {
        state != .waitingPermission
    }

    private func installMonitors(for panel: NSPanel) {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.hide()
                return nil
            }
            return event
        }
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible, self.dismissesOnOutsideInteraction else { return event }
            if event.window !== panel, !Self.mouseIsInside(panel) {
                self.hide()
            }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible, self.dismissesOnOutsideInteraction else { return }
            if event.windowNumber != panel.windowNumber, !Self.mouseIsInside(panel),
               // Every key on the Accessibility Keyboard is a click outside this
               // panel. Dismissing on those makes the panel impossible to type into.
               !AssistiveKeyboard.ownsCocoaPoint(NSEvent.mouseLocation) {
                self.hide()
            }
        }
        // Joining the meeting (or just moving on) activates another app;
        // the mirror has done its job and leaves on its own.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  self.dismissesOnOutsideInteraction,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  app.bundleIdentifier != AssistiveKeyboard.bundleID
            else { return }
            if let resolved = self.permissionResolvedAt,
               Date().timeIntervalSince(resolved) < 1.0 { return }
            self.hide()
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private static func mouseIsInside(_ panel: NSPanel) -> Bool {
        panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }
}

/// Reads the microphone's level from the preview session's own audio
/// output, so it starts and stops with the camera. Nothing is stored; each
/// buffer only updates when sound was last heard.
private final class CameraMicMeter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "com.vorssaint.utils.camera-preview.mic")
    let id = UUID()
    private let onChange: (UUID, Bool) -> Void
    /// What attach added, so a microphone swap removes only these and never
    /// a camera input that also carries audio.
    private var input: AVCaptureDeviceInput?
    private var output: AVCaptureAudioDataOutput?
    private var lastLoudAt: Date?
    private var active = false

    init(onChange: @escaping (UUID, Bool) -> Void) {
        self.onChange = onChange
    }

    /// Called on the session queue inside a configuration block.
    /// Connects only the microphone's audio to the meter, so a camera that
    /// also carries audio can never light the ring.
    @discardableResult
    func attach(_ microphone: AVCaptureDevice, to session: AVCaptureSession) -> Bool {
        guard let input = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(input) else { return false }
        let output = AVCaptureAudioDataOutput()
        guard session.canAddOutput(output) else { return false }
        session.addInputWithNoConnections(input)
        session.addOutputWithNoConnections(output)
        let connection = AVCaptureConnection(inputPorts: input.ports.filter { $0.mediaType == .audio }, output: output)
        guard session.canAddConnection(connection) else {
            session.removeOutput(output)
            session.removeInput(input)
            return false
        }
        session.addConnection(connection)
        output.setSampleBufferDelegate(self, queue: queue)
        self.input = input
        self.output = output
        return true
    }

    /// Called on the session queue inside a configuration block.
    func detach(from session: AVCaptureSession) {
        if let output { session.removeOutput(output) }
        if let input { session.removeInput(input) }
        output = nil
        input = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        let level = connection.audioChannels.map(\.averagePowerLevel).max() ?? -160
        if CameraMicActivitySupport.isLoud(level) { lastLoudAt = now }
        let isActive = CameraMicActivitySupport.isActive(lastLoudAt: lastLoudAt, now: now)
        guard isActive != active else { return }
        active = isActive
        onChange(id, isActive)
    }
}
