// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreAudio
import Foundation

/// Real routing and selection bodies against in-memory HAL responses and
/// preferences. No audio device, process tap or user setting is touched.
enum MixerUniversalRoutingContract {
    struct Device {
        let uid: String
        let canBeDefaultOutput: Bool
        let audioObjectID: AudioObjectID
    }

    enum L10n {
        static let shared = Strings()
        struct Strings {
            var s: Strings { self }
            let mixerOutputUnavailable = "unavailable"
        }
    }

    final class AirPlay {
        static let shared = AirPlay()
        static let isSpeakerConnected = false
        let isConnected = false
        func presentPicker() {}
    }

    enum VolumeDefaults {
        static var current: Foundation.UserDefaults!
        static var standard: Foundation.UserDefaults { current }
    }
    final class VolumeHost {
        typealias MixerApp = MixerUniversalRoutingContract.MixerApp
        typealias UserDefaults = VolumeDefaults
        var sessionVolumes: [String: Double] = [:]
    }

    final class Preferences {
        static let standard = Preferences()
        var values: [String: String] = [:]
        var arrays: [String: [String]] = [:]
        var savedLevels: [String: Double] = [:]
        var savedBoosts: [String: Double] = [:]
        func set(_ values: [String: Double], forKey key: String) {
            if key == DefaultsKey.curvedAppVolumeBoosts { savedBoosts = values; return }
            precondition(key == DefaultsKey.appVolumes)
            savedLevels = values
        }
        func string(forKey key: String) -> String? { values[key] }
        func bool(forKey key: String) -> Bool { values[key] == "1" }
        func set(_ value: Bool, forKey key: String) { values[key] = value ? "1" : "0" }
        func set(_ value: String?, forKey key: String) { values[key] = value }
        func stringArray(forKey key: String) -> [String]? { arrays[key] }
        func array(forKey key: String) -> [Any]? { arrays[key] }
        func removeObject(forKey key: String) { arrays[key] = nil; values[key] = nil }
        func set(_ value: [String], forKey key: String) { arrays[key] = value }
    }

    final class VirtualOutputService {
        static let shared = VirtualOutputService()
        var isActive = false
        var isStarting = false
        var selectedUIDs: [String] = []
        var physicalOutputUID: String?
        var requestedOutputUID: String?
        var rejectedUIDs: Set<String> = []
        func selectOutput(_ uid: String) -> Bool {
            guard isActive || isStarting || requestedOutputUID != nil, !rejectedUIDs.contains(uid) else { return false }
            selectedUIDs.append(uid); requestedOutputUID = uid; return true
        }
    }
    final class Switcher {
        typealias UserDefaults = Preferences
        typealias VirtualOutputService = MixerUniversalRoutingContract.VirtualOutputService
        var lastSwitchFailed = false
    }
    final class DeferredQueue {
        var pending: [() -> Void] = []
        func async(execute: @escaping () -> Void) { pending.append(execute) }
        func flush() { while !pending.isEmpty { pending.removeFirst()() } }
        func sync(execute: () -> Void) { flush(); execute() }
    }
    enum SelectionQueues { static let main = DeferredQueue() }
    enum SelectionHAL {
        static var current = VirtualOutputSupport.deviceUID
        static var nativeSelections: [String] = []
        static var systemCurrent = "alerts"
        static func physicalDevices() -> [(uid: String, id: AudioObjectID)] { [("fixed",1),("nativeA",2),("nativeB",3),("fixedB",4)] }
        static func hasHardwareVolume(_ uid: String) -> Bool { uid.hasPrefix("native") }
        static func restorableOutputs(systemSounds: Bool) -> [String] { ["fixed", "nativeA", "nativeB", "fixedB", "externalVirtual"] }
        static func componentDevice() -> AudioObjectID? { 99 }
        static func uid(_ device: AudioObjectID) -> String? { VirtualOutputSupport.deviceUID }
        static func defaultUID(_ selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> String? { selector == kAudioHardwarePropertyDefaultSystemOutputDevice ? systemCurrent : current }
        static func select(_ uid: String, selector: AudioObjectPropertySelector = kAudioHardwarePropertyDefaultOutputDevice) -> Bool {
            if selector == kAudioHardwarePropertyDefaultOutputDevice { current = uid; nativeSelections.append(uid) }
            else if selector == kAudioHardwarePropertyDefaultSystemOutputDevice { systemCurrent = uid }
            return true
        }
    }
    final class UpdateAlert {
        static var shown: [UpdateAlert] = []
        let alert: NSAlert
        var completion: ((NSApplication.ModalResponse) -> Void)?
        init(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
            self.alert = alert; self.completion = completion
        }
        static func present(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) -> UpdateAlert {
            let presentation = UpdateAlert(alert, completion: completion)
            shown.append(presentation); return presentation
        }
        func dismiss(with response: NSApplication.ModalResponse) {
            let callback = completion; completion = nil; callback?(response)
        }
    }
    enum UpdateHAL {
        static var installedComponentBuild: Int? = 4
        static var requiredComponentBuild = 5
        static var ready = false
    }
    struct UpdateBundle {
        static let main = UpdateBundle()
        static var available = true
        func url(forResource: String, withExtension: String) -> URL? {
            Self.available ? URL(fileURLWithPath: "/bundled/VorssaintAudio.pkg") : nil
        }
    }
    final class UpdateLauncher {
        static let shared = UpdateLauncher()
        var opened: [URL] = []
        var succeeds = true
        func open(_ url: URL) -> Bool { opened.append(url); return succeeds }
    }
    final class UpdateMixer {
        static let shared = UpdateMixer()
        var syncs = 0
        func syncSoftwareOutputWithPreferences() { syncs += 1 }
    }
    struct UpdateL10n {
        static let shared = UpdateL10n()
        let language = AppLanguage.enUS
        var s: UpdateL10n { self }
        let uninstallerCancel = "Cancel"
    }
    final class UpdateHost {
        typealias VirtualOutputHAL = UpdateHAL
        typealias NonModalAlert = UpdateAlert
        typealias NSWorkspace = UpdateLauncher
        typealias Bundle = UpdateBundle
        typealias UserDefaults = Preferences
        typealias AppVolumeMixer = UpdateMixer
        typealias L10n = UpdateL10n
        var isRemoving = false, installerOpened = false, updateOffered = false
        var acceptsOutputSelections = true
        var updateAlert: UpdateAlert?
        var error: String?
        var isInstalled: Bool { UpdateHAL.ready }
    }
    final class SelectionSession {
        typealias VirtualOutputHAL = SelectionHAL
        typealias DispatchQueue = SelectionQueues
        struct Bridge { let physicalUID: String }
        var queue = DeferredQueue()
        var isActive = true, isStarting = false, isRemoving = false, suspended = false
        var deactivationPending = false
        var deactivationSucceeds = true
        var replacements = 0
        var acceptsOutputSelections = true
        var installerOpened = false
        var updateAlert: UpdateAlert?
        var physicalOutputUID: String? = "fixed"
        var requestedOutputUID: String?
        let outputRequests = VirtualOutputSupport.OutputRequests()
        var previousOutput: String?
        var ownsVirtualOutput: Bool { bridge != nil }
        var virtual: AudioObjectID? = 99
        var virtualUID = VirtualOutputSupport.deviceUID
        var bridge: Bridge? = Bridge(physicalUID: "fixed")
        var errors: [VirtualOutputSupport.Issue] = []
        @discardableResult func deactivate() -> Bool {
            guard deactivationSucceeds else { return false }
            if virtual != nil, SelectionHAL.current == virtualUID { SelectionHAL.current = previousOutput ?? "nativeA" }
            virtual = nil; bridge = nil; physicalOutputUID = nil; isActive = false
            deactivationPending = false
            return true
        }
        func replaceBridge(physicalUID: String) {
            replacements += 1
            guard virtual != nil else { return }
            self.physicalOutputUID = physicalUID; bridge = Bridge(physicalUID: physicalUID)
            SelectionHAL.current = virtualUID; isActive = true
        }
        func publish(error: VirtualOutputSupport.Issue) { errors.append(error) }
    }
    final class PriorityHost {
        typealias AppVolumeMixer = Mixer
        var unplacedOutputUIDs: Set<String> = []
        var outputPriorityUIDs: [String] = []
    }
    final class Mixer {
        static let shared = Mixer()
        var prioritySelections: [String] = []
        func setPriorityOutputDeviceUID(_ uid: String) { prioritySelections.append(uid) }
        typealias VirtualOutputService = MixerUniversalRoutingContract.VirtualOutputService
        typealias MixerApp = MixerUniversalRoutingContract.MixerApp
        typealias L10n = MixerUniversalRoutingContract.L10n
        typealias AirPlayRouteManager = AirPlay
        typealias UserDefaults = Preferences
        typealias PreciseVolumeRollerService = MixerUniversalRoutingContract.PreciseVolumeRollerService
        static var silentObjects: Set<AudioObjectID> = []
        static var bundleIDs: [AudioObjectID: String] = [:]
        static var processNames: [pid_t: String] = [:]
        static var deviceLists: [AudioObjectID: [AudioObjectID]] = [:]
        static var reads: [(AudioObjectID, AudioObjectPropertySelector, AudioObjectPropertyScope)] = []
        static var writes: [(AudioObjectID, AudioObjectPropertySelector)] = []
        static var writeStatus: OSStatus = noErr
        static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope) -> [AudioObjectID] {
            reads.append((object, selector, scope))
            return deviceLists[object] ?? []
        }
        static func setDefaultDevice(_ device: AudioObjectID, selector: AudioObjectPropertySelector) -> OSStatus {
            writes.append((device, selector))
            return writeStatus
        }

        var outputDevices = [Device(uid: "speakers", canBeDefaultOutput: true, audioObjectID: 10),
                             Device(uid: "airpods", canBeDefaultOutput: true, audioObjectID: 20)]
        var currentOutputDeviceUID: String? = "speakers"
        var outputSwitchError: String?
        var apps: [MixerApp] = []
        var volumeEdits: Set<String> = []
        var savedRoutes: [String: String] = [:]
        var volumes: [String: Double] {
            get { Preferences.standard.savedLevels }
            set { Preferences.standard.savedLevels = newValue }
        }
        var lastAudibleVolume: [String: Double] = [:]
        final class Engine: MixerGainTarget {
            var outputDeviceUID = "speakers"
            var gain: Float = 4
            var tappedObjects: [AudioObjectID] = [100]
            var capturesOnlyTargetOutput = true
            var requiresRebuild = false
            var hasRenderedAudio = true
            let gainBox = MixerGainBox(4)
            init() { render() }
            convenience init(matching app: MixerApp, captures: Bool = true) {
                self.init()
                outputDeviceUID = app.effectiveOutputDeviceUID ?? ""
                tappedObjects = app.audioObjects
                capturesOnlyTargetOutput = captures
            }
            func render() { gainBox.confirm(gainBox.ticket) }
        }
        var engines: [String: Engine] = [:]
        var stopped = false
        func beginBuild(_ id: String) -> Int? {
            let target = MixerEngineRecovery.Configuration(objects: [100], outputDeviceUID: "airpods")
            return builds.begin(id, configuration: target, volume: 1)?.token
        }
        func isUnity(_ value: Double) -> Bool { MixerRoutingSupport.isUnity(value) }
        func reconcileEngines(with apps: [MixerApp]) {}
        var sessionRoutes: [String: String] = [:]
        var sessionVolumes: [String: Double] = [:]
        var refresh = MixerRefreshCoordinator()
        var builds = MixerEngineBuilds()
        var reconcileAfterOutputSwitch = false
        var engineRecovery = MixerEngineRecovery()
        var refreshCount = 0
        var applied: [MixerApp] = []
        func refreshApps() { refreshCount += 1 }
        func savedOutputDeviceUIDs() -> [String: String] { savedRoutes }
        func savedVolumes() -> [String: Double] { volumes }
        func persistOutputDeviceUIDs(_ routes: [String: String]) { savedRoutes = routes }
        func persistOutputDeviceUID(_ uid: String?, for app: MixerApp) {
            if let key = app.persistenceID { savedRoutes[key] = uid }
            else { sessionRoutes[app.id] = uid }
        }
        var keepsUnityTap = false
        func applyRouting(for app: MixerApp, keepingUnityTap: Bool = true) {
            applied.append(app)
            keepsUnityTap = keepingUnityTap
        }
        func chooseAirPlaySpeaker(for app: MixerApp) {}
        func clearPermissionIfNoActiveAdjustments() {}
    }

