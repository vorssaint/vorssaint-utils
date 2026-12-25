// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
import Carbon.HIToolbox
import CryptoKit
import Darwin
import ImageIO
import SwiftUI

/// A bounded, on-demand list of captures. Screenshots live in this cache so
/// copy-only captures can return after their preview closes. Recordings keep
/// only their file path and a small thumbnail, never a second video copy.
final class RecentCaptureService: ObservableObject {
    static let shared = RecentCaptureService()

    @Published private(set) var entries: [RecentCaptureEntry] = []
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var copyChangeCount: Int?
    private var readingCopyCount = false
    private var pendingCopy: CopyRequest?

    private let manager = FileManager.default
    private let hotkey = QuickToolHotkey(id: 21)
    private let queue = DispatchQueue(label: "com.vorssaint.utils.recent-captures",
                                      qos: .utility)
    private let generationLock = NSLock()
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private lazy var store = RecentCaptureStore(directoryURL: root)
    private var clearGeneration = 0
    private var panel: NSPanel?
    private var panelKeyMonitor: Any?
    private var panelLocalClickMonitor: Any?
    private var panelGlobalClickMonitor: Any?
    private var panelActivationObserver: NSObjectProtocol?

    private init() {
        thumbnailCache.countLimit = ScreenshotSupport.recentCaptureLimit
        hotkey.onPress = { [weak self] in self?.showHistoryWindow() }
        reload()
    }

