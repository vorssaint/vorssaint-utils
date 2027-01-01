// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The Command Line Tools do not include xcstringstool. Compile just this
// catalog's plain labels to native .strings, rejecting unsupported variants.
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Network.xcstrings: \(message)\n".utf8))
    exit(1)
}

do {
    let source = try Data(contentsOf: URL(fileURLWithPath: "Resources/Network.xcstrings"))
    let info = try Data(contentsOf: URL(fileURLWithPath: "Resources/Info.plist"))
    guard let catalog = try JSONSerialization.jsonObject(with: source) as? [String: Any],
          catalog["sourceLanguage"] as? String == "en", catalog["version"] as? String == "1.0",
          let entries = catalog["strings"] as? [String: [String: Any]], !entries.isEmpty else {
        fail("expected an English source catalog (version 1.0)")
    }
    let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any]
    guard let languages = plist?["CFBundleLocalizations"] as? [String], languages.contains("en") else {
        fail("missing bundle languages in Info.plist")
    }

    var tables: [String: [String: String]] = [:]
    for (key, entry) in entries {
        guard entry["extractionState"] as? String == "manual", entry["shouldTranslate"] as? Bool != false,
              let translations = entry["localizations"] as? [String: [String: Any]] else {
            fail("expected a manually managed label for \(key)")
        }
        for language in languages {
            guard let translation = translations[language], translation.count == 1,
                  let unit = translation["stringUnit"] as? [String: String], unit["state"] == "translated",
                  let value = unit["value"], value != key, !value.contains("\0"),
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                fail("expected one translated plain string for \(key) in \(language)")
            }
            tables[language, default: [:]][key] = value
        }
    }

    // The CLI and tests run next to the tables. Keep their last complete
    // generation intact if validation or writing the new one fails.
    let files = FileManager.default
    let output = URL(fileURLWithPath: "build/Network", isDirectory: true)
    let staging = output.deletingLastPathComponent().appendingPathComponent("Network-\(UUID().uuidString)")
    defer { try? files.removeItem(at: staging) }
    for (language, table) in tables {
        let folder = staging.appendingPathComponent("\(language).lproj", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: table, format: .binary, options: 0)
        try data.write(to: folder.appendingPathComponent("Network.strings"))
    }
    if files.fileExists(atPath: output.path) {
        _ = try files.replaceItemAt(output, withItemAt: staging)
    } else {
        try files.moveItem(at: staging, to: output)
    }
} catch {
    fail(String(describing: error))
}
