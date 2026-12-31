// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the history window's actions menu can hold.
enum ClipboardMenuAction: String, CaseIterable {
    case paste, copy, plain, keep, share, edit, note, pin, moveUp, moveDown, delete, clear, deleteAll

    var symbol: String {
        switch self {
        case .paste: return "doc.on.clipboard"
        case .copy, .keep: return "clipboard"
        case .plain: return "textformat"
        case .share: return "square.and.arrow.up"
        case .edit: return "pencil"
        case .note: return "character.textbox"
        case .pin: return "pin"
        case .moveUp: return "arrow.up"
        case .moveDown: return "arrow.down"
        case .delete, .deleteAll: return "trash"
        case .clear: return "clock"
        }
    }

    /// Removes something, so it is drawn in red and never chosen for the person.
    var isDestructive: Bool { self == .delete || self == .clear || self == .deleteAll }

    /// The block it belongs to: using the entry, changing it, removing.
    var block: Int {
        switch self {
        case .paste, .copy, .plain, .keep: return 0
        case .share, .edit, .note, .pin, .moveUp, .moveDown: return 1
        case .delete, .clear, .deleteAll: return 2
        }
    }
}

/// The order the person gave the actions menu, and what they left out of it.
struct ClipboardActionMenu: Equatable {
    /// Every action, also the hidden ones, which keep their place.
    private(set) var order: [ClipboardMenuAction]
    private(set) var hidden: Set<ClipboardMenuAction>

    /// `pastes` is whether picking an entry pastes it: what a pick does comes
    /// first until the person chooses an order of their own.
    init(order: String = "", hidden: String = "", pastes: Bool) {
        func read(_ text: String) -> [ClipboardMenuAction] {
            var seen = Set<ClipboardMenuAction>()
            return text.split(separator: ",").compactMap { ClipboardMenuAction(rawValue: String($0)) }
                .filter { seen.insert($0).inserted }
        }
        let usual = pastes ? ClipboardMenuAction.allCases
            : [.copy, .paste] + ClipboardMenuAction.allCases.filter { $0 != .copy && $0 != .paste }
        let chosen = read(order)
        self.order = chosen + usual.filter { !chosen.contains($0) }
        self.hidden = Set(read(hidden))
        // A menu with nothing in it could not be opened.
        if self.hidden.count == ClipboardMenuAction.allCases.count { self.hidden = [] }
    }

    init(in defaults: UserDefaults = .standard) {
        self.init(order: defaults.string(forKey: DefaultsKey.clipboardHistoryActionsOrder) ?? "",
                  hidden: defaults.string(forKey: DefaultsKey.clipboardHistoryActionsHidden) ?? "",
                  pastes: defaults.bool(forKey: DefaultsKey.clipboardHistoryPasteOnSelect))
    }

    var orderText: String { order.map(\.rawValue).joined(separator: ",") }
    var hiddenText: String { order.filter(hidden.contains).map(\.rawValue).joined(separator: ",") }

    func shows(_ action: ClipboardMenuAction) -> Bool { !hidden.contains(action) }

    /// The last one shown stays.
    func canHide(_ action: ClipboardMenuAction) -> Bool { !shows(action) || hidden.count + 1 < order.count }

    mutating func toggle(_ action: ClipboardMenuAction) {
        guard canHide(action) else { return }
        if hidden.remove(action) == nil { hidden.insert(action) }
    }

    func canMove(_ action: ClipboardMenuAction, by step: Int) -> Bool {
        order.firstIndex(of: action).map { order.indices.contains($0 + step) } ?? false
    }

    mutating func move(_ action: ClipboardMenuAction, by step: Int) {
        guard canMove(action, by: step), let index = order.firstIndex(of: action) else { return }
        order.swapAt(index, index + step)
    }

    /// The lines of the menu, from what can be done with the entry at hand.
    /// Never empty: with all of these hidden, they are all shown.
    func arranged<Line>(_ lines: [Line], by action: (Line) -> ClipboardMenuAction) -> [Line] {
        let placed = order.flatMap { next in lines.filter { action($0) == next } }
        let shown = placed.filter { shows(action($0)) }
        return shown.isEmpty ? placed : shown
    }

    /// The lines with a rule above them. Blocks that are still whole are parted
    /// from one another; once they are mixed, only what removes stands apart.
    static func rules(_ actions: [ClipboardMenuAction]) -> Set<Int> {
        let changes = actions.indices.dropFirst().filter { actions[$0].block != actions[$0 - 1].block }
        let whole = changes.count + 1 <= Set(actions.map(\.block)).count
        return Set(whole ? changes : changes.filter { actions[$0].isDestructive != actions[$0 - 1].isDestructive })
    }
}
