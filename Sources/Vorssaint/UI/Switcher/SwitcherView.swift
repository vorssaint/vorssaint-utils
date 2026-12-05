// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

private enum SwitcherIconStyle {
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let surfaceRaised = Color(nsColor: .windowBackgroundColor)
    static let tile = Color.primary.opacity(0.045)
    static let tileSelected = Color.accentColor.opacity(0.15)
    static let stroke = Color.primary.opacity(0.12)
    /// The search chip is the one control that floats over whatever is behind
    /// the panel, so its edge cannot borrow the panel hairline: at 12% it
    /// dissolved into a white document and the chip read as clipped (#3508).
    static let searchChipStroke = Color.primary.opacity(0.26)
    static let text = Color.primary
    static let secondaryText = Color.secondary
    static let tertiaryText = Color.secondary.opacity(0.72)
    static let thumbnailBackground = Color.primary.opacity(0.055)
}

/// A panel of the icon row. Those panels float on the desktop on their own
/// instead of sitting inside one backdrop like the window grid, so each one
/// draws its own: Liquid Glass when the app's setting asks for it, the solid
/// surface otherwise.
private struct SwitcherIconRowSurface: View {
    let cornerRadius: CGFloat
    let fill: Color
    var stroke: Color = SwitcherIconStyle.stroke
    var contrast: HUDBackdrop.Contrast = .standard

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = false

    var body: some View {
        if HUDBackdrop.drawsLiquidGlass(enabled: liquidGlassEnabled, reduceTransparency: reduceTransparency) {
            // The backdrop draws its own edge.
            HUDBackdrop(cornerRadius: cornerRadius, contrast: contrast)
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(stroke, lineWidth: 1)
                )
        }
    }
}

private struct SwitcherHiddenAppBadge: ViewModifier {
    let isHidden: Bool
    let size: CGFloat

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            if isHidden {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.black.opacity(0.72)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.68), lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
    }
}

private extension View {
    func switcherHiddenAppBadge(_ isHidden: Bool, size: CGFloat) -> some View {
        modifier(SwitcherHiddenAppBadge(isHidden: isHidden, size: size))
    }
}

private extension SwitcherItem {
    /// The card's spoken label. The Space and display badges are drawn as
    /// plain text and read by nobody, so the numbers join the card's own
    /// sentence instead: two windows that share a title still sound different.
    func cardAccessibilityLabel(_ strings: Strings) -> String {
        // Matches the badge rule: a lone display numbers every card "1".
        let showsDisplay = NSScreen.screens.count > 1
        return spokenLabel(
            noOpenWindow: strings.switcherNoOpenWindow,
            hiddenApp: strings.panelHiddenItem,
            otherDesktop: strings.switcherOtherDesktop,
            displayOrdinal: showsDisplay
                ? displayIndex.map { String(format: strings.switcherDisplayOrdinalFormat, $0) }
                : nil,
            spaceOrdinal: spaceIndex.map { String(format: strings.switcherSpaceOrdinalFormat, $0) })
    }
}

/// Where a window sits in the desktop layout, drawn under its thumbnail: the
/// Space number, and the display number when more than one display is
/// attached. A window on several Spaces has no single position, so it carries
/// no number at all.
private struct SwitcherSpaceBadges: View {
    let item: SwitcherItem

    /// A lone display makes every badge say "1", which is noise rather than
    /// information. Read per card: the panel only exists for a moment and
    /// `NSScreen.screens` is AppKit's own cache.
    private var showsDisplay: Bool { NSScreen.screens.count > 1 }

    var body: some View {
        HStack(spacing: 4) {
            if showsDisplay, let displayIndex = item.displayIndex {
                badge(text: "\(displayIndex)", systemName: "display")
            }
            if let spaceIndex = item.spaceIndex {
                badge(text: "\(spaceIndex)", systemName: nil)
            }
        }
        .accessibilityHidden(true)
    }

    private func badge(text: String, systemName: String?) -> some View {
        HStack(spacing: 2) {
            if let systemName {
                Image(systemName: systemName)
                    .font(.system(size: 8, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(Color.white.opacity(0.9))
        .padding(.horizontal, 5)
        .frame(height: 20)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.46))
        )
    }
}

/// Content of the switcher panel: a grid of large window cards with live
/// thumbnails, hover/keyboard selection and an optional springy highlight.
struct SwitcherView: View {
    @EnvironmentObject private var switcher: AppSwitcher
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.minimalWindowPreviews) private var minimalPreviews = false
    @AppStorage(DefaultsKey.switcherIconRowMode) private var iconRowMode = false
    @AppStorage(DefaultsKey.switcherSimpleMode) private var simpleMode = false
    @AppStorage(DefaultsKey.switcherInstantSelection) private var instantSelection = false
    @AppStorage(DefaultsKey.switcherMergeTabs) private var mergeWindowsByApp = false
    @AppStorage(DefaultsKey.switcherCurrentSpaceOnly) private var currentSpaceOnly = false
    @AppStorage(DefaultsKey.switcherShowShortcutHints) private var showsShortcutHints = true
    @AppStorage(DefaultsKey.switcherShortcut) private var switcherShortcutStorage = GlobalShortcut.switcherDefault.storageValue
    @AppStorage(DefaultsKey.switcherWindowShortcut) private var switcherWindowShortcutStorage = GlobalShortcut.switcherWindowDefault.storageValue

    var body: some View {
        if SwitcherSupport.usesIconRowLayout(iconRowMode: iconRowMode,
                                             simpleMode: simpleMode),
           !switcher.windows.isEmpty {
            iconRowPanel
        } else {
            standardPanel
        }
    }

