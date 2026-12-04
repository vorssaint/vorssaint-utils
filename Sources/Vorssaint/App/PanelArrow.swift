// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore

/// The small arrow that joins the menu bar panel to its icon, which Settings
/// can hide (#4676).
///
/// NSPopover has no public way to do it. Its `shouldHideAnchor` does, but
/// AppKit reads it when the popover opens: an open popover keeps the corner
/// mask, the outline and the glass path its frame built then, and the corner
/// mask is what clips the panel's own surface. Everything below reaches those
/// through private names and checks each one first. Where one is missing the
/// change waits for the next time the panel opens.
enum PanelArrow {
    private static let hideSelector = NSSelectorFromString("setShouldHideAnchor:")
    private static let hiddenSelector = NSSelectorFromString("shouldHideAnchor")
    private static let retileSelector = NSSelectorFromString("tileAndSetWindowShape:")
    private static let outlineSelector = NSSelectorFromString("_copyFrameMaskPathInRect:")
    private static let glassPathSelector = NSSelectorFromString("_setPath:")
    private static let maskChangedSelector = NSSelectorFromString("_cornerMaskChanged")
    private static let cacheNames = ["_cachedMaskImage", "_cachedCornerImage", "_cachedCornerPath"]
    private static let anchorSelectors = ["anchorSize", "setAnchorSize:", "anchorPoint", "setAnchorPoint:",
                                          "anchorEdge"].map(NSSelectorFromString)

    /// Settings only offers the switch where the popover can hide its arrow.
    static var canHide: Bool {
        NSPopover.instancesRespond(to: hideSelector) && NSPopover.instancesRespond(to: hiddenSelector)
    }

    /// Popovers that were ever told to hide the arrow. AppKit draws it unless
    /// told otherwise, so one that never hid it is left alone, and nothing
    /// private runs while the switch keeps its default.
    private static let touched = NSHashTable<NSPopover>.weakObjects()

    static func setHidden(_ hidden: Bool, on popover: NSPopover) {
        guard canHide, hidden || touched.contains(popover) else { return }
        touched.add(popover)
        popover.setValue(hidden, forKey: "shouldHideAnchor")
    }

    static func isHidden(_ popover: NSPopover) -> Bool {
        guard canHide, touched.contains(popover) else { return false }
        return (popover.value(forKey: "shouldHideAnchor") as? Bool) ?? false
    }

    private typealias CopyOutline = @convention(c) (AnyObject, Selector, NSRect) -> Unmanaged<CGPath>?
    private typealias Retile = @convention(c) (AnyObject, Selector, Bool) -> Void

    /// The private pieces of an open popover that draw its outline.
    private struct Frame {
        let view: NSView
        let window: NSWindow
        let data: AnyObject
        let caches: [Ivar]
        let glass: NSView
        let copyOutline: CopyOutline
        let retileImp: Retile

        func outline(in rect: NSRect) -> CGPath? {
            copyOutline(view, PanelArrow.outlineSelector, rect)?.takeRetainedValue()
        }

        func retile() { retileImp(view, PanelArrow.retileSelector, true) }

        /// Sets the corner mask, or clears it with nil so AppKit builds its
        /// own the next time the window asks.
        func setMask(_ mask: NSImage?, outline: CGPath?) {
            object_setIvarWithStrongDefault(data, caches[0], mask)
            object_setIvarWithStrongDefault(data, caches[1], nil)
            object_setIvarWithStrongDefault(data, caches[2], outline)
            window.perform(PanelArrow.maskChangedSelector)
            window.invalidateShadow()
        }
    }

    private static func frame(of popover: NSPopover) -> Frame? {
        guard popover.isShown,
              let view = popover.contentViewController?.view.superview,
              anchorSelectors.allSatisfy({ view.responds(to: $0) }),
              let window = view.window, window.responds(to: maskChangedSelector),
              let dataIvar = class_getInstanceVariable(type(of: view), "_privatePopoverFrameData"),
              let data = object_getIvar(view, dataIvar) as AnyObject?,
              let outline = class_getInstanceMethod(type(of: view), outlineSelector),
              let retile = class_getInstanceMethod(type(of: view), retileSelector),
              let glass = view.subviews.first(where: { $0.responds(to: glassPathSelector) }) else { return nil }
        let caches = cacheNames.compactMap { class_getInstanceVariable(type(of: data), $0) }
        guard caches.count == cacheNames.count else { return nil }
        return Frame(view: view, window: window, data: data, caches: caches, glass: glass,
                     copyOutline: unsafeBitCast(method_getImplementation(outline), to: CopyOutline.self),
                     retileImp: unsafeBitCast(method_getImplementation(retile), to: Retile.self))
    }

    /// Whether an open popover can be redrawn in place.
    static func canRedraw(_ popover: NSPopover) -> Bool { frame(of: popover) != nil }

    /// Draws an open popover again for its current `shouldHideAnchor`. False
    /// when a piece is missing, so nothing changed.
    @discardableResult
    static func redraw(_ popover: NSPopover) -> Bool {
        guard let frame = frame(of: popover) else { return false }
        frame.retile()
        if let outline = frame.outline(in: frame.view.bounds) {
            frame.glass.perform(glassPathSelector, with: outline)
        }
        frame.setMask(nil, outline: nil)
        return true
    }

    /// Gives the glass the whole outline, arrow included. Through an animation
    /// the corner mask alone trims it each frame: a new glass path per frame
    /// makes the glass render again every time, which is most of what the
    /// animation would otherwise cost.
    static func spreadGlass(_ popover: NSPopover) {
        guard let frame = frame(of: popover), !isHidden(popover),
              let outline = frame.outline(in: frame.view.bounds) else { return }
        frame.glass.perform(glassPathSelector, with: outline)
    }

