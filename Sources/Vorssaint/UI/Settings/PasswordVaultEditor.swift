// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Adds a login or changes one. An existing password stays untouched unless
/// a new one is typed or generated, so editing a title never needs Touch ID.
struct PasswordVaultEditor: View {
    let entry: PasswordVaultEntry?
    let text: PasswordVaultStrings
    let done: () -> Void

    @State private var title = ""
    @State private var username = ""
    @State private var password = ""
    @State private var website = ""
    @State private var notes = ""
    @State private var codeKey = ""
    @State private var removesCode = false
    @State private var showsPassword = false
    @State private var failed = false

    private var canSave: Bool {
        let named = !(title + website + username).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return named && (entry != nil || !password.isEmpty) && !invalidCodeKey
    }

    private var invalidCodeKey: Bool {
        !codeKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && OneTimeCode.parse(codeKey) == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(entry == nil ? text.add : text.edit).font(.title3.bold())
            Form {
                TextField(text.titleField, text: $title)
                TextField(text.username, text: $username)
                HStack(spacing: 6) {
                    Group {
                        if showsPassword {
                            TextField(text.password, text: $password)
                        } else {
                            SecureField(text.password, text: $password)
                        }
                    }
                    .font(.system(.body, design: .monospaced))
                    Button { showsPassword.toggle() } label: {
                        Image(systemName: showsPassword ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                    .help(showsPassword ? text.hide : text.reveal)
                    Button(text.generate) {
                        password = CommandBarPasswords.generate(CommandBarPasswords.options())
                        showsPassword = true
                    }
                }
                TextField(text.website, text: $website)
                HStack(spacing: 6) {
                    SecureField(text.codeKey, text: $codeKey)
                        .font(.system(.body, design: .monospaced))
                        .disabled(removesCode)
                    if entry?.hasCode == true {
                        Toggle(text.delete, isOn: $removesCode)
                    }
                }
                Text(invalidCodeKey ? text.invalidCodeKey : text.codeKeyHint)
                    .font(.caption)
                    .foregroundStyle(invalidCodeKey ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                TextField(text.notes, text: $notes, axis: .vertical).lineLimit(2...5)
            }
            .formStyle(.grouped)
            if failed {
                Label(text.failed, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }
            HStack {
                Spacer()
                Button(text.cancel, role: .cancel, action: done).keyboardShortcut(.cancelAction)
                Button(text.save) {
                    var saved = entry ?? PasswordVaultEntry(title: title)
                    saved.title = title
                    saved.username = username
                    saved.website = website
                    saved.notes = notes
                    let key: String? = removesCode ? "" : (codeKey.isEmpty ? nil : codeKey)
                    if PasswordVault.shared.save(saved, password: password.isEmpty ? nil : password, codeKey: key) {
                        done()
                    } else {
                        failed = true
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            guard let entry else { return }
            title = entry.title
            username = entry.username
            website = entry.website
            notes = entry.notes
        }
    }
}
