// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import AppKit
import AudioToolbox
import Combine
import CoreAudio
import CoreAudioTapCompat
import Darwin

struct MixerOutputDevice: Identifiable, Equatable {
    let id: String
    let uid: String
    let name: String
    let isDefault: Bool
    let isHeadphones: Bool
    let isAirPlay: Bool
    let canBeDefaultOutput: Bool
    let canBeDefaultSystemOutput: Bool
    let priorityTier: MixerRoutingSupport.PriorityTier
    fileprivate let audioObjectID: AudioObjectID
}

/// One app in the mixer: every audio-producing process it is responsible for,
/// rolled into a single row.
struct MixerApp: Identifiable, Equatable {
    /// Identifies the row and its engine while the app runs.
    let id: String
    /// The key this row's volume and route are saved under: bundle id, or
    /// display name for a process without one. Nil when neither exists; such
    /// a row is still listed and adjustable, but writes nothing to disk.
    let persistenceID: String?
    let ownerPid: pid_t
    let name: String
    let audioObjects: [AudioObjectID]
    /// True while the app is actually emitting sound right now (shown as a
    /// live indicator). Apps appear in the mixer even when momentarily silent,
    /// as long as they hold an audio connection.
    let isPlaying: Bool
    /// The app's audio is left untouched: no slider or routing, unity volume.
    /// Keep its row visible so its absence doesn't read as a bug (issue #177).
    var isBypassed: Bool = false
    /// Discord and Teams can opt back into volume control when not sharing audio.
    var supportsVolumeOverride: Bool = false
    /// A manual universal switch found this process still playing elsewhere.
    /// Keep its route at unity too, without saving a per-app device preference.
    var universalOutputRouteUID: String? = nil
    var selectedOutputDeviceUID: String?
    var effectiveOutputDeviceUID: String?
    var outputDeviceUnavailable: Bool
    var volume: Double
    /// A higher slider position belongs only to the requested output. Until
    /// it starts, the last safe position is also the one stored on disk.
    struct PendingVolume: Equatable {
        let safeVolume: Double
        let keepingUnityTap: Bool

        /// The entire unity range is represented by an absent preference.
        func matchesStoredVolume(_ value: Double) -> Bool {
            value == safeVolume || (value == 1 && MixerRoutingSupport.isUnity(safeVolume))
        }
    }
    var pendingVolume: PendingVolume?
    /// A muted, unconfirmed choice can be resumed only on this destination.
    /// The last confirmed audible level still belongs to the fallback.
    var mutedRequest: Double?

    /// The previous device can disappear before its replacement starts,
    /// including when following the system default without a pinned output.
    var awaitingOutput = false
    /// A successful default write can precede the HAL observation by several
    /// snapshots. Keep playing the old route at its safe level meanwhile.
    struct DefaultChange: Equatable {
        let previousUID: String?
        let targetUID: String
        var supersededUIDs: Set<String> = []
        /// Start the grace period on the first read of the old default.
        /// Repeated immediate reads neither cancel nor extend the request.
        var deadline: CFAbsoluteTime?
    }
    var defaultChange: DefaultChange?
    var volumeControlID: UUID?
    var volumeEditorID: String { volumeControlID?.uuidString ?? id }

    var safeVolume: Double { pendingVolume?.safeVolume ?? volume }
    var routedVolume: Double { defaultChange == nil ? volume : safeVolume }
    var gain: Float { MixerRoutingSupport.gain(forVolume: routedVolume) }

    func hasSameSource(as other: MixerApp) -> Bool {
        identity == other.identity && ownerPid == other.ownerPid && audioObjects == other.audioObjects
            && isBypassed == other.isBypassed
    }

    // Finder has a persistent row before Quick Look opens an audio connection.
    // Only this first connection can inherit a request across an object change.
    func startsFinderAudio(after previous: MixerApp) -> Bool {
        id == MixerRoutingSupport.finderBundleIdentifier && identity == previous.identity
            && ownerPid > 0 && ownerPid == previous.ownerPid && !isBypassed && !previous.isBypassed
            && previous.audioObjects.isEmpty && !audioObjects.isEmpty
    }

    func hasSameOutput(as other: MixerApp) -> Bool {
        selectedOutputDeviceUID == other.selectedOutputDeviceUID
            && effectiveOutputDeviceUID == other.effectiveOutputDeviceUID
            && outputDeviceUnavailable == other.outputDeviceUnavailable
    }

    func hasSameControls(as other: MixerApp) -> Bool {
        hasSameSource(as: other) && hasSameOutput(as: other)
    }

    mutating func changeOutput(waitingFor change: DefaultChange? = nil) {
        volumeControlID = UUID()
        volume = safeVolume
        pendingVolume = nil
        mutedRequest = nil
        awaitingOutput = !MixerRoutingSupport.isUnity(volume)
        defaultChange = change
    }

    /// A delivered engine can still be waiting for its first callback.
    /// Revoke its pending gain before changing the row or its preferences.
    func cancelHandoff(on engine: (any MixerGainTarget)?, builds: inout MixerEngineBuilds) {
        builds.invalidate(id)
        engine?.gainBox.requireRender()
        if pendingVolume != nil, let engine, matches(engine) {
            engine.gain = min(engine.gain, MixerRoutingSupport.gain(forVolume: safeVolume))
        }
    }

    /// Only cuts follow an old route, including a surviving subset of the
    /// app's audio objects. A disjoint tap belongs to a different source.
    func limitGain(on engine: any MixerGainTarget) {
        let limit = matches(engine) ? gain : MixerRoutingSupport.gain(forVolume: safeVolume)
        if limit < engine.gain, engine.tappedObjects.contains(where: audioObjects.contains) {
            engine.gain = limit
        }
    }

    static func switchingDefault(_ rows: [MixerApp], from previous: String?, to uid: String,
                                 keepingSelections: Bool, engines: [String: any MixerGainTarget],
                                 builds: inout MixerEngineBuilds) -> [MixerApp] {
        if !keepingSelections, previous != uid {
            // A pinned tap already starting on the requested device is still
            // the right tap when that device becomes the default.
            for (id, build) in builds.pending where !rows.contains(where: {
                $0.id == id && !$0.isBypassed && $0.selectedOutputDeviceUID == uid && $0.matches(build.configuration)
            }) {
                builds.invalidate(id)
            }
        }
        return rows.map { app in
            guard !app.isBypassed,
                  !keepingSelections || app.selectedOutputDeviceUID == nil || app.outputDeviceUnavailable,
                  (app.defaultChange?.targetUID ?? app.effectiveOutputDeviceUID) != uid else { return app }
            app.cancelHandoff(on: engines[app.id], builds: &builds)
            var updated = app
            var change = DefaultChange(previousUID: app.defaultChange?.previousUID ?? previous, targetUID: uid)
            if let pending = app.defaultChange {
                change.supersededUIDs = pending.supersededUIDs
                change.supersededUIDs.insert(pending.targetUID)
            }
            updated.changeOutput(waitingFor: uid == app.effectiveOutputDeviceUID ? nil : change)
            return updated
        }
    }

    func accepts(_ event: MixerApp) -> Bool {
        !isBypassed && volumeControlID == event.volumeControlID && hasSameControls(as: event)
    }

    func matches(_ configuration: MixerEngineRecovery.Configuration) -> Bool {
        configuration.objects == audioObjects && configuration.outputDeviceUID == effectiveOutputDeviceUID
    }

    func matches(_ engine: any MixerGainTarget) -> Bool {
        engine.tappedObjects == audioObjects && engine.outputDeviceUID == effectiveOutputDeviceUID
    }

    func canConfirm(on engine: any MixerGainTarget) -> Bool {
        matches(engine) && engine.hasRenderedAudio && engine.gainBox.confirmed
            && (isPlaying || !MixerRoutingSupport.isAirPlaySentinel(engine.outputDeviceUID))
    }

    static func reassignedObjects(of engine: any MixerGainTarget, from id: String, in rows: [MixerApp]) -> Bool {
        rows.contains { $0.id != id && $0.audioObjects.contains(where: engine.tappedObjects.contains) }
    }

    var identity: MixerRowIdentity {
        MixerRowIdentity(rowID: id, persistenceID: persistenceID)
    }
}

/// An app the user took out of the mixer list, remembered by name so it can
/// be brought back even while it is not running (issue #300).
struct MixerHiddenApp: Identifiable, Equatable {
    let id: String
    let name: String

    func displayName(otherAudioName: String) -> String {
        id == MixerRoutingSupport.otherAudioPersistenceID ? otherAudioName : name
    }
}

/// One of the mixer's system volume sliders. Each row drives one output
/// device's own level, so a second slider can sit on a different speaker
/// than the first. A row with no device assigned follows the system default,
/// the way the single slider has always read.
struct MixerOutputSlider: Identifiable, Equatable {
    let index: Int
    /// Nil when the row follows the system default.
    let deviceUID: String?
    /// Nil when the device exposes no software volume control, which is why
    /// the row then shows no slider rather than one that does nothing.
    var volume: Double?
    var muted: Bool?

    var id: Int { index }
}

/// Per-app volume control, something macOS does not offer natively.
///
/// For every app the user turns down or routes to a specific output, a muted
/// CoreAudio process tap removes the app's sound from the original output, and
/// an aggregate device re-renders the tapped stream with the chosen gain. Apps
/// already following the system default at 100% need no new tap. An existing
/// tap can stay active as the slider crosses 100% during playback.
final class AppVolumeMixer: ObservableObject {
    static let shared = AppVolumeMixer()

    static var isSupported: Bool {
        if #available(macOS 14.4, *) { return true }
        return false
    }

    /// Slider positions run from silence to 200%. The gain is unity at
    /// 100% and reaches 4x before peak limiting at 200%.
    static let maxVolume: Double = 2.0

    @Published private(set) var apps: [MixerApp] = []
    @Published private(set) var outputDevices: [MixerOutputDevice] = []
    @Published private(set) var currentOutputDeviceUID: String? {
        didSet {
            if currentOutputDeviceUID != oldValue, outputControlDeviceID != nil {
                removeOutputControlListeners()
            }
        }
    }
    @Published private(set) var currentSystemSoundOutputDeviceUID: String?
    @Published private(set) var systemOutputVolume: Double?
    @Published private(set) var systemOutputMuted: Bool?
    @Published private(set) var canToggleOutputMute = false
    /// A USB output can have a working slider with only a virtual main volume.
    private var volumeStepsNeedNativeKeys = false
    /// The output's volume and mute as CoreAudio reports them. The published
    /// pair above shows the monitor's speakers instead while one carries the
    /// sound; see `republishSystemOutput()`.
    private var coreAudioOutputVolume: Double? = nil { didSet { republishSystemOutput() } }
    private var coreAudioOutputMuted: Bool? = nil { didSet { republishSystemOutput() } }
    /// The monitor whose speakers carry the sound, when its speakers are on and
    /// macOS cannot set that output's volume. Kept current by the brightness service.
    private(set) var monitorOutput: BrightnessSupport.MonitorSpeakerOutput? = nil {
        didSet { republishSystemOutput() }
    }

    @Published private(set) var outputSwitchError: String?
    /// Set when tap creation fails with a permission error, so the panel can
    /// point at the System Audio Recording consent.
    @Published private(set) var needsPermission = false
    /// Apps kept out of the list (issue #300), including the Finder when its
    /// own toggle hides it, so the panel can offer to bring any of them back.
    @Published private(set) var hiddenApps: [MixerHiddenApp] = []
    /// The system volume sliders the panel shows, in row order. Always at
    /// least one; more when the user asked for them in Settings.
    @Published private(set) var outputSliders: [MixerOutputSlider] = []
    /// How many sliders the user asked for, held to what the screen allows.
    /// The panel owns that ceiling, so the mixer only stores the count and
    /// lets the panel clamp on read.
    @Published private(set) var requestedOutputSliderCount: Int = 1
    /// The ceiling the last panel pass computed for the display the menu bar
    /// icon is on. `nil` until a panel has measured, so anything reading the
    /// count off the main thread falls back to the absolute ceiling.
    @Published private(set) var maximumOutputSliderCount: Int?

    @Published private var engines: [String: any GainEngine] = [:]
    /// Arbitrates the engine builds running off-main: it suppresses duplicate
    /// builds while a slider keeps dragging, and discards a build that lands
    /// after the mixer moved on (which would leave two live taps on one app).
    private var builds = MixerEngineBuilds()
    private var reconcileAfterOutputSwitch = false
    /// When each row's engine last changed, so a row whose audio objects
    /// flicker is rebuilt once instead of once per notification.
    private var engineChangeAt: [String: Double] = [:]
    /// When each row's audio last went away. Kept apart from the change stamp
    /// above: the wait before letting a tap go has to be measured from the
    /// moment the audio disappeared, not from whenever the tap was built.
    private var objectsLostAt: [String: Double] = [:]
    /// The last render count seen for each row's engine, so reconciliation
    /// can tell an engine that is rendering from one the HAL quietly stopped
    /// driving after sleep or a device reconfiguration (issue #341).
    private var engineRenderProgress: [String: MixerRoutingSupport.EngineRenderObservation] = [:]
    /// A dead audio path gets one replacement. If that exact replacement also
    /// never renders, the row stays untapped so system audio fails open.
    private var engineRecovery = MixerEngineRecovery()
    private var configurationRepairs: [String: CFAbsoluteTime] = [:]
    private var engineReconcilePending = false
    /// Volumes and routes of rows without a bundle id: adjustable while the
    /// process runs, never written to disk.
    private var sessionVolumes: [String: Double] = [:]
    private var sessionRoutes: [String: String] = [:]
    /// A manual "all apps" choice only changes the system default. Kept as a
    /// request, it moved apps still on another output to the default, which
    /// also caught apps playing through an output of their own, such as a
    /// call on a headset, and it outlived the session. The routing that reads
    /// it stays dormant until it can tell those apps apart; an app that keeps
    /// its old device can be given an output of its own, which holds at 100%.
    private var universalOutputDeviceUID: String? {
        nil
    }
    private var lastAudibleVolume: [String: Double] = [:]
    private var listenerInstalled = false
    /// Device priority needs the output/default substrate without per-app
    /// process discovery. A feature transition restarts the listener set when
    /// this mode changes, so priority-only operation never scans processes.
    private var processMonitoringEnabled = false
    /// Whether this mixer started AirPlay tracking. Only then is there a
    /// manager to stop: creating one loads the private routing stack, which
    /// audio priority and the output switcher alone never need.
    private var airPlayActive = false
    /// The global HAL listeners (devices, default output, process list), kept
    /// so stop() can remove each one again when the mixer leaves the hub.
    private var globalListeners: [AudioObjectPropertySelector] = []
    /// Running-state listeners per live process object, kept so every
    /// registration can be removed when the process disappears.
    private var runningListeners: [AudioObjectID: Set<AudioObjectPropertySelector>] = [:]
    /// The default in the last accepted snapshot, even when subscriptions failed.
    private var outputControlDeviceID: AudioObjectID?
    private var outputControlListenerAddresses: [AudioObjectPropertyAddress] = []
    private var outputControlListenerDevice: AudioObjectID? {
        outputControlListenerAddresses.isEmpty ? nil : outputControlDeviceID
    }
    private var outputSliderReads = MixerRoutingSupport.MixerOutputSliders.ReadCoordinator()
    private var outputSliderDevices: [AudioObjectID?] = []
    private var outputSliderListeners: [AudioObjectID: [AudioObjectPropertyAddress]] = [:]
    private var outputControlRefreshGeneration = 0
    private var nativeKeyReadGeneration: Int?
    private var stopped = false
    /// Waking can invalidate a live tap without an audio notification, so it
    /// requests a fresh snapshot and restarts the render observations.
    private var wakeObserver: NSObjectProtocol?
    private var lastAutomaticLoweredOutputUID: String?
    /// The output volume as it was before the headphone disconnect protection
    /// lowered it, so the speakers can be handed back the way they were found.
    private var loweredOutput: LoweredOutput?
    private var refreshPending = false
    private var lastListenerRefreshAt: CFAbsoluteTime = 0
    /// Decides which HAL pass gets to publish: one reader at a time, and a
    /// pass the mixer no longer wants is dropped rather than publishing state
    /// that is already out of date.
    private var refresh = MixerRefreshCoordinator()
    private let buildQueue = DispatchQueue(label: "com.vorssaint.utils.mixer", qos: .userInitiated)
    /// Every CoreAudio property read runs here, and every HAL notification is
    /// delivered here. Reads serialize behind the audio daemon's device state,
    /// so while a device is being reconfigured (headphones pairing, an
    /// interface renegotiating, a display with audio waking) a single read can
    /// wait for as long as the daemon holds that device — and a reconfiguration
    /// is exactly what fires the listeners in the first place.
    ///
    /// Deliberately not `buildQueue`: creating a tap and its aggregate device
    /// takes far longer than reading a property, and the panel must never wait
    /// behind one to learn which devices exist.
    enum OutputKeyResult: Equatable {
        case applied, superseded, unconfirmed, fallback
        var handled: Bool { self != .fallback }
    }

    private struct OutputAdjustment {
        let device: AudioObjectID
        let lifetime: UUID
        let keyGeneration: Int
        var volume: Double?
        var muted: Bool?
        var step: OutputStep?
        var completion: (OutputKeyResult) -> Void
    }
    private var pendingOutputAdjustment: OutputAdjustment?
    private var outputWriteInFlight: OutputAdjustment?
    /// One volume or mute key waiting on the output's own reading. A nil
    /// `level` toggles mute.
    private struct OutputStep {
        let level: ((Double) -> Double)?
        let completion: (OutputKeyResult) -> Void
    }
    private struct OutputKeyWrite {
        let adjustment: OutputAdjustment
        let expectedVolume: Double?
        var volumeTolerance: Double = 0.0001
        let muted: Bool?
        let volumeWritten: Bool
        var muteWritten = false
    }
    private var queuedOutputSteps: [OutputStep] = []
    private var outputStepReadInFlight = false
    private var outputStepReadGeneration = 0
    private let outputControlLock = NSLock()
    private var outputControlLifetime = UUID()
    var currentOutputControlLifetime: UUID {
        outputControlLock.withLock { outputControlLifetime }
    }
    private var outputKeyGeneration = 0
    var currentOutputKeyGeneration: Int {
        outputControlLock.withLock { outputKeyGeneration }
    }
    /// Protected by outputControlLock. Volume and mute share native ordering
    /// once a hardware write or conversion has fallen back for this lifetime.
    private var nativeOutputKeyLifetime: UUID?
    private let halQueue = DispatchQueue(label: "com.vorssaint.utils.mixer.hal", qos: .userInitiated)

    private init() {}

    // MARK: - Lifecycle

    /// System device observation is shared with Audio device priority and the
    /// output switcher. The per-app portion still follows only Volume mixer.
    func syncWithPreferences() {
        let needs = MixerRoutingSupport.observationNeeds(isAvailable: { $0.isAvailable })
        guard needs.devices else {
            stop()
            return
        }

        if listenerInstalled, processMonitoringEnabled != needs.processes {
            stop()
        }
        start()
    }

