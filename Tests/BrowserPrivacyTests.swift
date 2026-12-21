// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation

/// Private browser window detection, mapping and filtering, with no browser
/// or Apple Event involved.
enum BrowserPrivacyTests {
    private static let chrome = "com.google.Chrome"
    private static let brave = "com.brave.Browser"
    private static let safari = "com.apple.Safari"
    private static let frame = CGRect(x: 0, y: 34, width: 1728, height: 1083)

    static func run(_ suite: TestSuite) {
        parsing(suite)
        mapping(suite)
        dispositions(suite)
        cache(suite)
        settingsAndStrings(suite)
    }

    private static func parsing(_ suite: TestSuite) {
        let output = """
        2063318348\tnormal\t0\t34\t1728\t1117
        2063317683\tincognito\t0\t34\t1728\t1117

        """
        let parsed = BrowserPrivacySupport.parseReportedWindows(output)
        suite.expect(parsed?.count == 2
                     && parsed?[0].mode == .normal
                     && parsed?[1].mode == .privateWindow
                     && parsed?[0].frame == frame,
                     "normal and incognito rows keep their modes and top-left bounds")
        suite.expect(BrowserPrivacySupport.parseReportedWindows("")?.isEmpty == true,
                     "a browser with no windows produces no rows")
        suite.expect(BrowserPrivacySupport.parseReportedWindows("42\tmystery\t0\t0\t100\t100")?.first?.mode
                     == .unknown,
                     "an unfamiliar window mode stays unknown instead of becoming normal")
        for malformed in [
            "only-one-field",
            "1\tincognito\t0\t0\t100",
            "1\tincognito\t0\t0\t100\tx",
            "1\tincognito\t0\t0\t0\t100",
        ] {
            suite.expect(BrowserPrivacySupport.parseReportedWindows(malformed) == nil,
                         "a malformed reply fails closed: \(malformed)")
        }
        let script = BrowserPrivacySupport.queryScript(bundleIdentifier: chrome)
        suite.expect(script.contains("application id \"\(chrome)\"")
                     && script.contains("is not running")
                     && script.contains("mode of w")
                     && script.contains("ASCII character 9")
                     && !script.contains("& tab &")
                     && script.contains("with timeout of 1 second"),
                     "the query targets the running browser by bundle id, uses a tab character delimiter and is bounded")
    }

    private static func mapping(_ suite: TestSuite) {
        let other = CGRect(x: 8, y: 34, width: 606, height: 1083)
        let reported = [
            BrowserPrivacySupport.ReportedWindow(identifier: "a", mode: .normal, frame: frame),
            BrowserPrivacySupport.ReportedWindow(identifier: "b", mode: .privateWindow, frame: frame),
            BrowserPrivacySupport.ReportedWindow(identifier: "c", mode: .normal, frame: other),
        ]
        let candidates = [
            BrowserPrivacySupport.WindowCandidate(windowID: 10, frame: frame),
            BrowserPrivacySupport.WindowCandidate(windowID: 11, frame: frame),
            BrowserPrivacySupport.WindowCandidate(windowID: 12, frame: other),
        ]
        let mapped = BrowserPrivacySupport.map(reported: reported, to: candidates)
        suite.expect(mapped[10] == .normal && mapped[11] == .privateWindow && mapped[12] == .normal,
                     "same-sized windows are paired in front-to-back order")

        let mismatched = BrowserPrivacySupport.map(
            reported: [BrowserPrivacySupport.ReportedWindow(identifier: "a", mode: .privateWindow, frame: frame)],
            to: [
                BrowserPrivacySupport.WindowCandidate(windowID: 20, frame: frame),
                BrowserPrivacySupport.WindowCandidate(windowID: 21, frame: frame),
            ])
        suite.expect(mismatched.isEmpty,
                     "an ambiguous geometry maps none of its windows, leaving all of them unknown")
        let extraCandidate = BrowserPrivacySupport.map(
            reported: [BrowserPrivacySupport.ReportedWindow(identifier: "a", mode: .normal, frame: other)],
            to: candidates)
        suite.expect(extraCandidate[12] == .normal && extraCandidate[10] == nil && extraCandidate[11] == nil,
                     "a WindowServer window with no matching report is left unmapped for the service to mark unknown")
    }

