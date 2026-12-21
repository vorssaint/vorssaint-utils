// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import SwiftUI

/// Cut and paste for files in Finder: ⌘X marks the current selection, ⌘V moves
/// it into the folder you're viewing. A global event tap claims those two
/// shortcuts only while Finder is frontmost and no text field is being edited,
/// so renaming and text editing keep working untouched.
///
/// The decision to swallow a keystroke is made synchronously (in-memory marks +
/// the pasteboard change count + a fast Accessibility role check); the slow
/// parts (reading the Finder selection, moving files) run off the tap thread.
/// Requires Accessibility, and Automation consent for Finder on first use.
final class FinderCutPaste: ObservableObject {
    static let shared = FinderCutPaste()

    struct MarkedItem: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let icon: NSImage
        var name: String { url.lastPathComponent }

        // NSImage isn't Equatable; identity + path is enough to diff the list.
        static func == (lhs: MarkedItem, rhs: MarkedItem) -> Bool {
            lhs.id == rhs.id && lhs.url == rhs.url
        }
    }

    struct MoveResult: Equatable {
        let moved: Int
        let failed: Int
    }

    /// Live state of a move that left its volume (a real copy, not a rename),
    /// so the HUD can show a progress bar for large transfers (issue #168).
    /// `fraction` is nil when the batch's byte total is unknown (directories
    /// in the mix), which the HUD renders as an indeterminate bar.
    struct MoveProgress: Equatable {
        let completed: Int
        let total: Int
        let currentName: String
        let fraction: Double?
    }

    /// Files currently held for a move; drives the feedback HUD.
    @Published private(set) var marked: [MarkedItem] = []
    /// Set briefly after a paste so the HUD can confirm the move.
    @Published private(set) var lastResult: MoveResult?
    /// Set only while a cross-volume move is running; nil for instant moves.
    @Published private(set) var moveProgress: MoveProgress?

    /// Pasteboard change count captured when the cut was made. A ⌘V only turns
    /// into a move while this still matches — if anything else wrote to the
    /// pasteboard since, ⌘V is left as a normal paste.
    private var markedChangeCount = 0

    // An active keyboard tap makes the window server wait for its callback
    // before delivering the key. Keep that callback on a user-interactive
    // run loop so unrelated typing never queues behind the app's main thread.
    private let tapLifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingTapRestart = false
    private var panel: NSPanel?
    private var panelMoveObserver: NSObjectProtocol?
    private var savePanelPositionWork: DispatchWorkItem?
    /// The frame the service placed the card at itself, by opening it, growing
    /// it for new content or clamping it after a drag. A move notice that still
    /// sees this frame came from layout, not from the person.
    private var lastProgrammaticFrame: NSRect?
    private var resultDismiss: DispatchWorkItem?
    private var operationGeneration = 0
    private var moveInProgress = false
    private var cutPasteEnabled = false
    private var showHUD = true
    private var pasteImageAsFileEnabled = false {
        didSet {
            // Cut may keep the same tap alive across an off/on cycle.
            if !pasteImageAsFileEnabled { tapLifecycleLock.withLock { fallbackGeneration &+= 1 } }
        }
    }
    private var fallbackGeneration = 0
    private var imagePasteInProgress = false
    private var appObserver: NSObjectProtocol?

    private static let finderBundleID = "com.apple.finder"
    private static let syntheticPasteMarker: Int64 = 0x564F5249
    private static let maxRawImageBytes = 64 * 1024 * 1024

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    deinit {
        if let panelMoveObserver { NotificationCenter.default.removeObserver(panelMoveObserver) }
        savePanelPositionWork?.cancel()
    }

    var isRunning: Bool { tapLifecycleLock.withLock { tap != nil } }

    private var isFinderFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderBundleID
    }

    /// Applies the persisted preference; safe to call repeatedly.
    func syncWithPreferences() {
        let available = AppFeature.finderCutPaste.isAvailable
        cutPasteEnabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.finderCutPasteEnabled)
        showHUD = UserDefaults.standard.object(forKey: DefaultsKey.finderCutPasteShowHUD) as? Bool ?? true
        pasteImageAsFileEnabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.finderPasteImageAsFile)
        if SessionActivitySupport.tapShouldRun(featureWanted: cutPasteEnabled || pasteImageAsFileEnabled,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            installTap()
        } else {
            removeTap()
        }
        if cutPasteEnabled {
            installAppObserver()
        } else {
            removeAppObserver()
            clearMarks()
        }
        refreshPanel()
    }

    /// Force-stops the tap regardless of the preference. Used before the app
    /// resets its own permissions, so a revoked Accessibility grant can never
    /// leave a live tap behind.
    func suspend() {
        removeTap()
        removeAppObserver()
        clearMarks()
    }

    private func installAppObserver() {
        guard appObserver == nil else { return }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleApplicationActivation()
        }
    }

    private func removeAppObserver() {
        if let observer = appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appObserver = nil
        }
    }

    private func handleApplicationActivation() {
        guard cutPasteEnabled else { return }
        refreshPanel()
    }

    // MARK: - Event tap

    private func installTap() {
        let thread = tapLifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingTapRestart = true }
                return nil
            }
            shouldStopTapThread = false
            pendingTapRestart = false
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "Vorssaint File Shortcuts"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func removeTap() {
        let snapshot = tapLifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            fallbackGeneration &+= 1
            pendingTapRestart = false
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            tapLifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            tapLifecycleLock.withLock { tapRunLoop = runLoop }
            guard !tapLifecycleLock.withLock({ shouldStopTapThread }) else {
                if clearEventTapThread() { installTap() }
                return
            }

            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<FinderCutPaste>.fromOpaque(userInfo).takeUnretainedValue()
                    return service.route(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearEventTapThread()
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            tapLifecycleLock.withLock { self.tap = tap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)

            if tapLifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            if clearEventTapThread() { installTap() }
        }
    }

    private func clearEventTapThread() -> Bool {
        tapLifecycleLock.withLock {
            let shouldRestart = pendingTapRestart
            tap = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingTapRestart = false
            return shouldRestart
        }
    }

    /// Runs on the tap thread. A new key invalidates a queued paste under
    /// the lifecycle lock. Only Command-X/C/V candidates wait for main,
    /// and only as long as `MainThreadGate` allows.
    private func route(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // removeTap() switches the tap off itself, and that is reported
            // here like a disable by the system. A stop under way has nothing
            // to recover: syncing would start the tap again under a suspend().
            let currentTap = tapLifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let currentTap {
                CGEvent.tapEnable(tap: currentTap, enable: true)
            } else if currentTap != nil {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown,
              event.getIntegerValueField(.eventSourceUserData) != Self.syntheticPasteMarker
        else { return Unmanaged.passUnretained(event) }

        // A later key can start a rename, navigate or retry the paste before
        // the pasteboard queue catches up. Never replay the old shortcut over it.
        tapLifecycleLock.withLock { fallbackGeneration &+= 1 }

        let flags = event.flags
        guard flags.contains(.maskCommand),
              !flags.contains(.maskControl), !flags.contains(.maskAlternate),
              let command = FinderCutPasteKeySupport.command(
                  forKeyCode: event.getIntegerValueField(.keyboardEventKeycode))
        else { return Unmanaged.passUnretained(event) }

        // The callback can return while a focus or pasteboard read is still
        // running. Keep only the values needed for that decision on main.
        let target = event.getIntegerValueField(.eventTargetUnixProcessID)
        let consumed = MainThreadGate.mainQueue.runDeciding { pending, commit in
            self.handle(command: command, shift: flags.contains(.maskShift), target: target,
                        pending: pending, commit: commit)
        }
        return consumed ? nil : Unmanaged.passUnretained(event)
    }

    private func handle(command: FinderCutPasteKeySupport.Command, shift: Bool, target: Int64,
                        pending: () -> Bool, commit: (Bool) -> Bool) {
        guard Permissions.shared.accessibility, SessionActivity.shared.isActive,
              let finder = NSWorkspace.shared.frontmostApplication,
              finder.bundleIdentifier == Self.finderBundleID,
              target <= 0 || target == Int64(finder.processIdentifier)
        else { return }
        let generation = operationGeneration
        guard AXIsProcessTrusted(), pending(), !shouldPassThroughShortcut(), pending() else { return }

        func confirm(consume: Bool) -> Bool {
            NSWorkspace.shared.frontmostApplication == finder
                && SessionActivity.shared.isActive && generation == operationGeneration
                && tapLifecycleLock.withLock { tap != nil && !shouldStopTapThread }
                && commit(consume)
        }

        switch command {
        case .cut:
            guard cutPasteEnabled, confirm(consume: true) else { return }
            cutAsync()
        case .copy:
            // Copy supersedes the marks but still belongs to Finder.
            if cutPasteEnabled, !marked.isEmpty, confirm(consume: false) { clearMarks() }
        case .paste:
            let hasCut = cutPasteEnabled && !marked.isEmpty
            var canPasteImage: Bool { pasteImageAsFileEnabled && !shift && !imagePasteInProgress }
            guard hasCut || canPasteImage else { return }
            let count = NSPasteboard.general.changeCount
            if hasCut, count == markedChangeCount {
                guard cutPasteEnabled, confirm(consume: true) else { return }
                if !moveInProgress { pasteAsync() }
                return
            }
            let pasteImage = canPasteImage
            guard confirm(consume: pasteImage) else { return }
            if pasteImage {
                pasteImageAsync(finder: finder, expectedChangeCount: count)
            }
            // A new clipboard owner superseded the cut. Refresh the HUD only
            // after handing the same count to the image reader.
            if hasCut { clearMarks() }
        }
    }

    // MARK: - Paste image as file

    private struct NormalPaste {
        let finder: NSRunningApplication
        let delivery: FinderPasteImageSupport.PasteDelivery
        let generation: Int
    }

    /// The event tap only queues the work. Pasteboard decoding, Finder IPC and
    /// disk writes stay off the main run loop; non-image content is handed
    /// back to Finder as the same standard paste shortcut.
    private func pasteImageAsync(finder: NSRunningApplication, expectedChangeCount: Int) {
        imagePasteInProgress = true
        let generation = tapLifecycleLock.withLock { fallbackGeneration }
        let fallback = NormalPaste(finder: finder,
                                   delivery: .init(changeCount: expectedChangeCount),
                                   generation: generation)
        GeneralPasteboardAccess.shared.async { [weak self] in
            let pasteboard = NSPasteboard.general
            let content = FinderPasteImageSupport.read(
                expectedChangeCount: expectedChangeCount,
                changeCount: { pasteboard.changeCount },
                types: { (pasteboard.types ?? []).map(\.rawValue) },
                data: { pasteboard.data(forType: NSPasteboard.PasteboardType($0)) })
            guard let content else {
                DispatchQueue.main.async { self?.finishImagePaste() }
                return
            }
            guard case let .image(identifier, bytes) = content else {
                DispatchQueue.main.async { self?.postNormalPaste(fallback) }
                return
            }
            guard let source = bytes,
                  source.count <= Self.maxRawImageBytes,
                  let bitmap = NSBitmapImageRep(data: source),
                  let png = identifier == NSPasteboard.PasteboardType.png.rawValue
                    ? source
                    : bitmap.representation(using: .png, properties: [:]),
                  png.count <= Self.maxRawImageBytes
            else {
                DispatchQueue.main.async { self?.finishImagePaste(failed: true) }
                return
            }

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let path = FinderBridge.insertionLocationPath() else {
                    DispatchQueue.main.async { self?.finishImagePaste(failed: true) }
                    return
                }
                let directory = URL(fileURLWithPath: path, isDirectory: true)
                let name = FinderPasteImageSupport.fileName(for: Date())
                let destination = Self.uniqueDestination(for: name, in: directory,
                                                         fm: FileManager.default)
                do {
                    try png.write(to: destination, options: .atomic)
                    DispatchQueue.main.async { self?.finishImagePaste() }
                } catch {
                    DispatchQueue.main.async { self?.finishImagePaste(failed: true) }
                }
            }
        }
    }

    private func finishImagePaste(failed: Bool = false) {
        imagePasteInProgress = false
        if failed { NSSound.beep() }
    }

    private func postNormalPaste(_ request: NormalPaste) {
        finishImagePaste()
        let pid = request.finder.processIdentifier
        guard pid > 0, pasteImageAsFileEnabled, request.delivery.isPending,
              NSWorkspace.shared.frontmostApplication == request.finder,
              let source = CGEventSource(stateID: .hidSystemState) else { return }
        source.userData = Self.syntheticPasteMarker
        request.delivery.watchLayout()
        // The key that is ⌘V on this layout: on Dvorak the QWERTY V key is ⌘K.
        let paste = CGKeyCode(FinderCutPasteKeySupport.keyCode(for: .paste))
        guard let keyDown = CGEvent(keyboardEventSource: source,
                                    virtualKey: paste, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source,
                                  virtualKey: paste, keyDown: false)
        else { return }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        // Resolve the target and session before the last pasteboard read.
        // Only local cancellation flags and the clock follow that read.
        GeneralPasteboardAccess.shared.async { [weak self] in
            guard let self, request.delivery.isPending,
                  request.finder.isActive, !request.finder.isTerminated,
                  let session = CGSessionCopyCurrentDictionary() as? [String: Any],
                  SessionActivitySupport.isOnConsole(session),
                  !KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: session),
                  FinderCutPasteKeySupport.keyCode(for: .paste) == Int64(paste),
                  request.delivery.accepts(changeCount: NSPasteboard.general.changeCount),
                  SessionActivity.shared.isActive,
                  self.tapLifecycleLock.withLock({
                      self.tap != nil && !self.shouldStopTapThread && self.fallbackGeneration == request.generation
                  }) else { return }
            // Keep the pair together even if main stalls or another paste follows.
            keyDown.postToPid(pid)
            keyUp.postToPid(pid)
        }
    }

    /// When Finder is outside the user's grant, leave the original shortcut
    /// alone rather than interpreting a failed focus check as a file selection.
    private func shouldPassThroughShortcut() -> Bool {
        let system = AXUIElementCreateSystemWide()
        do {
            guard let focused = try AccessibilityRead.attribute(system, "AXFocusedUIElement"),
                  CFGetTypeID(focused) == AXUIElementGetTypeID(),
                  let role = try AccessibilityRead.attribute(focused as! AXUIElement, "AXRole") as? String
            else { return false }
            return ["AXTextField", "AXTextArea", "AXComboBox", "AXSecureTextField"].contains(role)
        } catch {
            return true
        }
    }

    // MARK: - Cut

    private func cutAsync() {
        operationGeneration += 1
        let generation = operationGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let urls = FinderBridge.selectionURLs()
            DispatchQueue.main.async {
                guard let self, generation == self.operationGeneration else { return }
                self.applyCut(urls)
            }
        }
    }

    private func applyCut(_ urls: [URL]) {
        guard !urls.isEmpty else { clearMarks(); return }
        moveInProgress = false
        moveProgress = nil
        marked = urls.map { MarkedItem(url: $0, icon: NSWorkspace.shared.icon(forFile: $0.path)) }
        // Also place the files on the pasteboard so a normal ⌘V elsewhere still
        // works as a copy, and so the move guard has a change count to anchor to.
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        markedChangeCount = pb.changeCount
        lastResult = nil
        refreshPanel()
    }

    // MARK: - Paste (move)

    private func pasteAsync() {
        guard !moveInProgress else { return }
        moveInProgress = true
        operationGeneration += 1
        let generation = operationGeneration
        let urls = marked.map(\.url)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let destPath = FinderBridge.insertionLocationPath() else {
                DispatchQueue.main.async {
                    self?.finishPaste(generation: generation, moved: 0, failed: urls.count,
                                      stillCut: [])
                }
                return
            }
            let dir = URL(fileURLWithPath: destPath, isDirectory: true)
            let fm = FileManager.default
            let plan = Self.progressPlan(urls: urls, dir: dir)
            var moved = 0, failed = 0
            var refused: [URL] = []
            var finishedBytes: Int64 = 0
            for (index, src) in urls.enumerated() {
                if plan.showsProgress {
                    self?.publishProgress(generation: generation,
                                          completed: index, total: urls.count,
                                          name: src.lastPathComponent,
                                          fraction: CutPasteProgressSupport.fraction(
                                              finishedBytes: finishedBytes,
                                              currentBytes: 0,
                                              totalBytes: plan.totalBytes))
                }
                var poller: DispatchSourceTimer?
                let outcome = Self.move(src, into: dir, fm: fm) { dest in
                    guard plan.showsProgress, plan.totalBytes > 0 else { return }
                    poller = self?.makeBytePoller(destination: dest,
                                                  generation: generation,
                                                  completed: index, total: urls.count,
                                                  name: src.lastPathComponent,
                                                  finishedBytes: finishedBytes,
                                                  totalBytes: plan.totalBytes)
                }
                poller?.cancel()
                finishedBytes += plan.sizes[index] ?? 0
                switch outcome {
                case .moved: moved += 1
                case .failed: failed += 1
                case .needsPrivileges:
                    refused.append(src)
                }
            }
            var stillCut: [URL] = []
            if !refused.isEmpty {
                let canceled = FinderBridge.move(refused, into: dir).canceled
                let result = CutPastePrivilegeSupport.reconcile(
                    refused, into: dir, canceled: canceled, fm: fm)
                moved += result.moved
                failed += result.failed
                stillCut = result.stillCut
            }
            DispatchQueue.main.async {
                self?.finishPaste(generation: generation, moved: moved, failed: failed,
                                  stillCut: stillCut)
            }
        }
    }

    /// Sizes up a batch before moving it. Progress only shows when at least
    /// one item leaves its volume — everything else is a rename and finishes
    /// before a bar could even appear. Byte totals only count regular files;
    /// a directory in the batch makes the total unknowable cheaply, so the
    /// bar falls back to indeterminate while the item counter keeps moving.
    private static func progressPlan(urls: [URL],
                                     dir: URL) -> (showsProgress: Bool, totalBytes: Int64, sizes: [Int64?]) {
        let destVolume = volumeIdentity(of: dir)
        var anyCross = false
        var allRegular = true
        var sizes: [Int64?] = []
        var total: Int64 = 0
        for src in urls {
            if CutPasteProgressSupport.isCrossVolume(source: volumeIdentity(of: src),
                                                     destination: destVolume) {
                anyCross = true
            }
            let values = try? src.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true, let size = values?.fileSize {
                sizes.append(Int64(size))
                total += Int64(size)
            } else {
                sizes.append(nil)
                allRegular = false
            }
        }
        return (anyCross, allRegular ? total : 0, sizes)
    }

    private static func volumeIdentity(of url: URL) -> NSObject? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }

    /// Samples the growing destination file while `FileManager` copies it, so
    /// the bar advances within a single large file. Reading the size is one
    /// stat call and can never disturb the move itself.
    private func makeBytePoller(destination: URL,
                                generation: Int,
                                completed: Int, total: Int,
                                name: String,
                                finishedBytes: Int64,
                                totalBytes: Int64) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + CutPasteProgressSupport.pollInterval,
                       repeating: CutPasteProgressSupport.pollInterval)
        timer.setEventHandler { [weak self] in
            let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path)
            let current = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            self?.publishProgress(generation: generation,
                                  completed: completed, total: total,
                                  name: name,
                                  fraction: CutPasteProgressSupport.fraction(
                                      finishedBytes: finishedBytes,
                                      currentBytes: current,
                                      totalBytes: totalBytes))
        }
        timer.resume()
        return timer
    }

    private func publishProgress(generation: Int,
                                 completed: Int, total: Int,
                                 name: String,
                                 fraction: Double?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == self.operationGeneration, self.moveInProgress else { return }
            self.moveProgress = MoveProgress(completed: completed, total: total,
                                             currentName: name, fraction: fraction)
            self.refreshPanel()
        }
    }

    private func finishPaste(generation: Int, moved: Int, failed: Int, stillCut: [URL]) {
        guard generation == operationGeneration else { return }
        // Invalidate the generation so a progress publish still in flight from
        // a just-cancelled poller can't revive the moving state after this.
        operationGeneration += 1
        moveInProgress = false
        moveProgress = nil
        marked = stillCut.isEmpty ? [] : marked.filter { stillCut.contains($0.url) }
        if marked.isEmpty {
            markedChangeCount = 0
        }
        guard moved > 0 || failed > 0 else {
            refreshPanel()
            return
        }
        lastResult = MoveResult(moved: moved, failed: failed)
        refreshPanel()
        scheduleResultDismiss()
    }

    private enum MoveOutcome {
        case moved
        case failed
        case needsPrivileges
    }

    /// `willCopy` fires with the final destination just before the actual
    /// move, and only when one happens (not for no-op moves into the same
    /// folder), so the caller can watch the destination grow.
    private static func move(_ src: URL, into dir: URL, fm: FileManager,
                             willCopy: (URL) -> Void = { _ in }) -> MoveOutcome {
        // A no-op move (already in the destination) counts as success.
        if src.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path {
            return .moved
        }
        guard fm.fileExists(atPath: src.path) else { return .failed }
        let dest = uniqueDestination(for: src.lastPathComponent, in: dir, fm: fm)
        willCopy(dest)
        do {
            try fm.moveItem(at: src, to: dest)
            return .moved
        } catch {
            return CutPastePrivilegeSupport.needsPrivileges(error) ? .needsPrivileges : .failed
        }
    }

    /// Appends " 2", " 3"… before the extension when a name already exists,
    /// matching how Finder de-duplicates.
    private static func uniqueDestination(for name: String, in dir: URL, fm: FileManager) -> URL {
        var candidate = dir.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        repeat {
            let next = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = dir.appendingPathComponent(next)
            n += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    // MARK: - Marks / panel

    func clearMarks() {
        guard !marked.isEmpty || lastResult != nil else { return }
        resetCutState(clearOwnedPasteboard: false)
    }

    func cancelPendingCut() {
        guard !marked.isEmpty || lastResult != nil else { return }
        resetCutState(clearOwnedPasteboard: true)
    }

    private func resetCutState(clearOwnedPasteboard: Bool) {
        resultDismiss?.cancel()
        resultDismiss = nil
        let shouldClearPasteboard = clearOwnedPasteboard
            && !marked.isEmpty
            && NSPasteboard.general.changeCount == markedChangeCount
        operationGeneration += 1
        moveInProgress = false
        moveProgress = nil
        marked = []
        markedChangeCount = 0
        lastResult = nil
        if shouldClearPasteboard {
            NSPasteboard.general.clearContents()
        }
        refreshPanel()
    }

    private func scheduleResultDismiss() {
        resultDismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.lastResult = nil
            self?.refreshPanel()
        }
        resultDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func refreshPanel() {
        guard showHUD else {
            panel?.orderOut(nil)
            return
        }
        if marked.isEmpty, lastResult == nil, moveProgress == nil {
            panel?.orderOut(nil)
        } else if !isFinderFrontmost && lastResult == nil && moveProgress == nil {
            panel?.orderOut(nil)
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard showHUD else {
            panel?.orderOut(nil)
            return
        }
        guard isFinderFrontmost || lastResult != nil || moveProgress != nil else {
            panel?.orderOut(nil)
            return
        }
        let panel = ensurePanel()
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        if !panel.isVisible {
            // Opening: the default spot on the screen with the pointer, moved
            // by wherever the person dragged the card before.
            let visible = NSScreen.pointerVisibleFrame
            let origin = CutPastePanelSupport.origin(size: size, in: visible,
                                                     offset: panelPositionOffset)
            setPanelFrame(panel, NSRect(origin: origin, size: size))
        } else if panel.frame.size != size {
            // Same card, grown or shrunk under the top-center the person left
            // it at. Progress ticks keep the same size and never move it.
            let visible = panel.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
            let topCenter = CGPoint(x: panel.frame.midX, y: panel.frame.maxY)
            let origin = CutPastePanelSupport.clampedOrigin(topCenter: topCenter, size: size,
                                                            in: visible)
            setPanelFrame(panel, NSRect(origin: origin, size: size))
        }
        panel.orderFrontRegardless()
    }

    /// Programmatic placement and content-driven resizing are not the person
    /// dragging the card, so they must not be saved back as a new position.
    /// Recorded before the frame changes so the move notice it posts, whether
    /// delivered during `setFrame` or later, still sees the frame as ours.
    private func setPanelFrame(_ panel: NSPanel, _ frame: NSRect) {
        lastProgrammaticFrame = frame
        panel.setFrame(frame, display: true)
    }

    private var panelPositionOffset: CGSize {
        CutPastePanelSupport.decodeOffset(
            UserDefaults.standard.string(forKey: DefaultsKey.finderCutPasteHUDPositionOffset) ?? "")
    }

    /// The window moved. Only a move away from the frame we placed, made with
    /// the pointer button down, is the person dragging the card; placement and
    /// content-driven resizing post the same notice without either. Save once
    /// the drag has settled, the way the Command Bar remembers where it was
    /// dragged.
    private func panelDidMove() {
        guard let panel, panel.frame != lastProgrammaticFrame,
              NSEvent.pressedMouseButtons & 1 != 0 else { return }
        savePanelPositionWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveDraggedPanelPosition() }
        savePanelPositionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func saveDraggedPanelPosition() {
        guard let panel else { return }
        // A notice that lands on the frame we placed ourselves is layout, not
        // a drag, and must never be stored as a chosen position.
        guard panel.frame != lastProgrammaticFrame else { return }
        let visible = panel.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
        let size = panel.frame.size
        // Clamp first so a card dragged past an edge settles back inside it
        // instead of storing an offset that can never be seen.
        let wanted = CutPastePanelSupport.offset(origin: panel.frame.origin, size: size,
                                                 in: visible)
        let origin = CutPastePanelSupport.origin(size: size, in: visible, offset: wanted)
        if panel.frame.origin != origin { setPanelFrame(panel, NSRect(origin: origin, size: size)) }
        lastProgrammaticFrame = panel.frame
        let offset = CutPastePanelSupport.offset(origin: panel.frame.origin, size: size, in: visible)
        let encoded = CutPastePanelSupport.encodeOffset(offset)
        if encoded.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.finderCutPasteHUDPositionOffset)
        } else {
            UserDefaults.standard.set(encoded, forKey: DefaultsKey.finderCutPasteHUDPositionOffset)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // The card is a small floating HUD that can cover Finder's controls, so
        // the person can drag it out of the way. AppKit's own window drag keeps
        // the non-activating panel from taking focus away from Finder; the
        // transparent handle in CutFeedbackView accepts the first click.
        panel.isMovableByWindowBackground = true
        let host = NSHostingController(rootView: CutFeedbackView().environmentObject(self))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        panelMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.panelDidMove()
        }
        return panel
    }
}

