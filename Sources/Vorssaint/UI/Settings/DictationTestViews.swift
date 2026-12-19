// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import SwiftUI

// MARK: - Microphone loopback test row

struct DictationMicrophoneTestRow: View {
    let microphoneUID: String
    let isEnabled: Bool
    @Binding var active: Bool
    let onMicrophoneAccess: () -> Void

    @ObservedObject private var l10n = L10n.shared
    @StateObject private var tester: DictationMicrophoneTester

    init(microphoneUID: String, isEnabled: Bool, active: Binding<Bool>, onMicrophoneAccess: @escaping () -> Void) {
        self.microphoneUID = microphoneUID
        self.isEnabled = isEnabled
        _active = active
        self.onMicrophoneAccess = onMicrophoneAccess
        _tester = StateObject(wrappedValue: DictationMicrophoneTester(
            environment: .live(
                requestMicrophone: { completion in
                    DispatchQueue.main.async { Permissions.shared.requestMicrophone(completion: completion) }
                },
                onMicrophoneAccess: onMicrophoneAccess,
                onMicrophonePermissionDenied: { Permissions.shared.refreshMicrophonePermission() }
            )
        ))
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var controlStrings: DictationControlStrings { FeatureStrings.dictationControl(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.micTestTitle)
                    Text(strings.micTestCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                controlButton
            }
            if tester.phase != .idle {
                inlinePanel
            }
        }
        .disabled(!isEnabled)
        .onChange(of: microphoneUID) { _, _ in tester.reset() }
        .onChange(of: isEnabled) { _, active in if !active { tester.reset() } }
        .onReceive(NotificationCenter.default.publisher(for: .AVCaptureDeviceWasDisconnected)) { note in
            guard !microphoneUID.isEmpty,
                  let device = note.object as? AVCaptureDevice,
                  device.uniqueID == microphoneUID else { return }
            tester.handleSelectedDeviceDisconnected()
        }
        .onChange(of: tester.phase) { _, phase in
            active = phase == .starting || phase == .recording || tester.isPlaying
        }
        .onChange(of: tester.isPlaying) { _, playing in
            active = playing || tester.phase == .starting || tester.phase == .recording
        }
        .onDisappear {
            tester.reset()
            active = false
        }
    }

    @ViewBuilder
    private var controlButton: some View {
        switch tester.phase {
        case .starting:
            Button {} label: { Label(strings.micTestStopButton, systemImage: "stop.fill") }
                .controlSize(.small)
                .disabled(true)
        case .recording:
            Button { tester.stopRecording() } label: { Label(strings.micTestStopButton, systemImage: "stop.fill") }
                .controlSize(.small)
        case .ready:
            Button { tester.start() } label: { Label(strings.micTestRecordAgainButton, systemImage: "arrow.counterclockwise") }
                .controlSize(.small)
        case .idle, .failed:
            Button { tester.start() } label: { Label(strings.micTestRecordButton, systemImage: "mic") }
                .controlSize(.small)
        }
    }

