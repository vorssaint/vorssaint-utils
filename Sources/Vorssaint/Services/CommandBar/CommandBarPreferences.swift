// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A kind of result the bar can offer. Raw values are storage ids for the
/// list of sources the person switched off, so they never change.
enum CommandBarSource: String, CaseIterable, Identifiable {
    /// What Vorssaint itself can do. Always on: it is what the bar is for.
    case actions
    case apps
    case menus
    case windows
    case quitApps
    /// Apps offered for uninstalling, browsed one at a time from the
    /// "Uninstall Application" row - never in the flat search pool.
    case uninstallApps
    case settingsPages
    /// The Mac's own Settings panes, which are not Vorssaint's and can be
    /// switched off on their own.
    case macSettings
    case snippets
    case clipboard
    case emoji
    case folders
    case answers
    case calculator
    /// What the person had selected when the bar opened.
    case selection
    /// The links, folders and searches the person saved themselves.
    case links
    /// Files found by name in the folders the person named. Last, because it
    /// is the one source that has to go and look.
    case files
    case killProcess

    var id: String { rawValue }

    /// The one source that cannot be switched off, because switching it off
    /// would leave an empty bar and no way back.
    var isAlwaysOn: Bool { self == .actions }

    var symbolName: String {
        switch self {
        case .actions: return "wand.and.rays"
        case .apps: return "square.grid.2x2"
        case .menus: return "filemenu.and.selection"
        case .windows: return "macwindow"
        case .quitApps: return "xmark.circle"
        case .uninstallApps: return "trash"
        case .settingsPages: return "gearshape"
        case .macSettings: return "gearshape.2"
        case .snippets: return "text.append"
        case .clipboard: return "doc.on.clipboard"
        case .emoji: return "face.smiling"
        case .folders: return "folder"
        case .answers: return "info.circle"
        case .calculator: return "equal.square"
        case .selection: return "text.cursor"
        case .links: return "bookmark"
        case .files: return "doc.text.magnifyingglass"
        case .killProcess: return "xmark.octagon"
        }
    }

    /// The row ids this source owns. The catalog keeps to these prefixes.
    var idPrefix: String? {
        switch self {
        case .actions: return nil
        case .apps: return "app."
        case .menus: return "menu."
        case .windows: return "window."
        case .quitApps: return "quit."
        case .uninstallApps: return "uninstall."
        case .settingsPages: return "settings."
        case .macSettings: return "macsettings."
        case .snippets: return "snippet."
        case .clipboard: return "clipboard."
        case .emoji: return "emoji."
        case .folders: return "folder."
        case .answers: return "answer."
        case .calculator: return nil
        case .selection: return "selection."
        case .links: return "link."
        case .files: return "file."
        case .killProcess: return "kill."
        }
    }
}

/// Everything the person decides about the bar: which kinds of result it may
/// offer, the names they gave things, and what they pinned. Pure, so the
/// rules are pinned by tests and the service only has to read them.
enum CommandBarPreferences {
    /// Row shortcuts persist ids, so this one must never drift.
    static let emojiBrowserRowID = "emoji.browse"
    static let killProcessBrowserRowID = "kill.browse"

    /// The rows that open another category. They are the app's own actions,
    /// but they carry the prefix of what they open, because that is where
    /// they lead, so `source(ofRowID:)` files them under it and the Actions
    /// list has to name them rather than read them off the prefix.
    static let actionBrowseRowIDs: Set<String> = [
        emojiBrowserRowID, killProcessBrowserRowID, "uninstall.browse", "uninstall.finder",
    ]

    static let emptyTrashRowID = "action.emptyTrash"

    static func isLayoutRow(_ id: String) -> Bool { id.hasPrefix("action.layout.") }

    // MARK: - Sources

    static func disabledSources(from raw: String) -> Set<CommandBarSource> {
        Set(raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .compactMap(CommandBarSource.init(rawValue:))
            .filter { !$0.isAlwaysOn })
    }

