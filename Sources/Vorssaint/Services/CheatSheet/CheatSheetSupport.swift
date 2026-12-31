// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The modifiers that open the cheat sheet while they are held on their own.
enum CheatSheetTrigger: String, CaseIterable, Identifiable {
    case command, option, control, commandOption, commandControl, controlOption

    static let standard = CheatSheetTrigger.command

    var id: String { rawValue }

    static func sanitized(_ rawValue: String?) -> CheatSheetTrigger {
        rawValue.flatMap(CheatSheetTrigger.init) ?? standard
    }

    var modifiers: CheatSheetModifiers {
        switch self {
        case .command: return .command
        case .option: return .option
        case .control: return .control
        case .commandOption: return [.command, .option]
        case .commandControl: return [.command, .control]
        case .controlOption: return [.control, .option]
        }
    }

    /// Written in the order macOS writes modifiers.
    var label: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("⌃ Control") }
        if modifiers.contains(.option) { parts.append("⌥ Option") }
        if modifiers.contains(.command) { parts.append("⌘ Command") }
        return parts.joined(separator: " + ")
    }
}

struct CheatSheetModifiers: OptionSet, Equatable {
    let rawValue: Int

    static let command = CheatSheetModifiers(rawValue: 1 << 0)
    static let option = CheatSheetModifiers(rawValue: 1 << 1)
    static let control = CheatSheetModifiers(rawValue: 1 << 2)
    static let shift = CheatSheetModifiers(rawValue: 1 << 3)
    static let function = CheatSheetModifiers(rawValue: 1 << 4)
}

/// Follows one press of the modifiers, from the first key down to the last key
/// up. Only a clean hold counts: once the press turned out to be something
/// else, such as ⌘C or ⇧⌘, it stays spent until every modifier is up again.
struct CheatSheetHold {
    enum Phase: Equatable { case idle, holding, spent }

    private(set) var phase = Phase.idle

    mutating func update(_ held: CheatSheetModifiers, trigger: CheatSheetModifiers) {
        if held.isEmpty {
            phase = .idle
        } else if held == trigger {
            if phase == .idle { phase = .holding }
        } else if phase == .holding || !held.isSubset(of: trigger) {
            phase = .spent
        }
    }

    mutating func spend() {
        if phase == .holding { phase = .spent }
    }
}

struct CheatSheetItem: Equatable, Identifiable {
    /// Position in the walk, which is also how the reader finds the command.
    let id: Int
    let title: String
    /// The submenus between the menu bar title and the command.
    let submenus: [String]
    let shortcut: String
}

struct CheatSheetGroup: Equatable {
    let title: String
    var items: [CheatSheetItem]
}

enum CheatSheetRow: Equatable, Identifiable {
    case header(String, index: Int)
    case item(CheatSheetItem)

    var id: String {
        switch self {
        case .header(_, let index): return "header-\(index)"
        case .item(let item): return "item-\(item.id)"
        }
    }
}

/// Where everything goes for one screen. The text grows with the room there is,
/// so a list only falls back to its smallest size when it needs the space.
struct CheatSheetLayout: Equatable {
    static let scales = stride(from: 1.5, through: 1.0, by: -0.05).map { CGFloat($0) }

    let scale: CGFloat
    let columns: [[CheatSheetRow]]
    let size: CGSize

    var columnWidth: CGFloat { 270 * scale }
    var columnSpacing: CGFloat { 18 * scale }
    var rowHeight: CGFloat { 21 * scale }
    var padding: CGFloat { 18 * scale }
    var titleHeight: CGFloat { 38 * scale }

    /// The largest scale that shows every row at once inside `area`. A list too
    /// long even for the smallest one scrolls.
    static func fitting(_ groups: [CheatSheetGroup], in area: CGSize) -> CheatSheetLayout {
        var layout = CheatSheetLayout(groups, in: area, scale: 1)
        for scale in scales {
            layout = CheatSheetLayout(groups, in: area, scale: scale)
            if layout.size.width <= area.width, layout.size.height <= area.height { return layout }
        }
        return CheatSheetLayout(scale: layout.scale, columns: layout.columns,
                                size: CGSize(width: min(layout.size.width, area.width),
                                             height: min(layout.size.height, area.height)))
    }

    private init(scale: CGFloat, columns: [[CheatSheetRow]], size: CGSize) {
        self.scale = scale
        self.columns = columns
        self.size = size
    }

    private init(_ groups: [CheatSheetGroup], in area: CGSize, scale: CGFloat) {
        let metrics = CheatSheetLayout(scale: scale, columns: [], size: .zero)
        let columns = CheatSheetSupport.columns(
            groups,
            maximumColumns: Int((area.width - metrics.padding * 2 + metrics.columnSpacing)
                / (metrics.columnWidth + metrics.columnSpacing)),
            visibleRows: Int((area.height - metrics.padding * 2 - metrics.titleHeight) / metrics.rowHeight))
        let count = CGFloat(max(columns.count, 1))
        let rows = CGFloat(max(columns.map(\.count).max() ?? 0, 1))
        self.init(scale: scale, columns: columns, size: CGSize(
            width: count * metrics.columnWidth + (count - 1) * metrics.columnSpacing + metrics.padding * 2,
            height: rows * metrics.rowHeight + metrics.titleHeight + metrics.padding * 2))
    }
}

enum CheatSheetSupport {
    static let defaultDelayMilliseconds = 600.0
    static let delayRange = 200.0...2_000.0
    /// A short list reads better in a few columns than in one tall strip.
    static let comfortableRows = 24

