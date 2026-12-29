// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Lets the real menu bar take what is dragged out of the panel or Settings.
/// macOS gives no app that spot, so a clear strip covers the bar for as long
/// as the drag lasts and is gone the moment the button is let go.
final class MenuBarDropStrip {
    static let shared = MenuBarDropStrip()

    private var panels: [NSPanel] = []
    private var watch: Timer?

    /// Call it when a drag starts, and hand the result to the drag.
    func provider(for item: MenuBarEditorItem, label: String, drop: @escaping () -> Void) -> NSItemProvider {
        end()
        panels = NSScreen.screens.map { screen in
            let panel = NSPanel(contentRect: MenuBarEditorLayout.menuBarFrame(
                                    screen: screen.frame, visible: screen.visibleFrame,
                                    thickness: NSStatusBar.system.thickness),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            // The drag can start while another app is in front.
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = StripView(label: label, drop: drop)
            panel.orderFrontRegardless()
            return panel
        }
        // The drag runs its own event loop and tells nobody here when it ends.
        let watch = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            // Lets the drop itself arrive first. By then another drag may
            // have put up a strip of its own.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let self, self.watch === timer else { return }
                self.end()
            }
        }
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
        return NSItemProvider(object: item.payload as NSString)
    }

    private func end() {
        watch?.invalidate()
        watch = nil
        panels.forEach { $0.close() }
        panels = []
    }

    private final class StripView: NSView {
        private let drop: () -> Void
        private let label: NSTextField
        private var isTargeted = false {
            didSet { needsDisplay = true }
        }

        init(label: String, drop: @escaping () -> Void) {
            self.drop = drop
            self.label = NSTextField(labelWithString: label)
            super.init(frame: .zero)
            registerForDraggedTypes([.string])
            self.label.font = .systemFont(ofSize: 12, weight: .semibold)
            self.label.textColor = .white
            addSubview(self.label)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            // Beside a notch rather than under it.
            label.sizeToFit()
            label.setFrameOrigin(NSPoint(x: bounds.width * 0.25 - label.frame.width / 2,
                                         y: (bounds.height - label.frame.height) / 2))
        }

        override func draw(_ dirtyRect: NSRect) {
            // Dark enough for the white label over any wallpaper and accent.
            NSColor.selectedContentBackgroundColor.withAlphaComponent(isTargeted ? 1 : 0.8).setFill()
            bounds.fill()
        }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            isTargeted = true
            return .copy
        }

        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
        override func draggingExited(_ sender: NSDraggingInfo?) { isTargeted = false }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            drop()
            return true
        }
    }
}
