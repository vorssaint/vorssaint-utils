// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Only the transition owns animation state. No timer or display link survives
/// the reveal, and a reversed transition cannot enable a departing button.
final class NotchQuickAccessMotion: ObservableObject {
    @Published private(set) var progress: CGFloat = 0
    @Published private(set) var interactive = false
    @Published private(set) var isMounted = false
    @Published private(set) var configuration = NotchQuickAccessConfiguration(side: .left, actions: [.explore])
    @Published private(set) var placements: [NotchQuickAccessPlacement] = []
    var onMountedChange: ((Bool) -> Void)?
    private var bodyFrame = CGRect.zero
    private var visible = false
    private var generation = 0
    private var revealWork: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?

    private func setMounted(_ mounted: Bool) {
        guard isMounted != mounted else { return }
        isMounted = mounted
        onMountedChange?(mounted)
    }

    func configure(_ configuration: NotchQuickAccessConfiguration, body: CGRect, headerTop: CGFloat, animated: Bool) {
        let values = NotchQuickAccessLayout.placements(configuration, body: body, headerTop: headerTop)
        guard self.configuration != configuration || placements != values else { return }
        let spring = NotchMotion.sideSpring(from: bodyFrame.size, to: body.size)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animation: Animation? = animated && visible
            ? (reduceMotion
                ? .easeOut(duration: NotchMotionTokens.scaled(NotchMotionTokens.reduceMotionCrossfadeDuration))
                : .spring(duration: NotchMotionTokens.scaled(spring.duration), bounce: spring.bounce))
            : nil
        bodyFrame = body
        withAnimation(animation) {
            self.configuration = configuration
            placements = values
        }
    }

    var hoverRects: [CGRect] {
        NotchQuickAccessSide.allCases.compactMap { side in
            let values = placements.filter { $0.side == side }
            guard let first = values.first else { return nil }
            return NotchQuickAccessLayout.hoverRect(count: values.count, edge: first.edge, top: first.top, side: side)
        }
    }

    func setVisible(_ visible: Bool, animated: Bool, delay: TimeInterval = 0) {
        guard self.visible != visible else { return }
        self.visible = visible
        generation += 1
        let token = generation
        revealWork?.cancel()
        revealWork = nil
        hideWork?.cancel()
        hideWork = nil
        interactive = false

        if visible {
            if !animated {
                setMounted(true)
                withAnimation(nil) { progress = 1 }
                interactive = true
                return
            }
            setMounted(false)
            withAnimation(nil) { progress = 0 }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == token, self.visible else { return }
                self.setMounted(true)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == token, self.visible else { return }
                    withAnimation(NotchMotionTokens.bubbleEmerge(reduceMotion: reduceMotion),
                                  completionCriteria: .logicallyComplete) {
                        self.progress = 1
                    } completion: { [weak self] in
                        guard let self, self.generation == token else { return }
                        self.interactive = true
                    }
                }
            }
            revealWork = work
            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            } else {
                work.perform()
            }
        } else {
            if !animated || !isMounted {
                withAnimation(nil) { progress = 0 }
                setMounted(false)
                return
            }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(NotchMotionTokens.bubbleWithdraw(reduceMotion: reduceMotion),
                          completionCriteria: .logicallyComplete) {
                progress = 0
            } completion: { [weak self] in
                guard let self, self.generation == token, !self.visible else { return }
                self.setMounted(false)
            }
            let failsafe = DispatchWorkItem { [weak self] in
                guard let self, self.generation == token, !self.visible else { return }
                self.setMounted(false)
            }
            hideWork = failsafe
            DispatchQueue.main.asyncAfter(
                deadline: .now() + NotchMotionTokens.scaled(NotchMotionTokens.bubbleWithdrawDuration + 0.20),
                execute: failsafe
            )
        }
    }

    func contains(_ point: CGPoint) -> Bool {
        interactive && placements.contains { value in
            let center = value.center(progress: 1)
            return hypot(point.x - center.x, point.y - center.y) <= NotchQuickAccessLayout.diameter / 2
        }
    }
}

