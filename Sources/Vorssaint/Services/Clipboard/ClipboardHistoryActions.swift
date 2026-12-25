// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox

/// A combination that runs one action, with the panel open or not. By key
/// position, so it holds under a layout with no Latin letters.
struct ClipboardActionKey {
    let code: Int
    var modifiers: NSEvent.ModifierFlags = []
    /// The key's own cap; the modifiers draw theirs in the system's order.
    let cap: String

    var caps: [String] {
        let marks: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"),
                                                        (.shift, "⇧"), (.command, "⌘")]
        return marks.filter { modifiers.contains($0.0) }.map(\.1) + [cap]
    }

    func matches(_ event: NSEvent, modifiers held: NSEvent.ModifierFlags) -> Bool {
        event.keyCode == UInt16(code) && held == modifiers
    }
}

/// One line of the actions panel.
struct ClipboardQuickAction: Identifiable {
    let id: String
    let title: String
    var symbol: String
    /// Shown instead of the symbol: the app a paste would go to.
    var icon: NSImage?
    var key: ClipboardActionKey?
    var isEnabled = true
    /// Drawn in red: it removes something.
    var destructive = false
    /// Which block it belongs to; the panel rules off one from the next.
    let section: Int
    let run: () -> Void
}

/// What can be done with the chosen entry, in a panel over the history window
/// that takes the keyboard until Escape hands it back.
extension ClipboardHistoryService {
    static var actionsShortcut: GlobalShortcut {
        UserDefaults.standard.string(forKey: DefaultsKey.clipboardHistoryActionsShortcut)
            .flatMap(GlobalShortcut.init(storageValue:)) ?? .clipboardActionsDefault
    }

    /// The recorded key with exactly the recorded modifiers.
    func opensQuickActions(_ event: NSEvent) -> Bool {
        var held: GlobalShortcutModifiers = []
        if event.modifierFlags.contains(.command) { held.insert(.command) }
        if event.modifierFlags.contains(.option) { held.insert(.option) }
        if event.modifierFlags.contains(.shift) { held.insert(.shift) }
        if event.modifierFlags.contains(.control) { held.insert(.control) }
        return Self.actionsShortcut.matches(keyCode: Int64(event.keyCode), modifiers: held)
    }

    var visibleQuickActions: [ClipboardQuickAction] {
        let query = quickActionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = quickActions()
        return query.isEmpty ? all : all.filter { $0.title.localizedStandardContains(query) }
    }

