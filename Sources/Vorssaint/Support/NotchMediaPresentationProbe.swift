// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

#if VORSSAINT_DEVELOPMENT
import AppKit
import SwiftUI
import QuartzCore

/// Runs the real media view and window compositor in an invisible, isolated
/// fixture. Cocoa actions stay within its controls; no system input is posted.
enum NotchMediaPresentationProbe {
    private final class Model: ObservableObject {
        let geometry: NotchGeometry
        let defaults: UserDefaults
        let media = MediaService(replacesExistingOutputs: false)
        let workspace = MediaWorkspaceSelection()
        let shortcuts = NotchQuickAccessConfiguration.initial
        @Published var height: CGFloat?
        weak var host: NotchWindowHost?
        var trace: [String] = []
        var backingTooSmall = false

        init(geometry: NotchGeometry, defaults: UserDefaults) {
            self.geometry = geometry
            self.defaults = defaults
        }

        var size: CGSize { geometry.expandedSize(module: .files, fileMediaHeight: height) }

        func measured(_ value: CGFloat) {
            guard value.isFinite, value > 0, height != ceil(value) else { return }
            height = ceil(value)
            trace.append("measure:\(Int(value))")
            host?.present(size: size, geometry: geometry, animated: true, quickAccess: shortcuts)
            if let host {
                trace.append("canvas:\(Int(host.contentCanvasSize.height))/\(Int(size.height))")
                if host.contentCanvasSize.height + 0.5 < size.height { backingTooSmall = true }
            }
        }

        func willChange() {
            trace.append("tool")
            host?.present(size: size, geometry: geometry, animated: true, transitionContent: .replace, quickAccess: shortcuts)
        }

        func syncPreferences() {
            trace.append("preferences")
            host?.present(size: size, geometry: geometry, animated: false, quickAccess: shortcuts)
        }
    }

    private struct Content: View {
        @ObservedObject var model: Model

        var body: some View {
            // The page below the island's top row, which names it no more.
            MediaWorkspaceView(compact: true, media: model.media, initialTool: .videoCompressor,
                               workspace: model.workspace,
                               onContentHeightChange: model.measured, onToolChange: model.willChange)
            .padding(.horizontal, NotchLayout.horizontalInset)
            .padding(.top, model.geometry.pageTopInset)
            .padding(.bottom, NotchLayout.bottomInset)
            .frame(width: model.size.width, height: model.size.height, alignment: .top)
            .background(.black).foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
            .environment(\.notchPresentation, true)
            .defaultAppStorage(model.defaults)
        }
    }

    private static func picker(in view: NSView) -> NSSegmentedControl? {
        if let picker = view as? NSSegmentedControl, picker.segmentCount == 4 { return picker }
        return view.subviews.lazy.compactMap { picker(in: $0) }.first
    }

    /// SwiftUI exposes its button actions through in-process accessibility nodes.
    private static func button(_ title: String, in element: AnyObject) -> AnyObject? {
        if element.accessibilityRole?() == .button, element.accessibilityLabel?() == title { return element }
        for child in element.accessibilityChildren?() ?? [] {
            if let button = button(title, in: child as AnyObject) { return button }
        }
        return nil
    }

