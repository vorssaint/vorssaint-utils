// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Feedback is local to a visible control. No recurring work is needed.
/// The pointer lifts a control slightly and a press settles it back, which is
/// what makes the panel feel physical rather than painted on.
struct NotchButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 10
    var lifts = true
    /// A light wash under the pointer.
    var highlights = true
    /// A shortcut keeps the full row clickable even when its label is short.
    var hitHeight: CGFloat?
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let active = enabled && hovered
        let wash = colorScheme == .light ? Color.black.opacity(0.08) : Color.white.opacity(0.12)
        configuration.label
        let highlighted = configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(active && highlights ? wash : .clear)
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
        hitArea(highlighted)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(reduceMotion || !lifts ? 1
                         : configuration.isPressed ? 0.93 : (active ? 1.04 : 1))
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.32),
                       value: configuration.isPressed)
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.24), value: hovered)
            .onHover { hovered = $0 }
    }

    @ViewBuilder private func hitArea<Content: View>(_ content: Content) -> some View {
        if let hitHeight {
            content.frame(height: hitHeight, alignment: .top)
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            content
        }
    }
}

extension NotchArtworkTint {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}

/// The bars with the live levels attached. Only this small view observes the
/// audio service, so its thirty updates a second never re-render the island.
struct NotchLiveEqualizerBars: View {
    var isPlaying = true
    var bars = 4
    var barWidth: CGFloat = 2.5
    var height: CGFloat = 14
    var tint: Color = .white
    @ObservedObject private var audio = NotchAudioLevelService.shared

    var body: some View {
        NotchEqualizerBars(isPlaying: isPlaying, bars: bars, barWidth: barWidth, height: height, tint: tint,
                           live: audio.levels)
    }
}

/// A level readout in the same language as the notch's sliders, instead of the
/// thin system bar, so every meter in the panel matches.
struct NotchMeter: View {
    let value: Double
    var height: CGFloat = 5
    var tint: Color = .primary

    var body: some View {
        let fraction = value.isFinite ? min(1, max(0, value)) : 0
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(.primary.opacity(0.14))
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.9))
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * fraction))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A clock's digits roll into the next reading, downward while it counts
/// down and upward while it counts up; Reduce Motion changes them in place.
struct NotchRollingDigits: ViewModifier {
    let value: String
    let countsDown: Bool
    /// Off in the closed island, where only the part above the seconds rolls.
    var everySecond = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(.numericText(countsDown: countsDown))
            .animation(reduceMotion ? nil : .smooth(duration: 0.3),
                       value: NotchTimerSupport.rollingValue(value, everySecond: everySecond))
    }
}

/// Draws a strip from what its activity reported while it was on the island.
/// An activity that ends says so before the island swaps its strip out, and
/// the strip on its way out drew the empty reading for those frames and
/// through the fade into what comes next.
struct NotchStripHold<Value: Equatable, Content: View>: View {
    private let value: Value
    private let shows: Bool
    private let content: (Value) -> Content
    @State private var held: Value

    /// `shows` is whether the activity is still on the island.
    init(_ value: Value, shows: Bool, @ViewBuilder content: @escaping (Value) -> Content) {
        self.value = value
        self.shows = shows
        self.content = content
        _held = State(initialValue: value)
    }

    var body: some View {
        content(shows ? value : held)
            .onChange(of: value) { _, value in
                if shows { held = value }
            }
    }
}

/// Swaps a strip and the companion at rest through black: the one leaving is
/// gone halfway through the island's crossfade and the one arriving comes in
/// over the rest of it, so the companion never shows half faded over the
/// strip's text in the same place.
struct NotchFadeThrough: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(max(0, progress * 2 - 1))
    }
}

extension AnyTransition {
    static var notchFadeThrough: AnyTransition {
        .modifier(active: NotchFadeThrough(progress: 0), identity: NotchFadeThrough(progress: 1))
    }
}

