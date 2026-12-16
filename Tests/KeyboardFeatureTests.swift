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

enum KeyboardFeatureTests {
    static func run(_ suite: TestSuite) {
        func expectEqual(_ actual: String, _ expected: String, _ label: String,
                         file: StaticString = #filePath, line: UInt = #line) {
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        GlobalShortcut.startObservingKeyboardLayout()
        GlobalShortcut.refreshLayoutLabels()
        let backgroundISOKeyIsValid = DispatchQueue.global().sync {
            GlobalShortcut(keyCode: Int64(kVK_ISO_Section),
                           modifiers: [.control, .option, .command]).isValid
        }
        suite.expect(backgroundISOKeyIsValid,
               "layout-dependent shortcut labels are safe to read off the main thread")
        let shortcutM = GlobalShortcut(keyCode: Int64(kVK_ANSI_M), modifiers: [.control, .option, .command])
        let shortcutSemi = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: [.control, .option, .command])
        suite.expect(shortcutM.isValid && !shortcutM.displayString.isEmpty,
               "letter shortcuts resolve valid caps on the active keyboard layout")
        suite.expect(shortcutSemi.isValid && !shortcutSemi.displayString.isEmpty,
               "punctuation and layout-specific keys resolve valid caps on the active keyboard layout")

        // Multi-layout dynamic keycap resolution tests
        let layoutTestModifiers: GlobalShortcutModifiers = [.control, .option, .command]
        let layoutDict = [kTISPropertyInputSourceType: kTISTypeKeyboardLayout] as CFDictionary
        let allLayoutSources = (TISCreateInputSourceList(layoutDict, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
        func testLayoutData(for idString: String) -> Data? {
            guard let src = allLayoutSources.first(where: {
                guard let id = TISGetInputSourceProperty($0, kTISPropertyInputSourceID) else { return false }
                let str = Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
                return str == idString
            }), let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else {
                return nil
            }
            return Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        }

        if let frenchData = testLayoutData(for: "com.apple.keylayout.French") {
            GlobalShortcut.refreshLayoutLabels(layoutData: frenchData)
            let frenchM = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: layoutTestModifiers)
            let frenchComma = GlobalShortcut(keyCode: Int64(kVK_ANSI_M), modifiers: layoutTestModifiers)
            let frenchA = GlobalShortcut(keyCode: Int64(kVK_ANSI_Q), modifiers: layoutTestModifiers)
            let frenchQ = GlobalShortcut(keyCode: Int64(kVK_ANSI_A), modifiers: layoutTestModifiers)
            let frenchZ = GlobalShortcut(keyCode: Int64(kVK_ANSI_W), modifiers: layoutTestModifiers)
            let frenchW = GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: layoutTestModifiers)
            expectEqual(frenchM.displayString, "⌃⌥⌘M", "French AZERTY resolves physical semicolon key as M")
            expectEqual(frenchComma.displayString, "⌃⌥⌘ ,", "French AZERTY resolves physical M key as comma")
            expectEqual(frenchA.displayString, "⌃⌥⌘A", "French AZERTY resolves physical Q key as A")
            expectEqual(frenchQ.displayString, "⌃⌥⌘Q", "French AZERTY resolves physical A key as Q")
            expectEqual(frenchZ.displayString, "⌃⌥⌘Z", "French AZERTY resolves physical W key as Z")
            expectEqual(frenchW.displayString, "⌃⌥⌘W", "French AZERTY resolves physical Z key as W")
        }

        if let germanData = testLayoutData(for: "com.apple.keylayout.German") {
            GlobalShortcut.refreshLayoutLabels(layoutData: germanData)
            let germanZ = GlobalShortcut(keyCode: Int64(kVK_ANSI_Y), modifiers: layoutTestModifiers)
            let germanY = GlobalShortcut(keyCode: Int64(kVK_ANSI_Z), modifiers: layoutTestModifiers)
            let germanOuml = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: layoutTestModifiers)
            expectEqual(germanZ.displayString, "⌃⌥⌘Z", "German QWERTZ resolves physical Y key as Z")
            expectEqual(germanY.displayString, "⌃⌥⌘Y", "German QWERTZ resolves physical Z key as Y")
            expectEqual(germanOuml.displayString, "⌃⌥⌘Ö", "German QWERTZ resolves physical semicolon key as Ö")
        }

