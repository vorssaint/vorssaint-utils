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
    private let labels: [String: String]

    init(_ language: AppLanguage) {
        let code = language == .enUS ? "en" : language.rawValue
        let url = Bundle.main.resourceURL?.appendingPathComponent("Network/\(code).lproj/Network.strings")
        self.init(tableData: url.flatMap { try? Data(contentsOf: $0) })
    }

    // Read the binary table directly. Bundle.localizedString may synthesize an
    // uppercased key for a missing entry when NSShowNonLocalizedStrings is on.
    init(tableData: Data?) {
        guard let tableData,
              let table = try? PropertyListSerialization.propertyList(from: tableData, format: nil) as? [String: Any] else {
            labels = [:]
            return
        }
        labels = table.compactMapValues { value in
            guard let text = value as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return text
        }
    }

    func translation(_ key: Key) -> String? {
        let value = labels[key.rawValue]
        return value == key.rawValue ? nil : value
    }

    subscript(_ key: Key) -> String {
        translation(key) ?? Self.english.translation(key) ?? key.rawValue
    }
}