    /// Masks an open popover to its outline with the arrow at `scale` of its
    /// size, for one frame of an animation. The arrow must not be hidden.
    static func drawArrow(_ popover: NSPopover, scale: CGFloat) -> Bool {
        guard let frame = frame(of: popover), !isHidden(popover),
              let size = (frame.view.value(forKey: "anchorSize") as? NSValue)?.sizeValue,
              let point = (frame.view.value(forKey: "anchorPoint") as? NSValue)?.pointValue,
              let edge = (frame.view.value(forKey: "anchorEdge") as? NSNumber)?.uintValue,
              let step = arrowStep(scale: scale, size: size, point: point, bounds: frame.view.bounds,
                                   edge: NSRectEdge(rawValue: edge)) else { return false }
        frame.view.setValue(NSValue(size: step.size), forKey: "anchorSize")
        frame.view.setValue(NSValue(point: step.point), forKey: "anchorPoint")
        let outline = frame.outline(in: step.rect)
        frame.view.setValue(NSValue(size: size), forKey: "anchorSize")
        frame.view.setValue(NSValue(point: point), forKey: "anchorPoint")
        guard let outline else { return false }
        let mask = NSImage(size: frame.view.bounds.size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(outline)
            context.fillPath()
            return true
        }
        frame.setMask(mask, outline: outline)
        return true
    }

    struct ArrowStep: Equatable {
        let size: NSSize
        let point: NSPoint
        let rect: NSRect
    }

    /// The arrow at `scale` of its size, with the panel body staying put. The
    /// frame insets the panel by the arrow's height, so a smaller arrow gets a
    /// rect pulled in by the height it gave up, and its point slides back
    /// along the edge by the same amount. Only the top and bottom edges are
    /// handled, which is where a menu bar panel hangs.
    static func arrowStep(scale: CGFloat, size: NSSize, point: NSPoint, bounds: NSRect,
                          edge: NSRectEdge?) -> ArrowStep? {
        guard moves(along: edge), size.height > 0 else { return nil }
        // At zero AppKit draws no arrow and no inset at all.
        let scale = min(max(scale, 0.05), 1)
        let inset = size.height * (1 - scale)
        return ArrowStep(size: NSSize(width: size.width * scale, height: size.height * scale),
                         point: NSPoint(x: point.x - inset, y: point.y),
                         rect: bounds.insetBy(dx: inset, dy: inset))
    }

    static func moves(along edge: NSRectEdge?) -> Bool { edge == .minY || edge == .maxY }

    /// Eases in and out, so the arrow leaves and lands softly.
    static func eased(_ linear: Double) -> Double {
        let t = min(max(linear, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

/// Grows the arrow out of the panel's edge, or sinks it in, over 0.2 s. Each
/// frame is AppKit's own outline with a smaller arrow, and the last hands
/// over to the mask AppKit builds for the new setting.
final class PanelArrowMorph {
    static let duration: CFTimeInterval = 0.2

    private let popover: NSPopover
    /// Whether the panel is still showing and not on its way somewhere else.
    private let canContinue: () -> Bool
    private var link: CADisplayLink?
    private var scale: CGFloat = 1
    private var from: CGFloat = 1
    private var target: CGFloat = 1
    private var start: CFTimeInterval = 0

    init(popover: NSPopover, canContinue: @escaping () -> Bool) {
        self.popover = popover
        self.canContinue = canContinue
    }

    var isRunning: Bool { link != nil }

    /// Moves the arrow toward `shown`. A second call while it moves turns it
    /// around from where it is. False when the popover cannot be drawn this
    /// way; nothing has changed then.
    func run(toShown shown: Bool) -> Bool {
        guard PanelArrow.canRedraw(popover), let view = popover.contentViewController?.view.superview,
              PanelArrow.moves(along: edge(of: view)) else { return false }
        from = isRunning ? scale : (PanelArrow.isHidden(popover) ? 0 : 1)
        scale = from
        target = shown ? 1 : 0
        start = CACurrentMediaTime()
        // The frames draw a real arrow, only smaller.
        PanelArrow.setHidden(false, on: popover)
        PanelArrow.spreadGlass(popover)
        if link == nil {
            let link = view.displayLink(target: Target(morph: self), selector: #selector(Target.fire(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        return true
    }

    /// Stops where it is. The caller sets the arrow it wants next.
    func stop() {
        link?.invalidate()
        link = nil
    }

    deinit { link?.invalidate() }

    private func edge(of view: NSView) -> NSRectEdge? {
        (view.value(forKey: "anchorEdge") as? NSNumber).flatMap { NSRectEdge(rawValue: $0.uintValue) }
    }

    private func step() {
        guard canContinue() else { finish(); return }
        let linear = (CACurrentMediaTime() - start) / Self.duration
        scale = from + (target - from) * CGFloat(PanelArrow.eased(linear))
        guard linear < 1, PanelArrow.drawArrow(popover, scale: scale) else { finish(); return }
    }

    private func finish() {
        stop()
        scale = target
        PanelArrow.setHidden(target == 0, on: popover)
        PanelArrow.redraw(popover)
    }

    /// A display link retains its target. The morph is held weakly, so the
    /// link does not keep it alive.
    private final class Target: NSObject {
        weak var morph: PanelArrowMorph?
        init(morph: PanelArrowMorph) { self.morph = morph }
        @objc func fire(_ link: CADisplayLink) { morph?.step() }
    }
}
