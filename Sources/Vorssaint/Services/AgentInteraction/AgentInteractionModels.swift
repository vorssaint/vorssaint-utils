// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentPromptOrigin: Equatable {
    let terminal: String
    let tty: String
    let terminalSession: String
    var verifiedRegistryTTY = false

    var canFocus: Bool {
        (terminal == "Apple_Terminal" && Self.validTTY(tty))
            || (terminal == "iTerm.app" && (UUID(uuidString: terminalSession) != nil || (verifiedRegistryTTY && Self.validTTY(tty))))
    }

    static func validTTY(_ tty: String) -> Bool {
        let suffix = tty.dropFirst("/dev/ttys".count)
        return tty.hasPrefix("/dev/ttys") && !suffix.isEmpty && suffix.count < 10
            && suffix.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

enum AgentInteractionProtocol {
    static let maximumBytes = 128 * 1024
    static let fallback = Data("{}".utf8)
}
