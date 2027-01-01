// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Dictation's custom dictionary: the word list in Settings and a small editor
/// sheet, like the snippets page. Edits persist to defaults as JSON and resync
/// the controller, so the next dictation already uses them.
struct DictationVocabularyRows: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.dictationVocabulary) private var json = "[]"
    @State private var editing: Edit?

    private struct Edit: Identifiable {
        let id = UUID()
        let index: Int?
        let entry: DictationVocabularyEntry
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var entries: [DictationVocabularyEntry] { DictationVocabulary.decode(json) }

    var body: some View {
        let entries = entries
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(strings.dictionarySectionTitle).font(.headline)
                Spacer()
                Button { editing = Edit(index: nil, entry: DictationVocabularyEntry(term: "")) } label: {
                    Label(strings.dictionaryAddButton, systemImage: "plus")
                }
                .controlSize(.small)
            }
            Text(strings.dictionaryCaption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if entries.isEmpty {
                Text(strings.dictionaryEmptyList).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                Button { editing = Edit(index: index, entry: entry) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.term).fontWeight(.medium)
                        if !entry.soundsLike.isEmpty {
                            Text(String(format: strings.dictionaryRowSoundsLikeFormat, DictationVocabulary.variantsText(entry.soundsLike)))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { edit in
            DictationVocabularyEditor(
                strings: strings, entry: edit.entry, isNew: edit.index == nil,
                otherTerms: entries.enumerated().filter { $0.offset != edit.index }.map(\.element.term),
                save: { save($0, at: edit.index) },
                delete: edit.index.map { index in { save(nil, at: index) } })
        }
    }

    /// Replaces (or with nil removes) the entry at `index`; a nil index appends.
    private func save(_ entry: DictationVocabularyEntry?, at index: Int?) {
        var list = entries
        switch (entry, index) {
        case let (entry?, index?) where list.indices.contains(index): list[index] = entry
        case let (entry?, nil): list.append(entry)
        case let (nil, index?) where list.indices.contains(index): list.remove(at: index)
        default: return
        }
        json = DictationVocabulary.encode(list)
        DictationController.shared.syncWithPreferences()
    }
}

private struct DictationVocabularyEditor: View {
    let strings: DictationStrings
    let isNew: Bool
    let otherTerms: [String]
    let save: (DictationVocabularyEntry) -> Void
    let delete: (() -> Void)?
    @State private var term: String
    @State private var soundsLike: String
    @Environment(\.dismiss) private var dismiss

    init(strings: DictationStrings, entry: DictationVocabularyEntry, isNew: Bool,
         otherTerms: [String], save: @escaping (DictationVocabularyEntry) -> Void, delete: (() -> Void)?) {
        self.strings = strings; self.isNew = isNew
        self.otherTerms = otherTerms; self.save = save; self.delete = delete
        _term = State(initialValue: entry.term)
        _soundsLike = State(initialValue: DictationVocabulary.variantsText(entry.soundsLike))
    }

    private var cleaned: DictationVocabularyEntry? {
        DictationVocabulary.cleaned([DictationVocabularyEntry(term: term, soundsLike: DictationVocabulary.variants(from: soundsLike))]).first
    }

    private var isDuplicate: Bool {
        guard let cleaned else { return false }
        return otherTerms.contains { $0.caseInsensitiveCompare(cleaned.term) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? strings.dictionaryNewTitle : strings.dictionaryEditTitle).font(.headline)
            Form {
                TextField(strings.dictionaryTermLabel, text: $term, prompt: Text(strings.dictionaryTermPlaceholder))
                VStack(alignment: .leading, spacing: 4) {
                    TextField(strings.dictionarySoundsLikeLabel, text: $soundsLike, prompt: Text(strings.dictionarySoundsLikePlaceholder))
                    Text(strings.dictionarySoundsLikeCaption).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.columns)
            if isDuplicate {
                Text(strings.dictionaryDuplicateTerm).font(.caption).foregroundStyle(.orange)
            }
            HStack {
                if let delete {
                    Button(strings.deleteButton, role: .destructive) { delete(); dismiss() }
                }
                Spacer()
                Button(strings.cancelButton) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(strings.dictionarySaveButton) {
                    if let cleaned { save(cleaned) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(cleaned == nil || isDuplicate)
            }
        }
        .padding(18)
        .frame(width: 420)
    }
}
