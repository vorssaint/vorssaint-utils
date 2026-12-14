// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVKit
import SwiftUI
import UniformTypeIdentifiers

extension RecorderProjectStrings {
    static var current: Self { localized(L10n.shared.language) }
}

/// The same browser is available without first making a new recording.
struct RecorderProjectsView: View {
    let owner: AppFeature
    @Environment(\.dismiss) private var dismiss
    private var labels: RecorderProjectStrings { .current }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(labels.projects).font(.title2.bold())
                Spacer()
                RecorderLibraryFolderButton()
            }
            RecorderProjectList { selection in
                dismiss()
                ScreenRecorderService.shared.openProject(selection, owner: owner)
            }
            HStack {
                Spacer()
                Button(FeatureStrings.recorder(L10n.shared.language).cancelButton) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 400)
    }
}

struct RecorderProjectMenu: View {
    @ObservedObject var model: RecorderEditorModel
    let controller: RecorderEditorController
    @State private var voiceover = false
    private var labels: RecorderProjectStrings { .current }
    private var strings: RecorderFeatureStrings { FeatureStrings.recorder(L10n.shared.language) }

    var body: some View {
        Menu {
            Button(labels.save, action: controller.saveProject)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.projectState.isWriting)
            Button(labels.open) {
                model.pause()
                model.showingProjects = true
            }
            .keyboardShortcut("o", modifiers: .command)
            if let project = model.project {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([project.folder])
                } label: {
                    Label(project.folder.lastPathComponent, systemImage: "folder")
                }
            }
            Divider()
            ForEach(RecorderAudioSource.allCases, id: \.self) { source in
                Menu(source == .system ? strings.systemAudioTrackLabel : strings.microphoneTrackLabel) {
                    Button(labels.replace) { importAudio(source) }
                    if source == .microphone {
                        Button(labels.voiceover) {
                            model.pause()
                            voiceover = true
                        }
                    }
                    if model.document.audioFiles(in: model.take.folder)[source] != nil {
                        Button(strings.lookRaw) { model.replaceAudio(source, with: nil) }
                    }
                }
            }
        } label: {
            if model.projectState.isWriting || model.importingAudio {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: model.projectState.failedToSave ? "exclamationmark.triangle.fill" : "folder")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(model.isExporting || model.importingAudio || model.duration <= 0)
        .help(model.projectState.failedToSave ? labels.saveFailed : labels.projects)
        .accessibilityLabel(labels.projects)
        .sheet(isPresented: $voiceover) { RecorderVoiceoverSheet(model: model) }
    }

    private func importAudio(_ source: RecorderAudioSource) {
        model.pause()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = labels.alignment
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = UUID()
        let target = model.take.folder.appendingPathComponent(id.uuidString + ".m4a")
        model.importingAudio = true
        Task { @MainActor in
            defer { model.importingAudio = false }
            do {
                try await RecorderProject.importAudio(url, to: target)
                model.replaceAudio(source, with: id)
            } catch {
                QuickToolHUD.show(icon: "waveform", message: L10n.shared.s.mediaErrorUnsupported)
            }
        }
    }
}

/// Narrate against the uncut, muted master. Edits and export speed then
/// affect the new track exactly as they affect the captured microphone.
private struct RecorderVoiceoverSheet: View {
    let model: RecorderEditorModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = RecorderNarration()
    private var strings: RecorderFeatureStrings { FeatureStrings.recorder(L10n.shared.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(strings.microphoneTrackLabel).font(.headline)
            VideoPlayer(player: session.player)
                .allowsHitTesting(false)
                .frame(width: 480, height: 270)
            Text(RecorderProjectStrings.current.alignment).font(.callout)
            HStack {
                Button(strings.cancelButton) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if session.failed {
                    Text(strings.microphoneUnavailableHUD).foregroundStyle(.red)
                }
                if session.recording {
                    ProgressView().controlSize(.small)
                    Button(strings.stopButton) { session.stop() }.buttonStyle(.borderedProminent)
                } else {
                    Button(strings.audioRecordButton) {
                        session.start(take: model.take, duration: model.duration) { id in
                            model.replaceAudio(.microphone, with: id)
                            dismiss()
                        }
                    }
                    .disabled(session.waiting)
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            session.player.isMuted = true
            session.player.replaceCurrentItem(with: AVPlayerItem(url: model.take.videoURL))
        }
        .onDisappear { session.cancel() }
    }
}

private final class RecorderNarration: NSObject, ObservableObject, AVAudioRecorderDelegate {
    let player = AVPlayer()
    @Published private(set) var waiting = false
    @Published private(set) var failed = false
    @Published private(set) var recording = false
    private var recorder: AVAudioRecorder?
    private var completion: ((UUID) -> Void)?

    func start(take: RecorderTakeStore.Take, duration: Double, completion: @escaping (UUID) -> Void) {
        guard !waiting, !recording else { return }
        waiting = true
        failed = false
        self.completion = completion
        Permissions.shared.requestMicrophone { [weak self] allowed in
            guard let self, self.waiting else { return }
            self.waiting = false
            let url = take.folder.appendingPathComponent(UUID().uuidString + ".m4a")
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                                           AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000]
            guard allowed, let recorder = try? AVAudioRecorder(url: url, settings: settings) else {
                self.failed = true
                return
            }
            self.recorder = recorder
            recorder.delegate = self
            self.player.seek(to: .zero)
            guard recorder.record(forDuration: duration) else {
                self.cancel()
                self.failed = true
                return
            }
            self.recording = true
            self.player.playImmediately(atRate: 1)
        }
    }

    func stop() {
        player.pause()
        recorder?.stop()
    }

    func cancel() {
        waiting = false
        recording = false
        completion = nil
        player.pause()
        recorder?.delegate = nil
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
    }

    func audioRecorderEncodeErrorDidOccur(_ sender: AVAudioRecorder, error: Error?) {
        guard recorder === sender else { return }
        cancel()
        failed = true
    }

    func audioRecorderDidFinishRecording(_ sender: AVAudioRecorder, successfully flag: Bool) {
        guard recorder === sender else { return }
        player.pause()
        recording = false
        recorder = nil
        guard flag, let id = UUID(uuidString: sender.url.deletingPathExtension().lastPathComponent),
              let file = try? AVAudioFile(forReading: sender.url), file.length > 0 else {
            sender.deleteRecording()
            failed = true
            return
        }
        completion?(id)
        completion = nil
    }
}