    private var inlinePanel: some View {
        DictationTestInlinePanel {
            HStack(spacing: 10) {
                switch tester.phase {
                case .idle:
                    EmptyView()
                case .starting:
                    ProgressView().controlSize(.small)
                    Text(strings.micTestOpening)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    dismissButton(label: strings.micTestCancelAccessibility)
                case .recording:
                    Circle()
                        .fill(.red)
                        .frame(width: 7, height: 7)
                    DictationTestWaveformView(bars: tester.waveform.bars)
                    Spacer(minLength: 4)
                    Text("\(DictationTestFormatting.formatDuration(tester.elapsed)) / \(DictationTestFormatting.formatDuration(DictationMicrophoneTester.maxDuration))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    dismissButton(label: strings.micTestCancelAccessibility)
                case .ready(let duration):
                    playbackControls(duration: duration)
                    dismissButton(label: strings.micTestDiscardAccessibility)
                case .failed(let error):
                    Text(errorMessage(for: error))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    dismissButton(label: strings.micTestCancelAccessibility)
                }
            }
        }
    }

    @ViewBuilder
    private func playbackControls(duration: TimeInterval) -> some View {
        let safeDuration = max(duration, 0.01)
        Button { tester.togglePlayback() } label: {
            Image(systemName: tester.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tester.isPlaying ? strings.micTestPauseAccessibility : strings.micTestPlayAccessibility)
        .help(tester.isPlaying ? strings.micTestPauseAccessibility : strings.micTestPlayAccessibility)

        if tester.playbackFailed {
            Text(strings.micTestErrorPlaybackFailed)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Slider(
                value: Binding(
                    get: { min(tester.playbackPosition, safeDuration) },
                    set: { tester.seek(to: $0) }
                ),
                in: 0...safeDuration
            )
            .controlSize(.small)
            .disabled(duration <= 0)
        }

        Text("\(DictationTestFormatting.formatDuration(tester.playbackPosition)) / \(DictationTestFormatting.formatDuration(duration))")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    private func dismissButton(label: String) -> some View {
        Button { tester.cancel() } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }

    private func errorMessage(for error: DictationMicrophoneTestError) -> String {
        switch error {
        case .microphonePermissionDenied: return controlStrings.errorMicrophoneDenied
        case .noInputDevice: return controlStrings.errorNoInputDevice
        case .microphoneDisconnected: return strings.micTestErrorDisconnected
        case .noAudioRecorded: return strings.micTestErrorNoAudio
        case .recordingFailed: return strings.micTestErrorRecordingFailed
        case .playbackFailed: return strings.micTestErrorPlaybackFailed
        }
    }
}

// MARK: - Speech recognition transcription test row

struct DictationTranscriptionTestRow: View {
    let engine: DictationEngineKind
    let isEnabled: Bool
    @Binding var active: Bool

    @ObservedObject private var l10n = L10n.shared
    @StateObject private var tester: DictationTranscriptionTester
    @State private var copied = false
    @State private var copiedResetTask: Task<Void, Never>?

    init(engine: DictationEngineKind, isEnabled: Bool, active: Binding<Bool>) {
        self.engine = engine
        self.isEnabled = isEnabled
        _active = active
        _tester = StateObject(wrappedValue: DictationTranscriptionTester(
            environment: .live(
                makeEngine: { DictationController.engine(for: $0) },
                requestMicrophone: { completion in
                    DispatchQueue.main.async { Permissions.shared.requestMicrophone(completion: completion) }
                },
                onMicrophonePermissionDenied: { Permissions.shared.refreshMicrophonePermission() },
                onSpeechPermissionDenied: { Permissions.shared.refreshSpeechRecognitionPermission() }
            )
        ))
    }

    private var strings: DictationStrings { FeatureStrings.dictation(l10n.language) }
    private var controlStrings: DictationControlStrings { FeatureStrings.dictationControl(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(strings.transcriptionTestTitle)
                    Text(strings.transcriptionTestCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                controlButton
            }
            if tester.phase != .idle {
                inlinePanel
            }
        }
        .disabled(!isEnabled)
        .onChange(of: engine) { _, _ in tester.reset() }
        .onChange(of: isEnabled) { _, active in if !active { tester.reset() } }
        .onChange(of: tester.phase) { _, phase in
            clearCopiedFeedback()
            active = phase == .starting || phase == .recording || phase == .transcribing
        }
        .onDisappear {
            active = false
            clearCopiedFeedback()
            tester.reset()
        }
    }

    @ViewBuilder
    private var controlButton: some View {
        switch tester.phase {
        case .idle:
            Button { tester.start() } label: { Label(strings.transcriptionTestButton, systemImage: "mic") }
                .controlSize(.small)
        case .starting:
            Button {} label: { Label(strings.micTestStopButton, systemImage: "stop.fill") }
                .controlSize(.small)
                .disabled(true)
        case .recording:
            Button { tester.stop() } label: { Label(strings.micTestStopButton, systemImage: "stop.fill") }
                .controlSize(.small)
        case .transcribing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(strings.transcriptionTestTranscribing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .result, .failed:
            Button { tester.start() } label: { Label(strings.transcriptionTestAgainButton, systemImage: "arrow.counterclockwise") }
                .controlSize(.small)
        }
    }

    private var inlinePanel: some View {
        DictationTestInlinePanel {
            switch tester.phase {
            case .idle:
                EmptyView()
            case .starting:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(strings.micTestOpening)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    dismissButton
                }
            case .recording:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        DictationTestWaveformView(bars: tester.waveform.bars)
                        Spacer(minLength: 4)
                        Text(DictationTestFormatting.formatDuration(tester.elapsed))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        dismissButton
                    }
                    if let live = tester.liveTranscript, !live.isEmpty {
                        Text(live)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            case .transcribing:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(strings.transcriptionTestTranscribing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    dismissButton
                }
            case .result(let text):
                HStack(alignment: .top, spacing: 8) {
                    if text.isEmpty {
                        Text(strings.transcriptionTestEmptyResult)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { copyTranscript(text) } label: {
                            if copied {
                                Label(strings.transcriptionTestCopied, systemImage: "checkmark")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else {
                                Image(systemName: "doc.on.doc")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.borderless)
                        .help(copied ? strings.transcriptionTestCopied : strings.transcriptionTestCopyButton)
                        .accessibilityLabel(copied ? strings.transcriptionTestCopied : strings.transcriptionTestCopyButton)
                    }
                    dismissButton
                }
            case .failed(let error):
                HStack(alignment: .top, spacing: 8) {
                    Text(errorMessage(for: error))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    dismissButton
                }
            }
        }
    }

    private var dismissButton: some View {
        Button { tester.cancel() } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(strings.transcriptionTestCloseAccessibility)
        .accessibilityLabel(strings.transcriptionTestCloseAccessibility)
    }

    private func copyTranscript(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        copiedResetTask?.cancel()
        copiedResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    private func clearCopiedFeedback() {
        copiedResetTask?.cancel()
        copiedResetTask = nil
        copied = false
    }

    private func errorMessage(for error: DictationError) -> String {
        switch error {
        case .noModelSelected: return strings.unsupportedNoModel
        case .modelMissing: return strings.unsupportedModelMissing
        default: return controlStrings.message(for: error)
        }
    }
}

// MARK: - Shared visual components

private struct DictationTestInlinePanel<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
    }
}

private struct DictationTestWaveformView: View {
    let bars: [Float]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, raw in
                let level = CGFloat(raw.isFinite ? min(max(raw, 0), 1) : 0)
                Capsule()
                    .fill(Color.primary.opacity(0.32 + 0.68 * Double(level)))
                    .frame(width: 2.5, height: 3 + 15 * level)
            }
        }
        .frame(height: 18)
        .animation(reduceMotion ? nil : .linear(duration: 0.08), value: bars)
    }
}
