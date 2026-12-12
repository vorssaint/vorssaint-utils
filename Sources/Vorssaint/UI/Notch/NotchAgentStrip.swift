// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The closed island while an agent works: its mark on one side of the
/// camera, one reading the person chose on the other.
struct NotchAgentStrip: View {
    @ObservedObject var service: NotchService
    /// Where the island draws it: its own strip as of the last update, or
    /// another display's when the island shows on every display.
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var usage = AgentUsageService.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.notchAgentsReadout) private var readout = NotchAgentReadout.elapsed.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var display = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitFocus) private var focus = NotchAgentLimitFocus.mostUsed.rawValue

    private func working(_ live: [AgentLiveSession]) -> [AgentProvider] {
        AgentProvider.allCases.filter { provider in live.contains { $0.provider == provider } }
    }

    var body: some View {
        // The last agent stopping empties the list before the strip has left.
        NotchStripHold(usage.snapshot.live, shows: !usage.snapshot.live.isEmpty) { strip(live: $0) }
    }

    @ViewBuilder private func strip(live: [AgentLiveSession]) -> some View {
        // Resolve layout once per presentation update. The timeline captures
        // these values, so ticking the clock never remeasures the island or
        // walks the preferences for every font, inset and frame.
        let geometry = displayGeometry ?? service.compactActivityGeometry
        let working = working(live)
        let tint = working.first?.tint ?? .white
        let iconSize = NotchAgentSupport.stripMarkSize(working: working.count, height: geometry.compactActivityContentHeight)
        let iconHeight = NotchAgentSupport.stripMarksWidth(working: 1, size: iconSize)
        let currentReading = reading(at: .now, live: live)
        let iconInset = geometry.agentOuterInset(height: iconHeight, radius: iconHeight / 2)
        let font = NotchCompactTypography.reading
        let textInset = geometry.agentOuterInset(height: font.capHeight)
        let leadingInset = geometry.agentCameraInset(leading: true)
        let trailingInset = geometry.agentCameraInset(leading: false)
        let wing = geometry.compactActivityWingWidth
        NotchAgentReadoutTimeline(readout: NotchAgentReadout(rawValue: readout) ?? .elapsed) { date in
            let reading = reading(at: date, live: live)
            let readingWidth = NotchCompactTypography.width(reading.text, font: font)
            HStack(spacing: 0) {
                Button { service.openActivity(.agents) } label: {
                    marks(working, size: iconSize, fitsWidth: wing - iconInset - leadingInset)
                        .notchAgentWing(geometry: geometry, width: wing, leading: true,
                                        boxHeight: iconHeight, radius: iconHeight / 2)
                        .contentShape(Rectangle())
                }
                Color.clear.frame(width: geometry.compactActivityCameraGap)
                Button { service.openActivity(.agents) } label: {
                    Group {
                        if readingWidth <= wing - textInset - trailingInset {
                            Text(reading.text)
                                .font(Font(font as CTFont))
                                .foregroundStyle(tint)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .notchAgentWing(geometry: geometry, width: wing, leading: false, boxHeight: font.capHeight)
                    .contentShape(Rectangle())
                }
            }
            // The service measures readings with the same font as the view.
            .onChange(of: readingWidth) { _, _ in
                DispatchQueue.main.async { service.refreshPresentation(animated: false) }
            }
        }
        .frame(height: geometry.compactActivityContentHeight)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(working.map(\.displayName).joined(separator: ", "))
        .accessibilityValue(currentReading.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { service.openActivity(.agents) }
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }

    private func marks(_ providers: [AgentProvider], size: CGFloat, fitsWidth: CGFloat) -> some View {
        let needed = NotchAgentSupport.stripMarksWidth(working: providers.count, size: size)
        let single = NotchAgentSupport.stripMarksWidth(working: 1, size: size)
        let visible = needed <= fitsWidth ? providers : single <= fitsWidth ? Array(providers.prefix(1)) : []
        return HStack(spacing: 1) {
            ForEach(visible) { NotchAgentGlyph(provider: $0, size: size) }
        }
    }

    private func reading(at now: Date, live: [AgentLiveSession]) -> (text: String, showsLimit: Bool) {
        var snapshot = usage.snapshot
        snapshot.live = live
        return NotchAgentSupport.stripReadout(snapshot, readout: NotchAgentReadout(rawValue: readout) ?? .elapsed,
                                              display: NotchAgentLimitDisplay(rawValue: display) ?? .remaining,
                                              focus: NotchAgentLimitFocus(rawValue: focus) ?? .mostUsed, now: now)
    }
}

extension View {
    @ViewBuilder
    func notchAgentWing(geometry: NotchGeometry, width: CGFloat, leading: Bool,
                        boxHeight: CGFloat, radius: CGFloat = 0) -> some View {
        if let band = geometry.physicalAgentWingBand(width: width, leading: leading, boxHeight: boxHeight, radius: radius) {
            let height = geometry.stripHeight
            let outward: CGFloat = leading ? -1 : 1
            let offset = outward * (band.safeInner + (band.width - width) / 2)
            // Keep the full wing as the layout and hit area. The drawn range
            // can extend into the exposed part of a widened camera gap.
            Color.clear.frame(width: width, height: height)
                .overlay {
                    NotchAgentWingContent(band: band, height: height, leading: leading) { self }
                        .clipped()
                        .offset(x: offset)
                }
        } else {
            frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
                .padding(leading ? .leading : .trailing, geometry.agentOuterInset(height: boxHeight, radius: radius))
                .notchCompactWing(width: width, cameraInset: geometry.agentCameraInset(leading: leading),
                                  leading: leading, height: geometry.compactActivityContentHeight, alignment: .center,
                                  center: geometry.compactActivityCenter)
        }
    }
}

private struct NotchAgentWingContent: Layout {
    let band: NotchAgentWingBand
    let height: CGFloat
    let leading: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: band.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        let size = content.sizeThatFits(.unspecified)
        guard let center = band.center(for: size.width) else {
            // A wider rendering cannot be shown safely. Keep it outside the clip.
            content.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            return
        }
        let x = leading ? band.safeOuter - center : center - band.safeInner
        let y = NotchCompactTypography.center(bounds.height / 2, in: bounds.height,
                                              contentHeight: size.height, padding: NotchLayout.compactEdgeGap)
        content.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .center, proposal: .unspecified)
    }
}

