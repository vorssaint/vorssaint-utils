// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The teleprompter's decisions: how a script splits into pages, how speech
/// moves the reading position, when the voice counts as speaking, where the
/// panel goes, and which permissions, defaults and backup keys it touches.
enum TeleprompterTests {
    static func run(_ suite: TestSuite) {
        pages(suite)
        tracking(suite)
        voice(suite)
        layout(suite)
        catalog(suite)
    }

    private static func pages(_ suite: TestSuite) {
        let script = "Hello there.\n---\n\n  ---  \nSecond page\nstill second\n---\n"
        suite.expect(TeleprompterSupport.pages(from: script) == ["Hello there.", "Second page\nstill second"],
                     "a marker line splits pages and blank pages are dropped")
        suite.expect(TeleprompterSupport.pages(from: "a --- b") == ["a --- b"],
                     "the marker splits only when it is the whole line")
        suite.expect(TeleprompterSupport.pages(from: " \n\n").isEmpty, "a blank script has no pages")
        let words = TeleprompterSupport.words(in: "Café, déjà-vu! 42")
        suite.expect(words.map(\.key) == ["cafe", "deja", "vu", "42"],
                     "words compare without case, accents or punctuation, got \(words.map(\.key))")
        let page = "Café, déjà-vu! 42" as NSString
        suite.expect(page.substring(with: words[0].range) == "Café",
                     "each word keeps its range in the page for highlighting")
    }

    private static func tracking(_ suite: TestSuite) {
        func tracker(_ text: String) -> TeleprompterTracker {
            TeleprompterTracker(keys: TeleprompterSupport.words(in: text).map(\.key))
        }
        var reading = tracker("Good morning everyone and welcome to the quarterly update")
        suite.expect(reading.update(transcript: "good morning") && reading.position == 2,
                     "recognized words move the position past them")
        reading.update(transcript: "good morning everyone welcome")
        suite.expect(reading.position == 5, "a skipped word does not stall the page, got \(reading.position)")
        reading.update(transcript: "good morning")
        suite.expect(reading.position == 5, "a revised, shorter transcript never moves the page back")
        reading.update(transcript: "good morning to the")
        suite.expect(reading.position == 7, "a revision is read from where it differs, got \(reading.position)")
        reading.update(transcript: "good morning to the")
        suite.expect(reading.position == 7, "an unchanged transcript moves nothing")
        reading.beginRequest()
        reading.update(transcript: "quarterly updates")
        suite.expect(reading.position == 9 && reading.isFinished,
                     "a new request starts its transcript afresh and a plural still matches")

        var repeated = tracker("one two three " + String(repeating: "filler ", count: 20) + "two")
        repeated.update(transcript: "one two")
        suite.expect(repeated.position == 2, "a word is matched at its nearest place ahead")
        repeated.update(transcript: "one two banana")
        suite.expect(repeated.position == 2, "an unknown word leaves the position alone")
        var far = tracker(String(repeating: "filler ", count: 20) + "target")
        far.update(transcript: "target")
        suite.expect(far.position == 0, "a word far ahead of the reader is not jumped to")

        suite.expect(TeleprompterTracker.matches("recognise", "recognize"),
                     "one changed letter in a long word still matches")
        suite.expect(!TeleprompterTracker.matches("a", "and") && !TeleprompterTracker.matches("cat", "car"),
                     "short words must match exactly")
        suite.expect(!TeleprompterTracker.matches("market", "basket"), "two changed letters do not match")
        var restarted = tracker("alpha beta")
        restarted.update(transcript: "alpha beta")
        restarted.reset()
        suite.expect(restarted.position == 0 && !restarted.isFinished, "starting over returns to the first word")
    }

    private static func voice(_ suite: TestSuite) {
        var gate = TeleprompterVoiceGate()
        suite.expect(!gate.update(decibels: -60, at: 0), "quiet input is not speech")
        suite.expect(gate.update(decibels: -20, at: 1), "a loud sample is speech")
        suite.expect(gate.update(decibels: -60, at: 1.4), "the gap between words keeps scrolling")
        suite.expect(!gate.update(decibels: -60, at: 1.7), "a pause longer than the hold stops it")
        suite.expect(!gate.update(decibels: .nan, at: 1.8), "a broken reading is not speech")
        let silence = [Float](repeating: 0, count: 64)
        let loud = [Float](repeating: 0.5, count: 64)
        silence.withUnsafeBufferPointer { suite.expect(TeleprompterVoiceGate.decibels($0) == -.infinity, "silence has no level") }
        loud.withUnsafeBufferPointer {
            suite.expectClose(Double(TeleprompterVoiceGate.decibels($0)), -6.02, "a half-scale signal reads about -6 dB",
                              tol: 0.01)
        }
    }

