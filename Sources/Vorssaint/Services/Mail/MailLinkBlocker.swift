// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Keeps `mailto:` links from opening Mail by holding the scheme while the
/// option is on, then doing what the user chose with each link. Turning the
/// option off gives the scheme back to the app that had it. Nothing is
/// observed or terminated, so a Mail window opened on purpose is never
/// touched, and no permission is needed.
final class MailLinkBlocker: ObservableObject {
    static let shared = MailLinkBlocker()

    /// Whether Launch Services sends email links here right now.
    @Published private(set) var isHandlingLinks = false

    private static let probeURL = URL(string: "mailto:")!
    private static let ownBundleID = Bundle.main.bundleIdentifier
    /// Links passed on to the chosen app, to recognize them coming back.
    private var passedOn = MailLinkSupport.PassedOnLinks()
    /// Launch Services applies a new default later. While a change is in
    /// flight, syncs wait and the last one runs against the result.
    private var isChangingHandler = false
    private var needsSync = false
    /// Set while a complete uninstall gives the links back: no sync may take
    /// them again, and the removal waits for a change already in flight.
    private var isRemoving = false
    private var removalWaiters: [() -> Void] = []
    /// Bumped each time the person flips the option, so a takeover that
    /// fails after a newer flip doesn't block the retry that flip asked for.
    private var flips = 0

    private init() {}

