// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Moves secondary displays over a draft, by dragging them or by putting the
/// selected one against a side of the main display, then applies the draft to
/// macOS in one step. Nothing changes until Apply, and a draft made before a
/// display was connected, removed or moved elsewhere is not applied.
struct NotchDisplayArrangementView: View {
    @ObservedObject var notch: NotchService
    @ObservedObject private var service = DisplayArrangementService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What macOS reported when the draft began.
    @State private var base: DisplayArrangement?
    @State private var draft: DisplayArrangement?
    /// The secondary display the placement buttons move.
    @State private var selection: CGDirectDisplayID?
    @State private var drag: Drag?
    @State private var notice: String?
    @State private var applying = false
    /// Until when the displays may still settle after an Apply: macOS reports
    /// the new arrangement again shortly after, sometimes nudged.
    @State private var settlingUntil: Date?

    /// A display under the pointer. It follows the pointer freely while the
    /// draft holds where it would land. The layout keeps the fit it had when
    /// the drag began; when the display heads past the canvas's edge the
    /// canvas zooms out instead, and only out, until the drag ends.
    private struct Drag {
        let id: CGDirectDisplayID
        let start: CGPoint
        let fit: DisplayArrangementFit
        /// How far the display may go: beside any other display on any side.
        let limits: CGRect
        var origin: CGPoint
        var scale: CGFloat = 1
        /// Where the display last snapped into alignment, felt once per snap.
        var snapped: CGPoint?
    }

    private var strings: DisplayArrangementStrings { FeatureStrings.displayArrangement(l10n.language) }
    private static let inset: CGFloat = 14
    /// Screen points within which an edge snaps to its neighbor's.
    private static let snapPoints: CGFloat = 6

    var body: some View {
        Group {
            if let draft, draft.availability == .available {
                VStack(spacing: 8) {
                    canvas(draft)
                    footer(draft)
                }
            } else {
                NotchEmptyView(symbol: "display.2", message: message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .notchBand {
            // Beside the camera the row may be too short for the title; the
            // way back then keeps only its chevron.
            ViewThatFits(in: .horizontal) {
                NotchBandBackButton(title: strings.title, action: close)
                NotchIconButton(symbol: "chevron.left", title: strings.title, action: close)
            }
        } trailing: {
            bandActions
        }
        .onAppear {
            begin()
            // Escape leaves the editor before it closes the island.
            notch.setPageLayer(.controls) { [notch] in notch.arrangingDisplays = false }
        }
        .onChange(of: service.current) { _, current in
            // Another app, System Settings or a cable changed the displays:
            // a draft of the old ones must not be applied over them.
            guard !applying, let base, !current.matches(base) else { return }
            if let settlingUntil, Date() < settlingUntil, current.hasSameDisplays(as: base) {
                // The arrangement just applied, as macOS settled it.
                withAnimation(reduceMotion ? nil : Self.settle) { begin() }
                return
            }
            begin()
            notice = strings.changed
        }
        .onDisappear {
            notch.setPageLayer(.controls, close: nil)
            notch.arrangingDisplays = false
        }
    }

    // MARK: Top row

    @ViewBuilder private var bandActions: some View {
        if let draft, draft.availability == .available {
            if changed {
                NotchIconButton(symbol: "arrow.uturn.backward", title: strings.revert, action: revert)
                    .disabled(applying)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            NotchPillButton(title: strings.apply, prominent: canApply, action: apply)
                .disabled(!canApply)
        }
    }

    private var message: String {
        if let notice { return notice }
        switch (draft ?? service.current).availability {
        case .available: return strings.hint
        case .singleDisplay: return strings.singleDisplay
        case .mirrored: return strings.mirrored
        }
    }

    private var changed: Bool {
        guard let base, let draft else { return false }
        return !draft.matches(base)
    }

    private var canApply: Bool {
        guard !applying, let draft, draft.availability == .available else { return false }
        return changed
    }

    // MARK: Canvas

    private func canvas(_ draft: DisplayArrangement) -> some View {
        GeometryReader { proxy in
            let fit = drag?.fit ?? DisplayArrangementFit(bounds: draft.bounds, in: proxy.size, inset: Self.inset)
            let zoom = drag.map { drag in
                DisplayArrangementZoom(scale: drag.scale, region: drag.fit.rect(Self.region(drag, draft)),
                                       canvas: proxy.size, inset: Self.inset)
            } ?? DisplayArrangementZoom()
            ZStack(alignment: .topLeading) {
                if let drag, let landing = draft.display(drag.id) {
                    // Where the display lands when it is let go.
                    let rect = fit.rect(landing.frame)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(.white.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        // The outline slides to each new place the display would take.
                        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: landing.frame)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
                ForEach(draft.displays) { display in
                    box(display, fit: fit, canvas: proxy.size)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            // The zoom eases on its own spring, so the dragged display keeps
            // up with the pointer while the canvas makes room around it.
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) { content in
                content
                    .scaleEffect(zoom.scale, anchor: .center)
                    .offset(zoom.shift)
            }
        }
        .coordinateSpace(.named(Self.canvasSpace))
        .modifier(NotchControlSurface(cornerRadius: 12, interactive: false))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxHeight: .infinity)
    }

    private func box(_ display: ArrangedDisplay, fit: DisplayArrangementFit, canvas: CGSize) -> some View {
        let dragged = drag?.id == display.id
        let frame = dragged ? CGRect(origin: drag?.origin ?? display.frame.origin, size: display.frame.size) : display.frame
        let rect = fit.rect(frame)
        let name = display.name.isEmpty ? strings.display : display.name
        let selected = selection == display.id
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(LinearGradient(colors: [.white.opacity(display.isMain ? 0.2 : 0.14),
                                               .white.opacity(display.isMain ? 0.1 : 0.06)],
                                      startPoint: .top, endPoint: .bottom))
            label(display, name: name)
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            shape.strokeBorder(.white.opacity(selected || dragged ? 0.85 : 0.22), lineWidth: selected || dragged ? 1.5 : 0.75)
        }
        .frame(width: rect.width, height: rect.height)
        // The display lifts as it is picked up and settles as it is let go,
        // on a spring of its own so its position keeps up with the pointer.
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.68)) { content in
            content
                .scaleEffect(dragged && !reduceMotion ? 1.06 : 1)
                .shadow(color: .black.opacity(dragged ? 0.55 : 0.2), radius: dragged ? 14 : 3, y: dragged ? 6 : 1)
        }
        .offset(x: rect.minX, y: rect.minY)
        .zIndex(dragged ? 2 : selected ? 1 : 0)
        .onTapGesture { if !display.isMain { selection = display.id } }
        .gesture(display.isMain || applying ? nil : DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.canvasSpace))
            .onChanged { value in dragChanged(display, fit: fit, canvas: canvas, translation: value.translation) }
            .onEnded { _ in
                withAnimation(reduceMotion ? nil : Self.settle) { drag = nil }
            })
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(display.isMain ? strings.mainDisplay : resolution(display))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(DisplayMoveActions(display: display, strings: strings) { side in place(display.id, side) })
    }

