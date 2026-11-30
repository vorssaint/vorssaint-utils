// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Moves macOS' volume banner off the screen while the island shows the same
/// level. Runs alongside the island's volume keys, which keep the banner away
/// only for the presses they take.
final class NotchVolumeBannerGuard {
    private var observer: AXObserver?
    private var pid: pid_t?
    /// Kept past detach so banners already hidden can still be put back.
    private var access: NotchNativeNotificationAccess?
    private var running = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
    private var islandWatch: AnyCancellable?
    /// Questions to the menu bar can wait a tenth of a second for its
    /// answer, so they stay off the main thread.
    private let queue = DispatchQueue(label: "com.vorssaint.notch-volume-banner", qos: .userInteractive)
    /// Banners this guard moved, where macOS had placed each and the display
    /// that showed it. A banner per display at most, so only the latest few
    /// are kept.
    private var hidden: [(window: AXUIElement, place: Place)] = []
    private typealias Place = (origin: CGPoint, display: CGRect)
    /// A new window is announced already named. Its earlier creation
    /// notice would only cost a read.
    private let notifications = [kAXWindowCreatedNotification, kAXWindowMovedNotification]

    func start() {
        guard AXIsProcessTrusted() else { stop(); return }
        running = true
        if workspaceObservers.isEmpty {
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] _ in self?.attach()
                })
            }
        }
        if screenObserver == nil {
            // A display coming or going moves what the guard holds: a banner
            // parked beside the old displays can land on a new one, and one
            // put back while the list was changing may have had nowhere to go.
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                switch NotchService.shared.volumeBanner {
                case .shown: self?.scan()
                case .covered: self?.restoreHidden()
                case .quiet: break
                }
            }
        }
        if islandWatch == nil {
            // A banner already up leaves once the notice shows. Once
            // something covers the island the banners come back, and a
            // notice that simply ends leaves its banner to expire.
            // Published values arrive before they land, so the island is
            // read a turn later.
            islandWatch = NotchService.shared.volumeNoticeChanges
                .receive(on: DispatchQueue.main)
                .map { _ in NotchService.shared.volumeBanner }
                .removeDuplicates()
                .sink { [weak self] state in
                    switch state {
                    case .shown: self?.scan()
                    case .covered: self?.restoreHidden()
                    case .quiet: break
                    }
                }
        }
        attach()
    }

    /// Puts back what it moved without waiting. On quit that may not finish,
    /// which is fine: the menu bar places each new banner in view itself.
    func stop() {
        running = false
        islandWatch = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        screenObserver.map(NotificationCenter.default.removeObserver)
        screenObserver = nil
        detach()
        restoreHidden()
    }

    /// A banner that could not be put back, because it or the displays could
    /// not be read or the menu bar refused the move while the display list
    /// was changing, stays held. It is tried again a moment later, a few
    /// times while the island stays covered, and at the next display change
    /// or cover after that.
    private func restoreHidden(attempt: Int = 0) {
        let banners = hidden
        hidden.removeAll()
        guard !banners.isEmpty, let access else { return }
        queue.async { [weak self] in
            let waiting = banners.filter { !Self.restore($0.window, to: $0.place, using: access) }
            guard !waiting.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                let held = waiting.filter { banner in !self.hidden.contains { CFEqual($0.window, banner.window) } }
                self.hidden = Array((held + self.hidden).suffix(8))
                guard attempt < Self.retries else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                    guard let self, self.running, NotchService.shared.volumeBanner == .covered else { return }
                    self.restoreHidden(attempt: attempt + 1)
                }
            }
        }
    }

    /// A banner lasts about two seconds, so a few quick tries cover it.
    private static let retries = 4
    private static let retryDelay: TimeInterval = 0.25

    private func attach() {
        guard running else { return }
        // Other apps launching or quitting leave a live menu bar as it was.
        if observer != nil, let pid, let host = NSRunningApplication(processIdentifier: pid),
           !host.isTerminated, host.bundleIdentifier == NotchVolumeBannerSupport.host { return }
        let nextPID = NSRunningApplication.runningApplications(withBundleIdentifier: NotchVolumeBannerSupport.host)
            .first?.processIdentifier
        guard nextPID != pid || observer == nil else { return }
        detach()
        guard let nextPID else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, _, context in
            guard let context else { return }
            Unmanaged<NotchVolumeBannerGuard>.fromOpaque(context).takeUnretainedValue().noticed(element)
        }
        guard AXObserverCreate(nextPID, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(nextPID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var attached = false
        for name in notifications {
            if AXObserverAddNotification(created, app, name as CFString, context) == .success { attached = true }
        }
        guard attached else { return }
        pid = nextPID
        access = NotchNativeNotificationAccess(pid: nextPID)
        observer = created
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        // A banner raised just before the guard started leaves as well.
        scan()
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        pid = nil
    }

    private func scan() {
        guard running, let access else { return }
        queue.async { [weak self] in
            let windows = (try? access.windows()) ?? []
            DispatchQueue.main.async { windows.forEach { self?.noticed($0) } }
        }
    }

    /// Decides without asking the menu bar, so an island showing no volume
    /// costs no call. The first frame of the fade-in still shows, since the
    /// menu bar takes a move only after it.
    private func noticed(_ element: AXUIElement) {
        guard running, let access, NotchService.shared.volumeBanner == .shown else { return }
        let queue = self.queue
        queue.async { [weak self] in
            guard let place = Self.hide(element, using: access) else { return }
            DispatchQueue.main.async {
                // Decided again as it lands: the guard may have stopped, or
                // the island stopped showing volume, while the move ran.
                guard let self, self.running, NotchService.shared.volumeBanner == .shown else {
                    queue.async { [weak self] in
                        guard !Self.restore(element, to: place, using: access) else { return }
                        DispatchQueue.main.async { self?.hold(element, at: place) }
                    }
                    return
                }
                self.hold(element, at: place)
            }
        }
    }

    /// Hidden again after a display change, a banner keeps the place macOS
    /// gave it, not the one the guard parked it in.
    private func hold(_ element: AXUIElement, at place: Place) {
        guard running else { return }
        let held = hidden.first { CFEqual($0.window, element) }?.place
        hidden.removeAll { CFEqual($0.window, element) }
        hidden.append((element, held ?? place))
        hidden = Array(hidden.suffix(8))
    }

    /// Where macOS had placed the banner and the display that showed it, once
    /// it is out of sight.
    private static func hide(_ element: AXUIElement, using access: NotchNativeNotificationAccess) -> Place? {
        AXUIElementSetMessagingTimeout(element, 0.1)
        let window = read(element)
        let screens = screens()
        guard window.identifier == NotchVolumeBannerSupport.identifier, window.role == kAXWindowRole,
              let frame = window.frame,
              let display = NotchVolumeBannerSupport.display(for: frame, screens: screens),
              let away = NotchVolumeBannerSupport.hiddenOrigin(for: frame, screens: screens),
              access.move(element, to: away) else { return nil }
        return (frame.origin, display)
    }

    /// A banner still on its way out comes back, so a change the island
    /// cannot show is not left without feedback. A banner whose display was
    /// unplugged while it was hidden comes back on the main display. False
    /// while it may still be out of sight: it could not be read, no display
    /// could be read to put it on, or the move did not take.
    private static func restore(_ window: AXUIElement, to place: Place, using access: NotchNativeNotificationAccess) -> Bool {
        AXUIElementSetMessagingTimeout(window, 0.1)
        let screens = screens()
        guard !screens.isEmpty else { return false }
        let banner = read(window)
        // Only a banner macOS says is gone is let go. One that cannot be read
        // in time, as while the displays change, is tried again.
        guard let frame = banner.frame else { return banner.gone }
        guard NotchVolumeBannerSupport.isOffScreen(frame, screens: screens) else { return true }
        guard let origin = NotchVolumeBannerSupport.restoredOrigin(size: frame.size, origin: place.origin,
                                                                   display: place.display, screens: screens)
        else { return false }
        return access.move(window, to: origin)
    }

    /// The bounds of every active display, the main display first.
    private static func screens() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        let main = CGMainDisplayID()
        let active = displays.prefix(Int(count))
        return (active.filter { $0 == main } + active.filter { $0 != main }).map(CGDisplayBounds)
    }

    /// One round trip for everything the guard needs. A value the window
    /// cannot give comes back as an error in its place and reads as nil. The
    /// frame is in global coordinates with the origin at the top left, like
    /// the display bounds. `gone` is true only when macOS says the window no
    /// longer exists; a slow or busy menu bar reads as nil without it.
    private static func read(_ element: AXUIElement) -> (identifier: String?, role: String?, frame: CGRect?, gone: Bool) {
        let names = [kAXIdentifierAttribute, kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var result: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0),
                                                            &result)
        guard status == .success, let values = result as? [CFTypeRef], values.count == 4 else {
            return (nil, nil, nil, status == .invalidUIElement)
        }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        let placed = CFGetTypeID(values[2]) == AXValueGetTypeID() && CFGetTypeID(values[3]) == AXValueGetTypeID()
            && AXValueGetValue(unsafeBitCast(values[2], to: AXValue.self), .cgPoint, &origin)
            && AXValueGetValue(unsafeBitCast(values[3], to: AXValue.self), .cgSize, &extent)
        return (values[0] as? String, values[1] as? String, placed ? CGRect(origin: origin, size: extent) : nil,
                !placed && isMissing(values[2]))
    }

    /// An error returned in a value's place that says the window is gone.
    private static func isMissing(_ value: CFTypeRef) -> Bool {
        var error = AXError.success
        return CFGetTypeID(value) == AXValueGetTypeID()
            && AXValueGetType(unsafeBitCast(value, to: AXValue.self)) == .axError
            && AXValueGetValue(unsafeBitCast(value, to: AXValue.self), .axError, &error)
            && error == .invalidUIElement
    }
}