struct NotchQuickAccessView: View {
    @ObservedObject var service: NotchService
    @ObservedObject var motion: NotchQuickAccessMotion
    /// Only `NotchUnifiedIslandGlass` observes this so 120 Hz contour ticks
    /// never rebuild the emerging bubbles.
    let backdrop: NotchBackdropPresentation
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var awake = KeepAwakeManager.shared
    @ObservedObject private var microphone = MicMuteService.shared
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @AppStorage(DefaultsKey.notchLiquidGlassEnabled) private var glass = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// Increase Contrast keeps the buttons solid beside a lip that barely opens.
    private var followsGlass: Bool {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) { return glass && !reduceTransparency && contrast != .increased }
#endif
        return false
    }

    var body: some View {
        Group {
            if followsGlass {
#if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    unifiedGlassBody
                } else {
                    fallbackBody
                }
#else
                fallbackBody
#endif
            } else {
                fallbackBody
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.notchPresentation, true)
        .foregroundStyle(.white)
        .tint(.white)
    }

#if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var unifiedGlassBody: some View {
        GlassEffectContainer(spacing: 10) {
            ZStack(alignment: .topLeading) {
                NotchUnifiedIslandGlass(backdrop: backdrop, contrast: contrast)
                if motion.isMounted {
                    ForEach(motion.placements) { placement in
                        NotchLiveQuickAccessBubble(
                            backdrop: backdrop,
                            placement: placement,
                            progress: motion.progress,
                            reduceMotion: reduceMotion
                        ) {
                            bubble(placement.button, glyphProgress: motion.progress)
                        }
                    }
                    .allowsHitTesting(motion.interactive)
                    .accessibilityHidden(!motion.interactive)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
#endif

    private var fallbackBody: some View {
        ZStack(alignment: .topLeading) {
            if motion.isMounted {
                NotchLiveQuickAccessDrops(
                    backdrop: backdrop,
                    placements: motion.placements,
                    progress: motion.progress,
                    reduceMotion: reduceMotion
                )
                ForEach(motion.placements) { placement in
                    NotchLiveQuickAccessBubble(
                        backdrop: backdrop,
                        placement: placement,
                        progress: motion.progress,
                        reduceMotion: reduceMotion
                    ) {
                        bubble(placement.button, glyphProgress: motion.progress)
                    }
                }
                .allowsHitTesting(motion.interactive)
                .accessibilityHidden(!motion.interactive)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func bubble(_ button: NotchQuickButton, glyphProgress: CGFloat = 1) -> some View {
        let action = button.action ?? .explore
        let isBack = action == .explore && service.showingSections
        let selected: Bool = {
            if action == .explore { return service.showingSections }
            if action == .pin { return service.pinned }
            if action == .control(.keepAwake) { return awake.isActive }
            if action == .control(.microphone) { return microphone.isMuted }
            if action == .control(.recording) { return recorder.isRecording }
            if case .module(let module) = action {
                return !service.showingSections && !service.showingAppPanel && service.selected == module
            }
            return false
        }()
        var actionTitle = action.title(l10n)
        var symbol = action.symbol
        switch action {
        case .explore where isBack: symbol = "arrow.uturn.backward"
        case .pin:
            actionTitle = service.pinned ? FeatureStrings.notch(l10n.language).unpin : FeatureStrings.notch(l10n.language).pin
            if service.pinned { symbol = "pin.fill" }
        case .control(.microphone):
            actionTitle = microphone.isMuted ? l10n.s.micUnmuteName : l10n.s.micMuteName
            symbol = microphone.controlSymbol
        case .control(.keepAwake) where awake.isActive: symbol = "cup.and.saucer.fill"
        case .control(.recording) where recorder.isRecording: symbol = "stop.circle.fill"
        default: break
        }
        let title = isBack ? l10n.s.obBack : button.label.isEmpty ? actionTitle : button.label
        let warning = action == .control(.microphone) ? microphone.warning?.message : nil
        return NotchQuickAccessBubbleButton(
            button: button,
            action: action,
            symbol: symbol,
            title: title,
            warning: warning,
            selected: selected,
            followsGlass: followsGlass,
            contrast: contrast,
            reduceMotion: reduceMotion,
            glyphProgress: glyphProgress,
            service: service
        )
    }
}

private struct NotchQuickAccessBubbleButton: View {
    let button: NotchQuickButton
    let action: NotchQuickAction
    let symbol: String
    let title: String
    let warning: String?
    let selected: Bool
    let followsGlass: Bool
    let contrast: ColorSchemeContrast
    let reduceMotion: Bool
    let glyphProgress: CGFloat
    @ObservedObject var service: NotchService
    @ObservedObject private var adaptiveContrast = NotchAdaptiveContrast.shared

    var body: some View {
        let isLight = followsGlass && adaptiveContrast.lightButtonIDs.contains(button.id)
        let bubbleFill: Color = followsGlass
            ? (isLight ? Color.white.opacity(selected ? 0.30 : 0.16) : Color.black.opacity(selected ? 0.06 : 0.10))
            : .black
        Button {
            service.activateQuickAction(action)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(isLight ? Color.black.opacity(0.86) : .white)
                .modifier(NotchQuickAccessGlyphFade(progress: glyphProgress))
                .frame(width: NotchQuickAccessLayout.diameter, height: NotchQuickAccessLayout.diameter)
                // In glass the drop beneath carries the island's shade, which
                // the window server does not count as the window's own pixels:
                // a faint fill keeps the whole circle from passing clicks to
                // the app behind, not just the glyph.
                .background(bubbleFill, in: Circle())
                .modifier(NotchQuickAccessBubbleGlass(enabled: followsGlass))
                .overlay {
                    if !followsGlass || selected || contrast == .increased {
                        Circle().strokeBorder((isLight ? Color.black : Color.white)
                            .opacity(selected || contrast == .increased ? 0.65 : 0.16),
                                              lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Circle())
                .animation(NotchMotionTokens.adaptiveInk(reduceMotion: reduceMotion), value: isLight)
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: NotchQuickAccessLayout.diameter / 2))
        .help(warning ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(warning ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("notch.quickAccess.\(button.id.uuidString)")
    }
}

/// Every button's drop, anchored to the live notch contour in the floating layer.
private struct NotchLiveQuickAccessDrops: View {
    let backdrop: NotchBackdropPresentation
    let placements: [NotchQuickAccessPlacement]
    let progress: CGFloat
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            ForEach(placements) { placement in
                NotchLiveQuickAccessDrop(
                    backdrop: backdrop,
                    placement: placement,
                    progress: progress,
                    reduceMotion: reduceMotion
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct NotchLiveQuickAccessDrop: View {
    @ObservedObject var backdrop: NotchBackdropPresentation
    let placement: NotchQuickAccessPlacement
    let progress: CGFloat
    let reduceMotion: Bool

    var body: some View {
        let anchor = NotchQuickAccessLiveAnchor.edgeAndMaxY(
            backdrop: backdrop,
            placement: placement,
            reduceMotion: reduceMotion
        )
        NotchQuickAccessLiveDropShape(
            progress: progress,
            placement: placement,
            liveEdge: anchor.liveEdge,
            liveMaxY: anchor.liveMaxY,
            reduceMotion: reduceMotion
        )
        .fill(.black)
    }
}

private struct NotchQuickAccessLiveDropShape: Shape {
    var progress: CGFloat
    let placement: NotchQuickAccessPlacement
    let liveEdge: CGFloat
    let liveMaxY: CGFloat?
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let (_, clamped) = NotchQuickAccessLiveAnchor.staggeredProgress(
            progress,
            index: placement.index,
            reduceMotion: reduceMotion
        )
        let effectiveTop = NotchQuickAccessLiveAnchor.adjustedTop(
            placement: placement,
            clamped: clamped,
            liveMaxY: liveMaxY,
            reduceMotion: reduceMotion
        )
        return NotchQuickAccessDrop(
            progress: clamped,
            index: placement.index,
            edge: liveEdge,
            top: effectiveTop,
            side: placement.side
        ).path(in: rect)
    }
}

struct NotchQuickAccessDrop: Shape {
    var progress: CGFloat
    let index: Int
    var edge: CGFloat
    var top: CGFloat
    let side: NotchQuickAccessSide
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(progress, AnimatablePair(edge, top)) }
        set { progress = newValue.first; edge = newValue.second.first; top = newValue.second.second }
    }

    func path(in rect: CGRect) -> Path {
        let phase = min(1.1, max(0, progress))
        guard phase > 0.001 else { return Path() }
        let anchor = side == .bottom ? rect.height - edge : side == .left ? edge : rect.width - edge
        let center = NotchQuickAccessLayout.center(index: index, progress: phase, edge: anchor, top: top, side: .left)
        let radius = NotchQuickAccessLayout.diameter / 2 * (0.4 + 0.6 * phase)
        var path = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        // The narrow connection dissolves before the circle finishes moving.
        // Its other end sits under the notch, so there is no visible seam.
        let neck = radius * max(0, 1 - phase / 0.84)
        if neck > 0, center.x + radius < anchor {
            path.move(to: CGPoint(x: anchor + 2, y: center.y + neck))
            path.addCurve(to: CGPoint(x: center.x + radius * 0.55, y: center.y + neck * 0.75),
                          control1: CGPoint(x: anchor - 7, y: center.y + neck),
                          control2: CGPoint(x: center.x + radius, y: center.y + neck * 0.15))
            path.addLine(to: CGPoint(x: center.x + radius * 0.55, y: center.y - neck * 0.75))
            path.addCurve(to: CGPoint(x: anchor + 2, y: center.y - neck),
                          control1: CGPoint(x: center.x + radius, y: center.y - neck * 0.15),
                          control2: CGPoint(x: anchor - 7, y: center.y - neck))
            path.closeSubpath()
        }
        if side == .bottom { return path.applying(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: rect.height)) }
        if side == .right { return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.width, ty: 0)) }
        return path
    }
}

extension NotchQuickAction {
    var symbol: String {
        switch self {
        case .explore: return "square.grid.2x2"
        case .settings: return "gearshape"
        case .pin: return "pin"
        case .module(let module): return module.symbol
        case .control(let item): return item.symbol
        }
    }

    func title(_ l10n: L10n) -> String {
        switch self {
        case .explore: return FeatureStrings.notch(l10n.language).sectionsTitle
        case .settings: return l10n.s.menuSettings
        case .pin: return FeatureStrings.notch(l10n.language).pin
        case .module(let module): return module.title(l10n.language)
        case .control(let item): return item.title(l10n)
        }
    }
}

private func quickAccessSmoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> Double {
    let t = min(1, max(0, Double((x - edge0) / (edge1 - edge0))))
    return t * t * (3 - 2 * t)
}

#if compiler(>=6.2)
@available(macOS 26.0, *)
private struct NotchUnifiedIslandGlass: View {
    @ObservedObject var backdrop: NotchBackdropPresentation
    let contrast: ColorSchemeContrast

    var body: some View {
        if backdrop.usesUnifiedGlass, backdrop.usesGlass, backdrop.visualBlackVeil < 0.999 {
            let contour = backdrop.quickViewContour
            let box = contour.boundingRect
            if !box.isNull, box.width > 0, box.height > 0 {
                let localContour = contour.offsetBy(dx: -box.minX, dy: -box.minY)
                let shadow = NotchMotionTokens.shadowMetrics(forHeight: box.height, stripHeight: backdrop.stripHeight)
                Color.clear
                    .frame(width: box.width, height: box.height)
                    .glassEffect(.clear.tint(.black.opacity(contrast == .increased ? 0.42 : 0.10)),
                                 in: NotchBackdropShape(contour: localContour))
                    .shadow(color: Color.black.opacity(shadow.opacity), radius: shadow.radius, y: shadow.yOffset)
                    .environment(\.appearsActive, true)
                    .materialActiveAppearance(.active)
                    .position(x: box.midX, y: box.midY)
                    .allowsHitTesting(false)
            }
        }
    }
}
#endif

private enum NotchQuickAccessLiveAnchor {
    static func edgeAndMaxY(
        backdrop: NotchBackdropPresentation,
        placement: NotchQuickAccessPlacement,
        reduceMotion: Bool
    ) -> (liveEdge: CGFloat, liveMaxY: CGFloat?) {
        let liveBox = backdrop.quickViewContour.boundingRect
        let hasLiveBox = !liveBox.isNull && liveBox.width > 0 && liveBox.height > 0
        let shoulder = hasLiveBox ? NotchLayout.shoulder(height: liveBox.height) : 0
        let liveEdge: CGFloat = {
            guard hasLiveBox, !reduceMotion else { return placement.edge }
            switch placement.side {
            case .left: return liveBox.minX + shoulder
            case .right: return liveBox.maxX - shoulder
            case .bottom: return liveBox.maxY
            }
        }()
        let liveMaxY: CGFloat? = hasLiveBox && !reduceMotion ? liveBox.maxY : nil
        return (liveEdge, liveMaxY)
    }

    static func staggeredProgress(_ progress: CGFloat, index: Int, reduceMotion: Bool) -> (raw: CGFloat, clamped: CGFloat) {
        let step: CGFloat = reduceMotion ? 0 : min(0.14, CGFloat(index) * 0.055)
        let raw = progress <= 0 ? 0 : progress >= 1 ? progress : max(0, (progress - step) / max(0.01, 1 - step))
        return (raw, min(1.14, max(0, raw)))
    }

    static func adjustedTop(
        placement: NotchQuickAccessPlacement,
        clamped: CGFloat,
        liveMaxY: CGFloat?,
        reduceMotion: Bool
    ) -> CGFloat {
        guard placement.side != .bottom, let liveMaxY, !reduceMotion, clamped < 0.99 else {
            return placement.top
        }
        let baseY = placement.top + CGFloat(placement.index) * NotchQuickAccessLayout.rowSpacing
        let radius = NotchQuickAccessLayout.diameter / 2
        let clampedY = min(baseY, max(radius + 4, liveMaxY - radius))
        let blendedY = clampedY + (baseY - clampedY) * quickAccessSmoothstep(0.75, 1.0, clamped)
        return placement.top + (blendedY - baseY)
    }
}

private struct NotchLiveQuickAccessBubble<Content: View>: View {
    @ObservedObject var backdrop: NotchBackdropPresentation
    let placement: NotchQuickAccessPlacement
    let progress: CGFloat
    let reduceMotion: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        let anchor = NotchQuickAccessLiveAnchor.edgeAndMaxY(
            backdrop: backdrop,
            placement: placement,
            reduceMotion: reduceMotion
        )
        content()
            .modifier(NotchQuickAccessBubbleMotion(
                placement: placement,
                progress: progress,
                liveEdge: anchor.liveEdge,
                liveMaxY: anchor.liveMaxY,
                reduceMotion: reduceMotion
            ))
    }
}

private struct NotchQuickAccessBubbleMotion: ViewModifier, Animatable {
    let placement: NotchQuickAccessPlacement
    var progress: CGFloat
    let liveEdge: CGFloat
    let liveMaxY: CGFloat?
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let (raw, clamped) = NotchQuickAccessLiveAnchor.staggeredProgress(
            progress,
            index: placement.index,
            reduceMotion: reduceMotion
        )
        let bubbleOpacity = quickAccessSmoothstep(0.16, 0.42, raw)
        let scale = reduceMotion ? 1.0 : (0.20 + 0.80 * min(1.08, clamped))
        let effectiveTop = NotchQuickAccessLiveAnchor.adjustedTop(
            placement: placement,
            clamped: clamped,
            liveMaxY: liveMaxY,
            reduceMotion: reduceMotion
        )
        let position = reduceMotion
            ? placement.center(progress: 1)
            : NotchQuickAccessLayout.center(index: placement.index, progress: clamped,
                                            edge: liveEdge, top: effectiveTop, side: placement.side)
        return content
            .scaleEffect(scale)
            .opacity(bubbleOpacity)
            .shadow(color: Color.black.opacity(0.20 * bubbleOpacity), radius: 8 * scale, y: 3 * scale)
            .position(position)
    }
}

private struct NotchQuickAccessGlyphFade: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(quickAccessSmoothstep(0.45, 0.85, progress))
    }
}

private struct NotchQuickAccessBubbleGlass: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), enabled {
            content
                .glassEffect(.clear.interactive(), in: Circle())
                .environment(\.appearsActive, true)
                .materialActiveAppearance(.active)
        } else {
            content
        }
#else
        content
#endif
    }
}