    static func sanitizedDelay(_ milliseconds: Double) -> Double {
        guard milliseconds.isFinite else { return defaultDelayMilliseconds }
        return min(max(milliseconds, delayRange.lowerBound), delayRange.upperBound)
    }

    /// Flows the groups through at most `maximumColumns` columns. Columns only
    /// grow past the comfortable height when there is no room for another one.
    static func columns(_ groups: [CheatSheetGroup], maximumColumns: Int,
                        visibleRows: Int) -> [[CheatSheetRow]] {
        let filled = groups.filter { !$0.items.isEmpty }
        let total = filled.reduce(0) { $0 + $1.items.count + 1 }
        guard total > 0 else { return [] }
        let columnLimit = max(maximumColumns, 1)
        // Two rows are the least that hold a menu title and a command.
        var rows = max((total + columnLimit - 1) / columnLimit,
                       min(comfortableRows, visibleRows), 2)
        while true {
            let result = flow(filled, rows: rows)
            if result.count <= columnLimit { return result }
            rows += 1
        }
    }

    private static func flow(_ groups: [CheatSheetGroup], rows: Int) -> [[CheatSheetRow]] {
        var columns: [[CheatSheetRow]] = [[]]
        for (index, group) in groups.enumerated() {
            // A menu title never sits alone at the foot of a column.
            if columns[columns.count - 1].count + 2 > rows { columns.append([]) }
            columns[columns.count - 1].append(.header(group.title, index: index))
            for item in group.items {
                if columns[columns.count - 1].count >= rows { columns.append([]) }
                columns[columns.count - 1].append(.item(item))
            }
        }
        return columns
    }

    /// A menu shortcut written the way the menu draws it, or nil when the item
    /// has none. Accessibility reports the key as a character, as a Carbon menu
    /// glyph, or as a virtual key, depending on the key and on the app.
    static func shortcut(character: String?, glyph: Int?, virtualKey: Int?,
                         modifiers: Int) -> String? {
        guard let key = glyph.flatMap({ glyphs[$0] })
                ?? character.flatMap(keyName(for:))
                ?? virtualKey.flatMap({ virtualKeys[$0] }) else { return nil }
        // The Carbon mask: bit 3 is the one that DROPS Command.
        var result = ""
        if modifiers & 0x10 != 0 { result += "fn " }
        if modifiers & 0x04 != 0 { result += "⌃" }
        if modifiers & 0x02 != 0 { result += "⌥" }
        if modifiers & 0x01 != 0 { result += "⇧" }
        if modifiers & 0x08 == 0 { result += "⌘" }
        return result + key
    }

    /// Stands for the microphone key, which has no letter or symbol in text.
    static let microphoneKey: Character = "\u{1F3A4}"

    private static func keyName(for character: String) -> String? {
        guard let scalar = character.unicodeScalars.first else { return nil }
        // macOS reports these two keys as emoji, with or without a variation
        // selector behind them.
        if scalar.value == 0x1F310 { return "fn" }
        if scalar.value == 0x1F3A4 || scalar.value == 0x1F399 { return String(microphoneKey) }
        if character.unicodeScalars.count == 1 {
            if let special = specialCharacters[scalar.value] { return special }
            // NSF1FunctionKey through NSF35FunctionKey.
            if (0xF704...0xF726).contains(scalar.value) { return "F\(scalar.value - 0xF703)" }
            // Anything else in those ranges has no printable form.
            if scalar.value < 0x20 || (0xF700...0xF8FF).contains(scalar.value) { return nil }
        }
        // The key labelled ß has no capital of its own. Accessibility reports
        // keys in upper case, which turns that one into SS.
        let uppercased = character.uppercased()
        return uppercased == "SS" ? "ß" : uppercased
    }

    private static let specialCharacters: [UInt32: String] = [
        0x03: "⌤", 0x08: "⌫", 0x09: "⇥", 0x0D: "↩", 0x19: "⇤", 0x1B: "⎋", 0x20: "␣", 0x7F: "⌫",
        0xF700: "↑", 0xF701: "↓", 0xF702: "←", 0xF703: "→",
        0xF728: "⌦", 0xF729: "↖", 0xF72B: "↘", 0xF72C: "⇞", 0xF72D: "⇟",
    ]

    /// The kMenu…Glyph constants of Carbon's Menus.h that stand for a key.
    private static let glyphs: [Int: String] = {
        var table: [Int: String] = [
            0x02: "⇥", 0x03: "⇤", 0x04: "⌤", 0x09: "␣", 0x0A: "⌦", 0x0B: "↩", 0x0C: "↩",
            0x0D: "↩", 0x10: "↓", 0x17: "⌫", 0x18: "←", 0x19: "↑", 0x1A: "→", 0x1B: "⎋",
            0x1C: "⌧", 0x62: "⇞", 0x64: "←", 0x65: "→", 0x66: "↖", 0x67: "?⃝", 0x68: "↑",
            0x69: "↘", 0x6A: "↓", 0x6B: "⇟", 0x8C: "⏏",
        ]
        for index in 0..<12 { table[0x6F + index] = "F\(index + 1)" }
        for index in 0..<3 { table[0x87 + index] = "F\(index + 13)" }
        for index in 0..<4 { table[0x8F + index] = "F\(index + 16)" }
        return table
    }()

    /// Keys without a character, for the apps that report only the key code.
    private static let virtualKeys: [Int: String] = [
        0x24: "↩", 0x30: "⇥", 0x31: "␣", 0x33: "⌫", 0x35: "⎋", 0x4C: "⌤", 0x75: "⌦",
        0x73: "↖", 0x77: "↘", 0x74: "⇞", 0x79: "⇟", 0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6", 0x62: "F7",
        0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
    ]
}
