// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Sends files straight to AirDrop, without the share menu in between. It
/// keeps each service alive until macOS reports the send finished or was
/// cancelled, since nothing else holds it while the AirDrop window is up.
final class ShelfAirDropSender: NSObject, NSSharingServiceDelegate {
    static let shared = ShelfAirDropSender()
    static let symbolName = "dot.radiowaves.left.and.right"

    private var inFlight: [NSSharingService] = []

    /// False when nothing could be sent: no files among the URLs, or AirDrop
    /// is off or missing on this Mac, which a HUD then explains.
    @discardableResult
    func send(_ urls: [URL]) -> Bool {
        let files = ShelfAirDropSupport.sendableFiles(urls)
        guard !files.isEmpty else { return false }
        guard let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: files) else {
            QuickToolHUD.show(icon: Self.symbolName, message: L10n.shared.s.shelfAirDropUnavailable)
            return false
        }
        service.delegate = self
        inFlight.append(service)
        // The shelf panel never activates the app, so the AirDrop window
        // would otherwise open behind whatever is in front.
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: files)
        return true
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        release(sharingService)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        release(sharingService)
    }

    private func release(_ service: NSSharingService) {
        inFlight.removeAll { $0 === service }
    }
}

/// The AirDrop button's hit area: a click sends the shelf's selection (or
/// everything), and files dropped on it go to AirDrop directly instead of
/// into the shelf. AppKit, because SwiftUI's drop modifiers cannot answer a
/// drag from the shelf's own tiles, which offer only a move.
struct ShelfAirDropTarget: NSViewRepresentable {
    /// Lets VoiceOver's press reach the same view a click would.
    final class Handle {
        fileprivate weak var view: NSView?
        func activate() { (view as? ShelfAirDropTargetView)?.activate() }
    }

    let handle: Handle
    var onClick: (NSView) -> Void
    var onTargetedChange: (Bool) -> Void

    func makeNSView(context: Context) -> ShelfAirDropTargetView {
        let view = ShelfAirDropTargetView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: ShelfAirDropTargetView, context: Context) {
        handle.view = nsView
        nsView.onClick = onClick
        nsView.onTargetedChange = onTargetedChange
    }
}

final class ShelfAirDropTargetView: NSView {
    var onClick: ((NSView) -> Void)?
    var onTargetedChange: ((Bool) -> Void)?
    private var targeted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Swallowed so the panel does not start a window move under the button.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        activate()
    }

    func activate() {
        onClick?(self)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dropOperation(for: sender)
        setTargeted(operation != [])
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setTargeted(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = ShelfService.shared.fileURLs(from: sender.draggingPasteboard)
        setTargeted(false)
        guard !urls.isEmpty else { return false }
        ShelfService.shared.noteInteraction()
        // Out of the drag callback, so the source app finishes its drag
        // before the AirDrop window takes focus.
        DispatchQueue.main.async { ShelfAirDropSender.shared.send(urls) }
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        setTargeted(false)
    }

    private func dropOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        ShelfAirDropSupport.dropOperation(
            sourceMask: sender.draggingSourceOperationMask,
            hasFiles: !ShelfService.shared.fileURLs(from: sender.draggingPasteboard).isEmpty)
    }

    /// While a drag rests here the shelf must neither light up as if the drop
    /// would land in it nor auto-hide from under the pointer.
    private func setTargeted(_ value: Bool) {
        guard targeted != value else { return }
        targeted = value
        let shelf = ShelfService.shared
        if value {
            shelf.setDropTargeted(false)
            shelf.beginInteraction()
        } else {
            shelf.endInteraction()
        }
        onTargetedChange?(value)
    }
}

/// The AirDrop box beside the shelf: drop files on it to send them, or click
/// it to send the shelf's selection (or all of it).
struct ShelfAirDropBox: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var shelf = ShelfService.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var targeted = false
    @State private var hovered = false
    @State private var handle = ShelfAirDropTarget.Handle()

    static let side: CGFloat = 104

    var body: some View {
        let lit = targeted || (hovered && shelf.hasFilesForActions)
        VStack(spacing: 7) {
            Image(systemName: ShelfAirDropSender.symbolName)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(lit ? Color.accentColor : Color.secondary)
            VStack(spacing: 1) {
                Text("AirDrop")
                    .font(.system(size: 12, weight: .semibold))
                Text(l10n.s.shelfAirDropDropHere)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(8)
        .frame(width: Self.side, height: Self.side)
        .background(
            ZStack {
                HUDBackdrop(cornerRadius: 18)
                if targeted { Color.accentColor.opacity(0.14) }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor : Color.white.opacity(hovered ? 0.24 : 0.12),
                              lineWidth: targeted ? 2 : 1)
        )
        .scaleEffect(targeted ? 1.05 : 1)
        .overlay(ShelfAirDropTarget(handle: handle,
                                    onClick: send,
                                    onTargetedChange: { targeted = $0 }))
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.13), value: targeted)
        .help(l10n.s.shelfAirDropHelp)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("AirDrop")
        .accessibilityHint(l10n.s.shelfAirDropHelp)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { handle.activate() }
        // Room for the drop-target scale-up without clipping.
        .padding(4)
    }

    private func send(from view: NSView) {
        guard shelf.hasFilesForActions, let origin = ShelfActionOrigin(view) else { return }
        shelf.resolveActionFiles(.airDrop, from: origin) { urls in
            ShelfAirDropSender.shared.send(urls)
        }
    }
}

/// Keeps the AirDrop box beside whichever shelf panel is open. The box is a
/// child window of that panel, so it follows when the panel is dragged, and
/// it is placed on the right of the panel unless the screen ends there.
final class ShelfAirDropCompanion {
    static let shared = ShelfAirDropCompanion()

    private var window: NSPanel?
    private weak var parent: NSWindow?

    /// The box's frame while it is on screen beside `panel`.
    func frame(beside panel: NSWindow?) -> NSRect? {
        guard let window, window.isVisible, let panel, parent === panel else { return nil }
        return window.frame
    }

    func show(beside panel: NSWindow) {
        let window = ensureWindow()
        if let parent, parent !== panel { hide() }
        let screen = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let size = window.frame.size
        window.setFrame(NSRect(origin: ShelfAirDropSupport.boxOrigin(beside: panel.frame, boxSize: size, screen: screen),
                               size: size),
                        display: true)
        if window.parent !== panel {
            panel.addChildWindow(window, ordered: .above)
        }
        parent = panel
        window.orderFrontRegardless()
    }

    /// Hides the box; with a panel, only when it is the one the box belongs to.
    func hide(from panel: NSWindow? = nil) {
        if let panel, parent !== panel { return }
        guard let window else { return }
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
        parent = nil
    }

    private func ensureWindow() -> NSPanel {
        if let window { return window }
        let side = ShelfAirDropBox.side + 8
        let window = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: ShelfAirDropBox())
        host.view.frame = NSRect(x: 0, y: 0, width: side, height: side)
        window.contentViewController = host
        window.setContentSize(NSSize(width: side, height: side))
        self.window = window
        return window
    }
}
