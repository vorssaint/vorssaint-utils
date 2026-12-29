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

    for language in languages {
        var table: [String: String] = [:]
        for (key, entry) in entries {
            let translations = entry["localizations"] as? [String: [String: Any]]
            guard let translation = translations?[language], translation.count == 1,
                  let unit = translation["stringUnit"] as? [String: String], unit["state"] == "translated",
                  let value = unit["value"], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                fail("expected one translated plain string for \(key) in \(language)")
            }
            table[key] = value
        }
        let folder = URL(fileURLWithPath: "build/Network/\(language).lproj", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: table, format: .binary, options: 0)
        try data.write(to: folder.appendingPathComponent("Network.strings"), options: .atomic)
    }
} catch {
    fail(String(describing: error))
}
