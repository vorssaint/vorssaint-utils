// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit
import CoreVideo
import EventKit
import QuartzCore
import ScreenCaptureKit

// macOS 13 stand-ins for system calls that arrived in macOS 14. Several carry
// the name of what they replace: declarations in this module win over imported
// ones, so call sites read the same on every system. Each one hands over to the
// system's own version wherever that exists.

// MARK: - Display link

/// `NSView` and `NSScreen` only vend display links since macOS 14. Earlier
/// systems are driven by a `CVDisplayLink`, delivered on the main thread.
/// Like the system's, it retains its target until invalidated.
@objc(VorssaintDisplayLink)
final class CADisplayLink: NSObject {
    private(set) var timestamp: CFTimeInterval = 0
    private(set) var targetTimestamp: CFTimeInterval = 0
    private(set) var duration: CFTimeInterval = 0
    var preferredFrameRateRange = CAFrameRateRange.default {
        didSet {
            let interval = preferredFrameRateRange.preferred.map { $0 > 0 ? 1 / CFTimeInterval($0) : 0 } ?? 0
            lock.withLock { minimumInterval = interval }
            if #available(macOS 14, *) {
                (native as? QuartzCore.CADisplayLink)?.preferredFrameRateRange = preferredFrameRateRange
            }
        }
    }

    private var target: NSObject?
    private let selector: Selector
    private var native: AnyObject?
    private var video: CVDisplayLink?

    /// Shared with the CVDisplayLink thread.
    private let lock = NSLock()
    private var minimumInterval: CFTimeInterval = 0
    private var lastDelivery: CFTimeInterval = 0
    private var latest: (now: CFTimeInterval, next: CFTimeInterval)?

    private init(target: Any, selector: Selector) {
        self.target = target as? NSObject
        self.selector = selector
        super.init()
    }

    fileprivate convenience init(view: NSView, target: Any, selector: Selector) {
        self.init(target: target, selector: selector)
        if #available(macOS 14, *) {
            let link: QuartzCore.CADisplayLink = view.displayLink(target: self, selector: #selector(nativeFired(_:)))
            native = link
        } else {
            makeVideoLink(on: view.window?.screen ?? NSScreen.main)
        }
    }

    fileprivate convenience init(screen: NSScreen, target: Any, selector: Selector) {
        self.init(target: target, selector: selector)
        if #available(macOS 14, *) {
            let link: QuartzCore.CADisplayLink = screen.displayLink(target: self, selector: #selector(nativeFired(_:)))
            native = link
        } else {
            makeVideoLink(on: screen)
        }
    }

    deinit {
        if let video { CVDisplayLinkStop(video) }
    }

    func add(to runLoop: RunLoop, forMode mode: RunLoop.Mode) {
        if #available(macOS 14, *), let native = native as? QuartzCore.CADisplayLink {
            native.add(to: runLoop, forMode: mode)
        } else if let video {
            CVDisplayLinkStart(video)
        }
    }

    func invalidate() {
        if #available(macOS 14, *) { (native as? QuartzCore.CADisplayLink)?.invalidate() }
        native = nil
        if let video { CVDisplayLinkStop(video) }
        video = nil
        target = nil
    }

    @available(macOS 14, *)
    @objc private func nativeFired(_ link: QuartzCore.CADisplayLink) {
        timestamp = link.timestamp
        targetTimestamp = link.targetTimestamp
        duration = link.duration
        _ = target?.perform(selector, with: self)
    }

    private func makeVideoLink(on screen: NSScreen?) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let display = (screen?.deviceDescription[key] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        var link: CVDisplayLink?
        guard CVDisplayLinkCreateWithCGDisplay(display, &link) == kCVReturnSuccess, let link else { return }
        let period = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(link)
        duration = period.timeScale > 0 && period.timeValue > 0
            ? Double(period.timeValue) / Double(period.timeScale) : 1.0 / 60
        let refresh = duration
        let frequency = CVGetHostClockFrequency()
        CVDisplayLinkSetOutputHandler(link) { [weak self] _, now, output, _, _ in
            self?.videoFired(now: Double(now.pointee.hostTime) / frequency,
                             next: Double(output.pointee.hostTime) / frequency, refresh: refresh)
            return kCVReturnSuccess
        }
        video = link
    }

    /// On the CVDisplayLink thread. A main thread that is behind gets one call
    /// with the newest times once it catches up, never a backlog.
    private func videoFired(now: CFTimeInterval, next: CFTimeInterval, refresh: CFTimeInterval) {
        let schedule = lock.withLock { () -> Bool in
            guard now - lastDelivery >= minimumInterval - refresh / 2 else { return false }
            lastDelivery = now
            defer { latest = (now, next) }
            return latest == nil
        }
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let times = self.lock.withLock { () -> (now: CFTimeInterval, next: CFTimeInterval)? in
                defer { self.latest = nil }
                return self.latest
            }
            guard self.video != nil, let times else { return }
            self.timestamp = times.now
            self.targetTimestamp = times.next
            _ = self.target?.perform(self.selector, with: self)
        }
    }
}