struct NotchIconButton: View {
    let symbol: String
    let title: String
    var selected = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.55)))
                .contentTransition(.symbolEffect(.replace))
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: symbol)
                .frame(width: 28, height: 28)
                .background(.primary.opacity(selected ? 0.12 : 0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The island's way to its sections, in its top row or on a page that
/// lays out its own top, while nothing floating beside the island offers it.
struct NotchSectionsButton: View {
    let action: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        NotchIconButton(symbol: "square.grid.2x2", title: FeatureStrings.notch(l10n.language).sectionsTitle, action: action)
    }
}

/// The island's own secondary-click actions: Explore, Keep Open, Settings,
/// and Collapse. Pages with their own menus append this after a Divider so
/// those actions stay reachable on every row.
struct NotchIslandContextMenu: View {
    @ObservedObject private var service = NotchService.shared
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var updates = UpdateService.shared

    private var text: NotchStrings { FeatureStrings.notch(l10n.language) }
    private var updateOffered: Bool {
        if case .available = updates.state { return true }
        return false
    }

    var body: some View {
        if !service.modules.isEmpty {
            Button(action: service.toggleSections) {
                Label(service.showingSections ? l10n.s.obBack : text.sectionsTitle, systemImage: "square.grid.2x2")
            }
        }
        Button {
            service.pinned.toggle()
        } label: {
            Label(service.pinned ? text.unpin : text.pin, systemImage: service.pinned ? "pin.slash" : "pin")
        }
        Button(action: service.openSettings) {
            Label(l10n.s.menuSettings, systemImage: "gearshape")
        }
        // An offer the row has no room for still reaches the island.
        if updateOffered {
            Button(action: service.showUpdate) {
                Label(l10n.s.updateBannerAction, systemImage: "arrow.down.circle")
            }
        }
        Divider()
        Button(action: service.collapse) {
            Label(text.collapse, systemImage: "chevron.up")
        }
    }
}

/// A short island puts the glyph beside its message; taller ones stack them.
/// Actions, when a page has a next step to offer, follow the message.
struct NotchEmptyView<Actions: View>: View {
    let symbol: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 12) {
                glyph
                label.multilineTextAlignment(.center).frame(maxWidth: 250)
                actions()
            }
            HStack(spacing: 14) {
                glyph
                VStack(alignment: .leading, spacing: 10) {
                    label.frame(maxWidth: 260, alignment: .leading)
                    actions()
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var glyph: some View {
        Image(systemName: symbol)
            .font(.system(size: 26, weight: .light))
            .foregroundStyle(.primary.opacity(0.65))
            .frame(width: 56, height: 56)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityHidden(true)
    }

    private var label: some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension NotchEmptyView where Actions == EmptyView {
    init(symbol: String, message: String) {
        self.init(symbol: symbol, message: message) { EmptyView() }
    }
}

/// An empty page's next step, as a word on a pill. The step the page leads
/// to is filled, and any other stays plain beside it.
struct NotchPillButton: View {
    let title: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: prominent ? .semibold : .medium))
                .foregroundStyle(.primary.opacity(prominent ? 1 : 0.7))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(.primary.opacity(prominent ? 0.14 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 14))
    }
}

struct NotchArtwork: View {
    let image: NSImage?
    let size: CGFloat
    /// A player that sends no cover, as Firefox and Zen do, shows its own
    /// icon in its place, so the song still says where it plays.
    var source: RadialNowPlayingSnapshot? = nil

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let icon = source.flatMap(RadialNowPlayingApplication.icon(for:)) {
                Color.black.overlay {
                    Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().padding(size * 0.14)
                }
            } else {
                Color.black.overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.3, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.19, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}

/// Items fill each column top to bottom and continue sideways, so a short
/// island scrolls to the side and never down. Whenever everything fits
/// without scrolling, the items read left to right instead, in rows of equal
/// cells across the full width, and a short last row sits centered. A rail
/// given `leastSpacing` closes its gaps toward it before it scrolls.
struct NotchRail<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let rows: Int
    let itemWidth: CGFloat
    let width: CGFloat
    var spacing: CGFloat = 8
    var leastSpacing: CGFloat? = nil
    var rowSpacing: CGFloat = 8
    var scrollTarget: Item.ID? = nil
    @ViewBuilder let content: (Item) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var columns: Int { NotchLayout.railColumns(count: items.count, rows: rows) }
    private var starts: [Int] { Array(stride(from: 0, to: items.count, by: max(1, rows))) }
    private var rowStarts: [Int] { Array(stride(from: 0, to: items.count, by: max(1, columns))) }
    /// Nil while the rail scrolls.
    private var gap: CGFloat? {
        NotchLayout.railGap(columns: columns, itemWidth: itemWidth, spacing: spacing,
                            least: leastSpacing ?? spacing, width: width)
    }

    // Scroll to the column itself: its identity is known before lazy children
    // are created, including a target well outside the current viewport.
    private var targetColumn: Int? {
        guard let scrollTarget, let index = items.firstIndex(where: { $0.id == scrollTarget }) else { return nil }
        return index / max(1, rows) * max(1, rows)
    }