    private var standardPanel: some View {
        Group {
            if switcher.windows.isEmpty {
                emptyState
            } else {
                cardGrid
            }
        }
        .padding(SwitcherGrid.padding)
        .padding(.top, switcher.searchTopInset)
        .background(HUDBackdrop(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .topTrailing) {
            searchChip
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(minimalPreviews ? Color.clear : SwitcherIconStyle.stroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var emptyState: some View {
        if switcher.searchQuery.isEmpty {
            Text(l10n.s.switcherNoWindows)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(switcher.searchQuery)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: SwitcherGrid.cardWidth - 36)
                Text("0/\(switcher.totalWindowCount)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var iconRowPanel: some View {
        iconRowSwitcher
            .padding(.top, switcher.searchTopInset)
            // The header is reserved above the panel, so it has to stay at the
            // top edge: a centred frame let content that measured taller than
            // its computed layout ride up over the chip (#3508).
            .frame(width: iconRowPanelSize.width,
                   height: iconRowPanelSize.height + switcher.searchTopInset,
                   alignment: .top)
            .overlay(alignment: .topTrailing) {
                searchChip
            }
    }

    @ViewBuilder
    private var searchChip: some View {
        if !switcher.searchQuery.isEmpty || switcher.isSearchPinned {
            let placement = searchChipPlacement
            searchChipLabel
                // The label never grows past the surface it lines up with, so
                // a long query cannot hang off the side the chip moved to.
                .frame(maxWidth: placement.maxWidth, alignment: .trailing)
                .padding(.top, SwitcherSearchLayout.edgeInset)
                .padding(.trailing, placement.trailingInset)
        }
    }

    private var searchChipLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .bold))
                .fixedSize()
            Text(switcher.searchQuery.isEmpty ? l10n.s.switcherSearchPin : switcher.searchQuery)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 0, maxWidth: 180)
            Text("\(switcher.windows.count)/\(switcher.totalWindowCount)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .fixedSize()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 9)
        .frame(height: SwitcherSearchLayout.chipHeight)
        .background(
            SwitcherIconRowSurface(cornerRadius: SwitcherSearchLayout.chipHeight / 2,
                                   fill: SwitcherIconStyle.surfaceRaised,
                                   contrast: .high)
                // The shadow belongs to the pill, not to the label: it is
                // what lifts an opaque chip off a white document.
                .shadow(color: Color.black.opacity(0.20), radius: 6, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SwitcherSearchLayout.chipHeight / 2, style: .continuous)
                .strokeBorder(SwitcherIconStyle.searchChipStroke, lineWidth: 1)
        )
    }

    /// Where the chip stops. The grid draws a backdrop around the header, so
    /// its chip keeps the edge inset. The icon-row panel is transparent: its
    /// visible edge is the surface above the row, and the preview surface
    /// follows the selected app, so a single card beside a long row sits near
    /// the leading side and a chip anchored to the trailing corner floated
    /// away from it (#3508).
    private var searchChipPlacement: (trailingInset: CGFloat, maxWidth: CGFloat) {
        guard SwitcherSupport.usesIconRowLayout(iconRowMode: iconRowMode,
                                                simpleMode: simpleMode),
              !switcher.windows.isEmpty else {
            return (SwitcherSearchLayout.edgeInset, .infinity)
        }
        // Without a preview card there is nothing for the chip to follow: the
        // simple panels keep the panel's padding.
        guard !simpleMode else { return (SwitcherIconRowLayout.padding, .infinity) }
        let cardWidth = switcher.iconRowLayout.previewSurfaceWidth
        return (SwitcherSearchLayout.iconRowTrailingInset(
                    panelWidth: iconRowPanelSize.width,
                    placement: selectedPreviewPlacement,
                    previewSurfaceWidth: cardWidth),
                cardWidth)
    }

    private var cardGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(SwitcherGrid.cardWidth),
                                                       spacing: SwitcherGrid.spacing),
                                   count: switcher.grid.columns),
                    spacing: SwitcherGrid.spacing
                ) {
                    ForEach(Array(switcher.windows.enumerated()), id: \.element.id) { index, window in
                        WindowCard(window: window,
                                   preview: window.previewWindowID.flatMap { switcher.previews[$0] },
                                   isSelected: index == switcher.selectedIndex,
                                   animatesSelection: !instantSelection,
                                   onCommit: {
                                       switcher.select(index: index)
                                       switcher.commitSession()
                                   },
                                   onMinimize: {
                                       switcher.minimizeWindow(window)
                                   },
                                   onClose: {
                                       switcher.closeWindow(window)
                                   })
                            .id(window.id)
                            .onHover { hovering in
                                if hovering {
                                    switcher.hoverSelect(index: index)
                                } else {
                                    switcher.hoverSelectEnded(index: index)
                                }
                            }
                    }
                }
            }
            .scrollDisabled(switcher.grid.rows <= switcher.grid.visibleRows)
            // Like the wrapped icon rows: a reverse start selects the last card
            // before the grid exists, so reveal it on appear too.
            .onAppear {
                guard switcher.windows.indices.contains(switcher.selectedIndex) else { return }
                proxy.scrollTo(switcher.windows[switcher.selectedIndex].id, anchor: nil)
            }
            .onChange(of: switcher.selectedIndex) { _, newIndex in
                guard switcher.windows.indices.contains(newIndex) else { return }
                withAnimation(instantSelection ? nil : .easeOut(duration: 0.15)) {
                    proxy.scrollTo(switcher.windows[newIndex].id, anchor: nil)
                }
            }
        }
    }

    private var iconRowSwitcher: some View {
        VStack(spacing: 0) {
            if simpleMode {
                if !usesWindowRow {
                    selectedAppTitlePanel
                    Spacer()
                        .frame(height: SwitcherIconRowLayout.simpleTitleGap)
                }
            } else {
                selectedAppPreviewPanel
                Spacer()
                    .frame(height: SwitcherIconRowLayout.previewGap)
            }
            iconRowSurface
            if showsShortcutHints {
                Spacer()
                    .frame(height: SwitcherIconRowLayout.hintGap)
                shortcutHintBar
            }
        }
        .padding(SwitcherIconRowLayout.padding)
    }

    private var iconRowPanelSize: CGSize {
        if usesWindowRow { return switcher.iconRowLayout.simpleWindowPanelSize }
        return simpleMode ? switcher.iconRowLayout.simplePanelSize : switcher.iconRowLayout.panelSize
    }

    private var usesWindowRow: Bool {
        SwitcherSupport.usesWindowRow(simpleMode: simpleMode,
                                      mergeWindowsByApp: mergeWindowsByApp,
                                      sessionScope: switcher.sessionScope)
    }

    private var shortcutHintBar: some View {
        let shortcut = GlobalShortcut(storageValue: switcherShortcutStorage) ?? .switcherDefault
        let windowShortcut = GlobalShortcut(storageValue: switcherWindowShortcutStorage) ?? .switcherWindowDefault
        let hints = SwitcherSupport.shortcutHints(for: shortcut, windowShortcut: windowShortcut)
        return HStack(spacing: 12) {
            if switcher.sessionScope == .allWindows {
                shortcutHint(label: FeatureStrings.switcherShortcuts(l10n.language).allWindows,
                             value: (switcher.sessionShortcut ?? GlobalShortcutRole.switcherAllWindows.savedShortcut).displayString)
            } else if usesWindowRow {
                shortcutHint(label: l10n.s.switcherShortcutHintWindows, value: hints.apps)
            } else {
                shortcutHint(label: l10n.s.switcherShortcutHintApps, value: hints.apps)
                Divider()
                    .frame(height: 16)
                    .overlay(Color.primary.opacity(0.18))
                shortcutHint(label: l10n.s.switcherShortcutHintWindows, value: hints.windows)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: min(SwitcherIconRowLayout.hintBarWidth, iconRowContentWidth),
               height: SwitcherIconRowLayout.hintHeight)
        .background(
            SwitcherIconRowSurface(cornerRadius: SwitcherIconRowLayout.hintHeight / 2,
                                   fill: SwitcherIconStyle.surfaceRaised)
        )
    }

    private func shortcutHint(label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SwitcherIconStyle.secondaryText)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(SwitcherIconStyle.text)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    @ViewBuilder
    private var selectedAppPreviewPanel: some View {
        if let selected = selectedWindow {
            let appWindows = selectedAppWindows
            let placement = selectedPreviewPlacement
            ZStack(alignment: .topLeading) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if let icon = selected.appIcon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                                .switcherHiddenAppBadge(selected.isAppHidden, size: 10)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(selected.appName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(SwitcherIconStyle.text)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let detail = selected.windowDetail(
                                noOpenWindow: l10n.s.switcherNoOpenWindow) {
                                Text(detail)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(SwitcherIconStyle.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        Spacer(minLength: 0)
                        Text("\(appWindows.count)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(SwitcherIconStyle.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule(style: .continuous).fill(SwitcherIconStyle.tile))
                    }

                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: SwitcherIconRowLayout.spacing) {
                                ForEach(appWindows, id: \.element.id) { index, window in
                                    SwitcherWindowPreviewTile(window: window,
                                                              preview: window.previewWindowID.flatMap { switcher.previews[$0] },
                                                              isSelected: index == switcher.selectedIndex,
                                                              instantSelection: instantSelection,
                                                              onCommit: {
                                                                  switcher.select(index: index)
                                                                  switcher.commitSession()
                                                              },
                                                              onMinimize: {
                                                                  switcher.minimizeWindow(window)
                                                              },
                                                              onClose: {
                                                                  switcher.closeWindow(window)
                                                              })
                                        .id(window.id)
                                        .onHover { hovering in
                                            if hovering {
                                                switcher.hoverSelect(index: index)
                                            } else {
                                                switcher.hoverSelectEnded(index: index)
                                            }
                                        }
                                    }
                                }
                            .frame(height: SwitcherIconRowLayout.previewCardHeight, alignment: .center)
                        }
                        .scrollDisabled(switcher.iconRowLayout.previewFitsWithoutScrolling(cardCount: appWindows.count))
                        .frame(width: switcher.iconRowLayout.previewContentWidth,
                               height: SwitcherIconRowLayout.previewCardHeight)
                        .onAppear { revealSelection(in: proxy, animated: false) }
                        .onChange(of: switcher.selectedIndex) { _, _ in
                            revealSelection(in: proxy, animated: true)
                        }
                        .onChange(of: appWindows.map(\.element.id)) { _, _ in
                            revealSelection(in: proxy, animated: true)
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                            DispatchQueue.main.async {
                                revealSelection(in: proxy, animated: false)
                            }
                        }
                    }
                }
                .padding(SwitcherIconRowLayout.previewPanelPadding)
                .frame(width: switcher.iconRowLayout.previewSurfaceWidth,
                       height: SwitcherIconRowLayout.previewHeight)
                .background(
                    SwitcherIconRowSurface(cornerRadius: 18,
                                           fill: SwitcherIconStyle.surfaceRaised,
                                           stroke: minimalPreviews ? Color.clear : SwitcherIconStyle.stroke)
                )
                .shadow(color: Color.black.opacity(0.24), radius: 10, x: 0, y: 5)
                .offset(x: placement.leading)
            }
            .frame(width: placement.contentWidth,
                   height: SwitcherIconRowLayout.previewHeight,
                   alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var selectedAppTitlePanel: some View {
        if let selected = selectedWindow {
            let appWindows = selectedAppWindows
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let icon = selected.appIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 18, height: 18)
                            .switcherHiddenAppBadge(selected.isAppHidden, size: 9)
                    }
                    Text(selected.appName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SwitcherIconStyle.text)
                        .lineLimit(1)
                    Text("\(appWindows.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(SwitcherIconStyle.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(SwitcherIconStyle.tile))
                    if let detail = selected.windowDetail(
                        noOpenWindow: l10n.s.switcherNoOpenWindow) {
                        Text(detail)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SwitcherIconStyle.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: SwitcherIconRowLayout.simpleTitleSpacing) {
                            ForEach(appWindows, id: \.element.id) { entry in
                                SwitcherWindowTitleChip(
                                    window: entry.element,
                                    isSelected: entry.offset == switcher.selectedIndex,
                                    onSelect: {
                                        switcher.select(index: entry.offset)
                                        switcher.commitSession()
                                    },
                                    onHover: { hovering in
                                        if hovering {
                                            switcher.hoverSelect(index: entry.offset)
                                        } else {
                                            switcher.hoverSelectEnded(index: entry.offset)
                                        }
                                    }
                                )
                                .id(entry.element.id)
                            }
                        }
                        .padding(.horizontal, SwitcherIconRowLayout.simpleTitleScrollPadding)
                    }
                    .onAppear { revealSelection(in: proxy, animated: false) }
                    .onChange(of: switcher.selectedIndex) { _, _ in
                        revealSelection(in: proxy, animated: true)
                    }
                    .onChange(of: appWindows.map(\.element.id)) { _, _ in
                        revealSelection(in: proxy, animated: true)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                        DispatchQueue.main.async {
                            revealSelection(in: proxy, animated: false)
                        }
                    }
                }
                .frame(height: 25 * SwitcherIconRowLayout.scale)
            }
            .padding(SwitcherIconRowLayout.simpleTitlePanelPadding)
            .frame(width: iconRowContentWidth,
                   height: SwitcherIconRowLayout.simpleTitleHeight,
                   alignment: .leading)
            .background(
                SwitcherIconRowSurface(cornerRadius: 15, fill: SwitcherIconStyle.surfaceRaised)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 8, x: 0, y: 4)
        }
    }

    private var iconRowSurface: some View {
        iconRow
            .padding(.horizontal, SwitcherIconRowLayout.rowHorizontalPadding)
            .background(
                SwitcherIconRowSurface(cornerRadius: 22, fill: SwitcherIconStyle.surface)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 10, x: 0, y: 5)
            .frame(width: switcher.iconRowLayout.appRowSurfaceWidth,
                   height: switcher.iconRowLayout.iconAreaHeight)
    }

    @ViewBuilder
    private var iconRow: some View {
        if usesWindowRow {
            windowIconRow
        } else {
            appIconRow
        }
    }

    private var appIconRow: some View {
        let groups = appGroups
        let dividerPIDs = SwitcherSupport.windowlessAppDividerPIDs(items: switcher.windows)
        return overflowingIconRow(
            itemCount: groups.count,
            tileWidth: SwitcherIconRowLayout.appTileWidth
        ) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { position, group in
                let index = group.representativeIndex
                let window = switcher.windows[index]
                SwitcherIconTile(window: window,
                                 windowCount: group.windowCount,
                                 showsWindowTitle: false,
                                 isSelected: group.pid == selectedWindow?.pid,
                                 animatesSelection: !instantSelection,
                                 onCommit: {
                                     switcher.select(index: index)
                                     switcher.commitSession()
                                 })
                    .overlay(alignment: .leading) {
                        // A wrapped row's first icon has no gap to its left
                        // to draw in; the divider would land outside the grid.
                        if dividerPIDs.contains(group.pid),
                           position % switcher.iconRowLayout.columns != 0 || !switcher.iconRowLayout.isWrapped {
                            Rectangle()
                                .fill(Color(nsColor: .separatorColor))
                                .frame(width: 1, height: SwitcherIconRowLayout.iconSize)
                                // Occupy the existing gap so scrolling and hit targets stay aligned.
                                .offset(x: -(SwitcherIconRowLayout.spacing + 1) / 2)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .id(group.pid)
                    .onHover { hovering in
                        if hovering {
                            switcher.hoverSelectIconRow(index: index)
                        } else {
                            switcher.hoverSelectIconRowEnded(index: index)
                        }
                    }
            }
        }
    }

    private var windowIconRow: some View {
        overflowingIconRow(
            itemCount: switcher.windows.count,
            tileWidth: SwitcherIconRowLayout.windowTileWidth
        ) {
            ForEach(Array(switcher.windows.enumerated()), id: \.element.id) { index, window in
                SwitcherIconTile(
                    window: window,
                    windowCount: 1,
                    showsWindowTitle: true,
                    isSelected: index == switcher.selectedIndex,
                    animatesSelection: !instantSelection,
                    onCommit: {
                        switcher.select(index: index)
                        switcher.commitSession()
                    }
                )
                .id(window.id)
                .onHover { hovering in
                    if hovering {
                        switcher.hoverSelectIconRow(index: index)
                    } else {
                        switcher.hoverSelectIconRowEnded(index: index)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func overflowingIconRow<Content: View>(itemCount: Int,
                                                   tileWidth: CGFloat,
                                                   @ViewBuilder content: () -> Content) -> some View {
        if switcher.iconRowLayout.isWrapped {
            wrappedIconRows(tileWidth: tileWidth, content: content)
        } else {
            singleIconRow(itemCount: itemCount, tileWidth: tileWidth, content: content)
        }
    }

    /// The icons wrapped at the user's column cap. Rows past what the screen
    /// holds scroll, following the selection like the card grid does.
    private func wrappedIconRows<Content: View>(tileWidth: CGFloat,
                                                @ViewBuilder content: () -> Content) -> some View {
        let layout = switcher.iconRowLayout
        let tiles = content()
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(tileWidth),
                                                       spacing: SwitcherIconRowLayout.spacing),
                                   count: layout.columns),
                    spacing: 0
                ) {
                    tiles
                        .frame(height: SwitcherIconRowLayout.rowHeight)
                }
            }
            .scrollDisabled(layout.rows <= layout.visibleRows)
            // The reverse shortcut opens on the last item, which is selected
            // before this view exists, so no change fires to reveal it.
            .onAppear { revealSelectedIcon(in: proxy, animated: false) }
            // Follow the selected icon rather than the index: a search can keep
            // the index while the item under it, and so its row, changes.
            .onChange(of: selectedIconScrollID) { _, _ in
                revealSelectedIcon(in: proxy, animated: true)
            }
            .onChange(of: layout.rows) { _, _ in
                revealSelectedIcon(in: proxy, animated: false)
            }
        }
        .frame(width: layout.appRowContentWidth, height: layout.iconAreaHeight)
        .contentShape(Rectangle())
    }

    private var selectedIconScrollID: AnyHashable? {
        SwitcherSupport.iconRowScrollID(items: switcher.windows,
                                        selectedIndex: switcher.selectedIndex,
                                        windowRow: usesWindowRow)
    }

    /// Same guard as `revealSelection`: before macOS 26 an animated scroll can
    /// be dropped during fast navigation, so those versions scroll at once.
    private func revealSelectedIcon(in proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedIconScrollID else { return }
        guard animated, !instantSelection, #available(macOS 26, *) else {
            proxy.scrollTo(id, anchor: nil)
            return
        }
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo(id, anchor: nil)
        }
    }

    private func singleIconRow<Content: View>(itemCount: Int,
                                              tileWidth: CGFloat,
                                              @ViewBuilder content: () -> Content) -> some View {
        let overflow = itemCount > switcher.iconRowLayout.visibleIconCount
        return HStack(alignment: .center, spacing: SwitcherIconRowLayout.spacing) {
            content()
        }
        .frame(height: SwitcherIconRowLayout.rowHeight, alignment: .center)
        .offset(x: overflow ? iconRowOverflowOffset(tileWidth: tileWidth) : 0)
        .animation(instantSelection ? nil : .easeOut(duration: SwitcherSupport.iconRowEdgeHoverAnimationDuration),
                   value: switcher.iconRowFirstVisibleIndex)
        .frame(width: switcher.iconRowLayout.appRowContentWidth,
               height: SwitcherIconRowLayout.rowHeight,
               alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
    }

    private func iconRowOverflowOffset(tileWidth: CGFloat) -> CGFloat {
        let first = switcher.iconRowFirstVisibleIndex
        return -CGFloat(first) * (tileWidth + SwitcherIconRowLayout.spacing)
    }

    private var selectedWindow: SwitcherItem? {
        guard switcher.windows.indices.contains(switcher.selectedIndex) else { return nil }
        return switcher.windows[switcher.selectedIndex]
    }

    /// A search can resize the strip without moving the selection, and closing
    /// a window can replace the selected item at the same index. Reveal after
    /// the viewport's actual geometry changes, allowing its native scroll view
    /// to finish resizing before the queued reveal reads the current selection.
    /// Resize corrections are unanimated. SwiftUI before macOS 26 can also drop
    /// animated reveals during rapid navigation, so use immediate scrolling there.
    private func revealSelection(in proxy: ScrollViewProxy, animated: Bool) {
        let index = switcher.selectedIndex
        guard switcher.windows.indices.contains(index) else { return }
        let id = switcher.windows[index].id
        guard animated, !instantSelection, #available(macOS 26, *) else {
            proxy.scrollTo(id, anchor: .center)
            return
        }
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private var selectedAppWindows: [(offset: Int, element: SwitcherItem)] {
        guard let selectedWindow else { return [] }
        return Array(switcher.windows.enumerated()).filter { $0.element.pid == selectedWindow.pid }
    }

    private var appGroups: [SwitcherAppGroup] {
        SwitcherSupport.appGroups(items: switcher.windows, currentSpaceOnly: currentSpaceOnly)
    }

    private var iconRowContentWidth: CGFloat {
        switcher.iconRowLayout.contentWidth(simpleMode: simpleMode, windowRow: usesWindowRow)
    }

    private var selectedPreviewPlacement: SwitcherIconRowPreviewPlacement {
        let groups = appGroups
        let selectedIndex = selectedWindow
            .flatMap { selected in groups.firstIndex { $0.pid == selected.pid } }
            ?? 0
        return SwitcherSupport.selectedPreviewPlacement(
            appCount: groups.count,
            selectedAppIndex: selectedIndex,
            selectedWindowIndex: selectedAppWindows.firstIndex { $0.offset == switcher.selectedIndex } ?? 0,
            selectedWindowCount: selectedAppWindows.count,
            visibleIconCount: switcher.iconRowLayout.visibleIconCount,
            appRowContentWidth: switcher.iconRowLayout.appRowContentWidth,
            appRowSurfaceWidth: switcher.iconRowLayout.appRowSurfaceWidth,
            previewContentWidth: switcher.iconRowLayout.previewContentWidth,
            previewSurfaceWidth: switcher.iconRowLayout.previewSurfaceWidth,
            columns: switcher.iconRowLayout.isWrapped ? switcher.iconRowLayout.columns : nil
        )
    }
}

