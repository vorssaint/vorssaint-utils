// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A single keyboard key drawn like a physical keycap. Used across Settings and
/// onboarding to show shortcuts such as ⌘X / ⌘V.
struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .frame(minWidth: 20, minHeight: 22)
            .padding(.horizontal, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
    }
}

/// A row of keycaps for a shortcut, e.g. ["⌘", "X"].
struct ShortcutCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                KeyCap(label: key)
            }
        }
    }
}

struct FullDiskAccessNote: View {
    var compact = false
    /// Why this surface needs the permission. The scan is the usual reason;
    /// a failed removal has its own, so it says so in its own words.
    var reason: String?

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: compact ? 7 : 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text(reason ?? l10n.s.uninstallerFDANote)
                    .font(compact ? .system(size: 10) : .caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(l10n.s.uninstallerFDAHint)
                .font(compact ? .system(size: 9) : .caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: compact ? 7 : 8) {
                Button(l10n.s.uninstallerFDAGrant) { permissions.requestFullDiskAccess() }
                // Shown alongside because access only takes effect on relaunch.
                Button(l10n.s.uninstallerFDARelaunch) { appDelegate()?.relaunchApp() }
            }
            .controlSize(.small)
            .font(compact ? .system(size: 10.5) : nil)
        }
        // Take the width the host offers, so the card lines up with the cards
        // around it instead of shrinking to its longest line.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? 9 : 11)
        .background(
            RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                .fill(Color.primary.opacity(compact ? 0.045 : 0.05))
        )
    }
}

/// What a removal left behind, and why. Sandboxed app data lives in
/// ~/Library/Containers, which macOS keeps behind Full Disk Access; the
/// administrator prompt Finder shows covers file ownership, not that
/// permission, so those items are refused however the removal is attempted.
/// Naming them at the moment they survive is the only point where the
/// permission has visibly cost the person something.
struct UninstallFailureNote: View {
    let items: [AppUninstaller.Leftover]
    var compact = false

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared

    private static let namesShown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            Text(l10n.s.uninstallerSomeFailed)
                .font(compact ? .system(size: 10) : .caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(items.prefix(Self.namesShown)) { item in
                Text(item.name)
                    .font(compact ? .system(size: 9.5) : .caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if items.count > Self.namesShown {
                Text(String(format: l10n.s.uninstallerFailedMoreFormat,
                            items.count - Self.namesShown))
                    .font(compact ? .system(size: 9.5) : .caption2)
                    .foregroundStyle(.tertiary)
            }
            if !permissions.fullDiskAccess,
               UninstallerSupport.failureNeedsFullDiskAccess(paths: items.map(\.url.path)) {
                FullDiskAccessNote(compact: compact, reason: l10n.s.uninstallerFailedNeedsFDA)
            }
        }
    }
}

/// Why the uninstaller turned down the app just dropped on it. The drop
/// springs back, which on its own read as the drop never arriving (#1582).
struct UninstallRefusalNote: View {
    let refusal: UninstallerSupport.RefusedApp
    var compact = false

    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 6 : 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(refusal.message(l10n.s))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(compact ? .system(size: 10) : .caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Translucent HUD material behind floating panels (the shelf, the switcher, the
/// cut-feedback HUD). Mirrors the switcher's backdrop so every floating surface
/// matches.
///
/// `contrast: .high` lays a flat plate over the material, for the panels that
/// are nothing but rows of text. The frost borrows so much of whatever window
/// sits behind it that such a list over a bright document stops being readable,
/// and the darker the theme the worse it reads: light text against a page of
/// white. The plate keeps the frost visible and gives the text something to sit
/// on. Where the system is already told to reduce transparency it makes the
/// material opaque by itself, so the plate stays out of the way.
///
/// `opacity` fades the material itself, for the one panel that lets the user
/// choose how much of the screen shows through. Reduce transparency wins over
/// it: the whole point of that setting is that panels stop being see-through,
/// so a stored preference must not quietly undo it. Liquid Glass does not take
/// it either. The glass gets its transparency from the system's own Liquid
/// Glass setting and has no fade of its own, so the slider that feeds
/// `opacity` is turned off while `drawsLiquidGlass` holds.
struct HUDBackdrop: View {
    enum Contrast {
        case standard
        case high
    }

    var cornerRadius: CGFloat = 0
    var contrast: Contrast = .standard
    var opacity: Double = 1

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = true

    private var materialOpacity: Double {
        reduceTransparency ? 1 : min(max(opacity, 0), 1)
    }

    /// Chosen from the worst case rather than by eye: a panel over a full white
    /// window in the dark theme, or over a full black one in the light theme,
    /// with the material assumed to hold nothing back. At these values the
    /// plate alone carries white text to 4.8:1 and black text to 5.3:1, both
    /// past the 4.5:1 the accessibility guidelines ask of body text, and the
    /// real material only ever adds to that.
    static func plateOpacity(dark: Bool) -> Double { dark ? 0.55 : 0.5 }

    private var plateOpacity: Double {
        guard contrast == .high, !reduceTransparency else { return 0 }
        return Self.plateOpacity(dark: colorScheme == .dark)
    }

    /// Laid under the glass, which keeps its edge and refraction on top.
    /// Bare glass over a full white window in the dark theme, or a full black
    /// one in the light theme, settles on a mid grey that text does not clear;
    /// tinting the glass does not move it, as the system adapts the tint.
    static func glassDimming(dark: Bool, contrast: Contrast) -> Color {
        guard dark else { return Color.white.opacity(0.3) }
        return Color.black.opacity(contrast == .high ? 0.65 : 0.5)
    }

    /// Whether the backdrop is drawn as Liquid Glass instead of the classic
    /// material. Settings asks too, to know when `opacity` has nothing to fade.
    static func drawsLiquidGlass(enabled: Bool, reduceTransparency: Bool) -> Bool {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) { return enabled && !reduceTransparency }
#endif
        return false
    }

    var body: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *),
           Self.drawsLiquidGlass(enabled: liquidGlassEnabled, reduceTransparency: reduceTransparency) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.clear)
                // The glass draws its own lit edge and refraction, so nothing
                // goes on top of it: a plate there turns it into frosted
                // plastic. Increase Contrast still gets one.
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .background(
                    Self.glassDimming(dark: colorScheme == .dark, contrast: contrast),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(colorScheme == .dark ? Color.black : Color.white)
                        .opacity(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? plateOpacity : 0)
                )
        } else {
            classicBackdrop
        }
#else
        classicBackdrop
#endif
    }

    @ViewBuilder
    private var classicBackdrop: some View {
        HUDBackdropMaterial(cornerRadius: cornerRadius, opacity: materialOpacity)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black : Color.white)
                    .opacity(plateOpacity)
            )
    }
}

