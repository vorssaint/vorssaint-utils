// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

enum NotchNotificationTests {
    static func run(_ suite: TestSuite) {
        func expect(_ condition: Bool, _ message: String) {
            suite.expect(condition, message)
        }
        suite.expect(NotchEvent.systemNotification.duration == 3 && NotchEvent.timer.duration == 6,
               "message banners close sooner without shortening timers or other activities")
        expect(NotchNotificationSupport.nativeCloseGrace >= 1.2
               && NotchNotificationSupport.nativeCloseGrace < NotchEvent.systemNotification.duration,
               "native closing has a brief grace shorter than the island banner's normal duration")
        expect(NotchSupport.shouldReplace(.systemNotification, with: .systemNotification, held: true)
               && NotchSupport.shouldReplace(.systemNotification, with: .volume, held: true)
               && NotchSupport.shouldReplace(.systemNotification, with: .timer, held: true)
               && !NotchSupport.shouldReplace(.systemNotification, with: .battery, held: true)
               && !NotchSupport.shouldReplace(.systemNotification, with: .clipboard, held: true)
               && NotchSupport.shouldReplace(.systemNotification, with: .battery),
               "a preview held open yields only to the next message or to what the user just did")
        previewLayoutContracts(expect: expect)
        styleContracts(suite)
        soundContracts(suite)
        let repeated = NotchNotificationContent(app: "", title: "Air Force of Ukraine", subtitle: "Air Force of Ukraine",
                                                body: "Drones heading north")
        let cutShort = NotchNotificationContent(app: "", title: "Повітряні Сили ЗС України / Air Force of the Armed Forces",
                                                subtitle: "Повітряні Сили ЗС України / Air Forc…", body: "Ракета")
        let group = NotchNotificationContent(app: "", title: "Weekend trip", subtitle: "Alex", body: "Booked")
        let short = NotchNotificationContent(app: "", title: "Al", subtitle: "Alex", body: "Hi")
        expect(repeated.shownSubtitle.isEmpty && repeated.compactDetail == "Drones heading north"
               && cutShort.shownSubtitle.isEmpty && cutShort.compactDetail == "Ракета",
               "a subtitle that repeats the chat's name, whole or cut short, is shown once")
        expect(group.shownSubtitle == "Alex" && group.compactDetail == "Alex · Booked" && short.shownSubtitle == "Alex",
               "a different sender, or a short name that only starts alike, is still shown")
        let long = NotchNotificationContent(app: "", title: "Chat", subtitle: "",
                                            body: String(repeating: "A long message about the weekend ", count: 6))
        let wings = NotchNotificationBannerLayout.wings(for: long)
        expect(wings.trailing > NotchNotificationBannerLayout.wingRange.upperBound
               && wings.trailing <= NotchNotificationBannerLayout.messageWingMaximum,
               "the message side reaches further than the sender's so more of it fits")
        senderFilterContracts(suite)
        expect(NotchNotificationSupport.closeAction(in: ["Name:Close\nTarget:0x0\nSelector:(null)"], title: "Close") != nil
               && NotchNotificationSupport.closeAction(in: ["Name:Close All\nTarget:0x0"], title: "Close") == nil,
               "native closing uses the exact system action label and cannot match a group action")
        typealias Text = NotchNotificationSupport.Text
        let texts = [Text(identifier: "header", value: "Chat"), Text(identifier: "title", value: "Alex"),
                     Text(identifier: "body", value: "Hello")]
        let content = NotchNotificationSupport.content(from: texts)!
        suite.expect(content.app == "Chat" && content.title == "Alex" && content.body == "Hello",
               "notifications keep application, conversation and message separate")
        suite.expect(NotchNotificationSupport.content(from: texts + [Text(identifier: "title", value: "Sam")]) == nil,
               "stacked senders are never combined into one notification")
        suite.expect(NotchNotificationSupport.content(from: texts + [Text(identifier: "body", value: "Second")]) == nil,
               "multiple messages require separate notification identities")
        suite.expect(NotchNotificationSupport.content(from: [Text(identifier: "body", value: "No sender")]) == nil,
               "a body without a title cannot become a notification")
        suite.expect(NotchNotificationSupport.content(from: [Text(identifier: "title", value: String(repeating: "a", count: 16_385))]) == nil,
               "notification text has a bounded memory budget")
        suite.expect(NotchNotificationSupport.content(from: [Text(identifier: "", value: "Alex"), Text(identifier: "", value: "Hello")])?.body == "Hello",
               "legacy banners with two static labels preserve sender and message")
        suite.expect(NotchNotificationSupport.content(from: texts + [Text(identifier: "editableText", value: "Private draft")]) == content,
               "editable native content never becomes part of a mirrored notification")
        suite.expect(NotchNotificationSupport.nativeIdentity("AXNotificationListItems") == nil
               && NotchNotificationSupport.nativeIdentity(nil) == nil
               && NotchNotificationSupport.nativeIdentity("title") == nil,
               "a structural view marker is not a durable notification identity")
        let attributedContent = NotchNotificationContent(app: "", title: "Alex, Sam", subtitle: "Group", body: "Hello, everyone")
        suite.expect(NotchNotificationSupport.applicationLabel(from: "Chat, Inc., Alex, Sam, Group, Hello, everyone", content: attributedContent) == "Chat, Inc.",
               "formatted descriptions preserve commas in app names, senders and messages")
        suite.expect(NotchNotificationSupport.applicationLabel(from: "Chat, Different message", content: attributedContent) == nil
               && NotchNotificationSupport.applicationLabel(from: "Alex, Sam, Group, Hello, everyone", content: attributedContent) == nil,
               "unmatched descriptions and message-only descriptions cannot invent an app source")
        let applications = [(name: "Chat", bundleIdentifier: "test.chat"),
                            (name: "Mail", bundleIdentifier: "test.mail")]
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: [" chat "], applications: applications) == "test.chat",
               "a complete source label selects its application icon without depending on label capitalization")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["\u{200e}Chat"], applications: applications) == "test.chat"
               && NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat"], applications: [(name: "\u{200e}Chat", bundleIdentifier: "test.chat")]) == "test.chat",
               "directional formatting on either system label does not hide the application icon")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: [""], applications: applications) == nil
               && NotchNotificationSupport.sourceBundleIdentifier(for: ["Cha"], applications: applications) == nil
               && NotchNotificationSupport.sourceBundleIdentifier(for: ["test.chat"], applications: applications) == nil,
               "missing, partial or technical-looking source labels cannot invent application identity")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat"], applications: applications + [
            (name: "Chat", bundleIdentifier: "test.other")]) == nil,
               "ambiguous application names retain the neutral notification icon")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat"], applications: applications + [
            (name: "Chat", bundleIdentifier: "test.chat")]) == "test.chat",
               "multiple processes belonging to the same application do not create false ambiguity")
        let installed = [(name: "Calendar", bundleIdentifier: "test.calendar"),
                         (name: "Chat", bundleIdentifier: "test.chat-copy")]
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Calendar"], running: applications,
                                                                     installed: installed) == "test.calendar",
               "a message from a closed app still resolves its installed source so it can be opened")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat"], running: applications,
                                                                     installed: installed) == "test.chat",
               "the running application wins over another installed copy with the same name")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat"], running: [],
                                                                     installed: installed + [
            (name: "Chat", bundleIdentifier: "test.chat")]) == nil,
               "two installed apps sharing a name never pick one of them for a closed source")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Contact photo", "Chat"], applications: applications) == "test.chat",
               "an application icon label can identify the source beside an unrelated contact image")
        suite.expect(NotchNotificationSupport.sourceBundleIdentifier(for: ["Chat", "Mail"], applications: applications) == nil,
               "conflicting image labels cannot attribute a message to an arbitrary application")
        let shortBanner = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "", body: "Test")
        let longBanner = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "", body: String(repeating: "Message ", count: 100))
        suite.expect(shortBanner.compactTitle == "Alex" && shortBanner.compactDetail == "Test",
               "compact notifications keep the sender and message in their separate wings")
        suite.expect(longBanner.compactDetail == longBanner.body,
               "visual truncation never discards the full stored notification text")
        suite.expect(NotchNotificationContent(app: "Chat", title: "", subtitle: "Group", body: "Test").compactTitle == "Chat",
               "notifications without a title keep their source as context")
        let conversation = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "Trip", body: "Hello")
        suite.expect(conversation.compactDetail == "Trip · Hello",
               "conversation context and the message share the compact detail without extra rows")
        suite.expect(conversation.accessibilityText == "Chat, Alex, Trip, Hello",
               "a banner announces source, sender, conversation and message in reading order")
        suite.expect(NotchNotificationContent(app: "", title: "Alex", subtitle: "", body: "Hello").accessibilityText == "Alex, Hello",
               "unavailable source metadata never duplicates or corrupts the announcement")
        let requestIdentity = "request." + UUID().uuidString
        suite.expect(NotchNotificationSupport.nativeIdentity(requestIdentity) == requestIdentity,
               "a UUID-shaped candidate passes the conservative filter without proving native request semantics")

        func item(_ id: UUID = UUID()) -> NotchSystemNotification {
            NotchSystemNotification(id: id, content: content, received: Date(), canOpen: true)
        }
        var inbox = NotchNotificationInbox()
        let existing = item(), first = item(), second = item()
        suite.expect(inbox.update([existing]).isEmpty && inbox.items.isEmpty,
               "enabling mirroring does not replay banners already on screen")
        suite.expect(inbox.update([existing, first, first]).map(\.id) == [first.id] && inbox.items.count == 1,
               "repeated layout callbacks deliver each new notification once")
        suite.expect(inbox.update([first, second]).map(\.id) == [second.id] && inbox.items.count == 2,
               "identical text from different notifications remains distinct")
        inbox.dismiss(second.id)
        suite.expect(inbox.update([first, second]).isEmpty && !inbox.items.contains(where: { $0.id == second.id }),
               "a dismissed mirror does not return when the native banner changes layout")
        _ = inbox.update([])
        suite.expect(inbox.items.first?.canOpen == false,
               "expired native banners lose their actions while their mirrored text remains")
        for _ in 0..<300 { _ = inbox.update([item()]) }
        suite.expect(inbox.items.count == NotchNotificationSupport.maximumItems, "the session inbox stays bounded during bursts")
        inbox = NotchNotificationInbox()
        suite.expect(inbox.items.isEmpty, "locking or disabling discards mirrored messages")

        let kept = item(), onScreen = item(), expired = item()
        _ = inbox.update([])
        _ = inbox.update([kept, onScreen, expired])
        _ = inbox.update([kept, onScreen])
        inbox.dismiss(kept.id)
        suite.expect(inbox.items.map(\.id) == [expired.id, onScreen.id],
               "dismissing one mirror leaves the others in place")
        inbox.clear()
        suite.expect(inbox.items.isEmpty, "clear all empties live and expired mirrors together")
        let next = item()
        suite.expect(inbox.update([kept, onScreen, next]).map(\.id) == [next.id] && inbox.items.map(\.id) == [next.id],
               "the first pass after clearing mirrors a new notification without restoring the cleared ones")
        let later = item()
        suite.expect(inbox.update([onScreen, next, later]).map(\.id) == [later.id]
               && inbox.items.map(\.id) == [later.id, next.id],
               "banners still on screen stay cleared while later notifications keep arriving")
        inbox.clear()
        inbox.clear()
        suite.expect(inbox.items.isEmpty && inbox.update([]).isEmpty,
               "clearing an empty inbox is harmless")

        let domain = "com.vorssaint.tests.notch-notifications"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for (key, value) in AppFeature.availabilityDefaults { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(NotchNotificationSupport.isEnabled(in: defaults), "installed notifications start enabled in the island")
        defaults.set(false, forKey: DefaultsKey.notchNotificationsEnabled)
        suite.expect(!NotchNotificationSupport.isEnabled(in: defaults), "message mirroring can be turned off")
        defaults.set(true, forKey: DefaultsKey.notchNotificationsEnabled)
        suite.expect(NotchSupport.routes(.systemNotification, in: defaults), "turning message mirroring back on enables new banners")
        suite.expect(!NotchNotificationSupport.dismissesNative(in: defaults), "native banners remain intact by default")
        let hintWords = FeatureStrings.notchNotifications(.enUS).hideSystemBannerHint.lowercased().split { !$0.isLetter }
        expect(hintWords.contains("desktop") && (hintWords.contains("app") || hintWords.contains("apps")),
               "the banner setting names the per-app desktop alerts needed for mirroring")
        defaults.set(true, forKey: DefaultsKey.notchDismissNativeNotifications)
        suite.expect(NotchNotificationSupport.dismissesNative(in: defaults), "native closing requires both notification opt-ins")
        defaults.set(false, forKey: AppFeature.notchNotifications.availabilityKey)
        suite.expect(!NotchSupport.routes(.systemNotification, in: defaults) && !NotchNotificationSupport.dismissesNative(in: defaults), "the hub gates the reader, banners and native closing together")
        defaults.set(true, forKey: AppFeature.notchNotifications.availabilityKey)
        defaults.set("notifications", forKey: DefaultsKey.notchHiddenModules)
        suite.expect(!NotchNotificationSupport.isEnabled(in: defaults), "hiding notifications also stops reading messages")
        defaults.set("", forKey: DefaultsKey.notchHiddenModules)
        defaults.set(false, forKey: DefaultsKey.notchEnabled)
        suite.expect(!NotchNotificationSupport.isEnabled(in: defaults), "the master switch gates mirroring")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [DefaultsKey.notchNotificationsEnabled,
                                                                 AppFeature.notchNotifications.availabilityKey, DefaultsKey.notchDismissNativeNotifications]),
               "notification preferences are included in settings backup")
        suite.expect(AppFeature.notchNotifications.permissions == [.accessibility],
               "banner mirroring needs Accessibility rather than access to private notification databases")
    }

    private static func soundContracts(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-notification-sound"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        let sounds = ["Glass", "Ping", "Pop"]
        typealias Sound = NotchNotificationSound
        suite.expect(Sound.name(for: "test.chat", in: defaults, available: sounds).isEmpty
                && (Defaults.registeredDefaults[DefaultsKey.notchNotificationSound] as? String) == "",
               "the island stays silent until a sound is chosen")
        defaults.set("Glass", forKey: DefaultsKey.notchNotificationSound)
        defaults.set(["test.chat": "Ping", "test.quiet": "", "test.gone": "Hologram"], forKey: DefaultsKey.notchNotificationAppSounds)
        suite.expect(Sound.name(for: "test.mail", in: defaults, available: sounds) == "Glass"
                && Sound.name(for: nil, in: defaults, available: sounds) == "Glass"
                && Sound.name(for: "test.chat", in: defaults, available: sounds) == "Ping"
                && Sound.name(for: "test.quiet", in: defaults, available: sounds).isEmpty
                && Sound.name(for: "test.gone", in: defaults, available: sounds).isEmpty,
               "an app's own sound or silence wins over the general one, and a missing sound is silent")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [DefaultsKey.notchNotificationSound,
                                                                     DefaultsKey.notchNotificationAppSounds]),
               "sound choices travel with the settings backup")
        suite.expect(Sound.names(in: URL(fileURLWithPath: "/System/Library/Sounds")).contains("Glass")
                || Sound.names(in: URL(fileURLWithPath: "/System/Library/Sounds")).isEmpty == false,
               "the system's alert sounds are offered by name")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.notchNotificationSound(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 9 && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") },
                   "sound and Focus copy is present in \(language.rawValue)")
        }
        for language in AppLanguage.allCases {
            let focus = FeatureStrings.notchNotificationFocus(language)
            let values = Mirror(reflecting: focus).children.compactMap { $0.value as? String }
            suite.expect(focus.steps.count == 5 && values.count == 10
                    && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") }
                    && focus.muteInMacOS.hasSuffix("…"),
                   "the Focus walkthrough has five steps and the sound help is present in \(language.rawValue)")
        }
    }

    private static func styleContracts(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.notch-notification-style"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        suite.expect(NotchNotificationStyle.current(in: defaults) == .island
                && Defaults.registeredDefaults[DefaultsKey.notchNotificationStyle] as? String == NotchNotificationStyle.island.rawValue,
               "notifications stay in the island unless another style is chosen")
        defaults.set("hologram", forKey: DefaultsKey.notchNotificationStyle)
        suite.expect(NotchNotificationStyle.current(in: defaults) == .island,
               "a style from a newer build falls back to the island")
        defaults.set(NotchNotificationStyle.corner.rawValue, forKey: DefaultsKey.notchNotificationStyle)
        suite.expect(NotchNotificationStyle.current(in: defaults) == .corner && NotchNotificationStyle.corner.showsCard
                && NotchNotificationStyle.card.showsCard && !NotchNotificationStyle.island.showsCard,
               "only the card styles take a window of their own")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchNotificationStyle),
               "the notification style travels with the settings backup")
        typealias Layout = NotchNotificationCardLayout
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 70, width: 1512, height: 875)
        let size = CGSize(width: Layout.cardWidth, height: 96)
        let card = Layout.frame(for: .card, size: size, screen: screen, visible: visible, menuBarHeight: 37)
        suite.expect(abs(card.midX - screen.midX) < 0.5 && card.maxY == visible.maxY - Layout.islandGap
                && card.size == size,
               "the card hangs centred under the camera, just below the menu bar")
        let corner = Layout.frame(for: .corner, size: CGSize(width: Layout.cornerWidth, height: 96), screen: screen,
                                  visible: visible, menuBarHeight: 37)
        suite.expect(corner.maxX == visible.maxX - Layout.cornerInset && corner.maxY == visible.maxY - Layout.cornerInset
                && visible.contains(corner),
               "the corner card sits inside the visible area at its top trailing corner")
        let openIsland = CGRect(x: 456, y: 560, width: 600, height: 422)
        let belowOpen = Layout.frame(for: .card, size: size, screen: screen, visible: visible, menuBarHeight: 37,
                                     openIsland: openIsland)
        let cornerBesideOpen = Layout.frame(for: .corner, size: size, screen: screen, visible: visible, menuBarHeight: 37,
                                            openIsland: openIsland)
        suite.expect(belowOpen.maxY == openIsland.minY - Layout.islandGap && !belowOpen.intersects(openIsland)
                && abs(belowOpen.midX - screen.midX) < 0.5
                && cornerBesideOpen.maxY == visible.maxY - Layout.cornerInset,
               "an open island pushes the card below itself and leaves the corner card where it is")
        let elsewhere = Layout.frame(for: .card, size: size, screen: screen, visible: visible, menuBarHeight: 37,
                                     openIsland: CGRect(x: 1600, y: 500, width: 600, height: 400))
        suite.expect(elsewhere == card, "an island open on another display does not move the card")
        let second = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let onSecond = Layout.frame(for: .card, size: size, screen: second,
                                    visible: CGRect(x: 1512, y: 0, width: 1920, height: 1055), menuBarHeight: 25)
        suite.expect(second.contains(onSecond) && abs(onSecond.midX - second.midX) < 0.5,
               "a card follows the island to a second display")
        let hidden = Layout.frame(for: .corner, size: size, screen: screen, visible: CGRect(x: 0, y: 0, width: 1512, height: 0),
                                  menuBarHeight: 37)
        suite.expect(hidden.maxY == screen.maxY - 37 - Layout.cornerInset,
               "without a usable visible area the menu bar height places the card")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.notchNotificationStyle(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 8 && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") }
                    && Set(NotchNotificationStyle.allCases.map(strings.name)).count == NotchNotificationStyle.allCases.count,
                   "each notification style has its own name in \(language.rawValue)")
        }
    }

    private static func senderFilterContracts(_ suite: TestSuite) {
        typealias Filter = NotchNotificationSenderFilter
        suite.expect(Filter.names(from: " Family \n\nwork chat\nWORK CHAT\n\u{200e}Alex\u{200f}\r\nDad") == ["Family", "work chat", "Alex", "Dad"],
               "sender names are read one per line, without blank lines, repeats or direction marks")
        suite.expect(Filter.names(from: String(repeating: "a\n", count: 1_000)).count == 1
                && Filter.names(from: (0..<1_000).map { "Chat \($0)" }.joined(separator: "\n")).count == Filter.maximumNames
                && Filter.names(from: String(repeating: "x", count: Filter.maximumNameLength + 1)).isEmpty,
               "a pasted or restored sender list has a bounded size")
        let rules = Filter.rules(storedValue: ["test.chat": "Family\nAlex", "test.muted": "", "test.broken": 42,
                                               " test.spaced": "Alex", "": "Alex"])
        suite.expect(rules == ["test.chat": ["Family", "Alex"], "test.muted": []],
               "only well-formed sender lists become rules, so a damaged backup never silences an app")
        let family = NotchNotificationContent(app: "Chat", title: "family", subtitle: "", body: "Dinner at 8")
        let group = NotchNotificationContent(app: "Chat", title: "Weekend trip", subtitle: "Alex", body: "Booked")
        let stranger = NotchNotificationContent(app: "Chat", title: "Unknown", subtitle: "", body: "Hi")
        let similar = NotchNotificationContent(app: "Chat", title: "Alexander", subtitle: "", body: "Hi")
        let accented = NotchNotificationContent(app: "Chat", title: "Fämily", subtitle: "", body: "Hi")
        suite.expect(Filter.admits(family, from: "test.chat", rules: rules)
                && Filter.admits(group, from: "test.chat", rules: rules),
               "a listed app reaches the island from a named chat or person, in any letter case")
        suite.expect(!Filter.admits(stranger, from: "test.chat", rules: rules)
                && !Filter.admits(similar, from: "test.chat", rules: rules)
                && !Filter.admits(accented, from: "test.chat", rules: rules),
               "other senders, longer names and differently accented names stay out of the island")
        suite.expect(!Filter.admits(family, from: "test.muted", rules: rules),
               "a listed app without names stays out of the island")
        suite.expect(Filter.admits(stranger, from: "test.mail", rules: rules)
                && Filter.admits(stranger, from: nil, rules: rules)
                && Filter.admits(stranger, from: "test.chat", rules: [:]),
               "apps without a list, and banners whose app is unknown, are not filtered")
        let domain = "com.vorssaint.tests.notch-notification-senders"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for (key, value) in Defaults.registeredDefaults where key.hasPrefix("notch") { defaults.set(value, forKey: key) }
        for (key, value) in AppFeature.availabilityDefaults { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(Filter.rules(in: defaults).isEmpty && !Filter.hidesLeftOut(in: defaults),
               "no app is filtered and no banner is hidden by default")
        defaults.set(true, forKey: DefaultsKey.notchNotificationHideOtherSenders)
        suite.expect(!Filter.hidesLeftOut(in: defaults),
               "banners left out stay on screen while the island keeps the system banners")
        defaults.set(true, forKey: DefaultsKey.notchDismissNativeNotifications)
        suite.expect(Filter.hidesLeftOut(in: defaults),
               "banners left out leave the screen only when asked and system banners are hidden")
        let backupKeys = SettingsBackupSupport.exportKeys()
        suite.expect(backupKeys.isSuperset(of: [DefaultsKey.notchNotificationSenders, DefaultsKey.notchNotificationHideOtherSenders]),
               "sender lists travel with the settings backup")
        let stored: [String: String] = ["test.chat": "Family\nAlex"]
        let backup = SettingsBackupSupport.payload(appVersion: "test") { key in
            key == DefaultsKey.notchNotificationSenders ? stored : nil
        }
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: backup)?[DefaultsKey.notchNotificationSenders] as? [String: String] == stored
                && !SettingsBackupSupport.valueLooksRight(DefaultsKey.notchNotificationSenders, "Family"),
               "sender lists survive a settings backup round trip and malformed ones are refused")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.notchNotificationSenders(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 9 && values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\u{2014}") }
                    && strings.addButton.hasSuffix("…") && !strings.addButton.contains("..."),
                   "sender filter copy is present and follows the punctuation rules in \(language.rawValue)")
        }
    }

    private static func previewLayoutContracts(expect: (Bool, String) -> Void) {
        typealias Layout = NotchNotificationPreviewLayout
        let width: CGFloat = 344
        let short = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "", body: "Hi")
        let conversation = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "Trip", body: "Hi")
        let long = NotchNotificationContent(app: "Chat", title: "Alex", subtitle: "Trip",
                                            body: String(repeating: "A longer message that wraps across the card. ", count: 12))
        let flood = NotchNotificationContent(app: "Chat", title: String(repeating: "Title ", count: 100),
                                             subtitle: String(repeating: "Context ", count: 100),
                                             body: String(repeating: "Body ", count: 2_000))
        let heights = [short, conversation, long, flood].map { Layout.contentHeight(for: $0, width: width) }
        expect(heights[0] < heights[1] && heights[1] < heights[2] && heights[2] < heights[3],
               "the held preview grows with the conversation line and the message instead of scrolling them")
        let lines = CGFloat(Layout.titleLines + Layout.subtitleLines + Layout.bodyLines)
        let tallestLine = [Layout.titleFont, Layout.subtitleFont, Layout.bodyFont]
            .map { ceil($0.ascender - $0.descender + $0.leading) }.max()!
        expect(heights[3] <= Layout.headerHeight + Layout.actionHeight + Layout.spacing * 4 + lines * tallestLine + 3,
               "a flood of text stops at the line limits the preview draws with")
        expect(Layout.textHeight("", font: Layout.bodyFont, lines: Layout.bodyLines, width: width) == 0
               && Layout.textHeight("Hi", font: Layout.bodyFont, lines: Layout.bodyLines, width: 0) == 0,
               "empty text and no room take no space")
        let one = Layout.textHeight("Hi", font: Layout.bodyFont, lines: Layout.bodyLines, width: width)
        let two = Layout.textHeight(String(repeating: "wrap ", count: 30), font: Layout.bodyFont, lines: Layout.bodyLines, width: width)
        expect(one > 0 && two > one && two < one * 3, "wrapping is measured rather than estimated from the character count")
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        for physical in [false, true] {
            for layout in NotchSize.allCases {
                let geometry = NotchGeometry(screen: screen, safeAreaTop: physical ? 32 : 0,
                                             cameraWidth: physical ? 180 : 0, layout: layout, customWidth: 360)
                var measuredWidth: CGFloat = 0
                let size = geometry.notificationPreviewSize { measuredWidth = $0; return 180 }
                expect(size.width == min(400, geometry.expandedWidth) && size.width <= geometry.expandedWidth
                       && size.height == geometry.safeContentTop + 180 + NotchLayout.bottomInset
                       && screen.contains(geometry.frame(for: size)),
                       "the preview card is about a native banner wide, never wider than the island, and hugs its message")
                expect(measuredWidth == size.width - NotchLayout.horizontalInset * 2,
                       "the measured text width is the card width minus the island's insets")
                expect(geometry.notificationPreviewSize { _ in 5_000 }.height <= screen.height - 48,
                       "an overlong message cannot push the card past the display")
            }
        }
        let narrow = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 640, height: 480), safeAreaTop: 32, cameraWidth: 210)
        let maximum = narrow.notificationPreviewSize(minimumWidth: 10_000) { _ in 180 }
        expect(maximum.width == narrow.screen.width - 24 && narrow.screen.contains(narrow.frame(for: maximum)),
               "a widened preview remains centered inside the available display")
        let narrowSize = narrow.notificationPreviewSize { _ in 180 }
        expect(narrowSize.width == max(400, narrow.cameraWidth + 200) && narrowSize.width <= narrow.expandedWidth
               && narrow.screen.contains(narrow.frame(for: narrowSize)),
               "a wide camera keeps its clearance on either side of the card within a narrow display")
    }
}
