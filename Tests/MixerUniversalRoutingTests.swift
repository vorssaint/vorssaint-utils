// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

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

    final class Preferences {
        static let standard = Preferences()
        var values: [String: String] = [:]
        var arrays: [String: [String]] = [:]
        var savedLevels: [String: Double] = [:]
        func set(_ values: [String: Double], forKey key: String) {
            precondition(key == DefaultsKey.appVolumes)
            savedLevels = values
        }
        func string(forKey key: String) -> String? { values[key] }
        func set(_ value: String?, forKey key: String) { values[key] = value }
        func stringArray(forKey key: String) -> [String]? { arrays[key] }
        func set(_ value: [String], forKey key: String) { arrays[key] = value }
    }

    final class Mixer {
        typealias MixerApp = MixerUniversalRoutingContract.MixerApp
        typealias L10n = MixerUniversalRoutingContract.L10n
        typealias AirPlayRouteManager = AirPlay
        typealias UserDefaults = Preferences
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
        var savedRoutes: [String: String] = [:]
        var volumes: [String: Double] {
            get { Preferences.standard.savedLevels }
            set { Preferences.standard.savedLevels = newValue }
        }
        var lastAudibleVolume: [String: Double] = [:]
        func isUnity(_ value: Double) -> Bool { MixerRoutingSupport.isUnity(value) }
        func reconcileEngines(with apps: [MixerApp]) {}
        var sessionRoutes: [String: String] = [:]
        var sessionVolumes: [String: Double] = [:]
        var refresh = MixerRefreshCoordinator()
        var builds = MixerEngineBuilds()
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
        func applyRouting(for app: MixerApp) { applied.append(app) }
        func chooseAirPlaySpeaker(for app: MixerApp) {}
        func clearPermissionIfNoActiveAdjustments() {}
    }

    static func row(_ id: String = "process:77", objects: [AudioObjectID] = [100],
                    persistenceID: String? = "Wine Game", selectedUID: String? = nil,
                    bypassed: Bool = false) -> MixerApp {
        MixerApp(id: id, persistenceID: persistenceID, ownerPid: 77, name: "Game",
                 audioObjects: objects, isPlaying: true, isBypassed: bypassed,
                 selectedOutputDeviceUID: selectedUID, effectiveOutputDeviceUID: "airpods",
                 outputDeviceUnavailable: false, volume: 1)
    }

    // The workspace can return a regular application whose reported pid is -1.
    // HAL still supplies its real pid. Exercise discovery and persistence through
    // the same methods a refresh and a volume slider use.
    private static func distinctProcessVolumes(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.volumes = [:]
        defer { mixer.volumes = [:] }
        let levels = ["com.valvesoftware.steam": 0.25, "com.apple.dt.Devices": 0.5,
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
    }

    private static func simulatorVolumes(_ suite: TestSuite) {
        let mixer = Mixer()
        let hubID = "com.apple.dt.Devices"
        let phoneID = "simulator:phone"
        let tabletID = "simulator:tablet"
        mixer.volumes = [hubID: 0, tabletID: 0.5]
        defer { mixer.volumes = [:] }

        func discover(_ objects: [AudioObjectID]) -> [MixerApp] {
            let request = Mixer.RefreshRequest(savedVolumes: mixer.savedVolumes(), savedOutputs: mixer.savedRoutes)
            return mixer.applyingCurrentVolumes(to: Mixer.processRows(
                for: objects, request: request, availableUIDs: ["speakers"], defaultUID: "speakers"))
        }

        mixer.apps = discover([102, 105, 106, 107, 108])
        guard let hub = mixer.apps.first(where: { $0.id == hubID }),
              let phone = mixer.apps.first(where: { $0.id == phoneID }),
              let tablet = mixer.apps.first(where: { $0.id == tabletID }) else {
            suite.expect(false, "Device Hub and each simulator with an audio connection have separate rows")
            return
        }
        suite.expect(mixer.apps.count == 3 && hub.audioObjects == [102]
                     && phone.audioObjects == [105, 107] && tablet.audioObjects == [106],
                     "simulator audio groups by device and unrelated background audio is excluded")
        suite.expect(phone.volume == 1 && tablet.volume == 0.5
                     && [phone, tablet].allSatisfy { $0.playbackVolume == 0 && mixer.rowMayBeTapped($0) },
                     "saved Device Hub mute applies to both simulators without overwriting their volume")

        mixer.setVolume(0.5, for: hub)
        let updatedPhone = mixer.applied.first { $0.id == phoneID }
        let updatedTablet = mixer.applied.first { $0.id == tabletID }
        suite.expect(updatedPhone?.playbackVolume == 0.5 && updatedTablet?.playbackVolume == 0.25,
                     "moving Device Hub's slider updates both existing simulator routes immediately")
        mixer.setVolume(0, for: phone)
        let refreshed = discover([102, 106, 109])
        suite.expect(refreshed.first { $0.id == phoneID }?.volume == 0
                     && refreshed.first { $0.id == phoneID }?.audioObjects == [109]
                     && refreshed.first { $0.id == tabletID }?.playbackVolume == 0.25,
                     "a simulator retains its own mute across process replacement without affecting its neighbor")
        mixer.setVolume(0, for: hub)
        mixer.apps = discover([106])
        guard let closedHub = mixer.apps.first(where: { $0.id == hubID }),
              let playingTablet = mixer.apps.first(where: { $0.id == tabletID }) else {
            suite.expect(false, "quitting Device Hub during playback leaves its master slider available")
            return
        }
        suite.expect(closedHub.audioObjects.isEmpty && closedHub.volume == 0
                     && playingTablet.isPlaying && playingTablet.volume == 0.5
                     && playingTablet.playbackGain == 0 && mixer.appNeedsEngine(playingTablet),
                     "quitting Device Hub keeps an active simulator muted without changing its own volume")

        Mixer.NSRunningApplication.deviceHubRunning = true
        defer { Mixer.NSRunningApplication.deviceHubRunning = false }
        mixer.apps = discover([106])
        guard let reopenedHub = mixer.apps.first(where: { $0.id == hubID }) else {
            suite.expect(false, "reopening Device Hub retains the master slider")
            return
        }
        suite.expect(reopenedHub.audioObjects.isEmpty && !reopenedHub.canChooseOutput && reopenedHub.volume == 0
                     && mixer.apps.first { $0.id == tabletID }?.playbackGain == 0,
                     "reopening Device Hub during playback keeps the simulator muted")

        mixer.setOutputDeviceUID("airpods", for: reopenedHub)
        suite.expect(mixer.savedRoutes[hubID] == nil,
                     "a master-only Device Hub row cannot save an ineffective output route")
        mixer.setOutputDeviceUID("airpods", for: playingTablet)
        suite.expect(mixer.savedRoutes[tabletID] == "airpods",
                     "a simulator still has its own output route")
        mixer.apps = discover([102, 106])
        guard let hubWithAudio = mixer.apps.first(where: { $0.id == hubID }) else {
            suite.expect(false, "Device Hub with its own stream has a row")
            return
        }
        mixer.setOutputDeviceUID("airpods", for: hubWithAudio)
        suite.expect(mixer.savedRoutes[hubID] == "airpods",
                     "Device Hub can pick an output when its own audio objects are present")

        mixer.apps = discover([106])
        suite.expect(mixer.apps.first { $0.id == hubID }?.selectedOutputDeviceUID == nil,
                     "a saved route for Device Hub stays out of its master-only row")
        mixer.setOutputDeviceUID("speakers", for: hubWithAudio)
        suite.expect(mixer.savedRoutes[hubID] == "airpods",
                     "an open output menu cannot change the saved route after Device Hub loses its audio objects")
        mixer.setVolume(1, for: reopenedHub)
        suite.expect(mixer.apps.first { $0.id == tabletID }?.playbackVolume == 0.5,
                     "restoring the master to unity restores the simulator's own gain")
        mixer.apps = discover([106])
        if let idleHub = mixer.apps.first(where: { $0.id == hubID }) {
            suite.expect(!idleHub.isPlaying && idleHub.volume == 1
                         && mixer.shouldShowApp(idleHub, hideInactiveApps: true),
                         "an active simulator keeps the idle master slider visible")
        } else {
            suite.expect(false, "Device Hub is discoverable at unity gain")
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
            let staleBuild = mixer.builds.begin(id)!
            let unrelatedBuild = mixer.builds.begin("com.spotify.client")!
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
            let replacement = mixer.builds.begin(id)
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

    static func run(_ suite: TestSuite) {
        Preferences.standard.values = [:]
        Preferences.standard.arrays = [:]
        distinctProcessVolumes(suite)
        simulatorVolumes(suite)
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
        let token = mixer.builds.begin(wine.id)!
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
        mixer.setOutputDeviceUID("airpods", for: wine)
        suite.expect(mixer.savedRoutes == ["Wine Game": "airpods"]
                     && mixer.apps[0].selectedOutputDeviceUID == "airpods"
                     && mixer.apps[0].effectiveOutputDeviceUID == "airpods"
                     && mixer.applied.last?.selectedOutputDeviceUID == "airpods",
                     "a named bare process applies its route by persistence identity, not its PID row key")
        suite.expect(mixer.appNeedsEngine(mixer.apps[0]) && mixer.rowMayBeTapped(mixer.apps[0]),
                     "an explicit AirPods choice is enforced at 100 percent even while AirPods are the default")
        mixer.setOutputDeviceUID(nil, for: mixer.apps[0])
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
        let callAppVolumeEnabled = Set<String>()
        let hiddenRowIDs = Set<String>()
        var savedOutputs: [String: String] = [:]
        let sessionRoutes: [String: String] = [:]
        let sessionVolumes: [String: Double] = [:]
    }

    struct NSRunningApplication {
        static var deviceHubRunning = false
        let processIdentifier: pid_t = -1
        let bundleIdentifier: String?
        let localizedName: String?
        init?(processIdentifier pid: pid_t) {
            switch pid {
            case 14271: (bundleIdentifier, localizedName) = ("com.valvesoftware.steam", "Steam")
            case 2836: (bundleIdentifier, localizedName) = ("com.apple.dt.Devices", "Device Hub")
            case 44794: (bundleIdentifier, localizedName) = ("com.example.gloomhaven", "Gloomhaven")
            default: return nil
            }
        }

        static func runningApplications(withBundleIdentifier id: String) -> [NSRunningApplication] {
            guard deviceHubRunning, id == "com.apple.dt.Devices",
                  let app = NSRunningApplication(processIdentifier: 2836) else { return [] }
            return [app]
        }
    }

    enum ResponsibleProcess {
        static func regularAppOwnerPid(of pid: pid_t) -> pid_t? {
            MixerRoutingSupport.regularAppOwnerPid(of: pid, responsiblePid: pid >= 60000 ? pid : 14271,
                isRegularApp: { NSRunningApplication(processIdentifier: $0) != nil }, parentPid: { _ in 0 })
        }
        static func displayName(pid: pid_t, fallback: String) -> String {
            NSRunningApplication(processIdentifier: pid)?.localizedName ?? fallback
        }
    }

    struct SimulatorAudioDevice {
        let ownerPid: pid_t
        let id: String
        let name: String

        struct Discovery {
            mutating func device(for pid: pid_t) -> SimulatorAudioDevice? {
                switch pid {
                case 60001, 60003:
                    return SimulatorAudioDevice(ownerPid: 61001, id: "simulator:phone", name: "iPhone")
                case 60002:
                    return SimulatorAudioDevice(ownerPid: 61002, id: "simulator:tablet", name: "iPad")
                case 60005:
                    return SimulatorAudioDevice(ownerPid: 61003, id: "simulator:phone", name: "iPhone")
                default:
                    return nil
                }
            }
        }
    }

    static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ pid: inout pid_t) -> Bool {
        let owners: [AudioObjectID: pid_t] = [
            101: 14271, 102: 2836, 103: 44794, 104: 20000,
            105: 60001, 106: 60002, 107: 60003, 108: 60004, 109: 60005,
        ]
        guard selector == kAudioProcessPropertyPID, let value = owners[object] else { return false }
        pid = value
        return true
    }
    static func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ running: inout UInt32) -> Bool {
        guard selector == kAudioProcessPropertyIsRunningOutput else { return false }
        running = 1
        return true
    }
    static func processBundleIdentifier(of object: AudioObjectID) -> String? { nil }
}
