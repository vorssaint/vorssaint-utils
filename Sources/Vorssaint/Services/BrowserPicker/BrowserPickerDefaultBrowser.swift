// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Makes this app the system's web browser, so clicked links reach the picker,
/// and gives the role back to the browsers that had it before.
///
/// macOS asks the person to confirm each change, so every call can end without
/// the change; the state is always read back from the system, never assumed.
/// http and https are separate roles: each remembers its own browser, and only
/// a role this app still holds is given back.
enum BrowserPickerDefaultBrowser {
    static let schemes = ["http", "https"]

    /// The app macOS currently opens links of `scheme` with.
    static func handler(for scheme: String) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\(scheme)://example.com")!)
    }

    /// The schemes whose links come to this app now.
    static var ownedSchemes: [String] {
        schemes.filter { isThisApp(handler(for: $0)) }
    }

    private static func isThisApp(_ app: URL?) -> Bool {
        guard let app else { return false }
        return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// The browser `scheme` links go back to: the one that had them before this
    /// app took over, while it is still installed, or Safari.
    static func previousBrowser(for scheme: String, defaults: UserDefaults = .standard) -> URL? {
        if let bundleID = remembered(defaults)[scheme],
           !BrowserPickerBrowsers.isVorssaint(bundleID),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari")
    }

    private static func remembered(_ defaults: UserDefaults) -> [String: String] {
        defaults.dictionary(forKey: DefaultsKey.browserPickerPreviousBrowsers) as? [String: String] ?? [:]
    }

    /// Remembers each scheme's current browser, then asks macOS to make this
    /// app the default. `completion` runs on the main queue, true once every
    /// web link comes here.
    static func makeThisAppDefault(defaults: UserDefaults = .standard, completion: @escaping (Bool) -> Void) {
        var previous = remembered(defaults)
        for scheme in schemes {
            // A scheme this app already holds keeps the browser it had before.
            guard let handler = handler(for: scheme), let bundleID = Bundle(url: handler)?.bundleIdentifier,
                  !BrowserPickerBrowsers.isVorssaint(bundleID) else { continue }
            previous[scheme] = bundleID
        }
        defaults.set(previous, forKey: DefaultsKey.browserPickerPreviousBrowsers)
        let thisApp = Bundle.main.bundleURL
        apply(schemes.map { (scheme: $0, app: thisApp) }[...]) { completion(ownedSchemes == schemes) }
    }

    /// Gives each scheme this app still holds back to its own previous
    /// browser. `completion` runs on the main queue, true once no web link
    /// comes here.
    static func restorePrevious(defaults: UserDefaults = .standard, completion: @escaping (Bool) -> Void) {
        let changes = ownedSchemes.compactMap { scheme in
            previousBrowser(for: scheme, defaults: defaults).map { (scheme: scheme, app: $0) }
        }
        apply(changes[...]) { completion(ownedSchemes.isEmpty) }
    }

    /// One scheme at a time, each read again just before it is asked: macOS
    /// may apply the first answer to both, and another app may change one
    /// meanwhile. Only a move to or from this app is asked for, so a scheme
    /// already here needs no question and one another app took is left alone.
    private static func apply(_ changes: ArraySlice<(scheme: String, app: URL)>, completion: @escaping () -> Void) {
        guard let change = changes.first else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        guard isThisApp(handler(for: change.scheme)) != isThisApp(change.app) else {
            apply(changes.dropFirst(), completion: completion)
            return
        }
        NSWorkspace.shared.setDefaultApplication(at: change.app, toOpenURLsWithScheme: change.scheme) { error in
            DispatchQueue.main.async {
                // A declined confirmation leaves the rest alone too.
                guard error == nil else { return completion() }
                apply(changes.dropFirst(), completion: completion)
            }
        }
    }
}