    /// Starts watching audio processes. Saved volumes re-apply as soon as the
    /// matching app produces sound — no panel interaction needed.
    func start() {
        stopped = false
        processMonitoringEnabled = AppFeature.mixer.isAvailable
        // The user's choice is clamped by whatever the panel last measured for
        // this display, so a count set on a larger screen cannot fill a small
        // one before the panel has had a chance to correct it.
        applyRequestedSliderCount()
        if processMonitoringEnabled {
            publishHiddenApps()
            // Created here, on the main thread, before any refresh reads the
            // AirPlay snapshot from the HAL queue.
            AirPlayRouteManager.shared.activate { [weak self] in
                self?.refreshApps()
            }
            airPlayActive = true
        }
        guard !listenerInstalled else {
            refreshApps()
            return
        }
        listenerInstalled = true
        installListener(selector: kAudioHardwarePropertyDevices)
        installListener(selector: kAudioHardwarePropertyDefaultOutputDevice)
        installListener(selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
        if processMonitoringEnabled, Self.isSupported {
            installListener(selector: kAudioHardwarePropertyProcessObjectList)
        }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                // A wake can wedge an engine while leaving the HAL snapshot
                // byte-identical, and apply() skips reconciliation when
                // nothing changed. Dropping the stored render observations
                // and reconciling directly arms the note-then-recheck
                // sequence deterministically, so a frozen engine is caught
                // even on a quiet wake.
                self.engineRenderProgress.removeAll()
                for engine in self.engines.values { engine.gainBox.requireRender() }
                for build in self.builds.pending.values { build.gainBox.requireRender() }
                self.engineRecovery.clearAll()
                // An output that drops away during sleep can come back under
                // the same object ID without the volume and mute listeners
                // registered on it, and the level it reports then goes stale.
                // Forgetting the registration makes this refresh subscribe again.
                self.removeOutputControlListeners()
                self.refreshApps()
                self.reconcileEngines(with: self.apps)
                self.scheduleEngineReconcile(after: 2)
            }
        }
        refreshApps()
    }

    /// Tears every tap down so all apps return to untouched system output, and
    /// hands back the one system setting the mixer changes on its own.
    func stopAll() {
        stopped = true
        builds.invalidateAll()
        for engine in engines.values { engine.stop() }
        engines.removeAll()
        configurationRepairs.removeAll()
        engineChangeAt.removeAll()
        objectsLostAt.removeAll()
        engineRenderProgress.removeAll()
        engineRecovery.clearAll()
        restoreLoweredOutputVolume()
    }

    /// Full teardown for the hub: taps, per-process listeners and the global
    /// HAL listeners all go away, and the published state empties out.
    func stop() {
        stopAll()
        sessionVolumes.removeAll()
        sessionRoutes.removeAll()
        // A refresh already reading the HAL must not publish into a mixer that
        // is no longer watching, nor re-register the listeners just removed.
        refresh.discardInFlight()
        pruneRunningListeners(keeping: [])
        removeGlobalListeners()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if airPlayActive {
            AirPlayRouteManager.shared.deactivate()
            airPlayActive = false
        }
        if !apps.isEmpty { apps = [] }
        if !hiddenApps.isEmpty { hiddenApps = [] }
        outputSliderReads.invalidate()
        syncOutputSliderListeners(devices: [])
        outputSliderDevices = []
        if !outputSliders.isEmpty { outputSliders = [] }
        if !outputDevices.isEmpty { outputDevices = [] }
        if currentOutputDeviceUID != nil { currentOutputDeviceUID = nil }
        if currentSystemSoundOutputDeviceUID != nil { currentSystemSoundOutputDeviceUID = nil }
        if coreAudioOutputVolume != nil { coreAudioOutputVolume = nil }
        if coreAudioOutputMuted != nil { coreAudioOutputMuted = nil }
        refreshMonitorOutput()
        if outputSwitchError != nil { outputSwitchError = nil }
        if needsPermission { needsPermission = false }
        processMonitoringEnabled = false
    }

    /// What the audio system calls when something changes.
    ///
    /// Deliberately the smallest possible answer: the system decides which
    /// thread this arrives on and it is not always the same one, so all it
    /// does is ask the main thread for a refresh and return. Everything the
    /// refresh then reads from the audio system happens away from the main
    /// thread.
    ///
    /// This is the plain callback rather than the closure form on purpose.
    /// Handing a closure back to be removed never matches the one that was
    /// registered: the call answers that it worked and the listener stays,
    /// which measured as two live registrations after one removal and one
    /// re-registration. Matching on this function and the pointer below works.
    private static let listenerCallback: AudioObjectPropertyListenerProc = { _, _, _, client in
        guard let client else { return noErr }
        let mixer = Unmanaged<AppVolumeMixer>.fromOpaque(client).takeUnretainedValue()
        DispatchQueue.main.async { mixer.scheduleListenerRefresh() }
        return noErr
    }

    private static let outputControlListenerCallback: AudioObjectPropertyListenerProc = {
        device, _, _, client in
        guard let client else { return noErr }
        let mixer = Unmanaged<AppVolumeMixer>.fromOpaque(client).takeUnretainedValue()
        DispatchQueue.main.async { mixer.scheduleOutputControlRefresh(for: device) }
        return noErr
    }

    /// Identifies these registrations as ours. Unretained is safe here and
    /// only here: the mixer is a single instance that lives as long as the app.
    private var listenerClient: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    private func installListener(selector: AudioObjectPropertySelector) {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject),
                                             &address,
                                             Self.listenerCallback,
                                             listenerClient) == noErr else { return }
        globalListeners.append(selector)
    }

    private func removeGlobalListeners() {
        guard listenerInstalled else { return }
        listenerInstalled = false
        removeOutputControlListeners()
        for selector in globalListeners {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject),
                                              &address,
                                              Self.listenerCallback,
                                              listenerClient)
        }
        globalListeners.removeAll()
    }

    private func subscribeToOutputControls(of device: AudioObjectID?) {
        guard let device, outputControlListenerDevice == nil else { return }

        let selectors = Self.outputVolumeSelectors + [kAudioDevicePropertyMute]
        for selector in selectors {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(device, &address) else { continue }
            if AudioObjectAddPropertyListener(device, &address,
                                              Self.outputControlListenerCallback,
                                              listenerClient) == noErr {
                outputControlListenerAddresses.append(address)
            }
        }
    }

    private func removeOutputControlListeners() {
        if let device = outputControlListenerDevice {
            for var address in outputControlListenerAddresses {
                AudioObjectRemovePropertyListener(device, &address,
                                                  Self.outputControlListenerCallback,
                                                  listenerClient)
            }
        }
        outputControlDeviceID = nil
        volumeStepsNeedNativeKeys = false
        outputControlListenerAddresses.removeAll()
        outputControlRefreshGeneration &+= 1
        outputControlLock.withLock { outputControlLifetime = UUID() }
        let pending = pendingOutputAdjustment
        pendingOutputAdjustment = nil
        // Superseded keys are handled: replaying them would adjust the new output.
        pending?.completion(.superseded)
        outputStepReadInFlight = false
        settleQueuedOutputSteps(result: .superseded)
    }

    private func scheduleOutputControlRefresh(for device: AudioObjectID, unobservedKey: Bool = false) {
        guard listenerInstalled, outputControlDeviceID == device else { return }
        outputControlRefreshGeneration &+= 1
        let generation = outputControlRefreshGeneration
        nativeKeyReadGeneration = unobservedKey ? generation : nil
        let baseline = unobservedKey ? (coreAudioOutputVolume, coreAudioOutputMuted) : nil
        // A drag and the volume keys can emit several properties for each
        // step. Coalesce their reads so an older callback cannot pull the slider back.
        readOutputControls(for: device, generation: generation, after: 0.03, retryIfUnchanged: baseline)
    }

    private func readOutputControls(for device: AudioObjectID, generation: Int, after delay: TimeInterval,
                                    retryIfUnchanged baseline: (volume: Double?, muted: Bool?)? = nil) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self,
                  self.listenerInstalled,
                  self.outputControlDeviceID == device,
                  self.outputControlRefreshGeneration == generation else { return }
            self.halQueue.async { [weak self] in
                guard Self.defaultOutputDeviceID() == device else { return }
                let volume = Self.hasSettableOutputVolume(for: device)
                    ? Self.outputVolume(for: device).map(Double.init)
                    : nil
                let muted = Self.outputMuted(for: device)
                DispatchQueue.main.async {
                    guard let self,
                          self.listenerInstalled,
                          self.outputControlDeviceID == device,
                          self.outputControlRefreshGeneration == generation else { return }
                    self.applyOutputControls(volume: volume, muted: muted)
                    guard self.nativeKeyReadGeneration == generation,
                          self.outputControlRefreshGeneration == generation else { return }
                    // A USB driver can accept the native press after the first
                    // read. Take one later sample while the same press is current.
                    if let baseline, baseline.volume == volume, baseline.muted == muted {
                        self.readOutputControls(for: device, generation: generation, after: 0.32)
                    } else {
                        self.nativeKeyReadGeneration = nil
                    }
                }
            }
        }
    }

    private func subscribeToRunningChanges(of object: AudioObjectID) {
        for selector in Self.runningListenerSelectors
        where runningListeners[object]?.contains(selector) != true {
            var address = Self.runningAddress(selector)
            if AudioObjectAddPropertyListener(object, &address,
                                              Self.listenerCallback, listenerClient) == noErr {
                runningListeners[object, default: []].insert(selector)
            }
        }
    }

    /// Drops the listeners of process objects that no longer exist. Removal on
    /// a dead object can fail; the entry is forgotten either way. Object ids do
    /// come back (the HAL reuses them for later processes), and a returning id
    /// is simply subscribed again on the next refresh.
    private func pruneRunningListeners(keeping current: Set<AudioObjectID>) {
        for object in runningListeners.keys.filter({ !current.contains($0) }) {
            guard let selectors = runningListeners.removeValue(forKey: object) else { continue }
            for selector in selectors {
                var address = Self.runningAddress(selector)
                AudioObjectRemovePropertyListener(object, &address,
                                                  Self.listenerCallback, listenerClient)
            }
        }
    }

    /// Some HAL versions change IsRunningOutput without sending its listener
    /// notification. IsRunning also reports output IO starting and stopping;
    /// keep both because input IO can already be running when output changes.
    private static let runningListenerSelectors: [AudioObjectPropertySelector] = [
        kAudioProcessPropertyIsRunningOutput, kAudioProcessPropertyIsRunning,
        kAudioProcessPropertyDevices,
    ]

    private static func runningAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: selector == kAudioProcessPropertyDevices
                                       ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// One hardware event fires several of the listeners above back-to-back
    /// (device list, default device, process list, plus one IsRunningOutput per
    /// process), and a busy audio HAL can keep that stream going for as long as
    /// the panel is open. An isolated notification still refreshes immediately
    /// (headphone unplug must react now); a burst is coalesced into one trailing
    /// refresh so the panel does not redraw once per listener.
    private func scheduleListenerRefresh() {
        guard !refreshPending else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastListenerRefreshAt
        if elapsed >= Self.listenerRefreshInterval {
            lastListenerRefreshAt = now
            refreshApps()
            return
        }
        refreshPending = true
        let delay = Self.listenerRefreshInterval - elapsed
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.refreshPending = false
            self.lastListenerRefreshAt = CFAbsoluteTimeGetCurrent()
            self.refreshApps()
        }
    }

    private static let listenerRefreshInterval: CFAbsoluteTime = 0.2

    // MARK: - Volume API (panel)

    /// Whether the output in use is a monitor's own speakers. The panel and the
    /// volume keys then work on the monitor's level instead of CoreAudio's.
    var outputIsMonitorSpeakers: Bool { monitorOutput != nil }

    /// Main thread. A physical key must not overtake an earlier HAL write or
    /// the native events that its completion still has to post.
    func prefersNativeOutputKey(_ key: PreciseVolumeMediaKey) -> Bool {
        guard key != .play, !outputIsMonitorSpeakers, outputControlDeviceID != nil,
              queuedOutputSteps.isEmpty, !outputStepReadInFlight,
              outputWriteInFlight == nil, pendingOutputAdjustment == nil else { return false }
        return (volumeStepsNeedNativeKeys && coreAudioOutputVolume != nil && key.rollerDirection != nil)
            || outputControlLock.withLock { nativeOutputKeyLifetime == outputControlLifetime }
    }

    /// Native presses pass through the tap before macOS updates the output.
    /// If this control has no listener, collect its actual level after the press.
    func refreshNativeKeyLevelIfUnobserved(_ key: PreciseVolumeMediaKey) {
        guard key != .play, let device = outputControlDeviceID else { return }
        let observed = outputControlListenerAddresses.contains { address in
            if key == .mute { return address.mSelector == kAudioDevicePropertyMute }
            if volumeStepsNeedNativeKeys {
                return address.mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume
            }
            return Self.outputVolumeSelectors.contains(address.mSelector)
        }
        if observed { cancelUnobservedNativeKeyRead() }
        else { scheduleOutputControlRefresh(for: device, unobservedKey: true) }
    }

    private func cancelUnobservedNativeKeyRead() {
        guard nativeKeyReadGeneration == outputControlRefreshGeneration else { return }
        nativeKeyReadGeneration = nil
        outputControlRefreshGeneration &+= 1
    }

    /// Reads which monitor, if any, carries the sound. The brightness service
    /// calls this when its display list or the default output changes. Main
    /// thread only.
    func refreshMonitorOutput() {
        let next = BrightnessService.shared.monitorSpeakerOutput()
        if next != monitorOutput { monitorOutput = next }
    }

    /// The published pair shows the monitor's levels while it carries the sound
    /// and CoreAudio's otherwise. A monitor at zero without a recoverable
    /// mute state publishes no mute control.
    private func republishSystemOutput() {
        let volume: Double?
        let muted: Bool?
        if let monitor = monitorOutput {
            volume = monitor.volume
            muted = monitor.muted
        } else {
            volume = coreAudioOutputVolume
            muted = coreAudioOutputMuted
        }
        if systemOutputVolume != volume { systemOutputVolume = volume }
        if systemOutputMuted != muted { systemOutputMuted = muted }
        let canToggle = monitorOutput?.canToggleMute ?? (muted != nil)
        if canToggleOutputMute != canToggle { canToggleOutputMute = canToggle }
    }

    /// UI feedback is immediate; one HAL write runs at a time and a burst
    /// retains only its newest requested level. Device changes never inherit
    /// a write intended for the previous output. A monitor's speakers take the
    /// request on the brightness queue instead.
    func requestOutputAdjustment(volume: Double? = nil, muted: Bool? = nil,
                                 completion: @escaping (Bool) -> Void = { _ in }) {
        if let monitor = monitorOutput {
            guard volume?.isFinite != false else { completion(false); return }
            BrightnessService.shared.requestSpeakers(.set(volume: volume, muted: muted),
                                                     target: monitor.target, completion: completion)
            return
        }
        enqueueOutputAdjustment(volume: volume, muted: muted) { completion($0.handled) }
    }

    private func enqueueOutputAdjustment(volume: Double? = nil, muted: Bool? = nil,
                                         step: OutputStep? = nil,
                                         completion: @escaping (OutputKeyResult) -> Void) {
        guard let device = outputControlListenerDevice,
              volume?.isFinite != false,
              volume == nil || coreAudioOutputVolume != nil,
              muted == nil || coreAudioOutputMuted != nil else { completion(.fallback); return }
        // A direct control change supersedes keys pressed before it. The HAL
        // read for those keys may still finish later, so invalidate its value.
        if step == nil {
            outputStepReadGeneration &+= 1
            outputControlLock.withLock { outputKeyGeneration &+= 1 }
            settleQueuedOutputSteps(result: .superseded)
        }
        outputControlRefreshGeneration &+= 1
        let previous = pendingOutputAdjustment
        var adjustment = previous ?? OutputAdjustment(device: device,
            lifetime: outputControlLock.withLock { outputControlLifetime },
            keyGeneration: outputControlLock.withLock { outputKeyGeneration }, completion: completion)
        adjustment.completion = completion
        adjustment.step = step
        if let volume {
            let value = min(1, max(0, volume))
            adjustment.volume = value
            if step == nil { coreAudioOutputVolume = value }
            // Many outputs still play faintly at a scalar of zero; macOS mutes
            // there, so do the same. A level the percent labels show as 0%
            // counts: a key steps from the level the output reports, so a
            // coarse step from a hair above one step lands just above zero.
            if coreAudioOutputMuted != nil, muted == nil {
                let mutes = MixerRoutingSupport.mutesOutput(atVolume: value)
                adjustment.muted = mutes
                if step == nil { coreAudioOutputMuted = mutes }
            }
        }
        if let muted {
            adjustment.muted = muted
            if step == nil { coreAudioOutputMuted = muted }
        }
        pendingOutputAdjustment = adjustment
        previous?.completion(.superseded)
        drainOutputAdjustment()
    }

    /// A key reads the output before stepping. Keys wait for the previous
    /// write and its readback, so a USB device's rounded level becomes the
    /// starting point for the next press. Like macOS, a muted output steps
    /// from its stored level and unmutes; `level` receives zero only when
    /// that stored level is itself silent. A monitor's speakers keep their
    /// own rule: a raise there starts from zero while muted.
    func requestOutputStep(level: @escaping (Double) -> Double, raises: Bool = false,
                           completion: @escaping (OutputKeyResult) -> Void = { _ in }) {
        if let monitor = monitorOutput {
            BrightnessService.shared.requestSpeakers(.step(levels: [level], raises: raises),
                                                     target: monitor.target, requiresKeys: true) {
                completion($0 ? .applied : .unconfirmed)
            }
            return
        }
        enqueueOutputKey(OutputStep(level: level, completion: completion),
                         isAvailable: coreAudioOutputVolume != nil)
    }

    /// The mute key rides the same read and queue as the volume keys, so it
    /// toggles the state the output reports now. A following volume key waits
    /// for that toggle and then reads the resulting audible level.
    func requestOutputMuteToggle(completion: @escaping (OutputKeyResult) -> Void = { _ in }) {
        if let monitor = monitorOutput {
            guard monitor.canToggleMute else { completion(.fallback); return }
            BrightnessService.shared.requestSpeakers(.toggleMute, target: monitor.target, requiresKeys: true) {
                completion($0 ? .applied : .unconfirmed)
            }
            return
        }
        enqueueOutputKey(OutputStep(level: nil, completion: completion),
                         isAvailable: coreAudioOutputMuted != nil)
    }

    private func enqueueOutputKey(_ step: OutputStep, isAvailable: Bool) {
        guard outputControlListenerDevice != nil, isAvailable else {
            step.completion(.fallback)
            return
        }
        queuedOutputSteps.append(step)
        readOutputForQueuedKeys()
    }

    private func readOutputForQueuedKeys() {
        guard let device = outputControlListenerDevice, !queuedOutputSteps.isEmpty,
              !outputStepReadInFlight else { return }
        guard !hasCurrentOutputAdjustment else { return }
        outputStepReadInFlight = true
        let readGeneration = outputStepReadGeneration
        let lifetime = outputControlLock.withLock { outputControlLifetime }
        halQueue.async { [weak self] in
            let isDefault = Self.defaultOutputDeviceID() == device
            let volume = isDefault && Self.hasSettableOutputVolume(for: device)
                ? Self.outputVolume(for: device).map(Double.init)
                : nil
            let muted = isDefault ? Self.outputMuted(for: device) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                let current = self.outputControlListenerDevice == device
                    && self.outputControlLock.withLock { self.outputControlLifetime == lifetime }
                // Removing the old listeners already settled that lifetime's
                // keys. Its callback must not drain the new output's queue.
                guard current else { return }
                self.outputStepReadInFlight = false
                guard isDefault else {
                    // Both mute and volume belong to the output that was
                    // selected when pressed. Never replay either on its replacement.
                    self.settleQueuedOutputSteps(result: .superseded)
                    if current { self.scheduleListenerRefresh() }
                    return
                }
                // A direct control change since the read began already set
                // the level these keys continue from, read or not. A control
                // the default output lacks leaves its keys to the system; the
                // others still apply.
                let superseded = self.outputStepReadGeneration != readGeneration
                let fresh = !superseded && !self.hasCurrentOutputAdjustment
                if fresh {
                    if self.coreAudioOutputVolume != volume { self.coreAudioOutputVolume = volume }
                    if self.coreAudioOutputMuted != muted { self.coreAudioOutputMuted = muted }
                }
                self.applyQueuedOutputSteps()
            }
        }
    }

    private func settleQueuedOutputSteps(result: OutputKeyResult) {
        let steps = queuedOutputSteps
        queuedOutputSteps.removeAll()
        for step in steps { step.completion(result) }
    }

    /// Apply one key at a time. The driver's accepted level, rather than the
    /// requested scalar, is needed before the next key can choose its target.
    private func applyQueuedOutputSteps() {
        guard !hasCurrentOutputAdjustment, !queuedOutputSteps.isEmpty else { return }
        let step = queuedOutputSteps.removeFirst()
        if let level = step.level, let volume = coreAudioOutputVolume {
            let target = level(MixerRoutingSupport.outputKeyStart(volume: volume, muted: coreAudioOutputMuted))
            guard target.isFinite else {
                step.completion(.fallback)
                applyQueuedOutputSteps()
                return
            }
            enqueueOutputAdjustment(volume: target, step: step, completion: step.completion)
        } else if step.level == nil, let muted = coreAudioOutputMuted {
            enqueueOutputAdjustment(muted: !muted, step: step, completion: step.completion)
        } else {
            step.completion(.fallback)
            applyQueuedOutputSteps()
        }
    }

    private func isCurrentOutputAdjustment(_ adjustment: OutputAdjustment) -> Bool {
        outputControlLock.withLock { outputControlLifetime == adjustment.lifetime }
    }

    private var hasCurrentOutputAdjustment: Bool {
        pendingOutputAdjustment != nil || outputWriteInFlight.map(isCurrentOutputAdjustment) == true
    }

    private func applyOutputControls(volume: Double?, muted: Bool?) {
        guard !hasCurrentOutputAdjustment else { return }
        if coreAudioOutputVolume != volume { coreAudioOutputVolume = volume }
        if coreAudioOutputMuted != muted { coreAudioOutputMuted = muted }
    }

    private func isCurrentOutputKey(_ adjustment: OutputAdjustment) -> Bool {
        outputControlLock.withLock {
            outputControlLifetime == adjustment.lifetime && outputKeyGeneration == adjustment.keyGeneration
        }
    }

    private func drainOutputAdjustment() {
        guard outputWriteInFlight == nil, let adjustment = pendingOutputAdjustment else { return }
        pendingOutputAdjustment = nil
        guard isCurrentOutputAdjustment(adjustment), outputControlListenerDevice == adjustment.device else {
            adjustment.completion(.superseded)
            return
        }
        outputWriteInFlight = adjustment
        halQueue.async { [weak self] in
            guard let self else { return }
            if adjustment.step != nil {
                self.beginOutputKeyAdjustment(adjustment)
                return
            }
            let device = adjustment.device
            guard self.isCurrentOutputAdjustment(adjustment), Self.defaultOutputDeviceID() == device else {
                self.finishOutputAdjustment(adjustment, result: .superseded)
                return
            }
            var confirmation = adjustment
            // A coarse output may round a slider too. This is only an ACK
            // target; the slider still writes exactly the level requested.
            if let volume = adjustment.volume, Self.requiresQuantizedOutputKeys(for: device),
               let current = Self.outputVolume(for: device).map(Double.init),
               Self.hasSettableScalarOutput(for: device, matching: current),
               let converted = Self.quantizedOutputVolume(volume, for: device),
               converted.isFinite, (0...1).contains(converted) {
                confirmation.volume = converted
            }
            var success = self.isCurrentOutputAdjustment(adjustment) && Self.defaultOutputDeviceID() == device
            if success, let volume = adjustment.volume { success = Self.setOutputVolume(Float(volume), for: device) }
            let volumeWritten = success && adjustment.volume != nil
            if success, let muted = adjustment.muted, self.isCurrentOutputAdjustment(adjustment),
               Self.defaultOutputDeviceID() == device {
                success = Self.setOutputMuted(muted, for: device)
            }
            if success || volumeWritten { self.confirmDirectOutputAdjustment(confirmation) }
            else { self.finishOutputAdjustment(adjustment, result: .fallback) }
        }
    }

    private static func outputAdjustmentIsConfirmed(_ adjustment: OutputAdjustment,
                                                    volume: Double?, muted: Bool?) -> Bool {
        if let expected = adjustment.volume,
           volume.map({ $0.isFinite && abs($0 - expected) < 0.005 }) != true { return false }
        if let expected = adjustment.muted, muted != expected { return false }
        return true
    }

    /// Volume and mute for the device one mixer slider row drives.
    ///
    /// Written against that device's own AudioObjectID rather than the
    /// default, so a second slider on a different output adjusts that output
    /// and leaves the first one alone. Rows following the default resolve to
    /// the default device, which is what the single slider has always driven.
    func outputDeviceID(forSliderAt index: Int) -> AudioObjectID? {
        guard outputSliderDevices.indices.contains(index) else { return nil }
        return outputSliderDevices[index]
    }

    /// The output a row is assigned to, or nil when it follows the system
    /// default. Only routable devices count: a row cannot be pointed at a
    /// device the mixer does not list.
    func sliderDeviceUID(at index: Int) -> String? {
        guard index >= 0, index < outputSliders.count else { return nil }
        return outputSliders[index].deviceUID
    }

    /// Sets one row's device level, clamped to 0...1 the way the device's own
    /// scalar is. Asking for sound unmutes, the same rule the volume keys
    /// follow, so a slider cannot be moved to a level nobody can hear.
    @discardableResult
    func setOutputSliderVolume(_ volume: Double, at index: Int) -> Bool {
        guard volume.isFinite, outputSliders.indices.contains(index) else { return false }
        let clamped = min(max(volume, 0), 1)
        guard let device = outputDeviceID(forSliderAt: index) else {
            scheduleListenerRefresh()
            return false
        }
        if device == outputControlDeviceID, monitorOutput == nil {
            // A second row can follow the default too. Share the current
            // key/slider queue so an older volume-key write cannot undo it.
            requestOutputAdjustment(volume: clamped)
            return true
        }
        guard Self.setOutputVolume(Float32(clamped), for: device) else {
            scheduleListenerRefresh()
            return false
        }
        _ = Self.setOutputMuted(MixerRoutingSupport.mutesOutput(atVolume: clamped), for: device)
        applyOutputSlider(at: index)
        return true
    }

    /// Points a row at an output, or back at the system default with nil. The
    /// choice is remembered per row, so two rows can sit on two outputs and
    /// each keeps its own level.
    func setOutputSliderDeviceUID(_ uid: String?, at index: Int) {
        guard index >= 0 else { return }
        let sanitized = Defaults.sanitizedAppOutputDeviceUID(uid)
        guard sanitized != nil || uid == nil else { return }
        var stored = storedOutputSliderDevices()
        if let sanitized {
            stored[index] = sanitized
        } else {
            // Clearing the row lets it follow the system default again, so a
            // later default change keeps moving the row with it.
            stored.removeValue(forKey: index)
        }
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: stored.map { (String($0.key), $0.value) }),
            forKey: DefaultsKey.mixerOutputSliderDevices)
        rebuildOutputSliders()
        // A row that changed device needs to hear about its new device's level.
        scheduleListenerRefresh()
    }

    /// Asks for a different number of sliders, from Settings or from the panel.
    /// The request is clamped to what this screen allows, so asking for more
    /// than fits leaves the mixer with what fits rather than overflowing.
    @discardableResult
    func requestOutputSliderCount(_ count: Int) -> Int {
        // The one place the stored count is written: the user asked for this.
        let clamped = MixerRoutingSupport.MixerOutputSliders.storeCount(
            count,
            maximumCount: maximumOutputSliderCount
                ?? MixerRoutingSupport.MixerOutputSliders.hardMaximumCount,
            defaults: .standard,
            key: DefaultsKey.mixerOutputSliderCount)
        _ = MixerRoutingSupport.MixerOutputSliders.persistedDeviceUIDs(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerOutputSliderDevices) ?? [:],
            count: clamped, defaults: .standard, key: DefaultsKey.mixerOutputSliderDevices)
        applyRequestedSliderCount()
        return clamped
    }

    /// How many sliders the panel may offer. The panel measures the display and
    /// calls this; until it does, the stored count is clamped only by the hard
    /// ceiling so the stepper has something to show.
    func updateOutputSliderLimit(maximumCount: Int) {
        guard maximumOutputSliderCount != maximumCount else {
            applyRequestedSliderCount()
            return
        }
        maximumOutputSliderCount = maximumCount
        applyRequestedSliderCount()
    }

    /// The user's stored choice, clamped to what this screen allows. The stored
    /// preference is the source of truth; `requestedOutputSliderCount` is only
    /// ever its clamped form, so reading either gives the same answer.
    private var effectiveSliderCount: Int {
        // Other sound features share this service; uninstalling the mixer
        // must stop its extra rows and their device observers.
        guard AppFeature.mixer.isAvailable else { return 1 }
        return MixerRoutingSupport.MixerOutputSliders.displayedCount(
            stored: UserDefaults.standard.integer(forKey: DefaultsKey.mixerOutputSliderCount),
            maximumCount: maximumOutputSliderCount
                ?? MixerRoutingSupport.MixerOutputSliders.hardMaximumCount)
    }

    /// Publishes the count this screen allows, without touching the stored
    /// preference. Clamping on read is what keeps the rows on screen; writing
    /// the clamped number back would make the ceiling permanent, so a count
    /// set on a large display would be lost for good the moment the menu bar
    /// icon moved to a smaller one. The stored value stays what the user
    /// asked for and comes back with the display.
    private func applyRequestedSliderCount() {
        let count = effectiveSliderCount
        if requestedOutputSliderCount != count { requestedOutputSliderCount = count }
        rebuildOutputSliders()
    }

    /// Reading on a smaller display must preserve the hidden rows' routes.
    /// Only requestOutputSliderCount trims assignments after an explicit edit.
    private func storedOutputSliderDevices() -> [Int: String] {
        let raw = UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerOutputSliderDevices) ?? [:]
        let count = MixerRoutingSupport.MixerOutputSliders.sanitizedCount(
            UserDefaults.standard.integer(forKey: DefaultsKey.mixerOutputSliderCount),
            maximumCount: MixerRoutingSupport.MixerOutputSliders.hardMaximumCount)
        return MixerRoutingSupport.MixerOutputSliders.sanitizedStoredUIDs(raw, count: count)
    }

    /// Rebuilds every row from the stored assignment and what the HAL reports
    /// now. Runs after a HAL refresh and after a row changes, so the rows and
    /// the devices behind them cannot drift apart.
    func rebuildOutputSliders() {
        let count = effectiveSliderCount
        let uids = MixerRoutingSupport.MixerOutputSliders.resolvedDeviceUIDs(
            storedUIDs: storedOutputSliderDevices(), count: count,
            availableUIDs: Set(outputDevices.map(\.uid)))
        // Resolve the routing on main before handing only immutable device IDs
        // to the HAL queue. A device/default change invalidates the whole read.
        let defaultDevice = outputControlDeviceID
        let devices = uids.map { uid in
            uid.flatMap { selected in outputDevices.first { $0.uid == selected }?.audioObjectID }
                ?? defaultDevice
        }
        let next = uids.enumerated().map { index, uid in
            let previous = outputSliders.indices.contains(index)
                && outputSliderDevices.indices.contains(index)
                && outputSliderDevices[index] == devices[index]
                && outputSliders[index].deviceUID == uid ? outputSliders[index] : nil
            return MixerOutputSlider(index: index, deviceUID: uid,
                                     volume: previous?.volume, muted: previous?.muted)
        }
        outputSliderDevices = devices
        let ticket = outputSliderReads.begin(devices: devices)
        if outputSliders != next { outputSliders = next }
        // Extra rows get independent observers, removed when no longer visible.
        // Include the default if an extra row follows it: the key-control
        // listener updates the first row, not these per-device snapshots.
        syncOutputSliderListeners(devices: Set(devices.dropFirst().compactMap { $0 }))
        halQueue.async { [weak self] in
            let read = zip(next, devices).map { slider, device -> MixerOutputSlider in
                guard let device else { return slider }
                var updated = slider
                updated.volume = Self.hasSettableOutputVolume(for: device)
                    ? Self.outputVolume(for: device).map(Double.init) : nil
                updated.muted = Self.outputMuted(for: device)
                return updated
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.outputSliderReads.isCurrent(ticket) else { return }
                if self.outputSliders != read { self.outputSliders = read }
            }
        }
    }

    private func syncOutputSliderListeners(devices: Set<AudioObjectID>) {
        for device in Set(outputSliderListeners.keys).subtracting(devices) {
            for var address in outputSliderListeners.removeValue(forKey: device) ?? [] {
                AudioObjectRemovePropertyListener(device, &address, Self.listenerCallback, listenerClient)
            }
        }
        for device in devices.subtracting(outputSliderListeners.keys) {
            var addresses: [AudioObjectPropertyAddress] = []
            for selector in Self.outputVolumeSelectors + [kAudioDevicePropertyMute] {
                var address = AudioObjectPropertyAddress(mSelector: selector,
                    mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
                if AudioObjectHasProperty(device, &address),
                   AudioObjectAddPropertyListener(device, &address, Self.listenerCallback, listenerClient) == noErr {
                    addresses.append(address)
                }
            }
            if !addresses.isEmpty { outputSliderListeners[device] = addresses }
        }
    }

    /// Single-row confirmations use the same captured routing and generation
    /// check as full reads; an old confirmation cannot overwrite a new route.
    private func applyOutputSlider(at index: Int) {
        guard outputSliders.indices.contains(index) else { return }
        rebuildOutputSliders()
    }

    /// Keep keys behind a slider until all requested properties are observed.
    /// Unlike a mute key, even a silent slider must wait for its volume ACK.
    private func confirmDirectOutputAdjustment(_ adjustment: OutputAdjustment, remainingReads: Int = 3) {
        guard isCurrentOutputAdjustment(adjustment), Self.defaultOutputDeviceID() == adjustment.device else {
            finishOutputAdjustment(adjustment, result: .superseded)
            return
        }
        let volume = Self.outputVolume(for: adjustment.device).map(Double.init)
        let muted = Self.outputMuted(for: adjustment.device)
        if Self.outputAdjustmentIsConfirmed(adjustment, volume: volume, muted: muted) {
            finishOutputAdjustment(adjustment, result: .applied)
        } else if remainingReads > 0 {
            halQueue.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.confirmDirectOutputAdjustment(adjustment, remainingReads: remainingReads - 1)
            }
        } else {
            finishOutputAdjustment(adjustment, result: .unconfirmed)
        }
    }

    private func finishOutputAdjustment(_ adjustment: OutputAdjustment, result: OutputKeyResult,
                                        volume: Double? = nil, muted: Bool? = nil) {
        // This method runs on the HAL queue. A listener may not have reached
        // main yet when the default changes during a read or a failed write.
        let result = Self.defaultOutputDeviceID() == adjustment.device ? result : .superseded
        if result == .unconfirmed || (adjustment.step != nil && result == .fallback) {
            // Unconfirmed writes must not leave future keys on an ineffective
            // path. Later presses go native; never replay a key whose write
            // was accepted and may still arrive late.
            outputControlLock.withLock {
                if outputControlLifetime == adjustment.lifetime,
                   adjustment.step == nil || outputKeyGeneration == adjustment.keyGeneration {
                    nativeOutputKeyLifetime = adjustment.lifetime
                }
            }
        }
        DispatchQueue.main.async {
            self.outputWriteInFlight = nil
            let current = adjustment.step == nil ? self.isCurrentOutputAdjustment(adjustment)
                : self.isCurrentOutputKey(adjustment)
            let result = current ? result : .superseded
            if adjustment.step == nil, result == .unconfirmed, self.pendingOutputAdjustment == nil {
                // These keys arrived while the slider was awaiting an ACK.
                // Consume them before its callback can enqueue a new press.
                // New presses use the native path, without an indefinite
                // barrier that depends on matching an old slider target.
                self.settleQueuedOutputSteps(result: .unconfirmed)
            }
            if result == .applied, adjustment.step != nil, self.pendingOutputAdjustment == nil {
                self.applyOutputControls(volume: volume, muted: muted)
            }
            adjustment.completion(result)
            if self.pendingOutputAdjustment != nil {
                self.drainOutputAdjustment()
            } else if current, result != .superseded {
                self.readOutputForQueuedKeys()
                self.scheduleOutputControlRefresh(for: adjustment.device)
            } else {
                // The default changed before its listener arrived. These
                // queued keys still belong to the same, superseded output.
                if current { self.settleQueuedOutputSteps(result: .superseded) }
                self.scheduleListenerRefresh()
            }
        }
    }

    /// Choose the device's next representable level before writing anything.
    /// A successful HAL write may finish asynchronously, so an unchanged
    /// immediate readback must never trigger a second, louder request.
    private func beginOutputKeyAdjustment(_ adjustment: OutputAdjustment) {
        let device = adjustment.device
        guard isCurrentOutputKey(adjustment), Self.defaultOutputDeviceID() == device else {
            finishOutputAdjustment(adjustment, result: .superseded)
            return
        }
        if outputControlLock.withLock({ nativeOutputKeyLifetime == adjustment.lifetime }) {
            finishOutputAdjustment(adjustment, result: .fallback)
            return
        }
        let muted = Self.outputMuted(for: device)
        let volume = Self.outputVolume(for: device).map(Double.init)
        guard let step = adjustment.step else { return }
        if let level = step.level {
            guard let volume, volume.isFinite else {
                finishOutputAdjustment(adjustment, result: .fallback)
                return
            }
            guard let target = Self.outputKeyVolumeTarget(for: device, from: volume, muted: muted, level: level) else {
                finishOutputAdjustment(adjustment, result: .fallback)
                return
            }
            guard isCurrentOutputKey(adjustment), Self.defaultOutputDeviceID() == device else {
                finishOutputAdjustment(adjustment, result: .superseded)
                return
            }
            let changesVolume = abs(target.volume - volume) >= 0.0001
            if changesVolume {
                let success = target.usesScalar ? Self.setOutputScalarVolume(target.volume, for: device)
                    : Self.setOutputVolume(Float(target.volume), for: device, permitsFallback: false)
                guard success else {
                    finishOutputAdjustment(adjustment, result: .fallback)
                    return
                }
            }
            confirmOutputKeyAdjustment(OutputKeyWrite(adjustment: adjustment, expectedVolume: target.volume,
                                                       volumeTolerance: target.usesScalar ? 0.0001 : 0.005,
                                                       muted: target.muted, volumeWritten: changesVolume))
        } else if let muted {
            confirmOutputKeyAdjustment(OutputKeyWrite(adjustment: adjustment, expectedVolume: nil,
                                                       muted: !muted, volumeWritten: false))
        } else {
            finishOutputAdjustment(adjustment, result: .fallback)
        }
    }

    /// Hold this key's place in the queue while the HAL applies its write.
    /// Retries only read. A timeout after an accepted write consumes the key
    /// without replay or confirmation, since that write can still arrive late.
    private func confirmOutputKeyAdjustment(_ pending: OutputKeyWrite, remainingReads: Int = 3) {
        var write = pending
        let adjustment = write.adjustment
        let device = adjustment.device
        guard isCurrentOutputKey(adjustment), Self.defaultOutputDeviceID() == device else {
            finishOutputAdjustment(adjustment, result: .superseded)
            return
        }
        let actual = Self.outputVolume(for: device).map(Double.init)
        // A regular output may report whole percentages. Accept that
        // rounding, but never unmute an unchanged high scalar or a level the
        // UI still considers silence. An explicit mute needs no scalar ACK.
        if let expected = write.expectedVolume, write.muted != true,
           actual.map({ $0.isFinite && abs($0 - expected) < write.volumeTolerance
               && (write.muted != false || !MixerRoutingSupport.mutesOutput(atVolume: $0)) }) != true {
            scheduleOutputKeyConfirmation(write, remainingReads: remainingReads)
            return
        }
        var actualMuted = Self.outputMuted(for: device)
        if let muted = write.muted, actualMuted != muted {
            if !write.muteWritten {
                // In particular, never unmute a stale, higher stored volume
                // before the requested low volume has been read back.
                guard isCurrentOutputKey(adjustment), Self.defaultOutputDeviceID() == device else {
                    finishOutputAdjustment(adjustment, result: .superseded)
                    return
                }
                guard Self.setOutputMuted(muted, for: device) else {
                    finishOutputAdjustment(adjustment, result: write.volumeWritten ? .unconfirmed : .fallback)
                    return
                }
                write.muteWritten = true
                actualMuted = Self.outputMuted(for: device)
            }
            guard actualMuted == muted else {
                scheduleOutputKeyConfirmation(write, remainingReads: remainingReads)
                return
            }
        }
        guard isCurrentOutputKey(adjustment), Self.defaultOutputDeviceID() == device else {
            finishOutputAdjustment(adjustment, result: .superseded)
            return
        }
        finishOutputAdjustment(adjustment, result: .applied, volume: actual, muted: actualMuted)
    }

    private func scheduleOutputKeyConfirmation(_ write: OutputKeyWrite, remainingReads: Int) {
        guard remainingReads > 0 else {
            finishOutputAdjustment(write.adjustment, result: .unconfirmed)
            return
        }
        halQueue.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            self?.confirmOutputKeyAdjustment(write, remainingReads: remainingReads - 1)
        }
    }

    /// Some USB drivers expose plateaus through scalar/dB conversion. Use
    /// those only as a target hint, with mandatory readback after the write.
    /// Continuous or missing USB conversions go native before any write;
    /// regular outputs keep their ordinary scalar request and balance.
    private static func outputKeyVolumeTarget(for device: AudioObjectID, from volume: Double,
                                              muted: Bool?, level: (Double) -> Double)
        -> (volume: Double, muted: Bool?, usesScalar: Bool)? {
        guard volume.isFinite, (0...1).contains(volume) else { return nil }
        let from = MixerRoutingSupport.outputKeyStart(volume: volume, muted: muted)
        let requested = level(from)
        guard requested.isFinite else { return nil }
        let first = min(1, max(0, requested))
        if first == from {
            return (volume, muted == nil ? nil : MixerRoutingSupport.mutesOutput(atVolume: first), false)
        }
        guard requiresQuantizedOutputKeys(for: device) else {
            return (first, muted == nil ? nil : MixerRoutingSupport.mutesOutput(atVolume: first), false)
        }
        guard hasSettableScalarOutput(for: device, matching: volume) else { return nil }
        let direction = first > from ? 1.0 : -1.0
        var targets = [first]
        // Production keys advance by 1/16 or 1/64. No HAL calls in this loop.
        while targets.count < 64, let last = targets.last, last > 0, last < 1 {
            let next = level(last)
            guard next.isFinite else { return nil }
            let clamped = min(1, max(0, next))
            guard (clamped - last) * direction > 0 else { return nil }
            targets.append(clamped)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.05
        var queries = 0
        func converted(_ target: Double) -> Double? {
            guard queries < 11, ProcessInfo.processInfo.systemUptime <= deadline else { return nil }
            queries += 1
            guard let value = quantizedOutputVolume(target, for: device), value.isFinite,
                  (0...1).contains(value), ProcessInfo.processInfo.systemUptime <= deadline else { return nil }
            return value
        }
        guard let baseline = converted(volume), abs(baseline - volume) < 0.0001 else { return nil }
        // Equivalence alone does not promise a hardware step. Require an
        // observed plateau, not just a successful continuous round trip.
        let probe = volume >= 1.0 / 1024 ? volume - 1.0 / 1024 : volume + 1.0 / 1024
        guard let nearby = converted(probe), abs(nearby - baseline) < 0.0001,
              let initial = converted(first), (initial - from) * direction >= -0.0001 else { return nil }
        func advances(_ value: Double, at index: Int) -> Bool {
            if muted != nil, MixerRoutingSupport.mutesOutput(atVolume: targets[index]) { return true }
            return (value - from) * direction >= 0.0001
                && (direction < 0 || !MixerRoutingSupport.mutesOutput(atVolume: value))
        }
        var chosen = initial
        var index = 0
        if !advances(initial, at: 0) {
            var low = 0
            var high = targets.count - 1
            guard high > low, let end = converted(targets[high]), advances(end, at: high),
                  (end - initial) * direction >= 0 else { return nil }
            var lowValue = initial
            var highValue = end
            while high - low > 1 {
                let middle = (low + high) / 2
                guard let value = converted(targets[middle]),
                      (value - lowValue) * direction >= -0.0001,
                      (highValue - value) * direction >= -0.0001 else { return nil }
                if advances(value, at: middle) { high = middle; highValue = value }
                else { low = middle; lowValue = value }
            }
            index = high
            chosen = highValue
        }
        guard let canonical = converted(chosen), abs(canonical - chosen) < 0.0001 else { return nil }
        let mutes = MixerRoutingSupport.mutesOutput(atVolume: targets[index])
            || MixerRoutingSupport.mutesOutput(atVolume: chosen)
        return (chosen, muted == nil ? nil : mutes, true)
    }

    private static func requiresQuantizedOutputKeys(for device: AudioObjectID, ifTransportUnknown: Bool = true) -> Bool {
        var transport: UInt32 = 0
        guard read(device, kAudioDevicePropertyTransportType, &transport) else { return ifTransportUnknown }
        return transport == kAudioDeviceTransportTypeUSB
    }

    private static func volumeStepsNeedNativeKeys(for device: AudioObjectID?) -> Bool {
        guard let device else { return false }
        return requiresQuantizedOutputKeys(for: device, ifTransportUnknown: false)
            && !hasSettableMainOutputScalar(for: device)
    }

    private static func hasSettableMainOutputScalar(for device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address)
            && AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    /// Virtual main volume can aggregate channels while preserving balance.
    /// Its curve must not be inferred from one channel's conversion. Only a
    /// matching, settable main scalar is eligible for the single-write path.
    private static func hasSettableScalarOutput(for device: AudioObjectID, matching volume: Double) -> Bool {
        var actual: Float32 = 0
        return hasSettableMainOutputScalar(for: device)
            && read(device, kAudioDevicePropertyVolumeScalar, &actual, scope: kAudioObjectPropertyScopeOutput)
            && actual.isFinite && abs(Double(actual) - volume) < 0.0001
    }

    private static func quantizedOutputVolume(_ volume: Double, for device: AudioObjectID) -> Double? {
        var value = Float32(volume)
        for selector in [kAudioDevicePropertyVolumeScalarToDecibels, kAudioDevicePropertyVolumeDecibelsToScalar] {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectHasProperty(device, &address),
                  AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr,
                  size == UInt32(MemoryLayout<Float32>.size), value.isFinite else { return nil }
        }
        return Double(value)
    }

    private static func setOutputScalarVolume(_ volume: Double, for device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value = Float32(volume)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    /// The app row reserves 100% for this gain range.
    private func isUnity(_ volume: Double) -> Bool { MixerRoutingSupport.isUnity(volume) }

    func canResetVolume(for app: MixerApp) -> Bool {
        guard !app.isBypassed else { return false }
        return !isUnity(app.volume) || (engines[app.id] != nil && !appNeedsEngine(app))
    }

    func resetVolume(for app: MixerApp) {
        setVolume(1, for: app, keepingUnityTap: false)
    }

    func setVolume(_ volume: Double, for app: MixerApp, keepingUnityTap: Bool = true,
                   togglingMute: Bool = false) {
        guard !stopped, let index = apps.firstIndex(where: { $0.id == app.id }),
              apps[index].accepts(app) else { return }
        var updated = apps[index]
        var clamped = Defaults.sanitizedAppVolume(volume)
        if togglingMute {
            guard (updated.volume > 0.001) == (app.volume > 0.001) else { return }
            // A drag can cross zero repeatedly with one binding. Only a
            // separate mute command ends that binding's authority.
            updated.volumeControlID = UUID()
            if updated.volume <= 0.001 {
                clamped = updated.mutedRequest ?? lastAudibleVolume[app.id] ?? 1
            }
        }
        engineRecovery.clear(app.id)
        let engine = engines[app.id]
        let needsReplacement = engine.map {
            !updated.canConfirm(on: $0)
        } ?? (updated.awaitingOutput || builds.pending[app.id] != nil
              || (updated.selectedOutputDeviceUID != nil && !updated.outputDeviceUnavailable))
        let switching = needsReplacement || updated.pendingVolume != nil || updated.defaultChange != nil
        let safe = updated.safeVolume
        if clamped > 0.001 {
            updated.mutedRequest = nil
        } else {
            // On the first edit after launch the stored level may be the
            // only record of what was safe on the previous output.
            if safe > 0.001 { lastAudibleVolume[app.id] = safe }
            if updated.volume > 0.001, updated.pendingVolume != nil {
                updated.mutedRequest = updated.volume
            }
        }
        updated.pendingVolume = switching && clamped > safe
            ? MixerApp.PendingVolume(safeVolume: safe, keepingUnityTap: keepingUnityTap) : nil
        updated.volume = clamped
        // A tap can already be playing while the main thread is saving a
        // preference. Lower every copy still carrying this app first.
        if let engine { updated.limitGain(on: engine) }
        if let build = builds.pending[app.id] {
            if updated.matches(build.configuration), appNeedsEngine(updated) {
                build.gainBox.updatePendingGain(updated.gain)
            } else {
                builds.invalidate(app.id)
            }
        }
        if updated.pendingVolume == nil {
            if isUnity(clamped) { updated.awaitingOutput = false }
            persistVolume(clamped, for: updated)
            if clamped > 0.001 { lastAudibleVolume[app.id] = clamped }
        }
        apps[index] = updated
        applyRouting(for: updated, keepingUnityTap: keepingUnityTap)
        if updated.pendingVolume != nil, let engine, updated.matches(engine) {
            engine.gainBox.requireRender()
        }
        // Changing gain alone cannot revive a stalled aggregate. Check the
        // render path as well, including when the HAL snapshot did not change.
        reconcileEngines(with: apps)
    }

    func setOutputDeviceUID(_ uid: String?, for app: MixerApp) {
        guard !stopped, let index = apps.firstIndex(where: { $0.id == app.id }),
              apps[index].accepts(app) else { return }
        if uid == MixerRoutingSupport.airPlaySpeakerChoiceID {
            chooseAirPlaySpeaker(for: app)
            return
        }
        engineRecovery.clear(app.id)
        let sanitized = Defaults.sanitizedAppOutputDeviceUID(uid)
        var updated = apps[index]
        applyOutputRoute(to: &updated,
                         selectedUID: sanitized,
                         availableUIDs: MixerRoutingSupport.routableOutputUIDs(
                            outputDevices.map(\.uid),
                            airPlayConnected: AirPlayRouteManager.isSpeakerConnected),
                         defaultUID: currentOutputDeviceUID)
        if !updated.hasSameControls(as: app) || updated.defaultChange != nil {
            apps[index].cancelHandoff(on: engines[app.id], builds: &builds)
            updated.changeOutput()
        }
        persistOutputDeviceUID(sanitized, for: app)
        refresh.discardInFlight()
        if let sanitized, MixerRoutingSupport.isAirPlaySentinel(sanitized), !AirPlayRouteManager.shared.isConnected {
            // After the menu that asked for it closes, so the list opens at the pointer.
            DispatchQueue.main.async { AirPlayRouteManager.shared.presentPicker() }
        }
        apps[index] = updated
        applyRouting(for: updated, keepingUnityTap: false)
        refreshApps()
    }

    /// Choosing a speaker from an app's menu sends that app to AirPlay too,
    /// and opens the speaker list even while one is already picked.
    private func chooseAirPlaySpeaker(for app: MixerApp) {
        let routed = app.selectedOutputDeviceUID.map(MixerRoutingSupport.isAirPlaySentinel) == true
        let connected = AirPlayRouteManager.shared.isConnected
        // Without a speaker, routing the app opens the list on its own.
        if !routed { setOutputDeviceUID(AirPlayRouteManager.airPlaySentinelUID, for: app) }
        if routed || connected {
            DispatchQueue.main.async { AirPlayRouteManager.shared.presentPicker() }
        }
    }

    @discardableResult
    func setUniversalOutputDeviceUID(_ uid: String) -> Bool {
        setDefaultOutputDeviceUID(uid)
    }

    /// Priority changes only the normal system default. Unlike the manual
    /// universal picker, this must not erase explicit per-app routes or
    /// block the main thread while a device is being reconfigured.
    func setPriorityOutputDeviceUID(_ uid: String) {
        guard let sanitized = Defaults.sanitizedAppOutputDeviceUID(uid),
              let device = outputDevices.first(where: {
                  $0.uid == sanitized && $0.canBeDefaultOutput
              }) else {
            outputSwitchError = L10n.shared.s.mixerOutputUnavailable
            refreshApps()
            return
        }

        halQueue.async { [weak self] in
            let status = Self.setDefaultDevice(
                device.audioObjectID,
                selector: kAudioHardwarePropertyDefaultOutputDevice)
            DispatchQueue.main.async {
                guard let self, self.listenerInstalled else { return }
                if status == noErr {
                    if self.outputSwitchError != nil { self.outputSwitchError = nil }
                    self.apps = MixerApp.switchingDefault(self.apps, from: self.currentOutputDeviceUID,
                                                          to: device.uid, keepingSelections: true,
                                                          engines: self.engines, builds: &self.builds)
                    self.reconcileAfterOutputSwitch = true
                } else {
                    let message = "OSStatus \(status)"
                    if self.outputSwitchError != message { self.outputSwitchError = message }
                }
                // Let the HAL snapshot publish the actual default. Some
                // devices apply a successful write after a short delay, so an
                // immediate read-back would report a false picker error.
                self.refresh.discardInFlight()
                self.refreshApps()
            }
        }
    }

    @discardableResult
    private func setDefaultOutputDeviceUID(_ uid: String) -> Bool {
        guard let sanitized = Defaults.sanitizedAppOutputDeviceUID(uid),
              let device = outputDevices.first(where: { $0.uid == sanitized && $0.canBeDefaultOutput }) else {
            outputSwitchError = L10n.shared.s.mixerOutputUnavailable
            refreshApps()
            return false
        }

        let status = Self.setDefaultDevice(device.audioObjectID,
                                           selector: kAudioHardwarePropertyDefaultOutputDevice)
        guard status == noErr else {
            outputSwitchError = "OSStatus \(status)"
            refreshApps()
            return false
        }

        outputSwitchError = nil
        apps = MixerApp.switchingDefault(apps, from: currentOutputDeviceUID,
                                         to: device.uid, keepingSelections: false,
                                         engines: engines, builds: &builds)
        reconcileAfterOutputSwitch = true
        // The default app output just changed by this app's own hand, so a refresh
        // still reading the previous devices is thrown away; the one at the end
        // of this method replaces it.
        refresh.discardInFlight()
        let savedOutputUIDs = savedOutputDeviceUIDs()
        let preferences = MixerRoutingSupport.preferencesAfterUniversalOutputSwitch(
            outputDeviceUIDs: savedOutputUIDs,
            volumes: savedVolumes(),
            switchSucceeded: true)
        persistOutputDeviceUIDs(preferences.outputDeviceUIDs)
        sessionRoutes.removeAll()
        // A second shortcut press can precede the HAL snapshot. Cycle from
        // the successful choice, while the per-app routes await that read.
        currentOutputDeviceUID = device.uid

        // Publish app routes and reconcile from the next HAL snapshot, which
        // knows which apps actually followed the change. Dropping their old taps
        // before that read can return a Wine game to the speakers at 100%.
        refreshApps()
        return true
    }

    @discardableResult
    func setSystemSoundOutputDeviceUID(_ uid: String) -> Bool {
        guard let sanitized = Defaults.sanitizedAppOutputDeviceUID(uid),
              let device = outputDevices.first(where: {
                  $0.uid == sanitized && $0.canBeDefaultSystemOutput
              }) else {
            outputSwitchError = L10n.shared.s.mixerOutputUnavailable
            refreshApps()
            return false
        }

        let status = Self.setDefaultDevice(
            device.audioObjectID,
            selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
        guard status == noErr else {
            outputSwitchError = "OSStatus \(status)"
            refreshApps()
            return false
        }

        outputSwitchError = nil
        refresh.discardInFlight()
        currentSystemSoundOutputDeviceUID = device.uid
        refreshApps()
        return true
    }

    @discardableResult
    func switchToNextSoundOutput(in selectedUIDs: [String]) -> Bool {
        let availableUIDs = Set(outputDevices.filter(\.canBeDefaultOutput).map(\.uid))
        guard let nextUID = MixerRoutingSupport.nextSelectedOutputDeviceUID(
            currentUID: currentOutputDeviceUID,
            selectedUIDs: selectedUIDs,
            availableUIDs: availableUIDs) else {
            // With an available selection, no next output means the only one is already playing.
            return selectedUIDs.contains { rawUID in
                MixerRoutingSupport.sanitizedDeviceUID(rawUID).map { availableUIDs.contains($0) } ?? false
            }
        }
        return setUniversalOutputDeviceUID(nextUID)
    }

    func toggleMute(_ app: MixerApp) {
        setVolume(0, for: app, togglingMute: true)
    }

    /// Main-thread only. Engine creation happens off-main (CoreAudio object
    /// setup takes tens of milliseconds) and lands back here exactly once.
    ///
    /// A tap mutes the app on the real output and replays it through the
    /// aggregate, so an engine that goes away for even a moment hands the app
    /// straight back to the speakers at full volume. Replacements are built
    /// first and the old engine is stopped only once the new one is running.
    private func applyRouting(for app: MixerApp, keepingUnityTap: Bool = true) {
        guard !stopped else { return }
        guard !app.isBypassed else {
            discardEngine(for: app.id)
            return
        }
        guard let targetOutputDeviceUID = app.effectiveOutputDeviceUID,
              appNeedsEngine(app) else {
            builds.invalidate(app.id)
            if keepingUnityTap, let engine = engines[app.id], keepsTapAtUnity(app, engine: engine) {
                engine.gain = 1
                return
            }
            // No volume or routing adjustment remains.
            discardEngine(for: app.id)
            clearPermissionIfNoActiveAdjustments()
            return
        }
        if let engine = engines[app.id], app.matches(engine), !engine.requiresRebuild {
            engine.gain = app.gain
            return
        }
        if let delay = configurationRepairDelay(for: app.id) {
            scheduleEngineReconcile(after: delay)
            return
        }
        // A tap needs a volume, per-app output or universal output request.
        guard rowMayBeTapped(app) else {
            discardEngine(for: app.id)
            clearPermissionIfNoActiveAdjustments()
            return
        }
        let configuration = MixerEngineRecovery.Configuration(
            objects: app.audioObjects,
            outputDeviceUID: targetOutputDeviceUID)
        guard engineRecovery.allowsBuild(app.id, configuration: configuration) else { return }
        guard #available(macOS 14.4, *), let build = builds.begin(app.id, configuration: configuration,
                                                                  volume: app.routedVolume) else { return }
        let token = build.token

        if MixerRoutingSupport.isAirPlaySentinel(targetOutputDeviceUID) {
            // Without a listed Mac output to clock it, the engine would count
            // as gone on every pass. A device list without one is a passing
            // state, and the next refresh builds again.
            guard let clockUID = clockDeviceUIDForAirPlayTap() else {
                builds.finish(app.id, token: token)
                return
            }
            buildQueue.async { [weak self] in
                // No renderer, no stream: the app stays on its current path
                // instead of being tapped into silence, and this is not a
                // missing permission, so the permission hint stays hidden.
                guard AirPlayRouteManager.shared.prepareToStream() else {
                    DispatchQueue.main.async {
                        self?.finishUnavailableAirPlayBuild(for: app.id, token: token)
                    }
                    return
                }
                let engine = AirPlayGainEngine(appID: app.id,
                                               objects: app.audioObjects,
                                               gainBox: build.gainBox,
                                               clockDeviceUID: clockUID)
                if engine == nil {
                    AirPlayRouteManager.shared.stopIfIdle()
                }
                DispatchQueue.main.async {
                    guard let self else {
                        engine?.stop()
                        return
                    }
                    self.install(engine, for: app.id, token: token)
                }
            }
            return
        }

        buildQueue.async { [weak self] in
            let engine = TapGainEngine(objects: app.audioObjects,
                                       gainBox: build.gainBox,
                                       outputDeviceUID: targetOutputDeviceUID)
            DispatchQueue.main.async {
                guard let self else {
                    engine?.stop()
                    return
                }
                self.install(engine, for: app.id, token: token)
            }
        }
    }

    /// An AirPlay build that could not get a renderer ends here, not in
    /// `install`: whatever already plays the app keeps playing it, and the
    /// permission hint (which `install` shows for a failed tap) stays hidden.
    private func finishUnavailableAirPlayBuild(for id: String, token: Int) {
        guard builds.isCurrent(id, token: token) else { return }
        builds.finish(id, token: token)
        // Shown as unavailable from now on, and not retried on every pass.
        AirPlayRouteManager.shared.reportStreamingFailure()
    }

    /// A listed Mac output, the current one when it is listed: an engine
    /// counts as gone once its clock is no longer listed.
    private func clockDeviceUIDForAirPlayTap() -> String? {
        let hardware = outputDevices.map(\.uid).filter { !MixerRoutingSupport.isAirPlaySentinel($0) }
        if let current = currentOutputDeviceUID, hardware.contains(current) { return current }
        return hardware.first
    }

    /// Lands one finished build on the main thread.
    private func install(_ engine: (any GainEngine)?, for id: String, token: Int) {
        let isCurrentBuild = builds.isCurrent(id, token: token)
        builds.finish(id, token: token)
        // A build that started before the mixer moved on (feature switched
        // off, output device changed, a newer build for the same row) would
        // add a second live tap to the app and render its sound twice.
        guard isCurrentBuild, !stopped else {
            engine?.stop()
            return
        }
        guard let engine else {
            if retryInvalidatedEngine(for: id) { return }
            if engines[id] == nil, let index = apps.firstIndex(where: { $0.id == id }),
               !apps[index].awaitingOutput {
                apps[index].awaitingOutput = true
            }
            // The tap could not be created: keeping the engine that is already
            // running beats leaving the app with none, unless it renders to a
            // device that is gone, in which case it can only mute the app.
            if let running = engines[id],
               !MixerRoutingSupport.engineOutputIsPresent(running.outputDeviceUID,
                                                          clockUID: running.clockDeviceUID,
                                                          listedUIDs: outputDevices.map(\.uid),
                                                          airPlayConnected: AirPlayRouteManager.isSpeakerConnected) {
                discardEngine(for: id)
            }
            // A row that still has a tap running is plainly not being refused
            // for lack of consent, so the permission hint stays out of it.
            if engines[id] == nil, !needsPermission {
                needsPermission = true
            }
            // The engine kept in its place skipped the read on the change
            // that called for this build, so its app's level is read now.
            engines[id]?.refreshLevelCompensation(immediately: true)
            return
        }
        if needsPermission {
            needsPermission = false
        }
        // The slider may have moved (or returned to 100%) while the engine was
        // being built, or the app's audio objects may have changed. Honor the
        // latest state, never an old tap target.
        guard let latestApp = apps.first(where: { $0.id == id }) else {
            engine.stop()
            return
        }
        guard latestApp.matches(engine), appNeedsEngine(latestApp) else {
            engine.stop()
            applyRouting(for: latestApp)
            return
        }
        if engine.requiresRebuild {
            engine.stop()
            _ = retryInvalidatedEngine(for: id, invalidBuild: true)
            return
        }
        engine.gain = latestApp.gain
        configurationRepairs.removeValue(forKey: id)
        let previous = engines.updateValue(engine, forKey: id)
        engineChangeAt[id] = CFAbsoluteTimeGetCurrent()
        // The fresh engine starts its render count over.
        engineRenderProgress.removeValue(forKey: id)
        previous?.stop()
        // A tap mutes immediately. Arm the render check here instead of
        // waiting for another HAL event, or a dead first aggregate can leave
        // the app silent until the mixer quits (issue #601).
        reconcileEngines(with: apps)
    }

    /// Stops and forgets a row's engine when its adjustment no longer applies
    /// or the row went away, never for a rebuild.
    private func discardEngine(for id: String) {
        builds.invalidate(id)
        engines.removeValue(forKey: id)?.stop()
        configurationRepairs.removeValue(forKey: id)
        engineChangeAt.removeValue(forKey: id)
        objectsLostAt.removeValue(forKey: id)
        engineRenderProgress.removeValue(forKey: id)
        engineRecovery.clear(id)
    }

    /// A format change can briefly refuse a replacement while the device
    /// renegotiates. Unmute the original audio and retry once after it settles;
    /// a second failure stays untapped, without suggesting a permission issue.
    private func retryInvalidatedEngine(for id: String, invalidBuild: Bool = false) -> Bool {
        guard invalidBuild || configurationRepairs[id] != nil || engines[id]?.requiresRebuild == true else { return false }
        // The replacement itself may have changed format before delivery.
        // Its failure must not tear down a working tap on the old output.
        if engines[id] == nil || engines[id]?.requiresRebuild == true {
            engines.removeValue(forKey: id)?.stop()
            engineRenderProgress.removeValue(forKey: id)
        }
        guard let app = apps.first(where: { $0.id == id }), appNeedsEngine(app),
              let outputDeviceUID = app.effectiveOutputDeviceUID else {
            configurationRepairs.removeValue(forKey: id)
            return true
        }
        let configuration = MixerEngineRecovery.Configuration(objects: app.audioObjects,
                                                              outputDeviceUID: outputDeviceUID)
        if engineRecovery.recordFailure(id, configuration: configuration) {
            configurationRepairs[id] = CFAbsoluteTimeGetCurrent() + 0.5
            scheduleEngineReconcile(after: 0.5)
        } else {
            configurationRepairs.removeValue(forKey: id)
        }
        return true
    }

    /// An unrelated HAL event or an already queued reconcile must not spend
    /// the retry while the device is still inside its settling interval.
    private func configurationRepairDelay(for id: String, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> Double? {
        guard let deadline = configurationRepairs[id], deadline > now else { return nil }
        return deadline - now
    }

    private func rowMayBeTapped(_ app: MixerApp) -> Bool {
        guard !app.isBypassed else { return false }
        if app.pendingVolume != nil { return true }
        return MixerRoutingSupport.rowMayBeTapped(
            savedVolume: storedVolume(for: app.identity, saved: savedVolumes()),
            savedRouteUID: storedRoute(for: app.identity, saved: savedOutputDeviceUIDs()),
            defaultOutputDeviceUID: app.effectiveOutputDeviceUID,
            universalOutputRouteUID: app.universalOutputRouteUID)
    }

    /// A playing app's tap survives its slider passing through 100%; see
    /// `MixerRoutingSupport.keepsTapAtUnity`.
    private func keepsTapAtUnity(_ app: MixerApp, engine: any GainEngine) -> Bool {
        guard !app.isBypassed, !app.audioObjects.isEmpty,
              let target = app.effectiveOutputDeviceUID else { return false }
        return MixerRoutingSupport.keepsTapAtUnity(
            volume: app.routedVolume,
            isPlaying: app.isPlaying,
            hasCapturedSignal: engine.hasCapturedSignal,
            engineMatchesRoute: engine.capturesOnlyTargetOutput
                && engine.tappedObjects == app.audioObjects
                && engine.outputDeviceUID == target
                && !engine.requiresRebuild)
    }

    private func appNeedsEngine(_ app: MixerApp) -> Bool {
        guard !app.isBypassed else { return false }
        if app.pendingVolume != nil { return !app.audioObjects.isEmpty && app.effectiveOutputDeviceUID != nil }
        // A universal route and its effective output come from one snapshot.
        // The picker may already show the next successful choice, but that
        // must not dismantle this route before its replacement is ready.
        return MixerRoutingSupport.requiresEngine(hasAudioObjects: !app.audioObjects.isEmpty,
                                           volume: app.volume,
                                           selectedOutputDeviceUID: app.selectedOutputDeviceUID,
                                           targetOutputDeviceUID: app.effectiveOutputDeviceUID,
                                           defaultOutputDeviceUID: app.effectiveOutputDeviceUID,
                                           universalOutputRouteUID: app.universalOutputRouteUID)
    }

    private func applyOutputRoute(to app: inout MixerApp,
                                  selectedUID: String?,
                                  availableUIDs: Set<String>,
                                  defaultUID: String?) {
        app.selectedOutputDeviceUID = selectedUID
        app.effectiveOutputDeviceUID = MixerRoutingSupport.effectiveDeviceUID(
            selectedUID: selectedUID,
            availableUIDs: availableUIDs,
            defaultUID: defaultUID)
        app.outputDeviceUnavailable = MixerRoutingSupport.selectedDeviceUnavailable(
            selectedUID: selectedUID,
            availableUIDs: availableUIDs)
    }

    // MARK: - Process discovery

    /// The main-thread state one refresh pass needs, copied in so the HAL pass
    /// never reads a property that another thread can be writing.
    private struct RefreshRequest {
        let includeApps: Bool
        let previousDefaultUID: String?
        let previousOutputDevices: [MixerOutputDevice]
        let lowered: LoweredOutputState
        let lowerOnHeadphonesDisconnect: Bool
        let lowerToPercent: Int
        let savedVolumes: [String: Double]
        let savedOutputs: [String: String]
        let callAppVolumeEnabled: Set<String>
        let sessionVolumes: [String: Double]
        let sessionRoutes: [String: String]
        let universalOutputDeviceUID: String?
        let previouslyRoutedObjects: [String: [AudioObjectID]]
        let showFinder: Bool
        /// Persistence ids the list must leave out: the apps the user hid,
        /// plus the Finder while its toggle is off (issue #300).
        let hiddenRowIDs: Set<String>
        /// Localized label for the row of audio no regular app owns, read on
        /// the main thread because the row is built on `halQueue`.
        let otherAudioName: String
        let ownPid: pid_t
    }

    /// Everything one refresh read from the HAL, handed back for the main
    /// thread to turn into published state.
    private struct RefreshSnapshot {
        let defaultUID: String?
        let systemSoundUID: String?
        let outputDevices: [MixerOutputDevice]
        let defaultDeviceID: AudioObjectID?
        let systemOutputVolume: Double?
        let systemOutputMuted: Bool?
        let volumeStepsNeedNativeKeys: Bool
        /// Nil where process taps do not exist (before macOS 14.4): the app
        /// list stays empty and no process object is looked at.
        let apps: [MixerApp]?
        let processObjects: [AudioObjectID]
        let lowered: LoweredOutputState
    }

    /// Kicks off one refresh. Reading the audio HAL happens on `halQueue`;
    /// everything published, every engine and every listener record is touched
    /// back on the main thread, where it lives.
    func refreshApps() {
        // A throttled refresh can land after stop(); watching is over.
        guard listenerInstalled else { return }
        // A pass already reading the HAL holds the slot: running a second one
        // now would read against state the first has not published yet. The
        // request is remembered and runs as soon as that one lands.
        guard let generation = refresh.begin() else { return }
        let universalUID = universalOutputDeviceUID
        let request = RefreshRequest(
            includeApps: processMonitoringEnabled,
            previousDefaultUID: currentOutputDeviceUID,
            previousOutputDevices: outputDevices,
            lowered: LoweredOutputState(lastAutomaticLoweredOutputUID: lastAutomaticLoweredOutputUID,
                                        loweredOutput: loweredOutput),
            lowerOnHeadphonesDisconnect: AppFeature.mixer.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.mixerLowerVolumeOnHeadphonesDisconnect),
            lowerToPercent: Defaults.sanitizedMixerHeadphonesDisconnectVolumePercent(
                UserDefaults.standard.integer(forKey: DefaultsKey.mixerHeadphonesDisconnectVolumePercent)),
            savedVolumes: savedVolumes(),
            savedOutputs: savedOutputDeviceUIDs(),
            callAppVolumeEnabled: savedCallAppVolumeEnabled(),
            sessionVolumes: sessionVolumes,
            sessionRoutes: sessionRoutes,
            universalOutputDeviceUID: universalUID,
            previouslyRoutedObjects: Dictionary(uniqueKeysWithValues: apps.compactMap { app in
                // A volume tap can already be muting the original output
                // when "all apps" is chosen. An empty device read must not
                // discard that established path as the gain returns to unity.
                guard universalUID != nil,
                      app.universalOutputRouteUID == universalUID
                        || engines[app.id]?.tappedObjects == app.audioObjects else { return nil }
                return (app.id, app.audioObjects)
            }),
            showFinder: UserDefaults.standard.bool(forKey: DefaultsKey.mixerShowFinder),
            hiddenRowIDs: MixerRoutingSupport.hiddenRowIDs(
                hiddenApps: savedHiddenApps(),
                showFinder: UserDefaults.standard.bool(forKey: DefaultsKey.mixerShowFinder)),
            otherAudioName: L10n.shared.s.mixerOtherAudioName,
            ownPid: ProcessInfo.processInfo.processIdentifier)

        halQueue.async { [weak self] in
            let snapshot = Self.readSnapshot(request)
            DispatchQueue.main.async {
                self?.apply(snapshot, generation: generation)
            }
        }
    }

    /// Main thread. Turns one HAL snapshot into published state, engines and
    /// listener records, in the same order the synchronous version used.
    private func apply(_ snapshot: RefreshSnapshot, generation: Int) {
        // The mixer no longer wants this pass (it stopped, or changed the
        // output itself, while the pass was reading). The one thing still
        // worth keeping is a volume the pass lowered on the HAL, so the
        // speakers can be handed back later.
        guard refresh.finish(generation) else {
            if snapshot.lowered.loweredOutput != nil {
                lastAutomaticLoweredOutputUID = snapshot.lowered.lastAutomaticLoweredOutputUID
                loweredOutput = snapshot.lowered.loweredOutput
            }
            return
        }
        let refreshAgain = refresh.takeRepeatRequest()
        guard listenerInstalled else { return }
        defer { if refreshAgain { refreshApps() } }

        lastAutomaticLoweredOutputUID = snapshot.lowered.lastAutomaticLoweredOutputUID
        loweredOutput = snapshot.lowered.loweredOutput

        if (snapshot.defaultUID != currentOutputDeviceUID
            || snapshot.systemSoundUID != currentSystemSoundOutputDeviceUID),
           outputSwitchError != nil {
            outputSwitchError = nil
        }
        let audioEnvironmentChanged = currentOutputDeviceUID != nil
            && (snapshot.defaultUID != currentOutputDeviceUID || snapshot.outputDevices != outputDevices)
        if audioEnvironmentChanged {
            // A change in default flags alone does not invalidate a tap.
            // Retire changed hardware here, then check row ownership and
            // route below. An AirPlay build also depends on its local clock.
            for (id, build) in builds.pending {
                let uid = build.configuration.outputDeviceUID
                guard !MixerRoutingSupport.isAirPlaySentinel(uid),
                      let previous = outputDevices.first(where: { $0.uid == uid }),
                      snapshot.outputDevices.contains(where: {
                          $0.uid == uid && $0.audioObjectID == previous.audioObjectID
                      }) else {
                    builds.invalidate(id)
                    continue
                }
            }
            // A silent app can resume on the new default, so its correction
            // is read again now rather than whenever the pass next allows.
            var targets: [String: String] = [:]
            for app in snapshot.apps ?? [] {
                if let target = app.effectiveOutputDeviceUID { targets[app.id] = target }
            }
            for id in MixerRoutingSupport.enginesKeepingTheirOutput(
                engineOutputs: engines.mapValues(\.outputDeviceUID), targets: targets) {
                engines[id]?.refreshLevelCompensation(immediately: true)
            }
        }
        // Assigning a @Published property signals SwiftUI even when the value is
        // identical, and refreshes run on every CoreAudio notification — publish
        // only real changes or a chatty HAL re-renders the panel continuously.
        if currentOutputDeviceUID != snapshot.defaultUID {
            currentOutputDeviceUID = snapshot.defaultUID
        }
        if currentSystemSoundOutputDeviceUID != snapshot.systemSoundUID {
            currentSystemSoundOutputDeviceUID = snapshot.systemSoundUID
        }
        if snapshot.outputDevices != outputDevices {
            outputDevices = snapshot.outputDevices
        }
        applyOutputControlSnapshot(device: snapshot.defaultDeviceID, nativeVolumeSteps: snapshot.volumeStepsNeedNativeKeys,
                                   volume: snapshot.systemOutputVolume, muted: snapshot.systemOutputMuted)
        applyRequestedSliderCount()

        guard let readApps = snapshot.apps else {
            if !apps.isEmpty {
                apps = []
            }
            return
        }

        pruneRunningListeners(keeping: Set(snapshot.processObjects))
        for object in snapshot.processObjects {
            // Audio starting/stopping can leave the process object list
            // unchanged — subscribe to its running-state properties.
            subscribeToRunningChanges(of: object)
        }

        // The pass resolved volumes from a copy captured when it was requested,
        // and a write made while it read the HAL is newer than that copy.
        var next = applyingCurrentVolumes(to: readApps)
        for index in next.indices where next[index].volumeControlID == nil {
            next[index].volumeControlID = UUID()
        }
        guard audioEnvironmentChanged || next != apps || reconcileAfterOutputSwitch else { return }
        reconcileAfterOutputSwitch = false
        if apps != next {
            apps = next
        }
        reconcileEngines(with: next)
        clearPermissionIfNoActiveAdjustments()
    }

    private func applyOutputControlSnapshot(device: AudioObjectID?, nativeVolumeSteps: Bool,
                                            volume: Double?, muted: Bool?) {
        if coreAudioOutputVolume != volume || coreAudioOutputMuted != muted {
            cancelUnobservedNativeKeyRead()
        }
        if outputControlDeviceID != device {
            removeOutputControlListeners()
            outputControlDeviceID = device
        }
        subscribeToOutputControls(of: device)
        volumeStepsNeedNativeKeys = nativeVolumeSteps
        applyOutputControls(volume: volume, muted: muted)
    }

    /// Runs on `halQueue`. Every CoreAudio read of a refresh happens here and
    /// nothing outside the returned snapshot is touched.
    private static func readSnapshot(_ request: RefreshRequest) -> RefreshSnapshot {
        let defaultUID = defaultOutputDeviceUID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        let systemSoundUID = defaultOutputDeviceUID(
            selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
        let nextOutputDevices = outputDevices(defaultUID: defaultUID)
        let defaultDevice = nextOutputDevices.first { $0.uid == defaultUID }
        let availableUIDs = MixerRoutingSupport.routableOutputUIDs(
            nextOutputDevices.map(\.uid),
            airPlayConnected: AirPlayRouteManager.isSpeakerConnected)
        let lowered = loweringOutputVolumeIfHeadphonesDisconnected(
            state: request.lowered,
            previousDefaultUID: request.previousDefaultUID,
            previousOutputDevices: request.previousOutputDevices,
            nextDefaultUID: defaultUID,
            nextOutputDevices: nextOutputDevices,
            lowerOnDisconnect: request.lowerOnHeadphonesDisconnect,
            lowerToPercent: request.lowerToPercent)
        let systemOutputVolume = defaultDevice.flatMap { device in
            hasSettableOutputVolume(for: device.audioObjectID)
                ? outputVolume(for: device.audioObjectID).map(Double.init)
                : nil
        }
        let systemOutputMuted = defaultDevice.flatMap { outputMuted(for: $0.audioObjectID) }
        let nativeVolumeSteps = request.includeApps && volumeStepsNeedNativeKeys(for: defaultDevice?.audioObjectID)

        guard request.includeApps, isSupported else {
            return RefreshSnapshot(defaultUID: defaultUID,
                                   systemSoundUID: systemSoundUID,
                                   outputDevices: nextOutputDevices,
                                   defaultDeviceID: defaultDevice?.audioObjectID,
                                   systemOutputVolume: systemOutputVolume,
                                   systemOutputMuted: systemOutputMuted,
                                   volumeStepsNeedNativeKeys: nativeVolumeSteps,
                                   apps: nil,
                                   processObjects: [],
                                   lowered: lowered)
        }

        let saved = request.savedVolumes
        let savedOutputs = request.savedOutputs
        let showFinder = request.showFinder
        let followsUniversalOutput = request.universalOutputDeviceUID != nil
            && request.universalOutputDeviceUID == defaultUID
        let defaultDevices = followsUniversalOutput ? defaultDevice.map {
            MixerRoutingSupport.outputDevices(of: $0.audioObjectID,
                                               subDeviceUIDs: subDeviceUIDs(of:),
                                               deviceForUID: deviceID(forUID:))
        } ?? [] : Set<AudioObjectID>()
        let processObjects = audioProcessObjects()
        var next = processRows(for: processObjects, request: request,
                               availableUIDs: availableUIDs, defaultUID: defaultUID)
        if MixerRoutingSupport.needsPersistentFinderRow(
            showFinder: showFinder,
            hasFinderRow: next.contains { $0.id == MixerRoutingSupport.finderBundleIdentifier }
        ), let finder = NSRunningApplication.runningApplications(
            withBundleIdentifier: MixerRoutingSupport.finderBundleIdentifier
        ).first {
            let id = MixerRoutingSupport.finderBundleIdentifier
            next.append(MixerApp(id: id,
                                 persistenceID: id,
                                 ownerPid: finder.processIdentifier,
                                 name: finder.localizedName ?? "Finder",
                                 audioObjects: [],
                                 isPlaying: false,
                                 selectedOutputDeviceUID: savedOutputs[id],
                                 effectiveOutputDeviceUID: MixerRoutingSupport.effectiveDeviceUID(
                                    selectedUID: savedOutputs[id],
                                    availableUIDs: availableUIDs,
                                    defaultUID: defaultUID),
                                 outputDeviceUnavailable: MixerRoutingSupport.selectedDeviceUnavailable(
                                    selectedUID: savedOutputs[id],
                                    availableUIDs: availableUIDs),
                                 volume: saved[id] ?? 1))
        }
        next.sort {
            MixerRoutingSupport.displayOrderedBefore(name: $0.name, id: $0.id,
                                                     otherName: $1.name, otherID: $1.id)
        }
        next = coalescingAppsWithDuplicateIDs(next)
        next = applyingUniversalOutputRoute(to: next,
                                            requestedUID: request.universalOutputDeviceUID,
                                            defaultUID: defaultUID,
                                            defaultDevices: defaultDevices,
                                            previouslyRoutedObjects: request.previouslyRoutedObjects)

        return RefreshSnapshot(defaultUID: defaultUID,
                               systemSoundUID: systemSoundUID,
                               outputDevices: nextOutputDevices,
                               defaultDeviceID: defaultDevice?.audioObjectID,
                               systemOutputVolume: systemOutputVolume,
                               systemOutputMuted: systemOutputMuted,
                               volumeStepsNeedNativeKeys: nativeVolumeSteps,
                               apps: next,
                               processObjects: processObjects,
                               lowered: lowered)
    }

    private static func processRows(for processObjects: [AudioObjectID], request: RefreshRequest,
                                    availableUIDs: Set<String>, defaultUID: String?) -> [MixerApp] {
        var groups: [pid_t: [AudioObjectID]] = [:]
        var playing: Set<pid_t> = []
        var bypassed: Set<pid_t> = []
        var bundleHints: [pid_t: String] = [:]
        var unownedAudioObjects: [AudioObjectID] = []
        var unownedIsPlaying = false
        for object in processObjects {
            var pid: pid_t = -1
            guard Self.read(object, kAudioProcessPropertyPID, &pid), pid > 0, pid != request.ownPid else { continue }

            var running: UInt32 = 0
            _ = Self.read(object, kAudioProcessPropertyIsRunningOutput, &running)

            // Show every regular app that holds an audio connection, not only
            // the ones making sound this instant, so apps are adjustable before
            // they play and stay put between sounds.
            // Keyed by the owner's real pid: the app's own processIdentifier
            // is -1 for some apps and would merge them (issue #3929).
            guard let owner = ResponsibleProcess.regularAppOwnerPid(of: pid),
                  let app = NSRunningApplication(processIdentifier: owner) else {
                // A helper detached from a call app or pro audio host keeps
                // its app's protection. Opting a call app in covers that
                // app's own row, never this shared one.
                if MixerRoutingSupport.bypassesProcessTap(
                    bundleIdentifier: Self.processBundleIdentifier(of: object),
                    name: ResponsibleProcess.displayName(pid: pid, fallback: ""))
                    || MixerRoutingSupport.bypassesProcessTap(
                        bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                        name: "") { continue }
                unownedAudioObjects.append(object)
                if running != 0 { unownedIsPlaying = true }
                continue
            }
            let name = ResponsibleProcess.displayName(pid: owner, fallback: app.localizedName ?? "pid \(owner)")
            // Bypassed apps still get a row — hiding them read
            // as a bug (issue #177) — but they are never tapped: volume
            // pinned at unity, no saved routing, so appNeedsEngine is always
            // false for them.
            if MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: app.bundleIdentifier,
                                                      name: name,
                                                      allowCallAppVolume: request.callAppVolumeEnabled.contains(
                                                        app.bundleIdentifier?.lowercased() ?? "")) {
                bypassed.insert(owner)
            }

            if running != 0 { playing.insert(owner) }

            groups[owner, default: []].append(object)
            if bundleHints[owner] == nil {
                // The audio object knows the bundle id of its own process,
                // which is the app itself whenever it plays its own sound.
                // For a helper that plays on an app's behalf the owner found
                // above is the app, and its bundle id is the one that counts.
                bundleHints[owner] = app.bundleIdentifier
                    ?? (pid == owner ? Self.processBundleIdentifier(of: object) : nil)
            }
        }

        var next: [MixerApp] = []
        for (owner, objects) in groups {
            let fallbackName = "pid \(owner)"
            let name = ResponsibleProcess.displayName(pid: owner, fallback: fallbackName)
            // The pid fallback is not a name to save under: pids recycle.
            let identity = MixerRoutingSupport.rowIdentity(bundleIdentifier: bundleHints[owner],
                                                           ownerPid: owner,
                                                           displayName: name == fallbackName ? nil : name)
            // Hidden means no row, and with no row the engine reconciliation
            // below tears its tap down too: an app taken off the list always
            // plays untouched, never silently attenuated (issue #300).
            if MixerRoutingSupport.isHiddenFromMixer(persistenceID: identity.persistenceID,
                                                     hiddenIDs: request.hiddenRowIDs) { continue }
            let isBypassed = bypassed.contains(owner)
            let route = isBypassed ? nil : storedRoute(for: identity,
                                                       saved: request.savedOutputs,
                                                       session: request.sessionRoutes)
            next.append(MixerApp(id: identity.rowID,
                                 persistenceID: identity.persistenceID,
                                 ownerPid: owner,
                                 name: name,
                                 audioObjects: objects.sorted(),
                                 isPlaying: playing.contains(owner),
                                 isBypassed: isBypassed,
                                 supportsVolumeOverride: MixerRoutingSupport.needsScreenSharingProtection(
                                    bundleIdentifier: bundleHints[owner]),
                                 selectedOutputDeviceUID: route,
                                 effectiveOutputDeviceUID: isBypassed ? nil : MixerRoutingSupport.effectiveDeviceUID(
                                    selectedUID: route,
                                    availableUIDs: availableUIDs,
                                    defaultUID: defaultUID),
                                 outputDeviceUnavailable: isBypassed ? false : MixerRoutingSupport.selectedDeviceUnavailable(
                                    selectedUID: route,
                                    availableUIDs: availableUIDs),
                                 volume: isBypassed ? 1 : (storedVolume(for: identity,
                                                                       saved: request.savedVolumes,
                                                                       session: request.sessionVolumes) ?? 1)))
        }
        // System services hold silent connections all the time, so with nothing
        // saved this row is listed only while one of them plays. A saved volume
        // or route keeps it, and the tap behind it, through silence: a short
        // sound can end before a tap built once it is heard starts. The silent
        // clients are in the row for the same reason, so one that starts next
        // to another is covered already.
        let identity = MixerRoutingSupport.otherAudioRowIdentity
        let route = storedRoute(for: identity, saved: request.savedOutputs, session: request.sessionRoutes)
        let volume = storedVolume(for: identity, saved: request.savedVolumes, session: request.sessionVolumes)
        let isAdjusted = MixerRoutingSupport.rowMayBeTapped(savedVolume: volume, savedRouteUID: route,
                                                            defaultOutputDeviceUID: defaultUID)
        // Universal routing is resolved after discovery, when the output devices
        // are known. Give it the silent clients too so an established tap survives.
        let checksUniversalRoute = request.universalOutputDeviceUID != nil && request.universalOutputDeviceUID == defaultUID
        if !unownedAudioObjects.isEmpty, unownedIsPlaying || isAdjusted || checksUniversalRoute,
           !MixerRoutingSupport.isHiddenFromMixer(persistenceID: identity.persistenceID,
                                                  hiddenIDs: request.hiddenRowIDs) {
            next.append(MixerApp(id: identity.rowID,
                                 persistenceID: identity.persistenceID,
                                 ownerPid: 0,
                                 name: request.otherAudioName,
                                 audioObjects: Array(Set(unownedAudioObjects)).sorted(),
                                 isPlaying: unownedIsPlaying,
                                 isBypassed: false,
                                 supportsVolumeOverride: false,
                                 selectedOutputDeviceUID: route,
                                 effectiveOutputDeviceUID: MixerRoutingSupport.effectiveDeviceUID(
                                    selectedUID: route,
                                    availableUIDs: availableUIDs,
                                    defaultUID: defaultUID),
                                 outputDeviceUnavailable: MixerRoutingSupport.selectedDeviceUnavailable(
                                    selectedUID: route,
                                    availableUIDs: availableUIDs),
                                 volume: volume ?? 1))
        }
        return next
    }

    /// Runs in the HAL snapshot after rows with the same identity have been
    /// combined, so all of an app's audio objects share one routing decision.
    private static func applyingUniversalOutputRoute(to apps: [MixerApp],
                                                      requestedUID: String?,
                                                      defaultUID: String?,
                                                      defaultDevices: Set<AudioObjectID>,
                                                      previouslyRoutedObjects: [String: [AudioObjectID]]) -> [MixerApp] {
        apps.compactMap { current in
            var app = current
            app.universalOutputRouteUID = nil
            guard let requestedUID, requestedUID == defaultUID,
                  !app.isBypassed, app.selectedOutputDeviceUID == nil else { return app }
            let devices = app.audioObjects.reduce(into: Set<AudioObjectID>()) { devices, object in
                devices.formUnion(objectList(object, kAudioProcessPropertyDevices,
                                             scope: kAudioObjectPropertyScopeOutput))
            }
            if MixerRoutingSupport.requiresUniversalOutputRouting(
                requestedUID: requestedUID,
                defaultUID: defaultUID,
                selectedUID: app.selectedOutputDeviceUID,
                audioObjects: app.audioObjects,
                previouslyRoutedObjects: previouslyRoutedObjects[app.id],
                processDevices: devices,
                defaultDevices: defaultDevices) {
                app.universalOutputRouteUID = defaultUID
            } else if app.id == MixerRoutingSupport.otherAudioPersistenceID, !app.isPlaying,
                      MixerRoutingSupport.isUnity(app.volume) {
                // No individual route passed the guard above. Once these clients
                // follow the default again the idle shared row has no adjustment.
                return nil
            }
            return app
        }
    }

    private static func coalescingAppsWithDuplicateIDs(_ apps: [MixerApp]) -> [MixerApp] {
        var merged: [MixerApp] = []
        var indexesByID: [String: Int] = [:]

        for app in apps {
            guard let index = indexesByID[app.id] else {
                indexesByID[app.id] = merged.count
                merged.append(app)
                continue
            }

            let existing = merged[index]
            let audioObjects = Array(Set(existing.audioObjects).union(app.audioObjects)).sorted()
            merged[index] = MixerApp(id: existing.id,
                                     persistenceID: existing.persistenceID,
                                     ownerPid: existing.ownerPid,
                                     name: existing.name,
                                     audioObjects: audioObjects,
                                     isPlaying: existing.isPlaying || app.isPlaying,
                                     isBypassed: existing.isBypassed || app.isBypassed,
                                     supportsVolumeOverride: existing.supportsVolumeOverride || app.supportsVolumeOverride,
                                     universalOutputRouteUID: existing.universalOutputRouteUID ?? app.universalOutputRouteUID,
                                     selectedOutputDeviceUID: existing.selectedOutputDeviceUID,
                                     effectiveOutputDeviceUID: existing.effectiveOutputDeviceUID,
                                     outputDeviceUnavailable: existing.outputDeviceUnavailable,
                                     volume: existing.volume)
        }

        return merged
    }

    /// What the headphone disconnect protection has done to the system volume,
    /// so it can be undone. Main-thread state; a refresh pass gets a copy and
    /// hands the new value back.
    private struct LoweredOutput {
        let uid: String
        let previousVolume: Float32
        let appliedVolume: Float32
        /// The lowering also turned the output's mute on (silence was chosen),
        /// so handing the speakers back turns it off again.
        var mutedByLowering = false
    }

    private struct LoweredOutputState {
        var lastAutomaticLoweredOutputUID: String?
        var loweredOutput: LoweredOutput?
    }

    /// Runs on `halQueue` as part of a refresh: reading and writing an output
    /// device's volume are HAL calls, and this fires exactly when the audio
    /// daemon is busiest (a device just went away).
    private static func loweringOutputVolumeIfHeadphonesDisconnected(
        state: LoweredOutputState,
        previousDefaultUID: String?,
        previousOutputDevices: [MixerOutputDevice],
        nextDefaultUID: String?,
        nextOutputDevices: [MixerOutputDevice],
        lowerOnDisconnect: Bool,
        lowerToPercent: Int) -> LoweredOutputState {
        var state = state
        if let nextDefaultUID,
           nextOutputDevices.first(where: { $0.uid == nextDefaultUID })?.isHeadphones == true {
            state.lastAutomaticLoweredOutputUID = nil
            // Headphones are back: the speakers get the volume they had before
            // the disconnect lowered them.
            state.loweredOutput = restoringLoweredOutputVolume(state.loweredOutput,
                                                               in: nextOutputDevices)
            return state
        }

        guard lowerOnDisconnect,
              let previousDefaultUID,
              let previousDefault = previousOutputDevices.first(where: { $0.uid == previousDefaultUID }),
              previousDefault.isHeadphones,
              !nextOutputDevices.contains(where: { $0.uid == previousDefaultUID && $0.isHeadphones }),
              let nextDefaultUID,
              let nextDefault = nextOutputDevices.first(where: { $0.uid == nextDefaultUID }),
              !nextDefault.isHeadphones,
              state.lastAutomaticLoweredOutputUID != nextDefaultUID else {
            return state
        }

        let volume = Float32(Double(lowerToPercent) / 100)
        let previousVolume = outputVolume(for: nextDefault.audioObjectID)
        if setOutputVolume(volume, for: nextDefault.audioObjectID) {
            state.lastAutomaticLoweredOutputUID = nextDefaultUID
            let muted = MixerRoutingSupport.shouldMuteOutputLoweredForDisconnect(
                lowerToPercent: lowerToPercent,
                currentlyMuted: outputMuted(for: nextDefault.audioObjectID))
                && setOutputMuted(true, for: nextDefault.audioObjectID)
            if let previousVolume, previousVolume > volume || muted {
                state.loweredOutput = LoweredOutput(uid: nextDefaultUID,
                                                    previousVolume: previousVolume,
                                                    appliedVolume: volume,
                                                    mutedByLowering: muted)
            }
        }
        return state
    }

    /// Puts back the volume this feature lowered, and the mute it set at zero,
    /// as long as the volume is still the value the app set: anything else
    /// means it was changed since, and that choice wins. Returns what is left
    /// to restore later.
    private static func restoringLoweredOutputVolume(_ lowered: LoweredOutput?,
                                                     in devices: [MixerOutputDevice]) -> LoweredOutput? {
        guard let lowered else { return nil }
        guard let device = devices.first(where: { $0.uid == lowered.uid }) else {
            // The device is not around to restore right now; it may come back.
            return lowered
        }
        guard MixerRoutingSupport.shouldRestoreOutputVolume(
            appliedVolume: Double(lowered.appliedVolume),
            currentVolume: outputVolume(for: device.audioObjectID).map(Double.init)) else { return nil }
        _ = setOutputVolume(lowered.previousVolume, for: device.audioObjectID)
        // A mute switched off since then was someone's choice, and one this
        // feature did not set was never its to undo.
        if lowered.mutedByLowering, outputMuted(for: device.audioObjectID) == true {
            setOutputMuted(false, for: device.audioObjectID)
        }
        return nil
    }

    /// Teardown path only, and deliberately synchronous: `stopAll()` runs while
    /// the app is quitting, so anything the mixer still owes the system has to
    /// be handed back before the process goes away.
    private func restoreLoweredOutputVolume() {
        loweredOutput = Self.restoringLoweredOutputVolume(loweredOutput, in: outputDevices)
    }

    /// Brings the running engines in line with the current app list: drops
    /// taps for apps that stopped playing, retargets taps whose process set
    /// changed (new helper spawned), and applies saved volumes to newcomers.
    ///
    /// A tap is never torn down to be rebuilt right after: the replacement is
    /// built first (applyRouting) and the old one stops once it is running.
    /// Rows that keep changing fold into a single trailing rebuild instead of
    /// one per notification.
    private func reconcileEngines(with apps: [MixerApp]) {
        var apps = Self.coalescingAppsWithDuplicateIDs(apps)
        // Only while AirPlay is offered, so this never creates the manager.
        if AirPlayRouteManager.isListed {
            AirPlayRouteManager.shared.routedAudioChanged(active: apps.contains { app in
                MixerRoutingSupport.playsOnAirPlay(isPlaying: app.isPlaying,
                                                   effectiveOutputDeviceUID: app.effectiveOutputDeviceUID)
            })
        }
        let now = CFAbsoluteTimeGetCurrent()
        var nextPassDelay: Double?
        var byId: [String: MixerApp] = [:]
        for index in apps.indices {
            var app = apps[index]
            let id = app.id
            // Use the existing shared wakeup even for a silent app. A
            // successful write the system ignored must not keep the slider
            // bound to a different output indefinitely.
            if let deadline = app.defaultChange?.deadline {
                if deadline > now {
                    nextPassDelay = min(nextPassDelay ?? .infinity, deadline - now)
                } else {
                    app.cancelHandoff(on: engines[id], builds: &builds)
                    app.changeOutput()
                }
            }
            // AudioDeviceStart can return while the initial format check
            // still suspends rendering. Persist a raise only once this exact
            // tap has carried audio. A failed start leaves the safe level.
            if app.defaultChange == nil, app.pendingVolume != nil || app.awaitingOutput,
               let engine = engines[id], !engine.requiresRebuild,
               app.canConfirm(on: engine) {
                let request = app.pendingVolume
                if request != nil {
                    persistVolume(app.volume, for: app)
                    lastAudibleVolume[id] = app.volume
                }
                app.pendingVolume = nil
                app.awaitingOutput = false
                if request?.keepingUnityTap == false, !appNeedsEngine(app) {
                    discardEngine(for: id)
                }
            }
            if app != apps[index], let published = self.apps.firstIndex(where: { $0.id == id }) {
                self.apps[published] = app
                apps[index] = app
            }
            byId[id] = app
        }
        // A build can be the only live tap, even before install. A missing
        // or superseded row must silence it without waiting for delivery.
        for (id, build) in builds.pending {
            guard let app = byId[id], appNeedsEngine(app), app.matches(build.configuration) else {
                builds.invalidate(id)
                continue
            }
            build.gainBox.updatePendingGain(app.gain)
        }

        for (id, engine) in Array(engines) {
            let app = byId[id]
            let hasAudioObjects = !(app?.audioObjects.isEmpty ?? true)

            // A different row now owns part of this tap. Its mute or call
            // bypass cannot wait for the ordinary missing-object grace period.
            // Leave any replacement for the original row's new objects alone.
            if app?.audioObjects != engine.tappedObjects,
               MixerApp.reassignedObjects(of: engine, from: id, in: apps) {
                engines.removeValue(forKey: id)?.stop()
                engineRenderProgress.removeValue(forKey: id)
                continue
            }

            // The row is gone or momentarily has no audio object: an app that
            // recreates its audio unit between clips does exactly this and is
            // back a few milliseconds later. Nothing is audible in between, so
            // the tap is kept for a short window instead of being destroyed
            // and rebuilt once per notification.
            guard hasAudioObjects, let app else {
                let lostAt = objectsLostAt[id]
                if let delay = MixerRoutingSupport.engineTeardownDelay(
                    hasAudioObjects: false,
                    lastChangeAt: lostAt,
                    now: now) {
                    if lostAt == nil { objectsLostAt[id] = now }
                    nextPassDelay = min(nextPassDelay ?? delay, delay)
                } else {
                    discardEngine(for: id)
                }
                continue
            }
            // The audio came back inside the window, so the next disappearance
            // starts its own wait rather than inheriting this one.
            objectsLostAt.removeValue(forKey: id)

            // Objects that were disjoint at the time of a mute may overlap
            // again before a replacement can be built.
            app.limitGain(on: engine)

            // A deliberately suspended callback is not a wedged engine.
            // Rebuild even when the process and output snapshots did not
            // change: sample rate and sample representation are not in them.
            if engine.requiresRebuild {
                engineRenderProgress.removeValue(forKey: id)
                engineChangeAt[id] = now
                if engine.renderCycles == 0 {
                    _ = retryInvalidatedEngine(for: id)
                    continue
                }
                applyRouting(for: app)
                continue
            }

            // Waking from sleep, or a device renegotiating right after, can
            // leave the aggregate wedged: its IO proc never runs again while
            // the tap keeps muting the app, and nothing else about the engine
            // looks wrong, so it used to be kept forever and the app stayed
            // silent until quit (issue #341). A render count that stops
            // moving while the app is playing is conclusive: the engine goes
            // away at once, which unmutes the app even if the rebuild below
            // cannot land yet, and a fresh tap takes its place.
            switch MixerRoutingSupport.engineRenderVerdict(previous: engineRenderProgress[id],
                                                           cycles: engine.renderCycles,
                                                           isPlaying: app.isPlaying,
                                                           now: now) {
            case .note(let observation, let recheckAfter):
                if let previous = engineRenderProgress[id], observation.cycles != previous.cycles,
                   app.matches(engine) {
                    engineRecovery.clear(id)
                }
                engineRenderProgress[id] = observation
                nextPassDelay = min(nextPassDelay ?? recheckAfter, recheckAfter)
            case .stalled(let recheckAfter):
                nextPassDelay = min(nextPassDelay ?? recheckAfter, recheckAfter)
            case .wedged:
                engines.removeValue(forKey: id)?.stop()
                engineRenderProgress.removeValue(forKey: id)
                engineChangeAt[id] = now
                let configuration = MixerEngineRecovery.Configuration(
                    objects: engine.tappedObjects,
                    outputDeviceUID: engine.outputDeviceUID)
                let shouldRetry = engineRecovery.recordFailure(id, configuration: configuration)
                if shouldRetry {
                    applyRouting(for: app)
                }
                continue
            case nil:
                engineRenderProgress.removeValue(forKey: id)
            }

            // Each move to another output is announced to the engine, and
            // this pass, which repeats while the app plays, catches one that
            // was not.
            engine.refreshLevelCompensation(immediately: false)

            let listedUIDs = outputDevices.map(\.uid)
            // An AirPlay engine whose clock output went away keeps its route
            // and objects, so that clock is checked on its own. Only that:
            // an engine on a default the list hides is otherwise left alone.
            let clockIsGone = engine.clockDeviceUID.map { !listedUIDs.contains($0) } == true
            let keepsAtUnity = keepsTapAtUnity(app, engine: engine)
            if keepsAtUnity, engine.gain != 1 { engine.gain = 1 }
            guard !app.matches(engine)
                || !(appNeedsEngine(app) || keepsAtUnity)
                || clockIsGone else { continue }

            engineChangeAt[id] = now
            guard appNeedsEngine(app) || (keepsAtUnity && !clockIsGone) else {
                // No remaining volume or output adjustment needs a tap.
                discardEngine(for: id)
                continue
            }
            // An engine rendering to a device that is gone (headphones just
            // unplugged) can only mute the app, so it goes right away; every
            // other rebuild keeps its tap until the replacement is running.
            if !MixerRoutingSupport.engineOutputIsPresent(engine.outputDeviceUID,
                                                          clockUID: engine.clockDeviceUID,
                                                          listedUIDs: listedUIDs,
                                                          airPlayConnected: AirPlayRouteManager.isSpeakerConnected) {
                engines.removeValue(forKey: id)?.stop()
                engineRenderProgress.removeValue(forKey: id)
            }
            applyRouting(for: app)
        }

        for app in apps where appNeedsEngine(app) && engines[app.id] == nil {
            applyRouting(for: app)
        }
        forgetEngineStateOfMissingRows(byId)
        if let nextPassDelay {
            scheduleEngineReconcile(after: nextPassDelay)
        }
    }

    fileprivate func reconcileAudioConfigurationChanges() {
        guard listenerInstalled, !stopped else { return }
        reconcileEngines(with: apps)
    }

    /// One shared trailing pass for pending rebuilds and render checks.
    /// Playing engines keep checking their atomic counters; once all apps
    /// are idle and no rebuild is pending, no further pass is scheduled.
    private func scheduleEngineReconcile(after delay: Double) {
        guard !engineReconcilePending else { return }
        engineReconcilePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, 0.01)) { [weak self] in
            guard let self else { return }
            self.engineReconcilePending = false
            guard !self.stopped, self.listenerInstalled else { return }
            self.reconcileEngines(with: self.apps)
        }
    }

    /// Session state of rows that are gone. Volumes chosen for rows without a
    /// bundle id are deliberately kept: an app that recreates its audio unit
    /// drops off the list for a moment, and its slider must survive that.
    private func forgetEngineStateOfMissingRows(_ byId: [String: MixerApp]) {
        for id in engineChangeAt.keys where byId[id] == nil && engines[id] == nil {
            engineChangeAt.removeValue(forKey: id)
            configurationRepairs.removeValue(forKey: id)
            objectsLostAt.removeValue(forKey: id)
            engineRecovery.clear(id)
        }
    }

    // MARK: - Persistence

    private func savedVolumes() -> [String: Double] {
        let raw = UserDefaults.standard.dictionary(forKey: DefaultsKey.appVolumes) ?? [:]
        return Defaults.appVolumePositions(raw, from: .position)
    }

    private func savedOutputDeviceUIDs() -> [String: String] {
        let raw = UserDefaults.standard.dictionary(forKey: DefaultsKey.appOutputDevices) ?? [:]
        return Defaults.sanitizedAppOutputDevices(raw)
    }

    // MARK: - Call audio compatibility

    private func savedCallAppVolumeEnabled() -> Set<String> {
        MixerRoutingSupport.sanitizedCallAppVolumeIDs(
            UserDefaults.standard.stringArray(forKey: DefaultsKey.mixerCallAppVolumeEnabled) ?? [])
    }

    /// Keep the user's volume and output choice for when control is re-enabled.
    /// Invalidate both pending discovery and builds before releasing the live
    /// tap, so an older result cannot put the call back through the mixer.
    func setCallAppVolumeControl(_ enabled: Bool, for app: MixerApp) {
        guard !stopped, let index = apps.firstIndex(where: { $0.id == app.id }),
              apps[index].hasSameControls(as: app), apps[index].volumeControlID == app.volumeControlID,
              apps[index].supportsVolumeOverride,
              let id = apps[index].persistenceID else { return }
        apps[index].cancelHandoff(on: engines[app.id], builds: &builds)
        var allowed = savedCallAppVolumeEnabled()
        if enabled { allowed.insert(id.lowercased()) }
        else { allowed.remove(id.lowercased()) }
        UserDefaults.standard.set(allowed.sorted(), forKey: DefaultsKey.mixerCallAppVolumeEnabled)

        refresh.discardInFlight()
        apps[index].volumeControlID = UUID()
        apps[index].pendingVolume = nil
        apps[index].mutedRequest = nil
        apps[index].defaultChange = nil
        apps[index].awaitingOutput = false
        apps[index].isBypassed = !enabled
        apps[index].universalOutputRouteUID = nil
        if enabled {
            apps[index].volume = storedVolume(for: apps[index].identity, saved: savedVolumes()) ?? 1
            let selected = storedRoute(for: apps[index].identity, saved: savedOutputDeviceUIDs())
            applyOutputRoute(to: &apps[index], selectedUID: selected,
                             availableUIDs: MixerRoutingSupport.routableOutputUIDs(
                                outputDevices.map(\.uid), airPlayConnected: AirPlayRouteManager.isSpeakerConnected),
                             defaultUID: currentOutputDeviceUID)
        } else {
            apps[index].volume = 1
            apps[index].selectedOutputDeviceUID = nil
            apps[index].effectiveOutputDeviceUID = nil
            apps[index].outputDeviceUnavailable = false
        }
        applyRouting(for: apps[index])
        clearPermissionIfNoActiveAdjustments()
        refreshApps()
    }

    // MARK: - List visibility (issue #300)

    /// Takes a row out of the list. Its saved volume and route are kept for
    /// the day it comes back; while hidden the app is never tapped, so it
    /// always plays untouched. The Finder keeps its own preference key, from
    /// the days when it was the only row that could be hidden.
    func hideFromList(_ app: MixerApp) {
        guard let id = app.persistenceID else { return }
        if id == MixerRoutingSupport.finderBundleIdentifier {
            UserDefaults.standard.set(false, forKey: DefaultsKey.mixerShowFinder)
        } else {
            var hidden = savedHiddenApps()
            hidden[id] = app.name
            persistHiddenApps(hidden)
        }
        publishHiddenApps()
        refreshApps()
    }

    /// Puts a hidden app back on the list; its saved volume and route apply
    /// again on the next refresh.
    func showInList(id: String) {
        if id == MixerRoutingSupport.finderBundleIdentifier {
            UserDefaults.standard.set(true, forKey: DefaultsKey.mixerShowFinder)
        } else {
            var hidden = savedHiddenApps()
            hidden.removeValue(forKey: id)
            persistHiddenApps(hidden)
        }
        publishHiddenApps()
        refreshApps()
    }

    private func savedHiddenApps() -> [String: String] {
        MixerRoutingSupport.sanitizedHiddenApps(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerHiddenApps) ?? [:])
    }

    private func persistHiddenApps(_ hidden: [String: String]) {
        if hidden.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.mixerHiddenApps)
        } else {
            UserDefaults.standard.set(hidden, forKey: DefaultsKey.mixerHiddenApps)
        }
    }

    /// Rebuilds the published hidden list: the stored map, plus the Finder
    /// while its toggle keeps it out, sorted the same way as the visible rows.
    private func publishHiddenApps() {
        var entries = savedHiddenApps().map { MixerHiddenApp(id: $0.key, name: $0.value) }
        if !UserDefaults.standard.bool(forKey: DefaultsKey.mixerShowFinder) {
            let finderID = MixerRoutingSupport.finderBundleIdentifier
            let name = NSRunningApplication.runningApplications(withBundleIdentifier: finderID)
                .first?.localizedName ?? "Finder"
            entries.append(MixerHiddenApp(id: finderID, name: name))
        }
        entries.sort {
            MixerRoutingSupport.displayOrderedBefore(name: $0.name, id: $0.id,
                                                     otherName: $1.name, otherID: $1.id)
        }
        if hiddenApps != entries { hiddenApps = entries }
    }

    /// The volume of a row: from disk when the row has a key to save under,
    /// otherwise from this session only. Static so a refresh pass can resolve
    /// rows off the main thread from copies of the session maps.
    private static func storedVolume(for identity: MixerRowIdentity,
                                     saved: [String: Double],
                                     session: [String: Double]) -> Double? {
        guard let key = identity.persistenceID else { return session[identity.rowID] }
        return saved[key]
    }

    private static func storedRoute(for identity: MixerRowIdentity,
                                    saved: [String: String],
                                    session: [String: String]) -> String? {
        guard let key = identity.persistenceID else { return session[identity.rowID] }
        return saved[key]
    }

    private func storedVolume(for identity: MixerRowIdentity, saved: [String: Double]) -> Double? {
        Self.storedVolume(for: identity, saved: saved, session: sessionVolumes)
    }

    private func storedRoute(for identity: MixerRowIdentity, saved: [String: String]) -> String? {
        Self.storedRoute(for: identity, saved: saved, session: sessionRoutes)
    }

    /// Main thread. A refresh pass resolves volumes from the copy it captured
    /// when it was requested, and `setVolume` can write while the pass is still
    /// reading the HAL. Resolving them again at publish time keeps that newer
    /// write from being reverted; everything else in a row stays as read.
    private func applyingCurrentVolumes(to rows: [MixerApp], now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> [MixerApp] {
        let saved = savedVolumes()
        var previous = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let next = rows.map { row in
            var row = row
            row.volume = row.isBypassed ? 1 : (storedVolume(for: row.identity, saved: saved) ?? 1)
            guard let old = previous[row.id] else { return row }
            if !row.isBypassed, !isUnity(row.volume) {
                row.awaitingOutput = old.awaitingOutput || old.effectiveOutputDeviceUID != row.effectiveOutputDeviceUID
            }
            let sameSource = old.hasSameSource(as: row)
            guard sameSource || row.startsFinderAudio(after: old) else { return row }
            let sameOutput = old.hasSameOutput(as: row)
            let sameControls = sameSource && sameOutput
            if !old.isPlaying, row.isPlaying, let uid = row.effectiveOutputDeviceUID,
               MixerRoutingSupport.isAirPlaySentinel(uid) {
                engines[row.id]?.gainBox.requireRender()
                builds.pending[row.id]?.gainBox.requireRender()
            }
            if var change = old.defaultChange {
                guard outputDevices.contains(where: { $0.uid == change.targetUID }) else { return row }
                if let deadline = change.deadline, now >= deadline { return row }
                if row.effectiveOutputDeviceUID != change.targetUID {
                    guard row.effectiveOutputDeviceUID == change.previousUID
                        || row.effectiveOutputDeviceUID.map(change.supersededUIDs.contains) == true else { return row }
                    if change.deadline == nil { change.deadline = now + 2 }
                    row.defaultChange = change
                }
            }
            let becameDefault = old.selectedOutputDeviceUID != nil && row.selectedOutputDeviceUID == nil
                && old.selectedOutputDeviceUID == row.effectiveOutputDeviceUID
                && old.effectiveOutputDeviceUID == row.effectiveOutputDeviceUID
            if sameOutput || becameDefault || old.defaultChange != nil {
                if sameControls { row.volumeControlID = old.volumeControlID }
                if row.volume <= 0.001 { row.mutedRequest = old.mutedRequest }
                if let request = old.pendingVolume, request.matchesStoredVolume(row.volume) {
                    row.pendingVolume = request
                    row.volume = old.volume
                }
                if sameControls || becameDefault, old.pendingVolume == row.pendingVolume {
                    previous.removeValue(forKey: row.id)
                }
            }
            return row
        }
        for (id, old) in previous {
            old.cancelHandoff(on: engines[id], builds: &builds)
        }
        return next
    }

    private func persistVolume(_ volume: Double, for app: MixerApp) {
        guard let id = app.persistenceID else {
            // Neither a bundle id nor a display name: nothing stable to write
            // down. The slider still works while the app runs.
            if isUnity(volume) {
                sessionVolumes.removeValue(forKey: app.id)
            } else {
                sessionVolumes[app.id] = volume
            }
            return
        }
        var volumes = savedVolumes()
        if isUnity(volume) {
            volumes.removeValue(forKey: id)
        } else {
            volumes[id] = volume
        }
        Defaults.storeAppVolumePositions(volumes, set: UserDefaults.standard.set)
    }

    private func persistOutputDeviceUID(_ uid: String?, for app: MixerApp) {
        guard let id = app.persistenceID else {
            if let uid {
                sessionRoutes[app.id] = uid
            } else {
                sessionRoutes.removeValue(forKey: app.id)
            }
            return
        }
        var routes = savedOutputDeviceUIDs()
        if let uid {
            routes[id] = uid
        } else {
            routes.removeValue(forKey: id)
        }
        UserDefaults.standard.set(routes, forKey: DefaultsKey.appOutputDevices)
    }

    private func persistOutputDeviceUIDs(_ routes: [String: String]) {
        if routes.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.appOutputDevices)
        } else {
            UserDefaults.standard.set(routes, forKey: DefaultsKey.appOutputDevices)
        }
    }

    private func clearPermissionIfNoActiveAdjustments() {
        guard needsPermission,
              !apps.contains(where: appNeedsEngine),
              engines.isEmpty,
              builds.isEmpty else { return }
        needsPermission = false
    }

    // MARK: - CoreAudio plumbing

    /// Every process object the audio HAL knows about. The island's level
    /// reader groups them by responsible app the same way this mixer does.
    static func audioProcessObjects() -> [AudioObjectID] {
        objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    }

    /// The bundle id the audio HAL itself reports for a process object. Used
    /// only to fill in an identity the running-application lookup could not
    /// provide, never to override it.
    private static func processBundleIdentifier(of object: AudioObjectID) -> String? {
        guard #available(macOS 14.4, *) else { return nil }
        var bundleRef: CFString = "" as CFString
        guard read(object, kAudioProcessPropertyBundleID, &bundleRef) else { return nil }
        let bundleID = bundleRef as String
        return bundleID.isEmpty ? nil : bundleID
    }

    private static let outputVolumeSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        kAudioDevicePropertyVolumeScalar,
    ]

    private static func outputVolume(for deviceID: AudioObjectID) -> Float32? {
        for selector in outputVolumeSelectors {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var volume: Float32 = 0
            if read(deviceID, selector, &volume, scope: kAudioObjectPropertyScopeOutput) {
                return volume
            }
        }
        return nil
    }

    static func hasSettableOutputVolume(for deviceID: AudioObjectID) -> Bool {
        for selector in outputVolumeSelectors {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var isSettable = DarwinBoolean(false)
            if AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
               isSettable.boolValue {
                return true
            }
        }
        return false
    }

    private static func outputDevices(defaultUID: String?) -> [MixerOutputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),
                                             &address, 0, nil, &size) == noErr else { return [] }
        var deviceIDs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &deviceIDs) == noErr else { return [] }

        var devices: [MixerOutputDevice] = []
        for deviceID in deviceIDs {
            let streams = outputStreams(deviceID)
            guard !streams.isEmpty else { continue }

            var isAlive: UInt32 = 1
            if read(deviceID, kAudioDevicePropertyDeviceIsAlive, &isAlive), isAlive == 0 {
                continue
            }
            var isHidden: UInt32 = 0
            if read(deviceID, kAudioDevicePropertyIsHidden, &isHidden), isHidden != 0 {
                continue
            }
            let canBeDefaultOutput = canBeDefault(deviceID,
                                                  selector: kAudioDevicePropertyDeviceCanBeDefaultDevice)
            let canBeDefaultSystemOutput = canBeDefault(
                deviceID,
                selector: kAudioDevicePropertyDeviceCanBeDefaultSystemDevice)

            guard let uid = outputDeviceUID(for: deviceID), !uid.isEmpty else { continue }

            var nameRef: CFString = "" as CFString
            let name = read(deviceID, kAudioObjectPropertyName, &nameRef)
                ? nameRef as String
                : uid
            guard !MicMuteSupport.isOwnDevice(name: name) else { continue }
            let dataSourceName = outputDataSourceName(for: deviceID)
            let terminalTypes: [UInt32] = streams.compactMap { stream in
                var terminal: UInt32 = kAudioStreamTerminalTypeUnknown
                return read(stream, kAudioStreamPropertyTerminalType, &terminal) ? terminal : nil
            }
            var transportType: UInt32 = 0
            _ = read(deviceID, kAudioDevicePropertyTransportType, &transportType)

            devices.append(MixerOutputDevice(id: uid,
                                             uid: uid,
                                             name: name,
                                             isDefault: uid == defaultUID,
                                             isHeadphones: MixerRoutingSupport.outputLooksLikeHeadphones(
                                                name: name,
                                                uid: uid,
                                                dataSourceName: dataSourceName,
                                                terminalTypes: terminalTypes),
                                             isAirPlay: transportType == kAudioDeviceTransportTypeAirPlay,
                                             canBeDefaultOutput: canBeDefaultOutput,
                                             canBeDefaultSystemOutput: canBeDefaultSystemOutput,
                                             priorityTier: MixerRoutingSupport.PriorityTier(
                                                transportType: transportType),
                                             audioObjectID: deviceID))
        }

        // Always listed while the picker API exists, next to any AirPlay device
        // macOS itself exposes: the two are different routes. It is a per-app
        // route only: picking a speaker never moves the Mac's own output, so it
        // is never offered as the system, alert-sound or priority output.
        if AirPlayRouteManager.isListed {
            let airPlayName: String
            if let active = AirPlayRouteManager.currentSpeakerName, !active.isEmpty {
                airPlayName = "\(active) (AirPlay)"
            } else {
                airPlayName = "AirPlay"
            }
            devices.append(MixerOutputDevice(id: AirPlayRouteManager.airPlaySentinelUID,
                                             uid: AirPlayRouteManager.airPlaySentinelUID,
                                             name: airPlayName,
                                             isDefault: false,
                                             isHeadphones: false,
                                             isAirPlay: true,
                                             canBeDefaultOutput: false,
                                             canBeDefaultSystemOutput: false,
                                             priorityTier: .hardware,
                                             audioObjectID: 0))
        }

        return devices.sorted { lhs, rhs in
            MixerRoutingSupport.deviceDisplayOrderedBefore(
                isDefault: lhs.isDefault, name: lhs.name, uid: lhs.uid,
                otherIsDefault: rhs.isDefault, otherName: rhs.name, otherUID: rhs.uid)
        }
    }

    private static func outputDataSourceName(for deviceID: AudioObjectID) -> String? {
        var dataSourceID: UInt32 = 0
        guard read(deviceID,
                   kAudioDevicePropertyDataSource,
                   &dataSourceID,
                   scope: kAudioObjectPropertyScopeOutput) else { return nil }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSourceNameForIDCFString,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var nameRef: CFString = "" as CFString
        let status = withUnsafeMutablePointer(to: &dataSourceID) { dataSourcePointer in
            withUnsafeMutablePointer(to: &nameRef) { namePointer in
                var translation = AudioValueTranslation(
                    mInputData: UnsafeMutableRawPointer(dataSourcePointer),
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: UnsafeMutableRawPointer(namePointer),
                    mOutputDataSize: UInt32(MemoryLayout<CFString>.size))
                var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                return AudioObjectGetPropertyData(
                    deviceID,
                    &address,
                    0,
                    nil,
                    &size,
                    &translation)
            }
        }
        guard status == noErr else { return nil }
        return nameRef as String
    }

    /// How many channels each output stream of a device carries, in order,
    /// empty when the device cannot say.
    fileprivate static func outputStreamChannels(of deviceID: AudioObjectID) -> [Int] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size) else { return [] }
        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, storage) == noErr else {
            return []
        }
        return UnsafeMutableAudioBufferListPointer(
            storage.assumingMemoryBound(to: AudioBufferList.self)).map { Int($0.mNumberChannels) }
    }

    fileprivate static func outputStreams(_ deviceID: AudioObjectID) -> [AudioStreamID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioStreamID>.size else { return [] }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &streams) == noErr else { return [] }
        return Array(streams.prefix(Int(size) / MemoryLayout<AudioStreamID>.size))
    }

    private static func canBeDefault(_ deviceID: AudioObjectID,
                                     selector: AudioObjectPropertySelector) -> Bool {
        var value: UInt32 = 0
        return read(deviceID, selector, &value, scope: kAudioObjectPropertyScopeOutput) && value != 0
    }

    private static func defaultOutputDeviceUID(
        selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice
    ) -> String? {
        var defaultDevice = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject),
                   selector, &defaultDevice),
              defaultDevice != 0 else { return nil }
        return outputDeviceUID(for: defaultDevice)
    }

    static func outputDeviceUID(for device: AudioObjectID) -> String? {
        var uidRef: CFString = "" as CFString
        guard read(device, kAudioDevicePropertyDeviceUID, &uidRef) else { return nil }
        return uidRef as String
    }

    static func isOutputDeviceAlive(_ device: AudioObjectID) -> Bool {
        var alive: UInt32 = 0
        return read(device, kAudioDevicePropertyDeviceIsAlive, &alive) && alive == 1
    }

    private static func setDefaultDevice(_ deviceID: AudioObjectID,
                                         selector: AudioObjectPropertySelector) -> OSStatus {
        var nextDeviceID = deviceID
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                          &address,
                                          0,
                                          nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size),
                                          &nextDeviceID)
    }

    private static func setOutputVolume(_ volume: Float32, for deviceID: AudioObjectID,
                                        permitsFallback: Bool = true) -> Bool {
        let clamped = min(max(volume, 0), 1)
        for selector in outputVolumeSelectors {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }

            var isSettable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
                  isSettable.boolValue else { continue }

            var nextVolume = clamped
            let status = AudioObjectSetPropertyData(deviceID,
                                                    &address,
                                                    0,
                                                    nil,
                                                    UInt32(MemoryLayout<Float32>.size),
                                                    &nextVolume)
            if status == noErr { return true }
            if !permitsFallback { return false }
        }
        return false
    }

    /// System volume as people mean it: the default output device's main
    /// scalar. Static on purpose so callers (the command bar) never spin the
    /// mixer up; false when the device exposes no software volume control.
    @discardableResult
    static func setSystemOutputVolume(_ volume: Double) -> Bool {
        guard let device = defaultOutputDeviceID() else { return false }
        let level = min(max(volume, 0), 1)
        let applied = setOutputVolume(Float32(level), for: device)
        // Mute is a separate switch from the level, so asking for a volume
        // while the Mac is muted would set a number nobody can hear, and 0%
        // without the switch still plays on some outputs. The switch follows
        // the level, as the system's own volume keys do; an output without
        // a settable mute element takes the level alone.
        setOutputMuted(MixerRoutingSupport.mutesOutput(atVolume: level), for: device)
        return applied
    }

    /// Whether the sound is currently cut, or nil when this output has no
    /// mute switch of its own.
    static func systemOutputIsMuted() -> Bool? {
        guard let device = defaultOutputDeviceID() else { return nil }
        return outputMuted(for: device)
    }

    @discardableResult
    static func setSystemOutputMuted(_ muted: Bool) -> Bool {
        guard let device = defaultOutputDeviceID() else { return false }
        return setOutputMuted(muted, for: device)
    }

    static func defaultOutputDeviceID() -> AudioObjectID? {
        var device = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject),
                   kAudioHardwarePropertyDefaultOutputDevice, &device),
              device != 0 else { return nil }
        return device
    }

    /// The mute switch can sit on the device as a whole or on each channel,
    /// depending on the driver, so both are tried before giving up.
    private static func muteElements(for deviceID: AudioObjectID) -> [AudioObjectPropertyElement] {
        [kAudioObjectPropertyElementMain, 1, 2]
    }

    private static func outputMuted(for deviceID: AudioObjectID) -> Bool? {
        for element in muteElements(for: deviceID) {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: element)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr
            else { continue }
            return value != 0
        }
        return nil
    }

    @discardableResult
    private static func setOutputMuted(_ muted: Bool, for deviceID: AudioObjectID) -> Bool {
        var changed = false
        for element in muteElements(for: deviceID) {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                     mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: element)
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
                  settable.boolValue else { continue }
            var value: UInt32 = muted ? 1 : 0
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil,
                                          UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
                changed = true
            }
        }
        return changed
    }

    /// A property holding a list of objects, empty when it cannot be read.
    /// Only what the HAL actually returned counts, and never a zero ID.
    fileprivate static func objectList(_ object: AudioObjectID,
                                       _ selector: AudioObjectPropertySelector,
                                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioObjectID>.size) else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter { $0 != 0 }
    }

    /// The UIDs of every device inside an aggregate, empty for any other
    /// device. The list arrives retained, and is released here.
    fileprivate static func subDeviceUIDs(of device: AudioObjectID) -> [String] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioAggregateDevicePropertyFullSubDeviceList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var list: Unmanaged<CFArray>?
        var size = UInt32(MemoryLayout<Unmanaged<CFArray>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &list) == noErr,
              size == UInt32(MemoryLayout<Unmanaged<CFArray>?>.size),
              let list else { return [] }
        return (list.takeRetainedValue() as? [String]) ?? []
    }

    /// The device the HAL knows by this UID, nil when none is connected.
    fileprivate static func deviceID(forUID uid: String) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var qualifier = uid as CFString
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafePointer(to: &qualifier) { pointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), pointer, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    @discardableResult
    fileprivate static func read<T>(_ object: AudioObjectID,
                                    _ selector: AudioObjectPropertySelector,
                                    _ value: inout T,
                                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size,
                                       UnsafeMutableRawPointer(pointer)) == noErr
        }
    }
}

