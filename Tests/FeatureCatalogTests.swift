// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum FeatureCatalogTests {
    private final class InstallerFileManager: FileManager, @unchecked Sendable {
        let localApplications: URL
        var userApplications: URL?

        init(root: URL) {
            localApplications = root.appendingPathComponent("System/Applications", isDirectory: true)
            userApplications = root.appendingPathComponent("Home/Applications", isDirectory: true)
            super.init()
        }

        override func urls(for directory: SearchPathDirectory, in domain: SearchPathDomainMask) -> [URL] {
            guard directory == .applicationDirectory else { return [] }
            if domain == .localDomainMask { return [localApplications] }
            return userApplications.map { [$0] } ?? []
        }
    }

    static func run(_ suite: TestSuite) {
        func expectFormat(_ format: String, _ expected: [String], _ label: String,
                          file: StaticString = #filePath, line: UInt = #line) {
            let actual = TestFormat.parse(format)?.conversions ?? ["invalid format"]
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        func near(_ actual: Double?, _ expected: Double, tolerance: Double = 0.001) -> Bool {
            guard let actual else { return false }
            return abs(actual - expected) <= tolerance
        }
        // MARK: Cleaning-mode unlock gesture

        let escapeKeyCode: Int64 = 53

        // Five deliberate Escape taps unlock, on the fifth.
        var taps = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        var tapUnlock = false
        for (i, t) in [0.0, 0.3, 0.6, 0.9, 1.2].enumerated() {
            tapUnlock = taps.registerKeyDown(code: escapeKeyCode, time: t, isRepeat: false)
            if i < 4 { suite.expect(!tapUnlock, "no unlock before the fifth tap (\(i + 1))") }
        }
        suite.expect(tapUnlock, "five Escape taps unlock")
        suite.expect(taps.progress == 5, "progress reaches the threshold")

        // Wiping other keys cannot make progress toward unlock.
        var wipe = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        var wipeUnlock = false
        for (i, code) in [Int64(10), 11, 12, 13, 14, 15, 16, 17].enumerated() {
            if wipe.registerKeyDown(code: code, time: Double(i) * 0.1, isRepeat: false) { wipeUnlock = true }
        }
        suite.expect(!wipeUnlock, "wiping other keys never unlocks")
        suite.expect(wipe.progress == 0, "other keys make no unlock progress")

        // A different key mid-streak resets the count completely.
        var streak = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        _ = streak.registerKeyDown(code: escapeKeyCode, time: 0.0, isRepeat: false)
        _ = streak.registerKeyDown(code: escapeKeyCode, time: 0.2, isRepeat: false)
        _ = streak.registerKeyDown(code: escapeKeyCode, time: 0.4, isRepeat: false)
        _ = streak.registerKeyDown(code: 8, time: 0.6, isRepeat: false)
        suite.expect(streak.progress == 0, "a different key mid-streak clears progress")

        // Auto-repeat (holding Escape) is ignored, so resting on it can't unlock.
        var held = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        var heldUnlock = false
        for i in 0..<10 {
            if held.registerKeyDown(code: escapeKeyCode, time: Double(i) * 0.1, isRepeat: true) { heldUnlock = true }
        }
        suite.expect(!heldUnlock, "auto-repeat never unlocks")
        suite.expect(held.progress == 0, "auto-repeat does not advance progress")

        // A pause longer than the window restarts the count.
        var paused = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        _ = paused.registerKeyDown(code: escapeKeyCode, time: 0.0, isRepeat: false)
        _ = paused.registerKeyDown(code: escapeKeyCode, time: 0.5, isRepeat: false)
        suite.expect(paused.progress == 2, "presses within the window accumulate")
        _ = paused.registerKeyDown(code: escapeKeyCode, time: 10.0, isRepeat: false)
        suite.expect(paused.progress == 1, "a pause beyond the window restarts the count")

        // reset() clears everything.
        var cleared = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 2.0)
        _ = cleared.registerKeyDown(code: escapeKeyCode, time: 0.0, isRepeat: false)
        _ = cleared.registerKeyDown(code: escapeKeyCode, time: 0.2, isRepeat: false)
        suite.expect(cleared.progress == 2, "progress accumulates before reset")
        cleared.reset()
        suite.expect(cleared.progress == 0, "reset clears progress")
        let afterReset2 = cleared.registerKeyDown(code: escapeKeyCode, time: 0.4, isRepeat: false)
        suite.expect(!afterReset2 && cleared.progress == 1, "after reset Escape starts fresh at 1")

        // Modifiers are the keys nearest Escape, so a cloth reaches them first.
        // They arrive as flags-changed events, which the tap feeds here too, and
        // one physical press reports twice — once down, once up. Both are resets.
        var smeared = CleaningUnlockCounter(requiredKeyCode: escapeKeyCode, threshold: 5, pressWindow: 6.0)
        let leftShiftKeyCode: Int64 = 56
        var smearedUnlock = false
        for t in [0.0, 0.5, 1.0, 1.5] {
            if smeared.registerKeyDown(code: escapeKeyCode, time: t, isRepeat: false) { smearedUnlock = true }
        }
        suite.expect(smeared.progress == 4, "four Escapes stop one short of the threshold")
        _ = smeared.registerKeyDown(code: leftShiftKeyCode, time: 2.0, isRepeat: false)
        suite.expect(smeared.progress == 0, "a modifier going down clears the Escape count")
        _ = smeared.registerKeyDown(code: leftShiftKeyCode, time: 2.1, isRepeat: false)
        suite.expect(smeared.progress == 0, "the modifier's release resets again, idempotently")
        if smeared.registerKeyDown(code: escapeKeyCode, time: 2.5, isRepeat: false) { smearedUnlock = true }
        suite.expect(!smearedUnlock && smeared.progress == 1,
               "four Escapes with a modifier in between never unlock; the next Escape starts at 1")

        // User-requested teardown waits only for real releases corresponding
        // to mouse-down events observed while Cleaning Mode was active.
        var cleaningMouseGate = CleaningMouseReleaseGate()
        cleaningMouseGate.buttonDown(0)
        suite.expect(!cleaningMouseGate.requestDeactivation(),
               "cleaning teardown waits when the primary button went down while the overlay was active")
        suite.expect(!cleaningMouseGate.buttonUp(1),
               "an unrelated release cannot complete a pending cleaning teardown")
        suite.expect(cleaningMouseGate.buttonUp(0),
               "the matching physical release completes the pending cleaning teardown")
        suite.expect(cleaningMouseGate.deactivationPending,
               "the cleaning unlock request remains pending until teardown runs")
        suite.expect(cleaningMouseGate.requestDeactivation(),
               "cleaning teardown is immediate when no tracked button is held")

        cleaningMouseGate.reset()
        cleaningMouseGate.buttonDown(0)
        cleaningMouseGate.buttonDown(2)
        suite.expect(!cleaningMouseGate.requestDeactivation(),
               "cleaning teardown waits for every tracked mouse button")
        suite.expect(!cleaningMouseGate.buttonUp(0),
               "releasing one of several held buttons keeps cleaning teardown pending")
        suite.expect(cleaningMouseGate.buttonUp(2),
               "the last matching release completes a multi-button cleaning teardown")

        cleaningMouseGate.reset()
        cleaningMouseGate.buttonDown(0)
        suite.expect(!cleaningMouseGate.buttonUp(0),
               "a normal click completed before deactivation never schedules teardown by itself")
        suite.expect(cleaningMouseGate.requestDeactivation(),
               "a completed click leaves no stale held-button state")
        cleaningMouseGate.buttonDown(0)
        _ = cleaningMouseGate.requestDeactivation()
        cleaningMouseGate.reset()
        suite.expect(cleaningMouseGate.pressedButtons.isEmpty && !cleaningMouseGate.deactivationPending,
               "forced cleaning teardown clears tracked mouse lifecycle state")

        var queuedCleaningMouseGate = CleaningMouseReleaseGate()
        suite.expect(queuedCleaningMouseGate.requestDeactivation(),
               "cleaning teardown can be queued when no button is held")
        queuedCleaningMouseGate.buttonDown(0)
        suite.expect(queuedCleaningMouseGate.deactivationPending
                && !queuedCleaningMouseGate.pressedButtons.isEmpty,
               "a new press before queued teardown is still tracked")
        suite.expect(!queuedCleaningMouseGate.buttonUp(1),
               "an unrelated release cannot finish a newly tracked press")
        suite.expect(queuedCleaningMouseGate.buttonUp(0),
               "the new press must receive its matching release")
        queuedCleaningMouseGate.buttonDown(2)
        suite.expect(queuedCleaningMouseGate.deactivationPending
                && !queuedCleaningMouseGate.pressedButtons.isEmpty,
               "a press after the last release still postpones queued teardown")
        suite.expect(queuedCleaningMouseGate.buttonUp(2),
               "the final new press also needs its matching release")

        var disabledTapMouseGate = CleaningMouseReleaseGate()
        disabledTapMouseGate.buttonDown(0)
        _ = disabledTapMouseGate.requestDeactivation()
        disabledTapMouseGate.invalidateTrackedPresses()
        suite.expect(disabledTapMouseGate.pressedButtons.isEmpty
                && disabledTapMouseGate.deactivationPending,
               "a tap gap forgets stale presses without losing the unlock request")
        disabledTapMouseGate.buttonDown(1)
        suite.expect(!disabledTapMouseGate.buttonUp(0),
               "a release from before the tap gap cannot finish a new press")
        suite.expect(disabledTapMouseGate.buttonUp(1),
               "a fresh press after the tap gap still needs its own release")

        var expiredWaitGate = CleaningMouseReleaseGate()
        expiredWaitGate.buttonDown(1)
        suite.expect(!expiredWaitGate.requestDeactivation() && expiredWaitGate.releaseWaitExpired()
                && expiredWaitGate.pressedButtons.isEmpty && expiredWaitGate.deactivationPending,
               "an unlock stops waiting for a release that never arrives once the wait runs out")
        var idleWaitGate = CleaningMouseReleaseGate()
        idleWaitGate.buttonDown(0)
        suite.expect(!idleWaitGate.releaseWaitExpired() && idleWaitGate.pressedButtons == [0],
               "the wait limit leaves presses alone when no unlock was asked for")
        suite.expect(CleaningMouseReleaseGate.releaseWaitLimit > 0 && CleaningMouseReleaseGate.releaseWaitLimit <= 10,
               "a pending cleaning unlock has a short maximum wait")

        // The counters above build their own windows, so nothing else here
        // fails if the shipped constant regresses. Pin it at the source: the
        // 2s window made the gesture impossible for anyone pressing Escape
        // slower than once per two seconds (#697).
        let cleaningSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CleaningMode/CleaningModeManager.swift",
            encoding: .utf8)) ?? ""
        let cleaningCode = cleaningSource
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(!cleaningCode.isEmpty && cleaningCode.contains("pressWindow: 6.0"),
               "the shipped unlock counter keeps the forgiving 6s press window")

        suite.expect(!cleaningCode.contains("CGEvent(mouseEventSource:"),
               "Cleaning Mode never synthesizes a global mouse release")
        suite.expect(!cleaningCode.contains("pressedMouseButtons")
                && !cleaningCode.contains("CGEventSource.buttonState"),
               "Cleaning Mode does not infer ownership from a global button-state snapshot")
        suite.expect(cleaningCode.contains("let shouldFinishUserDeactivation = mouseReleaseGate.deactivationPending")
                && cleaningCode.contains("mouseReleaseGate.invalidateTrackedPresses()")
                && cleaningCode.contains("if shouldFinishUserDeactivation {"),
               "disabled-tap recovery invalidates stale mouse state and preserves a pending user unlock")
        suite.expect(cleaningCode.contains("self.mouseReleaseGate.deactivationPending,")
                && cleaningCode.contains("self.mouseReleaseGate.pressedButtons.isEmpty else { return }"),
               "queued cleaning teardown rechecks the current press state")
        suite.expect(cleaningCode.contains("armReleaseDeadline()\n        guard mouseReleaseGate.requestDeactivation()")
                && cleaningCode.contains("releaseDeadline?.cancel()"),
               "every user unlock arms the release deadline and teardown cancels it")

        // The counter above cannot see how events reach it, and the real HID
        // gesture is not reproducible headlessly. Pin the two properties of the
        // tap's handler the counter depends on: modifiers reach it (they arrive
        // as .flagsChanged, never as key-downs, and are the keys nearest
        // Escape), and every ordinary event is still swallowed. The sole
        // fail-open return belongs to a disabled tap in an inactive or
        // untrusted session, where keeping input locked would strand the user.
        let cleaningLines = cleaningSource.components(separatedBy: "\n")
        let handlerStart = cleaningLines.firstIndex { $0.contains("private func handle(type:") }
        let handlerEnd = handlerStart.flatMap { start in
            cleaningLines[(start + 1)...].firstIndex { $0.hasPrefix("    private func ") }
        } ?? cleaningLines.count
        var modifiersReachCounter = false
        var leakedEvents: [String] = []
        var passThroughReturns = 0
        for (index, line) in cleaningLines[(handlerStart ?? handlerEnd)..<handlerEnd].enumerated()
        where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            let number = (handlerStart ?? 0) + index + 1
            if line.contains("type == .flagsChanged") {
                // Read to the end of that branch: the call has to be inside it.
                var cursor = (handlerStart ?? 0) + index + 1
                while cursor < handlerEnd, !cleaningLines[cursor].trimmingCharacters(in: .whitespaces).hasPrefix("}") {
                    if cleaningLines[cursor].contains("registerUnlockKeyDown(") { modifiersReachCounter = true }
                    cursor += 1
                }
            }
            if line.contains("return Unmanaged.passUnretained(event)") {
                passThroughReturns += 1
            } else if line.contains("return"), !line.contains("return nil") {
                leakedEvents.append("CleaningModeManager.swift:\(number)")
            }
        }
        suite.expect(modifiersReachCounter,
               "flags-changed events feed the unlock counter, so modifiers reset the Escape count")
        suite.expect(handlerStart != nil
               && leakedEvents.isEmpty
               && passThroughReturns == 2
               && cleaningCode.contains("if handleMouseButton(type: type, event: event)"),
               "the cleaning tap swallows locked input while mouse events and disabled-session recovery pass through: \(leakedEvents)")
        suite.expect(cleaningCode.contains("self.deactivate(restoreSuspendedFeatures: false)")
                && cleaningCode.contains("shouldRestoreSuspendedFeaturesOnSessionReturn = true")
                && cleaningCode.contains("self.resumeSuspendedFeatures()")
                && cleaningCode.contains("guard restoreSuspendedFeatures else {"),
               "Cleaning Mode restores suspended taps only after its login session returns")

        func systemKeyData(keyCode: Int, state: Int, repeatFlag: Bool = false) -> Int {
            Int((UInt32(keyCode) << 16) | (UInt32(state) << 8) | (repeatFlag ? 1 : 0))
        }

        let brightnessDown = CleaningSystemKeyEvent.decode(
            subtype: CleaningSystemKeyEvent.auxiliaryControlButtonsSubtype,
            data1: systemKeyData(keyCode: 3, state: CleaningSystemKeyEvent.keyDownState)
        )
        suite.expect(brightnessDown?.isKeyDown == true && brightnessDown?.isRepeat == false,
               "brightness key down is decoded from system-defined events")

        let volumeUpRepeat = CleaningSystemKeyEvent.decode(
            subtype: CleaningSystemKeyEvent.auxiliaryControlButtonsSubtype,
            data1: systemKeyData(keyCode: 0, state: CleaningSystemKeyEvent.keyDownState, repeatFlag: true)
        )
        suite.expect(volumeUpRepeat?.isKeyDown == true && volumeUpRepeat?.isRepeat == true,
               "system-defined auto-repeat is preserved")

        let mediaNextUp = CleaningSystemKeyEvent.decode(
            subtype: CleaningSystemKeyEvent.auxiliaryControlButtonsSubtype,
            data1: systemKeyData(keyCode: 17, state: CleaningSystemKeyEvent.keyUpState)
        )
        suite.expect(mediaNextUp?.isKeyDown == false,
               "system-defined key up is decoded without advancing unlock")

        let powerKey = CleaningSystemKeyEvent.decode(
            subtype: CleaningSystemKeyEvent.powerKeySubtype,
            data1: 0
        )
        suite.expect(powerKey?.isKeyDown == true && powerKey?.isRepeat == false,
               "power and lock key system events are recognized")

        let unrelatedSystemEvent = CleaningSystemKeyEvent.decode(subtype: 99, data1: 0)
        suite.expect(unrelatedSystemEvent == nil, "unrelated system-defined events do not count as unlock keys")

        // MARK: Music launch blocker

        func musicKeyData(keyCode: Int, state: Int = 10, repeatFlag: Bool = false) -> Int {
            Int((UInt32(keyCode) << 16) | (UInt32(state) << 8) | (repeatFlag ? 1 : 0))
        }
        suite.expect(MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.playPauseKeyCode))),
               "play/pause arms the music-app blocker")
        suite.expect(MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.nextTrackKeyCode))),
               "next track arms the music-app blocker")
        suite.expect(MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.previousTrackKeyCode))),
               "previous track arms the music-app blocker")
        suite.expect(MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.fastForwardKeyCode))),
               "fast-forward arms the music-app blocker")
        suite.expect(MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.rewindKeyCode))),
               "rewind arms the music-app blocker")
        suite.expect(!MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.playPauseKeyCode), state: 11)),
               "a media-key release does not arm the blocker")
        suite.expect(!MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: Int(MusicLaunchSupport.playPauseKeyCode), repeatFlag: true)),
               "auto-repeat does not re-arm the blocker")
        suite.expect(!MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: 0)),
               "volume keys do not arm the blocker")
        suite.expect(!MusicLaunchSupport.isMusicLaunchTrigger(
            subtype: MusicLaunchSupport.auxiliaryControlButtonsSubtype,
            data1: musicKeyData(keyCode: 2)),
               "brightness keys do not arm the blocker")
        suite.expect(!MusicLaunchSupport.isMusicLaunchTrigger(subtype: 1, data1: musicKeyData(keyCode: 16)),
               "other system-defined subtypes do not arm the blocker")
        suite.expect(MusicLaunchSupport.shouldBlockLaunch(
            now: 10, lastTriggerAt: 9.5, secondsSinceUserGesture: 1),
               "an observed media key newer than the user's last gesture can block a launch")
        suite.expect(MusicLaunchSupport.shouldBlockLaunch(
            now: 10, lastTriggerAt: 8, secondsSinceUserGesture: 3),
               "a media key on the arm-window edge is still evidence")
        for age in [0.0, 0.3, 2, 2.1, 100, .infinity] {
            suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
                now: 10, lastTriggerAt: nil, secondsSinceUserGesture: age),
                   "voice, automation, login and unobserved headphone commands remain open without a media key")
        }
        suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
            now: 10, lastTriggerAt: 7.9, secondsSinceUserGesture: 100),
               "idle time cannot revive an expired media key")
        for age in [0.0, 0.1, 0.5] {
            suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
                now: 10, lastTriggerAt: 9.5, secondsSinceUserGesture: age),
                   "a newer or simultaneous click or ordinary key takes precedence over the media key")
        }
        suite.expect(MusicLaunchSupport.shouldBlockLaunch(
            now: 10, lastTriggerAt: 9.5, secondsSinceUserGesture: .infinity),
               "a real media key is still useful before the session's first ordinary gesture")
        for now in [-1.0, .nan, .infinity, -.infinity] {
            suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
                now: now, lastTriggerAt: 0, secondsSinceUserGesture: .infinity),
                   "an invalid current clock cannot justify terminating an app")
        }
        for trigger in [-1.0, 11, .nan, .infinity, -.infinity] {
            suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
                now: 10, lastTriggerAt: trigger, secondsSinceUserGesture: 100),
                   "invalid or future trigger timestamps cannot justify terminating an app")
        }
        for age in [-1.0, .nan, -.infinity] {
            suite.expect(!MusicLaunchSupport.shouldBlockLaunch(
                now: 10, lastTriggerAt: 9.5, secondsSinceUserGesture: age),
                   "an invalid gesture age preserves the launch")
        }
        MusicLaunchBlockerContract.run(suite)

        // The switch is named after the one launch the blocker can prove, and
        // its caption names the one it cannot: a wireless headphone's command
        // reaches the system without a key.
        let musicBlockWording: [AppLanguage: (keys: String, wireless: String)] = [
            .enUS: ("media keys", "Wireless headphones"),
            .nl: ("mediatoetsen", "draadloze koptelefoon"),
            .ptBR: ("teclas de mídia", "Fones sem fio"),
            .tr: ("Medya tuşlarının", "Kablosuz kulaklıklar"),
            .ru: ("медиаклавишам", "Беспроводные наушники"),
            .es: ("teclas multimedia", "auriculares inalámbricos"),
            .ca: ("tecles multimèdia", "auriculars sense fil"),
            .sk: ("multimediálnymi klávesmi", "Bezdrôtové slúchadlá"),
            .cs: ("multimediální klávesy", "Bezdrátová sluchátka"),
            .de: ("Medientasten", "Kabellose Kopfhörer"),
            .fr: ("touches multimédias", "casque sans fil"),
            .it: ("tasti multimediali", "cuffie wireless"),
            .ja: ("メディアキー", "ワイヤレスヘッドフォン"),
            .ko: ("미디어 키", "무선 헤드폰"),
            .uk: ("медіаклавішам", "Бездротові навушники"),
            .zhHans: ("媒体键", "无线耳机"),
            .zhTW: ("媒體鍵", "無線耳機"),
            .zhHK: ("媒體鍵", "無線耳機"),
        ]
        for language in AppLanguage.allCases {
            let strings = Strings.localized(language)
            let wording = musicBlockWording[language]
            suite.expect(wording.map { strings.musicBlockTitle.contains($0.keys) } == true,
                         "the music blocker's switch promises media keys, not every launch (\(language.rawValue))")
            suite.expect(wording.map { strings.musicBlockCaption.contains($0.wireless) } == true,
                         "the music blocker's caption says wireless headphones can still open the app (\(language.rawValue))")
        }

        // MARK: Features hub catalog

        suite.expect(AppFeature.allCases.count == 81, "feature catalog has 81 features")
        suite.expect(Set(AppFeature.allCases.map(\.rawValue)).count == AppFeature.allCases.count,
               "feature ids are unique")
        suite.expect(AppFeature.allCases.map(\.rawValue) == [
            "switcher", "dockPreview", "dockClick", "windowMaximizer", "windowLayout", "autoQuit", "spacesOrder",
            "scrollInverter", "scrollHorizontal", "scrollZoom", "focusFollowsMouse", "smoothScroll", "linearScroll", "scrollSpeed", "mouseAcceleration", "mouseNavigation", "mouseButtonShortcuts", "middleClick",
            "mouseClickDebounce", "keyboardDebounce", "textSnippets", "superKey", "quitWindowProtection",
            "clipboardHistory", "pastePlain", "finderCutPaste", "finderRename", "finderNewFile", "shelf", "urlCleaner",
            "diskImageInstaller",
            "mixer", "soundOutputSwitcher", "audioPriority", "micMute", "musicBlock",
            "keepAwake", "brightness", "extraBrightness", "bluetoothSleep",
            "quickLauncher", "quickToggles", "quitApps", "colorPicker", "screenOCR", "cleaningMode", "mediaTools",
            "cleaner", "uninstaller", "homebrew", "appUpdates", "screenshot", "cameraPreview",
            "radialMenu", "scratchpad", "commandBar", "screenRecorder", "wallpaper", "killProcess", "portManager", "notch", "notchCalendar", "notchNotifications", "notchGestures", "notchTimer", "notchAccessories", "notchLyrics", "notchQueue", "notchLiveEqualizer", "notchDownloads", "notchAgents", "notchWatch", "notchMascot",
            "monitorCPU", "monitorGPU", "monitorMemory", "monitorNetwork", "monitorDisk", "monitorPower",
            "connectedDevices", "fanControl",
        ], "feature ids are stable (they persist inside availability keys)")
        suite.expect(MouseAccelerationSupport.validatedRegistryID(nil) == nil
                && MouseAccelerationSupport.validatedRegistryID(0) == nil
                && MouseAccelerationSupport.validatedRegistryID(42) == 42,
               "mouse acceleration never turns a missing registry id into shared identity zero")
        let mouseIdentity = MouseAccelerationDeviceIdentity(
            vendorID: 1,
            productID: 2,
            locationID: 3,
            transport: "USB",
            physicalUniqueID: "physical",
            serialNumber: "serial"
        )
        let mouseRecovery = MouseAccelerationRecoveryEntry(
            registryID: 42,
            identity: mouseIdentity,
            key: MouseAccelerationSupport.mouseAccelerationKey,
            original: MouseAccelerationStoredValue(rawValue: 45_056, isBoolean: false)
        )
        var mouseJournal = MouseAccelerationRecoveryJournal(bootTime: 7, entries: [])
        mouseJournal.upsert(mouseRecovery)
        suite.expect(mouseJournal.entry(registryID: 42, identity: mouseIdentity) == mouseRecovery,
               "mouse acceleration keeps one exact restorable value per live service")
        let reusedRegistryIdentity = MouseAccelerationDeviceIdentity(
            vendorID: 9,
            productID: 9,
            locationID: 9,
            transport: "USB",
            physicalUniqueID: nil,
            serialNumber: nil
        )
        suite.expect(mouseJournal.entry(registryID: 42, identity: reusedRegistryIdentity) == nil,
               "a reused registry id can never receive another mouse's saved value")
        suite.expect(mouseJournal.entriesToRestore(preserving: [42: mouseIdentity]).isEmpty
                && mouseJournal.entry(registryID: 42, identity: mouseIdentity) == mouseRecovery,
               "hotplug retries preserve a connected mouse's original value without restoring acceleration between attempts")
        suite.expect(mouseJournal.entriesToRestore(preserving: [43: mouseIdentity]) == [mouseRecovery],
               "a reconnected mouse with a new registry id still needs recovery before recapture")
        suite.expect(mouseJournal.entriesToRestore(preserving: [42: reusedRegistryIdentity]) == [mouseRecovery],
               "an unrelated mouse reusing a registry id cannot hide a pending recovery")
        suite.expect(mouseJournal.entriesToRestore(preserving: [:]) == [mouseRecovery],
               "stopping acceleration control still restores every saved entry")

        var mouseReapplication = MouseAccelerationReapplySchedule()
        let initialMouseConnection = mouseReapplication.restart()
        suite.expect(mouseReapplication.nextDelay(for: initialMouseConnection) == 0,
               "hotplug requests the first acceleration refresh without blocking the device callback")
        let reconnectedMouse = mouseReapplication.restart()
        suite.expect(!mouseReapplication.isCurrent(initialMouseConnection)
                && mouseReapplication.nextDelay(for: initialMouseConnection) == nil,
               "a newer hotplug event invalidates the previous retry window")

        var mouseReapplyTime: TimeInterval = 0
        var mouseReapplyAttempts = 0
        var lateMouseValue: MouseAccelerationStoredValue?
        var lateMouseReset = false
        for _ in 0..<20 {
            guard let delay = mouseReapplication.nextDelay(for: reconnectedMouse) else { break }
            mouseReapplyTime += delay
            mouseReapplyAttempts += 1
            // The event-system service appears after the physical callback, then
            // receives the system's initial acceleration setting later still.
            if mouseReapplyTime >= 0.75, lateMouseValue == nil {
                lateMouseValue = mouseRecovery.original
            }
            if mouseReapplyTime >= 2, !lateMouseReset {
                lateMouseValue = mouseRecovery.original
                lateMouseReset = true
            }
            if lateMouseValue != nil {
                lateMouseValue = MouseAccelerationSupport.targetValue(
                    for: mouseRecovery.key, originalIsBoolean: mouseRecovery.original.isBoolean)
            }
        }
        suite.expect(lateMouseReset && lateMouseValue?.rawValue == -1,
               "acceleration is reapplied when a mouse service and its settings arrive after the physical callback")
        suite.expect(mouseReapplyAttempts > 1 && mouseReapplyAttempts < 20
                && mouseReapplyTime > 2 && mouseReapplyTime <= 5
                && !mouseReapplication.isCurrent(reconnectedMouse),
               "hotplug reapplication finishes within five seconds and leaves no idle retry")
        let cancelledMouseConnection = mouseReapplication.restart()
        _ = mouseReapplication.nextDelay(for: cancelledMouseConnection)
        mouseReapplication.cancel()
        suite.expect(!mouseReapplication.isCurrent(cancelledMouseConnection)
                && mouseReapplication.nextDelay(for: cancelledMouseConnection) == nil,
               "turning the feature off or pausing the session invalidates queued acceleration writes")
        let resumedMouseConnection = mouseReapplication.restart()
        suite.expect(mouseReapplication.nextDelay(for: resumedMouseConnection) == 0
                && !mouseReapplication.isCurrent(cancelledMouseConnection),
               "resuming creates a fresh retry window without reviving cancelled callbacks")
        suite.expect(mouseIdentity.canMatchAcrossRegistryIDs,
               "a stable physical identity can recover after a device receives a new registry id")
        let anonymousMouseIdentity = MouseAccelerationDeviceIdentity(
            vendorID: nil,
            productID: nil,
            locationID: nil,
            transport: "USB",
            physicalUniqueID: nil,
            serialNumber: nil
        )
        suite.expect(!anonymousMouseIdentity.canMatchAcrossRegistryIDs,
               "an anonymous device can never inherit another registry id's saved value")
        suite.expect(MouseAccelerationSupport.isRestorableKey(MouseAccelerationSupport.linearScalingKey)
                && MouseAccelerationSupport.isRestorableKey(MouseAccelerationSupport.mouseAccelerationKey)
                && !MouseAccelerationSupport.isRestorableKey("UserKeyMapping"),
               "mouse acceleration recovery accepts only its own HID properties")
        suite.expect(MouseAccelerationSupport.targetValue(
            for: MouseAccelerationSupport.linearScalingKey,
            originalIsBoolean: true
        ) == MouseAccelerationStoredValue(rawValue: 1, isBoolean: true)
            && MouseAccelerationSupport.targetValue(
                for: MouseAccelerationSupport.mouseAccelerationKey,
                originalIsBoolean: false
            ) == MouseAccelerationStoredValue(rawValue: -1, isBoolean: false),
               "mouse acceleration uses linear mode when supported and the legacy fallback otherwise")
        suite.expect(AppFeature.switcher.availabilityKey == "featureAvailable.switcher",
               "availability key derives from the raw value")

        let installSuiteName = "com.vorssaint.tests.feature-install.\(UUID().uuidString)"
        if let installDefaults = UserDefaults(suiteName: installSuiteName) {
            func savedValues() -> [String: Any] {
                installDefaults.persistentDomain(forName: installSuiteName) ?? [:]
            }
            for feature in AppFeature.allCases
            where !feature.enabledKeys.isEmpty && feature != .notchLiveEqualizer {
                feature.enableOnFirstInstall(in: installDefaults, savedValues: savedValues())
                suite.expect(feature.enabledKeys.contains {
                    savedValues()[$0] as? Bool == true
                }, "a new \(feature.rawValue) install saves an enabled main control")
                for key in feature.enabledKeys { installDefaults.removeObject(forKey: key) }
            }
            AppFeature.notchLiveEqualizer.enableOnFirstInstall(in: installDefaults,
                                                                savedValues: savedValues())
            suite.expect(savedValues()[DefaultsKey.notchLiveEqualizer] == nil,
                   "installing the live equalizer leaves its audio recording switch off")
            AppFeature.windowLayout.enableOnFirstInstall(in: installDefaults,
                                                          savedValues: savedValues())
            suite.expect(installDefaults.bool(forKey: DefaultsKey.windowLayoutShortcutsEnabled),
                   "a new window layout install enables its shortcuts")
            installDefaults.set(false, forKey: DefaultsKey.autoQuitEnabled)
            AppFeature.autoQuit.enableOnFirstInstall(in: installDefaults, savedValues: savedValues())
            suite.expect(!installDefaults.bool(forKey: DefaultsKey.autoQuitEnabled),
                   "reinstalling Quit on close preserves an explicit off choice")
            installDefaults.set(true, forKey: DefaultsKey.dockClickHide)
            AppFeature.dockClick.enableOnFirstInstall(in: installDefaults, savedValues: savedValues())
            suite.expect(!installDefaults.bool(forKey: DefaultsKey.dockClickMinimize),
                   "a saved alternative does not activate another Dock click action")
            installDefaults.removePersistentDomain(forName: installSuiteName)
        } else {
            suite.expect(false, "feature install defaults suite can be created")
        }
        let runtimeSource = (try? String(contentsOfFile: "Sources/Vorssaint/App/FeatureRuntime.swift",
                                         encoding: .utf8)) ?? ""
        suite.expect(runtimeSource.contains(
            "setAvailable(AppFeature.allCases, available, enablingFirstInstalls: false)"),
               "install all makes features available without switching on their behavior")
        suite.expect(runtimeSource.contains(
            ".scrollZoom: { ScrollInverter.shared.syncWithPreferences() }"),
               "installing, relaunching, or removing Zoom re-syncs the shared scroll tap")

        // Most updating installs never saved an availability, so this list is
        // what they have: a feature leaving it would vanish for all of them.
        let installedOnUpdate: Set<String> = [
            "switcher", "dockPreview", "dockClick", "windowMaximizer", "windowLayout", "autoQuit",
            "scrollInverter", "smoothScroll", "mouseAcceleration", "mouseNavigation", "mouseButtonShortcuts",
            "middleClick", "mouseClickDebounce", "keyboardDebounce", "textSnippets", "superKey",
            "quitWindowProtection",
            "clipboardHistory", "pastePlain", "finderCutPaste", "finderRename", "shelf", "urlCleaner",
            "mixer", "soundOutputSwitcher", "micMute", "musicBlock",
            "keepAwake", "brightness", "extraBrightness", "bluetoothSleep",
            "quickLauncher", "quickToggles", "colorPicker", "screenOCR", "cleaningMode", "mediaTools",
            "cleaner", "uninstaller", "homebrew", "appUpdates", "screenshot", "cameraPreview", "radialMenu",
            "scratchpad", "commandBar", "screenRecorder",
            "notch", "notchCalendar", "notchNotifications", "notchGestures", "notchTimer", "notchAccessories",
            "notchLyrics", "notchQueue", "notchLiveEqualizer", "notchDownloads", "notchAgents", "notchWatch",
            "monitorCPU", "monitorGPU", "monitorMemory", "monitorNetwork", "monitorDisk", "monitorPower",
            "connectedDevices",
        ]
        suite.expect(AppFeature.availabilityDefaults.count == AppFeature.allCases.count
                && Set(AppFeature.allCases.filter {
                    (AppFeature.availabilityDefaults[$0.availabilityKey] as? Bool) == true
                }.map(\.rawValue)) == installedOnUpdate
                && AppFeature.allCases.allSatisfy {
                    AppFeature.availabilityDefaults[$0.availabilityKey] as? Bool == $0.installedByDefault
                },
               "every feature an update already had stays installed and every other one ships uninstalled")
        suite.expect((AppFeature.availabilityDefaults[AppFeature.linearScroll.availabilityKey] as? Bool) == false
                && (AppFeature.availabilityDefaults[AppFeature.scrollSpeed.availabilityKey] as? Bool) == false
                && (AppFeature.availabilityDefaults[AppFeature.focusFollowsMouse.availabilityKey] as? Bool) == false
                && (AppFeature.availabilityDefaults[AppFeature.fanControl.availabilityKey] as? Bool) == false
                && (AppFeature.availabilityDefaults[AppFeature.notchMascot.availabilityKey] as? Bool) == false
                && (AppFeature.availabilityDefaults[AppFeature.quitApps.availabilityKey] as? Bool) == false,
               "features added after the list was frozen wait on the Features page instead of installing themselves")
        let linearScrollSuiteName = "com.vorssaint.tests.linear-scroll-availability.\(UUID().uuidString)"
        if let linearDefaults = UserDefaults(suiteName: linearScrollSuiteName) {
            Defaults.migrateLinearScrollAvailability(in: linearDefaults)
            suite.expect(linearDefaults.object(forKey: AppFeature.linearScroll.availabilityKey) == nil,
                   "linear scrolling stays opt-in where nobody switched it on")
            linearDefaults.set(true, forKey: DefaultsKey.linearScrollEnabled)
            Defaults.migrateLinearScrollAvailability(in: linearDefaults)
            suite.expect(linearDefaults.object(forKey: AppFeature.linearScroll.availabilityKey) as? Bool == true,
                   "a setup that switched linear scrolling on keeps it installed")
            linearDefaults.set(false, forKey: AppFeature.linearScroll.availabilityKey)
            Defaults.migrateLinearScrollAvailability(in: linearDefaults)
            suite.expect(linearDefaults.object(forKey: AppFeature.linearScroll.availabilityKey) as? Bool == false,
                   "an uninstall chosen later is never undone by the migration")
            linearDefaults.removePersistentDomain(forName: linearScrollSuiteName)
        } else {
            suite.expect(false, "linear scrolling availability suite can be created")
        }

        let watchSuiteName = "com.vorssaint.tests.notch-watch-availability.\(UUID().uuidString)"
        if let watchDefaults = UserDefaults(suiteName: watchSuiteName) {
            Defaults.migrateNotchWatchAvailability(in: watchDefaults)
            suite.expect(watchDefaults.object(forKey: AppFeature.notchWatch.availabilityKey) == nil,
                   "Watch keeps its installed default where the island was never left out")
            watchDefaults.set(true, forKey: AppFeature.notch.availabilityKey)
            Defaults.migrateNotchWatchAvailability(in: watchDefaults)
            suite.expect(watchDefaults.object(forKey: AppFeature.notchWatch.availabilityKey) == nil,
                   "an installed island keeps Watch among its extensions")
            // A first-run setup saved every feature it knew, Watch not yet among them.
            for feature in AppFeature.features(in: .dynamicIsland) where feature != .notchWatch {
                watchDefaults.set(false, forKey: feature.availabilityKey)
            }
            Defaults.migrateNotchWatchAvailability(in: watchDefaults)
            let isAvailable: (AppFeature) -> Bool = { feature in
                watchDefaults.object(forKey: feature.availabilityKey) as? Bool
                    ?? (AppFeature.availabilityDefaults[feature.availabilityKey] as? Bool ?? false)
            }
            suite.expect(watchDefaults.object(forKey: AppFeature.notchWatch.availabilityKey) as? Bool == false
                    && !FeatureVisibilitySupport.isPageVisible(.notch, isAvailable: isAvailable),
                   "a setup that left the island out keeps Watch and the Dynamic Island page out after updating")
            watchDefaults.set(true, forKey: AppFeature.notchWatch.availabilityKey)
            Defaults.migrateNotchWatchAvailability(in: watchDefaults)
            suite.expect(watchDefaults.object(forKey: AppFeature.notchWatch.availabilityKey) as? Bool == true,
                   "a Watch install chosen later is never undone by the migration")
            watchDefaults.removePersistentDomain(forName: watchSuiteName)
        } else {
            suite.expect(false, "Watch availability suite can be created")
        }

        // The Features page offers installed switches that were never turned
        // on. Only switches nothing else leans on qualify, and only while
        // they are off and were never saved.
        let offeredWhenUnused = AppFeature.offeredWhenNeverSwitchedOn
        suite.expect(!offeredWhenUnused.contains(.notch) && !offeredWhenUnused.contains(.shelf)
                && !offeredWhenUnused.contains(.textSnippets) && !offeredWhenUnused.contains(.switcher)
                && !offeredWhenUnused.contains(.radialMenu)
                && offeredWhenUnused.allSatisfy { !$0.enabledKeys.isEmpty && $0.group != .dynamicIsland },
               "features other features lean on are never offered for uninstalling as unused")
        let everythingInstalled: (AppFeature) -> Bool = { _ in true }
        suite.expect(AppFeature.neverSwitchedOn(isAvailable: everythingInstalled, boolFor: { _ in false },
                                                isSaved: { _ in false }) == offeredWhenUnused,
               "an install where nothing was ever switched on offers the whole list")
        suite.expect(!AppFeature.neverSwitchedOn(isAvailable: everythingInstalled, boolFor: { _ in false },
                                                 isSaved: { $0 == DefaultsKey.superKeyEnabled }).contains(.superKey),
               "a switch turned on and back off keeps its feature off the offer")
        suite.expect(!AppFeature.neverSwitchedOn(isAvailable: everythingInstalled,
                                                 boolFor: { $0 == DefaultsKey.dockClickHide },
                                                 isSaved: { _ in false }).contains(.dockClick),
               "any one switch that is on keeps a feature with several switches")
        suite.expect(!AppFeature.neverSwitchedOn(isAvailable: { $0 != .windowMaximizer }, boolFor: { _ in false },
                                                 isSaved: { _ in false }).contains(.windowMaximizer),
               "an uninstalled feature is never offered")
        // The scroll axes migration saves the horizontal switch on every Mac
        // at launch, before any registered default exists.
        let migratedAxesSuiteName = "com.vorssaint.tests.never-switched-on.\(UUID().uuidString)"
        if let migratedAxesDefaults = UserDefaults(suiteName: migratedAxesSuiteName) {
            Defaults.migrateScrollInverterAxes(in: migratedAxesDefaults)
            let migrated = migratedAxesDefaults.persistentDomain(forName: migratedAxesSuiteName) ?? [:]
            suite.expect(migrated[DefaultsKey.scrollInverterHorizontalEnabled] != nil
                    && AppFeature.neverSwitchedOn(isAvailable: everythingInstalled, boolFor: { _ in false },
                                                  isSaved: { migrated[$0] != nil }).contains(.scrollInverter),
                   "the scroll direction a launch migration saved still counts as never switched on")
            migratedAxesDefaults.removePersistentDomain(forName: migratedAxesSuiteName)
        } else {
            suite.expect(false, "never switched on migration suite can be created")
        }
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.featureHubKeptFeatures),
               "features someone chose to keep travel in backups, so a restored Mac never offers them again")
        let hubUndoSource = (try? String(contentsOfFile: "Sources/Vorssaint/UI/Settings/FeatureHubSettings.swift",
                                         encoding: .utf8)) ?? ""
        suite.expect(hubUndoSource.contains("setAvailable(batch, true, enablingFirstInstalls: false)"),
               "undoing the offer reinstalls without switching on what was never on")
        suite.expect(FeatureGroup.allCases.map { AppFeature.features(in: $0).count }.reduce(0, +)
                == AppFeature.allCases.count,
               "every feature belongs to exactly one group")
        suite.expect(!FeatureGroup.allCases.contains { AppFeature.features(in: $0).isEmpty },
               "no hub group is empty")
        suite.expect(AppFeature.features(in: .dynamicIsland) == [
            .notch, .notchCalendar, .notchNotifications, .notchGestures, .notchTimer,
            .notchAccessories, .notchLyrics, .notchQueue, .notchLiveEqualizer, .notchDownloads, .notchAgents, .notchWatch,
            .notchMascot,
        ], "the Dynamic Island heads its own hub section, followed by its extensions")
        suite.expect(AppFeature.dynamicIslandExtensions
                == Array(AppFeature.features(in: .dynamicIsland).dropFirst()),
               "the Dynamic Island's extensions are every other feature of its section")
        suite.expect(AppFeature.notch.initialInstallGroup
                        == AppFeature.features(in: .dynamicIsland).filter { $0 != .notchMascot && $0 != .notchAgents }
                     && AppFeature.mixer.initialInstallGroup == [.mixer],
                     "choosing the island keeps Agents and the companion as separate installs")
        suite.expect(AppFeature.dynamicIslandExtensions.contains(.notchMascot)
                        && !AppFeature.notch.initialInstallGroup.contains(.notchMascot)
                        && AppFeature.notchMascot.permissions.isEmpty
                        && AppFeature.notchMascot.enabledKeys == [DefaultsKey.notchMascotEnabled]
                        && AppFeature.notchMascot.settingsDestination == FeatureSettingsDestination(.notchMascot)
                        && FeatureVisibilitySupport.features(for: .notchMascot) == [.notchMascot],
                     "the companion leaves with the island but only comes when picked, with a page of its own")
        suite.expect(AppPermission.allCases.map(\.rawValue) == [
            "accessibility", "screenRecording", "fullDiskAccess", "filesAndFolders", "notifications",
            "automationFinder", "automationPlayback", "audioCapture", "microphone", "camera",
            "appManagement", "calendar",
        ], "permission portal contains every supported permission")
        let onboardingViewSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Onboarding/OnboardingView.swift",
            encoding: .utf8)) ?? ""
        suite.expect(onboardingViewSource.contains("let features = Set(AppFeature.allCases.filter(\\.isAvailable))")
                && onboardingViewSource.contains("_selectedFeatures = State(initialValue: features)"),
               "the first setup screen starts with the prepared features, including the settings file's selections")
        let additionalPermissionsAlignment =
            #"DisclosureGroup\(isExpanded: \$showingOtherPermissions\) \{\s+"#
            + #"VStack\(alignment: \.leading, spacing: 14\)"#
        suite.expect(onboardingViewSource.range(
            of: additionalPermissionsAlignment,
            options: .regularExpression) != nil,
               "the additional onboarding permission rows share one leading edge")
        suite.expect(FeaturePreset.essential.features.flatMap(\.onboardingPermissions).isEmpty,
               "the essential first-run choice asks for no broad permission")
        suite.expect(Set(FeaturePreset.windows.features.flatMap(\.onboardingPermissions))
                == [.accessibility, .screenRecording],
               "the windows first-run choice explains exactly its two broad permissions")
        suite.expect(AppFeature.musicBlock.permissions == [.accessibility]
                && AppFeature.musicBlock.onboardingPermissions.isEmpty,
               "music launch blocking declares its required Accessibility access contextually")
        suite.expect(AppFeature.screenshot.permissions == [.screenRecording]
                && AppFeature.screenshot.onboardingPermissions == [.screenRecording],
               "screenshots only need the screen recording grant")
        suite.expect(AppFeature.screenRecorder.onboardingPermissions
                == [.screenRecording, .accessibility],
               "the recorder choice explains both permissions it needs")
        suite.expect(AppFeature.cleaner.onboardingPermissions.isEmpty
                && AppFeature.cameraPreview.onboardingPermissions.isEmpty
                && AppFeature.notchWatch.onboardingPermissions.isEmpty,
               "contextual grants are not requested during first setup")
        suite.expect(AppFeature.fanControl.group == .monitor
                && AppFeature.fanControl.enabledKeys.isEmpty
                && AppFeature.fanControl.permissions.isEmpty
                && AppFeature.fanControl.energyProfile == .idle
                && AppFeature.fanControl.isBeta
                && !AppFeature.monitorPower.isBeta,
               "fan control is an on-demand beta with no broad permission")

        // MARK: Hardware-gated installs

        suite.expect(FeaturePreset.allCases.allSatisfy { !$0.features.contains(.fanControl) },
               "no first-run preset installs a feature whose hardware the Mac may lack")

        let featureHubSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/FeatureHubSettings.swift",
            encoding: .utf8)) ?? ""
        let onboardingFeatureSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Onboarding/OnboardingView.swift",
            encoding: .utf8)) ?? ""
        suite.expect(featureHubSource.contains("installBlockedReason")
                && onboardingFeatureSource.contains("installBlockedReason"),
               "both feature pickers refuse an unsupported install from the same rule")
        suite.expect(featureHubSource.contains("installableCount"),
               "the hub counts against what this Mac can install, so install-all can finish")
        // The first top-level member opened by `declaration`, with comment lines
        // and whitespace dropped, so a layout check reads structure only.
        func compactMember(_ declaration: String, in source: String) -> String {
            let code = source
                .components(separatedBy: declaration).dropFirst().first?
                .components(separatedBy: "\n    }\n").first ?? ""
            return code.split(separator: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined()
                .filter { !$0.isWhitespace }
        }
        // The lazy stack remained after #2270 and still appears in the hang
        // reports for #2311/#2642. Guard the eager layout here; the layout
        // suite checks scroll geometry and the offscreen notice changes.
        let compactHubContent = compactMember("private var content: some View {", in: featureHubSource)
        suite.expect(compactHubContent.contains("ScrollView{VStack(")
                && !compactHubContent.contains("LazyVStack("),
               "the Features page measures its cards eagerly instead of estimating their height during scrolling")
        // The first-run feature picker had the same loop: its lazy stack sat in
        // the step's plain stack under the onboarding scroll view and froze the
        // app while scrolling the catalog. Same kind of source check.
        let purposeStepSource = onboardingFeatureSource
            .components(separatedBy: "private struct PurposeStep: View {").dropFirst().first ?? ""
        let compactPurposeBody = compactMember("var body: some View {", in: purposeStepSource)
        suite.expect(compactPurposeBody.contains("ForEach(FeatureGroup.allCases")
                && !compactPurposeBody.contains("LazyVStack("),
               "the onboarding feature picker measures its cards eagerly instead of estimating their height during scrolling")
        // A lazy stack on the Monitor page re-measures and re-anchors its rows
        // without settling once the Bars options make the menu bar card taller,
        // which hangs Settings on the first scroll. The same kind of source
        // check: it keeps the eager stack and the preview above the scroll
        // view, not the scrolling itself.
        let monitorSettingsSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/MonitorSettings.swift",
            encoding: .utf8)) ?? ""
        let compactMonitorBody = compactMember("var body: some View {", in: monitorSettingsSource)
        let monitorPreviewAboveScroll: Bool = {
            guard let preview = compactMonitorBody.range(of: "MenuBarMetricsPreview()"),
                  let scroll = compactMonitorBody.range(of: "ScrollView{VStack(") else { return false }
            return preview.upperBound <= scroll.lowerBound
        }()
        suite.expect(compactMonitorBody.hasPrefix("VStack(spacing:0){")
                && monitorPreviewAboveScroll
                && !compactMonitorBody.contains("LazyVStack("),
               "the Monitor page lays its rows out eagerly, with the live preview above its scroll view")
        suite.expect(AppFeature.diskImageInstaller.group == .clipboardFiles
                && AppFeature.diskImageInstaller.enabledKeys.isEmpty
                && AppFeature.diskImageInstaller.permissions == [.appManagement]
                && AppFeature.diskImageInstaller.energyProfile == .idle,
               "the disk image installer is an event-driven file feature with contextual app access")
        suite.expect(AppFeature.bluetoothSleep.group == .energyDisplay
                && AppFeature.bluetoothSleep.enabledKeys == [DefaultsKey.bluetoothSleepEnabled]
                && AppFeature.bluetoothSleep.permissions.isEmpty
                && AppFeature.bluetoothSleep.energyProfile == .idle
                && !AppFeature.bluetoothSleep.isBeta,
               "Bluetooth on sleep is an energy feature that costs nothing at rest")
        suite.expect((AppFeature.availabilityDefaults[AppFeature.bluetoothSleep.availabilityKey] as? Bool) == true,
               "Bluetooth on sleep ships installed, switched off, so its section is findable")
        suite.expect(AppFeature.bluetoothSleep.settingsDestination
                == FeatureSettingsDestination(.energy, sectionAnchor: .bluetoothSleep)
                && AppFeature.bluetoothSleep.settingsDestination.hasValidSectionAnchor
                && FeatureVisibilitySupport.features(for: .energy).contains(.bluetoothSleep),
               "Bluetooth on sleep owns a section of the Energy page and can keep it alive alone")
        suite.expect(BluetoothSleepSupport.sleepPlan(isPoweredOn: true, restoresOnWake: true)
                == BluetoothSleepSupport.SleepPlan(powersOff: true, owesRestore: true),
               "Bluetooth on before sleep is switched off and owed back")
        suite.expect(BluetoothSleepSupport.sleepPlan(isPoweredOn: true, restoresOnWake: false)
                == BluetoothSleepSupport.SleepPlan(powersOff: true, owesRestore: false),
               "without the restore option, sleep switches Bluetooth off for good")
        suite.expect(BluetoothSleepSupport.sleepPlan(isPoweredOn: false, restoresOnWake: true)
                == BluetoothSleepSupport.SleepPlan(powersOff: false, owesRestore: false),
               "Bluetooth already off before sleep is left alone, so the wake never turns it on")
        suite.expect(BluetoothSleepSupport.restores(owesRestore: true, isPoweredOn: false),
               "a wake that still owes a restore switches Bluetooth back on")
        suite.expect(!BluetoothSleepSupport.restores(owesRestore: false, isPoweredOn: false),
               "a wake owing nothing leaves Bluetooth off")
        suite.expect(!BluetoothSleepSupport.restores(owesRestore: true, isPoweredOn: true),
               "Bluetooth the user switched on first is left alone")
        var readControllerPower = false
        func controllerPower() -> Bool { readControllerPower = true; return false }
        _ = BluetoothSleepSupport.restores(owesRestore: false, isPoweredOn: controllerPower())
        suite.expect(!readControllerPower,
               "a launch owing no restore never reads the Bluetooth controller")

        suite.expect((Defaults.registeredDefaults[DefaultsKey.panelShowFanControl] as? Bool) == true,
               "installing fan control reveals its panel section by default")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.diskImageInstaller(language)
            expectFormat(strings.promptBodyFormat, ["@", "@"],
                         "\(language.rawValue) installer prompt format")
            expectFormat(strings.installedBodyFormat, ["@", "@"],
                         "\(language.rawValue) installer success format")
            expectFormat(strings.installedKeepingMountBodyFormat, ["@", "@"],
                         "\(language.rawValue) installer mounted-image format")
            expectFormat(strings.installedKeepingDownloadBodyFormat, ["@", "@"],
                         "\(language.rawValue) installer kept-download format")
            expectFormat(strings.alreadyInstalledBodyFormat, ["@"],
                         "\(language.rawValue) installer existing-app format")
            expectFormat(strings.installedKeptDownloadBodyFormat, ["@", "@"],
                         "\(language.rawValue) installer kept-by-choice format")
            expectFormat(strings.installingFormat, ["@"],
                         "\(language.rawValue) installer progress format")
        }

        let installerInfo: [String: Any] = [
            "images": [[
                "image-path": "/Users/test/Downloads/App.dmg",
                "system-entities": [[
                    "dev-entry": "/dev/disk9s1",
                    "mount-point": "/private/tmp/Installer Mount",
                ]],
            ]],
        ]
        if let installerData = try? PropertyListSerialization.data(fromPropertyList: installerInfo,
                                                                    format: .xml,
                                                                    options: 0) {
            suite.expect(DiskImageInstallerSupport.imageURL(
                mountedAt: URL(fileURLWithPath: "/tmp/Installer Mount"),
                hdiutilInfo: installerData)?.path == "/Users/test/Downloads/App.dmg",
                "hdiutil plist maps the canonical mount path back to its disk image")
            suite.expect(DiskImageInstallerSupport.imageURL(
                mountedAt: URL(fileURLWithPath: "/tmp/Other Mount"),
                hdiutilInfo: installerData) == nil,
                "an unrelated mounted volume is never treated as the disk image")
        } else {
            suite.expect(false, "disk image installer plist fixture can be encoded")
        }
        suite.expect(DiskImageInstallerSupport.destinationURL(
            for: URL(fileURLWithPath: "/Volumes/Installer/Example.app"),
            applicationsURL: URL(fileURLWithPath: "/Applications", isDirectory: true))?.path
            == "/Applications/Example.app",
            "a top-level app gets one fixed Applications destination")
        suite.expect(DiskImageInstallerSupport.destinationURL(
            for: URL(fileURLWithPath: "/Volumes/Installer/Example.app"),
            applicationsURL: URL(fileURLWithPath: "/Users/test/Applications",
                                 isDirectory: true))?.path
            == "/Users/test/Applications/Example.app",
            "the installer support accepts the current user's Applications directory")
        suite.expect(DiskImageInstallerSupport.applicationsDomain(useUserApplications: false)
                == .localDomainMask
                && DiskImageInstallerSupport.applicationsDomain(useUserApplications: true)
                == .userDomainMask,
               "the disk image setting selects the system or user application domain")
        suite.expect(DiskImageInstallerSupport.collisionDomains(useUserApplications: false)
                == [.localDomainMask]
                && DiskImageInstallerSupport.collisionDomains(useUserApplications: true)
                == [.localDomainMask, .userDomainMask],
               "only the opt-in installer checks both application domains for collisions")
        let installerDestinations = DiskImageInstallerSupport.destinationURLs(
            for: URL(fileURLWithPath: "/Volumes/Installer/Example.app"),
            applicationsURLs: [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/Users/test/Applications", isDirectory: true),
            ])
        suite.expect(installerDestinations?.map(\.path) == [
            "/Applications/Example.app",
            "/Users/test/Applications/Example.app",
        ], "the already-installed guard covers both application directories")
        suite.expect(DiskImageInstallerSupport.destinationURLs(
            for: URL(fileURLWithPath: "/Volumes/Installer/Example.app"),
            applicationsURLs: []) == nil,
            "missing application-domain resolutions fail closed")
        let installerFixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorss-installer-\(UUID().uuidString)", isDirectory: true)
        do {
            let fm = FileManager.default
            defer { try? fm.removeItem(at: installerFixture) }
            let excluded = installerFixture.appendingPathComponent("build", isDirectory: true)
            let scratch = installerFixture.appendingPathComponent("scratch", isDirectory: true)
            try fm.createDirectory(at: excluded, withIntermediateDirectories: true)
            let alias = installerFixture.appendingPathComponent("linked-build")
            try fm.createSymbolicLink(at: alias, withDestinationURL: excluded)
            let marker = excluded.appendingPathComponent(".vorssaint-no-install")
            try Data().write(to: marker)
            func offers(_ relative: String, browsable: Bool? = true) -> Bool {
                DiskImageInstallerSupport.offersInstall(volumeIsBrowsable: browsable,
                    imageURL: installerFixture.appendingPathComponent(relative), temporaryDirectories: [scratch])
            }
            suite.expect(!offers("build/nested/App.dmg") && !offers("linked-build/App.dmg")
                         && !offers("scratch/App.dmg"), "excluded and temporary directories include their descendants and aliases")
            suite.expect(offers("build-backup/App.dmg") && offers("scratchpad/App.dmg") && offers("Desktop/App.dmg"),
                         "similarly named siblings and manual images remain available")
            suite.expect(!offers("Desktop/App.dmg", browsable: false) && !offers("Desktop/App.dmg", browsable: nil),
                         "hidden mounts and mounts with unknown visibility are not offered")
            try fm.removeItem(at: marker)
            suite.expect(offers("build/nested/App.dmg"), "removing a folder exclusion restores its manual installs")
        } catch {
            suite.expect(false, "could not create the disk image exclusion fixture: \(error)")
        }
        let installerFM = InstallerFileManager(root: installerFixture)
        let installerApp = URL(fileURLWithPath: "/Volumes/Installer/Example.app")
        let missingUserDestination = installerFM.userApplications!
            .appendingPathComponent("Example.app", isDirectory: true)
        let missingFolderCollisions = DiskImageInstallerSupport.collisionURLs(
            for: installerApp, useUserApplications: true, fileManager: installerFM)
        suite.expect(missingFolderCollisions?.contains(missingUserDestination) == true
                && missingFolderCollisions?.allSatisfy { !installerFM.fileExists(atPath: $0.path) } == true,
               "a missing home Applications folder still allows an install candidate")
        suite.expect(!installerFM.fileExists(atPath: installerFixture.path),
               "detecting an install candidate never creates the home Applications folder")
        installerFM.userApplications = nil
        suite.expect(DiskImageInstallerSupport.collisionURLs(
            for: installerApp, useUserApplications: true, fileManager: installerFM) == nil,
            "an unavailable user search path fails closed for opted-in installs")
        suite.expect(DiskImageInstallerSupport.collisionURLs(
            for: installerApp, useUserApplications: false, fileManager: installerFM)?.count == 1,
            "default installs do not depend on the user's application search path")
        suite.expect(DiskImageInstallerSupport.destinationURL(
            for: URL(fileURLWithPath: "/Volumes/Installer/.Hidden.app"),
            applicationsURL: URL(fileURLWithPath: "/Applications", isDirectory: true)) == nil,
            "hidden app bundles cannot create hidden Applications entries")
        suite.expect(DiskImageInstallerSupport.displayName(
            preferred: "  Example\nApp\u{0007}  ",
            appURL: URL(fileURLWithPath: "/Volumes/Installer/Fallback.app")) == "Example App",
            "untrusted bundle names are flattened before entering an alert")

        // MARK: Fan Control safety policy

        suite.expect(FanControlPolicy.coolingDuration == 15 * 60
                && FanControlPolicy.heartbeatLimit < 10,
               "the legacy session stays bounded while current control loses ownership quickly")
        suite.expect(FanControlPolicy.isAutomaticMode(0)
                && FanControlPolicy.isAutomaticMode(3)
                && !FanControlPolicy.isAutomaticMode(1)
                && !FanControlPolicy.isAutomaticMode(2)
                && !FanControlPolicy.isAutomaticMode(.max),
               "fan ownership accepts firmware automatic modes and rejects manual or unknown modes")
        suite.expect(FanControlPolicy.fanCount(from: 1) == 1
                && FanControlPolicy.fanCount(from: 8) == 8
                && FanControlPolicy.fanCount(from: 0) == nil
                && FanControlPolicy.fanCount(from: 9) == nil
                && FanControlPolicy.fanCount(from: 1.5) == nil
                && FanControlPolicy.fanCount(from: .nan) == nil,
               "fan discovery accepts only a small integral hardware count")
        suite.expect(FanControlPolicy.validBounds(minimum: 1_200, maximum: 5_800)
                && !FanControlPolicy.validBounds(minimum: -1, maximum: 5_800)
                && !FanControlPolicy.validBounds(minimum: 5_800, maximum: 5_800)
                && !FanControlPolicy.validBounds(minimum: 1_200, maximum: 25_000),
               "fan bounds must be finite, ordered and physically sane")
        suite.expect(FanControlPolicy.validReading(0)
                && FanControlPolicy.validReading(8_000)
                && !FanControlPolicy.validReading(-1)
                && !FanControlPolicy.validReading(.infinity),
               "fan readings stay within a safe display and verification range")
        suite.expect(FanControlPolicy.minimumCoolingLevel == 0
                && FanControlPolicy.maximumCoolingLevel == 100
                && FanControlPolicy.defaultCoolingLevel == 100
                && FanControlPolicy.validCoolingLevel(0)
                && FanControlPolicy.validCoolingLevel(55)
                && FanControlPolicy.validCoolingLevel(100)
                && !FanControlPolicy.validCoolingLevel(-5)
                && !FanControlPolicy.validCoolingLevel(26),
               "manual cooling accepts the full bounded five-percent scale")
        suite.expect(FanControlPolicy.coolingTargetRPM(minimum: 1_200, maximum: 5_800,
                                                 level: 0) == 1_200
                && FanControlPolicy.coolingTargetRPM(minimum: 1_200, maximum: 5_800,
                                                     level: 25) == 2_350
                && FanControlPolicy.coolingTargetRPM(minimum: 1_200, maximum: 5_800,
                                                     level: 100) == 5_800
                && FanControlPolicy.coolingTargetRPM(minimum: 5_800, maximum: 5_800,
                                                     level: 100) == nil,
               "manual targets map the full percentage scale into reported hardware bounds")
        suite.expect(FanControlPolicy.targetRPMMatches(target: 3_121, expected: 3_121)
                && FanControlPolicy.targetRPMMatches(target: 3_122, expected: 3_121)
                && FanControlPolicy.targetRPMMatches(target: 1_201.5, expected: 1_200)
                && !FanControlPolicy.targetRPMMatches(target: 3_500, expected: 3_121)
                && !FanControlPolicy.targetRPMMatches(target: 1_205, expected: 1_200)
                && !FanControlPolicy.targetRPMMatches(target: .nan, expected: 1_200),
               "fan target verification allows a narrow tolerance and rejects stale or malformed targets")
        suite.expect(FanControlPolicy.forceTestSatisfied(keyExists: false, writeSucceeded: false)
                && FanControlPolicy.forceTestSatisfied(keyExists: false, writeSucceeded: true)
                && FanControlPolicy.forceTestSatisfied(keyExists: true, writeSucceeded: true)
                && !FanControlPolicy.forceTestSatisfied(keyExists: true, writeSucceeded: false),
               "the manual-mode fallback needs the force-test override only where the Mac exposes it")
        suite.expect(!FanControlPolicy.helperTeamChanged(storedTeamID: "", currentTeamID: "3U8MF2VWAW"),
               "a first registration has no stored team to replace")
        suite.expect(!FanControlPolicy.helperTeamChanged(storedTeamID: "3U8MF2VWAW",
                                                         currentTeamID: "3U8MF2VWAW"),
               "the registered daemon stays registered while its team is unchanged")
        suite.expect(FanControlPolicy.helperTeamChanged(storedTeamID: "3D485NHW29",
                                                        currentTeamID: "3U8MF2VWAW"),
               "a daemon from another signing team has to be registered again")

        let defaultCurve = FanControlConfiguration.defaultCurve
        suite.expect(FanControlPolicy.validConfiguration(.manual(level: 0))
                && FanControlPolicy.validConfiguration(.manual(level: 100))
                && FanControlPolicy.validConfiguration(.curve([defaultCurve]))
                && FanControlPolicy.validConfiguration(.adaptive())
                && FanControlPolicy.interpolatedCoolingLevel(points: defaultCurve.points,
                                                             temperature: 40) == 0
                && FanControlPolicy.interpolatedCoolingLevel(points: defaultCurve.points,
                                                             temperature: 60) == 50
                && FanControlPolicy.interpolatedCoolingLevel(points: defaultCurve.points,
                                                             temperature: 61) == 55
                && FanControlPolicy.interpolatedCoolingLevel(points: defaultCurve.points,
                                                             temperature: 80) == 100,
               "the default curve starts at 50 degrees, reaches maximum at 70 and rounds safely up")

        let adaptiveFans = [
            FanControlFanReading(index: 0, actualRPM: 2_100,
                                 minimumRPM: 1_500, maximumRPM: 5_500,
                                 targetRPM: 2_100, isManuallyControlled: true),
            FanControlFanReading(index: 1, actualRPM: 2_100,
                                 minimumRPM: 1_500, maximumRPM: 5_500,
                                 targetRPM: 2_100, isManuallyControlled: true),
        ]
        // The shape tests keep a fixed tuning, so retuning the presets leaves them alone.
        let reference = FanControlAdaptiveSettings(sweetSpotLevel: 15, maximumLevel: 100,
                                                   rampStartTemperature: 55,
                                                   maximumTemperature: 90)
        func tuned(_ sweetSpot: Int, _ maximum: Int,
                   _ rampStart: Int = 55, _ maximumTemperature: Int = 90) -> FanControlAdaptiveSettings {
            FanControlAdaptiveSettings(sweetSpotLevel: sweetSpot, maximumLevel: maximum,
                                       rampStartTemperature: rampStart,
                                       maximumTemperature: maximumTemperature)
        }
        let legacyQuiet = tuned(10, 80, 60, 95)
        suite.expect(near(FanControlAdaptivePolicy.baseLevel(temperature: 40, settings: reference), 0)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 45, settings: reference), 0)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 50, settings: reference), 0.075)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 55, settings: reference), 0.15)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 72.5, settings: reference), 0.575)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 90, settings: reference), 1)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 95, settings: reference), 1),
               "adaptive control idles at the fan minimum, reaches the sweet spot at 55 and the maximum at 90 degrees")
        suite.expect(FanControlAdaptiveProfile.allCases.allSatisfy {
                        FanControlPolicy.validConfiguration(.adaptive($0.settings))
                            && FanControlAdaptiveProfile(matching: $0.settings) == $0
                    }
                && FanControlAdaptiveProfile(matching: tuned(20, 80)) == nil
                && !FanControlPolicy.validConfiguration(.adaptive(tuned(80, 80)))
                && !FanControlPolicy.validConfiguration(.adaptive(tuned(15, 105)))
                && !FanControlPolicy.validConfiguration(.adaptive(tuned(15, 100, 55, 62)))
                && !FanControlPolicy.validConfiguration(.adaptive(tuned(15, 100, 55, 101)))
                && FanControlAdaptivePolicy.normalized(tuned(80, 80)) == .balanced
                && FanControlAdaptivePolicy.normalized(tuned(20, 80)) == tuned(20, 80),
               "adaptive profiles are valid tunings, and a tuning the fans or the chip cannot honor is refused")
        suite.expect(near(FanControlAdaptivePolicy.baseLevel(temperature: 60,
                                                             settings: tuned(20, 80, 60, 95)), 0.2)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 77.5,
                                                           settings: tuned(20, 80, 60, 95)), 0.5)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 95,
                                                           settings: tuned(20, 80, 60, 95)), 0.8)
                && near(FanControlAdaptivePolicy.baseLevel(temperature: 50,
                                                           settings: tuned(20, 80, 60, 95)), 0),
               "adaptive tuning moves the sweet spot, the maximum and both thresholds")
        suite.expect(FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                       fraction: 0.15) == 2_100
                && FanControlPolicy.coolingTargetRPM(minimum: 1_200, maximum: 6_000,
                                                     fraction: 0.15) == 1_920
                && FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                     fraction: 0) == 1_500
                && FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                     fraction: 1) == 5_500
                && FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                     fraction: 1.01) == nil
                && FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                     fraction: -0.01) == nil
                && FanControlPolicy.coolingTargetRPM(minimum: 1_500, maximum: 5_500,
                                                     fraction: .nan) == nil,
               "an adaptive level maps onto each fan's own range and can never leave it")
        let startTarget = FanControlAdaptiveController().nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 60)],
            settings: tuned(20, 80, 60, 95),
            now: 0
        )
        suite.expect(near(startTarget, 0.2),
                     "adaptive controller holds the configured sweet spot at the start temperature")
        let sensorPriorityTarget = FanControlAdaptiveController().nextLevel(
            temperatures: [
                .init(source: .hottestSoC, celsius: 66),
                .init(source: .averageCPU, celsius: 55),
            ],
            settings: reference, now: 0
        )
        suite.expect(near(sensorPriorityTarget, 0.15),
                     "adaptive control follows CPU Core Average while the hottest sensor stays within its usual spread")
        let hotspotReadings: [FanControlTemperatureReading] = [
            .init(source: .hottestSoC, celsius: 85),
            .init(source: .averageCPU, celsius: 55),
        ]
        suite.expect(near(FanControlAdaptiveController().nextLevel(temperatures: hotspotReadings,
                                                                    settings: reference, now: 0), 0.575)
                && FanControlAdaptivePolicy.hotspotLeads(hotspotReadings, settings: reference)
                && !FanControlAdaptivePolicy.hotspotLeads([
                    .init(source: .hottestSoC, celsius: 66),
                    .init(source: .averageCPU, celsius: 55),
                ], settings: reference)
                && !FanControlAdaptivePolicy.hotspotLeads([
                    .init(source: .averageCPU, celsius: 85),
                ], settings: reference),
               "adaptive control answers a hotspot far above the CPU Core Average and can tell when it leads")
        func guardedLevel(_ temperature: Double, hotspot: Double?,
                          settings: FanControlAdaptiveSettings = reference) -> Double? {
            FanControlAdaptivePolicy.baseLevel(temperature: temperature,
                                               hotspotTemperature: hotspot,
                                               settings: settings)
        }
        suite.expect(near(guardedLevel(55, hotspot: 69), 0.15)
                && near(guardedLevel(55, hotspot: 70), 0.15)
                && near(guardedLevel(55, hotspot: 85), 0.575)
                && near(guardedLevel(55, hotspot: 100), 1)
                && near(guardedLevel(55, hotspot: 120), 1)
                && near(guardedLevel(90, hotspot: 60), 1)
                && near(guardedLevel(60, hotspot: 61), 0.15 + 0.85 * 5 / 35)
                && near(guardedLevel(40, hotspot: 69), 0)
                && near(guardedLevel(50, hotspot: 69), 0.075),
               "the hotspot guard starts fifteen degrees above the ramp, only ever raises the level and leaves the quiet range alone")
        suite.expect(near(guardedLevel(50, hotspot: 96, settings: tuned(15, 100, 92, 100)), 0.575)
                && near(guardedLevel(50, hotspot: 100, settings: legacyQuiet), 0.8)
                && near(guardedLevel(50, hotspot: 87.5, settings: legacyQuiet), 0.45)
                && near(guardedLevel(55, hotspot: .nan), 0.15)
                && near(guardedLevel(55, hotspot: 200), 0.15),
               "the hotspot guard reaches the maximum by 100 degrees whatever the thresholds and ignores an implausible reading")
        suite.expect(FanControlAdaptivePolicy.hotspotTemperature(from: [
                        .init(source: .averageCPU, celsius: 95),
                        .init(source: .averageSoC, celsius: 95),
                        .init(source: .hottestCPU, celsius: 71),
                        .init(source: .hottestGPU, celsius: 78),
                        .init(source: .hottestSoC, celsius: 78),
                    ]) == 78
                && FanControlAdaptivePolicy.hotspotTemperature(from: [
                    .init(source: .hottestGPU, celsius: 200),
                    .init(source: .hottestCPU, celsius: 64),
                ]) == 64
                && FanControlAdaptivePolicy.hotspotTemperature(from: [
                    .init(source: .averageCPU, celsius: 70),
                ]) == nil,
               "the hotspot is the hottest chip sensor and ignores averages and implausible readings")
        let legacyAdaptiveJSON = #"{"curves":[],"manualLevel":100,"mode":"adaptive"}"#
        let decodedLegacyAdaptive = legacyAdaptiveJSON.data(using: .utf8)
            .flatMap { try? JSONDecoder().decode(FanControlConfiguration.self, from: $0) }
        suite.expect(decodedLegacyAdaptive == .adaptive(.balanced),
                     "a configuration stored without adaptive tuning decodes with the balanced profile")
        let adaptiveController = FanControlAdaptiveController()
        let lowTarget = adaptiveController.nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 40)],
            settings: reference, now: 0
        )
        let fastRiseTarget = adaptiveController.nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 65)],
            settings: reference, now: 1
        )
        suite.expect(lowTarget == 0
                && fastRiseTarget == 0,
               "adaptive control ignores a short CPU temperature spike")
        let urgentController = FanControlAdaptiveController()
        _ = urgentController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 40)], settings: reference, now: 0)
        let urgentAverage = urgentController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 91)], settings: reference, now: 1)
        urgentController.reset()
        _ = urgentController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 40),
                           .init(source: .hottestCPU, celsius: 50)], settings: reference, now: 0)
        let belowUrgentHotspot = urgentController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 40),
                           .init(source: .hottestCPU, celsius: 99)], settings: reference, now: 1)
        let urgentHotspot = urgentController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 40),
                           .init(source: .hottestCPU, celsius: 100)], settings: reference, now: 2)
        suite.expect(urgentAverage == 1
                && (belowUrgentHotspot ?? 1) < 0.1
                && urgentHotspot == 1,
               "readings that already call for the maximum speed skip the filters and the ramp")

        let adaptiveSnapshot = FanControlSnapshot(
            fans: adaptiveFans,
            isCooling: true,
            endsAt: nil,
            stopReason: nil,
            coolingLevel: nil,
            configuration: .adaptive(),
            temperatures: [.init(source: .hottestSoC, celsius: 55)]
        )
        var history = FanControlHistory(capacity: 2)
        history.append(snapshot: adaptiveSnapshot, timestamp: 10)
        var warmerSnapshot = adaptiveSnapshot
        warmerSnapshot.temperatures = [.init(source: .hottestSoC, celsius: 60)]
        warmerSnapshot.fans = adaptiveFans.map {
            FanControlFanReading(index: $0.index, actualRPM: 2_050,
                                 minimumRPM: $0.minimumRPM, maximumRPM: $0.maximumRPM,
                                 targetRPM: 2_250, isManuallyControlled: true)
        }
        history.append(snapshot: warmerSnapshot, timestamp: 11)
        history.append(snapshot: warmerSnapshot, timestamp: 12)
        suite.expect(history.samples.count == 2
                && history.samples.first?.timestamp == 11
                && history.samples.last?.temperature == 60
                && history.samples.last?.actualRPM == 2_050,
               "adaptive history keeps a bounded temperature and RPM window")
        var systemSnapshot = warmerSnapshot
        systemSnapshot.configuration = FanControlConfiguration(mode: .system,
                                                               manualLevel: 100,
                                                               curves: [])
        history.append(snapshot: systemSnapshot, timestamp: 13)
        suite.expect(history.samples.count == 2,
                     "adaptive history ignores snapshots outside adaptive cooling")
        adaptiveController.reset()
        let warmTarget = adaptiveController.nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 85)],
            settings: reference, now: 0
        )
        let coolingTarget = adaptiveController.nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 40)],
            settings: reference, now: 1
        )
        suite.expect(near(warmTarget, 0.15 + 0.85 * 30 / 35)
                && near(coolingTarget, 0.15 + 0.85 * 30 / 35 - 0.015),
               "adaptive control lowers the fans gradually to avoid audible oscillation")
        // A running control is retuned in place: a lower maximum is approached
        // at the fall rate instead of being dropped onto.
        var retunedSettings = legacyQuiet
        retunedSettings.sensitivity = .standard
        let retunedTarget = adaptiveController.nextLevel(
            temperatures: [.init(source: .hottestSoC, celsius: 85)],
            settings: retunedSettings,
            now: 2
        )
        suite.expect(near(retunedTarget, 0.15 + 0.85 * 30 / 35 - 0.03),
                     "retuning a running adaptive control ramps to the new settings")
        // Ticks are never exactly one second apart. Falling by less than the write
        // deadband per tick must not stall the descent.
        let jitterController = FanControlAdaptiveController()
        var jitterUptime = 0.0
        _ = jitterController.nextLevel(
            temperatures: [.init(source: .averageCPU, celsius: 85)],
            settings: reference, now: jitterUptime
        )
        var jitterTarget: Double?
        for _ in 0..<40 {
            jitterUptime += 0.6
            jitterTarget = jitterController.nextLevel(
                temperatures: [.init(source: .averageCPU, celsius: 40)],
                settings: reference, now: jitterUptime
            )
        }
        suite.expect((jitterTarget ?? .infinity) < 0.55,
                     "adaptive control keeps lowering the fans when a tick moves less than the write deadband")
        let evenTicks = FanControlAdaptiveController()
        let sparseTicks = FanControlAdaptiveController()
        for (index, uptime) in [0.0, 1.0, 2.0].enumerated() {
            _ = evenTicks.nextLevel(
                temperatures: [.init(source: .averageCPU, celsius: index == 0 ? 40 : 80)],
                settings: reference, now: uptime
            )
        }
        for (index, uptime) in [0.0, 2.0].enumerated() {
            _ = sparseTicks.nextLevel(
                temperatures: [.init(source: .averageCPU, celsius: index == 0 ? 40 : 80)],
                settings: reference, now: uptime
            )
        }
        suite.expect(near(evenTicks.filteredTemperature,
                          sparseTicks.filteredTemperature ?? .nan, tolerance: 1e-9),
                     "the adaptive temperature filter follows elapsed time, not the number of ticks")
        let risingFilter = FanControlAdaptiveController()
        let fallingFilter = FanControlAdaptiveController()
        _ = risingFilter.nextLevel(temperatures: [.init(source: .averageCPU, celsius: 50)], settings: reference, now: 0)
        _ = risingFilter.nextLevel(temperatures: [.init(source: .averageCPU, celsius: 70)], settings: reference, now: 5)
        _ = fallingFilter.nextLevel(temperatures: [.init(source: .averageCPU, celsius: 70)], settings: reference, now: 0)
        _ = fallingFilter.nextLevel(temperatures: [.init(source: .averageCPU, celsius: 50)], settings: reference, now: 5)
        suite.expect((risingFilter.filteredTemperature ?? 0) - 50
                        > 70 - (fallingFilter.filteredTemperature ?? 0) + 1,
                     "the adaptive filter follows rising heat sooner than it lets go of it")
        func levelAfterHeat(_ sensitivity: FanControlAdaptiveSensitivity) -> Double {
            var settings = reference
            settings.sensitivity = sensitivity
            let controller = FanControlAdaptiveController()
            var level = 0.0
            for tick in 0..<20 {
                level = controller.nextLevel(
                    temperatures: [.init(source: .averageCPU, celsius: tick < 5 ? 45 : 75)],
                    settings: settings, now: Double(tick)) ?? 0
            }
            return level
        }
        suite.expect(levelAfterHeat(.relaxed) < levelAfterHeat(.standard)
                && levelAfterHeat(.standard) < levelAfterHeat(.responsive)
                && FanControlAdaptiveSensitivity.allCases.allSatisfy {
                    FanControlPolicy.validConfiguration(.adaptive(
                        FanControlAdaptiveSettings(sweetSpotLevel: 15, maximumLevel: 100,
                                                   rampStartTemperature: 55,
                                                   maximumTemperature: 90, sensitivity: $0)))
                },
               "a more responsive adaptive control follows the same heat sooner")
        let legacySettingsJSON = #"{"curves":[],"manualLevel":100,"mode":"adaptive","adaptive":{"sweetSpotLevel":15,"maximumLevel":100,"rampStartTemperature":55,"maximumTemperature":90}}"#
        let decodedLegacySettings = legacySettingsJSON.data(using: .utf8)
            .flatMap { try? JSONDecoder().decode(FanControlConfiguration.self, from: $0) }
        suite.expect(decodedLegacySettings == .adaptive(reference),
                     "adaptive tuning stored without a sensitivity keeps the standard response")
        func settledTarget(from start: Double, to end: Double) -> Double? {
            let controller = FanControlAdaptiveController()
            var uptime = 0.0
            var target: Double?
            for step in 0..<520 {
                target = controller.nextLevel(
                    temperatures: [.init(source: .averageCPU, celsius: step < 120 ? start : end)],
                    settings: reference, now: uptime
                )
                uptime += 1
            }
            return target
        }
        let approachTemperatures = Array(stride(from: 60.0, through: 75.0, by: 1.0))
        suite.expect(approachTemperatures.allSatisfy { settledTarget(from: $0, to: 95) == 1 }
                && approachTemperatures.allSatisfy { settledTarget(from: $0, to: 40) == 0 },
               "adaptive control settles exactly on its maximum and on the fan minimum, however it got there")
        let wobbleController = FanControlAdaptiveController()
        var wobbleTargets: [Double] = []
        for tick in 0..<120 {
            wobbleTargets.append(wobbleController.nextLevel(
                temperatures: [.init(source: .averageCPU,
                                     celsius: 70 + (tick.isMultiple(of: 2) ? 0.3 : -0.3))],
                settings: reference, now: Double(tick)
            ) ?? 0)
        }
        suite.expect(Set(wobbleTargets).count == 1,
                     "adaptive control does not rewrite the fan target for sensor wobble")
        func hotspotRun(hotTicks: Range<Int>, total: Int) -> Double? {
            let controller = FanControlAdaptiveController()
            var target: Double?
            for tick in 0..<total {
                let hot = hotTicks.contains(tick) ? 90.0 : 60.0
                target = controller.nextLevel(
                    temperatures: [.init(source: .averageCPU, celsius: 55),
                                   .init(source: .hottestCPU, celsius: hot),
                                   .init(source: .hottestSoC, celsius: hot)],
                    settings: reference, now: Double(tick)
                )
            }
            return target
        }
        suite.expect((hotspotRun(hotTicks: 30..<120, total: 120) ?? 0) > 0.68
                && near(hotspotRun(hotTicks: 30..<33, total: 60), 0.15),
               "a sustained hotspot raises the level while the average sits at the sweet spot, a brief one does not")
        let coolingTemperature = [
            FanControlTemperatureReading(source: .hottestSoC, celsius: 59),
        ]
        suite.expect(FanControlPolicy.curveCoolingLevel(curves: [defaultCurve],
                                                  temperatures: coolingTemperature,
                                                  previousLevel: 50) == 50
                && FanControlPolicy.curveCoolingLevel(
                    curves: [defaultCurve],
                    temperatures: [.init(source: .hottestSoC, celsius: 57)],
                    previousLevel: 50
                ) == 45,
               "a cooling curve uses two-degree hysteresis before lowering fan speed")
        let cpuCurve = FanControlCurve(
            sensor: .averageCPU,
            points: [FanControlCurvePoint(temperature: 40, coolingLevel: 0),
                     FanControlCurvePoint(temperature: 80, coolingLevel: 80)]
        )
        let curveTemperatures = [
            FanControlTemperatureReading(source: .hottestSoC, celsius: 54),
            FanControlTemperatureReading(source: .averageCPU, celsius: 70),
        ]
        suite.expect(FanControlPolicy.curveCoolingLevel(curves: [defaultCurve, cpuCurve],
                                                  temperatures: curveTemperatures) == 60
                && FanControlPolicy.curveCoolingLevel(curves: [defaultCurve, cpuCurve],
                                                      temperatures: [curveTemperatures[0]]) == nil,
               "several temperature rules use their highest demand and require every selected sensor")
        // An idle M1 Pro GPU answered 0 and 9.2 °C from Tg04/Tg05/Tg0C/Tg0D
        // while its cores sat in the forties, which ended five-sensor curves.
        let m1Pro = "MacBookPro18,3"
        let sleepingGPU: [(key: String, value: Double?)] = [
            ("Tg04", 0), ("Tg05", 9.2), ("Tg0C", 0), ("Tg0D", 9.2),
        ]
        suite.expect(FanControlPolicy.gpuIsPoweredDown(modelIdentifier: m1Pro, readings: sleepingGPU)
                && !FanControlPolicy.gpuIsPoweredDown(modelIdentifier: "MacBookPro17,1", readings: sleepingGPU)
                && !FanControlPolicy.gpuIsPoweredDown(modelIdentifier: nil, readings: sleepingGPU)
                && !FanControlPolicy.gpuIsPoweredDown(modelIdentifier: m1Pro, readings: [])
                && !FanControlPolicy.gpuIsPoweredDown(modelIdentifier: m1Pro,
                                                      readings: sleepingGPU + [("Tg1b", nil)]),
               "only the verified M1 Pro and its four measured GPU keys qualify for sleep detection")
        let invalidGPUAnswers: [Double?] = [nil, .nan, .infinity, -1, 0, 5, 9.3, 45, 125]
        for invalid in invalidGPUAnswers {
            var readings = sleepingGPU
            readings[3].value = invalid
            suite.expect(!FanControlPolicy.gpuIsPoweredDown(modelIdentifier: m1Pro, readings: readings),
                         "missing or unexpected answers do not establish GPU sleep")
        }
        let m1Cores = [("Tp01", 45.0), ("Tp05", 47.3), ("Tp09", 46.6)].map { (key: $0.0, value: $0.1) }
        let sleepingTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: m1Cores, gpuReadings: sleepingGPU.compactMap(\.value),
            platform: .appleM1Family
        )
        suite.expect(!sleepingTemperatures.contains { $0.source == .hottestGPU }
                && sleepingTemperatures.first { $0.source == .hottestSoC }?.celsius == 47.3,
               "a sleeping GPU contributes no measured GPU or SoC temperature")
        let fiveSensorCurves = FanControlTemperatureSource.allCases.map {
            FanControlCurve(sensor: $0,
                            points: [FanControlCurvePoint(temperature: 20, coolingLevel: 50),
                                     FanControlCurvePoint(temperature: 60, coolingLevel: 100)])
        }
        let gpuCurve = FanControlCurve(sensor: .hottestGPU,
                                       points: [.init(temperature: 25, coolingLevel: 35),
                                                .init(temperature: 60, coolingLevel: 100)])
        suite.expect(FanControlPolicy.curveCoolingLevel(curves: [gpuCurve], temperatures: [],
                                                      gpuPoweredDown: true, previousLevel: 95) == 35
                && FanControlPolicy.curveCoolingLevel(curves: [gpuCurve, cpuCurve], temperatures: [],
                                                      gpuPoweredDown: true) == nil,
               "a sleeping GPU requests its own first curve level and cannot substitute for a missing CPU")
        suite.expect(FanControlPolicy.curveCoolingLevel(curves: fiveSensorCurves,
                                                       temperatures: sleepingTemperatures,
                                                       gpuPoweredDown: true,
                                                       previousLevel: 90) == 90
                && FanControlPolicy.curveCoolingLevel(curves: fiveSensorCurves,
                                                      temperatures: sleepingTemperatures,
                                                      previousLevel: 90) == nil,
               "a sleeping GPU keeps a curve on every sensor running, while a failed GPU sensor still stops it")
        let duplicateCurves = [defaultCurve,
                               FanControlCurve(sensor: .hottestSoC, points: cpuCurve.points)]
        let descendingCurve = FanControlCurve(
            sensor: .averageCPU,
            points: [FanControlCurvePoint(temperature: 50, coolingLevel: 80),
                     FanControlCurvePoint(temperature: 70, coolingLevel: 40)]
        )
        suite.expect(!FanControlPolicy.validCurves(duplicateCurves)
                && !FanControlPolicy.validCurves([descendingCurve])
                && FanControlConfiguration.decodeCurves(
                    FanControlConfiguration.encodeCurves([defaultCurve]) ?? "") == [defaultCurve]
                && FanControlConfiguration.decodeCurves("not json") == nil,
               "stored curves reject duplicate sensors, unsafe slopes and malformed data")
        let resumedManual = FanControlConfiguration.manual(level: 100)
        let resumedCurves = FanControlConfiguration.curve([defaultCurve, cpuCurve])
        let resumedAdaptive = FanControlConfiguration.adaptive()
        suite.expect(FanControlConfiguration.decodeResume(
                    FanControlConfiguration.encodeResume(resumedManual) ?? "") == resumedManual
                && FanControlConfiguration.decodeResume(
                    FanControlConfiguration.encodeResume(resumedCurves) ?? "") == resumedCurves,
               "a resumed manual speed or curve comes back exactly as the user applied it")
        suite.expect(FanControlConfiguration.decodeResume(
                    FanControlConfiguration.encodeResume(resumedAdaptive) ?? "") == resumedAdaptive,
               "adaptive control can resume with its algorithm instead of a stored curve")
        suite.expect(FanControlConfiguration.encodeResume(
                    FanControlConfiguration(mode: .system, manualLevel: 100, curves: [])) == nil
                && FanControlConfiguration.encodeResume(.manual(level: 37)) == nil
                && FanControlConfiguration.encodeResume(.curve([descendingCurve])) == nil
                && FanControlConfiguration.decodeResume(
                    #"{"curves":[],"manualLevel":100,"mode":"system"}"#) == nil
                && FanControlConfiguration.decodeResume(
                    #"{"curves":[],"manualLevel":37,"mode":"manual"}"#) == nil
                && FanControlConfiguration.decodeResume("") == nil
                && FanControlConfiguration.decodeResume("not json") == nil,
               "only a valid manual speed or curve is ever kept or brought back after a restart")
        FanControlResumeContract.run(suite)
        FanControlRecoveryContract.run(suite)
        FanControlHardwareContract.run(suite)
        let legacySnapshotData = Data(#"{"fans":[],"isCooling":false,"temperatures":[{"source":"hottestCPU","celsius":45}]}"#.utf8)
        let legacySnapshot = try? JSONDecoder().decode(FanControlSnapshot.self, from: legacySnapshotData)
        suite.expect(legacySnapshot?.availableTemperatureSources == [.hottestCPU],
                     "the panel offers only measured sources when an older helper omits the GPU sleep flag")
        var idleSnapshot = legacySnapshot ?? .empty
        idleSnapshot.gpuPoweredDown = true
        let encodedIdle = try? JSONEncoder().encode(idleSnapshot)
        let decodedIdle = encodedIdle.flatMap { try? JSONDecoder().decode(FanControlSnapshot.self, from: $0) }
        suite.expect(decodedIdle?.availableTemperatureSources == [.hottestCPU, .hottestGPU]
                        && decodedIdle?.temperatures == [.init(source: .hottestCPU, celsius: 45)],
                     "a sleeping GPU remains selectable after an IPC round trip without a temperature to display")
        let addedPoints = FanControlPolicy.addingCurvePoint(to: defaultCurve.points)
        suite.expect(FanControlPolicy.nextCurvePoint(for: defaultCurve.points) == FanControlCurvePoint(temperature: 60, coolingLevel: 50)
                && addedPoints == [
                    FanControlCurvePoint(temperature: 50, coolingLevel: 0),
                    FanControlCurvePoint(temperature: 60, coolingLevel: 50),
                    FanControlCurvePoint(temperature: 70, coolingLevel: 100),
                ]
                && FanControlPolicy.validCurve(FanControlCurve(sensor: .hottestSoC, points: addedPoints ?? [])),
               "adding a fan curve point calculates the intermediate point and produces a valid sorted curve")
        var iterativePoints = defaultCurve.points
        while let next = FanControlPolicy.addingCurvePoint(to: iterativePoints) {
            iterativePoints = next
        }
        suite.expect(iterativePoints.count == FanControlPolicy.maximumCurvePointCount
                && FanControlPolicy.validCurve(FanControlCurve(sensor: .hottestSoC, points: iterativePoints))
                && FanControlPolicy.nextCurvePoint(for: iterativePoints) == nil
                && FanControlPolicy.addingCurvePoint(to: iterativePoints) == nil,
               "adding fan curve points fills up to the maximum point limit with strictly valid curves")
        let angledPoints: [FanControlCurvePoint] = [
            .init(temperature: 40, coolingLevel: 20),
            .init(temperature: 60, coolingLevel: 20),
            .init(temperature: 80, coolingLevel: 90),
        ]
        let clickedPoints = FanControlPolicy.addingCurvePoint(to: angledPoints, at: 64)
        suite.expect(clickedPoints == [angledPoints[0], angledPoints[1],
                                       .init(temperature: 64, coolingLevel: 35), angledPoints[2]]
                && FanControlPolicy.addingCurvePoint(to: angledPoints, at: 50) == [
                    angledPoints[0], .init(temperature: 50, coolingLevel: 20), angledPoints[1], angledPoints[2],
                ],
               "clicking the curve inserts a point at the chosen temperature and follows the segment's slope")
        suite.expect([39, 40, 60, 80, 81].allSatisfy {
            FanControlPolicy.addingCurvePoint(to: angledPoints, at: $0) == nil
        } && FanControlPolicy.addingCurvePoint(to: iterativePoints, at: 51) == nil,
               "clicking the curve cannot duplicate a point, extend an endpoint or exceed the point limit")
        let secondCurve = FanControlCurve(sensor: .averageCPU,
                                          points: defaultCurve.points)
        var updatedCurves = [defaultCurve, secondCurve]
        if let secondPoints = FanControlPolicy.addingCurvePoint(to: updatedCurves[1].points) {
            updatedCurves[1].points = secondPoints
        }
        let storedUpdatedCurves = FanControlConfiguration.decodeCurves(
            FanControlConfiguration.encodeCurves(updatedCurves) ?? ""
        )
        suite.expect(updatedCurves.count == 2
                && updatedCurves.first == defaultCurve
                && updatedCurves[1].points == addedPoints
                && storedUpdatedCurves == updatedCurves,
               "adding a point to the second fan curve preserves every valid stored curve")
        let m3FanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Te05", 44), ("Tf4E", 53), ("Tf4F", 76)],
            gpuReadings: [48],
            platform: .appleM3Family
        )
        suite.expectClose(m3FanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    53,
                    "M3 fan curves include the hottest mapped Tf CPU core")
        suite.expectClose(m3FanTemperatures.first { $0.source == .averageCPU }?.celsius ?? -1,
                    48.5,
                    "M3 fan curves exclude auxiliary Tf readings from the CPU average")
        let m4MaxPlatform = TemperatureSensorSelector.platform(
            brandString: "Apple M4 Max", modelIdentifier: "Mac16,5",
            performanceCoreCount: 10, efficiencyCoreCount: 4
        )
        let otherM4MaxConfigurations: [(String?, Int?, Int?)] = [
            ("Mac16,5", 12, 4), ("Mac16,6", 10, 4), ("Mac16,5", 10, 3),
            (nil, 10, 4), ("Mac16,5", nil, 4), ("Mac16,5", 10, nil),
            (nil, nil, nil),
        ]
        for (model, performance, efficiency) in otherM4MaxConfigurations {
            let platform = TemperatureSensorSelector.platform(
                brandString: "Apple M4 Max", modelIdentifier: model,
                performanceCoreCount: performance, efficiencyCoreCount: efficiency
            )
            let temperatures = FanControlPolicy.aggregatedTemperatures(
                cpuReadings: [("Tp01", 80), ("Te05", 60), ("Tpx5", 100), ("Tp3X", 110)],
                gpuReadings: [40], platform: platform
            )
            let expectedReadings: [(FanControlTemperatureSource, Double, Int)] = [
                (.hottestCPU, 80, 80), (.averageCPU, 70, 60),
                (.hottestSoC, 80, 80), (.averageSoC, 60, 40),
            ]
            for (source, expected, expectedLevel) in expectedReadings {
                suite.expectClose(temperatures.first { $0.source == source }?.celsius ?? -1,
                                  expected, "other M4 Max configurations preserve existing CPU and SoC fan inputs")
                let curve = FanControlCurve(sensor: source, points: [
                    .init(temperature: 40, coolingLevel: 0), .init(temperature: 90, coolingLevel: 100),
                ])
                suite.expect(FanControlPolicy.curveCoolingLevel(curves: [curve],
                                                               temperatures: temperatures) == expectedLevel,
                             "other M4 Max configurations keep CPU and SoC curves evaluable at their existing levels")
            }
            let auxiliaryOnly = FanControlPolicy.aggregatedTemperatures(
                cpuReadings: [("Tp0M", 88)], gpuReadings: [40], platform: platform
            )
            suite.expect(!auxiliaryOnly.contains { $0.source == .hottestCPU || $0.source == .averageCPU },
                         "other M4 Max configurations still require mapped readings for CPU fan inputs")
            suite.expectClose(auxiliaryOnly.first { $0.source == .hottestSoC }?.celsius ?? -1,
                              40, "missing mapped CPU readings retain the existing GPU-only SoC fallback")
        }
        for (name, sample) in [("loaded", M4MaxTemperatureFixtures.loaded),
                               ("parked", M4MaxTemperatureFixtures.parked),
                               ("idle", M4MaxTemperatureFixtures.idle)] {
            let temperatures = FanControlPolicy.aggregatedTemperatures(
                cpuReadings: sample.cpu + [("Tp3X", 110)],
                gpuReadings: sample.gpu, platform: m4MaxPlatform
            )
            suite.expectClose(temperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                              sample.hottest, "M4 Max hottest CPU uses measured \(name) regions")
            suite.expectClose(temperatures.first { $0.source == .averageCPU }?.celsius ?? -1,
                              sample.average, "M4 Max CPU mean excludes auxiliary and invalid \(name) readings")
            suite.expectClose(temperatures.first { $0.source == .hottestSoC }?.celsius ?? -1,
                              sample.hottest, "M4 Max hottest SoC excludes auxiliary CPU hotspots when \(name)")
            let hottestCurve = FanControlCurve(sensor: .hottestCPU,
                                              points: FanControlConfiguration.defaultCurve.points)
            suite.expect(FanControlPolicy.curveCoolingLevel(curves: [hottestCurve],
                                                           temperatures: temperatures) == sample.defaultLevel,
                         "M4 Max \(name) temperatures reach CPU curve evaluation")
            let balancedCurve = FanControlCurve(sensor: .hottestSoC, points: [
                .init(temperature: 60, coolingLevel: 0), .init(temperature: 95, coolingLevel: 100),
            ])
            suite.expect(FanControlPolicy.curveCoolingLevel(curves: [balancedCurve],
                                                           temperatures: temperatures) == sample.balancedLevel,
                         "M4 Max \(name) hottest SoC reaches shadow curve evaluation")
        }
        let m4MaxUnavailable = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Tex0", .nan), ("Tex1", .infinity), ("Tex2", 9), ("Tex3", 125),
                          ("Tpx0", 0), ("Tpx1", -4), ("Tp0M", 88)],
            gpuReadings: [51], platform: m4MaxPlatform
        )
        suite.expect(!m4MaxUnavailable.contains { $0.source == .hottestCPU || $0.source == .averageCPU },
                     "M4 Max fan CPU sources stay unavailable when no mapped region answers")
        suite.expectClose(m4MaxUnavailable.first { $0.source == .hottestSoC }?.celsius ?? -1,
                          51, "M4 Max SoC fallback preserves GPU-only readings")
        let missingCPUCurve = FanControlCurve(sensor: .hottestCPU,
                                             points: FanControlConfiguration.defaultCurve.points)
        suite.expect(FanControlPolicy.curveCoolingLevel(curves: [missingCPUCurve],
                                                       temperatures: m4MaxUnavailable) == nil,
                     "M4 Max CPU curves reject missing mapped readings instead of using auxiliaries")
        let m4MaxPartial = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Tex1", 53.234375), ("Tpx5", .nan), ("Tp0M", 88)],
            gpuReadings: [59], platform: m4MaxPlatform
        )
        suite.expectClose(m4MaxPartial.first { $0.source == .averageCPU }?.celsius ?? -1,
                          53.234375, "one valid M4 Max region remains a valid CPU curve input")
        suite.expectClose(m4MaxPartial.first { $0.source == .hottestSoC }?.celsius ?? -1,
                          59, "M4 Max hottest SoC still includes a genuinely hotter GPU")
        let unmappedFanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Tp00", 48), ("Tp0W", 113)],
            gpuReadings: [],
            platform: .unmappedAppleSilicon
        )
        suite.expect(unmappedFanTemperatures.isEmpty,
               "fan curves reject unknown Apple Silicon sensors instead of treating them as CPU")
        // Apple M1 MacBook Pro 13-inch (MacBookPro17,1) under load. It carries
        // none of the first M1 layout's keys; its Tg keys read zero.
        let m1AlternateCPUReadings: [(key: String, value: Double)] = [
            ("Te0a", 62.95), ("Te0z", 65.42), ("Te3a", 59.55), ("Te3z", 80.88),
            ("Tp2a", 71.69), ("Tp2z", 90.19), ("Tp3a", 75.11), ("Tp3b", 82.51),
            ("Tp4a", 71.72), ("Tp5a", 67.30), ("Tp7a", 71.16), ("Tp8a", 74.52),
            ("Tp9a", 72.42), ("Tp9z", 93.88),
        ]
        let m1AlternateFanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: m1AlternateCPUReadings,
            gpuReadings: [0, 0],
            platform: TemperatureSensorSelector.platform(brandString: "Apple M1")
        )
        suite.expectClose(m1AlternateFanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    75.11,
                    "M1 fan curves follow the hottest core of the second M1 layout")
        suite.expectClose(m1AlternateFanTemperatures.first { $0.source == .averageCPU }?.celsius ?? -1,
                    69.60,
                    "M1 fan curves average only the a variants of the second layout", tol: 0.01)
        suite.expectClose(m1AlternateFanTemperatures.first { $0.source == .hottestSoC }?.celsius ?? -1,
                    75.11,
                    "the default SoC curve has a reading on the second M1 layout")
        suite.expect(m1AlternateFanTemperatures.first { $0.source == .hottestGPU } == nil,
               "zero GPU keys do not become a fan curve reading")
        let invalidM1Temperatures: [Double?] = [nil, 0, 9.99, 125, .nan, .infinity]
        for invalidTemperature in invalidM1Temperatures {
            let unavailableCores = m1AlternateCPUReadings.compactMap { reading -> (key: String, value: Double)? in
                guard reading.key.hasSuffix("a") else { return reading }
                return invalidTemperature.map { (reading.key, $0) }
            }
            let unavailableTemperatures = FanControlPolicy.aggregatedTemperatures(
                cpuReadings: unavailableCores, gpuReadings: [0, 0], platform: .appleM1Family
            )
            suite.expect(unavailableTemperatures.isEmpty
                    && FanControlPolicy.curveCoolingLevel(curves: [defaultCurve],
                                                          temperatures: unavailableTemperatures,
                                                          previousLevel: 70) == nil
                    && FanControlPolicy.curveCoolingLevel(curves: [cpuCurve],
                                                          temperatures: unavailableTemperatures,
                                                          previousLevel: 70) == nil,
                   "missing or invalid M1 cores cannot drive CPU or SoC curves through auxiliary variants")
            suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
                readings: unavailableCores, platform: .appleM1Family
            ) ?? -1, 93.88, "the monitor keeps its compatibility reading when M1 cores are unavailable")
        }
        let m1PartialReadings: [(key: String, value: Double)] = [
            ("Te0a", 42), ("Te3a", .nan), ("Tp2a", 0), ("Tp3a", 125), ("Tp9z", 93.88),
        ]
        let m1PartialTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: m1PartialReadings, gpuReadings: [0, 0], platform: .appleM1Family
        )
        suite.expect(m1PartialTemperatures.count == 4
                && m1PartialTemperatures.allSatisfy { $0.celsius == 42 },
               "one valid alternate M1 core keeps CPU and SoC curves available without auxiliary readings")
        suite.expectClose(TemperatureSensorSelector.displayedCPUTemperature(
            readings: m1PartialReadings, platform: .appleM1Family
        ) ?? -1, 42, "the monitor follows a valid alternate M1 core while other cores are invalid")
        let m1OriginalFanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Tp09", 43), ("Tp01", 49), ("Tp2z", 70)],
            gpuReadings: [], platform: .appleM1Family
        )
        suite.expectClose(m1OriginalFanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    49, "the original M1 fan curve keeps its hottest mapped core")
        suite.expectClose(m1OriginalFanTemperatures.first { $0.source == .averageCPU }?.celsius ?? -1,
                    46, "the original M1 fan curve keeps auxiliary variants out of its average")
        // Apple M4 Pro (Mac16,8) under load: the base M4 set tops out at Tp0Y,
        // 10 °C below the core that Tpx5 repeats.
        let m4ProPlatform = TemperatureSensorSelector.platform(brandString: "Apple M4 Pro")
        let m4ProFanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Te05", 74.15), ("Tp01", 77.10), ("Tp0Y", 87.08),
                          ("Tp0U", 97.84), ("Tpx5", 97.84), ("Tp29", 95.81),
                          ("Tex1", 79.64)],
            gpuReadings: [71.2],
            platform: m4ProPlatform
        )
        suite.expectClose(m4ProFanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    97.84,
                    "M4 Pro fan curves follow its hottest CPU core")
        suite.expectClose(m4ProFanTemperatures.first { $0.source == .averageCPU }?.celsius ?? -1,
                    88.74,
                    "M4 Pro fan curves average its own CPU sensor set")
        suite.expectClose(m4ProFanTemperatures.first { $0.source == .hottestSoC }?.celsius ?? -1,
                    97.84,
                    "M4 Pro fan curves keep the CPU in the SoC reading")
        // The same Mac at light idle with its P cores parked, plus a key
        // outside the set running hot the way Tp0W does on the base M4: the
        // hottest SoC curve must not raise the fans for it.
        let m4ProIdleFanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Te05", 54.80), ("Te06", 58.05), ("Tex1", 58.05),
                          ("Tex3", 57.19), ("Tpx5", 0), ("Tp0W", 68.0)],
            gpuReadings: [50.0],
            platform: m4ProPlatform
        )
        suite.expectClose(m4ProIdleFanTemperatures.first { $0.source == .hottestSoC }?.celsius ?? -1,
                    58.05,
                    "an idle M4 Pro keeps an auxiliary hotspot out of the hottest SoC curve")
        suite.expectClose(m4ProIdleFanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    58.05,
                    "an idle M4 Pro fan curve reads its hottest E core")
        let m4FanTemperatures = FanControlPolicy.aggregatedTemperatures(
            cpuReadings: [("Tp01", 46.12), ("Te05", 45.01), ("Tp0W", 62.56)],
            gpuReadings: [],
            platform: TemperatureSensorSelector.platform(brandString: "Apple M4")
        )
        suite.expectClose(m4FanTemperatures.first { $0.source == .hottestCPU }?.celsius ?? -1,
                    46.12,
                    "base M4 fan curves keep using its mapped cores")
        suite.expect(FanControlPolicy.telemetryReadings(expectedCount: 1, readings: [1_200]) == [1_200]
                && FanControlPolicy.telemetryReadings(expectedCount: 2,
                                                      readings: [1_200, 1_350]) == [1_200, 1_350],
               "fan telemetry preserves one or several ordered readings")
        suite.expect(FanControlPolicy.telemetryReadings(expectedCount: 0, readings: []) == nil
                && FanControlPolicy.telemetryReadings(expectedCount: 2, readings: [1_200]) == nil
                && FanControlPolicy.telemetryReadings(expectedCount: 2, readings: [1_200, nil]) == nil
                && FanControlPolicy.telemetryReadings(expectedCount: 1, readings: [.infinity]) == nil
                && FanControlPolicy.telemetryReadings(expectedCount: 1, readings: [-1]) == nil,
               "fan telemetry rejects no-fan, missing and malformed sensor sets")
        suite.expect(FanControlPolicy.menuBarValue(for: [1_249.6]) == "1250"
                && FanControlPolicy.menuBarValue(for: [1_200, 1_350]) == "1200/1350"
                && FanControlPolicy.menuBarValue(for: []) == nil
                && FanControlPolicy.menuBarValue(for: [.infinity]) == nil,
               "fan RPM menu bar text supports one or several validated fans")
        suite.expect(FanControlPolicy.menuBarWidthUnits(fanCount: 1) == 12
                && FanControlPolicy.menuBarWidthUnits(fanCount: 2) == 18
                && FanControlPolicy.menuBarWidthUnits(fanCount: 0) == 0,
               "fan RPM menu bar width reserves one or several five-digit readings")

        let floatRPM = SMCValueCodec.encode(4_850, type: "flt ", size: 4)
        suite.expect(floatRPM.flatMap { SMCValueCodec.decode($0, type: "flt ") } == 4_850,
               "native fan RPM floats round-trip exactly")
        let fixedRPM = SMCValueCodec.encode(4_850.25, type: "fpe2", size: 2)
        suite.expect(fixedRPM.flatMap { SMCValueCodec.decode($0, type: "fpe2") } == 4_850.25,
               "fixed-point fan RPM values round-trip at quarter-RPM precision")
        suite.expect(SMCValueCodec.decode([0x12, 0x34], type: "ui16") == 0x1234
                && SMCValueCodec.decode([0, 0, 1, 2], type: "ui32") == 258
                && SMCValueCodec.encode(1, type: "ui8 ", size: 1) == [1],
               "SMC integer types preserve their documented byte order")
        suite.expect(SMCValueCodec.encode(-1, type: "flt ", size: 4) == nil
                && SMCValueCodec.encode(30_000, type: "fpe2", size: 2) == nil
                && SMCValueCodec.encode(1, type: "myst", size: 1) == nil,
               "SMC writes reject negative, overflowing and unknown encodings")

        let watchdogEnd = Date(timeIntervalSince1970: 2_000)
        suite.expect(FanControlPolicy.restoreReason(now: watchdogEnd,
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              thermalState: .nominal) == .timeLimit,
               "the watchdog still honors a deadline from a legacy helper request")
        suite.expect(FanControlPolicy.restoreReason(now: watchdogEnd,
                                              endsAt: nil,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              thermalState: .nominal) == nil,
               "current manual and curve control have no arbitrary time limit")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: FanControlPolicy.heartbeatLimit + 0.1,
                                              verificationFailures: 0,
                                              thermalState: .nominal) == .heartbeatLost,
               "the watchdog restores when the app heartbeat stops")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: FanControlPolicy.verificationFailureLimit,
                                              thermalState: .nominal) == .hardwareChanged,
               "the watchdog restores after repeated hardware verification failures")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              temperatureFailures: FanControlPolicy.temperatureFailureLimit,
                                              thermalState: .nominal) == .temperatureUnavailable,
               "a curve returns control after repeated missing temperature readings")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              thermalState: .serious) == .thermalPressure,
               "the watchdog returns control to the system under thermal pressure")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              thermalState: .fair) == nil,
               "a fair thermal state does not cancel the user's selected control")
        suite.expect(FanControlPolicy.restoreReason(now: Date(timeIntervalSince1970: 1_900),
                                              endsAt: watchdogEnd,
                                              heartbeatAge: 0,
                                              verificationFailures: 0,
                                              thermalState: .nominal) == nil,
               "a healthy maximum-cooling session remains active")

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.fanControl(language)
            expectFormat(strings.fanNameFormat, ["d"],
                         "fan name format stays valid for \(language.rawValue)")
            expectFormat(strings.rpmFormat, ["d"],
                         "fan speed format stays valid for \(language.rawValue)")
            expectFormat(strings.currentRPMFormat, ["d"],
                         "current fan speed format stays valid for \(language.rawValue)")
            expectFormat(strings.targetRPMFormat, ["d"],
                         "target fan speed format stays valid for \(language.rawValue)")
        }
        suite.expect(FanControlFeatureStrings.ru.rpmFormat == "%d об/мин"
                && FanControlFeatureStrings.de.rpmFormat == "%d U/min"
                && FanControlFeatureStrings.fr.rpmFormat == "%d tr/min",
               "existing localized RPM units stay intact")

        let legacyFanSnapshot = Data(#"{"fans":[],"isCooling":false}"#.utf8)
        let decodedLegacyFanSnapshot = try? JSONDecoder().decode(FanControlSnapshot.self,
                                                                  from: legacyFanSnapshot)
        suite.expect(decodedLegacyFanSnapshot != nil
                && decodedLegacyFanSnapshot?.coolingLevel == nil
                && decodedLegacyFanSnapshot?.configuration == nil
                && decodedLegacyFanSnapshot?.temperatures == nil,
               "fan snapshots remain compatible with an older installed helper")

        let fanMigrationSuite = "com.vorssaint.tests.fan-migration.\(UUID().uuidString)"
        if let fanMigration = UserDefaults(suiteName: fanMigrationSuite) {
            fanMigration.set(true, forKey: DefaultsKey.monitorShowFanControlBeta)
            Defaults.migrateFanControlVisibility(in: fanMigration)
            suite.expect(fanMigration.bool(forKey: DefaultsKey.panelShowFanControl)
                    && fanMigration.bool(forKey: AppFeature.fanControl.availabilityKey)
                    && fanMigration.object(forKey: DefaultsKey.monitorShowFanControlBeta) == nil,
                   "an old fan opt-in keeps the feature installed and visible")

            fanMigration.removePersistentDomain(forName: fanMigrationSuite)
            fanMigration.set(false, forKey: DefaultsKey.monitorShowFanControlBeta)
            Defaults.migrateFanControlVisibility(in: fanMigration)
            suite.expect(!fanMigration.bool(forKey: DefaultsKey.panelShowFanControl)
                    && fanMigration.object(forKey: AppFeature.fanControl.availabilityKey) == nil,
                   "an old fan opt-out does not install the feature")

            fanMigration.removePersistentDomain(forName: fanMigrationSuite)
            fanMigration.set(false, forKey: DefaultsKey.panelShowFanControl)
            fanMigration.set(false, forKey: AppFeature.fanControl.availabilityKey)
            fanMigration.set(true, forKey: DefaultsKey.monitorShowFanControlBeta)
            Defaults.migrateFanControlVisibility(in: fanMigration)
            suite.expect(!fanMigration.bool(forKey: DefaultsKey.panelShowFanControl)
                    && !fanMigration.bool(forKey: AppFeature.fanControl.availabilityKey),
                   "newer fan choices win over the legacy opt-in")
            fanMigration.removePersistentDomain(forName: fanMigrationSuite)
        } else {
            suite.expect(false, "fan visibility migration suite can be created")
        }

        func activeSet(_ permission: AppPermission,
                       available: Set<AppFeature> = Set(AppFeature.allCases),
                       on: Set<String> = [],
                       strings: [String: String] = [:]) -> Set<AppFeature> {
            Set(AppFeature.activeFeatures(using: permission,
                                          isAvailable: { available.contains($0) },
                                          boolFor: { on.contains($0) },
                                          stringFor: { strings[$0] }))
        }

        suite.expect(PermissionPollingSupport.interval(visibleSurfaceCount: 0,
                                                 accessibilityIsNeeded: false,
                                                 screenRecordingIsNeeded: false,
                                                 accessibilityIsGranted: false,
                                                 screenRecordingIsGranted: false) == nil,
               "permissions keep no background timer without a live feature or visible surface")
        suite.expect(PermissionPollingSupport.interval(visibleSurfaceCount: 1,
                                                 accessibilityIsNeeded: false,
                                                 screenRecordingIsNeeded: false,
                                                 accessibilityIsGranted: true,
                                                 screenRecordingIsGranted: true) == 2.5,
               "a visible permission surface refreshes grants promptly")
        suite.expect(PermissionPollingSupport.interval(visibleSurfaceCount: 0,
                                                 accessibilityIsNeeded: true,
                                                 screenRecordingIsNeeded: false,
                                                 accessibilityIsGranted: false,
                                                 screenRecordingIsGranted: true) == 2.5,
               "a live feature waiting for its grant refreshes promptly")
        suite.expect(PermissionPollingSupport.interval(visibleSurfaceCount: 0,
                                                 accessibilityIsNeeded: true,
                                                 screenRecordingIsNeeded: false,
                                                 accessibilityIsGranted: true,
                                                 screenRecordingIsGranted: true) == 60,
               "a granted live feature keeps only the slow revocation watch")
        let windowLayoutPollingKeys = [
            DefaultsKey.windowLayoutShortcutsEnabled,
            DefaultsKey.windowGestureEnabled,
            DefaultsKey.windowEdgeSnapEnabled,
        ]
        suite.expect(!AppFeature.windowLayout.monitorsPermissionChanges(boolFor: { _ in false })
               && !AppFeature.windowLayout.monitorsPermissionChanges {
                   $0 == DefaultsKey.screenshotShortcutEnabled
               }
               && windowLayoutPollingKeys.allSatisfy { enabledKey in
                   AppFeature.windowLayout.monitorsPermissionChanges {
                       $0 == enabledKey
                   }
               }
               && !AppFeature.screenshot.monitorsPermissionChanges
               && !AppFeature.screenRecorder.monitorsPermissionChanges
               && !AppFeature.notchWatch.monitorsPermissionChanges
               && AppFeature.switcher.monitorsPermissionChanges
               && AppFeature.focusFollowsMouse.monitorsPermissionChanges
               && AppFeature.mouseNavigation.monitorsPermissionChanges,
               "only active Window Layout hooks and live features keep the permission watcher alive")
        suite.expect(!AppFeature.windowLayout.monitorsPermissionChanges(
                   edgeSnapDisabledZones: WindowEdgeSnapZone.disabledZonesStorageValue(
                       WindowEdgeSnapZone.allEnabled
                   ),
                   boolFor: { $0 == DefaultsKey.windowEdgeSnapEnabled }
               ),
               "Window Layout does not poll permissions when every snap zone is off")

        suite.expect(activeSet(.accessibility)
                == [.windowLayout, .cleaningMode, .commandBar, .screenRecorder],
               "with nothing enabled only on-demand features use accessibility")
        func radialMenuUsesAccessibility(_ profile: RadialMenuProfile, legacyItems: [RadialMenuItem]) -> Bool {
            let stored = [DefaultsKey.radialMenuProfiles: RadialMenuSupport.encodeProfiles([profile]),
                          DefaultsKey.radialMenuItems: RadialMenuSupport.encode(legacyItems)]
            return AppFeature.activeFeatures(using: .accessibility,
                                             isAvailable: { _ in true },
                                             boolFor: { $0 == DefaultsKey.radialMenuEnabled },
                                             stringFor: { _ in nil },
                                             dataFor: { stored[$0] ?? nil })
                .contains(.radialMenu)
        }
        let appItem = RadialMenuItem(kind: .app, payload: "/Applications/Safari.app")
        let shortcutItem = RadialMenuItem(kind: .shortcut, payload: "control+option+command:49")
        suite.expect(radialMenuUsesAccessibility(
                    RadialMenuProfile(mouseButton: RadialMenuMouseTrigger.back.rawValue, items: [appItem]),
                    legacyItems: [appItem])
                && !radialMenuUsesAccessibility(RadialMenuProfile(items: [appItem]), legacyItems: [shortcutItem]),
               "radial menu accessibility follows the saved profiles, not the pre-profile wheel")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.scrollInverterEnabled]).contains(.scrollInverter),
               "an enabled feature counts as using its permission")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.scrollInverterHorizontalEnabled])
                .contains(.scrollInverter),
               "horizontal-only inversion counts as using accessibility")
        suite.expect(activeSet(.accessibility, available: [.scrollZoom], on: [DefaultsKey.pinchZoomEnabled])
                == [.scrollZoom]
                && activeSet(.accessibility, available: [], on: [DefaultsKey.pinchZoomEnabled]).isEmpty,
               "Zoom alone owns accessibility only while installed")
        suite.expect(AppFeature.scrollInverter.enabledKeys == [DefaultsKey.scrollInverterEnabled,
                                                           DefaultsKey.scrollInverterHorizontalEnabled],
               "the inversion feature tracks only its own axes")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.focusFollowsMouseEnabled])
                .contains(.focusFollowsMouse),
               "focus follows mouse reports its live accessibility use")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.mouseClickDebounceEnabled])
                .contains(.mouseClickDebounce)
                && AppFeature.mouseClickDebounce.enabledKeys
                    == [DefaultsKey.mouseClickDebounceEnabled]
                && AppFeature.mouseClickDebounce.permissions == [.accessibility]
                && AppFeature.mouseClickDebounce.group == .mouseKeyboard,
               "mouse click debounce reports its switch, permission and feature group")
        suite.expect(activeSet(.accessibility, available: [.musicBlock], on: [DefaultsKey.musicBlockEnabled]) == [.musicBlock]
                && activeSet(.accessibility, available: [.musicBlock]).isEmpty
                && activeSet(.accessibility, available: [], on: [DefaultsKey.musicBlockEnabled]).isEmpty,
               "music blocking requires access only while both enabled and installed")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.finderRenameEnabled]).contains(.finderRename),
               "the enabled Finder rename shortcut uses accessibility")
        suite.expect(!activeSet(.accessibility, available: [], on: [DefaultsKey.scrollInverterEnabled])
                .contains(.scrollInverter),
               "an unavailable feature never uses a permission")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.keepAwakeMouseJiggleEnabled]).contains(.keepAwake),
               "keep awake uses accessibility only with the mouse jiggle on")
        suite.expect(!activeSet(.accessibility).contains(.keepAwake),
               "keep awake without jiggle does not use accessibility")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled,
                                              DefaultsKey.brightnessKeysEnabled]).contains(.brightness),
               "brightness uses accessibility only for the key option")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled,
                                              DefaultsKey.brightnessOSDEnabled]).contains(.brightness),
               "brightness uses accessibility for the adjustment overlay")
        suite.expect(!activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled])
                .contains(.brightness),
               "brightness sliders alone never use accessibility")
        let displayKeys: Set<String> = [DefaultsKey.brightnessControlEnabled, DefaultsKey.displayVolumeKeysEnabled]
        suite.expect(!activeSet(.accessibility, on: displayKeys).contains(.brightness)
                && activeSet(.accessibility, on: displayKeys.union([DefaultsKey.displayVolumeEnabled])).contains(.brightness),
               "a remembered volume key setting requires accessibility only while monitor speakers are enabled")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled],
                               strings: [DefaultsKey.brightnessKeyStep: "quarter"]).contains(.brightness)
                && !activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled],
                              strings: [DefaultsKey.brightnessKeyStep: "standard"]).contains(.brightness)
                && !activeSet(.accessibility, on: [DefaultsKey.brightnessControlEnabled],
                              strings: [DefaultsKey.brightnessKeyStep: "eighth"]).contains(.brightness),
               "brightness uses accessibility for a finer key step and not for the standard one")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.brightnessKeyStep] as? String
                == BrightnessSupport.KeyStep.standard.rawValue
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.brightnessKeyStep),
               "the brightness key step starts at the system's step and travels with a settings backup")
        suite.expect(activeSet(.accessibility).contains(.screenRecorder),
               "the recorder uses accessibility for anonymous typing timing while active")
        suite.expect(activeSet(.accessibility, on: [DefaultsKey.preciseVolumeRollerEnabled]).contains(.mixer),
               "mixer uses accessibility only for precise volume roller")
        suite.expect(!activeSet(.accessibility).contains(.mixer),
               "mixer without precise volume roller does not use accessibility")

        suite.expect(activeSet(.screenRecording, on: [DefaultsKey.switcherEnabled])
                == [.switcher, .screenOCR, .screenshot, .screenRecorder],
               "switcher with previews uses screen recording; OCR, screenshots and recordings are on demand")
        suite.expect(activeSet(.screenRecording,
                         on: [DefaultsKey.switcherEnabled, DefaultsKey.switcherSimpleMode])
                == [.screenOCR, .screenshot, .screenRecorder],
               "simple-mode switcher stops using screen recording")
        suite.expect(activeSet(.screenRecording,
                         on: [DefaultsKey.switcherSimpleMode, DefaultsKey.dockPreviewEnabled])
                .contains(.dockPreview),
               "dock preview keeps screen recording in use regardless of switcher mode")
        suite.expect(AppFeature.dockClick.enabledKeys == [DefaultsKey.dockClickMinimize,
                                                    DefaultsKey.dockClickHide,
                                                    DefaultsKey.dockClickCycleWindows],
               "the Dock click feature tracks every action that can keep its shared tap alive")

        suite.expect(activeSet(.notifications) == [],
               "no alerts and no schedule means notifications are unused")
        suite.expect(activeSet(.notifications, on: [DefaultsKey.monitorAlertCPUTemperature]) == [.monitorCPU],
               "a CPU temperature alert marks the CPU monitor as notifying")
        suite.expect(activeSet(.notifications, on: [DefaultsKey.monitorAlertBatteryTemperature]) == [.monitorPower],
               "a battery temperature alert marks the power monitor as notifying")
        suite.expect(activeSet(.notifications,
                         available: Set(AppFeature.allCases).subtracting([.monitorCPU]),
                         on: [DefaultsKey.monitorAlertCPU]) == [],
               "an alert whose metric is unavailable does not notify")
        suite.expect(activeSet(.notifications, on: [DefaultsKey.cleanerScheduleNotify],
                         strings: [DefaultsKey.cleanerScheduleFrequency: "weekly"]) == [.cleaner],
               "a scheduled cleaner with notice enabled uses notifications")
        suite.expect(activeSet(.notifications, on: [DefaultsKey.cleanerScheduleNotify],
                         strings: [DefaultsKey.cleanerScheduleFrequency: "off"]) == [],
               "an unscheduled cleaner does not use notifications")
        suite.expect(activeSet(.notifications,
                         on: [DefaultsKey.whatsAppDownloadsAutomaticEnabled,
                              DefaultsKey.whatsAppDownloadsNotify]) == [],
               "WhatsApp cleanup notifications stay unused until that cleaner is turned on")
        suite.expect(activeSet(.notifications,
                         on: [DefaultsKey.whatsAppDownloadsEnabled,
                              DefaultsKey.whatsAppDownloadsAutomaticEnabled,
                              DefaultsKey.whatsAppDownloadsNotify]) == [.cleaner],
               "WhatsApp cleanup only uses notifications for an opted-in automatic summary")
        suite.expect(activeSet(.notifications,
                         on: [DefaultsKey.whatsAppOrganizerEnabled,
                              DefaultsKey.whatsAppDownloadsNotify]) == [],
               "the experimental WhatsApp organizer stays silent until that cleaner is turned on")
        suite.expect(activeSet(.notifications,
                         on: [DefaultsKey.whatsAppDownloadsEnabled,
                              DefaultsKey.whatsAppOrganizerEnabled,
                              DefaultsKey.whatsAppDownloadsNotify]) == [.cleaner],
               "the experimental WhatsApp organizer can offer an undo notification")
        suite.expect(activeSet(.filesAndFolders) == [],
               "WhatsApp Downloads folder access stays unused until that cleaner is turned on")
        suite.expect(activeSet(.filesAndFolders, on: [DefaultsKey.whatsAppDownloadsEnabled]) == [.cleaner],
               "the cleaner owns WhatsApp Downloads folder access")

        suite.expect(activeSet(.fullDiskAccess) == [.cleaner, .uninstaller],
               "cleaner and uninstaller are on-demand full disk users")
        suite.expect(activeSet(.automationFinder, on: [DefaultsKey.finderCutPasteEnabled])
                == [.finderCutPaste, .uninstaller, .quickToggles],
               "finder automation is used by cut and paste, the uninstaller and the quick toggles")
        suite.expect(activeSet(.automationFinder, on: [DefaultsKey.finderPasteImageAsFile])
                == [.finderCutPaste, .uninstaller, .quickToggles],
               "pasting copied images as files engages the shared Finder feature")
        suite.expect(AppFeature.quickToggles.permissions == [.automationFinder],
               "the quick toggles need no permission beyond the Trash's Finder ask")
        suite.expect(AppFeature.quitApps.permissions.isEmpty
                && AppFeature.quitApps.onboardingPermissions.isEmpty
                && AppFeature.quitApps.enabledKeys.isEmpty
                && AppFeature.quitApps.energyProfile == .idle
                && AppFeature.quitApps.group == .tools
                && AppFeature.quitApps.symbolName == "xmark.app",
               "Quit apps is an on-demand tool that needs no permission and keeps nothing running")
        suite.expect(AppFeature.quitApps.settingsDestination
                == FeatureSettingsDestination(.quickTools, sectionAnchor: .quitApps)
                && !FeaturePreset.allCases.contains { $0.features.contains(.quitApps) },
               "Quit apps opens its own Quick tools section and joins no preset")
        suite.expect(activeSet(.appManagement) == [.homebrew, .appUpdates, .diskImageInstaller],
               "package, update and disk-image installs declare App Management access")
        suite.expect(AppFeature.homebrew.permissions == [.appManagement],
               "the package manager needs no Automation: the person's own terminal runs its commands")
        suite.expect(activeSet(.audioCapture) == [.mixer], "the mixer is the only audio capture user")
        suite.expect(activeSet(.audioCapture, available: Set(AppFeature.allCases).subtracting([.mixer])) == [],
               "audio capture reads as unused once the mixer is off in the hub")
        suite.expect(activeSet(.audioCapture, on: [DefaultsKey.recorderSystemAudio]) == [.mixer, .screenRecorder],
               "the recorder uses audio capture only while the Mac's sound is a chosen source")
        suite.expect(activeSet(.microphone).isEmpty
                && activeSet(.microphone, on: [DefaultsKey.recorderMicrophone]) == [.screenRecorder],
               "the recorder uses microphone access only when that optional source is on")
        suite.expect(activeSet(.camera) == [.cameraPreview],
               "the camera preview is the only on-demand camera user")
        suite.expect(activeSet(.camera, available: Set(AppFeature.allCases).subtracting([.cameraPreview])) == [],
               "the camera reads as unused once the preview is off in the hub")
        suite.expect(AppFeature.cameraPreview.permissions == [.camera]
                && AppFeature.cameraPreview.enabledKeys.isEmpty,
               "the camera preview works on demand and only ever asks for the camera")

        suite.expect(!AppFeature.anyMonitorAlertEnabled(isAvailable: { _ in true }, boolFor: { _ in false }),
               "no alert keys means no monitor alerts")
        suite.expect(AppFeature.mixer.symbolName == NotchModule.mixer.symbol,
               "Features and General use the Dynamic Island Mixer’s speaker symbol")
        suite.expect(AppFeature.anyMonitorAlertEnabled(isAvailable: { _ in true },
                                                 boolFor: { $0 == DefaultsKey.monitorAlertDisk }),
               "one alert on an available metric arms the alert service")
        suite.expect(AppFeature.anyMonitorAlertEnabled(isAvailable: { _ in true },
                                                 boolFor: {
                                                     $0 == DefaultsKey.monitorAlertBatteryTemperature
                                                 }),
               "a battery temperature alert arms the alert service")
        suite.expect(!AppFeature.anyMonitorAlertEnabled(isAvailable: { $0 != .monitorPower },
                                                  boolFor: {
                                                      $0 == DefaultsKey.monitorAlertBatteryTemperature
                                                  }),
               "a battery temperature alert stays disarmed without the power metric")
        suite.expect(!AppFeature.anyMonitorAlertEnabled(isAvailable: { $0 != .monitorDisk },
                                                  boolFor: { $0 == DefaultsKey.monitorAlertDisk }),
               "an alert with its metric off in the hub stays disarmed")

        let savedAlerts: Set<String> = [DefaultsKey.monitorAlertDisk, DefaultsKey.monitorAlertCPU]
        suite.expect(!AppFeature.anyMonitorAlertEnabled(includingDisk: false, isAvailable: { $0 != .monitorCPU },
                                                       boolFor: savedAlerts.contains),
                     "the repeat picker stays inactive with disk and a saved alert for a removed CPU monitor")
        suite.expect(AppFeature.anyMonitorAlertEnabled(includingDisk: false, isAvailable: { _ in true },
                                                      boolFor: savedAlerts.contains),
                     "restoring the CPU monitor makes the repeat picker available again")

        for role in [GlobalShortcutRole.keepAwake, .snippetLibrary] {
            let key = role.storageKey
            let cleared = GlobalShortcutRole.clearedShortcutStorageValue
            suite.expect(role.supportsClearing, "\(role) supports clearing")
            suite.expect(role.assignedShortcut(storedValue: { _ in nil }) == role.defaultShortcut,
                         "\(role) retains its default when absent")
            suite.expect(role.assignedShortcut(storedValue: { _ in "invalid" }) == role.defaultShortcut,
                         "\(role) retains its default when corrupt")
            suite.expect(role.assignedShortcut(storedValue: { _ in cleared }) == nil,
                         "\(role) stays cleared")
            suite.expect(role.assignedShortcut(storedValue: { _ in role.defaultShortcut.storageValue })
                             == role.defaultShortcut, "\(role) can be reset")
            suite.expect(role.assignedShortcut(storedValue: { _ in GlobalShortcut.shelfDefault.storageValue })
                             == .shelfDefault, "\(role) accepts a replacement shortcut")
            suite.expect(!GlobalShortcutRole.activeRoles(isOn: { _ in true },
                storedValue: { $0 == key ? cleared : nil }).contains(role),
                "\(role) is inactive when cleared")
            suite.expect(GlobalShortcutRole.conflict(for: role.defaultShortcut, excluding: nil,
                isAvailable: { _ in true }, includeInactive: true,
                storedValue: { $0 == key ? cleared : nil }) != role,
                "\(role) releases its conflict reservation")
            let backup = SettingsBackupSupport.payload(appVersion: "test") { $0 == key ? cleared : nil }
            let restored = SettingsBackupSupport.sanitizedSettings(from: backup)?[key] as? String
            suite.expect(role.assignedShortcut(storedValue: { _ in restored }) == nil,
                         "\(role) stays cleared after a settings backup round trip")
        }
        suite.expect(!GlobalShortcutRole.switcher.supportsClearing
                     && GlobalShortcutRole.switcher.assignedShortcut(storedValue: { _ in "none" }) == .switcherDefault,
                     "roles outside this change retain their existing invalid-value fallback")
        suite.expect(GlobalShortcutRole.activeRoles(isOn: { _ in true }).count
                == GlobalShortcutRole.allCases.count,
               "the availability-free overload keeps every enabled current role")
        suite.expect(!GlobalShortcutRole.activeRoles(isOn: { _ in true },
                                               isAvailable: { $0 != .shelf }).contains(.shelf),
               "a role leaves the shortcuts page when its feature is off in the hub")
        suite.expect(GlobalShortcutRole.activeRoles(isOn: { _ in true },
                                              isAvailable: { $0 != .switcher })
                .allSatisfy { $0.feature != .switcher },
               "all switcher roles follow the switcher feature")
        suite.expect(GlobalShortcutRole.availableRoles(isAvailable: { $0 != .switcher })
                .allSatisfy { $0.feature != .switcher },
               "the shortcut editor lists installed roles even without reading enable keys")
        for role in [GlobalShortcutRole.displayBrightnessDecrease, .displayBrightnessIncrease] {
            suite.expect(role.feature == .brightness && role.group == .energyDisplay,
                   "display shortcuts appear with display controls")
            for disabled in [DefaultsKey.brightnessControlEnabled, DefaultsKey.displayBrightnessShortcutsEnabled] {
                suite.expect(!GlobalShortcutRole.activeRoles(isOn: { $0 != disabled }).contains(role),
                       "display shortcuts release their keys when either toggle is off")
            }
            suite.expect(!GlobalShortcutRole.activeRoles(isOn: { _ in true },
                        isAvailable: { $0 != .brightness }).contains(role),
                   "display shortcuts follow feature availability")
            suite.expect((Defaults.registeredDefaults[role.storageKey] as? String)
                    == role.defaultShortcut.storageValue,
                   "display shortcut defaults match their registered preferences")
        }
        suite.expect(BrightnessSupport.shortcutDisplay(followsPointer: true, pointerDisplay: 2,
                   primaryDisplay: 1, eligible: [1, 2]) == 2,
               "display shortcuts follow the pointer onto an external monitor")
        suite.expect(BrightnessSupport.shortcutDisplay(followsPointer: false, pointerDisplay: 2,
                   primaryDisplay: 1, eligible: [1, 2]) == 1,
               "display shortcuts use the primary display when pointer routing is off")
        suite.expect(BrightnessSupport.shortcutDisplay(followsPointer: true, pointerDisplay: 2,
                   primaryDisplay: 1, eligible: [1]) == nil,
               "an unavailable pointer target never changes a different display")
        suite.expect(BrightnessSupport.shortcutDisplay(followsPointer: true, pointerDisplay: nil,
                   primaryDisplay: 1, eligible: [1]) == nil,
               "a missing pointer target does not dim the primary display")
        suite.expect(BrightnessSupport.shortcutDisplay(followsPointer: false, pointerDisplay: 2,
                   primaryDisplay: 1, eligible: [2]) == nil,
               "an unavailable primary display never redirects the shortcut")

        suite.expect(GlobalShortcutRole.keyboardBrightnessDecrease.feature == .brightness
                && GlobalShortcutRole.keyboardBrightnessIncrease.feature == .brightness
                && GlobalShortcutRole.keyboardBrightnessDecrease.group == .mouseKeyboard
                && GlobalShortcutRole.keyboardBrightnessIncrease.group == .mouseKeyboard,
               "keyboard brightness stays owned by the brightness service but appears with keyboard controls")
        let shortcutsPage = ShortcutsPage(state: Expansion())
        let displayBrightness = shortcutsPage.expansionBinding(for: .brightness, in: .energyDisplay)
        let keyboardLight = shortcutsPage.expansionBinding(for: .brightness, in: .mouseKeyboard)
        displayBrightness.wrappedValue = true
        suite.expect(displayBrightness.wrappedValue && !keyboardLight.wrappedValue,
               "opening brightness in one shortcut group leaves its row in the other group closed")
        keyboardLight.wrappedValue = true
        displayBrightness.wrappedValue = false
        suite.expect(!displayBrightness.wrappedValue && keyboardLight.wrappedValue,
               "closing brightness in one shortcut group leaves an open row in the other group open")
        suite.expect(GlobalShortcutRole.keyboardBrightnessDecrease.requiredEnableKeys
                == [DefaultsKey.keyboardBrightnessShortcutsEnabled]
                && GlobalShortcutRole.keyboardBrightnessIncrease.requiredEnableKeys
                == [DefaultsKey.keyboardBrightnessShortcutsEnabled],
               "keyboard brightness shortcuts require explicit opt-in")
        suite.expect(!GlobalShortcutRole.activeRoles(isOn: { _ in false })
                .contains(where: \.isKeyboardBrightness),
               "keyboard brightness shortcuts reserve no combination before opt-in")
        suite.expect(!GlobalShortcutRole.activeRoles(isOn: { _ in true }, isAvailable: { $0 != .brightness })
                .contains(where: \.isKeyboardBrightness),
               "removing the brightness feature releases both keyboard shortcuts")

        let superSpace = GlobalShortcut(keyCode: Int64(kVK_Space), modifiers: .validMask)
        let customSuperSpace = GlobalShortcut(keyCode: Int64(kVK_Space),
                                              modifiers: [.control, .option, .command])
        suite.expect(superSpace.superKeyAlternative(sourceLabel: "Right ⌘",
                                              superKeyModifiers: .validMask) == "Right ⌘ + Space"
                && customSuperSpace.superKeyAlternative(
                    sourceLabel: "Right ⌘",
                    superKeyModifiers: [.control, .option, .command]) == "Right ⌘ + Space"
                && GlobalShortcut.commandBarDefault.superKeyAlternative(
                    sourceLabel: "Right ⌘",
                    superKeyModifiers: [.control, .option, .command]) == nil,
               "the shortcut editor follows the configured Super key modifiers")

        // MARK: Super key held-key watchdog
        // The source key (F18) does not autorepeat, so a steadily-held key
        // reaches the watchdog just like a lost release. The physical key state
        // is what tells them apart.
        suite.expect(SuperKeySupport.heldKeyWatchdogOutcome(physicalKeyDown: true, stateThinksHeld: true, tapAlive: true)
                == .reArm,
               "a key still physically down keeps the hold alive")
        suite.expect(SuperKeySupport.heldKeyWatchdogOutcome(physicalKeyDown: false, stateThinksHeld: true, tapAlive: true)
                == .forget,
               "a key that has come up ends the hold (its release was missed)")
        suite.expect(SuperKeySupport.heldKeyWatchdogOutcome(physicalKeyDown: true, stateThinksHeld: false, tapAlive: true)
                == .forget,
               "nothing to keep alive once the state is no longer held")
        suite.expect(SuperKeySupport.heldKeyWatchdogOutcome(physicalKeyDown: true, stateThinksHeld: true, tapAlive: false)
                == .forget,
               "a torn-down tap cannot stamp modifiers, so the hold is dropped")

        // MARK: Features hub strings

        for language in AppLanguage.allCases {
            let hub = FeatureStrings.hub(language)
            suite.expect(hub.activeCountFormat.contains("%1$d") && hub.activeCountFormat.contains("%2$d"),
                   "count format keeps positional specifiers (\(language.rawValue))")
        }
        for language in AppLanguage.allCases {
            let clipboard = FeatureStrings.clipboard(language)
            expectFormat(clipboard.deleteSelectedFormat, ["d"],
                         "\(language.rawValue) clipboard bulk-delete format")
        }
        suite.expect(FeatureStrings.hub(.ptBR).pageTitle == "Recursos"
                && FeatureStrings.hub(.enUS).pageTitle == "Features",
               "hub page title reads naturally in the owner languages")
        for language in AppLanguage.allCases {
            suite.expect(FeatureStrings.backup(language).description.contains(
                FeatureStrings.scratchpad(language).pageTitle),
                   "every backup description accounts for the Scratchpad text (\(language.rawValue))")
            expectFormat(FeatureStrings.backup(language).configFileConfirmFormat, ["@"],
                         "\(language.rawValue) settings file confirmation names the path")
            suite.expect(FeatureStrings.appUpdates(language).updateSelectedFormat.contains("%d")
                    && FeatureStrings.appUpdates(language).lastCheckFormat.contains("%@")
                    && FeatureStrings.appUpdates(language).nextCheckFormat.contains("%@")
                    && FeatureStrings.appUpdates(language).notificationBodyFormat.contains("%@"),
                   "app update formats keep their placeholders (\(language.rawValue))")
            suite.expect(!FeatureStrings.appUpdates(language).notificationBodyOne.contains("%"),
                   "the single-app note carries no placeholder (\(language.rawValue))")
            suite.expect(FeatureStrings.killProcess(language).pidLabelFormat.contains("%d")
                    && FeatureStrings.killProcess(language).processCountFormat.contains("%d")
                    && FeatureStrings.killProcess(language).killAllFormat.contains("%@")
                    && FeatureStrings.killProcess(language).confirmKillFormat.contains("%@")
                    && FeatureStrings.killProcess(language).confirmForceKillFormat.contains("%@")
                    && FeatureStrings.killProcess(language).confirmKillAllFormat.contains("%@")
                    && FeatureStrings.killProcess(language).confirmKillTreeFormat.contains("%@")
                    && FeatureStrings.killProcess(language).adminPromptFormat.contains("%@"),
                   "kill process formats keep their placeholders (\(language.rawValue))")
        }

        // MARK: Kill Process safety
        suite.expect(KillProcessSupport.isProtected(pid: 0, name: "kernel_task", path: "/System/Library/"),
               "PID 0 is protected")
        suite.expect(KillProcessSupport.isProtected(pid: 1, name: "launchd", path: "/sbin/launchd"),
               "PID 1 is protected")
        suite.expect(KillProcessSupport.isProtected(pid: 9999, name: "WindowServer", path: "/System/Library/Frameworks/WindowServer"),
               "WindowServer is protected")
        suite.expect(KillProcessSupport.isProtected(pid: 9999, name: "loginwindow", path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"),
               "loginwindow is protected")
        suite.expect(KillProcessSupport.isProtected(pid: ProcessInfo.processInfo.processIdentifier, name: "Vorssaint"),
               "current app PID is protected")
        suite.expect(!KillProcessSupport.isProtected(pid: 12345, name: "Safari", path: "/Applications/Safari.app/Contents/MacOS/Safari"),
               "ordinary user app is not protected")
        suite.expect(KillProcessSupport.numberComesBefore(90, 10, lhsPID: 2, rhsPID: 1,
                                                    ascending: false)
               && KillProcessSupport.numberComesBefore(10, 90, lhsPID: 2, rhsPID: 1,
                                                       ascending: true)
               && !KillProcessSupport.numberComesBefore(10, 10, lhsPID: 2, rhsPID: 1,
                                                        ascending: true),
               "Kill Process numeric sorting is strict and follows the selected direction")
        suite.expect(KillProcessSupport.nameComesBefore("Alpha", "Zulu", lhsPID: 2, rhsPID: 1,
                                                  ascending: true)
               && KillProcessSupport.nameComesBefore("Zulu", "Alpha", lhsPID: 2, rhsPID: 1,
                                                     ascending: false)
               && !KillProcessSupport.nameComesBefore("Same", "same", lhsPID: 2, rhsPID: 1,
                                                      ascending: true),
               "Kill Process name sorting is A to Z by default and strict for ties")
        suite.expect(KillProcessSupport.normalizedStartDescription(" Thu  Aug 27  10:20:30 2026 \n")
                == "Thu Aug 27 10:20:30 2026"
               && KillProcessSupport.normalizedStartDescription("bad'; kill 1") == nil,
               "Kill Process accepts only safe normalized start identities for the admin command")
        // pid 1 -> 10 -> {20, 21} -> 30, with 40 on an unrelated branch, 50
        // its own parent and 21 <-> 22 pointing at each other.
        let processTable: [(pid: pid_t, ppid: pid_t)] = [
            (10, 1), (20, 10), (21, 10), (30, 20), (40, 1), (50, 50), (22, 21), (21, 22),
        ]
        let treeBelowTen = KillProcessSupport.descendants(of: 10, parents: processTable)
        suite.expect(treeBelowTen == [20, 21, 30, 22],
               "Kill Process collects a whole process tree breadth first so the caller kills deepest first")
        suite.expect(KillProcessSupport.descendants(of: 30, parents: processTable).isEmpty
               && KillProcessSupport.descendants(of: 50, parents: processTable).isEmpty,
               "Kill Process reports no descendants for a leaf and never follows a self-parenting row")

        for language in AppLanguage.allCases {
            let superKeyValues = Mirror(reflecting: FeatureStrings.superKey(language)).children
                .compactMap { $0.value as? String }
            let refusals = SuperKeyMappingFailure.allCases.map {
                FeatureStrings.superKey(language).mappingFailure($0)
            }
            suite.expect(Set(refusals).count == SuperKeyMappingFailure.allCases.count
                    && refusals.allSatisfy { !$0.isEmpty },
                   "every reason the key mapping is refused reads differently (\(language.rawValue))")
            let superKeyStrings = FeatureStrings.superKey(language)
            suite.expect(superKeyValues.allSatisfy { !$0.contains("—") }
                    && superKeyStrings.enableToggle != superKeyStrings.pageTitle
                    && superKeyStrings.rightKeyFormat.contains("%@")
                    && superKeyStrings.panelCaptionFormat.contains("%1$@")
                    && superKeyStrings.panelCaptionFormat.contains("%2$@")
                    && SuperKeySource.allCases.allSatisfy {
                        !superKeyStrings.sourceLabel($0).isEmpty
                    },
                   "super key strings keep their format and avoid em-dashes (\(language.rawValue))")
            let shortcutValues = Mirror(reflecting: FeatureStrings.shortcuts(language)).children
                .compactMap { $0.value as? String }
            suite.expect(shortcutValues.allSatisfy { !$0.contains("—") }
                    && FeatureStrings.shortcuts(language).superKeyAlternativeFormat.contains("%@"),
                   "shortcut editor strings keep their format and avoid em-dashes (\(language.rawValue))")
            suite.expect(FeatureStrings.feedback(language).charactersFormat.contains("%d"),
                   "feedback character format keeps its placeholder (\(language.rawValue))")
            suite.expect(FeatureStrings.radialMenu(language).mediaOpenAppFormat.contains("%@"),
                   "Now Playing keeps the app-name placeholder (\(language.rawValue))")
            suite.expect(FeatureStrings.scratchpad(language).deletePadMessageFormat.contains("%@")
                    && FeatureStrings.scratchpad(language).padLimitFormat.contains("%d"),
                   "scratchpad dialog formats keep their placeholders (\(language.rawValue))")
            suite.expect(FeatureStrings.recorder(language).countdownSecondsFormat.contains("%d"),
                   "recorder countdown format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.recorder(language).frameRateFormat.contains("%d"),
                   "recorder frame rate format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.recorder(language).savedHUDFormat.contains("%@"),
                   "recorder saved format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.screenshot(language).delaySecondsFormat.contains("%d"),
                   "screenshot delay format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.screenshot(language).savedHUDFormat.contains("%@"),
                   "screenshot saved format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.screenshot(language).savedAndCopiedHUDFormat.contains("%@"),
                   "screenshot saved-and-copied format keeps its specifier (\(language.rawValue))")
            suite.expect(FeatureStrings.screenshot(language).fileNumberNextFormat.contains("%d"),
                   "screenshot next-number format keeps its specifier (\(language.rawValue))")
            let strings: Strings = {
                switch language {
                case .enUS: return .enUS
                case .nl: return .nl
                case .ptBR: return .ptBR
                case .tr: return .tr
                case .ru: return .ru
                case .es: return .es
                case .sk: return .sk
                case .cs: return .cs
                case .de: return .de
                case .fr: return .fr
                case .it: return .it
                case .ja: return .ja
                case .ko: return .ko
                case .uk: return .uk
                case .zhHans: return .zhHans
                case .zhTW: return .zhTW
                case .zhHK: return .zhHK
                case .ca: return .ca
                }
            }()
            suite.expect(!strings.obPurposeTitle.isEmpty && !strings.obPurposeBody.isEmpty
                    && !strings.obPurposeSkip.isEmpty,
                   "the purpose step speaks \(language.rawValue)")
            suite.expect(!strings.urlCleanerRulesTitle.isEmpty
                    && !strings.urlCleanerRulesAllSites.isEmpty
                    && !strings.urlCleanerRulesCaption.isEmpty
                    && !strings.urlCleanerRulesAddSite.isEmpty
                    && !strings.urlCleanerRulesParameterPlaceholder.isEmpty
                    && !strings.urlCleanerRulesAddButton.isEmpty
                    && !strings.urlCleanerRulesRemoveButton.isEmpty
                    && !strings.urlCleanerRulesCountSingular.isEmpty
                    && strings.urlCleanerRulesCountPluralFormat.contains("%d")
                    && strings.urlCleanerRemovedFormat.contains("%@"),
                   "the URL cleaner rule list speaks \(language.rawValue)")
        }

        // MARK: Hub presets and energy badges

        suite.expect(FeaturePreset.allCases.count == 3,
               "three starting points, not another wall of decisions")
        suite.expect(FeaturePreset.allCases.allSatisfy { !$0.features.isEmpty },
               "every preset installs something")
        suite.expect(FeaturePreset.essential.features.contains(.mixer)
                && FeaturePreset.essential.features.contains(.keepAwake)
                && FeaturePreset.essential.features.contains(.monitorPower),
               "the essential preset covers mixer, monitor and keep awake")
        suite.expect(FeaturePreset.windows.features.allSatisfy { $0.group == .windowsDock },
               "the windows preset stays inside the windows and Dock group")
        suite.expect(FeaturePreset.battery.features.allSatisfy {
                   $0.energyProfile != .mouse && $0.energyProfile != .pointer
                       && $0.energyProfile != .keyboard
                       && $0.energyProfile != .inputs
               },
               "battery and quiet installs nothing that listens to input")
        suite.expect(FeaturePreset.battery.features.allSatisfy {
                   !$0.permissions.contains(.accessibility)
               },
               "battery and quiet needs no accessibility permission at all")
        let firstRunSuiteName = "com.vorssaint.tests.first-run.\(UUID().uuidString)"
        if let firstRunDefaults = UserDefaults(suiteName: firstRunSuiteName) {
            firstRunDefaults.register(defaults: AppFeature.availabilityDefaults)
            FeaturePreset.prepareFirstRunAvailability(in: firstRunDefaults)
            suite.expect(Set(AppFeature.allCases.filter {
                firstRunDefaults.bool(forKey: $0.availabilityKey)
            }) == FeaturePreset.essential.features,
            "a clean install loads only the essential feature set before onboarding")

            for feature in AppFeature.allCases {
                firstRunDefaults.set(true, forKey: feature.availabilityKey)
            }
            firstRunDefaults.set(2, forKey: DefaultsKey.onboardingStep)
            FeaturePreset.prepareFirstRunAvailability(in: firstRunDefaults)
            suite.expect(AppFeature.allCases.allSatisfy {
                firstRunDefaults.bool(forKey: $0.availabilityKey)
            }, "an interrupted onboarding keeps the feature selection already applied")
            firstRunDefaults.removePersistentDomain(forName: firstRunSuiteName)
        } else {
            suite.expect(false, "first-run defaults suite can be created")
        }
        for preset in FeaturePreset.allCases {
            suite.expect(preset.enableKeys.allSatisfy { key in
                       preset.features.contains { $0.enabledKeys.contains(key) }
                   },
                   "preset enable keys belong to its own features (\(preset.rawValue))")
        }
        suite.expect(AppFeature.monitorCPU.energyProfile == .periodic
                && AppFeature.clipboardHistory.energyProfile == .periodic
                && AppFeature.mouseAcceleration.energyProfile == .idle
                && AppFeature.textSnippets.energyProfile == .inputs
                && AppFeature.dockPreview.energyProfile == .mouse
                && AppFeature.mouseClickDebounce.energyProfile == .mouse
                && AppFeature.switcher.energyProfile == .inputs
                && AppFeature.finderRename.energyProfile == .keyboard
                && AppFeature.musicBlock.energyProfile == .keyboard
                && AppFeature.colorPicker.energyProfile == .idle
                && AppFeature.keepAwake.energyProfile == .idle
                && AppFeature.scratchpad.energyProfile == .idle,
               "energy badges tell the honest mechanism per feature")
        let brightnessEnergyKeys = [DefaultsKey.brightnessKeysEnabled, DefaultsKey.brightnessOSDEnabled,
                                    DefaultsKey.brightnessKeyStep, DefaultsKey.displayVolumeEnabled,
                                    DefaultsKey.displayVolumeKeysEnabled]
        let previousBrightnessEnergy = brightnessEnergyKeys.map { UserDefaults.standard.object(forKey: $0) }
        func brightnessEnergy(followsPointer: Bool = false, overlay: Bool = false,
                              step: BrightnessSupport.KeyStep = .standard, speakers: Bool = false,
                              speakerKeys: Bool = false) -> FeatureEnergyProfile {
            UserDefaults.standard.set(followsPointer, forKey: DefaultsKey.brightnessKeysEnabled)
            UserDefaults.standard.set(overlay, forKey: DefaultsKey.brightnessOSDEnabled)
            UserDefaults.standard.set(step.rawValue, forKey: DefaultsKey.brightnessKeyStep)
            UserDefaults.standard.set(speakers, forKey: DefaultsKey.displayVolumeEnabled)
            UserDefaults.standard.set(speakerKeys, forKey: DefaultsKey.displayVolumeKeysEnabled)
            return AppFeature.brightness.energyProfile
        }
        suite.expect(brightnessEnergy() == .idle
                && brightnessEnergy(followsPointer: true) == .keyboard
                && brightnessEnergy(overlay: true) == .keyboard
                && brightnessEnergy(speakerKeys: true) == .idle
                && brightnessEnergy(speakers: true, speakerKeys: true) == .keyboard
                && brightnessEnergy(step: .half) == .keyboard,
               "brightness listens to the keyboard only while an option answers its keys")
        for (key, value) in zip(brightnessEnergyKeys, previousBrightnessEnergy) {
            UserDefaults.standard.set(value, forKey: key)
        }
        let previousWindowGestureEnergy = UserDefaults.standard.object(
            forKey: DefaultsKey.windowGestureEnabled
        )
        let previousWindowDirectionalEnergy = UserDefaults.standard.object(
            forKey: DefaultsKey.windowDirectionalEnabled
        )
        let previousWindowDirectionalShortcut = UserDefaults.standard.object(
            forKey: DefaultsKey.windowDirectionalShortcut
        )
        UserDefaults.standard.set(false, forKey: DefaultsKey.windowDirectionalEnabled)
        UserDefaults.standard.set(true, forKey: DefaultsKey.windowGestureEnabled)
        suite.expect(AppFeature.windowLayout.energyProfile == .pointer,
               "window dragging reports trackpad and mouse pointer input")
        if let previousWindowGestureEnergy {
            UserDefaults.standard.set(previousWindowGestureEnergy,
                                      forKey: DefaultsKey.windowGestureEnabled)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowGestureEnabled)
        }
        let previousWindowEdgeSnapEnergy = UserDefaults.standard.object(
            forKey: DefaultsKey.windowEdgeSnapEnabled
        )
        let previousWindowEdgeSnapZones = UserDefaults.standard.object(
            forKey: DefaultsKey.windowEdgeSnapDisabledZones
        )
        UserDefaults.standard.set(false, forKey: DefaultsKey.windowGestureEnabled)
        UserDefaults.standard.set(true, forKey: DefaultsKey.windowEdgeSnapEnabled)
        UserDefaults.standard.set("", forKey: DefaultsKey.windowEdgeSnapDisabledZones)
        suite.expect(AppFeature.windowLayout.energyProfile == .pointer,
               "edge snapping reports its trackpad and mouse listener")
        UserDefaults.standard.set(
            WindowEdgeSnapZone.disabledZonesStorageValue(WindowEdgeSnapZone.allEnabled),
            forKey: DefaultsKey.windowEdgeSnapDisabledZones
        )
        suite.expect(AppFeature.windowLayout.energyProfile == .idle,
               "edge snapping keeps no pointer listener when every visual zone is off")
        UserDefaults.standard.set(true, forKey: DefaultsKey.windowDirectionalEnabled)
        UserDefaults.standard.set("modifiers:control+command",
                                  forKey: DefaultsKey.windowDirectionalShortcut)
        suite.expect(AppFeature.windowLayout.energyProfile == .inputs,
               "a modifier-only pointer layout trigger passively observes keyboard and pointer input")
        UserDefaults.standard.set(true, forKey: DefaultsKey.windowGestureEnabled)
        suite.expect(AppFeature.windowLayout.energyProfile == .inputs,
               "window layout reports mouse and keyboard when pointer and modifier taps both run")
        UserDefaults.standard.set(false, forKey: DefaultsKey.windowGestureEnabled)
        UserDefaults.standard.set(GlobalShortcut.windowDirectionalDefault.storageValue,
                                  forKey: DefaultsKey.windowDirectionalShortcut)
        suite.expect(AppFeature.windowLayout.energyProfile == .idle,
               "a key-based pointer layout trigger keeps no event tap at rest")
        if let previousWindowEdgeSnapZones {
            UserDefaults.standard.set(previousWindowEdgeSnapZones,
                                      forKey: DefaultsKey.windowEdgeSnapDisabledZones)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowEdgeSnapDisabledZones)
        }
        if let previousWindowEdgeSnapEnergy {
            UserDefaults.standard.set(previousWindowEdgeSnapEnergy,
                                      forKey: DefaultsKey.windowEdgeSnapEnabled)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowEdgeSnapEnabled)
        }
        if let previousWindowGestureEnergy {
            UserDefaults.standard.set(previousWindowGestureEnergy,
                                      forKey: DefaultsKey.windowGestureEnabled)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowGestureEnabled)
        }
        if let previousWindowDirectionalShortcut {
            UserDefaults.standard.set(previousWindowDirectionalShortcut,
                                      forKey: DefaultsKey.windowDirectionalShortcut)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowDirectionalShortcut)
        }
        if let previousWindowDirectionalEnergy {
            UserDefaults.standard.set(previousWindowDirectionalEnergy,
                                      forKey: DefaultsKey.windowDirectionalEnabled)
        } else {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.windowDirectionalEnabled)
        }
        let radialMenuEnergyKeys = [DefaultsKey.radialMenuProfiles, DefaultsKey.radialMenuMouseButton]
        let previousRadialMenuEnergy = radialMenuEnergyKeys.map { UserDefaults.standard.object(forKey: $0) }
        func radialMenuEnergy(_ profiles: [RadialMenuProfile]?,
                              legacyButton: RadialMenuMouseTrigger) -> FeatureEnergyProfile {
            UserDefaults.standard.set(profiles.flatMap(RadialMenuSupport.encodeProfiles),
                                      forKey: DefaultsKey.radialMenuProfiles)
            UserDefaults.standard.set(legacyButton.rawValue, forKey: DefaultsKey.radialMenuMouseButton)
            return AppFeature.radialMenu.energyProfile
        }
        suite.expect(radialMenuEnergy([RadialMenuProfile(mouseButton: RadialMenuMouseTrigger.back.rawValue)],
                                      legacyButton: .off) == .mouse
                && radialMenuEnergy([RadialMenuProfile(trackpadTap: true)], legacyButton: .off) == .mouse
                && radialMenuEnergy([RadialMenuProfile()], legacyButton: .back) == .idle,
               "radial menu energy follows the saved profiles and their trackpad tap, not the pre-profile button")
        suite.expect(radialMenuEnergy(nil, legacyButton: .back) == .mouse
                && radialMenuEnergy(nil, legacyButton: .off) == .idle,
               "without saved profiles the pre-profile button still decides radial menu energy")
        for (key, value) in zip(radialMenuEnergyKeys, previousRadialMenuEnergy) {
            UserDefaults.standard.set(value, forKey: key)
        }

        // MARK: Settings page visibility

        func pageVisible(_ page: SettingsPage, available: Set<AppFeature>) -> Bool {
            FeatureVisibilitySupport.isPageVisible(page) { available.contains($0) }
        }
        let allFeatures = Set(AppFeature.allCases)
        suite.expect(pageVisible(.mouse, available: allFeatures), "mouse page shows with everything available")
        suite.expect(pageVisible(.mouse, available: [.middleClick]),
               "one remaining mouse feature keeps the mouse page")
        suite.expect(pageVisible(.mouse, available: [.mouseAcceleration]),
               "mouse acceleration alone keeps the mouse page")
        suite.expect(pageVisible(.mouse, available: [.mouseClickDebounce]),
               "mouse click debounce alone keeps its Settings page reachable")
        suite.expect(!pageVisible(.mouse, available: []),
               "the mouse page hides only with all eight mouse features off")
        suite.expect(!pageVisible(.energy, available: allFeatures.subtracting([.keepAwake, .brightness,
                                                                         .extraBrightness,
                                                                         .bluetoothSleep])),
               "energy hides when all four of its features are off")
        suite.expect(pageVisible(.energy, available: [.extraBrightness]), "XDR alone keeps the energy page")
        suite.expect(pageVisible(.energy, available: [.brightness]),
               "brightness control alone keeps the energy page")
        suite.expect(!pageVisible(.monitor, available: allFeatures.subtracting(Set(FeatureVisibilitySupport.monitorFeatures))),
               "monitor page hides with every metric off")
        suite.expect(pageVisible(.monitor, available: [.monitorNetwork]), "one metric keeps the monitor page")
        suite.expect(pageVisible(.general, available: []) && pageVisible(.about, available: [])
                && pageVisible(.shortcuts, available: []),
               "app pages never hide")
        suite.expect(!pageVisible(.shelf, available: allFeatures.subtracting([.shelf])),
               "single-feature pages follow their feature")
        suite.expect(pageVisible(.cutPaste, available: [.finderRename])
                && pageVisible(.cutPaste, available: [.finderCutPaste])
                 && pageVisible(.cutPaste, available: [.finderNewFile])
                && !pageVisible(.cutPaste, available: []),
               "either Finder shortcut keeps their shared page visible")
        suite.expect(!pageVisible(.cleaner,
                            available: allFeatures.subtracting([.cleaner])),
               "cleaner settings, including WhatsApp downloads, follow the cleaner module")
        suite.expect(pageVisible(.quickTools, available: [.quickToggles]),
               "the quick toggles alone keep the quick tools page")
        suite.expect(pageVisible(.quickTools, available: [.quitApps]),
               "Quit apps alone keeps the quick tools page")
        suite.expect(pageVisible(.clipboard, available: [.finderCutPaste]),
               "the image paste option keeps the Clipboard page available")
        suite.expect(AppFeature.allCases.allSatisfy { feature in
            let destination = feature.settingsDestination
            let gate = FeatureVisibilitySupport.features(for: destination.page)
            return gate.isEmpty || gate.contains(feature)
        }, "every feature destination is either always visible or gated by that feature")
        suite.expect(AppFeature.allCases.allSatisfy { $0.settingsDestination.hasValidSectionAnchor },
               "every feature anchor belongs to its destination page")
        suite.expect(Set(AppFeature.allCases.compactMap(\.settingsDestination.sectionAnchor))
                == Set(SettingsSectionAnchor.allCases).subtracting([
                    .panelConfiguration, .keyboardBrightnessShortcuts, .monitorAlerts, .screenshotScrolling,
                    .screenQR,
                ])
                && SettingsSectionAnchor.panelConfiguration.page == .general
                && SettingsSectionAnchor.keyboardBrightnessShortcuts.page == .shortcuts
                && SettingsSectionAnchor.screenshotScrolling.page == .screenshot
                && SettingsSectionAnchor.screenQR.page == .screenshot
                && SettingsSectionAnchor.monitorAlerts.page == .monitor,
               "feature anchors and standalone Settings anchors reach their pages")
        suite.expect(AppFeature.dockPreview.settingsDestination
                == FeatureSettingsDestination(.dock, sectionAnchor: .dock)
                && AppFeature.dockClick.settingsDestination
                == FeatureSettingsDestination(.dock, sectionAnchor: .dockClick)
                && FeatureVisibilitySupport.features(for: .switcher) == [.switcher]
                && pageVisible(.dock, available: [.dockClick])
                && !pageVisible(.switcher, available: [.dockPreview, .dockClick]),
               "Dock Preview and Dock clicks have their own page, apart from the switcher")
        func dockNeedsAccessibility(available: Set<AppFeature>, on: Set<String>) -> Bool {
            FeatureVisibilitySupport.isPermissionNeeded(
                on: .dock, activeFeatures: Array(activeSet(.accessibility, available: available, on: on)))
        }
        suite.expect([DefaultsKey.dockClickMinimize, DefaultsKey.dockClickHide, DefaultsKey.dockClickCycleWindows]
                .allSatisfy { dockNeedsAccessibility(available: [.dockClick], on: [$0]) }
                && dockNeedsAccessibility(available: [.dockPreview], on: [DefaultsKey.dockPreviewEnabled])
                && !dockNeedsAccessibility(available: [.dockPreview], on: [DefaultsKey.dockClickMinimize])
                && !dockNeedsAccessibility(available: allFeatures, on: [DefaultsKey.switcherEnabled]),
               "the Dock page asks for Accessibility while Dock Preview or any Dock click action is on")
        suite.expect(AppFeature.mixer.settingsDestination
                == FeatureSettingsDestination(.general, sectionAnchor: .mixer)
                && AppFeature.soundOutputSwitcher.settingsDestination
                    == FeatureSettingsDestination(.general, sectionAnchor: .soundOutputSwitcher)
                && AppFeature.audioPriority.settingsDestination
                    == FeatureSettingsDestination(.general, sectionAnchor: .audioPriority),
               "Mixer, output switcher and audio priority have separate General controls")
        suite.expect(AppFeature.windowMaximizer.settingsDestination
                == FeatureSettingsDestination(.windowLayout, sectionAnchor: .windowMaximizer)
                && pageVisible(.windowLayout, available: [.windowMaximizer])
                && !pageVisible(.windowLayout,
                                available: allFeatures.subtracting([.windowLayout, .windowMaximizer])),
               "the green button override and its exception list keep the window layout page on their own")
        suite.expect(AppFeature.cleaningMode.settingsDestination
                == FeatureSettingsDestination(.quickTools, sectionAnchor: .cleaningMode),
               "cleaning mode lands on Quick Tools cleaning mode section")
        suite.expect(AppFeature.musicBlock.settingsDestination
                == FeatureSettingsDestination(.general, sectionAnchor: .musicBlocking)
                && AppFeature.diskImageInstaller.settingsDestination
                == FeatureSettingsDestination(.features),
               "features without dedicated pages use explicit nearest Settings destinations")
        suite.expect(!AppFeature.diskImageInstaller.hasNavigableSettingsDestination
                && AppFeature.allCases.filter { $0 != .diskImageInstaller }
                    .allSatisfy(\.hasNavigableSettingsDestination),
               "a feature without a separate configuration surface does not show a dead-end link")
        suite.expect(AppFeature.monitorCPU.settingsDestination == FeatureSettingsDestination(.monitor)
                && AppFeature.fanControl.settingsDestination
                == FeatureSettingsDestination(.monitor, sectionAnchor: .fanControl),
               "shared monitor destinations distinguish the dedicated fan controls")
        let settingsRouter = SettingsRouter.shared
        let companionRouter = SettingsRouter()
        companionRouter.request(AppFeature.notchMascot.settingsDestination)
        suite.expect(companionRouter.page == .notch && companionRouter.notchCompanion
                     && pageVisible(companionRouter.page, available: [.notchMascot]),
                     "the companion's settings remain reachable when it alone is installed, including the install-island prompt")
        suite.expect(pageVisible(companionRouter.page, available: [.notch, .notchMascot])
                     && !pageVisible(companionRouter.page, available: []),
                     "the companion shares the installed island's page without exposing it when every extension is uninstalled")
        var settingsRequestCount = 0
        var settingsRequestsPublishedReady = true
        let settingsRequestObservation = settingsRouter.$requestID
            .dropFirst()
            .sink { requestID in
                settingsRequestCount += 1
                settingsRequestsPublishedReady =
                    settingsRequestsPublishedReady
                    && settingsRouter.pendingDestinationRequest?.id == requestID
            }
        let repeatedDestination = FeatureSettingsDestination(.mouse, sectionAnchor: .middleClick)
        settingsRouter.request(repeatedDestination)
        let firstSettingsRequestID = settingsRouter.requestID
        settingsRouter.request(repeatedDestination)
        suite.expect(settingsRouter.destination == repeatedDestination
                && settingsRouter.page == repeatedDestination.page,
               "a Settings destination request selects its page and preserves its anchor")
        suite.expect(settingsRequestCount == 2 && settingsRouter.requestID != firstSettingsRequestID,
               "repeated requests for the same Settings destination remain observable")
        suite.expect(settingsRequestsPublishedReady,
               "a Settings request is ready to consume when its request identity is published")
        let repeatedSettingsRequestID = settingsRouter.requestID
        settingsRouter.consumeDestinationRequest(id: firstSettingsRequestID)
        suite.expect(settingsRouter.pendingDestinationRequest?.id == repeatedSettingsRequestID,
               "consuming an older Settings request cannot clear a newer request")
        settingsRouter.consumeDestinationRequest(id: repeatedSettingsRequestID)
        suite.expect(settingsRouter.pendingDestinationRequest == nil,
               "a handled Settings destination request is cleared")

        let featuresDestination = FeatureSettingsDestination(.features)
        settingsRouter.request(featuresDestination, targetFeature: .homebrew)
        let firstFeatureTargetRequestID = settingsRouter.requestID
        suite.expect(settingsRouter.pendingFeatureTarget?.id == firstFeatureTargetRequestID
                && settingsRouter.pendingFeatureTarget?.feature == .homebrew,
               "requesting Features with a target feature publishes a matching feature-target request")
        settingsRouter.request(featuresDestination, targetFeature: .homebrew)
        let secondFeatureTargetRequestID = settingsRouter.requestID
        suite.expect(secondFeatureTargetRequestID != firstFeatureTargetRequestID
                && settingsRouter.pendingFeatureTarget?.id == secondFeatureTargetRequestID,
               "repeated requests for the same target feature remain observable")
        settingsRouter.consumeFeatureTarget(id: firstFeatureTargetRequestID)
        suite.expect(settingsRouter.pendingFeatureTarget?.id == secondFeatureTargetRequestID,
               "consuming an older feature-target request cannot clear a newer target")
        settingsRouter.consumeFeatureTarget(id: secondFeatureTargetRequestID)
        suite.expect(settingsRouter.pendingFeatureTarget == nil,
               "a handled feature-target request is cleared")
        settingsRouter.request(featuresDestination, targetFeature: .diskImageInstaller)
        suite.expect(settingsRouter.pendingFeatureTarget?.feature == .diskImageInstaller,
               "requesting a different target feature is observable")
        settingsRouter.request(repeatedDestination)
        suite.expect(settingsRouter.pendingFeatureTarget == nil,
               "a later generic request clears any unconsumed feature target so it cannot leak into unrelated navigation")

        settingsRouter.cleanerTool = "tool-id"
        settingsRouter.request(FeatureSettingsDestination(.cleaner))
        suite.expect(settingsRouter.page == .cleaner && settingsRouter.cleanerTool == "tool-id",
               "requesting Cleaner Settings preserves its one-shot tool hint")
        settingsRouter.consumeDestinationRequest(id: settingsRouter.requestID)
        settingsRouter.cleanerTool = nil
        settingsRouter.page = .general
        withExtendedLifetime(settingsRequestObservation) {}

        let historyRouter = SettingsRouter()
        let initialHistoryRequestID = historyRouter.requestID
        historyRouter.goBack()
        historyRouter.goForward()
        suite.expect(historyRouter.page == .general
                && historyRouter.requestID == initialHistoryRequestID,
               "an empty Settings history does not navigate or publish requests")
        historyRouter.page = .about
        historyRouter.request(repeatedDestination)
        historyRouter.goBack()
        suite.expect(historyRouter.page == .about
                && historyRouter.destination == FeatureSettingsDestination(.about),
               "Settings Back includes direct sidebar-style page assignments")
        historyRouter.goBack()
        suite.expect(historyRouter.page == .general,
               "Settings Back reaches the initial page")
        let oldestHistoryRequestID = historyRouter.requestID
        historyRouter.goBack()
        suite.expect(historyRouter.requestID == oldestHistoryRequestID,
               "Settings Back stops at the oldest visit")
        historyRouter.goForward()
        suite.expect(historyRouter.page == .about,
               "Settings Forward retraces the visited pages")
        historyRouter.goForward()
        suite.expect(historyRouter.destination == repeatedDestination
                && historyRouter.pendingDestinationRequest?.destination == repeatedDestination,
               "Settings history restores section anchors with a fresh focus request")
        let newestHistoryRequestID = historyRouter.requestID
        historyRouter.goForward()
        suite.expect(historyRouter.requestID == newestHistoryRequestID,
               "Settings Forward stops at the newest visit")

        historyRouter.page = .mouse
        let refinedDestination = FeatureSettingsDestination(.mouse, sectionAnchor: .smoothScroll)
        historyRouter.request(refinedDestination)
        historyRouter.request(refinedDestination)
        historyRouter.goBack()
        suite.expect(historyRouter.page == .about,
               "repeated page selections and same-page section requests do not duplicate history")
        historyRouter.goForward()
        suite.expect(historyRouter.destination == refinedDestination,
               "same-page section requests refine the destination restored by history")
        historyRouter.goBack()
        historyRouter.page = .support
        let branchedHistoryRequestID = historyRouter.requestID
        historyRouter.goForward()
        suite.expect(historyRouter.page == .support
                && historyRouter.requestID == branchedHistoryRequestID,
               "a new sidebar visit after Back discards forward history")
        historyRouter.goBack()
        historyRouter.request(FeatureSettingsDestination(.features), targetFeature: .homebrew)
        historyRouter.goForward()
        suite.expect(historyRouter.page == .features,
               "a destination request after Back also discards forward history")
        historyRouter.page = .advanced
        suite.expect(historyRouter.destination == FeatureSettingsDestination(.advanced)
                && historyRouter.pendingDestinationRequest == nil
                && historyRouter.pendingFeatureTarget == nil,
               "direct page navigation synchronizes the destination and clears stale reveal requests")

        let generalToolRouter = SettingsRouter()
        let mixerDestination = FeatureSettingsDestination(.general, sectionAnchor: .mixer)
        let musicBlockingDestination = FeatureSettingsDestination(.general, sectionAnchor: .musicBlocking)
        generalToolRouter.request(mixerDestination)
        generalToolRouter.request(musicBlockingDestination)
        generalToolRouter.request(musicBlockingDestination)
        generalToolRouter.goBack()
        suite.expect(generalToolRouter.destination == mixerDestination,
               "Settings Back returns to the previous General tool")
        generalToolRouter.goBack()
        suite.expect(generalToolRouter.destination == FeatureSettingsDestination(.general),
               "Settings Back returns from a General tool to the General overview")
        generalToolRouter.goForward()
        generalToolRouter.goForward()
        suite.expect(generalToolRouter.destination == musicBlockingDestination,
               "Settings Forward retraces General tools")
        generalToolRouter.page = .energy
        generalToolRouter.request(FeatureSettingsDestination(.energy, sectionAnchor: .keepAwake))
        generalToolRouter.request(FeatureSettingsDestination(.energy, sectionAnchor: .brightness))
        generalToolRouter.request(FeatureSettingsDestination(.energy, sectionAnchor: .extraBrightness),
                                  replacingVisit: true)
        generalToolRouter.goBack()
        suite.expect(generalToolRouter.destination == FeatureSettingsDestination(.energy, sectionAnchor: .keepAwake),
               "Settings Back returns to the previous Energy tool, and a fallback replaces the visit")

        let hiddenHistoryRouter = SettingsRouter()
        hiddenHistoryRouter.page = .mouse
        hiddenHistoryRouter.page = .about
        hiddenHistoryRouter.goBack(isPageVisible: { $0 != .mouse })
        suite.expect(hiddenHistoryRouter.page == .general,
               "Settings Back skips pages whose features are no longer available")
        hiddenHistoryRouter.goForward(isPageVisible: { $0 != .mouse })
        suite.expect(hiddenHistoryRouter.page == .about,
               "skipping a hidden page preserves forward history")
        let visibleHistoryRequestID = hiddenHistoryRouter.requestID
        hiddenHistoryRouter.goBack(isPageVisible: { _ in false })
        suite.expect(hiddenHistoryRouter.page == .about
                && hiddenHistoryRouter.requestID == visibleHistoryRequestID,
               "Settings history stays put when no earlier page is visible")
        hiddenHistoryRouter.cleanerTool = "stale-tool"
        hiddenHistoryRouter.goBack()
        suite.expect(hiddenHistoryRouter.page == .mouse
                && hiddenHistoryRouter.cleanerTool == nil,
               "history can revisit re-enabled pages without replaying a stale Cleaner tool hint")

        let toolHistoryRouter = SettingsRouter()
        let sharedMouseDestination = AppFeature.scrollHorizontal.settingsDestination
        toolHistoryRouter.request(sharedMouseDestination, sidebarFeature: .scrollHorizontal)
        suite.expect(toolHistoryRouter.sidebarFeature == .scrollHorizontal,
               "Settings navigation keeps the requested tool when tools share a section")
        toolHistoryRouter.request(sharedMouseDestination, sidebarFeature: .scrollInverter)
        suite.expect(toolHistoryRouter.sidebarFeature == .scrollInverter,
               "switching between tools on one section updates the selected tool")
        let audioPriorityDestination = AppFeature.audioPriority.settingsDestination
        toolHistoryRouter.request(audioPriorityDestination, sidebarFeature: .audioPriority)
        toolHistoryRouter.page = .about
        toolHistoryRouter.goBack()
        suite.expect(toolHistoryRouter.destination == audioPriorityDestination
                && toolHistoryRouter.sidebarFeature == .audioPriority,
               "Settings Back restores the selected tool alongside its destination")
        toolHistoryRouter.goForward()
        suite.expect(toolHistoryRouter.page == .about && toolHistoryRouter.sidebarFeature == nil,
               "visiting a generic page clears the previous tool selection")

        // MARK: Display brightness (DDC/CI helpers)

        // Every section of the service below its "Rebuild (work queue)" MARK
        // runs on the private work queue, so a display's user-facing name is
        // read from NSScreen on the main thread and handed to the rebuild.
        // AppKit reached from below the line would be a main thread violation
        // on every hotplug, wake and panel open.
        let brightnessSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Display/BrightnessService.swift",
            encoding: .utf8)) ?? ""
        let brightnessWorkQueueHalf = brightnessSource
            .components(separatedBy: "// MARK: - Rebuild (work queue)").last ?? ""
        // Comments are stripped first: a note naming the symbol it bans is not
        // a call, and a check that cannot tell them apart goes red for prose.
        let brightnessWorkQueueCode = brightnessWorkQueueHalf
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(!brightnessWorkQueueHalf.isEmpty && !brightnessWorkQueueCode.contains("NSScreen"),
               "the brightness work queue resolves display names without touching NSScreen")
        // Display numbers are reissued after a reconnection, so the gamma
        // restore before a switch-off must check the monitor like the others.
        suite.expect(brightnessSource.contains("baseline.fingerprint == Self.displayFingerprint(display.id)"),
               "the pre-switch-off gamma restore checks the display fingerprint")

        let ddcWrite = BrightnessSupport.writePacket(code: 0x10, value: 0x1234)
        let expectedDDCWrite: [UInt8] = [0x84, 0x03, 0x10, 0x12, 0x34, 0x8E]
        suite.expect(ddcWrite == expectedDDCWrite,
               "DDC write packet carries the set opcode, big-endian value and checksum")
        let ddcRead = BrightnessSupport.readRequestPacket(code: 0x10)
        // 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10, the bytes m1ddc sends. A Samsung
        // Odyssey G5 ignored the request without 0x51 in its checksum.
        let expectedDDCRead: [UInt8] = [0x82, 0x01, 0x10, 0xAC]
        suite.expect(ddcRead == expectedDDCRead,
               "DDC read request's checksum covers the source address")
        suite.expect(Array(BrightnessSupport.writePacket(code: 0x10, value: 100)[3...4]) == [0x00, 0x64],
               "DDC values split into high and low bytes")
        // A Dell P2715Q on the built-in HDMI port of an M1 Max MacBook Pro
        // took writes at 0x37 without changing, and answered a luminance read
        // only at 0xB7, with the same packets.
        suite.expect(BrightnessSupport.ddcChipAddress(epicProviderClass: "AppleDCPMCDP29XX") == 0xB7,
               "DDC behind the built-in HDMI port's converter goes to the converter's address")
        suite.expect(BrightnessSupport.ddcChipAddress(epicProviderClass: nil) == 0x37
                && BrightnessSupport.ddcChipAddress(epicProviderClass: "AppleDCPDPTXProxy") == 0x37,
               "every other DDC service keeps the standard address")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.brightnessDDCHDMIConverterRechecked),
               "the HDMI converter recheck marker stays on the Mac that ran it")

        var ddcReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32]
        ddcReply.append(ddcReply.reduce(UInt8(0x50)) { $0 ^ $1 })
        suite.expect(BrightnessSupport.parseReply(ddcReply, code: 0x10)?.current == 0x32
                && BrightnessSupport.parseReply(ddcReply, code: 0x10)?.maximum == 0x64,
               "a valid DDC reply yields the current and maximum values")
        var corrupted = ddcReply
        corrupted[7] ^= 0xFF
        suite.expect(BrightnessSupport.parseReply(corrupted, code: 0x10) == nil,
               "a corrupted DDC reply fails its checksum and reads as no reply")
        suite.expect(BrightnessSupport.parseReply([0x6E, 0x88], code: 0x10) == nil,
               "a short DDC reply reads as no reply")
        var staleReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x62, 0x00, 0x00, 0x64, 0x00, 0x2C]
        staleReply.append(staleReply.reduce(UInt8(0x50)) { $0 ^ $1 })
        suite.expect(BrightnessSupport.parseReply(staleReply, code: 0x10) == nil,
               "a reply for another control reads as no reply instead of that control's value")
        var staleMute: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x8D, 0x00, 0x00, 0x02, 0x00, 0x02]
        staleMute.append(staleMute.reduce(UInt8(0x50)) { $0 ^ $1 })
        suite.expect(BrightnessSupport.parseReply(staleMute, code: 0x62) == nil,
               "a valid reply to an earlier mute request reads as no reply to a volume request")
        suite.expect(BrightnessSupport.parseReply(staleMute, code: 0x8D)?.current == 2,
               "the same reply reads normally when mute was the control asked")
        var wrongOpcode = ddcReply
        wrongOpcode[2] = 0x03
        wrongOpcode[10] = wrongOpcode[0..<10].reduce(UInt8(0x50)) { $0 ^ $1 }
        suite.expect(BrightnessSupport.parseReply(wrongOpcode, code: 0x10) == nil,
               "a checksummed packet that is not a Get VCP reply reads as no reply")

        suite.expect(BrightnessSupport.sanitizedMaximum(0) == 100 && BrightnessSupport.sanitizedMaximum(255) == 255,
               "a display reporting no range falls back to the conventional scale")
        suite.expect(BrightnessSupport.normalized(current: 50, maximum: 100) == 0.5,
               "DDC values normalize to the slider scale")
        suite.expect(BrightnessSupport.normalized(current: 120, maximum: 0) == 1.0,
               "normalization clamps against the fallback range")
        suite.expect(BrightnessSupport.deviceValue(for: 0.5, maximum: 100) == 50
                && BrightnessSupport.deviceValue(for: 1.0, maximum: 255) == 255
                && BrightnessSupport.deviceValue(for: -0.2, maximum: 100) == 0
                && BrightnessSupport.deviceValue(for: 1.7, maximum: 100) == 100,
               "slider values map onto the display's own scale with clamping")
        let minimum = BrightnessSupport.extendedDimmingRange
        let black = BrightnessSupport.extendedDimmingComponents(for: 0)
        let physicalMinimum = BrightnessSupport.extendedDimmingComponents(for: minimum)
        let full = BrightnessSupport.extendedDimmingComponents(for: 1)
        suite.expect(black.hardware == 0 && black.picture == 0
                && physicalMinimum.hardware == 0 && physicalMinimum.picture == 1
                && full.hardware == 1 && full.picture == 1,
               "extended dimming reaches black below the hardware minimum and restores the picture above it")
        suite.expect(BrightnessSupport.extendedDimmingComponents(
            for: BrightnessSupport.reconnectedDimLevel(0)).picture == 1,
            "reconnecting a black display restores a visible picture at the hardware minimum")
        let midway = BrightnessSupport.extendedDimmingComponents(for: minimum / 2)
        suite.expect(midway.hardware == 0 && midway.picture == 0.5
                && BrightnessSupport.extendedDimmingComponents(for: 0.625).hardware == 0.5,
               "only the lower part of the slider scales the picture")
        suite.expect(BrightnessSupport.extendedDimmingLevel(hardware: 0, remembered: 0.1,
                                                              pictureDimmed: true) == 0.1
                && BrightnessSupport.extendedDimmingLevel(hardware: 0, remembered: 0.1,
                                                             pictureDimmed: false) == minimum
                && BrightnessSupport.extendedDimmingLevel(hardware: 0.5, remembered: 0.1,
                                                             pictureDimmed: true) == 0.625,
               "a rebuild keeps only an app-applied picture dim and honors a changed hardware level")
        suite.expect(BrightnessSupport.steppedKeyboardLightLevel(current: 0.5, direction: -1)
                == 0.5 - BrightnessSupport.keyboardLightStep
                && BrightnessSupport.steppedKeyboardLightLevel(current: 0.5, direction: 1)
                == 0.5 + BrightnessSupport.keyboardLightStep,
               "keyboard brightness shortcuts move by one system-sized step")
        suite.expect(BrightnessSupport.steppedKeyboardLightLevel(current: 0, direction: -1) == 0
                && BrightnessSupport.steppedKeyboardLightLevel(current: 1, direction: 1) == 1,
               "keyboard brightness shortcut steps clamp to the supported range")
        suite.expect(BrightnessSupport.steppedKeyboardLightLevel(current: .nan, direction: 1) == 0,
               "an invalid keyboard brightness reading never reaches the private setter")
        suite.expect(BrightnessSupport.sliderKeyboardLightLevel(0.37) == 0.37
                && BrightnessSupport.sliderKeyboardLightLevel(-0.2) == 0
                && BrightnessSupport.sliderKeyboardLightLevel(1.4) == 1,
               "the keyboard light slider passes levels through and clamps the ends")
        suite.expect(BrightnessSupport.sliderKeyboardLightLevel(.nan) == nil
                && BrightnessSupport.sliderKeyboardLightLevel(.infinity) == nil,
               "a slider value that is not a number never reaches the private setter")

        // EDID UUID chunks at fixed positions: vendor, product (little endian),
        // manufacture date, image size.
        var serviceIdentity = BrightnessSupport.ServiceIdentity()
        serviceIdentity.edidUUID = "10AC5FA0-0000-0000-1E19-0000003C2200"
        serviceIdentity.ordinal = 1
        var displayIdentity = BrightnessSupport.DisplayIdentity()
        displayIdentity.vendorID = 0x10AC
        displayIdentity.productID = 0xA05F
        displayIdentity.weekOfManufacture = 30
        displayIdentity.yearOfManufacture = 2015
        displayIdentity.horizontalImageSize = 600
        displayIdentity.verticalImageSize = 340
        suite.expect(BrightnessSupport.matchScore(service: serviceIdentity, display: displayIdentity) == 4,
               "every EDID identity chunk scores one point")
        serviceIdentity.ioDisplayLocation = "IOService:/some/path"
        displayIdentity.ioDisplayLocation = "IOService:/some/path"
        suite.expect(BrightnessSupport.matchScore(service: serviceIdentity, display: displayIdentity) == 14,
               "a registry path match is decisive on top of the EDID chunks")
        suite.expect(BrightnessSupport.matchScore(service: BrightnessSupport.ServiceIdentity(),
                                            display: BrightnessSupport.DisplayIdentity()) == 0,
               "empty identities never match")

        let assignment = BrightnessSupport.assignServices(scores: [
            (displayIndex: 0, serviceOrdinal: 1, score: 2),
            (displayIndex: 0, serviceOrdinal: 2, score: 11),
            (displayIndex: 1, serviceOrdinal: 1, score: 3),
            (displayIndex: 1, serviceOrdinal: 2, score: 4),
        ])
        suite.expect(assignment == [0: 2, 1: 1],
               "each display gets its strongest unambiguous service")
        suite.expect(BrightnessSupport.assignServices(scores: [(0, 1, 11), (0, 2, 3), (1, 2, 1)])
                == [0: 1],
               "a spare service with stronger evidence for the first display cannot go to the second")
        suite.expect(BrightnessSupport.assignServices(scores: [(displayIndex: 0, serviceOrdinal: 1, score: 0)])
                .isEmpty,
               "zero-score pairs never pair up")

        suite.expect(BrightnessSupport.channelOutcome(writeAccepted: true, replyParsed: true) == .live,
               "a parsed reply means a live DDC channel")
        suite.expect(BrightnessSupport.channelOutcome(writeAccepted: true, replyParsed: false) == .writeOnly,
               "accepted writes without replies keep a blind slider")
        suite.expect(BrightnessSupport.channelOutcome(writeAccepted: false, replyParsed: false) == .dead,
               "rejected writes mean no DDC reaches the display (HDMI conversion)")
        suite.expect(BrightnessSupport.ddcProbeAttempts()
                == BrightnessSupport.retryAttempts + 1
                && BrightnessSupport.ddcProbeWriteCycles(classifyingChannel: true) == 1,
               "channel discovery keeps its reply chances but sends one spaced write each")
        suite.expect(BrightnessSupport.ddcProbeWriteCycles(classifyingChannel: true,
                                                     isFinalAttempt: true)
                == BrightnessSupport.writeCycles,
               "discovery pairs its requests once before writing a channel off as unreadable")
        suite.expect(BrightnessSupport.ddcProbeWriteCycles(classifyingChannel: false,
                                                     isFinalAttempt: true)
                == BrightnessSupport.writeCycles,
               "a classified channel keeps its paired requests on every attempt")
        suite.expect(BrightnessSupport.ddcProbeAttempts()
                == BrightnessSupport.retryAttempts + 1
                && BrightnessSupport.ddcProbeWriteCycles(classifyingChannel: false)
                == BrightnessSupport.writeCycles,
               "answering channels retain their field-proven read and write retries")
        let hardware: [UInt32: String] = [1: "7:8:10", 2: "7:8:11", 3: "7:9:0",
                                          4: "7:9:12", 5: "7:9:12"]
        suite.expect(BrightnessSupport.renameableDisplays(hardware) == [1: "7:8:10", 2: "7:8:11"],
                     "monitor aliases distinguish serials and skip missing or duplicated identities")
        let online: [UInt32: String] = [1: "7:8:10", 2: "7:8:11"]
        suite.expect(BrightnessSupport.renameableDisplays(online, offline: [3: "7:8:12"])
                     == [1: "7:8:10", 2: "7:8:11", 3: "7:8:12"],
                     "a switched-off monitor keeps its label beside the connected monitors")
        suite.expect(BrightnessSupport.renameableDisplays(online, offline: [3: "7:8:11", 4: "7:9:0"])
                     == [1: "7:8:10"],
                     "an offline row cannot share an alias with a live monitor or claim a missing serial")

        let ddcPath = BrightnessSupport.ddcPathKey(
            displayFingerprint: "1507:9218:245",
            ioDisplayLocation: "IOService:/port/1")
        suite.expect(ddcPath == "1507:9218:245|IOService:/port/1",
               "a DDC capability cache key binds the physical display to its connection path")
        suite.expect(BrightnessSupport.ddcPathKey(displayFingerprint: "1507:9218:245",
                                            ioDisplayLocation: "") == nil,
               "a display without a stable connection path is never cached")
        let rememberedPaths = BrightnessSupport.updatedRememberedPaths(
            ["old", "same", "other", "same"], path: "same", remembered: true, limit: 3)
        suite.expect(rememberedPaths == ["old", "other", "same"],
               "remembering a write-only path deduplicates it and makes it newest")
        suite.expect(BrightnessSupport.updatedRememberedPaths(
            rememberedPaths, path: "other", remembered: false, limit: 3) == ["old", "same"],
               "a changed DDC result invalidates the remembered path")
        suite.expect(BrightnessSupport.updatedRememberedPaths(
            ["one", "two", "three"], path: "four", remembered: true, limit: 3)
            == ["two", "three", "four"],
               "the write-only path cache remains bounded")
        suite.expect(!BrightnessSupport.shouldProbe(
            pathKey: ddcPath, rememberedPaths: [ddcPath!])
                && BrightnessSupport.shouldProbe(
                    pathKey: "another", rememberedPaths: [ddcPath!])
                && BrightnessSupport.shouldProbe(
                    pathKey: nil, rememberedPaths: [ddcPath!]),
               "only the same physical display path skips future DDC probes")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(
            DefaultsKey.brightnessDDCWriteOnlyPaths),
               "per-monitor DDC capability never travels in a settings backup")
        suite.expect(SettingsBackupSupport.machineStateKeys.contains(
            DefaultsKey.brightnessDDCReadChecksumRechecked)
                && !SettingsBackupSupport.exportKeys().contains(
                    DefaultsKey.brightnessDDCReadChecksumRechecked),
               "the DDC checksum recheck marker stays on the Mac that ran it")
        suite.expect(SettingsBackupSupport.machineStateKeys.contains(
            DefaultsKey.brightnessForcedSoftwarePaths)
                && !SettingsBackupSupport.exportKeys().contains(
                    DefaultsKey.brightnessForcedSoftwarePaths),
               "a hand-picked software dimming route never travels in a settings backup")
        suite.expect(SettingsBackupSupport.machineStateKeys.contains(
            DefaultsKey.brightnessExtendedDimmingPaths)
                && !SettingsBackupSupport.exportKeys().contains(
                    DefaultsKey.brightnessExtendedDimmingPaths),
               "the per-monitor extended dimming choice stays on this Mac")
        for surface in ["Sources/Vorssaint/UI/Settings/EnergySettings.swift",
                        "Sources/Vorssaint/UI/MenuPanel/BrightnessSection.swift"] {
            let source = (try? String(contentsOfFile: surface, encoding: .utf8)) ?? ""
            suite.expect(source.contains("SoftwareDimmingButton(display: display"),
                   "\(surface) offers the software dimming choice on its display rows")
        }
        let oneDisplay = BrightnessSupport.DisplayTopology(online: [1], active: [1])
        let twoDisplays = BrightnessSupport.DisplayTopology(online: [1, 2], active: [1, 2])
        suite.expect(!BrightnessSupport.shouldQueueRebuild(topology: oneDisplay, pending: oneDisplay),
               "opening Displays does not queue the same monitor scan twice")
        suite.expect(BrightnessSupport.shouldQueueRebuild(topology: twoDisplays, pending: oneDisplay),
               "a connected monitor always queues a fresh display scan")
        suite.expect(BrightnessSupport.shouldQueueRebuild(topology: oneDisplay, pending: oneDisplay,
                                                    force: true),
               "wake recovery can rebuild unchanged display ids")
        suite.expect(BrightnessSupport.brightnessAfterRebuild(probed: 0.3, pending: 0.8) == 0.8,
               "a brightness change made during discovery survives the final probe")
        suite.expect(BrightnessSupport.brightnessAfterRebuild(probed: 0.3, pending: nil) == 0.3,
               "a rebuild keeps the monitor reading when no change is waiting")
        suite.expect(!BrightnessSupport.canConfigureDisplay(enabled: true, isBuiltIn: true,
                                                     lidClosed: true),
               "a closed lid prevents enabling the built-in display")
        for lidClosed: Bool? in [true, false, nil] {
            suite.expect(BrightnessSupport.canConfigureDisplay(enabled: true, isBuiltIn: false,
                                                         lidClosed: lidClosed),
                   "external display enables ignore lid state")
            for isBuiltIn in [true, false] {
                suite.expect(BrightnessSupport.canConfigureDisplay(enabled: false,
                                                             isBuiltIn: isBuiltIn,
                                                             lidClosed: lidClosed),
                       "display disables ignore lid state")
            }
        }
        for lidClosed: Bool? in [false, nil] {
            suite.expect(BrightnessSupport.canConfigureDisplay(enabled: true, isBuiltIn: true,
                                                         lidClosed: lidClosed),
                   "an open or unavailable lid reading preserves built-in restoration")
        }
        suite.expect(BrightnessSupport.canDisableDisplay(drawableDisplayIDs: [1, 3], target: 3),
               "one display can be disabled while another remains active")
        suite.expect(!BrightnessSupport.canDisableDisplay(drawableDisplayIDs: [1], target: 1),
               "the final active display can never be disabled")
        suite.expect(!BrightnessSupport.canDisableDisplay(drawableDisplayIDs: [1, 3], target: 8),
               "an inactive display cannot enter the disable path")
        suite.expect(BrightnessSupport.drawableDisplayIDs(
            onlineDisplayIDs: [1, 2], activeDisplayIDs: [1, 2, 9], virtualDisplayIDs: [2]) == [1],
               "only online active displays with a visible picture prevent recovery")
        // Measured on a MacBook whose panel (1) mirrors an HDMI monitor (2)
        // beside an extended one (3): the active list was [2, 3].
        let mirrored = BrightnessSupport.participatingDisplayIDs(
            activeDisplayIDs: [2, 3], mirrorSources: [1: 2])
        suite.expect(mirrored == [1, 2, 3],
               "a panel mirroring an active monitor keeps its controls")
        suite.expect(BrightnessSupport.canDisableDisplay(
            drawableDisplayIDs: BrightnessSupport.drawableDisplayIDs(
                onlineDisplayIDs: [1, 2, 3], activeDisplayIDs: mirrored, virtualDisplayIDs: []),
            target: 1),
               "a mirroring panel is a drawable display its power button can switch off")
        suite.expect(BrightnessSupport.participatingDisplayIDs(
            activeDisplayIDs: [3], mirrorSources: [1: 2]) == [3],
               "a display mirroring a source that is off shows no picture")
        suite.expect(BrightnessSupport.drawableDisplayIDs(
            onlineDisplayIDs: [2], activeDisplayIDs: [2], virtualDisplayIDs: [2]).isEmpty,
               "a virtual-only active display leaves the machine effectively headless")
        let onePhysicalOneVirtual = BrightnessSupport.drawableDisplayIDs(
            onlineDisplayIDs: [1, 2], activeDisplayIDs: [1, 2], virtualDisplayIDs: [2])
        suite.expect(!BrightnessSupport.canDisableDisplay(drawableDisplayIDs: onePhysicalOneVirtual,
                                                    target: 1),
               "a virtual display never makes it safe to disable the last physical display")
        suite.expect(BrightnessSupport.headlessRecoveryCandidates(
            drawableDisplayIDs: [3], managedDisabledIDs: [1], builtInDisabledIDs: [1]).isEmpty,
               "an active external display preserves an intentionally disabled built-in panel")
        suite.expect(BrightnessSupport.headlessRecoveryCandidates(
            drawableDisplayIDs: [], managedDisabledIDs: [1, 4], builtInDisabledIDs: [1]) == [1, 4],
               "losing the last active display tries the built-in panel before other managed displays")
        suite.expect(BrightnessSupport.headlessRecoveryCandidates(
            drawableDisplayIDs: [], managedDisabledIDs: [7, 4], builtInDisabledIDs: []) == [4, 7],
               "a headless desktop Mac can recover one display switched off by this app")
        suite.expect(BrightnessSupport.headlessRecoveryCandidates(
            drawableDisplayIDs: [], managedDisabledIDs: [], builtInDisabledIDs: [1]).isEmpty,
               "a display disabled elsewhere is never changed during headless recovery")
        // CoreGraphics runs a reconfiguration's callbacks inline on the driving
        // thread, and in this process those callbacks are AppKit's, so the
        // transaction belongs to the main thread. Getting it wrong hangs the
        // app rather than returning a wrong answer, and no pure helper can
        // carry that, so it is pinned against the CoreGraphics symbols.
        suite.expect(brightnessSource.components(separatedBy: "CGBeginDisplayConfiguration(").count == 2
               && brightnessSource.components(separatedBy: "CGCompleteDisplayConfiguration(").count == 2,
               "every display power change goes through the one reconfiguration transaction")
        let beforeDisplayConfiguration = brightnessSource
            .components(separatedBy: "CGBeginDisplayConfiguration(").first ?? ""
        suite.expect((beforeDisplayConfiguration.components(separatedBy: "func ").last ?? "")
                .contains("Thread.isMainThread"),
               "the display reconfiguration transaction refuses to start off the main thread")
        let configurationEntry = (beforeDisplayConfiguration
            .components(separatedBy: "func ").last ?? "")
            .replacingOccurrences(of: #"(?s)/\*.*?\*/|//[^\n]*"#, with: "",
                                  options: .regularExpression)
        suite.expect(configurationEntry.range(
                    of: #"\bBrightnessSupport\s*\.\s*canConfigureDisplay\s*\("#,
                    options: .regularExpression) != nil
                && configurationEntry.range(of: #"\bCGDisplayIsBuiltin\s*\("#,
                                            options: .regularExpression) != nil,
               "the shared transaction checks the live built-in and lid state before beginning")

        // A `UserDefaults` write posts `didChangeNotification`, and the
        // observers registered with `queue: .main` make that post wait for the
        // main thread. Held under `stateLock` it waits on a main thread that
        // can itself be waiting for the same lock inside `canToggleDisplay`,
        // called from a SwiftUI body, and the app hangs with nothing left that
        // can end it (issue #647). Which thread the write happens to run on
        // does not change that, so it is the locked region that is pinned.
        let lockedRegions = brightnessSource.components(separatedBy: "stateLock.lock()")
            .dropFirst()
            .map { $0.components(separatedBy: "stateLock.unlock()").first ?? $0 }
        suite.expect(!lockedRegions.isEmpty
               && lockedRegions.allSatisfy { !$0.contains("SwitchedOff(") },
               "the list of displays switched off is never written while stateLock is held")

        // The same transaction relays its screen change to AppKit inline, and
        // switching off the display the panel is on makes AppKit lay that panel
        // out again right there: the power button's body is evaluated while
        // this app holds the display server busy, so anything it asks the
        // display server is a question the same thread is still answering, and
        // the app freezes with nothing left that can end it (issue #969). The
        // body decides from the published snapshot instead, and the live
        // reading stays where it guards the switch itself. Comments are
        // stripped first: a note naming what it bans is not a call.
        let canToggleCode = ((brightnessSource
            .components(separatedBy: "func canToggleDisplay(").last ?? "")
            .components(separatedBy: "\n    }").first ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(!canToggleCode.isEmpty
               && canToggleCode.contains("drawableDisplays")
               && !canToggleCode.contains("Self.drawableDisplayIDs(")
               && !canToggleCode.contains("stateLock"),
               "the panel reads whether a display can be switched off without asking the display server")

        suite.expect(BrightnessSupport.ddcCommandDelay(nowMicroseconds: 1_000_000,
                                                 lastCommandEndMicroseconds: nil) == 0,
               "the first DDC command to a display waits nothing")
        suite.expect(BrightnessSupport.ddcCommandDelay(nowMicroseconds: 1_010_000,
                                                 lastCommandEndMicroseconds: 1_000_000) == 40_000,
               "a command chasing another waits out the standard's interval")
        suite.expect(BrightnessSupport.ddcCommandDelay(nowMicroseconds: 1_050_000,
                                                 lastCommandEndMicroseconds: 1_000_000) == 0
                && BrightnessSupport.ddcCommandDelay(nowMicroseconds: 2_000_000,
                                                     lastCommandEndMicroseconds: 1_000_000) == 0,
               "an elapsed interval clears the wait entirely")
        suite.expect(BrightnessSupport.ddcCommandDelay(nowMicroseconds: 1_000_000,
                                                 lastCommandEndMicroseconds: 2_000_000) == 0,
               "a clock that moved backwards never blocks the bus")

        suite.expect(BrightnessSupport.reconnectedDimLevel(0.0) == BrightnessSupport.reconnectionDimFloor
                && BrightnessSupport.reconnectedDimLevel(0.1) == BrightnessSupport.reconnectionDimFloor,
               "a near-black dim returns from a connection gap at the visible floor")
        suite.expect(BrightnessSupport.reconnectedDimLevel(0.7) == 0.7
                && BrightnessSupport.reconnectedDimLevel(1.0) == 1.0
                && BrightnessSupport.reconnectedDimLevel(1.4) == 1.0,
               "visible dim levels return from a gap untouched, clamped to the range")

        suite.expect(BrightnessSupport.softwareDimToRestore(remembered: 0.7, appliedByApp: false) == 1.0
                && BrightnessSupport.softwareDimToRestore(remembered: nil, appliedByApp: true) == 1.0,
               "a level read from the monitor is never replayed as a gamma dim")
        suite.expect(BrightnessSupport.softwareDimToRestore(remembered: 0.4, appliedByApp: true) == 0.4,
               "a dim this app applied is restored when the routes are rebuilt")

        suite.expect(BrightnessSupport.softwareDimFactor(for: 1.0) == 1.0
                && BrightnessSupport.softwareDimFactor(for: 0.0) == 0.0,
               "software dimming spans the whole range and zero really is black")
        suite.expect(BrightnessSupport.softwareDimFactor(for: 0.5) == 0.5
                && BrightnessSupport.softwareDimFactor(for: -0.3) == 0.0
                && BrightnessSupport.softwareDimFactor(for: 1.4) == 1.0,
               "software dimming is linear with clamping")
        suite.expect(BrightnessSupport.scaledGammaTable([0.0, 0.5, 1.0], factor: 0.5) == [0.0, 0.25, 0.5],
               "gamma tables scale toward black by the dim factor")
        let untouched: [Float] = [0.0, 0.3, 1.0]
        suite.expect(BrightnessSupport.scaledGammaTable(untouched, factor: 1.0) == untouched,
               "factor one returns the exact original table for bit-exact restores")

        // Brightness keys arrive as system-defined auxiliary control events;
        // data1 packs key code, press state and the repeat bit.
        func brightnessData1(keyCode: Int, state: Int, repeated: Bool = false) -> Int {
            (keyCode << 16) | (state << 8) | (repeated ? 1 : 0)
        }
        suite.expect(BrightnessSupport.brightnessKeyEvent(subtype: 8,
                                                    data1: brightnessData1(keyCode: 2, state: 10))
                == BrightnessSupport.BrightnessKeyEvent(delta: BrightnessSupport.brightnessKeyStep,
                                                        isKeyDown: true, isRepeat: false),
               "brightness up decodes with a positive step")
        suite.expect(BrightnessSupport.brightnessKeyEvent(subtype: 8,
                                                    data1: brightnessData1(keyCode: 3, state: 10, repeated: true))
                == BrightnessSupport.BrightnessKeyEvent(delta: -BrightnessSupport.brightnessKeyStep,
                                                        isKeyDown: true, isRepeat: true),
               "brightness down decodes with a negative step and the repeat bit")
        suite.expect(BrightnessSupport.brightnessKeyEvent(subtype: 8,
                                                    data1: brightnessData1(keyCode: 3, state: 11))?
                .isKeyDown == false,
               "the key release decodes too, so a handled press swallows both halves")
        suite.expect(BrightnessSupport.brightnessKeyEvent(subtype: 8,
                                                    data1: brightnessData1(keyCode: 16, state: 10)) == nil,
               "other media keys never decode as brightness")
        suite.expect(BrightnessSupport.brightnessKeyEvent(subtype: 1, data1: 0) == nil,
               "other system-defined subtypes never decode as brightness")
        let keyDown = BrightnessSupport.BrightnessKeyEvent(delta: -BrightnessSupport.brightnessKeyStep,
                                                           isKeyDown: true, isRepeat: false)
        let keyRepeat = BrightnessSupport.BrightnessKeyEvent(delta: -BrightnessSupport.brightnessKeyStep,
                                                             isKeyDown: true, isRepeat: true)
        let keyUp = BrightnessSupport.BrightnessKeyEvent(delta: -BrightnessSupport.brightnessKeyStep,
                                                         isKeyDown: false, isRepeat: false)
        let step = BrightnessSupport.BrightnessKeyOwner.app(delta: -BrightnessSupport.brightnessKeyStep)
        let fineStep = BrightnessSupport.BrightnessKeyOwner.app(delta: -BrightnessSupport.brightnessKeyStep / 4)
        func owner(_ ownership: inout BrightnessSupport.BrightnessKeyOwnership,
                   _ press: BrightnessSupport.BrightnessKeyEvent,
                   option: Bool = false, shift: Bool = false,
                   commandOrControl: Bool = false) -> BrightnessSupport.BrightnessKeyOwner {
            ownership.owner(of: press, option: option, shift: shift, commandOrControl: commandOrControl)
        }
        var optionPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&optionPress, keyDown, option: true) == .system
                && owner(&optionPress, keyRepeat) == .system
                && owner(&optionPress, keyUp) == .system,
               "an Option brightness press stays with the system after Option is released")
        var commandPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&commandPress, keyDown, commandOrControl: true) == .system,
               "a Command or Control brightness press goes to the system")
        var finePress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&finePress, keyDown, option: true, shift: true) == fineStep
                && owner(&finePress, keyRepeat) == fineStep
                && owner(&finePress, keyUp) != .system,
               "an Option-Shift brightness press takes quarter steps until its release")
        var plainPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&plainPress, keyDown) == step
                && owner(&plainPress, keyRepeat, option: true) == step
                && owner(&plainPress, keyUp, option: true) != .system,
               "a plain brightness press stays with the app when a modifier joins mid-press")
        var shiftPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&shiftPress, keyDown, shift: true) == step,
               "Shift alone keeps the ordinary brightness step")
        var unseenPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&unseenPress, keyRepeat, option: true, shift: true) == .system
                && owner(&unseenPress, keyUp, option: true, shift: true) == .system,
               "a brightness press whose key-down the tap never saw stays with the system")
        var unseenPlainPress = BrightnessSupport.BrightnessKeyOwnership()
        suite.expect(owner(&unseenPlainPress, keyRepeat) == .system
                && owner(&unseenPlainPress, keyUp) == .system,
               "unseen plain brightness repeats and releases stay with the system")
        var nextPress = BrightnessSupport.BrightnessKeyOwnership()
        _ = owner(&nextPress, keyDown, option: true)
        _ = owner(&nextPress, keyUp, option: true)
        suite.expect(owner(&nextPress, keyDown) == step,
               "the next plain brightness press is the app's again")
        var lostRelease = BrightnessSupport.BrightnessKeyOwnership()
        _ = owner(&lostRelease, keyDown, option: true)
        suite.expect(owner(&lostRelease, keyDown) == step,
               "a fresh brightness press is the app's even when the last release was lost")
        suite.expect(BrightnessSupport.keyboardLightOnLevel(lastNonzero: nil) == 0.5
                && BrightnessSupport.keyboardLightOnLevel(lastNonzero: 0) == 0.5
                && BrightnessSupport.keyboardLightOnLevel(lastNonzero: 0.7) == 0.7
                && BrightnessSupport.keyboardLightOnLevel(lastNonzero: 2) == 1,
               "keyboard light restores its last level or starts halfway")
        suite.expect(BrightnessSupport.steppedBrightness(0.97, delta: BrightnessSupport.brightnessKeyStep) == 1.0
                && BrightnessSupport.steppedBrightness(0.03, delta: -BrightnessSupport.brightnessKeyStep) == 0.0,
               "key steps clamp at both ends of the range")
        // The system's own brightness keys ease the panel with a call that
        // takes a change, not a level (issue #2149).
        suite.expect(BrightnessSupport.easedBrightnessChange(to: 0.3125, from: 0.25) == 0.0625
                && BrightnessSupport.easedBrightnessChange(to: 0.25, from: 0.3125) == -0.0625
                && BrightnessSupport.easedBrightnessChange(to: 1.2, from: 0.75) == 0.25,
               "an eased key step sends the change from the reported level to the clamped target")
        suite.expect(BrightnessSupport.easedBrightnessChange(to: 1, from: 1) == nil
                && BrightnessSupport.easedBrightnessChange(to: 0.5, from: -1) == nil
                && BrightnessSupport.easedBrightnessChange(to: .nan, from: 0.5) == nil,
               "a step already at its level or measured from no real level is written directly")
        suite.expect(BrightnessSupport.easedBrightnessLanded(on: 0.3125, reported: 0.3125)
                && !BrightnessSupport.easedBrightnessLanded(on: 0.3125, reported: 0.25)
                && !BrightnessSupport.easedBrightnessLanded(on: 0.265625, reported: 0.25),
               "a display still reporting its old level after an eased step gets the level directly")

        // Keyboards other than the built-in one send brightness as a plain
        // key press, which is why the pointer never got a say on them
        // (issue #287). Codes measured against the display server.
        func functionKey(_ code: Int,
                         down: Bool = true,
                         modifiers: Bool = false,
                         functionKeys: Bool = true) -> BrightnessSupport.BrightnessKeyEvent? {
            BrightnessSupport.brightnessFunctionKeyEvent(keyCode: code,
                                                         isKeyDown: down,
                                                         isRepeat: false,
                                                         hasModifiers: modifiers,
                                                         functionKeysAdjustBrightness: functionKeys)
        }
        suite.expect(functionKey(144)?.delta == BrightnessSupport.brightnessKeyStep,
               "the dedicated brightness up code steps up by one sixteenth")
        suite.expect(functionKey(145)?.delta == -BrightnessSupport.brightnessKeyStep,
               "the dedicated brightness down code steps down by one sixteenth")
        suite.expect(functionKey(113)?.delta == BrightnessSupport.brightnessKeyStep,
               "F15 steps up while the system still offers it as a brightness key")
        suite.expect(functionKey(107)?.delta == -BrightnessSupport.brightnessKeyStep,
               "F14 steps down while the system still offers it as a brightness key")
        suite.expect(functionKey(113, functionKeys: false) == nil
                && functionKey(107, functionKeys: false) == nil,
               "the function keys are left alone once the system stops using them")
        suite.expect(functionKey(144, functionKeys: false)?.delta == BrightnessSupport.brightnessKeyStep,
               "the dedicated codes mean brightness whatever the function keys do")
        suite.expect(functionKey(144, modifiers: true) == nil,
               "a modified press belongs to the system, not to us")
        suite.expect(functionKey(0) == nil && functionKey(53) == nil,
               "ordinary typing never decodes as brightness")
        suite.expect(functionKey(145, down: false)?.isKeyDown == false,
               "the release decodes too, so a consumed press consumes both halves")
        suite.expect(BrightnessSupport.isBrightnessKeyCode(144)
                && BrightnessSupport.isBrightnessKeyCode(145)
                && BrightnessSupport.isBrightnessKeyCode(107)
                && BrightnessSupport.isBrightnessKeyCode(113),
               "the four brightness codes are recognized on the fast path")
        suite.expect(!BrightnessSupport.isBrightnessKeyCode(0)
                && !BrightnessSupport.isBrightnessKeyCode(36),
               "letters and Return leave the fast path immediately")
        suite.expect(BrightnessSupport.functionKeysAdjustBrightness(symbolicHotKeys: nil),
               "the system ships the function keys as brightness keys")
        suite.expect(BrightnessSupport.functionKeysAdjustBrightness(symbolicHotKeys: [:]),
               "an untouched shortcut list means the defaults are in force")
        suite.expect(!BrightnessSupport.functionKeysAdjustBrightness(
            symbolicHotKeys: ["53": ["enabled": false]]),
               "turning the system shortcut off gives the function key back")
        suite.expect(!BrightnessSupport.functionKeysAdjustBrightness(
            symbolicHotKeys: ["54": ["enabled": NSNumber(value: false)]]),
               "the shortcut flag is read whichever way it was stored")
        suite.expect(BrightnessSupport.functionKeysAdjustBrightness(
            symbolicHotKeys: ["53": ["enabled": true], "54": ["enabled": true]]),
               "shortcuts left switched on keep the function keys as brightness")

        // Pointer routing on system-routed displays (issue #268): the system
        // only ever steps its native target, so any other display the
        // pointer picks must be stepped by the app.
        suite.expect(BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: true,
                                                          displayIsBuiltIn: false,
                                                          overlayReplacesNative: false),
               "pointer on an Apple pipeline external display steps here even without the overlay")
        suite.expect(!BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: true,
                                                           displayIsBuiltIn: true,
                                                           overlayReplacesNative: false),
               "pointer on the built-in panel keeps the system's native handling")
        suite.expect(BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: true,
                                                          displayIsBuiltIn: true,
                                                          overlayReplacesNative: true),
               "the opt-in overlay replaces native handling on the built-in panel")
        suite.expect(!BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: false,
                                                           displayIsBuiltIn: false,
                                                           overlayReplacesNative: false),
               "with pointer routing off and no overlay, the press stays with the system")
        suite.expect(BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: false,
                                                          displayIsBuiltIn: false,
                                                          overlayReplacesNative: true),
               "with the overlay on, the system target is stepped here so only one OSD draws")
        // An external keyboard's plain brightness keys must reach the island
        // or the overlay too, not only the pointer routing (beta feedback).
        suite.expect(BrightnessSupport.answersPlainBrightnessKeys(followsPointer: false, overlayReplacesNative: true,
                                                                  finerSteps: false)
                && BrightnessSupport.answersPlainBrightnessKeys(followsPointer: true, overlayReplacesNative: false,
                                                                finerSteps: false)
                && !BrightnessSupport.answersPlainBrightnessKeys(followsPointer: false, overlayReplacesNative: false,
                                                                 finerSteps: false),
               "plain brightness keys are answered here whenever the app replaces the system's handling")
        suite.expect(BrightnessSupport.answersPlainBrightnessKeys(followsPointer: false, overlayReplacesNative: false,
                                                                  finerSteps: true),
               "a finer key step answers other keyboards' plain brightness keys too")

        // Finer key steps (in-app feature request): one press never moves
        // further than the chosen step, and the system's own quarter step
        // stays a quarter.
        let standardStep = BrightnessSupport.brightnessKeyStep
        suite.expect(BrightnessSupport.KeyStep.sanitized(nil) == .standard
                && BrightnessSupport.KeyStep.sanitized("") == .standard
                && BrightnessSupport.KeyStep.sanitized("eighth") == .standard
                && BrightnessSupport.KeyStep.sanitized("half") == .half
                && BrightnessSupport.KeyStep.sanitized("quarter") == .quarter,
               "a missing or unknown key step reads as the system's standard step")
        suite.expect(BrightnessSupport.KeyStep.standard.fraction == 1.0 / 16
                && BrightnessSupport.KeyStep.half.fraction == 1.0 / 32
                && BrightnessSupport.KeyStep.quarter.fraction == 1.0 / 64,
               "key steps are a sixteenth, a thirty-second and a sixty-fourth of the range")
        suite.expect(BrightnessSupport.KeyStep.standard.limited(standardStep) == standardStep
                && BrightnessSupport.KeyStep.half.limited(standardStep) == 1.0 / 32
                && BrightnessSupport.KeyStep.half.limited(-standardStep) == -1.0 / 32
                && BrightnessSupport.KeyStep.quarter.limited(-standardStep) == -1.0 / 64,
               "a press moves the chosen step in its own direction")
        suite.expect(BrightnessSupport.KeyStep.half.limited(standardStep / 4) == 1.0 / 64
                && BrightnessSupport.KeyStep.standard.limited(-standardStep / 4) == -1.0 / 64,
               "a quarter step asked for with Option-Shift is never made coarser")
        suite.expect(BrightnessSupport.KeyStep.half.limited(3 * standardStep) == 1.0 / 32,
               "a single press can never jump by more than the chosen step")
        suite.expect(BrightnessSupport.systemQuarterSteps(for: .standard, command: false, control: false,
                                                          option: false) == nil
                && BrightnessSupport.systemQuarterSteps(for: .half, command: false, control: false,
                                                        option: false) == 2
                && BrightnessSupport.systemQuarterSteps(for: .quarter, command: false, control: false,
                                                        option: false) == 1,
               "a press left to the system becomes as many of its quarter steps as the chosen step")
        suite.expect(BrightnessSupport.systemQuarterSteps(for: .half, command: true, control: false,
                                                          option: false) == nil
                && BrightnessSupport.systemQuarterSteps(for: .half, command: false, control: true,
                                                        option: false) == nil
                && BrightnessSupport.systemQuarterSteps(for: .quarter, command: false, control: false,
                                                        option: true) == nil,
               "Command, Control and Option presses keep their system meaning, Option-Shift included")
        let upHalves = BrightnessSupport.systemQuarterStepHalves(increase: true)
        let downHalves = BrightnessSupport.systemQuarterStepHalves(increase: false)
        suite.expect(upHalves.map(\.data1) == [(2 << 16) | 0x0A00, (2 << 16) | 0x0B00]
                && downHalves.map(\.data1) == [(3 << 16) | 0x0A00, (3 << 16) | 0x0B00],
               "a sent-on quarter step is a whole press of the matching brightness key")
        suite.expect(upHalves.allSatisfy { $0.flags & 0xA0000 == 0xA0000 && $0.flags & 0x140000 == 0 }
                && upHalves.map { $0.flags & 0xFF00 } == [0x0A00, 0x0B00],
               "a sent-on quarter step carries Option and Shift and nothing that means another shortcut")
        suite.expect(upHalves.compactMap({ BrightnessSupport.brightnessKeyEvent(subtype: 8, data1: $0.data1) })
                .map(\.isKeyDown) == [true, false]
                && downHalves.compactMap({ BrightnessSupport.brightnessKeyEvent(subtype: 8, data1: $0.data1) })
                .allSatisfy { $0.delta < 0 },
               "a sent-on quarter step decodes as the same key, pressed and released")
        for increase in [true, false] {
            let events = BrightnessSupport.systemQuarterStepEvents(increase: increase, count: 2)
            let decoded = events.compactMap { NSEvent(cgEvent: $0) }
            suite.expect(events.count == 4 && decoded.count == 4
                    && decoded.allSatisfy {
                        $0.type == .systemDefined && $0.subtype.rawValue == 8 && ($0.data1 >> 16) == (increase ? 2 : 3)
                            && $0.modifierFlags.contains([.option, .shift])
                            && $0.modifierFlags.intersection([.command, .control]).isEmpty
                    }
                    && decoded.map { ($0.data1 >> 8) & 0xFF } == [0x0A, 0x0B, 0x0A, 0x0B]
                    && events.allSatisfy {
                        $0.getIntegerValueField(.eventSourceUserData) == BrightnessSupport.systemQuarterStepMarker
                    },
                   "each finer step posts the system's Option-Shift press and release, marked as this app's")
        }
        suite.expect(BrightnessSupport.plainKeyTarget(followsPointer: false, pointerDisplay: 2, systemTarget: 1) == 1
                && BrightnessSupport.plainKeyTarget(followsPointer: true, pointerDisplay: 2, systemTarget: 1) == 2
                && BrightnessSupport.plainKeyTarget(followsPointer: true, pointerDisplay: nil, systemTarget: 1) == nil
                && BrightnessSupport.plainKeyTarget(followsPointer: false, pointerDisplay: 2, systemTarget: nil) == nil,
               "without pointer routing a plain key moves the system's own target, never the pointer's display")
        suite.expect(BrightnessSupport.filledBrightnessSegments(0) == 0
                && BrightnessSupport.filledBrightnessSegments(0.01) == 1
                && BrightnessSupport.filledBrightnessSegments(0.5) == 8
                && BrightnessSupport.filledBrightnessSegments(1.2) == 16,
               "brightness overlay segments clamp and preserve non-zero levels")
        suite.expect(BrightnessSupport.wholePercent(-0.2) == 0
                && BrightnessSupport.wholePercent(0.634) == 63
                && BrightnessSupport.wholePercent(0.999) == 100
                && BrightnessSupport.wholePercent(1.2) == 100
                && BrightnessSupport.wholePercent(.infinity) == 0,
               "brightness overlay percentage rounds and clamps safely")
        // Show brightness when adjusting governs the app's overlay. The island
        // stands in for the system only while it shows notices.
        suite.expect(BrightnessSupport.overlayReplacesNative(overlayEnabled: true, islandRoutes: false,
                                                             islandShowsNotices: false),
               "the opt-in overlay replaces the system's brightness feedback")
        suite.expect(BrightnessSupport.overlayReplacesNative(overlayEnabled: false, islandRoutes: true,
                                                             islandShowsNotices: true),
               "an island that shows notices stands in for the system's brightness feedback")
        let hiddenIsland = BrightnessSupport.overlayReplacesNative(overlayEnabled: false, islandRoutes: true,
                                                                   islandShowsNotices: false)
        suite.expect(!hiddenIsland && !BrightnessSupport.stepsSystemRoutedDisplay(followsPointer: false,
                                                                                  displayIsBuiltIn: true,
                                                                                  overlayReplacesNative: hiddenIsland),
               "with the overlay off, an island hidden until hover leaves the built-in panel's key to the system")
        suite.expect(!BrightnessSupport.overlayReplacesNative(overlayEnabled: false, islandRoutes: false,
                                                              islandShowsNotices: true),
               "an island without brightness leaves the key to the system")
        suite.expect(!brightnessWorkQueueCode.contains("NotchSupport.routes(.brightness)"),
               "the app's overlay appears only with its own option, never in place of an island that shows nothing")

    }
}

