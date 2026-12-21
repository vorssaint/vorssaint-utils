// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// What the bar's password generator makes: how long, and which kinds of
/// character beside lowercase letters, which are always in.
struct CommandBarPasswordSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.commandBarPasswordLength) private var length = CommandBarPasswords.defaultLength
    @AppStorage(DefaultsKey.commandBarPasswordUppercase) private var uppercase = true
    @AppStorage(DefaultsKey.commandBarPasswordDigits) private var digits = true
    @AppStorage(DefaultsKey.commandBarPasswordSymbols) private var symbols = true

    private var text: CommandBarPasswordStrings { FeatureStrings.commandBarPasswords(l10n.language) }

    var body: some View {
        Section {
            // A length from an older build or a backup reads within the range.
            Stepper(value: Binding(get: { CommandBarPasswords.clampedLength(length) },
                                   set: { length = CommandBarPasswords.clampedLength($0) }),
                    in: CommandBarPasswords.lengthRange) {
                HStack {
                    Text(text.length)
                    Spacer()
                    Text("\(CommandBarPasswords.clampedLength(length))").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Toggle(text.uppercase + "  A–Z", isOn: $uppercase)
            Toggle(text.digits + "  0–9", isOn: $digits)
            Toggle(text.symbols + "  ! @ # $", isOn: $symbols)
        } header: {
            Label(text.sourceTitle, systemImage: CommandBarSource.passwords.symbolName)
        } footer: {
            Text(text.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
