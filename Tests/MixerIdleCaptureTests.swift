// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// An adjusted app that stays open in silence must not keep the mixer
/// capturing (issue #3790). The decision method is the production one; the
/// engine below counts callbacks on a simulated clock, and no audio device is
/// opened.
enum MixerIdleCaptureTests {
    struct MixerApp {
        let id = "app"
        var isPlaying = true
    }

    final class GainEngine {
        var idleState: MixerRoutingSupport.EngineIdleState?
        var ioCallbacks: UInt64 = 0
        var isRunning = true
        var rearms = 0
        func rearm(onFailure: @escaping () -> Void) {
            rearms += 1
            isRunning = false
            // One callback can already be on its way while the device stops.
            ioCallbacks += 1
        }
    }

    final class Mixer {
        var engines: [String: GainEngine] = [:]
        var apps: [MixerApp] = []
        func discardEngine(for id: String) { engines.removeValue(forKey: id) }
        func reconcileEngines(with apps: [MixerApp]) {}
    }

    /// Follows the passes the mixer asks for, with the IO advancing between
    /// them for as long as it runs. Returns how many passes were needed.
    @discardableResult
    private static func settle(_ mixer: Mixer, _ engine: GainEngine, _ app: MixerApp, now: inout Double) -> Int {
        var passes = 0
        while passes < 50, let delay = mixer.restWhileSilent(engine, for: app, now: now) {
            passes += 1
            now += delay
            if engine.isRunning { engine.ioCallbacks += UInt64(delay * 94) }
        }
        return passes
    }

    static func run(_ suite: TestSuite) {
        silentApp(suite)
        playback(suite)
        shortSound(suite)
        schedule(suite)
        restart(suite)
    }

    private static func silentApp(_ suite: TestSuite) {
        let mixer = Mixer()
        let engine = GainEngine()
        var now = 100.0
        let passes = settle(mixer, engine, MixerApp(isPlaying: false), now: &now)
        suite.expect(engine.rearms == 1 && !engine.isRunning,
                     "an app left open in silence stops being captured, with a single restart")
        suite.expect(passes < 10 && now - 100 < 60,
                     "once the capture is at rest the mixer stops waking up for it")

        let waiting = GainEngine()
        waiting.isRunning = false
        settle(mixer, waiting, MixerApp(isPlaying: false), now: &now)
        suite.expect(waiting.rearms == 0, "a tap still waiting for its first sound is left alone")
    }

    private static func playback(_ suite: TestSuite) {
        let mixer = Mixer()
        let engine = GainEngine()
        suite.expect(mixer.restWhileSilent(engine, for: MixerApp(), now: 0) == nil && engine.idleState == nil,
                     "a playing app is never timed as silent")
        _ = mixer.restWhileSilent(engine, for: MixerApp(isPlaying: false), now: 0)
        engine.ioCallbacks = 900
        _ = mixer.restWhileSilent(engine, for: MixerApp(), now: 10)
        engine.ioCallbacks = 1_900
        _ = mixer.restWhileSilent(engine, for: MixerApp(isPlaying: false), now: 20)
        suite.expect(engine.rearms == 0, "a pause shorter than the window keeps the capture running, and the next starts over")
    }

    private static func shortSound(_ suite: TestSuite) {
        let mixer = Mixer()
        let engine = GainEngine()
        var now = 0.0
        settle(mixer, engine, MixerApp(isPlaying: false), now: &now)
        suite.expect(!MixerRoutingSupport.engineLeftRest(engine.idleState, cycles: engine.ioCallbacks),
                     "an engine at rest asks for no reconcile pass")
        engine.isRunning = true
        engine.ioCallbacks += 3
        suite.expect(MixerRoutingSupport.engineLeftRest(engine.idleState, cycles: engine.ioCallbacks),
                     "a sound too short to be seen playing is noticed by the callbacks it caused")
        now += 500
        suite.expect(mixer.restWhileSilent(engine, for: MixerApp(isPlaying: false), now: now)
                        == MixerRoutingSupport.engineIdleWindow && engine.rearms == 1,
                     "that sound gets a full window before the capture is stopped again")
        settle(mixer, engine, MixerApp(isPlaying: false), now: &now)
        suite.expect(engine.rearms == 2 && !engine.isRunning, "and the capture does stop again")
    }

    private static func schedule(_ suite: TestSuite) {
        var schedule = MixerReconcileSchedule()
        suite.expect(schedule.request(115), "the first pass asked for sets a timer")
        suite.expect(schedule.request(101.5), "a stall check is not held back by a silent app's longer wait")
        suite.expect(!schedule.request(110), "a later pass is left to the earlier one, which looks at every engine")
        suite.expect(schedule.fire(101.5), "the earliest pass runs")
        suite.expect(!schedule.fire(115), "the timer it replaced does nothing")
        suite.expect(schedule.request(120), "after a pass the next one can be asked for")
    }

    private static func restart(_ suite: TestSuite) {
        let io = MixerTapIO()
        var calls: [String] = []
        suite.expect(!io.beginCallback() && io.callbacks == 1, "a first start has nothing old to forget")
        io.rearm(stop: { calls.append("stop") }, start: { calls.append("start"); return true },
                 onFailure: { calls.append("failure") })
        io.finish()
        suite.expect(calls == ["stop", "start"], "resting stops the device and leaves it waiting again")
        suite.expect(io.beginCallback() && !io.beginCallback() && io.callbacks == 3,
                     "only the first callback after the silence starts clean")

        calls = []
        io.rearm(stop: { calls.append("stop") }, start: { calls.append("start"); return false },
                 onFailure: { calls.append("failure") })
        io.finish()
        suite.expect(calls == ["stop", "start", "failure"], "a device that will not start again is reported")

        calls = []
        io.rearm(stop: { calls.append("stop") },
                 start: { calls.append("start"); io.markStopped(); return true },
                 onFailure: { calls.append("failure") })
        io.finish()
        suite.expect(calls == ["stop", "start", "stop"],
                     "an engine stopped while its device was starting does not stay running")

        calls = []
        io.rearm(stop: { calls.append("stop") }, start: { calls.append("start"); return true },
                 onFailure: { calls.append("failure") })
        io.finish()
        suite.expect(calls.isEmpty, "a stopped engine is never started again")
    }
}
