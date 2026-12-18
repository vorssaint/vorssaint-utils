// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// What the island shows closed, drawn for another display. It takes no
/// clicks itself: a click on its window brings the island there, open.
struct NotchMirrorView: View {
    @ObservedObject var service: NotchService
    @ObservedObject var mirror: NotchMirrorModel
    @AppStorage(DefaultsKey.notchRestingBrightness) private var restingBrightness = NotchRestingBrightness.full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var awake: Bool { NotchRestingBrightness.awake(surfaceOpen: false, pointerOver: mirror.pointerOver) }

    var body: some View {
        content
            // A copy rests at the island's resting brightness, so a second
            // OLED dims too; only the pointer on this copy brightens it.
            .opacity(NotchRestingBrightness.opacity(level: restingBrightness, awake: awake))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: awake)
            .frame(width: mirror.size.width, height: mirror.size.height, alignment: .top)
            .foregroundStyle(.white)
            .allowsHitTesting(false)
            // A fully clear copy still needs a window-server hit surface for
            // its native tracking area and activation button, like the live island.
            .background(NotchShape.island(height: mirror.size.height, geometry: mirror.geometry)
                .fill(Color.black.opacity(0.01)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
            .environment(\.notchPresentation, true)
            .tint(.white)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        let geometry = mirror.geometry
        let size = mirror.size
        if let activity = mirror.activity {
            activityStrip(activity, geometry: geometry, size: size)
                .modifier(NotchMascotActivityVisit(
                    service: service,
                    track: service.mascotOn
                        ? NotchMascotSupport.track(overActivity: geometry.floats ? geometry : mirror.strip, size: size,
                                                   side: service.mascotSide)
                        : nil))
        } else if geometry.floats {
            NotchCapsuleRestingView(service: service, size: size, displayGeometry: geometry)
        } else {
            NotchRestingStrip(service: service, displayGeometry: geometry)
        }
    }

    @ViewBuilder private func activityStrip(_ activity: NotchCompactActivity, geometry: NotchGeometry,
                                            size: CGSize) -> some View {
        if geometry.floats {
            switch activity {
            case .timer: NotchCapsuleTimerStrip(service: service, size: size, displayGeometry: geometry)
            case .watch: NotchCapsuleWatchStrip(service: service, size: size, displayGeometry: geometry)
            case .downloads: NotchCapsuleDownloadStrip(service: service, size: size, displayGeometry: geometry)
            case .agents: NotchCapsuleAgentStrip(service: service, size: size, displayGeometry: geometry)
            case .calendar: NotchCapsuleCalendarStrip(service: service, size: size, displayGeometry: geometry)
            case .music: NotchCapsuleMusicStrip(service: service, size: size, displayGeometry: geometry)
            case .keepAwake: NotchCapsuleKeepAwakeStrip(service: service, size: size, displayGeometry: geometry)
            }
        } else {
            switch activity {
            case .timer: NotchTimerStrip(service: service, displayGeometry: mirror.strip)
            case .watch: NotchWatchStrip(service: service, displayGeometry: mirror.strip)
            case .downloads: NotchDownloadStrip(service: service, displayGeometry: mirror.strip)
            case .agents: NotchAgentStrip(service: service, displayGeometry: mirror.strip)
            case .calendar: NotchCalendarStrip(service: service, displayGeometry: mirror.strip)
            case .music: NotchMusicStrip(service: service, displayGeometry: mirror.strip)
            case .keepAwake: NotchKeepAwakeStrip(service: service, displayGeometry: mirror.strip)
            }
        }
    }
}
