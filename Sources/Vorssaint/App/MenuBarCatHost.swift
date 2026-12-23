// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Keeps the cat's place in a menu bar title. A title can hold only still
/// images, and writing a new one for every step costs far more than the cat
/// itself, so the title gets an empty image and the cat a view on top of it.
enum MenuBarCatPlaceholder {
    /// Only takes up width; the view decides how high the cat sits. One
    /// instance for good: it is how the place is found again, and it leaves
    /// the title equal to the last one, so nothing is written again.
    static let image = NSImage(size: NSSize(width: MenuBarCatArtist.canvas.width, height: 1))

    static func attachment() -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(origin: .zero, size: image.size)
        return NSAttributedString(attachment: attachment)
    }

    static func range(in title: NSAttributedString) -> NSRange? {
        var found: NSRange?
        title.enumerateAttribute(.attachment, in: NSRange(location: 0, length: title.length)) { value, range, stop in
            guard (value as? NSTextAttachment)?.image === image else { return }
            found = range
            stop.pointee = true
        }
        return found
    }
}

/// Where the parts of a button's title are drawn.
enum MenuBarTitleGeometry {
    /// Nil when nothing of the title shows.
    static func titleRect(in button: NSButton) -> NSRect? {
        guard button.attributedTitle.length > 0,
              let rect = (button.cell as? NSButtonCell)?.titleRect(forBounds: button.bounds),
              rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    /// The stretch each range covers across the button, in its coordinates.
    /// Nil for a range the title does not have.
    static func spans(of ranges: [NSRange], in button: NSButton) -> [ClosedRange<CGFloat>?] {
        guard let titleRect = titleRect(in: button) else { return ranges.map { _ in nil } }
        let title = button.attributedTitle

        let storage = NSTextStorage(attributedString: title)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: ceil(title.size().width) + 8, height: titleRect.height))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 1
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)

        return ranges.map { range in
            guard NSMaxRange(range) <= title.length else { return nil }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            return titleRect.minX + rect.minX ... titleRect.minX + rect.maxX
        }
    }
}

/// Puts the one cat of the menu bar on the button whose title keeps a place
/// for it, and takes it away when none does. It alone decides where the cat
/// is, so call it after anything that writes a title or changes a glyph.
final class MenuBarCatHost {
    private(set) var view: MenuBarCatButtonView?

    func update(buttons: [NSButton], reading: MenuBarCatReading?, look: @autoclosure () -> MenuBarCatLook) {
        guard let reading,
              let button = buttons.first(where: { MenuBarCatPlaceholder.range(in: $0.attributedTitle) != nil }) else {
            view?.removeFromSuperview()
            view = nil
            return
        }
        let view = view ?? MenuBarCatButtonView()
        self.view = view
        if view.superview !== button { button.addSubview(view) }
        view.findPlace()
        view.show(reading, look: look())
    }
}

/// The cat over its place in a button's title, following when the button
/// changes size around it.
final class MenuBarCatButtonView: MenuBarCatView {
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        guard let superview else { return }
        superview.postsFrameChangedNotifications = true
        center.addObserver(self, selector: #selector(findPlace), name: NSView.frameDidChangeNotification, object: superview)
    }

    @objc func findPlace() {
        guard let button = superview as? NSButton,
              let range = MenuBarCatPlaceholder.range(in: button.attributedTitle),
              let span = MenuBarTitleGeometry.spans(of: [range], in: button)[0] else { return }
        let size = MenuBarCatArtist.canvas
        // On whole pixels: the pictures are drawn for them.
        let place = button.backingAlignedRect(NSRect(x: span.lowerBound, y: button.bounds.midY - size.height / 2,
                                                     width: size.width, height: size.height),
                                              options: [.alignMinXNearest, .alignMinYNearest,
                                                        .alignWidthNearest, .alignHeightNearest])
        if frame != place { frame = place }
    }
}
