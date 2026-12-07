// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The application scan is remembered between calls so a picker does not walk
/// the disk again every time it is drawn. These contracts hold the two edges
/// of that cache: the paths a caller passes are always merged fresh, and an
/// explicit invalidation reveals a folder change at once.
///
/// Fixtures are created under the real home folder because the scan only
/// accepts apps that live there; each one is removed before the suite ends.
enum InstalledAppsCacheTests {
    static func run(_ suite: TestSuite) {
        let fm = FileManager.default
        let marker = UUID().uuidString

        let homeSpotlight = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("vorssaint-test-\(marker)", isDirectory: true)
        let firstSpotlightApp = homeSpotlight.appendingPathComponent("FirstFixture.app", isDirectory: true)
        let secondSpotlightApp = homeSpotlight.appendingPathComponent("SecondFixture.app", isDirectory: true)
        defer { try? fm.removeItem(at: homeSpotlight) }

        do {
            try fm.createDirectory(at: firstSpotlightApp.appendingPathComponent("Contents"),
                                   withIntermediateDirectories: true)
            // A scan of the application folders first, so the second call could
            // only answer from the cached walk.
            _ = InstalledApps.installedApplications(includeSystemApplications: true)
            let first = InstalledApps.installedApplications(
                includeSystemApplications: true,
                spotlightPaths: [firstSpotlightApp.path])
            suite.expect(first.contains { $0.url.standardizedFileURL.path
                            == firstSpotlightApp.standardizedFileURL.path },
                         "a home app given by Spotlight is merged even when the folder walk is cached")

            try fm.createDirectory(at: secondSpotlightApp.appendingPathComponent("Contents"),
                                   withIntermediateDirectories: true)
            let second = InstalledApps.installedApplications(
                includeSystemApplications: true,
                spotlightPaths: [firstSpotlightApp.path, secondSpotlightApp.path])
            suite.expect(second.contains { $0.url.standardizedFileURL.path
                            == secondSpotlightApp.standardizedFileURL.path },
                         "a home app installed after the cached walk still appears with the next call")
        } catch {
            suite.expect(false, "installed apps cache fixture failed: \(error)")
        }

        let applications = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Applications", isDirectory: true)
        let installedFixture = applications
            .appendingPathComponent("VorssaintCacheTest-\(marker).app", isDirectory: true)
        defer { try? fm.removeItem(at: installedFixture) }
        do {
            try fm.createDirectory(at: installedFixture.appendingPathComponent("Contents"),
                                   withIntermediateDirectories: true)
            InstalledApps.invalidateApplicationFolders()
            let warmed = InstalledApps.installedApplications()
            suite.expect(warmed.contains {
                $0.url.lastPathComponent == installedFixture.lastPathComponent
            }, "the folder scan lists an app installed in the home Applications folder")
            try fm.removeItem(at: installedFixture)
            InstalledApps.invalidateApplicationFolders()
            suite.expect(!InstalledApps.installedApplications().contains {
                $0.url.lastPathComponent == installedFixture.lastPathComponent
            }, "invalidating the folder scan drops an app that was removed")
        } catch {
            suite.expect(false, "installed apps invalidation fixture failed: \(error)")
        }
    }
}