    private var isEnabled: Bool {
        AppFeature.mailBlock.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.mailBlockEnabled)
    }

    /// The switch in Settings was flipped: a failed takeover may be tried again.
    func optionChanged() {
        flips += 1
        UserDefaults.standard.set(false, forKey: DefaultsKey.mailBlockTakeOverFailed)
        syncWithPreferences()
    }

    func syncWithPreferences() {
        guard !isRemoving else { return }
        guard !isChangingHandler else {
            needsSync = true
            return
        }
        let defaults = UserDefaults.standard
        let current = NSWorkspace.shared.urlForApplication(toOpen: Self.probeURL)
        let holdsScheme = current.map(Self.isOwnApp) ?? false
        isHandlingLinks = isEnabled && holdsScheme
        switch MailLinkSupport.schemeStep(enabled: isEnabled,
                                          taken: defaults.bool(forKey: DefaultsKey.mailBlockTakenOver),
                                          failed: defaults.bool(forKey: DefaultsKey.mailBlockTakeOverFailed),
                                          holdsScheme: holdsScheme) {
        case .none, .wait:
            break
        case .adopt:
            defaults.set(true, forKey: DefaultsKey.mailBlockTakenOver)
            defaults.set(false, forKey: DefaultsKey.mailBlockTakeOverFailed)
        case .take:
            defaults.set(current?.path ?? "", forKey: DefaultsKey.mailBlockPreviousHandlerPath)
            let flipsAtStart = flips
            changeHandler(to: Bundle.main.bundleURL) { holds in
                if holds {
                    defaults.set(true, forKey: DefaultsKey.mailBlockTakenOver)
                } else if self.flips == flipsAtStart {
                    defaults.set(true, forKey: DefaultsKey.mailBlockTakeOverFailed)
                }
            }
        case .giveBack:
            changeHandler(to: Self.restoreTarget()) { holds in
                if !holds { Self.forgetTakeOver() }
            }
        case .yield:
            Self.forgetTakeOver()
            defaults.set(false, forKey: DefaultsKey.mailBlockEnabled)
        case .forget:
            Self.forgetTakeOver()
        }
    }

    /// Every `mailto:` link Launch Services sends here. A link that arrives
    /// while the option is off goes on to the handler it would have reached.
    func handle(_ url: URL) {
        guard MailLinkSupport.isMailLink(url) else { return }
        // The Apple event that brought the link is current only until this returns.
        let sender = ReopenRequestSupport.currentSender()
        guard isEnabled else {
            if let target = Self.restoreTarget() { open(url, with: target) }
            syncWithPreferences()
            return
        }
        switch MailLinkSupport.Action.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.mailBlockAction)) {
        case .ignore:
            return
        case .openApp:
            // No usable app yet, as after a backup from another Mac or once
            // the chosen app moved: links keep reaching the earlier handler.
            guard let app = chosenApp() else {
                if let target = Self.restoreTarget() { open(url, with: target) }
                return
            }
            let fromAnotherApp = MailLinkSupport.isFromAnotherApp(
                senderBundleID: sender?.bundleIdentifier,
                senderIsApplication: sender?.isApplication ?? false,
                chosenBundleID: app.bundleID)
            let now = ProcessInfo.processInfo.systemUptime
            guard !passedOn.takeReturn(url, now: now, fromAnotherApp: fromAnotherApp) else { return }
            passedOn.record(url, at: now)
            open(url, with: app.url)
        case .copyAddress:
            let recipients = MailLinkSupport.recipients(in: url)
            guard !recipients.isEmpty else { return }
            let text = recipients.joined(separator: ", ")
            GeneralPasteboardAccess.shared.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                NSPasteboard.general.declareVorssaintSource()
            }
            QuickToolHUD.show(icon: "envelope", message: FeatureStrings.mailBlock(L10n.shared.language).copied)
        }
    }

    /// Bundle IDs of the apps registered to open email links.
    static func registeredMailAppIDs() -> [String] {
        NSWorkspace.shared.urlsForApplications(toOpen: probeURL).compactMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// The app chosen in Settings, while it is still there and can open email links.
    private func chosenApp() -> (url: URL, bundleID: String)? {
        let path = UserDefaults.standard.string(forKey: DefaultsKey.mailBlockAppPath) ?? ""
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        let app = URL(fileURLWithPath: path)
        guard let bundleID = Bundle(url: app)?.bundleIdentifier,
              MailLinkSupport.destinationProblem(bundleID: bundleID, ownBundleID: Self.ownBundleID,
                                                 registeredBundleIDs: Self.registeredMailAppIDs()) == nil
        else { return nil }
        return (app, bundleID)
    }

    private static func isOwnApp(_ url: URL) -> Bool {
        Bundle(url: url)?.bundleIdentifier == ownBundleID
    }

    private static func holdsScheme() -> Bool {
        NSWorkspace.shared.urlForApplication(toOpen: probeURL).map(isOwnApp) ?? false
    }

    /// Gives email links back before the app is removed, while the saved
    /// handler is still known: the preferences holding it go next, and
    /// links left pointing here would open the copy in the Trash. Runs off
    /// the main thread. First stops new takeovers and waits for one already
    /// in flight, so it can't land after the links were given back. False
    /// while the links stay here, including when there is no other app to
    /// give them to. Until `removalStopped()`, the links are never taken again.
    static func restoreForRemoval() -> Bool {
        let settled = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { shared.beginRemoval { settled.signal() } }
        guard settled.wait(timeout: .now() + 10) == .success else { return false }
        guard holdsScheme() else { return true }
        guard let target = restoreTarget() else { return false }
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: MailLinkSupport.scheme) { _ in
            done.signal()
        }
        _ = done.wait(timeout: .now() + 10)
        guard !holdsScheme() else { return false }
        // An uninstall that stops later leaves the app in place with the
        // option still on, and the next sync takes the links again.
        forgetTakeOver()
        return true
    }

    /// The uninstall stopped and the app stays: syncs may take the links again.
    static func removalStopped() {
        shared.isRemoving = false
        shared.removalWaiters = []
    }

    /// Main thread. Runs `settled` once no handler change is in flight.
    private func beginRemoval(settled: @escaping () -> Void) {
        isRemoving = true
        needsSync = false
        if isChangingHandler {
            removalWaiters.append(settled)
        } else {
            settled()
        }
    }

    private static func forgetTakeOver() {
        UserDefaults.standard.set(false, forKey: DefaultsKey.mailBlockTakenOver)
        UserDefaults.standard.set(false, forKey: DefaultsKey.mailBlockTakeOverFailed)
        UserDefaults.standard.set("", forKey: DefaultsKey.mailBlockPreviousHandlerPath)
    }

    /// The handler saved when the option took the scheme, or Mail.
    private static func restoreTarget() -> URL? {
        let saved = MailLinkSupport.restoreTarget(
            savedPath: UserDefaults.standard.string(forKey: DefaultsKey.mailBlockPreviousHandlerPath),
            ownBundleID: Self.ownBundleID,
            bundleID: { Bundle(path: $0)?.bundleIdentifier },
            exists: { FileManager.default.fileExists(atPath: $0) })
        if let saved { return URL(fileURLWithPath: saved) }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: MailLinkSupport.mailBundleID)
    }

    /// Asks for a new default, then reports whether this app holds the
    /// scheme once it lands, and runs any sync that waited for it.
    private func changeHandler(to app: URL?, then: @escaping (_ holdsScheme: Bool) -> Void) {
        guard let app else { return }
        isChangingHandler = true
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: MailLinkSupport.scheme) { _ in
            DispatchQueue.main.async {
                let holds = Self.holdsScheme()
                then(holds)
                self.isChangingHandler = false
                self.isHandlingLinks = self.isEnabled && holds
                if self.isRemoving {
                    let waiters = self.removalWaiters
                    self.removalWaiters = []
                    waiters.forEach { $0() }
                } else if self.needsSync {
                    self.needsSync = false
                    self.syncWithPreferences()
                }
            }
        }
    }

    private func open(_ url: URL, with app: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
    }
}
