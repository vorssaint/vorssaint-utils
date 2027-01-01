// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Agent Lock in Quick Tools: lock now, and the PIN and recovery answers it
/// needs first. Only digests are kept, so the fields start empty and saving
/// replaces the PIN and every answer together.
struct AgentLockSettingsSection: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var pin = ""
    @State private var answers = Array(repeating: "", count: AgentLockCredentials.questionCount)
    @State private var isSetUp = AgentLockCredentials.load() != nil

    var body: some View {
        let text = AgentLockStrings.make(l10n.language)
        Section {
            Button {
                CleaningModeManager.shared.activateAgentLock()
            } label: {
                Label(text.lockNow, systemImage: AppFeature.agentLock.symbolName)
            }
            .disabled(!isSetUp)
            Text(isSetUp ? text.caption : text.setUpFirst)
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField(text.pinField, text: $pin)
                .onChange(of: pin) { _, value in
                    let digits = String(value.filter { ("0"..."9").contains($0) }
                        .prefix(AgentLockCredentials.pinLength))
                    if digits != value { pin = digits }
                }
            Text(text.questionsCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(text.questions.indices, id: \.self) { index in
                TextField(text.questions[index], text: $answers[index])
            }
            Button(text.save, action: save)
                .disabled(!AgentLockCredentials.isComplete(pin: pin, answers: answers))
        } header: {
            Text(text.name)
        }
        .settingsFormSectionAnchor(.agentLock)
    }

    private func save() {
        guard let credentials = AgentLockCredentials(pin: pin, answers: answers) else { return }
        credentials.save()
        pin = ""
        answers = Array(repeating: "", count: AgentLockCredentials.questionCount)
        isSetUp = true
    }
}
