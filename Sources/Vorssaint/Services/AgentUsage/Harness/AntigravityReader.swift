// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Placeholder harness reader for Antigravity CLI (`agy`).
/// Live account quota comes from `AgentAntigravityServer` (`agy usage --json`),
/// because Antigravity CLI stores conversation summaries in SQLite and binary
/// protos rather than token-bearing JSONL logs.
struct AntigravityReader: AgentHarnessReader {
    var provider: AgentProvider { .antigravity }

    func parse(_ line: Data, state: inout AgentLogState, now: Date) -> [AgentLogEntry] {
        []
    }
}