extension NSView {
    @nonobjc func displayLink(target: Any, selector: Selector) -> CADisplayLink {
        CADisplayLink(view: self, target: target, selector: selector)
    }
}

extension NSScreen {
    @nonobjc func displayLink(target: Any, selector: Selector) -> CADisplayLink {
        CADisplayLink(screen: self, target: target, selector: selector)
    }
}

// MARK: - Activation

extension NSRunningApplication {
    /// The optional source keeps this apart from the system's own method, which
    /// is the better match wherever it exists. Before macOS 14 an app could
    /// bring another one forward outright.
    @nonobjc func activate(from source: NSRunningApplication?,
                           options: NSApplication.ActivationOptions) -> Bool {
        if #available(macOS 14, *) {
            let current: NSRunningApplication = source ?? .current
            return activate(from: current, options: options)
        }
        return activate(options: options.union(.activateIgnoringOtherApps))
    }
}

// MARK: - Calendar

/// macOS 14 split calendar access in two. "Full" has the raw value the single
/// "authorized" status had before.
extension EKAuthorizationStatus {
    static var fullAccess: EKAuthorizationStatus { EKAuthorizationStatus(rawValue: 3)! }
    static var writeOnly: EKAuthorizationStatus { EKAuthorizationStatus(rawValue: 4)! }
}

extension EKEventStore {
    func requestCalendarReading(completion: @escaping (Bool, Error?) -> Void) {
        if #available(macOS 14, *) {
            requestFullAccessToEvents(completion: completion)
        } else {
            requestAccess(to: .event, completion: completion)
        }
    }
}

// MARK: - Cameras

extension AVCaptureDevice.DeviceType {
    /// Every kind of video camera. Before macOS 14 anything that is not built
    /// in, Continuity Camera included, is reported as external.
    static var allVideoCameras: [AVCaptureDevice.DeviceType] {
        if #available(macOS 14, *) {
            return [.builtInWideAngleCamera, .external, .continuityCamera]
        }
        return [.builtInWideAngleCamera, .externalUnknown]
    }
}

// MARK: - Screen capture

extension SCStreamConfiguration {
    func useBestCaptureResolution() {
        if #available(macOS 14, *) { captureResolution = .best }
    }

    func includeWindowBeyondDisplay() {
        if #available(macOS 14, *) { ignoreGlobalClipSingleWindow = true }
    }

    func useRecordingAppearance() {
        if #available(macOS 14, *) {
            preservesAspectRatio = true
            shouldBeOpaque = true
            ignoreShadowsDisplay = true
            ignoreShadowsSingleWindow = true
        }
    }
}

/// One-shot captures. macOS 13 has only the stream, so there the first complete
/// frame of a short-lived one is the picture.
enum SCScreenshotManager {
    static func captureImage(contentFilter: SCContentFilter,
                             configuration: SCStreamConfiguration) async throws -> CGImage {
        if #available(macOS 14, *) {
            return try await ScreenCaptureKit.SCScreenshotManager.captureImage(contentFilter: contentFilter,
                                                                               configuration: configuration)
        }
        // A screenshot always fills the size asked for; a stream only does with this.
        configuration.scalesToFit = true
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        return try await SingleFrameCapture(colorSpaceName: configuration.colorSpaceName)
            .run(filter: contentFilter, configuration: configuration)
    }
}