    private static func checkWorkspaceActions(jpeg: Data, defaults: UserDefaults) throws -> [String] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Enough work to interact with the other window during a real export.
        let images = try (0..<32).map { index in
            let file = directory.appendingPathComponent("image-\(index).jpg")
            try jpeg.write(to: file)
            return file
        }
        let owner = MediaWorkspaceSelection()
        let other = MediaWorkspaceSelection()
        let service = MediaService(replacesExistingOutputs: false)
        let inputs = Array(images.dropLast())
        let strings = L10n.shared.s
        func window(_ workspace: MediaWorkspaceSelection, _ tool: MediaTool, _ inputs: [URL]) -> NSWindow {
            let content = MediaWorkspaceView(compact: false, media: service, initialInputs: inputs,
                                             initialTool: tool, workspace: workspace)
                .defaultAppStorage(defaults)
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.setContentSize(CGSize(width: 640, height: 680))
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            return window
        }
        func settle(_ condition: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(10)
            while !condition(), Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            return condition()
        }
        func select(_ tool: MediaTool, in window: NSWindow) -> Bool {
            guard let view = window.contentView, let segmented = picker(in: view),
                  let index = MediaTool.allCases.firstIndex(of: tool) else { return false }
            segmented.selectedSegment = index
            return segmented.sendAction(segmented.action, to: segmented.target)
        }
        // Request only this process's accessibility tree. No desktop input or
        // Accessibility permission is needed to invoke the hosted SwiftUI actions.
        let attribute = "AXEnhancedUserInterface"
        let getter = NSSelectorFromString("accessibilityAttributeValue:")
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        let previous = NSApp.perform(getter, with: attribute)?.takeUnretainedValue() as? NSNumber ?? false
        NSApp.perform(setter, with: true, with: attribute)
        defer { NSApp.perform(setter, with: previous, with: attribute) }
        let exporting = window(owner, .imageCompressor, inputs)
        let editing = window(other, .textExtractor, [images.last!])
        defer { exporting.close(); editing.close() }
        guard let exportView = exporting.contentView, let editView = editing.contentView,
              settle({ owner.inputURLs == inputs && other.inputURLs == [images.last!] }),
              let start = button(strings.mediaStartImage, in: exportView),
              start.accessibilityPerformPress?() == true else { return ["could not press Start on the image batch"] }
        var failures: [String] = []
        guard settle({ if case .running = owner.state { return true }; return false }) else {
            return ["the image batch never entered its running state"]
        }
        if !select(.imageCompressor, in: editing) || other.tool != .imageCompressor || other.inputURLs != [images.last!] {
            failures.append("switching tools during another panel's export lost the second panel's accepted image")
        }
        if other.state != .idle { failures.append("the second panel showed the first panel's job") }
        guard settle({ if case .completed = owner.state { return true }; return false }),
              case let .completed(result) = owner.state else {
            return failures + ["switching the other panel's tool interrupted the image batch: \(owner.state)"]
        }
        if result.imageBatchItems.map(\.inputURL) != inputs || result.outputURLs.count != inputs.count
            || !result.outputURLs.allSatisfy({ MediaSupport.imageThumbnail(at: $0, maxPixel: 32) != nil }) {
            failures.append("the real image batch did not create every decodable output")
        }
        if button(strings.mediaRunAgain, in: editView) != nil {
            failures.append("the other input in the same tool offered to repeat the first panel's export")
        }
        guard settle({ button(strings.mediaRunAgain, in: exportView) != nil }),
              let retry = button(strings.mediaRunAgain, in: exportView) else {
            return failures + ["the exporting panel did not offer Run Again"]
        }
        // Keep the first URL but replace a later one. A stale result's button
        // must check the whole ordered input list before starting another job.
        owner.inputURLs = [inputs[0], images.last!]
        _ = retry.accessibilityPerformPress?()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        if owner.state != .completed(result) || button(strings.mediaRunAgain, in: exportView) != nil {
            failures.append("Run Again processed a different accepted input under the same tool")
        }
        owner.inputURLs = inputs
        guard settle({ button(strings.mediaRunAgain, in: exportView)?.isAccessibilityEnabled?() == true }),
              button(strings.mediaRunAgain, in: exportView)?.accessibilityPerformPress?() == true,
              settle({ if case let .completed(next) = owner.state { return next.id != result.id }; return false }),
              case let .completed(repeated) = owner.state, repeated.imageBatchItems.map(\.inputURL) == inputs,
              repeated.outputURLs.count == inputs.count,
              repeated.outputURLs.allSatisfy({ MediaSupport.imageThumbnail(at: $0, maxPixel: 32) != nil }) else {
            return failures + ["Run Again did not export the owning panel's original image batch"]
        }
        if try images.contains(where: { try Data(contentsOf: $0) != jpeg }) { failures.append("a source image was modified") }