// MARK: - Tap engine

/// Availability-erased face of the engine, so the mixer can store engines on
/// any macOS while the implementation requires 14.4.
private protocol GainEngine: MixerGainTarget {
    /// The hardware output that clocks an engine streaming elsewhere (AirPlay),
    /// nil for an engine that plays on `outputDeviceUID` itself.
    var clockDeviceUID: String? { get }
    /// True when keeping the tap would play on the app's own output.
    var capturesOnlyTargetOutput: Bool { get }
    /// A tap can deliver complete buffers of zeros from the moment it starts.
    /// Only a tap that actually received sound may replace default playback at unity.
    var hasCapturedSignal: Bool { get }
    /// How many IO callbacks the engine has completed. A count that stops
    /// moving while the tapped app is playing means the aggregate is no
    /// longer rendering, so the tap can only mute (issue #341).
    var renderCycles: UInt64 { get }
    var requiresRebuild: Bool { get }
    /// Reads again the output the app plays to, in case a move went
    /// unannounced, and corrects the tap's level for it. Unless `immediately`,
    /// at most once a second, however often it is asked.
    func refreshLevelCompensation(immediately: Bool)
    func stop()
}

private extension GainEngine {
    var requiresRebuild: Bool { false }
    var capturesOnlyTargetOutput: Bool { false }
    var hasCapturedSignal: Bool { false }
}

