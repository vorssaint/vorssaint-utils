// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

private extension DictationModelVendor {
    static let marks: [Self: NSImage] = {
        var images: [Self: NSImage] = [:]
        for vendor in allCases where vendor != .community {
            let ext = [.mediaTek, .moonshine, .openMOSS].contains(vendor) ? "png" : "svg"
            guard let url = Bundle.main.url(forResource: "model-\(vendor.rawValue)", withExtension: ext,
                                            subdirectory: "Images"),
                  let image = NSImage(contentsOf: url) else { continue }
            image.size = NSSize(width: 13, height: 13)
            image.isTemplate = vendor == .openAI || vendor == .ibm
            images[vendor] = image
        }
        return images
    }()

    var icon: Image {
        if let mark = Self.marks[self] { return Image(nsImage: mark) }
        return Image(systemName: self == .community ? "person.2.fill" : "building.2")
    }
}

struct DictationVendorLabel: View {
    let vendor: DictationModelVendor
    let strings: DictationStrings

    var body: some View {
        HStack(spacing: 3) {
            vendor.icon.accessibilityHidden(true)
            Text(DictationSettingsSupport.vendorName(vendor, strings: strings))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Search, language and company filters, and sort controls for the local speech models list.
struct DictationModelCatalogToolbar: View {
    @Binding var search: String
    /// Every language supported by the catalog, in display order.
    let languages: [String]
    let selectedLanguages: [String]
    let onSelectLanguages: ([String]) -> Void
    let vendors: [(vendor: DictationModelVendor, count: Int)]
    @Binding var vendor: DictationModelVendor?
    @Binding var sort: WhisperModelSort
    /// The language "Most accurate" ranks by; nil when the models have no per-language scores.
    let accuracyLanguage: String?
    @Binding var downloadedOnly: Bool
    let strings: DictationStrings
    let appLanguage: AppLanguage

    @State private var showLanguagePopover = false

    private var languagesLabel: String {
        if selectedLanguages.isEmpty { return strings.modelFilterAllLanguages }
        return selectedLanguages
            .map { DictationSettingsSupport.languageName($0, language: appLanguage) }
            .joined(separator: ", ")
    }

    private func shortSortLabel(_ option: WhisperModelSort) -> String {
        switch option {
        case .recommended: return strings.modelSortRecommended
        case .size: return strings.modelSortSmallest
        case .accuracy: return strings.modelSortMostAccurate
        case .speed: return strings.modelSortFastest
        }
    }

    private func menuSortLabel(_ option: WhisperModelSort) -> String {
        guard option == .accuracy, let accuracyLanguage else { return shortSortLabel(option) }
        return String(
            format: strings.modelSortMostAccurateInFormat,
            DictationSettingsSupport.languageName(accuracyLanguage, language: appLanguage)
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            searchField
            languageFilterButton
            DictationVendorFilterMenu(choices: vendors, selection: $vendor, strings: strings, compact: true)
            sortMenuButton
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField(strings.modelSearchPrompt, text: $search, prompt: Text(strings.modelSearchPrompt))
                .textFieldStyle(.plain)
                .labelsHidden()
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(strings.cancelButton)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.75)
        )
        .frame(maxWidth: .infinity)
    }

    private var languageFilterButton: some View {
        Button { showLanguagePopover.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                Text(languagesLabel)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 165, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .fixedSize(horizontal: true, vertical: false)
        .popover(isPresented: $showLanguagePopover, arrowEdge: .bottom) {
            DictationLanguagePopover(languages: languages, selectedLanguages: selectedLanguages,
                                      resetLabel: strings.modelFilterAllLanguages, strings: strings,
                                      appLanguage: appLanguage, onSelectLanguages: onSelectLanguages)
        }
    }

    private var sortMenuButton: some View {
        Menu {
            Picker(strings.modelSortByHeader, selection: $sort) {
                ForEach(WhisperModelSort.allCases, id: \.self) { option in
                    Text(menuSortLabel(option)).tag(option)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle(strings.modelFilterDownloadedOnly, isOn: $downloadedOnly)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.arrow.down")
                Text(shortSortLabel(sort))
                    .lineLimit(1)
            }
        }
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Shows only the models one company made. Compact, it is just an icon until a company is chosen.
struct DictationVendorFilterMenu: View {
    let choices: [(vendor: DictationModelVendor, count: Int)]
    @Binding var selection: DictationModelVendor?
    let strings: DictationStrings
    var compact = false

    private var title: String {
        selection.map { DictationSettingsSupport.vendorName($0, strings: strings) } ?? strings.modelFilterAllCompanies
    }

    var body: some View {
        Menu {
            Picker(strings.modelFilterAllCompanies, selection: $selection) {
                Text(strings.modelFilterAllCompanies).tag(DictationModelVendor?.none)
                Divider()
                ForEach(choices, id: \.vendor) { choice in
                    Label {
                        Text("\(DictationSettingsSupport.vendorName(choice.vendor, strings: strings)) (\(choice.count))")
                    } icon: {
                        choice.vendor.icon
                    }
                    .tag(DictationModelVendor?.some(choice.vendor))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                selection?.icon ?? Image(systemName: "building.2")
                if !compact || selection != nil {
                    Text(title).lineLimit(1).truncationMode(.tail)
                }
            }
            .frame(maxWidth: 150, alignment: .leading)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The dictation language list and the model filter have independent selections.
struct DictationLanguagePopover: View {
    let languages: [String]
    let selectedLanguages: [String]
    let resetLabel: String
    let strings: DictationStrings
    let appLanguage: AppLanguage
    let onSelectLanguages: ([String]) -> Void

    @State private var languageSearch = ""

    private var visibleLanguages: [String] {
        let needle = languageSearch.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return languages }
        return languages.filter { code in
            code.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || DictationSettingsSupport.languageName(code, language: appLanguage)
                    .range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    var body: some View {
        let needle = languageSearch.trimmingCharacters(in: .whitespaces)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextField(
                    strings.modelFilterSearchLanguages,
                    text: $languageSearch,
                    prompt: Text(strings.modelFilterSearchLanguages)
                )
                .textFieldStyle(.plain)
                .labelsHidden()
                if !languageSearch.isEmpty {
                    Button { languageSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if needle.isEmpty {
                        LanguageFilterRow(
                            title: resetLabel,
                            selected: selectedLanguages.isEmpty
                        ) {
                            onSelectLanguages([])
                        }
                    }
                    ForEach(visibleLanguages, id: \.self) { code in
                        let isSelected = selectedLanguages.contains(code)
                        LanguageFilterRow(
                            title: DictationSettingsSupport.languageName(code, language: appLanguage),
                            selected: isSelected
                        ) {
                            let next = isSelected
                                ? selectedLanguages.filter { $0 != code }
                                : selectedLanguages + [code]
                            onSelectLanguages(next)
                        }
                    }
                    if visibleLanguages.isEmpty {
                        Text(strings.modelFilterNoLanguagesMatch)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 260)
        }
        .frame(width: 230)
    }
}

private struct LanguageFilterRow: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .opacity(selected ? 1 : 0)
                    .frame(width: 14)
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hovered ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