    private static func dispositions(_ suite: TestSuite) {
        for kind in [BrowserPrivateWindowKind.normal, .privateWindow, .unknown] {
            suite.expect(BrowserPrivacySupport.disposition(visibility: .showNormally, kind: kind) == .normal,
                         "show normally leaves \(kind.rawValue) windows untouched")
        }
        suite.expect(BrowserPrivacySupport.disposition(visibility: .showIconOnly, kind: .normal) == .normal
                     && BrowserPrivacySupport.disposition(visibility: .showIconOnly, kind: .privateWindow) == .iconOnly
                     && BrowserPrivacySupport.disposition(visibility: .showIconOnly, kind: .unknown) == .iconOnly,
                     "icon-only keeps normal windows and restricts both private and unknown windows")
        suite.expect(BrowserPrivacySupport.disposition(visibility: .hideCompletely, kind: .normal) == .normal
                     && BrowserPrivacySupport.disposition(visibility: .hideCompletely, kind: .privateWindow) == .hidden
                     && BrowserPrivacySupport.disposition(visibility: .hideCompletely, kind: .unknown) == .hidden,
                     "hide completely drops private and unknown windows while preserving normal ones")
        suite.expect(BrowserPrivacySupport.browser(forBundleIdentifier: chrome)?.applicationName == "Google Chrome"
                     && BrowserPrivacySupport.browser(forBundleIdentifier: brave) != nil
                     && BrowserPrivacySupport.browser(forBundleIdentifier: "com.microsoft.edgemac") != nil
                     && BrowserPrivacySupport.browser(forBundleIdentifier: "com.operasoftware.Opera") != nil
                     && BrowserPrivacySupport.browser(forBundleIdentifier: safari) == nil,
                     "Chrome, Brave, Edge and Opera are supported while Safari is left to the system")
        suite.expect(PrivateBrowserWindowVisibility.mode(storedValue: "hideCompletely") == .hideCompletely
                     && PrivateBrowserWindowVisibility.mode(storedValue: "unknown") == .showNormally
                     && PrivateBrowserWindowVisibility.mode(storedValue: nil) == .showNormally,
                     "an unknown stored mode falls back to showing windows normally")
    }

