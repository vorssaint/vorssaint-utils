// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreGraphics

enum AutoClickerContractTests {
    static func run(_ suite: TestSuite) {
        suite.run("autoclicker-buttons") {
            suite.expect(AutoClickerButton.allCases.count == 3, "3 buttons")
            suite.expect(AutoClickerButton.left.buttonNumber == 0, "left button 0")
            suite.expect(AutoClickerButton.right.buttonNumber == 1, "right button 1")
            suite.expect(AutoClickerButton.middle.buttonNumber == 2, "middle button 2")
            suite.expect(AutoClickerButton.left.cgMouseButton == .left, "left cgMouseButton")
            suite.expect(AutoClickerButton.right.cgMouseButton == .right, "right cgMouseButton")
            suite.expect(AutoClickerButton.middle.cgMouseButton == .center, "middle cgMouseButton")
            suite.expect(AutoClickerButton.left.cgEventTypeDown == .leftMouseDown, "left down")
            suite.expect(AutoClickerButton.right.cgEventTypeDown == .rightMouseDown, "right down")
            suite.expect(AutoClickerButton.middle.cgEventTypeDown == .otherMouseDown, "middle down")
            suite.expect(AutoClickerButton.left.cgEventTypeUp == .leftMouseUp, "left up")
            suite.expect(AutoClickerButton.right.cgEventTypeUp == .rightMouseUp, "right up")
            suite.expect(AutoClickerButton.middle.cgEventTypeUp == .otherMouseUp, "middle up")
        }

        suite.run("autoclicker-modes-and-models") {
            suite.expect(AutoClickerMode.allCases == [.single, .macro], "2 modes")
            suite.expect(AutoClickerTargetMode.allCases == [.cursor, .fixedPoint], "2 target modes")

            let clampedStep = AutoClickerMacroStep(
                x: 320,
                y: 480,
                button: .right,
                delayAfterMs: 2,
                clickCount: 5
            )
            suite.expect(clampedStep.delayAfterMs == 10, "delay clamped to >= 10ms")
            suite.expect(clampedStep.clickCount == 2, "clickCount clamped to 1...2")

            let maxDelayStep = AutoClickerMacroStep(
                x: 10,
                y: 20,
                button: .left,
                delayAfterMs: Int.max,
                clickCount: 0
            )
            suite.expect(maxDelayStep.delayAfterMs == AutoClickerCoordinates.maxDelayMs, "delay clamped to <= maxDelayMs")
            suite.expect(maxDelayStep.clickCount == 1, "clickCount clamped to >= 1")

            let macro = AutoClickerMacro(
                name: "Farm Loop",
                steps: [
                    AutoClickerMacroStep(x: 100, y: 200, button: .left, delayAfterMs: 150, clickCount: 1),
                    clampedStep,
                ],
                repeatCount: -3
            )
            suite.expect(macro.repeatCount == 0, "repeatCount clamped to >= 0")

            let encoded = AutoClickerMacroStore.encode([macro])
            suite.expect(!encoded.isEmpty, "encoded JSON not empty")
            let decoded = AutoClickerMacroStore.decode(encoded)
            suite.expect(decoded == [macro], "round-trip macro encoding")
            suite.expect(AutoClickerMacroStore.decode("").isEmpty, "empty string decodes to empty")
            suite.expect(AutoClickerMacroStore.decode("not-json").isEmpty, "invalid JSON decodes to empty")
        }

        suite.run("autoclicker-decoded-validation-and-delay-bounds") {
            // Bounded delay conversion from seconds must never trap on extreme or non-finite values.
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: Double.greatestFiniteMagnitude) == AutoClickerCoordinates.maxDelayMs,
                "greatestFiniteMagnitude clamps to maxDelayMs without trapping"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: 1e20) == AutoClickerCoordinates.maxDelayMs,
                "large finite seconds clamps to maxDelayMs"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: .infinity) == AutoClickerCoordinates.maxDelayMs,
                "+infinity clamps to maxDelayMs"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: -.infinity) == AutoClickerCoordinates.minDelayMs,
                "-infinity clamps to minDelayMs"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: .nan) == AutoClickerCoordinates.minDelayMs,
                "NaN clamps to minDelayMs"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: -5.0) == AutoClickerCoordinates.minDelayMs,
                "negative seconds clamps to minDelayMs"
            )
            suite.expect(
                AutoClickerCoordinates.clampedDelayMs(fromSeconds: 0.25) == 250,
                "normal seconds converts accurately"
            )

            // Coordinate formatting helper must never trap on extreme or non-finite values.
            suite.expect(AutoClickerCoordinates.roundedCoordinateInt(.nan) == 0, "NaN coordinate sanitizes to 0")
            suite.expect(AutoClickerCoordinates.roundedCoordinateInt(.infinity) == 0, "Inf coordinate sanitizes to 0")
            suite.expect(
                AutoClickerCoordinates.roundedCoordinateInt(Double.greatestFiniteMagnitude) == Int(AutoClickerCoordinates.maxCoordinate),
                "huge finite coordinate clamps safely"
            )

            // Decoded steps must clamp delayAfterMs, clickCount, and repeatCount.
            let stepID = UUID()
            let macroID = UUID()
            let clampedJSON = """
            [
              {
                "id": "\(macroID.uuidString)",
                "name": "Restored",
                "repeatCount": -9,
                "steps": [
                  {
                    "id": "\(stepID.uuidString)",
                    "x": 150.5,
                    "y": 240.25,
                    "button": "left",
                    "delayAfterMs": -100,
                    "clickCount": 0
                  },
                  {
                    "id": "\(UUID().uuidString)",
                    "x": 300.0,
                    "y": 400.0,
                    "button": "right",
                    "delayAfterMs": 99999999,
                    "clickCount": 9
                  }
                ]
              }
            ]
            """
            let restored = AutoClickerMacroStore.decode(clampedJSON)
            suite.expect(restored.count == 1, "restored macro decodes")
            suite.expect(restored.first?.repeatCount == 0, "decoded repeatCount clamped to >= 0")
            suite.expect(restored.first?.steps.count == 2, "restored steps count")
            suite.expect(restored.first?.steps[0].delayAfterMs == AutoClickerCoordinates.minDelayMs, "decoded low delay clamped")
            suite.expect(restored.first?.steps[0].clickCount == 1, "decoded low clickCount clamped")
            suite.expect(restored.first?.steps[1].delayAfterMs == AutoClickerCoordinates.maxDelayMs, "decoded high delay clamped")
            suite.expect(restored.first?.steps[1].clickCount == 2, "decoded high clickCount clamped")

            // Decoded steps with out-of-bounds coordinates must be rejected without dropping other valid macros.
            let validMacroID = UUID()
            let mixedMacrosJSON = """
            [
              {
                "id": "\(validMacroID.uuidString)",
                "name": "Valid",
                "repeatCount": 2,
                "steps": [
                  {
                    "id": "\(UUID().uuidString)",
                    "x": 120.0,
                    "y": 240.0,
                    "button": "left",
                    "delayAfterMs": 100,
                    "clickCount": 1
                  }
                ]
              },
              {
                "id": "\(UUID().uuidString)",
                "name": "Corrupted",
                "repeatCount": 1,
                "steps": [
                  {
                    "id": "\(UUID().uuidString)",
                    "x": 1e20,
                    "y": 200.0,
                    "button": "left",
                    "delayAfterMs": 100,
                    "clickCount": 1
                  }
                ]
              }
            ]
            """
            let decodedMixed = AutoClickerMacroStore.decode(mixedMacrosJSON)
            suite.expect(decodedMixed.count == 1, "corrupted macro is dropped while valid macro is preserved")
            suite.expect(decodedMixed.first?.id == validMacroID, "preserved macro matches valid macro ID")
        }

        suite.run("autoclicker-coordinates") {
            let maxY: CGFloat = 1080
            let cg = AutoClickerCoordinates.cgPoint(fromAppKitPoint: CGPoint(x: 250, y: 880), primaryScreenMaxY: maxY)
            suite.expect(cg.x == 250 && cg.y == 200, "AppKit to CGPoint flips Y around primaryScreenMaxY")
            let appKit = AutoClickerCoordinates.appKitPoint(fromCGPoint: cg, primaryScreenMaxY: maxY)
            suite.expect(appKit.x == 250 && appKit.y == 880, "CGPoint to AppKit round-trips")
            suite.expect(AutoClickerCoordinates.clampedDelayMs(0) == 10, "delay min 10")
            suite.expect(AutoClickerCoordinates.clampedDelayMs(250) == 250, "delay preserves >= 10")
            suite.expect(AutoClickerCoordinates.clampedDelayMs(Int.max) == AutoClickerCoordinates.maxDelayMs, "delay max clamped")
        }

        suite.run("autoclicker-session-gating-and-cleanup") {
            let onConsoleKey = kCGSessionOnConsoleKey as String
            suite.expect(
                AutoClickerSessionState.isSessionActive(sessionDictionary: [onConsoleKey: true, "CGSSessionScreenIsLocked": false]),
                "active unlocked session allowed"
            )
            suite.expect(
                !AutoClickerSessionState.isSessionActive(sessionDictionary: [onConsoleKey: false, "CGSSessionScreenIsLocked": false]),
                "switched-away session blocked"
            )
            suite.expect(
                !AutoClickerSessionState.isSessionActive(sessionDictionary: [onConsoleKey: true, "CGSSessionScreenIsLocked": true]),
                "locked session blocked"
            )
            suite.expect(
                !AutoClickerSessionState.isSessionActive(sessionDictionary: nil, consoleActive: false, screenLocked: false),
                "consoleActive false blocked"
            )
            suite.expect(
                !AutoClickerSessionState.isSessionActive(sessionDictionary: nil, consoleActive: true, screenLocked: true),
                "screenLocked true blocked"
            )

            // Runner refuses to start when session is inactive.
            let stateLock = NSLock()
            var isSessionActive = false
            var postedClicks = 0
            let runner = AutoClickerRunner(
                workerQueue: DispatchQueue(label: "com.vorssaint.autoclicker.test.session", qos: .userInteractive),
                stateQueue: .main,
                sessionActive: { stateLock.withLock { isSessionActive } },
                clickExecutor: { _, _, _, _ in
                    stateLock.withLock { postedClicks += 1 }
                    return true
                }
            )

            let startedWhileInactive = runner.startSingle(
                intervalMs: 10,
                button: .left,
                repeatLimit: 0,
                targetMode: .fixedPoint,
                fixedPoint: CGPoint(x: 100, y: 100)
            )
            suite.expect(!startedWhileInactive, "single clicker does not start when session is inactive")
            suite.expect(!runner.isRunning, "runner remains stopped when start rejected")

            let macroStep = AutoClickerMacroStep(x: 120, y: 140, button: .left, delayAfterMs: 500, clickCount: 1)
            let macroStartedWhileInactive = runner.startMacro(steps: [macroStep], repeatCount: 0)
            suite.expect(!macroStartedWhileInactive, "macro runner does not start when session is inactive")

            // Start macro in active session, then lock/switch session and verify it stops and never resumes on unlock.
            stateLock.withLock { isSessionActive = true }
            let startedMacro = runner.startMacro(steps: [macroStep], repeatCount: 0)
            suite.expect(startedMacro, "macro starts in active session")
            usleep(40_000)

            stateLock.withLock { isSessionActive = false }
            runner.handleSessionInterruption()
            let countAtLock = stateLock.withLock { postedClicks }
            suite.expect(!runner.isRunning, "macro stops on session lock/change")

            // Unlock session — runner must NOT resume clicking on its own.
            stateLock.withLock { isSessionActive = true }
            usleep(80_000)
            let countAfterUnlock = stateLock.withLock { postedClicks }
            suite.expect(countAfterUnlock == countAtLock, "unlocking session does not resume clicking")
            suite.expect(!runner.isRunning, "runner stays stopped after unlock")

            // Starting a fresh run immediately after stopping clears pending work and is not killed by stale teardown.
            let secondStart = runner.startSingle(
                intervalMs: 10,
                button: .left,
                repeatLimit: 2,
                targetMode: .fixedPoint,
                fixedPoint: CGPoint(x: 200, y: 200)
            )
            suite.expect(secondStart, "new run starts cleanly after prior interruption")
            usleep(80_000)
            let countAfterSecondRun = stateLock.withLock { postedClicks }
            suite.expect(countAfterSecondRun == countAfterUnlock + 2, "new run completes its exact click count without interference")
            suite.expect(!runner.isRunning, "runner stops after reaching repeat limit")
        }

        suite.run("autoclicker-single-click-limit-while-main-thread-delayed") {
            let countLock = NSLock()
            var postedClicks = 0
            var observedStates: [AutoClickerRunner.State] = []

            let runner = AutoClickerRunner(
                workerQueue: DispatchQueue(label: "com.vorssaint.autoclicker.test.limit", qos: .userInteractive),
                stateQueue: .main,
                sessionActive: { true },
                clickExecutor: { _, _, _, _ in
                    countLock.withLock { postedClicks += 1 }
                    return true
                },
                onStateChange: { state in
                    observedStates.append(state)
                }
            )

            let started = runner.startSingle(
                intervalMs: 10,
                button: .left,
                repeatLimit: 1,
                targetMode: .fixedPoint,
                fixedPoint: CGPoint(x: 100, y: 150)
            )
            suite.expect(started, "one-click run starts")

            // Delay the main thread far longer than the 10ms interval so main-queue updates cannot run.
            usleep(120_000)

            let clicksWhileMainDelayed = countLock.withLock { postedClicks }
            suite.expect(clicksWhileMainDelayed == 1, "worker enforces repeatLimit == 1 while main thread is delayed (got \(clicksWhileMainDelayed))")
            suite.expect(!runner.isRunning, "runner already stopped on worker before main thread resumes")

            // Let main queue drain and confirm no extra clicks occur and final UI state is stopped with 1 click.
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let finalClicks = countLock.withLock { postedClicks }
            suite.expect(finalClicks == 1, "total posted clicks remains 1 after main thread drains")
            suite.expect(observedStates.last?.isRunning == false, "final published state is stopped")
            suite.expect(observedStates.last?.clickCount == 1, "final published clickCount is 1")
        }

        suite.run("autoclicker-failed-click-handling") {
            // 1. One-click single run where clickExecutor fails must finish with clickCount == 0.
            var singleStates: [AutoClickerRunner.State] = []
            let attemptLock = NSLock()
            var singleAttempts = 0
            let singleRunner = AutoClickerRunner(
                workerQueue: DispatchQueue(label: "com.vorssaint.autoclicker.test.fail.single", qos: .userInteractive),
                stateQueue: .main,
                sessionActive: { true },
                clickExecutor: { _, _, _, _ in
                    attemptLock.withLock { singleAttempts += 1 }
                    return false
                },
                onStateChange: { state in
                    singleStates.append(state)
                }
            )

            let startedSingle = singleRunner.startSingle(
                intervalMs: 10,
                button: .left,
                repeatLimit: 1,
                targetMode: .fixedPoint,
                fixedPoint: CGPoint(x: 100, y: 100)
            )
            suite.expect(startedSingle, "one-click run starts before failing click")
            usleep(60_000)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            suite.expect(!singleRunner.isRunning, "single runner stops when click fails")
            suite.expect(attemptLock.withLock { singleAttempts } == 1, "single runner attempts failed click once")
            suite.expect(singleStates.last?.isRunning == false, "single failed run ends stopped")
            suite.expect(singleStates.last?.clickCount == 0, "failed one-click run does not count click as completed")

            // 2. Multi-click single run stops immediately on failed click and preserves only prior completed clicks.
            var multiStates: [AutoClickerRunner.State] = []
            var multiAttempts = 0
            let multiRunner = AutoClickerRunner(
                workerQueue: DispatchQueue(label: "com.vorssaint.autoclicker.test.fail.multi", qos: .userInteractive),
                stateQueue: .main,
                sessionActive: { true },
                clickExecutor: { _, _, _, _ in
                    let attempt = attemptLock.withLock { () -> Int in
                        multiAttempts += 1
                        return multiAttempts
                    }
                    return attempt == 1
                },
                onStateChange: { state in
                    multiStates.append(state)
                }
            )
            let startedMulti = multiRunner.startSingle(
                intervalMs: 10,
                button: .left,
                repeatLimit: 3,
                targetMode: .fixedPoint,
                fixedPoint: CGPoint(x: 100, y: 100)
            )
            suite.expect(startedMulti, "multi-click run starts")
            usleep(80_000)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            suite.expect(!multiRunner.isRunning, "multi-click runner stops after failed click")
            suite.expect(attemptLock.withLock { multiAttempts } == 2, "multi-click runner does not continue past failed click")
            suite.expect(multiStates.last?.clickCount == 1, "multi-click runner reports only completed click count")

            // 3. Macro run stops on a failed step and does not execute subsequent steps.
            var macroStates: [AutoClickerRunner.State] = []
            var executedPoints: [CGPoint] = []
            let macroRunner = AutoClickerRunner(
                workerQueue: DispatchQueue(label: "com.vorssaint.autoclicker.test.fail.macro", qos: .userInteractive),
                stateQueue: .main,
                sessionActive: { true },
                clickExecutor: { point, _, _, _ in
                    attemptLock.withLock { executedPoints.append(point) }
                    return point.x == 10
                },
                onStateChange: { state in
                    macroStates.append(state)
                }
            )
            let steps = [
                AutoClickerMacroStep(x: 10, y: 20, button: .left, delayAfterMs: 10, clickCount: 1),
                AutoClickerMacroStep(x: 30, y: 40, button: .left, delayAfterMs: 10, clickCount: 1),
                AutoClickerMacroStep(x: 50, y: 60, button: .left, delayAfterMs: 10, clickCount: 1),
            ]
            let startedMacro = macroRunner.startMacro(steps: steps, repeatCount: 1)
            suite.expect(startedMacro, "macro starts")
            usleep(100_000)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let points = attemptLock.withLock { executedPoints }
            suite.expect(!macroRunner.isRunning, "macro stops immediately on failed step")
            suite.expect(points.count == 2, "macro stops at step 2 and never runs step 3 (ran \(points.count))")
            suite.expect(macroStates.last?.isRunning == false, "macro final state is stopped")
            suite.expect(macroStates.last?.clickCount == 1, "macro counts only the completed step")
            suite.expect(macroStates.last?.currentMacroStepIndex == nil, "macro clears step index on failure stop")
        }

        suite.run("autoclicker-service-and-ui-contracts") {
            let serviceSource = (try? String(
                contentsOfFile: "Sources/Vorssaint/Services/AutoClicker/AutoClickerService.swift",
                encoding: .utf8
            )) ?? ""
            suite.expect(serviceSource.contains("SessionActivity.shared.onChange"), "service observes SessionActivity changes")
            suite.expect(serviceSource.contains("com.apple.screenIsLocked"), "service observes screen lock")
            suite.expect(serviceSource.contains("com.apple.screenIsUnlocked"), "service observes screen unlock")
            suite.expect(serviceSource.contains("sessionDidResignActiveNotification"), "service observes session resign")
            suite.expect(serviceSource.contains("isSessionActiveForStart()"), "service checks CGSession state at start")
            suite.expect(serviceSource.contains("isSessionActiveForClicking()"), "service gates runner on active session")

            let cardSource = (try? String(
                contentsOfFile: "Sources/Vorssaint/UI/Settings/AutoClickerCard.swift",
                encoding: .utf8
            )) ?? ""
            suite.expect(
                cardSource.contains("AutoClickerCoordinates.clampedDelayMs(fromSeconds: newSeconds)"),
                "AutoClickerCard bounds delay seconds before Int conversion"
            )
        }

        suite.run("autoclicker-feature-catalog") {
            suite.expect(AppFeature.autoClicker.group == .mouseKeyboard, "group is mouseKeyboard")
            suite.expect(AppFeature.autoClicker.permissions == [.accessibility], "permission is accessibility")
            suite.expect(AppFeature.autoClicker.enabledKeys == [DefaultsKey.autoClickerEnabled], "enabledKeys")
            suite.expect(AppFeature.autoClicker.symbolName == "cursorarrow.click.2", "symbolName")
            suite.expect(!AppFeature.autoClicker.installedByDefault, "installedByDefault is false (opt-in)")
        }

        suite.run("autoclicker-shortcut-role") {
            let role = GlobalShortcutRole.autoClicker
            suite.expect(role.storageKey == DefaultsKey.autoClickerShortcut, "storageKey")
            suite.expect(role.supportsClearing, "supportsClearing")
            suite.expect(role.requiredEnableKeys == [DefaultsKey.autoClickerEnabled], "requiredEnableKeys")
            suite.expect(role.feature == .autoClicker, "feature")
        }

        suite.run("autoclicker-defaults") {
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerEnabled] as? Bool == false, "default enabled false")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerButton] as? String == "left", "default button left")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerIntervalMs] as? Int == 100, "default interval 100")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerRepeatLimit] as? Int == 0, "default repeat limit 0")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerMode] as? String == "single", "default mode single")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerTargetMode] as? String == "cursor", "default target mode cursor")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerTargetX] as? Double == 0.0, "default targetX 0.0")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerTargetY] as? Double == 0.0, "default targetY 0.0")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerMacros] as? String == "", "default macros empty")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.autoClickerSelectedMacroId] as? String == "", "default selectedMacroId empty")
        }

        suite.run("autoclicker-strings") {
            for lang in AppLanguage.allCases {
                let strings = FeatureStrings.autoClicker(lang)
                suite.expect(!strings.title.isEmpty, "\(lang) title not empty")
                suite.expect(!strings.modeSingle.isEmpty, "\(lang) modeSingle not empty")
                suite.expect(!strings.modeMacro.isEmpty, "\(lang) modeMacro not empty")
                suite.expect(!strings.targetCursor.isEmpty, "\(lang) targetCursor not empty")
                suite.expect(!strings.targetFixedPoint.isEmpty, "\(lang) targetFixedPoint not empty")
                suite.expect(!strings.pickLocationAction.isEmpty, "\(lang) pickLocationAction not empty")
                suite.expect(!strings.macroRecordStepsAction.isEmpty, "\(lang) macroRecordStepsAction not empty")
                suite.expect(!strings.buttonLeft.isEmpty, "\(lang) buttonLeft not empty")
                suite.expect(!strings.buttonRight.isEmpty, "\(lang) buttonRight not empty")
                suite.expect(!strings.buttonMiddle.isEmpty, "\(lang) buttonMiddle not empty")
                suite.expect(!strings.startAction.isEmpty, "\(lang) startAction not empty")
                suite.expect(!strings.stopAction.isEmpty, "\(lang) stopAction not empty")
                suite.expect(!strings.emergencyStopHint.isEmpty, "\(lang) emergencyStopHint not empty")
            }
        }
    }
}
