// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

final class FinderFolderDropView: NSVisualEffectView {
    var operation: ((NSDraggingInfo, URL) -> NSDragOperation)?
    var hover: ((URL?, Bool) -> Void)?
    var activate: ((URL, Bool) -> Void)?
    var drop: ((NSDraggingInfo, URL) -> Bool)?

    private let directory: URL
    private let canGoBack: Bool
    private let scroll = NSScrollView()
    private let rows: FinderFolderDropRows

    var scrollOffset: CGPoint {
        get { scroll.contentView.bounds.origin }
        set { scroll.contentView.scroll(to: newValue); scroll.reflectScrolledClipView(scroll.contentView) }
    }

    init(frame: CGRect, directory: URL, folders: [URL], message: String?, canGoBack: Bool) {
        self.directory = directory
        self.canGoBack = canGoBack
        rows = FinderFolderDropRows(folders: folders, message: message)
        super.init(frame: frame)
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        registerForDraggedTypes([.fileURL])
        let title = NSTextField(labelWithString: (canGoBack ? "‹  " : "") + directory.lastPathComponent)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        title.frame = CGRect(x: 12, y: frame.height - 29, width: frame.width - 24, height: 18)
        title.toolTip = directory.path
        addSubview(title)
        scroll.frame = CGRect(x: 0, y: 4, width: frame.width, height: frame.height - 38)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        rows.frame = CGRect(x: 0, y: 0, width: frame.width, height: max(scroll.frame.height, CGFloat(max(1, folders.count)) * 28))
        scroll.documentView = rows
        addSubview(scroll)
        rows.activate = { [weak self] point in
            guard let self else { return }
            let target = self.target(self.convert(point, from: self.rows))
            self.activate?(target.url, target.back)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if bounds.contains(local), local.y > bounds.height - 34 { return self }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let target = target(convert(event.locationInWindow, from: nil))
        activate?(target.url, target.back)
    }

    func updateHover(at point: CGPoint) {
        let target = target(convert(point, from: nil))
        rows.highlighted = target.url
        hover?(target.url, target.back)
    }

    private func target(_ sender: NSDraggingInfo) -> (url: URL, back: Bool) {
        target(convert(sender.draggingLocation, from: nil))
    }

    private func target(_ point: CGPoint) -> (url: URL, back: Bool) {
        if point.y > bounds.height - 34 { return (directory, canGoBack && point.x < 30) }
        let rowPoint = rows.convert(point, from: self)
        let index = Int(rowPoint.y / 28)
        return (rows.folders.indices.contains(index) ? rows.folders[index] : directory, false)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = target(sender)
        let result = operation?(sender, target.url) ?? []
        rows.highlighted = target.url
        hover?(target.url, target.back)
        let point = convert(sender.draggingLocation, from: nil)
        let clip = scroll.contentView
        if point.y < scroll.frame.minY + 22 || point.y > scroll.frame.maxY - 22 {
            let delta: CGFloat = point.y < scroll.frame.minY + 22 ? 14 : -14
            let y = min(max(0, clip.bounds.origin.y + delta), max(0, rows.bounds.height - clip.bounds.height))
            clip.scroll(to: CGPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
        }
        return result
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        rows.highlighted = nil
        hover?(nil, false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !(operation?(sender, target(sender).url) ?? []).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let target = target(sender)
        guard !target.back else { return false }
        return drop?(sender, target.url) ?? false
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }
}

private final class FinderFolderDropRows: NSView {
    let folders: [URL]
    var activate: ((CGPoint) -> Void)?
    private let message: String?
    var highlighted: URL? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(folders: [URL], message: String?) {
        self.folders = folders
        self.message = message
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        activate?(convert(event.locationInWindow, from: nil))
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.systemFont(ofSize: 13)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        if let message {
            (message as NSString).draw(in: CGRect(x: 12, y: 8, width: bounds.width - 24, height: 48), withAttributes: attributes)
        }
        guard !folders.isEmpty else { return }
        let first = max(0, Int(dirtyRect.minY / 28))
        let last = min(folders.count - 1, Int(dirtyRect.maxY / 28))
        guard first <= last else { return }
        for index in first...last {
            let url = folders[index]
            let y = CGFloat(index) * 28
            if highlighted == url {
                NSColor.selectedContentBackgroundColor.withAlphaComponent(0.28).setFill()
                NSBezierPath(roundedRect: CGRect(x: 5, y: y, width: bounds.width - 10, height: 28), xRadius: 5, yRadius: 5).fill()
            }
            NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.systemBlue]))?
                .draw(in: CGRect(x: 12, y: y + 6, width: 17, height: 16))
            (url.lastPathComponent as NSString).draw(in: CGRect(x: 37, y: y + 6, width: bounds.width - 63, height: 20), withAttributes: attributes)
            ("›" as NSString).draw(at: CGPoint(x: bounds.width - 22, y: y + 5), withAttributes: attributes)
        }
    }
}