/// Reads the current Finder selection and the folder a paste would land in,
/// sending the Apple Events IN-PROCESS (see `AppleScriptRunner`) so the Finder
/// Automation consent is attributed to this app — stable across updates and
/// re-requested if it was lost — which is why the cut HUD had stopped appearing
/// for some users. Same Finder Automation permission as before; nothing new.
/// Callers run this off the main thread so a slow Finder never blocks the UI or
/// the event taps.
enum FinderBridge {
    private static let finderBundleID = "com.apple.finder"

    static func selectionURLs(requestPermission: Bool = true) -> [URL] {
        let allowed = requestPermission
            ? AppleScriptRunner.consentToAutomate(bundleID: finderBundleID)
            : Permissions.automationStatus(for: .finder) == .granted
        guard allowed else { return [] }
        let script = """
        tell application "Finder"
            set out to ""
            repeat with f in (get selection)
                set out to out & (POSIX path of (f as alias)) & linefeed
            end repeat
            return out
        end tell
        """
        let result = AppleScriptRunner.run(script)
        guard result.ok else { return [] }
        return result.output.split(whereSeparator: \.isNewline)
            .map { URL(fileURLWithPath: String($0)) }
    }

    static func move(_ urls: [URL], into dir: URL) -> (ok: Bool, canceled: Bool) {
        guard AppleScriptRunner.consentToAutomate(bundleID: finderBundleID) else {
            return (false, false)
        }
        let targets = urls
            .map { "set end of targets to (POSIX file \(AppleScriptRunner.literal($0.path)) as alias)" }
            .joined(separator: "\n")
        let script = """
        with timeout of 600 seconds
            tell application "Finder"
                set targets to {}
                \(targets)
                move targets to folder (POSIX file \(AppleScriptRunner.literal(dir.path)) as alias) without replacing
            end tell
        end timeout
        """
        let result = AppleScriptRunner.runDetailed(script)
        return (result.ok, result.errorNumber == -128)
    }

    static func insertionLocationPath(requestPermission: Bool = true) -> String? {
        let allowed = requestPermission
            ? AppleScriptRunner.consentToAutomate(bundleID: finderBundleID)
            : Permissions.automationStatus(for: .finder) == .granted
        guard allowed else { return nil }
        let script = """
        tell application "Finder"
            return POSIX path of (insertion location as alias)
        end tell
        """
        // A folder suggestion is optional and must not hold the chooser up
        // for AppleScript's default two-minute timeout when Finder is busy.
        let result = AppleScriptRunner.run(requestPermission ? script : "with timeout of 1 second\n\(script)\nend timeout")
        guard result.ok else { return nil }
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }
}
