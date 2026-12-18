// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FactoryResetFilesTests {
    static func run(_ suite: TestSuite) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let id = "com.vorssaint.tests.reset.\(UUID().uuidString)"
        let library = root.appendingPathComponent("Library")
        let temp = root.appendingPathComponent("tmp")
        let files = FactoryResetFiles(library: library, temporary: temp, bundleID: id)
        do {
            let host = UUID().uuidString
            let owned = ["Application Support/\(id)/clipboard.png", "Caches/\(id)/history",
                         "Preferences/\(id).plist", "Preferences/ByHost/\(id).\(host).plist",
                         "HTTPStorages/\(id).binarycookies", "Saved Application State/\(id).savedState/windows"]
            let other = ["Application Support/\(id).dev/clipboard.png", "Preferences/ByHost/\(id).dev.\(host).plist"]
            let content = Data("saved".utf8)
            for relative in owned + other {
                let url = library.appendingPathComponent(relative)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: url)
            }
            let config = root.appendingPathComponent("settings.plist")
            let original = root.appendingPathComponent("managed.plist")
            try content.write(to: original)
            try fm.createSymbolicLink(at: config, withDestinationURL: original)
            suite.expect(try files.configurationOverlapsReset(at: library.appendingPathComponent(owned[0])),
                         "reset refuses configuration inside the data it will erase")
            suite.expect(try !files.configurationOverlapsReset(at: library.appendingPathComponent("Caches/\(id)/absent")),
                         "an absent launch file needs no backup even inside a reset folder")
            let unsafeLink = root.appendingPathComponent("unsafe.plist")
            try fm.createSymbolicLink(at: unsafeLink, withDestinationURL: library.appendingPathComponent(owned[0]))
            suite.expect(try files.configurationOverlapsReset(at: unsafeLink),
                         "reset refuses a configuration link whose target would be erased")
            let oldBackup = config.appendingPathExtension("bak")
            try content.write(to: oldBackup)
            let backup = try FactoryResetFiles.backUpConfiguration(at: config)
            suite.expect(try Data(contentsOf: oldBackup) == content, "reset preserves the previous backup")
            suite.expect(try FactoryResetFiles.backUpConfiguration(at: config) == nil, "missing configuration is valid")
            suite.expect(try backup.map { try fm.destinationOfSymbolicLink(atPath: $0.path) } == original.path,
                         "reset backs up the configuration link without modifying its managed target")
            suite.expect(!fm.fileExists(atPath: config.path) && fm.fileExists(atPath: original.path),
                         "the configuration no longer reapplies on next launch")

            try files.finishIfPending()
            suite.expect(fm.fileExists(atPath: library.appendingPathComponent(owned[0]).path),
                         "ordinary launches retain app data")
            let lease = try files.begin()
            let domain = id as CFString
            let key = "hasOnboarded" as CFString
            CFPreferencesSetAppValue(key, kCFBooleanTrue, domain)
            suite.expect(CFPreferencesAppSynchronize(domain), "persist the fixture's first-run flag")
            close(lease)
            try files.finishIfPending()
            suite.expect(CFPreferencesCopyAppValue(key, domain) == nil, "next launch has no prior onboarding flag")
            try files.finishIfPending()
            suite.expect(owned.allSatisfy { !fm.fileExists(atPath: library.appendingPathComponent($0).path) }
                         && other.allSatisfy { fm.fileExists(atPath: library.appendingPathComponent($0).path) },
                         "reset erases only the chosen installation, including its ByHost preferences")
        } catch {
            suite.expect(false, "reset in a temporary home failed: \(error)")
        }
    }
}
