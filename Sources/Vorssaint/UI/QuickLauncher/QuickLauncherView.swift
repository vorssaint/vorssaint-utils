// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct QuickLauncherView: View {
    @State private var mediaHost = MediaWorkspaceHost()
    var notchSize: CGSize? = nil
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var launcher = QuickLauncherService.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var keepAwake = KeepAwakeManager.shared
    @ObservedObject private var micMute = MicMuteService.shared
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @State private var hoveredItem: QuickLauncherItem?
    @State private var draggingItem: QuickLauncherItem?
    /// Mirrors launcher.editingOptionsItem: the service owns it so Esc can
    /// close the card before leaving edit mode.
    private var optionsItem: QuickLauncherItem? { launcher.editingOptionsItem }
    @AppStorage(DefaultsKey.micMuteMenuBarIndicator) private var micBadgeInMenuBar = false
    @AppStorage(DefaultsKey.colorPickerFormat) private var colorFormat = "hex"
    @AppStorage(DefaultsKey.colorPickerBareHex) private var colorBareHex = false
    @AppStorage(DefaultsKey.defaultDuration) private var defaultDuration = 0
    @AppStorage(DefaultsKey.clipboardHistoryEnabled) private var clipboardEnabled = false
    @AppStorage(DefaultsKey.clipboardHistoryLimit) private var clipboardLimit = 50
    @AppStorage(DefaultsKey.notchCustomShortcuts) private var customShortcutsData = Data()

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: notchSize == nil ? 10 : 6), count: notchSize == nil ? QuickLauncherService.columns : NotchSupport.toolColumns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // In the notch the island's top row holds the customize toggle,
            // and with a utility open the way back and the utility's name, so
            // the launcher's own header stays for the floating panel.
            if notchSize == nil { header }
            if notchSize != nil, launcher.activeUtility == nil, launcher.isEditing {
                editHint
            }
            if let utility = launcher.activeUtility, utility.feature.isAvailable {
                hostedUtility(utility)
            } else if launcher.visibleItems.isEmpty && !launcher.isEditing {
                emptyState
            } else {
                grid
            }
            if launcher.activeUtility == nil, !launcher.isEditing {
                toolsShortcutRow
            }
            if launcher.activeUtility == nil, launcher.isEditing,
               let optionsItem, hasQuickOptions(optionsItem) {
                optionsCard(optionsItem)
            }
            if launcher.activeUtility == nil, launcher.isEditing, !launcher.hiddenItems.isEmpty {
                hiddenTray
            }
            if notchSize == nil { footer }
        }
        .padding(notchSize == nil ? 16 : 0)
        .frame(width: notchSize?.width ?? 420)
        .background { if notchSize == nil { HUDBackdrop(cornerRadius: 22, contrast: .high) } }
        .clipShape(RoundedRectangle(cornerRadius: notchSize == nil ? 22 : 0, style: .continuous))
        .notchBand(leading: {
            if notchSize != nil, let utility = launcher.activeUtility {
                // The way back to the tools names the open one, as a detail's does.
                NotchBandBackButton(title: title(for: utility), action: launcher.closeUtility)
            }
        }, trailing: {
            if notchSize != nil, launcher.activeUtility == nil {
                NotchIconButton(symbol: launcher.isEditing ? "checkmark" : "slider.horizontal.3",
                                title: FeatureStrings.notch(l10n.language).customizeTools, selected: launcher.isEditing) {
                    withAnimation(.easeOut(duration: 0.15)) { launcher.isEditing.toggle() }
                }
            }
        })
        .onChange(of: features.revision, initial: true) { launcher.refreshAvailability() }
        .onChange(of: launcher.presentationID) { _, _ in
            hoveredItem = nil
            draggingItem = nil
        }
        .onChange(of: launcher.activeUtility) { _, _ in
            launcher.refreshPanelLayout()
        }
        .onChange(of: launcher.isEditing) { _, _ in
            launcher.editingOptionsItem = nil
            launcher.refreshPanelLayout()
        }
        // The options card changes the panel's height, and the panel is sized
        // by hand (no autoresizing window): recompute after open and close,
        // and also when rows inside the card appear or disappear (the
        // clipboard limit picker and the bare-hex toggle are conditional).
        .onChange(of: launcher.editingOptionsItem) { _, _ in
            launcher.refreshPanelLayout()
        }
        .onChange(of: clipboardEnabled) { _, _ in
            launcher.refreshPanelLayout()
        }
        .onChange(of: colorFormat) { _, _ in
            launcher.refreshPanelLayout()
        }
        .onChange(of: customShortcutsData) { _, _ in
            launcher.refreshAvailability()
            launcher.refreshPanelLayout()
        }
    }

    /// The utility runs right here inside the launcher; its own close button
    /// and Esc lead back to the grid.
    @ViewBuilder
    private func hostedUtility(_ item: QuickLauncherItem) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                switch item {
                case .homebrew:
                    PanelHomebrewView { launcher.closeUtility() }
                case .media:
                    PanelMediaView(host: mediaHost) { launcher.closeUtility() }
                case .urlCleaner:
                    PanelURLCleanerView { launcher.closeUtility() }
                case .uninstaller:
                    PanelUninstallerView { launcher.closeUtility() }
                case .cleaner:
                    PanelCleanerView { launcher.closeUtility() }
                case .windowLayout:
                    PanelWindowLayoutView { launcher.closeUtility() }
                case .toggles:
                    PanelQuickTogglesView { launcher.closeUtility() }
                case .shortcuts:
                    shortcutsPage
                default:
                    EmptyView()
                }
            }
        }
        // The island's row holds the way back, so the utility has the page.
        .frame(height: notchSize?.height ?? 470)
    }

    @ViewBuilder
    private var shortcutsPage: some View {
        let shortcuts = NotchCustomShortcutSupport.stored()
            .filter { $0.destinations.contains(.shortcutsPage) }
        if shortcuts.isEmpty {
            ContentUnavailableView(l10n.s.launcherEmptyState, systemImage: "command")
        } else {
            LazyVGrid(columns: columns, spacing: notchSize == nil ? 10 : 6) {
                ForEach(shortcuts) { shortcut in
                    Button {
                        NotchCustomShortcutSupport.run(shortcut)
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: shortcut.symbol)
                                .font(.system(size: 19, weight: .medium))
                                .frame(width: 46, height: 46)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                            Text(shortcut.name)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quickLauncher.shortcut.\(shortcut.id.uuidString)")
                }
            }
        }
    }

    @ViewBuilder
    private var toolsShortcutRow: some View {
        let shortcuts = NotchCustomShortcutSupport.stored()
            .filter { $0.destinations.contains(.tools) }
        if !shortcuts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(NotchCustomShortcutStrings.localized(l10n.language).title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(shortcuts) { shortcut in
                            Button {
                                NotchCustomShortcutSupport.run(shortcut)
                            } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: shortcut.symbol)
                                        .font(.system(size: 16, weight: .medium))
                                        .frame(width: notchSize == nil ? 38 : 32, height: notchSize == nil ? 38 : 32)
                                        .background(Color.primary.opacity(notchSize == nil ? 0.07 : 0.12),
                                                    in: RoundedRectangle(cornerRadius: 11))
                                    Text(shortcut.name)
                                        .font(.system(size: 10, weight: .medium))
                                        .lineLimit(1)
                                        .frame(width: notchSize == nil ? 72 : 68)
                                }
                                .foregroundStyle(notchSize == nil ? Color.primary : Color.white)
                                .contentShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("quickLauncher.toolsShortcut.\(shortcut.id.uuidString)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            ZStack {
                // The same transparent mark the menu panel shows, centered.
                BrandMark(width: 52, tint: colorScheme == .light ? Color(white: 0.03) : .white)
                    .frame(height: 30)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityHidden(true)
                    .overlay {
                        if notchSize == nil {
                            WindowMoveHandle(onDragEnded: { point in
                                NotchService.shared.dockContentIfDropped(.tools, at: point)
                            })
                        }
                    }
                HStack {
                    if launcher.activeUtility != nil {
                        backButton
                    } else {
                        closeButton
                    }
                    Spacer()
                    if launcher.activeUtility != nil {
                        MoveContentToIslandButton(content: .tools)
                        closeButton
                    } else {
                        HStack(spacing: 4) {
                            MoveContentToIslandButton(content: .tools)
                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    launcher.isEditing.toggle()
                                }
                            } label: {
                                Image(systemName: launcher.isEditing ? "checkmark.circle.fill" : "slider.horizontal.3")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(launcher.isEditing ? Color.accentColor : Color.secondary)
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.plain)
                            .help(l10n.s.launcherEditHint)
                            .accessibilityLabel(l10n.s.menuSettings)
                        }
                    }
                }
            }
            if launcher.isEditing, launcher.activeUtility == nil {
                editHint
            }
        }
    }

    private var editHint: some View {
        Text(l10n.s.launcherEditHint)
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var closeButton: some View {
        Button {
            launcher.hide()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(l10n.s.menuClose)
        .accessibilityLabel(l10n.s.menuClose)
    }

    private var backButton: some View {
        Button {
            launcher.closeUtility()
        } label: {
            Image(systemName: "chevron.backward.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(l10n.s.obBack)
        .accessibilityLabel(l10n.s.obBack)
    }

    /// Inside the island the tiles fill the rows its height allows and run
    /// sideways; editing keeps the grid, whose reorder targets need every
    /// tile in view.
    @ViewBuilder private var grid: some View {
        if let notchSize, !launcher.isEditing {
            let rows = NotchLayout.railRows(count: launcher.visibleItems.count,
                                            perRow: NotchLayout.railCapacity(width: notchSize.width, itemWidth: NotchLayout.toolWidth,
                                                                             spacing: NotchLayout.toolSpacing),
                                            rowHeight: NotchLayout.toolHeight, spacing: NotchLayout.toolSpacing, height: notchSize.height)
            let titleInset = NotchLayout.toolTitleInset(count: launcher.visibleItems.count, rows: rows, width: notchSize.width)
            NotchRail(items: launcher.visibleItems, rows: rows, itemWidth: NotchLayout.toolWidth, width: notchSize.width,
                      spacing: NotchLayout.toolSpacing, leastSpacing: NotchLayout.toolLeastSpacing,
                      rowSpacing: NotchLayout.toolSpacing,
                      scrollTarget: launcher.keyboardIndex.flatMap { index in
                          launcher.visibleItems.indices.contains(index) ? launcher.visibleItems[index].id : nil
                      }) { item in
                cell(item, titleInset: titleInset).frame(height: NotchLayout.toolHeight)
            }
        } else {
            LazyVGrid(columns: columns, spacing: notchSize == nil ? 10 : 6) {
                ForEach(launcher.visibleItems) { item in
                    PanelReorderableItem(item: item,
                                         isEnabled: launcher.isEditing,
                                         order: launcher.itemOrderBinding,
                                         dragging: $draggingItem) {
                        cell(item)
                    }
                }
            }
        }
    }

    /// `titleInset` keeps the title clear of its neighbours' where the
    /// island's rail closes its gaps.
    @ViewBuilder
    private func cell(_ item: QuickLauncherItem, titleInset: CGFloat = 0) -> some View {
        let index = launcher.visibleItems.firstIndex(of: item)
        let isSelected = !launcher.isEditing && index != nil && index == launcher.selectedIndex
        let isHovered = hoveredItem == item
        let micWarning = item == .micMute ? (micMute.warning?.message ?? "") : ""

        Button {
            if launcher.isEditing {
                // In edit mode the tile body opens its inline options (when it
                // has any); a tiny gear badge alone is too small a target and
                // sits outside the tile's hit area.
                if hasQuickOptions(item) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        launcher.editingOptionsItem = optionsItem == item ? nil : item
                    }
                }
            } else {
                launcher.run(item)
            }
        } label: {
            VStack(spacing: notchSize == nil ? 7 : 6) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: notchSize == nil ? 12 : 16, style: .continuous)
                        .fill(iconBackground(item, isSelected: isSelected, isHovered: isHovered))
                        .frame(width: notchSize == nil ? 46 : 32, height: notchSize == nil ? 46 : 32)
                        .overlay(
                            Image(systemName: icon(for: item))
                                .font(.system(size: notchSize == nil ? 19 : 16, weight: .semibold))
                                .foregroundStyle(iconColor(item))
                        )
                    if launcher.isEditing {
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                launcher.setHidden(item, true)
                            }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white, Color.red)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 7, y: -7)
                        .help(l10n.s.panelHideItem)
                        .accessibilityLabel(l10n.s.panelHideItem)
                        if hasQuickOptions(item) {
                            Image(systemName: "gearshape.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white, optionsItem == item ? Color.accentColor : Color.secondary)
                                .frame(width: notchSize == nil ? 46 : 32, height: notchSize == nil ? 46 : 32, alignment: .topLeading)
                                .offset(x: -7, y: -7)
                                .help(l10n.s.menuSettings)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    } else {
                        if isActive(item) {
                            Circle()
                                .fill(micWarning.isEmpty ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                                .offset(x: 3, y: -3)
                        }
                        // Keys 1-9 activate the first nine tiles; the badge is
                        // the only hint that shortcut exists.
                        if notchSize == nil, let index, index < 9 {
                            Image(systemName: "\(index + 1).circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.white, isSelected ? Color.accentColor : Color.secondary.opacity(0.8))
                                .frame(width: notchSize == nil ? 46 : 22, height: notchSize == nil ? 46 : 22, alignment: .topLeading)
                                .offset(x: -6, y: -6)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                }
                Text(title(for: item))
                    .font(.system(size: notchSize == nil ? 10.5 : 10, weight: .medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, titleInset)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, notchSize == nil ? 9 : 4)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(notchSize != nil ? .clear : isSelected ? Color.accentColor.opacity(0.14)
                          : isHovered ? Color.primary.opacity(0.07)
                          : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(notchSize != nil ? .clear
                                  : isSelected ? Color.accentColor.opacity(0.55) : Color.clear,
                                  lineWidth: 1.2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(for: item))
        .accessibilityValue(micWarning)
        .help(micWarning)
        .onHover { hovering in
            hoveredItem = hovering ? item : (hoveredItem == item ? nil : hoveredItem)
            if hovering, !launcher.isEditing {
                launcher.select(item)
            }
        }
    }

    private var hiddenTray: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l10n.s.launcherAddSection.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .tracking(0.5)
            FlowLayoutLite(spacing: 6) {
                ForEach(launcher.hiddenItems) { item in
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            launcher.setHidden(item, false)
                        }
                    } label: {
                        Label(title(for: item), systemImage: "plus.circle.fill")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule(style: .continuous).fill(notchSize != nil ? .black : Color.accentColor.opacity(0.13))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        Text(l10n.s.launcherEmptyState)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Image(systemName: "keyboard")
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
            Text(GlobalShortcutRole.quickLauncher.savedShortcut.displayString)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.tertiary)
            Spacer()
            Text("Esc")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Inline options (edit mode)

    /// Tools whose closest settings are worth flipping right here, without a
    /// trip to the Settings window. Curated on purpose: only options that
    /// change what the tile itself does.
    private func hasQuickOptions(_ item: QuickLauncherItem) -> Bool {
        switch item {
        case .keepAwake, .micMute, .colorPicker, .clipboard: return true
        default: return false
        }
    }

    /// Inline card under the grid while a gear is open. A card instead of a
    /// popover on purpose: popovers never present from this borderless
    /// non-activating panel, and the card keeps the whole flow inside the HUD.
    private func optionsCard(_ item: QuickLauncherItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title(for: item), systemImage: icon(for: item))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { launcher.editingOptionsItem = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.s.menuClose)
            }
            switch item {
            case .keepAwake:
                // Same guard as the panel's Keep awake card: enabling the
                // closed-lid rule can run an admin setup step, and flipping
                // the switch again mid-setup would race it.
                Toggle(l10n.s.clamshellTitle, isOn: $keepAwake.clamshellPreferred)
                    .disabled(keepAwake.clamshellSetupInProgress)
                Picker(l10n.s.defaultDurationLabel, selection: $defaultDuration) {
                    Text(l10n.s.minutes15).tag(15)
                    Text(l10n.s.minutes30).tag(30)
                    Text(l10n.s.hour1).tag(60)
                    Text(l10n.s.hours2).tag(120)
                    Text(l10n.s.hours4).tag(240)
                    Text(l10n.s.hours8).tag(480)
                    Text(l10n.s.indefinite).tag(0)
                }
            case .micMute:
                Toggle(l10n.s.micMuteMenuBarToggle, isOn: $micBadgeInMenuBar)
            case .clipboard:
                Toggle(FeatureStrings.clipboard(l10n.language).enable, isOn: $clipboardEnabled)
                    // Same sync the Settings toggle performs: writing the
                    // default alone does not start or stop the watcher.
                    .onChange(of: clipboardEnabled) { _, _ in
                        ClipboardHistoryService.shared.syncWithPreferences()
                    }
                if clipboardEnabled {
                    Picker(FeatureStrings.clipboard(l10n.language).limit, selection: $clipboardLimit) {
                        ForEach(Defaults.allowedClipboardHistoryLimits, id: \.self) { value in
                            Text(value == 0 ? FeatureStrings.clipboard(l10n.language).limitUnlimited : "\(value)").tag(value)
                        }
                    }
                    .onChange(of: clipboardLimit) { _, value in
                        let sanitized = Defaults.sanitizedClipboardHistoryLimit(value)
                        if sanitized != value { clipboardLimit = sanitized }
                        ClipboardHistoryService.shared.trimToLimit()
                    }
                }
            case .colorPicker:
                Picker(l10n.s.colorPickerFormatLabel, selection: $colorFormat) {
                    ForEach(ColorCopyFormat.allCases) { format in
                        Text(format.label).tag(format.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if colorFormat == ColorCopyFormat.hex.rawValue {
                    Toggle(l10n.s.colorPickerBareHexToggle, isOn: $colorBareHex)
                }
            default:
                EmptyView()
            }
        }
        .font(.system(size: 11))
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(notchSize != nil ? .black : Color.primary.opacity(0.05))
        )
    }

    // MARK: - Item metadata

    private func title(for item: QuickLauncherItem) -> String {
        switch item {
        case .keepAwake: return l10n.s.keepAwakeTitle
        case .toggles: return FeatureStrings.quickToggles(l10n.language).pageTitle
        case .micMute: return micMute.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName
        case .screenOCR: return l10n.s.ocrName
        case .colorPicker: return l10n.s.colorPickerName
        case .clipboard: return FeatureStrings.clipboard(l10n.language).title
        case .windowLayout: return FeatureStrings.windowLayout(l10n.language).title
        case .cleaning: return l10n.s.cleaningMenuItem
        case .homebrew: return l10n.s.homebrewName
        case .media: return l10n.s.mediaName
        case .urlCleaner: return l10n.s.urlCleanerName
        case .uninstaller: return l10n.s.uninstallerName
        case .cleaner: return l10n.s.cleanerName
        case .screenshot: return FeatureStrings.screenshot(l10n.language).pageTitle
        case .screenRecorder:
            let strings = FeatureStrings.recorder(l10n.language)
            return recorder.isRecording ? strings.stopButton : strings.pageTitle
        case .cameraPreview: return FeatureStrings.cameraPreview(l10n.language).pageTitle
        case .scratchpad: return FeatureStrings.scratchpad(l10n.language).pageTitle
        case .shortcuts: return NotchCustomShortcutStrings.localized(l10n.language).title
        }
    }

    private func icon(for item: QuickLauncherItem) -> String {
        switch item {
        case .keepAwake: return keepAwake.isActive ? "bolt.fill" : "bolt"
        case .toggles: return "togglepower"
        case .micMute: return micMute.controlSymbol
        case .screenOCR: return "text.viewfinder"
        case .colorPicker: return "eyedropper"
        case .clipboard: return "doc.on.clipboard"
        case .windowLayout: return "rectangle.3.group"
        case .cleaning: return "keyboard"
        case .homebrew: return "shippingbox"
        case .media: return "photo.on.rectangle.angled"
        case .urlCleaner: return "link"
        case .uninstaller: return "trash"
        case .cleaner: return "sparkle"
        case .screenshot: return "camera.viewfinder"
        case .screenRecorder: return recorder.isRecording ? "stop.circle" : "record.circle"
        case .cameraPreview: return "web.camera"
        case .scratchpad: return "note.text"
        case .shortcuts: return "command"
        }
    }

    private func isActive(_ item: QuickLauncherItem) -> Bool {
        switch item {
        case .keepAwake: return keepAwake.isActive
        case .micMute: return micMute.isMuted
        case .screenRecorder: return recorder.isRecording
        default: return false
        }
    }

    private func iconColor(_ item: QuickLauncherItem) -> Color {
        if item == .micMute, micMute.isMuted { return .red }
        if isActive(item) { return .accentColor }
        return .primary.opacity(0.85)
    }

    private func iconBackground(_ item: QuickLauncherItem, isSelected: Bool, isHovered: Bool) -> Color {
        if notchSize != nil { return .white.opacity(isSelected || isHovered ? 0.14 : 0.065) }
        if isActive(item) { return Color.accentColor.opacity(0.18) }
        if isSelected || isHovered { return Color.primary.opacity(0.1) }
        return Color.primary.opacity(0.07)
    }
}

/// Minimal wrapping layout for the hidden-item chips.
struct FlowLayoutLite: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 380
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