/// Keeps a tap's level correct for the outputs its processes play to.
///
/// The stereo mixdown tap loses level according to that output
/// (`MixerRoutingSupport.tapLevelCompensation`), and the app can move to
/// another one while the engine keeps running, as when headphones take over
/// from a TV. Each move is announced on the app's process objects, so the
/// correction is read again at once, off the audio thread. Without that, an
/// app moving from a wide output to a stereo one would play several times
/// too loud until something else refreshed it.
///
/// A tap that mixes every process but a few, like the screen recorder's,
/// follows them as they come and go, since a video started mid recording can
/// play through a process that was not there before. Only the processes that
/// arrived or left change their listeners, and a change that leaves the
/// watch's processes as they were costs no read.
final class LevelCompensationWatch {
    /// Touched only on `queue` once the watch follows the process list.
    private var objects: [AudioObjectID]
    /// Set when the watch follows every process but these.
    private let excluded: Set<AudioObjectID>?
    private let store: (Float) -> Void
    private let onSoleOutputChange: ((AudioObjectID?) -> Void)?
    /// Guards the listener bookkeeping, which a followed process list
    /// changes on `queue` while `stopListening` may run on a teardown queue.
    private let listenLock = NSLock()
    private var listenedObjects: [AudioObjectID] = []
    private var runningListeners = Set<AudioObjectID>()
    private var listensToProcessList = false
    private var client: UnsafeMutableRawPointer?
    /// One read waits at most, however often a slider drag or a burst of
    /// announcements asks for one. An urgent request among them is read even
    /// when the last read is recent.
    private let pendingLock = NSLock()
    private var refreshPending = false
    private var immediatePending = false
    private var stopped = false
    private var isStopped: Bool { pendingLock.withLock { stopped } }
    /// Serial, so two reads in a row cannot land out of order, and one per
    /// engine, so a read waiting on an output that is being reconfigured
    /// never holds back another engine's correction. The two values below
    /// are touched only on it.
    private let queue = DispatchQueue(label: "com.vorssaint.utils.mixer.level",
                                      qos: .userInitiated)
    private var lastDevices = Set<AudioObjectID>()
    private var lastSoleOutput: AudioObjectID?
    private var lastReadAt: CFAbsoluteTime = 0

