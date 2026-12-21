// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The production default-browser handover against a workspace double: each
/// confirmation macOS would show is answered by the test, nothing reaches the
/// real Launch Services settings.
enum BrowserPickerDefaultBrowserTests {
    final class NSWorkspace {
        static let shared = NSWorkspace()
        var installed: [String: URL] = [:]
        /// Scheme to the bundle id that opens it.
        var handlers: [String: String] = [:]
        /// One answer per confirmation; missing answers accept.
        var answers: [Bool] = []
        /// macOS may apply one confirmation to both schemes.
        var appliesToBoth = false
        var asked: [String] = []

        func urlForApplication(toOpen url: URL) -> URL? {
            handlers[url.scheme ?? ""].flatMap { installed[$0] }
        }
        func urlForApplication(withBundleIdentifier bundleID: String) -> URL? { installed[bundleID] }
        func setDefaultApplication(at app: URL, toOpenURLsWithScheme scheme: String,
                                   completionHandler: @escaping (Error?) -> Void) {
            let bundleID = installed.first { $0.value == app }!.key
            asked.append("\(scheme) \(bundleID)")
            let accepted = answers.isEmpty || answers.removeFirst()
            if accepted {
                for changed in appliesToBoth ? ["http", "https"] : [scheme] { handlers[changed] = bundleID }
            }
            completionHandler(accepted ? nil : CocoaError(.userCancelled))
        }
        func reset(http: String, https: String) {
            handlers = ["http": http, "https": https]
            answers = []
            appliesToBoth = false
            asked = []
        }
    }
    struct Bundle {
        static let main = Bundle(bundleIdentifier: vorssaint, bundleURL: URL(fileURLWithPath: "/Applications/Vorssaint.app"))
        let bundleIdentifier: String?
        let bundleURL: URL
        init(bundleIdentifier: String, bundleURL: URL) {
            self.bundleIdentifier = bundleIdentifier
            self.bundleURL = bundleURL
        }
        init?(url: URL) {
            guard let bundleID = NSWorkspace.shared.installed.first(where: { $0.value == url })?.key else { return nil }
            self.init(bundleIdentifier: bundleID, bundleURL: url)
        }
    }

    private static let vorssaint = "com.vorssaint.utils"
    private static let chrome = "com.google.Chrome"
    private static let firefox = "org.mozilla.firefox"
    private static let arc = "company.thebrowser.Browser"

    static func run(_ suite: TestSuite) {
        let workspace = NSWorkspace.shared
        workspace.installed = [vorssaint: Bundle.main.bundleURL, "com.apple.Safari": URL(fileURLWithPath: "/Applications/Safari.app")]
        for bundleID in [chrome, firefox, arc] {
            workspace.installed[bundleID] = URL(fileURLWithPath: "/Applications/\(bundleID).app")
        }
        let name = "vorss.tests.browser-picker-default"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        workspace.reset(http: firefox, https: chrome)
        suite.expect(take(defaults) && workspace.asked == ["http \(vorssaint)", "https \(vorssaint)"]
                && BrowserPickerDefaultBrowser.ownedSchemes == ["http", "https"],
            "taking over asks for each scheme in turn")
        suite.expect(restore(defaults) && workspace.handlers == ["http": firefox, "https": chrome],
            "each scheme goes back to the browser it had")

        workspace.reset(http: chrome, https: chrome)
        workspace.appliesToBoth = true
        suite.expect(take(defaults) && workspace.asked == ["http \(vorssaint)"],
            "a confirmation macOS applied to both schemes is not asked again")

        workspace.reset(http: firefox, https: chrome)
        _ = take(defaults)
        workspace.handlers["http"] = arc
        workspace.asked.removeAll()
        suite.expect(restore(defaults) && workspace.asked == ["https \(chrome)"]
                && workspace.handlers == ["http": arc, "https": chrome],
            "a scheme another app took meanwhile keeps its new browser")

        workspace.reset(http: firefox, https: chrome)
        workspace.answers = [true, false]
        suite.expect(!take(defaults) && BrowserPickerDefaultBrowser.ownedSchemes == ["http"],
            "a confirmation declined midway leaves this app with one scheme")
        workspace.handlers["https"] = arc
        workspace.asked.removeAll()
        suite.expect(take(defaults) && workspace.asked == ["https \(vorssaint)"],
            "taking over again asks only for the scheme still elsewhere")
        workspace.asked.removeAll()
        suite.expect(restore(defaults) && workspace.handlers == ["http": firefox, "https": arc],
            "a scheme already held keeps the browser it had before, the other remembers its new one")

        workspace.reset(http: firefox, https: chrome)
        _ = take(defaults)
        workspace.asked.removeAll()
        workspace.answers = [false]
        suite.expect(!restore(defaults) && workspace.asked == ["http \(firefox)"]
                && BrowserPickerDefaultBrowser.ownedSchemes == ["http", "https"],
            "a declined confirmation while giving links back leaves the rest alone")

        workspace.reset(http: vorssaint, https: vorssaint)
        workspace.appliesToBoth = true
        suite.expect(restore(defaults) && workspace.asked == ["http \(firefox)"] && workspace.handlers["https"] == firefox,
            "a scheme macOS already gave to another browser is not given away again")

        workspace.reset(http: firefox, https: chrome)
        _ = take(defaults)
        workspace.installed[chrome] = nil
        defer { workspace.installed[chrome] = URL(fileURLWithPath: "/Applications/\(chrome).app") }
        suite.expect(BrowserPickerDefaultBrowser.previousBrowser(for: "https", defaults: defaults)?.lastPathComponent == "Safari.app"
                && BrowserPickerDefaultBrowser.previousBrowser(for: "http", defaults: defaults)?.lastPathComponent == "\(firefox).app",
            "a previous browser that is gone falls back to Safari for its scheme only")
    }

    private static func take(_ defaults: UserDefaults) -> Bool {
        settle { BrowserPickerDefaultBrowser.makeThisAppDefault(defaults: defaults, completion: $0) }
    }

    private static func restore(_ defaults: UserDefaults) -> Bool {
        settle { BrowserPickerDefaultBrowser.restorePrevious(defaults: defaults, completion: $0) }
    }

    private static func settle(_ start: (@escaping (Bool) -> Void) -> Void) -> Bool {
        var result: Bool?
        start { result = $0 }
        let deadline = Date(timeIntervalSinceNow: 2)
        while result == nil, Date() < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        return result ?? false
    }
}
