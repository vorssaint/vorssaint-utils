// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The switch that hides the arrow joining the menu bar panel to its icon,
/// and how an open panel is drawn again when it changes.
enum PanelArrowTests {
    static func run(_ expect: (Bool, String) -> Void) {
        expect(Defaults.registeredDefaults[DefaultsKey.menuBarPanelArrow] as? Bool == true,
               "the panel keeps its arrow until someone turns it off")
        expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.menuBarPanelArrow),
               "the arrow setting travels in settings backups")
        stepChecks(expect)
        easingChecks(expect)
        MainActor.assumeIsolated {
            defaultChecks(expect)
            liveChecks(expect)
        }
    }

    @MainActor private static func defaultChecks(_ expect: (Bool, String) -> Void) {
        guard PanelArrow.canHide else { return }
        let untouched = NSPopover()
        // Set behind PanelArrow's back, so any call from it would show.
        untouched.setValue(true, forKey: "shouldHideAnchor")
        PanelArrow.setHidden(false, on: untouched)
        expect(untouched.value(forKey: "shouldHideAnchor") as? Bool == true && !PanelArrow.isHidden(untouched),
               "a popover that never hid its arrow is left alone")
        let hidden = NSPopover()
        PanelArrow.setHidden(true, on: hidden)
        let wasHidden = PanelArrow.isHidden(hidden)
        PanelArrow.setHidden(false, on: hidden)
        expect(wasHidden && hidden.value(forKey: "shouldHideAnchor") as? Bool == false,
               "a popover that hid its arrow gets it back")
    }

    private static func stepChecks(_ expect: (Bool, String) -> Void) {
        let size = NSSize(width: 27.5, height: 13)
        let point = NSPoint(x: 173, y: 9)
        let bounds = NSRect(x: 0, y: 0, width: 346, height: 446)
        let full = PanelArrow.arrowStep(scale: 1, size: size, point: point, bounds: bounds, edge: .maxY)
        expect(full == PanelArrow.ArrowStep(size: size, point: point, rect: bounds),
               "a full arrow is drawn exactly as AppKit placed it")
        let half = PanelArrow.arrowStep(scale: 0.5, size: size, point: point, bounds: bounds, edge: .maxY)
        expect(half?.size == NSSize(width: 13.75, height: 6.5),
               "a half-grown arrow is half as wide and half as tall")
        expect(half.map { $0.rect.maxY - $0.size.height == bounds.maxY - size.height
                          && $0.rect.minX + $0.size.height == bounds.minX + size.height } == true,
               "a smaller arrow leaves the panel's edges where the full one put them")
        expect(half?.point == NSPoint(x: 166.5, y: 9),
               "a smaller arrow keeps its place along the edge of the smaller rect")
        expect(PanelArrow.arrowStep(scale: 0.5, size: size, point: point, bounds: bounds, edge: .minY) != nil,
               "a panel that opens upward animates its arrow too")
        expect(PanelArrow.arrowStep(scale: 0.5, size: size, point: point, bounds: bounds, edge: .minX) == nil
               && PanelArrow.arrowStep(scale: 0.5, size: size, point: point, bounds: bounds, edge: nil) == nil,
               "an arrow on a side edge is left to change at once")
        expect(PanelArrow.arrowStep(scale: 0, size: size, point: point, bounds: bounds, edge: .maxY)
                .map { $0.size.height > 0 } == true,
               "the last frames still ask for an arrow, since AppKit drops the inset for none")
        expect(PanelArrow.arrowStep(scale: 2, size: size, point: point, bounds: bounds, edge: .maxY) == full,
               "an arrow never grows past its own size")
    }

    private static func easingChecks(_ expect: (Bool, String) -> Void) {
        expect(PanelArrow.eased(0) == 0 && PanelArrow.eased(1) == 1 && abs(PanelArrow.eased(0.5) - 0.5) < 1e-9,
               "the arrow's motion starts and lands exactly")
        let samples = stride(from: 0.0, through: 1.0, by: 0.05).map(PanelArrow.eased)
        expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 },
               "the arrow never moves back while it grows or sinks")
        expect(PanelArrow.eased(-1) == 0 && PanelArrow.eased(3) == 1,
               "a late or early frame still lands on the ends")
    }

    @MainActor private static func liveChecks(_ expect: (Bool, String) -> Void) {
        _ = NSApplication.shared
        let previousPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.accessory)
        let anchor = NSWindow(contentRect: NSRect(x: 200, y: 500, width: 400, height: 40),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        anchor.isReleasedWhenClosed = false
        anchor.alphaValue = 0
        anchor.orderFrontRegardless()
        let popover = NSPopover()
        popover.animates = false
        if #available(macOS 26.0, *) { popover.hasFullSizeContent = true }
        let content = NSViewController()
        content.view = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        popover.contentViewController = content
        defer {
            popover.close()
            anchor.close()
            NSApp.setActivationPolicy(previousPolicy)
        }
        func settle(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
            let deadline = Date().addingTimeInterval(seconds)
            repeat {
                RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.01)))
                if done() { return }
            } while Date() < deadline
        }
        PanelArrow.setHidden(false, on: popover)
        popover.show(relativeTo: NSRect(x: 190, y: 10, width: 20, height: 20), of: anchor.contentView!,
                     preferredEdge: .minY)
        popover.contentViewController?.view.window?.alphaValue = 0
        settle(0.2)
        guard PanelArrow.canHide, PanelArrow.canRedraw(popover) else {
            let morph = PanelArrowMorph(popover: popover) { true }
            expect(!PanelArrow.redraw(popover) && !morph.run(toShown: false) && !morph.isRunning,
                   "without the pieces to redraw an open panel, nothing is touched until it opens again")
            return
        }
        guard let frame = popover.contentViewController?.view.superview, let window = frame.window else {
            expect(false, "a shown popover has a frame view in a window")
            return
        }

        // Where the corner mask is opaque in a column, from the top: the
        // window shows only what the mask lets through.
        func maskTop(atX x: CGFloat) -> CGFloat? {
            let maskSelector = NSSelectorFromString("_cornerMask")
            guard window.responds(to: maskSelector),
                  let mask = window.perform(maskSelector)?.takeUnretainedValue() as? NSImage else { return nil }
            let size = window.frame.size
            let width = Int(size.width), height = Int(size.height)
            // An RGBA bitmap: a drawing-handler image gets no CGContext from
            // an alpha-only one and draws nothing.
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            mask.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            let column = min(max(Int(x), 0), width - 1)
            for row in 0..<height where data[(row * width + column) * 4 + 3] > 127 {
                return size.height - CGFloat(row)
            }
            return nil
        }
        let arrowX = (frame.value(forKey: "anchorPoint") as? NSValue)?.pointValue.x ?? 0
        let sideX = frame.bounds.maxX - 40
        let shownTop = maskTop(atX: arrowX), bodyTop = maskTop(atX: sideX)
        expect(shownTop != nil && bodyTop != nil && shownTop! > bodyTop! + 8,
               "an open panel with its arrow is clipped to an outline that rises at the arrow")

        PanelArrow.setHidden(true, on: popover)
        expect(PanelArrow.redraw(popover), "an open panel is drawn again in place")
        settle(0.05)
        expect(maskTop(atX: arrowX) == bodyTop && maskTop(atX: sideX) == bodyTop,
               "turning the arrow off takes it off a panel that is already open")
        PanelArrow.setHidden(false, on: popover)
        PanelArrow.redraw(popover)
        settle(0.05)
        expect(maskTop(atX: arrowX) == shownTop && maskTop(atX: sideX) == bodyTop,
               "turning it back on brings the arrow back without moving the panel")

        let size = frame.value(forKey: "anchorSize") as? NSValue
        let point = frame.value(forKey: "anchorPoint") as? NSValue
        expect(PanelArrow.drawArrow(popover, scale: 0.5), "an open panel can draw a half-grown arrow")
        let halfTop = maskTop(atX: arrowX)
        expect(halfTop.map { $0 > bodyTop! && $0 < shownTop! } == true && maskTop(atX: sideX) == bodyTop,
               "a half-grown arrow stands between none and the full one, and the panel stays put")
        expect(frame.value(forKey: "anchorSize") as? NSValue == size
               && frame.value(forKey: "anchorPoint") as? NSValue == point,
               "drawing a frame leaves AppKit's arrow size and place as they were")

        let morph = PanelArrowMorph(popover: popover) { popover.isShown }
        expect(morph.run(toShown: false) && morph.isRunning, "turning the arrow off on an open panel animates it")
        var tops: [CGFloat] = []
        settle(1) {
            if let top = maskTop(atX: arrowX) { tops.append(top) }
            return !morph.isRunning
        }
        // A runner with no display to drive the link never draws a frame;
        // the frames themselves are checked above.
        guard !tops.allSatisfy({ $0 == shownTop }) else {
            morph.stop()
            return
        }
        expect(tops.contains { $0 > bodyTop! && $0 < shownTop! },
               "the arrow passes through smaller sizes on its way down")
        expect(!morph.isRunning && PanelArrow.isHidden(popover) && maskTop(atX: arrowX) == bodyTop,
               "the animation ends on AppKit's own outline without the arrow")

        expect(morph.run(toShown: true), "the arrow can grow back")
        settle(0.08)
        let turnedAt = maskTop(atX: arrowX) ?? 0
        expect(morph.isRunning && morph.run(toShown: false), "a second change while it moves turns it around")
        var afterTurn: [CGFloat] = []
        settle(1) {
            if let top = maskTop(atX: arrowX) { afterTurn.append(top) }
            return !morph.isRunning
        }
        expect(afterTurn.allSatisfy { $0 <= turnedAt + 1 },
               "a turned-around arrow sinks from where it was, without jumping back to full size")
        expect(PanelArrow.isHidden(popover) && maskTop(atX: arrowX) == bodyTop,
               "the arrow ends where the last change asked")

        let cutShort = PanelArrowMorph(popover: popover) { false }
        expect(cutShort.run(toShown: true), "an animation starts while the panel is open")
        settle(1) { !cutShort.isRunning }
        expect(!cutShort.isRunning && !PanelArrow.isHidden(popover),
               "a panel that starts closing gets the new arrow at once")
    }
}
