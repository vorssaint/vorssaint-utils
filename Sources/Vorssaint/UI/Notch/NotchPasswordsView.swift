// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Saved logins in the island: copy a user name at once, or a password after
/// Touch ID, and make a fresh password. Nothing secret is drawn here; the
/// page lists titles and user names only.
struct NotchPasswordsView: View {
    let size: CGSize
    @ObservedObject private var vault = PasswordVault.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: PasswordVaultStrings { FeatureStrings.passwordVault(l10n.language) }

    var body: some View {
        Group {
            if vault.entries.isEmpty {
                NotchEmptyView(symbol: "key.horizontal", message: text.empty) {
                    NotchPillButton(title: text.add, prominent: true, action: openSettings)
                    NotchPillButton(title: FeatureStrings.commandBarPasswords(l10n.language).sourceTitle,
                                    action: PasswordGeneratorAction.generateAndCopy)
                }
            } else {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Label(text.title, systemImage: "key.horizontal.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        chip(FeatureStrings.commandBarPasswords(l10n.language).sourceTitle, symbol: "wand.and.sparkles",
                             action: PasswordGeneratorAction.generateAndCopy)
                        chip(text.add, symbol: "plus", action: openSettings)
                    }
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(vault.entries) { row($0) }
                        }
                    }
                    .scrollIndicators(.never)
                }
                .padding(.horizontal, 4)
            }
        }
        .frame(width: size.width, height: size.height)
        .onAppear { vault.reload() }
    }

    private func row(_ entry: PasswordVaultEntry) -> some View {
        HStack(spacing: 10) {
            Text(String(entry.title.prefix(1)).uppercased())
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color(hue: PasswordVaultActions.hue(for: entry.title), saturation: 0.45, brightness: 0.65),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                let detail = [entry.username, PasswordVaultEntry.host(of: entry.website)].filter { !$0.isEmpty }
                if !detail.isEmpty {
                    Text(detail.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if !entry.username.isEmpty {
                iconButton("person.crop.circle", text.copyUsername) {
                    PasswordVaultActions.copy(entry.username, secret: false, confirmation: text.usernameCopied)
                }
            }
            iconButton("key.horizontal", text.copyPassword) { PasswordVaultActions.copyPassword(of: entry, text: text) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func chip(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func openSettings() {
        NotchService.shared.collapse()
        SettingsRouter.shared.request(FeatureSettingsDestination(.passwordVault))
        (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
    }
}
