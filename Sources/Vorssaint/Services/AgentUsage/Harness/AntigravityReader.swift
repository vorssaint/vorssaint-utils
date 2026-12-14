// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Antigravity keeps session state in its SQLite summary database and reports
/// quota through the `agy` CLI rather than JSONL logs.
struct AntigravityReader: AgentHarnessReader {
    let provider: AgentProvider = .antigravity

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        []
    }
}