        if let abntData = testLayoutData(for: "com.apple.keylayout.Brazilian-ABNT2") {
            GlobalShortcut.refreshLayoutLabels(layoutData: abntData)
            let abntC = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: layoutTestModifiers)
            expectEqual(abntC.displayString, "⌃⌥⌘Ç", "Brazilian ABNT2 resolves physical semicolon key as Ç")
        }

        if let usData = testLayoutData(for: "com.apple.keylayout.US") {
            GlobalShortcut.refreshLayoutLabels(layoutData: usData)
            let usM = GlobalShortcut(keyCode: Int64(kVK_ANSI_M), modifiers: layoutTestModifiers)
            let usSemi = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: layoutTestModifiers)
            expectEqual(usM.displayString, "⌃⌥⌘M", "US layout resolves physical M key as M")
            expectEqual(usSemi.displayString, "⌃⌥⌘ ;", "US layout resolves physical semicolon key as semicolon")
        }

        // A keycap names a combination, not a key, and macOS resolves a Command
        // combination through the layout's Command table. Layouts that type a
        // non-Latin script answer differently there than they do bare, and
        // DVORAK-QWERTYCMD exists for nothing but that difference, so both
        // tables have to come out of the same layout.
        if let russianData = testLayoutData(for: "com.apple.keylayout.Russian") {
            GlobalShortcut.refreshLayoutLabels(layoutData: russianData)
            let russianCommandQ = GlobalShortcut(keyCode: Int64(kVK_ANSI_Q), modifiers: layoutTestModifiers)
            let russianBareQ = GlobalShortcut(keyCode: Int64(kVK_ANSI_Q), modifiers: [.control, .option])
            expectEqual(russianCommandQ.displayString, "⌃⌥⌘Q",
                        "Russian reads a Command shortcut off the layout's Command table")
            expectEqual(russianBareQ.displayString, "⌃⌥Й",
                        "Russian reads a shortcut without Command off the character the key types")
        }

        if let dvorakCommandData = testLayoutData(for: "com.apple.keylayout.DVORAK-QWERTYCMD") {
            GlobalShortcut.refreshLayoutLabels(layoutData: dvorakCommandData)
            let dvorakCommandSemi = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon),
                                                   modifiers: layoutTestModifiers)
            let dvorakBareSemi = GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon),
                                                modifiers: [.control, .option])
            expectEqual(dvorakCommandSemi.displayString, "⌃⌥⌘ ;",
                        "Dvorak with QWERTY Command keeps Command shortcuts on the QWERTY cap")
            expectEqual(dvorakBareSemi.displayString, "⌃⌥S",
                        "Dvorak with QWERTY Command keeps the rest on the Dvorak cap")
        }

        // The standard paste command is the key a synthesized paste presses on
        // the current keyboard. Plain-text paste releases its own hotkey for
        // that key and no other, or the hotkey catches the paste it just sent
        // (issue #4683).
        if let usData = testLayoutData(for: "com.apple.keylayout.US"),
           let dvorakData = testLayoutData(for: "com.apple.keylayout.Dvorak"),
           let turkishData = testLayoutData(for: "com.apple.keylayout.Turkish") {
            func isStandardPaste(_ keyCode: Int) -> Bool {
                GlobalShortcut(keyCode: Int64(keyCode), modifiers: [.command]).isStandardPasteCommand
            }
            GlobalShortcut.refreshLayoutLabels(layoutData: usData)
            suite.expect(isStandardPaste(kVK_ANSI_V) && !isStandardPaste(kVK_ANSI_C)
                         && !isStandardPaste(kVK_ANSI_Period),
                         "on U.S., Command with the V key is the standard paste command")
            suite.expect(!GlobalShortcut(keyCode: Int64(kVK_ANSI_V), modifiers: [.shift, .command])
                            .isStandardPasteCommand,
                         "a shortcut with more than Command is never the standard paste command")
            GlobalShortcut.refreshLayoutLabels(layoutData: dvorakData)
            suite.expect(isStandardPaste(kVK_ANSI_Period) && !isStandardPaste(kVK_ANSI_V),
                         "on Dvorak, the standard paste command is the key that types V, not the QWERTY V key")
            GlobalShortcut.refreshLayoutLabels(layoutData: turkishData)
            suite.expect(isStandardPaste(kVK_ANSI_C) && !isStandardPaste(kVK_ANSI_V),
                         "on Turkish F, the standard paste command is the key that types V, not the QWERTY V key")
        } else {
            suite.expect(false, "keyboard layout fixtures for the standard paste command are unavailable")
        }

        // The ANSI table answers when no layout can be read at all. On a live
        // system that is a caller off the main thread meeting a cold cache:
        // Text Input Services cannot be asked from there, so nothing derives a
        // cap and nothing warms the entry either.
        GlobalShortcut.refreshLayoutLabels(layoutData: nil)
        var coldCacheCaps: [String] = []
        let coldCacheDone = DispatchSemaphore(value: 0)
        // A thread of its own, not `sync`: dispatch runs a synchronous block on
        // whichever thread called it, so `sync` would still be the main thread
        // and would reach Text Input Services after all.
        Thread {
            coldCacheCaps = [
                GlobalShortcut(keyCode: Int64(kVK_ANSI_M), modifiers: layoutTestModifiers).displayString,
                GlobalShortcut(keyCode: Int64(kVK_ANSI_Semicolon), modifiers: layoutTestModifiers).displayString,
            ]
            coldCacheDone.signal()
        }.start()
        suite.expect(coldCacheDone.wait(timeout: .now() + 5) == .success,
                     "cold keyboard-label lookup finishes inside its bounded deadline")
        expectEqual(coldCacheCaps.first ?? "", "⌃⌥⌘M",
                    "a cold cache off the main thread falls back to ANSI M")
        expectEqual(coldCacheCaps.last ?? "", "⌃⌥⌘ ;",
                    "a cold cache off the main thread falls back to ANSI semicolon")

        GlobalShortcut.refreshLayoutLabels()

        // Every assertion above compares labels the live input source produced,
        // so on a Latin-layout Mac they all pass whichever source the keycaps
        // are read from, and the one thing that made them wrong is invisible:
        // an input method answers the current-layout call with the layout it
        // types through, not the one printed on the keys. Pinned on the public
        // symbols rather than on the private member holding them, so renaming
        // it stays green and dropping the ASCII-capable lookup goes red.
        let shortcutSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Core/GlobalShortcut.swift",
            encoding: .utf8)) ?? ""
        let shortcutCode = shortcutSource.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(shortcutCode.contains("TISCopyCurrentASCIICapableKeyboardLayoutInputSource")
                && shortcutCode.contains("TISCopyCurrentKeyboardInputSource")
                && shortcutCode.contains("kTISPropertyInputSourceType"),
               "keycaps come from the ASCII-capable layout while an input method is active")

        // MARK: Editing, navigation and upper function keys as shortcuts (#308)

        let recorderModifiers: GlobalShortcutModifiers = [.control, .option, .command]
        let editingAndNavigationKeys: [(Int, String)] = [
            (kVK_Delete, "delete"), (kVK_ForwardDelete, "forward delete"),
            (kVK_Home, "home"), (kVK_End, "end"),
            (kVK_PageUp, "page up"), (kVK_PageDown, "page down"),
            (kVK_ANSI_KeypadEnter, "keypad enter"),
        ]
        for (keyCode, name) in editingAndNavigationKeys {
            let shortcut = GlobalShortcut(keyCode: Int64(keyCode), modifiers: recorderModifiers)
            suite.expect(shortcut.isValid, "\(name) is recordable as a shortcut")
            suite.expect(!shortcut.displayString.isEmpty
                   && shortcut.displayString != "Key \(keyCode)",
                   "\(name) prints a real cap instead of a raw key code")
        }
        let upperFunctionKeys: [(Int, String)] = [
            (kVK_F13, "F13"), (kVK_F14, "F14"), (kVK_F15, "F15"), (kVK_F16, "F16"),
            (kVK_F17, "F17"), (kVK_F18, "F18"), (kVK_F19, "F19"), (kVK_F20, "F20"),
        ]
        for (keyCode, name) in upperFunctionKeys {
            let shortcut = GlobalShortcut(keyCode: Int64(keyCode), modifiers: recorderModifiers)
            suite.expect(shortcut.isValid, "\(name) is recordable as a shortcut")
            suite.expect(shortcut.displayString.hasSuffix(name), "\(name) prints its own cap")
        }
        suite.expect(Set(editingAndNavigationKeys.map {
                   GlobalShortcut(keyCode: Int64($0.0), modifiers: recorderModifiers).displayString
               }).count == editingAndNavigationKeys.count,
               "each editing and navigation key prints a cap of its own")

        // Delete on its own clears the field; held with a real modifier it is
        // an ordinary key and records like any other.
        suite.expect(GlobalShortcut.clearsShortcut(keyCode: Int64(kVK_Delete), modifiers: []),
               "delete alone clears the shortcut")
        suite.expect(GlobalShortcut.clearsShortcut(keyCode: Int64(kVK_ForwardDelete), modifiers: [.shift]),
               "forward delete with only Shift still clears the shortcut")
        suite.expect(!GlobalShortcut.clearsShortcut(keyCode: Int64(kVK_Delete), modifiers: recorderModifiers),
               "delete with a real modifier records instead of clearing")
        suite.expect(!GlobalShortcut.clearsShortcut(keyCode: Int64(kVK_ANSI_D), modifiers: []),
               "an ordinary key never clears the shortcut")
        suite.expect(GlobalShortcut.finderRenameDefault.isValid
                && GlobalShortcut.finderRenameDefault.displayString == "F2"
                && GlobalShortcut(storageValue: GlobalShortcut.finderRenameDefault.storageValue)
                    == .finderRenameDefault,
               "a standalone function key records, displays and survives storage")
        suite.expect(!GlobalShortcut(keyCode: Int64(kVK_ANSI_F), modifiers: []).isValid,
               "a bare letter still cannot become a shortcut")
        suite.expect(GlobalShortcut.finderRenameDefault.matches(keyCode: Int64(kVK_F2), modifiers: [])
                && !GlobalShortcut.finderRenameDefault.matches(
                    keyCode: Int64(kVK_F2), modifiers: [.command]),
               "Finder rename matches the chosen key and no extra modifiers")

        // MARK: The Super Key prints as one glyph (issue #3701)

        // The Super Key is one synthetic key built from all four modifiers.
        // Four caps in a row read as four keys the user has to press, which is
        // exactly what the key is not, so the chord collapses into a single
        // diamond while every ordinary chord keeps its glyphs.
        let superKeyChord = GlobalShortcutModifiers.superKeyCombination
        suite.expect(superKeyChord == [.control, .option, .shift, .command],
               "the Super Key is the synthetic combination of all four modifiers")
        suite.expect(superKeyChord.isSuperKeyCombination
                && superKeyChord.displayChord == GlobalShortcutModifiers.superKeyGlyph,
               "the Super Key prints as one glyph instead of four caps")
        suite.expect(superKeyChord.displayCaps.count == 1,
               "the Super Key offers one cap, not four")
        // A glyph is punctuation to a screen reader, so the spoken detail
        // names the four modifiers the diamond stands for. The names stay as
        // the keys spell them in every language, like the shortcut field does.
        let superKeyNames = superKeyChord.spokenModifierNames
        suite.expect(superKeyNames == ["Control", "Option", "Shift", "Command"],
               "the Super Key names every modifier it holds: \(superKeyNames)")
        let superKeySpoken = superKeyChord.spokenChord
        suite.expect(superKeyNames.allSatisfy { superKeySpoken.contains($0) }
                && !superKeySpoken.contains(GlobalShortcutModifiers.superKeyGlyph)
                && superKeySpoken != superKeyChord.displayChord,
               "the Super Key's spoken detail keeps the real modifiers, not its glyph: "
                   + superKeySpoken)
        suite.expect(GlobalShortcutModifiers([.control, .option, .command]).spokenChord.contains("Command")
                && !GlobalShortcutModifiers([.control, .option, .command]).spokenChord.contains("Shift"),
               "an ordinary chord names only the modifiers it holds")
        let ordinaryChords: [GlobalShortcutModifiers] = [
            [.control, .option, .command],
            [.control, .option, .shift],
            [.control, .shift, .command],
            [.option, .shift, .command],
            [.command],
        ]
        for chord in ordinaryChords {
            suite.expect(!chord.isSuperKeyCombination
                    && chord.displayCaps == chord.keyCaps
                    && chord.displayChord == chord.keyCaps.joined(),
                   "an ordinary chord keeps its own glyphs: \(chord.displayChord)")
        }
        // A combination with a key of its own is a shortcut, not the key on
        // its own: it keeps its four caps beside the key.
        let superKeyPlusK = GlobalShortcut(keyCode: Int64(kVK_ANSI_K),
                                           modifiers: superKeyChord)
        suite.expect(superKeyPlusK.displayString.hasPrefix("⌃⌥⇧⌘")
                && !superKeyPlusK.displayString.contains(GlobalShortcutModifiers.superKeyGlyph),
               "a Super Key combination with a key keeps the four caps and the key, not the diamond")

        // MARK: Shortcuts the app silences while a field is listening (#308)

        let silenced = GlobalShortcutRole.featuresToSilenceWhileRecording
        suite.expect(Set(silenced).count == silenced.count,
               "the list of features to silence has no repeats")
        suite.expect(GlobalShortcutRole.allCases.allSatisfy { silenced.contains($0.feature) },
               "every configurable shortcut's feature is silenced while recording")
        suite.expect(silenced.contains(.windowLayout),
               "the window layout keys are silenced too, though they have no role")
        suite.expect(silenced.contains(.finderRename),
               "the scoped Finder key steps aside while its recorder is listening")
        suite.expect(silenced.contains(.switcher) && silenced.contains(.radialMenu)
               && silenced.contains(.keepAwake) && silenced.contains(.clipboardHistory),
               "the features that hold a global key are all in the silenced list")
        suite.expect(silenced.allSatisfy { AppFeature.allCases.contains($0) },
               "the silenced list only names real features, so re-syncing them restores the keys")
        GlobalShortcut.refreshLayoutLabels()
    }
}
