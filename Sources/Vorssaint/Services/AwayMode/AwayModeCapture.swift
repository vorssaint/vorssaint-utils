// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit
import CoreMedia
import ImageIO
import ScreenCaptureKit
import os

/// One still from the default camera, saved as JPEG. The camera only runs for
/// the moment it takes: the session starts, waits for exposure to settle,
/// captures, and stops. It never asks for camera access, so without a grant it
/// simply completes with no file.
final class AwayModePhotoCapture: NSObject, AVCapturePhotoCaptureDelegate {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "away-mode")
    private static let queue = DispatchQueue(label: "com.vorssaint.utils.away-photo")
    /// A sensor that never answers must not hold the lock back.
    private static let timeout: TimeInterval = 5
    private static let exposureSettle: TimeInterval = 0.8

    private let url: URL
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var completion: ((String) -> Void)?
    private var saved = false
    /// Keeps the job alive until it completes.
    private var selfReference: AwayModePhotoCapture?

    /// Completes on the main thread, whether or not a photo was written, with a
    /// short plain description of what happened for the episode log.
    static func capture(to url: URL, completion: @escaping (String) -> Void) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            completion("skipped, camera access is not allowed")
            return
        }
        guard let device = CameraDeviceChoice.preferred(in: CameraDeviceChoice.available()) else {
            completion("skipped, no camera found")
            return
        }
        let job = AwayModePhotoCapture(url: url, completion: completion)
        job.selfReference = job
        job.start(with: device)
    }

    private init(url: URL, completion: @escaping (String) -> Void) {
        self.url = url
        self.completion = completion
    }

    private func start(with device: AVCaptureDevice) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout) { [weak self] in self?.finish("timed out") }
        Self.queue.async { [self] in
            session.beginConfiguration()
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            guard let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input), session.canAddOutput(output) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.finish("camera input could not be configured") }
                return
            }
            session.addInput(input)
            session.addOutput(output)
            session.commitConfiguration()
            guard output.availablePhotoCodecTypes.contains(.jpeg) else {
                DispatchQueue.main.async { self.finish("JPEG is not supported by the camera") }
                return
            }
            session.startRunning()
            Self.queue.asyncAfter(deadline: .now() + Self.exposureSettle) { [self] in
                guard session.isRunning else {
                    DispatchQueue.main.async { self.finish("camera session did not start") }
                    return
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        if error == nil, let data = photo.fileDataRepresentation() {
            do {
                try data.write(to: url, options: .atomic)
                saved = true
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } catch {
                Self.log.error("away photo could not be saved: \(error.localizedDescription, privacy: .public)")
            }
        } else if let error {
            Self.log.error("away photo failed: \(error.localizedDescription, privacy: .public)")
        }
        DispatchQueue.main.async { self.finish(self.saved ? "saved" : "not saved") }
    }

    /// Runs on the main thread; the first call wins and the camera stops.
    private func finish(_ result: String) {
        guard let completion else { return }
        self.completion = nil
        selfReference = nil
        let session = session
        Self.queue.async {
            if session.isRunning { session.stopRunning() }
            for input in session.inputs { session.removeInput(input) }
        }
        completion(result)
    }
}