    /// How long an engine being built waits for its first read. Long enough
    /// for any output that answers, short enough that one being reconfigured
    /// never holds the shared build queue behind it.
    private static let firstReadWait = DispatchTimeInterval.milliseconds(50)
    private let firstRead = DispatchSemaphore(value: 0)

    private init(objects: [AudioObjectID], excluded: Set<AudioObjectID>? = nil,
                 onSoleOutputChange: ((AudioObjectID?) -> Void)? = nil,
                 store: @escaping (Float) -> Void) {
        self.objects = objects
        self.excluded = excluded
        self.onSoleOutputChange = onSoleOutputChange
        self.store = store
    }

    /// Listens first and reads after, so a move made while the engine was
    /// being built is already in the first value. The read runs on the
    /// watch's own queue like every later one, while the engine builds the
    /// rest, and `waitForFirstRead` awaits it only briefly. Until it lands,
    /// or for an app that plays nowhere yet, the app plays with no
    /// correction and gets it once its output answers or is announced.
    static func started(objects: [AudioObjectID],
                        onSoleOutputChange: ((AudioObjectID?) -> Void)? = nil,
                        store: @escaping (Float) -> Void) -> LevelCompensationWatch {
        let watch = LevelCompensationWatch(objects: objects, onSoleOutputChange: onSoleOutputChange, store: store)
        let client = AudioListenerClients.reserve(for: watch)
        for object in objects {
            var address = Self.address
            guard AudioObjectAddPropertyListener(object, &address, Self.listener, client) == noErr else { continue }
            watch.listenedObjects.append(object)
            // One process can start while another already keeps the row
            // playing, without a change to either process's device list.
            if onSoleOutputChange != nil, objects.count > 1 {
                var running = Self.runningAddress
                if AudioObjectAddPropertyListener(object, &running, Self.listener, client) == noErr {
                    _ = watch.listenLock.withLock { watch.runningListeners.insert(object) }
                }
            }
        }
        if watch.listenedObjects.isEmpty {
            AudioListenerClients.forget(client)
        } else {
            watch.client = client
        }
        watch.queue.async {
            watch.read()
            watch.firstRead.signal()
        }
        return watch
    }