    var body: some View {
        if let gap {
            let cell = (width - CGFloat(max(0, columns - 1)) * gap) / CGFloat(max(1, columns))
            VStack(spacing: rowSpacing) {
                ForEach(rowStarts, id: \.self) { start in row(start, cell: cell, gap: gap) }
            }
        } else {
            ScrollViewReader { proxy in
                // Legacy scroll bars would take a row's worth of height; the
                // column cut at the edge is the cue that more follows.
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: spacing) {
                        ForEach(starts, id: \.self) { start in column(start).frame(width: itemWidth).id(start) }
                    }
                    .contentShape(Rectangle())
                }
                .scrollIndicators(.never)
                .notchScrollEdgeFade(.horizontal)
                .onAppear {
                    if let targetColumn { proxy.scrollTo(targetColumn, anchor: .center) }
                }
                .onChange(of: targetColumn) { _, target in
                    guard let target else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }

    private func row(_ start: Int, cell: CGFloat, gap: CGFloat) -> some View {
        HStack(alignment: .top, spacing: gap) {
            ForEach(items[start..<min(items.count, start + max(1, columns))]) { item in
                content(item).frame(width: cell)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func column(_ start: Int) -> some View {
        VStack(spacing: rowSpacing) {
            ForEach(items[start..<min(items.count, start + max(1, rows))]) { item in
                content(item)
            }
        }
    }
}

private struct NotchGlassSurfaceKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NotchLightBackgroundKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NotchUpperLightOverrideKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

private struct NotchLowerLightOverrideKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var notchGlassSurface: Bool {
        get { self[NotchGlassSurfaceKey.self] }
        set { self[NotchGlassSurfaceKey.self] = newValue }
    }

    var notchLightBackground: Bool {
        get { self[NotchLightBackgroundKey.self] }
        set { self[NotchLightBackgroundKey.self] = newValue }
    }

    var notchUpperLightOverride: Bool? {
        get { self[NotchUpperLightOverrideKey.self] }
        set { self[NotchUpperLightOverrideKey.self] = newValue }
    }

    var notchLowerLightOverride: Bool? {
        get { self[NotchLowerLightOverrideKey.self] }
        set { self[NotchLowerLightOverrideKey.self] = newValue }
    }

    /// A page drawn in Settings to preview the island. It shows what the
    /// island shows but must leave the island's state and the keyboard alone.
    var notchSettingsPreview: Bool {
        get { self[NotchSettingsPreviewKey.self] }
        set { self[NotchSettingsPreviewKey.self] = newValue }
    }
}

private struct NotchSettingsPreviewKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NotchBandEnvironmentKey: EnvironmentKey {
    static let defaultValue = NotchBand()
}

extension EnvironmentValues {
    /// The open island's top row, where the page's own controls go: beside
    /// the camera, or across the top of an island without one.
    var notchBand: NotchBand {
        get { self[NotchBandEnvironmentKey.self] }
        set { self[NotchBandEnvironmentKey.self] = newValue }
    }
}

/// Controls a page hands the island's top row. The island names no page, so
/// the row holds what the page needs at hand, and the island adds its own
/// around them: the way back on its leading side, an update or the pin on
/// its trailing side.
struct NotchBandItems {
    var leading: AnyView?
    var trailing: AnyView?
}

struct NotchBandKey: PreferenceKey {
    static var defaultValue = NotchBandItems()

    static func reduce(value: inout NotchBandItems, nextValue: () -> NotchBandItems) {
        let next = nextValue()
        if let leading = next.leading { value.leading = leading }
        if let trailing = next.trailing { value.trailing = trailing }
    }
}

extension View {
    /// Puts controls in the island's top row, beside the camera where they
    /// fit there. The page keeps their state: they are drawn from its body.
    /// Each call sets only its own sides, so an outer call leaves the other
    /// side to what the page inside it set.
    func notchBand<Leading: View, Trailing: View>(@ViewBuilder leading: () -> Leading,
                                                  @ViewBuilder trailing: () -> Trailing) -> some View {
        let leading = AnyView(leading()), trailing = AnyView(trailing())
        return transformPreference(NotchBandKey.self) { $0.leading = leading; $0.trailing = trailing }
    }

    func notchBand<Leading: View>(@ViewBuilder leading: () -> Leading) -> some View {
        let leading = AnyView(leading())
        return transformPreference(NotchBandKey.self) { $0.leading = leading }
    }

    func notchBand<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        let trailing = AnyView(trailing())
        return transformPreference(NotchBandKey.self) { $0.trailing = trailing }
    }
}

/// The open island's top row: a page's controls on either side of the
/// camera, each side kept clear of it, or one row across an island without
/// one, its leading controls at the start and its trailing ones at the end.
struct NotchBandRow<Leading: View, Trailing: View>: View {
    let band: NotchBand
    /// A side a level reading covers for a moment: its controls stay in place
    /// and keep their state, out of sight and out of reach.
    var covered: HorizontalEdge? = nil
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 0) {
            side(covered == .leading) {
                HStack(spacing: 6) { leading() }
            }
            .frame(width: band.besideCamera ? band.side : nil, alignment: .leading)
            .frame(maxWidth: band.besideCamera ? nil : .infinity, alignment: .leading)
            Spacer(minLength: band.besideCamera ? 0 : 12)
            side(covered == .trailing) {
                HStack(spacing: 6) { trailing() }
            }
            .frame(width: band.besideCamera ? band.side : nil, alignment: .trailing)
            // Across the top the trailing controls take what they need first,
            // measured against the room the row has, so whatever has to give
            // way (the island's own marks first) is told how much there is.
            .layoutPriority(band.besideCamera ? 0 : 1)
        }
        .frame(height: band.height)
    }

    private func side<Content: View>(_ hidden: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
    }
}

