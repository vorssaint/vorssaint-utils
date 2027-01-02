// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The closed island while something is being recorded: the red mark and the
/// time left of the camera, which open Controls, and Pause and Stop on the
/// right, each its own button.
struct NotchRecordingStrip: View {
    @ObservedObject var service: NotchService
    /// Where the island draws it: its own strip as of the last update, or
    /// another display's when the island shows on every display.
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        // Stopping clears the time before the strip has left.
        NotchStripHold(recorder.elapsedSeconds, shows: recorder.isRecording) { strip(elapsed: $0) }
    }

    private func strip(elapsed: Int) -> some View {
        let geometry = displayGeometry ?? service.compactActivityGeometry
        let height = geometry.compactActivityContentHeight
        let wing = geometry.compactActivityWingWidth
        let mark = NotchRecordingSupport.markSize
        return HStack(spacing: 0) {
            Group {
                if wing > 0 {
                    Button { service.openActivity(NotchCompactActivity.recording.module) } label: {
                        HStack(spacing: NotchRecordingSupport.markSpacing) {
                            NotchRecordingMark(paused: recorder.isPaused)
                            NotchRecordingTime(service: service, elapsed: elapsed,
                                               font: .system(size: NotchTimerSupport.stripTextSize(height: height),
                                                             weight: .medium))
                        }
                        .padding(.leading, geometry.compactActivityEdgeInset(boxHeight: mark, radius: mark / 2))
                        .frame(width: wing, height: height, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .modifier(NotchRecordingAccessibility(elapsed: elapsed, paused: recorder.isPaused))
                }
            }
            .frame(width: wing, height: height)
            Color.clear.frame(width: geometry.compactActivityCameraGap)
            Group {
                if wing > 0 {
                    NotchRecordingControls()
                        .padding(.trailing, geometry.compactActivityEdgeInset(
                            boxHeight: NotchRecordingSupport.controlWidth,
                            radius: NotchRecordingSupport.controlWidth / 2))
                        .frame(width: wing, height: height, alignment: .trailing)
                }
            }
            .frame(width: wing, height: height)
        }
        .foregroundStyle(.white)
        .frame(height: height)
        .padding(.horizontal, geometry.compactActivityHorizontalPadding)
        .padding(.top, geometry.compactActivityTopPadding)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notch.recording")
    }
}

/// Solid while paused, and still with Reduce Motion on.
struct NotchRecordingMark: View {
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: NotchRecordingSupport.markSize))
            .foregroundStyle(.red)
            .symbolEffect(.pulse, options: .repeating, isActive: !paused && !reduceMotion)
            .opacity(paused ? 0.45 : 1)
            .frame(width: NotchRecordingSupport.markSize, height: NotchRecordingSupport.markSize)
            .accessibilityHidden(true)
    }
}

struct NotchRecordingTime: View {
    let service: NotchService
    let elapsed: Int
    let font: Font

    var body: some View {
        let text = RecorderSupport.elapsedLabel(seconds: elapsed)
        Text(text)
            .font(font).monospacedDigit()
            .lineLimit(1).fixedSize()
            // 9:59 becoming 10:00 needs wider wings; the service measures the same.
            .onChange(of: NotchAgentSupport.readingShape(text)) { _, _ in
                DispatchQueue.main.async { service.refreshPresentation() }
            }
    }
}

/// Pause and Stop. A floating capsule's activation button covers its strip,
/// so there the pointer tells the service which control a click is for.
struct NotchRecordingControls: View {
    var reportsCapsuleHover = false
    @ObservedObject private var recorder = ScreenRecorderService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = FeatureStrings.recorder(l10n.language)
        HStack(spacing: NotchRecordingSupport.controlSpacing) {
            control(.pause, symbol: recorder.isPaused ? "play.fill" : "pause.fill",
                    title: recorder.isPaused ? text.resumeButton : text.pauseButton, tint: .white) {
                recorder.togglePause()
            }
            control(.stop, symbol: "stop.fill", title: text.stopButton, tint: .red) { recorder.stop() }
        }
    }

    private func control(_ control: NotchRecordingControl, symbol: String, title: String, tint: Color,
                         action: @escaping () -> Void) -> some View {
        NotchRecordingButton(symbol: symbol, title: title, tint: tint, action: action) { entered in
            guard reportsCapsuleHover else { return }
            NotchService.shared.hoverRecordingControl(control, entered: entered)
        }
        .accessibilityIdentifier(control == .stop ? "notch.recording.stop" : "notch.recording.pause")
    }
}

private struct NotchRecordingButton: View {
    let symbol: String
    let title: String
    let tint: Color
    let action: () -> Void
    let onHover: (Bool) -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: NotchRecordingSupport.controlWidth, height: NotchRecordingSupport.controlWidth)
                .background(.white.opacity(hovered ? 0.22 : 0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .onHover { hovered = $0; onHover($0) }
        .onDisappear { onHover(false) }
    }
}

struct NotchRecordingAccessibility: ViewModifier {
    let elapsed: Int
    let paused: Bool
    @ObservedObject private var l10n = L10n.shared

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(FeatureStrings.recorder(l10n.language).pageTitle)
            .accessibilityValue(RecorderSupport.elapsedLabel(seconds: elapsed))
            .accessibilityHint(FeatureStrings.notch(l10n.language).open)
    }
}
