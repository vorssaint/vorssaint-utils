// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

final class FinderFolderDropService {
    static let shared = FinderFolderDropService()

    private struct Column {
        let id = UUID()
        let directory: URL
        let anchorY: CGFloat
        var folders: [URL] = []
        var message: String?
    }

    private struct Drag {
        let changeCount: Int
        let sources: [URL]
    }

    private let hotkey = QuickToolHotkey(id: 82)
    private var drag: Drag?
    private var localMonitor: Any?
    private var monitor: Any?
    private var timer: Timer?
    private var baseline = NSPasteboard(name: .drag).changeCount
    private var session = UUID()
    private var sources: [URL] { drag?.sources ?? [] }
    private var columns: [Column] = []
    private var panels: [NSPanel] = []
    private var destinations = Set<URL>()
    private var releaseTime: Date?
    private var discoveryPoint: CGPoint?
    private var discoveryStarted = false
    private var anchor = CGPoint.zero
    private var hovered: URL?
    private var hoverSince = Date.distantPast
    private var lastInside = Date()
    private let loader = OperationQueue()

    private init() {
        hotkey.onPress = { [weak self] in self?.showDraggedFolder() }
        loader.maxConcurrentOperationCount = 1
        loader.qualityOfService = .userInitiated
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    private var enabled: Bool {
        AppFeature.finderFolderDrop.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.finderFolderDropEnabled)
            && AXIsProcessTrusted() && SessionActivity.shared.isActive
    }