extension View {
    /// The outline of a floating panel. Liquid Glass lights its own edge, so
    /// on glass it is drawn only when it carries state (`alwaysShown`) or
    /// Increase Contrast asks for firm outlines.
    func hudEdge(_ color: Color, lineWidth: CGFloat, cornerRadius: CGFloat,
                 alwaysShown: Bool = false) -> some View {
        modifier(HUDEdgeModifier(color: color, lineWidth: lineWidth,
                                 cornerRadius: cornerRadius, alwaysShown: alwaysShown))
    }

    /// The surface of a small message panel: Liquid Glass when the app's
    /// setting asks for it, the system material otherwise.
    func hudSurface(cornerRadius: CGFloat) -> some View {
        modifier(HUDSurfaceModifier(cornerRadius: cornerRadius))
    }
}

private struct HUDEdgeModifier: ViewModifier {
    let color: Color
    let lineWidth: CGFloat
    let cornerRadius: CGFloat
    let alwaysShown: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = true

    private var isShown: Bool {
        alwaysShown || contrast == .increased
            || !HUDBackdrop.drawsLiquidGlass(enabled: liquidGlassEnabled, reduceTransparency: reduceTransparency)
    }

    func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(isShown ? color : .clear, lineWidth: lineWidth)
        )
    }
}

private struct HUDSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = true

    func body(content: Content) -> some View {
        if HUDBackdrop.drawsLiquidGlass(enabled: liquidGlassEnabled, reduceTransparency: reduceTransparency) {
            content.background(HUDBackdrop(cornerRadius: cornerRadius, contrast: .high))
        } else {
            content.background(.regularMaterial,
                               in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

/// The material itself.
///
/// The corner radius rounds the effect view's own layer, which matters for the
/// behind-window blur: SwiftUI's `.clipShape` rounds the drawn content but does
/// not clip an `NSVisualEffectView`'s behind-window material, so the blur (and
/// the borderless window's shadow, computed from it) keeps the full rectangular
/// bounds. Against a contrasty desktop that rectangle reads as a faint extra
/// outline just outside the rounded card, and whether it shows depends on what
/// is behind the window, which is why it looks intermittent. Clipping the layer
/// to the same radius as the card removes it. Pass the card's corner radius.
private struct HUDBackdropMaterial: NSViewRepresentable {
    var cornerRadius: CGFloat = 0
    var opacity: Double = 1

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        apply(to: nsView)
    }

    private func apply(to view: NSVisualEffectView) {
        view.alphaValue = CGFloat(opacity)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
    }
}

/// A disclosure header where the whole row toggles the group and the chevron
/// sits on the trailing side, the way a drop-down reads. The label supplies
/// the row's one Spacer, so trailing accessories stay flush to the chevron.
struct DisclosureHeaderRow<Label: View>: View {
    @ObservedObject private var l10n = L10n.shared

    private let isExpanded: Binding<Bool>
    private let label: () -> Label

    init(isExpanded: Binding<Bool>, @ViewBuilder label: @escaping () -> Label) {
        self.isExpanded = isExpanded
        self.label = label
    }

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                label()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded.wrappedValue
            ? l10n.s.disclosureExpanded : l10n.s.disclosureCollapsed)
    }
}

/// A checkbox that can also show AppKit's mixed state, which SwiftUI's Toggle
/// cannot draw. One control stands for a list of independently checkable rows:
/// all checked, none, or a dash for some of each.
struct MixedStateCheckbox: NSViewRepresentable {
    let title: String
    let isOn: Bool
    let isMixed: Bool
    var isEnabled = true
    /// The title's point size, matched to the text around each use site.
    var fontSize: CGFloat = 12

    let onToggle: () -> Void

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: context.coordinator,
                              action: #selector(Coordinator.toggled(_:)))
        button.allowsMixedState = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.onToggle = onToggle
        button.title = title
        button.font = .systemFont(ofSize: fontSize)
        button.isEnabled = isEnabled
        // The model decides the value; AppKit's own click cycling is undone
        // here on the next render.
        button.state = isMixed ? .mixed : (isOn ? .on : .off)
    }

    func makeCoordinator() -> Coordinator { Coordinator(onToggle: onToggle) }

    final class Coordinator: NSObject {
        var onToggle: () -> Void

        init(onToggle: @escaping () -> Void) { self.onToggle = onToggle }

        @objc func toggled(_ sender: NSButton) { onToggle() }
    }
}

extension View {
    /// Child rows sit inset under their group's header row.
    func disclosureIndent() -> some View {
        padding(.leading, 25)
    }
}