private struct SwitcherWindowTitleChip: View {
    let window: SwitcherItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onHover: (Bool) -> Void

    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(spacing: 4) {
            if window.isMinimized {
                Image(systemName: "minus.rectangle")
                    .font(.system(size: 9, weight: .semibold))
            }
            if window.isOnHiddenSpace {
                Image(systemName: "rectangle.stack")
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(window.windowLabel(noOpenWindow: l10n.s.switcherNoOpenWindow))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
        .foregroundStyle(isSelected ? SwitcherIconStyle.text : SwitcherIconStyle.secondaryText)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: SwitcherIconRowLayout.simpleTitleChipMaxWidth)
        .background(
            Capsule(style: .continuous)
                .fill(isSelected ? SwitcherIconStyle.tileSelected : SwitcherIconStyle.tile)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.9) : SwitcherIconStyle.stroke,
                              lineWidth: isSelected ? 1.15 : 1)
        )
        .contentShape(Capsule(style: .continuous))
        .onTapGesture(perform: onSelect)
        .onHover(perform: onHover)
        .accessibilityLabel(window.cardAccessibilityLabel(l10n.s))
    }
}

private struct SwitcherIconTile: View {
    let window: SwitcherItem
    let windowCount: Int
    let showsWindowTitle: Bool
    let isSelected: Bool
    let animatesSelection: Bool
    let onCommit: () -> Void

