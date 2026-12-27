// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore

/// The transform is relative to the backing layer's anchor, which can differ
/// between the flipped host and AppKit's unflipped popover frame.
enum MenuPanelGeometry {
    static func transform(scale: CGFloat, tipX: CGFloat, frame: CGRect,
                          anchor: CGPoint, flipped: Bool) -> CATransform3D {
        let x = min(frame.width, max(0, tipX - frame.minX))
        let top: CGFloat = flipped ? 0 : 1
        var transform = CATransform3DMakeScale(scale, scale, 1)
        transform.m41 = (x - frame.width * anchor.x) * (1 - scale)
        transform.m42 = frame.height * (top - anchor.y) * (1 - scale)
        return transform
    }
}

/// Card and mark have independent timing. Retargeting starts with the last
/// rendered sample, including the delayed opacity and the stretch.
struct MenuPanelPose {
    var flight: CGFloat
    var stretch: CGFloat
    var scale: CGFloat
    var opacity: CGFloat

    static let closedScale: CGFloat = 0.001
    static let closed = Self(flight: 0, stretch: 0, scale: closedScale, opacity: 0)
    static let open = Self(flight: 1, stretch: 0, scale: 1, opacity: 1)

    /// Overdamped spring curve (`mass: 1.0, stiffness: 335.0, damping: 44.0`).
    private static func overdampedSpring(_ tau: CGFloat) -> CGFloat {
        let t = max(0, tau)
        let r1: CGFloat = -9.7934443977
        let r2: CGFloat = -34.2065556023
        return 1 - (r2 * exp(r1 * t) - r1 * exp(r2 * t)) / (r2 - r1)
    }

    /// Standard ease-in-out cubic-bezier `(0.42, 0.0, 0.58, 1.0)`.
    private static func cubicBezierEaseInOut(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        if x <= 0 || x >= 1 { return x }
        let ax: CGFloat = 3 * 0.42 - 3 * 0.58 + 1
        let bx: CGFloat = 3 * 0.58 - 6 * 0.42
        let cx: CGFloat = 3 * 0.42
        var s = x
        for _ in 0..<6 {
            let err = ((ax * s + bx) * s + cx) * s - x
            let dx = (3 * ax * s + 2 * bx) * s + cx
            guard abs(dx) > 1e-6 else { break }
            s = min(1, max(0, s - err / dx))
        }
        return (3 - 2 * s) * s * s
    }

    func sample(opening: Bool, time: CGFloat) -> Self {
        if time <= 0 { return self }
        if time >= 1 { return opening ? .open : .closed }
        if opening {
            // Panel blooms over 0.57s on the overdamped spring (1.2x) from 0.001 to 1.0.
            let openDuration: CGFloat = 0.57
            let panel = Self.overdampedSpring(time * openDuration * 1.2)
                / Self.overdampedSpring(openDuration * 1.2)
            // Mark arrives over 0.38667s using a quartic ease-out curve.
            let arrivalRatio: CGFloat = (0.58 / 1.5) / openDuration
            let u = min(1, time / arrivalRatio)
            let travel = 1 - pow(1 - u, 4) * (1 + 4 * u)
            return Self(flight: flight + (1 - flight) * travel,
                        stretch: 0,
                        scale: scale + (1 - scale) * panel,
                        opacity: opacity + (1 - opacity) * panel)
        }
        // Retract both mark and card together over 0.41s, fading out across the tail.
        let p = Self.cubicBezierEaseInOut(time)
        let fade = min(1, max(0, (0.85 - p) / 0.55))
        return Self(flight: flight * (1 - p),
                    stretch: 0,
                    scale: Self.closedScale + (scale - Self.closedScale) * (1 - p),
                    opacity: opacity * fade)
    }

    func iconFrame(from start: CGRect, to end: CGRect) -> CGRect {
        let width = start.width + (end.width - start.width) * flight
        let height = (start.height + (end.height - start.height) * flight) * (1 + stretch)
        return CGRect(x: start.midX + (end.midX - start.midX) * flight - width / 2,
                      y: start.midY + (end.midY - start.midY) * flight - height / 2,
                      width: width, height: height)
    }
}

