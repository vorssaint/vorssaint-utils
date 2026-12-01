// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Wallpaper tab in the menu panel.
struct WallpaperSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = WallpaperService.shared
    @Environment(\.notchPresentation) private var inNotch
    @State private var page = 1
    @State private var removalPage = 1
    @State private var isRemovingSources = false
    @State private var showsFolderEditor = false
    @State private var collectionPickerHeight: CGFloat = 20
    @State private var viewerID = UUID()
    var collapsible = true

    private typealias Filter = WallpaperSupport.Filter

    private struct GalleryPosition: Equatable {
        let filter: Filter
        let page: Int
    }

    private static let columnCount = 3
    private static let gridSpacing: CGFloat = 8

    private var text: WallpaperFeatureStrings {
        FeatureStrings.wallpaper(l10n.language)
    }

    private var galleryFilter: Filter { isRemovingSources ? .gallery : service.filter }

    private var allItems: [WallpaperSupport.Entry] {
        service.entries(for: galleryFilter)
    }

    private var pageCount: Int {
        WallpaperSupport.pageCount(itemCount: allItems.count)
    }

    private var currentPage: Int {
        WallpaperSupport.clampedPage(isRemovingSources ? removalPage : page, itemCount: allItems.count)
    }

    private var galleryPosition: GalleryPosition {
        GalleryPosition(filter: galleryFilter, page: currentPage)
    }

    private var pageItems: [WallpaperSupport.Entry] {
        WallpaperSupport.pageSlice(allItems, page: currentPage)
    }

    private var showsEmptyAddAction: Bool {
        allItems.isEmpty && !service.isLoading && galleryFilter != .apple
    }

    var body: some View {
        PanelSection(.wallpaper, title: text.pageTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 8) {
                if showsFolderEditor {
                    WallpaperFolderEditor(
                        service: service, text: text,
                        addRole: galleryFilter.appearance.map(WallpaperFolderRole.init) ?? .gallery,
                        inNotch: inNotch, editLabel: l10n.s.menuEdit, done: { showsFolderEditor = false }
                    )
                } else {
                    if isRemovingSources {
                        removalControls
                    } else {
                        galleryToolbar
                    }

                    status
                    gallery

                    if pageCount > 1 {
                        pager
                    }

                    if !isRemovingSources {
                        Divider()
                        wallpaperControls
                    }
                }
            }
            .controlSize(.small)
            // Keep the last control clear of the scroll view's lower edge.
            .padding(.bottom, 8)
            .onAppear { service.beginViewing(viewerID) }
            .onDisappear {
                isRemovingSources = false
                showsFolderEditor = false
                service.endViewing(viewerID)
            }
            .onChange(of: galleryPosition) { _, position in
                service.preparePageThumbs(for: position.filter, around: position.page)
            }
            .onChange(of: allItems.count) { _, _ in
                goToPage(currentPage)
            }
            .onChange(of: service.ownSources.isEmpty) { _, isEmpty in
                if isEmpty { isRemovingSources = false }
            }
        }
    }

    private var galleryToolbar: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                WallpaperCollectionSegments(
                    selection: collectionSelection, title: text.collection,
                    labels: Filter.allCases.map(text.collectionTitle)
                )
                .id(l10n.language)
                collectionPicker.pickerStyle(.menu).fixedSize()
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                collectionPickerHeight = height
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !showsEmptyAddAction {
                addMenu(titled: false)
            }
        }
    }

    private var collectionSelection: Binding<Filter> {
        Binding(
            get: { service.filter },
            set: { filter in
                page = 1
                service.setFilter(filter)
            }
        )
    }

    private var collectionPicker: some View {
        Picker(text.collection, selection: collectionSelection) {
            ForEach(Filter.allCases) { filter in
                Text(text.collectionTitle(filter)).tag(filter)
            }
        }
        .labelsHidden()
        .accessibilityLabel(text.collection)
    }

    @ViewBuilder
    private func addMenu(titled: Bool) -> some View {
        let menu = Menu {
            if galleryFilter.appearance == nil {
                Button {
                    service.addImages(inNotch: inNotch)
                } label: {
                    Label(text.addImage + "…", systemImage: "photo")
                }
            }
            Button {
                service.addFolder(inNotch: inNotch, for: galleryFilter.appearance.map(WallpaperFolderRole.init) ?? .gallery)
            } label: {
                Label(text.addAppearanceFolders, systemImage: "folder")
            }
        } label: {
            if titled {
                Label(text.addWallpapers, systemImage: "plus")
            } else {
                Label(text.addWallpapers, systemImage: "plus")
                    .labelStyle(.iconOnly)
            }
        }
        .menuIndicator(titled ? .visible : .hidden)
        .help(text.addWallpapers)
        .accessibilityLabel(text.addWallpapers)
        if titled {
            menu.fixedSize()
        } else {
            menu.menuStyle(.borderlessButton)
                .fixedSize()
                .frame(width: 32, height: collectionPickerHeight)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private var removalControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(text.managePictures)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button(text.doneRemoving) { isRemovingSources = false }
                    .buttonStyle(.bordered)
            }

            let sources = service.removableChipSources
            if !sources.isEmpty {
                Menu {
                    ForEach(sources) { source in
                        Button(role: .destructive) {
                            service.removeOwnSource(source)
                        } label: {
                            Label(source.title, systemImage: source.isReachable
                                  ? (source.isFolder ? "folder" : "photo")
                                  : "exclamationmark.triangle")
                        }
                    }
                } label: {
                    Label(text.removeSource, systemImage: "folder.badge.minus")
                }
                .fixedSize()
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if service.isDownloading {
            HStack(spacing: 8) {
                ProgressView()
                Text(text.downloading)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if let error = service.lastError {
            Label(error, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if service.folderAddFailed {
            Label(text.couldNotAddFolders, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let unavailable = service.unavailableAppearance, galleryFilter.appearance == unavailable,
                  !allItems.isEmpty {
            Label(text.noAppearancePictures, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var gallery: some View {
        if allItems.isEmpty {
            VStack(spacing: 8) {
                if service.isLoading {
                    ProgressView()
                        .accessibilityLabel(text.collection)
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.title2)
                        .accessibilityHidden(true)
                    Text(emptyMessage)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)

                    if let unavailable = service.unavailableAppearance, galleryFilter.appearance == unavailable {
                        Text(text.keepsCurrentWallpaper)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                    }

                    if showsEmptyAddAction && !isRemovingSources {
                        if let appearance = galleryFilter.appearance {
                            if service.hasFolders(for: appearance) {
                                Button(text.manageFolders) { showsFolderEditor = true }
                            } else {
                                Button(text.addAppearanceFolders) {
                                    service.addFolder(inNotch: inNotch, for: WallpaperFolderRole(appearance))
                                }
                            }
                        } else {
                            addMenu(titled: true)
                        }
                    }
                }
            }
            .foregroundStyle(.secondary)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 112)
        } else {
            let itemCount = pageCount > 1 ? WallpaperSupport.pageSize : allItems.count
            let rows = (itemCount + Self.columnCount - 1) / Self.columnCount
            let height = CGFloat(rows) * WallpaperThumbnailView.cellHeight + CGFloat(rows - 1) * Self.gridSpacing

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: Self.gridSpacing), count: Self.columnCount),
                spacing: Self.gridSpacing
            ) {
                ForEach(pageItems) { entry in
                    WallpaperThumbButton(
                        entry: entry,
                        isApplied: service.appliedPath == entry.imageURL.standardizedFileURL.path,
                        thumbEpoch: service.thumbEpoch,
                        isRemoving: isRemovingSources,
                        canRemove: galleryFilter.appearance == nil && service.canRemoveFromGallery(entry),
                        appliesEnabled: !service.isApplying && !service.isLoading,
                        removeLabel: text.removeAdded,
                        action: { service.apply(entry) },
                        onRemove: { service.removeOwnEntry(entry) }
                    )
                }
            }
            .frame(height: height, alignment: .top)
        }
    }

    private var pager: some View {
        HStack(spacing: 8) {
            pageButton("chevron.backward", label: text.previousPage, offset: -1)
            Text("\(currentPage) / \(pageCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            pageButton("chevron.forward", label: text.nextPage, offset: 1)
        }
        .frame(maxWidth: .infinity)
    }

    private func pageButton(_ symbol: String, label: String, offset: Int) -> some View {
        let target = currentPage + offset
        return Button {
            goToPage(target)
        } label: {
            Label(label, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(target < 1 || target > pageCount)
        .help(label)
    }

    private func goToPage(_ target: Int) {
        if isRemovingSources {
            removalPage = target
        } else {
            page = target
        }
    }

    private var wallpaperControls: some View {
        WallpaperShuffleControls(
            enabled: Binding(get: { service.shuffleEnabled }, set: service.setShuffleEnabled),
            minutes: Binding(get: { service.shuffleMinutes }, set: service.setShuffleMinutes),
            text: text,
            shuffleHelp: service.followsSystemAppearance ? text.appearanceShuffleHelp : text.shuffleHelp,
            shuffleCollection: shuffleCollection,
            followingAppearance: service.systemAppearance.flatMap { appearance in
                service.hasFolders(for: appearance) && service.unavailableAppearance != appearance
                    ? text.appearanceTitle(appearance) : nil
            },
            locale: l10n.language.formattingLocale(),
            cancelLabel: l10n.s.uninstallerCancel
        ) {
            optionsMenu
        }
    }

    private var shuffleCollection: String? {
        let source = service.shuffleFilter
        if let appearance = source.appearance, service.unavailableAppearance == appearance { return nil }
        return service.followsSystemAppearance || service.filter.appearance != nil ? text.collectionTitle(source) : nil
    }

    private var optionsMenu: some View {
        Menu {
            Toggle(text.applyAllDisplays, isOn: Binding(
                get: { service.applyAllDisplays },
                set: { service.applyAllDisplays = $0 }
            ))
            Toggle(text.followSystemAppearance, isOn: Binding(
                get: { service.followsSystemAppearance },
                set: service.setFollowsSystemAppearance
            ))
            Button(text.manageFolders) { showsFolderEditor = true }
            Button(text.managePictures) {
                removalPage = 1
                isRemovingSources = true
            }
            .disabled(service.entries(for: .gallery).isEmpty && service.removableChipSources.isEmpty)

            Divider()
            Button {
                service.openSystemWallpaperSettings()
            } label: {
                Label(text.openSystemSettings, systemImage: "arrow.up.right")
            }
        } label: {
            // An inline symbol uses the same native control height as the interval text.
            Text(Image(systemName: "ellipsis.circle"))
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help(text.options)
        .accessibilityLabel(text.options)
    }

    private var emptyMessage: String {
        switch galleryFilter {
        case .all: return text.emptyAll
        case .gallery: return text.emptyOwn
        case .light, .dark:
            if let appearance = galleryFilter.appearance, service.hasFolders(for: appearance) {
                return text.noAppearancePictures
            }
            return text.emptyAll
        case .apple: return text.emptyApple
        }
    }
}

private struct WallpaperCollectionSegments: NSViewRepresentable {
    typealias Filter = WallpaperSupport.Filter

    @Binding var selection: Filter
    let title: String
    let labels: [String]

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: context.coordinator,
                                         action: #selector(Coordinator.choose(_:)))
        control.controlSize = .small
        control.segmentDistribution = .fit
        control.setAccessibilityLabel(title)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        control.selectedSegment = Filter.allCases.firstIndex(of: selection) ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var selection: Binding<Filter>

        init(selection: Binding<Filter>) { self.selection = selection }

        @objc func choose(_ control: NSSegmentedControl) {
            let cases = Filter.allCases
            guard cases.indices.contains(control.selectedSegment) else { return }
            selection.wrappedValue = cases[control.selectedSegment]
        }
    }
}

private struct WallpaperShuffleControls<Options: View>: View {
    @Binding var enabled: Bool
    @Binding var minutes: Int
    let text: WallpaperFeatureStrings
    let shuffleHelp: String
    let shuffleCollection: String?
    let followingAppearance: String?
    let locale: Locale
    let cancelLabel: String
    @ViewBuilder let options: () -> Options
    @State private var editsCustomInterval = false
    @State private var draft = ""

    private var validDraft: Int? {
        guard let value = Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)),
              WallpaperShuffle.validMinutes.contains(value) else { return nil }
        return value
    }

    private var customRange: String {
        let bounds = WallpaperShuffle.validMinutes
        let number = IntegerFormatStyle<Int>.number.locale(locale)
        return "\(bounds.lowerBound.formatted(number)) - \(bounds.upperBound.formatted(number))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                controlsRow(showsInterval: true)
                VStack(alignment: .trailing, spacing: 8) {
                    controlsRow(showsInterval: false)
                    if enabled || followingAppearance != nil { shuffleDetails }
                }
            }

            if enabled && editsCustomInterval {
                customEditor
            }
        }
        .onChange(of: enabled) { _, isEnabled in
            if !isEnabled { closeEditor() }
        }
    }

    private func controlsRow(showsInterval: Bool) -> some View {
        HStack(spacing: 8) {
            Toggle(text.shuffle, isOn: $enabled)
                .toggleStyle(.switch)
                .font(.subheadline)
                .fixedSize()
                .help(shuffleHelp)
                .accessibilityHint(shuffleHelp)

            Spacer(minLength: 0)

            if showsInterval {
                shuffleDetails
            }

            options()
        }
    }

    private var intervalMenu: some View {
        Menu {
            ForEach(WallpaperShuffle.presets, id: \.self) { preset in
                let label = durationLabel(preset)
                Button {
                    minutes = preset
                    closeEditor()
                } label: {
                    if minutes == preset {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(label)
                    }
                }
            }

            Divider()
            Button(text.shuffleCustom) {
                draft = String(minutes)
                editsCustomInterval = true
            }
        } label: {
            Text(intervalLabel)
        }
        .fixedSize()
        .help(text.shuffleInterval)
        .accessibilityLabel(text.shuffleInterval)
        .accessibilityValue(intervalLabel)
    }

    private var intervalLabel: String {
        let duration = durationLabel(minutes)
        return shuffleCollection.map { "\($0) · \(duration)" } ?? duration
    }

    @ViewBuilder
    private var shuffleDetails: some View {
        if enabled {
            intervalMenu
        } else if let followingAppearance {
            Text(String(format: text.followingAppearance, followingAppearance))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var customEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(text.shuffleMinutes)
                    .font(.subheadline)
                    .accessibilityHidden(true)
                TextField(text.shuffleMinutes, text: $draft)
                    .accessibilityHint(customRange)
                    .onSubmit(applyDraft)

                Button(text.shuffleApply, action: applyDraft)
                    .buttonStyle(.bordered)
                    .disabled(validDraft == nil)

                Button(action: closeEditor) {
                    Text(Image(systemName: "xmark"))
                }
                .buttonStyle(.bordered)
                .help(cancelLabel)
                .accessibilityLabel(cancelLabel)
            }

            if validDraft == nil {
                Text(customRange)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onExitCommand(perform: closeEditor)
    }

    private func applyDraft() {
        guard let validDraft else { return }
        minutes = validDraft
        closeEditor()
    }

    private func closeEditor() {
        editsCustomInterval = false
    }

    private func durationLabel(_ minutes: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .short
        return formatter.string(from: TimeInterval(minutes * 60)) ?? String(minutes)
    }
}

private struct WallpaperThumbButton: View {
    let entry: WallpaperSupport.Entry
    let isApplied: Bool
    let thumbEpoch: Int
    let isRemoving: Bool
    let canRemove: Bool
    let appliesEnabled: Bool
    let removeLabel: String
    let action: () -> Void
    let onRemove: () -> Void
    @State private var image: NSImage?
    @State private var isHovered = false

    // A generation bump restarts loading even if the thumbnail still has the same path.
    private var taskID: String { "\(entry.previewURL.path)#\(thumbEpoch)" }

    var body: some View {
        Group {
            if isRemoving {
                Button(role: .destructive, action: onRemove) {
                    thumbnail
                }
                .help(entry.title)
                .accessibilityLabel(Text("\(entry.title), \(removeLabel)"))
            } else {
                Button(action: action) {
                    thumbnail
                }
                .disabled(!appliesEnabled)
                .help(entry.title)
                .accessibilityLabel(entry.title)
                .accessibilityAddTraits(isApplied ? .isSelected : [])
                .contextMenu {
                    if canRemove {
                        Button(removeLabel, role: .destructive, action: onRemove)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onAppear {
            if image == nil, let cached = WallpaperThumbnailCache.image(for: entry.previewURL) {
                image = cached
            }
        }
        .task(id: taskID) {
            let url = entry.previewURL
            let generation = WallpaperThumbnailCache.snapshotGeneration()
            if let cached = WallpaperThumbnailCache.image(for: url) {
                image = cached
                return
            }
            let loaded = await WallpaperThumbnailCache.load(url: url, generation: generation)
            guard !Task.isCancelled, WallpaperThumbnailCache.matchesGeneration(generation) else { return }
            image = loaded
        }
    }

    private var thumbnail: some View {
        WallpaperThumbnailView(image: image)
            .overlay {
                RoundedRectangle(cornerRadius: WallpaperThumbnailView.cornerRadius)
                    .strokeBorder(borderColor, lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if isRemoving || isApplied {
                    Image(systemName: isRemoving ? "minus" : "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(isRemoving ? Color.red : Color.black.opacity(0.78), in: Circle())
                        .padding(4)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: WallpaperThumbnailView.cornerRadius))
            .accessibilityHidden(true)
    }

    private var borderColor: Color {
        if isRemoving { return isHovered ? .red : .clear }
        if isApplied { return .accentColor }
        return isHovered && appliesEnabled ? .primary.opacity(0.6) : .clear
    }
}