    /// Follows every process but these, read the same way. The process list
    /// is listened to first, so a process that arrives while the first read
    /// runs is not missed.
    static func started(everyProcessExcept excluded: [AudioObjectID],
                        store: @escaping (Float) -> Void) -> LevelCompensationWatch {
        let watch = LevelCompensationWatch(objects: [], excluded: Set(excluded), store: store)
        let client = AudioListenerClients.reserve(for: watch)
        watch.client = client
        var address = Self.processListAddress
        watch.listensToProcessList = AudioObjectAddPropertyListener(
            AudioObjectID(kAudioObjectSystemObject), &address, Self.listener, client) == noErr
        watch.queue.async {
            _ = watch.followProcessList()
            watch.read()
            watch.firstRead.signal()
        }
        return watch
    }

    /// Called once, just before the engine starts rendering.
    func waitForFirstRead() {
        _ = firstRead.wait(timeout: .now() + Self.firstReadWait)
    }

    func refresh(immediately: Bool) {
        let queued = pendingLock.withLock {
            guard !stopped else { return false }
            immediatePending = immediatePending || immediately
            guard !refreshPending else { return false }
            refreshPending = true
            return true
        }
        guard queued else { return }
        queue.async { [self] in
            // Cleared before the read, so a move announced during it is read too.
            let immediately = pendingLock.withLock {
                defer {
                    refreshPending = false
                    immediatePending = false
                }
                return immediatePending
            }
            guard MixerRoutingSupport.tapLevelReadIsDue(
                immediately: immediately,
                sinceLastRead: CFAbsoluteTimeGetCurrent() - lastReadAt) else { return }
            read()
        }
    }

