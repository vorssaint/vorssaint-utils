// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Saved logins: search, copy, show after unlocking, edit and delete. The
/// list itself never holds a password; one is read when it is asked for.
struct PasswordVaultSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var vault = PasswordVault.shared
    @State private var query = ""
    @State private var editing: PasswordVaultEntry?
    @State private var creating = false
    @State private var revealed: [UUID: String] = [:]
    @State private var deleting: PasswordVaultEntry?
    @State private var codes: [UUID: OneTimeCode] = [:]

    private var text: PasswordVaultStrings { FeatureStrings.passwordVault(l10n.language) }
    private var shown: [PasswordVaultEntry] { vault.entries.filter { $0.matches(query) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(text.search, text: $query).textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button { creating = true } label: { Label(text.add, systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }
                if vault.lastError != nil {
                    Label(text.failed, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
                SettingsCard {
                    if shown.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "key.viewfinder").font(.system(size: 30)).foregroundStyle(.secondary)
                                Text(text.empty).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 28)
                            Spacer()
                        }
                    } else {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 { Divider() }
                            row(entry)
                        }
                    }
                }
            }
            .padding(22)
        }
        .onAppear { vault.reload() }
        .onDisappear { revealed.removeAll(); codes.removeAll() }
        // A shown password goes when the vault closes: the Mac locking or the
        // unlock window running out, even with the window still open.
        .onReceive(NotificationCenter.default.publisher(for: PasswordVaultLock.didLock)) { _ in
            revealed.removeAll()
            codes.removeAll()
        }
        .sheet(isPresented: $creating) {
            PasswordVaultEditor(entry: nil, text: text) { creating = false }
        }
        .sheet(item: $editing) { entry in
            PasswordVaultEditor(entry: entry, text: text) {
                codes[entry.id] = nil
                editing = nil
            }
        }
        .confirmationDialog(text.deleteConfirm, isPresented: Binding(get: { deleting != nil },
                                                                     set: { if !$0 { deleting = nil } })) {
            Button(text.delete, role: .destructive) {
                if let deleting {
                    vault.delete(deleting.id)
                    revealed[deleting.id] = nil
                    codes[deleting.id] = nil
                }
                deleting = nil
            }
            Button(text.cancel, role: .cancel) { deleting = nil }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "key.horizontal.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(LinearGradient(colors: [Color(red: 0.36, green: 0.62, blue: 1), Color(red: 0.55, green: 0.4, blue: 1)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(text.title).font(.title2.bold())
                Text(text.pageHint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ entry: PasswordVaultEntry) -> some View {
        HStack(spacing: 12) {
            Text(String(entry.title.prefix(1)).uppercased())
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color(hue: PasswordVaultActions.hue(for: entry.title), saturation: 0.45, brightness: 0.7),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.body.weight(.medium)).lineLimit(1)
                Text([entry.username, PasswordVaultEntry.host(of: entry.website)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let password = revealed[entry.id] {
                    Text(password).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                }
                if let code = codes[entry.id] {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("\(code.code(at: context.date))  ·  \(code.secondsLeft(at: context.date))s")
                            .font(.system(.callout, design: .monospaced))
                    }
                }
            }
            Spacer(minLength: 8)
            iconButton(revealed[entry.id] == nil ? "eye" : "eye.slash",
                       revealed[entry.id] == nil ? text.reveal : text.hide) { toggleReveal(entry) }
            if !entry.username.isEmpty {
                iconButton("person.crop.circle", text.copyUsername) {
                    PasswordVaultActions.copy(entry.username, secret: false, confirmation: text.usernameCopied)
                }
            }
            iconButton("doc.on.doc", text.copyPassword) { PasswordVaultActions.copyPassword(of: entry, text: text) }
            if entry.hasCode == true {
                iconButton("clock.badge.checkmark", text.copyCode) {
                    PasswordVaultActions.copyCode(of: entry, text: text)
                }
            }
            iconButton("pencil", text.edit) { editing = entry }
            iconButton("trash", text.delete) { deleting = entry }
        }
        .padding(.vertical, 4)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 22, height: 22) }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
    }

    private func toggleReveal(_ entry: PasswordVaultEntry) {
        if revealed[entry.id] != nil { revealed[entry.id] = nil; codes[entry.id] = nil; return }
        PasswordVaultLock.shared.unlock(reason: text.unlockReason) { ok in
            guard ok, let password = vault.password(for: entry.id) else { return }
            revealed[entry.id] = password
            if entry.hasCode == true { codes[entry.id] = vault.oneTimeCode(for: entry.id) }
        }
    }
}