    /// Sorted so the same set always writes the same string.
    static func storageValue(for sources: Set<CommandBarSource>) -> String {
        sources.filter { !$0.isAlwaysOn }.map(\.rawValue).sorted().joined(separator: ",")
    }

    static func emojiRowID(identity: String) -> String {
        (CommandBarSource.emoji.idPrefix ?? "") + identity
    }

    static func emojiIdentity(fromRowID id: String) -> String? {
        guard let prefix = CommandBarSource.emoji.idPrefix, id.hasPrefix(prefix),
              id.count > prefix.count else { return nil }
        return String(id.dropFirst(prefix.count))
    }

    /// The tone the person chose for emoji that can carry one. An unknown
    /// value reads as the default.
    static func skinTone(from raw: String) -> CommandBarEmoji.SkinTone {
        CommandBarEmoji.SkinTone(rawValue: raw) ?? .none
    }

    static func isEnabled(_ source: CommandBarSource, disabledRaw: String) -> Bool {
        isEnabled(source, disabled: disabledSources(from: disabledRaw))
    }

    /// The same rule the empty bar and the search pool apply, over a set the
    /// caller already holds rather than a string it would have to parse again.
    static func isEnabled(_ source: CommandBarSource, disabled: Set<CommandBarSource>) -> Bool {
        source.isAlwaysOn || !disabled.contains(source)
    }

    /// The source a row belongs to, decided by its id. Rows with no prefix of
    /// their own are the app's own actions.
    static func source(ofRowID id: String) -> CommandBarSource {
        for source in CommandBarSource.allCases {
            if let prefix = source.idPrefix, id.hasPrefix(prefix) { return source }
        }
        return .actions
    }

    /// Whether the Actions browse list shows this row: everything with no
    /// prefix of its own, plus the rows whose only way into another category
    /// is that category's name.
    static func isActionRow(_ id: String) -> Bool {
        source(ofRowID: id) == .actions || actionBrowseRowIDs.contains(id)
    }

    /// Whether the Actions browse list shows this row, with the source rule
    /// the empty bar and the search pool already apply. A row that opens
    /// another category leads to that category's name, so with the category
    /// switched off the row is the only place left that can still run it, and
    /// that is exactly what the empty bar and the search pool refuse.
    static func isActionRow(_ id: String, disabled: Set<CommandBarSource>) -> Bool {
        isActionRow(id) && isEnabled(source(ofRowID: id), disabled: disabled)
    }

    /// What a kind of row is worth before a single letter of it is read.
    ///
    /// What this Mac holds (the apps, Vorssaint's own actions, the Settings
    /// pages) is what people mean; the menu commands of whatever app happens
    /// to be in front are borrowed, and one submenu of history can hold a
    /// dozen rows with the same words in them. So a borrowed row sits under an
    /// owned one whenever the match is just as good. Small on purpose: a menu
    /// command that IS what was typed still beats an app that merely contains
    /// it.
    static func rankBias(for source: CommandBarSource) -> Int {
        switch source {
        case .menus: return -80
        // A file is the deepest and most numerous thing the bar can find, and
        // a bar is for running things first. So a file has to be a plainly
        // better match than a command to lead the list, never merely as good.
        case .files, .settingsPages: return -40
        case .apps: return 80
        case .actions, .windows, .quitApps, .uninstallApps, .macSettings, .snippets,
             .clipboard, .emoji, .folders, .answers, .calculator, .selection, .links, .killProcess:
            return 0
        }
    }

    // MARK: - Aliases

    /// Names the person gave to rows: "codex" for the chat app they think of
    /// that way. Several words are allowed and each one finds the row.
    static func decodeAliases(_ raw: String?) -> [String: String] {
        guard let raw, let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map.compactMapValues { value in
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : clean
        }
    }