    /// Cancel pending reads now, without waiting for a HAL call. The teardown
    /// operation owns the watch until it can detach the registrations.
    func stop() {
        // No tap, and so no watch, exists before macOS 14.4.
        guard #available(macOS 14.4, *) else { return }
        let shouldStop = pendingLock.withLock {
            guard !stopped else { return false }
            stopped = true
            return true
        }
        guard shouldStop else { return }
        TapGainEngine.teardownQueue.addOperation { [self] in stopListening() }
    }

    /// Retire the token before calling the HAL. Even a refused removal or
    /// a callback already in flight cannot dereference a released watch.
    private func stopListening() {
        let (client, listened, running, processList) = listenLock.withLock {
            defer {
                self.client = nil
                listenedObjects.removeAll()
                runningListeners.removeAll()
                listensToProcessList = false
            }
            return (self.client, listenedObjects, runningListeners, listensToProcessList)
        }
        guard let client else { return }
        AudioListenerClients.forget(client)
        for object in listened {
            var address = Self.address
            _ = AudioObjectRemovePropertyListener(object, &address, Self.listener, client)
        }
        for object in running {
            var address = Self.runningAddress
            _ = AudioObjectRemovePropertyListener(object, &address, Self.listener, client)
        }
        if processList {
            var address = Self.processListAddress
            _ = AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &address,
                                                  Self.listener, client)
        }
    }

    /// Picks up the processes that arrived and lets go of those that left,
    /// answering whether anything changed. Runs on `queue` only.
    private func followProcessList() -> Bool {
        guard let excluded, !isStopped else { return false }
        let current = AppVolumeMixer.audioProcessObjects().filter { $0 != 0 && !excluded.contains($0) }
        guard Set(current) != Set(objects) else { return false }
        objects = current
        listenLock.withLock {
            // Stopped: nothing may be added that no one would remove.
            guard let client, !isStopped else { return }
            let changes = MixerRoutingSupport.listenerChanges(listened: Set(listenedObjects),
                                                              wanted: Set(current))
            listenedObjects.removeAll { object in
                guard changes.remove.contains(object) else { return false }
                var address = Self.address
                let status = AudioObjectRemovePropertyListener(object, &address, Self.listener, client)
                // A process that quit took its listener with it. Any other
                // failure stays tracked for another removal attempt at stop.
                return status == noErr || status == kAudioHardwareBadObjectError
            }
            for object in changes.add {
                var address = Self.address
                if AudioObjectAddPropertyListener(object, &address, Self.listener, client) == noErr {
                    listenedObjects.append(object)
                }
            }
        }
        return true
    }

    /// Runs on `queue` only.
    private func read() {
        guard !isStopped else { return }
        lastReadAt = CFAbsoluteTimeGetCurrent()
        var devices = Set<AudioObjectID>()
        var allOutputsKnown = true
        for object in objects {
            let outputs = Self.processOutputDevices(of: object)
            if outputs.isEmpty, onSoleOutputChange != nil {
                // Missing route data is safe to ignore only for an observed,
                // positively idle helper. An unreadable client may play elsewhere.
                var running: UInt32 = 1
                if !listenLock.withLock({ runningListeners.contains(object) })
                    || !AppVolumeMixer.read(object, kAudioProcessPropertyIsRunningOutput, &running,
                                             scope: kAudioObjectPropertyScopeGlobal)
                    || running != 0 {
                    allOutputsKnown = false
                }
            }
            devices.formUnion(outputs)
        }
        guard !isStopped else { return }
        if let onSoleOutputChange {
            let soleOutput = allOutputsKnown && devices.count == 1 ? devices.first : nil
            if lastSoleOutput != soleOutput {
                lastSoleOutput = soleOutput
                onSoleOutputChange(soleOutput)
            }
        }
        if let first = MixerRoutingSupport.tapLevelBeforeReading(
            devices: devices,
            lastDevices: lastDevices,
            defaultOutputDevices: devices.isEmpty ? Self.defaultOutputDevices() : []),
           !isStopped {
            store(Float(first))
        }
        guard !devices.isEmpty else { return }
        lastDevices = devices
        let compensation = MixerRoutingSupport.tapLevelCompensation(
            streamChannels: devices.map { Self.stereoStreamChannels(of: $0) })
        guard !isStopped else { return }
        store(Float(compensation))
    }

    /// The outputs a process plays to right now, empty while it plays nothing.
    /// A process on an aggregate lists the devices inside it.
    private static func processOutputDevices(of process: AudioObjectID) -> [AudioObjectID] {
        AppVolumeMixer.objectList(process, address.mSelector, scope: address.mScope)
    }

    /// The default output as an app's own outputs would list it. The devices
    /// inside an aggregate are found by UID, so they are the same device
    /// objects the app reports, never the aggregate's own sub-device objects.
    private static func defaultOutputDevices() -> Set<AudioObjectID> {
        guard let output = AppVolumeMixer.defaultOutputDeviceID() else { return [] }
        return MixerRoutingSupport.outputDevices(of: output,
                                                 subDeviceUIDs: AppVolumeMixer.subDeviceUIDs(of:),
                                                 deviceForUID: AppVolumeMixer.deviceID(forUID:))
    }

    /// Channels of the output stream a stereo app plays into on this device,
    /// which is what the tap's mixdown divides by.
    private static func stereoStreamChannels(of deviceID: AudioObjectID) -> Int? {
        let streams = AppVolumeMixer.outputStreamChannels(of: deviceID)
        guard !streams.isEmpty else { return nil }
        var stereoPair: (UInt32, UInt32) = (1, 2)
        _ = AppVolumeMixer.read(deviceID, kAudioDevicePropertyPreferredChannelsForStereo, &stereoPair,
                                scope: kAudioObjectPropertyScopeOutput)
        return MixerRoutingSupport.stereoStreamChannels(streamChannels: streams,
                                                        preferredLeftChannel: Int(stereoPair.0))
    }

    /// The device list announces changes only on the output scope.
    private static let address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyDevices,
                                                            mScope: kAudioObjectPropertyScopeOutput,
                                                            mElement: kAudioObjectPropertyElementMain)
    private static let runningAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                                   mElement: kAudioObjectPropertyElementMain)

    private static let processListAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private static let listener: AudioObjectPropertyListenerProc = { object, _, _, client in
        guard let watch = AudioListenerClients.owner(of: client) as? LevelCompensationWatch else { return noErr }
        if object == AudioObjectID(kAudioObjectSystemObject) {
            watch.queue.async {
                if watch.followProcessList() { watch.refresh(immediately: true) }
            }
        } else {
            watch.refresh(immediately: true)
        }
        return noErr
    }
}

/// Observes the contract captured by one IO callback. A format notification
/// suspends rendering immediately; HAL reads happen on a separate queue. A
/// real change leaves the old callback silent until the mixer replaces it.
/// Even a callback still arriving after stop has a retained, inert client.
@available(macOS 14.4, *)
private final class MixerTapConfiguration {
    struct Source {
        let device: AudioObjectID
        let stream: AudioObjectID
        let format: MixerTapFormat
    }

    private let tap: AudioObjectID
    private let aggregate: AudioObjectID
    private let objects: [AudioObjectID]
    private let source: Source?
    private let format: MixerTapFormat
    private let sampleRate: Double
    private let outputChannels: [Int]
    private let outputFormats: [AudioObjectID: MixerTapFormat]
    private let onInvalidated: () -> Void
    private let rendering = AtomicFloatBox(1)
    var gainBox: MixerGainBox?
    private let invalidated = AtomicFloatBox(0)
    var canRender: Bool { rendering.value != 0 }
    var requiresRebuild: Bool { invalidated.value != 0 }

    private let queue = DispatchQueue(label: "com.vorssaint.utils.mixer.format", qos: .userInitiated)
    private let lock = NSLock()
    private var pending = false
    private var immediatePending = false
    private var stopped = false
    private var lastReadAt: CFAbsoluteTime = 0
    private var registrations: [(AudioObjectID, AudioObjectPropertyAddress)] = []
    private var client: UnsafeMutableRawPointer?

    init(tap: AudioObjectID, aggregate: AudioObjectID, objects: [AudioObjectID],
         source: Source?, format: MixerTapFormat, sampleRate: Double, outputChannels: [Int],
         outputFormats: [AudioObjectID: MixerTapFormat],
         onInvalidated: @escaping () -> Void) {
        self.tap = tap
        self.aggregate = aggregate
        self.objects = objects
        self.source = source
        self.format = format
        self.sampleRate = sampleRate
        self.outputChannels = outputChannels
        self.outputFormats = outputFormats
        self.onInvalidated = onInvalidated
    }

    @discardableResult
    func start() -> Bool {
        let client = Unmanaged.passRetained(self).toOpaque()
        self.client = client
        var properties: [(AudioObjectID, AudioObjectPropertySelector, AudioObjectPropertyScope)] = [
            (tap, kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal),
            (aggregate, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal),
            (aggregate, kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput),
            (aggregate, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput),
        ]
        properties += outputFormats.keys.map {
            ($0, kAudioStreamPropertyVirtualFormat, kAudioObjectPropertyScopeGlobal)
        }
        if let source {
            if outputFormats[source.stream] == nil {
                properties.append((source.stream, kAudioStreamPropertyVirtualFormat, kAudioObjectPropertyScopeGlobal))
            }
            properties += objects.map { ($0, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput) }
        }
        for (object, selector, scope) in properties {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                                     mElement: kAudioObjectPropertyElementMain)
            if AudioObjectAddPropertyListener(object, &address, Self.listener, client) == noErr {
                registrations.append((object, address))
            }
        }
        if registrations.isEmpty {
            self.client = nil
            Unmanaged<MixerTapConfiguration>.fromOpaque(client).release()
        }
        guard registrations.count == properties.count else {
            stop()
            return false
        }
        // Close the interval between the initial reads and registration.
        refresh(immediately: true, suspend: true)
        return true
    }

    func refresh(immediately: Bool, suspend: Bool = false) {
        let enqueue = lock.withLock {
            guard !stopped, !requiresRebuild else { return false }
            if suspend {
                rendering.value = 0
                gainBox?.requireRender()
            }
            immediatePending = immediatePending || immediately || suspend
            guard !pending else { return false }
            pending = true
            return true
        }
        guard enqueue else { return }
        queue.async { [self] in
            let shouldRead = lock.withLock {
                let immediately = immediatePending
                pending = false
                immediatePending = false
                return !stopped && MixerRoutingSupport.tapLevelReadIsDue(
                    immediately: immediately, sinceLastRead: CFAbsoluteTimeGetCurrent() - lastReadAt)
            }
            guard shouldRead else { return }
            lastReadAt = CFAbsoluteTimeGetCurrent()
            let unchanged = isCurrent()
            let notify = lock.withLock {
                let notify = !stopped && !requiresRebuild && !unchanged
                if !unchanged {
                    rendering.value = 0
                    invalidated.value = 1
                } else if !stopped, !immediatePending, !requiresRebuild {
                    // A new format notification needs its own validation.
                    // A periodic poll may skip its read and cannot resume audio for us.
                    rendering.value = 1
                }
                return notify
            }
            if notify { onInvalidated() }
        }
    }

    private func isCurrent() -> Bool {
        var currentFormat = AudioStreamBasicDescription()
        var currentRate: Float64 = 0
        guard AppVolumeMixer.read(tap, kAudioTapPropertyFormat, &currentFormat),
              MixerTapFormat(currentFormat) == format,
              AppVolumeMixer.read(aggregate, kAudioDevicePropertyNominalSampleRate, &currentRate),
              currentRate == sampleRate,
              AppVolumeMixer.outputStreamChannels(of: aggregate) == outputChannels,
              Set(AppVolumeMixer.outputStreams(aggregate)) == Set(outputFormats.keys) else { return false }
        for (stream, expected) in outputFormats {
            guard AppVolumeMixer.read(stream, kAudioStreamPropertyVirtualFormat, &currentFormat),
                  MixerTapFormat(currentFormat, allowNonInterleaved: true) == expected else { return false }
        }
        if let source {
            guard AppVolumeMixer.read(source.stream, kAudioStreamPropertyVirtualFormat, &currentFormat),
                  MixerTapFormat(currentFormat) == source.format else { return false }
            let devices = Set(objects.flatMap {
                AppVolumeMixer.objectList($0, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)
            })
            // Silence alone does not move the app. A resumed process on a
            // different output needs a new capture even if its target stayed.
            guard devices.isEmpty || devices == [source.device] else { return false }
        }
        return true
    }

    func stop() {
        let client = lock.withLock {
            stopped = true
            rendering.value = 0
            defer { self.client = nil }
            return self.client
        }
        guard let client else { return }
        let registrations = self.registrations
        TapGainEngine.teardownQueue.addOperation {
            var removedAll = true
            for (object, storedAddress) in registrations {
                var address = storedAddress
                let status = AudioObjectRemovePropertyListener(object, &address, Self.listener, client)
                if status != noErr && status != kAudioHardwareBadObjectError { removedAll = false }
            }
            if removedAll { Unmanaged<MixerTapConfiguration>.fromOpaque(client).release() }
        }
    }

    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, client in
        guard let client else { return noErr }
        let watch = Unmanaged<MixerTapConfiguration>.fromOpaque(client).takeUnretainedValue()
        watch.refresh(immediately: true, suspend: true)
        return noErr
    }
}

