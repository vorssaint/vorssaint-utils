// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The downloadable local language models that can correct the transcript.
struct DictationLanguageModelList: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var store: LocalLanguageModelStore
    @State private var rowHeights: [String: CGFloat] = [:]
    @State private var pendingDelete: LocalLanguageModelDescriptor?
    @State private var query = ""
    @State private var filterLanguagesOverride: [String]?
    @State private var vendor: DictationModelVendor?
    @State private var sort: WhisperModelSort = .recommended
    @State private var downloadedOnly = false
    @AppStorage(DefaultsKey.dictationLanguage) private var languageRaw = DictationLanguage.automatic.storageValue

    private static let visibleModelRows = 6

    @MainActor
    init(store: LocalLanguageModelStore? = nil) {
        self._store = ObservedObject(wrappedValue: store ?? .shared)
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }

    var body: some View {
        let catalog = store.catalog
        let languages = [DictationLanguage](storageValue: languageRaw)
        let catalogLanguages = WhisperModelCatalog.languageIdentities()
        let orderedLanguages = DictationSettingsSupport.orderCatalogLanguages(
            catalogLanguages, dictationLanguages: languages, language: l10n.language)
        let defaultFilter = languages.compactMap(WhisperModelCatalog.languageIdentity)
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let activeFilter = filterLanguagesOverride ?? defaultFilter
        let activeLanguages = activeFilter.map { DictationLanguage(identifier: $0) }
        let fitting = catalog.filter { LocalLanguageModelCatalog.supports($0, languages: activeFilter) }
        let recommendedID = LocalLanguageModelCatalog.recommendedID(in: fitting.isEmpty ? catalog : fitting)
        let matches = LocalLanguageModelCatalog.filterAndSort(
            catalog, filterLanguages: activeFilter, vendor: vendor, downloadedOnly: downloadedOnly, sort: sort,
            recommendedID: recommendedID, selectedID: store.selectedModelID,
            installed: store.installedModelIDs,
            busy: Set(catalog.map(\.id).filter { store.state(for: $0).isBusy })) { matchesQuery($0) }
        // Like the speech list, the active model stays reachable when a search or filter hides it.
        let active = store.selectedModelIsInstalled
            ? LocalLanguageModelCatalog.model(id: store.selectedModelID, in: catalog) : nil
        let ordered = active.map { model in matches.contains { $0.id == model.id } ? matches : [model] + matches } ?? matches
        let helperAvailable = LocalLanguageModelRunner.shared.helperURL != nil

        return Group {
            Text(strings.modelsSectionTitle).font(.headline)
            if !helperAvailable {
                Text(strings.correctorLocalHelperMissing)
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if !store.selectedModelIsInstalled {
                let prompt = store.installedModelIDs.isEmpty
                    ? strings.correctorLocalChooseModel
                    : strings.modelsNoneSelectedHint
                Label(prompt, systemImage: "arrow.down.circle")
                    .font(.callout).foregroundStyle(Color.accentColor).fixedSize(horizontal: false, vertical: true)
            }
            if !activeLanguages.isEmpty {
                Text(String(format: strings.modelsRecommendedForFormat,
                            DictationSettingsSupport.languagesText(activeLanguages, language: l10n.language)))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DictationModelCatalogToolbar(
                search: $query,
                languages: orderedLanguages,
                selectedLanguages: activeFilter,
                onSelectLanguages: { filterLanguagesOverride = $0 },
                vendors: DictationSettingsSupport.vendorChoices(catalog.map(\.vendor), strings: strings),
                vendor: $vendor,
                sort: $sort,
                accuracyLanguage: nil,
                downloadedOnly: $downloadedOnly,
                strings: strings,
                appLanguage: l10n.language
            )
            if matches.isEmpty {
                Text(strings.modelNoMatches)
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, descriptor in
                        if index > 0 { Divider() }
                        modelRow(descriptor,
                                 state: store.state(for: descriptor.id),
                                 isRecommended: descriptor.id == recommendedID)
                            .padding(.vertical, 6)
                            .background(GeometryReader { proxy in
                                Color.clear.preference(key: LocalModelRowHeightsKey.self,
                                                       value: [descriptor.id: proxy.size.height])
                            })
                    }
                }
                .padding(.trailing, ordered.count > Self.visibleModelRows ? 12 : 0)
                .containsScroll()
            }
            .frame(height: listHeight(ordered))
            .onPreferenceChange(LocalModelRowHeightsKey.self) { rowHeights.merge($0) { $1 } }
            .onAppear { store.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                store.refresh()
            }
            .confirmationDialog(
                pendingDelete.map { String(format: strings.deleteConfirmTitleFormat, $0.displayName) } ?? "",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible, presenting: pendingDelete
            ) { descriptor in
                Button(strings.deleteButton, role: .destructive) { store.delete(descriptor.id) }
                Button(strings.cancelButton, role: .cancel) {}
            } message: { _ in Text(strings.deleteConfirmMessage) }

            Text(strings.localModelsCaption)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func listHeight(_ shown: [LocalLanguageModelDescriptor]) -> CGFloat {
        let visible = shown.prefix(Self.visibleModelRows)
        let rows = visible.reduce(CGFloat(0)) { $0 + (rowHeights[$1.id] ?? 68) }
        return rows + CGFloat(max(visible.count - 1, 0))
    }

    private func modelRow(_ descriptor: LocalLanguageModelDescriptor,
                          state: LocalLanguageModelInstallState,
                          isRecommended: Bool) -> some View {
        let onDisk = state == .installed
        let isSelected = onDisk && store.selectedModelID == descriptor.id
        let isHeavy = LocalLanguageModelCatalog.isHeavy(descriptor)
        let tooBig = LocalLanguageModelCatalog.exceedsMemory(descriptor)
        let physical = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        let sizeText = DictationSettingsSupport.fileSizeText(descriptor.sizeBytes)
        let memoryText = String(format: strings.localModelMemoryFormat,
                                DictationSettingsSupport.memorySizeText(descriptor.requiredMemoryBytes))

        return HStack(alignment: .top, spacing: 10) {
            Button { store.select(descriptor.id) } label: {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .buttonStyle(.borderless).disabled(!onDisk)
            // Only a downloaded model can be chosen; the space stays so names line up.
            .opacity(onDisk ? 1 : 0).accessibilityHidden(!onDisk)
            .accessibilityLabel(isSelected ? strings.modelInUse : strings.modelUseButton)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(descriptor.displayName).fontWeight(.medium)
                    Text(DictationSettingsSupport.vendorName(descriptor.vendor, strings: strings))
                        .font(.caption).foregroundStyle(.secondary)
                    if isRecommended {
                        badge(strings.badgeRecommended, color: .accentColor)
                    } else if isHeavy {
                        badge(strings.badgeSlow, color: .orange)
                    }
                    if isSelected {
                        Text(strings.modelInUse).font(.caption).foregroundStyle(.green)
                    }
                }
                statsLine(descriptor, sizeText: sizeText, memoryText: memoryText)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(profileHint(descriptor.profile))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if tooBig && !onDisk {
                    Text(String(format: strings.reasonInsufficientMemoryFormat,
                                DictationSettingsSupport.memorySizeText(descriptor.requiredMemoryBytes),
                                DictationSettingsSupport.memorySizeText(physical)))
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else if isHeavy {
                    Text(String(format: strings.reasonLimitedMemoryFormat,
                                DictationSettingsSupport.memorySizeText(descriptor.requiredMemoryBytes),
                                DictationSettingsSupport.memorySizeText(physical)))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                switch state {
                case .verifying:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(strings.verifyingDownload).font(.caption).foregroundStyle(.secondary)
                    }
                case .failed(let error):
                    Text(Self.storeErrorText(error, strings: strings))
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                case .notInstalled, .installed, .downloading:
                    EmptyView()
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                switch state {
                case .downloading:
                    DictationDownloadProgress(
                        fraction: state.fraction,
                        remaining: store.remainingSeconds(for: descriptor.id),
                        language: l10n.language,
                        cancel: { store.cancelDownload(descriptor.id) }
                    )
                case .verifying:
                    ProgressView().controlSize(.small)
                case .installed:
                    if !isSelected {
                        Button(strings.modelUseButton) { store.select(descriptor.id) }
                    }
                    Button { pendingDelete = descriptor } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).help(strings.deleteButton).accessibilityLabel(strings.deleteButton)
                case .notInstalled, .failed:
                    Button { store.download(descriptor.id) } label: {
                        Image(systemName: "arrow.down.circle").font(.title3).foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain).disabled(tooBig)
                    .help(strings.downloadButton).accessibilityLabel(strings.downloadButton)
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    /// "🌐 140+ · 806 MB · 1.3 GB of memory", as the speech models' line reads.
    private func statsLine(_ descriptor: LocalLanguageModelDescriptor, sizeText: String, memoryText: String) -> Text {
        let tail = Text("\(sizeText) · \(memoryText)")
        guard !descriptor.languageCountText.isEmpty else { return tail }
        return Text(Image(systemName: "globe")) + Text(" \(descriptor.languageCountText) · ") + tail
    }

    private func matchesQuery(_ model: LocalLanguageModelDescriptor) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let fields = [model.displayName, model.id, model.repository, profileHint(model.profile),
                      DictationSettingsSupport.vendorName(model.vendor, strings: strings)]
            + (model.languages ?? []) + (model.languages ?? []).map { DictationSettingsSupport.languageName($0, language: l10n.language) }
        return fields.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private func badge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private func profileHint(_ profile: LocalLanguageModelDescriptor.Profile) -> String {
        switch profile {
        case .fastest: return strings.localModelHintFastest
        case .fast: return strings.localModelHintFast
        case .balanced: return strings.localModelHintBalanced
        case .quality: return strings.localModelHintQuality
        case .large: return strings.localModelHintLarge
        }
    }

    static func storeErrorText(_ error: LocalLanguageModelStoreError, strings: DictationStrings) -> String {
        switch error {
        case .insufficientDiskSpace(let required, let available):
            return String(format: strings.reasonDiskSpaceFormat,
                          DictationSettingsSupport.fileSizeText(required),
                          DictationSettingsSupport.fileSizeText(available))
        case .unexpectedSize, .checksumMismatch:
            return strings.downloadVerificationFailed
        case .httpStatus, .downloadFailed:
            return strings.downloadFailed
        case .storageUnavailable, .fileOperationFailed, .unknownModel:
            return strings.downloadStorageFailed
        }
    }
}

private struct LocalModelRowHeightsKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}
