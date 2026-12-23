// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreGraphics
import os
import ScreenCaptureKit
import SwiftUI

/// Samples the live pixels behind the open Liquid Glass notch and its floating
/// quick-access buttons so text, glyphs, and control surfaces automatically
/// adapt to light or dark backgrounds even when macOS is in Dark Mode.
@MainActor
final class NotchAdaptiveContrast: ObservableObject {
    static let shared = NotchAdaptiveContrast()

    nonisolated private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
        category: "notch-contrast"
    )

    private actor FilterCache {
        struct Entry {
            let displayID: CGDirectDisplayID
            let panelWindowID: CGWindowID
            let displayBounds: CGRect
            let filter: SCContentFilter
            let cachedAt: TimeInterval
        }

        private static let ttl: TimeInterval = 8.0
        private var current: Entry?

        func entry(displayID: CGDirectDisplayID, panelWindowID: CGWindowID, now: TimeInterval) -> Entry? {
            guard let current,
                  current.displayID == displayID,
                  current.panelWindowID == panelWindowID,
                  now - current.cachedAt < Self.ttl else {
                return nil
            }
            return current
        }

        func store(_ entry: Entry) {
            current = entry
        }

        func invalidate() {
            current = nil
        }
    }

    nonisolated private static let filterCache = FilterCache()

    @Published private(set) var bodyIsLight = false
    @Published private(set) var upperBodyIsLight = false
    @Published private(set) var lowerBodyIsLight = false
    @Published private(set) var lightButtonIDs: Set<UUID> = []
    @Published private(set) var hasScreenRecordingAccess: Bool = CGPreflightScreenCaptureAccess()

    private var active = false
    private var suspendedForSystemState = false
    private var confirmationWorkItem: DispatchWorkItem?
    private var screen = CGRect.zero
    private var islandFrame = CGRect.zero
    private var stripHeight: CGFloat = 0
    private var panelWindowID: CGWindowID = kCGNullWindowID
    private var buttons: [(id: UUID, center: CGPoint)] = []

    private var generation = 0
    private var nextCaptureID = 0
    private var inFlightCaptureID: Int?
    private var timer: Timer?
    private var sampleTask: Task<Void, Never>?

    private var bodyDebounce = NotchContrastDebounceState()
    private var upperDebounce = NotchContrastDebounceState()
    private var lowerDebounce = NotchContrastDebounceState()
    private var buttonDebounces: [UUID: NotchContrastDebounceState] = [:]

    private var cancellables = Set<AnyCancellable>()
    private var defaultObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var loggedMissingPermission = false
    private var loggedCaptureFailure = false

    private init() {
        Permissions.shared.$screenRecording
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] _ in
                self?.refreshAccessAndSample()
            }
            .store(in: &cancellables)

        let center = NotificationCenter.default
        defaultObservers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAccessAndSample()
            }
        })
        defaultObservers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await Self.filterCache.invalidate()
                self?.refreshAccessAndSample()
            }
        })

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.setSystemSuspended(true)
                }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.setSystemSuspended(false)
                }
            })
        }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.active, !self.suspendedForSystemState else { return }
                    self.scheduleSample(highPriority: true)
                }
            })
        }

        let distributed = DistributedNotificationCenter.default()
        distributedObservers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setSystemSuspended(true)
            }
        })
        distributedObservers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setSystemSuspended(false)
            }
        })
    }

    private func setSystemSuspended(_ suspended: Bool) {
        guard suspendedForSystemState != suspended else { return }
        suspendedForSystemState = suspended
        if suspended {
            generation += 1
            confirmationWorkItem?.cancel()
            confirmationWorkItem = nil
            timer?.invalidate()
            timer = nil
            sampleTask?.cancel()
            sampleTask = nil
            Task { await Self.filterCache.invalidate() }
        } else if active {
            ensureTimer()
            scheduleSample()
        }
    }

    private func refreshAccessAndSample() {
        let granted = CGPreflightScreenCaptureAccess()
        if hasScreenRecordingAccess != granted {
            hasScreenRecordingAccess = granted
        }
        if granted {
            loggedMissingPermission = false
        }
        if active, !suspendedForSystemState {
            scheduleSample()
        }
    }

    func update(active: Bool,
                resetWhenInactive: Bool = true,
                screen: CGRect,
                islandFrame: CGRect,
                stripHeight: CGFloat,
                panelWindowID: CGWindowID = kCGNullWindowID,
                buttons: [(id: UUID, center: CGPoint)]) {
        let isTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard active, !isTest, !screen.isEmpty, !islandFrame.isEmpty else {
            deactivate(resetState: resetWhenInactive)
            return
        }

        let wasActive = self.active
        self.active = true
        self.screen = screen
        self.islandFrame = islandFrame
        self.stripHeight = stripHeight
        self.panelWindowID = panelWindowID
        self.buttons = buttons

        let activeIDs = Set(buttons.map(\.id))
        buttonDebounces = buttonDebounces.filter { activeIDs.contains($0.key) }

        guard !suspendedForSystemState else { return }
        ensureTimer()
        scheduleSample(highPriority: !wasActive)
    }

    private func ensureTimer() {
        guard timer == nil else { return }
        let repeating = Timer(timeInterval: 0.22, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleSample()
            }
        }
        repeating.tolerance = 0.04
        RunLoop.main.add(repeating, forMode: .common)
        timer = repeating
    }

    private func deactivate(resetState: Bool = true) {
        active = false
        generation += 1
        confirmationWorkItem?.cancel()
        confirmationWorkItem = nil
        timer?.invalidate()
        timer = nil
        sampleTask?.cancel()
        sampleTask = nil
        inFlightCaptureID = nil
        panelWindowID = kCGNullWindowID
        loggedCaptureFailure = false
        buttonDebounces.removeAll()
        if resetState {
            bodyDebounce.reset()
            upperDebounce.reset()
            lowerDebounce.reset()
            Task { await Self.filterCache.invalidate() }
            if bodyIsLight || upperBodyIsLight || lowerBodyIsLight || !lightButtonIDs.isEmpty {
                bodyIsLight = false
                upperBodyIsLight = false
                lowerBodyIsLight = false
                lightButtonIDs = []
            }
        } else {
            // Preserve last visual light state across normal close/reopen cycles
            // so closing never triggers SwiftUI/glass rebuilds mid-animation.
            bodyDebounce.reset(isLight: bodyIsLight)
            upperDebounce.reset(isLight: upperBodyIsLight)
            lowerDebounce.reset(isLight: lowerBodyIsLight)
        }
    }

    private func scheduleSample(highPriority: Bool = false) {
        guard active, !suspendedForSystemState, inFlightCaptureID == nil else { return }
        confirmationWorkItem?.cancel()
        confirmationWorkItem = nil
        let granted = CGPreflightScreenCaptureAccess()
        if hasScreenRecordingAccess != granted {
            hasScreenRecordingAccess = granted
        }
        guard granted else {
            if !loggedMissingPermission {
                loggedMissingPermission = true
                Self.logger.notice("Screen Recording permission not granted; falling back to system appearance")
            }
            let systemIsLight = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
            let lightIDs = systemIsLight ? Set(buttons.map(\.id)) : []
            apply(body: systemIsLight, upper: systemIsLight, lower: systemIsLight, buttons: lightIDs)
            return
        }
        loggedMissingPermission = false

        let nsScreen = NSScreen.screens.first(where: { $0.frame.equalTo(screen) })
            ?? NSScreen.screens.first(where: { $0.frame.intersects(islandFrame) })
            ?? NSScreen.main
        guard let nsScreen,
              let screenNumber = nsScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return
        }
        let displayID = CGDirectDisplayID(screenNumber.uint32Value)

        nextCaptureID += 1
        let captureID = nextCaptureID
        inFlightCaptureID = captureID

        let token = generation
        let screenRect = screen
        let islandRect = islandFrame
        let topStrip = stripHeight
        let windowID = panelWindowID
        let buttonList = buttons
        let shouldLogFailure = !loggedCaptureFailure
        let owner = self

        sampleTask = Task.detached(priority: highPriority ? .userInitiated : .utility) { [weak owner] in
            let outcome = await Self.captureAndEvaluate(
                displayID: displayID,
                screenRect: screenRect,
                islandRect: islandRect,
                stripHeight: topStrip,
                panelWindowID: windowID,
                buttons: buttonList,
                logFailure: shouldLogFailure
            )
            await MainActor.run { [weak owner] in
                guard let owner else { return }
                if owner.inFlightCaptureID == captureID {
                    owner.inFlightCaptureID = nil
                }
                guard owner.active, !owner.suspendedForSystemState else { return }
                if owner.generation != token {
                    // Closed and reopened while the previous capture was finishing; resample cleanly.
                    owner.scheduleSample(highPriority: true)
                    return
                }
                if let result = outcome {
                    owner.loggedCaptureFailure = false
                    owner.ingestResult(result)
                } else {
                    owner.loggedCaptureFailure = true
                }
            }
        }
    }

    private func ingestResult(_ result: SampleResult) {
        let body = result.body.map { bodyDebounce.ingest(lightness: $0) } ?? bodyDebounce.isLight
        let upper = result.upper.map { upperDebounce.ingest(lightness: $0) } ?? upperDebounce.isLight
        let lower = result.lower.map { lowerDebounce.ingest(lightness: $0) } ?? lowerDebounce.isLight

        var lightButtons = Set<UUID>()
        var hasPendingButtonChange = false
        for button in buttons {
            var state = buttonDebounces[button.id] ?? NotchContrastDebounceState(isLight: lightButtonIDs.contains(button.id))
            if let lightness = result.buttonLightness[button.id] {
                state.ingest(lightness: lightness)
            }
            if state.hasPendingChange {
                hasPendingButtonChange = true
            }
            buttonDebounces[button.id] = state
            if state.isLight {
                lightButtons.insert(button.id)
            }
        }
        apply(body: body, upper: upper, lower: lower, buttons: lightButtons)

        if bodyDebounce.hasPendingChange || upperDebounce.hasPendingChange || lowerDebounce.hasPendingChange || hasPendingButtonChange {
            confirmationWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.active, !self.suspendedForSystemState else { return }
                self.scheduleSample(highPriority: true)
            }
            confirmationWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
        }
    }

    private func apply(body: Bool, upper: Bool, lower: Bool, buttons: Set<UUID>) {
        guard bodyIsLight != body || upperBodyIsLight != upper || lowerBodyIsLight != lower
                || lightButtonIDs != buttons else { return }
        Self.logger.debug("Adaptive contrast updated: body=\(body) upper=\(upper) lower=\(lower) lightButtons=\(buttons.count)")
        bodyIsLight = body
        upperBodyIsLight = upper
        lowerBodyIsLight = lower
        lightButtonIDs = buttons
    }

    private struct SampleResult: Sendable {
        let body: Double?
        let upper: Double?
        let lower: Double?
        let buttonLightness: [UUID: Double]
    }

    nonisolated private static func captureAndEvaluate(
        displayID: CGDirectDisplayID,
        screenRect: CGRect,
        islandRect: CGRect,
        stripHeight: CGFloat,
        panelWindowID: CGWindowID,
        buttons: [(id: UUID, center: CGPoint)],
        logFailure: Bool
    ) async -> SampleResult? {
        var unionRect = islandRect
        for button in buttons {
            let patch = CGRect(x: button.center.x - 24, y: button.center.y - 24, width: 48, height: 48)
            unionRect = unionRect.union(patch)
        }
        unionRect = unionRect.intersection(screenRect)
        guard !unionRect.isEmpty else { return nil }

        // Convert AppKit bottom-left screen coords to display-local top-left coords.
        let rawSourceRect = CGRect(
            x: unionRect.minX - screenRect.minX,
            y: screenRect.maxY - unionRect.maxY,
            width: unionRect.width,
            height: unionRect.height
        ).intersection(CGRect(origin: .zero, size: screenRect.size))
        guard rawSourceRect.width >= 4, rawSourceRect.height >= 4 else { return nil }

        let pid = ProcessInfo.processInfo.processIdentifier
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        let now = ProcessInfo.processInfo.systemUptime
        let cachedEntry = await filterCache.entry(displayID: displayID, panelWindowID: panelWindowID, now: now)

        let captured: (image: CGImage, sourceRect: CGRect)? = await WindowPreviewProvider.captureViaScreenCaptureKit(
            waitingForOtherCaptures: false
        ) {
            do {
                let displayBounds: CGRect
                let filter: SCContentFilter
                if let cachedEntry {
                    displayBounds = cachedEntry.displayBounds
                    filter = cachedEntry.filter
                } else {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                    guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                        if logFailure {
                            logger.warning("ScreenCaptureKit display \(displayID) not found among \(content.displays.count) displays")
                        }
                        return nil
                    }
                    displayBounds = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: CGFloat(display.height))
                    let excludedWindows = content.windows.filter { window in
                        if panelWindowID != kCGNullWindowID && window.windowID == panelWindowID { return true }
                        let ownerPID = window.owningApplication?.processID
                        let ownerBundle = window.owningApplication?.bundleIdentifier ?? ""
                        let isVorssaint = ownerPID == pid
                            || ownerBundle == "com.vorssaint.utils"
                            || ownerBundle == "com.vorssaint.utils.dev"
                        return isVorssaint && window.windowLayer >= statusLayer
                    }
                    filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
                    await filterCache.store(FilterCache.Entry(
                        displayID: displayID,
                        panelWindowID: panelWindowID,
                        displayBounds: displayBounds,
                        filter: filter,
                        cachedAt: ProcessInfo.processInfo.systemUptime
                    ))
                }

                let sourceRect = rawSourceRect.intersection(displayBounds)
                guard sourceRect.width >= 4, sourceRect.height >= 4 else { return nil }

                let width = 96
                let height = max(16, Int((Double(width) * Double(sourceRect.height / max(1, sourceRect.width))).rounded()))
                let config = SCStreamConfiguration()
                config.sourceRect = sourceRect
                config.width = width
                config.height = height
                config.showsCursor = false
                config.colorSpaceName = CGColorSpace.sRGB

                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                return (image, sourceRect)
            } catch {
                await filterCache.invalidate()
                if logFailure {
                    logger.warning("ScreenCaptureKit capture failed: \(error.localizedDescription, privacy: .public)")
                }
                return nil
            }
        }

        guard let captured else { return nil }
        let cgImage = captured.image
        let sourceRect = captured.sourceRect
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        // CGBitmapContext memory row 0 already corresponds to the top of `cgImage`.
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func regionLightness(screenRegion: CGRect) -> Double? {
            let local = CGRect(
                x: screenRegion.minX - screenRect.minX,
                y: screenRect.maxY - screenRegion.maxY,
                width: screenRegion.width,
                height: screenRegion.height
            ).intersection(sourceRect)
            guard !local.isEmpty else { return nil }

            let x0 = max(0, min(width - 1, Int(((local.minX - sourceRect.minX) / sourceRect.width * CGFloat(width)).rounded(.down))))
            let x1 = max(x0 + 1, min(width, Int(((local.maxX - sourceRect.minX) / sourceRect.width * CGFloat(width)).rounded(.up))))
            let y0 = max(0, min(height - 1, Int(((local.minY - sourceRect.minY) / sourceRect.height * CGFloat(height)).rounded(.down))))
            let y1 = max(y0 + 1, min(height, Int(((local.maxY - sourceRect.minY) / sourceRect.height * CGFloat(height)).rounded(.up))))

            return NotchAdaptiveContrastEvaluator.regionPerceptualLightness(
                rgba: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                xRange: x0..<x1,
                yRange: y0..<y1
            )
        }

        // Content area sits below `stripHeight`.
        let contentTopY = islandRect.maxY - stripHeight - 10
        let contentBottomY = islandRect.minY + 8
        let contentHeight = max(1, contentTopY - contentBottomY)
        let midY = contentBottomY + contentHeight * 0.50

        let bodyRect = CGRect(
            x: islandRect.minX + 12,
            y: contentBottomY,
            width: max(4, islandRect.width - 24),
            height: contentHeight
        )
        let upperRect = CGRect(
            x: islandRect.minX + 12,
            y: midY,
            width: max(4, islandRect.width - 24),
            height: max(1, contentTopY - midY)
        )
        let lowerRect = CGRect(
            x: islandRect.minX + 12,
            y: contentBottomY,
            width: max(4, islandRect.width - 24),
            height: max(1, midY - contentBottomY)
        )

        let body = regionLightness(screenRegion: bodyRect)
        let upper = regionLightness(screenRegion: upperRect)
        let lower = regionLightness(screenRegion: lowerRect)

        var buttonLightness: [UUID: Double] = [:]
        buttonLightness.reserveCapacity(buttons.count)
        for button in buttons {
            let patch = CGRect(x: button.center.x - 14, y: button.center.y - 14, width: 28, height: 28)
            if let lightness = regionLightness(screenRegion: patch) {
                buttonLightness[button.id] = lightness
            }
        }

        return SampleResult(body: body, upper: upper, lower: lower, buttonLightness: buttonLightness)
    }
}
