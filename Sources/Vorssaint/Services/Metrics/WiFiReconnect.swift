// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreWLAN
import Foundation

/// Turns one Wi-Fi interface off and back on, so macOS joins its network again
/// and shows the venue's login page if the network asks for one. This is the
/// same radio switch the Command Bar's Wi-Fi row uses, and it needs no extra
/// permission.
///
/// The radio is only ever off for a couple of seconds, but quitting the app in
/// those seconds must not leave it off. A note of what the app switched off is
/// kept; quitting turns the radio back on, and if the app was killed instead,
/// the next launch does, provided the note is recent (see `repairInterruptedCycle`).
/// One lock covers the note, the switch-off and the quit handler, so a quit cannot
/// fall between writing the note and switching the radio off.
enum WiFiReconnect {
    /// How long the radio stays off. Shorter and the system may treat the two
    /// switches as one.
    private static let offDuration: TimeInterval = 2

    /// The note: not a preference, but the record of a state the app must undo.
    private static let pendingKey = "wifiReconnectInterfaceLeftOff"

    private static let lock = NSLock()
    private static var offInterfaceName: String?
    private static var offSince: Date?
    private static var terminating = false
    private static var terminationObserver: NSObjectProtocol?

    /// Runs on a background queue: every call crosses to the Wi-Fi daemon.
    /// `completion` arrives on the main queue with whether the radio was cycled;
    /// it is false for an interface that is not Wi-Fi (the portal was reached
    /// over Ethernet, say), one that is already off, or when the app is quitting;
    /// nothing is touched then, so a radio the user switched off stays off.
    static func cycle(interfaceName: String?, completion: @escaping (Bool) -> Void) {
        // Before anything is queued: a quit that arrives while the worker is still
        // starting must already find the handler in place.
        installTerminationObserver()
        DispatchQueue.global(qos: .userInitiated).async {
            let done = { (cycled: Bool) in DispatchQueue.main.async { completion(cycled) } }
            guard let interfaceName, let interface = CWWiFiClient.shared().interface(withName: interfaceName),
                  interface.powerOn() else { return done(false) }
            guard switchOff(interface, named: interfaceName) else { return done(false) }
            Thread.sleep(forTimeInterval: offDuration)
            done(switchBackOn(interface))
        }
    }

    /// Call once at launch: if the app was killed while it had the radio off,
    /// turn it back on. Only a note that is recent and names a radio that is off
    /// right now is acted on; anything else is dropped without touching the radio,
    /// because by then the state is the user's. A radio that cannot be switched
    /// on keeps its note, for the next launch.
    static func repairInterruptedCycle() {
        installTerminationObserver()
        let note = UserDefaults.standard.string(forKey: pendingKey)
        guard note != nil else { return }
        guard let name = CaptivePortalAlertSupport.interface(fromMarker: note, now: Date()) else {
            UserDefaults.standard.removeObject(forKey: pendingKey)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            lock.lock(); defer { lock.unlock() }
            // Looked at again now: the Mac may have slept since the check above.
            guard CaptivePortalAlertSupport.interface(
                    fromMarker: UserDefaults.standard.string(forKey: pendingKey), now: Date()) == name else {
                UserDefaults.standard.removeObject(forKey: pendingKey)
                return
            }
            guard let interface = CWWiFiClient.shared().interface(withName: name), !interface.powerOn() else {
                UserDefaults.standard.removeObject(forKey: pendingKey)
                return
            }
            if (try? interface.setPower(true)) != nil {
                UserDefaults.standard.removeObject(forKey: pendingKey)
            }
        }
    }

    // MARK: Switching

    private static func switchOff(_ interface: CWInterface, named name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !terminating else { return false }
        offInterfaceName = name
        offSince = Date()
        UserDefaults.standard.set(CaptivePortalAlertSupport.marker(interface: name, at: Date()), forKey: pendingKey)
        do {
            try interface.setPower(false)
            return true
        } catch {
            forget()
            return false
        }
    }

    private static func switchBackOn(_ interface: CWInterface) -> Bool {
        lock.lock(); defer { lock.unlock() }
        for _ in 0..<2 where (try? interface.setPower(true)) != nil {
            forget()
            return true
        }
        return false   // the note stays: quitting or the next launch tries again
    }

    private static func forget() {
        offInterfaceName = nil
        offSince = nil
        UserDefaults.standard.removeObject(forKey: pendingKey)
    }

    // MARK: Quitting

    private static func installTerminationObserver() {
        lock.lock(); defer { lock.unlock() }
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in restoreOnTermination() }
    }

    /// Runs as the app quits and waits for the radio: there is no later. After
    /// it no cycle may switch the radio off again. It goes by what the app holds
    /// in memory, not by the stored note: a full uninstall removes the preferences
    /// just before quitting. The same rules apply as for the launch repair: a
    /// switch-off that is not recent, or a radio that is on, is not the app's to touch.
    private static func restoreOnTermination() {
        lock.lock(); defer { lock.unlock() }
        terminating = true
        guard let name = offInterfaceName, let since = offSince else { return }
        guard Date().timeIntervalSince(since) <= CaptivePortalAlertSupport.markerLifetime,
              let interface = CWWiFiClient.shared().interface(withName: name), !interface.powerOn() else {
            forget()
            return
        }
        if (try? interface.setPower(true)) != nil { forget() }
    }
}
