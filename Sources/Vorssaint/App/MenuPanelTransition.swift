// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore
import SwiftUI

enum MenuPanelGeometry {
    /// Before macOS 26 the content view already excludes the popover arrow.
    /// Keep the frame's padding out of the card even on the first layout pass.
    static func cardContentRect(bounds: CGRect, safeArea: CGRect, fullSize: Bool) -> CGRect? {
        let visible = safeArea.intersection(bounds)
        if visible.width > 1, visible.height > 1 { return visible }
        return fullSize ? nil : bounds
    }

    /// The transform is relative to the backing layer's anchor, which can differ
    /// between the flipped host and AppKit's unflipped popover frame.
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
    private static let shadowPadding: CGFloat = 56
    private static let cardCornerRadius: CGFloat = 22
    private static let topGap: CGFloat = 14
    private var animatedFrame = CGRect.zero
    private var activeFrameRateRange = CAFrameRateRange.default
    private var resizeObserver: NSObjectProtocol?
    private var borderView: MenuPanelBorderView?
    private var shadowPanel: NSPanel?
    private var cardHost: CALayer? { shadowPanel?.contentView?.layer }
    private weak var backdrop: NSView?
    private let shadowHost = CALayer()
    private let shadowCard = CALayer()
    private let transitionCard = CALayer()
    private var cardNeedsRefresh = false
    private var baseShadowOpacity: Float = 0
    private let shadowCutout = CAShapeLayer()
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
        // A popover can temporarily have no screen during a display change.
        // Only hide its live controls if a display link can finish the opening.
        let animated = animated && window.screen != nil && window.contentView != nil
        if self.status !== status || !main || !animated { reset() }
        self.status = status
        self.window = window
        self.tipX = tipX
        linked = main && status.panelIconFrame != nil
        correctedSlot = abs((status.panelIconFrame?.midX ?? tipX) - tipX) > 2
        // Leave an unobstructed strip between the bar and the rounded card.
        // A resize of the SwiftUI host keeps the inset pinned to the top.
        if let content = window.contentView, let surface = content.superview {
            content.layoutSubtreeIfNeeded()
            surface.wantsLayer = true
            let originalShadow = window.hasShadow
            window.hasShadow = false
            if let layer = surface.layer {
                let original = layer.mask
                let originalOpacity = layer.opacity
                let originalContentAppearance = content.appearance
                let card = cardRect(in: window, surface: surface)
                let mask = CALayer()
                mask.frame = layerRect(for: card, in: surface, layer: layer)
                mask.backgroundColor = NSColor.black.cgColor
                mask.cornerRadius = Self.cardCornerRadius
                mask.cornerCurve = .continuous
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.mask = mask
                layer.opacity = animated ? 0 : 1
                CATransaction.commit()
                if window.alphaValue != 1 { window.alphaValue = 1 }

                let border = MenuPanelBorderView(frame: card)
                border.wantsLayer = true
                border.layer?.cornerRadius = Self.cardCornerRadius
                border.layer?.cornerCurve = .continuous
                border.layer?.borderWidth = 1.0
                surface.addSubview(border, positioned: .above, relativeTo: nil)
                borderView = border

                var restoreChrome: [() -> Void] = []
                if PanelSurface.popoverHostsFullSizeContent {
                    for subview in surface.subviews where subview !== content && subview !== border {
                        let wasHidden = subview.isHidden
                        let oldAlpha = subview.alphaValue
                        subview.isHidden = true
                        subview.alphaValue = 0
                        restoreChrome.append { [weak subview] in
                            subview?.isHidden = wasHidden
                            subview?.alphaValue = oldAlpha
                        }
                    }
                }
                restoreMask = { [weak layer, weak window, weak content] in
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    layer?.mask = original
                    layer?.opacity = originalOpacity
                    CATransaction.commit()
                    content?.appearance = originalContentAppearance
                    window?.hasShadow = originalShadow
                    restoreChrome.forEach { $0() }
                }

                let cardScreenRect = window.convertToScreen(surface.convert(card, to: nil))
                makeShadowPanel(for: window, cardScreenRect: cardScreenRect)
                syncPanelChrome(window: window, surface: surface, surfaceLayer: layer)
                if animated {
                    // Let SwiftUI commit its live hosting layer while window.alphaValue == 1
                    // and surface.layer.opacity == 0 so the final handoff has no blank frame.
                    window.displayIfNeeded()
                }

                resizeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didResizeNotification, object: window, queue: nil
                ) { [weak self, weak window, weak surface, weak layer] _ in
                    guard Thread.isMainThread, let self, let window, let surface, let layer else { return }
                    self.syncPanelChrome(window: window, surface: surface, surfaceLayer: layer)
                    if self.activeStartPose != nil {
                        let frame = window.frame
                        if frame.size != self.animatedFrame.size || abs(frame.minX - self.animatedFrame.minX) > 0.5 {
                            self.attachCardTransformAnimation(window: window, surface: surface, surfaceLayer: layer)
                        }
                    }
                }
            } else {
                if animated { window.alphaValue = 0 }
                restoreMask = { [weak window] in window?.hasShadow = originalShadow }
            }
        } else if animated {
            window.alphaValue = 0
        }
        if animated {
            animate(opening: true)
        } else {
            pose = .open
            shadowPanel?.alphaValue = 1
            cardHost?.transform = CATransform3DIdentity
            status.setIconDetached(linked)
            status.updateSlotArrow(flight: 1)
        }
    }

    func switchAnchor(main: Bool) {
        stop()
        finishFlight()
        releaseTransitionCard()
        if let content = window?.contentView, let layer = (content.superview ?? content).layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = 1
            CATransaction.commit()
        }
        window?.alphaValue = 1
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
        guard linked, window === self.window, motionEnabled, displayLink != nil,
              window.screen != nil, window.contentView != nil else { return false }
        animate(opening: true)
        return true
    }

    func reset() {
        stop()
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
            self.resizeObserver = nil
        }
        status?.setIconDetached(false)
        awaitingDeparture = false
        if let bridge {
            status?.button?.window?.displayIfNeeded()
            bridge.alphaValue = 0
            CATransaction.flush()
        }
        finishFlight()
        releaseTransitionCard()
        borderView?.removeFromSuperview()
        borderView = nil
        if let shadowPanel {
            window?.removeChildWindow(shadowPanel)
            shadowPanel.orderOut(nil)
            self.shadowPanel = nil
        }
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
    }

    private func isDarkAppearance(for window: NSWindow) -> Bool {
        window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func cardRect(in window: NSWindow, surface: NSView) -> CGRect {
        if let content = window.contentView,
           let rect = MenuPanelGeometry.cardContentRect(bounds: content.bounds, safeArea: content.safeAreaRect,
                                                         fullSize: PanelSurface.popoverHostsFullSizeContent) {
            return content.convert(rect, to: surface)
        }
        var card = surface.bounds
        card.size.height = max(1, card.size.height - Self.topGap)
        if surface.isFlipped { card.origin.y += Self.topGap }
        return card
    }

    private func layerRect(for viewRect: CGRect, in surface: NSView, layer: CALayer) -> CGRect {
        guard surface.isFlipped != layer.isGeometryFlipped else { return viewRect }
        return CGRect(x: viewRect.origin.x,
                      y: layer.bounds.height - viewRect.maxY,
                      width: viewRect.width,
                      height: viewRect.height)
    }

    private func makeShadowPanel(for window: NSWindow, cardScreenRect: CGRect) {
        let rect = cardScreenRect.insetBy(dx: -Self.shadowPadding, dy: -Self.shadowPadding)
        let panel = OverlayPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces, .ignoresCycle]
        panel.level = window.level
        panel.alphaValue = pose.opacity
        panel.appearance = window.appearance
        panel.contentView?.wantsLayer = true
        if let root = panel.contentView?.layer {
            shadowCard.cornerRadius = Self.cardCornerRadius
            shadowCard.cornerCurve = .continuous
            shadowCard.shadowColor = NSColor.black.cgColor
            shadowCard.shadowRadius = 22
            shadowCard.shadowOffset = CGSize(width: 0, height: -8)
            shadowCutout.fillRule = .evenOdd
            shadowHost.mask = shadowCutout
            if shadowCard.superlayer !== shadowHost { shadowHost.addSublayer(shadowCard) }
            if shadowHost.superlayer !== root { root.addSublayer(shadowHost) }
        }
        // AppKit owns the hit-testing popover. Host the material in this
        // click-through panel so its backdrop samples the windows behind it
        // even while the popover itself is invisible.
        let glass = NSHostingView(rootView: PanelGlassSurface(radius: Self.cardCornerRadius))
        glass.sizingOptions = []
        panel.contentView?.addSubview(glass)
        backdrop = glass
        window.addChildWindow(panel, ordered: .below)
        shadowPanel = panel
    }

    private func syncPanelChrome(window: NSWindow, surface: NSView, surfaceLayer: CALayer) {
        let dark = isDarkAppearance(for: window)
        // The glass backdrop lives in shadowPanel below, so the popover window
        // itself has no material behind its content. Override vibrancy on the
        // content view to keep semantic labels and dividers crisp.
        let targetAppearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if window.contentView?.appearance?.name != targetAppearance?.name {
            window.contentView?.appearance = targetAppearance
        }
        let card = cardRect(in: window, surface: surface)
        let maskRect = layerRect(for: card, in: surface, layer: surfaceLayer)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surfaceLayer.mask?.frame = maskRect
        borderView?.frame = card
        borderView?.layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.16)
                                               : NSColor.black.withAlphaComponent(0.14)).cgColor
        if PanelSurface.popoverHostsFullSizeContent {
            let content = window.contentView
            for subview in surface.subviews where subview !== content && subview !== borderView {
                subview.isHidden = true
                subview.alphaValue = 0
            }
        }
        if let shadowPanel {
            if shadowPanel.appearance?.name != window.appearance?.name {
                shadowPanel.appearance = window.appearance
            }
            let pad = Self.shadowPadding
            let cardScreenRect = window.convertToScreen(surface.convert(card, to: nil))
            let shadowFrame = cardScreenRect.insetBy(dx: -pad, dy: -pad)
            if shadowPanel.frame != shadowFrame {
                shadowPanel.setFrame(shadowFrame, display: false)
            }
            let bounds = CGRect(origin: .zero, size: shadowFrame.size)
            let scale = window.backingScaleFactor
            shadowHost.contentsScale = scale
            shadowHost.bounds = bounds
            shadowHost.position = CGPoint(x: bounds.width * shadowHost.anchorPoint.x,
                                          y: bounds.height * shadowHost.anchorPoint.y)
            shadowCard.contentsScale = scale
            shadowCutout.contentsScale = scale
            let cardFrame = CGRect(x: pad, y: pad,
                                   width: cardScreenRect.width,
                                   height: max(1, cardScreenRect.height))
            shadowCard.frame = cardFrame
            if backdrop?.frame != cardFrame {
                backdrop?.frame = cardFrame
                backdrop?.layoutSubtreeIfNeeded()
            }
            if transitionCard.superlayer != nil, transitionCard.frame != cardFrame {
                // SwiftUI reports its measured height asynchronously. Don't
                // redraw inside AppKit's resize notification or stretch the
                // old controls while waiting for layout to settle.
                cardNeedsRefresh = true
                transitionCard.frame = cardFrame
            }
            baseShadowOpacity = dark ? 0.45 : 0.20
            shadowCard.shadowOpacity = baseShadowOpacity
            let cardPath = CGPath(roundedRect: cardFrame,
                                  cornerWidth: Self.cardCornerRadius,
                                  cornerHeight: Self.cardCornerRadius,
                                  transform: nil)
            shadowCard.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: cardFrame.size),
                                           cornerWidth: Self.cardCornerRadius,
                                           cornerHeight: Self.cardCornerRadius,
                                           transform: nil)
            let cutout = CGMutablePath()
            cutout.addRect(bounds)
            cutout.addPath(cardPath)
            shadowCutout.frame = bounds
            shadowCutout.path = cutout
        }
        CATransaction.commit()
    }

    /// Cache only the controls. The live material underneath stays in the same
    /// window through opening, interaction, reversals and closing.
    private func captureTransitionCard(window: NSWindow, content: NSView, surface: NSView) {
        guard let cardHost, transitionCard.superlayer == nil || cardNeedsRefresh else { return }
        cardNeedsRefresh = false
        content.layoutSubtreeIfNeeded()
        let card = cardRect(in: window, surface: surface)
        let rect = content.convert(card, from: surface).intersection(content.bounds)
        guard rect.width > 1, rect.height > 1,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: rect) else { return }
        content.cacheDisplay(in: rect, to: bitmap)
        guard let pixels = bitmap.cgImage else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        transitionCard.contents = pixels
        transitionCard.contentsScale = window.backingScaleFactor
        // AppKit can reorder the hosting view's layer on its first layout.
        // Keep the controls above the glass even on flights without an icon.
        transitionCard.zPosition = 1
        transitionCard.contentsGravity = .top
        transitionCard.cornerRadius = Self.cardCornerRadius
        transitionCard.cornerCurve = .continuous
        transitionCard.masksToBounds = true
        transitionCard.borderColor = borderView?.layer?.borderColor
        transitionCard.borderWidth = borderView?.layer?.borderWidth ?? 0
        transitionCard.frame = shadowCard.frame
        if transitionCard.superlayer == nil { cardHost.addSublayer(transitionCard) }
        CATransaction.commit()
    }

    private func releaseTransitionCard() {
        cardNeedsRefresh = false
        guard transitionCard.superlayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        transitionCard.removeFromSuperlayer()
        transitionCard.contents = nil
        shadowCard.shadowOpacity = baseShadowOpacity
        CATransaction.commit()
    }

    private func backdropTransform(scale: CGFloat, window: NSWindow) -> CATransform3D {
        guard let shadowPanel, let cardHost else { return CATransform3DIdentity }
        let pivotScreenX = min(window.frame.maxX, max(window.frame.minX, tipX))
        let pivotScreenY = window.frame.maxY
        let x = pivotScreenX - shadowPanel.frame.minX
        let y = pivotScreenY - shadowPanel.frame.minY
        let bounds = cardHost.bounds
        let anchor = cardHost.anchorPoint
        var transform = CATransform3DMakeScale(scale, scale, 1)
        transform.m41 = (x - bounds.width * anchor.x) * (1 - scale)
        transform.m42 = (y - bounds.height * anchor.y) * (1 - scale)
        return transform
    }

    private func attachCardTransformAnimation(window: NSWindow, surface: NSView, surfaceLayer: CALayer) {
        guard let start = activeStartPose, activeDuration > 0 else { return }
        let frame = window.frame
        animatedFrame = frame
        syncPanelChrome(window: window, surface: surface, surfaceLayer: surfaceLayer)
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

        if shadowPanel != nil {
            let backdropPath = CAKeyframeAnimation(keyPath: "transform")
            backdropPath.values = (0...samples).map { i -> NSValue in
                let sample = start.sample(opening: activeOpening, time: CGFloat(i) / CGFloat(samples))
                return NSValue(caTransform3D: backdropTransform(scale: sample.scale, window: window))
            }
            backdropPath.duration = activeDuration
            backdropPath.beginTime = activeBegan
            backdropPath.fillMode = .both
            backdropPath.isRemovedOnCompletion = false
            backdropPath.preferredFrameRateRange = activeFrameRateRange
            cardHost?.add(backdropPath, forKey: "backdropTransform")
        }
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

    private func completeOpening() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        avatar?.isHidden = false
        restoreCard?()
        restoreCard = nil
        if let window {
            if let content = window.contentView, let layer = (content.superview ?? content).layer {
                layer.opacity = 1
            }
            window.alphaValue = 1
            window.displayIfNeeded()
        }
        releaseTransitionCard()
        mark.removeAllAnimations()
        mark.removeFromSuperlayer()
        artwork.removeAllAnimations()
        artwork.removeFromSuperlayer()
        artwork.contents = nil
        bridge?.orderOut(nil)
        bridge = nil
        avatar = nil
        CATransaction.commit()
        CATransaction.flush()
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
            restoreCard = { [weak self, weak surface] in
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                surface?.layer?.removeAnimation(forKey: "cardTransform")
                surface?.layer?.transform = original
                self?.cardHost?.removeAnimation(forKey: "backdropTransform")
                self?.cardHost?.transform = CATransform3DIdentity
                if !backed { surface?.wantsLayer = false }
                CATransaction.commit()
            }
            if linked { prepareFlight(window, content: content) }
        }
        captureTransitionCard(window: window, content: content, surface: surface)
        let start = pose
        let distance = opening
            ? max(1 - start.flight, 1 - start.opacity)
            : max(start.flight, start.opacity)
        let duration = (opening ? 0.57 : 0.41) * max(0.24, sqrt(distance))
        mark.removeAnimation(forKey: "flight")
        surface.layer?.removeAnimation(forKey: "cardTransform")
        cardHost?.removeAnimation(forKey: "backdropTransform")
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
            attachCardTransformAnimation(window: window, surface: surface, surfaceLayer: surfaceLayer)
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
            if let window, let surface, let surfaceLayer = surface.layer {
                let frame = window.frame
                if frame.size != self.animatedFrame.size || abs(frame.minX - self.animatedFrame.minX) > 0.5 {
                    self.attachCardTransformAnimation(window: window, surface: surface, surfaceLayer: surfaceLayer)
                }
                if self.cardNeedsRefresh, let content = window.contentView {
                    self.captureTransitionCard(window: window, content: content, surface: surface)
                }
            }
            let time = max(0, timestamp - began) / duration
            self.render(start.sample(opening: opening, time: time), syncTransforms: false)
            if time >= 1 {
                self.stop()
                if opening {
                    self.completeOpening()
                }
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

    // The panel supplies the common fade. Apply only the extra attenuation
    // to the shadow so it can recede without dimming the glass.
    private func shadowStrength(for pose: MenuPanelPose) -> CGFloat {
        guard activeStartPose != nil else { return 1 }
        if activeOpening { return pose.opacity }
        let scaleFade = min(1, max(0, (pose.scale - 0.50) / 0.50))
        return scaleFade * scaleFade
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
            if shadowPanel != nil {
                cardHost?.transform = backdropTransform(scale: pose.scale, window: window)
            }
        }
        let foregroundOpacity: Float = transitionCard.superlayer == nil ? Float(pose.opacity) : 0
        if let content = window?.contentView, let layer = (content.superview ?? content).layer {
            if layer.opacity != foregroundOpacity { layer.opacity = foregroundOpacity }
            if window?.alphaValue != 1 { window?.alphaValue = 1 }
        } else if let window, window.alphaValue != CGFloat(foregroundOpacity) {
            window.alphaValue = CGFloat(foregroundOpacity)
        }
        shadowPanel?.alphaValue = pose.opacity
        shadowCard.shadowOpacity = Float(shadowStrength(for: pose)) * baseShadowOpacity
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

private final class MenuPanelBorderView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