/// AppKit owns the live material and event handling. Its card and the
/// click-through flight surface occupy separate windows because the native
/// popover clips everything outside its balloon, including the menu bar gap.
final class MenuPanelTransition {
    var motionEnabled: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private weak var status: StatusItemController?
    private weak var window: NSWindow?
    private weak var avatar: MenuPanelAvatar.ImageView?
    private var bridge: NSPanel?
    private let mark = CALayer()
    private let artwork = CALayer()
    private var displayLink: CADisplayLink?
    private var advance: ((TimeInterval) -> Void)?
    private var linked = false
    private var awaitingDeparture = false
    private var tipX: CGFloat = 0
    private var pose = MenuPanelPose.closed
    private var activeStartPose: MenuPanelPose?
    private var activeOpening = true
    private var activeBegan: CFTimeInterval = 0
    private var activeDuration: CFTimeInterval = 0
    private var animatedFrame = CGRect.zero
    private var activeFrameRateRange = CAFrameRateRange.default
    private var resizeObserver: NSObjectProtocol?
    private var source = CGRect.zero
    private var destination = CGRect.zero
    private var restoreCard: (() -> Void)?
    private var restoreMask: (() -> Void)?
    private var correctedSlot = false

    deinit {
        displayLink?.invalidate()
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
    }

    /// AppKit may block while attaching the hosting controller. Record the
    /// pending departure while keeping the native icon steady in the menu bar
    /// until the compositor bridge is ready to take over.
    func lift(_ status: StatusItemController) {
        guard motionEnabled, status.visiblePanelIcon != nil else { return }
        reset()
        self.status = status
        awaitingDeparture = true
    }

    func present(_ window: NSWindow, status: StatusItemController,
                 main: Bool, animated: Bool, tipX: CGFloat) {
        if self.status !== status || !main || !animated { reset() }
        self.status = status
        self.window = window
        self.tipX = tipX
        linked = main && status.panelIconFrame != nil
        correctedSlot = abs((status.panelIconFrame?.midX ?? tipX) - tipX) > 2
        // Leave an unobstructed strip between the bar and the rounded card.
        // A resize of the SwiftUI host keeps the inset pinned to the top.
        if let content = window.contentView, let surface = content.superview {
            surface.wantsLayer = true
            let originalShadow = window.hasShadow
            window.hasShadow = false
            if let layer = surface.layer {
                let original = layer.mask
                restoreMask = { [weak layer, weak window] in
                    layer?.mask = original
                    window?.hasShadow = originalShadow
                }
                let mask = CALayer()
                var card = layer.bounds
                let gap: CGFloat = 14
                card.size.height -= gap
                if layer.isGeometryFlipped { card.origin.y += gap }
                mask.frame = card
                mask.backgroundColor = NSColor.black.cgColor
                mask.cornerRadius = 22
                mask.cornerCurve = .continuous
                mask.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                layer.mask = mask
            } else {
                restoreMask = { [weak window] in window?.hasShadow = originalShadow }
            }
        }
        if animated {
            animate(opening: true)
        } else {
            pose = .open
            status.setIconDetached(linked)
            status.updateSlotArrow(flight: 1)
        }
    }

    func switchAnchor(main: Bool) {
        stop()
        finishFlight()
        pose = .open
        awaitingDeparture = false
        linked = main && status?.panelIconFrame != nil
        correctedSlot = false
        status?.setIconDetached(linked, animated: !main && motionEnabled)
        status?.updateSlotArrow(flight: 1)
    }

    func dismiss(_ window: NSWindow, tipX: CGFloat, completion: @escaping () -> Void) {
        guard motionEnabled, window === self.window else {
            completion()
            return
        }
        self.tipX = linked && !correctedSlot ? status?.panelIconFrame?.midX ?? tipX : tipX
        animate(opening: false, completion: completion)
    }