        guard select(.videoCompressor, in: exporting) else { return failures + ["could not select video for trim"] }
        func trimFields(in view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField, field.isEditable { return [field] }
            return view.subviews.flatMap { trimFields(in: $0) }
        }
        // Start and End are the two number fields in the video Resolution mode.
        func fields(in view: NSView) -> [NSTextField] {
            trimFields(in: view).sorted {
                $0.convert($0.bounds, to: view).midX < $1.convert($1.bounds, to: view).midX
            }
        }
        func edit(_ value: Int, field: NSTextField) -> Bool {
            guard let window = field.window, window.makeFirstResponder(field),
                  let editor = field.currentEditor() as? NSTextView else { return false }
            editor.insertText(String(value), replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            return window.makeFirstResponder(nil)
        }
        guard settle({ fields(in: exportView).count == 2 }) else { return failures + ["video trim fields unavailable"] }
        let original = fields(in: exportView)
        guard edit(5, field: original[1]), edit(1, field: original[0]),
              settle({ owner.trimStart == 1 && owner.trimEnd == 5 }),
              select(.videoCompressor, in: editing),
              settle({ fields(in: editView).count == 2 }) else { return failures + ["could not edit the first video's trim"] }
        let second = fields(in: editView)
        if second[0].doubleValue != 0 || second[1].doubleValue != 0 || !edit(3, field: second[1])
            || !settle({ other.trimEnd == 3 }) || owner.trimStart != 1 || owner.trimEnd != 5
            || original[0].doubleValue != 1 || original[1].doubleValue != 5 {
            failures.append("opening or editing another video trim changed the first panel's range")
        }
        return failures
    }

