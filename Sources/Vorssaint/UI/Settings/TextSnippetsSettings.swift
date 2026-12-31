// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The text snippets page: the enable toggle, the snippet list and a simple
/// editor sheet. Edits persist to defaults and nudge the service, so a change
/// works on the very next keystroke.
struct TextSnippetsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var library = SnippetLibraryService.shared
    @ObservedObject private var secureInput = SecureInputMonitor.shared
    @AppStorage(DefaultsKey.textSnippetsEnabled) private var enabled = false
    @AppStorage(DefaultsKey.snippetLibraryEnabled) private var libraryEnabled = false
    @AppStorage(DefaultsKey.snippetSoundEnabled) private var soundEnabled = false
    @AppStorage(DefaultsKey.snippetSoundName) private var soundName = Defaults.defaultSnippetSoundName
    @State private var snippets: [TextSnippet] = TextSnippetSupport.decode(
        UserDefaults.standard.data(forKey: DefaultsKey.textSnippets))
    @State private var editing: TextSnippet?
    @State private var creating = false

    private var text: SnippetFeatureStrings {
        FeatureStrings.snippets(l10n.language)
    }

    var body: some View {
        Form {
            Section {
                Toggle(text.enable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        TextSnippetService.shared.syncWithPreferences()
                    }
                Text(text.enableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if enabled, !permissions.accessibility {
                    PermissionRow(kind: .accessibility)
                }
                if enabled {
                    Toggle(text.soundToggle, isOn: $soundEnabled)
                        .onChange(of: soundEnabled) { _, _ in
                            TextSnippetService.shared.syncExpansionSound()
                        }
                    Text(text.soundCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if soundEnabled {
                        Picker(text.soundPickerLabel, selection: $soundName) {
                            ForEach(AlertSoundStrings.sortedNames(TextSnippetSupport.alertSoundNames,
                                                                  language: l10n.language), id: \.self) { name in
                                Text(AlertSoundStrings.displayName(for: name, language: l10n.language)).tag(name)
                            }
                            // A name stored on another Mac, or dropped by a
                            // macOS update, needs a row of its own or the
                            // picker shows an empty selection. Asked through
                            // the same resolver the service arms the sound
                            // with, so the row cannot call a name usable that
                            // an expansion would substitute away from.
                            if TextSnippetSupport.resolvedSoundName(stored: soundName) != soundName {
                                Text(text.soundUnavailable).tag(soundName)
                            }
                        }
                        .onChange(of: soundName) { _, _ in
                            TextSnippetService.shared.syncExpansionSound()
                            TextSnippetService.shared.previewExpansionSound()
                        }
                    }
                }
            }

            Section {
                Toggle(text.libraryToggle, isOn: $libraryEnabled)
                    .onChange(of: libraryEnabled) { _, _ in
                        SnippetLibraryService.shared.syncWithPreferences()
                    }
                Text(text.libraryCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if libraryEnabled {
                    ShortcutPreferenceRow(role: .snippetLibrary,
                                          isEnabled: libraryEnabled) {
                        SnippetLibraryService.shared.syncWithPreferences()
                    }
                    if library.shortcutRegistrationFailed {
                        Text(l10n.s.shortcutUnavailable)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text(text.libraryTitle)
            }

            // The library beeps under secure input whether or not trigger
            // expansion is on, so either toggle earns the explanation. It
            // answers to both, so it sits under both rather than inside the
            // section for one of them.
            if enabled || libraryEnabled, secureInput.holder != .off {
                Section { SecureInputRow() }
            }

            Section {
                if snippets.isEmpty {
                    Text(text.emptyList)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(TextSnippetSupport.sortedForDisplay(snippets)) { snippet in
                    SnippetRow(snippet: snippet,
                               reviewHint: SnippetScriptApproval.allows(snippet) ? nil : text.scriptNeedsReview,
                               modeLabel: snippet.expansion == .immediate
                                   ? text.expansionImmediate
                                   : text.expansionDelimiter,
                               toggle: { setEnabled($0, id: snippet.id) },
                               edit: { editing = snippet })
                }
                Button {
                    creating = true
                } label: {
                    Label(text.addButton, systemImage: "plus")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(text.variablesHint)
                    Text(text.variablesCaption)
                    Text(text.variablesFormatCaption)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .observesSecureInput(isActive: enabled || libraryEnabled)
        .sheet(isPresented: $creating) {
            SnippetEditor(text: text,
                          snippet: TextSnippet(),
                          isNew: true,
                          others: snippets,
                          save: { save($0) },
                          delete: nil)
        }
        .sheet(item: $editing) { snippet in
            SnippetEditor(text: text,
                          snippet: snippet,
                          isNew: false,
                          others: snippets.filter { $0.id != snippet.id },
                          save: { save($0) },
                          delete: { remove(id: snippet.id) })
        }
    }

    /// Saving in the editor, where the script and its text are on screen, is
    /// what allows the script on this Mac.
    private func save(_ snippet: TextSnippet) {
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        } else {
            snippets.append(snippet)
        }
        SnippetScriptApproval.approve(snippet, among: snippets)
        persist()
    }

    private func remove(id: UUID) {
        snippets.removeAll { $0.id == id }
        SnippetScriptApproval.approve(nil, among: snippets)
        persist()
    }

    private func setEnabled(_ on: Bool, id: UUID) {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return }
        snippets[index].enabled = on
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(TextSnippetSupport.encode(snippets),
                                  forKey: DefaultsKey.textSnippets)
        TextSnippetService.shared.syncWithPreferences()
        SnippetLibraryService.shared.syncWithPreferences()
    }
}

private struct SnippetRow: View {
    let snippet: TextSnippet
    let reviewHint: String?
    let modeLabel: String
    let toggle: (Bool) -> Void
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(snippet.name.isEmpty ? snippet.trigger : snippet.name)
                            .fontWeight(.medium)
                        Text(snippet.trigger)
                            .font(.caption.monospaced())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            )
                        if snippet.script != nil {
                            Image(systemName: "terminal")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !snippet.folder.isEmpty {
                            Label(snippet.folder, systemImage: "folder")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(snippet.preview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let reviewHint {
                        Text(reviewHint)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            Text(modeLabel)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Toggle("", isOn: Binding(get: { snippet.enabled }, set: toggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 1)
    }
}

/// Holds the replacement field's text view so the date/time builder can
/// edit through it. Weak, since the view belongs to the editor sheet.
private final class EditorHandle {
    weak var view: NSTextView?
}

private struct SnippetEditor: View {
    let text: SnippetFeatureStrings
    @State var snippet: TextSnippet
    let isNew: Bool
    let others: [TextSnippet]
    let save: (TextSnippet) -> Void
    let delete: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @State private var replacementSelection: Range<Int>?
    @State private var showingDateBuilder = false
    @State private var dateBuilderInitial: TextSnippetSupport.DetectedDateToken?
    /// @State so the handle outlives a view rebuild, and a class so the
    /// text view can be stored into it while it is being made without
    /// publishing a change from inside a view update.
    @State private var replacementEditor = EditorHandle()

    private var sanitizedTrigger: String {
        TextSnippetSupport.sanitizedTrigger(snippet.trigger)
    }

    private var triggerTooShort: Bool {
        sanitizedTrigger.count < 2
    }

    private var duplicateTrigger: Bool {
        others.contains { other in
            if snippet.ignoresCase || other.ignoresCase {
                return other.trigger.compare(sanitizedTrigger, options: .caseInsensitive) == .orderedSame
            }
            return other.trigger == sanitizedTrigger
        }
    }

    private var scriptPath: String {
        (snippet.script?.path ?? "").trimmingCharacters(in: .whitespaces)
    }

    private var scriptOutput: Binding<TextSnippet.Script.Output?> {
        Binding(get: { snippet.script?.output }, set: { output in
            snippet.script = output.map { TextSnippet.Script(path: snippet.script?.path ?? "", output: $0) }
        })
    }

    private var scriptCaption: String? {
        switch snippet.script?.output {
        case .text: return text.scriptTextCaption
        case .action: return text.scriptActionCaption
        case .file: return text.scriptFileCaption
        case .unsupported: return text.scriptNeedsReview
        case nil: return nil
        }
    }

    @ViewBuilder private var scriptFields: some View {
        Picker(text.scriptPickerLabel, selection: scriptOutput) {
            if snippet.script?.output == .unsupported {
                Text("—").tag(TextSnippet.Script.Output?.some(.unsupported))
            }
            Text(text.scriptOutputNone).tag(TextSnippet.Script.Output?.none)
            Text(text.scriptOutputText).tag(TextSnippet.Script.Output?.some(.text))
            Text(text.scriptOutputFile).tag(TextSnippet.Script.Output?.some(.file))
            Text(text.scriptOutputAction).tag(TextSnippet.Script.Output?.some(.action))
        }
        if let scriptCaption {
            HStack(spacing: 6) {
                TextField(text.scriptPathLabel,
                          text: Binding(get: { snippet.script?.path ?? "" },
                                        set: { snippet.script?.path = $0 }))
                Button(FeatureStrings.radialMenu(l10n.language).chooseButton) { chooseScript() }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(scriptCaption)
                Text(text.scriptTrustCaption)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseScript() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        snippet.script?.path = url.path
    }

    private var folderSuggestions: [String] {
        TextSnippetSupport.folderSuggestions(others)
    }

    private var selectedRange: Range<String.Index> {
        TextSnippetSupport.selectionRange(in: snippet.replacement,
                                          offsets: replacementSelection)
    }

    private var detectedTokenAtCursor: TextSnippetSupport.DetectedDateToken? {
        TextSnippetSupport.dateToken(in: snippet.replacement, at: selectedRange.lowerBound)
    }

    /// Splices the built token into the replacement text, replacing an
    /// existing token in edit mode or the current selection otherwise.
    /// Edits through the text view rather than the binding so the insert
    /// joins its undo stack and leaves the caret after the token; going
    /// through the binding replaces the whole string, which drops the
    /// caret at the end and discards everything the user could undo.
    private func insertDateToken(_ tokenText: String) {
        let text = snippet.replacement
        let range = TextSnippetSupport.selectionRange(
            in: text, offsets: dateBuilderInitial?.offsets ?? replacementSelection)
        guard let textView = replacementEditor.view else {
            snippet.replacement.replaceSubrange(range, with: tokenText)
            return
        }
        let target = NSRange(range, in: text)
        guard textView.shouldChangeText(in: target, replacementString: tokenText) else { return }
        textView.replaceCharacters(in: target, with: tokenText)
        textView.didChangeText()
        textView.setSelectedRange(
            NSRange(location: target.location + (tokenText as NSString).length, length: 0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? text.newTitle : text.editTitle)
                .font(.headline)
            Form {
                TextField(text.nameLabel, text: $snippet.name, prompt: Text(text.namePlaceholder))
                TextField(text.triggerLabel, text: $snippet.trigger, prompt: Text(text.triggerPlaceholder))
                    .font(.body.monospaced())
                Picker(text.expansionLabel, selection: $snippet.expansion) {
                    Text(text.expansionDelimiter).tag(TextSnippet.Expansion.afterDelimiter)
                    Text(text.expansionImmediate).tag(TextSnippet.Expansion.immediate)
                }
                Toggle(text.ignoreCaseLabel, isOn: $snippet.ignoresCase)
                HStack(spacing: 6) {
                    TextField(text.folderLabel, text: $snippet.folder, prompt: Text(text.folderPlaceholder))
                    if !folderSuggestions.isEmpty {
                        Menu {
                            ForEach(folderSuggestions, id: \.self) { name in
                                Button(name) { snippet.folder = name }
                            }
                        } label: {
                            Image(systemName: "folder")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                Toggle(text.showInLibraryLabel, isOn: $snippet.showsInLibrary)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(text.replacementLabel)
                        Spacer()
                        Button {
                            dateBuilderInitial = detectedTokenAtCursor
                            showingDateBuilder = true
                        } label: {
                            Label(detectedTokenAtCursor == nil ? text.dateTimeInsertButton : text.dateTimeEditButton,
                                  systemImage: "calendar.badge.plus")
                        }
                        .popover(isPresented: $showingDateBuilder) {
                            DateVariableBuilder(
                                text: text,
                                cancelLabel: l10n.s.uninstallerCancel,
                                locale: .current,
                                initial: dateBuilderInitial,
                                confirm: { tokenText in
                                    insertDateToken(tokenText)
                                    showingDateBuilder = false
                                },
                                cancel: { showingDateBuilder = false }
                            )
                            .frame(width: 340)
                        }
                    }
                    PlainTextEditor(text: $snippet.replacement,
                                    selectedRange: $replacementSelection,
                                    onCreate: { replacementEditor.view = $0 })
                        .frame(minHeight: 76)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12))
                        )
                    Text(text.variablesHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(text.editorFormatCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                scriptFields
            }
            .formStyle(.columns)
            if triggerTooShort, !snippet.trigger.isEmpty {
                Text(text.triggerTooShort)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if duplicateTrigger {
                Text(text.duplicateTrigger)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack {
                if let delete {
                    Button(role: .destructive) {
                        delete()
                        dismiss()
                    } label: {
                        Text(text.deleteButton)
                    }
                }
                Spacer()
                Button(l10n.s.uninstallerCancel) { dismiss() }
                Button(text.saveButton) {
                    var saved = snippet
                    saved.trigger = sanitizedTrigger
                    saved.name = snippet.name.trimmingCharacters(in: .whitespaces)
                    saved.folder = TextSnippetSupport.sanitizedFolder(snippet.folder)
                    saved.script?.path = scriptPath
                    save(saved)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(triggerTooShort || duplicateTrigger || snippet.script?.output == .unsupported
                          || (snippet.script == nil ? snippet.replacement.isEmpty
                              : !(scriptPath as NSString).expandingTildeInPath.hasPrefix("/")))
            }
        }
        .padding(18)
        .frame(width: 440)
    }
}