private final class SingleFrameCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    enum Failure: Error { case timedOut, unreadableFrame }

    private static let timeout: TimeInterval = 3
    private let queue = DispatchQueue(label: "com.vorssaint.single-frame-capture", qos: .userInitiated)
    private let colorSpace: CGColorSpace
    /// Confined to `queue`.
    private var continuation: CheckedContinuation<CGImage, Error>?
    private var stream: SCStream?

    init(colorSpaceName: CFString) {
        colorSpace = CGColorSpace(name: colorSpaceName) ?? CGColorSpace(name: CGColorSpace.sRGB)!
    }

    func run(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
                self.stream = stream
                do {
                    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                } catch {
                    self.finish(.failure(error))
                    return
                }
                stream.startCapture { error in
                    guard let error else { return }
                    self.queue.async { self.finish(.failure(error)) }
                }
                self.queue.asyncAfter(deadline: .now() + Self.timeout) {
                    self.finish(.failure(Failure.timedOut))
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard continuation != nil, type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue,
              let buffer = sampleBuffer.imageBuffer else { return }
        finish(image(from: buffer).map { .success($0) } ?? .failure(Failure.unreadableFrame))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { self.finish(.failure(error)) }
    }

    private func finish(_ result: Result<CGImage, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        let stream = self.stream
        self.stream = nil
        // Held until the stop is through, as is this output.
        stream?.stopCapture { _ in withExtendedLifetime((stream, self)) {} }
        continuation.resume(with: result)
    }

    /// Copies the pixels, so the picture outlives the stream's buffer pool.
    private func image(from buffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        return CGContext(data: base, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                         bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                             | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}

// MARK: - Web addresses

extension URL {
    /// An address as people write and copy it. Since macOS 14 `URL(string:)`
    /// encodes characters an address cannot hold, such as accents; before that
    /// it refuses the whole address.
    init?(written string: String) {
        if let url = URL(string: string) {
            self = url
            return
        }
        if #available(macOS 14, *) { return nil }
        let allowed = CharacterSet.urlFragmentAllowed.union(CharacterSet(charactersIn: "#%[]"))
        guard !string.isEmpty, let encoded = string.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: encoded) else { return nil }
        self = url
    }
}

// MARK: - Icons

extension String {
    /// This SF Symbol where the system draws it, or the closest older one.
    /// macOS 13 leaves an empty space for symbols added in macOS 14.
    var availableSymbol: String {
        if #available(macOS 14, *) { return self }
        return Self.olderSymbols[self] ?? self
    }

    static let olderSymbols: [String: String] = [
        "airplay.audio": "airplayaudio",
        "battery.100percent": "battery.100",
        "battery.100percent.bolt": "battery.100.bolt",
        "battery.75percent": "battery.75",
        "battery.50percent": "battery.50",
        "battery.25percent": "battery.25",
        "bubble.left.and.text.bubble.right": "bubble.left.and.bubble.right",
        "bubble.left.and.text.bubble.right.fill": "bubble.left.and.bubble.right.fill",
        "calendar.badge.checkmark": "calendar",
        "cat.fill": "pawprint.fill",
        "cursorarrow.slash": "cursorarrow",
        "doc.questionmark": "doc",
        "drop.halffull": "circle.lefthalf.filled",
        "gauge.with.dots.needle.33percent": "gauge.low",
        "gauge.with.dots.needle.50percent": "gauge.medium",
        "gauge.with.dots.needle.67percent": "gauge.high",
        "gauge.with.needle": "gauge.medium",
        "macbook": "laptopcomputer",
        "macwindow.and.cursorarrow": "macwindow",
        "network.slash": "wifi.slash",
        "photo.badge.plus": "photo",
    ]
}

// MARK: - Older toolchains

#if compiler(<6.0)
/// Xcode 16 renamed these notifications and extended this call back to
/// older systems.
extension AVCaptureSession {
    static let runtimeErrorNotification = Notification.Name.AVCaptureSessionRuntimeError
    static let wasInterruptedNotification = Notification.Name.AVCaptureSessionWasInterrupted
}

extension MainActor {
    static func assumeIsolated<T>(_ operation: @MainActor () throws -> T) rethrows -> T {
        precondition(Thread.isMainThread, "Expected the main thread")
        return try withoutActuallyEscaping(operation) { operation in
            try unsafeBitCast(operation, to: (() throws -> T).self)()
        }
    }
}
#endif