/// The native host publishes the same path used by its animated mask. Keeping
/// this in canvas coordinates avoids scaling the glass's corners independently.
final class NotchBackdropPresentation: ObservableObject {
    @Published var contour = Path()
    var quickViewContour = Path()
    @Published var usesGlass = false
    /// When true, `NotchQuickAccessView` hosts the unified `GlassEffectContainer`
    /// so the island and emerging quick-access buttons share one glass surface.
    var usesUnifiedGlass = false
    /// The pointer is on the island, which darkens resting glass.
    @Published var pointerOver = false
    /// Resting glass is drawn now; the Command Bar keeps the island black.
    @Published var restingGlass = false
    /// The camera strip's height in points, which the translucent background
    /// keeps black at every island height.
    @Published var stripHeight: CGFloat = 0
    @Published private(set) var fade = NotchGlassFade.open
    /// The menu bar a floating capsule leaves below itself, part of the
    /// surface height a fade is planned in.
    var floatingGap: CGFloat = 0
    private var visualStartHeight: CGFloat = 0
    private var visualEndHeight: CGFloat = 0
    private var visualEndsInGlass = true

    /// Measured from the top edge, as the fade is planned: a floating
    /// capsule's contour starts below it and ends above the surface's bottom.
    var openness: Double { Double(fade.openness(atHeight: contourBottom + floatingGap)) }
    fileprivate var contourBottom: CGFloat { contour.boundingRect.isNull ? 0 : contour.boundingRect.maxY }

    /// How much of the resting black still lies beneath the glass. It lets go
    /// as the glass opens and is gone once the glass is fully open, so an
    /// opening never settles over a black that then vanishes at once.
    var restingBlack: Double { 1 - openness }

    var visualBlackVeil: Double {
        guard usesGlass else { return 1 }
        if fade == .open, restingBlack <= 0.001 { return 0 }
        let baseHeight = max(stripHeight, 32)
        let height = contourBottom + floatingGap
        guard height > baseHeight + 1 else { return 1 }
        if visualEndsInGlass {
            let span = max(48, min(140, max(visualEndHeight - baseHeight, 120)))
            let t = min(1, max(0, Double((height - baseHeight) / span)))
            return pow(1 - t, 1.8)
        } else {
            let span = max(48, visualStartHeight - baseHeight)
            let t = min(1, max(0, Double((height - baseHeight) / span)))
            return pow(1 - t, 1.6)
        }
    }

    /// Plans a resize from `start` to `end` from what is on screen now.
    func planFade(from start: CGFloat, to end: CGFloat, endsInGlass: Bool) {
        visualStartHeight = start
        visualEndHeight = end
        visualEndsInGlass = endsInGlass
        setFade(.plan(from: start, to: end, endsInGlass: endsInGlass,
                      current: usesGlass ? fade.openness(atHeight: start) : 0))
    }

    func openFully() {
        visualEndsInGlass = true
        visualStartHeight = 0
        visualEndHeight = 0
        setFade(.open)
    }

    /// The fade follows the moving contour frame by frame; SwiftUI must not
    /// add an animation of its own on top.
    private func setFade(_ next: NotchGlassFade) {
        guard fade != next else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { fade = next }
    }
}

struct NotchBackdropShape: Shape {
    var contour: Path
    func path(in rect: CGRect) -> Path { contour }
}

struct NotchWindowBackground: View {
    @ObservedObject var presentation: NotchBackdropPresentation
    @AppStorage(DefaultsKey.notchLiquidGlassEnabled) private var glass = false
    @AppStorage(DefaultsKey.notchLiquidGlassStyle) private var glassStyleRaw = ""
    @AppStorage(DefaultsKey.notchTranslucentBackground) private var translucent = false

    var body: some View {
        let style = NotchLiquidGlassStyle.resolved(enabled: glass, stored: glassStyleRaw)
        NotchSurfaceBackground(
            presentation: presentation,
            glass: style != .normal,
            translucent: translucent,
            glassStyle: style
        )
    }
}

/// Keep the upper content dark and open the lower surface into a refractive lip.
struct NotchSurfaceBackground: View {
    @ObservedObject var presentation: NotchBackdropPresentation
    let glass: Bool
    var translucent = false
    var glassStyle: NotchLiquidGlassStyle = .full
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var offersGlass: Bool {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) { return glass && !reduceTransparency }
#endif
        return false
    }

    @AppStorage(DefaultsKey.notchRestingGlass) private var restingGlass = false
    @AppStorage(DefaultsKey.notchRestingGlassTint) private var restingTint = NotchRestingGlass.defaultTint
    @AppStorage(DefaultsKey.notchRestingGlassFrost) private var restingFrost = NotchRestingGlass.defaultFrost

    private var showsGlass: Bool { offersGlass && presentation.usesGlass }
    /// The host turns resting glass off while the Command Bar is open.
    private var drawsRestingGlass: Bool { restingGlass && presentation.restingGlass && !reduceTransparency }
    private var showsTranslucent: Bool {
        translucent && !offersGlass && presentation.usesGlass && !reduceTransparency
    }

    var body: some View {
        ZStack {
            // The black the island rests in stays beneath the glass until
            // the glass has opened, and the glass exists only while that
            // black lets it show, so the window's resizes at either end of a
            // transition happen in plain black.
            restingSurface.opacity(showsGlass || showsTranslucent ? presentation.visualBlackVeil : 1)
            // Without either, an opening island covers resting glass with
            // the black an open panel stands on, rising as it opens.
            let openBlack = NotchRestingGlass.openBlack(restingGlass: drawsRestingGlass,
                                                        opening: presentation.usesGlass,
                                                        openSurfaceDrawn: showsGlass || showsTranslucent,
                                                        openness: presentation.openness)
            if openBlack > 0 {
                Color.black
                    .opacity(openBlack)
                    .mask(NotchBackdropShape(contour: presentation.contour))
            }
#if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                if showsGlass, presentation.visualBlackVeil < 0.999 {
                    liquidGlassSurface
                } else if showsTranslucent, presentation.restingBlack < 1 {
                    translucentOrBlack
                }
            } else if showsTranslucent, presentation.restingBlack < 1 {
                translucentOrBlack
            }