    @ObservedObject private var l10n = L10n.shared

    private var title: String {
        showsWindowTitle ? window.displayTitle : window.appName
    }

    private var labelWidth: CGFloat {
        showsWindowTitle ? SwitcherIconRowLayout.windowLabelWidth
                         : SwitcherIconRowLayout.iconLabelWidth
    }

    private var spokenLabel: String {
        if showsWindowTitle {
            return window.cardAccessibilityLabel(l10n.s)
        }
        var label = window.appName
        if window.isAppHidden { label += ", \(l10n.s.panelHiddenItem)" }
        if windowCount == 1, window.isOnHiddenSpace {
            label += ", \(l10n.s.switcherOtherDesktop)"
        }
        return label
    }

    var body: some View {
        VStack(spacing: SwitcherIconRowLayout.iconTileSpacing) {
            ZStack(alignment: .topTrailing) {
                if let icon = window.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: isSelected ? SwitcherIconRowLayout.selectedIconSize : SwitcherIconRowLayout.iconSize,
                               height: isSelected ? SwitcherIconRowLayout.selectedIconSize : SwitcherIconRowLayout.iconSize)
                        .switcherHiddenAppBadge(window.isAppHidden, size: 18)
                }
                if windowCount > 1 {
                    Text("\(windowCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(Color.accentColor))
                        .offset(x: -2, y: 2)
                } else if window.isOnHiddenSpace {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 18, height: 16)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor))
                        .offset(x: 1, y: -1)
                } else if window.isMinimized || window.isFullscreen {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 12, height: 12)
                        .offset(x: 1, y: -1)
                }
            }
            .frame(width: SwitcherIconRowLayout.selectedIconSize,
                   height: SwitcherIconRowLayout.selectedIconSize,
                   alignment: .bottom)
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? SwitcherIconStyle.text : SwitcherIconStyle.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: labelWidth,
                       height: SwitcherIconRowLayout.iconTitleHeight)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, SwitcherIconRowLayout.iconTileVerticalPadding)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isSelected ? SwitcherIconStyle.tileSelected : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.92) : Color.clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: onCommit)
        .scaleEffect(isSelected ? 1 : 0.96)
        .animation(animatesSelection ? .spring(response: 0.24, dampingFraction: 0.82) : nil,
                   value: isSelected)
        .accessibilityLabel(spokenLabel)
    }
}