    final class PreciseVolumeRollerService {
        static let shared = PreciseVolumeRollerService()
        func syncWithPreferences() {}
    }

    static func row(_ id: String = "process:77", objects: [AudioObjectID] = [100],
                    persistenceID: String? = "Wine Game", selectedUID: String? = nil,
                    bypassed: Bool = false, playing: Bool = true) -> MixerApp {
        MixerApp(id: id, persistenceID: persistenceID, ownerPid: 77, name: "Game",
                 audioObjects: objects, isPlaying: playing, isBypassed: bypassed,
                 selectedOutputDeviceUID: selectedUID, effectiveOutputDeviceUID: "airpods",
                 outputDeviceUnavailable: false, volume: 1, nativeOutputMatchesDefault: true)
    }

    // The workspace can return a regular application whose reported pid is -1.
    // HAL still supplies its real pid. Exercise discovery and persistence through
    // the same methods a refresh and a volume slider use.
    private static func distinctProcessVolumes(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.volumes = [:]
        defer { mixer.volumes = [:] }
        let levels = ["com.valvesoftware.steam": 0.25, "org.example.devicehub": 0.5,
                      "com.example.gloomhaven": 0.75]
        func discover() -> [MixerApp] {
            let request = Mixer.RefreshRequest(savedVolumes: mixer.savedVolumes())
            let rows = Mixer.processRows(for: [101, 102, 103, 104], request: request,
                                         availableUIDs: [], defaultUID: nil)
            return Mixer.coalescingAppsWithDuplicateIDs(rows)
        }
        mixer.apps = discover()
        suite.expect(Set(mixer.apps.map(\.id)) == Set(levels.keys) && mixer.apps.count == 3,
                     "Steam, Device Hub and a Steam-launched game get three separate sliders")
        for app in mixer.apps {
            guard let level = levels[app.id] else { continue }
            mixer.setVolume(level, for: app)
        }
        suite.expect(mixer.savedVolumes() == levels && mixer.sessionVolumes.isEmpty,
                     "each slider writes its own bundle preference, never its launcher or a pid")
        let refreshed = discover()
        suite.expect(refreshed.count == 3 && refreshed.allSatisfy { $0.volume == levels[$0.id] }
                     && refreshed.first(where: { $0.ownerPid == 14271 })?.audioObjects == [101, 104]
                     && refreshed.first(where: { $0.ownerPid == 44794 })?.audioObjects == [103],
                     "rediscovery restores individual volumes and keeps the audio helper with Steam")
        if let app = mixer.apps.first {
            mixer.setVolume(1.5, for: app)
            suite.expect(Preferences.standard.savedBoosts == [app.id: 1.5],
                         "a slider records only its boosted position for the current curve")
            mixer.setVolume(1, for: app)
            suite.expect(Preferences.standard.savedBoosts.isEmpty, "returning to unity clears the recorded boost")
        }
    }

    private static func callAudioCompatibility(_ suite: TestSuite) {
        for id in ["com.hnc.Discord", "com.microsoft.teams2"] {
            let mixer = Mixer()
            var app = row(id, persistenceID: id, selectedUID: "airpods")
            app.supportsVolumeOverride = MixerRoutingSupport.needsScreenSharingProtection(bundleIdentifier: id)
            app.isBypassed = MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: id, name: "Call")
            // Old installations may already have a boost and a route saved.
            app.volume = 1.2
            mixer.apps = [app]
            mixer.volumes[id] = 1.2
            mixer.savedRoutes[id] = "airpods"
            suite.expect(!mixer.appNeedsEngine(app) && !mixer.rowMayBeTapped(app),
                         "\(id) cannot be tapped by saved gain or routing while protected")
            suite.expect(mixer.applyingCurrentVolumes(to: [app])[0].volume == 1,
                         "\(id) publishes unity while preserving the saved boost")

            mixer.setCallAppVolumeControl(true, for: app)
            suite.expect(!mixer.apps[0].isBypassed && mixer.apps[0].volume == 1.2
                         && mixer.apps[0].selectedOutputDeviceUID == "airpods"
                         && mixer.appNeedsEngine(mixer.apps[0]) && mixer.rowMayBeTapped(mixer.apps[0]),
                         "\(id) opt-in restores the saved level and output")
            let allowed = mixer.savedCallAppVolumeEnabled()
            suite.expect(allowed.contains(id.lowercased())
                         && !MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: id, name: "Call",
                                                                   allowCallAppVolume: allowed.contains(id.lowercased())),
                         "\(id) explicit opt-in survives a new discovery pass")

            let staleRead = mixer.refresh.begin()!
            let staleBuild = mixer.beginBuild(id)!
            let unrelatedBuild = mixer.beginBuild("com.spotify.client")!
            mixer.setCallAppVolumeControl(false, for: mixer.apps[0])
            let protected = mixer.apps[0]
            suite.expect(protected.isBypassed && protected.volume == 1
                         && protected.selectedOutputDeviceUID == nil && protected.effectiveOutputDeviceUID == nil
                         && protected.universalOutputRouteUID == nil && !protected.outputDeviceUnavailable,
                         "\(id) protection clears all live gain and route requests")
            suite.expect(mixer.applied.last == protected && !mixer.appNeedsEngine(protected)
                         && !mixer.rowMayBeTapped(protected),
                         "\(id) protection immediately asks routing to release the tap")
            suite.expect(!mixer.refresh.finish(staleRead) && !mixer.builds.isCurrent(id, token: staleBuild)
                         && mixer.builds.isCurrent("com.spotify.client", token: unrelatedBuild),
                         "\(id) rejects late reads and builds without cancelling another app's build")
            suite.expect(mixer.volumes[id] == 1.2 && mixer.savedRoutes[id] == "airpods"
                         && !mixer.savedCallAppVolumeEnabled().contains(id.lowercased()),
                         "\(id) protection preserves settings and removes the opt-in")

