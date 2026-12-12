// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure rules for the option that keeps email links from opening Mail.
enum MailLinkSupportTests {
    static func run(_ suite: TestSuite) {
        func recipients(_ link: String) -> [String] {
            URL(string: link).map(MailLinkSupport.recipients(in:)) ?? []
        }

        suite.expect(recipients("mailto:someone@example.com") == ["someone@example.com"],
                     "a plain link yields its one address")
        suite.expect(recipients("MAILTO:someone@example.com") == ["someone@example.com"],
                     "the scheme is matched without regard to case")
        suite.expect(recipients("mailto:a@example.com,b@example.com?subject=Hi&body=x")
                        == ["a@example.com", "b@example.com"],
                     "several addresses keep their order and the subject and body are left out")
        suite.expect(recipients("mailto:a@example.com?to=b@example.com&cc=c@example.com&bcc=d@example.com")
                        == ["a@example.com", "b@example.com"],
                     "to fields add recipients, copies and blind copies do not")
        suite.expect(recipients("mailto:?to=b@example.com&subject=Hi") == ["b@example.com"],
                     "an empty address part still finds the to field")
        suite.expect(recipients("mailto:first%20last%40example.com") == ["first last@example.com"],
                     "percent escapes are decoded")
        suite.expect(recipients("mailto:a@example.com?to=A@example.com") == ["a@example.com"],
                     "a repeated address is copied once")
        suite.expect(recipients("mailto:?subject=Hi").isEmpty,
                     "a link with no recipient has nothing to copy")
        suite.expect(recipients("https://example.com/mailto:a@example.com").isEmpty
                        && !MailLinkSupport.isMailLink(URL(string: "https://example.com")!),
                     "only mailto links are email links")

        suite.expect(MailLinkSupport.Action.sanitized(nil) == .ignore
                        && MailLinkSupport.Action.sanitized("unknown") == .ignore
                        && MailLinkSupport.Action.sanitized("copyAddress") == .copyAddress,
                     "an unknown or missing choice does nothing")

        let own = "com.vorssaint.utils"
        let registered = ["com.apple.mail", own, "com.microsoft.Outlook"]
        func problem(_ id: String?) -> MailLinkSupport.DestinationProblem? {
            MailLinkSupport.destinationProblem(bundleID: id, ownBundleID: own, registeredBundleIDs: registered)
        }
        suite.expect(problem("com.apple.mail") == .blocked && problem("com.apple.Mail") == .blocked
                        && problem(own) == .blocked && problem(nil) == .blocked,
                     "Mail and this app can't open the links, or the link would come straight back")
        suite.expect(problem("com.example.Notes") == .notMailApp,
                     "an app not registered for email links would hand them back to the system")
        suite.expect(problem("com.microsoft.Outlook") == nil && problem("com.microsoft.outlook") == nil,
                     "a registered mail app can open the links")

        let link = URL(string: "mailto:a@example.com")!
        let other = URL(string: "mailto:b@example.com")!
        var passed = MailLinkSupport.PassedOnLinks()
        passed.record(link, at: 10)
        suite.expect(!passed.takeReturn(other, now: 11, fromAnotherApp: false)
                        && passed.takeReturn(link, now: 11, fromAnotherApp: false)
                        && !passed.takeReturn(link, now: 11.5, fromAnotherApp: false),
                     "the link coming straight back is dropped once, then the same link passes again")
        passed = MailLinkSupport.PassedOnLinks()
        passed.record(link, at: 10)
        passed.record(other, at: 10.2)
        suite.expect(passed.takeReturn(link, now: 10.5, fromAnotherApp: false)
                        && passed.takeReturn(other, now: 10.6, fromAnotherApp: false),
                     "two links in flight at once each come back without replacing the other")
        passed = MailLinkSupport.PassedOnLinks()
        passed.record(link, at: 10)
        suite.expect(!passed.takeReturn(link, now: 10.5, fromAnotherApp: true)
                        && passed.takeReturn(link, now: 10.6, fromAnotherApp: false),
                     "a second click from another app passes and leaves the first pass waiting")
        passed = MailLinkSupport.PassedOnLinks()
        passed.record(link, at: 10)
        suite.expect(!passed.takeReturn(link, now: 10 + MailLinkSupport.returnWindow, fromAnotherApp: false),
                     "a later click on the same link is passed on")
        suite.expect(MailLinkSupport.isFromAnotherApp(senderBundleID: "com.apple.Safari", senderIsApplication: true,
                                                      chosenBundleID: "com.microsoft.Outlook")
                        && !MailLinkSupport.isFromAnotherApp(senderBundleID: "com.microsoft.outlook",
                                                             senderIsApplication: true,
                                                             chosenBundleID: "com.microsoft.Outlook")
                        && !MailLinkSupport.isFromAnotherApp(senderBundleID: nil, senderIsApplication: false,
                                                             chosenBundleID: "com.microsoft.Outlook"),
                     "only a known app other than the chosen one marks a fresh click")

        typealias Step = MailLinkSupport.SchemeStep
        func step(_ enabled: Bool, _ taken: Bool, _ holds: Bool, failed: Bool = false) -> Step {
            MailLinkSupport.schemeStep(enabled: enabled, taken: taken, failed: failed, holdsScheme: holds)
        }
        suite.expect(step(true, false, false) == .take && step(true, false, true) == .adopt,
                     "turning the option on takes the links")
        suite.expect(step(true, true, false) == .yield && step(true, true, true) == .none,
                     "a default picked elsewhere after the links were taken is left alone")
        suite.expect(step(false, true, true) == .giveBack && step(false, false, true) == .giveBack
                        && step(false, true, false) == .forget && step(false, false, false) == .none,
                     "turning the option off gives the links back")
        suite.expect(step(true, false, false, failed: true) == .wait
                        && step(true, false, true, failed: true) == .adopt,
                     "a failed takeover followed by an ordinary launch asks macOS again only after the switch is flipped")
        suite.expect(step(false, false, false, failed: true) == .forget,
                     "turning the option off clears a failed takeover so turning it on tries again")

        let apps = ["/Applications/Outlook.app": "com.microsoft.Outlook",
                    "/Applications/Vorssaint.app": own]
        func target(_ saved: String?) -> String? {
            MailLinkSupport.restoreTarget(savedPath: saved, ownBundleID: own,
                                          bundleID: { apps[$0] }, exists: { apps[$0] != nil })
        }
        suite.expect(target("/Applications/Outlook.app") == "/Applications/Outlook.app",
                     "turning the option off gives links back to the app that had them")
        suite.expect(target(nil) == nil && target("") == nil
                        && target("/Applications/Removed.app") == nil
                        && target("/Applications/Vorssaint.app") == nil,
                     "with no saved app, a removed one or this app itself, links go back to Mail")
    }
}