    static func runAndExit() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main else { print("MEDIA MOTION FAILED: no display"); exit(1) }
        let domain = "com.vorssaint.tests.media-motion.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.register(defaults: Defaults.registeredDefaults)
        defaults.set(CommandLine.arguments.contains("--glass"), forKey: DefaultsKey.notchLiquidGlassEnabled)
        let geometry = NotchGeometry(screen: screen.frame, safeAreaTop: 32, cameraWidth: 180, layout: .spacious)
        let model = Model(geometry: geometry, defaults: defaults)
        let host = NotchWindowHost(content: AnyView(Content(model: model)), geometry: geometry, size: model.size,
                                   quickAccess: { _, _ in AnyView(Color.clear) })
        model.host = host
        host.panel.alphaValue = 0
        host.panel.ignoresMouseEvents = true
        host.panel.orderFrontRegardless()
        let observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                               object: nil, queue: .main) { _ in
            DispatchQueue.main.async { model.syncPreferences() }
        }
        func advance(_ seconds: TimeInterval) {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline { RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.008))) }
        }
        advance(1)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var failures: [String] = []
        let backing = NotchWindowHost(content: AnyView(Color.black), geometry: geometry,
                                      size: CGSize(width: geometry.expanded.width, height: 300),
                                      quickAccess: { _, _ in AnyView(Color.clear) })
        backing.panel.alphaValue = 0
        backing.panel.ignoresMouseEvents = true
        backing.panel.orderFrontRegardless()
        backing.present(size: CGSize(width: geometry.expanded.width, height: 300), geometry: geometry,
                        animated: false, quickAccess: .initial)
        advance(0.1)
        for height: CGFloat in [620, 320, 520] {
            let from = backing.visibleFrame.height
            let target = CGSize(width: geometry.expanded.width, height: height)
            let ready = backing.probePresentDuringLayout(size: target, geometry: geometry)
            var intermediate = 0
            let began = CACurrentMediaTime()
            while CACurrentMediaTime() - began < 0.8 {
                advance(0.008)
                let drawn = min(backing.visibleFrame.height, backing.contentCanvasSize.height)
                if drawn > min(from, height) + 1, drawn < max(from, height) - 1 { intermediate += 1 }
            }
            if !ready { failures.append("layout resize \(Int(height)) did not reserve its drawing area") }
            if !reduceMotion, intermediate < 3 { failures.append("layout resize \(Int(height)) has no visible intermediate frames") }
            print("MEDIA BACKING from=\(Int(from)) to=\(Int(height)) reserved=\(ready) intermediate=\(intermediate)")
        }
        // A present made from inside AppKit layout cannot flush the layer tree,
        // so the frame probe reads stale there; that must not pass for
        // Mission Control and order the island out on the desktop.
        if backing.concealedFrameChanges != 0 {
            failures.append("layout resizes concealed the island \(backing.concealedFrameChanges) times outside Mission Control")
        }
        backing.close()
        // Both ordinary panels share the last-tool preference, but each owns its selection.
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard let tiff = NSImage(named: NSImage.applicationIconName)?.tiffRepresentation,
              let jpg = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [:]),
              (try? jpg.write(to: input)) != nil else { print("MEDIA MOTION FAILED: image fixture"); exit(1) }
        let peer = MediaWorkspaceSelection()
        let peerView = MediaWorkspaceView(compact: false, media: model.media, initialInputs: [input],
                                          initialTool: .imageCompressor, workspace: peer)
            .defaultAppStorage(defaults)
        let peerWindow = NSWindow(contentViewController: NSHostingController(rootView: peerView))
        peerWindow.alphaValue = 0
        peerWindow.ignoresMouseEvents = true
        peerWindow.orderFrontRegardless()
        advance(0.1)
        for index in [3, 2, 1, 0, 2, 3] {
            guard let picker = host.panel.contentView.flatMap({ picker(in: $0) }) else {
                failures.append("media picker was not mounted")
                break
            }
            let from = host.visibleFrame.height
            model.trace = []
            model.backingTooSmall = false
            picker.selectedSegment = index
            if !picker.sendAction(picker.action, to: picker.target) { failures.append("tool \(index) action was not delivered") }
            var samples: [CGFloat] = []
            let began = CACurrentMediaTime()
            while CACurrentMediaTime() - began < 0.8 {
                advance(0.008)
                samples.append(min(host.visibleFrame.height, host.contentCanvasSize.height))
            }
            let target = model.size.height
            if model.workspace.tool != MediaTool.allCases[index] { failures.append("tool \(index) was not selected") }
            if model.backingTooSmall { failures.append("tool \(index) started with a clipped backing view") }
            let intermediate = samples.filter { $0 > min(from, target) + 1 && $0 < max(from, target) - 1 }
            if abs(from - target) > 4, !reduceMotion, intermediate.count < 3 {
                failures.append("tool \(index) has no continuous resize")
            }
            if abs(host.visibleFrame.height - target) > 1 { failures.append("tool \(index) did not settle") }
            print("MEDIA MOTION tool=\(index) from=\(Int(from)) to=\(Int(target)) intermediate=\(intermediate.count) trace=\(model.trace.joined(separator: ","))")
        }
        if peer.tool != .imageCompressor || peer.inputURLs != [input] || peer.outputURL == nil {
            failures.append("the other panel lost its image when the island changed tools")
        }
        if let control = peerWindow.contentView.flatMap({ picker(in: $0) }) {
            for tool in [MediaTool.textExtractor, .videoCompressor] {
                control.selectedSegment = MediaTool.allCases.firstIndex(of: tool)!
                _ = control.sendAction(control.action, to: control.target)
                advance(0.1)
                let keepsImage = tool == .textExtractor
                if peer.tool != tool || peer.inputURLs != (keepsImage ? [input] : []) ||
                    (peer.outputURL != nil) != keepsImage {
                    failures.append("wrong input or output after switching to \(tool)")
                }
            }
        } else { failures.append("second panel's tool picker unavailable") }
        if (try? Data(contentsOf: input)) != jpg { failures.append("tool switch changed the source image") }
        do { failures += try checkWorkspaceActions(jpeg: jpg, defaults: defaults) }
        catch { failures.append("workspace fixture: \(error)") }
        peerWindow.close()
        try? FileManager.default.removeItem(at: input)
        NotificationCenter.default.removeObserver(observer)
        host.close()
        defaults.removePersistentDomain(forName: domain)
        print("MEDIA MOTION \(failures.isEmpty ? "OK" : "FAILED") reduceMotion=\(reduceMotion) \(failures.joined(separator: "; "))")
        exit(failures.isEmpty ? 0 : 1)
    }

}
#endif