/// Keep the original one-second cadence for time-dependent readings, but
/// install no clock at all for values updated by the observed usage snapshot.
struct NotchAgentReadoutTimeline<Content: View>: View {
    let readout: NotchAgentReadout
    @ViewBuilder var content: (Date) -> Content

    var body: some View {
        if readout.advancesWithClock {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(context.date)
            }
        } else {
            content(.now)
        }
    }
}

/// The resting island's wings: the chosen allowance, by default the one
/// closest to running out, as a ring and a number, or today's API value when
/// no allowance is known.
struct NotchAgentRestingWing: View {
    let leading: Bool
    var availableWidth: CGFloat? = nil
    @ObservedObject private var usage = AgentUsageService.shared
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var display = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitFocus) private var focus = NotchAgentLimitFocus.mostUsed.rawValue

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        let readout = NotchAgentSupport.restingReadout(usage.snapshot,
            display: NotchAgentLimitDisplay(rawValue: display) ?? .remaining,
            focus: NotchAgentLimitFocus(rawValue: focus) ?? .mostUsed, now: now)
        let font = NotchCompactTypography.reading
        let width = readout.map { NotchCompactTypography.width($0.text, font: font) } ?? 0
        Group {
            if let readout {
                if leading {
                    if availableWidth.map({ readout.markWidth <= $0 }) != false {
                        if let ring = readout.ring {
                            NotchAgentRing(value: ring.value, tint: agentLimitTint(readout.provider, usedFraction: ring.used),
                                           lineWidth: 2)
                                .frame(width: readout.markWidth, height: readout.markWidth)
                        } else {
                            NotchAgentMark(provider: readout.provider, size: 10)
                                .frame(width: readout.markWidth, height: readout.markWidth)
                        }
                    }
                } else if availableWidth.map({ width <= $0 }) != false {
                    Text(readout.text)
                        .font(Font(font as CTFont))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .onChange(of: leading ? 0 : width) { _, _ in
            DispatchQueue.main.async { NotchService.shared.refreshPresentation(animated: false) }
        }
    }
}
