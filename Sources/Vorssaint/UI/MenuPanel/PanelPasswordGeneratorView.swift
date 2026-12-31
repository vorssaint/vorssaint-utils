// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The generator opened from the island's Tools page: the password in full,
/// another one at a tap, its length and kinds of character, and Copy.
struct PanelPasswordGeneratorView: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.commandBarPasswordLength) private var length = CommandBarPasswords.defaultLength
    @AppStorage(DefaultsKey.commandBarPasswordUppercase) private var uppercase = true
    @AppStorage(DefaultsKey.commandBarPasswordDigits) private var digits = true
    @AppStorage(DefaultsKey.commandBarPasswordSymbols) private var symbols = true
    @State private var password = ""
    /// Copy turns into a confirmation for a moment, right where it was clicked.
    @State private var copied = false

    var onClose: () -> Void
    private var text: CommandBarPasswordStrings { FeatureStrings.commandBarPasswords(l10n.language) }
    private var options: CommandBarPasswords.Options {
        CommandBarPasswords.Options(length: CommandBarPasswords.clampedLength(length),
                                    uppercase: uppercase, digits: digits, symbols: symbols)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(text.sourceTitle, systemImage: "key.horizontal")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
            Text(password)
                .font(.system(size: 15, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 8) {
                Button { password = CommandBarPasswords.generate(options) } label: {
                    Label(text.regenerate, systemImage: "arrow.clockwise")
                }
                Button {
                    let shown = password
                    PasswordGeneratorAction.copy(shown, announces: false) { didCopy in
                        // A failed copy shows only the failure, never the check.
                        guard didCopy, password == shown else { return }
                        withAnimation(.easeOut(duration: 0.15)) { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            withAnimation(.easeOut(duration: 0.2)) { copied = false }
                        }
                    }
                } label: {
                    Label(copied ? text.copied : text.copy, systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderedProminent)
                .tint(copied ? .green : .accentColor)
                Spacer()
            }
            .controlSize(.regular)
            HStack(spacing: 10) {
                Text(text.length).font(.system(size: 12))
                Slider(value: Binding(get: { Double(CommandBarPasswords.clampedLength(length)) },
                                      set: { length = Int($0.rounded()) }),
                       in: Double(CommandBarPasswords.lengthRange.lowerBound)...Double(CommandBarPasswords.lengthRange.upperBound), step: 1)
                Text("\(CommandBarPasswords.clampedLength(length))")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 26, alignment: .trailing)
            }
            HStack(spacing: 14) {
                Toggle("A–Z", isOn: $uppercase).help(text.uppercase)
                Toggle("0–9", isOn: $digits).help(text.digits)
                Toggle("! @ #", isOn: $symbols).help(text.symbols)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 12))
        }
        .onAppear { password = CommandBarPasswords.generate(options) }
        .onChange(of: options) { _, new in password = CommandBarPasswords.generate(new); copied = false }
        .onChange(of: password) { _, _ in copied = false }
    }
}