    /// The glyph, name and size where the box has room, then less of them.
    /// The main display says so in a badge, and keeps it longest.
    @ViewBuilder private func label(_ display: ArrangedDisplay, name: String) -> some View {
        let glyph = Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
        let title = Text(name).font(.system(size: 10, weight: .semibold)).lineLimit(1)
        let size = Text(resolution(display)).font(.system(size: 9).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5)).lineLimit(1)
        if display.isMain {
            let badge = Label(strings.mainDisplay, systemImage: "menubar.rectangle")
                .labelStyle(MainBadgeStyle())
            ViewThatFits(in: .vertical) {
                VStack(spacing: 3) { glyph; title; badge; size }
                VStack(spacing: 3) { glyph; title; badge }
                VStack(spacing: 2) { title; badge }
                badge
                Image(systemName: "menubar.rectangle").font(.system(size: 10, weight: .semibold))
            }
        } else {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 3) { glyph; title; size }
                VStack(spacing: 2) { glyph; title }
                title.minimumScaleFactor(0.7)
                glyph.font(.system(size: 10, weight: .medium))
            }
        }
    }

    private func resolution(_ display: ArrangedDisplay) -> String {
        "\(Int(display.frame.width)) × \(Int(display.frame.height))"
    }

    private func dragChanged(_ display: ArrangedDisplay, fit: DisplayArrangementFit, canvas: CGSize, translation: CGSize) {
        guard let draft else { return }
        var current = drag ?? Drag(id: display.id, start: display.frame.origin, fit: fit,
                                   limits: draft.reach(of: display.id), origin: display.frame.origin)
        let distance = current.fit.distance(translation)
        let size = display.frame.size, limits = current.limits
        // Past every place it could land, the display goes no further.
        current.origin = CGPoint(
            x: min(max(current.start.x + distance.width, limits.minX), max(limits.minX, limits.maxX - size.width)),
            y: min(max(current.start.y + distance.height, limits.minY), max(limits.minY, limits.maxY - size.height)))
        var moved = draft, loose = draft
        moved.move(display.id, toward: current.origin, snapDistance: Self.snapPoints / current.fit.scale)
        loose.move(display.id, toward: current.origin)
        // An edge clicking into line with its neighbor's is felt, once.
        let landed = moved.display(display.id)?.frame.origin
        let snapped = landed != loose.display(display.id)?.frame.origin ? landed : nil
        if let snapped, snapped != current.snapped { notch.provideHapticFeedback() }
        current.snapped = snapped
        let needed = DisplayArrangementZoom.scale(fitting: current.fit.rect(Self.region(current, moved)),
                                                  in: canvas, inset: Self.inset)
        current.scale = min(current.scale, needed)
        drag = current
        selection = display.id
        notice = nil
        self.draft = moved
    }

    /// What the canvas keeps in view during a drag: the displays where they
    /// would land, and the dragged one where the pointer holds it.
    private static func region(_ drag: Drag, _ draft: DisplayArrangement) -> CGRect {
        guard let size = draft.display(drag.id)?.frame.size else { return draft.bounds }
        return draft.bounds.union(CGRect(origin: drag.origin, size: size))
    }

    private static let canvasSpace = "displayArrangementCanvas"
    private static let settle = Animation.spring(response: 0.34, dampingFraction: 0.82)

    // MARK: Footer

    private func footer(_ draft: DisplayArrangement) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
            if let selection, draft.display(selection) != nil {
                placementButtons(selection, current: draft.side(of: selection))
            }
        }
        .frame(minHeight: 32)
    }

    private func placementButtons(_ id: CGDirectDisplayID, current: DisplaySide?) -> some View {
        HStack(spacing: 2) {
            ForEach(DisplaySide.allCases, id: \.self) { side in
                let title = title(side)
                Button { place(id, side) } label: {
                    PlacementGlyph(side: side, active: current == side)
                        .frame(width: 30, height: 28)
                        .background(.white.opacity(current == side ? 0.12 : 0),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(NotchButtonStyle(cornerRadius: 9))
                .disabled(applying)
                .help(title)
                .accessibilityLabel(title)
                .accessibilityAddTraits(current == side ? .isSelected : [])
            }
        }
        .padding(2)
        .modifier(NotchControlSurface(cornerRadius: 11))
    }

    private func title(_ side: DisplaySide) -> String {
        switch side {
        case .left: return strings.moveLeft
        case .right: return strings.moveRight
        case .above: return strings.moveAbove
        case .below: return strings.moveBelow
        }
    }

    // MARK: Actions

    private func place(_ id: CGDirectDisplayID, _ side: DisplaySide) {
        notice = nil
        selection = id
        withAnimation(reduceMotion ? nil : Self.settle) {
            draft?.place(id, side)
        }
    }

    private func begin() {
        service.refresh()
        base = service.current
        draft = service.current
        drag = nil
        notice = nil
        let secondary = service.current.displays.filter { !$0.isMain }
        if !secondary.contains(where: { $0.id == selection }) { selection = secondary.first?.id }
    }

    private func revert() {
        withAnimation(reduceMotion ? nil : Self.settle) { draft = base }
        notice = nil
    }

    private func close() {
        notch.arrangingDisplays = false
    }

    private func apply() {
        guard canApply, let base, let draft else { return }
        applying = true
        notch.concealForDisplayChange()
        service.apply(draft, basedOn: base) { result in
            applying = false
            if result != .applied { notch.revealAfterDisplayChange() }
            // macOS may settle the displays somewhat differently; show what
            // it chose and keep the editor open on it.
            withAnimation(reduceMotion ? nil : Self.settle) { begin() }
            switch result {
            case .applied:
                settlingUntil = Date().addingTimeInterval(2)
                notch.provideHapticFeedback()
            case .changed: notice = strings.changed
            case .failed: notice = strings.failed
            }
        }
    }
}

/// The main display's badge: the menu bar it keeps, and its name for it.
private struct MainBadgeStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 8, weight: .semibold))
            configuration.title.font(.system(size: 8.5, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 6)
        .frame(height: 15)
        .background(.white.opacity(0.14), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
    }
}