#else
            if showsTranslucent, presentation.restingBlack < 1 {
                translucentOrBlack
            }
#endif
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

#if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var liquidGlassSurface: some View {
        let shape = NotchBackdropShape(contour: presentation.contour)
        let topStrip = presentation.floatingGap == 0 ? presentation.stripHeight : 0
        return ZStack(alignment: .top) {
            if !presentation.usesUnifiedGlass || contrast == .increased {
                GlassEffectContainer {
                    Color.clear
                        .glassEffect(.clear.tint(.black.opacity(contrast == .increased ? 0.42 : 0.10)), in: shape)
                        .environment(\.appearsActive, true)
                        .materialActiveAppearance(.active)
                }
            }
            if (topStrip > 0 || glassStyle == .semi), presentation.contourBottom > 0 {
                let stops = glassStyle == .semi
                    ? Self.semiLiquidGlassFeather(height: presentation.contourBottom, stripHeight: topStrip)
                    : Self.cameraHousingFeather(height: presentation.contourBottom, stripHeight: topStrip)
                LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
                    .frame(height: presentation.contourBottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .mask(shape)
            }
        }
    }
#endif

    /// Solid black across the camera housing and upper half (~44% height),
    /// smoothly dissolving into a smoked clear refractive Liquid Glass lower lip.
    static func semiLiquidGlassFeather(height: CGFloat, stripHeight: CGFloat) -> [Gradient.Stop] {
        guard height > 0 else {
            return [Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .clear, location: 1)]
        }
        let topSolid = max(min(1, Double(max(0, stripHeight) / height)), 0.44)
        guard topSolid < 0.92 else {
            return [Gradient.Stop(color: .black, location: 0), Gradient.Stop(color: .black, location: 1)]
        }
        var stops = [
            Gradient.Stop(color: .black, location: 0),
            Gradient.Stop(color: .black, location: topSolid)
        ]
        let featherEnd = 0.92
        stops.append(contentsOf: (1...16).map { index in
            let t = Double(index) / 16
            let location = topSolid + (featherEnd - topSolid) * t
            let opacity = 0.08 + 0.92 * pow(1 - t, 2.2)
            return Gradient.Stop(color: .black.opacity(opacity), location: location)
        })
        stops.append(Gradient.Stop(color: .black.opacity(0.08), location: 1))
        return stops
    }

    /// Solid black over the physical camera housing (`stripHeight`) followed by
    /// an 18 pt ease-out feather into the unobstructed clear Liquid Glass body below.
    static func cameraHousingFeather(height: CGFloat, stripHeight: CGFloat) -> [Gradient.Stop] {
        guard height > 0, stripHeight > 0 else {
            return [Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .clear, location: 1)]
        }
        let topFraction = min(1, max(0, Double(stripHeight / height)))
        guard topFraction < 1 else {
            return [Gradient.Stop(color: .black, location: 0), Gradient.Stop(color: .black, location: 1)]
        }
        let featherEnd = min(1, topFraction + Double(18 / height))
        var stops = [
            Gradient.Stop(color: .black, location: 0),
            Gradient.Stop(color: .black, location: topFraction)
        ]
        if featherEnd > topFraction {
            stops.append(contentsOf: (1...16).map { index in
                let t = Double(index) / 16
                let location = topFraction + (featherEnd - topFraction) * t
                return Gradient.Stop(color: .black.opacity(pow(1 - t, 2.2)), location: location)
            })
        }
        if featherEnd < 1 {
            stops.append(Gradient.Stop(color: .clear, location: 1))
        }
        return stops
    }

    /// The dimming over the glass, from the top of the island to its lip. Near
    /// a black strip the lip closes up, so the last frames of a collapse
    /// already match the resting island.
    static func shade(openness: Double, contrast: ColorSchemeContrast) -> [Gradient.Stop] {
        (0...64).map { index in
            let t = Double(index) / 64
            return Gradient.Stop(
                color: .black.opacity(1 - openness * (contrast == .increased ? 0.10 : 0.45) * pow(t, 2.5)),
                location: t)
        }
    }
}