    static func encodeAliases(_ aliases: [String: String]) -> String? {
        guard let data = try? JSONEncoder().encode(aliases) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An alias is only worth keeping on a row whose id survives: a menu item
    /// or a window is a different thing every time the app changes, and a name
    /// pinned to one would silently point somewhere else tomorrow.
    static func acceptsAlias(rowID: String) -> Bool {
        switch source(ofRowID: rowID) {
        case .menus, .windows, .clipboard, .selection, .files, .killProcess, .uninstallApps: return false
        case .actions, .apps, .quitApps, .settingsPages, .macSettings, .snippets, .emoji,
             .folders, .answers, .calculator, .links:
            return true
        }
    }

    static func settingAlias(_ alias: String,
                             for rowID: String,
                             in aliases: [String: String]) -> [String: String] {
        var next = aliases
        let clean = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            next.removeValue(forKey: rowID)
        } else {
            next[rowID] = String(clean.prefix(60))
        }
        return next
    }

    static func removingAliases(for keys: Set<String>, in aliases: [String: String]) -> [String: String] {
        guard !keys.isEmpty else { return aliases }
        return aliases.filter { !keys.contains($0.key) }
    }

    /// How well what was typed names this alias. A name the person gave has
    /// to outrank the app's own titles, or "codex" keeps opening the editor
    /// whose name merely looks similar; a name being typed ranks just under a
    /// finished one.
    enum AliasHit: Int {
        case exact = 2400
        case prefix = 1100
    }

    static func aliasHit(_ alias: String, query: String) -> AliasHit? {
        aliasHit(alias, normalizedQuery: CommandBarSearch.normalized(query))
    }

    /// The same answer for letters the caller has already folded, so a pass
    /// over the pool folds the query once instead of once per named row.
    static func aliasHit(_ alias: String, normalizedQuery: String) -> AliasHit? {
        guard !normalizedQuery.isEmpty else { return nil }
        var best: AliasHit?
        for word in CommandBarSearch.normalized(alias).split(separator: " ").map(String.init)
        where !word.isEmpty {
            if word == normalizedQuery { return .exact }
            if word.hasPrefix(normalizedQuery) { best = .prefix }
        }
        return best
    }

    static func aliasMatches(_ alias: String, query: String) -> Bool {
        aliasHit(alias, query: query) != nil
    }

    /// Another row already answers to this name. Silently moving it would be
    /// worse than saying so, which is a mistake shipped by tools much older
    /// than this one.
    static func rowUsingAlias(_ alias: String,
                              in aliases: [String: String],
                              excluding key: String) -> String? {
        let wanted = Set(CommandBarSearch.normalized(alias).split(separator: " ").map(String.init))
        guard !wanted.isEmpty else { return nil }
        for (rowKey, value) in aliases where rowKey != key {
            let words = Set(CommandBarSearch.normalized(value).split(separator: " ").map(String.init))
            if !words.isDisjoint(with: wanted) { return rowKey }
        }
        return nil
    }

    // MARK: - Names for whole kinds

    /// A search asked of one kind alone by the name the person gave it: "em
    /// cat" looks for a cat among the emoji.
    struct SourceScope: Equatable {
        let source: CommandBarSource
        /// The name as it was typed, with the space after it.
        let prefix: String
        /// What to look for there; empty lists everything of that kind.
        let text: String
    }

    /// The kind that answers to this word, unless it is switched off. Stored
    /// like the names of rows, by the kind's raw value.
    static func source(named word: String, in aliases: [String: String],
                       disabled: Set<CommandBarSource>) -> CommandBarSource? {
        guard !aliases.isEmpty else { return nil }
        let wanted = CommandBarSearch.normalized(word)
        guard !wanted.isEmpty, !wanted.contains(" ") else { return nil }
        return CommandBarSource.allCases.first { source in
            guard isEnabled(source, disabled: disabled), let alias = aliases[source.rawValue] else { return false }
            return aliasHit(alias, normalizedQuery: wanted) == .exact
        }
    }

