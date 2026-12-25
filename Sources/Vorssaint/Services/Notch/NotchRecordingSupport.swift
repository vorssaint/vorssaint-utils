// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What the pointer rests on in the recording strip.
enum NotchRecordingControl: Equatable {
    case pause, stop
}

/// A screen or audio recording as a live activity of the closed island: the
/// red mark and the time on one side of the camera, Pause and Stop on the
/// other. The recorder's floating pill steps back only while these controls
/// are really on screen, because the way to end a recording must never be
/// out of reach.
enum NotchRecordingSupport {
    static let markSize: CGFloat = 8
    static let markSpacing: CGFloat = 5
    static let controlWidth: CGFloat = 24
    static let controlSpacing: CGFloat = 2
    static var controlsWidth: CGFloat { controlWidth * 2 + controlSpacing }

    static func showsActivity(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && AppFeature.screenRecorder.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchRecordingActivity)
    }

    /// Both wings are as wide as the wider side needs, so the island stays
    /// centered on the camera.
    static func stripWing(elapsed: Int, in geometry: NotchGeometry) -> CGFloat {
        let height = geometry.compactRecordingGeometry(wing: controlsWidth).compactActivityContentHeight
        let textSize = NotchTimerSupport.stripTextSize(height: height)
        let reading = (NotchAgentSupport.readingShape(RecorderSupport.elapsedLabel(seconds: elapsed)) as NSString)
            .size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: textSize, weight: .medium)])
            .width.rounded(.up)
        let provisional = geometry.compactRecordingGeometry(wing: controlsWidth)
        let left = provisional.compactActivityEdgeInset(boxHeight: markSize, radius: markSize / 2)
            + markSize + markSpacing + reading
        let right = provisional.compactActivityEdgeInset(boxHeight: controlWidth, radius: controlWidth / 2)
            + controlsWidth
        return (max(left, right) + NotchTimerSupport.stripCameraGap).rounded(.up)
    }

    /// Whether the island is where the recording's controls are. A notice
    /// passing over the strip gives them back by itself, so it does not count
    /// as covered. An open island, or a notice that stays, does.
    static func carriesControls(recording: Bool, onScreen: Bool, showsRecording: Bool,
                                covered: Bool, floats: Bool, wing: CGFloat) -> Bool {
        recording && onScreen && showsRecording && !covered && (floats || wing > 0)
    }
}