    func syncWithPreferences() {
        let available = AppFeature.screenshot.isAvailable || AppFeature.screenRecorder.isAvailable
        let enabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.recentCapturesShortcutEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.recentCapturesShortcut,
                                            fallback: .recentCapturesDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut,
                                                  storageKey: DefaultsKey.recentCapturesShortcut)
        if !AppFeature.screenshot.isAvailable { pendingCopy = nil }
        if !available { hideHistoryWindow() }
    }

    func suspend() {
        pendingCopy = nil
        hotkey.unregister()
        hideHistoryWindow()
    }

    // MARK: - History palette

    func showHistoryWindow() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.showHistoryWindow() }
            return
        }
        guard AppFeature.screenshot.isAvailable || AppFeature.screenRecorder.isAvailable else {
            return
        }
        let anchor = NSApp.keyWindow?.isVisible == true ? NSApp.keyWindow : nil
        let panel = ensurePanel()
        reload()
        // The panel is kept between openings, so its view doesn't appear again.
        // Anything copied since the last one would make Copy refuse.
        prepareForCopy()
        position(panel, over: anchor)
        installPanelMonitors(for: panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    func hideHistoryWindow() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.hideHistoryWindow() }
            return
        }
        removePanelMonitors()
        // Ordering out alone keeps the confirmation attached for the next opening.
        if let panel, let sheet = panel.attachedSheet { panel.endSheet(sheet) }
        panel?.orderOut(nil)
    }

    private final class KeyableHistoryPanel: OverlayPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyableHistoryPanel(
            contentRect: NSRect(x: 0, y: 0, width: 468, height: 360),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.title = FeatureStrings.recentCaptures(L10n.shared.language).title
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        // The palette is summoned from other apps. A panel that hides on deactivate
        // stays off screen until this app activates, so it would appear late.
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: RecentCapturesWindowView(
            onClose: { [weak self] in self?.hideHistoryWindow() }))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel, over anchor: NSWindow?) {
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize
            ?? NSSize(width: 468, height: 360)
        let screen = anchor?.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
        let center = anchor.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
            ?? CGPoint(x: screen.midX, y: screen.midY)
        let x = min(max(center.x - size.width / 2, screen.minX + 16),
                    screen.maxX - size.width - 16)
        let y = min(max(center.y - size.height / 2, screen.minY + 16),
                    screen.maxY - size.height - 16)
        panel.setFrame(NSRect(origin: CGPoint(x: x, y: y), size: size),
                       display: true,
                       animate: false)
    }

    private func refreshPanelLayout() {
        guard let panel, panel.isVisible else { return }
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
        let screen = panel.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
        var frame = panel.frame
        frame.origin.y = min(max(frame.maxY - size.height, screen.minY + 16),
                             screen.maxY - size.height - 16)
        frame.origin.x = min(max(frame.origin.x, screen.minX + 16),
                             screen.maxX - size.width - 16)
        frame.size = size
        panel.setFrame(frame, display: true, animate: false)
    }

    private func installPanelMonitors(for panel: NSPanel) {
        removePanelMonitors()
        panelKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self, weak panel] event in
            guard event.window === panel else { return event }
            if Int(event.keyCode) == kVK_Escape {
                self?.hideHistoryWindow()
                return nil
            }
            return event
        }
        panelLocalClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
                // The Clear history confirmation is a sheet, a window of its own
                // attached to the palette. Hiding on a click there closed the
                // palette before the button could act (issue #3380).
                if event.window !== panel, event.window?.sheetParent !== panel {
                    self?.hideHistoryWindow()
                }
                return event
            }
        panelGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.hideHistoryWindow()
            }
        panelActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                      app.bundleIdentifier != Bundle.main.bundleIdentifier,
                      app.bundleIdentifier != AssistiveKeyboard.bundleID
                else { return }
                self?.hideHistoryWindow()
            }
    }

    private func removePanelMonitors() {
        if let panelKeyMonitor { NSEvent.removeMonitor(panelKeyMonitor) }
        if let panelLocalClickMonitor { NSEvent.removeMonitor(panelLocalClickMonitor) }
        if let panelGlobalClickMonitor { NSEvent.removeMonitor(panelGlobalClickMonitor) }
        if let panelActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(panelActivationObserver)
        }
        panelKeyMonitor = nil
        panelLocalClickMonitor = nil
        panelGlobalClickMonitor = nil
        panelActivationObserver = nil
    }

    private var root: URL? {
        guard let base = manager.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let bundleID = Bundle.main.bundleIdentifier
        else { return nil }
        return base
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("RecentCaptures", isDirectory: true)
    }

    func reload() {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.store.loadIfNeeded() else { return }
            self.pruneMissingEntries()
            self.store.persist()
            self.publish()
        }
    }

    func recordScreenshot(_ capture: ScreenshotSelectionController.Capture) {
        let id = UUID()
        let screenshotName = "\(id.uuidString).png"
        let thumbnailName = "\(id.uuidString)-thumbnail.png"
        let entry = RecentCaptureEntry(
            id: id,
            kind: .screenshot,
            createdAt: Date(),
            screenshotName: screenshotName,
            recordingPath: nil,
            thumbnailName: thumbnailName,
            scale: Double(capture.scale),
            anchorX: Double(capture.anchorRect.origin.x),
            anchorY: Double(capture.anchorRect.origin.y),
            anchorWidth: Double(capture.anchorRect.width),
            anchorHeight: Double(capture.anchorRect.height))
        let image = capture.image
        let scale = capture.scale

        queue.async { [weak self] in
            guard let self, let root = self.root else { return }
            guard self.store.loadIfNeeded() else { return }
            do {
                guard let full = ScreenshotRenderer.pngData(from: image, scale: scale),
                      let smallImage = Self.thumbnail(from: image),
                      let small = ScreenshotRenderer.pngData(from: smallImage, scale: 1)
                else { return }
                try RecentCaptureStore.write(full, to: root.appendingPathComponent(screenshotName))
                do {
                    try RecentCaptureStore.write(small, to: root.appendingPathComponent(thumbnailName))
                } catch {
                    try? self.manager.removeItem(at: root.appendingPathComponent(screenshotName))
                    try? self.manager.removeItem(at: root.appendingPathComponent(thumbnailName))
                    throw error
                }
                var stored = entry
                stored.screenshotDigest = Data(SHA256.hash(data: full))
                self.prepend(stored)
            } catch {
                return
            }
        }
    }

    func recordRecording(at url: URL, audioOnly: Bool = false) {
        guard RecentCaptureStore.isRegularFile(url) else { return }
        let id = UUID()
        let thumbnailName = "\(id.uuidString)-thumbnail.png"
        let createdAt = Date()
        let generation = currentClearGeneration()

        Task { @MainActor [weak self] in
            let thumbnail = audioOnly ? nil : await Self.recordingThumbnail(at: url)
            self?.storeRecording(at: url, id: id, createdAt: createdAt,
                                 thumbnailName: thumbnailName, thumbnail: thumbnail,
                                 generation: generation, audioOnly: audioOnly)
        }
    }

    private func storeRecording(at url: URL,
                                id: UUID,
                                createdAt: Date,
                                thumbnailName: String,
                                thumbnail: CGImage?,
                                generation: Int, audioOnly: Bool) {
        queue.async { [weak self] in
            guard let self, self.currentClearGeneration() == generation,
                  let root = self.root, RecentCaptureStore.isRegularFile(url) else { return }
            guard self.store.loadIfNeeded() else { return }
            var storedThumbnail: String?
            if let thumbnail,
               let data = ScreenshotRenderer.pngData(from: thumbnail, scale: 1),
               (try? RecentCaptureStore.write(data, to: root.appendingPathComponent(thumbnailName))) != nil {
                storedThumbnail = thumbnailName
            }
            guard self.currentClearGeneration() == generation else {
                if let storedThumbnail {
                    try? self.manager.removeItem(
                        at: root.appendingPathComponent(storedThumbnail))
                }
                return
            }
            let entry = RecentCaptureEntry(
                id: id,
                kind: .recording,
                createdAt: createdAt,
                screenshotName: nil,
                recordingPath: url.standardizedFileURL.path,
                thumbnailName: storedThumbnail,
                scale: nil,
                anchorX: nil,
                anchorY: nil,
                anchorWidth: nil,
                anchorHeight: nil,
                audioOnly: audioOnly)
            self.prepend(entry)
        }
    }

    func remove(_ entry: RecentCaptureEntry) {
        if pendingCopy?.entryID == entry.id { pendingCopy = nil }
        queue.async { [weak self] in
            guard let self else { return }
            guard self.store.loadIfNeeded() else { return }
            guard self.store.entries.contains(where: { $0.id == entry.id }) else { return }
            self.store.entries.removeAll { $0.id == entry.id }
            self.store.persist()
            self.publish()
        }
    }

    func clear() {
        pendingCopy = nil
        generationLock.lock()
        clearGeneration &+= 1
        generationLock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            guard self.store.loadIfNeeded() else { return }
            self.store.entries.removeAll()
            self.store.persist()
            self.thumbnailCache.removeAllObjects()
            self.publish()
        }
    }

    func thumbnail(for entry: RecentCaptureEntry) -> NSImage? {
        guard let name = entry.thumbnailName, Self.isSafeName(name), let root else { return nil }
        let key = name as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOf: root.appendingPathComponent(name)) else { return nil }
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    func dragWriter(for entry: RecentCaptureEntry, usedScreenshotNames: inout Set<String>) -> NSPasteboardWriting? {
        guard let url = existingFileURL(for: entry) else { return nil }
        switch entry.kind {
        case .screenshot:
            return RecentCaptureDrag.screenshot(
                at: url, capturedAt: entry.createdAt,
                strings: FeatureStrings.screenshot(L10n.shared.language), usedNames: &usedScreenshotNames)
        case .recording:
            return url as NSURL
        }
    }

    func open(_ entry: RecentCaptureEntry) {
        hideHistoryWindow()
        switch entry.kind {
        case .screenshot:
            restoreScreenshot(entry)
        case .recording:
            guard let url = entry.recordingURL, RecentCaptureStore.isRegularFile(url) else {
                remove(entry)
                NSSound.beep()
                return
            }
            appDelegate()?.closePopover()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - Copy a recent screenshot

    /// Arm the action before a click. A blocked pasteboard lane must never
    /// adopt a later external copy as the starting count for an earlier click.
    func prepareForCopy() {
        guard AppFeature.screenshot.isAvailable, !readingCopyCount else { return }
        readingCopyCount = true
        copyChangeCount = nil
        GeneralPasteboardAccess.shared.async({ NSPasteboard.general.changeCount }) { [weak self] count in
            self?.readingCopyCount = false
            self?.copyChangeCount = count
        }
    }

    private final class CopyRequest {
        let entryID: UUID
        let deadline = DispatchTime.now() + 5
        var output: CopyOutput?

        init(entryID: UUID) {
            self.entryID = entryID
        }
    }

    /// The request owns the staged file until the pasteboard accepts it.
    /// A queued write only holds a weak reference so expiry releases even a
    /// large payload while the pasteboard is still blocked.
    private final class CopyOutput {
        let payload: ScreenshotEditorController.ClipboardPayload
        let file: URL?
        let version: RecentCaptureFileVersion?
        private var published = false

        init?(_ export: ScreenshotRenderer.Export, imageOnly: Bool, prefix: String) {
            payload = ScreenshotEditorController.clipboardPayload(from: export)
            guard let png = payload.png else { return nil }
            if imageOnly {
                file = nil
                version = nil
            } else {
                let name = ScreenshotSupport.fileName(prefix: prefix, date: Date())
                guard let folder = ScreenshotSupport.copiedFilesDirectory() else { return nil }
                // Rendering can outlast the original cache path. Reject redirected
                // parents before writing a file we could neither verify nor clean up.
                let parent = Darwin.open(folder.deletingLastPathComponent().path,
                                         O_EVTONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
                guard parent >= 0 else { return nil }
                close(parent)
                guard let url = try? ScreenshotSupport.copiedFile(data: png, name: name, directory: folder),
                      let stamp = RecentCaptureFileVersion.at(url) else { return nil }
                file = url
                version = stamp
            }
        }

        func publish() -> Bool {
            published = ScreenshotEditorController.copyFile(file, payload: payload, imageOnly: file == nil)
            if published, let file {
                ScreenshotSupport.pruneCopiedFiles(in: file.deletingLastPathComponent(), preserving: file)
            }
            return published
        }

        deinit {
            guard !published, let file, let version else { return }
            DispatchQueue.global(qos: .utility).async {
                guard RecentCaptureFileVersion.at(file) == version else { return }
                unlink(file.path)
            }
        }
    }

    func copy(_ entry: RecentCaptureEntry) {
        guard let count = copyChangeCount, AppFeature.screenshot.isAvailable,
              entry.kind == .screenshot, entries.contains(entry) else { return }
        let request = CopyRequest(entryID: entry.id)
        pendingCopy = request
        let strings = FeatureStrings.screenshot(L10n.shared.language)
        let downscale = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotDownscale)
        let imageOnly = UserDefaults.standard.bool(forKey: DefaultsKey.screenshotCopyImageOnly)
        DispatchQueue.main.asyncAfter(deadline: request.deadline) { [weak self, weak request] in
            guard let self, let request, self.pendingCopy === request else { return }
            self.finishCopy(false, message: strings.copiedHUD)
        }
        queue.async { [weak self, weak request] in
            guard let self, request != nil else { return }
            let source = entry.screenshotURL(in: self.root)
            let version = source.flatMap(RecentCaptureFileVersion.at)
            let output: CopyOutput? = autoreleasepool {
                guard self.store.entries.contains(entry), let version,
                      let capture = self.loadScreenshot(entry, matching: version),
                      request != nil,
                      let export = ScreenshotService.flatten(capture, downscaleTo1x: downscale),
                      request != nil else { return nil }
                return CopyOutput(export, imageOnly: imageOnly, prefix: strings.fileNamePrefix)
            }
            DispatchQueue.main.async { [weak request] in
                guard let request, self.pendingCopy === request else { return }
                guard let output, let source, let version, self.entries.contains(entry),
                      DispatchTime.now() < request.deadline else {
                    self.finishCopy(false, message: strings.copiedHUD)
                    return
                }
                request.output = output
                self.publishCopy(request, source: source, version: version,
                                 count: count, message: strings.copiedHUD)
            }
        }
    }

    private func publishCopy(_ request: CopyRequest, source: URL, version: RecentCaptureFileVersion,
                             count: Int, message: String) {
        let file = request.output?.file
        let stagedVersion = request.output?.version
        GeneralPasteboardAccess.shared.async({ [weak request] in
            func isCurrent() -> Bool {
                request != nil && AppFeature.screenshot.isAvailable
                    && RecentCaptureFileVersion.at(source) == version
                    && file.flatMap(RecentCaptureFileVersion.at) == stagedVersion
            }
            // Either file can change while the pasteboard stalls. Recheck both
            // without retaining the request or payload across the read.
            guard isCurrent(), NSPasteboard.general.changeCount == count, isCurrent(),
                  let request, DispatchTime.now() < request.deadline else { return false }
            return request.output?.publish() == true
        }) { [weak self, weak request] copied in
            guard let self, let request, self.pendingCopy === request else { return }
            self.finishCopy(copied, message: message)
        }
    }

    private func finishCopy(_ copied: Bool, message: String) {
        pendingCopy = nil
        prepareForCopy()
        // The user may have reopened or switched panels while rendering.
        if copied {
            QuickToolHUD.show(icon: "camera.viewfinder", message: message)
        } else {
            NSSound.beep()
        }
    }

    private func restoreScreenshot(_ entry: RecentCaptureEntry) {
        queue.async { [weak self] in
            guard let self, let capture = self.loadScreenshot(entry) else {
                DispatchQueue.main.async { [weak self] in
                    self?.remove(entry)
                    NSSound.beep()
                }
                return
            }
            DispatchQueue.main.async {
                appDelegate()?.closePopover()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    ScreenshotService.shared.restorePreview(capture)
                }
            }
        }
    }

    private func loadScreenshot(_ entry: RecentCaptureEntry, matching version: RecentCaptureFileVersion? = nil)
        -> ScreenshotSelectionController.Capture? {
        guard entry.kind == .screenshot,
              let name = entry.screenshotName,
              Self.isSafeName(name),
              let root,
              let scale = entry.scale,
              scale.isFinite, scale > 0 else { return nil }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let source: CGImageSource?
        if let version {
            guard let url = entry.screenshotURL(in: root),
                  let data = version.read(url) else { return nil }
            if let digest = entry.screenshotDigest, Data(SHA256.hash(data: data)) != digest { return nil }
            source = CGImageSourceCreateWithData(data as CFData, options)
        } else {
            source = CGImageSourceCreateWithURL(root.appendingPathComponent(name) as CFURL, options)
        }
        guard let source,
              let image = CGImageSourceCreateImageAtIndex(
                source, 0,
                [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        if version != nil, entry.screenshotDigest == nil {
            // Older histories have no digest. Check the independent thumbnail
            // before copying, without rewriting or migrating the old index.
            let preview = root.appendingPathComponent("\(entry.id.uuidString)-thumbnail.png")
            guard entry.thumbnailName == preview.lastPathComponent,
                  let data = RecentCaptureFileVersion.at(preview)?.read(preview),
                  let source = CGImageSourceCreateWithData(data as CFData, options),
                  let saved = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let expected = Self.thumbnail(from: saved),
                  let actual = Self.thumbnail(from: image),
                  expected.width == actual.width, expected.height == actual.height,
                  let savedPixels = expected.dataProvider?.data,
                  let pixels = actual.dataProvider?.data, CFEqual(savedPixels, pixels) else { return nil }
        }
        let anchor = CGRect(
            x: entry.anchorX ?? 0,
            y: entry.anchorY ?? 0,
            width: entry.anchorWidth ?? 0,
            height: entry.anchorHeight ?? 0)
        return ScreenshotSelectionController.Capture(
            image: image, scale: CGFloat(scale), anchorRect: anchor)
    }

    private func pruneMissingEntries() {
        var kept: [RecentCaptureEntry] = []
        for entry in store.entries where existingFileURL(for: entry) != nil {
            kept.append(entry)
        }
        let keepIDs = cappedIDs(for: kept)
        store.entries = kept.filter { keepIDs.contains($0.id) }
    }

    private func prepend(_ entry: RecentCaptureEntry) {
        if let path = entry.recordingPath,
           let previous = store.entries.first(where: { $0.recordingPath == path }) {
            store.entries.removeAll { $0.id == previous.id }
        }
        store.entries.append(entry)
        store.entries.sort { $0.createdAt > $1.createdAt }
        let keepIDs = cappedIDs(for: store.entries)
        store.entries.removeAll { !keepIDs.contains($0.id) }
        store.persist()
        publish()
    }

    private func existingFileURL(for entry: RecentCaptureEntry) -> URL? {
        let url: URL
        switch entry.kind {
        case .screenshot:
            guard let name = entry.screenshotName, Self.isSafeName(name), let root else { return nil }
            url = root.appendingPathComponent(name)
        case .recording:
            guard let recordingURL = entry.recordingURL else { return nil }
            url = recordingURL
        }
        return RecentCaptureStore.isRegularFile(url) ? url : nil
    }

    private func cappedIDs(for entries: [RecentCaptureEntry]) -> Set<UUID> {
        var screenshotBytes: [UUID: Int64] = [:]
        if let root {
            for entry in entries where entry.kind == .screenshot {
                guard let name = entry.screenshotName, Self.isSafeName(name),
                      let size = try? root.appendingPathComponent(name).resourceValues(
                        forKeys: [.fileSizeKey]).fileSize
                else { continue }
                screenshotBytes[entry.id] = Int64(size)
            }
        }
        return Set(ScreenshotSupport.cappedRecentCaptureIDs(
            entries.map(\.id), screenshotBytes: screenshotBytes))
    }

    private func publish() {
        let value = store.entries
        DispatchQueue.main.async { [weak self] in
            if let id = self?.pendingCopy?.entryID, !value.contains(where: { $0.id == id }) {
                self?.pendingCopy = nil
            }
            self?.entries = value
            DispatchQueue.main.async { [weak self] in self?.refreshPanelLayout() }
        }
    }

    private func currentClearGeneration() -> Int {
        generationLock.lock()
        defer { generationLock.unlock() }
        return clearGeneration
    }

    private static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && name == URL(fileURLWithPath: name).lastPathComponent
    }

    private static func thumbnail(from image: CGImage) -> CGImage? {
        let maximum = CGFloat(360)
        let longest = CGFloat(max(image.width, image.height))
        let factor = min(1, maximum / max(1, longest))
        let width = max(1, Int((CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func recordingThumbnail(at url: URL) async -> CGImage? {
        if url.pathExtension.lowercased() == "gif" {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 360,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        return try? await generator.image(at: .zero).image
    }
}
