// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The command bar's face: one field, one list. Reads top to bottom with no
/// chrome to learn; every row is icon, name in plain words, where it lives,
/// and its shortcut so the bar teaches the faster way while being used.
struct CommandBarView: View {
    /// Short enough to sit on one line, chosen to show three different things
    /// the bar can do that a list of commands would never reveal.
    ///
    /// The battery one is the localized word, because that is the word the
    /// answer is titled with. As a fixed English "battery" the chip matched
    /// nothing in the other twelve languages and led to an empty list, which
    /// teaches the opposite of what an example is for. The other three hold
    /// everywhere: the maths is language-free, the conversion parser already
    /// takes each language's own word for "to", and the emoji names come from
    /// Unicode, which spells them in English on purpose.
    static func examples(_ text: CommandBarFeatureStrings) -> [String] {
        var examples = ["100 km to mi", "2+2*3"]
        if PowerSampler.hasInternalBattery {
            examples.append(text.answerBatteryLabel.lowercased())
        }
        examples.append("fire")
        return examples
    }
    /// As tall as the list is ever allowed to be, so the panel never grows
    /// past what a laptop screen can show above the fold.
    static let listCeiling: CGFloat = CommandBarLayout.defaultListHeight
    /// The field alone, as the compact bar shows it.
    static let fieldHeight: CGFloat = 50
    static let width: CGFloat = CommandBarLayout.defaultWidth
    private static let homeChipID = "category.all"

    /// Where this copy is drawn: the island's own, or the bar's window, which
    /// follows how the bar was presented.
    var presentation: CommandBarPresentation? = nil

    @ObservedObject private var service = CommandBarService.shared
    @ObservedObject private var l10n = L10n.shared
    /// Watched, not read once: a tile size picked in Settings while the grid
    /// stands open re-lays it at once instead of waiting for the next opening.
    @AppStorage(DefaultsKey.commandBarEmojiTileSize) private var emojiTileSizeRaw = CommandBarEmojiTileSize.medium.rawValue
    @AppStorage(DefaultsKey.commandBarLook) private var lookRaw = CommandBarLook.automatic.rawValue
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var appUsesGlass = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var uninstaller = AppUninstaller.shared
    @ObservedObject private var homebrew = HomebrewManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool

    /// The mark, made a handle. The pointer is read in screen coordinates,
    /// which do not move with the window, so the bar never jitters under it
    /// and can settle on a line it comes close to.
    private struct DragHandle: NSViewRepresentable {
        func makeNSView(context: Context) -> HandleView { HandleView() }
        func updateNSView(_ view: HandleView, context: Context) {}

        final class HandleView: NSView {
            /// From the pointer to the window's top left corner.
            private var grip: CGSize?
            private var hasMoved = false

            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

            override func resetCursorRects() {
                // Cursor rects, not a pushed NSCursor: the system hands the
                // arrow back on its own the moment the pointer leaves, even
                // if the bar hides mid-hover.
                addCursorRect(bounds, cursor: .openHand)
            }

            override func mouseDown(with event: NSEvent) {
                if event.clickCount == 2 {
                    CommandBarService.shared.resetPanelPosition()
                    return
                }
                guard let window else { return }
                let pointer = NSEvent.mouseLocation
                grip = CGSize(width: window.frame.minX - pointer.x, height: window.frame.maxY - pointer.y)
                hasMoved = false
                NSCursor.closedHand.set()
            }

            override func mouseDragged(with event: NSEvent) {
                guard let grip else { return }
                hasMoved = true
                let pointer = NSEvent.mouseLocation
                CommandBarService.shared.dragPanel(
                    toTopLeft: CGPoint(x: pointer.x + grip.width, y: pointer.y + grip.height))
            }

            override func mouseUp(with event: NSEvent) {
                guard grip != nil else { return }
                grip = nil
                NSCursor.openHand.set()
                // A plain click on the mark is no choice of a place.
                if hasMoved { CommandBarService.shared.finishPanelDrag() }
            }
        }
    }

    /// One edge or lower corner of the bar, dragged to resize it. A
    /// double-click brings the size it ships with back.
    private struct ResizeEdge: NSViewRepresentable {
        /// -1 for the left edge, 1 for the right one, 0 for neither.
        let side: CGFloat
        let vertical: Bool

        func makeNSView(context: Context) -> EdgeView { EdgeView() }
        func updateNSView(_ view: EdgeView, context: Context) {
            view.side = side
            view.vertical = vertical
            view.window?.invalidateCursorRects(for: view)
        }

        final class EdgeView: NSView {
            var side: CGFloat = 0
            var vertical = false
            private var start: CGPoint?
            private var hasMoved = false

            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

            private var cursor: NSCursor {
                if #available(macOS 15.0, *) {
                    let position: NSCursor.FrameResizePosition = vertical
                        ? (side < 0 ? .bottomLeft : side > 0 ? .bottomRight : .bottom)
                        : (side < 0 ? .left : .right)
                    return .frameResize(position: position, directions: .all)
                }
                return side == 0 ? .resizeUpDown : .resizeLeftRight
            }

            override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

            override func mouseDown(with event: NSEvent) {
                if event.clickCount == 2 {
                    start = nil
                    CommandBarService.shared.resetPanelSize()
                    return
                }
                start = NSEvent.mouseLocation
                hasMoved = false
                CommandBarService.shared.beginPanelResize()
            }

            override func mouseDragged(with event: NSEvent) {
                guard let start else { return }
                hasMoved = true
                let pointer = NSEvent.mouseLocation
                CommandBarService.shared.resizePanel(
                    side: side, vertical: vertical,
                    translation: CGSize(width: pointer.x - start.x, height: pointer.y - start.y))
            }