/// The production lifecycle and event handlers are extracted into Service.
/// These doubles replace the workspace, permission, event tap and application
/// endpoints; no test observes real input, opens an app or terminates a process.
enum MusicLaunchBlockerContract {
    enum Environment {
        static var enabled = true
        static var playReplacement = true
        static var available = true
        static var trusted = true
        static var createsTap = true
        static var enablesTap = true
        static var now: TimeInterval = 10
        static var gestureAge: TimeInterval = 3
        static var running: [NSRunningApplication] = []
    }
    enum AppFeature {
        case musicBlock
        var isAvailable: Bool { Environment.available }
    }
    enum UserDefaults {
        static let standard = Store()
        final class Store {
            func bool(forKey key: String) -> Bool {
                key == DefaultsKey.musicBlockPlayReplacement
                    ? Environment.playReplacement : Environment.enabled
            }
        }
    }
    static func AXIsProcessTrusted() -> Bool { Environment.trusted }
    enum ProcessInfo {
        static let processInfo = Clock()
        struct Clock { var systemUptime: TimeInterval { Environment.now } }
    }
    final class Tap { var enabled = true }
    final class CGEvent {
        let timestamp: TimeInterval
        let subtype: Int
        let data1: Int
        init(at timestamp: TimeInterval, subtype: Int = 8, key: UInt16 = 16,
             state: Int = 10, repeats: Bool = false) {
            self.timestamp = timestamp
            self.subtype = subtype
            data1 = Int((UInt32(key) << 16) | (UInt32(state) << 8) | (repeats ? 1 : 0))
        }
        static func tapIsEnabled(tap: Tap) -> Bool { tap.enabled }
        static func tapEnable(tap: Tap, enable: Bool) { tap.enabled = enable && Environment.enablesTap }
    }
    struct NSEvent {
        struct Subtype { let rawValue: Int }
        let subtype: Subtype
        let data1: Int
        let timestamp: TimeInterval
        init?(cgEvent: CGEvent) {
            subtype = Subtype(rawValue: cgEvent.subtype)
            data1 = cgEvent.data1
            timestamp = cgEvent.timestamp
        }
    }
    final class NSRunningApplication {
        let bundleIdentifier: String?
        let processIdentifier: pid_t
        var forceSucceeds = true
        var terminateSucceeds = true
        var forceCalls = 0
        var terminateCalls = 0
        init(_ pid: pid_t, bundle: String? = "com.apple.Music") {
            processIdentifier = pid
            bundleIdentifier = bundle
        }
        static func runningApplications(withBundleIdentifier bundle: String) -> [NSRunningApplication] {
            Environment.running.filter { $0.bundleIdentifier == bundle }
        }
        func forceTerminate() -> Bool { forceCalls += 1; return forceSucceeds }
        func terminate() -> Bool { terminateCalls += 1; return terminateSucceeds }
    }
    enum NSWorkspace {
        static let shared = Workspace()
        static let willLaunchApplicationNotification = Notification.Name("fixture.willLaunch")
        static let didLaunchApplicationNotification = Notification.Name("fixture.didLaunch")
        static let applicationUserInfoKey = "application"
        final class Workspace { let notificationCenter = NotificationCenter() }
    }
    class Fixture {
        static let blockedBundleIDs: Set<String> = ["com.apple.Music", "com.apple.iTunes"]
        static var secondsSinceUserGesture: TimeInterval { Environment.gestureAge }
        var isEnabled: Bool { Environment.enabled && Environment.available }
        var isMonitoring = false
        var observers: [NSObjectProtocol] = []
        var mediaKeyTap: Tap?
        var lastMediaKeyAt: TimeInterval?
        var lastMediaKeyCode: UInt16?
        var judgedLaunchPID: pid_t?
        var replacementCalls = 0
        var replacementPlays: [Bool] = []
        func installMediaKeyTap() {
            if mediaKeyTap == nil, Environment.createsTap { mediaKeyTap = Tap() }
        }
        func removeMediaKeyTap() { mediaKeyTap?.enabled = false; mediaKeyTap = nil }
        func openReplacementIfConfigured(startingPlayback: Bool) {
            replacementCalls += 1
            replacementPlays.append(startingPlayback)
        }
    }