/// The main display with a smaller one against one of its sides.
private struct PlacementGlyph: View {
    let side: DisplaySide
    let active: Bool

    var body: some View {
        let horizontal = side == .left || side == .right
        let sign: CGFloat = side == .left || side == .above ? -1 : 1
        ZStack {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(.white.opacity(active ? 0.5 : 0.3))
                .frame(width: 11, height: 8)
                .offset(x: horizontal ? -sign * 4 : 0, y: horizontal ? 0 : -sign * 3)
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(.white.opacity(active ? 1 : 0.7))
                .frame(width: 7, height: 5)
                .offset(x: horizontal ? sign * 6 : 0, y: horizontal ? 0 : sign * 4.5)
        }
        .accessibilityHidden(true)
    }
}

/// VoiceOver and Full Keyboard Access put a secondary display against a side
/// of the main display, the moves the placement buttons make.
private struct DisplayMoveActions: ViewModifier {
    let display: ArrangedDisplay
    let strings: DisplayArrangementStrings
    let place: (DisplaySide) -> Void

    func body(content: Content) -> some View {
        if display.isMain {
            content
        } else {
            content
                .accessibilityAction(named: strings.moveLeft) { place(.left) }
                .accessibilityAction(named: strings.moveRight) { place(.right) }
                .accessibilityAction(named: strings.moveAbove) { place(.above) }
                .accessibilityAction(named: strings.moveBelow) { place(.below) }
        }
    }
}
