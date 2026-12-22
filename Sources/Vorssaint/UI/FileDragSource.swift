// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// What a host learns about a file drag it started, as the island does to
/// stay open while the file is still on its way out.
struct FileDragEvents {
    var began: () -> Void = {}
    var moved: (CGPoint) -> Void = { _ in }
    var ended: (_ accepted: Bool) -> Void = { _ in }
}

extension View {
    /// Lets a file be dragged out of a SwiftUI view as a copy. The drag is an
    /// AppKit session carrying only the file's URL, like a Shelf tile's:
    /// SwiftUI's `onDrag` copies the whole file into its own drag cache even
    /// when handed a URL, while this way Finder copies the original under its
    /// own name and other apps still take the file as an attachment. A plain
    /// click still reaches the view's button, since the drag only starts once
    /// the pointer moves.
    func fileDrag(_ url: URL?, iconSize: CGFloat = 32, events: FileDragEvents = FileDragEvents()) -> some View {
        modifier(FileDragModifier(url: url, iconSize: iconSize, events: events))
    }
}

private struct FileDragModifier: ViewModifier {
    let url: URL?
    let iconSize: CGFloat
    let events: FileDragEvents
    @State private var source = FileDragSource()

    @ViewBuilder
    func body(content: Content) -> some View {
        if let url, url.isFileURL {
            content
                .background(FileDragAnchor(source: source))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { _ in source.begin(url: url, iconSize: iconSize, events: events) }
                )
        } else {
            content
        }
    }
}

private final class FileDragSource: NSObject, NSDraggingSource {
    weak var view: NSView?
    private var events = FileDragEvents()
    /// The session outlives a host that closes under it, as the island can
    /// while the file travels on; its end still reaches the host.
    private var activeSession: FileDragSource?

    func begin(url: URL, iconSize: CGFloat, events: FileDragEvents) {
        // The gesture keeps reporting while the pointer moves; only the first
        // report starts a session, and only from a real drag event.
        guard activeSession == nil, let view, let event = NSApp.currentEvent,
              event.type == .leftMouseDragged else { return }
        activeSession = self
        self.events = events
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = view.convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - iconSize / 2, y: point.y - iconSize / 2,
                                     width: iconSize, height: iconSize),
                              contents: NSWorkspace.shared.icon(forFile: url.path))
        events.began()
        view.beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        events.moved(screenPoint)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        let ended = events.ended
        events = FileDragEvents()
        activeSession = nil
        ended(operation != [])
    }
}

/// The view's own AppKit view, which the drag session starts from. It never
/// takes the mouse, so clicks and hovers still land on the SwiftUI view.
private struct FileDragAnchor: NSViewRepresentable {
    let source: FileDragSource

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView()
        source.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        source.view = view
    }

    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