    private static func cache(_ suite: TestSuite) {
        let cache = BrowserPrivacyCache.shared
        defer {
            cache.reset()
            cache.onUnknownWindow = nil
        }
        cache.reset()
        cache.setVisibility(.showIconOnly)
        var unknownRequests: [(pid_t, String)] = []
        cache.onUnknownWindow = { unknownRequests.append(($0, $1)) }

        let normal = SwitcherItem.window(id: 10, title: "Public docs", appName: "Google Chrome",
                                         pid: 100, isOnScreen: true, frame: frame)
        let secret = SwitcherItem.window(id: 11, title: "Bank account - Incognito", appName: "Google Chrome",
                                         pid: 100, isOnScreen: true, frame: frame)
        let unknown = SwitcherItem.window(id: 12, title: "New private tab", appName: "Google Chrome",
                                          pid: 100, isOnScreen: true, frame: frame)
        let safariWindow = SwitcherItem.window(id: 13, title: "Safari page", appName: "Safari",
                                               pid: 200, isOnScreen: true, frame: frame)
        let appEntry = SwitcherItem.appOnly(appName: "Google Chrome", pid: 100)
        cache.replaceWindows(for: 100, bundleIdentifier: chrome, kinds: [10: .normal, 11: .privateWindow])
        let sanitized = cache.sanitize(
            [normal, secret, unknown, safariWindow, appEntry],
            bundleIdentifiers: [100: chrome, 200: safari],
            visibility: .showIconOnly,
            privateTitle: "Private window")
        suite.expect(sanitized.items.first { $0.windowID == 10 }?.title == "Public docs"
                     && sanitized.items.first { $0.windowID == 10 }?.previewWindowID == 10,
                     "a normal browser window keeps its title and preview")
        suite.expect(sanitized.items.first { $0.windowID == 11 }?.title == "Private window"
                     && sanitized.items.first { $0.windowID == 11 }?.isPrivateBrowserWindow == true
                     && sanitized.items.first { $0.windowID == 11 }?.previewWindowID == nil,
                     "a private window loses its real title and preview")
        suite.expect(sanitized.items.first { $0.windowID == 12 }?.title == "Private window"
                     && sanitized.items.first { $0.windowID == 12 }?.isPrivateBrowserWindow == true,
                     "a window with no verdict yet is treated as private")
        suite.expect(sanitized.items.first { $0.windowID == 13 }?.title == "Safari page"
                     && sanitized.items.first { $0.windowID == 13 }?.isPrivateBrowserWindow == false,
                     "an unsupported browser window is left untouched")
        suite.expect(unknownRequests.contains { $0.0 == 100 && $0.1 == chrome },
                     "an unknown browser window asks the service for a fresh verdict")
        suite.expect(cache.isRestricted(windowID: 11) && cache.isRestricted(windowID: 12)
                     && !cache.isRestricted(windowID: 10) && !cache.isRestricted(windowID: 13),
                     "private and unknown supported windows are marked restricted for preview storage")

        cache.setVisibility(.hideCompletely)
        let hidden = cache.sanitize(
            [normal, secret, unknown, appEntry],
            bundleIdentifiers: [100: chrome],
            visibility: .hideCompletely,
            privateTitle: "Private window")
        suite.expect(hidden.items.map(\.windowID) == [10]
                     && hidden.withheldPIDs.contains(100)
                     && hidden.items.allSatisfy { !$0.isAppEntry },
                     "hide completely drops private and unknown windows, withholds their app entry, and keeps normal windows")
        suite.expect(cache.isHidden(windowID: 11) && cache.isHidden(windowID: 12)
                     && !cache.isHidden(windowID: 10),
                     "hidden private windows are distinguishable for front-app selection")

        // A failed query replaces every candidate with unknown instead of normal.
        cache.replaceWindows(for: 100, bundleIdentifier: chrome, kinds: [10: .unknown, 11: .unknown])
        cache.setVisibility(.showIconOnly)
        let afterFailure = cache.sanitize(
            [normal, secret],
            bundleIdentifiers: [100: chrome],
            visibility: .showIconOnly,
            privateTitle: "Private window")
        suite.expect(afterFailure.items.allSatisfy { $0.title == "Private window" && $0.previewWindowID == nil },
                     "a failed or denied detection hides both windows until a normal verdict returns")

        cache.replaceWindows(for: 100, bundleIdentifier: chrome, kinds: [10: .normal])
        suite.expect(cache.disposition(windowID: 10, ownerPID: 100, appPID: 100,
                                       bundleIdentifier: chrome, visibility: .showIconOnly) == .normal
                     && cache.disposition(windowID: 11, ownerPID: 100, appPID: 100,
                                          bundleIdentifier: chrome, visibility: .showIconOnly) == .iconOnly,
                     "lookup returns normal only for an explicitly normal window")
        cache.reset()
        suite.expect(cache.currentVisibility == .showNormally && !cache.isRestricted(windowID: 11),
                     "disabling the feature clears verdicts and stops restricting previews")
    }

    private static func settingsAndStrings(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.privateBrowserWindowVisibility] as? String
                     == PrivateBrowserWindowVisibility.showNormally.rawValue,
                     "the privacy setting defaults to showing windows normally")
        let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.privateBrowserWindowVisibility
                ? PrivateBrowserWindowVisibility.hideCompletely.rawValue : nil
        }
        let imported = SettingsBackupSupport.sanitizedSettings(from: backup)
        suite.expect(imported?[DefaultsKey.privateBrowserWindowVisibility] as? String
                     == PrivateBrowserWindowVisibility.hideCompletely.rawValue
                     && SettingsBackupSupport.keysToClear(whenImporting: imported ?? [:])
                        .contains(DefaultsKey.privateBrowserWindowVisibility),
                     "the preference travels in settings backups and is cleared like other preferences")
        let english = FeatureStrings.privateBrowserWindows(.enUS)
        for language in AppLanguage.allCases {
            let text = FeatureStrings.privateBrowserWindows(language)
            let fields = [text.title, text.caption, text.showNormally, text.showIconOnly, text.hideCompletely,
                          text.privateWindowTitle, text.permissionTitle, text.permissionCaption,
                          text.grantAccess, text.openAutomationSettings]
            suite.expect(fields.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "private browser window strings are complete in \(language.rawValue)")
            suite.expect(Set([text.showNormally, text.showIconOnly, text.hideCompletely]).count == 3,
                         "the three visibility choices are distinct in \(language.rawValue)")
            if language != .enUS {
                suite.expect(text.showIconOnly != english.showIconOnly && text.hideCompletely != english.hideCompletely
                             && text.privateWindowTitle != english.privateWindowTitle,
                             "private browser window labels are translated in \(language.rawValue)")
            }
        }
        suite.expect(FeatureStrings.settingsPages(.enUS).dockTitle.contains("Dock"),
                     "the shared preview setting remains reachable from the Dock page")
    }
}