    func syncWithPreferences() {
        if !ShortcutCapture.isCapturing, let shortcut = GlobalShortcutRole.finderFolderDrop.assignedShortcut() {
            _ = hotkey.sync(enabled: enabled, shortcut: shortcut, storageKey: DefaultsKey.finderFolderDropShortcut)
        } else {
            hotkey.unregister()
        }
        guard enabled else {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            localMonitor = nil
            finish()
            return
        }
        guard monitor == nil else { return }
        baseline = NSPasteboard(name: .drag).changeCount
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown, event.keyCode == 53, self.drag != nil {
                self.finish()
                return nil
            }
            if event.type == .leftMouseDown, !self.panels.contains(where: { $0 === event.window }) {
                self.finish()
            }
            return event
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            guard let self else { return }
            if event.type == .leftMouseDown {
                self.finish()
                self.baseline = NSPasteboard(name: .drag).changeCount
            } else if event.type == .keyDown, event.keyCode == 53 {
                self.finish()
            } else if event.type == .leftMouseDragged, self.timer == nil {
                _ = self.captureDrag()
            }
        }
    }

    func showDraggedFolder() {
        guard enabled, !ShortcutCapture.isCapturing, captureDrag() else { return }
        let point = NSEvent.mouseLocation
        guard !panels.contains(where: { $0.frame.contains(point) }) else { return }
        session = UUID()
        loader.cancelAllOperations()
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        columns.removeAll()
        destinations.removeAll()
        hovered = nil
        discoveryPoint = point
        discoveryStarted = true
        openFolder(at: point)
    }

    private func captureDrag() -> Bool {
        let pasteboard = NSPasteboard(name: .drag)
        guard CGEventSource.buttonState(.combinedSessionState, button: .left) else { return false }
        if let drag { return drag.changeCount == pasteboard.changeCount }
        guard pasteboard.changeCount != baseline,
              let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        drag = Drag(changeCount: pasteboard.changeCount, sources: Array(Set(urls)))
        startTimer()
        return true
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finish() {
        session = UUID()
        loader.cancelAllOperations()
        timer?.invalidate()
        timer = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        columns.removeAll()
        drag = nil
        destinations.removeAll()
        releaseTime = nil
        discoveryPoint = nil
        discoveryStarted = false
        hovered = nil
        baseline = NSPasteboard(name: .drag).changeCount
    }

    private func tick() {
        guard enabled else { finish(); return }
        guard let drag, drag.changeCount == NSPasteboard(name: .drag).changeCount else { finish(); return }
        if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
            if releaseTime == nil { releaseTime = Date() }
            if Date().timeIntervalSince(releaseTime!) > 0.2 { finish() }
            return
        }
        releaseTime = nil
        let point = NSEvent.mouseLocation
        if panels.contains(where: { $0.frame.contains(point) }) {
            lastInside = Date()
            return
        }
        if !panels.isEmpty {
            if Date().timeIntervalSince(lastInside) > 0.7 {
                panels.forEach { $0.orderOut(nil) }
                panels.removeAll()
                columns.removeAll()
                hovered = nil
                session = UUID()
                loader.cancelAllOperations()
            }
            return
        }
        if discoveryPoint.map({ hypot($0.x - point.x, $0.y - point.y) > 4 }) ?? true {
            discoveryPoint = point
            discoveryStarted = false
            hoverSince = Date()
        }
        guard !discoveryStarted, Date().timeIntervalSince(hoverSince) >= 0.16 else { return }
        discoveryStarted = true
        openFolder(at: point)
    }

    private func openFolder(at point: CGPoint) {
        guard let drag else { return }
        let identity = session
        let screenTop = NSScreen.screens.first?.frame.maxY ?? 0
        let receivingWindow = WindowServerSupport.receivingWindow(at: CGPoint(x: point.x, y: screenTop - point.y))
        loader.addOperation { [weak self] in
            guard let self, let url = self.finderFolder(at: point, screenTop: screenTop, receivingWindow: receivingWindow),
                  FinderFolderDropSupport.canNavigate(url, sources: drag.sources),
                  let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
                  info.isDirectory == true, info.isPackage != true, info.isSymbolicLink != true else { return }
            DispatchQueue.main.async {
                let current = NSEvent.mouseLocation
                guard self.enabled, self.session == identity,
                      self.drag?.changeCount == drag.changeCount,
                      NSPasteboard(name: .drag).changeCount == drag.changeCount,
                      hypot(current.x - point.x, current.y - point.y) <= 4,
                      CGEventSource.buttonState(.combinedSessionState, button: .left),
                      WindowServerSupport.receivingWindow(at: CGPoint(x: current.x, y: screenTop - current.y)) == receivingWindow else { return }
                self.anchor = point
                self.lastInside = Date()
                self.append(url)
            }
        }
    }

    private func finderFolder(at point: CGPoint, screenTop: CGFloat, receivingWindow: CGWindowID?) -> URL? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        let quartz = CGPoint(x: point.x, y: screenTop - point.y)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(quartz.x), Float(quartz.y), &hit) == .success,
              var element = hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder" else { return nil }
        var iconName: String?
        var icon: AXUIElement?
        for _ in 0..<3 {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success,
               let url = value as? URL, url.isFileURL { return url.standardizedFileURL }
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            if role as? String == kAXImageRole {
                icon = element
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
                iconName = title as? String
                if iconName == nil {
                    AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &title)
                    iconName = title as? String
                }
            }
            if role as? String == kAXCellRole {
                var children: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
                for child in (children as? [AXUIElement] ?? []).prefix(8) {
                    var childURL: CFTypeRef?
                    if AXUIElementCopyAttributeValue(child, kAXURLAttribute as CFString, &childURL) == .success,
                       let url = childURL as? URL, url.isFileURL { return url.standardizedFileURL }
                }
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        guard let iconName, let icon, let receivingWindow,
              Permissions.automationStatus(for: .finder) == .granted else { return nil }
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let desktop = FocusFollowsMouseSupport.desktopWindow(in: windows, at: quartz, ownerPID: pid) == receivingWindow
        let container: String
        let match: String
        var documentWindow: AXUIElement?
        var documentURL: String?
        if desktop {
            container = "desktop"
            match = """
            repeat with candidate in matches
                set r to bounds of candidate
                if \(Int(quartz.x)) >= item 1 of r and \(Int(quartz.x)) <= item 3 of r and \(Int(quartz.y)) >= item 2 of r and \(Int(quartz.y)) <= item 4 of r then
                    return URL of candidate
                end if
            end repeat
            """
        } else {
            // Only a content icon may use the window's document as its container.
            // Sidebar and toolbar images must never resolve by name alone.
            var ancestor = icon
            var contentIcon = false
            var contentScrollArea = false
            for _ in 0..<8 {
                var parentValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(ancestor, kAXParentAttribute as CFString, &parentValue) == .success,
                      let parentValue, CFGetTypeID(parentValue) == AXUIElementGetTypeID() else { break }
                ancestor = parentValue as! AXUIElement
                var role: CFTypeRef?
                var identifier: CFTypeRef?
                AXUIElementCopyAttributeValue(ancestor, kAXRoleAttribute as CFString, &role)
                AXUIElementCopyAttributeValue(ancestor, kAXIdentifierAttribute as CFString, &identifier)
                if [kAXToolbarRole, kAXOutlineRole].contains(role as? String ?? "") { return nil }
                if identifier as? String == "IconView" { contentIcon = true }
                if role as? String == kAXScrollAreaRole {
                    contentScrollArea = contentIcon
                    break
                }
            }
            guard contentScrollArea else { return nil }
            var windowValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(icon, kAXWindowAttribute as CFString, &windowValue) == .success,
                  let windowValue, CFGetTypeID(windowValue) == AXUIElementGetTypeID() else { return nil }
            let window = windowValue as! AXUIElement
            guard AXWindowResolver.windowID(for: window) == receivingWindow else { return nil }
            var document: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXDocumentAttribute as CFString, &document)
            guard let value = document as? String, let url = URL(string: value), url.isFileURL else { return nil }
            documentWindow = window
            documentURL = value
            container = "(POSIX file \(AppleScriptRunner.literal(url.path)) as alias)"
            match = "if (count of matches) is 1 then return URL of item 1 of matches"
        }
        let script = """
        with timeout of 1 second
            tell application "Finder"
                set matches to every folder of \(container) whose displayed name is \(AppleScriptRunner.literal(iconName))
                \(match)
            end tell
        end timeout
        """
        let result = AppleScriptRunner.run(script)
        if let documentWindow {
            var currentDocument: CFTypeRef?
            AXUIElementCopyAttributeValue(documentWindow, kAXDocumentAttribute as CFString, &currentDocument)
            guard currentDocument as? String == documentURL else { return nil }
        }
        if result.ok, let url = URL(string: result.output.trimmingCharacters(in: .whitespacesAndNewlines)), url.isFileURL {
            return url.standardizedFileURL
        }

        return nil
    }

    private func append(_ directory: URL) {
        guard !columns.contains(where: { $0.directory == directory }) else { return }
        let column = Column(directory: directory, anchorY: NSEvent.mouseLocation.y, message: "…")
        columns.append(column)
        hovered = nil
        render()
        let identity = session
        let sources = sources
        loader.cancelAllOperations()
        loader.addOperation { [weak self] in
            let result = Result { () throws -> ([URL], Set<URL>) in
                let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
                guard info.isDirectory == true, info.isPackage != true, info.isSymbolicLink != true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                let folders = try FinderFolderDropSupport.folders(in: directory, excluding: sources)
                let destinations = Set((folders + [directory]).filter {
                    FinderFolderDropSupport.accepts($0, sources: sources)
                })
                return (folders, destinations)
            }
            DispatchQueue.main.async {
                guard let self, self.enabled, self.session == identity,
                      let index = self.columns.firstIndex(where: { $0.id == column.id }) else { return }
                switch result {
                case .success(let (folders, destinations)):
                    self.destinations.formUnion(destinations)
                    self.columns[index].folders = folders
                    self.columns[index].message = folders.isEmpty ? self.strings.empty : nil
                case .failure:
                    self.columns[index].message = self.strings.unavailable
                }
                self.render()
            }
        }
    }

    private var strings: FinderFolderDropStrings { FeatureStrings.finderFolderDrop(L10n.shared.language) }

    private func render() {
        let point = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let frames = FinderFolderDropSupport.frames(count: columns.count, anchor: anchor, screen: screen, rowCounts: columns.map { $0.folders.count }, anchorYs: columns.map { $0.anchorY })
        let offsets = Dictionary(uniqueKeysWithValues: panels.compactMap { panel -> (String, CGPoint)? in
            guard let view = panel.contentView as? FinderFolderDropView else { return nil }
            return (panel.title, view.scrollOffset)
        })
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        for (slot, frame) in frames.enumerated() {
            let index = columns.count - frames.count + slot
            let column = columns[index]
            let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = column.directory.path
            panel.level = .popUpMenu
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = FinderFolderDropView(frame: CGRect(origin: .zero, size: frame.size),
                directory: column.directory, folders: column.folders, message: column.message,
                canGoBack: index > 0)
            view.operation = { [weak self] info, destination in self?.operation(info, destination: destination) ?? [] }
            view.hover = { [weak self] url, back in self?.hover(url, back: back, column: index) }
            view.drop = { [weak self] info, url in self?.drop(info, into: url) ?? false }
            panel.contentView = view
            if let offset = offsets[column.directory.path] { view.scrollOffset = offset }
            panels.append(panel)
            panel.orderFrontRegardless()
        }
    }

    private func hover(_ url: URL?, back: Bool, column index: Int) {
        lastInside = Date()
        guard let url else { hovered = nil; return }
        if hovered != url { hovered = url; hoverSince = Date() }
        guard Date().timeIntervalSince(hoverSince) >= 0.3, columns.indices.contains(index) else { return }
        if back, index > 0 {
            columns.removeSubrange(FinderFolderDropSupport.parentCount(of: index)...)
            hovered = nil
            render()
        } else if url != columns[index].directory {
            if columns.count > index + 1, columns[index + 1].directory == url { return }
            columns.removeSubrange((index + 1)...)
            append(url)
        }
    }

    private func operation(_ info: NSDraggingInfo, destination: URL) -> NSDragOperation {
        guard enabled, let drag, info.draggingPasteboard.changeCount == drag.changeCount, !sources.isEmpty,
              let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL],
              Set(urls) == Set(sources),
              destinations.contains(destination) else { return [] }
        return FinderFolderDropSupport.operation(mask: info.draggingSourceOperationMask,
            copyRequested: NSEvent.modifierFlags.contains(.option))
    }

    private func drop(_ info: NSDraggingInfo, into directory: URL) -> Bool {
        let operation = operation(info, destination: directory)
        guard !operation.isEmpty else { return false }
        let urls = sources
        finish()
        DispatchQueue.global(qos: .userInitiated).async {
            let valid = FinderFolderDropSupport.accepts(directory, sources: urls)
                && (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let result = valid ? FinderBridge.transfer(urls, into: directory, copy: operation == .copy) : (ok: false, canceled: false)
            if !result.ok && !result.canceled {
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = self.strings.unavailable
                    alert.informativeText = directory.path
                    alert.runModal()
                }
            }
        }
        return true
    }
}