    /// The name counts once a space follows it, so the first letters of an
    /// ordinary search never fall into one kind.
    static func sourceScope(of query: String, in aliases: [String: String],
                            disabled: Set<CommandBarSource>) -> SourceScope? {
        guard !aliases.isEmpty else { return nil }
        let typed = query.drop(while: \.isWhitespace)
        guard let gap = typed.firstIndex(where: \.isWhitespace),
              let source = source(named: String(typed[..<gap]), in: aliases, disabled: disabled) else { return nil }
        return SourceScope(source: source, prefix: String(typed[..<gap]) + " ",
                           text: typed[gap...].trimmingCharacters(in: .whitespaces))
    }

    // MARK: - Pins

    /// A pin only means anything on a row that can lead the empty bar. A menu
    /// command, a quit row, an emoji or a clipboard item is not offered there,
    /// so pinning one would be stored, listed in Settings and never seen
    /// again, which reads as the pin being broken.
    static func acceptsPin(rowID: String) -> Bool {
        switch source(ofRowID: rowID) {
        case .menus, .quitApps, .uninstallApps, .clipboard, .emoji, .selection, .files, .killProcess:
            return false
        case .actions, .apps, .windows, .settingsPages, .macSettings, .snippets, .folders,
             .links, .answers, .calculator:
            return true
        }
    }

    static func decodePins(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func encodePins(_ pins: [String]) -> String {
        pins.joined(separator: "\n")
    }

    /// Pinning is a toggle: the same gesture puts a row at the top and takes
    /// it back off. New pins go last, so the order the person built stays.
    static func togglingPin(_ rowID: String, in pins: [String]) -> [String] {
        var next = pins
        if let index = next.firstIndex(of: rowID) {
            next.remove(at: index)
        } else {
            next.append(rowID)
            if next.count > 30 { next.removeFirst(next.count - 30) }
        }
        return next
    }

    static func removingPins(for keys: Set<String>, in pins: [String]) -> [String] {
        guard !keys.isEmpty else { return pins }
        return pins.filter { !keys.contains($0) }
    }

    /// What a pin is worth on a typed query: enough to win a tie between two
    /// equally good matches, never enough to jump over a better one. A pin
    /// that overrode the ranking would make the list feel stale, which is the
    /// classic failure of favorites done as a global override.
    static let pinTieBreak = 60

    /// On the empty bar the pins lead, in the order they were made, because
    /// there is no ranking to respect yet.
    static func leadingPins(_ pins: [String], available: Set<String>) -> [String] {
        pins.filter { available.contains($0) }
    }

    /// Settings lists the same pins the empty bar would, except an app or
    /// folder that is not on this Mac right now still appears so it can be
    /// taken off. A hub feature that was uninstalled does not: its row is
    /// gone, and leaving the id behind reads as a broken pin.
    static func listedPins(_ pins: [String], present: Set<String>) -> [String] {
        pins.filter { present.contains($0) || !isHubOwned($0) }
    }

    private static func isHubOwned(_ rowID: String) -> Bool {
        switch source(ofRowID: rowID) {
        case .actions, .settingsPages, .snippets: return true
        case .apps, .uninstallApps, .menus, .windows, .quitApps, .macSettings, .clipboard, .emoji,
             .folders, .answers, .calculator, .selection, .links, .files, .killProcess:
            return false
        }
    }

    // MARK: - Rows the person never wants to see

    static func decodeHidden(_ raw: String) -> Set<String> {
        Set(raw.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })
    }

    static func encodeHidden(_ hidden: Set<String>) -> String {
        hidden.sorted().joined(separator: "\n")
    }

    static func togglingHidden(_ key: String, in hidden: Set<String>) -> Set<String> {
        var next = hidden
        if next.contains(key) { next.remove(key) } else { next.insert(key) }
        return next
    }

    static func removingHidden(for keys: Set<String>, in hidden: Set<String>) -> Set<String> {
        guard !keys.isEmpty else { return hidden }
        return hidden.subtracting(keys)
    }

    // MARK: - Position