    static func run(_ suite: TestSuite) {
        let service = Service()
        defer { service.stop() }
        func reset() {
            service.stop()
            service.replacementCalls = 0
            service.replacementPlays = []
            Environment.enabled = true
            Environment.playReplacement = true
            Environment.available = true
            Environment.trusted = true
            Environment.createsTap = true
            Environment.enablesTap = true
            Environment.now = 10
            Environment.gestureAge = 3
            Environment.running = []
        }
        func launch(_ app: NSRunningApplication, did: Bool = false) {
            service.handleLaunch(Notification(name: did ? NSWorkspace.didLaunchApplicationNotification
                                                : NSWorkspace.willLaunchApplicationNotification,
                                               userInfo: [NSWorkspace.applicationUserInfoKey: app]))
        }
        func key(at: TimeInterval = 9.5, code: UInt16 = 16, state: Int = 10, repeats: Bool = false,
                 type: CGEventType = CGEventType(rawValue: 14)!) {
            let event = CGEvent(at: at, key: code, state: state, repeats: repeats)
            let passed = service.handleMediaKeyEvent(type: type, event: event)?.takeUnretainedValue()
            suite.expect(passed === event, "the blocker observes events without swallowing or replacing them")
        }
        reset()
        Environment.trusted = false
        service.syncWithPreferences()
        suite.expect(!service.isMonitoring && service.mediaKeyTap == nil && service.observers.isEmpty,
                     "without Accessibility the blocker has no tap, observer or claimed protection")
        launch(NSRunningApplication(1))
        Environment.trusted = true
        Environment.createsTap = false
        service.syncWithPreferences()
        suite.expect(!service.isMonitoring && service.observers.isEmpty,
                     "a failed tap cannot leave a launch observer making unsupported decisions")
        Environment.createsTap = true
        service.syncWithPreferences()
        let installed = service.observers.count
        service.syncWithPreferences()
        suite.expect(service.isMonitoring && service.mediaKeyTap != nil && installed == 2
                     && service.observers.count == installed,
                     "granting access starts one observer pair and repeated syncs do not duplicate it")
        let automatic = NSRunningApplication(2)
        key()
        launch(automatic)
        launch(automatic, did: true)
        suite.expect(automatic.forceCalls == 1 && automatic.terminateCalls == 0 && service.replacementCalls == 1,
                     "a detected key blocks one launch and its did-launch cannot repeat termination or replacement")
        key(code: MusicLaunchSupport.nextTrackKeyCode)
        launch(NSRunningApplication(50))
        suite.expect(service.replacementPlays == [true, false],
                     "only Play/Pause asks the replacement to play; the other media keys only open it")
        Environment.playReplacement = false
        key()
        launch(NSRunningApplication(51))
        suite.expect(service.replacementPlays == [true, false, false],
                     "turning off replacement playback still opens it without sending play")
        Environment.playReplacement = true
        let second = NSRunningApplication(3)
        launch(second)
        suite.expect(second.forceCalls == 0 && service.lastMediaKeyAt == nil,
                     "the same media key cannot terminate a second launch within its arm window")
        let manual = NSRunningApplication(4)
        key()
        Environment.gestureAge = 0.1
        launch(manual)
        Environment.gestureAge = 100
        launch(manual, did: true)
        suite.expect(manual.forceCalls == 0 && service.lastMediaKeyAt == nil,
                     "a later deliberate gesture wins and did-launch cannot reverse that decision")
        for pid: pid_t in 5...7 {
            let deliberate = NSRunningApplication(pid)
            launch(deliberate)
            suite.expect(deliberate.forceCalls == 0, "voice, automation and login without a media key are left alone")
        }
        let delayed = NSRunningApplication(8)
        key(at: 7)
        launch(delayed)
        suite.expect(delayed.forceCalls == 0, "delayed event delivery does not refresh an expired trigger")
        Environment.running = [NSRunningApplication(40)]
        key()
        Environment.running = []
        let afterExistingPlayer = NSRunningApplication(41)
        launch(afterExistingPlayer)
        suite.expect(afterExistingPlayer.forceCalls == 0 && service.lastMediaKeyAt == nil,
                     "a key sent to a running player cannot arm its later deliberate relaunch")
        for type in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput] {
            key()
            service.mediaKeyTap?.enabled = false
            key(type: type)
            let afterGap = NSRunningApplication(type == .tapDisabledByTimeout ? 9 : 10)
            launch(afterGap)
            suite.expect(afterGap.forceCalls == 0 && service.lastMediaKeyAt == nil && service.isMonitoring,
                         "recovering a disabled tap starts with no stale key evidence")
        }
        key()
        service.mediaKeyTap?.enabled = false
        let disabled = NSRunningApplication(11)
        launch(disabled)
        suite.expect(disabled.forceCalls == 0 && !service.isMonitoring && service.lastMediaKeyAt == nil,
                     "an untrusted gap detected at launch drops the trigger and reports unavailable")
        Environment.enablesTap = false
        key(type: .tapDisabledByTimeout)
        suite.expect(!service.isMonitoring && service.lastMediaKeyAt == nil,
                     "a failed recovery never advertises active protection")
        for missing in ["preference", "feature", "permission"] {
            reset()
            service.syncWithPreferences()
            key()
            if missing == "preference" { Environment.enabled = false }
            if missing == "feature" { Environment.available = false }
            if missing == "permission" { Environment.trusted = false }
            let afterDisable = NSRunningApplication(20)
            launch(afterDisable)
            key()
            suite.expect(afterDisable.forceCalls == 0 && service.observers.isEmpty
                         && service.mediaKeyTap == nil && service.lastMediaKeyAt == nil && !service.isMonitoring,
                         "losing the \(missing) prevents queued launch/event callbacks and tears down resources")
        }
        reset()
        service.syncWithPreferences()
        key()
        service.stop()
        service.syncWithPreferences()
        let restarted = NSRunningApplication(30)
        launch(restarted)
        suite.expect(restarted.forceCalls == 0, "reenabling the feature cannot reuse the prior activation's trigger")
        for event in [(UInt16(0), 10, false), (16, 11, false), (16, 10, true)] {
            key(code: event.0, state: event.1, repeats: event.2)
            suite.expect(service.lastMediaKeyAt == nil, "volume, release and repeat events do not arm a launch")
        }
        key()
        let unrelated = NSRunningApplication(31, bundle: "org.example.other")
        launch(unrelated)
        suite.expect(unrelated.forceCalls == 0 && service.lastMediaKeyAt != nil,
                     "another app's launch is never terminated and does not consume the music trigger")
        let failed = NSRunningApplication(32)
        failed.forceSucceeds = false
        failed.terminateSucceeds = false
        launch(failed)
        suite.expect(failed.forceCalls == 1 && failed.terminateCalls == 1 && service.replacementCalls == 0,
                     "a failed termination does not open a competing replacement app")
        key()
        let fallback = NSRunningApplication(33, bundle: "com.apple.iTunes")
        fallback.forceSucceeds = false
        launch(fallback)
        suite.expect(fallback.forceCalls == 1 && fallback.terminateCalls == 1 && service.replacementCalls == 1,
                     "a successful normal termination still opens the configured replacement once")
    }
}
