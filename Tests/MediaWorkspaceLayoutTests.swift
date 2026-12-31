// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Measures production layout and native drop registration without displaying
/// a window, capturing pixels, or sending any input to the user's session.
enum MediaWorkspaceLayoutTests {
    final class Fixture: ObservableObject {
        @Published var height: CGFloat = 180
        weak var pickerView: NSView?

        var pickerFrame: CGRect {
            guard let pickerView, let root = pickerView.window?.contentView else { return .zero }
            let frame = pickerView.convert(pickerView.bounds, to: root)
            return CGRect(x: frame.minX, y: root.isFlipped ? frame.minY : root.bounds.maxY - frame.maxY,
                          width: frame.width, height: frame.height)
        }
    }

    // SwiftUI's global space need not include native scroll offsets on macOS 15.
    struct PickerMarker: NSViewRepresentable {
        let fixture: Fixture
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            fixture.pickerView = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) { fixture.pickerView = view }
    }

    final class FilePicker {
        var cancelled = false
        func cancel(_ sender: Any?) { cancelled = true }
    }

    final class DropFixture {
        var modalPanel: FilePicker?
        var panel: FilePicker?
        weak var inputPanel: FilePicker?
        var tool = MediaTool.videoCompressor
        var running = false
        var pendingDrop: UUID?
        var inputs: [URL] = []
        var rejections = 0
        func reset(for workspace: DropFixture) {}
        func rejectUnsupportedInput() { rejections += 1 }
    }

    final class PanelBudget: ObservableObject {
        @Published var height: CGFloat = 600
    }

    final class Selection {
        var events: [String] = []
        var tool = MediaTool.videoCompressor {
            didSet { events.append("content:\(tool.rawValue)") }
        }
    }

    final class Presentation {
        let archives: ShelfDropRoutingContract.NotchFileToolsService
        var heights: [CGFloat] = []
        init(_ archives: ShelfDropRoutingContract.NotchFileToolsService) { self.archives = archives }
        func refreshPresentation() {
            if let height = archives.mediaContentHeight { heights.append(height) }
        }
    }

    class HeightState {
        let archives = ShelfDropRoutingContract.NotchFileToolsService()
        lazy var service = Presentation(archives)
    }

    static func run(_ suite: TestSuite) {
        func settle(_ condition: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(2)
            while !condition(), Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            return condition()
        }
        let fixture = Fixture()
        let fileView = FileView()
        _ = fileView.archives.openMedia(.videoCompressor, inputs: [])
        let sessionID = fileView.archives.mediaSession!.id
        var measured: CGFloat = 0
        let host = NSHostingView(rootView: Workspace(fixture: fixture, onContentHeightChange: {
            measured = $0
            fileView.mediaHeightChanged($0, id: sessionID)
        }))
        host.frame = CGRect(x: 0, y: 0, width: 380, height: 700)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        suite.expect(settle { measured == 246 },
               "embedded media reports the intrinsic height of header, picker, spacing and content instead of the viewport")
        for height: CGFloat in [80, 550, 180] {
            fixture.height = height
            host.layoutSubtreeIfNeeded()
            suite.expect(settle { measured == height + 66 },
                   "media's reported height follows options and results as they grow or shrink")
            suite.expect(fileView.service.heights.last == measured,
                   "the native window receives its new size in the measurement callback, before a later preferences refresh")
        }
        let frames = fileView.service.heights
        fileView.mediaHeightChanged(measured, id: sessionID)
        fileView.mediaHeightChanged(999, id: UUID())
        fileView.mediaHeightChanged(.nan, id: sessionID)
        suite.expect(fileView.service.heights == frames,
               "duplicate, invalid and stale measurements never restart the resize")

        func scrollViews(in view: NSView) -> [NSScrollView] {
            ((view as? NSScrollView).map { [$0] } ?? [])
                + view.subviews.flatMap { scrollViews(in: $0) }
        }
        func overflows(_ scroll: NSScrollView) -> Bool {
            (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 1
        }
        let panelFixture = Fixture()
        panelFixture.height = 900
        let panel = NSScrollView(frame: CGRect(x: 0, y: 0, width: 380, height: 260))
        panel.hasVerticalScroller = true
        panel.scrollerStyle = .overlay
        panel.autohidesScrollers = true
        let document = NSHostingView(rootView: VStack(spacing: 8) {
            Color.clear.frame(height: 24)
            Workspace(fixture: panelFixture, onContentHeightChange: nil, scrollsContent: false)
        })
        document.translatesAutoresizingMaskIntoConstraints = false
        panel.documentView = document
        let panelWindow = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panelWindow.isReleasedWhenClosed = false
        panelWindow.contentView = panel
        defer { panelWindow.close() }
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: panel.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
            document.widthAnchor.constraint(equalTo: panel.contentView.widthAnchor),
        ])
        for height: CGFloat in [260, 120, 80, 190, 340] {
            panelWindow.setContentSize(CGSize(width: 380, height: height))
            panel.layoutSubtreeIfNeeded()
            suite.expect(settle {
                panel.layoutSubtreeIfNeeded()
                return abs(document.frame.height - (panelFixture.height + 98)) <= 1
                    && scrollViews(in: panel).count == 1
                    && overflows(panel)
            }, "compact media keeps its natural height and uses only its host's scroll region at height \(height)")
            if let scroll = scrollViews(in: panel).first(where: overflows), let content = scroll.documentView {
                let bottom = content.frame.height - scroll.contentView.bounds.height
                scroll.contentView.scroll(to: CGPoint(x: 0, y: bottom))
                scroll.reflectScrolledClipView(scroll.contentView)
                suite.expect(abs(scroll.contentView.bounds.maxY - content.frame.height) <= 1,
                       "the bottom media settings remain reachable at viewport height \(height)")
                scroll.contentView.scroll(to: .zero)
                scroll.reflectScrolledClipView(scroll.contentView)
                _ = settle { panelFixture.pickerFrame.minY >= 0 }
            }
        }
        if let scroll = scrollViews(in: panel).first(where: overflows), let content = scroll.documentView {
            let picker = panelFixture.pickerFrame
            suite.expect(picker.height == 24, "the type picker marker is mounted at its actual native height")
            // Hidden test windows do not reliably route synthetic wheel events.
            let bottom = content.isFlipped ? content.frame.height - scroll.contentView.bounds.height : 0
            scroll.contentView.scroll(to: CGPoint(x: 0, y: bottom))
            scroll.reflectScrolledClipView(scroll.contentView)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            suite.expect(abs(scroll.contentView.bounds.minY - bottom) <= 1 && panelFixture.pickerFrame.minY < picker.minY,
                   "even a small media workspace can reach its bottom settings by scrolling the whole page")
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            suite.expect(settle { abs(panelFixture.pickerFrame.minY - picker.minY) <= 1 },
                   "scrolling back to the top restores the type picker in the same scroll region")
        } else {
            suite.expect(false, "long media options have a reachable scroll view")
        }
        for height: CGFloat in [80, 1200] {
            panelFixture.height = height
            let expectedScrolls = height == 80 ? 0 : 1
            suite.expect(settle {
                panel.layoutSubtreeIfNeeded()
                return abs(document.frame.height - (height + 98)) <= 1
                    && scrollViews(in: panel).count == 1
                    && scrollViews(in: panel).filter(overflows).count == expectedScrolls
            }, "changing media content height to \(height) preserves the panel viewport and scrolling ownership")
        }

        // The floating menu sizes its viewport from the native document's
        // fittingSize. Run the production host and sizing rule, so feeding the
        // viewport height back as content cannot hide behind a fixed window.
        let floatingFixture = Fixture()
        floatingFixture.height = 900
        let budget = PanelBudget()
        let floatingHost = NSHostingView(rootView: FloatingPanel(fixture: floatingFixture, budget: budget))
        floatingHost.frame = CGRect(x: 0, y: 0, width: 308, height: 700)
        let floatingWindow = NSWindow(contentRect: floatingHost.frame, styleMask: .borderless, backing: .buffered, defer: false)
        floatingWindow.isReleasedWhenClosed = false
        floatingWindow.contentView = floatingHost
        defer { floatingWindow.close() }
        for height: CGFloat in [600, 180, 600] {
            budget.height = height
            suite.expect(settle {
                floatingHost.layoutSubtreeIfNeeded()
                let scrolls = scrollViews(in: floatingHost)
                guard scrolls.count == 1, let scroll = scrolls.first, let content = scroll.documentView else { return false }
                return abs(scroll.contentView.bounds.height - height) <= 1
                    && abs(content.fittingSize.height - 998) <= 1
                    && overflows(scroll)
            }, "the floating menu recovers its available height at \(height) without feeding the viewport back as content")
        }
        for height: CGFloat in [80, 1200] {
            floatingFixture.height = height
            suite.expect(settle {
                floatingHost.layoutSubtreeIfNeeded()
                guard let scroll = scrollViews(in: floatingHost).first, let content = scroll.documentView else { return false }
                return abs(content.fittingSize.height - (height + 98)) <= 1
                    && abs(scroll.contentView.bounds.height - min(height + 98, budget.height)) <= 1
                    && overflows(scroll) == (height == 1200)
            }, "the floating menu follows media content height \(height), capped only by the available space")
        }

        // Quick Launcher supplies a SwiftUI ScrollView rather than the menu's
        // native wrapper. It must also own the sole scroll region.
        let launcherFixture = Fixture()
        launcherFixture.height = 900
        let launcherHost = NSHostingView(rootView: ScrollView(showsIndicators: false) {
            Workspace(fixture: launcherFixture, onContentHeightChange: nil, scrollsContent: false)
        }.frame(width: 380, height: 120))
        launcherHost.frame = CGRect(x: 0, y: 0, width: 380, height: 120)
        let launcherWindow = NSWindow(contentRect: launcherHost.frame, styleMask: .borderless, backing: .buffered, defer: false)
        launcherWindow.isReleasedWhenClosed = false
        launcherWindow.contentView = launcherHost
        defer { launcherWindow.close() }
        suite.expect(settle {
            launcherHost.layoutSubtreeIfNeeded()
            let scrolls = scrollViews(in: launcherHost)
            return scrolls.count == 1 && scrolls.filter(overflows).count == 1 && launcherFixture.pickerFrame.height == 24
        }, "the launcher's SwiftUI host is the only scroll region for compact media")
        if let scroll = scrollViews(in: launcherHost).first, let content = scroll.documentView {
            let picker = launcherFixture.pickerFrame
            let bottom = content.isFlipped ? content.frame.height - scroll.contentView.bounds.height : 0
            scroll.contentView.scroll(to: CGPoint(x: 0, y: bottom))
            scroll.reflectScrolledClipView(scroll.contentView)
            suite.expect(settle { launcherFixture.pickerFrame.minY < picker.minY },
                   "launcher media scrolls the selector with its options")
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            suite.expect(settle { abs(launcherFixture.pickerFrame.minY - picker.minY) <= 1 },
                   "launcher media restores the selector when scrolled back to the top")
        }

        fixture.height = 900
        host.frame.size.height = 200
        host.layoutSubtreeIfNeeded()
        suite.expect(settle { measured == 966 }, "a small file-media viewport still reports its full natural height")
        if let scroll = scrollViews(in: host).first(where: overflows), let content = scroll.documentView {
            let picker = fixture.pickerFrame
            scroll.contentView.scroll(to: CGPoint(x: 0, y: content.frame.height - scroll.contentView.bounds.height))
            scroll.reflectScrolledClipView(scroll.contentView)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            suite.expect(picker.height == 24 && fixture.pickerFrame.minY < picker.minY && measured == 966,
                   "file-media scrolls the type picker with its settings without resizing the island from the scroll offset")
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            suite.expect(settle { abs(fixture.pickerFrame.minY - picker.minY) <= 1 && measured == 966 },
                   "file-media scrolling back to the top restores type selection without changing the natural height")
        } else {
            suite.expect(false, "file media scrolls when its natural height exceeds the available space")
        }

        let selection = Selection()
        let picker = ToolPicker(fixture: selection, onToolChange: {
            selection.events.append("transition:\(selection.tool.rawValue)")
        })
        for tool in [MediaTool.gifMaker, .textExtractor, .imageCompressor, .videoCompressor] {
            let previous = selection.tool
            selection.events = []
            picker.selectedToolBinding.wrappedValue = tool
            suite.expect(selection.events == ["transition:\(previous.rawValue)", "content:\(tool.rawValue)"],
                   "each tool change captures the old content for its transition before replacing the controls")
            selection.events = []
            picker.selectedToolBinding.wrappedValue = tool
            suite.expect(selection.events.isEmpty, "reselecting the current tool does not reset work or restart its animation")
        }

        func toolSelector(in view: NSView) -> NSSegmentedControl? {
            if let control = view as? NSSegmentedControl { return control }
            return view.subviews.lazy.compactMap(toolSelector).first
        }
        let toolHost = NSHostingView(rootView: picker)
        for isOpen in [true, false] {
            toolHost.rootView = ToolPicker(pickerIsOpen: isOpen, fixture: selection, onToolChange: nil)
            suite.expect(settle {
                toolHost.layoutSubtreeIfNeeded()
                return toolSelector(in: toolHost)?.isEnabled == !isOpen
            }, "Media tool selection is disabled while its file picker is open and enabled after dismissal")
        }

        func types(in view: NSView) -> Set<NSPasteboard.PasteboardType> {
            view.subviews.reduce(into: Set(view.registeredDraggedTypes)) { $0.formUnion(types(in: $1)) }
        }
        for direct in [true, false] {
            let input = NSHostingView(rootView: Input(acceptsDirectDrops: direct))
            input.frame = CGRect(x: 0, y: 0, width: 300, height: 70)
            input.layoutSubtreeIfNeeded()
            _ = input.fittingSize
            suite.expect(direct ? settle { !types(in: input).isEmpty } : types(in: input).isEmpty,
                         "the media tool accepts a direct drop while the Files session leaves its chooser in control")
        }
        for choosingInput in [true, false] {
            let selection = DropFixture()
            selection.panel = FilePicker()
            if choosingInput { selection.inputPanel = selection.panel }
            let input = NSHostingView(rootView: Input(acceptsDirectDrops: true, fixture: selection))
            input.frame = CGRect(x: 0, y: 0, width: 300, height: 70)
            input.layoutSubtreeIfNeeded()
            _ = input.fittingSize
            suite.expect(settle { types(in: input).isEmpty != choosingInput },
                         "only the input chooser leaves the Finder drop target registered")
        }
        inputDelivery(suite, settle: settle)
    }

    private static func inputDelivery(_ suite: TestSuite, settle: (() -> Bool) -> Bool) {
        typealias Routing = ShelfDropRoutingContract
        let board = NSPasteboard.withUniqueName()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previousShelf = Routing.UserDefaults.standard.enabled
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
            Routing.UserDefaults.standard.enabled = previousShelf
        }
        func provider(_ url: URL) -> NSItemProvider {
            NSItemProvider(item: url as NSURL, typeIdentifier: UTType.fileURL.identifier)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let image = directory.appendingPathComponent("sample.png")
            let video = directory.appendingPathComponent("clip.mp4")
            let note = directory.appendingPathComponent("notes.txt")
            for url in [image, video, note] { try Data([0]).write(to: url) }
            let selection = DropFixture()
            let picker = FilePicker()
            selection.panel = picker
            selection.inputPanel = picker
            let receiver = Input(acceptsDirectDrops: true, fixture: selection)
            suite.expect(receiver.acceptDrop([provider(note)]) && settle { selection.rejections == 1 }
                            && selection.inputs.isEmpty && !picker.cancelled,
                         "an unsupported Finder drop leaves Choose File open")
            selection.rejections = 0
            suite.expect(receiver.acceptDrop([provider(video)]) && settle { selection.inputs == [video] }
                            && picker.cancelled && selection.inputPanel == nil,
                         "a validated Finder drop fills the input and dismisses its chooser")
            selection.panel = FilePicker()
            suite.expect(!receiver.acceptDrop([provider(note)]) && selection.pendingDrop == nil
                            && selection.inputs == [video] && selection.rejections == 0,
                         "a destination or watermark chooser refuses drops before loading providers")
            selection.panel = nil
            suite.expect(receiver.acceptDrop([provider(note)]), "input drops resume after dismissing the chooser")
            selection.panel = FilePicker()
            suite.expect(settle { selection.pendingDrop == nil } && selection.rejections == 0
                            && selection.inputs == [video],
                         "a drop that finishes while choosing a destination leaves the workspace untouched")
            selection.panel = nil
            let notch = Routing.Notch()
            notch.directMediaDropWorkspace = selection
            for shelfEnabled in [false, true] {
                Routing.UserDefaults.standard.enabled = shelfEnabled
                for (tool, url) in [(MediaTool.videoCompressor, video), (.gifMaker, video),
                                    (.imageCompressor, image), (.textExtractor, image)] {
                    board.clearContents()
                    board.writeObjects([url as NSURL])
                    notch.beginFileDrop(board)
                    suite.expect(notch.opened.isEmpty && !notch.choosingFileDropDestination,
                                 "entering from the edge leaves the active media card visible with Shelf on or off")
                    selection.tool = tool
                    selection.inputs = []
                    suite.expect(receiver.acceptDrop([provider(url)]) && settle { selection.inputs == [url] },
                                 "Finder file reaches the selected \(tool.rawValue) tool with Shelf enabled=\(shelfEnabled)")
                }
            }
            selection.tool = .imageCompressor
            selection.inputs = []
            suite.expect(receiver.acceptDrop([provider(image), provider(note)])
                            && settle { selection.rejections == 1 } && selection.inputs.isEmpty,
                         "unsupported companions cannot be dropped silently from an image batch")
            let second = directory.appendingPathComponent("second.png")
            try Data([1]).write(to: second)
            suite.expect(receiver.acceptDrop([provider(second), provider(image)])
                            && settle { selection.inputs == [second, image] },
                         "a supported image batch arrives together in provider order")
            selection.running = true
            suite.expect(!receiver.acceptDrop([provider(image)]) && selection.inputs == [second, image],
                         "dropping on a running conversion cannot replace the active inputs")
            selection.running = false
            suite.expect(receiver.acceptDrop([provider(image)]), "a drop can start loading while idle")
            selection.running = true
            suite.expect(settle { selection.pendingDrop == nil } && selection.inputs == [second, image]
                            && selection.rejections == 1,
                         "a conversion started during provider loading keeps its inputs and running state")
            selection.running = false
            receiver.changeTool(to: .textExtractor)
            suite.expect(selection.inputs.isEmpty, "Text clears an Image batch instead of silently processing its first file")
            let jpg = directory.appendingPathComponent("photo.jpg")
            try Data([0]).write(to: jpg)
            for (start, end, url, keep) in [
                (MediaTool.imageCompressor, MediaTool.videoCompressor, jpg, false),
                (.imageCompressor, .gifMaker, jpg, false),
                (.videoCompressor, .imageCompressor, video, false),
                (.gifMaker, .textExtractor, video, false),
                (.videoCompressor, .gifMaker, video, true),
                (.gifMaker, .videoCompressor, video, true),
                (.imageCompressor, .textExtractor, jpg, true),
                (.textExtractor, .imageCompressor, jpg, true),
            ] {
                receiver.changeTool(to: start)
                receiver.setInputs([url])
                suite.expect(selection.inputs == [url], "the starting tool accepts the selection")
                receiver.changeTool(to: end)
                suite.expect(selection.inputs == (keep ? [url] : []),
                             "\(start) to \(end) retains only a compatible selection")
            }
            receiver.changeTool(to: .videoCompressor)
            receiver.setInputs([video])
            receiver.setInputs([jpg])
            suite.expect(selection.inputs == [video] && selection.rejections == 2,
                         "an incompatible picker result leaves the current movie selected")
            selection.running = true
            receiver.setInputs([jpg])
            suite.expect(selection.inputs == [video] && selection.rejections == 2,
                         "rejecting a picker result preserves a running job's status")
            suite.expect(MediaTool.imageCompressor.acceptsInputs([jpg]), "the image exists before running")
            try FileManager.default.removeItem(at: jpg)
            suite.expect(!MediaTool.imageCompressor.acceptsInputs([jpg]),
                         "rechecking at Start rejects a removed image even if its URL cached the file type")
            notch.directMediaDropWorkspace = nil
            notch.beginFileDrop(board)
            suite.expect(notch.choosingFileDropDestination && notch.opened == [.files],
                         "after closing the media tool, the island offers Files and Optimize again")
        } catch {
            suite.expect(false, "could not create media drop fixture: \(error)")
        }
    }
}
