// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Decisions behind the email link option, kept apart from Launch Services
/// so they can be tested without changing this Mac's default mail app.
enum MailLinkSupport {
    static let scheme = "mailto"
    static let mailBundleID = "com.apple.mail"

    /// What a `mailto:` link does while Vorssaint holds the scheme.
    enum Action: String, CaseIterable {
        case ignore, openApp, copyAddress

        static func sanitized(_ raw: String?) -> Action {
            raw.flatMap(Action.init(rawValue:)) ?? .ignore
        }
    }

    static func isMailLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme
    }

    /// Recipients from the address part and every `to` field (RFC 6068), in
    /// order and without repeats. Copies and blind copies are left out: the
    /// address someone clicked is the one they asked for.
    static func recipients(in url: URL) -> [String] {
        guard isMailLink(url) else { return [] }
        let text = url.absoluteString.dropFirst(scheme.count + 1)
        let parts = text.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var fields = [String(parts.first ?? "")]
        if parts.count > 1 {
            for pair in parts[1].split(separator: "&") {
                let field = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard field.count == 2, field[0].lowercased() == "to" else { continue }
                fields.append(String(field[1]))
            }
        }
        var seen = Set<String>()
        return fields
            .flatMap { $0.split(separator: ",") }
            .compactMap { String($0).removingPercentEncoding?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Why an app can't open email links in Mail's place.
    enum DestinationProblem: Equatable {
        /// Mail itself or this app, either of which would bring the link
        /// straight back.
        case blocked
        /// An app that isn't registered for email links hands them back to
        /// the system, which sends them straight back here.
        case notMailApp
    }

    /// Nil when the app can open email links in Mail's place.
    static func destinationProblem(bundleID: String?, ownBundleID: String?,
                                   registeredBundleIDs: [String]) -> DestinationProblem? {
        guard let bundleID, !bundleID.isEmpty,
              bundleID.caseInsensitiveCompare(mailBundleID) != .orderedSame,
              bundleID != ownBundleID else { return .blocked }
        guard registeredBundleIDs.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame })
        else { return .notMailApp }
        return nil
    }

    /// How long after a link is passed on the same link coming back counts
    /// as the chosen app handing it to the system's mail app, which is this.
    static let returnWindow: TimeInterval = 2

    /// Whether a link was sent by an app other than the chosen one, such as
    /// the browser it was clicked in. Such a link is a fresh click, never one
    /// coming back. An unknown sender proves nothing either way.
    static func isFromAnotherApp(senderBundleID: String?, senderIsApplication: Bool,
                                 chosenBundleID: String?) -> Bool {
        guard senderIsApplication, let senderBundleID, let chosenBundleID else { return false }
        return senderBundleID.caseInsensitiveCompare(chosenBundleID) != .orderedSame
    }

    /// Links passed on to the chosen app in the last few seconds. An app that
    /// can't send mail itself may pass a link on to the system, which sends
    /// it straight back here. Each return cancels one pass, so two links in
    /// flight at once can't stand in for each other and keep bouncing.
    struct PassedOnLinks {
        private(set) var entries: [(url: URL, at: TimeInterval)] = []

        mutating func record(_ url: URL, at now: TimeInterval) {
            prune(now)
            entries.append((url, now))
        }

        /// True when the link is one coming back, which is then dropped.
        mutating func takeReturn(_ url: URL, now: TimeInterval, fromAnotherApp: Bool) -> Bool {
            prune(now)
            guard !fromAnotherApp, let index = entries.firstIndex(where: { $0.url == url }) else { return false }
            entries.remove(at: index)
            return true
        }

        private mutating func prune(_ now: TimeInterval) {
            entries.removeAll { !(now >= $0.at && now - $0.at < returnWindow) }
        }
    }

    /// What to do with the system's email link setting.
    enum SchemeStep: Equatable {
        case none
        /// The option is on and this app already has the links: note it.
        case adopt
        /// The option was just turned on: take the links.
        case take
        /// Taking the links failed. Nothing more is tried until the person
        /// turns the option off and on, as Settings tells them.
        case wait
        /// The option is off while this app has the links: give them back.
        case giveBack
        /// The links were taken, then the person picked another app as the
        /// default. Their newer choice wins and the option turns off.
        case yield
        /// The option is off and the links are already elsewhere: forget
        /// that they were taken.
        case forget
    }

    /// Taking the links follows only the option being turned on. Once taken,
    /// a default the person later picks elsewhere is left alone, so a restart
    /// never takes the links back from it, and a failed attempt is not
    /// repeated by a restart either.
    static func schemeStep(enabled: Bool, taken: Bool, failed: Bool, holdsScheme: Bool) -> SchemeStep {
        switch (enabled, taken, holdsScheme) {
        case (true, false, true): return .adopt
        case (true, false, false): return failed ? .wait : .take
        case (true, true, true): return .none
        case (true, true, false): return .yield
        case (false, _, true): return .giveBack
        case (false, _, false): return taken || failed ? .forget : .none
        }
    }

    /// The handler to give the scheme back to: the one saved when the option
    /// took it, while it still exists and is not this app. Nil means Mail,
    /// the system's own handler.
    static func restoreTarget(savedPath: String?, ownBundleID: String?,
                              bundleID: (String) -> String?, exists: (String) -> Bool) -> String? {
        guard let savedPath, !savedPath.isEmpty, exists(savedPath),
              let savedID = bundleID(savedPath), savedID != ownBundleID else { return nil }
        return savedPath
    }
}
