// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Join links in the shapes Teams, Zoom and Webex document or send in
/// invitations, plus look-alikes that must never become a Join button.
enum MeetingLinksTests {
    static func run(_ suite: TestSuite) {
        func service(_ text: String) -> String? {
            MeetingLinks.find(url: nil, location: "", notes: text)?.service
        }

        let joins: [(String, String)] = [
            ("https://teams.microsoft.com/l/meetup-join/19%3ameeting_NDk4ZTk%40thread.v2/0?context=%7b%22Tid%22%3a%22a1%22%7d",
             "Microsoft Teams"),
            ("https://teams.microsoft.com/meet/2468013579?p=hAsHeDpAsScOdE", "Microsoft Teams"),
            ("https://teams.microsoft.com/v2/?meetingjoin=true#/l/meetup-join/19:meeting_x@thread.v2/0", "Microsoft Teams"),
            ("https://teams.live.com/meet/9876543210", "Microsoft Teams"),
            ("https://zoom.us/j/85012345678?pwd=AbCdEf", "Zoom"),
            ("https://us02web.zoom.us/j/85012345678?pwd=AbCdEf", "Zoom"),
            ("https://acme.zoom.us/j/85012345678", "Zoom"),
            ("https://zoom.us/my/alex.kim", "Zoom"),
            ("https://zoom.us/w/85012345678?tk=abc", "Zoom"),
            ("https://zoom.us/wc/85012345678/join", "Zoom"),
            ("https://acme.zoomgov.com/j/1601234567", "Zoom"),
            ("https://acme.webex.com/acme/j.php?MTID=m0123456789abcdef", "Webex"),
            ("https://acme.webex.com/meet/alex.kim", "Webex"),
            ("https://acme.my.webex.com/join/alex.kim", "Webex"),
            ("https://discord.gg/abc123", "Discord"),
            ("https://discord.com/channels/1234/5678", "Discord"),
        ]
        for (link, expected) in joins {
            suite.expect(service(link) == expected, "\(expected) link is found: \(link)")
        }

        let outlookBody = """
            ________________________________________________________________________________
            Microsoft Teams meeting
            Join on your computer, mobile app or room device
            Click here to join the meeting<https://teams.microsoft.com/l/meetup-join/19%3ameeting_ab%40thread.v2/0?context=%7b%7d>
            Meeting ID: 246 801 357 9
            """
        suite.expect(service(outlookBody) == "Microsoft Teams", "a Teams link in angle brackets is found")

        let safeLink = "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fzoom.us%2Fj%2F85012345678&data=x"
        suite.expect(MeetingLinks.find(url: nil, location: safeLink, notes: "")?.url.absoluteString
                        == "https://zoom.us/j/85012345678",
                     "an Outlook Safe Link is unwrapped to the Zoom link")

        let zoomInvite = """
            Alex Kim is inviting you to a scheduled Zoom meeting.
            Join Zoom Meeting
            https://us02web.zoom.us/j/85012345678?pwd=AbCdEf
            One tap mobile: +16465588656,,85012345678#
            """
        suite.expect(service(zoomInvite) == "Zoom", "a pasted Zoom invitation is found")

        let rejects = [
            "http://zoom.us/j/85012345678",
            "https://zoom.us/",
            "https://zoom.us/pricing",
            "https://evil.example/zoom.us/j/85012345678",
            "https://zoom.us.evil.example/j/85012345678",
            "https://teams.microsoft.com/",
            "https://teams.microsoft.com/downloads",
            "https://webex.com/",
            "https://help.webex.com/en-us/article/nqzcwcbb/Join-a-Webex-meeting",
            "https://www.webex.com/pricing/index.html",
            "https://discord.com/terms",
        ]
        for link in rejects {
            suite.expect(service(link) == nil, "not a join link: \(link)")
        }

        func appLink(_ link: String) -> String? {
            MeetingLinks.appURL(for: URL(string: link)!)?.absoluteString
        }
        suite.expect(appLink("https://us02web.zoom.us/j/85012345678?pwd=AbCdEf")
                        == "zoommtg://us02web.zoom.us/join?action=join&confno=85012345678&pwd=AbCdEf",
                     "a Zoom link opens in the Zoom app with its passcode")
        suite.expect(appLink("https://zoom.us/j/85012345678")
                        == "zoommtg://zoom.us/join?action=join&confno=85012345678",
                     "a Zoom link without a passcode opens in the Zoom app")
        suite.expect(appLink("https://teams.microsoft.com/l/meetup-join/19%3ameeting_ab%40thread.v2/0?context=%7b%7d")
                        == "msteams:/l/meetup-join/19%3ameeting_ab%40thread.v2/0?context=%7b%7d",
                     "a Teams link opens in the Teams app as sent")
        suite.expect(appLink("https://zoom.us/my/alex.kim") == nil
                        && appLink("https://meet.google.com/abc-defg-hij") == nil
                        && appLink("https://teams.microsoft.com/meet/2468013579?p=x") == nil,
                     "links with no documented app form stay https")

        suite.expect(MeetingLinks.find(url: URL(string: "https://meet.google.com/abc-defg-hij"),
                                       location: "https://zoom.us/j/1", notes: "")?.service == "Google Meet",
                     "the event URL wins over the location")
    }
}