    /// The keys the open panel takes for itself; the rest are typed into its
    /// search field.
    func handleQuickActionKey(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) -> Bool {
        let isReturn = event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)
        if event.keyCode == UInt16(kVK_Escape) || opensQuickActions(event) {
            closeQuickActions()
        } else if event.keyCode == UInt16(kVK_DownArrow), modifiers.isEmpty {
            moveQuickAction(1)
        } else if event.keyCode == UInt16(kVK_UpArrow), modifiers.isEmpty {
            moveQuickAction(-1)
        } else if isReturn, modifiers.isEmpty {
            runQuickAction(at: quickActionIndex)
        } else {
            return runQuickActionShortcut(event, modifiers: modifiers)
        }
        return true
    }

    /// Runs the action that owns this combination, if one does.
    func runQuickActionShortcut(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard !modifiers.isEmpty,
              let action = quickActions().first(where: { $0.key?.matches(event, modifiers: modifiers) == true })
        else { return false }
        closeQuickActions()
        if action.isEnabled { action.run() } else { NSSound.beep() }
        return true
    }

    /// Puts the entry on the clipboard and leaves the history where it is.
    func copyKeepingWindow(_ entry: ClipboardHistoryEntry) {
        copy(entry) { if !$0 { NSSound.beep() } }
    }

    private func quickActions() -> [ClipboardQuickAction] {
        let language = L10n.shared.language
        let strings = L10n.shared.s
        let text = FeatureStrings.clipboard(language)
        let detail = FeatureStrings.clipboardDetail(language)
        var actions: [ClipboardQuickAction] = []

        func add(_ id: String, _ title: String, _ symbol: String, icon: NSImage? = nil,
                 key: ClipboardActionKey? = nil, enabled: Bool = true, destructive: Bool = false,
                 section: Int, _ run: @escaping () -> Void) {
            actions.append(ClipboardQuickAction(id: id, title: title, symbol: symbol, icon: icon, key: key,
                                                isEnabled: enabled, destructive: destructive,
                                                section: section, run: run))
        }

        let returnKey = ClipboardActionKey(code: kVK_Return, cap: "↩")
        let deleteKey = ClipboardActionKey(code: kVK_ANSI_X, modifiers: .control, cap: "X")
        let batch = quickBatchCount
        if batch > 0 {
            add("copy", String(format: text.copySelectedFormat, batch), "clipboard",
                key: ClipboardActionKey(code: kVK_ANSI_C, modifiers: .command, cap: "C"), section: 0) {
                [weak self] in self?.copySelectedQuickEntryOnly()
            }
            add("delete", String(format: text.deleteSelectedFormat, batch), "trash", key: deleteKey,
                destructive: true, section: 2) { [weak self] in self?.removeSelectedQuickEntries() }
        } else if let entry = selectedQuickEntry {
            let pastes = UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryPasteOnSelect)
            let target = quickPasteTarget
            let paste = target?.name.map { String(format: detail.pasteToFormat, $0) } ?? detail.paste
            let plain = target?.name.map { String(format: detail.pastePlainToFormat, $0) } ?? strings.pastePlainName
            add("primary", pastes ? paste : text.copy, pastes ? "doc.on.clipboard" : "clipboard",
                icon: pastes ? target?.icon : nil, key: returnKey, section: 0) { [weak self] in
                self?.copySelectedQuickEntry()
            }
            if pastes {
                add("copy", text.copy, "clipboard",
                    key: ClipboardActionKey(code: kVK_Return, modifiers: .shift, cap: "↩"), section: 0) {
                    [weak self] in self?.copyOnlyQuickEntry(entry)
                }
            } else {
                add("paste", paste, "doc.on.clipboard", icon: target?.icon, section: 0) { [weak self] in
                    self?.pasteQuickEntries([entry])
                }
            }
            let presentation = quickWindowPresentationID
            add("plain", plain, "textformat", icon: target?.icon,
                enabled: canPastePlainText(entry, presentation: presentation), section: 0) { [weak self] in
                self?.pasteQuickEntryAsPlainText(entry, presentation: presentation)
            }
            add("keep", detail.copyKeepingWindow, "clipboard",
                key: ClipboardActionKey(code: kVK_Return, modifiers: .option, cap: "↩"), section: 0) {
                [weak self] in self?.copyKeepingWindow(entry)
            }

            add("share", detail.share, "square.and.arrow.up", section: 1) { [weak self] in
                self?.share(entry)
            }
            if entry.kind == .text
                || (ClipboardHistoryImageSupport.canEdit(entry) && AppFeature.screenshot.isAvailable) {
                add("edit", text.edit, "pencil",
                    key: ClipboardActionKey(code: kVK_ANSI_E, modifiers: .command, cap: "E"), section: 1) {
                    [weak self] in self?.editQuickEntry(entry)
                }
            }
            add("note", entry.note == nil ? text.addNote : text.editNote, "character.textbox",
                key: ClipboardActionKey(code: kVK_ANSI_E, modifiers: [.shift, .command], cap: "E"), section: 1) {
                [weak self] in self?.promptNote(for: entry) { self?.historyWindow }
            }
            add("pin", entry.isPinned ? text.unpin : text.pin, entry.isPinned ? "pin.slash" : "pin",
                key: ClipboardActionKey(code: kVK_ANSI_Period, modifiers: .command, cap: "."), section: 1) {
                [weak self] in self?.togglePin(entry)
            }
            // Reordering only means something on the unfiltered list.
            let ordered = quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && quickTypeFilter == .all
            if ordered, canMove(entry, .up) {
                add("up", text.moveUp, "arrow.up",
                    key: ClipboardActionKey(code: kVK_UpArrow, modifiers: [.option, .command], cap: "↑"),
                    section: 1) { [weak self] in self?.move(entry, .up) }
            }
            if ordered, canMove(entry, .down) {
                add("down", text.moveDown, "arrow.down",
                    key: ClipboardActionKey(code: kVK_DownArrow, modifiers: [.option, .command], cap: "↓"),
                    section: 1) { [weak self] in self?.move(entry, .down) }
            }

            add("delete", text.delete, "trash", key: deleteKey, destructive: true, section: 2) { [weak self] in
                self?.removeSelectedQuickEntries()
            }
        }
        add("clear", text.clearRecent, "clock",
            key: ClipboardActionKey(code: kVK_ANSI_X, modifiers: [.shift, .command], cap: "X"),
            enabled: !recentEntries.isEmpty, destructive: true, section: 2) { [weak self] in
            self?.confirmClearing(everything: false)
        }
        add("deleteAll", detail.deleteAll, "trash",
            key: ClipboardActionKey(code: kVK_ANSI_X, modifiers: [.control, .shift], cap: "X"),
            enabled: !entries.isEmpty, destructive: true, section: 2) { [weak self] in
            self?.confirmClearing(everything: true)
        }
        return actions
    }

    /// Opens the entry for editing: text in the preview, an image in the editor.
    func editQuickEntry(_ entry: ClipboardHistoryEntry) {
        guard entry.kind == .text else {
            editImage(entry)
            return
        }
        previewQuickEntry(entry)
        quickEditRequest = entry.id
    }

    /// The system's share menu for one entry, above the window's corner.
    private func share(_ entry: ClipboardHistoryEntry) {
        var items: [Any] = []
        switch entry.kind {
        case .text:
            items = [entry.text]
        case .files:
            items = entry.filePaths.map { URL(fileURLWithPath: $0) }
        case .image:
            if let name = entry.imageFile, let directory = ClipboardImageStore.directory {
                items = [directory.appendingPathComponent(name)]
            }
        }
        guard !items.isEmpty, let view = historyWindow?.contentView else { NSSound.beep(); return }
        DispatchQueue.main.async {
            let corner = NSRect(x: view.bounds.maxX - 40, y: view.isFlipped ? view.bounds.maxY - 40 : 39,
                                width: 1, height: 1)
            NSSharingServicePicker(items: items).show(relativeTo: corner, of: view, preferredEdge: .minY)
        }
    }

    /// Asks before removing many entries at once, as a sheet on the window.
    private func confirmClearing(everything: Bool) {
        // Counted now, so a copy that lands while the sheet is open survives.
        let confirmed = everything
            ? Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.copiedAt) })
            : recentEntriesSnapshot
        guard !confirmed.isEmpty, let window = historyWindow else { return }
        let language = L10n.shared.language
        let text = FeatureStrings.clipboard(language)
        let detail = FeatureStrings.clipboardDetail(language)
        // Let the menu close before the sheet opens.
        DispatchQueue.main.async { [weak self] in
            let alert = NSAlert()
            alert.messageText = String(format: everything ? detail.deleteAllConfirmFormat
                                                          : text.clearRecentConfirmFormat, confirmed.count)
            alert.informativeText = everything ? detail.deleteAllMessage : text.clearRecentConfirmMessage
            alert.addButton(withTitle: everything ? detail.deleteAll : text.clearRecent).hasDestructiveAction = true
            alert.addButton(withTitle: text.cancel)
            alert.beginSheetModal(for: window) { response in
                guard response == .alertFirstButtonReturn else { return }
                if everything {
                    self?.clearAll(confirmed)
                } else {
                    self?.clearRecent(confirmed)
                }
            }
        }
    }
}
