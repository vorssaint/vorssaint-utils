// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Live icon colour choice: the app's own setting and the Mac's accent colour.
final class IconColorController: ObservableObject {
    static let shared = IconColorController()

    @Published var style: IconColorStyle {
        didSet {
            guard style != oldValue else { return }
            UserDefaults.standard.set(style.rawValue, forKey: DefaultsKey.iconColorStyle)
        }
    }

    @Published private(set) var isMulticolor: Bool

    private init() {
        style = Self.storedStyle
        isMulticolor = Self.systemIsMulticolor
        // Restoring a settings backup writes the defaults directly.
        NotificationCenter.default.addObserver(
            self, selector: #selector(reload), name: UserDefaults.didChangeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(reload),
            name: Notification.Name("AppleColorPreferencesChangedNotification"), object: nil)
    }

    private static var storedStyle: IconColorStyle {
        IconColorStyle.sanitized(UserDefaults.standard.string(forKey: DefaultsKey.iconColorStyle))
    }

    /// macOS stores no accent at all while it is set to Multicolor.
    private static var systemIsMulticolor: Bool {
        UserDefaults.standard.object(forKey: "AppleAccentColor") == nil
    }

    @objc private func reload() {
        DispatchQueue.main.async { [self] in
            let storedStyle = Self.storedStyle
            if style != storedStyle { style = storedStyle }
            let multicolor = Self.systemIsMulticolor
            if isMulticolor != multicolor { isMulticolor = multicolor }
        }
    }

    func color(for symbol: String) -> Color {
        switch IconPaint.resolve(style: style, isMulticolor: isMulticolor, symbol: symbol) {
        case .accent: return .accentColor
        case .primary: return .primary
        case .hue(let hue): return hue.color
        }
    }
}

private extension IconHue {
    /// Apple's own system colours, which adapt to light and dark.
    var color: Color {
        switch self {
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .cyan: return .cyan
        case .indigo: return .indigo
        case .neutral: return .primary
        }
    }
}

private struct FeatureIconTint: ViewModifier {
    let symbol: String
    @ObservedObject private var icons = IconColorController.shared

    func body(content: Content) -> some View {
        content.foregroundStyle(icons.color(for: symbol))
    }
}

extension View {
    /// Colours an icon that stands for a feature or section.
    func featureIconTint(_ symbol: String) -> some View {
        modifier(FeatureIconTint(symbol: symbol))
    }
}

/// An icon on a soft square of its own colour.
struct FeatureIconTile: View {
    let symbol: String
    var glyphSize: CGFloat = 12
    var side: CGFloat = 26
    var cornerRadius: CGFloat = 7
    @ObservedObject private var icons = IconColorController.shared

    var body: some View {
        let color = icons.color(for: symbol)
        Image(systemName: symbol)
            .font(.system(size: glyphSize, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: side, height: side)
            .background(color.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
