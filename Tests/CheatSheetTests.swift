// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CheatSheetTests {
    static func run(_ suite: TestSuite) {
        suite.run("shortcut cheat sheet") {
            holds(suite)
            labels(suite)
            columns(suite)
            layouts(suite)
            preferences(suite)
        }
    }

    private static func holds(_ suite: TestSuite) {
        func phase(_ trigger: CheatSheetTrigger, _ steps: [CheatSheetModifiers]) -> CheatSheetHold.Phase {
            var hold = CheatSheetHold()
            for step in steps { hold.update(step, trigger: trigger.modifiers) }
            return hold.phase
        }
        suite.expect(phase(.command, [.command]) == .holding, "the trigger alone starts a hold")
        suite.expect(phase(.command, [.command, []]) == .idle, "releasing the trigger ends the hold")
        suite.expect(phase(.command, [.command, [.command, .shift]]) == .spent
                && phase(.command, [.command, [.command, .shift], .command]) == .spent,
                     "a second modifier makes it another shortcut until every key is up")
        suite.expect(phase(.command, [.shift, [.command, .shift], .command]) == .spent,
                     "the tail of a longer shortcut is not a hold")
        suite.expect(phase(.command, [.command, [.command, .shift], .command, [], .command]) == .holding,
                     "a fresh press after a spent one counts again")
        suite.expect(phase(.commandOption, [.option, [.command, .option]]) == .holding
                && phase(.commandOption, [.command, [.command, .option]]) == .holding,
                     "a combination can be pressed in any order")
        suite.expect(phase(.commandOption, [[.command, .option], .command]) == .spent
                && phase(.commandOption, [[.command, .option], .command, [.command, .option]]) == .spent,
                     "letting go of one key of a combination closes it for good")
        suite.expect(phase(.command, [[.command, .function]]) == .spent,
                     "fn with the trigger is a different shortcut")

        var hold = CheatSheetHold()
        hold.spend()
        suite.expect(hold.phase == .idle, "input without a hold spends nothing")
        hold.update(.command, trigger: .command)
        hold.spend()
        hold.update(.command, trigger: .command)
        suite.expect(hold.phase == .spent, "a key pressed during the hold keeps the list away until release")
    }

    private static func labels(_ suite: TestSuite) {
        func label(_ character: String?, glyph: Int? = nil, key: Int? = nil, _ modifiers: Int = 0) -> String? {
            CheatSheetSupport.shortcut(character: character, glyph: glyph, virtualKey: key,
                                       modifiers: modifiers)
        }
        suite.expect(label("c") == "⌘C", "Command is implied by an empty mask")
        suite.expect(label("SS") == "⌘ß" && label("ß") == "⌘ß" && label("ö") == "⌘Ö",
                     "the ß key keeps its label although Accessibility reports it in upper case")
        suite.expect(label("s", 0x07) == "⌃⌥⇧⌘S", "modifiers follow the order macOS writes them in")
        suite.expect(label("\u{F704}", 0x08) == "F1", "bit 3 drops Command, which leaves a bare function key")
        suite.expect(label("f", 0x18) == "fn F", "the globe key is spelled out")
        suite.expect(label(" ") == "⌘␣" && label("\u{8}") == "⌘⌫" && label("\r") == "⌘↩",
                     "keys without a printable character get their symbol")
        suite.expect(label("", glyph: 0x64) == "⌘←" && label(nil, glyph: 0x7A) == "⌘F12",
                     "a menu glyph names the key when there is no character")
        suite.expect(label("", glyph: 0, key: 0x7E) == "⌘↑", "the key code is the last resort")
        suite.expect(label("\u{1F310}", 0x08) == "fn" && label("\u{1F310}\u{FE0E}", 0x08) == "fn",
                     "the globe key on its own reads like the globe modifier")
        suite.expect(label("\u{1F3A4}", 0x08) == String(CheatSheetSupport.microphoneKey)
                && label("\u{1F399}\u{FE0F}", 0x08) == String(CheatSheetSupport.microphoneKey),
                     "either microphone character names the dictation key")
        suite.expect(label(nil) == nil && label("") == nil && label("", glyph: 0, key: 0) == nil,
                     "an item without a key has no shortcut")
    }

    private static func columns(_ suite: TestSuite) {
        func group(_ title: String, _ count: Int, from id: Int = 0) -> CheatSheetGroup {
            CheatSheetGroup(title: title, items: (0..<count).map {
                CheatSheetItem(id: id + $0, title: "\(title)\($0)", submenus: [], shortcut: "⌘A")
            })
        }
        func items(_ columns: [[CheatSheetRow]]) -> [Int] {
            columns.joined().compactMap { if case .item(let item) = $0 { return item.id } else { return nil } }
        }
        suite.expect(CheatSheetSupport.columns([group("File", 0)], maximumColumns: 4, visibleRows: 40).isEmpty,
                     "nothing to list makes no columns")
        suite.expect(CheatSheetSupport.columns([group("File", 5)], maximumColumns: 4, visibleRows: 40).count == 1,
                     "a short list stays in one column")
        let groups = [group("File", 22), group("Edit", 30, from: 100), group("View", 90, from: 200)]
        for limit in 1...6 {
            for visible in [1, 10, 24, 45] {
                let result = CheatSheetSupport.columns(groups, maximumColumns: limit, visibleRows: visible)
                suite.expect(result.count <= limit, "\(limit) columns are never exceeded")
                suite.expect(items(result) == groups.flatMap(\.items).map(\.id),
                             "every shortcut is listed once and in menu order")
                suite.expect(result.allSatisfy {
                    if case .header = $0.last { return false } else { return !$0.isEmpty }
                }, "no menu title is stranded at the foot of a column")
            }
        }
    }

    private static func layouts(_ suite: TestSuite) {
        func layout(_ count: Int, _ width: CGFloat, _ height: CGFloat) -> CheatSheetLayout {
            CheatSheetLayout.fitting([CheatSheetGroup(title: "File", items: (0..<count).map {
                CheatSheetItem(id: $0, title: "\($0)", submenus: [], shortcut: "⌘A")
            })], in: CGSize(width: width, height: height))
        }
        suite.expect(layout(20, 1_662, 970).scale == 1.5, "a short list is drawn at the largest size")
        let long = layout(140, 1_662, 970)
        suite.expect(long.scale > 1 && long.scale < 1.5, "a long list gives up only the size it has to")
        suite.expect(layout(600, 1_662, 970).scale == 1, "a list that has to scroll keeps the smallest size")
        for count in [0, 1, 40, 140, 600] {
            for (width, height) in [(1_662.0, 970.0), (976.0, 640.0), (2_512.0, 1_350.0)] {
                let result = layout(count, width, height)
                suite.expect(result.size.width <= width && result.size.height <= height,
                             "\(count) shortcuts stay on a \(width) by \(height) screen")
            }
        }
    }

    private static func preferences(_ suite: TestSuite) {
        suite.expect(CheatSheetSupport.sanitizedDelay(0) == 200
                && CheatSheetSupport.sanitizedDelay(9_000) == 2_000
                && CheatSheetSupport.sanitizedDelay(.nan) == CheatSheetSupport.defaultDelayMilliseconds
                && CheatSheetSupport.sanitizedDelay(450) == 450,
                     "the delay stays inside what the slider offers")
        suite.expect(CheatSheetTrigger.sanitized(nil) == .command
                && CheatSheetTrigger.sanitized("gone") == .command
                && CheatSheetTrigger.sanitized("commandOption") == .commandOption,
                     "an unknown trigger falls back to Command")
        let keys = [DefaultsKey.cheatSheetEnabled, DefaultsKey.cheatSheetTrigger, DefaultsKey.cheatSheetDelayMs]
        suite.expect(keys.allSatisfy { Defaults.registeredDefaults[$0] != nil }
                && SettingsBackupSupport.exportKeys().isSuperset(of: keys),
                     "every setting has a default and travels in the settings backup")
        suite.expect(!AppFeature.shortcutCheatSheet.installedByDefault
                && AppFeature.shortcutCheatSheet.permissions == [.accessibility]
                && AppFeature.shortcutCheatSheet.enabledKeys == [DefaultsKey.cheatSheetEnabled],
                     "the feature is opt-in and asks only for Accessibility")
    }
}
