// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AntigravityUsageTests {
    static func run(_ suite: TestSuite) {
        let observed = Date(timeIntervalSince1970: 1_800_000_000)
        let data = Data(#"""
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.96,
                      "reset_time": "2027-01-20T06:37:24Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.88,
                      "reset_time": "2027-01-15T11:37:24Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "3p-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 1,
                      "reset_time": "1970-01-01T00:00:00Z"
                    },
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 1,
                      "reset_time": "1970-01-01T00:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """#.utf8)

        guard let readings = AntigravityUsageParser.readings(data, observedAt: observed), readings.count == 2 else {
            suite.expect(false, "Antigravity multi-group usage response parses")
            return
        }

        let gemini = readings[0]
        suite.expect(gemini.id == "gemini-models" && gemini.name == "Gemini Models"
                        && gemini.limits.provider == .antigravity && gemini.limits.source == .account
                        && gemini.limits.observedAt == observed
                        && gemini.limits.windows.map(\.kind) == [.session, .weekly]
                        && gemini.limits.windows.map(\.minutes) == [300, 10_080],
                     "Antigravity groups order 5-hour session before weekly and keep provider metadata")
        suite.expectClose(gemini.limits.windows[0].usedPercent, 12, "remaining_fraction 0.88 converts to 12% used")
        suite.expectClose(gemini.limits.windows[1].usedPercent, 4, "remaining_fraction 0.96 converts to 4% used")
        suite.expect(gemini.limits.windows[0].resetsAt == AgentLogParser.timestamp("2027-01-15T11:37:24Z"),
                     "Antigravity ISO-8601 reset timestamps parse")

        let thirdParty = readings[1]
        suite.expect(thirdParty.id == "claude-and-gpt-models" && thirdParty.name == "Claude and GPT models"
                        && thirdParty.limits.windows.allSatisfy { $0.usedPercent == 0 && $0.resetsAt == nil },
                     "unused Antigravity buckets with epoch-zero reset_time omit reset timestamps")

        let merged = AntigravityUsageParser.limits(for: readings)
        suite.expect(merged?.windows.count == 4 && merged?.provider == .antigravity
                        && Set(merged?.windows.map(\.id) ?? []).count == 4,
                     "merged Antigravity limits combine all groups without colliding window IDs")

        let expiredAt = AgentLogParser.timestamp("2027-01-15T11:37:25Z")!
        suite.expect(gemini.currentLimits(at: expiredAt)?.windows.count == 1
                        && thirdParty.currentLimits(at: expiredAt)?.windows.count == 2,
                     "expired Antigravity windows drop while untouched buckets without reset times remain")

        let invalid = [
            Data("{}".utf8),
            Data(#"{"status":"ERROR","command":{"data":{"groups":[]}}}"#.utf8),
            Data("not json".utf8),
            Data(repeating: 0x20, count: 4 * 1024 * 1024 + 1)
        ]
        suite.expect(invalid.allSatisfy { AntigravityUsageParser.readings($0, observedAt: observed) == nil },
                     "malformed, failed, and oversized Antigravity responses are rejected")

        let badBuckets = Data(#"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"Bad","buckets":[{"id":"a","window":"5h","remaining_fraction":-0.1},{"id":"b","window":"5h","remaining_fraction":1.5},{"id":"c","window":"5h","remaining_fraction":true}]}]}}}"#.utf8)
        suite.expect(AntigravityUsageParser.readings(badBuckets, observedAt: observed) == [],
                     "out-of-range and boolean Antigravity fractions produce no allowance")

        AntigravityReaderTests.run(suite)
    }
}