private struct SwitcherWindowPreviewTile: View {
    let window: SwitcherItem
    let preview: CGImage?
    let isSelected: Bool
    let instantSelection: Bool
    let onCommit: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.minimalWindowPreviews) private var minimalPreviews = false
    @State private var isHovering = false
    @State private var isCloseHovering = false
    @State private var isMinimizeHovering = false
    @State private var suppressNextCommit = false

    private var hasStatusBadges: Bool {
        window.isMinimized || window.isFullscreen || window.isOnHiddenSpace
    }

    private var hasSpaceBadges: Bool {
        window.spaceIndex != nil
    }

    private var showsCloseButton: Bool {
        !minimalPreviews && isHovering && window.windowID != nil
    }

    /// A fullscreen window owns its Space and macOS gives it no minimized
    /// state, and an already minimized card would only get a button that does
    /// nothing, so neither shows one.
    private var showsMinimizeButton: Bool {
        showsCloseButton && !window.isFullscreen && !window.isMinimized
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(minimalPreviews ? Color.clear : SwitcherIconStyle.thumbnailBackground)

                if let preview {
                    Image(decorative: preview, scale: 2)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(5)
                } else if window.isAppEntry, let icon = window.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: SwitcherIconRowLayout.appEntryIconSize,
                               height: SwitcherIconRowLayout.appEntryIconSize)
                        .switcherHiddenAppBadge(window.isAppHidden, size: 18)
                } else if let icon = window.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 72, height: 72)
                        .switcherHiddenAppBadge(window.isAppHidden, size: 20)
                }

                if !minimalPreviews && (hasStatusBadges || hasSpaceBadges) {
                    VStack {
                        Spacer()
                        HStack(spacing: 5) {
                            statusBadges
                            Spacer(minLength: 0)
                            SwitcherSpaceBadges(item: window)
                        }
                        .padding(7)
                    }
                }

                VStack {
                    HStack(spacing: 2) {
                        closeButton
                        minimizeButton
                        Spacer(minLength: 0)
                    }
                    .padding(5)
                    Spacer()
                }
            }
            .frame(width: SwitcherIconRowLayout.previewCardWidth - 16,
                   height: SwitcherIconRowLayout.previewCardHeight - (minimalPreviews ? 16 : 38))

            // The header above already names the app. A window with no name of
            // its own would only say it again under its own thumbnail, and two
            // such windows would say it twice, which tells nobody anything.
            if !minimalPreviews, let detail = window.windowDetail(noOpenWindow: l10n.s.switcherNoOpenWindow) {
                Text(detail)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? SwitcherIconStyle.text : SwitcherIconStyle.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: SwitcherIconRowLayout.previewCardWidth - 20)
            }
        }
        .padding(8)
        .frame(width: SwitcherIconRowLayout.previewCardWidth,
               height: SwitcherIconRowLayout.previewCardHeight)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? SwitcherIconStyle.tileSelected : (minimalPreviews ? Color.clear : SwitcherIconStyle.tile))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.9) : (minimalPreviews ? Color.clear : SwitcherIconStyle.stroke),
                              lineWidth: isSelected ? 1.25 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            guard !suppressNextCommit else { return }
            onCommit()
        }
        .onHover { isHovering = $0 }
        .animation(instantSelection ? nil : .easeOut(duration: 0.12), value: showsCloseButton)
        .accessibilityLabel(window.cardAccessibilityLabel(l10n.s))
    }

    @ViewBuilder
    private var closeButton: some View {
        if showsCloseButton {
            Button {
                suppressNextCommit = true
                onClose()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    suppressNextCommit = false
                }
            } label: {
                Image(systemName: isCloseHovering ? "xmark.circle.fill" : "xmark.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isCloseHovering ? SwitcherIconStyle.text : SwitcherIconStyle.secondaryText)
            .help(l10n.s.dockPreviewCloseWindow)
            .accessibilityLabel(l10n.s.dockPreviewCloseWindow)
            .onHover { isCloseHovering = $0 }
        }
    }

    @ViewBuilder
    private var minimizeButton: some View {
        if showsMinimizeButton {
            Button {
                suppressNextCommit = true
                onMinimize()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    suppressNextCommit = false
                }
            } label: {
                Image(systemName: isMinimizeHovering ? "minus.circle.fill" : "minus.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isMinimizeHovering ? SwitcherIconStyle.text : SwitcherIconStyle.secondaryText)
            .help(l10n.s.dockPreviewMinimizeWindow)
            .accessibilityLabel(l10n.s.dockPreviewMinimizeWindow)
            .onHover { isMinimizeHovering = $0 }
        }
    }

    private var statusBadges: some View {
        HStack(spacing: 4) {
            if window.isMinimized {
                statusBadge(systemName: "minus.rectangle")
            }
            if window.isFullscreen {
                statusBadge(systemName: "arrow.up.left.and.arrow.down.right")
            }
            if window.isOnHiddenSpace {
                statusBadge(systemName: "rectangle.stack")
            }
        }
    }

    private func statusBadge(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.white.opacity(0.9))
            .frame(width: 20, height: 18)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.46))
            )
            .accessibilityHidden(true)
    }
}

