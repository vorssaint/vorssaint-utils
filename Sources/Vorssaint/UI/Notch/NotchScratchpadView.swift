// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// The scratchpad's document inside the island: the editor or its formatted
/// reading fills the page, and the island's top row holds the pads. Beside
/// the camera the chosen pad's name opens a menu of the pads and what a pad
/// can do; a full row keeps the tabs, and the chosen tab opens that menu.
/// Everything the floating pad does, at the island's size: tabs close from
/// their own cross, Command-T and Command-W work, a new or chosen pad puts
/// the caret in its text, and a cleared pad comes back with one undo.
struct NotchScratchpadView: View {
    @ObservedObject var service: NotchService
    @ObservedObject private var pad = ScratchpadService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.notchBand) private var band
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadFailed = false
    @State private var copied = false
    @State private var hoveredPadID: UUID?
    @State private var editor = EditorHandle()
    @State private var tearOffTranslation = CGSize.zero
    @AppStorage(DefaultsKey.scratchpadTextSize) private var storedTextSize = ScratchpadSupport.defaultTextSize
    private var text: ScratchpadFeatureStrings { FeatureStrings.scratchpad(l10n.language) }
    private var textSize: CGFloat { CGFloat(ScratchpadSupport.sanitizedTextSize(storedTextSize)) }
    private static let editorInset = NSSize(width: 6, height: 6)

    /// Holds the editor's text view so a tab change can aim the caret at it
    /// and a clear or a checkbox click can go through its undo. Weak, since
    /// the view belongs to the editor.
    private final class EditorHandle {
        weak var view: NSTextView?
        var padID: UUID?
        var isVisible = false
        var observations = Set<AnyCancellable>()
    }

    /// The island discards its page on collapse. Keep only positions, never
    /// the editor or a copy of its text, for the pads still in this session.
    private struct ReadingPosition {
        let modifiedAt: Date?
        let textHash: Int
        let selection: NSRange
        let viewport: NSRect
        let topCharacter: Int
        let bottomCharacter: Int
        let topOffset: CGFloat?
        let fontSize: CGFloat?

        // Probe inside the text, away from the insets and the ends of
        // wrapped lines in either writing direction.
        static func edges(of rect: NSRect, in view: NSTextView) -> (top: Int, bottom: Int) {
            let y = max(rect.minY, view.textContainerOrigin.y)
            return (view.characterIndexForInsertion(at: NSPoint(x: rect.midX, y: y + 1)),
                    view.characterIndexForInsertion(at: NSPoint(x: rect.midX, y: rect.maxY - 1)))
        }

        static func lineY(at index: Int, in view: NSTextView, relocate: Bool = false) -> CGFloat? {
            guard let length = view.textStorage?.length, (0...length).contains(index),
                  let layout = view.textLayoutManager,
                  let location = layout.location(layout.documentRange.location, offsetBy: index) else { return nil }
            if relocate {
                _ = layout.textViewportLayoutController.relocateViewport(to: location)
                view.layoutSubtreeIfNeeded()
            }
            var y: CGFloat?
            layout.enumerateTextSegments(in: NSTextRange(location: location), type: .standard, options: []) {
                _, rect, _, _ in
                y = rect.minY + view.textContainerOrigin.y
                return false
            }
            return y
        }

        func restoreViewport(in view: NSTextView) {
            // Relocating a distant paragraph can be expensive. Only do it
            // if TextKit's height estimates moved the visible lines.
            view.scroll(viewport.origin)
            guard let topOffset else { return }
            view.layoutSubtreeIfNeeded()
            let current = Self.edges(of: view.visibleRect, in: view)
            guard current != (topCharacter, bottomCharacter),
                  let y = Self.lineY(at: topCharacter, in: view, relocate: true) else { return }
            view.scroll(NSPoint(x: viewport.minX, y: y - topOffset))
        }

        // A reload can keep the date or have none. Hash the exact bytes only
        // on departure and return. Swift String equality normalizes Unicode,
        // but two equivalent strings need not share UTF-16 offsets.
        static func hash(_ text: String) -> Int {
            var text = text
            return text.withUTF8 { bytes in
                var hasher = Hasher()
                hasher.combine(bytes: UnsafeRawBufferPointer(bytes))
                return hasher.finalize()
            }
        }

        static func matches(_ lhs: String, _ rhs: String) -> Bool {
            var lhs = lhs, rhs = rhs
            return lhs.withUTF8 { a in rhs.withUTF8 { b in a.elementsEqual(b) } }
        }
    }
    private static var positions: [UUID: ReadingPosition] = [:]

    private var selectedPad: ScratchpadPad? { pad.pads.first { $0.id == pad.selectedPadID } }

    var body: some View {
        Group {
            if loadFailed {
                NotchEmptyView(symbol: "exclamationmark.triangle", message: text.loadFailed)
            } else {
                VStack(spacing: 6) {
                    // The marks open under the row, above the text they format.
                    if pad.marksExpanded {
                        markRow
                    }
                    if pad.saveFailed {
                        Label(text.saveFailed, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ZStack(alignment: .topLeading) {
                        PlainTextEditor(text: $pad.text, fontSize: textSize,
                                        textColor: .white,
                                        textContainerInset: Self.editorInset,
                                        usesFindBar: true,
                                        completesTaskBoxes: true,
                                        continuesLists: true,
                                        onCommandReturn: { pad.togglePreview() },
                                        isActive: !pad.isPreviewing) { view in
                            PlainTextEditor.trackDocument(in: view, text: pad.$text) { [pad] in pad.selectedPadID }
                            view.insertionPointColor = .white
                            editor.view = view
                            editor.padID = nil
                            scheduleOpen(view)
                        }
                        .opacity(pad.isPreviewing ? 0 : 1)
                        .allowsHitTesting(!pad.isPreviewing)
                        .accessibilityHidden(pad.isPreviewing)
                        if pad.isPreviewing {
                            MarkdownPreview(source: pad.text,
                                            baseSize: textSize,
                                            taskStates: (done: text.taskDone, notDone: text.taskNotDone),
                                            document: { [pad, editor] in (pad.text, editor.view) },
                                            isCurrent: { [pad, id = pad.selectedPadID] in
                                                pad.isPreviewing && pad.selectedPadID == id
                                            },
                                            onToggleTask: { pad.toggleTask(box: $0, through: editor.view) })
                        } else if pad.text.isEmpty {
                            Text(text.placeholder)
                                .font(.system(size: textSize))
                                .foregroundStyle(.white.opacity(0.35))
                                .padding(.leading, Self.editorInset.width + PlainTextEditor.lineFragmentPadding)
                                .padding(.top, Self.editorInset.height)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modifier(NotchControlSurface(cornerRadius: 12, interactive: false))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(ScratchpadTransferSupport.resistedOffset(for: tearOffTranslation))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.62),
                   value: tearOffTranslation)
        .notchBand(leading: {
            if !loadFailed { padControls }
        }, trailing: {
            if !loadFailed { noteActions }
        })
        .onAppear {
            loadFailed = !pad.loadForEmbedding()
            editor.isVisible = !loadFailed
            if !loadFailed { observePositionChanges() }
        }
        .onDisappear {
            editor.observations.removeAll()
            Self.rememberPosition(in: editor, for: pad)
            editor.isVisible = false
            pad.commitEdits()
        }
        .onChange(of: pad.selectedPadID) { _, _ in
            editor.padID = nil
            if let view = editor.view { scheduleOpen(view) }
        }
        .onChange(of: pad.isPreviewing) { _, previewing in
            guard let view = editor.view else { return }
            if previewing {
                pad.hideFindBar(in: view)
                if view.window?.firstResponder === view || PlainTextEditor.findBarHasKeyboard(in: view.window) {
                    view.window?.makeFirstResponder(nil)
                }
            } else {
                scheduleOpen(view)
            }
        }
        .onChange(of: service.scratchpadCloseSerial) { _, _ in
            guard let selectedPad else { return }
            requestClose(selectedPad)
        }
        .onChange(of: service.scratchpadFindSerial) { _, _ in
            guard let view = editor.view else { return }
            // AppKit can refuse focus while SwiftUI still hides the editor.
            if pad.isPreviewing {
                view.enclosingScrollView?.isHidden = false
                view.layoutSubtreeIfNeeded()
                // Start the search at this note's own position. Finding the
                // same range and finding nothing can leave identical selections.
                if let entry = selectedPad, editor.padID != entry.id,
                   !view.hasMarkedText(), ReadingPosition.matches(view.string, entry.text) {
                    editor.padID = entry.id
                    restorePosition(in: view, for: entry)
                }
            }
            pad.performFind(service.scratchpadFindAction, in: view)
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    private var tabStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(pad.pads) { entry in tab(entry).id(entry.id) }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 28)
            .onAppear {
                guard let selected = pad.selectedPadID else { return }
                proxy.scrollTo(selected, anchor: .center)
            }
            .onChange(of: pad.selectedPadID) { _, selected in
                guard let selected else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(selected, anchor: .center) }
            }
        }
    }

    private var markRow: some View {
        ScratchpadFormatBar(style: .island, editor: editor.view)
            .frame(height: 28)
    }

    /// Beside the camera the row has room for one pad: the chosen one's name
    /// opens the list of pads and what a pad can do. A full row keeps the
    /// tabs, with the way to a new pad after them.
    @ViewBuilder private var padControls: some View {
        if band.besideCamera {
            NotchMenuButton(title: text.padActions, items: padItems(listsPads: true), cornerRadius: 9) {
                NotchBandMenuLabel(title: pad.selectedPadName)
            }
            .help(text.padActions)
            .accessibilityValue(pad.selectedPadName)
        } else {
            HStack(spacing: 6) {
                tabStrip
                NotchIconButton(symbol: "plus", title: newPadTitle) {
                    pad.createPad(defaultName: text.pageTitle)
                }
                .disabled(!pad.canCreatePad)
            }
        }
    }

    private var noteActions: some View {
        HStack(spacing: 6) {
            NotchScratchpadTearOffHandle(title: text.moveToWindow, translation: $tearOffTranslation,
                                         onThreshold: service.provideHapticFeedback) {
                service.perform { pad.show(allowsIsland: false) }
            }
            NotchIconButton(symbol: "textformat",
                            title: text.formatMarks,
                            selected: pad.marksExpanded) {
                withAnimation(.easeOut(duration: 0.15)) { pad.toggleMarks() }
            }
            .disabled(pad.isPreviewing)
            NotchIconButton(symbol: pad.isPreviewing ? "pencil" : "eye",
                            title: pad.isPreviewing ? text.editText : text.previewFormatting,
                            selected: pad.isPreviewing, action: pad.togglePreview)
                .disabled(pad.text.isEmpty)
            NotchIconButton(symbol: copied ? "checkmark" : "doc.on.doc", title: copied ? text.copied : text.copyAll) {
                pad.copyAll()
                copied = true
            }
            .disabled(pad.text.isEmpty)
        }
    }

    private struct NotchScratchpadTearOffHandle: View {
        let title: String
        @Binding var translation: CGSize
        let onThreshold: () -> Void
        let action: () -> Void

        @State private var isDragging = false
        @State private var thresholdWasReached = false

        var body: some View {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 28, height: 28)
                .background(.white.opacity(0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard hypot(value.translation.width, value.translation.height) > 4 else { return }
                            isDragging = true
                            translation = value.translation
                            if ScratchpadTransferSupport.shouldTearOff(translation: value.translation),
                               !thresholdWasReached {
                                thresholdWasReached = true
                                onThreshold()
                            }
                        }
                        .onEnded { value in
                            let tearOff = ScratchpadTransferSupport.shouldTearOff(translation: value.translation)
                            let wasTap = !isDragging
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.62)) {
                                translation = .zero
                                isDragging = false
                                thresholdWasReached = false
                            }
                            if tearOff || wasTap { action() }
                        }
                )
                .help(title)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
                .accessibilityIdentifier("scratchpad.tear-off")
        }
    }

    private var newPadTitle: String {
        pad.canCreatePad ? text.newPad : String(format: text.padLimitFormat, ScratchpadDocument.maximumPadCount)
    }

    /// The pads, where the row shows only the chosen one, then what a pad
    /// can do, each with the confirmation or dialog it always had.
    private func padItems(listsPads: Bool) -> [NotchMenuItem] {
        let current = selectedPad
        var items: [NotchMenuItem] = []
        if listsPads, !pad.pads.isEmpty {
            items = pad.pads.map { entry in
                NotchMenuItem(title: entry.name, checked: entry.id == pad.selectedPadID) { pad.selectPad(entry.id) }
            }
            items.append(.separator)
        }
        items += [
            NotchMenuItem(title: newPadTitle, enabled: pad.canCreatePad) { pad.createPad(defaultName: text.pageTitle) },
            NotchMenuItem(title: text.renamePad, enabled: current != nil) {
                if let current { presentRename(current) }
            },
            NotchMenuItem(title: text.closePad, enabled: current != nil && pad.canClosePad) {
                if let current { requestClose(current) }
            },
            .separator,
            NotchMenuItem(title: text.exportAction, enabled: !pad.text.isEmpty) {
                guard let window = service.presentationWindow else { return }
                pad.exportText(suggestedName: ScratchpadSupport.exportFileName(title: pad.selectedPadName, date: Date()),
                               from: window)
            },
            NotchMenuItem(title: text.clearAction, enabled: !pad.text.isEmpty) { pad.clear(through: editor.view) },
            .separator,
            NotchMenuItem(title: text.openButton) { service.perform { pad.show(allowsIsland: false) } }
        ]
        return items
    }

    /// The chosen tab opens the pad's menu, as the pad's name does beside the
    /// camera. Another tab shows its cross under the pointer, as in the
    /// floating pad, while the strip keeps two pads or more.
    private func tab(_ entry: ScratchpadPad) -> some View {
        let selected = entry.id == pad.selectedPadID
        return Group {
            if selected {
                NotchMenuButton(title: text.padActions, items: padItems(listsPads: false), cornerRadius: 11) {
                    tabLabel(entry, selected: true)
                }
                .accessibilityValue(entry.name)
            } else {
                Button { pad.selectPad(entry.id) } label: { tabLabel(entry, selected: false) }
                    .buttonStyle(NotchButtonStyle(cornerRadius: 11, lifts: false))
            }
        }
        .onHover { hovering in
            if hovering { hoveredPadID = entry.id } else if hoveredPadID == entry.id { hoveredPadID = nil }
        }
        .contextMenu {
            Button(text.renamePad) { presentRename(entry) }
            Button(text.closePad, role: .destructive) { requestClose(entry) }
                .disabled(!pad.canClosePad)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(selected ? text.padActions : entry.name)
    }

    private func tabLabel(_ entry: ScratchpadPad, selected: Bool) -> some View {
        let showsClose = !selected && pad.canClosePad && hoveredPadID == entry.id
        return HStack(spacing: 4) {
            Text(entry.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            if selected {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            } else if showsClose {
                Button { requestClose(entry) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(text.closePad)
                .accessibilityLabel(text.closePad)
            }
        }
        .foregroundStyle(selected ? .white : .white.opacity(0.6))
        .padding(.leading, 10)
        .padding(.trailing, showsClose ? 5 : selected ? 8 : 10)
        .frame(height: 22)
        .background(.white.opacity(selected ? 0.14 : 0.05), in: Capsule())
        .contentShape(Capsule())
    }

    private func observePositionChanges() {
        // SwiftUI can defer onReceive during menu tracking until the shared
        // editor already holds the next note. Read the outgoing note in willSet.
        editor.observations.removeAll()
        pad.$selectedPadID.sink { [weak editor, pad] next in
            guard let editor else { return }
            if next != pad.selectedPadID {
                Self.rememberPosition(in: editor, for: pad)
                // A round trip in preview can be coalesced into one update.
                if pad.isPreviewing { editor.padID = nil }
            }
            Self.positions = Self.positions.filter { id, _ in pad.pads.contains { $0.id == id } }
        }.store(in: &editor.observations)
        pad.$isPreviewing.sink { [weak editor, pad] previewing in
            // A hidden editor can scroll when a different pad is loaded.
            if previewing, let editor { Self.rememberPosition(in: editor, for: pad) }
        }.store(in: &editor.observations)
    }

    private static func rememberPosition(in editor: EditorHandle, for pad: ScratchpadService) {
        guard !pad.isPreviewing, let entry = pad.pads.first(where: { $0.id == pad.selectedPadID }),
              entry.id == editor.padID,
              let view = editor.view, !view.hasMarkedText(), ReadingPosition.matches(view.string, entry.text),
              let viewport = view.enclosingScrollView?.documentVisibleRect, !viewport.isEmpty else { return }
        let (top, bottom) = ReadingPosition.edges(of: viewport, in: view)
        let offset = ReadingPosition.lineY(at: top, in: view).map { $0 - viewport.minY }
        Self.positions[entry.id] = ReadingPosition(modifiedAt: entry.modifiedAt, textHash: ReadingPosition.hash(entry.text),
                                                   selection: view.selectedRange(), viewport: viewport,
                                                   topCharacter: top, bottomCharacter: bottom,
                                                   topOffset: offset, fontSize: view.font?.pointSize)
    }

    private func scheduleOpen(_ view: NSTextView) {
        guard !pad.isPreviewing else { return }
        let id = pad.selectedPadID
        let selection = view.selectedRange()
        let loaded = view.string == pad.text
        DispatchQueue.main.async { [weak view] in
            guard editor.isVisible, let view, editor.view === view, let window = view.window,
                  !pad.isPreviewing, let entry = selectedPad, entry.id == id else { return }
            // Even when a search, selection or composition wins the race,
            // subsequent saves must belong to the newly displayed pad.
            let needsPosition = editor.padID != id
            editor.padID = id
            guard !view.hasMarkedText(), view.string == entry.text,
                  !loaded || view.selectedRange() == selection,
                  view.enclosingScrollView?.isFindBarVisible != true,
                  (window.firstResponder as? NSTextView)?.isFieldEditor != true else { return }
            if window.firstResponder !== view { focusEditor() }
            if needsPosition { restorePosition(in: view, for: entry) }
        }
    }

    private func restorePosition(in view: NSTextView, for entry: ScratchpadPad) {
        if let position = Self.positions.removeValue(forKey: entry.id),
           position.modifiedAt == entry.modifiedAt, !entry.text.isEmpty,
           position.textHash == ReadingPosition.hash(entry.text),
           ReadingPosition.matches(view.string, entry.text),
           Range(position.selection, in: view.string) != nil {
            view.setSelectedRange(position.selection)
            guard (0...view.string.utf16.count).contains(position.topCharacter) else { return }
            if view.visibleRect.width != position.viewport.width || view.font?.pointSize != position.fontSize {
                view.scrollRangeToVisible(NSRange(location: position.topCharacter, length: 0))
            } else {
                position.restoreViewport(in: view)
            }
        } else if view.window?.isKeyWindow == true {
            let end = NSRange(location: view.string.utf16.count, length: 0)
            view.setSelectedRange(end)
            view.scrollRangeToVisible(end)
        }
    }

    private func focusEditor() {
        guard !pad.isPreviewing, let view = editor.view, let window = view.window, window.isKeyWindow else { return }
        window.makeFirstResponder(view)
    }

    private func presentRename(_ entry: ScratchpadPad) {
        DispatchQueue.main.async {
            let field = NSTextField(string: entry.name)
            field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
            let alert = NSAlert()
            alert.messageText = text.renamePad
            alert.accessoryView = field
            alert.addButton(withTitle: text.saveName)
            alert.addButton(withTitle: text.cancel)
            alert.window.initialFirstResponder = field
            guard NotchIslandAlert.run(alert, above: service.presentationWindow) == .alertFirstButtonReturn else { return }
            pad.renamePad(entry.id, to: field.stringValue)
        }
    }

    /// An empty pad goes without asking, like in the floating pad.
    private func requestClose(_ entry: ScratchpadPad) {
        guard pad.canClosePad else { return }
        guard ScratchpadSupport.requiresCloseConfirmation(entry) else { _ = pad.closePad(entry.id); return }
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = text.closePad
            alert.informativeText = String(format: text.deletePadMessageFormat, entry.name)
            alert.addButton(withTitle: text.closePad).hasDestructiveAction = true
            alert.addButton(withTitle: text.cancel)
            guard NotchIslandAlert.run(alert, above: service.presentationWindow) == .alertFirstButtonReturn else { return }
            _ = pad.closePad(entry.id)
        }
    }
}
