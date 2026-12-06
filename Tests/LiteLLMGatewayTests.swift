// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LiteLLMGatewayTests {
    static func run(_ suite: TestSuite) {
        let now = Date(timeIntervalSince1970: 0)
        func decode(_ fields: String) -> LiteLLMBudget? {
            LiteLLMBudget.decode(Data(("{\"info\":" + fields + "}").utf8), now: now)
        }
        let over = decode(#"{"spend":42.75,"max_budget":40,"budget_reset_at":"2026-10-16T00:00:00Z"}"#)
        suite.expect(over?.spend == 42.75 && over?.cap == 40 && over?.reset != nil,
                     "key info preserves actual spend above the cap and its reset")
        suite.expect(decode(#"{"spend":0,"max_budget":null}"#)?.spend == 0
                        && decode(#"{"spend":0,"max_budget":0}"#)?.cap == 0
                        && decode(#"{"spend":false}"#) == nil
                        && decode(#"{"spend":0,"budget_reset_at":"1969-10-14T00:00:00Z"}"#) == nil,
                     "missing and zero caps, invalid spend and expired readings")
        suite.expect(LiteLLMGateway.endpoint(base: "https://gateway.example/work/")?.path == "/work/key/info"
                        && LiteLLMGateway.endpoint(base: "http://127.0.0.1:8080") != nil
                        && LiteLLMGateway.endpoint(base: "http://gateway.example") == nil
                        && LiteLLMGateway.endpoint(base: "https://name:password@gateway.example") == nil
                        && LiteLLMGateway.endpoint(base: "https://gateway.example/?key=value") == nil,
                     "gateway base preserves deployment prefix and confines cleartext to loopback")
    }
}
