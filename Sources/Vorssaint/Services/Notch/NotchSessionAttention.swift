// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Tracks pending sessions for reopening the island and reports each new alert once.
struct NotchSessionAttention {
    private struct Signal: Equatable {
        let date: Date
        let event: AgentAlertEvent
    }
    private var announced: [AgentSessionKey: Signal] = [:]
    var hasPendingSessions: Bool { !announced.isEmpty }

    mutating func update(_ sessions: [AgentSessionSnapshot]) -> AgentAlertEvent? {
        var pending: [AgentSessionKey: Signal] = [:]
        var sound: AgentAlertEvent?
        for session in sessions {
            guard let date = session.attentionDate else { continue }
            let signal = Signal(date: date, event: session.lastConfirmedPhase == .waiting ? .inputRequired : .completed)
            pending[session.key] = signal
            if sound == nil, announced[session.key] != signal { sound = signal.event }
        }
        announced = pending
        return sound
    }
}
