// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

extension ForgeProvider {
    /// Each host keeps one color across the page, settings and notices.
    var tint: Color {
        switch self {
        case .github: return Color(white: 0.92)
        }
    }

    /// Stands in for the host's mark where no app of its maker is installed.
    var symbol: String {
        switch self {
        case .github: return "chevron.left.forwardslash.chevron.right"
        }
    }

    /// The maker's desktop apps, whose icon is the mark this Mac already has.
    /// None of that artwork ships with Vorssaint.
    fileprivate var appIdentifiers: [String] {
        switch self {
        case .github: return ["com.github.GitHubClient"]
        }
    }
}

/// Colors the page shares: a success, a failure and work under way read as
/// they do on the hosts themselves.
enum ForgePalette {
    static let added = Color(red: 0.25, green: 0.73, blue: 0.31)
    static let removed = Color(red: 0.97, green: 0.32, blue: 0.29)
    static let running = Color(red: 0.82, green: 0.60, blue: 0.13)
    /// The contribution calendar's shades, none to most, on a dark island.
    static let levels: [Color] = [.white.opacity(0.07), Color(red: 0.05, green: 0.27, blue: 0.16),
                                  Color(red: 0.0, green: 0.43, blue: 0.20), Color(red: 0.15, green: 0.65, blue: 0.25),
                                  Color(red: 0.22, green: 0.83, blue: 0.33)]

    static func language(_ hex: String?) -> Color {
        guard let rgb = ForgeFormat.rgb(hex) else { return .white.opacity(0.5) }
        return Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }

    /// A notice's color, from the state its symbol shows.
    static func notice(symbol: String) -> Color {
        if symbol.hasPrefix("xmark") { return removed }
        if symbol.hasPrefix("checkmark") || symbol.hasPrefix("arrow.triangle.merge") { return added }
        if symbol.hasPrefix("exclamationmark") || symbol.hasPrefix("person.crop.circle.badge") { return .orange }
        return .white
    }

    static func checks(_ checks: ForgeChecks) -> Color {
        switch checks {
        case .passing: return added
        case .failing: return removed
        case .running: return running
        case .none: return .white.opacity(0.35)
        }
    }
}

/// The host's mark: its maker's app icon on this Mac, or a symbol.
struct ForgeMark: View {
    let provider: ForgeProvider
    var size: CGFloat = 13

    private static var icons: [ForgeProvider: NSImage?] = [:]

    private var icon: NSImage? {
        if let found = Self.icons[provider] { return found }
        let icon = provider.appIdentifiers.lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .first.map { NSWorkspace.shared.icon(forFile: $0.path) }
        Self.icons[provider] = .some(icon)
        return icon
    }

    var body: some View {
        if let icon {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                .frame(width: size * 1.35, height: size * 1.35)
        } else {
            Image(systemName: provider.symbol)
                .font(.system(size: size * 0.8, weight: .semibold))
                .foregroundStyle(provider.tint)
                .frame(width: size * 1.35, height: size * 1.35)
        }
    }
}

/// An account's picture, asked at twice its size for a sharp edge.
struct ForgeAvatar: View {
    let url: URL?
    var size: CGFloat = 26

    private var sized: URL? {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.queryItems = (components.queryItems ?? []).filter { $0.name != "s" }
            + [URLQueryItem(name: "s", value: String(Int(size * 2)))]
        return components.url
    }

    var body: some View {
        AsyncImage(url: sized) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Whether a pull request's checks pass, fail or still run.
struct ForgeChecksGlyph: View {
    let checks: ForgeChecks
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(ForgePalette.checks(checks))
            .frame(width: size + 3)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch checks {
        case .passing: return "checkmark.circle.fill"
        case .failing: return "xmark.circle.fill"
        case .running: return "circle.dotted"
        case .none: return "circle"
        }
    }
}

/// A small capsule of text, as a count or a state.
struct ForgeChip: View {
    let text: String
    var tint: Color = .white

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(tint.opacity(0.9))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(tint.opacity(0.14), in: Capsule(style: .continuous))
    }
}

/// A row of a list card: the whole row opens what it is about.
struct ForgeRowButton<Content: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 5, lifts: false))
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The contribution calendar: a column a week, the most recent at the
/// trailing edge, in the host's own five shades.
struct ForgeCalendarGrid: View {
    let days: [ForgeContributionDay]
    let weeks: Int
    /// Days before it are outside the period and dimmed; empty lights them all.
    var first = ""
    @Binding var hovered: String?
    var calendar: Calendar = .autoupdatingCurrent
    static let spacing: CGFloat = 2.5

