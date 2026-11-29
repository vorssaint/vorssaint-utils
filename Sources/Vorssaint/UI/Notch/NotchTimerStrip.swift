// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The clock keeps the right of the camera. The left shows the timer's mark,
/// or its explicitly chosen companion: a download, working agents, the next
/// event's clock or the music playing, each opening its own page. The wings
/// are as wide as the wider side needs, and both sit at the ends, where the
/// island shows.
struct NotchTimerStrip: View {
    @ObservedObject var service: NotchService
    /// Where the island draws it: its own strip as of the last update, or
    /// another display's when the island shows on every display.
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var timer = NotchTimerService.shared
    // The companion's label reads these.
    @ObservedObject private var downloads = NotchDownloadService.shared
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var usage = AgentUsageService.shared
    @ObservedObject private var calendar = NotchCalendarService.shared
    @ObservedObject private var l10n = L10n.shared

    private var geometry: NotchGeometry { displayGeometry ?? service.compactActivityGeometry }
    private var companion: NotchCompactActivity? { service.compactCompanion }
    private var iconSize: CGFloat { NotchTimerSupport.stripIconSize(height: geometry.compactActivityContentHeight) }
    private var textSize: CGFloat {
        geometry.isNotched && !geometry.compactActivityUsesFooter
            ? NotchLayout.compactNumericSize
            : NotchTimerSupport.stripTextSize(height: geometry.compactActivityContentHeight)
    }
    private var iconInset: CGFloat {
        guard !geometry.compactActivityUsesFooter else { return 0 }
        if let companion { return NotchCompanionMark.inset(companion, geometry: geometry) }
        return geometry.compactActivityEdgeInset(boxHeight: iconSize, radius: iconSize / 2)
    }
    private var textInset: CGFloat {
        guard !geometry.compactActivityUsesFooter else { return 0 }
        // Digits carry no descenders, so their ink is about the cap height.
        return geometry.compactActivityEdgeInset(boxHeight: textSize * 0.72, radius: 0)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if companion == .calendar { service.openCountdownEvent() }
                else { service.openActivity(companion?.module ?? .timer) }
            } label: {
                Group {
                    if geometry.compactActivityWingWidth >= 28 {
                        if let companion {
                            NotchCompanionMark(companion: companion, geometry: geometry)
                        } else {
                            Image(systemName: timer.session.completed ? "checkmark.circle"
                                  : timer.session.isPaused ? "pause.circle" : timer.session.countsUp ? "stopwatch" : "timer")
                                .font(.system(size: iconSize, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .padding(.leading, iconInset)
                .notchCompactWing(width: geometry.compactActivityWingWidth,
                                  cameraInset: geometry.compactActivityCameraInsets.leading, leading: true,
                                  height: geometry.compactActivityContentHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(companion.map { NotchCompanionMark.label($0, language: l10n.language) }
                                ?? FeatureStrings.notchActivities(l10n.language).phase(timer.session.phase))
            Color.clear.frame(width: geometry.compactActivityCameraGap)
            if timer.session.isRunning {
                TimelineView(.periodic(from: Date(timeIntervalSinceNow: NotchTimerSupport.tickScheduleOffset(
                    for: timer.session, at: timer.now)), by: 1)) { _ in reading }
            } else {
                reading
            }
        }
        .frame(height: geometry.compactActivityContentHeight)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .buttonStyle(.plain)
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }

    private var reading: some View {
        let now = timer.now
        let text = NotchTimerSupport.compactText(for: timer.session, at: now,
                                                 locale: Locale(identifier: l10n.language.rawValue))
        return Button { service.openActivity(.timer) } label: {
            Group {
                if geometry.compactActivityWingWidth >= 42 {
                    Text(text)
                        .font(.system(size: textSize, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.orange)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .modifier(NotchRollingDigits(value: text, countsDown: !timer.session.countsUp, everySecond: false))
                        // A reading that gains or loses a character, like
                        // 10m becoming 9m, resizes the wings; the service
                        // measures the same reading.
                        .onChange(of: NotchAgentSupport.readingShape(text)) { _, _ in
                            DispatchQueue.main.async { service.refreshPresentation() }
                        }
                }
            }
            .padding(.trailing, textInset)
            .notchCompactWing(width: geometry.compactActivityWingWidth,
                              cameraInset: geometry.compactActivityCameraInsets.trailing, leading: false,
                              height: geometry.compactActivityContentHeight, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(FeatureStrings.notchActivities(l10n.language).phase(timer.session.phase))
        .accessibilityValue(NotchTimerSupport.clockText(for: timer.session, at: now))
    }
}

/// What shares a strip with a timer or an event, drawn at the strip's left
/// end: a download's progress, the working agents' marks, the event's dot
/// and clock or the playing track's cover.
struct NotchCompanionMark: View {
    let companion: NotchCompactActivity
    let geometry: NotchGeometry
    @ObservedObject private var downloads = NotchDownloadService.shared
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var usage = AgentUsageService.shared
    @ObservedObject private var calendar = NotchCalendarService.shared

    private var besidePhysicalCamera: Bool { geometry.isNotched && !geometry.compactActivityUsesFooter }

    var body: some View {
        switch companion {
        case .downloads:
            downloadIndicator
        case .agents:
            let working = Self.working
            let size = Self.agentMarkSize(working.count, geometry)
            if besidePhysicalCamera, working.count > 1 {
                ViewThatFits(in: .horizontal) {
                    agentMarks(working, size: size)
                    agentMarks(working, size: min(8, size))
                    agentMarks(Array(working.prefix(1)), size: size)
                }
            } else {
                agentMarks(working, size: size)
            }
        case .calendar:
            if let countdown = calendar.countdown {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    NotchCalendarStrip.clockMark(countdown, remaining: NotchCalendarSupport.countdownText(
                        until: countdown.target, now: context.date), size: NotchCalendarStrip.clockSize(in: geometry))
                }
            }
        case .music:
            let side = geometry.compactMusicArtworkSide
            if besidePhysicalCamera {
                ViewThatFits(in: .horizontal) {
                    musicCover(side: side)
                    musicCover(side: min(16, side))
                }
            } else {
                musicCover(side: side)
            }
        case .timer, .keepAwake, .watch:
            EmptyView()
        }
    }

    @ViewBuilder private var downloadIndicator: some View {
        if besidePhysicalCamera {
            ViewThatFits(in: .horizontal) {
                downloadProgress.fixedSize(horizontal: true, vertical: false)
                downloadMark
            }
        } else {
            downloadProgress.clipped()
        }
    }

    private var downloadMark: some View {
        Image(systemName: "arrow.down.circle.fill").font(.system(size: 13))
    }

    private var downloadProgress: some View {
        HStack(spacing: 5) {
            downloadMark
            if geometry.compactActivityWingWidth >= 80,
               let fraction = downloads.items.first(where: { $0.active && !$0.completed })?.fraction {
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: besidePhysicalCamera ? NotchLayout.compactNumericSize : 10, weight: .medium))
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
    }

    private func agentMarks(_ providers: [AgentProvider], size: CGFloat) -> some View {
        HStack(spacing: 1) {
            ForEach(providers) { NotchAgentGlyph(provider: $0, size: size) }
        }
    }

    private func musicCover(side: CGFloat) -> some View {
        NotchMusicCover(artwork: music.artwork, side: side, radius: min(side / 2, geometry.compactMusicArtworkRadius),
                        source: music.playback?.track)
    }

    private static var working: [AgentProvider] {
        let live = AgentUsageService.shared.snapshot.live
        return AgentProvider.allCases.filter { provider in live.contains { $0.provider == provider } }
    }

    private static func agentMarkSize(_ working: Int, _ geometry: NotchGeometry) -> CGFloat {
        NotchTimerSupport.stripAgentMarkSize(height: geometry.compactActivityContentHeight, working: working)
    }

    /// The mark's distance from the strip's end, as far from the curve as
    /// from the strip's top and bottom.
    static func inset(_ companion: NotchCompactActivity, geometry: NotchGeometry) -> CGFloat {
        switch companion {
        case .agents:
            let side = agentMarkSize(working.count, geometry)
            return geometry.compactActivityEdgeInset(boxHeight: side + 4, radius: (side + 4) / 2)
        case .music:
            return geometry.compactMusicArtworkInset
        case .calendar:
            return NotchCalendarStrip.clockInset(in: geometry)
        case .downloads, .timer, .keepAwake, .watch:
            let side = min(13, NotchTimerSupport.stripIconSize(height: geometry.compactActivityContentHeight))
            return geometry.compactActivityEdgeInset(boxHeight: side, radius: side / 2)
        }
    }

    static func label(_ companion: NotchCompactActivity, language: AppLanguage) -> String {
        switch companion {
        case .downloads:
            return FeatureStrings.notchFiles(language).downloadsTitle
        case .agents:
            return working.map(\.displayName).joined(separator: ", ")
        case .calendar:
            let text = FeatureStrings.notchCalendar(language)
            guard let countdown = NotchCalendarService.shared.countdown else { return text.title }
            return "\(countdown.ongoing ? text.ongoing : text.next): "
                + NotchCalendarStrip.displayTitle(countdown.event, untitled: text.untitled)
        case .music:
            let playback = NotchMusicService.shared.playback
            let title = playback?.track.title ?? FeatureStrings.radialMenu(language).mediaNowPlaying
            return [title, playback?.track.artist].compactMap { $0 }.joined(separator: ", ")
        case .timer, .keepAwake, .watch:
            return companion.title(language)
        }
    }
}