/// A silent, low frame rate recording of the main display, from the same
/// capture engine and writer the screen recorder uses. No audio, no pointer
/// sampling and no editor: a file only.
final class AwayModeRecording: NSObject, RecorderCaptureEngineDelegate, @unchecked Sendable {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "away-mode")
    static let frameRate = 10

    private let engine = RecorderCaptureEngine()
    private let writer: RecorderWriter
    private let region: RecorderSupport.Region
    private let writerQueue = DispatchQueue(label: "com.vorssaint.utils.away-writer", qos: .utility)
    private let cancelled = RecorderAudioFlag()

    private init(writer: RecorderWriter, region: RecorderSupport.Region) {
        self.writer = writer
        self.region = region
        super.init()
        engine.delegate = self
    }

    /// The whole main display. The engine treats a nil region as audio only
    /// (a 2 by 2 stream with no video encoder), so the display is spelled out.
    /// One pixel per point keeps a Retina display's file small.
    static func mainDisplayRegion() -> RecorderSupport.Region? {
        let id = CGMainDisplayID()
        let bounds = CGDisplayBounds(id)
        guard bounds.width >= RecorderSupport.minimumSide, bounds.height >= RecorderSupport.minimumSide
        else { return nil }
        return RecorderSupport.Region(
            displayID: id, windowID: nil,
            pixelRect: CGRect(origin: .zero, size: RecorderSupport.evenSize(bounds.size)),
            anchorRect: bounds, scale: 1)
    }

    typealias StartFailure = AwayModeRecordingSupport.StartFailure

    /// The display is looked up again on every attempt: right as the lid opens
    /// it may not be online yet.
    static func prepare(url: URL) async -> (AwayModeRecording?, StartFailure?) {
        guard let region = mainDisplayRegion() else { return (nil, .noDisplay) }
        let writer: RecorderWriter? = await withCheckedContinuation { continuation in
            RecorderWriter.prepare(url: url, pixelSize: region.pixelSize, frameRate: frameRate,
                                   capturesSystemAudio: false, capturesMicrophone: false,
                                   pauseClock: RecorderPauseClock()) { continuation.resume(returning: $0) }
        }
        guard let writer else { return (nil, .writerFailed) }
        return (AwayModeRecording(writer: writer, region: region), nil)
    }

    /// Nil when the stream is running; otherwise why it is not.
    func start() async -> StartFailure? {
        guard writer.start() else { return .writerFailed }
        let failure = await engine.start(region: region, frameRate: Self.frameRate,
                                         capturesSystemAudio: false, excludedWindowNumbers: [],
                                         willStartCapture: { [writerQueue, writer] time in
                                             writerQueue.sync { writer.beginSession(at: time) }
                                         },
                                         isCancelled: { [cancelled] in cancelled.value })
        switch failure {
        case nil: return nil
        case .permissionDenied: return .permissionMissing
        case .noContent: return .noContent
        case .writerFailed: return .writerFailed
        default: return .streamFailed
        }
    }

    /// Makes a start still in progress give up.
    func cancel() { cancelled.raise() }

    /// Stops the stream, then closes the file, so nothing is cut short.
    /// Returns whether a playable file was written.
    @discardableResult
    func stop() async -> Bool {
        cancelled.raise()
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        await engine.stop()
        writerQueue.sync {}
        return await writer.finish(at: end)
    }

    func captureEngine(_ engine: RecorderCaptureEngine, didOutput sampleBuffer: CMSampleBuffer,
                       of kind: RecorderCaptureEngine.Kind) {
        guard kind == .video else { return }
        writerQueue.async { [writer] in writer.append(sampleBuffer, kind: kind) }
    }

    func captureEngine(_ engine: RecorderCaptureEngine, didStopWith failure: RecorderFailure) {
        Self.log.error("away recording stopped: \(String(describing: failure), privacy: .public)")
    }
}

/// The fallback when the video stream cannot start: a still of the main display
/// every couple of seconds, so the owner still sees what was on screen.
enum AwayModeScreenshots {
    /// Runs until cancelled. `note` reports the first success and each failure.
    @MainActor
    static func capture(into folder: URL, note: @escaping (String) -> Void) async {
        var index = 1
        var lastFailure: String?
        while !Task.isCancelled {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let id = CGMainDisplayID()
                guard let display = content.displays.first(where: { $0.displayID == id }) ?? content.displays.first
                else { throw NSError(domain: "AwayMode", code: 1, userInfo: [NSLocalizedDescriptionKey: "no display"]) }
                let configuration = SCStreamConfiguration()
                configuration.width = display.width
                configuration.height = display.height
                configuration.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(display: display, excludingWindows: []),
                    configuration: configuration)
                let url = folder.appendingPathComponent(AwayModeRecordingSupport.stillName(index: index))
                if write(image, to: url) {
                    if index == 1 { note("screenshots: saved \(url.lastPathComponent)") }
                    index += 1
                    lastFailure = nil
                }
            } catch {
                let reason = error.localizedDescription
                if reason != lastFailure { note("screenshot failed: \(reason)") }
                lastFailure = reason
            }
            try? await Task.sleep(nanoseconds: UInt64(AwayModeRecordingSupport.stillInterval * 1_000_000_000))
        }
    }

    private static func write(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return true
    }
}