/// The audio path for one routed app: a muted process tap feeding an aggregate
/// device whose IO proc re-renders the samples scaled by `gain` onto the chosen
/// output device.
@available(macOS 14.4, *)
private final class TapGainEngine: GainEngine {
    let tappedObjects: [AudioObjectID]
    let outputDeviceUID: String
    var clockDeviceUID: String? { nil }
    private let matchesNativeOutput = AtomicFloatBox(0)
    var capturesOnlyTargetOutput: Bool { matchesNativeOutput.value != 0 }
    private let capturedSignal = AtomicFloatBox(0)
    var hasCapturedSignal: Bool { capturedSignal.value != 0 }
    var hasRenderedAudio: Bool { configuration?.canRender == true && renderCycles > 0 }
    var gain: Float {
        get { gainBox.value }
        set { gainBox.value = MixerRoutingSupport.engineGain(newValue) }
    }

    private final class AtomicCycleBox {
        private var bits: Int64 = 0
        var value: UInt64 { UInt64(bitPattern: OSAtomicAdd64Barrier(0, &bits)) }
        func increment() { _ = OSAtomicIncrement64Barrier(&bits) }
    }

    /// One linked limiter for every output channel, preallocated so the
    /// realtime thread never allocates. Touched only by the IO proc.
    private final class LimiterBox {
        let lookahead: BoostLookaheadBufferListLimiter
        var fallback = BoostBufferListLimiter()
        init(channelCapacity: Int) {
            lookahead = BoostLookaheadBufferListLimiter(channelCapacity: channelCapacity)
        }

        func reset() {
            lookahead.reset()
            fallback = BoostBufferListLimiter()
        }

        func process(_ output: UnsafeMutableAudioBufferListPointer, release: Float) {
            var frames = Int.max
            for index in 0..<output.count
            where output[index].mData != nil && output[index].mNumberChannels > 0 {
                frames = min(frames, MixerRender.frames(bytes: output[index].mDataByteSize,
                                                        channels: output[index].mNumberChannels))
            }
            guard frames > 0, frames < Int.max else { return }
            if !lookahead.process(output, frames: frames, release: release) {
                fallback.process(output, frames: frames, release: release)
            }
        }
    }

    let gainBox: MixerGainBox
    /// Multiplies the gain to give back what the tap took from the app's
    /// output. Same one-float exchange as the gain.
    private let compensationBox = AtomicFloatBox(1)
    private let cycleBox = AtomicCycleBox()
    private let releaseBox = AtomicFloatBox(BoostLimiter.release(sampleRate: 48000))
    var renderCycles: UInt64 { cycleBox.value }
    var requiresRebuild: Bool { configuration?.requiresRebuild ?? false }
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?
    private var configuration: MixerTapConfiguration?
    private var levelWatch: LevelCompensationWatch?

    init?(objects: [AudioObjectID], gainBox: MixerGainBox, outputDeviceUID: String) {
        tappedObjects = objects
        self.gainBox = gainBox
        self.outputDeviceUID = outputDeviceUID

        guard let capture = Self.createTap(objects: objects, outputDeviceUID: outputDeviceUID) else { return nil }
        tapID = capture.id
        // Started before the aggregate, so its first read runs while the
        // aggregate is built. Every failure from here on calls stop().
        let compensation = compensationBox
        if capture.source == nil {
            // A stereo mixdown hears the app on every device. Retaining it at
            // unity is safe only while every active process reports our target output.
            let targetDevice = AppVolumeMixer.deviceID(forUID: outputDeviceUID)
            let matches = matchesNativeOutput
            levelWatch = LevelCompensationWatch.started(objects: objects, onSoleOutputChange: { device in
                let wasMatching = matches.value != 0
                let isMatching = device != nil && device == targetDevice
                matches.value = isMatching ? 1 : 0
                if wasMatching && !isMatching {
                    DispatchQueue.main.async { AppVolumeMixer.shared.reconcileAudioConfigurationChanges() }
                }
            }) { compensation.value = $0 }
        } else {
            // The tap captures this device stream only. Its configuration
            // already invalidates the engine when the app changes device.
            matchesNativeOutput.value = 1
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Vorssaint Mixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputDeviceUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: capture.uid,
                kAudioSubTapDriftCompensationKey: true,
            ]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr,
              aggregateID != 0 else {
            // Fully initialized from here, so deinit calls stop() too. One
            // stop() tears down once and leaves nothing for the second.
            aggregateID = 0
            stop()
            return nil
        }

        let box = gainBox
        guard let sampleRate = Self.nominalSampleRate(of: aggregateID) else {
            stop()
            return nil
        }
        let outputChannels = AppVolumeMixer.outputStreamChannels(of: aggregateID)
        guard !outputChannels.isEmpty,
              capture.source == nil || outputChannels.reduce(0, +) == capture.format.channels,
              let outputFormats = Self.outputFormats(of: aggregateID) else {
            stop()
            return nil
        }
        let configuration = MixerTapConfiguration(tap: tapID, aggregate: aggregateID, objects: objects,
                                                   source: capture.source, format: capture.format,
                                                   sampleRate: sampleRate, outputChannels: outputChannels,
                                                   outputFormats: outputFormats) {
            DispatchQueue.main.async { AppVolumeMixer.shared.reconcileAudioConfigurationChanges() }
        }
        self.configuration = configuration
        configuration.gainBox = gainBox
        let ramp = TapLevelRamp()
        let appliedGain = MixerRender.AppliedGain()
        // A boost pushes loud samples past full scale, and clamping the
        // overshoot flattens every peak into audible crackle (issue #326).
        // The limiter turns the whole signal down for just the moment a peak
        // would not fit, so a boosted app gets louder without distorting.
        let limiterBox = LimiterBox(
            channelCapacity: max(2, outputChannels.reduce(0, +)))
        releaseBox.value = BoostLimiter.release(sampleRate: sampleRate)
        let release = releaseBox
        let cycles = cycleBox
        let signal = capturedSignal
        let tapChannels = capture.format.channels
        guard AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil, { now, input, _, output, _ in
            let inputBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputBuffers = UnsafeMutableAudioBufferListPointer(output)
            // Never drain the previous format's lookahead into a new clock
            // or reinterpret a changed stream as the old Float32 layout.
            let ticket = box.ticket
            guard configuration.canRender else {
                MixerRender.silence(outputBuffers)
                limiterBox.reset()
                appliedGain.reset()
                return
            }
            // The output clock keeps moving through a short or missing tap
            // buffer. Advance the delay over its silence too, or buffered
            // audio is cut off and then replayed late on the next callback.
            defer { limiterBox.process(outputBuffers, release: release.value) }
            guard let tapIndex = MixerRender.tapBufferIndex(in: inputBuffers,
                                                            tapChannels: tapChannels) else {
                // No samples to put in the buffer is not a reason to leave it:
                // whatever the HAL left there plays otherwise (issue #326).
                MixerRender.silence(outputBuffers)
                appliedGain.reset()
                return
            }
            let gain = box.value * ramp.next(toward: compensation.value, hostTime: now.pointee.mHostTime)
            // `render` silences whatever it does not fill, so every path from
            // here on leaves the output written.
            let frames = MixerRender.render(source: inputBuffers[tapIndex],
                                            into: outputBuffers,
                                            gain: gain,
                                            rampingFrom: appliedGain)
            // Draining delayed audio alone must not hide a stalled capture
            // from the engine's recovery check.
            guard frames > 0 else {
                appliedGain.reset()
                return
            }
            // Check the tap before gain, never the muted or delayed output.
            // Digital silence still counts as progress for a required route.
            if signal.value == 0 {
                if MixerRender.containsSignal(inputBuffers[tapIndex], frames: frames) {
                    signal.value = 1
                } else {
                    // Silent startup blocks have no audible gain to ramp from.
                    appliedGain.reset()
                }
            }
            cycles.increment()
            box.confirm(ticket)
        }) == noErr else {
            ioProc = nil
            stop()
            return nil
        }

        guard configuration.start() else {
            stop()
            return nil
        }
        levelWatch?.waitForFirstRead()

        guard AudioDeviceStart(aggregateID, ioProc) == noErr else {
            stop()
            return nil
        }
    }

    func refreshLevelCompensation(immediately: Bool) {
        levelWatch?.refresh(immediately: immediately)
        configuration?.refresh(immediately: immediately)
    }

    /// Where the new rate is read, away from whatever thread the answer
    /// arrived on. Serial, so two changes in a row cannot land out of order.
    fileprivate static let rateQueue = DispatchQueue(label: "com.vorssaint.utils.mixer.rate",
                                                 qos: .userInitiated)
    /// How many teardowns may sit in the HAL at once. Operations past the
    /// bound wait in the queue holding no thread, so however often a wedged
    /// HAL parks a destroy, the shared pool loses at most this many workers
    /// (issue #971).
    private static let maximumConcurrentTeardowns = 4
    /// A broken HAL path can park inside teardown — `AudioHardwareDestroyProcessTap`
    /// on a wedged tap is the one that does it. Serialized, that one call left
    /// every later engine's aggregate and tap alive behind it, for as long as
    /// the app ran. Overlapping them lets the rest through, under the bound
    /// above so the parked ones cannot take the thread pool with them.
    fileprivate static let teardownQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.vorssaint.utils.mixer.teardown"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = maximumConcurrentTeardowns
        return queue
    }()

    fileprivate static func nominalSampleRateAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private struct Capture {
        let id: AudioObjectID
        let uid: String
        let format: MixerTapFormat
        let source: MixerTapConfiguration.Source?
    }

    private static func createTap(objects: [AudioObjectID], outputDeviceUID: String) -> Capture? {
        let source = deviceStreamSource(objects: objects, outputDeviceUID: outputDeviceUID)
        if let source, let capture = createTap(objects: objects, deviceUID: outputDeviceUID, source: source) {
            return capture
        }
        return createTap(objects: objects, deviceUID: nil, source: nil)
    }

    private static func createTap(objects: [AudioObjectID], deviceUID: String?,
                                  source: MixerTapConfiguration.Source?) -> Capture? {
        var tap = AudioObjectID(0)
        guard let uuid = createPrivateAudioTap(deviceUID == nil ? .stereoMixdown : .deviceStream,
                                               processes: objects as [NSNumber], deviceUID: deviceUID,
                                               name: nil, muteBehavior: .mutedWhenTapped, id: &tap) else { return nil }
        var asbd = AudioStreamBasicDescription()
        guard AppVolumeMixer.read(tap, kAudioTapPropertyFormat, &asbd),
              let format = MixerTapFormat(asbd),
              source == nil || format == source?.format else {
            AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        return Capture(id: tap, uid: uuid.uuidString, format: format, source: source)
    }

    private static func deviceStreamSource(objects: [AudioObjectID], outputDeviceUID: String)
        -> MixerTapConfiguration.Source? {
        guard let device = AppVolumeMixer.deviceID(forUID: outputDeviceUID) else { return nil }
        let streams = AppVolumeMixer.outputStreams(device)
        guard streams.count == 1, let stream = streams.first else { return nil }
        var asbd = AudioStreamBasicDescription()
        var startingChannel: UInt32 = 0
        guard AppVolumeMixer.read(stream, kAudioStreamPropertyVirtualFormat, &asbd),
              AppVolumeMixer.read(stream, kAudioStreamPropertyStartingChannel, &startingChannel),
              let format = MixerTapFormat(asbd) else { return nil }
        let devices = objects.map {
            AppVolumeMixer.objectList($0, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)
        }
        guard MixerTapFormat.usesDeviceStream(processDevices: devices, outputDevice: device,
                                              streamCount: streams.count, startingChannel: startingChannel,
                                              format: format) else { return nil }
        return MixerTapConfiguration.Source(device: device, stream: stream, format: format)
    }

    private static func nominalSampleRate(of deviceID: AudioObjectID) -> Double? {
        var sampleRate: Float64 = 0
        guard AppVolumeMixer.read(deviceID, kAudioDevicePropertyNominalSampleRate, &sampleRate),
              sampleRate.isFinite, sampleRate > 0 else { return nil }
        return sampleRate
    }

    private static func outputFormats(of deviceID: AudioObjectID) -> [AudioObjectID: MixerTapFormat]? {
        let streams = AppVolumeMixer.outputStreams(deviceID)
        guard !streams.isEmpty else { return nil }
        var formats: [AudioObjectID: MixerTapFormat] = [:]
        for stream in streams {
            var asbd = AudioStreamBasicDescription()
            guard AppVolumeMixer.read(stream, kAudioStreamPropertyVirtualFormat, &asbd),
                  let format = MixerTapFormat(asbd, allowNonInterleaved: true) else { return nil }
            formats[stream] = format
        }
        return formats
    }

    func stop() {
        let tapID = self.tapID
        let aggregateID = self.aggregateID
        let ioProc = self.ioProc
        guard tapID != 0 || aggregateID != 0 || ioProc != nil else {
            return
        }

        self.tapID = 0
        self.aggregateID = 0
        self.ioProc = nil
        configuration?.stop()
        configuration = nil
        levelWatch?.stop()
        levelWatch = nil

        // `mutedWhenTapped` only suppresses the original output while the tap
        // is being read. Stop that read before returning so audio is handed
        // back immediately; the cleanup calls after it may wait on a broken
        // HAL path and therefore run away from the main thread.
        if let ioProc, aggregateID != 0 {
            AudioDeviceStop(aggregateID, ioProc)
        }

        Self.teardownQueue.addOperation {
            if let ioProc, aggregateID != 0 {
                AudioDeviceDestroyIOProcID(aggregateID, ioProc)
            }
            if aggregateID != 0 {
                AudioHardwareDestroyAggregateDevice(aggregateID)
            }
            if tapID != 0 {
                AudioHardwareDestroyProcessTap(tapID)
            }
        }
    }

    deinit { stop() }
}

/// An audio path that taps an application and feeds its audio into AirPlayRouteManager for streaming to AirPlay.
@available(macOS 14.4, *)
private final class AirPlayGainEngine: GainEngine {
    let tappedObjects: [AudioObjectID]
    let outputDeviceUID: String
    let clockDeviceUID: String?
    private let appID: String

    private final class AtomicCycleBox {
        private var bits: Int64 = 0
        var value: UInt64 { UInt64(bitPattern: OSAtomicAdd64Barrier(0, &bits)) }
        func increment() { _ = OSAtomicIncrement64Barrier(&bits) }
    }

    let gainBox: MixerGainBox
    private let capturedSignal = AtomicFloatBox(0)
    var hasCapturedSignal: Bool { capturedSignal.value != 0 }
    var hasRenderedAudio: Bool {
        renderCycles > 0 && AirPlayRouteManager.isSpeakerConnected && AirPlayRouteManager.shared.hasRunningRenderer
    }
    /// Gives back what the tap took from the app's output, as on a device engine.
    private let compensationBox: AtomicFloatBox
    private let cycleBox = AtomicCycleBox()
    var renderCycles: UInt64 { cycleBox.value }
    private var levelWatch: LevelCompensationWatch?

    var gain: Float {
        get { gainBox.value }
        set { gainBox.value = MixerRoutingSupport.engineGain(newValue) }
    }

    private var tapID: AudioObjectID = 0
    private var aggregateID: AudioObjectID = 0
    private var ioProc: AudioDeviceIOProcID?
    private let ringBuffer: AudioRingBuffer
    /// This engine's own lane in the AirPlay mix; ended once, by this engine.
    private var registration: AirPlayStreamRegistration?
    /// The ring, retained for the sample-rate listener while it is installed.
    private var rateListenerClient: UnsafeMutableRawPointer?

    init?(appID: String, objects: [AudioObjectID], gainBox: MixerGainBox, clockDeviceUID: String) {
        self.appID = appID
        self.tappedObjects = objects
        self.outputDeviceUID = AirPlayRouteManager.airPlaySentinelUID
        self.clockDeviceUID = clockDeviceUID
        self.gainBox = gainBox
        self.compensationBox = AtomicFloatBox(1)

        guard let uuid = createPrivateAudioTap(.stereoMixdown, processes: objects as [NSNumber], deviceUID: nil,
                                               name: nil, muteBehavior: .mutedWhenTapped, id: &tapID) else {
            return nil
        }
        // Started before the aggregate, so its first read runs while the
        // aggregate is built.
        let compensation = compensationBox
        levelWatch = LevelCompensationWatch.started(objects: objects) { compensation.value = $0 }

        let aggregate: [String: Any] = [
            // A fixed name, listed in MicMuteSupport.ownDeviceNames, so no
            // device list ever offers this private aggregate as an output.
            kAudioAggregateDeviceNameKey: "Vorssaint AirPlay",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: clockDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: clockDeviceUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr,
              aggregateID != 0 else {
            // Not fully initialized yet, so no deinit follows: clean up here.
            levelWatch?.stop()
            AudioHardwareDestroyProcessTap(tapID)
            return nil
        }

        let tapChannels = Self.tapChannels(of: tapID)
        let sampleRate = Self.nominalSampleRate(of: aggregateID)
        self.ringBuffer = AudioRingBuffer(sampleRate: sampleRate)
        let ring = self.ringBuffer
        let box = self.gainBox
        let ramp = TapLevelRamp()
        let cycles = self.cycleBox
        let signal = capturedSignal

        guard AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil, { now, input, _, output, _ in
            let inputBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputBuffers = UnsafeMutableAudioBufferListPointer(output)

            MixerRender.silence(outputBuffers)

            guard let tapIndex = MixerRender.tapBufferIndex(in: inputBuffers, tapChannels: tapChannels),
                  let data = inputBuffers[tapIndex].mData?.assumingMemoryBound(to: Float.self) else {
                ring.resetGain()
                return
            }

            let channels = Int(inputBuffers[tapIndex].mNumberChannels)
            let frames = MixerRender.frames(bytes: inputBuffers[tapIndex].mDataByteSize,
                                            channels: inputBuffers[tapIndex].mNumberChannels)
            guard frames > 0 else {
                ring.resetGain()
                return
            }
            cycles.increment()

            let ticket = box.ticket
            let currentGain = box.value * ramp.next(toward: compensation.value, hostTime: now.pointee.mHostTime)
            guard currentGain > 0.0001 else {
                ring.resetGain()
                if box.value == 0 { box.confirm(ticket) }
                return
            }
            // The buffer's own layout: the lone buffer the tap index
            // falls back to may not have the tap's two channels.
            ring.write(frames: data, frameCount: frames, channels: channels, gain: currentGain)
            box.confirm(ticket)
            if signal.value == 0 {
                if MixerRender.containsSignal(inputBuffers[tapIndex], frames: frames) {
                    signal.value = 1
                } else {
                    ring.resetGain()
                }
            }
        }) == noErr else {
            // Fully initialized from here, so deinit calls stop() again; one
            // stop() tears down once and leaves nothing for the second.
            ioProc = nil
            stop()
            return nil
        }

        // The rate listener is installed only once there is something to
        // keep current, so the failure paths above have nothing of it to
        // undo. The level watch started before the aggregate and they stop it.
        startWatchingSampleRate()
        levelWatch?.waitForFirstRead()

        guard AudioDeviceStart(aggregateID, ioProc) == noErr,
              let registration = AirPlayRouteManager.shared.addAudioStream(appID: appID, buffer: ringBuffer) else {
            stop()
            return nil
        }
        self.registration = registration
    }

    func refreshLevelCompensation(immediately: Bool) { levelWatch?.refresh(immediately: immediately) }

    /// Keeps the ring's rate current when the clock device renegotiates it
    /// under the running tap, the same way the device engines follow it for
    /// their limiter. A stale rate would play the app at the wrong speed.
    private func startWatchingSampleRate() {
        var address = TapGainEngine.nominalSampleRateAddress()
        let client = Unmanaged.passRetained(ringBuffer).toOpaque()
        guard AudioObjectAddPropertyListener(aggregateID, &address,
                                             Self.sampleRateListener, client) == noErr else {
            Unmanaged<AudioRingBuffer>.fromOpaque(client).release()
            return
        }
        rateListenerClient = client
    }

    private static let sampleRateListener: AudioObjectPropertyListenerProc = { deviceID, _, _, client in
        guard let client else { return noErr }
        let ring = Unmanaged<AudioRingBuffer>.fromOpaque(client).takeUnretainedValue()
        TapGainEngine.rateQueue.async {
            ring.sampleRate = nominalSampleRate(of: deviceID)
        }
        return noErr
    }

    func stop() {
        registration?.end()
        registration = nil
        let aggregate = aggregateID
        let tap = tapID
        let proc = ioProc
        let listenerClient = rateListenerClient
        self.aggregateID = 0
        self.tapID = 0
        self.ioProc = nil
        rateListenerClient = nil
        levelWatch?.stop()
        levelWatch = nil

        if let proc, aggregate != 0 {
            AudioDeviceStop(aggregate, proc)
        }

        // The same bounded queue as the device engines: a teardown parked in a
        // wedged HAL must not take the shared thread pool with it (issue #971).
        TapGainEngine.teardownQueue.addOperation {
            if let listenerClient {
                var mayRelease = aggregate == 0
                if aggregate != 0 {
                    var address = TapGainEngine.nominalSampleRateAddress()
                    mayRelease = AudioObjectRemovePropertyListener(
                        aggregate, &address, Self.sampleRateListener, listenerClient) == noErr
                }
                // A late callback is safer than reading a released ring.
                if mayRelease {
                    Unmanaged<AudioRingBuffer>.fromOpaque(listenerClient).release()
                }
            }
            if let proc, aggregate != 0 {
                AudioDeviceDestroyIOProcID(aggregate, proc)
            }
            if aggregate != 0 {
                AudioHardwareDestroyAggregateDevice(aggregate)
            }
            if tap != 0 {
                AudioHardwareDestroyProcessTap(tap)
            }
        }
    }

    deinit { stop() }

    private static func tapChannels(of tapID: AudioObjectID) -> Int {
        var format = AudioStreamBasicDescription()
        guard AppVolumeMixer.read(tapID, kAudioTapPropertyFormat, &format),
              format.mChannelsPerFrame > 0 else { return 2 }
        return Int(format.mChannelsPerFrame)
    }

    private static func nominalSampleRate(of deviceID: AudioObjectID) -> Double {
        var rate: Double = 44_100
        _ = AppVolumeMixer.read(deviceID, kAudioDevicePropertyNominalSampleRate, &rate)
        return rate > 0 ? rate : 44_100
    }
}