    /// How far the person dragged the bar from the spot it opens on by
    /// default, stored as an offset rather than a place: "a hand's width
    /// lower and to the left" means the same thing on every display, and
    /// a place remembered from a monitor that is no longer plugged in
    /// would put the bar where nobody can see it.
    static func decodePositionOffset(_ raw: String) -> CGSize {
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let width = Double(parts[0]), width.isFinite,
              let height = Double(parts[1]), height.isFinite
        else { return .zero }
        return CGSize(width: width, height: height)
    }

    static func encodePositionOffset(_ offset: CGSize) -> String {
        let rounded = CGSize(width: offset.width.rounded(), height: offset.height.rounded())
        guard rounded != .zero else { return "" }
        guard let width = Int(exactly: rounded.width),
              let height = Int(exactly: rounded.height)
        else { return "" }
        return "\(width),\(height)"
    }

    static func clampedPanelOrigin(size: CGSize, in visibleFrame: CGRect,
                                   offset: CGSize) -> CGPoint {
        let margin: CGFloat = 16
        let wanted = CGPoint(x: visibleFrame.midX - size.width / 2 + offset.width,
                             y: visibleFrame.minY + visibleFrame.height * 0.72
                                - size.height + offset.height)
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - size.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - size.height - margin)
        return CGPoint(x: min(max(wanted.x, minX), maxX),
                       y: min(max(wanted.y, minY), maxY))
    }
}

/// How the bar's own window is drawn. The island keeps its own surface.
enum CommandBarLook: String, CaseIterable, Identifiable {
    /// Whatever the app's windows use.
    case automatic
    case standard
    case glass

    var id: String { rawValue }

    static func resolved(raw: String) -> CommandBarLook { CommandBarLook(rawValue: raw) ?? .automatic }

    func wantsGlass(appUsesGlass: Bool) -> Bool {
        switch self {
        case .automatic: return appUsesGlass
        case .standard: return false
        case .glass: return true
        }
    }
}

/// One of nine places on the screen the bar can line up with.
struct CommandBarAlignment: Hashable {
    enum Horizontal: String, CaseIterable { case left, center, right }
    enum Vertical: String, CaseIterable { case top, middle, bottom }

    var horizontal: Horizontal
    var vertical: Vertical

    /// The spot the bar opens on by default.
    static let standard = CommandBarAlignment(horizontal: .center, vertical: .middle)

    init(horizontal: Horizontal, vertical: Vertical) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    init(raw: String) {
        let parts = raw.split(separator: "-").map(String.init)
        guard parts.count == 2,
              let horizontal = Horizontal(rawValue: parts[0]),
              let vertical = Vertical(rawValue: parts[1])
        else { self = .standard; return }
        self.init(horizontal: horizontal, vertical: vertical)
    }

    /// Empty for the default spot, so an untouched preference stays untouched.
    var raw: String { self == .standard ? "" : "\(horizontal.rawValue)-\(vertical.rawValue)" }
}

/// The size of the bar's window and where it lines up. The field is always
/// placed by its top edge, so the list below can grow without moving it.
enum CommandBarLayout {
    static let margin: CGFloat = 16
    static let defaultWidth: CGFloat = 560
    static let widthRange: ClosedRange<CGFloat> = 460...960
    static let defaultListHeight: CGFloat = 452
    static let listHeightRange: ClosedRange<CGFloat> = 200...900
    /// The field, the categories, the examples and the footer around the list.
    static let chromeHeight: CGFloat = 148
    /// How close an edge or the centre has to come before the bar takes it.
    static let snapDistance: CGFloat = 14

    /// The stored width, or the default one, never wider than the screen.
    static func width(stored: CGFloat, in screen: CGRect) -> CGFloat {
        let wanted = stored.isFinite && stored > 0 ? stored : defaultWidth
        return min(clamp(wanted, to: widthRange), max(widthRange.lowerBound, screen.width - margin * 2))
    }

    /// The stored list height, or nil while the list still fits its rows.
    static func listHeight(stored: CGFloat, below top: CGFloat, in screen: CGRect) -> CGFloat? {
        guard stored.isFinite, stored > 0 else { return nil }
        let room = top - screen.minY - margin - chromeHeight
        return min(clamp(stored, to: listHeightRange), max(listHeightRange.lowerBound, room))
    }

