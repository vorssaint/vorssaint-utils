// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Closed-island strip on notched displays when an alarm is ringing (6s) or
/// snoozed (10m). Left wing shows the ringing alarm clock GIF (or snooze mark);
/// right wing shows the alarm time or snooze countdown.
struct NotchAlarmStrip: View {
    @ObservedObject var service: NotchService
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var alarm = NotchAlarmService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var geometry: NotchGeometry { displayGeometry ?? service.compactActivityGeometry }
    private var iconSize: CGFloat { NotchTimerSupport.stripIconSize(height: geometry.compactActivityContentHeight) }
    private var textSize: CGFloat { NotchTimerSupport.stripTextSize(height: geometry.compactActivityContentHeight) }
    private var iconInset: CGFloat {
        guard !geometry.compactActivityUsesFooter else { return 0 }
        return geometry.compactActivityEdgeInset(boxHeight: iconSize, radius: iconSize / 2)
    }
    private var textInset: CGFloat {
        guard !geometry.compactActivityUsesFooter else { return 0 }
        return geometry.compactActivityEdgeInset(boxHeight: textSize * 0.72, radius: 0)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { openAlarmPage() } label: {
                Group {
                    if geometry.compactActivityWingWidth >= 28 {
                        Image(systemName: alarm.state.isRinging ? "alarm.waves.left.and.right.fill" : "alarm")
                            .font(.system(size: iconSize, weight: .medium))
                            .foregroundStyle(.orange)
                            .symbolEffect(.pulse, isActive: alarm.state.isRinging && !reduceMotion)
                    }
                }
                .padding(.leading, iconInset)
                .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                       alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(FeatureStrings.notchActivities(l10n.language).alarm)

            Color.clear.frame(width: geometry.compactActivityCameraGap)

            if alarm.state.isSnoozed {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    reading(at: context.date)
                }
            } else {
                reading(at: Date())
            }
        }
        .frame(height: geometry.compactActivityContentHeight)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .buttonStyle(.plain)
        .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }

    private func reading(at now: Date) -> some View {
        let text = NotchAlarmSupport.compactText(for: alarm.state, at: now,
                                                 locale: Locale(identifier: l10n.language.rawValue))
        return Button { openAlarmPage() } label: {
            Group {
                if geometry.compactActivityWingWidth >= 42 {
                    Text(text)
                        .font(.system(size: textSize, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.orange)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .onChange(of: NotchAgentSupport.readingShape(text)) { _, _ in
                            DispatchQueue.main.async { service.refreshPresentation() }
                        }
                }
            }
            .padding(.trailing, textInset)
            .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                   alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(FeatureStrings.notchActivities(l10n.language).alarm)
        .accessibilityValue(text)
    }

    private func openAlarmPage() {
        UserDefaults.standard.set(NotchTimerMode.alarm.rawValue, forKey: DefaultsKey.notchTimerMode)
        service.openActivity(.timer)
    }
}
