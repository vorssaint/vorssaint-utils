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
        let budget = geometry.compactActivityContentHeight - NotchLayout.compactEdgeGap * 2
        let iconSize = min(working.count > 1 ? 11.0 : 14.0, max(8, budget - 4))
        let currentReading = reading(at: .now, live: live)
        let iconInset = !geometry.compactActivityUsesFooter
            ? geometry.compactActivityEdgeInset(boxHeight: iconSize + 4, radius: (iconSize + 4) / 2) : 0
        let size = NotchAgentSupport.stripTextSize(height: geometry.compactActivityContentHeight,
                                                   usesCompactSize: geometry.usesCompactNumericSize)
        let textInset = geometry.compactActivityUsesFooter ? 0
            : geometry.compactActivityEdgeInset(boxHeight: size * 0.72, radius: 0)
        let insets = geometry.compactActivityCameraInsets
        let wing = geometry.compactActivityWingWidth
        let canAlignWithRest = geometry.canAlignAgentLimitWithRest(providerCount: working.count)
        NotchAgentReadoutTimeline(readout: NotchAgentReadout(rawValue: readout) ?? .elapsed) { date in
            let reading = reading(at: date, live: live)
            let alignsWithRest = canAlignWithRest && reading.showsLimit
            HStack(spacing: 0) {
                Button { service.openActivity(.agents) } label: {
                    Group {
                        if alignsWithRest {
                            NotchRestingWingLayout(geometry: geometry, leading: true) {
                                marks(working, size: iconSize, fitsWidth: nil)
                            }
                            .frame(width: wing, height: geometry.compactActivityContentHeight, alignment: .trailing)
                        } else {
                            Group {
                                if wing >= 28 {
                                    marks(working, size: iconSize,
                                          fitsWidth: geometry.isNotched ? wing - iconInset - insets.leading : nil)
                                }
                            }
                            .padding(.leading, iconInset)
                            .notchCompactWing(width: wing, cameraInset: insets.leading, leading: true,
                                              height: geometry.compactActivityContentHeight, alignment: .leading)
                        }
                    }
                    .contentShape(Rectangle())
                }
                Color.clear.frame(width: geometry.compactActivityCameraGap)
                Button { service.openActivity(.agents) } label: {
                    let text = Text(reading.text)
                        .font(.system(size: size, weight: .medium)).monospacedDigit()
                        .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
                    Group {
                        if alignsWithRest {
                            NotchRestingWingLayout(geometry: geometry, leading: false) { text }
                                .frame(width: wing, height: geometry.compactActivityContentHeight, alignment: .leading)
                        } else {
                            Group {
                                if wing >= 42 { text }
                            }
                            .padding(.trailing, textInset)
                            .notchCompactWing(width: wing, cameraInset: insets.trailing, leading: false,
                                              height: geometry.compactActivityContentHeight, alignment: .trailing)
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
            // The service measures readings with the same font as the view.
            .onChange(of: NotchAgentSupport.readingShape(reading.text)) { _, _ in
                DispatchQueue.main.async { service.refreshPresentation() }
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

    private func marks(_ providers: [AgentProvider], size: CGFloat, fitsWidth: CGFloat?) -> some View {
        let needed = CGFloat(providers.count) * (size * 1.45 + 1) + CGFloat(max(0, providers.count - 1))
        let visible = fitsWidth.map { $0 < needed } == true ? Array(providers.prefix(1)) : providers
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
    @ObservedObject private var usage = AgentUsageService.shared
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var display = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitFocus) private var focus = NotchAgentLimitFocus.mostUsed.rawValue

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        let snapshot = usage.snapshot
        let limit = NotchAgentSupport.restingLimit(snapshot, focus: NotchAgentLimitFocus(rawValue: focus) ?? .mostUsed, now: now)
        let used = display == NotchAgentLimitDisplay.used.rawValue
        if let limit {
            let tint = agentLimitTint(limit.provider, usedFraction: limit.window.usedFraction)
            if leading {
                NotchAgentRing(value: used ? limit.window.usedFraction : limit.window.remainingFraction,
                               tint: tint, lineWidth: 2)
                    .frame(width: 11, height: 11)
            } else {
                Text(AgentFormat.percent(used ? limit.window.usedFraction : limit.window.remainingFraction))
                    .font(.system(size: NotchLayout.compactNumericSize, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        } else if let provider = AgentProvider.allCases.first(where: snapshot.seen.contains) {
            if leading {
                NotchAgentMark(provider: provider, size: 10)
            } else {
                Text(AgentFormat.cost(snapshot, for: .today))
                    .font(.system(size: NotchLayout.compactNumericSize, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}
