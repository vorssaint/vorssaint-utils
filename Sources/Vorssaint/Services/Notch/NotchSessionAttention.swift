// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Tracks pending sessions for reopening the island and reports each new alert once.
struct NotchSessionAttention {
    struct Completion: Hashable {
        let key: AgentSessionKey
        let date: Date
    }

    struct Changes {
        var sound: AgentAlertEvent?
        var completed: (target: Completion, title: String)?
    }

    private struct Signal: Equatable {
        let date: Date
        let event: AgentAlertEvent
    }
    private var announced: [AgentSessionKey: Signal] = [:]
    var hasPendingSessions: Bool { !announced.isEmpty }

    func isPending(_ completion: Completion) -> Bool {
        announced[completion.key] == Signal(date: completion.date, event: .completed)
    }

    mutating func update(_ sessions: [AgentSessionSnapshot]) -> Changes {
        var pending: [AgentSessionKey: Signal] = [:]
        var changes = Changes()
        for session in sessions {
            guard let date = session.attentionDate else { continue }
            let signal = Signal(date: date, event: session.lastConfirmedPhase == .waiting ? .inputRequired : .completed)
            pending[session.key] = signal
            guard announced[session.key] != signal else { continue }
            // Code keeps the question highlighted, but sounds only on completion.
            if signal.event == .inputRequired, session.provider == .claude,
               session.claudeCodeWindowID != nil || session.process.map(AgentSessionProcess.isClaudeDesktopCode) == true {
                continue
            }
            if changes.sound == nil { changes.sound = signal.event }
            // The monitor orders pending sessions newest first. Only one can
            // occupy the banner; the others keep their highlighted cards.
            if signal.event == .completed, changes.completed == nil {
                changes.completed = (Completion(key: session.key, date: date), session.displayTitle)
            }
        }
        announced = pending
        return changes
    }
}