private struct WindowCard: View {
    let window: SwitcherItem
    let preview: CGImage?
    let isSelected: Bool
    let animatesSelection: Bool
    let onCommit: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.minimalWindowPreviews) private var minimalPreviews = false
    @State private var isHovering = false
    @State private var isCloseHovering = false
    @State private var isMinimizeHovering = false
    @State private var suppressNextCommit = false

    private var showsCloseButton: Bool {
        !minimalPreviews && isHovering && window.windowID != nil
    }

    /// A fullscreen window owns its Space and macOS gives it no minimized
    /// state, and an already minimized card would only get a button that does
    /// nothing, so neither shows one.
    private var showsMinimizeButton: Bool {
        showsCloseButton && !window.isFullscreen && !window.isMinimized
    }

    private var hasStatusBadges: Bool {
        window.isMinimized || window.isFullscreen || window.isOnHiddenSpace
    }

    private var hasSpaceBadges: Bool {
        window.spaceIndex != nil
    }

    /// Without a thumbnail the app icon already fills the card, so the small
    /// corner badge would only repeat it.
    private var showsAppBadge: Bool {
        preview != nil
    }

    private static let appBadgeSize: CGFloat = 32
    /// App artwork is drawn on the system icon grid, which leaves a clear
    /// margin around it (measured at 9.4% of the side on every app checked).
    /// The frame hangs past the row by that much so the artwork itself, and
    /// not its empty margin, lines up with the card edge and with the status
    /// badges across the row.
    private static let appBadgeArtworkInset: CGFloat = (appBadgeSize * 0.094).rounded()

    var body: some View {
        VStack(spacing: SwitcherGridCard.titleSpacing) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(minimalPreviews ? Color.clear : Color.white.opacity(0.06))

                if let preview {
                    Image(decorative: preview, scale: 2)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(5)
                } else if window.isAppEntry {
                    appEntryMark
                } else if let icon = window.appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: SwitcherGridCard.fallbackIconSize,
                               height: SwitcherGridCard.fallbackIconSize)
                        .switcherHiddenAppBadge(window.isAppHidden, size: 22 * PreviewSizing.switcherScale)
                }

                // One row along the bottom of the thumbnail: the app on the
                // left, the window's state on the right, sharing a baseline.
                if !minimalPreviews && (showsAppBadge || hasStatusBadges || hasSpaceBadges) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom, spacing: 8) {
                            if showsAppBadge, let icon = window.appIcon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: Self.appBadgeSize, height: Self.appBadgeSize)
                                    .shadow(radius: 3)
                                    .switcherHiddenAppBadge(window.isAppHidden, size: 12)
                                    .padding(.leading, -Self.appBadgeArtworkInset)
                                    .padding(.bottom, -Self.appBadgeArtworkInset)
                            }
                            Spacer(minLength: 0)
                            if hasStatusBadges {
                                HStack(spacing: 5) {
                                    statusBadges
                                }
                            }
                            SwitcherSpaceBadges(item: window)
                        }
                        .padding(7)
                    }
                }

                VStack {
                    HStack(spacing: 2) {
                        closeButton
                        minimizeButton
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    Spacer()
                }
            }
            .frame(width: SwitcherGridCard.thumbnailWidth,
                   height: SwitcherGridCard.thumbnailHeight
                       + (minimalPreviews ? SwitcherGridCard.titleSpacing + SwitcherGridCard.titleHeight : 0))

            if !minimalPreviews {
                VStack(spacing: 2) {
                    ScrollingTitle(text: window.displayTitle,
                                   weight: isSelected ? .semibold : .regular,
                                   width: SwitcherGridCard.titleWidth,
                                   alignment: .center,
                                   scrolls: isHovering)
                        .foregroundStyle(isSelected ? .primary : .secondary)
                    if let subtitle = window.displaySubtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(height: SwitcherGridCard.titleHeight, alignment: .top)
                .frame(maxWidth: SwitcherGridCard.titleWidth)
            }
        }
        .padding(SwitcherGridCard.padding)
        .frame(width: SwitcherGridCard.width, height: SwitcherGridCard.height)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.14) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            guard !suppressNextCommit else { return }
            onCommit()
        }
        .onHover { isHovering = $0 }
        .scaleEffect(isSelected ? 1.0 : 0.97)
        .animation(animatesSelection ? .spring(response: 0.25, dampingFraction: 0.8) : nil,
                   value: isSelected)
        .accessibilityLabel(window.cardAccessibilityLabel(l10n.s))
    }

    /// An app with no window has nothing to take a thumbnail of. Saying so
    /// under a larger icon is what separates this card from a capture that did
    /// not arrive, which is exactly what a lone icon in an empty well reads as.
    private var appEntryMark: some View {
        VStack(spacing: 9) {
            if let icon = window.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 84 * PreviewSizing.switcherScale, height: 84 * PreviewSizing.switcherScale)
                    .switcherHiddenAppBadge(window.isAppHidden, size: 22 * PreviewSizing.switcherScale)
            }
            Text(l10n.s.switcherNoOpenWindow)
                .font(.system(size: 11 * PreviewSizing.switcherScale, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var statusBadges: some View {
        if window.isMinimized {
            statusBadge(systemName: "minus.rectangle")
        }
        if window.isFullscreen {
            statusBadge(systemName: "arrow.up.left.and.arrow.down.right")
        }
        if window.isOnHiddenSpace {
            statusBadge(systemName: "rectangle.stack")
        }
    }

    private func statusBadge(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.white.opacity(0.9))
            .frame(width: 22, height: 20)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.46))
            )
            .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button {
            suppressNextCommit = true
            onClose()
            DispatchQueue.main.async {
                suppressNextCommit = false
            }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 19, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white.opacity(isCloseHovering ? 0.95 : 0.72),
                                 Color(red: 1.0, green: 0.38, blue: 0.33).opacity(isCloseHovering ? 1 : 0.92))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(showsCloseButton ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: showsCloseButton)
        .allowsHitTesting(showsCloseButton)
        .onHover { isCloseHovering = $0 }
        .help(l10n.s.dockPreviewCloseWindow)
        .accessibilityLabel(l10n.s.dockPreviewCloseWindow)
    }

    /// Sits beside the close button and fades with the same rule, so hovering
    /// a card never reflows it. It hides on its own for windows macOS cannot
    /// minimize.
    private var minimizeButton: some View {
        Button {
            suppressNextCommit = true
            onMinimize()
            DispatchQueue.main.async {
                suppressNextCommit = false
            }
        } label: {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 19, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white.opacity(isMinimizeHovering ? 0.95 : 0.72),
                                 Color.black.opacity(isMinimizeHovering ? 0.72 : 0.55))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(showsMinimizeButton ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: showsMinimizeButton)
        .allowsHitTesting(showsMinimizeButton)
        .onHover { isMinimizeHovering = $0 }
        .help(l10n.s.dockPreviewMinimizeWindow)
        .accessibilityLabel(l10n.s.dockPreviewMinimizeWindow)
    }
}
