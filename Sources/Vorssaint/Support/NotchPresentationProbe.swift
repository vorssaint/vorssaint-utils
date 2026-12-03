// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if VORSSAINT_DEVELOPMENT
import AppKit
import SwiftUI
import QuartzCore

/// Exercises the production window host without touching user preferences, files,
/// clipboard, keyboard input or hardware controls. Tests keep the window
/// invisible; the separate, explicitly requested notice preview is visible.
enum NotchPresentationProbe {
    /// Exercise the production backdrop, including its native glass rendering,
    /// without changing the app's preferences or making the test windows visible.
    private static func surface(_ presentation: NotchBackdropPresentation) -> AnyView {
        AnyView(NotchSurfaceBackground(presentation: presentation, glass: CommandLine.arguments.contains("--glass"))
            .environment(\.colorScheme, .dark))
    }

    /// The floating buttons take the same glass choice as `surface`. The suite
    /// is only registered, so nothing is written to disk.
    private static let glassDefaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: "com.vorssaint.tests.notch-presentation")!
        defaults.register(defaults: [DefaultsKey.notchLiquidGlassEnabled: CommandLine.arguments.contains("--glass")])
        return defaults
    }()

    /// Reduce Transparency and Increase Contrast keep the buttons solid.
    private static var quickAccessGlass: Bool {
        guard #available(macOS 26, *) else { return false }
        let workspace = NSWorkspace.shared
        return CommandLine.arguments.contains("--glass") && !workspace.accessibilityDisplayShouldReduceTransparency
            && !workspace.accessibilityDisplayShouldIncreaseContrast
    }

    private static func quickAccess(_ motion: NotchQuickAccessMotion, _ backdrop: NotchBackdropPresentation) -> AnyView {
        AnyView(NotchQuickAccessView(service: .shared, motion: motion, backdrop: backdrop).defaultAppStorage(glassDefaults))
    }

    /// The glass gradient must follow the visible lip, not the larger reserved
    /// canvas, and content transitions must never cover or fade the backdrop.
    private static func checkBackdrop(_ host: NotchWindowHost, failures: inout [String]) {
        host.synchronizeBackdropProbe()
        let background = host.backdropProbeFrame
        if !host.backdropProbeFollowsSilhouette {
            failures.append("backdrop contour differs from the animated silhouette")
        }
        let visible = host.visibleFrame.size
        // A floating capsule's contour lies inside the surface it was drawn for.
        let drawn = host.silhouetteProbeFloatingGap.map {
            NotchLayout.capsuleBody(in: CGRect(origin: .zero, size: visible), gap: $0)
        } ?? CGRect(origin: .zero, size: visible)
        if abs(background.width - drawn.width) > 2 || abs(background.height - drawn.height) > 2
            || abs(background.minY - drawn.minY) > 0.5 {
            failures.append("backdrop detached from the animated silhouette: \(background), visible \(visible)")
        }
        if !host.backdropProbeIndependent {
            failures.append("content transition obscured the backdrop")
        }
    }

    /// Check the shoulder in the path's own bounds. A fixed x of 12 sits
    /// inside the bottom curve of a 24 pt simulated notch, falsely reporting
    /// an inversion, though it sits outside a taller physical notch's curve.
    private static func hangingSilhouetteIsUpright(_ path: CGPath) -> Bool {
        let box = path.boundingBoxOfPath
        guard !box.isNull, box.width > 0, box.height > 2 else { return false }
        let x = box.minX + NotchLayout.shoulder(height: box.height)
        return path.contains(CGPoint(x: x, y: box.minY + 1))
            && !path.contains(CGPoint(x: x, y: box.maxY - 1))
    }

    /// Native host contracts run with transparent panels. A second geometry
    /// exercises relocation even on one display; only a physical second display
    /// can establish that the handoff looks continuous on both screens.
    private static func checkRelocation(screen: NSScreen) -> [String] {
        var failures: [String] = []
        let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: 32, cameraWidth: 210)
        let destination = NSScreen.screens.first { $0.frame != screen.frame }?.frame
            ?? screen.frame.offsetBy(dx: screen.frame.width, dy: 0)
        let away = NotchGeometry(screen: destination, safeAreaTop: 0, cameraWidth: 0, silhouette: .capsule,
                                 horizontalPosition: 75)
        func advance(_ seconds: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(seconds))
        }
        for ignored in [false, true] {
            let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.expanded,
                                      quickAccess: { _, _ in AnyView(Color.clear) })
            host.panel.alphaValue = 0
            host.setMouseEventsIgnored(ignored)
            host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: .initial)
            host.panel.orderFrontRegardless()

            if !host.orderOutForRelocation() || host.panel.isVisible || !host.canRelocateOnScreen()
                || !host.orderOutForRelocation() {
                failures.append("a repeated display move lost its pending native arrival")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: .initial)
            host.orderFrontForRelocation()
            if !host.panel.isVisible || host.panel.ignoresMouseEvents != ignored || host.panel.alphaValue != 0
                || host.panel.holdsWave || host.contentProbeOpacity != 1 {
                failures.append("relocation changed the panel's mouse policy, opacity or content")
            }

            // Hiding and reopening before the queued arrival must still show
            // the island, at the same requested size and with the saved policy.
            _ = host.orderOutForRelocation()
            host.hide(animated: true)
            if host.panel.isVisible || !host.panel.ignoresMouseEvents || host.targetSize.height != 0
                || host.quickAccessProbeInteractive || host.panel.holdsWave {
                failures.append("hiding during relocation did not finish the ordinary hide lifecycle")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: .initial)
            host.orderFrontForRelocation()
            if !host.panel.isVisible || host.panel.ignoresMouseEvents != ignored || host.panel.alphaValue != 0
                || host.contentProbeOpacity != 1 || !host.quickAccessProbeInteractive {
                failures.append("reopening during relocation lost input, content or floating controls")
            }

            _ = host.orderOutForRelocation()
            host.setMouseEventsIgnored(!ignored)
            host.hide(animated: false)
            host.present(size: geometry.expanded, geometry: geometry, animated: false)
            host.orderFrontForRelocation()
            if host.panel.ignoresMouseEvents != !ignored {
                failures.append("hiding a relocation lost a mouse policy changed during the move")
            }
            _ = host.orderOutForRelocation()
            host.hide(animated: false)
            host.setMouseEventsIgnored(ignored)
            host.orderFrontForRelocation()
            if host.panel.isVisible || host.panel.holdsWave {
                failures.append("a cancelled arrival revealed a hidden island")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: false)
            host.panel.orderFrontRegardless()
            if host.panel.ignoresMouseEvents != ignored || host.contentProbeOpacity != 1 {
                failures.append("reopening after a cancelled arrival lost the updated mouse policy or content")
            }

            _ = host.orderOutForRelocation()
            host.probeOnNextLayout { host.hide(animated: false) }
            host.orderFrontForRelocation()
            if host.panel.isVisible || host.panel.holdsWave || host.canRelocateOnScreen() {
                failures.append("a hide during arrival layout failed to cancel the native reveal")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: false)
            host.panel.orderFrontRegardless()
            _ = host.orderOutForRelocation()
            host.probeOnNextLayout {
                _ = host.orderOutForRelocation()
                host.present(size: away.expanded, geometry: away, animated: false)
            }
            host.orderFrontForRelocation()
            if host.panel.isVisible || !host.canRelocateOnScreen() {
                failures.append("arrival layout let an older move reveal a newer destination")
            }
            host.orderFrontForRelocation()

            // A screen change during a live shape/content animation settles on
            // the destination and releases the waiters exactly once.
            host.present(size: geometry.collapsed, geometry: geometry, animated: false)
            host.present(size: geometry.expanded, geometry: geometry, animated: true,
                         transitionContent: .reveal, quickAccess: .initial)
            var settled = 0
            host.whenSettled { settled += 1 }
            advance(0.06)
            _ = host.orderOutForRelocation()
            host.present(size: away.expanded, geometry: away, animated: true, quickAccess: .initial)
            advance(0.04)
            if host.panel.isVisible || settled != 1 || host.contentProbeOpacity != 1 {
                failures.append("a screen change during animation revealed early or retained its old transition")
            }
            host.orderFrontForRelocation()
            if !host.panel.isVisible || abs(host.panel.frame.maxY - destination.maxY) > 0.5
                || host.panel.ignoresMouseEvents != ignored || host.panel.alphaValue != 0 {
                failures.append("an animated island failed to arrive with its geometry and interaction intact")
            }
            let arrived = away.frame(for: away.expanded, gutter: NotchQuickAccessLayout.gutter)
            if abs(host.visibleFrame.midX - arrived.midX) > 0.5 {
                failures.append("the destination island lost its horizontal position during relocation")
            }
            _ = host.orderOutForRelocation()
            host.close()
            host.orderFrontForRelocation()
            if host.panel.isVisible || host.panel.holdsWave || host.canRelocateOnScreen() {
                failures.append("a late arrival revived a closed native host")
            }
        }
        return failures
    }

    private static func checkHorizontalPlacement(screen: NSScreen) -> [String] {
        var failures: [String] = []
        for side in [-1.0, 1.0] {
            let wings = NotchNoticeWings(leading: side < 0 ? 160 : 40, trailing: side < 0 ? 40 : 160)
            let nearEdge = NotchGeometry(screen: screen.frame, safeAreaTop: 0, cameraWidth: 0,
                                         horizontalPosition: side * 99)
            let size = nearEdge.noticeSize(wings: wings)
            var shifted = nearEdge
            shifted.surfaceShift = shifted.noticeShift(wings)
            let host = NotchWindowHost(content: AnyView(Color.clear), geometry: shifted, size: size)
            defer { host.close() }
            host.panel.alphaValue = 0
            host.panel.ignoresMouseEvents = true
            host.panel.orderFrontRegardless()
            let initialFrame = host.panel.frame
            shifted = NotchGeometry(screen: screen.frame, safeAreaTop: 0, cameraWidth: 0,
                                    horizontalPosition: side * 100)
            shifted.surfaceShift = shifted.noticeShift(wings)
            host.present(size: size, geometry: shifted, animated: false)
            if host.panel.frame != initialFrame || abs(host.contentProbeCenterX + shifted.surfaceShift - initialFrame.midX) > 0.5 {
                failures.append("moving an edge-clamped notice left its content at the old anchor (\(side))")
            }
            let visibleEdge = side < 0 ? host.visibleFrame.minX : host.visibleFrame.maxX
            let displayEdge = side < 0 ? screen.frame.minX : screen.frame.maxX
            if abs(visibleEdge - displayEdge) > 0.5 {
                failures.append("an outward notice stopped before the display edge (\(side))")
            }
            let outwardWing = CGPoint(x: side < 0 ? initialFrame.minX + 20 : initialFrame.maxX - 20, y: initialFrame.midY)
            let outside = CGPoint(x: side < 0 ? initialFrame.minX - 1 : initialFrame.maxX + 1, y: initialFrame.midY)
            if !host.containsSurface(outwardWing) || !host.containsDestination(outwardWing) || !host.containsHover(outwardWing)
                || host.containsSurface(outside) || host.containsDestination(outside) || host.containsHover(outside) {
                failures.append("the outer wing of an edge-clamped notice disagrees with its click or hover area (\(side))")
            }

            let inward = NotchNoticeWings(leading: wings.trailing, trailing: wings.leading)
            shifted.surfaceShift = shifted.noticeShift(inward)
            host.present(size: size, geometry: shifted, animated: false)
            let frame = shifted.frame(for: size)
            let wing = CGPoint(x: side < 0 ? frame.maxX - 20 : frame.minX + 20, y: frame.midY)
            if !host.containsHover(wing) || !host.containsDestination(wing) || nearEdge.contains(wing, in: size) {
                failures.append("an inward notice lost hover or clicks on its longer wing (\(side))")
            }
        }
        for shape: NotchSilhouette in [.notch, .capsule] {
            for position in [-100.0, -50.0, 50.0, 100.0] {
                let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: 0, cameraWidth: 0,
                                             silhouette: shape, horizontalPosition: position)
                let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed,
                                          quickAccess: { _, _ in AnyView(Color.clear) })
                defer { host.close() }
                host.panel.alphaValue = 0
                host.panel.ignoresMouseEvents = true
                host.panel.orderFrontRegardless()
                if abs(position) == 100 {
                    var hoverGeometry = geometry
                    hoverGeometry.compactSideRoom = 200
                    let rest = hoverGeometry.restingSize(showsContent: false)
                    let emphasized = NotchHoverEmphasis.size(from: rest, geometry: hoverGeometry)
                    let edge = position < 0 ? screen.frame.minX : screen.frame.maxX
                    host.present(size: rest, geometry: hoverGeometry, animated: false)
                    for target in [emphasized, rest] {
                        host.present(size: target, geometry: hoverGeometry, animated: true)
                        var settled = false
                        var anchored = true
                        host.whenSettled { settled = true }
                        let deadline = Date().addingTimeInterval(1.5)
                        repeat {
                            let frame = host.visibleFrame
                            anchored = anchored && abs((position < 0 ? frame.minX : frame.maxX) - edge) < 0.5
                            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
                        } while !settled && Date() < deadline
                        if !settled || !anchored || abs(host.visibleFrame.width - target.width) > 0.5 {
                            failures.append("shifted \(shape.rawValue) hover moved its outer edge (\(position))")
                        }
                    }
                }
                let outside: NotchQuickAccessSide = position < 0 ? .left : .right
                let all = NotchQuickAccessConfiguration.initial
                let inner = NotchQuickAccessConfiguration(buttons: all.buttons.filter { $0.side != outside })
                let outer = NotchQuickAccessConfiguration(buttons: all.buttons.filter { $0.side == outside })
                for access in [nil, inner, outer, all] {
                    let gutter = access?.buttons.contains(where: { $0.side == outside }) == true
                        ? NotchQuickAccessLayout.gutter : 0
                    let expected = geometry.frame(for: geometry.expanded, gutter: gutter)
                    host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: access)
                    let buttons = host.quickAccessProbeCenters
                    if abs(host.visibleFrame.midX - expected.midX) > 0.5
                        || !screen.frame.contains(host.panel.frame)
                        || buttons.count != (access?.buttons.count ?? 0)
                        || !buttons.allSatisfy({ host.panel.frame.contains($0) && host.contains($0) }) {
                        failures.append("shifted \(shape.rawValue) page or controls left the display (\(position), \(buttons.count) controls)")
                    }
                }
                host.present(size: geometry.collapsed, geometry: geometry, animated: true, transitionContent: .dismiss)
                var settled = false
                host.whenSettled { settled = true }
                let deadline = Date().addingTimeInterval(1.5)
                var safe = true
                while !settled, Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
                    safe = safe && screen.frame.contains(host.visibleFrame)
                }
                if !settled || !safe || abs(host.visibleFrame.midX - geometry.frame(for: geometry.collapsed).midX) > 0.5 {
                    failures.append("shifted \(shape.rawValue) moved off-screen or failed to settle while closing (\(position))")
                }
            }
        }
        return failures
    }

    private static func checkHiddenReveal(screen: NSScreen) -> [String] {
        var failures: [String] = []
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let placements: [(CGFloat, NotchSilhouette, Double)] = [(0, .notch, 0), (32, .notch, 100), (0, .capsule, 0),
                                                               (0, .notch, -100), (0, .capsule, 100)]
        for (safeArea, silhouette, position) in placements {
            let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: safeArea,
                                         cameraWidth: safeArea > 0 ? 210 : 0, silhouette: silhouette,
                                         horizontalPosition: position)
            let restingX = geometry.frame(for: geometry.collapsed).midX
            let gutter = geometry.horizontalPosition == 0 ? 0 : NotchQuickAccessLayout.gutter
            let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface,
                                      quickAccess: quickAccess)
            host.panel.alphaValue = 0
            host.panel.ignoresMouseEvents = true
            func advance(_ seconds: TimeInterval) {
                RunLoop.current.run(until: Date().addingTimeInterval(seconds))
            }
            // Reopen at the unchanged size, then interrupt a reveal and reopen
            // at another size. Neither may reuse the concealed, expanded mask.
            for (index, size) in [geometry.expanded, geometry.expanded, geometry.peek].enumerated() {
                host.panel.orderOut(nil)
                host.present(size: size, geometry: geometry, animated: true,
                             quickAccess: .initial, revealFromHidden: true, usesGlass: true)
                if host.quickAccessProbeInteractive && !reduceMotion {
                    failures.append("hidden reveal exposed floating controls before the island")
                }
                host.panel.orderFrontRegardless()
                advance(0.08)
                if !reduceMotion && !(host.visibleFrame.height > 0 && host.visibleFrame.height < size.height) {
                    failures.append("hidden reveal has no intermediate frames (opening \(index), safe area \(safeArea))")
                }
                if abs(host.panel.frame.maxY - screen.frame.maxY) > 0.5
                    || abs(host.contentTopOnScreen - screen.frame.maxY) > 0.5
                    || !host.containsHover(CGPoint(x: restingX, y: screen.frame.maxY)) {
                    failures.append("hidden reveal detached from the screen edge or lost stationary hover")
                }
                let destination = geometry.frame(for: size, gutter: gutter)
                if !reduceMotion && host.contains(CGPoint(x: destination.midX, y: host.panel.frame.maxY - size.height + 2)) {
                    failures.append("hidden reveal accepted clicks in unrevealed content")
                }
                if index == 1 { continue }
                advance(1)
                if abs(host.visibleFrame.height - size.height) > 0.5 || abs(host.visibleFrame.midX - destination.midX) > 0.5
                    || !host.quickAccessProbeInteractive {
                    failures.append("hidden reveal failed to settle with usable floating controls")
                }
            }
            host.hide(animated: true)
            let closingResizes = host.resizeCount
            for _ in 0..<10 { host.hide(animated: true) }
            if !reduceMotion && host.resizeCount != closingResizes {
                failures.append("repeated hidden refreshes restarted the withdrawal")
            }
            advance(NotchQuickAccessLayout.withdrawalDuration + 0.08)
            checkBackdrop(host, failures: &failures)
            if !reduceMotion && (!host.panel.isVisible || host.visibleFrame.height <= 0
                                  || host.visibleFrame.height >= geometry.peek.height) {
                failures.append("hidden withdrawal has no intermediate frames")
            }
            if host.quickAccessProbeInteractive || !host.panel.ignoresMouseEvents {
                failures.append("departing island or floating controls retained mouse input")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: true,
                         quickAccess: .initial, revealFromHidden: true, usesGlass: true)
            host.panel.orderFrontRegardless()
            advance(1)
            if !host.panel.isVisible || abs(host.visibleFrame.height - geometry.expanded.height) > 0.5
                || !host.quickAccessProbeInteractive || !host.panel.ignoresMouseEvents {
                failures.append("reopening during withdrawal lost the island, controls or prior mouse policy")
            }
            host.hide(animated: true)
            advance(1)
            if host.panel.isVisible || host.quickAccessProbeInteractive || host.quickAccessProbeTrackingAreas != 0 {
                failures.append("settled withdrawal left a window or floating control active")
            }
            host.present(size: geometry.expanded, geometry: geometry, animated: true,
                         quickAccess: .initial, revealFromHidden: true, usesGlass: true)
            host.panel.orderFrontRegardless()
            advance(0.08)
            host.hide(animated: true)
            advance(1)
            if host.panel.isVisible { failures.append("closing during reveal failed to hide the island") }

            host.panel.orderOut(nil)
            host.present(size: geometry.expanded, geometry: geometry, animated: false, revealFromHidden: true, usesGlass: true)
            host.panel.orderFrontRegardless()
            advance(0.03)
            if host.visibleFrame.size != geometry.expanded {
                failures.append("nonanimated hidden reveal did not present its final size immediately")
            }
            host.panel.orderOut(nil)
            host.present(size: geometry.peek, geometry: geometry, animated: true, usesGlass: true)
            host.panel.orderFrontRegardless()
            advance(0.03)
            if host.visibleFrame.size != geometry.peek {
                failures.append("ordinary first presentation unexpectedly animated from a hidden panel")
            }
            // Opening a page into an ordered-out panel sizes the island at once,
            // as Reduce Motion does. The page waits for the surface beneath it
            // instead of showing in the resting shape.
            host.panel.orderOut(nil)
            host.present(size: geometry.expanded, geometry: geometry, animated: true,
                         transitionContent: .reveal, usesGlass: true)
            let fadeStarted = host.contentProbeAnimating
            if host.contentProbeBlurred || host.contentProbeGrowing {
                failures.append("a page opened at once blurred or grew as if the island moved")
            }
            host.panel.orderFrontRegardless()
            advance(0.02)
            if !fadeStarted || host.contentProbeOpacity > 0.01 {
                failures.append("a page opened at once showed before the island reached its size")
            }
            advance(0.3)
            if host.visibleFrame.size != geometry.expanded || host.contentProbeOpacity != 1 {
                failures.append("a page opened at once did not appear once the island reached its size")
            }
            host.hide(animated: true)
            host.hide(animated: false)
            if host.panel.isVisible { failures.append("nonanimated withdrawal did not hide the island immediately") }
            host.close()
        }
        return failures
    }

    /// An explicitly requested preview uses the real notice and animation host,
    /// with no connection, audio adjustment or preference change.
    private static func previewNoticeAndExit(title: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("NOTCH PREVIEW FAILED: no display"); exit(1) }
        let cameraWidth = screen.auxiliaryTopRightArea.flatMap { right in
            screen.auxiliaryTopLeftArea.map { max(0, right.minX - $0.maxX) }
        } ?? 0
        var measurements = NotchMenuBarMeasurements()
        let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
            cameraWidth: cameraWidth, menuBarHeight: measurements.height(
                displayID: screen.notchDisplayID, frame: screen.frame, visibleTop: screen.visibleFrame.maxY,
                scale: screen.backingScaleFactor, statusBarThickness: NSStatusBar.system.thickness))
        let notice = NotchNotice(event: .accessory, title: FeatureStrings.notchActivities(L10n.shared.language).connected,
                                detail: title, symbol: NotchAccessorySupport.symbol(name: title, majorClass: 0x04, minorClass: 0x06))
        let size = geometry.noticeSize(wings: notice.wings(in: geometry))
        var shifted = geometry
        shifted.surfaceShift = geometry.noticeShift(notice.wings(in: geometry))
        let content = NotchNoticeView(notice: notice, geometry: geometry)
            .frame(width: size.width, height: size.height).background(Color.black.offset(x: shifted.surfaceShift))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let idle = geometry.restingSize(showsContent: false)
        let host = NotchWindowHost(content: AnyView(content), geometry: geometry, size: idle)
        host.panel.ignoresMouseEvents = true
        host.panel.title = "Connection preview"
        host.panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            host.present(size: size, geometry: shifted, animated: true, transitionContent: .reveal)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1 + NotchEvent.accessory.duration) {
            host.present(size: idle, geometry: geometry, animated: true, transitionContent: .dismiss)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2 + NotchEvent.accessory.duration) {
            host.close()
            print("NOTCH NOTICE PREVIEW OK")
            exit(0)
        }
        app.run()
        exit(1)
    }

    /// Reads the bounds the window server currently shows for a window; while
    /// Mission Control animates a frame change these trail the requested frame.
    private static func serverSize(of window: NSWindow) -> CGSize? {
        guard window.windowNumber > 0,
              let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window.windowNumber))
                            as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
              let width = bounds["Width"], let height = bounds["Height"] else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Opt-in: shows Mission Control on this Mac for a few seconds. Inside it
    /// the window server animates every frame change of a window on screen,
    /// smearing the island's settled pixels over its reserved bounds; the host
    /// must apply its frames there as immediately as it does on the desktop.
    private static func runMissionControlAndExit() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("NOTCH MISSION CONTROL PROBE FAILED: no display"); exit(1) }
        var failures: [String] = []
        func advance(_ seconds: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(seconds))
        }
        func toggleMissionControl() {
            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            launcher.arguments = ["-b", "com.apple.exposelauncher"]
            do { try launcher.run() } catch { failures.append("could not toggle Mission Control: \(error)") }
        }
        let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                                     cameraWidth: screen.safeAreaInsets.top > 0 ? 210 : 0)
        let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface,
                                  quickAccess: quickAccess)
        let restingAlpha: CGFloat = 0.01
        host.panel.alphaValue = restingAlpha
        host.panel.ignoresMouseEvents = true
        host.panel.orderFrontRegardless()
        host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: .initial, usesGlass: true)
        // A plain window shows the mode itself: on the desktop its new size
        // reads back at once, in Mission Control the previous size lingers.
        let witness = NSWindow(contentRect: CGRect(x: screen.frame.minX, y: screen.frame.minY, width: 2, height: 2),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        witness.isOpaque = false
        witness.backgroundColor = .clear
        witness.hasShadow = false
        witness.alphaValue = 0
        witness.ignoresMouseEvents = true
        witness.isReleasedWhenClosed = false
        witness.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let witnessContent = NSView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        witnessContent.wantsLayer = true
        witness.contentView = witnessContent
        witness.orderFrontRegardless()
        let idleProbeCount = host.missionControlFrameProbeCount
        advance(0.5)
        if host.missionControlFrameProbeCount != idleProbeCount {
            failures.append("the island probed window frames on the desktop")
        }
        func witnessLags() -> Bool {
            let side: CGFloat = witness.frame.width > 2 ? 2 : 40
            witness.setFrame(CGRect(x: screen.frame.minX, y: screen.frame.minY, width: side, height: side), display: false)
            witnessContent.layoutSubtreeIfNeeded()
            CATransaction.flush()
            return serverSize(of: witness).map { abs($0.width - side) > 0.5 } ?? false
        }
        if witnessLags() { failures.append("the desktop already animated a plain frame change") }
        if host.isConcealedForMissionControl { failures.append("the island hid on the desktop") }
        toggleMissionControl()
        advance(2)
        guard witnessLags() else {
            print("NOTCH MISSION CONTROL PROBE FAILED: Mission Control did not engage; nothing was verified")
            witness.orderOut(nil)
            host.close()
            exit(1)
        }
        if !host.isConcealedForMissionControl || host.panel.alphaValue != 0
            || host.containsHover(CGPoint(x: screen.frame.midX, y: screen.frame.maxY)) {
            failures.append("the island still covers desktop names or accepts hover in Mission Control")
        }
        for (size, access) in [(geometry.collapsed, nil), (geometry.expanded, NotchQuickAccessConfiguration.initial),
                               (geometry.collapsed, nil)] {
            let concealedBefore = host.concealedFrameChanges
            host.present(size: size, geometry: geometry, animated: true,
                         transitionContent: access == nil ? .dismiss : .reveal, quickAccess: access, usesGlass: access != nil)
            var settled = false
            host.whenSettled { settled = true }
            // The server must show the reserved frame throughout, and the
            // settled one the moment it is released.
            func smear() -> CGSize? {
                guard let shown = serverSize(of: host.panel),
                      abs(shown.width - host.panel.frame.width) > 0.5 || abs(shown.height - host.panel.frame.height) > 0.5
                else { return nil }
                return shown
            }
            var smeared: CGSize?
            let deadline = Date().addingTimeInterval(3)
            while !settled && smeared == nil && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.008))
                smeared = smear()
            }
            if smeared == nil { smeared = smear() }
            if let smeared {
                failures.append("Mission Control animated the island's frame to \(size): showing \(smeared), reserved \(host.panel.frame.size)")
            } else if !settled {
                failures.append("the island did not settle at \(size) inside Mission Control")
            }
            advance(0.7)
            if let smeared = smear() {
                failures.append("the settled island still shows \(smeared) for a frame of \(host.panel.frame.size)")
            }
            if !host.panel.isVisible { failures.append("the island stayed off screen after settling at \(size)") }
            if host.concealedFrameChanges == concealedBefore {
                failures.append("the host applied the frame change to \(size) on screen inside Mission Control")
            }
        }
        toggleMissionControl()
        advance(1.5)
        if host.isConcealedForMissionControl || abs(host.panel.alphaValue - restingAlpha) > 0.001
            || !host.panel.ignoresMouseEvents {
            failures.append("the island did not restore its prior visibility and input policy after Mission Control")
        }
        toggleMissionControl()
        advance(2)
        if !host.isConcealedForMissionControl { failures.append("the second Mission Control entry did not conceal the island") }
        host.panel.orderOut(nil)
        toggleMissionControl()
        advance(1.5)
        if host.isConcealedForMissionControl || abs(host.panel.alphaValue - restingAlpha) > 0.001 {
            failures.append("an ordered-out island did not restore without another hover event")
        }
        witness.orderOut(nil)
        host.close()
        print("NOTCH MISSION CONTROL PROBE \(failures.isEmpty ? "OK" : "FAILED")")
        failures.forEach { print($0) }
        exit(failures.isEmpty ? 0 : 1)
    }

    /// Asks the window server, not AppKit, where a click would land: a pixel
    /// it does not count as the window's own passes the click to the app
    /// behind even when the view would take it. Needs a visible window, so it
    /// is a separate, explicitly requested check.
    private static func runQuickAccessClicksAndExit() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("QUICK ACCESS CLICKS FAILED: no display"); exit(1) }
        let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                                     cameraWidth: screen.safeAreaInsets.top > 0 ? 210 : 0)
        let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface,
                                   quickAccess: quickAccess)
        host.panel.orderFrontRegardless()
        var failures: [String] = []
        func lands(_ point: CGPoint) -> Bool {
            NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == host.panel.windowNumber
        }
        for side in NotchQuickAccessSide.allCases {
            let configuration = NotchQuickAccessConfiguration(side: side, actions: [.explore, .settings, .module(.timer)])
            host.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: configuration, usesGlass: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            for point in host.quickAccessProbeCenters {
                let missed = (0..<16).first { step in
                    let angle = CGFloat(step) * .pi / 8
                    let radius = NotchQuickAccessLayout.diameter / 2 - 2
                    return !lands(CGPoint(x: point.x + cos(angle) * radius, y: point.y + sin(angle) * radius))
                }
                if let missed { failures.append("a \(side) control passed a click near its rim at \(missed * 45 / 2)° to the app behind") }
                let gap = side == .bottom ? CGPoint(x: point.x, y: point.y + 28)
                    : CGPoint(x: point.x + (side == .left ? 28 : -28), y: point.y)
                if lands(gap) { failures.append("the transparent gap beside a \(side) control kept a click from the app behind") }
            }
        }
        host.close()
        print(failures.isEmpty ? "QUICK ACCESS CLICKS OK glass=\(quickAccessGlass)"
              : "QUICK ACCESS CLICKS FAILED glass=\(quickAccessGlass)\n" + failures.joined(separator: "\n"))
        exit(failures.isEmpty ? 0 : 1)
    }

    /// Every flag `runAndExit` dispatches on, in the order it checks them.
    enum Mode: String, CaseIterable {
        case standard = "--notch-presentation-test"
        case mediaLayout = "--media-layout"
        case missionControl = "--mission-control"
        case previewNotice = "--preview-notice"
        case profileOnly = "--profile-only"
        case quickAccessClicks = "--quick-access-clicks"
    }

    /// Any mode selects the probe on its own, so none of them falls through
    /// to launching the whole app.
    static func isRequested(by arguments: [String]) -> Bool {
        Mode.allCases.contains { arguments.contains($0.rawValue) }
    }

    static func runAndExit() -> Never {
        let arguments = CommandLine.arguments
        for mode in Mode.allCases {
            guard let index = arguments.firstIndex(of: mode.rawValue) else { continue }
            switch mode {
            case .standard: continue
            case .mediaLayout: NotchMediaPresentationProbe.runAndExit()
            case .missionControl: runMissionControlAndExit()
            case .previewNotice:
                guard arguments.indices.contains(index + 1) else {
                    print("NOTCH PREVIEW FAILED: --preview-notice needs a title"); exit(1)
                }
                previewNoticeAndExit(title: arguments[index + 1])
            case .profileOnly: runProfileAndExit()
            case .quickAccessClicks: runQuickAccessClicksAndExit()
            }
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("NOTCH PROBE FAILED: no display"); exit(1) }
        // `--capsule` runs every check on this display as one without a
        // camera, where the island floats in the menu bar; `--capsule-fit`
        // with a capsule fitted wider, taller and lower.
        let fitted = CommandLine.arguments.contains("--capsule-fit")
        let capsule = fitted || CommandLine.arguments.contains("--capsule")
        let geometry = capsule
            ? NotchGeometry(screen: screen.frame, safeAreaTop: 0, cameraWidth: 0, silhouette: .capsule,
                            capsuleFit: fitted ? NotchCapsuleFit(width: 20, height: 6, drop: 8) : .zero)
            : NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                            cameraWidth: screen.safeAreaInsets.top > 0 ? 210 : 0)
        let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface)
        host.panel.alphaValue = 0
        host.panel.ignoresMouseEvents = true
        host.panel.orderFrontRegardless()
        var failures = checkHiddenReveal(screen: screen) + checkRelocation(screen: screen)
        if !capsule { failures += checkHorizontalPlacement(screen: screen) }
        for height: CGFloat in [16, 24, 32, 64] {
            let path = NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: height))
                .path(in: CGRect(x: 0, y: 0, width: 180, height: height)).cgPath
            var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
            var placement = CGAffineTransform(translationX: 40, y: 3)
            let upright = path.copy(using: &placement)!
            let inverted = path.copy(using: &flip)!.copy(using: &placement)!
            if !hangingSilhouetteIsUpright(upright) || hangingSilhouetteIsUpright(inverted) {
                failures.append("the silhouette check does not distinguish an upright and inverted \(height) pt notch")
            }
        }
        host.setOutline(enabled: true, color: .systemOrange)
        if host.outlineProbeOpacity != 1 || host.outlineProbeWidth != 2 {
            failures.append("the optional outline is not visible around the compact island")
        }
        if capsule ? !host.outlineProbeAllRound : !host.outlineProbeTopOpen {
            failures.append(capsule ? "the capsule's outline left a side undrawn"
                            : "the outline draws a line along the top of the screen")
        }
        host.setOutline(enabled: false, color: .white)
        if host.outlineProbeOpacity != 0 || host.outlineProbeWidth != 0.5 {
            failures.append("turning off the outline did not restore the compact island")
        }
        if host.panel.collectionBehavior.intersection([.managed, .transient, .stationary]) != .stationary
            || !host.panel.collectionBehavior.contains(.canJoinAllSpaces) {
            failures.append("the island must stay stationary when revealing the desktop, without a conflicting window motion policy")
        }
        if host.overlayProbeHolds == false {
            failures.append("the island is not held in a Space of its own, so a desktop swipe would slide it away")
        }
        if host.panel.level.rawValue <= NSWindow.Level.statusBar.rawValue
            || host.panel.level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
            failures.append("top-edge activation must outrank status items while leaving native menus above the island")
        }
        if let path = host.silhouetteProbePath {
            if capsule {
                // Painted between its margins only, and still the island's above them.
                let box = path.boundingBoxOfPath
                if !path.contains(CGPoint(x: box.midX, y: box.midY)) || path.contains(CGPoint(x: box.midX, y: 0.5))
                    || box.minY < 0.5 || !host.contains(host.panel.convertPoint(toScreen: CGPoint(x: host.panel.frame.width / 2,
                                                                                                  y: host.panel.frame.height - 0.5))) {
                    failures.append("the capsule is not drawn inside the menu bar, or its top margin lost the island's clicks")
                }
            } else if !hangingSilhouetteIsUpright(path) {
                failures.append("hanging silhouette is inverted")
            }
        }
        var nativeResizes = 0
        let resizeObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification,
                                                                     object: host.panel, queue: nil) { _ in
            nativeResizes += 1
        }
        defer { NotificationCenter.default.removeObserver(resizeObserver) }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func matchesNativeFrame(_ actual: CGRect, _ expected: CGRect) -> Bool {
            // AppKit rounds window bounds even when the display's camera safe
            // area is fractional (for example, 37.5 pt). Keep subpoint tolerance.
            abs(actual.minX - expected.minX) <= 0.5 && abs(actual.minY - expected.minY) <= 0.5
                && abs(actual.width - expected.width) <= 0.5 && abs(actual.height - expected.height) <= 0.5
        }
        var samples = 0
        var maxAnchorError: CGFloat = 0
        var maxContentError: CGFloat = 0
        var canvasChangedSize = false
        var contentStage: CGSize?
        var stageChanged = false
        var noticeHeightLimit: CGFloat?
        var lostStationaryHover = false
        var hoverHosts = [host]
        // The openness of the last glass frame on the way to a black strip.
        var tracksClosingGlass = false
        var closingGlassOpenness: Double?
        // A fitted capsule hangs its distance below the top.
        let top = screen.frame.maxY - geometry.floatingDrop
        let stationaryPointer = CGPoint(x: screen.frame.midX - geometry.cameraWidth / 4, y: top)
        func sample() {
            samples += 1
            if tracksClosingGlass, host.backdropProbeUsesGlass {
                closingGlassOpenness = host.backdropProbeOpenness
            }
            if host.contentCanvasSize != host.panel.frame.size { canvasChangedSize = true }
            let stage = host.contentStageSize
            if let first = contentStage, first != stage { stageChanged = true }
            contentStage = stage
            if stage.width < host.panel.frame.width || stage.height < host.panel.frame.height { stageChanged = true }
            maxAnchorError = max(maxAnchorError, abs(host.panel.frame.maxY - top))
            maxContentError = max(maxContentError, abs(host.contentTopOnScreen - host.panel.frame.maxY))
            if abs(host.visibleFrame.maxY - host.panel.frame.maxY) > 0.5 {
                failures.append("visible silhouette detached from window top")
            }
            if !host.panel.frame.insetBy(dx: -0.5, dy: -0.5).contains(host.visibleFrame) {
                failures.append("visible silhouette exceeded its backing area")
            }
            if let noticeHeightLimit, host.visibleFrame.height > noticeHeightLimit + 0.5 {
                failures.append("horizontal feedback grew below the menu bar")
            }
            if !lostStationaryHover, hoverHosts.contains(where: { $0.panel.isVisible && !$0.containsHover(stationaryPointer) }) {
                lostStationaryHover = true
                failures.append("animation reported a stationary pointer at the screen top as outside the island")
            }
        }
        func advance(_ seconds: TimeInterval) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                RunLoop.current.run(until: min(end, Date().addingTimeInterval(0.008)))
                sample()
            }
        }
        let restingContour = host.backdropProbeContour
        host.present(size: geometry.expanded, geometry: geometry, animated: true, transitionContent: .reveal, usesGlass: true)
        // SwiftUI draws the new contour a frame later; a window grown to
        // open must not move what it already drew.
        if !reduceMotion, host.backdropProbeContour != restingContour {
            failures.append("growing the reserved area moved the drawn backdrop")
        }
        if !reduceMotion, !host.contentProbeAnimating {
            failures.append("opening content has no reveal transition")
        }
        if !reduceMotion, !host.contentProbeGrowing || !host.contentProbeBlurred {
            failures.append("opening content arrived without growing into focus")
        }
        if !reduceMotion, host.backdropProbeOpenness > 0.01 {
            failures.append("glass opened at full strength over the black strip it grows out of")
        }
        advance(0.09)
        let intermediate = host.visibleFrame
        if !reduceMotion && host.backdropProbeTicks == 0 {
            failures.append("backdrop display link did not advance during opening")
        }
        checkBackdrop(host, failures: &failures)
        if intermediate.height <= geometry.collapsed.height || intermediate.height >= geometry.expanded.height {
            if !reduceMotion { failures.append("opening has no intermediate frames") }
        }
        if !reduceMotion, host.contentProbeGrowthDrift > 0.5 {
            failures.append("growing content left the island's top centre: \(host.contentProbeGrowthDrift)")
        }
        if !reduceMotion {
            let reserved = NotchMotion.reservation(NotchMotion.envelope(from: geometry.collapsed, to: geometry.expanded),
                                                   centring: geometry.expanded)
            if !matchesNativeFrame(host.panel.frame, geometry.frame(for: reserved)) { failures.append("opening did not reserve its backing area") }
            let outside = CGPoint(x: host.panel.frame.minX + 12, y: host.panel.frame.minY + 4)
            if host.contains(outside) { failures.append("transparent transition area accepted an interaction") }
            if let canvas = host.panel.contentView {
                let point = host.panel.convertPoint(fromScreen: outside)
                if canvas.hitTest(point) != nil { failures.append("native hit testing escaped the animated silhouette") }
                let inside = CGPoint(x: intermediate.midX, y: intermediate.midY)
                if !host.contains(inside) || canvas.hitTest(host.panel.convertPoint(fromScreen: inside)) == nil {
                    failures.append("visible transition content could not receive an interaction")
                }
            }
        }
        var updatedGeometry = geometry
        updatedGeometry.compactSideRoom = 140
        let beforeMeasurement = host.resizeCount
        host.present(size: geometry.expanded, geometry: updatedGeometry, animated: true, usesGlass: true)
        if host.resizeCount != beforeMeasurement { failures.append("menu measurement restarted an unchanged presentation") }
        advance(0.52)
        if nativeResizes > 2 { failures.append("opening resized its native window every frame: \(nativeResizes)") }
        let openingResizes = nativeResizes
        if !reduceMotion, host.backdropProbeOpenness < 0.99 {
            failures.append("settled glass stayed partly closed")
        }
        if host.contentProbeBlurred || host.contentProbeGrowing {
            failures.append("arrived content kept its blur or growth")
        }
        tracksClosingGlass = true
        host.present(size: geometry.notice, geometry: geometry, animated: true, transitionContent: .dismiss)
        var completedActions = 0
        host.whenSettled { completedActions += 1 }
        if !reduceMotion, completedActions != 0 { failures.append("screen action ran before the closing transition finished") }
        let beforeBurst = host.resizeCount
        for _ in 0..<1000 { host.present(size: geometry.notice, geometry: geometry, animated: true) }
        if host.resizeCount != beforeBurst { failures.append("value burst restarted the resize") }
        advance(0.08)
        checkBackdrop(host, failures: &failures)
        if !reduceMotion, host.contentProbeOpacity > 0.01 {
            failures.append("closing left content visible under the moving clip")
        }
        if host.contentProbeAlpha != 1 {
            failures.append("closing disabled the hosting view's interaction frame")
        }
        advance(0.52)
        tracksClosingGlass = false
        if !reduceMotion, (closingGlassOpenness ?? 1) > 0.15 {
            failures.append("glass reached the black strip still open: \(closingGlassOpenness ?? 1)")
        }
        if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.notice)) { failures.append("notice did not settle") }
        if host.backdropProbeUsesGlass || host.backdropProbeScheduled {
            failures.append("compact notice retained glass or its frame scheduler after settling")
        }
        if host.contentProbeOpacity != 1 {
            failures.append("settled content remained hidden")
        }
        if host.contentProbeBlurred || host.contentProbeGrowing {
            failures.append("content settled after closing kept its blur or growth")
        }
        if completedActions != 1 { failures.append("transition completion did not run exactly once") }
        // A leaving notice stays drawn while the shape closes around it, and
        // is gone before the resting content returns.
        host.present(size: geometry.collapsed, geometry: geometry, animated: true, transitionContent: .depart)
        if !reduceMotion, !host.departsContent { failures.append("departing notice has no departure transition") }
        advance(0.04)
        if !reduceMotion, host.contentProbeOpacity < 0.3 {
            failures.append("departing notice vanished before the shape closed around it")
        }
        advance(NotchMotion.departureHidden - 0.04)
        if !reduceMotion, host.contentProbeOpacity > 0.01 {
            failures.append("departing notice was still visible when the view swapped it out")
        }
        advance(0.3)
        if !reduceMotion, host.contentProbeOpacity > 0.01 {
            failures.append("departing notice returned before the view swapped it out")
        }
        host.finishDeparture()
        advance(0.52)
        if host.contentProbeOpacity != 1 { failures.append("content stayed hidden after a notice departed") }
        host.present(size: geometry.notice, geometry: geometry, animated: false)
        // A compact download can exceed 64pt. Its material is a presentation
        // decision, independent of that height and of the animation envelope.
        let crowded = NotchGeometry(screen: screen.frame, safeAreaTop: 38, cameraWidth: 210,
                                    compactSideRoom: 0)
        let downloadHost = NotchWindowHost(content: AnyView(Color.clear), geometry: crowded,
                                          size: crowded.compactActivitySize, background: surface)
        downloadHost.panel.alphaValue = 0
        downloadHost.panel.ignoresMouseEvents = true
        downloadHost.panel.orderFrontRegardless()
        downloadHost.present(size: crowded.compactActivitySize, geometry: crowded, animated: false)
        if crowded.compactActivitySize.height <= 64 || downloadHost.backdropProbeUsesGlass {
            failures.append("tall compact download incorrectly selected glass")
        }
        downloadHost.present(size: crowded.expanded, geometry: crowded, animated: false, usesGlass: true)
        downloadHost.present(size: crowded.compactActivitySize, geometry: crowded, animated: true)
        advance(0.08)
        checkBackdrop(downloadHost, failures: &failures)
        if !reduceMotion && !downloadHost.backdropProbeUsesGlass {
            failures.append("closing dropped the previous glass before settling")
        }
        // Preferences sync without animation, and can do so while the island closes.
        downloadHost.present(size: crowded.compactActivitySize, geometry: crowded, animated: false)
        if !reduceMotion && !downloadHost.backdropProbeUsesGlass {
            failures.append("an unanimated refresh dropped the closing glass before settling")
        }
        advance(0.6)
        if downloadHost.backdropProbeUsesGlass || downloadHost.backdropProbeScheduled {
            failures.append("tall compact download retained the expanded material or scheduler")
        }
        downloadHost.present(size: crowded.expanded, geometry: crowded, animated: true, usesGlass: true)
        advance(0.6)
        if downloadHost.backdropProbeScheduled || !downloadHost.backdropProbeFollowsSilhouette {
            failures.append("settled expanded backdrop kept an intermediate contour or scheduler")
        }
        downloadHost.panel.orderOut(nil)
        let beforeContentTransition = nativeResizes
        host.present(size: geometry.notice, geometry: geometry, animated: true, transitionContent: .replace)
        if !reduceMotion, !host.contentProbeReplacing {
            failures.append("same-size content changes have no transition")
        }
        if nativeResizes != beforeContentTransition { failures.append("content transition resized the window") }
        for _ in 0..<6 {
            host.present(size: geometry.expanded, geometry: geometry, animated: true, usesGlass: true)
            advance(0.04)
            let beforeReverse = host.visibleFrame
            host.present(size: geometry.collapsed, geometry: geometry, animated: true)
            // The window is drawn with its new frame inside the call, and the
            // island keeps moving meanwhile, so the reversal is judged by
            // where its motion starts.
            if !reduceMotion, abs(beforeReverse.height - (host.motionProbeStart?.height ?? .infinity)) > 0.5 {
                failures.append("reversing the animation jumped to an endpoint")
            }
            advance(0.04)
        }
        advance(0.60)
        if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.collapsed)) { failures.append("interrupted motion did not settle") }
        // The Command Bar's rows, measured while the island opens around its
        // field, move the target further down. Asked for as SwiftUI draws
        // them, the resize reaches the screen only with them, a few frames on;
        // the island carries on from where it has got to by then.
        if !reduceMotion {
            let field = CGSize(width: geometry.expanded.width, height: geometry.collapsed.height + 40)
            host.present(size: field, geometry: geometry, animated: true, transitionContent: .reveal)
            advance(0.03)
            let earlier = host.visibleFrame.width
            advance(0.03)
            let before = host.visibleFrame.width
            CATransaction.begin()
            host.present(size: geometry.expanded, geometry: geometry, animated: true)
            Thread.sleep(forTimeInterval: 0.03)
            CATransaction.commit()
            var widths = [host.visibleFrame.width]
            if widths[0] < before + (before - earlier) / 2 {
                failures.append("an opening island went back as its target moved on: \(Int(earlier)), \(Int(before)), \(Int(widths[0]))")
            }
            let began = CACurrentMediaTime()
            while CACurrentMediaTime() - began < 0.12 {
                advance(0.008)
                widths.append(host.visibleFrame.width)
            }
            if zip(widths, widths.dropFirst()).contains(where: { $1 < $0 - 0.5 }) {
                failures.append("a carried opening narrowed before reaching its width")
            }
            advance(0.6)
            if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.expanded)) {
                failures.append("a carried opening did not settle at its new size")
            }
            host.present(size: geometry.collapsed, geometry: geometry, animated: true, transitionContent: .dismiss)
            advance(0.6)
        }
        noticeHeightLimit = geometry.notice.height
        for wing in [CGFloat(112), 190, 240] {
            let size = geometry.noticeSize(wingWidth: wing)
            host.present(size: size, geometry: geometry, animated: true, transitionContent: .reveal)
            advance(0.09)
            if !reduceMotion, host.visibleFrame.width <= geometry.collapsed.width || host.visibleFrame.width >= size.width {
                failures.append("horizontal reveal has no intermediate width")
            }
            let beforeUpdates = host.resizeCount
            for _ in 0..<1000 { host.present(size: size, geometry: geometry, animated: true) }
            if host.resizeCount != beforeUpdates { failures.append("horizontal value updates restarted the resize") }
            advance(0.55)
            if !matchesNativeFrame(host.panel.frame, geometry.frame(for: size)) { failures.append("horizontal feedback did not settle") }
            host.present(size: geometry.collapsed, geometry: geometry, animated: true, transitionContent: .dismiss)
            advance(0.55)
        }
        // A notice whose sides differ reaches further toward its wider one,
        // its centre travelling with its width, so the camera's gap stays put.
        if !capsule {
            func drawnShift() -> CGFloat { host.visibleFrame.midX - screen.frame.midX }
            let lopsided = NotchNoticeWings(leading: 160, trailing: 40)
            var shifted = geometry
            shifted.surfaceShift = geometry.noticeShift(lopsided)
            let size = geometry.noticeSize(wings: lopsided)
            host.present(size: size, geometry: shifted, animated: true, transitionContent: .reveal)
            if !reduceMotion, abs(drawnShift()) > 1 { failures.append("a lopsided notice jumped sideways as it began") }
            advance(0.09)
            if !reduceMotion, !(drawnShift() < -0.5 && drawnShift() > shifted.surfaceShift + 0.5) {
                failures.append("a lopsided notice's centre did not travel with its width")
            }
            advance(0.6)
            if !matchesNativeFrame(host.panel.frame, shifted.frame(for: size)) || abs(drawnShift() - shifted.surfaceShift) > 0.5 {
                failures.append("a lopsided notice did not settle toward its wider side")
            }
            // Swapping equally wide notices still moves their centre. The
            // shift cannot be inferred from width when that width stays put.
            var equalWidth = geometry
            equalWidth.surfaceShift = geometry.noticeShift(NotchNoticeWings(leading: 40, trailing: 160))
            for destination in [equalWidth, shifted] {
                let before = drawnShift()
                host.present(size: size, geometry: destination, animated: true, steady: true)
                if !reduceMotion, abs(drawnShift() - before) > 1 {
                    failures.append("an equal-width notice replacement jumped sideways as it began")
                }
                advance(0.09)
                let moving = drawnShift()
                if !reduceMotion, !(moving > min(before, destination.surfaceShift) + 0.5
                                    && moving < max(before, destination.surfaceShift) - 0.5) {
                    failures.append("an equal-width notice replacement has no intermediate centre")
                }
                checkBackdrop(host, failures: &failures)
                advance(0.6)
                if !matchesNativeFrame(host.panel.frame, destination.frame(for: size))
                    || abs(drawnShift() - destination.surfaceShift) > 0.5 {
                    failures.append("an equal-width notice replacement did not settle at its new centre")
                }
            }
            let mirrored = NotchNoticeWings(leading: 40, trailing: 120)
            var other = geometry
            other.surfaceShift = geometry.noticeShift(mirrored)
            host.present(size: geometry.noticeSize(wings: mirrored), geometry: other, animated: true, transitionContent: .replace)
            if !reduceMotion, abs(drawnShift() - shifted.surfaceShift) > 1 {
                failures.append("a lopsided notice jumped sideways as another replaced it")
            }
            advance(0.6)
            if abs(drawnShift() - other.surfaceShift) > 0.5 { failures.append("a replacing notice did not settle toward its own wider side") }
            host.present(size: geometry.collapsed, geometry: geometry, animated: true, transitionContent: .dismiss)
            advance(0.6)
            if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.collapsed)) || abs(drawnShift()) > 0.5 {
                failures.append("closing a lopsided notice did not return the island to the camera")
            }
        }
        noticeHeightLimit = nil
        if maxAnchorError > 0.5 { failures.append("window detached from top: \(maxAnchorError)") }
        if canvasChangedSize { failures.append("content canvas escaped its stable native backing area") }
        // SwiftUI redraws a resized hosting view a frame late; the island's
        // content must never be resized with the window around it.
        if stageChanged { failures.append("the content stage changed with the window or did not cover it") }
        if maxContentError > 0.5 { failures.append("content detached from window top: \(maxContentError)") }
        let pasteboard = NSPasteboard.withUniqueName()
        let fixture = URL(fileURLWithPath: "/tmp/notch-presentation-probe.txt")
        pasteboard.writeObjects([fixture as NSURL])
        if host.beginProbeDrop(pasteboard) != [] { failures.append("disabled file target accepted a drop") }
        var entered = 0
        var accepted = 0
        host.setFileDropActions(NotchFileDropActions(
            canAccept: { $0.availableType(from: [.fileURL]) != nil },
            enter: { _ in entered += 1; host.present(size: geometry.expanded, geometry: geometry, animated: true, usesGlass: true) },
            accept: { board in
                guard board.string(forType: .fileURL) == fixture.absoluteString else { return false }
                accepted += 1
                return true
            }, exit: {}))
        if host.beginProbeDrop(pasteboard, localSource: true) != [] { failures.append("file target stole an internal reorder") }
        if host.beginProbeDrop(pasteboard) != .copy { failures.append("file URL was refused") }
        advance(0.07)
        if !host.finishProbeDrop(pasteboard) || accepted != 1 || entered != 1 {
            failures.append("drop was lost while the native window expanded")
        }
        if host.finishProbeDrop(pasteboard) { failures.append("one drag was accepted twice") }
        host.setFileDropActions(nil)
        if host.beginProbeDrop(pasteboard) != [] { failures.append("disabled target retained its drop handler") }
        pasteboard.releaseGlobally()
        host.present(size: geometry.peek, geometry: geometry, animated: false, usesGlass: true)
        if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.peek))
            || host.panel.contentView?.layer?.mask?.animation(forKey: "notch.resize") != nil {
            failures.append("immediate presentation retained an animation")
        }
        host.present(size: geometry.expanded, geometry: geometry, animated: true, usesGlass: true)
        advance(0.04)
        host.panel.contentView?.layer?.mask?.removeAnimation(forKey: "notch.resize")
        advance(0.04)
        if !matchesNativeFrame(host.panel.frame, geometry.frame(for: geometry.expanded)) {
            failures.append("an externally cancelled animation retained its reserved frame")
        }
        var activationCount = 0
        for size in [geometry.collapsed, geometry.expanded, geometry.collapsed] {
            let hasHeader = size == geometry.expanded
            host.present(size: size, geometry: geometry, animated: false)
            host.setActivationArea(geometry.activationArea(in: size, hasHeader: hasHeader, compactActivity: false),
                                   title: "Toggle", willPress: {}, activate: { activationCount += 1 })
            advance(0.02)
            for inset: CGFloat in [0, 0.5, 1] {
                let point = CGPoint(x: host.panel.frame.width / 2, y: host.panel.frame.height - inset)
                guard let button = host.panel.contentView?.hitTest(point) as? NSButton else {
                    failures.append("top activation failed at inset \(inset), size \(size), silhouette \(host.contains(host.panel.convertPoint(toScreen: point)))")
                    continue
                }
                if !button.acceptsFirstMouse(for: nil) { failures.append("the native activation target requires an initial focus click") }
                button.performClick(nil)
                if hasHeader {
                    let controls = CGPoint(x: point.x, y: host.panel.frame.height - geometry.safeContentTop - 10)
                    if host.panel.contentView?.hitTest(controls) === button { failures.append("top activation covered the content controls") }
                }
            }
            if host.panel.contentView?.trackingAreas.count != 1 { failures.append("main hover tracking duplicated during resizing") }
        }
        if activationCount != 9 { failures.append("native activation did not run once per click across opening and closing") }
        host.setActivationArea(.zero, title: "", willPress: {}, activate: {})
        host.present(size: geometry.expanded, geometry: geometry, animated: true, usesGlass: true)
        host.whenSettled { completedActions += 1 }
        // The desktop applies frames at once; only Mission Control warrants
        // ordering the island out around a frame change.
        if host.concealedFrameChanges != 0 { failures.append("the desktop concealed the island for \(host.concealedFrameChanges) frame changes") }
        host.close()
        advance(0.02)
        if completedActions != 2 || host.panel.isVisible { failures.append("closing the host lost a pending action or reopened the window") }
        let dropBounds = CGRect(x: 0, y: 0, width: 200, height: 160)
        for phase: CGFloat in [0.25, 0.5, 0.72, 0.9, 1] {
            for side in NotchQuickAccessSide.allCases {
                let path = NotchQuickAccessDrop(progress: phase, index: 0, edge: 86, top: 55, side: side).path(in: dropBounds)
                let center = NotchQuickAccessLayout.center(index: 0, progress: phase, edge: 86, top: 55, side: side)
                let insideConnection = side == .bottom ? CGPoint(x: center.x, y: center.y - 10)
                    : CGPoint(x: center.x + (side == .left ? 10 : -10), y: center.y)
                if !path.contains(center) || !path.contains(insideConnection) {
                    failures.append("the liquid connection cut a hole into its drop")
                }
            }
        }
        if !NotchQuickAccessDrop(progress: 0, index: 0, edge: 86, top: 55, side: .left).path(in: dropBounds).isEmpty {
            failures.append("a withdrawn drop left a painted fragment")
        }
        let bubbles = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface,
                                      quickAccess: quickAccess)
        bubbles.panel.alphaValue = 0
        bubbles.panel.ignoresMouseEvents = true
        bubbles.panel.orderFrontRegardless()
        hoverHosts.append(bubbles)
        for side in NotchQuickAccessSide.allCases {
            let configuration = NotchQuickAccessConfiguration(side: side, actions: [.explore, .settings, .module(.timer)])
            bubbles.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: configuration, usesGlass: true)
            advance(0.04)
            if bubbles.panel.frame.width != geometry.expanded.width + NotchQuickAccessLayout.gutter * 2
                || bubbles.contentCanvasSize.width != geometry.expanded.width
                || !screen.frame.contains(bubbles.panel.frame) {
                failures.append("floating controls changed the notch content width or escaped the display")
            }
            if abs(bubbles.contentTopOnScreen - bubbles.panel.frame.maxY) > 0.5 {
                failures.append("floating controls displaced the content below the top anchor")
            }
            if !bubbles.quickAccessProbeInteractive || bubbles.quickAccessProbeCenters.count != 3 {
                failures.append("settled floating controls did not become accessible")
            }
            if bubbles.quickAccessProbeTrackingAreas != 1 {
                failures.append("floating controls did not create exactly one hover corridor")
            }
            // Glass shades the circles like the island at the same height, and
            // like its lip below it. Sampled under the glyph.
            for point in bubbles.quickAccessProbeCenters {
                let sample = CGPoint(x: point.x, y: point.y - 15)
                let depth = min(1, (bubbles.panel.frame.maxY - sample.y) / geometry.expanded.height)
                let expected = quickAccessGlass ? 1 - 0.45 * pow(depth, 2.5) : 1
                let opacity = bubbles.quickAccessProbeOpacity(at: sample) ?? 0
                if abs(opacity - expected) > 0.04 {
                    failures.append("a floating control on the \(side) side drew opacity \(opacity), expected \(expected)")
                }
            }
            if quickAccessGlass && !reduceMotion {
                // A drop still inside the translucent island must not show through it.
                bubbles.present(size: geometry.expanded, geometry: geometry, animated: false, usesGlass: true)
                bubbles.present(size: geometry.expanded, geometry: geometry, animated: true, quickAccess: configuration, usesGlass: true)
                let inside = bubbles.quickAccessProbeCenters.map { point in
                    side == .bottom ? CGPoint(x: point.x, y: point.y + 38)
                        : CGPoint(x: point.x + (side == .left ? 38 : -38), y: point.y)
                }
                var covered = 0
                let deadline = Date().addingTimeInterval(1)
                while Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.008))
                    covered += inside.filter { (bubbles.quickAccessProbeOpacity(at: $0) ?? 0) > 0.01 }.count
                }
                if covered > 0 { failures.append("an emerging drop showed through the glass island on the \(side) side") }
            }
            for point in bubbles.quickAccessProbeCenters {
                let local = bubbles.panel.convertPoint(fromScreen: point)
                if !bubbles.contains(point) || bubbles.panel.contentView?.hitTest(local) == nil {
                    failures.append("a floating control could not receive a click")
                }
                // The whole circle takes the click, up to just inside its rim.
                for step in 0..<16 {
                    let angle = CGFloat(step) * .pi / 8
                    let radius = NotchQuickAccessLayout.diameter / 2 - 2
                    let rim = CGPoint(x: point.x + cos(angle) * radius, y: point.y + sin(angle) * radius)
                    if !bubbles.contains(rim) || bubbles.panel.contentView?.hitTest(bubbles.panel.convertPoint(fromScreen: rim)) == nil {
                        failures.append("a floating control on the \(side) side missed a click near its rim")
                        break
                    }
                }
                let gap = side == .bottom ? CGPoint(x: point.x, y: point.y + 28)
                    : CGPoint(x: point.x + (side == .left ? 28 : -28), y: point.y)
                if bubbles.contains(gap) || bubbles.panel.contentView?.hitTest(bubbles.panel.convertPoint(fromScreen: gap)) != nil {
                    failures.append("the transparent gap beside a floating control accepted a click")
                }
                let overshoot = side == .bottom ? CGPoint(x: point.x, y: point.y - 34)
                    : CGPoint(x: point.x + (side == .left ? -34 : 34), y: point.y)
                if !bubbles.containsHover(gap) || !bubbles.containsHover(overshoot) || bubbles.contains(overshoot) {
                    failures.append("hover did not forgive travel around floating controls independently of clicks")
                }
            }
            bubbles.present(size: geometry.collapsed, geometry: geometry, animated: true)
            if bubbles.quickAccessProbeInteractive { failures.append("departing floating controls still accepted input") }
            if bubbles.quickAccessProbeTrackingAreas != 0 { failures.append("departing controls retained hover tracking") }
            advance(0.06)
            if !reduceMotion, abs(bubbles.visibleFrame.width - geometry.expanded.width) > 0.5 {
                failures.append("the notch withdrew before its floating controls could rejoin it")
            }
            advance(0.95)
            if !matchesNativeFrame(bubbles.panel.frame, geometry.frame(for: geometry.collapsed)) {
                failures.append("closing retained transparent space for the floating controls")
            }
            for _ in 0..<3 {
                bubbles.present(size: geometry.expanded, geometry: geometry, animated: true, quickAccess: configuration, usesGlass: true)
                advance(0.06)
                bubbles.present(size: geometry.collapsed, geometry: geometry, animated: true)
                advance(0.04)
            }
            bubbles.present(size: geometry.expanded, geometry: geometry, animated: true, quickAccess: configuration, usesGlass: true)
            advance(1.05)
            if !bubbles.quickAccessProbeInteractive || bubbles.quickAccessProbeTrackingAreas != 1
                || !bubbles.quickAccessProbeCenters.allSatisfy(bubbles.contains) {
                failures.append("reversing the floating animation lost its final hit targets")
            }
        }
        for layout: NotchSize in [.compact, .spacious] {
            let shortGeometry = NotchGeometry(screen: screen.frame, safeAreaTop: 32,
                                              cameraWidth: 210, layout: layout)
            let shortSize = shortGeometry.expandedSize(module: .system, systemCards: 3)
            for side: NotchQuickAccessSide in [.left, .right] {
                let access = NotchQuickAccessConfiguration(side: side, actions: [.explore, .settings, .pin])
                bubbles.present(size: shortSize, geometry: shortGeometry, animated: true, quickAccess: access)
                advance(0.8)
                if bubbles.visibleFrame.size != shortSize || bubbles.contentCanvasSize != shortSize {
                    failures.append("reserving space for side buttons enlarged a short page")
                }
                if !bubbles.quickAccessProbeInteractive || bubbles.quickAccessProbeCenters.count != 3 {
                    failures.append("a short page lost its side buttons")
                }
                for point in bubbles.quickAccessProbeCenters {
                    let radius = NotchQuickAccessLayout.diameter / 2
                    let circle = CGRect(x: point.x - radius, y: point.y - radius,
                                        width: radius * 2, height: radius * 2)
                    let lowerEdge = CGPoint(x: point.x, y: point.y - radius + 1)
                    let hoverEdge = CGPoint(x: point.x, y: point.y - radius - NotchQuickAccessLayout.hoverMargin + 1)
                    if !bubbles.panel.frame.contains(circle)
                        || !bubbles.contains(lowerEdge)
                        || bubbles.panel.contentView?.hitTest(bubbles.panel.convertPoint(fromScreen: lowerEdge)) == nil
                        || !bubbles.containsHover(hoverEdge) {
                        failures.append("a side button or its hover margin escaped a short page's backing window")
                    }
                }
                let resizes = bubbles.resizeCount
                bubbles.present(size: shortSize, geometry: shortGeometry, animated: false, quickAccess: access)
                if bubbles.resizeCount != resizes {
                    failures.append("unchanged side-button padding restarted a window resize")
                }
                bubbles.present(size: shortGeometry.collapsed, geometry: shortGeometry, animated: true)
                advance(0.95)
                if !matchesNativeFrame(bubbles.panel.frame, shortGeometry.frame(for: shortGeometry.collapsed))
                    || bubbles.quickAccessProbeInteractive || bubbles.quickAccessProbeTrackingAreas != 0 {
                    failures.append("closing a short page retained side-button space or hover tracking")
                }
            }
        }
        let mixed = NotchQuickAccessConfiguration(buttons: NotchQuickAccessSide.allCases.flatMap { side in
            [NotchQuickAction.explore, .settings, .pin].map { NotchQuickButton(action: $0, side: side) }
        })
        bubbles.present(size: geometry.expanded, geometry: geometry, animated: false, quickAccess: mixed, usesGlass: true)
        advance(0.04)
        if bubbles.quickAccessProbeCenters.count != 9 || bubbles.quickAccessProbeTrackingAreas != 3
            || !bubbles.quickAccessProbeCenters.allSatisfy(bubbles.contains)
            || !screen.frame.contains(bubbles.panel.frame) {
            failures.append("simultaneous left, right and bottom shortcuts lost geometry or hit targets")
        }
        bubbles.close()
        advance(0.05)
        if bubbles.panel.isVisible || bubbles.quickAccessProbeInteractive || bubbles.quickAccessProbeTrackingAreas != 0 {
            failures.append("closing left a floating control alive")
        }
        var timerTransitions = 0
        for barHeight: CGFloat in [32, 40, 64] {
            for downloads in [false, true] {
                var timerGeometry = NotchGeometry(screen: screen.frame, safeAreaTop: 32, cameraWidth: 179,
                                                  menuBarHeight: barHeight, compactSideRoom: 100)
                let initial = timerGeometry.compactTimerGeometry(showsDownloads: downloads)
                let timerHost = NotchWindowHost(content: AnyView(Color.clear), geometry: initial,
                                                size: initial.compactActivitySize, background: surface)
                timerHost.panel.alphaValue = 0
                timerHost.panel.ignoresMouseEvents = true
                timerHost.panel.orderFrontRegardless()
                for room: CGFloat? in [100, 27, nil, 80, 0, 72, 100] {
                    timerGeometry.compactSideRoom = room
                    let next = timerGeometry.compactTimerGeometry(showsDownloads: downloads)
                    timerHost.present(size: next.compactActivitySize, geometry: next, animated: true)
                    let deadline = Date().addingTimeInterval(0.07)
                    while Date() < deadline {
                        RunLoop.current.run(until: Date().addingTimeInterval(0.008))
                        if abs(timerHost.panel.frame.maxY - screen.frame.maxY) > 0.5
                            || abs(timerHost.panel.frame.height - next.stripHeight) > 0.5
                            || abs(timerHost.contentTopOnScreen - screen.frame.maxY) > 0.5 {
                            failures.append("compact timer moved below the camera during a menu-space transition")
                            break
                        }
                    }
                    timerTransitions += 1
                }
                timerHost.close()
            }
        }
        // Following the pointer moves the resting island to another display:
        // it lands at the top of that display at once and keeps its own Space.
        var displayMoves = 0
        if let other = NSScreen.screens.first(where: { $0.frame != screen.frame }) {
            let away = NotchGeometry(screen: other.frame, safeAreaTop: other.safeAreaInsets.top,
                                     cameraWidth: other.safeAreaInsets.top > 0 ? 210 : 0)
            let traveller = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry,
                                            size: geometry.collapsed, background: surface)
            traveller.panel.alphaValue = 0
            traveller.panel.ignoresMouseEvents = true
            traveller.panel.orderFrontRegardless()
            for target in [away, geometry, away] {
                traveller.present(size: target.collapsed, geometry: target, animated: true)
                displayMoves += 1
                if !traveller.panel.isVisible || !target.screen.contains(traveller.panel.frame)
                    || !matchesNativeFrame(traveller.panel.frame, target.frame(for: target.collapsed)) {
                    failures.append("moving to another display left the island off that display's top")
                }
                if traveller.overlayProbeHolds == false {
                    failures.append("moving to another display took the island out of its own Space")
                }
            }
            traveller.close()
        }
        print("NOTCH PROBE \(failures.isEmpty ? "OK" : "FAILED") samples=\(samples) openingNativeResizes=\(openingResizes) repeatedUpdates=1000 fileDrops=\(accepted) topError=\(maxAnchorError) contentError=\(maxContentError) timerTransitions=\(timerTransitions) displayMoves=\(displayMoves)")
        failures.forEach { print($0) }
        exit(failures.isEmpty ? 0 : 1)
    }

    /// Checks native layout and animation only, without input or screen capture.
    private static func runProfileAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("NOTCH PROFILE PROBE FAILED: no display"); exit(1) }
        var failures = Set<String>()
        var samples = 0
        var transitions = 0
        for barHeight: CGFloat in [16, 22, 24, 32, 40, 64] {
            for (physical, silhouette): (Bool, NotchSilhouette) in [(false, .notch), (true, .notch), (false, .capsule)] {
                var geometry = NotchGeometry(screen: screen.frame, safeAreaTop: physical ? 32 : 0, cameraWidth: physical ? 180 : 0,
                                             menuBarHeight: barHeight, compactSideRoom: 64, silhouette: silhouette)
                geometry.quickAccessBottomInset = NotchQuickAccessLayout.gutter
                let host = NotchWindowHost(content: AnyView(Color.clear), geometry: geometry, size: geometry.collapsed, background: surface,
                                          quickAccess: { _, _ in AnyView(Color.clear) })
                host.panel.alphaValue = 0
                host.panel.ignoresMouseEvents = true
                host.panel.orderFrontRegardless()
                let music = geometry.compactMusicGeometry
                let timer = geometry.compactTimerGeometry(showsDownloads: true)
                let states: [(CGSize, Bool)] = [(geometry.collapsed, true), (music.compactActivitySize, true), (geometry.notice, true),
                    (geometry.expanded, false), (geometry.noticeSize(wingWidth: 190), true),
                    (timer.compactActivitySize, true), (geometry.peek, false), (geometry.restingSize(showsContent: false), true)]
                let shortcuts = NotchQuickAccessConfiguration(buttons: [
                    NotchQuickButton(action: .explore, side: .left),
                    NotchQuickButton(action: .settings, side: .right),
                    NotchQuickButton(action: .module(.timer), side: .bottom)])
                var previouslyCompact = true
                for animated in [false, true] {
                    for (size, compact) in states {
                        transitions += 1
                        let access = size == geometry.expanded ? shortcuts : nil
                        let from = host.targetSize
                        host.present(size: size, geometry: geometry, animated: animated, quickAccess: access)
                        var settled = false
                        host.whenSettled { settled = true }
                        let deadline = Date().addingTimeInterval(3)
                        repeat {
                            RunLoop.current.run(until: Date().addingTimeInterval(0.008))
                            samples += 1
                            let visible = host.visibleFrame
                            // A top-edge click goes by the shape the island is heading to: from the
                            // first frame it takes the edge it grows to and never the one it leaves.
                            if compact && previouslyCompact {
                                let to = geometry.frame(for: size), left = geometry.frame(for: from)
                                let top = screen.frame.maxY, margin = NotchLayout.shoulder + 2
                                if !host.containsDestination(CGPoint(x: to.midX, y: top))
                                    || (to.maxX > left.maxX + margin && !host.containsDestination(CGPoint(x: to.maxX - margin, y: top)))
                                    || (left.maxX > to.maxX + margin && host.containsDestination(CGPoint(x: left.maxX - 1, y: top))) {
                                    failures.insert("a top-edge click did not follow the shape the island is resizing to")
                                }
                            }
                            if !physical && compact && previouslyCompact && visible.height > barHeight + 0.5 {
                                failures.insert("a compact simulated transition grew below the menu bar")
                            }
                            if abs(visible.maxY - screen.frame.maxY) > 0.5 {
                                failures.insert("an opening, feedback or collapse frame detached from the screen edge")
                            }
                            if !screen.frame.insetBy(dx: -0.5, dy: -0.5).contains(host.panel.frame)
                                || !host.panel.frame.insetBy(dx: -0.5, dy: -0.5).contains(visible) {
                                failures.insert("an animated island or its shortcuts escaped the screen or backing window")
                            }
                            if abs(host.contentTopOnScreen - host.panel.frame.maxY) > 0.5
                                || !host.containsHover(CGPoint(x: screen.frame.midX, y: visible.maxY - 1)) {
                                failures.insert("resizing displaced content or lost a stationary pointer inside the notch")
                            }
                        } while !settled && Date() < deadline
                        let gutter = access == nil ? 0 : NotchQuickAccessLayout.gutter
                        let expected = geometry.frame(for: CGSize(width: size.width + gutter * 2,
                                                                   height: size.height + gutter))
                        let actual = host.panel.frame
                        if !settled || host.targetSize != size
                            || abs(actual.midX - expected.midX) > 0.5 || abs(actual.maxY - expected.maxY) > 0.5
                            || abs(actual.width - expected.width) > 1 || abs(actual.height - expected.height) > 1 {
                            failures.insert("a transition did not settle at its requested size and screen-edge position")
                        }
                        let resizes = host.resizeCount
                        for _ in 0..<10 {
                            host.present(size: size, geometry: geometry, animated: false, quickAccess: access)
                        }
                        if host.resizeCount != resizes {
                            failures.insert("pixel alignment caused unchanged presentations to resize repeatedly")
                        }
                        let visible = host.visibleFrame
                        if !physical && compact && visible.minY < screen.frame.maxY - barHeight - 0.5 {
                            failures.insert("a closed or compact simulated notch escaped the actual menu bar")
                        }
                        previouslyCompact = compact
                        if geometry.floats {
                            // Round or rounded ends between even margins, and
                            // the menu bar above the capsule still the island's.
                            let side = NotchLayout.shoulder(height: visible.height)
                            if !host.contains(CGPoint(x: visible.midX, y: visible.maxY - 0.25))
                                || !host.contains(CGPoint(x: visible.minX + side + 1, y: visible.midY))
                                || host.contains(CGPoint(x: visible.minX + side - 1, y: visible.midY)) {
                                failures.insert("a capsule lost its ends or the menu bar above it")
                            }
                            continue
                        }
                        let shoulder = min(NotchLayout.shoulder, visible.height * 0.28)
                        if !host.contains(CGPoint(x: visible.minX + shoulder, y: visible.maxY - 0.25))
                            || host.contains(CGPoint(x: visible.minX + shoulder, y: visible.minY + 0.25)) {
                            failures.insert("a physical or simulated notch lost its attached shoulders or rounded lower corners")
                        }
                    }
                }
                let position = host.panel.frame
                host.panel.setFrameOrigin(CGPoint(x: position.minX + 20, y: position.minY - 10))
                host.present(size: geometry.restingSize(showsContent: false), geometry: geometry, animated: false)
                if host.panel.frame != position {
                    failures.insert("an external window move was not restored to the notch's screen-edge position")
                }
                host.close()
                if host.panel.isVisible { failures.insert("closing left the test window visible") }
            }
        }
        print("NOTCH PROFILE PROBE \(failures.isEmpty ? "OK" : "FAILED") samples=\(samples) transitions=\(transitions) menuHeights=6")
        failures.sorted().forEach { print($0) }
        exit(failures.isEmpty ? 0 : 1)
    }
}
#endif