extension NotchSurfaceBackground {
    /// What the island rests in: black, or with resting glass on, the
    /// system's behind-window blur under a black tint, both adjustable.
    @ViewBuilder var restingSurface: some View {
        let box = presentation.contour.boundingRect.integral
        if drawsRestingGlass, !box.isNull, box.width > 0, box.height > 0 {
            let surface = NotchRestingGlass.surface(tint: restingTint, frost: restingFrost,
                                                    pointerOver: presentation.pointerOver)
            ZStack(alignment: .topLeading) {
                // Kept in place at zero frost, so hovering fades it in.
                NotchTranslucentMaterial(contour: presentation.contour.offsetBy(dx: -box.minX, dy: -box.minY).cgPath)
                    .frame(width: box.width, height: box.height)
                    .padding(EdgeInsets(top: box.minY, leading: box.minX, bottom: 0, trailing: 0))
                    .opacity(surface.frost)
                Color.black
                    .opacity(surface.tint)
                    .mask(NotchBackdropShape(contour: presentation.contour))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(NotchMotionTokens.restingHover(reduceMotion: reduceMotion), value: presentation.pointerOver)
        } else {
            Color.black
        }
    }

    /// The system's behind-window blur while the island is open, black over
    /// the camera strip so every open state meets the housing as the resting
    /// island does. Reduce Transparency keeps it black.
    @ViewBuilder var translucentOrBlack: some View {
        if translucent, presentation.usesGlass, !reduceTransparency {
            let shape = NotchBackdropShape(contour: presentation.contour)
            let height = presentation.contourBottom
            let stops = NotchTranslucentTint.stops(height: height, stripHeight: presentation.stripHeight,
                                                   openness: presentation.openness,
                                                   increasedContrast: contrast == .increased)
                .map { Gradient.Stop(color: .black.opacity($0.opacity), location: $0.location) }
            // The blur covers only the island's box. Its mask image is drawn
            // again on every frame of a resize, and at the stage's size it
            // would be as large as the largest display.
            let box = presentation.contour.boundingRect.integral
            ZStack(alignment: .topLeading) {
                if !box.isNull, box.width > 0, box.height > 0 {
                    NotchTranslucentMaterial(contour: presentation.contour.offsetBy(dx: -box.minX, dy: -box.minY).cgPath)
                        .frame(width: box.width, height: box.height)
                        .padding(EdgeInsets(top: box.minY, leading: box.minX, bottom: 0, trailing: 0))
                }
                LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .mask(shape)
            }
        } else {
            Color.black
        }
    }
}

/// `NSVisualEffectView` blurs behind the window only inside its mask image,
/// so the mask follows the island's contour as it animates.
private struct NotchTranslucentMaterial: NSViewRepresentable {
    let contour: CGPath

    func makeNSView(context: Context) -> NotchTranslucentView {
        let view = NotchTranslucentView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NotchTranslucentView, context: Context) {
        view.contour = contour
    }
}

private final class NotchTranslucentView: NSVisualEffectView {
    var contour: CGPath? {
        didSet { if contour != oldValue { updateMask() } }
    }

    override var isFlipped: Bool { true }

    /// The view follows the island's box, so each new size gets its mask at
    /// once. Without one the whole view would blur.
    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        if resized { updateMask() }
    }

    private func updateMask() {
        guard let contour, bounds.width > 0, bounds.height > 0 else {
            maskImage = nil
            return
        }
        maskImage = NSImage(size: bounds.size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(contour)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
    }
}

/// Controls on the glass shell use quiet translucent fills, leaving the
/// refraction to the island rather than stacking separate glass lenses.
struct NotchControlSurface: ViewModifier {
    let cornerRadius: CGFloat
    var selected = false
    var interactive = true
    @AppStorage(DefaultsKey.notchLiquidGlassEnabled) private var glass = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.notchGlassSurface) private var glassSurface
    @Environment(\.notchLightBackground) private var lightBackground

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if glassSurface {
                let fill = lightBackground
                    ? Color.white.opacity(selected ? 0.52 : 0.36)
                    : Color.black.opacity(selected ? 0.22 : 0.14)
                let borderColors: [Color] = lightBackground
                    ? [.black.opacity(selected ? 0.16 : 0.12), .black.opacity(0.05)]
                    : [.white.opacity(selected ? 0.28 : 0.24), .white.opacity(selected ? 0.12 : 0.08)]
                content
                    .background(fill, in: shape)
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(colors: borderColors, startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                    }
                    .shadow(
                        color: Color.black.opacity(lightBackground ? (selected ? 0.08 : 0.05) : (selected ? 0.22 : 0.14)),
                        radius: selected ? 8 : 5,
                        y: selected ? 3 : 2
                    )
            } else {
#if compiler(>=6.2)
                if #available(macOS 26.0, *), glass, !reduceTransparency {
                    content.background(.white.opacity(selected ? 0.12 : 0.065), in: shape)
                        .glassEffect(.regular.interactive(interactive), in: shape)
                } else {
                    content.background(.white.opacity(selected ? 0.12 : 0.065), in: shape)
                }
#else
                content.background(.white.opacity(selected ? 0.12 : 0.065), in: shape)
#endif
            }
        }
        .overlay {
            shape.strokeBorder(.white.opacity(contrast == .increased ? 0.5 : 0), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }
}