            mixer.setCallAppVolumeControl(true, for: protected)
            let replacement = mixer.beginBuild(id)
            mixer.builds.finish(id, token: staleBuild)
            suite.expect(mixer.apps[0].volume == 1.2 && mixer.apps[0].selectedOutputDeviceUID == "airpods"
                         && replacement.map { mixer.builds.isCurrent(id, token: $0) } == true,
                         "\(id) can resume after protection without an old build cancelling its replacement")
        }

        for id in ["com.hnc.Discord", "com.microsoft.teams2"] {
            for bypassed in [false, true] {
                for (firstSupports, secondSupports) in [(true, true), (true, false), (false, true)] {
                    let mixer = Mixer()
                    var first = row(id, persistenceID: id, bypassed: bypassed)
                    var second = row(id, objects: [101], persistenceID: id, bypassed: bypassed)
                    first.supportsVolumeOverride = firstSupports
                    second.supportsVolumeOverride = secondSupports
                    mixer.apps = Mixer.coalescingAppsWithDuplicateIDs([first, second])
                    suite.expect(mixer.apps.count == 1 && mixer.apps[0].supportsVolumeOverride,
                                 "\(id) keeps its volume control option after combining owner processes")
                    mixer.setCallAppVolumeControl(bypassed, for: mixer.apps[0])
                    suite.expect(mixer.apps[0].isBypassed != bypassed
                                 && mixer.applied.last == mixer.apps[0],
                                 "\(id) can change call protection after combining rows, bypassed: \(bypassed)")
                }
            }
        }

        let mixer = Mixer()
        let zoom = row("us.zoom.xos", persistenceID: "us.zoom.xos", bypassed: true)
        mixer.apps = [zoom]
        mixer.setCallAppVolumeControl(true, for: zoom)
        suite.expect(mixer.apps == [zoom] && mixer.applied.isEmpty,
                     "the override cannot enable taps for apps with a permanent bypass")
        Preferences.standard.arrays = [:]
    }

    private static func nativeUnityRoutes(_ suite: TestSuite) {
        let oldLevels = Preferences.standard.savedLevels, oldDevices = Mixer.deviceLists
        defer { Preferences.standard.savedLevels = oldLevels; Mixer.deviceLists = oldDevices }
        let app = row("native-memory", objects: [100, 200], persistenceID: "native-memory")
        let request = Mixer.RefreshRequest(savedVolumes: ["native-memory": 1])
        Preferences.standard.savedLevels = request.savedVolumes
        for (devices, expected) in [([100: [20], 200: [20]], true),
                                    ([100: [10], 200: [20]], false),
                                    ([100: [20], 200: []], false),
                                    ([100: [20, 10], 200: [20]], false)] as [([AudioObjectID: [AudioObjectID]], Bool)] {
            Mixer.deviceLists = devices
            let rows = Mixer.applyingNativeUnityRoutes(to: [app], request: request, defaultDeviceID: 20)
            suite.expect(rows.first?.nativeOutputMatchesDefault == expected,
                         "remembered unity uses known HAL output scope for every process, including mixed or unreadable routes")
        }
        Mixer.deviceLists = [100: [20], 200: [20]]
        suite.expect(Mixer.applyingNativeUnityRoutes(to: [app], request: request, defaultDeviceID: nil)
            .first?.nativeOutputMatchesDefault == false, "unknown system output cannot authorize a unity preparation")
        suite.expect(Mixer.applyingNativeUnityRoutes(to: [app], request: request, defaultDeviceID: 99)
            .first?.nativeOutputMatchesDefault == false, "aggregate leaves do not substitute for the exact target of native-unity admission")
        var moved = app
        moved.nativeOutputMatchesDefault = false
        let mixer = Mixer()
        suite.expect(!mixer.appNeedsEngine(moved),
                     "remembered100 never builds a new tap for audio playing on another or unknown native output")
        mixer.engines[app.id] = Mixer.Engine(matching: app, captures: false)
        suite.expect(!mixer.appNeedsEngine(moved),
                     "an existing unscoped mixdown cannot bypass lost native route evidence at unity")
        suite.expect(!mixer.appNeedsEngine(app),
                     "known current engine mismatch overrides an older matching HAL snapshot at unity")
        mixer.engines[app.id] = Mixer.Engine(matching: app)
        suite.expect(mixer.appNeedsEngine(moved),
                     "a valid device-scoped existing unity path remains prepared even without a native output read")
        mixer.engines.removeAll()
        suite.expect(mixer.appNeedsEngine(app), "known matching native playback prepares remembered100 after restart")
        moved.volume = 0.5
        suite.expect(mixer.appNeedsEngine(moved), "explicit attenuation retains intentional processing despite native route changes")
        moved.volume = 1; moved.selectedOutputDeviceUID = "airpods"
        suite.expect(mixer.appNeedsEngine(moved), "explicit device routing retains intentional processing at unity")
    }

    static func driverUpdates(_ suite: TestSuite) {
        UpdateHAL.installedComponentBuild = 4; UpdateHAL.requiredComponentBuild = 5; UpdateHAL.ready = false
        UpdateBundle.available = true; UpdateLauncher.shared.succeeds = true
        UpdateLauncher.shared.opened = []; UpdateAlert.shown = []; UpdateMixer.shared.syncs = 0
        Preferences.standard.set(true, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        let cancelled = UpdateHost()
        cancelled.offerComponentUpdateIfNeeded(enabled: true, needsUpdate: true)
        suite.expect(UpdateAlert.shown.count == 1 && cancelled.updateAlert != nil,
                     "an already-enabled fallback offers the required bundled driver update")
        cancelled.updateAlert?.dismiss(with: .alertSecondButtonReturn)
        cancelled.offerComponentUpdateIfNeeded(enabled: true, needsUpdate: true)
        suite.expect(UpdateAlert.shown.count == 1 && UpdateLauncher.shared.opened.isEmpty
                     && Preferences.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled),
                     "declining an update neither launches Installer nor repeats the offer on refresh")
        let stale = UpdateHost()
        stale.offerComponentUpdateIfNeeded(enabled: true, needsUpdate: true)
        UpdateHAL.installedComponentBuild = 6; UpdateHAL.ready = true
        stale.updateAlert?.dismiss(with: .alertFirstButtonReturn)
        suite.expect(UpdateLauncher.shared.opened.isEmpty,
                     "accepting a stale alert rechecks the installed version and never launches a downgrade")
        UpdateHAL.installedComponentBuild = 4; UpdateHAL.ready = false
        let disabled = UpdateHost()
        disabled.offerComponentUpdateIfNeeded(enabled: true, needsUpdate: true)
        disabled.acceptsOutputSelections = false
        Preferences.standard.set(false, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        disabled.updateAlert?.dismiss(with: .alertFirstButtonReturn)
        suite.expect(UpdateLauncher.shared.opened.isEmpty && !Preferences.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled),
                     "an old automatic alert cannot re-enable fallback after the user turned it off")
        let installing = UpdateHost()
        installing.installForFallback()
        suite.expect(UpdateLauncher.shared.opened == [URL(fileURLWithPath: "/bundled/VorssaintAudio.pkg")]
                     && installing.installerOpened && Preferences.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled),
                     "confirmed installation opens only the bundled package and exposes the pending desired setting")
        Preferences.standard.set(false, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        UpdateBundle.available = false
        let missing = UpdateHost()
        missing.installForFallback()
        suite.expect(!missing.installerOpened && !Preferences.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
                     && missing.error != nil,
                     "a missing installer reports failure without enabling fallback")
        UpdateBundle.available = true; UpdateHAL.requiredComponentBuild = 4; UpdateHAL.installedComponentBuild = 4
        Preferences.standard.values = [:]
    }

    private static func rememberedControl(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.remembered-mixer-volume"
        let defaults = Foundation.UserDefaults(suiteName: domain)!
        let originalLevels = Preferences.standard.savedLevels
        defaults.removePersistentDomain(forName: domain)
        VolumeDefaults.current = defaults
        defer {
            defaults.removePersistentDomain(forName: domain)
            VolumeDefaults.current = nil
            Preferences.standard.savedLevels = originalLevels
        }
        let app = row("controlled", persistenceID: "com.example.Controlled")
        let writer = VolumeHost()
        writer.persistVolume(0.5, for: app)
        writer.persistVolume(1, for: app)
        suite.expect(writer.savedVolumes()[app.persistenceID!] == 1,
                     "reset to100 retains the explicit control choice in real preferences")
        // A different defaults object and a fresh routing host represent a
        // relaunch: no engine/editing/session state is carried across.
        VolumeDefaults.current = Foundation.UserDefaults(suiteName: domain)!
        let relaunched = Mixer()
        relaunched.volumes = VolumeHost().savedVolumes()
        suite.expect(relaunched.appNeedsEngine(app) && relaunched.rowMayBeTapped(app)
                     && relaunched.engines.isEmpty && relaunched.volumeEdits.isEmpty,
                     "a relaunch prepares previously controlled playing unity before its first slider change")
        let paused = row("controlled", persistenceID: app.persistenceID, playing: false)
        suite.expect(!relaunched.appNeedsEngine(paused) && relaunched.volumes[app.persistenceID!] == 1,
                     "stopped unity IO releases its engine without forgetting control history")
        suite.expect(relaunched.appNeedsEngine(app),
                     "resuming a remembered unity app prepares control again")
        let untouched = row("untouched", persistenceID: "com.example.Untouched")
        suite.expect(!relaunched.appNeedsEngine(untouched) && !relaunched.rowMayBeTapped(untouched),
                     "remembered apps never opt untouched playing apps into capture")
        let bypassed = row("controlled", persistenceID: app.persistenceID, bypassed: true)
        suite.expect(!relaunched.appNeedsEngine(bypassed) && !relaunched.rowMayBeTapped(bypassed),
                     "call bypass remains authoritative over remembered unity control")
        let noObjects = row("controlled", objects: [], persistenceID: app.persistenceID)
        suite.expect(!relaunched.appNeedsEngine(noObjects),
                     "remembered control waits for an actual audio connection")
        let anonymous = row("process:889", persistenceID: nil)
        let before = writer.savedVolumes()
        writer.persistVolume(0.5, for: anonymous)
        writer.persistVolume(1, for: anonymous)
        suite.expect(writer.sessionVolumes[anonymous.id] == 1 && writer.savedVolumes() == before,
                     "anonymous unity control stays in its session and never invents a persistent identity")
        relaunched.sessionVolumes = writer.sessionVolumes
        suite.expect(relaunched.appNeedsEngine(anonymous) && relaunched.rowMayBeTapped(anonymous),
                     "anonymous control prepares unity within this session")
        let fresh = Mixer()
        fresh.volumes = writer.savedVolumes()
        suite.expect(!fresh.appNeedsEngine(anonymous) && !fresh.rowMayBeTapped(anonymous),
                     "anonymous process control is not restored for a reused PID on another launch")
        defaults.set(["invalid": Double.nan, "legacy": 0.4], forKey: DefaultsKey.appVolumes)
        suite.expect(writer.savedVolumes() == ["legacy": 0.4],
                     "old volume adjustments remain valid and invalid entries never become control history")
    }

    private static func routeOnlyUnityCleanup(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.currentOutputDeviceUID = "airpods"
        let app = row("route-only", persistenceID: "com.example.RouteOnly")
        let originalLevels = mixer.volumes
        defer { mixer.volumes = originalLevels }
        let unrelated = ["com.example.Other": 0.6]
        mixer.volumes = unrelated
        mixer.apps = [app]
        mixer.setOutputDeviceUID("airpods", for: app)
        mixer.engines[app.id] = Mixer.Engine(matching: app)
        suite.expect(mixer.appNeedsEngine(mixer.apps[0]) && mixer.volumes == unrelated,
                     "an explicit same-device route needs processing and keeps every saved app volume unchanged")
        mixer.setOutputDeviceUID(nil, for: mixer.apps[0])
        let cleared = mixer.apps[0]
        suite.expect(cleared.selectedOutputDeviceUID == nil && cleared.effectiveOutputDeviceUID == "airpods"
                     && mixer.savedRoutes.isEmpty && !mixer.rowMayBeTapped(cleared),
                     "System Default clears route-only control while keeping the same physical destination")
        suite.expect(!mixer.appNeedsEngine(cleared),
                     "clearing a same-device route releases an unsaved unity engine even while playing")
        var universal = cleared
        universal.universalOutputRouteUID = "airpods"
        suite.expect(mixer.appNeedsEngine(universal), "a remaining universal route still requires its unity engine")
        universal.universalOutputRouteUID = nil
        suite.expect(!mixer.appNeedsEngine(universal),
                     "clearing the last universal route also releases unsaved unity processing")
        mixer.volumes[app.persistenceID!] = 1
        suite.expect(mixer.appNeedsEngine(cleared) && mixer.rowMayBeTapped(cleared),
                     "removing a route preserves separately remembered volume control at unity")
    }

    // A simulated iOS app plays through processes under launchd_sim, so no
    // regular Mac app owns them (issue #4024). Their audio gets one row of its
    // own instead of being dropped, under an id that does not depend on the
    // label's language, and hiding that row still removes it.
    private static func unownedAudioRow(_ suite: TestSuite) {
        let request = Mixer.RefreshRequest(savedVolumes: [:], otherAudioName: "Autres / Audio système")
        let rows = Mixer.processRows(for: [101, 105], request: request, availableUIDs: [], defaultUID: nil)
        let other = rows.first { $0.id == MixerRoutingSupport.otherAudioPersistenceID }
        suite.expect(rows.count == 2 && other?.audioObjects == [105]
                     && other?.persistenceID == MixerRoutingSupport.otherAudioPersistenceID,
                     "audio no regular app owns gets its own row next to the owned app's")
        suite.expect(other?.name == "Autres / Audio système" && other?.id != other?.name,
                     "the row shows the localized label while its id stays language-independent")
        let hiddenSystem = MixerHiddenApp(id: MixerRoutingSupport.otherAudioPersistenceID, name: "Other / System audio")
        let hiddenApp = MixerHiddenApp(id: "org.example.app", name: "Example")
        suite.expect(hiddenSystem.displayName(otherAudioName: request.otherAudioName) == request.otherAudioName
                     && hiddenApp.displayName(otherAudioName: request.otherAudioName) == "Example",
                     "hidden system audio follows the current language while other apps retain their saved names")
        let ownedOnly = Mixer.processRows(for: [101], request: request, availableUIDs: [], defaultUID: nil)
        suite.expect(ownedOnly.count == 1 && ownedOnly[0].ownerPid == 14271,
                     "no extra row appears when every process has an app owner")
        let hidden = Mixer.RefreshRequest(savedVolumes: [:],
                                          hiddenRowIDs: [MixerRoutingSupport.otherAudioPersistenceID])
        suite.expect(!Mixer.processRows(for: [101, 105], request: hidden, availableUIDs: [], defaultUID: nil)
                        .contains { $0.id == MixerRoutingSupport.otherAudioPersistenceID },
                     "hiding the row removes it like any other app's")
    }

    // A simulator's sounds can end before a tap built once they are heard
    // starts. A saved mute or route therefore keeps the row, and every client
    // in it, through silence, so the tap is already running at the next sound.
    private static func unownedAudioBetweenSounds(_ suite: TestSuite) {
        let id = MixerRoutingSupport.otherAudioPersistenceID
        defer { Mixer.silentObjects = [] }
        func other(_ objects: [AudioObjectID], silent: Set<AudioObjectID>, volume: Double? = nil,
                   output: String? = nil, hidden: Bool = false) -> MixerApp? {
            Mixer.silentObjects = silent
            let request = Mixer.RefreshRequest(savedVolumes: volume.map { [id: $0] } ?? [:],
                                               hiddenRowIDs: hidden ? [id] : [],
                                               savedOutputs: output.map { [id: $0] } ?? [:])
            var result = Mixer.processRows(for: objects, request: request,
                                     availableUIDs: ["speakers", "airpods"], defaultUID: "speakers")
                .first { $0.id == id }
            result?.nativeOutputMatchesDefault = true // This fixture represents matching native playback.
            return result
        }
        func needsEngine(_ app: MixerApp?) -> Bool {
            guard let app else { return false }
            return MixerRoutingSupport.requiresEngine(
                hasAudioObjects: !app.audioObjects.isEmpty, volume: app.volume,
                selectedOutputDeviceUID: app.selectedOutputDeviceUID,
                targetOutputDeviceUID: app.effectiveOutputDeviceUID,
                defaultOutputDeviceUID: app.effectiveOutputDeviceUID)
        }

        let muted = [other([101, 105], silent: [], volume: 0),
                     other([101, 105], silent: [105], volume: 0),
                     other([101, 105], silent: [], volume: 0)]
        suite.expect(muted.allSatisfy { needsEngine($0) && $0?.audioObjects == [105] && $0?.volume == 0 },
                     "a saved mute keeps its tap on the same clients from one short sound through silence to the next")
        suite.expect(muted.map { $0?.isPlaying } == [true, false, true],
                     "a row kept through silence does not claim to be playing")

        let routed = other([101, 105], silent: [105], output: "airpods")
        suite.expect(needsEngine(routed) && routed?.audioObjects == [105]
                     && routed?.effectiveOutputDeviceUID == "airpods",
                     "a saved output route is kept through silence too")

        let before = other([101, 105, 106], silent: [106], volume: 0)
        let during = other([101, 105, 106], silent: [], volume: 0)
        suite.expect(needsEngine(before) && before?.audioObjects == [105, 106] && before == during,
                     "a short sound changes nothing for the tap while a different unowned client already plays")
        suite.expect(other([101, 105, 106], silent: [106])?.audioObjects == [105, 106],
                     "muting the row while one client plays covers the silent ones at once")

        suite.expect(other([101, 105, 106], silent: [105, 106]) == nil,
                     "silent clients with nothing saved add no row")
        // This branch remembers an explicit reset to100. Retaining that row
        // does not require idle unity processing; playback prepares it again.
        let previousLevels = Preferences.standard.savedLevels
        Preferences.standard.savedLevels[id] = 1
        defer { Preferences.standard.savedLevels = previousLevels }
        let remembered = other([101, 105, 106], silent: [105, 106], volume: 1)
        let resumed = other([101, 105, 106], silent: [], volume: 1)
        let mixer = Mixer()
        suite.expect(remembered?.audioObjects == [105, 106] && remembered?.isPlaying == false,
                     "an explicitly controlled shared row retains its unity choice through silence")
        suite.expect(remembered.map { !mixer.appNeedsEngine($0) } == true
                     && resumed.map { mixer.appNeedsEngine($0) } == true,
                     "remembered shared unity releases idle processing and prepares the path again when playback resumes")
        suite.expect(other([101, 105], silent: [105], volume: 0, hidden: true) == nil,
                     "hiding a muted row still removes it and its tap")
        suite.expect(other([101], silent: [], volume: 0) == nil,
                     "a saved mute adds no row when there is no unowned client to tap")
    }

    private static func unownedUniversalRoute(_ suite: TestSuite) {
        let id = MixerRoutingSupport.otherAudioPersistenceID
        let request = Mixer.RefreshRequest(savedVolumes: [:], universalOutputDeviceUID: "airpods")
        let oldDevices = Mixer.deviceLists, oldReads = Mixer.reads
        defer { Mixer.deviceLists = oldDevices; Mixer.reads = oldReads; Mixer.silentObjects = [] }
        func routed(_ previous: [String: [AudioObjectID]] = [:]) -> MixerApp? {
            let rows = Mixer.processRows(for: [105], request: request,
                                         availableUIDs: ["speakers", "airpods"], defaultUID: "airpods")
            return Mixer.applyingUniversalOutputRoute(to: rows, requestedUID: "airpods", defaultUID: "airpods",
                defaultDevices: [20], previouslyRoutedObjects: previous).first { $0.id == id }
        }
        Mixer.deviceLists = [105: [10]]
        let playing = routed()
        suite.expect(playing?.universalOutputRouteUID == "airpods", "the shared row routes a client using the old output")
        let previous = [id: playing?.audioObjects ?? []]
        Mixer.silentObjects = [105]
        Mixer.deviceLists[105] = []
        suite.expect(routed(previous)?.universalOutputRouteUID == "airpods" && routed(previous)?.isPlaying == false,
                     "the universal route stays active between short sounds from the same clients")
        suite.expect(routed() == nil, "silence on unknown devices does not start a universal tap")
        Mixer.deviceLists[105] = [20]
        suite.expect(routed(previous) == nil, "silent clients following the selected output leave the shared row")
    }

    // A helper detached from a call app or pro audio host has no regular-app
    // owner either. It keeps the protection its app has, silent or playing.
    private static func unownedProtectedAudio(_ suite: TestSuite) {
        let id = MixerRoutingSupport.otherAudioPersistenceID
        defer {
            Mixer.silentObjects = []; Mixer.bundleIDs = [:]; Mixer.processNames = [:]
        }
        func tapped(_ objects: [AudioObjectID], optedIn: Set<String> = []) -> [AudioObjectID]? {
            let request = Mixer.RefreshRequest(savedVolumes: [id: 0], callAppVolumeEnabled: optedIn)
            return Mixer.processRows(for: objects, request: request, availableUIDs: [], defaultUID: nil)
                .first { $0.id == id }?.audioObjects
        }
        suite.expect(tapped([105, 107]) == [105] && tapped([107]) == nil,
                     "the running application protects a detached accessory whose HAL bundle id is missing")
        for bundle in ["com.hnc.Discord.helper", "com.microsoft.teams2.helper", "us.zoom.CptHost",
                       "com.ableton.live.helper"] {
            Mixer.bundleIDs = [106: bundle]
            for silent in [Set<AudioObjectID>(), [106]] {
                Mixer.silentObjects = silent
                suite.expect(tapped([105, 106]) == [105] && tapped([106]) == nil,
                             "\(bundle) without an app owner stays out of the shared row's tap")
            }
        }
        Mixer.silentObjects = []
        Mixer.bundleIDs = [106: "com.hnc.Discord.helper"]
        suite.expect(tapped([105, 106], optedIn: ["com.hnc.discord", "com.hnc.discord.helper"]) == [105],
                     "opting a call app in covers its own row, not the shared one")
        Mixer.bundleIDs = [:]
        Mixer.processNames = [30001: "zoom.us"]
        suite.expect(tapped([105, 106]) == [105], "a protected process without a bundle id is known by its name")
        Mixer.processNames = [:]
        Mixer.bundleIDs = [106: "com.apple.WebKit.GPU"]
        suite.expect(tapped([105, 106]) == [105, 106], "other unowned audio is still covered")
    }

    /// The replacement starts reading its gain before it reaches the main
    /// thread. Drive that box through the production callback, keeping the
    /// old output and the simulated preference store separate.
    private static func outputHandoff(_ suite: TestSuite) {
        let mixer = Mixer()
        defer { mixer.volumes = [:] }
        let old = Mixer.Engine()
        var app = row(selectedUID: "speakers")
        app.effectiveOutputDeviceUID = "speakers"
        app.volume = 2
        mixer.apps = [app]
        mixer.volumes = ["Wine Game": 2]
        mixer.engines[app.id] = old
        mixer.setOutputDeviceUID("airpods", for: app)
        let target = mixer.apps[0]
        let route = MixerEngineRecovery.Configuration(objects: [100], outputDeviceUID: "airpods")
        let build = mixer.builds.begin(app.id, configuration: route, volume: target.volume)!
        let renderer = MixerRenderContinuityTests.Renderer(gainBox: build.gainBox)
        let tone = Array(repeating: Float(0.0625), count: 2_048)
        suite.expect(build.gainBox.value == 4, "a new tap starts with the bounded gain for 200%")
        _ = renderer.render(Array(repeating: 0, count: tone.count), frames: 1_024, layout: [2])
        mixer.setVolume(0.5, for: target)
        let first = renderer.render(tone, frames: 1_024, layout: [2])
        suite.expect(old.gain == 0.25 && first.dropFirst(512).allSatisfy { $0 == 0.015625 },
                     "the old output and the first sound after silent startup both honor a cut")
        mixer.setVolume(2, for: target)
        suite.expect(old.gain == 0.25 && build.gainBox.value == 4 && mixer.volumes["Wine Game"] == 0.5,
                     "a raise is limited to the requested output until playback is confirmed")
        mixer.setVolume(0, for: target, togglingMute: true)
        let muted = mixer.apps[0]
        mixer.setVolume(2, for: target)
        mixer.setVolume(2, for: app, keepingUnityTap: false)
        _ = renderer.render(tone, frames: 1_024, layout: [2])
        let tail = renderer.render(tone, frames: 1_024, layout: [2])
        let silent = renderer.render(tone, frames: 1_024, layout: [2])
        suite.expect(tail.dropFirst(2 * BoostLookaheadLimiter.lookaheadFrames).allSatisfy { $0 == 0 },
                     "only the limiter delay can carry the end of the mute ramp")
        suite.expect(old.gain == 0 && silent.allSatisfy { $0 == 0 } && mixer.volumes["Wine Game"] == 0,
                     "mute reaches both callbacks and rejects delayed slider and keyboard edits")
        for volume in [0.5, 0, 1, 0.5, 2] {
            mixer.setVolume(volume, for: muted)
            suite.expect(mixer.apps[0].volume == volume && old.gain == 0 && mixer.volumes["Wine Game"] == 0
                         && build.gainBox.value == MixerRoutingSupport.gain(forVolume: volume),
                         "one drag can cross zero and unity while only its destination receives increases")
        }
        let pending = mixer.applyingCurrentVolumes(to: [target])[0]
        suite.expect(pending.volume == 2 && pending.pendingVolume?.safeVolume == 0,
                     "a refresh preserves the pending level for the same destination")
        var fallback = target
        fallback.effectiveOutputDeviceUID = "speakers"
        fallback.outputDeviceUnavailable = true
        mixer.apps = mixer.applyingCurrentVolumes(to: [fallback])
        let returned = mixer.apps[0]
        suite.expect(returned.volume == 0 && mixer.appNeedsEngine(returned) && mixer.rowMayBeTapped(returned)
                     && build.gainBox.value == 0 && mixer.builds.isEmpty,
                     "an unavailable destination cancels its live build and publishes the safe volume")
        let reopened = Mixer().applyingCurrentVolumes(to: [fallback])[0]
        suite.expect(reopened.volume == 0 && reopened.pendingVolume == nil,
                     "a new mixer restores only the confirmed level")
        mixer.setVolume(2, for: pending)
        old.render()
        mixer.setVolume(0.6, for: returned)
        suite.expect(mixer.volumes["Wine Game"] == 0.6 && mixer.apps[0].volume == 0.6,
                     "an explicit edit on the displayed fallback regains control")
        let next = mixer.builds.begin(app.id, configuration: route, volume: 1.5)!
        mixer.builds.finish(app.id, token: build.token)
        suite.expect(mixer.builds.isCurrent(app.id, token: next.token) && next.gainBox.value == 2.25,
                     "delivery of a cancelled build cannot affect its replacement")
        mixer.builds.invalidateAll()
        let cancelled = MixerRenderContinuityTests.Renderer(gainBox: next.gainBox)
        suite.expect(cancelled.render(tone, frames: 1_024, layout: [2]).allSatisfy { $0 == 0 },
                     "cancellation before the first callback cannot play a captured boost")
        old.gain = 4
        for objects: [AudioObjectID] in [[101, 102], [100, 101]] {
            old.tappedObjects = objects
            mixer.setVolume(0, for: mixer.apps[0])
            suite.expect(old.gain == (objects.contains(100) ? 0 : 4),
                         "a cut follows surviving audio objects and leaves unrelated processes alone")
        }
        old.outputDeviceUID = "airpods"
        old.tappedObjects = pending.audioObjects
        old.hasRenderedAudio = false
        for replacement in [[], [fallback]] {
            mixer.apps = [pending]
            old.gain = 4
            mixer.setVolume(1.5, for: pending)
            let rows = mixer.applyingCurrentVolumes(to: replacement)
            suite.expect(old.gain == 0 && mixer.volumes["Wine Game"] == 0
                         && rows.allSatisfy { $0.volume == 0 },
                         "a suspended tap loses its pending boost even across a short discovery gap")
        }
        mixer.apps = [pending]
        old.tappedObjects = [102]
        old.gain = 4
        _ = mixer.applyingCurrentVolumes(to: [])
        suite.expect(old.gain == 4, "cancelling a pending raise leaves unrelated audio objects untouched")

        old.tappedObjects = app.audioObjects
        old.outputDeviceUID = "speakers"
        old.hasRenderedAudio = true
        for position in [0.999, 1, 1.001] {
            mixer.apps = [target]
            old.gain = 4
            mixer.setVolume(position, for: target)
            mixer.setVolume(1.7, for: target)
            let next = mixer.applyingCurrentVolumes(to: [target])[0]
            suite.expect(mixer.volumes["Wine Game"] == position && next.volume == 1.7
                         && next.pendingVolume?.safeVolume == position
                         && old.gain == MixerRoutingSupport.gain(forVolume: position),
                         "the unity preference preserves a precise safe level and the pending 170% request")
        }
    }

    private static func defaultHandoff(_ suite: TestSuite) {
        let mixer = Mixer()
        defer { mixer.volumes = [:] }
        let old = Mixer.Engine()
        old.gain = 0.25
        var app = row()
        app.effectiveOutputDeviceUID = "speakers"
        app.volume = 0.5
        mixer.apps = [app]
        mixer.volumes = ["Wine Game": 0.5]
        mixer.engines[app.id] = old
        let route = MixerEngineRecovery.Configuration(objects: app.audioObjects, outputDeviceUID: "speakers")
        let build = mixer.builds.begin(app.id, configuration: route, volume: app.volume)!
        suite.expect(mixer.setUniversalOutputDeviceUID("speakers") && mixer.builds.isCurrent(app.id, token: build.token),
                     "repeating the default preserves an in-flight volume cut")
        suite.expect(mixer.setUniversalOutputDeviceUID("airpods") && build.gainBox.value == 0,
                     "a new default cancels a build for the previous device")
        mixer.setVolume(2, for: app)
        suite.expect(mixer.apps[0].volume == 0.5 && mixer.volumes["Wine Game"] == 0.5,
                     "the previous slider loses authority before HAL publishes the new default")
        mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
        mixer.setVolume(2, for: mixer.apps[0])
        mixer.apps = mixer.applyingCurrentVolumes(to: [app], now: 10)
        let waiting = mixer.apps[0]
        for _ in 0..<3 { mixer.apps = mixer.applyingCurrentVolumes(to: [app], now: 11) }
        suite.expect(old.gain == 0 && mixer.apps[0].gain == 0 && mixer.volumes["Wine Game"] == 0,
                     "a late read of the previous default cannot unmute it")
        mixer.apps = mixer.applyingCurrentVolumes(to: [row()], now: 11.5)
        suite.expect(mixer.apps[0].gain == 4 && old.gain == 0 && mixer.volumes["Wine Game"] == 0,
                     "only the new route receives the boost while its first callback is pending")
        mixer.apps = mixer.applyingCurrentVolumes(to: [app])
        suite.expect(mixer.apps[0].volume == 0 && mixer.appNeedsEngine(mixer.apps[0]),
                     "automatic return preserves the mute after a failed default change")
        mixer.apps = [waiting]
        mixer.apps = mixer.applyingCurrentVolumes(to: [app], now: 11.9)
        mixer.apps = mixer.applyingCurrentVolumes(to: [app], now: 12)
        mixer.setVolume(2, for: waiting)
        suite.expect(mixer.apps[0].volume == 0 && mixer.apps[0].pendingVolume == nil
                     && old.gain == 0 && mixer.volumes["Wine Game"] == 0,
                     "repeated observations of the old default expire the request and its controls")
        old.render()
        mixer.setVolume(0.45, for: mixer.apps[0])
        suite.expect(mixer.apps[0].volume == 0.45 && mixer.volumes["Wine Game"] == 0.45,
                     "a new edit on the confirmed old default takes effect after the timeout")
        let pinned = row(selectedUID: "airpods")
        let unchanged = MixerApp.switchingDefault([pinned], from: "airpods", to: "speakers",
                                                  keepingSelections: true, engines: mixer.engines,
                                                  builds: &mixer.builds)
        suite.expect(unchanged == [pinned], "priority only changes rows following the default")
    }

    private static func finderFirstConnection(_ suite: TestSuite) {
        let id = MixerRoutingSupport.finderBundleIdentifier
        defer { Preferences.standard.savedLevels = [:] }
        func finder(_ output: String, pinned: Bool = false, objects: [AudioObjectID] = [],
                    playing: Bool = false, pid: pid_t = 77) -> MixerApp {
            MixerApp(id: id, persistenceID: id, ownerPid: pid, name: "Finder",
                     audioObjects: objects, isPlaying: playing,
                     selectedOutputDeviceUID: pinned ? "airpods" : nil,
                     effectiveOutputDeviceUID: output, outputDeviceUnavailable: pinned && output != "airpods",
                     volume: Preferences.standard.savedLevels[id] ?? 1)
        }

        for pinned in [false, true] {
            for unmute in [false, true] {
                let mixer = Mixer()
                let saved = unmute ? 0.0 : 0.3
                let requested = unmute ? 1.0 : 0.7
                mixer.volumes = [id: saved]
                mixer.savedRoutes[id] = pinned ? "airpods" : nil
                mixer.apps = [finder(pinned ? "airpods" : "speakers", pinned: pinned)]
                let idle = finder("airpods", pinned: pinned)
                mixer.apps = mixer.applyingCurrentVolumes(to: [idle])
                mixer.setVolume(unmute ? 0 : requested, for: mixer.apps[0], togglingMute: unmute)
                mixer.apps = mixer.applyingCurrentVolumes(to: [idle])
                let edited = mixer.apps[0]
                suite.expect(edited.volume == requested && !mixer.appNeedsEngine(edited),
                             "Finder shows the edit without starting a tap before its first connection")
                let fallback = finder("speakers", pinned: pinned, objects: [100])
                let restarted = finder("airpods", pinned: pinned, objects: [100], pid: 78)
                for other in [fallback, restarted] {
                    let dropped = mixer.applyingCurrentVolumes(to: [other])[0]
                    suite.expect(dropped.volume == saved && dropped.pendingVolume == nil,
                                 "a different output or Finder process cannot inherit the pending raise")
                }
                let connected = finder("airpods", pinned: pinned, objects: [100])
                mixer.apps = mixer.applyingCurrentVolumes(to: [connected])
                let first = mixer.apps[0]
                suite.expect(first.volume == requested && first.pendingVolume?.safeVolume == saved
                             && mixer.appNeedsEngine(first) && !first.accepts(edited),
                             "Finder's first audio connection keeps the edit but invalidates idle controls")
                let playing = finder("airpods", pinned: pinned, objects: [100], playing: true)
                mixer.apps = mixer.applyingCurrentVolumes(to: [playing])
                suite.expect(mixer.apps[0].gain == MixerRoutingSupport.gain(forVolume: requested)
                             && mixer.volumes[id] == saved,
                             "Quick Look starts at the requested level without saving it before a render")
                let replacement = finder("airpods", pinned: pinned, objects: [101])
                suite.expect(mixer.applyingCurrentVolumes(to: [replacement])[0].volume == saved,
                             "replacing an existing audio object cannot inherit an unconfirmed raise")
            }
        }

        let mixer = Mixer()
        mixer.volumes = [id: 0.3]
        mixer.apps = [finder("speakers")]
        mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
        _ = mixer.setUniversalOutputDeviceUID("airpods")
        mixer.setVolume(0.8, for: mixer.apps[0])
        mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
        mixer.apps = mixer.applyingCurrentVolumes(to: [finder("speakers", objects: [100])], now: 1)
        mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
        suite.expect(mixer.apps[0].gain == 0 && mixer.volumes[id] == 0,
                     "a late connection on the old default stays muted")
        mixer.apps = mixer.applyingCurrentVolumes(to: [finder("airpods", objects: [100])], now: 2)
        suite.expect(mixer.apps[0].volume == 0.8 && mixer.apps[0].routedVolume == 0.8 && mixer.volumes[id] == 0,
                     "only the requested output resumes Finder's pending level after mute and unmute")
    }

    private static func muteDuringHandoff(_ suite: TestSuite) {
        for global in [false, true] {
            for button in [false, true] {
                for (initial, requested) in [(2.0, 0.2), (0.4, 2.0)] {
                    let mixer = Mixer()
                    defer { mixer.volumes = [:] }
                    let old = Mixer.Engine()
                    var original = row()
                    original.effectiveOutputDeviceUID = "speakers"
                    original.volume = initial
                    mixer.apps = [original]
                    mixer.engines[original.id] = old
                    mixer.setVolume(0, for: original, togglingMute: true)
                    if global {
                        _ = mixer.setUniversalOutputDeviceUID("airpods")
                    } else {
                        mixer.setOutputDeviceUID("airpods", for: mixer.apps[0])
                    }
                    let target = mixer.apps[0]
                    mixer.setVolume(requested, for: target)
                    mixer.setVolume(0, for: button ? mixer.apps[0] : target, togglingMute: button)
                    if global { mixer.apps = mixer.applyingCurrentVolumes(to: [original], now: 1) }
                    let muted = mixer.apps[0]
                    let destination = row(selectedUID: global ? nil : "airpods")
                    mixer.apps = mixer.applyingCurrentVolumes(to: [destination], now: 2)
                    mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
                    suite.expect(mixer.apps[0].volume == requested && old.gain == 0
                                 && mixer.volumes["Wine Game"] == 0,
                                 "unmuting restores the destination's own request while the old output stays muted")
                    mixer.apps = [muted]
                    mixer.outputDevices.removeLast()
                    mixer.apps = mixer.applyingCurrentVolumes(to: [original], now: 2)
                    mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
                    suite.expect(mixer.apps[0].volume == initial,
                                 "losing a muted destination discards its request before unmuting the fallback")
                }
            }
        }
    }

    private static func muteRestoredLevel(_ suite: TestSuite) {
        for switching in [false, true] {
            for typed in [false, true] {
                let mixer = Mixer()
                defer { mixer.volumes = [:] }
                var original = row()
                original.effectiveOutputDeviceUID = "speakers"
                mixer.volumes = ["Wine Game": 0.4]
                mixer.apps = mixer.applyingCurrentVolumes(to: [original])
                mixer.engines[original.id] = Mixer.Engine()
                if switching {
                    mixer.setOutputDeviceUID("airpods", for: mixer.apps[0])
                    mixer.setVolume(2, for: mixer.apps[0])
                }
                mixer.setVolume(0, for: mixer.apps[0], keepingUnityTap: !typed)
                if switching {
                    mixer.outputDevices.removeLast()
                    mixer.apps = mixer.applyingCurrentVolumes(to: [original])
                }
                suite.expect(mixer.apps[0].volume == 0 && mixer.volumes["Wine Game"] == 0,
                             "the first mute after launch survives loss of the requested output")
                mixer.setVolume(0, for: mixer.apps[0], togglingMute: true)
                suite.expect(mixer.apps[0].volume == 0.4,
                             "unmuting the original output restores its saved level on the first edit after launch")
            }
        }
    }

    private static func returnedTap(_ suite: TestSuite) {
        let mixer = Mixer()
        defer { mixer.volumes = [:] }
        let engine = Mixer.Engine()
        var original = row()
        original.effectiveOutputDeviceUID = "speakers"
        original.volume = 0.5
        mixer.apps = [original]
        mixer.engines[original.id] = engine
        mixer.setOutputDeviceUID("airpods", for: original)
        mixer.setVolume(0, for: mixer.apps[0])
        mixer.setVolume(2, for: mixer.apps[0])
        mixer.setOutputDeviceUID(nil, for: mixer.apps[0])
        let returned = mixer.apps[0]
        suite.expect(returned.volume == 0 && engine.gain == 0 && !returned.canConfirm(on: engine),
                     "a cancelled route cannot reuse a previous render on the same output")
        mixer.setVolume(2, for: returned)
        suite.expect(mixer.volumes["Wine Game"] == 0 && mixer.apps[0].volume == 2,
                     "an explicit edit can play on the returned tap but awaits a fresh callback before saving")
        engine.render()
        suite.expect(mixer.apps[0].canConfirm(on: engine), "the next live callback restores control")
        let next = row("next", objects: [100, 101], bypassed: true)
        suite.expect(MixerApp.reassignedObjects(of: engine, from: original.id, in: [next])
                     && !MixerApp.reassignedObjects(of: engine, from: original.id, in: [original, row("other", objects: [101])]),
                     "a new owner of a tapped object ends the old tap even for a bypassed call")
    }

    private static func startingTap(_ suite: TestSuite) {
        let mixer = Mixer()
        defer { mixer.volumes = [:] }
        var destination = row(selectedUID: "airpods")
        destination.volume = 0.2
        mixer.apps = [destination]
        mixer.volumes = ["Wine Game": 0.2]
        let token = mixer.beginBuild(destination.id)!
        _ = mixer.setUniversalOutputDeviceUID("airpods")
        mixer.apps = mixer.applyingCurrentVolumes(to: [row()])
        suite.expect(mixer.builds.isCurrent(destination.id, token: token),
                     "making the selected device the default preserves its pending tap")
        let box = mixer.builds.pending[destination.id]?.gainBox
        let started = box?.ticket
        mixer.setVolume(2, for: mixer.apps[0])
        if let started { box?.confirm(started) }
        suite.expect(box?.confirmed == false && box?.value == 4 && mixer.volumes["Wine Game"] == 0.2,
                     "a first tap on the new default cannot confirm a boost with a previous callback")
        var fallback = row()
        fallback.effectiveOutputDeviceUID = "speakers"
        mixer.apps = mixer.applyingCurrentVolumes(to: [fallback])
        suite.expect(mixer.apps[0].volume == 0.2 && box?.value == 0,
                     "disconnect before installation cancels the boost even without a previous engine")

        mixer.outputDevices.append(Device(uid: "usb", canBeDefaultOutput: true, audioObjectID: 30))
        mixer.currentOutputDeviceUID = "speakers"
        _ = mixer.setUniversalOutputDeviceUID("airpods")
        _ = mixer.setUniversalOutputDeviceUID("usb")
        mixer.setVolume(2, for: mixer.apps[0])
        mixer.apps = mixer.applyingCurrentVolumes(to: [row()], now: 1)
        suite.expect(mixer.apps[0].gain == MixerRoutingSupport.gain(forVolume: 0.2),
                     "a late intermediate default plays at the last safe level")
        var final = row()
        final.effectiveOutputDeviceUID = "usb"
        mixer.apps = mixer.applyingCurrentVolumes(to: [final], now: 2)
        suite.expect(mixer.apps[0].gain == 4 && mixer.volumes["Wine Game"] == 0.2,
                     "only the last requested default receives the pending boost")
    }

    static func run(_ suite: TestSuite) {
        rememberedControl(suite)
        driverUpdates(suite)
        routeOnlyUnityCleanup(suite)
        let editingMixer = Mixer()
        let editingApp = row("editing")
        editingMixer.apps = [editingApp]
        editingMixer.engines[editingApp.id] = Mixer.Engine(matching: editingApp)
        editingMixer.volumes[editingApp.persistenceID!] = 1
        editingMixer.volumeEditingChanged(true, for: editingApp)
        suite.expect(editingMixer.appNeedsEngine(editingApp) && editingMixer.applied.isEmpty,
                     "beginning a drag keeps the existing unity engine without starting a new route")
        editingMixer.volumeEditingChanged(false, for: editingApp)
        suite.expect(editingMixer.appNeedsEngine(editingApp) && editingMixer.volumeEdits.isEmpty && editingMixer.applied.count == 1,
                     "ending or cancelling at unity retains the running tap while playback continues")
        editingMixer.volumeEditingChanged(false, for: editingApp)
        suite.expect(editingMixer.applied.count == 1, "duplicate cancellation is inert")
        suite.expect(editingMixer.appNeedsEngine(editingApp),
                     "reset to unity during playback keeps the running tap ready for the next adjustment")
        let pausedEditingApp = row("editing", playing: false)
        suite.expect(!editingMixer.appNeedsEngine(pausedEditingApp),
                     "a unity tap can be released after output playback stops")
        editingMixer.engines.removeAll()
        editingMixer.volumes.removeAll()
        suite.expect(!editingMixer.appNeedsEngine(editingApp),
                     "playing at untouched unity never creates a tap")
        editingMixer.engines[editingApp.id] = Mixer.Engine(matching: editingApp)
        editingMixer.volumeEditingChanged(true, for: editingApp)
        editingMixer.apps = []
        editingMixer.volumeEditingChanged(false, for: editingApp)
        suite.expect(editingMixer.volumeEdits.isEmpty && editingMixer.applied.count == 1,
                     "disappearing rows clear editing without recreating an audio route")

        startingTap(suite)
        finderFirstConnection(suite)
        muteDuringHandoff(suite)
        muteRestoredLevel(suite)
        returnedTap(suite)
        outputHandoff(suite)
        defaultHandoff(suite)
        Preferences.standard.values = [:]
        Preferences.standard.arrays = [:]
        distinctProcessVolumes(suite)
        nativeUnityRoutes(suite)
        unownedAudioRow(suite)
        unownedAudioBetweenSounds(suite)
        unownedUniversalRoute(suite)
        unownedProtectedAudio(suite)
        callAudioCompatibility(suite)
        Mixer.deviceLists = [100: [10], 200: [20]]
        Mixer.reads = []; Mixer.writes = []; Mixer.writeStatus = noErr
        let wine = row()
        let native = row("com.example.Player", objects: [200], persistenceID: "com.example.Player")
        func snapshot(_ apps: [MixerApp] = [wine, native], requested: String? = "airpods",
                      current: String? = "airpods", devices: Set<AudioObjectID> = [20],
                      previous: [String: [AudioObjectID]] = [:]) -> [MixerApp] {
            Mixer.applyingUniversalOutputRoute(to: apps, requestedUID: requested, defaultUID: current,
                                              defaultDevices: devices, previouslyRoutedObjects: previous)
        }

        suite.expect(snapshot(requested: nil).allSatisfy { $0.universalOutputRouteUID == nil }
                     && Mixer.reads.isEmpty,
                     "listing apps alone never reads their outputs or forces their routes")
        let mixer = Mixer()
        mixer.apps = [wine, native]
        mixer.savedRoutes = ["Wine Game": "speakers"]
        mixer.sessionRoutes = ["process:88": "speakers"]
        mixer.volumes = ["Wine Game": 0.7]
        let generation = mixer.refresh.begin()!
        let token = mixer.beginBuild(wine.id)!
        suite.expect(mixer.setDefaultOutputDeviceUID("airpods"), "the universal output change succeeds")
        suite.expect(mixer.universalOutputDeviceUID == nil && Preferences.standard.values.isEmpty
                     && mixer.savedRoutes.isEmpty && mixer.sessionRoutes.isEmpty
                     && mixer.volumes == ["Wine Game": 0.7],
                     "a successful universal choice clears both route stores and preserves gains, changing only the default")
        suite.expect(mixer.currentOutputDeviceUID == "airpods" && mixer.apps == [wine, native]
                     && mixer.applied.isEmpty && mixer.refreshCount == 1,
                     "existing routes stay live until a fresh HAL snapshot can replace them")
        suite.expect(!mixer.refresh.finish(generation) && !mixer.builds.isCurrent(wine.id, token: token),
                     "a universal change rejects old snapshots and builds")
        suite.expect(Mixer.writes.count == 1 && Mixer.writes[0].0 == 20
                     && Mixer.writes[0].1 == kAudioHardwarePropertyDefaultOutputDevice,
                     "universal selection writes only the requested default output")

        SelectionHAL.current = VirtualOutputSupport.deviceUID
        let queued = SelectionSession()
        let acceptedNative = queued.selectOutput("nativeA")
        queued.queue.pending.removeFirst()()
        suite.expect(acceptedNative && queued.selectOutput("fixed"),
                     "rapid native/fixed choices are both accepted")
        suite.expect(queued.requestedOutputUID == "fixed", "latest accepted output remains the logical cycling target")
        SelectionQueues.main.flush()
        suite.expect(queued.requestedOutputUID == "fixed", "completion of an older selection cannot clear the newer pending choice")
        queued.queue.flush(); SelectionQueues.main.flush()
        suite.expect(queued.requestedOutputUID == nil, "completed latest selection clears its pending logical target")
        suite.expect(SelectionHAL.current == VirtualOutputSupport.deviceUID && queued.bridge?.physicalUID == "fixed",
                     "queued fixed selection reacquires a bridge after an earlier native choice released it")
        SelectionHAL.current = VirtualOutputSupport.deviceUID
        let queuedNative = SelectionSession()
        _ = queuedNative.selectOutput("nativeA"); _ = queuedNative.selectOutput("nativeB")
        queuedNative.queue.flush(); SelectionQueues.main.flush()
        suite.expect(SelectionHAL.current == "nativeB", "successive queued native choices select the final actual hardware output")

        SelectionHAL.current = VirtualOutputSupport.deviceUID
        SelectionHAL.nativeSelections = []
        let coalesced = SelectionSession()
        _ = coalesced.selectOutput("nativeA"); _ = coalesced.selectOutput("nativeB"); _ = coalesced.selectOutput("fixed")
        coalesced.queue.flush(); SelectionQueues.main.flush()
        suite.expect(SelectionHAL.nativeSelections.isEmpty && SelectionHAL.current == VirtualOutputSupport.deviceUID,
                     "superseded queued output choices do not reconfigure hardware or interrupt audio")

        let reselected = SelectionSession()
        reselected.deactivationPending = true
        _ = reselected.selectOutput("fixed")
        reselected.queue.flush(); SelectionQueues.main.flush()
        suite.expect(!reselected.deactivationPending && reselected.bridge?.physicalUID == "fixed",
                     "an explicit reselection settles pending teardown before preparing fallback again")
        let pendingSwitch = SelectionSession()
        pendingSwitch.deactivationPending = true
        pendingSwitch.deactivationSucceeds = false
        _ = pendingSwitch.selectOutput("fixedB")
        pendingSwitch.queue.flush(); SelectionQueues.main.flush()
        suite.expect(pendingSwitch.bridge?.physicalUID == "fixed" && pendingSwitch.replacements == 0 && pendingSwitch.deactivationPending,
                     "a new fixed-output request cannot build a replacement while an earlier teardown still cannot restore its defaults")

        SelectionHAL.current = VirtualOutputSupport.deviceUID
        SelectionHAL.nativeSelections = []
        let stoppedSelection = SelectionSession()
        stoppedSelection.installerOpened = true
        let stoppingAlert = UpdateAlert(NSAlert(), completion: { _ in })
        stoppedSelection.updateAlert = stoppingAlert
        _ = stoppedSelection.selectOutput("nativeA")
        stoppedSelection.stop(); SelectionQueues.main.flush()
        suite.expect(stoppedSelection.requestedOutputUID == nil && SelectionHAL.nativeSelections.isEmpty
                     && !stoppedSelection.selectOutput("nativeB"),
                     "stopping cancels queued selections and cannot recreate a disabled bridge")
        suite.expect(!stoppedSelection.installerOpened && stoppedSelection.updateAlert == nil && stoppingAlert.completion == nil,
                     "stopping also cancels outstanding driver-update UI and pending install state")

        SelectionHAL.current = "nativeA"; SelectionHAL.systemCurrent = "alerts"
        let coldNative = SelectionSession()
        coldNative.isActive = false; coldNative.virtual = nil; coldNative.bridge = nil
        suite.expect(coldNative.selectOutput("nativeB"), "enabled fallback serializes native selections even before a bridge is active")
        coldNative.queue.flush(); SelectionQueues.main.flush()
        suite.expect(SelectionHAL.current == "nativeB" && SelectionHAL.systemCurrent == "alerts",
                     "a native-only selection leaves an independently chosen alert output unchanged")
        SelectionHAL.current = "nativeA"; SelectionHAL.systemCurrent = "alerts"
        let coldFixed = SelectionSession()
        coldFixed.isActive = false; coldFixed.virtual = nil; coldFixed.bridge = nil
        suite.expect(coldFixed.selectOutput("fixed"), "fixed output is prepared before switching the default from native playback")
        coldFixed.queue.flush(); SelectionQueues.main.flush()
        suite.expect(coldFixed.bridge?.physicalUID == "fixed" && SelectionHAL.systemCurrent == "alerts",
                     "entering fallback from the mixer preserves a separate alert destination")
        for playback in [VirtualOutputSupport.deviceUID, "nativeB"] {
            // macOS may already have changed the playback default before the service rechecks it.
            for (effects, expected) in [(VirtualOutputSupport.deviceUID, "nativeB"), ("nativeA", "nativeA")] {
                SelectionHAL.current = playback; SelectionHAL.systemCurrent = effects
                let active = SelectionSession()
                _ = active.selectOutput("nativeB")
                active.queue.flush(); SelectionQueues.main.flush()
                suite.expect(SelectionHAL.current == "nativeB" && SelectionHAL.systemCurrent == expected,
                             "a mixer or macOS output change preserves independent alerts and restores following alerts")
            }
        }

        SelectionHAL.current = VirtualOutputSupport.deviceUID
        let queuedForeign = SelectionSession()
        _ = queuedForeign.selectOutput("nativeA"); _ = queuedForeign.selectOutput("externalVirtual")
        queuedForeign.queue.flush(); SelectionQueues.main.flush()
        suite.expect(SelectionHAL.current == "externalVirtual" && queuedForeign.bridge == nil,
                     "an external output chosen after a queued physical choice remains the final native output")

        VirtualOutputService.shared.physicalOutputUID = "speakers"
        VirtualOutputService.shared.requestedOutputUID = nil
        Mixer.shared.outputDevices = [Device(uid: "speakers", canBeDefaultOutput: true, audioObjectID: 10), Device(uid: "airpods", canBeDefaultOutput: true, audioObjectID: 20), Device(uid: VirtualOutputSupport.deviceUID, canBeDefaultOutput: true, audioObjectID: 99)]
        Mixer.shared.currentOutputDeviceUID = VirtualOutputSupport.deviceUID
        Mixer.shared.prioritySelections = []
        let priorityHost = PriorityHost()
        priorityHost.outputPriorityUIDs = [VirtualOutputSupport.deviceUID, "airpods", "speakers"]
        priorityHost.enforceOutputPriority()
        suite.expect(Mixer.shared.prioritySelections == ["airpods"], "automatic output priority also excludes the implementation driver")
        Mixer.shared.prioritySelections = []
        priorityHost.outputPriorityUIDs = ["speakers", "airpods"]
        priorityHost.enforceOutputPriority()
        suite.expect(Mixer.shared.prioritySelections.isEmpty, "priority compares the physical fallback target rather than repeatedly choosing its virtual wrapper")
        VirtualOutputService.shared.physicalOutputUID = nil

        let softwareUID = VirtualOutputSupport.deviceUID
        Preferences.standard.arrays[DefaultsKey.soundOutputSwitcherDeviceUIDs] = [softwareUID, VirtualOutputSupport.legacyDeviceUID, VirtualOutputSupport.loopbackUID, "airpods"]
        suite.expect(Switcher().selectedDeviceUIDs() == ["airpods"],
                     "saved implementation devices never become output-switcher targets")
        Preferences.standard.values[DefaultsKey.softwareVolumePhysicalOutputUID] = "speakers"
        let selection = Switcher()
        selection.migrateSoftwareOutputSelection()
        suite.expect(Preferences.standard.arrays[DefaultsKey.soundOutputSwitcherDeviceUIDs] == ["speakers", "airpods"],
                     "stored current/legacy driver choices migrate once to the physical speaker without duplicates")
        selection.setSelectedDeviceUIDs(["airpods", softwareUID, VirtualOutputSupport.loopbackUID])
        suite.expect(selection.selectedDeviceUIDs() == ["airpods"], "new saved choices cannot reintroduce an internal device")
        Preferences.standard.arrays = [:]
        Preferences.standard.values = [:]
        let fallbackCycle = Mixer()
        fallbackCycle.outputDevices.append(Device(uid: softwareUID, canBeDefaultOutput: true, audioObjectID: 99))
        fallbackCycle.currentOutputDeviceUID = softwareUID
        VirtualOutputService.shared.isActive = true
        VirtualOutputService.shared.physicalOutputUID = "speakers"
        VirtualOutputService.shared.selectedUIDs = []
        fallbackCycle.apps = [native]
        for uid in ["speakers", "airpods"] {
            fallbackCycle.setOutputDeviceUID(uid, for: fallbackCycle.apps[0])
            let routed = fallbackCycle.apps[0]
            suite.expect(fallbackCycle.savedRoutes[native.id] == uid && routed.effectiveOutputDeviceUID == uid
                         && fallbackCycle.appNeedsEngine(routed),
                         "an explicit app route to \(uid) stays physical while the bridge drives speakers")
        }
        fallbackCycle.setOutputDeviceUID(nil, for: fallbackCycle.apps[0])
        let followsDefault = fallbackCycle.apps[0]
        suite.expect(followsDefault.effectiveOutputDeviceUID == softwareUID && !fallbackCycle.rowMayBeTapped(followsDefault),
                     "System Default uses the virtual master without tapping the unadjusted player")
        let teamsID = "com.microsoft.teams2"
        var call = row(teamsID, persistenceID: teamsID, selectedUID: "speakers",
                       bypassed: MixerRoutingSupport.bypassesProcessTap(bundleIdentifier: teamsID, name: "Teams"))
        call.effectiveOutputDeviceUID = "speakers"
        fallbackCycle.savedRoutes[teamsID] = "speakers"
        suite.expect(!fallbackCycle.appNeedsEngine(call) && !fallbackCycle.rowMayBeTapped(call),
                     "the bridge destination in a protected call's saved route cannot start a process tap")
        suite.expect(fallbackCycle.switchToNextSoundOutput(in: ["speakers", "airpods", softwareUID])
                     && VirtualOutputService.shared.selectedUIDs == ["airpods"],
                     "shortcut advances from the actual speaker behind the software output and skips the driver")
        suite.expect(fallbackCycle.switchToNextSoundOutput(in: ["speakers", "airpods", softwareUID])
                     && VirtualOutputService.shared.selectedUIDs.suffix(2) == ["airpods", "speakers"],
                     "rapid shortcut presses advance from the accepted target before HAL refresh")
        suite.expect(!fallbackCycle.switchToNextSoundOutput(in: [softwareUID, VirtualOutputSupport.legacyDeviceUID]),
                     "implementation-only saved selection is not a playable cycle")
        VirtualOutputService.shared.isActive = false
        VirtualOutputService.shared.physicalOutputUID = nil
        VirtualOutputService.shared.requestedOutputUID = nil
        VirtualOutputService.shared.selectedUIDs = []

        let nativeMixer = Mixer()
        VirtualOutputService.shared.isActive = true
        let oldWrites = Mixer.writes.count
        suite.expect(nativeMixer.setDefaultOutputDeviceUID("airpods")
                     && VirtualOutputService.shared.selectedUIDs.last == "airpods"
                     && Mixer.writes.count == oldWrites,
                     "native fallback switches the bridge target without replacing the virtual default behind its owner")
        suite.expect(nativeMixer.currentOutputDeviceUID == "airpods", "accepted bridge switch publishes the logical choice for rapid shortcuts")
        nativeMixer.outputDevices.append(Device(uid: "externalVirtual", canBeDefaultOutput: true, audioObjectID: 30))
        VirtualOutputService.shared.rejectedUIDs = ["externalVirtual"]
        suite.expect(nativeMixer.setDefaultOutputDeviceUID("externalVirtual") && Mixer.writes.last?.0 == 30,
                     "an external virtual device still uses native selection when it is not a physical bridge target")
        VirtualOutputService.shared.rejectedUIDs = []
        VirtualOutputService.shared.isActive = false
        VirtualOutputService.shared.requestedOutputUID = nil
        VirtualOutputService.shared.selectedUIDs = []

        mixer.volumes = [:]
        mixer.currentOutputDeviceUID = "airpods"
        mixer.apps = snapshot()
        suite.expect(mixer.apps[0].universalOutputRouteUID == "airpods"
                     && mixer.apps[1].universalOutputRouteUID == nil,
                     "only the process still using the speakers needs a universal tap")
        suite.expect(Mixer.reads.allSatisfy {
            $0.1 == kAudioProcessPropertyDevices && $0.2 == kAudioObjectPropertyScopeOutput
        }, "the route check reads actual process outputs, not input devices")
        suite.expect(mixer.appNeedsEngine(mixer.apps[0]) && mixer.rowMayBeTapped(mixer.apps[0])
                     && !mixer.appNeedsEngine(mixer.apps[1]) && !mixer.rowMayBeTapped(mixer.apps[1]),
                     "both engine gates enforce the requested output at 100 percent and leave a following app untouched")
        mixer.currentOutputDeviceUID = "speakers"
        suite.expect(mixer.appNeedsEngine(mixer.apps[0]) && mixer.rowMayBeTapped(mixer.apps[0]),
                     "publishing the next output choice does not drop the existing route before the HAL refresh")
        mixer.currentOutputDeviceUID = "airpods"
        for gain in [0.99, 1.0, 1.01] {
            var app = mixer.apps[0]
            app.volume = gain
            suite.expect(mixer.appNeedsEngine(app) && mixer.rowMayBeTapped(app),
                         "returning a routed game to \(gain * 100) percent preserves its output")
        }

        Mixer.deviceLists[100] = []
        let previous = [wine.id: wine.audioObjects]
        let silent = snapshot([wine], previous: previous)[0]
        suite.expect(silent.universalOutputRouteUID == "airpods",
                     "silence or an unreadable process device list does not discard an established route")
        suite.expect(snapshot([wine])[0].universalOutputRouteUID == nil,
                     "an empty device list alone never starts a tap")
        suite.expect(snapshot([row(objects: [101])], previous: previous)[0].universalOutputRouteUID == nil,
                     "new audio objects do not inherit a stale routing observation")
        suite.expect(snapshot([row(objects: [])], previous: previous)[0].universalOutputRouteUID == nil,
                     "an app with no audio objects cannot acquire a route")
        Mixer.deviceLists[100] = [20]
        suite.expect(snapshot([silent], previous: previous)[0].universalOutputRouteUID == nil,
                     "a process that really moves to the requested device returns to passthrough")
        suite.expect(snapshot([wine], devices: [20, 21])[0].universalOutputRouteUID == nil,
                     "an app using one physical member of the default aggregate already follows that output")
        Mixer.deviceLists[100] = [10, 20]
        suite.expect(snapshot([wine])[0].universalOutputRouteUID == "airpods",
                     "playing on the requested device as well as the speakers still requires rerouting")
        suite.expect(snapshot([silent], devices: [], previous: previous)[0].universalOutputRouteUID == nil,
                     "a missing default device cannot retain a forced route")
        Mixer.reads = []
        suite.expect(snapshot([silent], current: "speakers", previous: previous)[0].universalOutputRouteUID == nil
                     && Mixer.reads.isEmpty,
                     "a later hardware or priority change does not route apps to the old universal choice")
        suite.expect(snapshot([row(bypassed: true), row(selectedUID: "airpods")])
                        .allSatisfy { $0.universalOutputRouteUID == nil } && Mixer.reads.isEmpty,
                     "bypassed apps and later per-app choices are excluded from universal routing")

        Mixer.deviceLists = [:]
        let grouped = Mixer.coalescingAppsWithDuplicateIDs([wine, row(objects: [101])])
        suite.expect(grouped.count == 1 && grouped[0].audioObjects == [100, 101]
                     && snapshot(grouped, previous: [wine.id: [100, 101]])[0].universalOutputRouteUID == "airpods",
                     "a silent app with several owner processes keeps one route for all of its audio objects")
        let bypassed = Mixer.coalescingAppsWithDuplicateIDs([row(bypassed: true), row(objects: [101])])
        suite.expect(bypassed[0].isBypassed && snapshot(bypassed)[0].universalOutputRouteUID == nil,
                     "combining rows cannot remove an app's tap bypass")

        mixer.volumes = [:]
        mixer.apps = [wine]
        mixer.setVolume(0.6, for: wine)
        mixer.setVolume(1, for: mixer.apps[0])
        suite.expect(mixer.keepsUnityTap && mixer.volumes["Wine Game"] == 1,
                     "crossing unity retains the playing tap and remembers the explicit control choice")
        for position in [sqrt(1.006), 1.01, 1.5, 2] {
            mixer.setVolume(position, for: mixer.apps[0])
            let refreshed = mixer.applyingCurrentVolumes(to: [wine])[0]
            suite.expect(mixer.appNeedsEngine(refreshed) && mixer.rowMayBeTapped(refreshed)
                         && refreshed.volume == position && mixer.applied.last?.volume == position,
                         "a boost above 100% survives refresh and reaches the active route")
            mixer.setVolume(1, for: refreshed)
            suite.expect(mixer.keepsUnityTap && mixer.volumes["Wine Game"] == 1 && mixer.rowMayBeTapped(mixer.apps[0]),
                         "returning to unity retains the working tap and remembers the explicit control")
        }
        mixer.resetVolume(for: mixer.apps[0])
        suite.expect(!mixer.keepsUnityTap && mixer.appNeedsEngine(mixer.apps[0]),
                     "resetting to unity preserves explicitly remembered control during playback")
        mixer.setOutputDeviceUID("airpods", for: wine)
        suite.expect(mixer.savedRoutes == ["Wine Game": "airpods"]
                     && mixer.apps[0].selectedOutputDeviceUID == "airpods"
                     && mixer.apps[0].effectiveOutputDeviceUID == "airpods"
                     && mixer.applied.last?.selectedOutputDeviceUID == "airpods",
                     "a named bare process applies its route by persistence identity, not its PID row key")
        suite.expect(mixer.appNeedsEngine(mixer.apps[0]) && mixer.rowMayBeTapped(mixer.apps[0]),
                     "an explicit AirPods choice is enforced at 100 percent even while AirPods are the default")
        mixer.resetVolume(for: mixer.apps[0])
        suite.expect(!mixer.keepsUnityTap && mixer.appNeedsEngine(mixer.apps[0]),
                     "resetting gain preserves an explicitly chosen device")
        mixer.setOutputDeviceUID(nil, for: mixer.apps[0])
        suite.expect(!mixer.keepsUnityTap && mixer.appNeedsEngine(mixer.apps[0]),
                     "returning to the default device retains separately remembered volume control")
        suite.expect(mixer.savedRoutes.isEmpty && mixer.apps[0].selectedOutputDeviceUID == nil,
                     "clearing a named process's explicit route removes the stored choice immediately")
        let unnamed = row("process:88", persistenceID: nil)
        mixer.apps = [unnamed]
        mixer.setOutputDeviceUID("airpods", for: unnamed)
        suite.expect(mixer.sessionRoutes[unnamed.id] == "airpods"
                     && mixer.apps[0].selectedOutputDeviceUID == "airpods",
                     "a process without a persistent identity still applies its session-only route")

        mixer.savedRoutes = ["Wine Game": "airpods"]
        Mixer.writeStatus = -1
        suite.expect(!mixer.setDefaultOutputDeviceUID("speakers")
                     && mixer.savedRoutes == ["Wine Game": "airpods"]
                     && mixer.sessionRoutes[unnamed.id] == "airpods",
                     "a failed universal switch preserves all earlier routing choices")
        let writes = Mixer.writes.count
        suite.expect(!mixer.setDefaultOutputDeviceUID("missing") && Mixer.writes.count == writes,
                     "an unavailable output cannot begin a universal switch")

        Mixer.writeStatus = noErr
        let rapid = Mixer()
        suite.expect(rapid.switchToNextSoundOutput(in: ["speakers", "airpods"])
                     && rapid.switchToNextSoundOutput(in: ["speakers", "airpods"])
                     && rapid.currentOutputDeviceUID == "speakers"
                     && Mixer.writes.suffix(2).map(\.0) == [20, 10],
                     "successive shortcut presses cycle from the chosen output without waiting for a HAL refresh")

        suite.expect(Mixer.runningAddress(kAudioProcessPropertyDevices).mScope == kAudioObjectPropertyScopeOutput
                     && Mixer.runningAddress(kAudioProcessPropertyIsRunningOutput).mScope == kAudioObjectPropertyScopeGlobal,
                     "process routing changes use the output-scoped listener while running state keeps its global scope")

        // A refresh pass reads the HAL for a while after it captured the saved
        // volumes. Publishing must resolve them again, so a slider or MIDI write
        // made in between is never reverted by the pass (measured: 0.835 requested,
        // 0.614 written during the pass, 0.835 published).
        let publishing = Mixer()
        var chrome = row("com.google.Chrome", persistenceID: "com.google.Chrome")
        chrome.volume = 0.835
        var unkeyed = row("process:88", persistenceID: nil)
        unkeyed.volume = 0.9
        let zoom = row("us.zoom.xos", persistenceID: "us.zoom.xos", bypassed: true)
        publishing.volumes = ["com.google.Chrome": 0.835, "us.zoom.xos": 0.5]
        publishing.sessionVolumes = ["process:88": 0.9]
        let read = [chrome, unkeyed, zoom]
        suite.expect(publishing.applyingCurrentVolumes(to: read) == read,
                     "publishing unchanged volumes keeps every row as read, a bypassed one at unity")

        publishing.volumes["com.google.Chrome"] = 0.614
        publishing.sessionVolumes["process:88"] = 0.4
        var written = read
        written[0].volume = 0.614
        written[1].volume = 0.4
        suite.expect(publishing.applyingCurrentVolumes(to: read) == written,
                     "a volume written while the pass read the HAL replaces the one captured at request time, and nothing else changes")

        publishing.volumes.removeValue(forKey: "com.google.Chrome")
        suite.expect(publishing.applyingCurrentVolumes(to: read)[0].volume == 1,
                     "a volume returned to 100 percent while the pass read publishes as unity, not the old gain")
    }
}


