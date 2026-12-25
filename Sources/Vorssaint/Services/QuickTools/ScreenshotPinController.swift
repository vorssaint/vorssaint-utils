// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

/// Floating pinned screenshots keep a capture visible while working.
/// Drag anywhere to move, resize from the edges keeping proportions, arrows
/// nudge, double click or Esc closes, right click offers copy, save, opacity
/// and click-through. A monitor exists only while a click-through pin needs
/// its Option-click escape hatch.
final class ScreenshotPinController {
    static let shared = ScreenshotPinController()

    private var pins: [ScreenshotPinWindow] = []
    private var escapeMonitor: Any?

    private init() {}

    var protectedWindowIDs: Set<CGWindowID> {
        Set(pins.compactMap { $0.isVisible && $0.windowNumber > 0 ? CGWindowID($0.windowNumber) : nil })
    }

    func pin(image: CGImage, scale: CGFloat, anchor: ScreenshotSupport.PinAnchor?) {
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let anchoredFrame = anchor.flatMap { anchor -> CGRect? in
            guard let screen = NSScreen.screens.first(where: { $0.displayID == anchor.displayID })
            else { return nil }
            return ScreenshotSupport.anchoredPinFrame(
                anchor: anchor.rect, imageSize: size, screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame, occupiedFrames: pins.map(\.frame))
        }
        let frame = anchoredFrame ?? centeredFrame(imageSize: size)
        let window = ScreenshotPinWindow(image: image, scale: scale, frame: frame, controller: self)
        pins.append(window)
        window.orderFrontRegardless()
    }

    private func centeredFrame(imageSize: CGSize) -> CGRect {
        let screen = NSScreen.pointerVisibleFrame
        let cap = min(screen.width, screen.height) * 0.55
        let ratio = min(1, cap / max(imageSize.width, imageSize.height, 1))
        let width = max(90, imageSize.width * ratio)
        let height = max(60, imageSize.height * ratio)
        let offset = CGFloat(pins.count % 5) * 26
        return CGRect(x: screen.midX - width / 2 + offset,
                      y: screen.midY - height / 2 - offset,
                      width: width, height: height)
    }

    func closeAll() {
        for pin in pins {
            pin.orderOut(nil)
        }
        pins.removeAll()
        refreshEscapeMonitor()
    }

    fileprivate func remove(_ pin: ScreenshotPinWindow) {
        pins.removeAll { $0 === pin }
        refreshEscapeMonitor()
    }

    /// While any pin ignores clicks, a global monitor watches for
    /// Option-click inside it and restores interaction; without this a
    /// click-through pin could never be caught again.
    fileprivate func refreshEscapeMonitor() {
        let needed = pins.contains { $0.ignoresMouseEvents }
        if needed, escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, event.modifierFlags.contains(.option) else { return }
                let location = NSEvent.mouseLocation
                for pin in self.pins where pin.ignoresMouseEvents && pin.frame.contains(location) {
                    pin.setClickThrough(false)
                }
                self.refreshEscapeMonitor()
            }
        } else if !needed, let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
    }
}

/// One pinned capture.
private final class ScreenshotPinWindow: OverlayPanel {
    private var image: CGImage
    private var scale: CGFloat
    private unowned let controller: ScreenshotPinController
    private weak var editor: ScreenshotEditorController?
    private var strings: ScreenshotFeatureStrings {
        FeatureStrings.screenshot(L10n.shared.language)
    }

    init(image: CGImage, scale: CGFloat, frame: CGRect, controller: ScreenshotPinController) {
        self.image = image
        self.scale = scale
        self.controller = controller
        super.init(contentRect: frame,
                   styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered,
                   defer: false)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        contentAspectRatio = CGSize(width: image.width, height: image.height)
        minSize = CGSize(width: min(90, frame.width), height: min(60, frame.height))

        let view = PinContentView(image: image, window: self)
        contentView = view
    }

    override var canBecomeKey: Bool { true }

    // MARK: Actions

    func editImage() {
        guard isVisible else { return }
        if let editor {
            editor.bringToFront()
            return
        }
        let capture = ScreenshotSelectionController.Capture(image: image, scale: scale, anchorRect: .zero)
        editor = ScreenshotService.shared.openEditor(with: capture) { [weak self] export in
            guard let self, self.isVisible else { return false }
            let frame = self.frame
            self.image = export.image
            self.scale = export.scale
            self.contentView?.layer?.contents = export.image
            self.contentAspectRatio = CGSize(width: export.image.width, height: export.image.height)
            if self.frame != frame { self.setFrame(frame, display: true) }
            return true
        }
    }

    func copyImage() {
        guard ScreenshotEditorController.copyImage(
            ScreenshotRenderer.Export(image: image, scale: scale),
            fileNamePrefix: strings.fileNamePrefix) else {
            NSSound.beep()
            return
        }
        QuickToolHUD.show(icon: "camera.viewfinder", message: strings.copiedHUD)
    }