extension NotchMotionTokens {
    static func adaptiveInk(reduceMotion: Bool) -> Animation {
        .easeInOut(duration: reduceMotion ? reduceMotionInkDuration : adaptiveInkDuration)
    }

    static func bubbleEmerge(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeOut(duration: scaled(reduceMotionCrossfadeDuration))
            : .spring(duration: scaled(bubbleEmergeDuration), bounce: bubbleEmergeBounce)
    }

    static func bubbleWithdraw(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: scaled(reduceMotionCrossfadeDuration * 0.6))
        }
        return .timingCurve(0.42, 0, 1, 1, duration: scaled(bubbleWithdrawDuration))
    }

    static func contentStaggerReveal(reduceMotion: Bool, index: Int) -> Animation {
        reduceMotion
            ? .easeOut(duration: scaled(reduceMotionCrossfadeDuration))
            : .spring(duration: scaled(contentArrivalSpringDuration), bounce: contentArrivalSpringBounce)
                .delay(scaled(Double(index) * contentStagger))
    }

    static func controlSpring(reduceMotion: Bool, bounce: Double = controlSpringBounce) -> Animation? {
        reduceMotion ? nil : .spring(duration: scaled(controlSpringDuration), bounce: bounce)
    }

    static func wingSpring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: scaled(wingSpringDuration), bounce: wingSpringBounce)
    }

    static func restingHover(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: scaled(restingHoverDuration), bounce: restingHoverBounce)
    }
}

/// Staggers inner notch sections with a subtle blur + scale + opacity entrance.
struct NotchStaggeredReveal: ViewModifier {
    let index: Int
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.notchSettingsPreview) private var preview

    func body(content: Content) -> some View {
        if preview {
            content
        } else {
            content
                .opacity(revealed ? 1 : 0)
                .scaleEffect((reduceMotion || revealed) ? 1 : NotchMotionTokens.contentStaggerScale)
                .blur(radius: (reduceMotion || revealed) ? 0 : NotchMotionTokens.contentStaggerBlur)
                .onAppear {
                    guard !revealed else { return }
                    withAnimation(NotchMotionTokens.contentStaggerReveal(reduceMotion: reduceMotion, index: index)) {
                        revealed = true
                    }
                }
        }
    }
}

/// Hosts Liquid Glass children inside a shared `GlassEffectContainer` on macOS 26.0+.
struct NotchGlassContainer: ViewModifier {
    var spacing: CGFloat = 12

    func body(content: Content) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
#else
        content
#endif
    }
}

/// One entry of a native menu popped up from a SwiftUI control.
struct NotchMenuItem {
    let title: String
    var checked = false
    var symbol: String? = nil
    var enabled = true
    var action: () -> Void = {}

    /// A line between groups of entries.
    static let separator = NotchMenuItem(title: "")
    var isSeparator: Bool { title.isEmpty }
}

/// A control SwiftUI draws in full that pops up a native menu. `Menu`
/// cannot do this: its borderless style turns the label into a pop-up
/// button title, one line cut with an ellipsis, images moved to the front
/// and frames ignored, so anything but a lone glyph loses its shape.
struct NotchMenuButton<Label: View>: View {
    let title: String
    let items: [NotchMenuItem]
    var cornerRadius: CGFloat = 6
    @ViewBuilder let label: () -> Label
    @State private var anchor = NotchMenuAnchor()

    var body: some View {
        Button { anchor.popUp(items) } label: { label() }
            .buttonStyle(NotchButtonStyle(cornerRadius: cornerRadius, lifts: false))
            .background(NotchMenuAnchorView(anchor: anchor))
            .accessibilityLabel(title)
    }
}

/// The way back in the island's top row. It names where it is, as a title
/// did above a detail before the island stopped naming its pages.
struct NotchBandBackButton: View {
    let title: String
    let action: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.55))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .frame(height: 28)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9))
        .help(l10n.s.obBack)
        .accessibilityLabel(l10n.s.obBack)
        .accessibilityValue(title)
    }
}

/// What a menu in the island's top row reads: its current choice, cut to the
/// room its side leaves, with the chevron that says a list opens from it.
struct NotchBandMenuLabel: View {
    let title: String
    var symbol: String? = nil
    var truncation: Text.TruncationMode = .tail

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.primary.opacity(0.55))
            }
            Text(title).lineLimit(1).truncationMode(truncation)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary.opacity(0.85))
        .padding(.horizontal, 7)
        .frame(height: 28)
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// A chooser whose current choice reads in full: up to two centred lines, or
/// one line cut in the middle, with the list as a native menu below it.
struct NotchDeviceMenu: View {
    let title: String
    let current: String
    var width: CGFloat = 100
    var lines = 2
    var alignment: TextAlignment = .center
    let items: [NotchMenuItem]

