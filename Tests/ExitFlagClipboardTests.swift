// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum ExitFlagClipboardTests {
    static func run(_ suite: TestSuite) {
        for key in [DefaultsKey.exitFlagShowIP, DefaultsKey.exitFlagShowLocal] {
            suite.expect(Defaults.registeredDefaults[key] as? Bool == false && SettingsBackupSupport.exportKeys().contains(key),
                         "\(key) defaults to hidden and is included in settings backups")
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func copy(_ address: String) -> Bool? {
            var result: Bool?
            ExitFlagClipboard.copy(address, to: { board }) { success in
                suite.expect(Thread.isMainThread, "copy feedback is delivered on the main thread")
                result = success
            }
            let deadline = Date().addingTimeInterval(6)
            while result == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            return result
        }
        for ip in ["192.0.2.1", "2001:db8::1"] {
            suite.expect(copy(ip) == true && board.string(forType: .string) == ip,
                         "only the address is copied, without a flag, label or formatting")
            let items = board.pasteboardItems ?? []
            suite.expect(items.count == 1 && ClipboardHistorySensitiveText.isConcealed(items[0].types.map(\.rawValue)),
                         "the address and history exclusion mark share a single clipboard item")
        }
        let count = board.changeCount
        suite.expect(copy("") == false && board.changeCount == count,
                     "an unavailable address leaves the existing clipboard untouched")
    }
}
