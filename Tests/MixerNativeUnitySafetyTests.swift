// SPDX-License-Identifier: GPL-3.0-or-later
import CoreAudio
import Foundation

/// Production event/build-admission methods with inert IO boundaries and real
/// build/refresh generations. No real device or permission is changed.
enum MixerNativeUnitySafetyTests {
    typealias MixerApp = MixerUniversalRoutingContract.MixerApp
    final class Engine {}
    final class Host {
        typealias MixerApp = MixerNativeUnitySafetyTests.MixerApp
        typealias TapGainEngine = MixerNativeUnitySafetyTests.Admission
        var stopped = false, needsPermission = false
        var apps: [MixerApp] = []
        var engines: [String: Engine] = [:]
        var builds = MixerEngineBuilds()
        var refresh = MixerRefreshCoordinator()
        var refreshes = 0
        var reconciledEvidence: [Bool] = []
        var rerouted: [MixerApp] = []
        func refreshApps() { refreshes += 1 }
        func applyRouting(for app: MixerApp) { rerouted.append(app) }
        func reconcileEngines(with apps: [MixerApp]) { reconciledEvidence.append(contentsOf: apps.map(\.nativeOutputMatchesDefault)) }
    }
    final class Admission {
        final class Watch {
            var reads = 0
            var onRead: (() -> Void)?
            func waitForFirstRead() { reads += 1; onRead?() }
        }
        var levelWatch: Watch?
        var capturesOnlyTargetOutput = false
        var stops = 0
        func stop() { stops += 1 }
    }
    static func run(_ suite: TestSuite) {
        let app = MixerUniversalRoutingContract.row("memory", objects: [10], persistenceID: "memory")
        let host = Host(), engine = Engine()
        host.apps = [app]; host.engines[app.id] = engine
        let staleRead = host.refresh.begin()!
        host.nativeUnityRouteLost(engine: engine, objects: [10], targetUID: "airpods")
        suite.expect(host.apps[0].nativeOutputMatchesDefault == false && host.reconciledEvidence == [false],
                     "native match loss clears route evidence before reconciliation can discard and rebuild a unity engine")
        suite.expect(!host.refresh.finish(staleRead) && host.refreshes == 1,
                     "a HAL snapshot started before match loss cannot restore stale unity permission")
        for staleKind in 0..<3 {
            let stale = Host()
            stale.apps = [app]; stale.engines[app.id] = engine
            stale.nativeUnityRouteLost(engine: staleKind == 0 ? Engine() : engine,
                objects: staleKind == 1 ? [20] : [10], targetUID: staleKind == 2 ? "speakers" : "airpods")
            suite.expect(stale.apps[0].nativeOutputMatchesDefault && stale.refreshes == 0 && stale.reconciledEvidence.isEmpty,
                         "an obsolete engine, process list or target cannot invalidate a replacement's route evidence")
        }
        let skipped = Host()
        skipped.apps = [app]
        let token = skipped.builds.begin(app.id, configuration: .init(objects: app.audioObjects, outputDeviceUID: app.effectiveOutputDeviceUID!), volume: app.volume)!.token
        skipped.finishUnsafeUnityBuild(for: app, token: token)
        suite.expect(!skipped.apps[0].nativeOutputMatchesDefault && skipped.reconciledEvidence == [false]
                     && skipped.refreshes == 1 && !skipped.needsPermission && !skipped.builds.isCurrent(app.id, token: token),
                     "an unsafe preparation skips IO without a permission error or an immediate rebuild from stale evidence")
        let obsolete = Host()
        obsolete.apps = [app]
        let oldToken = obsolete.builds.begin(app.id, configuration: .init(objects: app.audioObjects, outputDeviceUID: app.effectiveOutputDeviceUID!), volume: app.volume)!.token
        obsolete.builds.invalidateAll()
        obsolete.finishUnsafeUnityBuild(for: app, token: oldToken)
        suite.expect(obsolete.apps[0].nativeOutputMatchesDefault && obsolete.refreshes == 0,
                     "a superseded build cannot suppress a newer unity session")
        let unsafe = Admission()
        var denied = 0
        let admitted = unsafe.admitUnityPreparation(true) { denied += 1 }
        suite.expect(!admitted && unsafe.stops == 1 && denied == 1,
                     "an unscoped unity preparation stops before aggregate IO and reports a route skip")
        let scoped = Admission()
        scoped.capturesOnlyTargetOutput = true
        var benignDenials = 0
        suite.expect(scoped.admitUnityPreparation(true) { benignDenials += 1 } && scoped.stops == 0 && benignDenials == 0,
                     "verified target capture admits remembered unity without a false route rejection")
        scoped.capturesOnlyTargetOutput = false
        suite.expect(!scoped.admitUnityPreparation(true, onUnsafe: nil) && scoped.stops == 1,
                     "a second admission rejects native routing that changed while a build completion was queued")
        let adjustment = Admission()
        suite.expect(adjustment.admitUnityPreparation(false) { benignDenials += 1 } && adjustment.stops == 0 && benignDenials == 0,
                     "nonunity gain or explicit routing keeps its deliberate processing authority")
        let starting = Admission(), watch = Admission.Watch()
        starting.levelWatch = watch
        watch.onRead = { [weak starting] in starting?.capturesOnlyTargetOutput = true }
        suite.expect(starting.admitUnityPreparation(true, onUnsafe: nil, waitForInitialRead: true)
                     && watch.reads == 1 && starting.stops == 0,
                     "cold unity admission waits for the asynchronous first native-scope result before rejecting it")
        starting.capturesOnlyTargetOutput = true
        let readsBeforeCompletion = watch.reads
        suite.expect(starting.admitUnityPreparation(true, onUnsafe: nil) && watch.reads == readsBeforeCompletion,
                     "main-thread completion admission never waits again on the consumed evidence semaphore")
        let changed = Host(), incoming = Admission()
        var captured = app; captured.volume = 0.6
        changed.apps = [app] // The current slider has returned to unity while the build ran.
        suite.expect(!changed.admitCompletedUnityBuild(incoming, for: captured) && incoming.stops == 1,
                     "a build started below100 cannot install an unscoped engine after the current slider resets to100")
        let adjusted = Host(), acceptable = Admission()
        var latest = app; latest.volume = 0.6
        adjusted.apps = [latest]
        suite.expect(adjusted.admitCompletedUnityBuild(acceptable, for: app) && acceptable.stops == 0,
                     "latest nonunity adjustment keeps its intentional authority even if a build started at100")
        let changedTarget = Host(), superseded = Admission()
        superseded.capturesOnlyTargetOutput = true
        var newRoute = app; newRoute.effectiveOutputDeviceUID = "speakers"
        changedTarget.apps = [newRoute]
        suite.expect(changedTarget.admitCompletedUnityBuild(superseded, for: app) && superseded.stops == 0,
                     "an old build for another target is left to normal install validation rather than misclassified as unsafe unity")
        let routeToken = changedTarget.builds.begin(app.id, configuration: .init(objects: app.audioObjects, outputDeviceUID: app.effectiveOutputDeviceUID!), volume: app.volume)!.token
        changedTarget.finishUnsafeUnityBuild(for: app, token: routeToken)
        suite.expect(changedTarget.rerouted == [newRoute] && changedTarget.apps[0].nativeOutputMatchesDefault
                     && changedTarget.refreshes == 0,
                     "a skipped old-target build releases its slot and immediately applies the user's latest route")
    }
}