    var body: some View {
        NotchMenuButton(title: title, items: items) {
            Text("\(current) \(Image(systemName: "chevron.down"))")
                .font(.system(size: 10, weight: .medium))
                .lineLimit(lines)
                .multilineTextAlignment(alignment)
                .truncationMode(lines > 1 ? .tail : .middle)
                .foregroundStyle(.secondary)
                .frame(maxWidth: width, alignment: frameAlignment)
                .padding(.horizontal, 4)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .help(current)
        .accessibilityValue(current)
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

/// Owns the native menu's targets while it is up and remembers the view it
/// pops up from. Menu tracking keeps the island open on its own.
final class NotchMenuAnchor: NSObject {
    fileprivate weak var view: NSView?
    private var actions: [() -> Void] = []

    func popUp(_ items: [NotchMenuItem]) {
        guard let view else { return }
        actions = items.map(\.action)
        let menu = NSMenu()
        menu.autoenablesItems = false
        // The island is dark whatever the system is, so its menus are too.
        menu.appearance = NSAppearance(named: .darkAqua)
        for (index, item) in items.enumerated() {
            guard !item.isSeparator else { menu.addItem(.separator()); continue }
            let entry = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.state = item.checked ? .on : .off
            entry.isEnabled = item.enabled
            if let symbol = item.symbol {
                entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            }
            menu.addItem(entry)
        }
        // A menu whose top lands on the menu bar's edge opens scrolled past its
        // first entry, so a button against the bar opens it a little below.
        var location = NSPoint.zero
        if let window = view.window, let screen = window.screen {
            let bottom = window.convertPoint(toScreen: view.convert(location, to: nil)).y
            let edge = screen.visibleFrame.maxY - 3
            if bottom > edge { location.y -= bottom - edge }
        }
        menu.popUp(positioning: nil, at: location, in: view)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag]()
    }
}

private struct NotchMenuAnchorView: NSViewRepresentable {
    let anchor: NotchMenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchor.view = nsView
    }
}

extension NSAlert {
    /// A SwiftUI alert or confirmation dialog hangs from the island as a
    /// sheet, which moves and reskins the borderless surface. Inside the
    /// island a tool asks the same question on its own, just above it, like
    /// the Scratchpad page does, and the island gets the keyboard back after.
    static func confirmAboveIsland(_ title: String, message: String, action: String,
                                   destructive: Bool, cancel: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: action).hasDestructiveAction = destructive
        // Escape cancels in every language, like the dialog's cancel role.
        alert.addButton(withTitle: cancel).keyEquivalent = "\u{1b}"
        return alert.runAboveIsland() == .alertFirstButtonReturn
    }

    /// One-line text prompt above the window that asked for it; nil when cancelled.
    static func textAboveIsland(_ title: String, initial: String, placeholder: String,
                                action: String, cancel: String, over presenter: NSWindow?) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = initial
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: cancel).keyEquivalent = "\u{1b}"
        return alert.run(above: presenter) == .alertFirstButtonReturn ? field.stringValue : nil
    }

    private func runAboveIsland() -> NSApplication.ModalResponse {
        run(above: NotchService.shared.presentationWindow)
    }

    private func run(above presenter: NSWindow?) -> NSApplication.ModalResponse {
        var observers: [NSObjectProtocol] = []
        if let presenter {
            // The modal session puts the alert at the modal panel level, which can
            // be below the presenter, and puts it back there when it activates the app or
            // makes the alert key. Raise it once running and after each of those.
            let level = NSWindow.Level(rawValue: max(presenter.level.rawValue + 1, NSWindow.Level.modalPanel.rawValue))
            let alertWindow = window
            let raise: (Notification) -> Void = { _ in alertWindow.level = level }
            observers = [NSWindow.didBecomeKeyNotification, NSApplication.didBecomeActiveNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main, using: raise)
            }
            DispatchQueue.main.async { alertWindow.level = level }
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = runModal()
        observers.forEach(NotificationCenter.default.removeObserver)
        // A closed island declines key status, so this only returns to an open one.
        if let presenter, presenter.isVisible { presenter.makeKey() }
        return response
    }
}

extension NSSavePanel {
    /// Runs an open or save panel from inside the island just above it, like
    /// `NSAlert.confirmAboveIsland`: an application-modal panel would open
    /// below the island, and a sheet would move and reskin its surface.
    func runAboveIsland() -> NSApplication.ModalResponse {
        let island = NotchService.shared.presentationWindow
        var observers: [NSObjectProtocol] = []
        if let island {
            // The modal session resets the level when it activates the app or
            // makes the panel key. Raise it once running and after each reset.
            let level = NSWindow.Level(rawValue: island.level.rawValue + 1)
            let raise: (Notification) -> Void = { [weak self] _ in self?.level = level }
            observers = [NSWindow.didBecomeKeyNotification, NSApplication.didBecomeActiveNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main, using: raise)
            }
            DispatchQueue.main.async { [weak self] in self?.level = level }
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = runModal()
        observers.forEach(NotificationCenter.default.removeObserver)
        // A closed island declines key status, so this only returns to an open one.
        if let island, island.isVisible { island.makeKey() }
        return response
    }
}