extension MixerUniversalRoutingContract.Mixer {
    struct RefreshRequest {
        let savedVolumes: [String: Double]
        let ownPid: pid_t = 1
        var callAppVolumeEnabled = Set<String>()
        var hiddenRowIDs = Set<String>()
        var otherAudioName = "Other / System audio"
        var universalOutputDeviceUID: String?
        var savedOutputs: [String: String] = [:]
        let sessionRoutes: [String: String] = [:]
        let sessionVolumes: [String: Double] = [:]
    }

    struct NSRunningApplication {
        let processIdentifier: pid_t = -1
        let bundleIdentifier: String?
        let localizedName: String?
        init?(processIdentifier pid: pid_t) {
            switch pid {
            case 14271: (bundleIdentifier, localizedName) = ("com.valvesoftware.steam", "Steam")
            case 2836: (bundleIdentifier, localizedName) = ("org.example.devicehub", "Device Hub")
            case 44794: (bundleIdentifier, localizedName) = ("com.example.gloomhaven", "Gloomhaven")
            case 30002: (bundleIdentifier, localizedName) = ("com.hnc.Discord.helper", "Discord Helper")
            default: return nil
            }
        }
    }

    enum ResponsibleProcess {
        static func regularAppOwnerPid(of pid: pid_t) -> pid_t? {
            MixerRoutingSupport.regularAppOwnerPid(of: pid, responsiblePid: [2836, 30000, 30001, 30002].contains(pid) ? pid : 14271,
                isRegularApp: { $0 != 30002 && NSRunningApplication(processIdentifier: $0) != nil }, parentPid: { _ in 0 })
        }
        static func displayName(pid: pid_t, fallback: String) -> String {
            NSRunningApplication(processIdentifier: pid)?.localizedName ?? processNames[pid] ?? fallback
        }
    }

    static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ pid: inout pid_t) -> Bool {
        let owners: [AudioObjectID: pid_t] = [101: 14271, 102: 2836, 103: 44794, 104: 20000, 105: 30000,
                                               106: 30001, 107: 30002]
        guard selector == kAudioProcessPropertyPID, let value = owners[object] else { return false }
        pid = value
        return true
    }
    static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ running: inout UInt32) -> Bool {
        guard selector == kAudioProcessPropertyIsRunningOutput else { return false }
        running = silentObjects.contains(object) ? 0 : 1
        return true
    }
    static func processBundleIdentifier(of object: AudioObjectID) -> String? { bundleIDs[object] }
}
