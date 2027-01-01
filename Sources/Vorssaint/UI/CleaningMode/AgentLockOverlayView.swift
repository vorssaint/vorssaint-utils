// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The PIN screen Agent Lock shows on every display. Keys reach it through the
/// lock's event tap, never through AppKit focus, so nothing typed here can
/// land in an app. Its buttons only move between the PIN and the recovery
/// questions; none of them unlocks.
struct AgentLockOverlayView: View {
    @ObservedObject private var manager = CleaningModeManager.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = AgentLockStrings.make(l10n.language)
        let entry = manager.agentEntry
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: AppFeature.agentLock.symbolName)
                    .font(.system(size: 48, weight: .regular))
                    .foregroundStyle(.white)

                Text(text.overlayTitle)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)

                Text(prompt(entry.step, text))
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)

                if entry.wantsDigits {
                    pinDots(filled: entry.typed.count)
                } else {
                    answerField(entry.typed)
                    Text(text.answerHint)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }

                status(entry, text)
                    .frame(minHeight: 18)

                HStack(spacing: 12) {
                    switch entry.step {
                    case .pin:
                        if !entry.questions.isEmpty {
                            overlayButton(text.forgotPIN) { manager.agentForgotPIN() }
                        }
                    case .answer:
                        if entry.questions.count > 1 {
                            overlayButton(text.otherQuestion) { manager.agentNextQuestion() }
                        }
                        overlayButton(text.back) { manager.agentCancelEntry() }
                    case .newPIN, .confirmPIN:
                        EmptyView()
                    }
                }

                Text(text.overlayHint)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 6)
            }
            .padding(44)
            .frame(maxWidth: 520)
        }
    }

    private func prompt(_ step: AgentLockEntry.Step, _ text: AgentLockStrings) -> String {
        switch step {
        case .pin: return text.enterPIN
        case .answer(let question): return text.questions[question]
        case .newPIN: return text.newPIN
        case .confirmPIN: return text.confirmPIN
        }
    }

    /// The pause countdown replaces any notice until the lock listens again.
    /// Only a pause runs a timer, so a lock left up for hours stays idle.
    @ViewBuilder
    private func status(_ entry: AgentLockEntry, _ text: AgentLockStrings) -> some View {
        if entry.pausedUntil > ProcessInfo.processInfo.systemUptime {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let remaining = Int((entry.pausedUntil - ProcessInfo.processInfo.systemUptime).rounded(.up))
                statusText(remaining > 0 ? String(format: text.pausedFormat, remaining)
                                         : notice(entry.notice, text))
            }
        } else {
            statusText(notice(entry.notice, text))
        }
    }

    private func statusText(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.orange)
    }

    private func notice(_ notice: AgentLockEntry.Notice, _ text: AgentLockStrings) -> String {
        switch notice {
        case .none: return ""
        case .wrongPIN: return text.wrongPIN
        case .wrongAnswer: return text.wrongAnswer
        case .mismatch: return text.mismatch
        }
    }

    private func pinDots(filled: Int) -> some View {
        HStack(spacing: 14) {
            ForEach(0..<AgentLockCredentials.pinLength, id: \.self) { index in
                Circle()
                    .fill(index < filled ? Color.white : Color.white.opacity(0.22))
                    .frame(width: 14, height: 14)
            }
        }
        .animation(.easeOut(duration: 0.15), value: filled)
    }

    private func answerField(_ typed: String) -> some View {
        Text(typed.isEmpty ? " " : typed)
            .font(.system(size: 17))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(width: 320, alignment: .leading)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.12))
            )
    }

    private func overlayButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.vertical, 8)
                .padding(.horizontal, 16)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.16)))
        }
        .buttonStyle(.plain)
    }
}