    /// How tall the bar gets with a full list, which is what the bottom
    /// places have to leave room for.
    static func fullHeight(storedListHeight: CGFloat) -> CGFloat {
        let list = storedListHeight.isFinite && storedListHeight > 0
            ? clamp(storedListHeight, to: listHeightRange) : defaultListHeight
        return list + chromeHeight
    }

    static func top(_ vertical: CommandBarAlignment.Vertical, fullHeight: CGFloat, in screen: CGRect) -> CGFloat {
        switch vertical {
        case .top: return screen.maxY - margin
        case .middle: return screen.minY + screen.height * 0.72
        case .bottom: return min(screen.minY + margin + fullHeight, screen.maxY - margin)
        }
    }

    static func left(_ horizontal: CommandBarAlignment.Horizontal, width: CGFloat, in screen: CGRect) -> CGFloat {
        switch horizontal {
        case .left: return screen.minX + margin
        case .center: return screen.midX - width / 2
        case .right: return screen.maxX - margin - width
        }
    }

    /// Where the bar's top left corner goes for one of the nine places.
    static func topLeft(_ alignment: CommandBarAlignment, width: CGFloat, fullHeight: CGFloat,
                        in screen: CGRect) -> CGPoint {
        CGPoint(x: left(alignment.horizontal, width: width, in: screen),
                y: top(alignment.vertical, fullHeight: fullHeight, in: screen))
    }

    struct Snap: Equatable {
        var topLeft: CGPoint
        var horizontal: CommandBarAlignment.Horizontal?
        var vertical: CommandBarAlignment.Vertical?

        /// Both axes caught: the bar stands on one of the nine places.
        var alignment: CommandBarAlignment? {
            guard let horizontal, let vertical else { return nil }
            return CommandBarAlignment(horizontal: horizontal, vertical: vertical)
        }
    }

    /// The nearest line on each axis takes the bar once it is close enough.
    static func snap(topLeft: CGPoint, width: CGFloat, fullHeight: CGFloat, in screen: CGRect,
                     distance: CGFloat = snapDistance) -> Snap {
        var result = Snap(topLeft: topLeft)
        let columns = CommandBarAlignment.Horizontal.allCases
            .map { ($0, left($0, width: width, in: screen)) }
        if let near = columns.min(by: { abs($0.1 - topLeft.x) < abs($1.1 - topLeft.x) }),
           abs(near.1 - topLeft.x) <= distance {
            result.horizontal = near.0
            result.topLeft.x = near.1
        }
        let lines = CommandBarAlignment.Vertical.allCases
            .map { ($0, top($0, fullHeight: fullHeight, in: screen)) }
        if let near = lines.min(by: { abs($0.1 - topLeft.y) < abs($1.1 - topLeft.y) }),
           abs(near.1 - topLeft.y) <= distance {
            result.vertical = near.0
            result.topLeft.y = near.1
        }
        return result
    }

    /// The width and left edge while a side is dragged by `translation`
    /// points. `side` is -1 for the left edge and 1 for the right one. A
    /// centred bar grows both ways and a lined up one keeps its line, so
    /// resizing never moves the bar off the place it was given.
    static func resized(from start: CGRect, side: CGFloat, translation: CGFloat,
                        anchor: CommandBarAlignment.Horizontal?, in screen: CGRect) -> (x: CGFloat, width: CGFloat) {
        let growth = translation * side * (anchor == .center ? 2 : 1)
        let room = max(widthRange.lowerBound, screen.width - margin * 2)
        let width = min(clamp(start.width + growth, to: widthRange), room)
        let x: CGFloat
        switch anchor {
        case .left: x = start.minX
        case .center: x = start.midX - width / 2
        case .right: x = start.maxX - width
        case nil: x = side > 0 ? start.minX : start.maxX - width
        }
        return (min(max(x, screen.minX + margin), max(screen.minX + margin, screen.maxX - margin - width)), width)
    }

    private static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
