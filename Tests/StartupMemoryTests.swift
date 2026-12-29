// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The app is idle most of the time, so it trades a little allocator speed for
/// memory. The allocator reads its setting before any code runs, hence Info.plist.
enum StartupMemoryTests {
    static func run(_ suite: TestSuite) {
        let environment = NSDictionary(contentsOfFile: "Resources/Info.plist")?["LSEnvironment"] as? [String: String]
        suite.expect(environment == ["MallocSpaceEfficient": "1"], "the app starts with the compact allocator")
        let main = (try? String(contentsOfFile: "Sources/Vorssaint/main.swift", encoding: .utf8)) ?? ""
        let cleared = main.range(of: "unsetenv(\"MallocSpaceEfficient\")")
        let firstUse = main.range(of: "SettingsBackupSupport.command")
        suite.expect(cleared != nil && firstUse != nil && cleared!.lowerBound < firstUse!.lowerBound,
                     "nothing the app starts inherits that setting")
    }
}
