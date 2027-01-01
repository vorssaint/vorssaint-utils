// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices

/// Apple Events stay in this process so consent belongs to this app. Addressing
/// the running PID cannot fall through to the system's currently playing video.
enum NotchMusicAutomation {
    struct Target: Equatable {
        let pid: Int32
        let bundleIdentifier: String
        let bundleURL: URL
        /// Nil when Launch Services did not start the player, as for a process
        /// launchd spawned; the bundle checks still bind the process identity.
        let launched: Date?

        init?(_ playback: NotchPlayback) {
            guard let pid = playback.track.appPID, let bundle = playback.track.appBundleIdentifier,
                  let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                  app.bundleIdentifier == bundle, let url = app.bundleURL else { return nil }
            self.pid = pid; bundleIdentifier = bundle; bundleURL = url; launched = app.launchDate
        }

        var isCurrent: Bool {
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return false }
            return app.bundleIdentifier == bundleIdentifier && app.bundleURL == bundleURL && app.launchDate == launched
        }
    }

    enum Access { case granted, consent, denied, unavailable }
    struct Availability {
        let target: Target
        let capabilities: NotchMusicAutomationCapabilities
        let access: Access
    }

    static func inspect(_ target: Target) -> Availability? {
        guard target.isCurrent, let capabilities = NotchMusicAutomationCapabilities.load(bundleURL: target.bundleURL) else { return nil }
        return Availability(target: target, capabilities: capabilities, access: access(to: target))
    }

    static func access(to target: Target) -> Access {
        guard target.isCurrent else { return .unavailable }
        let address = NSAppleEventDescriptor(processIdentifier: target.pid)
        switch AEDeterminePermissionToAutomateTarget(address.aeDesc, typeWildCard, typeWildCard, false) {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .consent
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .unavailable
        }
    }

    static func event(_ command: NotchPlaybackCommand, playback: NotchPlayback,
                      capabilities: NotchMusicAutomationCapabilities, pid: Int32) -> NSAppleEventDescriptor? {
        guard pid > 0 else { return nil }
        let address = NSAppleEventDescriptor(processIdentifier: pid)
        if case .seek(let seconds) = command {
            guard seconds.isFinite, (0...604_800).contains(seconds), let position = capabilities.position,
                  let event = propertyEvent(kAESetData, code: position.code, address: address) else { return nil }
            event.setParam(position.integer ? NSAppleEventDescriptor(int32: Int32(seconds.rounded()))
                           : NSAppleEventDescriptor(double: seconds), forKeyword: keyAEData)
            return event
        }
        guard let code = capabilities.event(for: command, isPlaying: playback.isPlaying) else { return nil }
        return NSAppleEventDescriptor(eventClass: code.eventClass, eventID: code.eventID, targetDescriptor: address,
                                      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    /// Reads the player's shuffle switch with nil, or sets it. Like seeking,
    /// only the property the player's dictionary declares is addressed.
    static func shuffleEvent(_ enabled: Bool?, capabilities: NotchMusicAutomationCapabilities,
                             pid: Int32) -> NSAppleEventDescriptor? {
        guard pid > 0, let shuffle = capabilities.shuffle,
              let event = propertyEvent(enabled == nil ? kAEGetData : kAESetData, code: shuffle,
                                        address: NSAppleEventDescriptor(processIdentifier: pid)) else { return nil }
        if let enabled { event.setParam(NSAppleEventDescriptor(boolean: enabled), forKeyword: keyAEData) }
        return event
    }

    static func shuffleAllowedEvent(capabilities: NotchMusicAutomationCapabilities, pid: Int32) -> NSAppleEventDescriptor? {
        guard pid > 0, let allowed = capabilities.shuffleAllowed else { return nil }
        return propertyEvent(kAEGetData, code: allowed, address: NSAppleEventDescriptor(processIdentifier: pid))
    }

    /// Only a Boolean answer is a state; anything else leaves it unknown.
    static func shuffleState(in reply: NSAppleEventDescriptor) -> Bool? {
        guard let value = reply.paramDescriptor(forKeyword: keyDirectObject),
              [typeTrue, typeFalse, typeBoolean].contains(value.descriptorType) else { return nil }
        return value.booleanValue
    }

    /// Nil when the player cannot be asked or does not answer with a state.
    static func shuffle(of availability: Availability) -> Bool? {
        read(shuffleEvent(nil, capabilities: availability.capabilities, pid: availability.target.pid), from: availability)
    }

    /// False only when the player says the songs playing cannot be shuffled,
    /// as some do for a radio. A player that does not say, or cannot be
    /// asked before consent, keeps the button that asks for it.
    static func shuffleAllowed(by availability: Availability) -> Bool {
        guard availability.capabilities.shuffleAllowed != nil else { return true }
        return read(shuffleAllowedEvent(capabilities: availability.capabilities, pid: availability.target.pid),
                    from: availability) != false
    }

    private static func read(_ event: NSAppleEventDescriptor?, from availability: Availability) -> Bool? {
        guard availability.target.isCurrent, access(to: availability.target) == .granted, let event,
              let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 1),
              (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0 else { return nil }
        return shuffleState(in: reply)
    }

    static func setShuffle(_ enabled: Bool, availability: Availability) -> Bool {
        guard availability.target.isCurrent, access(to: availability.target) == .granted,
              let event = shuffleEvent(enabled, capabilities: availability.capabilities, pid: availability.target.pid),
              let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 1) else { return false }
        return (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0
    }

    /// Gets or sets one property of the application itself.
    private static func propertyEvent(_ eventID: AEEventID, code: UInt32,
                                      address: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let specifier = NSAppleEventDescriptor.record()
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: typeProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code), forKeyword: AEKeyword(keyAEKeyData))
        specifier.setDescriptor(NSAppleEventDescriptor.null(), forKeyword: AEKeyword(keyAEContainer))
        guard let property = specifier.coerce(toDescriptorType: typeObjectSpecifier) else { return nil }
        let event = NSAppleEventDescriptor(eventClass: kAECoreSuite, eventID: eventID, targetDescriptor: address,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(property, forKeyword: keyDirectObject)
        return event
    }

    static func send(_ command: NotchPlaybackCommand, playback: NotchPlayback, availability: Availability,
                     cancellation: DispatchWorkItem, validatedAt: TimeInterval) -> Bool {
        guard !cancellation.isCancelled, availability.target.isCurrent,
              access(to: availability.target) == .granted,
              let event = event(command, playback: playback, capabilities: availability.capabilities, pid: availability.target.pid),
              !cancellation.isCancelled, availability.target.isCurrent,
              ProcessInfo.processInfo.systemUptime - validatedAt < 0.5 else { return false }
        // A timeout may occur after delivery. Never retry a playback action.
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 1) else { return false }
        return (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0
    }

    private static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi",
    ]

    private static let knownScriptablePlayers: [String] = [
        "com.spotify.client",
        "com.apple.Music",
        "org.videolan.vlc",
        "com.coppertino.Vox",
        "com.swinsian.Swinsian",
    ]

    enum FocusAutomationResult: Equatable {
        case succeeded
        case failed
        case browserJSDisabled(bundleID: String, name: String)
    }

    struct FocusTargetInfo: Equatable, Identifiable {
        let bundleID: String
        let name: String
        let access: Access
        var id: String { bundleID }
    }

    private static func focusTarget(for selection: NotchPlaybackSource.Selection) -> Target? {
        guard selection.isValid,
              let app = NSRunningApplication(processIdentifier: selection.pid), !app.isTerminated,
              let bundle = app.bundleIdentifier ?? app.bundleURL.flatMap({ Bundle(url: $0)?.bundleIdentifier }),
              bundle == selection.bundleIdentifier,
              let url = app.bundleURL else { return nil }
        return Target(pid: app.processIdentifier, bundleIdentifier: bundle, bundleURL: url, launched: app.launchDate)
    }

    static func parentChromiumBrowserBundleID(for bundleID: String) -> String? {
        guard let marker = bundleID.range(of: ".app.") else { return nil }
        let parent = String(bundleID[..<marker.lowerBound])
        return chromiumBrowsers.contains(parent) ? parent : nil
    }

    private static func isSupportedBrowser(_ bundleID: String) -> Bool {
        bundleID == "com.apple.Safari" || chromiumBrowsers.contains(bundleID)
    }

    private static func candidateFocusBundleIDs() -> [String] {
        knownScriptablePlayers + Array(chromiumBrowsers).sorted() + ["com.apple.Safari"]
    }

    private static func isFocusScriptable(bundleID: String, url: URL) -> Bool {
        if isSupportedBrowser(bundleID) { return true }
        guard let capabilities = NotchMusicAutomationCapabilities.load(bundleURL: url) else { return false }
        return capabilities.commands["pause"] != nil && capabilities.commands["play"] != nil
    }

    static func scriptableBrowserBundleID(for selection: NotchPlaybackSource.Selection) -> String? {
        let bundleID = selection.bundleIdentifier
        if isSupportedBrowser(bundleID) { return bundleID }
        if let parent = parentChromiumBrowserBundleID(for: bundleID) { return parent }
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") {
            let resolve = unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
            let ownerPID = resolve(selection.pid)
            if ownerPID > 0, ownerPID != selection.pid,
               let ownerBundle = NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier,
               isSupportedBrowser(ownerBundle) {
                return ownerBundle
            }
        }
        return nil
    }

    /// A browser's tabs and web apps share one mixer row and one script target,
    /// so quieting one of them would also stop the one that just took focus.
    static func sharesBrowser(_ first: NotchPlaybackSource.Selection,
                              _ second: NotchPlaybackSource.Selection) -> Bool {
        guard let browser = scriptableBrowserBundleID(for: first) else { return false }
        return browser == scriptableBrowserBundleID(for: second)
    }

    /// Lists running players and browsers that support direct Apple Event
    /// control, resolving Chromium PWAs to their parent browser bundle ID.
    static func knownAudioFocusTargets(from sources: [NotchPlaybackSource]) -> [FocusTargetInfo] {
        var bundleIDs: [String] = []
        var seen = Set<String>()
        func add(_ id: String) {
            if seen.insert(id).inserted { bundleIDs.append(id) }
        }
        for source in sources {
            add(scriptableBrowserBundleID(for: source.selection) ?? source.bundleIdentifier)
        }
        for id in candidateFocusBundleIDs() {
            add(id)
        }
        var results: [FocusTargetInfo] = []
        for id in bundleIDs {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first,
                  !app.isTerminated, let url = app.bundleURL,
                  isFocusScriptable(bundleID: id, url: url) else { continue }
            let target = Target(pid: app.processIdentifier, bundleIdentifier: id, bundleURL: url, launched: app.launchDate)
            results.append(FocusTargetInfo(bundleID: id, name: app.localizedName ?? id, access: access(to: target)))
        }
        return results
    }

    /// Lists supported players and browsers installed on this Mac that are not
    /// currently running. macOS returns `procNotFound` (-600) for Automation
    /// checks on non-running apps, so they are shown as open-to-configure.
    static func installedUnlaunchedAudioFocusTargets() -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        for id in candidateFocusBundleIDs() {
            guard seen.insert(id).inserted,
                  NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  isFocusScriptable(bundleID: id, url: url) else { continue }
            let display = FileManager.default.displayName(atPath: url.path)
            names.append((display as NSString).deletingPathExtension)
        }
        return names
    }

    static func requestAllPendingFocusAutomation(from sources: [NotchPlaybackSource]) {
        for info in knownAudioFocusTargets(from: sources) where info.access == .consent {
            AppleScriptRunner.consentToAutomate(bundleID: info.bundleID)
        }
    }

    /// Sends an explicit PID-targeted `pause` or `play` Apple Event (never a
    /// toggle, never redirected to the global Now Playing player). Falls back
    /// to browser tab JavaScript only when Automation is already granted.
    static func sendFocus(pause: Bool, to selection: NotchPlaybackSource.Selection) -> FocusAutomationResult {
        let key = pause ? "pause" : "play"
        if let target = focusTarget(for: selection),
           let capabilities = NotchMusicAutomationCapabilities.load(bundleURL: target.bundleURL),
           let code = capabilities.commands[key],
           target.isCurrent, access(to: target) == .granted {
            let address = NSAppleEventDescriptor(processIdentifier: target.pid)
            let event = NSAppleEventDescriptor(eventClass: code.eventClass, eventID: code.eventID,
                                               targetDescriptor: address,
                                               returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
            guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 1) else {
                return .failed
            }
            return (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0 ? .succeeded : .failed
        }
        guard let browserID = scriptableBrowserBundleID(for: selection),
              let browserApp = NSRunningApplication.runningApplications(withBundleIdentifier: browserID).first,
              !browserApp.isTerminated, let url = browserApp.bundleURL else { return .failed }
        let browserTarget = Target(pid: browserApp.processIdentifier, bundleIdentifier: browserID,
                                   bundleURL: url, launched: browserApp.launchDate)
        guard access(to: browserTarget) == .granted else { return .failed }
        return sendBrowserJSFocus(pause: pause, bundleID: browserID, name: browserApp.localizedName ?? browserID)
    }

    static func browserJSFocusResult(
        errorNumber: Int?,
        errorMessage: String,
        bundleID: String,
        name: String
    ) -> FocusAutomationResult {
        if errorNumber == 12 || errorNumber == 8 || errorMessage.localizedCaseInsensitiveContains("JavaScript") {
            return .browserJSDisabled(bundleID: bundleID, name: name)
        }
        return .failed
    }

    /// Runs pause/resume across all tabs in the browser rather than matching a
    /// single tab title, since sites often decorate `document.title` (e.g. YouTube).
    private static func sendBrowserJSFocus(pause: Bool, bundleID: String, name: String) -> FocusAutomationResult {
        let js: String
        if pause {
            js = "(() => { let n = 0; for (const m of document.querySelectorAll('video,audio')) { if (!m.paused && !m.ended) { m.pause(); m.dataset.vorssaintFocusPaused = '1'; n++; } else { delete m.dataset.vorssaintFocusPaused; } } return n > 0 ? '1' : '0'; })()"
        } else {
            js = "(() => { let n = 0; for (const m of document.querySelectorAll('video,audio')) { if (m.dataset.vorssaintFocusPaused === '1') { delete m.dataset.vorssaintFocusPaused; if (m.paused) { m.play().catch(()=>{}); n++; } } } return n > 0 ? '1' : '0'; })()"
        }
        let escaped = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let executeLine = bundleID == "com.apple.Safari"
            ? "set r to do JavaScript \"\(escaped)\" in t"
            : "set r to execute t javascript \"\(escaped)\""
        let source = """
        with timeout of 1 second
          tell application id "\(bundleID)"
            set changed to false
            repeat with w in windows
              repeat with t in tabs of w
                try
                  \(executeLine)
                  if r is "1" then set changed to true
                on error errMsg number errNum
                  -- Blocked for every tab, or (-1712) a browser that stopped answering.
                  if errNum is 12 or errNum is 8 or errNum is -1712 or errMsg contains "JavaScript" then error errMsg number errNum
                end try
              end repeat
            end repeat
            return changed
          end tell
        end timeout
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return .failed }
        let result = script.executeAndReturnError(&error)
        if let error {
            return browserJSFocusResult(
                errorNumber: error[NSAppleScript.errorNumber] as? Int,
                errorMessage: (error[NSAppleScript.errorMessage] as? String) ?? "",
                bundleID: bundleID,
                name: name
            )
        }
        return result.booleanValue ? .succeeded : .failed
    }
}

extension NotchMusicAutomation.Target {
    init(pid: Int32, bundleIdentifier: String, bundleURL: URL, launched: Date?) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.bundleURL = bundleURL
        self.launched = launched
    }
}