            override func mouseUp(with event: NSEvent) {
                guard start != nil else { return }
                start = nil
                CommandBarService.shared.finishPanelResize(side: hasMoved ? side : 0,
                                                           vertical: hasMoved && vertical)
            }
        }
    }

    /// Thin strips along the sides and the lower edge, thinner than the
    /// content's own insets so they never take a click from a row.
    @ViewBuilder private var resizeEdges: some View {
        if shownAs == .window {
            let thickness: CGFloat = 6
            let corner: CGFloat = 16
            let tall = service.canResizeHeight
            ZStack {
                HStack(spacing: 0) {
                    ResizeEdge(side: -1, vertical: false).frame(width: thickness)
                    Spacer(minLength: 0)
                    ResizeEdge(side: 1, vertical: false).frame(width: thickness)
                }
                .padding(.bottom, tall ? corner : 0)
                if tall {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom, spacing: 0) {
                            ResizeEdge(side: -1, vertical: true).frame(width: corner, height: corner)
                            ResizeEdge(side: 0, vertical: true).frame(height: thickness)
                            ResizeEdge(side: 1, vertical: true).frame(width: corner, height: corner)
                        }
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var markTint: Color {
        colorScheme == .light ? Color(white: 0.03) : .white
    }

    private var text: CommandBarFeatureStrings { FeatureStrings.commandBar(l10n.language) }

    private var shownAs: CommandBarPresentation { presentation ?? service.presentation }

    /// The bar's own window can be resized; in the island and below it the
    /// bar keeps the size the island was measured for.
    private var panelWidth: CGFloat { shownAs == .window ? service.panelWidth : Self.width }
    private var customListHeight: CGFloat? { shownAs == .window ? service.panelListHeight : nil }
    private var listCeiling: CGFloat { customListHeight ?? Self.listCeiling }

    /// Liquid Glass is the window's alone: the island draws its own surface.
    private var isGlass: Bool {
        shownAs == .window && HUDBackdrop.drawsLiquidGlass(
            enabled: CommandBarLook.resolved(raw: lookRaw).wantsGlass(appUsesGlass: appUsesGlass),
            reduceTransparency: reduceTransparency)
    }

    /// Rows sit eight points inside the glass, so their corners run parallel
    /// to its own.
    private var rowRadius: CGFloat { isGlass ? CommandBarGlass.cardRadius - 8 : 10 }

    /// The small labels need more ink over glass than over a solid plate.
    private var hintStyle: AnyShapeStyle { isGlass ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary) }

    /// Out of the island the bar is the island's: black, or the open island's
    /// own surface, and dark like it.
    @ViewBuilder private var backdrop: some View {
        switch shownAs {
        case .window: HUDBackdrop(cornerRadius: 22, contrast: .high, glass: false)
        case .droplet: RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black)
        case .island: Color.clear
        }
    }

    /// The line between the field and what is under it. On glass the two are
    /// separate pieces and the gap between them says the same.
    @ViewBuilder private var fieldDivider: some View {
        if !isGlass { Divider() }
    }

    @ViewBuilder private var fieldPart: some View {
        searchBar
        if let warning = service.uninstallWarning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 17)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder private var contentPart: some View {
        switch service.mode {
        case .search:
            if showsCategoryChips {
                fieldDivider
                categoryChipsRow
            }
            if service.rows.isEmpty {
                // A category with nothing in it needs the same way out a
                // fruitless search gets, or the panel is a room with no
                // door in it.
                if !trimmedQuery.isEmpty || service.activeCategory != nil {
                    fieldDivider
                    emptyState
                }
            } else {
                if !showsCategoryChips { fieldDivider }
                resultsList
            }
        case .argument(let entryID):
            fieldDivider
            argumentCard(entryID: entryID)
        case .confirm(let entryID):
            fieldDivider
            confirmCard(entryID: entryID)
        case .uninstallReview:
            fieldDivider
            uninstallReviewCard
            UninstallerHomebrewLastLog(compact: true)
        case .uninstallHomebrewConfirm:
            fieldDivider
            uninstallHomebrewConfirmCard
        case .actions:
            fieldDivider
            actionsList
        case .naming(let entryID):
            fieldDivider
            namingCard(entryID: entryID)
        case .capturingShortcut(let entryID):
            fieldDivider
            shortcutCard(entryID: entryID)
        }
        // A footer under a bare field reads as a second row of chrome on
        // something meant to be one strip.
        if !service.isCompactHome {
            if isGlass {
                Divider().opacity(0.6).padding(.horizontal, 16)
            } else {
                Divider()
            }
            footer
        }
    }

    @ViewBuilder private var surface: some View {
        if isGlass {
            VStack(spacing: CommandBarGlass.gap) {
                VStack(spacing: 0) { fieldPart }
                    .modifier(CommandBarGlass(cornerRadius: CommandBarGlass.fieldRadius))
                // The compact bar at rest is the field alone, with no second
                // piece hanging empty below it.
                if !service.isCompactHome || service.mode != .search {
                    VStack(spacing: 0) { contentPart }
                        .modifier(CommandBarGlass(cornerRadius: CommandBarGlass.cardRadius))
                }
            }
            .frame(width: panelWidth)
        } else {
            VStack(spacing: 0) {
                fieldPart
                contentPart
            }
            .frame(width: panelWidth)
            .environment(\.colorScheme, shownAs == .window ? colorScheme : .dark)
            .background(backdrop)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    var body: some View {
        surface
        .overlay { resizeEdges }
        .onAppear {
            focusSearch()
            service.barDidAppear()
        }
        .onChange(of: service.presentationID) { _, _ in focusSearch() }
        .onChange(of: service.mode) { _, _ in focusSearch() }
        // Typing as the drop still falls hurries it, so the bar shows what
        // is being typed right away.
        .onChange(of: service.query) { _, query in
            if !query.isEmpty, service.presentation == .droplet { CommandBarDroplet.shared.hurry() }
        }
    }

    /// Only the copy on screen asks for the keyboard: a hidden copy taking it
    /// would hand its own empty text back to the search.
    private var isShown: Bool {
        presentation == .island ? service.presentation == .island : service.presentation != .island
    }

    private func focusSearch() {
        DispatchQueue.main.async { if isShown { searchFocused = true } }
    }

    // MARK: - Field

    private var searchBar: some View {
        HStack(spacing: 10) {
            // The mark leads the field, the same face the quick panel and the
            // radial menu wear; modes speak through the chip and the cards.
            // Both axes are pinned: the panel re-fits on every keystroke and
            // a mark left to follow the proposed height shrinks or vanishes
            // mid-layout. It is also the handle that carries the bar to
            // wherever the hand wants it; a double-click brings it home.
            if shownAs == .window {
                BrandMark(width: 22, tint: markTint)
                    .opacity(0.85)
                    .frame(width: 22, height: 22)
                    .allowsHitTesting(false)
                    .overlay(
                        DragHandle()
                            .help(text.dragHint)
                    )
            } else {
                // Out of the island, the companion is the bar's face, and the
                // bar stays where the island put it.
                CommandBarMascot(service: service)
                    .frame(width: 22, height: 22)
            }
            if case .naming(let entryID) = service.mode,
               let entry = service.entry(withID: entryID) {
                Text(entry.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
            }
            if case .argument(let entryID) = service.mode,
               let entry = service.entry(withID: entryID) {
                Text(entry.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
            }
            TextField(fieldPlaceholder, text: $service.query)
                .textFieldStyle(.plain)
                .font(.system(size: isGlass ? 18 : 16))
                .focused($searchFocused)
                .disableAutocorrection(true)
                .accessibilityLabel(text.pageTitle)
            if service.isCompactHome { compactHints }
            if !service.query.isEmpty {
                Button {
                    service.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, isGlass ? 18 : 16)
        .padding(.vertical, isGlass ? 15 : 14)
    }

    /// The collapsed bar has no footer, so the keys that still work (↓ to
    /// peek, Esc to close) say so inline instead, in the footer's own glyphs.
    private var compactHints: some View {
        HStack(spacing: 4) {
            Text("↓")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
            Text(text.suggestionsLabel)
                .font(.system(size: 9))
            Text("Esc")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.leading, 4)
        }
        .foregroundStyle(.tertiary)
        .lineLimit(1)
        .fixedSize()
    }

    /// Everything that can be done to the selected row, in the same list
    /// shape as the results so there is nothing new to learn.
    private var actionsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text.actionsTitle.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 2)
            VStack(spacing: 1) {
                ForEach(Array(service.actionRows.enumerated()), id: \.element.id) { index, action in
                    Button {
                        service.runAction(action)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.symbolName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(action.isDestructive
                                                 ? Color.red : Color.primary.opacity(0.85))
                                .frame(width: 30, height: 30)
                            Text(action.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(action.isDestructive ? Color.red : Color.primary)
                            Spacer(minLength: 12)
                            Image(systemName: "return")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .opacity(index == service.actionIndex ? 1 : 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .contentShape(RoundedRectangle(cornerRadius: rowRadius, style: .continuous))
                        .modifier(CommandBarSelection(isSelected: index == service.actionIndex,
                                                      tint: action.isDestructive ? .red : .accentColor,
                                                      cornerRadius: rowRadius, isGlass: isGlass))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    /// Naming a row: the field becomes the name, and says so when the name is
    /// already taken instead of quietly stealing it.
    private func namingCard(entryID: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let entry = service.entry(withID: entryID) {
                HStack(spacing: 10) {
                    iconView(entry)
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 17)
                .padding(.top, 12)
            }
            Text(service.aliasWarning ?? text.argumentHint)
                .font(.system(size: 10.5))
                .foregroundStyle(service.aliasWarning == nil
                                 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.orange))
                .padding(.horizontal, 17)
                .padding(.bottom, 12)
        }
    }

    /// Listening for the combination one row should answer to. The card says
    /// so plainly, because a field that silently swallows every key is the
    /// most confusing thing a panel can do.
    private func shortcutCard(entryID: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let entry = service.entry(withID: entryID) {
                HStack(spacing: 10) {
                    iconView(entry)
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if let existing = service.rowShortcut(for: entry) {
                        Text(existing.displayString)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                }
                .padding(.horizontal, 17)
                .padding(.top, 12)
            }
            Text(service.aliasWarning ?? text.shortcutCaptureHint)
                .font(.system(size: 10.5))
                .foregroundStyle(service.aliasWarning == nil
                                 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.orange))
                .padding(.horizontal, 17)
                .padding(.bottom, 12)
        }
    }

    private var fieldPlaceholder: String {
        if case .argument(let entryID) = service.mode,
           let range = service.entry(withID: entryID)?.numericRange {
            return String(format: text.argumentRangeFormat, range.lowerBound, range.upperBound)
        }
        if case .naming = service.mode { return text.aliasPlaceholder }
        return text.searchPlaceholder
    }

    // MARK: - Results

    private var trimmedQuery: String {
        service.query.trimmingCharacters(in: .whitespaces)
    }

    /// The chips stay up while a category is on, typing or not: a filter the
    /// person cannot see is a filter they will blame the bar for.
    private var showsCategoryChips: Bool {
        !service.categoryChips.isEmpty
            && (service.isShowingSuggestions || service.activeCategory != nil)
    }

    /// The categories, one tap deep: the same drill-in the launchers people
    /// know. "All" is home; Esc always walks back to it.
    private var categoryChipsRow: some View {
        ScrollViewReader { chips in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    categoryChip(nil, label: text.categoryAll)
                        .id(Self.homeChipID)
                    ForEach(service.categoryChips, id: \.self) { source in
                        categoryChip(source, label: service.categoryTitle(source))
                            .id(source.rawValue)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
            .onChange(of: service.activeCategory) { _, category in
                // The arrow keys can walk past the edge of the row.
                withAnimation(.easeOut(duration: 0.12)) {
                    chips.scrollTo(category?.rawValue ?? Self.homeChipID)
                }
            }
        }
    }

    private var resultsList: some View {
        let isEmojiGrid = service.isEmojiGridOpen || service.isEmojiResultSet
        let hasPermissionHint = isEmojiGrid && service.rows.contains { needsPermission(for: $0) }
        let tile = CommandBarEmojiTileSize.resolved(raw: emojiTileSizeRaw)
        let gridHeaderHeight: CGFloat = hasPermissionHint ? 24 : 0
        // Glyph box + caption + stack spacing + the tile's vertical inset.
        let tileHeight = tile.glyphSize + 8 + 26 + 3 + 12
        let fullWidthColumns = CommandBarEmojiTileSize.columns(
            availableWidth: panelWidth, tileSize: tile)
        let fullWidthGridHeight = CommandBarEmojiTileSize.contentHeight(
            itemCount: service.rows.count, columns: fullWidthColumns, tileHeight: tileHeight,
            headerHeight: gridHeaderHeight)
        // A legacy scroller reserves space in the viewport. Count columns from
        // the width it leaves, but only when the grid actually needs scrolling.
        let hasLegacyScroller = NSScroller.preferredScrollerStyle == .legacy
            && fullWidthGridHeight > listCeiling
        let scrollerWidth = hasLegacyScroller
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let gridAvailableWidth = panelWidth - scrollerWidth
        let gridColumns = CommandBarEmojiTileSize.columns(
            availableWidth: gridAvailableWidth, tileSize: tile)
        let gridHeight = CommandBarEmojiTileSize.contentHeight(
            itemCount: service.rows.count, columns: gridColumns, tileHeight: tileHeight,
            headerHeight: gridHeaderHeight)

        return VStack(alignment: .leading, spacing: 0) {
            if service.isShowingSuggestions, service.activeCategory == nil {
                // A list of commands never says the bar can add up, convert or
                // reach into another app's menus. Examples do, and clicking
                // one fills the field so it can be tried on the spot.
                HStack(spacing: 5) {
                    Text(text.tryTheseLabel)
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(hintStyle)
                    ForEach(CommandBarView.examples(text), id: \.self) { example in
                        Button {
                            service.query = example
                        } label: {
                            Text(example)
                                .font(.system(size: 10, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
            ScrollViewReader { proxy in
                let scroll = ScrollView(showsIndicators: isEmojiGrid
                                        ? gridHeight > listCeiling
                                        : service.rows.count > 14) {
                    if isEmojiGrid {
                        VStack(spacing: 0) {
                            if hasPermissionHint {
                                Label(text.needsPermissionHint,
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.orange)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .frame(height: gridHeaderHeight)
                            }
                            emojiGrid(tile: tile, columns: gridColumns)
                        }
                    } else {
                        rowsList
                    }
                }
                Group {
                    if isEmojiGrid {
                        scroll.frame(height: customListHeight ?? min(gridHeight, listCeiling))
                    } else if let customListHeight {
                        // A height the person chose holds whatever is found,
                        // so the lower edge stays where it was put.
                        scroll.frame(height: customListHeight)
                    } else {
                        // Preserve the row list's existing ideal-height and
                        // lazy-loading behavior.
                        scroll
                            .frame(maxHeight: listCeiling)
                            .fixedSize(horizontal: false, vertical: service.rows.count <= 14)
                            .frame(minHeight: service.rows.count > 14 ? listCeiling : nil)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if shownAs == .window { service.visibleListHeight = height }
                }
                .onChange(of: service.selectedIndex) { _, index in
                    guard service.rows.indices.contains(index) else { return }
                    proxy.scrollTo(service.rows[index].id)
                }
            }
        }
    }

    /// The emoji category as tiles instead of rows: the glyph up front, its
    /// name under it, the way the launchers people already use lay emoji out.
    /// The grid stands for the whole emoji category, browsed empty-handed or
    /// narrowed by what is typed, and for a search whose whole result set the
    /// emoji catalog produced. A mixed result set falls back to the rows,
    /// where the matched letters can be shown.
    private func emojiGrid(tile: CommandBarEmojiTileSize, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile.tileSize), spacing: 6),
                                 count: columns),
                  spacing: 8) {
            ForEach(Array(service.rows.enumerated()), id: \.element.id) { index, entry in
                emojiTile(entry, index: index, tile: tile)
                    .id(entry.id)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Reported for the arrow keys to walk the geometry the eyes see.
        // Cleared when the list takes the space back, so Left and Right go
        // back to walking the chips. A tile size picked in Settings re-lays
        // the standing grid, and the walk has to follow the fresh geometry.
        .onAppear { service.emojiGridColumns = columns }
        .onChange(of: columns) { _, freshColumns in
            service.emojiGridColumns = freshColumns
        }
        .onDisappear { service.emojiGridColumns = 0 }
    }

    private func needsPermission(for entry: CommandBarEntry) -> Bool {
        if case .needsPermission = entry.trouble { return true }
        return false
    }

    /// One tile of the emoji grid. The glyph reads from the title's head, the
    /// caption from the name the row answers to — the title is written
    /// "😀  grinning face", so the glyph is the first token by contract of the
    /// catalog that builds it.
    private func emojiTile(_ entry: CommandBarEntry, index: Int, tile: CommandBarEmojiTileSize) -> some View {
        let parts = entry.title.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        // A title of one token has no glyph to speak of: the word itself is
        // the caption, and putting it where the glyph goes would draw it the
        // size of an emoji. Only the catalog's own "😀  name" shape is a tile.
        let glyph = parts.count > 1 ? String(parts[0]) : ""
        let name = entry.matchTitle ?? (parts.count > 1
            ? parts.dropFirst().joined(separator: " ")
            : parts.first.map(String.init) ?? "")
        let needsPermission = needsPermission(for: entry)
        let isSelected = index == service.selectedIndex
        return Button {
            service.run(entry, fromClick: true)
        } label: {
            VStack(spacing: 3) {
                Text(glyph)
                    .font(.system(size: tile.glyphSize))
                    .frame(height: tile.glyphSize + 8)
                // Two whole lines for every tile, whatever the name's length:
                // "fox" and "smiling face with open mouth" get the same box,
                // so a row of tiles stays as tall as its neighbors and the
                // grid reads as one plate instead of a ragged rug.
                Text(name)
                    .font(.system(size: 10))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(needsPermission ? Color.orange : Color.secondary)
                    .frame(height: 26, alignment: .top)
            }
            .frame(width: tile.tileSize)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(isSelected ? 0.5 : 0), lineWidth: 1)
            )
            // The numbers ⌘1…⌘9 and the combination the person gave this emoji
            // are taught on the list's rows, and the grid keeps both: a tile is
            // the same row, only drawn wider. The number wins while Command is
            // held, exactly as it does in the list.
            .overlay(alignment: .topTrailing) {
                if let hint = CommandBarEmojiTileHint.text(
                    index: index, commandIsHeld: service.commandIsHeld,
                    shortcut: service.rowShortcut(for: entry)?.displayString) {
                    Text(hint)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .padding(3)
                }
            }
        }
        .buttonStyle(.plain)
        .help(needsPermission ? "\(entry.title), \(text.needsPermissionHint)" : entry.title)
        .onHover { hovering in
            if hovering { service.selectFromHover(index) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var rowsList: some View {
        LazyVStack(spacing: 1) {
            ForEach(Array(service.rows.enumerated()), id: \.element.id) { index, entry in
                // Every heading lives in the list, directly above
                // the rows it names.
                if let heading = service.sectionTitles[index] {
                    sectionHeader(heading)
                }
                row(entry, index: index)
                    .id(entry.id)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }

    private func categoryChip(_ source: CommandBarSource?, label: String) -> some View {
        let isActive = service.activeCategory == source
        return Button {
            service.setCategory(source)
        } label: {
            HStack(spacing: 3) {
                if let source {
                    Image(systemName: source.symbolName)
                        .font(.system(size: 8.5, weight: .semibold))
                }
                Text(label)
                    .font(.system(size: 10, weight: isActive ? .semibold : .regular))
            }
            // Tinted, never filled: white on a pale accent (yellow, orange in
            // light appearance) leaves the label invisible, and every other
            // selected surface in the panel is already accent at low opacity.
            .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(isActive
                                       ? Color.accentColor.opacity(0.18)
                                       : Color.primary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(isActive ? 0.45 : 0),
                                            lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(hintStyle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 3)
    }

    private func row(_ entry: CommandBarEntry, index: Int) -> some View {
        let isSelected = index == service.selectedIndex
        return Button {
            // By identity, not by position: a background load can rebuild the
            // list between the click and this call.
            service.run(entry, fromClick: true)
        } label: {
            HStack(spacing: 10) {
                iconView(entry)
                VStack(alignment: .leading, spacing: 1.5) {
                    titleView(entry)
                    subtitleView(entry)
                }
                Spacer(minLength: 12)
                if service.commandIsHeld, index < 9 {
                    // Holding Command turns the list into nine numbered rows.
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.accentColor.opacity(0.12))
                        )
                } else if let value = entry.answerValue {
                    Text(value)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.accentColor)
                        .monospacedDigit()
                } else if let shortcut = service.rowShortcut(for: entry)?.displayString
                            ?? entry.shortcut?.displayString ?? entry.menuShortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                Image(systemName: "return")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    // Always laid out, only drawn on the selected row: without
                    // the reserved width every row shifted as the selection
                    // moved.
                    .opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, entry.isAnswer ? 9 : 7)
            .contentShape(RoundedRectangle(cornerRadius: rowRadius, style: .continuous))
            .modifier(CommandBarSelection(isSelected: isSelected, tint: .accentColor,
                                          cornerRadius: rowRadius, isGlass: isGlass))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { service.selectFromHover(index) }
        }
        .modifier(FileRowDragModifier(path: Self.draggableFilePath(of: entry)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(entry))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Only rows Spotlight found are real files someone may want to carry
    /// elsewhere; apps, commands and the rest have nothing to drag out.
    private static func draggableFilePath(of entry: CommandBarEntry) -> String? {
        guard entry.id.hasPrefix("file."), let path = entry.revealPath else { return nil }
        return path
    }

    /// Everything the eye gets from a row, said in words: the name, where it
    /// lives, its value or shortcut, and the states that are only a colour.
    private func accessibilityLabel(_ entry: CommandBarEntry) -> String {
        var parts = [entry.title, entry.subtitle]
        if let value = entry.answerValue { parts.append(value) }
        if let shortcut = service.rowShortcut(for: entry)?.displayString
            ?? entry.shortcut?.displayString ?? entry.menuShortcut { parts.append(shortcut) }
        if entry.isActive { parts.append(text.stateOn) }
        if service.isPinned(entry) { parts.append(text.pinnedTitle) }
        switch entry.trouble {
        case .needsSetup(let feature, _): parts.append(String(format: text.needsSetupFormat, feature))
        case .needsPermission: parts.append(text.needsPermissionHint)
        case .warning(let message): parts.append(message)
        case nil: break
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The title with the letters that actually matched in accent, so the row
    /// shows why it is here. The calculator's result gets the loud treatment.
    @ViewBuilder
    private func titleView(_ entry: CommandBarEntry) -> some View {
        if entry.isAnswer {
            let font = Font.system(size: 17, weight: .semibold, design: .rounded)
            Text(entry.title)
                // Tabular digits keep a sum steady while typing; in a color
                // value they leave gaps between letters and digits.
                .font(entry.isColor ? font : font.monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
        } else {
            let offsets = service.highlightOffsets(for: entry)
            if offsets.isEmpty {
                Text(entry.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(entry.title)
            } else {
                Text(highlighted(entry.title, offsets: offsets))
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func highlighted(_ title: String, offsets: Set<Int>) -> AttributedString {
        var result = AttributedString()
        for (index, character) in title.enumerated() {
            var piece = AttributedString(String(character))
            if offsets.contains(index) {
                piece.foregroundColor = Color.accentColor
                piece.font = .system(size: 13, weight: .bold)
            } else {
                piece.foregroundColor = .primary
            }
            result.append(piece)
        }
        return result
    }

    @ViewBuilder
    private func subtitleView(_ entry: CommandBarEntry) -> some View {
        switch entry.trouble {
        case .needsSetup(let featureTitle, _):
            Text(String(format: text.needsSetupFormat, featureTitle))
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .lineLimit(1)
        case .needsPermission:
            Text(text.needsPermissionHint)
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .lineLimit(1)
        case .warning(let message):
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .lineLimit(2)
        case nil:
            // A row under a heading that already names its area carries no
            // caption at all, which makes the browse list read as one column
            // of names instead of a wall of repetition.
            if !entry.subtitle.isEmpty {
                Text(entry.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func iconView(_ entry: CommandBarEntry) -> some View {
        ZStack(alignment: .topTrailing) {
            // An app or file icon already has its own shape and padding, so a
            // plate behind it reads as a second frame; only glyphs get one.
            if entry.usesPlateIcon {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(entry.isActive ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                    .frame(width: 30, height: 30)
                    .overlay(iconContent(entry))
            } else {
                iconContent(entry)
                    .frame(width: 30, height: 30)
            }
            if entry.isActive {
                let statusColor: Color = if case .warning = entry.trouble { .orange } else { .green }
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                    // A ring keeps the dot legible on top of a colorful icon.
                    .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.2))
                    .offset(x: 2.5, y: -2.5)
            }
        }
    }

    @ViewBuilder
    private func iconContent(_ entry: CommandBarEntry) -> some View {
        switch entry.icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(entry.isActive ? Color.accentColor : Color.primary.opacity(0.85))
        case .appIcon(let path):
            Image(nsImage: CommandBarIconCache.icon(forPath: path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
        case .clipboardImage(let name):
            ClipboardThumbnailImage(source: .stored(name: name), contentMode: .fill)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        case .filePath(let path):
            Image(nsImage: CommandBarIconCache.icon(forPath: path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
        case .color(let color):
            ColorSwatch(color: color, size: 22)
        }
    }

    // MARK: - Empty, argument and confirm states

    /// A kind asked for by its alias, before there is anything to look for.
    private func sourcePrompt(_ source: CommandBarSource) -> some View {
        VStack(spacing: 8) {
            Image(systemName: source.symbolName)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(height: 26)
            Text(service.categoryTitle(source))
                .font(.system(size: 12, weight: .medium))
            Text(text.linkSearchHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var emptyState: some View {
        if let source = service.sourceAwaitingText {
            sourcePrompt(source)
        } else {
            noResults
        }
    }

    private var noResults: some View {
        VStack(spacing: 9) {
            BrandMark(width: 26, tint: markTint)
                .opacity(0.3)
                .frame(width: 26, height: 26)
                .padding(.bottom, 2)
            Text(text.noResultsTitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Button {
                service.goHome()
            } label: {
                Text(text.noResultsAction)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func argumentCard(entryID: String) -> some View {
        VStack(spacing: 4) {
            if let entry = service.entry(withID: entryID) {
                HStack(spacing: 10) {
                    iconView(entry)
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 17)
                .padding(.top, 12)
            }
            Text(text.argumentHint)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 17)
                .padding(.bottom, 12)
        }
    }

    private func confirmCard(entryID: String) -> some View {
        VStack(spacing: 6) {
            if let entry = service.entry(withID: entryID) {
                HStack(spacing: 10) {
                    iconView(entry)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(entry.confirmationPrompt ?? entry.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(text.confirmHint)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    // Someone who opened the bar with the mouse has to be able
                    // to finish with the mouse.
                    Button(l10n.s.uninstallerCancel) { service.stepBack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(text.confirmButton) {
                        service.runSelected()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.red.opacity(0.09))
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Uninstall review

    /// The full leftover-files checklist, in place for `.uninstallReview` -
    /// the same categories, sizes and per-item toggles `UninstallerView`
    /// shows in Settings, just inline in the bar. Homebrew-managed apps are
    /// handled here too, not handed off to Settings: `.uninstallHomebrewConfirm`
    /// guards the extra confirmation `brew uninstall` needs, and
    /// the Homebrew card renders its live progress inline.
    @ViewBuilder
    private var uninstallReviewCard: some View {
        switch uninstaller.phase {
        case .empty:
            VStack(spacing: 12) {
                Text(l10n.s.uninstallerSelectionUnavailable)
                    .foregroundStyle(.secondary)
                Button(l10n.s.uninstallerCancel) { service.stepBack() }
            }
            .padding(20)
        case .scanning:
            uninstallReviewBusy(l10n.s.uninstallerScanning)
        case .results:
            uninstallReviewChecklist
        case .removing:
            uninstallReviewBusy(l10n.s.uninstallerRemoving)
        case let .done(freed, failed):
            uninstallReviewDone(freed: freed, failed: failed)
        }
    }

    private func uninstallReviewBusy(_ message: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if let target = uninstaller.target {
                HStack(spacing: 7) {
                    Image(nsImage: target.icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                    Text(target.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private var uninstallReviewChecklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            uninstallReviewHeader
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(AppUninstaller.Category.allCases, id: \.self) { category in
                        let group = uninstaller.items.filter { $0.category == category }
                        if !group.isEmpty {
                            uninstallCategoryGroup(group, category: category)
                        }
                    }
                }
                .padding(.horizontal, 17)
            }
            .frame(maxHeight: listCeiling - 90)
            Divider().padding(.horizontal, 17)
            uninstallHomebrewStatus
            uninstallReviewFooter
        }
        .padding(.vertical, 12)
    }

    /// Live progress for a Homebrew-managed app's removal, shown inline once
    /// confirmed - the same view the menu panel already shows in its own
    /// small floating window, so nothing here is rebuilt from scratch.
    @ViewBuilder
    private var uninstallHomebrewStatus: some View {
        if uninstaller.homebrewCheckFailed {
            UninstallerHomebrewFailureNote(onRetry: uninstaller.retryHomebrewCheck)
                .padding(.horizontal, 17)
        } else if let package = uninstaller.selectedHomebrewPackage {
            if let status = homebrew.operationStatus,
               status.action == .uninstall,
               status.package?.id == package.id {
                HomebrewOperationOutputView(homebrew: homebrew, output: .status(status), compact: true)
                    .padding(.horizontal, 17)
                if let tap = homebrew.untrustedTap {
                    HomebrewTrustCard(tap: tap, compact: true)
                        .padding(.horizontal, 17)
                }
                if let error = homebrew.errorMessage, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 17)
                }
            } else {
                Label(String(format: l10n.s.uninstallerHomebrewPackageFormat, package.displayName),
                      systemImage: "shippingbox")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 17)
            }
            Divider().padding(.horizontal, 17)
        }
    }

    private var uninstallReviewHeader: some View {
        HStack(spacing: 9) {
            if let target = uninstaller.target {
                Image(nsImage: target.icon)
                    .resizable()
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(target.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(target.bundleID ?? target.url.path)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Self.uninstallByteString(uninstaller.totalSize))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(l10n.s.uninstallerFoundTitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 17)
    }

    private func uninstallCategoryGroup(_ group: [AppUninstaller.Leftover],
                                        category: AppUninstaller.Category) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(uninstallCategoryLabel(category).uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
            ForEach(group) { item in
                uninstallReviewRow(item)
            }
        }
    }

    private func uninstallReviewRow(_ item: AppUninstaller.Leftover) -> some View {
        HStack(spacing: 7) {
            Toggle(item.name, isOn: uninstallIncludeBinding(item))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .focusable(interactions: .edit)
                .onKeyPress(.space) {
                    let included = uninstaller.items.first(where: { $0.id == item.id })?.include ?? false
                    uninstaller.setInclude(!included, for: item.id)
                    return .handled
                }
                .disabled(uninstaller.isRemoving)
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 5) {
                    if item.confidence == .related {
                        Label(l10n.s.cleanerOptionalSection, systemImage: "questionmark.circle")
                            .foregroundStyle(.orange)
                    }
                    Text(item.url.deletingLastPathComponent().path
                            .replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                .font(.system(size: 9.5))
            }
            Spacer(minLength: 0)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.plain)
            .help(l10n.s.cleanerRevealInFinder)
            .accessibilityLabel(l10n.s.cleanerRevealInFinder)
            Text(Self.uninstallByteString(item.size))
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 22)
    }

    private var uninstallReviewFooter: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: l10n.s.uninstallerSelectedFormat,
                            uninstaller.items.filter(\.include).count, uninstaller.items.count))
                    .font(.system(size: 11, weight: .medium))
                Text(Self.uninstallByteString(uninstaller.selectedSize))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(l10n.s.uninstallerCancel) { service.stepBack() }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button {
                service.runSelected()
            } label: {
                Label(uninstaller.selectedHomebrewPackage == nil
                      ? l10n.s.uninstallerRemove : l10n.s.homebrewUninstall,
                      systemImage: "trash")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(.red)
            .disabled(!uninstaller.canRemoveSelected
                      || (uninstaller.selectedHomebrewPackage != nil && homebrew.isBusy))
        }
        .padding(.horizontal, 17)
    }

    private func uninstallReviewDone(freed: Int64, failed: [AppUninstaller.Leftover]) -> some View {
        VStack(spacing: 9) {
            Image(systemName: UninstallerSupport.doneSymbol(hasLeftovers: !failed.isEmpty))
                .font(.system(size: 28))
                .foregroundStyle(failed.isEmpty ? .green : .orange)
            Text(l10n.s.uninstallerDoneTitle)
                .font(.system(size: 13, weight: .bold))
            Text(String(format: l10n.s.uninstallerFreedFormat, Self.uninstallByteString(freed)))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if !failed.isEmpty {
                UninstallFailureNote(items: failed, compact: true)
                    .padding(.horizontal, 17)
            }
            Button(l10n.s.uninstallerAnother) { service.runSelected() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private func uninstallIncludeBinding(_ item: AppUninstaller.Leftover) -> Binding<Bool> {
        Binding(
            get: { uninstaller.items.first(where: { $0.id == item.id })?.include ?? false },
            set: { uninstaller.setInclude($0, for: item.id) }
        )
    }

    private func uninstallCategoryLabel(_ category: AppUninstaller.Category) -> String {
        switch category {
        case .app: return l10n.s.uninstallerCatApp
        case .support: return l10n.s.uninstallerCatSupport
        case .caches: return l10n.s.uninstallerCatCaches
        case .preferences: return l10n.s.uninstallerCatPreferences
        case .containers: return l10n.s.uninstallerCatContainers
        case .logs: return l10n.s.uninstallerCatLogs
        case .state: return l10n.s.uninstallerCatState
        case .other: return l10n.s.uninstallerCatOther
        }
    }

    private static func uninstallByteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Guards a Homebrew-managed app's removal, the same extra step the
    /// Settings page and menu panel already ask for before running `brew
    /// uninstall` - styled like `confirmCard` since it is the same kind of
    /// destructive guard, just reached from the checklist instead of a row.
    private var uninstallHomebrewConfirmCard: some View {
        VStack(spacing: 6) {
            if let target = uninstaller.target, let package = uninstaller.selectedHomebrewPackage {
                HStack(spacing: 10) {
                    Image(nsImage: target.icon)
                        .resizable()
                        .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(l10n.s.homebrewConfirmUninstallTitle)
                            .font(.system(size: 13, weight: .semibold))
                        Text(String(format: l10n.s.homebrewConfirmUninstallBodyFormat, package.displayName))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(l10n.s.uninstallerCancel) { service.stepBack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(l10n.s.homebrewUninstall) { service.runSelected() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(.red)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.red.opacity(0.09))
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 5) {
            Image(systemName: "keyboard")
                .font(.system(size: 8.5))
                .foregroundStyle(hintStyle)
            Text(GlobalShortcut.saved(for: DefaultsKey.commandBarShortcut,
                                      fallback: .commandBarDefault).displayString)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(hintStyle)
            Spacer()
            if service.canOpenActions {
                Text("⌘K")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(hintStyle)
                Text(text.actionsHint)
                    .font(.system(size: 9))
                    .foregroundStyle(hintStyle)
                    .padding(.trailing, 4)
            }
            Text(service.isShowingSuggestions && !service.categoryChips.isEmpty ? "⌃P ⌃N ↑↓ ←→" : "⌃P ⌃N ↑↓")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(hintStyle)
            if service.selectedEntry?.reusableExpression != nil {
                Text("⇥")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(hintStyle)
                Text(text.reuseHint)
                    .font(.system(size: 9))
                    .foregroundStyle(hintStyle)
            }
            Image(systemName: "return")
                .font(.system(size: 8))
                .foregroundStyle(hintStyle)
            Text("Esc")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(hintStyle)
        }
        .padding(.horizontal, isGlass ? 18 : 16)
        .padding(.vertical, isGlass ? 9 : 8)
    }
}

/// The row the keyboard stands on.
private struct CommandBarSelection: ViewModifier {
    let isSelected: Bool
    let tint: Color
    let cornerRadius: CGFloat
    let isGlass: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    func body(content: Content) -> some View {
        if isGlass {
            // Lit from above like the glass it lies in, with no hard outline.
            content.background {
                if isSelected {
                    shape
                        .fill(LinearGradient(colors: [tint.opacity(0.34), tint.opacity(0.22)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(shape.strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.04)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.8))
                }
            }
        } else {
            content
                .background(shape.fill(isSelected ? tint.opacity(tint == .red ? 0.12 : 0.14) : .clear))
                // The fill alone drowns on the island's solid black, so the
                // selected row also carries the outline the active category
                // chip wears.
                .overlay(shape.strokeBorder(tint.opacity(isSelected ? 0.45 : 0), lineWidth: 1))
        }
    }
}

/// App and file icons resolved once and kept; NSWorkspace re-reads them from
/// disk on every call otherwise, once per row per render.
///
/// What it keeps is a small bitmap, not what the system hands over: a real
/// app icon carries every representation up to 1024 points, and a few hundred
/// of those held at full size would cost more memory than the rest of the app
/// put together. The rows draw at 28 points, so 64 pixels is already more
/// than any display needs.
enum CommandBarIconCache {
    private static let side: CGFloat = 64

    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        // NSCache alone only sheds under system memory pressure, which is too
        // late; the cost ceiling keeps the whole set inside a few megabytes.
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func icon(forPath path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let full = NSWorkspace.shared.icon(forFile: path)
        let small = downsampled(full)
        cache.setObject(small, forKey: path as NSString, cost: Int(side * side * 4))
        return small
    }

    private static func downsampled(_ image: NSImage) -> NSImage {
        let size = NSSize(width: side, height: side)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(side),
                                         pixelsHigh: Int(side),
                                         bitsPerSample: 8,
                                         samplesPerPixel: 4,
                                         hasAlpha: true,
                                         isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0,
                                         bitsPerPixel: 0)
        else { return image }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: .zero,
                   operation: .copy,
                   fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(rep)
        return result
    }
}

/// The companion as the bar's face: it glances about as you type, thinks
/// while answers load, hops when they arrive and looks lost when nothing
/// matches.
private struct CommandBarMascot: View {
    @ObservedObject var service: CommandBarService
    @State private var cue: NotchMascotCue?
    @State private var cueID = 0

    private var mood: NotchMascotMood {
        NotchMascotSupport.commandBarMood(query: service.query, hasResults: !service.rows.isEmpty,
                                          searching: service.awaitsAnswers)
    }

    var body: some View {
        NotchMascotView(look: NotchMascotSupport.look(), mood: mood, size: 22, cue: cue, cueID: cueID)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // Its eyes go along what is typed, and come back once typing stops.
            .onChange(of: service.query) { _, query in
                cue = .look(NotchMascotSupport.readingGaze(for: query))
                cueID += 1
            }
            // After the look, so results arriving with a keystroke win.
            .onChange(of: mood) { old, new in
                guard NotchMascotSupport.celebrates(from: old, to: new, query: service.query,
                                                    hasResults: !service.rows.isEmpty) else { return }
                cue = .celebrate
                cueID += 1
            }
    }
}

/// Lets a found file be dragged out of the bar as a copy. The drag is an
/// AppKit session carrying only the file's URL, like a Shelf tile's: SwiftUI's
/// `onDrag` copies the whole file into its own drag cache even when handed a
/// URL, while this way Finder copies the original under its own name and
/// other apps still take the file as an attachment. A plain click still
/// reaches the row's button, since the drag only starts once the pointer moves.
private struct FileRowDragModifier: ViewModifier {
    let path: String?
    @State private var source = FileDragSource()

    @ViewBuilder
    func body(content: Content) -> some View {
        if let path {
            content
                .background(FileDragAnchor(source: source))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { _ in source.begin(path: path) }
                )
        } else {
            content
        }
    }
}

private final class FileDragSource: NSObject, NSDraggingSource {
    weak var view: NSView?
    private var isDragging = false

    func begin(path: String) {
        // The gesture keeps reporting while the pointer moves; only the first
        // report starts a session, and only from a real drag event.
        guard !isDragging, let view, let event = NSApp.currentEvent,
              event.type == .leftMouseDragged else { return }
        isDragging = true
        let item = NSDraggingItem(pasteboardWriter: URL(fileURLWithPath: path) as NSURL)
        let point = view.convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32),
                              contents: NSWorkspace.shared.icon(forFile: path))
        view.beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        isDragging = false
    }
}

/// The row's own AppKit view, which the drag session starts from. It never
/// takes the mouse, so clicks and hovers still land on the SwiftUI row.
private struct FileDragAnchor: NSViewRepresentable {
    let source: FileDragSource

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView()
        source.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        source.view = view
    }

    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
