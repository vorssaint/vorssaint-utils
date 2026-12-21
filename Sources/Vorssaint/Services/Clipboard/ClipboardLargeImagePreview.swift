// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The image a Shift tap shows large over the history window. It is a child
/// of that window and never takes the keys, so the arrow keys keep walking
/// the history and a click on it is not a click away from the history.
final class ClipboardLargeImagePreviewController {
    private var panel: NSPanel?
    private var imageView: NSImageView?
    private var url: URL?
    /// A decode that finishes after the selection moved on is dropped.
    private var generation = 0

    var isOpen: Bool { url != nil }

    func show(_ url: URL, over parent: NSWindow) {
        guard url != self.url else { return }
        self.url = url
        generation += 1
        let generation = generation
        let screen = parent.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? parent.frame
        let scale = screen?.backingScaleFactor ?? 2
        let maxPixelSize = max(visibleFrame.width, visibleFrame.height) * scale
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak parent] in
            let image = Self.image(at: url, maxPixelSize: maxPixelSize, scale: scale)
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                guard let image, let parent, parent.isVisible else {
                    self.close()
                    return
                }
                self.present(image, over: parent, visibleFrame: visibleFrame)
            }
        }
    }

    func close() {
        url = nil
        generation += 1
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        imageView?.image = nil
    }

    /// Pixels map to the screen's own pixels, so a Retina screenshot shows
    /// at the size it was taken. ImageIO does not read SVG; AppKit does.
    private static func image(at url: URL, maxPixelSize: CGFloat, scale: CGFloat) -> NSImage? {
        guard let thumbnail = Downsampler.thumbnail(at: url, maxPixelSize: maxPixelSize) else {
            return NSImage(contentsOf: url)
        }
        return NSImage(cgImage: thumbnail.cgImage,
                       size: NSSize(width: CGFloat(thumbnail.cgImage.width) / scale,
                                    height: CGFloat(thumbnail.cgImage.height) / scale))
    }

    private func present(_ image: NSImage, over parent: NSWindow, visibleFrame: NSRect) {
        let frame = ClipboardLargeImagePreviewLayout.frame(imageSize: image.size, visibleFrame: visibleFrame)
        guard !frame.isEmpty else {
            close()
            return
        }
        let panel = ensurePanel()
        imageView?.image = image
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        guard panel.parent !== parent else { return }
        panel.parent?.removeChildWindow(panel)
        let animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = animates ? 0 : 1
        parent.addChildWindow(panel, ordered: .above)
        guard animates else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let content = ClipboardLargeImagePreviewView()
        content.onClick = { [weak self] in self?.close() }
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageFrameStyle = .none
        imageView.frame = content.bounds
        imageView.autoresizingMask = [.width, .height]
        content.addSubview(imageView)
        panel.contentView = content
        self.imageView = imageView
        self.panel = panel
        return panel
    }
}

private final class ClipboardLargeImagePreviewView: NSView {
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    override var wantsUpdateLayer: Bool { true }

    /// A backdrop behind the picture keeps a transparent one readable.
    override func updateLayer() {
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