    var body: some View {
        GeometryReader { proxy in
            let columns = NotchForgeSupport.calendarColumns(days, weeks: weeks, calendar: calendar)
            let spacing = Self.spacing
            let cell = max(1, min((proxy.size.height - spacing * 6) / 7,
                                  (proxy.size.width - spacing * CGFloat(max(0, columns.count - 1))) / CGFloat(max(1, columns.count))))
            let today = ForgeDay.key(Date(), calendar: calendar)
            HStack(alignment: .top, spacing: spacing) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: spacing) {
                        ForEach(0..<7, id: \.self) { row in
                            if let day = week[row] {
                                RoundedRectangle(cornerRadius: min(2.5, cell / 3), style: .continuous)
                                    .fill(ForgePalette.levels[min(4, max(0, day.level))])
                                    .overlay {
                                        if hovered == day.day || day.day == today {
                                            RoundedRectangle(cornerRadius: min(2.5, cell / 3), style: .continuous)
                                                .strokeBorder(.white.opacity(hovered == day.day ? 0.9 : 0.45), lineWidth: 1)
                                        }
                                    }
                                    .frame(width: cell, height: cell)
                                    .opacity(day.day < first ? 0.3 : 1)
                                    .contentShape(Rectangle())
                                    .onHover { inside in
                                        if inside { hovered = day.day } else if hovered == day.day { hovered = nil }
                                    }
                            } else {
                                Color.clear.frame(width: cell, height: cell)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .animation(.easeOut(duration: 0.2), value: first)
        }
        .accessibilityHidden(true)
    }
}

/// A few choices side by side, the chosen one lit: a filter a card keeps in view.
struct ForgeSegments<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options) { option in
                let chosen = option == selection
                Button { selection = option } label: {
                    Text(title(option))
                        .font(.system(size: 9, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(.white.opacity(chosen ? 0.95 : 0.5))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .frame(height: 15)
                        .background(Color.white.opacity(chosen ? 0.16 : 0), in: Capsule(style: .continuous))
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(1.5)
        .background(.white.opacity(0.06), in: Capsule(style: .continuous))
        .fixedSize()
        .animation(.easeOut(duration: 0.15), value: selection)
        .accessibilityElement(children: .contain)
    }
}

/// The room between bars: less as there are more of them.
enum ForgeBarLayout {
    static func gap(count: Int) -> CGFloat { count > 31 ? 1.5 : count > 24 ? 2 : 4 }

    static func width(count: Int, in available: CGFloat) -> CGFloat {
        let bars = CGFloat(max(1, count))
        return max(1, (available - gap(count: count) * (bars - 1)) / bars)
    }
}

/// Lines added above the axis and removed below it, a bar each bucket, on
/// one scale so either side reads against the other.
struct ForgeLineBars: View {
    let buckets: [ForgeBucket]
    @Binding var hovered: Date?

    var body: some View {
        let peak = Double(max(1, buckets.map { max($0.additions, $0.deletions) }.max() ?? 0))
        GeometryReader { proxy in
            let gap = ForgeBarLayout.gap(count: buckets.count)
            let width = ForgeBarLayout.width(count: buckets.count, in: proxy.size.width)
            let half = max(1, (proxy.size.height - 1) / 2)
            let corner = min(2, width / 2)
            HStack(spacing: gap) {
                ForEach(buckets) { bucket in
                    let lit = hovered == nil || hovered == bucket.start
                    VStack(spacing: 1) {
                        ZStack(alignment: .bottom) {
                            Color.clear
                            if bucket.additions > 0 {
                                UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
                                    .fill(ForgePalette.added.opacity(lit ? 0.95 : 0.4))
                                    .frame(height: max(1.5, half * Double(bucket.additions) / peak))
                            }
                        }
                        .frame(height: half)
                        ZStack(alignment: .top) {
                            Color.clear
                            if bucket.deletions > 0 {
                                UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner,
                                                       style: .continuous)
                                    .fill(ForgePalette.removed.opacity(lit ? 0.9 : 0.35))
                                    .frame(height: max(1.5, half * Double(bucket.deletions) / peak))
                            }
                        }
                        .frame(height: half)
                    }
                    .frame(width: width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = bucket.start } else if hovered == bucket.start { hovered = nil }
                    }
                }
            }
            .background {
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One bar a bucket. Hovering a bar reports it so the card can name it.
struct ForgeBars: View {
    let buckets: [ForgeBucket]
    let value: (ForgeBucket) -> Int
    var tint: Color = ForgePalette.added
    @Binding var hovered: Date?

    var body: some View {
        let values = buckets.map(value)
        let peak = Double(max(1, values.max() ?? 0))
        GeometryReader { proxy in
            let gap = ForgeBarLayout.gap(count: buckets.count)
            let width = ForgeBarLayout.width(count: buckets.count, in: proxy.size.width)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if values[index] <= 0 {
                            Capsule().fill(.white.opacity(0.1)).frame(height: 2)
                        } else {
                            RoundedRectangle(cornerRadius: min(3, width / 2), style: .continuous)
                                .fill(tint.opacity(hovered == nil || hovered == bucket.start ? 0.95 : 0.45))
                                .frame(height: max(2, proxy.size.height * Double(values[index]) / peak))
                        }
                    }
                    .frame(width: width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = bucket.start } else if hovered == bucket.start { hovered = nil }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Additions and deletions side by side, in proportion.
struct ForgeChangeBar: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        GeometryReader { proxy in
            let total = Double(additions + deletions)
            HStack(spacing: total > 0 && additions > 0 && deletions > 0 ? 2 : 0) {
                if total <= 0 {
                    Capsule().fill(.white.opacity(0.13))
                } else {
                    if additions > 0 {
                        Capsule(style: .continuous).fill(ForgePalette.added)
                            .frame(width: max(4, proxy.size.width * Double(additions) / total))
                    }
                    if deletions > 0 {
                        Capsule(style: .continuous).fill(ForgePalette.removed)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}
