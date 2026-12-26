// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

private extension NotchShortcutDestination {
    func title(_ language: AppLanguage) -> String {
        switch self {
        case .islandButtons: return FeatureStrings.notchEditor(language).quickActions
        case .controls: return FeatureStrings.notch(language).controls
        case .tools: return FeatureStrings.notch(language).tools
        case .shortcutsPage: return NotchCustomShortcutStrings.localized(language).title
        }
    }
}

struct NotchCustomShortcutsSettings: View {
    @AppStorage(DefaultsKey.notchCustomShortcuts) private var data = Data()
    @ObservedObject private var l10n = L10n.shared
    @State private var draft: NotchCustomShortcut?
    @State private var removing: NotchCustomShortcut?

    private var strings: NotchCustomShortcutStrings { .localized(l10n.language) }
    private var shortcuts: [NotchCustomShortcut] { NotchCustomShortcutSupport.stored() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(strings.title).font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    draft = NotchCustomShortcut(name: "", shortcutName: "", symbol: "bolt.fill")
                } label: {
                    Label(strings.add, systemImage: "plus")
                }
                .disabled(shortcuts.count >= NotchCustomShortcutSupport.maximumCount)
            }
            if shortcuts.isEmpty {
                Text(strings.empty).font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(shortcuts) { shortcut in
                    HStack(spacing: 10) {
                        Image(systemName: shortcut.symbol).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shortcut.name).lineLimit(1)
                            Text(shortcut.destinations.map { $0.title(l10n.language) }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            draft = shortcut
                        } label: {
                            Image(systemName: "pencil").frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(strings.edit): \(shortcut.name)")
                        .help(strings.edit)
                        Button(role: .destructive) { removing = shortcut } label: {
                            Image(systemName: "trash").frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(strings.delete): \(shortcut.name)")
                        .help(strings.delete)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .sheet(item: $draft) { draft in
            NotchCustomShortcutEditor(shortcut: draft, strings: strings) { saved in
                var values = shortcuts
                if let index = values.firstIndex(where: { $0.id == saved.id }) { values[index] = saved }
                else { values.append(saved) }
                data = NotchCustomShortcutSupport.encoded(values)
            }
        }
        .confirmationDialog(strings.delete, isPresented: Binding(
            get: { removing != nil },
            set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible) {
            Button(strings.delete, role: .destructive) {
                guard let removing else { return }
                data = NotchCustomShortcutSupport.encoded(shortcuts.filter { $0.id != removing.id })
                self.removing = nil
            }
        } message: {
            Text(removing?.name ?? "")
        }
    }
}

private struct NotchCustomShortcutEditor: View {
    let shortcut: NotchCustomShortcut
    let strings: NotchCustomShortcutStrings
    let save: (NotchCustomShortcut) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @State private var name: String
    @State private var shortcutName: String
    @State private var symbol: String
    @State private var destinations: Set<NotchShortcutDestination>

    init(shortcut: NotchCustomShortcut, strings: NotchCustomShortcutStrings, save: @escaping (NotchCustomShortcut) -> Void) {
        self.shortcut = shortcut
        self.strings = strings
        self.save = save
        _name = State(initialValue: shortcut.name)
        _shortcutName = State(initialValue: shortcut.shortcutName)
        _symbol = State(initialValue: shortcut.symbol)
        _destinations = State(initialValue: Set(shortcut.destinations))
    }

    private var iconLabel: String { SymbolPickerStrings.localized(l10n.language).icon }
    /// A shortcut with nowhere to appear could never be used.
    private var valid: Bool {
        !destinations.isEmpty &&
        NotchCustomShortcutSupport.isValid(name: name, shortcutName: shortcutName, symbol: symbol)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(shortcut.name.isEmpty ? strings.add : strings.edit)
                .font(.title2.bold())
                .padding([.horizontal, .top], 20)
            Form {
                Section {
                    TextField(strings.name, text: $name)
                    LabeledContent(iconLabel) { SymbolPickerButton(symbol: $symbol, suggested: RadialMenuSupport.symbolNames) }
                    // Last, so the hint below it reads as its own.
                    TextField(strings.shortcutName, text: $shortcutName)
                } footer: {
                    Text(strings.shortcutNameHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Section(strings.showIn) {
                    ForEach(NotchShortcutDestination.allCases) { destination in
                        Toggle(destination.title(l10n.language), isOn: Binding(
                            get: { destinations.contains(destination) },
                            set: { enabled in
                                if enabled { destinations.insert(destination) }
                                else { destinations.remove(destination) }
                            }
                        ))
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(strings.cancel, role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(strings.save) {
                    save(NotchCustomShortcut(id: shortcut.id, name: name,
                                             shortcutName: shortcutName, symbol: symbol,
                                             destinations: NotchShortcutDestination.allCases.filter(destinations.contains)))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
    }
}
