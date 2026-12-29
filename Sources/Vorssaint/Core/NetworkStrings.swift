// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Read the exact language selected in the app, independently of macOS.
/// Each static Strings initializer opens its table once, never on rate updates.
struct NetworkStrings {
    enum Key: String, CaseIterable {
        case monitorNetworkUploadFirst, monitorShowNetwork
        case networkSection, networkIPAddresses, networkLocalIP
        case networkDownload, networkUpload, networkThisSession, networkMeasuring
        case networkApps, networkAppsIdle
        case speedTestRun, speedTestAgain, speedTestLatency, speedTestTesting, speedTestFailed
        case monitorItemNetSpeed, monitorItemNetTotals, monitorItemNetTest
    }

    private static let english = NetworkStrings(.enUS)
    private let bundle: Bundle?

    init(_ language: AppLanguage) {
        let code = language == .enUS ? "en" : language.rawValue
        bundle = Bundle.main.resourceURL.flatMap {
            Bundle(url: $0.appendingPathComponent("Network/\(code).lproj", isDirectory: true))
        }
    }

    func translation(_ key: Key) -> String? {
        let value = bundle?.localizedString(forKey: key.rawValue, value: nil, table: "Network")
        return value == key.rawValue ? nil : value
    }

    subscript(_ key: Key) -> String {
        translation(key) ?? Self.english.translation(key) ?? key.rawValue
    }
}
