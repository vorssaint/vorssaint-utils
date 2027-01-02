// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The Features hub. Install or uninstall each feature, grouped in plain
/// language: uninstalling removes it from the whole app (Settings, panel,
/// menu bar, shortcuts) and stops its work; its configuration is kept for
/// its return. The Permissions tab is the transparency portal: what each system
/// permission does, which features use it right now, and a gentle nudge when
/// one is granted with nothing using it.
struct FeatureHubSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var router = SettingsRouter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: Tab = .features
    @State private var searchQuery = ""
    @AppStorage(DefaultsKey.featureHubCategoryFilter) private var categoryFilter = "all"
    @AppStorage(DefaultsKey.featureHubStatusFilter) private var statusFilter = "all"
    @AppStorage(DefaultsKey.featureHubSortOrder) private var sortOrder = FeatureCatalogSortOrder.defaultOrder.rawValue
    @AppStorage(DefaultsKey.featureHubLayout) private var layout = FeatureCatalogLayout.cards.rawValue
    @State private var confirmingPreset: FeaturePreset?
    @State private var confirmingUninstallAll = false
    @State private var confirmingNeverUsedUninstall = false
    /// Tracks the feature-target request currently being revealed, so a
    /// delayed retry from an older request cannot act after a newer one has
    /// already taken over (same convention as `SettingsSectionFocusModifier`).
    @State private var revealID = UUID()
    /// The row briefly tinted after a search or Command Bar selection lands
    /// on it, mirroring the section highlight `SettingsSectionFocusModifier`
    /// gives an ordinary page anchor.
    @State private var highlightedFeature: AppFeature?
    @State private var expandedGroups = Set(FeatureGroup.allCases)
    @State private var islandExtensionsExpanded = true
    @State private var showsRecommendationSurvey = false
    /// Installed switches never once turned on, read when the page appears
    /// and after every install change rather than on every redraw.
    @State private var neverUsed: [AppFeature] = []
    /// The batch just uninstalled from that card, kept for its Undo.
    @State private var recentlyUninstalled: [AppFeature] = []

    /// Below this, the offer would be more to read than it saves.
    private static let neverUsedMinimum = 3

    private enum Tab { case features, permissions }

    private var hub: FeatureHubStrings { FeatureStrings.hub(l10n.language) }
    private var catalog: FeatureCatalogStrings { FeatureStrings.featureCatalog(l10n.language) }

    private func clearFilters() {
        searchQuery = ""
        categoryFilter = "all"
        statusFilter = FeatureCatalogStatusFilter.all.rawValue
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matchingFeatures: Set<AppFeature> {
        let category = FeatureGroup(rawValue: categoryFilter)
        return Set(FeatureCatalogQuery.filter(
            AppFeature.allCases,
            text: searchQuery,
            category: category,
            status: FeatureCatalogStatusFilter(rawValue: statusFilter) ?? .all,
            searchTerms: { feature in
                [feature.hubTitle(l10n.s, hub: hub),
                 feature.hubDescription(hub),
                 feature.group.rawValue,
                 groupTitle(feature.group),
                 feature.permissions.map { $0.name(hub) }.joined(separator: " ")]
                    .joined(separator: " ")
            },
            isInstalled: { $0.isAvailable },
            isEnabled: featureIsEnabled))
    }

    private var hasCatalogFilter: Bool {
        isSearching || categoryFilter != "all" || statusFilter != FeatureCatalogStatusFilter.all.rawValue
    }

    private var selectedLayout: FeatureCatalogLayout {
        FeatureCatalogLayout(rawValue: layout) ?? .cards
    }

    private func featureIsEnabled(_ feature: AppFeature) -> Bool {
        if feature == .keepAwake { return KeepAwakeManager.shared.isActive }
        return feature.enabledKeys.contains { UserDefaults.standard.bool(forKey: $0) }
    }

    private func orderedFeatures(in group: FeatureGroup, from matches: Set<AppFeature>) -> [AppFeature] {
        let members = AppFeature.features(in: group).filter(matches.contains)
        return FeatureCatalogQuery.sort(
            members,
            by: FeatureCatalogSortOrder(rawValue: sortOrder) ?? .defaultOrder,
            isInstalled: { $0.isAvailable },
            title: { $0.hubTitle(l10n.s, hub: hub) })
    }

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onAppear {
                    refreshNeverUsed()
                    revealPendingFeatureTarget(using: proxy)
                }
                .onChange(of: router.requestID) { _, _ in revealPendingFeatureTarget(using: proxy) }
                .onChange(of: features.revision) { _, _ in refreshNeverUsed() }
        }
        .sheet(isPresented: $showsRecommendationSurvey) {
            FeatureRecommendationSurvey(
                onExit: { showsRecommendationSurvey = false },
                onApply: { recommendation in
                    FeatureRuntime.shared.setAvailable(Array(recommendation), true)
                    showsRecommendationSurvey = false
                })
                // Fits inside the smallest Settings window.
                .frame(width: 740, height: 500)
        }
        .confirmationDialog(
            confirmingUninstallAll ? hub.uninstallAllButton : hub.neverUsedUninstall,
            isPresented: Binding(
                get: { confirmingUninstallAll || confirmingNeverUsedUninstall },
                set: {
                    if !$0 {
                        confirmingUninstallAll = false
                        confirmingNeverUsedUninstall = false
                    }
                }),
            titleVisibility: .visible) {
            if confirmingUninstallAll {
                Button(hub.uninstallAllButton, role: .destructive) {
                    confirmingUninstallAll = false
                    FeatureRuntime.shared.setAllAvailable(false)
                }
            } else {
                Button(hub.neverUsedUninstall, role: .destructive, action: uninstallNeverUsed)
            }
            Button(hub.presetConfirmCancel, role: .cancel) {}
        } message: {
            Text(confirmingUninstallAll ? hub.uninstallAllButton : hub.neverUsedTitle)
        }
    }

    private var content: some View {
        // These few cards contain many variable-height rows. Measure them
        // eagerly so scrolling cannot re-estimate distant cards and re-anchor
        // the viewport in the lazy layout loop reported in #2311 and #2642.
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                self.featureHubHeader
                if tab == .features {
                    self.featureCatalog
                } else {
                    SettingsCard {
                        PermissionsPortalSections(hub: hub)
                    }
                }
            }
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
        // Include the scroll view's document height in this transaction;
        // animating that height would constrain an immediate notice adjustment
        // against the old bottom limit for the duration of the animation.
        .animation(nil, value: features.needsRestartToUnload)
        .animation(nil, value: neverUsed)
        .animation(nil, value: recentlyUninstalled)
        .alert(confirmingPreset.map { presetName($0) } ?? "",
               isPresented: Binding(get: { confirmingPreset != nil },
                                    set: { if !$0 { confirmingPreset = nil } }),
               presenting: confirmingPreset) { preset in
            Button(hub.presetConfirmApply) {
                withAnimation(.easeOut(duration: 0.22)) {
                    FeatureRuntime.shared.apply(preset)
                }
            }
            Button(hub.presetConfirmCancel, role: .cancel) {}
        } message: { preset in
            Text([presetDescription(preset),
                  String(format: hub.presetConfirmFormat, presetName(preset))].joined(separator: "\n\n"))
        }
    }

    private var featureHubHeader: some View {
        // Keep the header's identity stable when the notice changes.
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Picker(hub.pageTitle, selection: $tab) {
                        Text(hub.tabFeatures).tag(Tab.features)
                        Text(hub.tabPermissions).tag(Tab.permissions)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 0)
                    if tab == .features { installedMenu }
                }
                if tab == .features {
                    HStack(spacing: 8) {
                        self.featureSearchField
                        self.catalogControls
                    }
                }
            }
            if features.needsRestartToUnload {
                restartCard
            }
            if tab == .features && !self.isSearching {
                neverUsedCard
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { FeatureHubScrollAnchor() }
    }

    @ViewBuilder
    private var featureCatalog: some View {
        let matches = self.matchingFeatures
        if !self.hasCatalogFilter {
            startingPointsCard
        }
        ForEach(FeatureGroup.featureHubDisplayOrder, id: \.self) { group in
            if AppFeature.features(in: group).contains(where: matches.contains) {
                if group == .dynamicIsland {
                    dynamicIslandCard
                } else {
                    groupCard(group)
                }
            }
        }
        if matches.isEmpty {
            ContentUnavailableView {
                Label(catalog.noMatchesTitle, systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(catalog.noMatchesDescription)
            } actions: {
                Button(catalog.clearFilters, action: clearFilters)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        }
        if !self.hasCatalogFilter {
            VStack(alignment: .leading, spacing: 4) {
                Text(hub.footerNote)
                Text(hub.energyHelp)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Consumes a pending Feature Hub target: switches off the Permissions
    /// tab if needed and scrolls the requested row into view. Retried once
    /// after the first run-loop turn, the same allowance
    /// `SettingsSectionFocusModifier` gives a freshly installed Form to
    /// register its row identities.
    private func revealPendingFeatureTarget(using proxy: ScrollViewProxy) {
        guard let request = router.pendingFeatureTarget else { return }
        router.consumeFeatureTarget(id: request.id)
        revealID = request.id
        // A filter left on would keep the requested row off the page.
        clearFilters()
        if tab == .permissions { tab = .features }
        if request.feature.group == .dynamicIsland {
            if request.feature != .notch { islandExtensionsExpanded = true }
        } else {
            expandedGroups.insert(request.feature.group)
        }
        DispatchQueue.main.async {
            guard self.revealID == request.id else { return }
            proxy.scrollTo(request.feature.group, anchor: .top)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard self.revealID == request.id else { return }
                reveal(request.feature, using: proxy)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    guard self.revealID == request.id else { return }
                    reveal(request.feature, using: proxy)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    guard self.revealID == request.id else { return }
                    clearHighlight()
                }
            }
        }
    }

    private func reveal(_ feature: AppFeature, using proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo(feature, anchor: .center)
            highlightedFeature = feature
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo(feature, anchor: .center)
                highlightedFeature = feature
            }
        }
    }

    private func clearHighlight() {
        if reduceMotion {
            highlightedFeature = nil
        } else {
            withAnimation(.easeOut(duration: 0.25)) {
                highlightedFeature = nil
            }
        }
    }

    private var featureSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(hub.searchPlaceholder, text: $searchQuery)
                .textFieldStyle(.plain)
                .onExitCommand { searchQuery = "" }
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.s.urlCleanerClearButton)
            }
        }
        .padding(7)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }

    private var restartCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
            Text(hub.restartNote)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(hub.restartButton) {
                FeatureRuntime.shared.relaunchApp()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .background(Color.accentColor.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The tally, opening the two bulk actions.
    private var installedMenu: some View {
        Menu(String(format: hub.activeCountFormat,
                    features.availableCount, features.installableCount)) {
            Button(hub.installAllButton) { FeatureRuntime.shared.setAllAvailable(true) }
                .disabled(features.availableCount == features.installableCount)
            Button(hub.uninstallAllButton) { confirmingUninstallAll = true }
                .disabled(features.availableCount == 0)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// The filters in use, named on the menu's button so a short list never
    /// looks like the whole catalog.
    private var activeFilterTitle: String? {
        let titles = [FeatureGroup(rawValue: categoryFilter).map { groupTitle($0) },
                      statusFilter == FeatureCatalogStatusFilter.all.rawValue ? nil
                          : FeatureCatalogStatusFilter(rawValue: statusFilter).map { catalog.title($0) }]
            .compactMap { $0 }
        return titles.isEmpty ? nil : titles.joined(separator: ", ")
    }

    private var catalogControls: some View {
        HStack(spacing: 8) {
            Menu {
                Picker(catalog.category, selection: $categoryFilter) {
                    Text(catalog.allCategories).tag("all")
                    Divider()
                    ForEach(FeatureGroup.featureHubDisplayOrder, id: \.rawValue) { group in
                        Text(groupTitle(group)).tag(group.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Picker(catalog.status, selection: $statusFilter) {
                    ForEach(FeatureCatalogStatusFilter.allCases) { filter in
                        Text(catalog.title(filter)).tag(filter.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Picker(catalog.sort, selection: $sortOrder) {
                    ForEach(FeatureCatalogSortOrder.allCases) { order in
                        Text(catalog.title(order)).tag(order.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Divider()
                Button(catalog.clearFilters, action: clearFilters)
                    .disabled(!hasCatalogFilter)
            } label: {
                if let activeFilterTitle {
                    Label(activeFilterTitle, systemImage: "line.3.horizontal.decrease.circle.fill")
                        .labelStyle(.titleAndIcon)
                } else {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
            .fixedSize()
            .help([catalog.category, catalog.status, catalog.sort].joined(separator: ", "))
            .accessibilityLabel(activeFilterTitle
                ?? [catalog.category, catalog.status, catalog.sort].joined(separator: ", "))
            Picker(catalog.layout, selection: $layout) {
                ForEach(FeatureCatalogLayout.allCases) { option in
                    Image(systemName: option.symbolName)
                        .accessibilityLabel(catalog.title(option))
                        .help(catalog.title(option))
                        .tag(option.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    /// Two ways to choose without reading the whole catalog: a short survey,
    /// or a ready-made set. Nobody arrives wanting 80 decisions.
    private var startingPointsCard: some View {
        SettingsCard {
            if FeatureRecommendationEngine.isBroadEnough {
                SettingsRow(symbol: "sparkles", title: catalog.surveyTitle,
                            caption: catalog.surveyDescription) {
                    Button(catalog.surveyButton) { showsRecommendationSurvey = true }
                }
                Divider().padding(.leading, settingsRowTextInset)
            }
            SettingsRow(symbol: "shippingbox", title: hub.presetsTitle, caption: hub.presetsCaption) {
                Menu(hub.presetApplyButton) {
                    ForEach(FeaturePreset.allCases) { preset in
                        Button { confirmingPreset = preset } label: {
                            Label(presetName(preset), systemImage: preset.symbolName)
                        }
                    }
                }
                .fixedSize()
            }
        }
    }

    /// Installed switches that were never once turned on, offered as one
    /// batch. People come to this page to manage the app, so the offer waits
    /// here instead of interrupting anywhere else. Keep ends it for these
    /// features, and Undo puts back exactly what left.
    @ViewBuilder
    private var neverUsedCard: some View {
        if !recentlyUninstalled.isEmpty {
            SettingsCard {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(hub.footerNote)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(l10n.s.menuUndo, action: undoNeverUsedUninstall)
                }
            }
        } else if neverUsed.count >= Self.neverUsedMinimum {
            SettingsCard(title: hub.neverUsedTitle) {
                Text(String(format: hub.neverUsedMessageFormat,
                            neverUsed.map { $0.hubTitle(l10n.s, hub: hub) }.joined(separator: ", ")))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(hub.neverUsedKeep, action: keepNeverUsed)
                    Button(hub.neverUsedUninstall) { confirmingNeverUsedUninstall = true }
                }
            }
        }
    }

    private func refreshNeverUsed() {
        neverUsed = FeatureRuntime.shared.neverSwitchedOnFeatures()
    }

    private func uninstallNeverUsed() {
        // Read again at the click: a switch turned on in the panel since the
        // page appeared takes its feature out of the batch.
        let stillUnused = Set(FeatureRuntime.shared.neverSwitchedOnFeatures())
        let batch = neverUsed.filter(stillUnused.contains)
        guard !batch.isEmpty else {
            refreshNeverUsed()
            return
        }
        recentlyUninstalled = batch
        withAnimation(.easeOut(duration: 0.22)) {
            FeatureRuntime.shared.setAvailable(batch, false)
        }
    }

    /// Changing one's mind is also an answer to the offer, so the features
    /// that come back are kept and never offered again. None of them was
    /// ever on, and the reinstall leaves their switches off too.
    private func undoNeverUsedUninstall() {
        let batch = recentlyUninstalled
        recentlyUninstalled = []
        FeatureRuntime.shared.keep(batch)
        withAnimation(.easeOut(duration: 0.22)) {
            FeatureRuntime.shared.setAvailable(batch, true, enablingFirstInstalls: false)
        }
    }

    private func keepNeverUsed() {
        FeatureRuntime.shared.keep(neverUsed)
        withAnimation(.easeOut(duration: 0.22)) {
            refreshNeverUsed()
        }
    }

    private func presetName(_ preset: FeaturePreset) -> String {
        switch preset {
        case .essential: return hub.presetEssentialName
        case .windows: return hub.presetWindowsName
        case .battery: return hub.presetBatteryName
        }
    }

    private func presetDescription(_ preset: FeaturePreset) -> String {
        switch preset {
        case .essential: return hub.presetEssentialDesc
        case .windows: return hub.presetWindowsDesc
        case .battery: return hub.presetBatteryDesc
        }
    }

    /// The island stays near the top, with its additions in a group the user
    /// can close when they want a shorter catalog.
    private var dynamicIslandCard: some View {
        let members = orderedFeatures(in: .dynamicIsland, from: matchingFeatures)
        let installed = members.filter(\.isAvailable).count
        return SettingsCard {
            groupHeader(.dynamicIsland, installed: installed, total: members.count)
            if members.contains(.notch) {
                featureRows([.notch])
            }
            DisclosureGroup(
                FeatureStrings.notch(l10n.language).modules,
                isExpanded: $islandExtensionsExpanded
            ) {
                if islandExtensionsExpanded {
                    featureRows(members.filter { $0 != .notch })
                }
            }
        }
        .id(FeatureGroup.dynamicIsland)
    }

    /// Groups start open and are measured before scrolling begins.
    /// Closing a group removes its feature rows until the user reopens it.
    private func groupCard(_ group: FeatureGroup) -> some View {
        let members = orderedFeatures(in: group, from: matchingFeatures)
        let installed = members.filter(\.isAvailable).count
        return SettingsCard {
            DisclosureGroup(isExpanded: Binding(
                get: { expandedGroups.contains(group) },
                set: { expanded in
                    if expanded { expandedGroups.insert(group) }
                    else { expandedGroups.remove(group) }
                }
            )) {
                if expandedGroups.contains(group) {
                    featureRows(members)
                    if group == .monitor,
                       !FeatureVisibilitySupport.monitorFeatures.contains(where: \.isAvailable) {
                        Text(hub.monitorAllOffNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } label: {
                groupHeader(group, installed: installed, total: members.count)
            }
        }
        .id(group)
    }

    @ViewBuilder
    private func featureRows(_ members: [AppFeature]) -> some View {
        if selectedLayout == .cards {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)],
                      alignment: .leading, spacing: 12) {
                ForEach(members, id: \.self) { feature in
                    FeatureHubRow(feature: feature, hub: hub, layout: .cards,
                                  isHighlighted: highlightedFeature == feature)
                        .id(feature)
                }
            }
        } else {
            VStack(spacing: 7) {
                ForEach(members, id: \.self) { feature in
                    FeatureHubRow(feature: feature, hub: hub, layout: .list,
                                  isHighlighted: highlightedFeature == feature)
                        .id(feature)
                }
            }
        }
    }

    private func groupHeader(_ group: FeatureGroup, installed: Int, total: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: group.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(groupTitle(group)).font(.headline)
            Spacer(minLength: 12)
            Text("\(installed)/\(total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            InstalledShareBar(installed: installed, total: total)
                .controlSize(.small)
                .frame(width: 64)
        }
    }

    private func groupTitle(_ group: FeatureGroup) -> String {
        switch group {
        case .windowsDock: return hub.groupWindowsDock
        case .mouseKeyboard: return hub.groupMouseKeyboard
        case .clipboardFiles: return hub.groupClipboardFiles
        case .sound: return hub.groupSound
        case .energyDisplay: return hub.groupEnergyDisplay
        case .tools: return hub.groupTools
        case .dynamicIsland: return FeatureStrings.notch(l10n.language).title
        case .monitor: return hub.groupMonitor
        }
    }
}

/// A notice above the viewport can change height without moving the row the
/// user is working on. SwiftUI's ID-based position only keeps an entire card
/// visible; cards taller than the viewport need the exact pixel offset.
private struct FeatureHubScrollAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ view: AnchorView, context: Context) { view.schedule() }
    static func dismantleNSView(_ view: AnchorView, coordinator: ()) { view.stop() }

    final class AnchorView: NSView {
        private struct Geometry {
            let prefixBottom: CGFloat
            let documentSize: NSSize
            let viewport: NSRect
            var bottomClamp: NSRect?
            var headerResized = false
            var pendingShrink: (delta: CGFloat, originalY: CGFloat)?
        }
        private weak var scroll: NSScrollView?
        private var observer: NSObjectProtocol?
        private var frameObservers: [NSObjectProtocol] = []
        private var geometry: Geometry?
        private var adjustment: DispatchWorkItem?
        private var restoring = false

        deinit {
            adjustment?.cancel()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            for token in frameObservers { NotificationCenter.default.removeObserver(token) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            schedule()
        }
        override func setFrameSize(_ newSize: NSSize) {
            if newSize.height != frame.height { geometry?.headerResized = true }
            super.setFrameSize(newSize)
            schedule()
        }

        func schedule() {
            guard adjustment == nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.restore() }
            adjustment = work
            DispatchQueue.main.async(execute: work)
        }

        private func readGeometry() -> Geometry? {
            guard let scroll, let document = scroll.documentView else { return nil }
            return Geometry(prefixBottom: convert(bounds, to: document).maxY,
                            documentSize: document.frame.size,
                            viewport: scroll.contentView.bounds)
        }

        private func scrolled() {
            guard !restoring, let current = readGeometry() else { return }
            if let previous = geometry,
               previous.documentSize != current.documentSize
                || previous.prefixBottom != current.prefixBottom {
                // Remember the actual clamp. If a second layout grows the
                // document before restore(), its new limit cannot tell us
                // how far AppKit already moved the viewport.
                if current.viewport.minY < previous.viewport.minY,
                   current.viewport == scroll?.contentView.constrainBoundsRect(previous.viewport) {
                    geometry?.bottomClamp = current.viewport
                }
                schedule()
                return
            }
            geometry = current
        }

        private func restore() {
            guard let enclosing = enclosingScrollView,
                  let document = enclosing.documentView else { stop(); return }
            if scroll !== enclosing {
                if let observer { NotificationCenter.default.removeObserver(observer) }
                for token in frameObservers { NotificationCenter.default.removeObserver(token) }
                scroll = enclosing
                geometry = nil
                enclosing.contentView.postsBoundsChangedNotifications = true
                observer = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: enclosing.contentView, queue: .main
                ) { [weak self] _ in self?.scrolled() }
                // A height-only resize can leave the scroll origin and
                // the document unchanged. Refresh the viewport size too.
                frameObservers = [document, enclosing.contentView].map { view in
                    view.postsFrameChangedNotifications = true
                    return NotificationCenter.default.addObserver(
                        forName: NSView.frameDidChangeNotification,
                        object: view, queue: .main
                    ) { [weak self] _ in self?.schedule() }
                }
            }
            var pendingGeometry: Geometry?
            defer {
                geometry = pendingGeometry ?? readGeometry()
                adjustment = nil
            }
            enclosing.layoutSubtreeIfNeeded()
            guard let previous = geometry, let current = readGeometry(),
                  previous.viewport.minY >= previous.prefixBottom,
                  previous.viewport.size == current.viewport.size,
                  previous.documentSize.width == current.documentSize.width else { return }
            let clip = enclosing.contentView
            let expected = clip.constrainBoundsRect(previous.bottomClamp ?? previous.viewport)
            // Keep an intentional scroll or navigation performed after the
            // snapshot, while accepting the document's automatic bottom clamp.
            guard abs(current.viewport.minY - expected.minY) < 0.5,
                  abs(current.viewport.minX - expected.minX) < 0.5 else { return }
            let delta = current.prefixBottom - previous.prefixBottom
            let headerReturned = previous.headerResized && previous.bottomClamp != nil
            guard abs(delta) > 0.01 || headerReturned else {
                // A group can shrink independently of the header. Accept
                // the new viewport, keeping the old offset only for a
                // matching header measurement on this same document size.
                let shrink = current.documentSize.height - previous.documentSize.height
                if previous.bottomClamp != nil, shrink < 0 {
                    pendingGeometry = current
                    pendingGeometry?.pendingShrink = (shrink, previous.viewport.minY)
                }
                return
            }
            var target = previous.viewport
            if let shrink = previous.pendingShrink, previous.documentSize == current.documentSize,
               abs(shrink.delta - delta) < 0.5 {
                target.origin.y = shrink.originalY
            }
            target.origin.y += delta
            let constrained = clip.constrainBoundsRect(target)
            if delta > 0,
               current.documentSize.height == previous.documentSize.height,
               target.minY > constrained.minY + 0.5 {
                // The prefix can resize before SwiftUI grows its document.
                // Keep the snapshot until that frame change permits the new
                // offset, instead of losing it against the old bottom limit.
                pendingGeometry = previous
                return
            }
            restoring = true
            clip.scroll(to: constrained.origin)
            enclosing.reflectScrolledClipView(clip)
            restoring = false
        }

        func stop() {
            adjustment?.cancel()
            adjustment = nil
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            for token in frameObservers { NotificationCenter.default.removeObserver(token) }
            frameObservers.removeAll()
            geometry = nil
            scroll = nil
        }
    }
}

private extension FeatureGroup {
    var symbolName: String {
        switch self {
        case .windowsDock: return "macwindow.on.rectangle"
        case .mouseKeyboard: return "computermouse"
        case .clipboardFiles: return "doc.on.clipboard"
        case .sound: return "speaker.wave.2.fill"
        case .energyDisplay: return "bolt.fill"
        case .tools: return "wrench.and.screwdriver.fill"
        case .dynamicIsland: return AppFeature.notch.symbolName
        case .monitor: return "chart.line.uptrend.xyaxis"
        }
    }
}

/// The installed share as the system's own bar, the one picture of "how
/// much of this is on" that needs no reading.
private struct InstalledShareBar: View {
    let installed: Int
    let total: Int

    var body: some View {
        ProgressView(value: Double(min(installed, total)), total: Double(max(total, 1)))
            .progressViewStyle(.linear)
            .tint(Color.accentColor)
    }
}

// MARK: - Feature row

/// Icon, name and one line about the feature; small icons for the
/// permissions it can use and what it keeps alive; and the install action.
/// An installed feature with a page of its own opens it from the row.
private struct FeatureHubRow: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @State private var confirmingExtensions = false
    @State private var confirmingUninstall = false
    @State private var hovering = false
    @State private var showingMetadata = false
    let feature: AppFeature
    let hub: FeatureHubStrings
    var layout: FeatureCatalogLayout = .cards
    var isHighlighted: Bool = false

    private var installed: Bool { feature.isAvailable }

    private var opensSettings: Bool { installed && feature.hasNavigableSettingsDestination }

    /// Extensions still installed under this row's feature; only the Dynamic
    /// Island has any. They do nothing without it, so its uninstall asks
    /// whether they leave too.
    private var installedExtensions: [AppFeature] {
        feature == .notch ? AppFeature.dynamicIslandExtensions.filter(\.isAvailable) : []
    }

    /// Set only while this Mac cannot run the feature and it is not yet
    /// installed, so an install that predates the check keeps an ordinary
    /// row with its settings and Uninstall reachable.
    private var unsupportedReason: String? { feature.installBlockedReason }

    private var accessibilityTitle: String {
        let title = feature.hubTitle(l10n.s, hub: hub)
        if feature == .notch { return "\(title). \(hub.experimentalBadge)" }
        return feature.isBeta ? "\(title). \(l10n.s.betaFeatureWarning)" : title
    }

    private var energyLabel: String {
        switch feature.energyProfile {
        case .idle: return hub.energyIdle
        case .mouse: return hub.energyMouse
        case .pointer: return hub.energyPointer
        case .keyboard: return hub.energyKeyboard
        case .inputs: return hub.energyInputs
        case .periodic: return hub.energyPeriodic
        }
    }

    private var energySymbols: [String] {
        switch feature.energyProfile {
        case .idle: return ["leaf"]
        case .mouse: return ["computermouse"]
        case .pointer: return ["hand.point.up.left"]
        case .keyboard: return ["keyboard"]
        case .inputs: return ["computermouse", "keyboard"]
        case .periodic: return ["clock.arrow.circlepath"]
        }
    }

    var body: some View {
        Group {
            if feature == .finderNewFile, installed {
                primaryRow.modifier(FinderNewFileExtensionNotice())
            } else {
                primaryRow
            }
        }
        .padding(layout == .cards ? 12 : 9)
        .frame(maxWidth: .infinity, minHeight: layout == .cards ? 116 : 52,
               alignment: layout == .cards ? .topLeading : .leading)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(isHighlighted ? 0.18 : 0.07), lineWidth: 1)
        }
        .onHover { hovering = $0 }
        .alert(hub.notchUninstallTitle, isPresented: $confirmingExtensions) {
            Button(hub.notchUninstallWithExtensions) { flip(to: false, alongside: installedExtensions) }
            Button(hub.notchUninstallKeepExtensions) { flip(to: false) }
            Button(hub.presetConfirmCancel, role: .cancel) {}
        } message: {
            Text(String(format: hub.notchUninstallMessageFormat,
                        installedExtensions.map { $0.hubTitle(l10n.s, hub: hub) }
                            .joined(separator: ", ")))
        }
        .confirmationDialog(hub.uninstallButton, isPresented: $confirmingUninstall,
                            titleVisibility: .visible) {
            Button(hub.uninstallButton, role: .destructive) { flip(to: false) }
            Button(hub.presetConfirmCancel, role: .cancel) {}
        } message: {
            Text(accessibilityTitle)
        }
    }

    private var primaryRow: some View {
        // The list keeps everything on one line; a card stacks it.
        let arrangement = layout == .list
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return arrangement {
            if opensSettings {
                Button {
                    SettingsRouter.shared.request(feature.settingsDestination,
                                                  sidebarFeature: feature)
                } label: {
                    rowContent(showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(accessibilityTitle). \(feature.hubDescription(hub))")
                .accessibilityAddTraits(.isLink)
                .accessibilityRemoveTraits(.isButton)
            } else {
                rowContent(showsChevron: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(accessibilityTitle). \(feature.hubDescription(hub))")
                    .opacity(unsupportedReason == nil ? 1 : 0.4)
                    .saturation(unsupportedReason == nil ? 1 : 0)
            }
            HStack(spacing: 12) {
                metadata
                if layout == .cards { Spacer(minLength: 4) }
                installAction
            }
            .fixedSize(horizontal: layout == .list, vertical: false)
        }
    }

    private var rowFill: Color {
        if isHighlighted { return Color.accentColor.opacity(0.10) }
        if hovering && opensSettings { return Color.primary.opacity(0.08) }
        return Color.primary.opacity(0.035)
    }

    private func rowContent(showsChevron: Bool) -> some View {
        HStack(spacing: 12) {
            SettingsIconTile(symbol: feature.symbolName, size: layout == .cards ? 34 : 28,
                             accentGroup: feature.group)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(feature.hubTitle(l10n.s, hub: hub))
                    if feature == .notch {
                        Text(hub.experimentalBadge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.22)))
                            .accessibilityHidden(true)
                    }
                    if feature.isBeta {
                        Text(l10n.s.betaBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor))
                            .accessibilityHidden(true)
                    }
                }
                Text(feature.hubDescription(hub))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Use a readable label instead of a row of tiny, unexplained symbols.
    private var metadata: some View {
        let explanation = (feature.permissions.map { $0.name(hub) } + [energyLabel])
            .joined(separator: "\n")
        return Button(feature.permissions.isEmpty ? energyLabel : hub.tabPermissions) {
            showingMetadata.toggle()
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(explanation)
        .accessibilityLabel(explanation)
        .popover(isPresented: $showingMetadata) {
            // Symbols differ in width, so a centered icon column keeps the texts aligned.
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(feature.permissions, id: \.self) { permission in
                    GridRow {
                        Image(systemName: permission.symbolName)
                            .gridColumnAlignment(.center)
                            .accessibilityHidden(true)
                        Text(permission.name(hub))
                    }
                }
                GridRow {
                    HStack(spacing: 2) {
                        ForEach(energySymbols, id: \.self) { Image(systemName: $0) }
                    }
                    .accessibilityHidden(true)
                    Text(energyLabel)
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var installAction: some View {
        if installed {
            Button(hub.uninstallButton) {
                if feature == .notch, !installedExtensions.isEmpty {
                    confirmingExtensions = true
                } else {
                    confirmingUninstall = true
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("\(hub.uninstallButton) \(accessibilityTitle)")
        } else if let reason = unsupportedReason {
            // .help() never fires on a disabled control, so the tooltip
            // has to sit on this wrapper. Flattening it loses the only
            // place the reason is shown.
            HStack(spacing: 0) {
                Button(hub.installButton) { flip(to: true) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(true)
                    .accessibilityLabel("\(hub.installButton) \(accessibilityTitle). \(reason)")
            }
            .help(reason)
        } else {
            // One per row, so none of them can be the page's prominent action.
            Button(hub.installButton) { flip(to: true) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("\(hub.installButton) \(accessibilityTitle)")
        }
    }

    private func flip(to install: Bool, alongside companions: [AppFeature] = []) {
        withAnimation(.easeOut(duration: 0.22)) {
            FeatureRuntime.shared.setAvailable([feature] + companions, install)
        }
    }
}

// MARK: - Permissions portal

struct PermissionsPortalSections: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var focusStatus = NotchIdleStatusService.shared
    let hub: FeatureHubStrings
    let visiblePermissions: [AppPermission]
    @State private var automation: [Permissions.AutomationTarget: Permissions.AutomationStatus] = [:]
    @State private var pollingDemandID = UUID()

    init(hub: FeatureHubStrings,
         visiblePermissions: [AppPermission] = AppPermission.allCases) {
        self.hub = hub
        self.visiblePermissions = visiblePermissions
    }

    var body: some View {
        ForEach(visiblePermissions, id: \.self) { permission in
            PermissionPortalRow(permission: permission,
                                hub: hub,
                                status: status(for: permission))
            if permission != visiblePermissions.last {
                Divider().padding(.leading, 42)
            }
        }
        .onAppear {
            // Statuses that only refresh at launch/activation get a fresh
            // read the moment the portal shows; automation is checked off the
            // main thread because the AE round trip can block briefly.
            permissions.refresh()
            focusStatus.refreshPermissionStatus()
            if visiblePermissions.contains(.fullDiskAccess) {
                permissions.setDiskSurface(pollingDemandID, visible: true)
            }
            if visiblePermissions.contains(.accessibility)
                || visiblePermissions.contains(.screenRecording) {
                permissions.setActivePermissionSurface(pollingDemandID, visible: true)
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let finder = Permissions.automationStatus(for: .finder)
                DispatchQueue.main.async {
                    automation = [.finder: finder]
                }
            }
        }
        .onDisappear {
            permissions.setDiskSurface(pollingDemandID, visible: false)
            permissions.setActivePermissionSurface(pollingDemandID, visible: false)
        }
    }

    private func status(for permission: AppPermission) -> PermissionPortalRow.Status {
        switch permission {
        case .accessibility:
            if permissions.accessibilityIsPartial { return .partial }
            return permissions.accessibility ? .granted : .missing
        case .screenRecording: return permissions.screenRecording ? .granted : .missing
        case .fullDiskAccess:
            if permissions.fullDiskAccessIsLimited { return .partial }
            if permissions.diskAccessIsUnknown { return .unknown }
            return permissions.fullDiskAccess ? .granted : .missing
        case .filesAndFolders:
            guard AppFeature.cleaner.isAvailable,
                  WhatsAppDownloadSupport.isEnabled else {
                return .unknown
            }
            switch WhatsAppDownloadManager.shared.accessStatus {
            case .available: return .granted
            case .denied: return .missing
            case .unknown: return .unknown
            }
        case .notifications:
            switch permissions.notifications {
            case .granted: return .granted
            case .denied, .undetermined: return .missing
            case .unknown: return .unknown
            }
        case .automationFinder: return automationStatus(.finder)
        case .automationPlayback: return .unknown
        case .audioCapture:
            // No public check exists for system audio capture; the mixer
            // reports a failed tap, which is the one readable signal.
            if AppFeature.mixer.isAvailable, AppVolumeMixer.shared.needsPermission {
                return .missing
            }
            return .unknown
        case .microphone:
            switch permissions.microphone {
            case .granted: return .granted
            case .denied, .undetermined: return .missing
            case .unknown: return .unknown
            }
        case .calendar:
            guard let access = permissions.calendarAccess else { return .unknown }
            return access == .fullAccess ? .granted : .missing
        case .camera:
            switch permissions.camera {
            case .granted: return .granted
            case .denied, .undetermined: return .missing
            case .unknown: return .unknown
            }
        case .appManagement:
            // macOS has no public preflight API for this permission. The
            // system records the app only after its first protected write.
            return .unknown
        case .focusStatus:
            switch focusStatus.status.authorization {
            case .authorized: return .granted
            case .notDetermined: return .unknown
            case .denied: return .missing
            }
        }
    }

    private func automationStatus(_ target: Permissions.AutomationTarget) -> PermissionPortalRow.Status {
        switch automation[target] {
        case .granted: return .granted
        case .denied, .undetermined: return .missing
        case .notDeterminable, .none: return .unknown
        }
    }
}

private struct PermissionPortalRow: View {
    enum Status { case granted, partial, missing, unknown }

    @ObservedObject private var l10n = L10n.shared
    @Environment(\.colorScheme) private var colorScheme
    let permission: AppPermission
    let hub: FeatureHubStrings
    let status: Status

    private var guide: PermissionGuideStrings { FeatureStrings.permissionGuide(l10n.language) }

    private var scopedInstructions: String? {
        guard Permissions.supportsScopedAccess, status != .granted else { return nil }
        switch permission {
        case .accessibility: return guide.appControlInstructions
        case .fullDiskAccess: return guide.diskInstructions(hub)
        default: return nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // The tile wears the status color, so a glance down the list
            // shows what is granted before any word is read.
            Image(systemName: permission.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(width: 30, height: 30)
                .background(statusColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(permission.name(hub))
                        .fontWeight(.medium)
                    statusChip
                }
                Text(permission.explainer(hub))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(usedByLine)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if status == .granted, activeFeatures.isEmpty {
                    unusedCard
                }
                if let scopedInstructions {
                    Text(scopedInstructions)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if status != .granted, hasRequestFlow {
                        Button(hub.requestButton) { request() }
                    }
                    Button(hub.openSystemSettings) { openSystemSettings() }
                }
                .controlSize(.small)
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var activeFeatures: [AppFeature] {
        AppFeature.activeFeatures(using: permission).filter {
            permission != .notifications || $0 != .monitorPower || PowerSampler.hasInternalBattery
        }
    }

    private var usedByLine: String {
        let names = activeFeatures.map { $0.hubTitle(l10n.s, hub: hub) }
        guard !names.isEmpty else { return hub.usedByNone }
        return String(format: hub.usedByFormat, names.joined(separator: ", "))
    }

    private var statusChip: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(chipText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        switch status {
        case .granted: return PanelMetricColor.green(for: colorScheme)
        case .partial, .missing: return PanelMetricColor.orange(for: colorScheme)
        case .unknown: return .secondary
        }
    }

    private var chipText: String {
        switch status {
        case .granted: return hub.statusGranted
        case .partial: return guide.partial
        case .missing: return hub.statusMissing
        case .unknown: return hub.statusUnknown
        }
    }

    private var unusedCard: some View {
        Text(hub.unusedBanner)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
    }

    private var hasRequestFlow: Bool {
        switch permission {
        case .accessibility: return status == .missing
        case .screenRecording: return true
        case .fullDiskAccess: return !Permissions.supportsScopedAccess
        case .notifications: return Permissions.shared.notifications == .undetermined
        case .calendar: return Permissions.shared.calendarAccess == .notDetermined
            || Permissions.shared.calendarAccess == .writeOnly
        case .camera: return Permissions.shared.camera == .undetermined
        case .microphone: return Permissions.shared.microphone == .undetermined
        case .focusStatus:
            return NotchIdleStatusService.shared.status.authorization == .notDetermined
        case .filesAndFolders, .automationFinder, .automationPlayback, .audioCapture,
             .appManagement: return false
        }
    }

    private func request() {
        switch permission {
        case .accessibility: Permissions.shared.requestAccessibility()
        case .screenRecording: Permissions.shared.requestScreenRecording()
        case .fullDiskAccess: Permissions.shared.requestFullDiskAccess()
        case .notifications:
            Notifier.requestPermission()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                Permissions.shared.refresh()
            }
        case .calendar: Permissions.shared.requestCalendar()
        case .camera: Permissions.shared.requestCamera()
        case .microphone: Permissions.shared.requestMicrophone()
        case .focusStatus: NotchIdleStatusService.shared.requestFocusAuthorization()
        case .filesAndFolders, .automationFinder, .automationPlayback, .audioCapture,
             .appManagement:
            break
        }
    }

    private func openSystemSettings() {
        switch permission {
        case .accessibility: Permissions.shared.openAccessibilitySettings()
        case .screenRecording: Permissions.shared.openScreenRecordingSettings()
        case .fullDiskAccess: Permissions.shared.openFullDiskAccessSettings()
        case .filesAndFolders: Permissions.shared.openFilesAndFoldersSettings()
        case .notifications: Permissions.shared.openNotificationSettings()
        case .automationFinder, .automationPlayback: Permissions.shared.openAutomationSettings()
        case .audioCapture: Permissions.shared.openAudioCaptureSettings()
        case .microphone: Permissions.shared.openMicrophoneSettings()
        case .calendar: Permissions.shared.openCalendarSettings()
        case .camera: Permissions.shared.openCameraSettings()
        case .appManagement: Permissions.shared.openAppManagementSettings()
        case .focusStatus: NotchIdleStatusService.shared.openFocusSettings()
        }
    }
}

// MARK: - Titles, descriptions and permission names

extension AppFeature {
    /// What an option that needs this feature says while it is uninstalled.
    func enableReason(_ l10n: L10n) -> String {
        FeatureStrings.notchEditor(l10n.language).enableFeature(hubTitle(l10n.s, hub: FeatureStrings.hub(l10n.language)))
    }

    /// Features, at this feature, for an option that needs it.
    func showInFeatures() {
        SettingsRouter.shared.request(FeatureSettingsDestination(.features), targetFeature: self)
    }

    /// Titles reuse the strings users already see across the app; only names
    /// with no clean existing form live in the hub strings.
    func hubTitle(_ s: Strings, hub: FeatureHubStrings,
                  language: AppLanguage = L10n.shared.language) -> String {
        switch self {
        case .switcher: return s.switcherSection
        case .dockPreview: return s.dockPreviewName
        case .dockClick: return hub.titleDockClick
        case .windowMaximizer: return s.windowMaximizeName
        case .windowLayout: return FeatureStrings.windowLayout(language).title
        case .autoQuit: return s.autoQuitName
        case .spacesOrder: return s.spacesOrderName
        case .quitWindowProtection: return FeatureStrings.quitProtection(language).name
        case .scrollInverter: return s.invertMouseScroll
        case .scrollHorizontal: return s.scrollHorizontalName
        case .scrollZoom: return s.zoomSection
        case .focusFollowsMouse: return s.focusFollowsMouseName
        case .smoothScroll: return s.smoothScrollName
        case .linearScroll: return s.linearScrollName
        case .scrollSpeed: return s.scrollSpeedName
        case .mouseAcceleration: return s.mouseAccelerationName
        case .mouseNavigation: return hub.titleMouseNavigation
        case .mouseButtonShortcuts: return FeatureStrings.mouseButtons(language).pageTitle
        case .middleClick: return s.middleClickSection
        case .keyboardDebounce: return s.keyDebounceName
        case .keyRemapping: return FeatureStrings.keyboardRemapping(language)[.pageTitle]
        case .textSnippets: return FeatureStrings.snippets(language).pageTitle
        case .superKey: return FeatureStrings.superKey(language).pageTitle
        case .mouseClickDebounce:
            return FeatureStrings.mouseClickDebounce(language).title
        case .clipboardHistory: return FeatureStrings.clipboard(language).title
        case .pastePlain: return s.pastePlainName
        case .finderCutPaste: return s.cutPasteName
        case .finderRename: return FeatureStrings.finderRename(language).hubTitle
        case .finderNewFile: return FeatureStrings.finderNewFile(language).title
        case .shelf: return s.shelfName
        case .urlCleaner: return s.urlCleanerName
        case .diskImageInstaller:
            return FeatureStrings.diskImageInstaller(language).title
        case .mixer: return s.mixerSection
        case .soundOutputSwitcher: return s.soundOutputSwitcherTitle
        case .audioPriority: return hub.titleAudioPriority
        case .micMute: return s.micMuteName
        case .musicBlock: return hub.titleMusicBlock
        case .keepAwake: return s.keepAwakeTitle
        case .brightness: return FeatureStrings.brightness(language).pageTitle
        case .extraBrightness: return s.extraBrightnessName
        case .bluetoothSleep: return FeatureStrings.bluetoothSleep(language).pageTitle
        case .quickLauncher: return s.launcherName
        case .quickToggles: return FeatureStrings.quickToggles(language).pageTitle
        case .quitApps: return s.quitAppsName
        case .colorPicker: return s.colorPickerName
        case .screenOCR: return s.ocrName
        case .screenshot: return FeatureStrings.screenshot(language).pageTitle
        case .screenRecorder: return FeatureStrings.recorder(language).pageTitle
        case .cameraPreview: return FeatureStrings.cameraPreview(language).pageTitle
        case .wallpaper: return FeatureStrings.wallpaper(language).pageTitle
        case .notchGestures: return FeatureStrings.notchGestures(language).title
        case .notchTimer: return FeatureStrings.notchActivities(language).timer
        case .notchAccessories: return FeatureStrings.notchActivities(language).accessories
        case .notchNotifications: return FeatureStrings.notchNotifications(language).title
        case .notchLyrics: return FeatureStrings.notchMusicExtras(language).lyrics
        case .notchQueue: return FeatureStrings.notchMusicExtras(language).queue
        case .notchLiveEqualizer: return FeatureStrings.notchMusicExtras(language).liveEqualizer
        case .notchDownloads: return FeatureStrings.notchFiles(language).downloadsTitle
        case .notchCalendar: return FeatureStrings.notchCalendar(language).title
        case .notchAgents: return FeatureStrings.notchAgents(language).title
        case .notchWatch: return FeatureStrings.notchWatch(language).title
        case .notchMascot: return FeatureStrings.notchMascot(language).title
        case .notch: return FeatureStrings.notch(language).title
        case .radialMenu: return FeatureStrings.radialMenu(language).pageTitle
        case .scratchpad: return FeatureStrings.scratchpad(language).pageTitle
        case .commandBar: return FeatureStrings.commandBar(language).pageTitle
        case .cleaningMode: return s.cleaningMenuItem
        case .mediaTools: return s.mediaName
        case .cleaner: return s.cleanerName
        case .uninstaller: return s.uninstallerName
        case .killProcess: return FeatureStrings.killProcess(language).pageTitle
        case .portManager: return FeatureStrings.portManager(language).title
        case .homebrew: return s.homebrewName
        case .appUpdates: return FeatureStrings.appUpdates(language).pageTitle
        case .monitorCPU: return s.monitorShowCPU
        case .monitorGPU: return s.monitorShowGPU
        case .monitorMemory: return s.monitorShowMemory
        case .monitorNetwork: return s.monitorShowNetwork
        case .monitorDisk: return s.diskSection
        case .monitorPower: return s.powerSection
        case .connectedDevices: return FeatureStrings.connectedDevices(language).title
        case .fanControl: return FeatureStrings.fanControl(language).title
        }
    }

    func hubDescription(_ hub: FeatureHubStrings) -> String {
        switch self {
        case .switcher: return hub.descSwitcher
        case .dockPreview: return hub.descDockPreview
        case .dockClick: return hub.descDockClick
        case .windowMaximizer: return hub.descWindowMaximizer
        case .windowLayout: return hub.descWindowLayout
        case .autoQuit: return hub.descAutoQuit
        case .spacesOrder: return L10n.shared.s.spacesOrderCaption
        case .quitWindowProtection: return FeatureStrings.quitProtection(L10n.shared.language).description
        case .scrollInverter: return hub.descScrollInverter
        case .scrollHorizontal: return L10n.shared.s.scrollHorizontalCaption
        case .scrollZoom: return L10n.shared.s.zoomControlNote
        case .focusFollowsMouse: return L10n.shared.s.focusFollowsMouseCaption
        case .smoothScroll: return hub.descSmoothScroll
        case .linearScroll: return L10n.shared.s.linearScrollCaption
        case .scrollSpeed: return L10n.shared.s.scrollSpeedCaption
        case .mouseAcceleration: return L10n.shared.s.mouseAccelerationCaption
        case .mouseNavigation: return hub.descMouseNavigation
        case .mouseButtonShortcuts: return FeatureStrings.mouseButtons(L10n.shared.language).hubDescription
        case .middleClick: return hub.descMiddleClick
        case .keyboardDebounce: return hub.descKeyboardDebounce
        case .keyRemapping:
            return FeatureStrings.settingsPages(L10n.shared.language).keyRemappingDescription
        case .textSnippets: return FeatureStrings.snippets(L10n.shared.language).hubDescription
        case .superKey: return FeatureStrings.superKey(L10n.shared.language).hubDescription
        case .mouseClickDebounce:
            return FeatureStrings.mouseClickDebounce(L10n.shared.language).caption
        case .clipboardHistory: return hub.descClipboardHistory
        case .pastePlain: return hub.descPastePlain
        case .finderCutPaste: return hub.descFinderCutPaste
        case .finderRename: return FeatureStrings.finderRename(L10n.shared.language).hubDescription
        case .finderNewFile: return FeatureStrings.finderNewFile(L10n.shared.language).description
        case .shelf: return hub.descShelf
        case .urlCleaner: return hub.descURLCleaner
        case .diskImageInstaller:
            return FeatureStrings.diskImageInstaller(L10n.shared.language).hubDescription
        case .mixer: return hub.descMixer
        case .soundOutputSwitcher: return hub.descSoundOutputSwitcher
        case .audioPriority: return hub.descAudioPriority
        case .micMute: return hub.descMicMute
        case .musicBlock: return hub.descMusicBlock
        case .keepAwake: return hub.descKeepAwake
        case .brightness: return FeatureStrings.brightness(L10n.shared.language).hubDescription
        case .extraBrightness: return hub.descExtraBrightness
        case .bluetoothSleep: return FeatureStrings.bluetoothSleep(L10n.shared.language).hubDescription
        case .quickLauncher: return hub.descQuickLauncher
        case .quickToggles: return FeatureStrings.quickToggles(L10n.shared.language).hubDescription
        case .quitApps: return L10n.shared.s.quitAppsCaption
        case .colorPicker: return hub.descColorPicker
        case .screenOCR: return hub.descScreenOCR
        case .screenshot: return FeatureStrings.screenshot(L10n.shared.language).hubDescription
        case .screenRecorder: return FeatureStrings.recorder(L10n.shared.language).hubDescription
        case .cameraPreview: return FeatureStrings.cameraPreview(L10n.shared.language).hubDescription
        case .wallpaper: return FeatureStrings.wallpaper(L10n.shared.language).hubDescription
        case .notchGestures: return FeatureStrings.notchGestures(L10n.shared.language).description
        case .notchTimer: return FeatureStrings.notchActivities(L10n.shared.language).timerDescription
        case .notchAccessories: return FeatureStrings.notchActivities(L10n.shared.language).accessoryDescription
        case .notchNotifications: return FeatureStrings.notchNotifications(L10n.shared.language).description
        case .notchLyrics: return FeatureStrings.notchMusicExtras(L10n.shared.language).lyricsDescription
        case .notchQueue: return FeatureStrings.notchMusicExtras(L10n.shared.language).queueDescription
        case .notchLiveEqualizer: return FeatureStrings.notchMusicExtras(L10n.shared.language).liveEqualizerDescription
        case .notchDownloads: return FeatureStrings.notchFiles(L10n.shared.language).downloadsDescription
        case .notchCalendar: return FeatureStrings.notchCalendar(L10n.shared.language).description
        case .notchAgents: return FeatureStrings.notchAgents(L10n.shared.language).hubDescription
        case .notchWatch: return FeatureStrings.notchWatch(L10n.shared.language).description
        case .notchMascot: return FeatureStrings.notchMascot(L10n.shared.language).hubDescription
        case .notch: return FeatureStrings.notch(L10n.shared.language).description
        case .radialMenu: return FeatureStrings.radialMenu(L10n.shared.language).hubDescription
        case .scratchpad: return FeatureStrings.scratchpad(L10n.shared.language).hubDescription
        case .commandBar: return FeatureStrings.commandBar(L10n.shared.language).hubDescription
        case .cleaningMode: return hub.descCleaningMode
        case .mediaTools: return hub.descMediaTools
        case .cleaner:
            let description = hub.descCleaner
            guard WhatsAppDownloadSupport.isEnabled else {
                return description
            }
            return description + " · "
                + FeatureStrings.whatsAppDownloads(L10n.shared.language).hubDescription
        case .uninstaller: return hub.descUninstaller
        case .killProcess: return FeatureStrings.killProcess(L10n.shared.language).hubDescription
        case .portManager: return FeatureStrings.portManager(L10n.shared.language).hubDescription
        case .homebrew: return hub.descHomebrew
        case .appUpdates: return FeatureStrings.appUpdates(L10n.shared.language).hubDescription
        case .monitorCPU: return hub.descMonitorCPU
        case .monitorGPU: return hub.descMonitorGPU
        case .monitorMemory: return hub.descMonitorMemory
        case .monitorNetwork: return hub.descMonitorNetwork
        case .monitorDisk: return hub.descMonitorDisk
        case .monitorPower: return hub.descMonitorPower
        case .connectedDevices: return FeatureStrings.connectedDevices(L10n.shared.language).hubDescription
        case .fanControl: return FeatureStrings.fanControl(L10n.shared.language).hubDescription
        }
    }
}

extension AppPermission {
    func name(_ hub: FeatureHubStrings) -> String {
        switch self {
        case .accessibility:
            return Permissions.supportsScopedAccess
                ? FeatureStrings.permissionGuide(L10n.shared.language).appControlTitle : hub.permAccessibility
        case .screenRecording: return hub.permScreenRecording
        case .fullDiskAccess: return hub.permFullDisk
        case .filesAndFolders: return hub.permFilesAndFolders
        case .notifications: return hub.permNotifications
        case .automationFinder: return hub.permAutomationFinder
        case .automationPlayback: return FeatureStrings.notchMusicExtras(L10n.shared.language).automationPermission
        case .audioCapture: return hub.permAudioCapture
        case .microphone: return FeatureStrings.recorder(L10n.shared.language).microphonePermissionName
        case .calendar: return FeatureStrings.notchCalendar(L10n.shared.language).title
        case .camera: return FeatureStrings.cameraPreview(L10n.shared.language).permName
        case .appManagement: return FeatureStrings.settingsCategories(L10n.shared.language).appManagement
        case .focusStatus: return FeatureStrings.notchActivities(L10n.shared.language).focusStatusPermissionName
        }
    }

    func explainer(_ hub: FeatureHubStrings) -> String {
        switch self {
        case .accessibility: return hub.explainAccessibility
        case .screenRecording: return hub.explainScreenRecording
        case .fullDiskAccess: return hub.explainFullDisk
        case .filesAndFolders: return hub.explainFilesAndFolders
        case .notifications: return hub.explainNotifications
        case .automationFinder: return hub.explainAutomationFinder
        case .automationPlayback: return FeatureStrings.notchMusicExtras(L10n.shared.language).automationExplanation
        case .audioCapture: return hub.explainAudioCapture
        case .microphone:
            return FeatureStrings.recorder(L10n.shared.language).microphonePermissionExplain
        case .calendar: return FeatureStrings.notchCalendar(L10n.shared.language).permission
        case .camera: return FeatureStrings.cameraPreview(L10n.shared.language).permExplain
        case .appManagement: return hub.explainAppManagement
        case .focusStatus: return FeatureStrings.notchActivities(L10n.shared.language).focusStatusPermissionExplanation
        }
    }
}