    func saveImage() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ScreenshotSupport.fileName(
            prefix: strings.fileNamePrefix, date: Date())
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self, response == .OK, let url = panel.url,
                  let data = ScreenshotRenderer.pngData(from: self.image, scale: self.scale)
            else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                NSSound.beep()
            }
        }
    }

    func setOpacity(_ value: CGFloat) {
        alphaValue = value
    }

    func setClickThrough(_ enabled: Bool) {
        ignoresMouseEvents = enabled
        controller.refreshEscapeMonitor()
    }

    func closePin() {
        orderOut(nil)
        controller.remove(self)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let step: CGFloat = flags.contains(.shift) ? 12 : 1
        switch Int(event.keyCode) {
        case kVK_Escape:
            closePin()
        case kVK_ANSI_W where flags.contains(.command):
            closePin()
        case kVK_ANSI_C where flags.contains(.command):
            copyImage()
        case kVK_LeftArrow:
            setFrameOrigin(CGPoint(x: frame.origin.x - step, y: frame.origin.y))
        case kVK_RightArrow:
            setFrameOrigin(CGPoint(x: frame.origin.x + step, y: frame.origin.y))
        case kVK_UpArrow:
            setFrameOrigin(CGPoint(x: frame.origin.x, y: frame.origin.y + step))
        case kVK_DownArrow:
            setFrameOrigin(CGPoint(x: frame.origin.x, y: frame.origin.y - step))
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: Content

    private final class PinContentView: NSView {
        /// Weak for the same reason the capture surface is: closing a pin
        /// releases its window from inside this view's own event handling,
        /// so a menu item or a second click can arrive with the window gone.
        private weak var pinWindow: ScreenshotPinWindow?

        init(image: CGImage, window: ScreenshotPinWindow) {
            pinWindow = window
            super.init(frame: .zero)
            wantsLayer = true
            layer?.contents = image
            layer?.contentsGravity = .resizeAspect
            layer?.cornerRadius = 7
            layer?.masksToBounds = true
            layer?.borderWidth = 1
            layer?.borderColor = CGColor(gray: 0.5, alpha: 0.4)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        private var strings: ScreenshotFeatureStrings {
            FeatureStrings.screenshot(L10n.shared.language)
        }

        override func mouseDown(with event: NSEvent) {
            guard let pinWindow else { return }
            if event.clickCount == 2 {
                pinWindow.closePin()
                return
            }
            pinWindow.makeKey()
            super.mouseDown(with: event)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let pinWindow else { return nil }
            let menu = NSMenu()
            menu.addItem(withTitle: strings.pinEditButton,
                         action: #selector(menuEdit), keyEquivalent: "").target = self
            menu.addItem(withTitle: strings.copyButton,
                         action: #selector(menuCopy), keyEquivalent: "").target = self
            menu.addItem(withTitle: strings.saveAsButton,
                         action: #selector(menuSave), keyEquivalent: "").target = self
            menu.addItem(.separator())

            let opacityItem = NSMenuItem(title: strings.pinOpacity, action: nil, keyEquivalent: "")
            let opacityMenu = NSMenu()
            for percent in [100, 85, 70, 50] {
                let item = NSMenuItem(title: "\(percent)%",
                                      action: #selector(menuOpacity(_:)),
                                      keyEquivalent: "")
                item.target = self
                item.representedObject = percent
                item.state = Int(pinWindow.alphaValue * 100) == percent ? .on : .off
                opacityMenu.addItem(item)
            }
            opacityItem.submenu = opacityMenu
            menu.addItem(opacityItem)

            let clickThrough = NSMenuItem(title: strings.pinClickThrough,
                                          action: #selector(menuClickThrough),
                                          keyEquivalent: "")
            clickThrough.target = self
            clickThrough.state = pinWindow.ignoresMouseEvents ? .on : .off
            menu.addItem(clickThrough)
            menu.addItem(.separator())

            menu.addItem(withTitle: L10n.shared.s.menuClose,
                         action: #selector(menuClose), keyEquivalent: "").target = self
            menu.addItem(withTitle: strings.pinCloseAll,
                         action: #selector(menuCloseAll), keyEquivalent: "").target = self
            return menu
        }

        @objc private func menuEdit() {
            DispatchQueue.main.async { [weak pinWindow] in pinWindow?.editImage() }
        }

        @objc private func menuCopy() { pinWindow?.copyImage() }
        @objc private func menuSave() { pinWindow?.saveImage() }
        @objc private func menuClose() { pinWindow?.closePin() }
        @objc private func menuCloseAll() { ScreenshotPinController.shared.closeAll() }

        @objc private func menuOpacity(_ sender: NSMenuItem) {
            guard let pinWindow, let percent = sender.representedObject as? Int else { return }
            pinWindow.setOpacity(CGFloat(percent) / 100)
        }

        @objc private func menuClickThrough() {
            guard let pinWindow else { return }
            pinWindow.setClickThrough(!pinWindow.ignoresMouseEvents)
        }
    }
}
