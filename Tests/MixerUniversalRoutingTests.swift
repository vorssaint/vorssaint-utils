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
        var savedRoutes: [String: String] = [:]
        var volumes: [String: Double] {
            get { Preferences.standard.savedLevels }
            set { Preferences.standard.savedLevels = newValue }
        }
        var lastAudibleVolume: [String: Double] = [:]
        var volumeCeiling: Double = 2
        static var allowBoost = true
        static var currentVolumeCeiling: Double { allowBoost ? 2 : 1 }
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
        var keepsUnityTap = false
        func applyRouting(for app: MixerApp, keepingUnityTap: Bool = true) {
            applied.append(app)
            keepsUnityTap = keepingUnityTap
        }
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
    }

    // With the boost switched off (#4308) a slider, a typed percent or an
    // older boosted level all stop at 100%; with it on the boost stays.
    private static func boostCeiling(_ suite: TestSuite) {
        let mixer = Mixer()
        mixer.volumes = [:]
        defer { mixer.volumes = [:] }
        let id = "com.example.Player"
        mixer.apps = [row(id, persistenceID: id)]
        mixer.setVolume(1.6, for: mixer.apps[0])
        suite.expect(mixer.apps[0].volume == 1.6 && mixer.volumes[id] == 1.6,
                     "with the boost allowed a slider goes above 100%")
        mixer.volumeCeiling = 1
        mixer.setVolume(1.6, for: mixer.apps[0])
        suite.expect(mixer.apps[0].volume == 1 && mixer.volumes[id] == nil,
                     "with the boost off a level above 100% plays and saves as 100%")
        mixer.setVolume(0.4, for: mixer.apps[0])
        suite.expect(mixer.apps[0].volume == 0.4 && mixer.volumes[id] == 0.4,
                     "with the boost off a level below 100% is unchanged")

        // A closed player keeps its saved boost while another app is adjusted.
        let player = "com.example.Music"
        mixer.volumes = [player: 1.6]
        mixer.setVolume(0.5, for: mixer.apps[0])
        suite.expect(mixer.volumes[player] == 1.6 && mixer.volumes[id] == 0.5,
                     "with the boost off, adjusting one app keeps a closed app's saved boost")

        // A player opened under the cap plays at 100% and gets its boost back
        // as soon as the boost is turned on again.
        Mixer.allowBoost = false
        defer { Mixer.allowBoost = true }
        mixer.syncVolumeCeiling()
        mixer.apps = [row(player, persistenceID: player)]
        suite.expect(mixer.applyingCurrentVolumes(to: mixer.apps)[0].volume == 1 && mixer.volumes[player] == 1.6,
                     "an app opened while the boost is off plays at 100% and keeps its saved level")
        Mixer.allowBoost = true
        mixer.syncVolumeCeiling()
        suite.expect(mixer.volumeCeiling == 2 && mixer.apps[0].volume == 1.6
                     && mixer.applied.last?.volume == 1.6 && mixer.volumes[player] == 1.6,
                     "turning the boost back on restores the saved level of an app that is open")
        Mixer.allowBoost = false
        mixer.syncVolumeCeiling()
        suite.expect(mixer.apps[0].volume == 1 && mixer.applied.last?.volume == 1 && mixer.volumes[player] == 1.6,
                     "turning the boost off caps an open app without changing its saved level")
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
            return Mixer.processRows(for: objects, request: request,
                                     availableUIDs: ["speakers", "airpods"], defaultUID: "speakers")
                .first { $0.id == id }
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

        suite.expect(other([101, 105, 106], silent: [105, 106]) == nil
                     && other([101, 105, 106], silent: [105, 106], volume: 1) == nil,
                     "silent clients with nothing saved add no row")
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

    static func run(_ suite: TestSuite) {
        Preferences.standard.values = [:]
        Preferences.standard.arrays = [:]
        distinctProcessVolumes(suite)
        boostCeiling(suite)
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
        mixer.setVolume(0.6, for: wine)
        mixer.setVolume(1, for: mixer.apps[0])
        suite.expect(mixer.keepsUnityTap && mixer.volumes.isEmpty,
                     "crossing unity retains the playing tap without persisting an adjustment")
        mixer.resetVolume(for: mixer.apps[0])
        suite.expect(!mixer.keepsUnityTap && !mixer.appNeedsEngine(mixer.apps[0]),
                     "an explicit reset at unity restores passthrough")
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
        suite.expect(!mixer.keepsUnityTap && !mixer.appNeedsEngine(mixer.apps[0]),
                     "returning to the default device at unity releases an unnecessary tap")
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