    func reopen(_ window: NSWindow) -> Bool {
        guard linked, window === self.window, motionEnabled, displayLink != nil else { return false }
        animate(opening: true)
        return true
    }

    func reset() {
        stop()
        status?.setIconDetached(false)
        awaitingDeparture = false
        if let bridge {
            status?.button?.window?.displayIfNeeded()
            bridge.alphaValue = 0
            CATransaction.flush()
        }
        finishFlight()
        restoreMask?()
        restoreMask = nil
        window = nil
        status = nil
        linked = false
        pose = .closed
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
        advance = nil
        activeStartPose = nil
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
            self.resizeObserver = nil
        }
    }

    private func attachCardTransformAnimation(window: NSWindow, surfaceLayer: CALayer) {
        guard let start = activeStartPose, activeDuration > 0 else { return }
        let frame = window.frame
        animatedFrame = frame
        if let mask = surfaceLayer.mask {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var card = surfaceLayer.bounds
            let gap: CGFloat = 14
            card.size.height -= gap
            if surfaceLayer.isGeometryFlipped { card.origin.y += gap }
            mask.frame = card
            CATransaction.commit()
        }
        let samples = Int(ceil(activeDuration * Double(max(60, activeFrameRateRange.preferred ?? 60))))
        let cardPath = CAKeyframeAnimation(keyPath: "transform")
        let anchor = surfaceLayer.anchorPoint
        let flipped = surfaceLayer.isGeometryFlipped
        cardPath.values = (0...samples).map { i -> NSValue in
            let sample = start.sample(opening: activeOpening, time: CGFloat(i) / CGFloat(samples))
            return NSValue(caTransform3D: MenuPanelGeometry.transform(scale: sample.scale,
                                                                       tipX: tipX,
                                                                       frame: frame,
                                                                       anchor: anchor,
                                                                       flipped: flipped))
        }
        cardPath.duration = activeDuration
        cardPath.beginTime = activeBegan
        cardPath.fillMode = .both
        cardPath.isRemovedOnCompletion = false
        cardPath.preferredFrameRateRange = activeFrameRateRange
        surfaceLayer.add(cardPath, forKey: "cardTransform")
    }

    private func finishFlight() {
        mark.removeAllAnimations()
        mark.removeFromSuperlayer()
        artwork.removeAllAnimations()
        artwork.removeFromSuperlayer()
        artwork.contents = nil
        bridge?.orderOut(nil)
        bridge = nil
        avatar?.isHidden = false
        avatar = nil
        restoreCard?()
        restoreCard = nil
    }

    private func animate(opening: Bool, completion: (() -> Void)? = nil) {
        if let activeStart = activeStartPose, activeDuration > 0 {
            let elapsed = max(0, CACurrentMediaTime() - activeBegan)
            let t = min(1, CGFloat(elapsed / activeDuration))
            pose = activeStart.sample(opening: activeOpening, time: t)
        }
        stop()
        guard let window, let screen = window.screen, let content = window.contentView else {
            completion?()
            return
        }
        let surface = content.superview ?? content
        if restoreCard == nil {
            content.layoutSubtreeIfNeeded()
            let backed = surface.wantsLayer
            surface.wantsLayer = true
            let original = surface.layer?.transform ?? CATransform3DIdentity
            restoreCard = { [weak surface] in
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                surface?.layer?.removeAnimation(forKey: "cardTransform")
                surface?.layer?.transform = original
                if !backed { surface?.wantsLayer = false }
                CATransaction.commit()
            }
            if linked { prepareFlight(window, content: content) }
        }
        let start = pose
        let distance = opening
            ? max(1 - start.flight, 1 - start.opacity)
            : max(start.flight, start.opacity)
        let duration = (opening ? 0.57 : 0.41) * max(0.24, sqrt(distance))
        mark.removeAnimation(forKey: "flight")
        surface.layer?.removeAnimation(forKey: "cardTransform")
        render(start, syncTransforms: true)
        // AppKit composites the status cell separately. Hold the flight at
        // its first sample for one refresh while the empty cell is committed.
        // An interrupted trajectory already owns the cell and needs no delay.
        let maxFPS = Float(max(60, screen.maximumFramesPerSecond))
        let frameRateRange = CAFrameRateRange(minimum: min(80, maxFPS), maximum: maxFPS, preferred: maxFPS)
        let handoff = awaitingDeparture ? 1.0 / Double(maxFPS) : 0
        let began = CACurrentMediaTime() + handoff
        activeStartPose = start
        activeOpening = opening
        activeBegan = began
        activeDuration = duration
        activeFrameRateRange = frameRateRange
        let samples = Int(ceil(duration * Double(maxFPS)))
        if let surfaceLayer = surface.layer {
            attachCardTransformAnimation(window: window, surfaceLayer: surfaceLayer)
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: nil
            ) { [weak self, weak window, weak surfaceLayer] _ in
                guard Thread.isMainThread, let self, let window, let surfaceLayer else { return }
                let frame = window.frame
                if frame.size != self.animatedFrame.size || abs(frame.minX - self.animatedFrame.minX) > 0.5 {
                    self.attachCardTransformAnimation(window: window, surfaceLayer: surfaceLayer)
                }
            }
        }
        if let bridge {
            // Hand the whole path to the compositor. AppKit can suspend the
            // main thread when a metric refreshes or the card reaches zero
            // opacity. The mark must still travel all the way to the cell.
            let path = CAKeyframeAnimation(keyPath: "transform")
            path.values = (0...samples).map { i -> NSValue in
                let sample = start.sample(opening: opening, time: CGFloat(i) / CGFloat(samples))
                let rect = sample.iconFrame(from: source, to: destination)
                return NSValue(caTransform3D: markTransform(rect, in: bridge))
            }
            path.duration = duration
            path.beginTime = began
            path.fillMode = .both
            path.isRemovedOnCompletion = false
            path.preferredFrameRateRange = frameRateRange
            mark.add(path, forKey: "flight")
            CATransaction.flush()
        }
        if awaitingDeparture {
            awaitingDeparture = false
            status?.updateSlotArrow(flight: 0, force: true)
            status?.button?.window?.displayIfNeeded()
            CATransaction.flush()
        }
        advance = { [weak self, weak window, weak surface] timestamp in
            guard let self else { return }
            if let window, let surfaceLayer = surface?.layer {
                let frame = window.frame
                if frame.size != self.animatedFrame.size || abs(frame.minX - self.animatedFrame.minX) > 0.5 {
                    self.attachCardTransformAnimation(window: window, surfaceLayer: surfaceLayer)
                }
            }
            let time = max(0, timestamp - began) / duration
            self.render(start.sample(opening: opening, time: time), syncTransforms: false)
            if time >= 1 {
                self.stop()
                if opening { self.finishFlight() }
                completion?()
            }
        }
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        displayLink = link
        link.preferredFrameRateRange = frameRateRange
        link.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        guard link === displayLink else { return }
        advance?(link.targetTimestamp)
    }

    private func prepareFlight(_ window: NSWindow, content: NSView) {
        guard let avatar = findAvatar(in: content), let image = avatar.image,
              let slot = status?.panelIconFrame, let screen = window.screen else {
            bridge?.orderOut(nil)
            bridge = nil
            status?.setIconDetached(true)
            awaitingDeparture = false
            status?.updateSlotArrow(flight: 1)
            return
        }
        self.avatar = avatar
        // A corrected click on a mirrored bar beats the stale button window.
        // Otherwise use the live cell, even if the menu bar shuffled at rest.
        source = slot.offsetBy(dx: tipX - slot.midX, dy: 0)
        if !screen.frame.intersects(source) {
            source.origin.y = screen.visibleFrame.maxY + (NSStatusBar.system.thickness - slot.height) / 2
        }
        let header = window.convertToScreen(avatar.convert(avatar.bounds, to: nil))
        destination = header.insetBy(dx: 0, dy: max(0, (header.height - image.size.height) / 2))
        let frame = window.frame.union(source).union(destination).insetBy(dx: -2, dy: -2)
        avatar.isHidden = true
        makeBridge(frame: frame, screen: screen, image: image)
    }

    private func makeBridge(frame: CGRect, screen: NSScreen, image: NSImage) {
        let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces, .ignoresCycle]
        panel.level = .popUpMenu
        panel.setFrame(frame, display: false)
        panel.contentView?.wantsLayer = true
        artwork.speed = 1
        artwork.timeOffset = 0
        artwork.contentsScale = screen.backingScaleFactor
        let startColor = resolvedStatusInkColor()
        let endColor = avatar?.contentTintColor ?? .white
        let destinationMark = tintedMark(image, color: endColor)
        artwork.contents = destinationMark
        artwork.contentsGravity = .resize
        let sourceIcon = BlackHoleGlyph.chosenSymbolName.isEmpty ? image : (status?.visiblePanelIcon ?? image)
        let sourceMark = tintedMark(sourceIcon, color: startColor)
        artwork.speed = 0
        let blend = CABasicAnimation(keyPath: "contents")
        blend.fromValue = sourceMark
        blend.toValue = destinationMark
        blend.duration = 1
        // Scrub by traveled distance so a reversal undoes the same blend.
        blend.beginTime = .leastNonzeroMagnitude
        blend.fillMode = .both
        artwork.add(blend, forKey: "shape")
        // Scrubbing the optional symbol blend must not pause the carrier.
        mark.position = .zero
        mark.bounds = CGRect(origin: .zero, size: image.size)
        artwork.frame = mark.bounds
        mark.addSublayer(artwork)
        panel.contentView?.layer?.addSublayer(mark)
        bridge = panel
        render(pose, syncTransforms: true)
        // Prime the transparent surface before updating the system-hosted
        // status item. A zero-alpha panel can defer its first display.
        panel.orderFrontRegardless()
        panel.display()
        CATransaction.flush()
        status?.setIconDetached(true)
        if !awaitingDeparture { status?.updateSlotArrow(flight: pose.flight) }
    }

    private func resolvedStatusInkColor() -> NSColor {
        guard let appearance = status?.button?.effectiveAppearance else { return .labelColor }
        var resolved = NSColor.labelColor
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor.labelColor.usingColorSpace(.sRGB) ?? .labelColor
        }
        return resolved
    }

    private func tintedMark(_ image: NSImage, color: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
    }

    private func markTransform(_ rect: CGRect, in panel: NSPanel) -> CATransform3D {
        let frame = panel.convertFromScreen(rect)
        var transform = CATransform3DMakeScale(frame.width / mark.bounds.width, frame.height / mark.bounds.height, 1)
        transform.m41 = frame.midX
        transform.m42 = frame.midY
        return transform
    }

    private func render(_ next: MenuPanelPose, syncTransforms: Bool) {
        pose = next
        if linked, bridge != nil, !awaitingDeparture {
            status?.updateSlotArrow(flight: pose.flight)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if syncTransforms, let window, let content = window.contentView,
           let layer = (content.superview ?? content).layer {
            layer.transform = MenuPanelGeometry.transform(scale: pose.scale, tipX: tipX, frame: window.frame,
                                                          anchor: layer.anchorPoint, flipped: layer.isGeometryFlipped)
        }
        window?.alphaValue = pose.opacity
        if let bridge {
            if syncTransforms {
                let rect = pose.iconFrame(from: source, to: destination)
                mark.transform = markTransform(rect, in: bridge)
            }
            if artwork.speed == 0 {
                let ramp: CGFloat = BlackHoleGlyph.chosenSymbolName.isEmpty ? 0.30 : 0.45
                artwork.timeOffset = max(0, min(1, pose.flight / ramp))
            }
        }
        CATransaction.commit()
    }

    private func findAvatar(in view: NSView) -> MenuPanelAvatar.ImageView? {
        if let avatar = view as? MenuPanelAvatar.ImageView { return avatar }
        for child in view.subviews {
            if let avatar = findAvatar(in: child) { return avatar }
        }
        return nil
    }
}