    private static func layout(_ suite: TestSuite) {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let frame = TeleprompterSupport.frame(width: 420, height: 150, screen: screen, top: 950)
        suite.expect(frame == CGRect(x: 546, y: 800, width: 420, height: 150),
                     "the panel hangs centered from where the notch ends, got \(frame)")
        let small = CGRect(x: 1512, y: 0, width: 300, height: 200)
        let fitted = TeleprompterSupport.frame(width: .infinity, height: 9999, screen: small, top: 200)
        suite.expect(fitted.width == 284 && fitted.height == 184 && fitted.midX == small.midX,
                     "an oversized or broken size stays on a small screen, got \(fitted)")
        suite.expect(TeleprompterSupport.scrollOffset(revealing: 100, visibleHeight: 200) == 40
                     && TeleprompterSupport.scrollOffset(revealing: 10, visibleHeight: 200) == 0,
                     "the line being read rests at the reading position, never above the top")
        let slow = TeleprompterSupport.pointsPerSecond(speed: 1, textSize: 24)
        let fast = TeleprompterSupport.pointsPerSecond(speed: 10, textSize: 24)
        suite.expect(abs(fast - 10 * slow) < 0.001 && slow > 0
                     && TeleprompterSupport.pointsPerSecond(speed: 99, textSize: 24) == fast
                     && TeleprompterSupport.pointsPerSecond(speed: .nan, textSize: 24)
                        == TeleprompterSupport.pointsPerSecond(speed: TeleprompterSupport.defaultSpeed, textSize: 24),
                     "speed scales the pace and stays inside its range")
        suite.expect(TeleprompterSupport.sanitizedCountdown(7) == TeleprompterSupport.defaultCountdown
                     && TeleprompterSupport.sanitizedCountdown(0) == 0,
                     "only offered countdowns are used")
        suite.expect(TeleprompterMode.sanitized("bogus") == .classic && TeleprompterPlacement.sanitized(nil) == .notch,
                     "unknown stored choices fall back to the defaults")
    }

    private static func catalog(_ suite: TestSuite) {
        let feature = AppFeature.teleprompter
        suite.expect(!feature.installedByDefault && feature.group == .tools && feature.enabledKeys.isEmpty,
                     "the teleprompter is an opt-in tool that works on demand")
        suite.expect(feature.permissions == [.microphone, .speechRecognition] && feature.onboardingPermissions.isEmpty,
                     "it names the microphone and speech recognition, asked only when a listening mode plays")
        for (mode, microphone, speech) in [("classic", false, false), ("voice", true, false), ("tracking", true, true)] {
            func active(_ permission: AppPermission) -> Bool {
                AppFeature.activeFeatures(using: permission, isAvailable: { $0 == .teleprompter },
                                          boolFor: { _ in false },
                                          stringFor: { $0 == DefaultsKey.teleprompterMode ? mode : nil })
                    .contains(.teleprompter)
            }
            suite.expect(active(.microphone) == microphone && active(.speechRecognition) == speech,
                         "the \(mode) mode uses only the permissions it needs")
        }
        suite.expect(GlobalShortcutRole.teleprompter.feature == .teleprompter
                     && GlobalShortcutRole.teleprompter.requiredEnableKeys == [DefaultsKey.teleprompterShortcutEnabled]
                     && Defaults.registeredDefaults[DefaultsKey.teleprompterShortcutEnabled] as? Bool == false,
                     "the shortcut follows the feature and stays off until turned on")
        suite.expect(GlobalShortcut(storageValue: GlobalShortcut.teleprompterDefault.storageValue)
                     == GlobalShortcut.teleprompterDefault,
                     "the default shortcut survives being stored")
        let otherDefaults = GlobalShortcutRole.allCases.filter { $0 != .teleprompter }.map(\.defaultShortcut)
        suite.expect(!otherDefaults.contains(GlobalShortcut.teleprompterDefault),
                     "the default shortcut is not another feature's")
        let exported = SettingsBackupSupport.exportKeys()
        suite.expect(!exported.contains(DefaultsKey.teleprompterScript)
                     && Defaults.registeredDefaults[DefaultsKey.teleprompterScript] == nil
                     && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.teleprompterScript)
                     && !SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.teleprompterScript),
                     "the script is private: never exported and never cleared by an import")
        let options = [DefaultsKey.teleprompterMode, DefaultsKey.teleprompterPlacement, DefaultsKey.teleprompterWidth,
                       DefaultsKey.teleprompterHeight, DefaultsKey.teleprompterTextSize, DefaultsKey.teleprompterOpacity,
                       DefaultsKey.teleprompterSpeed, DefaultsKey.teleprompterMirror, DefaultsKey.teleprompterCountdown,
                       DefaultsKey.teleprompterHideFromCapture, DefaultsKey.teleprompterSpeechLocale,
                       DefaultsKey.teleprompterShortcut, DefaultsKey.teleprompterShortcutEnabled]
        suite.expect(options.allSatisfy(exported.contains), "every teleprompter option travels in a backup")
        let control = NotchControlItem.teleprompter
        suite.expect(control.setupRequirement == .feature(.teleprompter), "the island tile asks for the feature")
        let defaults = UserDefaults(suiteName: "vorss.tests.teleprompter")!
        defaults.removePersistentDomain(forName: "vorss.tests.teleprompter")
        defaults.set("", forKey: DefaultsKey.notchHiddenControls)
        defaults.set(false, forKey: feature.availabilityKey)
        suite.expect(!control.isAvailable(in: defaults) && !NotchSupport.controls(in: defaults).contains(control),
                     "the island tile is gone while the feature is uninstalled")
        defaults.set(true, forKey: feature.availabilityKey)
        suite.expect(control.isAvailable(in: defaults) && NotchSupport.controls(in: defaults).contains(control),
                     "installing the feature puts its tile in the island")
        defaults.removePersistentDomain(forName: "vorss.tests.teleprompter")
    }
}
