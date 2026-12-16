// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A retained SwiftUI hierarchy does not disappear when its NSWindow closes.
/// Report visibility asynchronously so clients can suspend live previews
/// without changing SwiftUI state during a layout pass.
struct WindowVisibilityReader: NSViewRepresentable {
    var includeOccluded = false
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> WindowVisibilityView {
        let view = WindowVisibilityView()
        view.includeOccluded = includeOccluded
        return view
    }
    func updateNSView(_ view: WindowVisibilityView, context: Context) {
        view.includeOccluded = includeOccluded
        view.onChange = onChange
        view.reportVisibility()
    }
    static func dismantleNSView(_ view: WindowVisibilityView, coordinator: ()) { view.stop() }
}

final class WindowVisibilityView: NSView {
    var includeOccluded = false
    var onChange: ((Bool) -> Void)?
    private var observer: NSObjectProtocol?
    private var closeObserver: NSObjectProtocol?
    private var pending: DispatchWorkItem?
    private var reported: Bool?
    private var pendingClose = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit {
        pending?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        observer = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                self?.reportVisibility()
            }
        }
        if includeOccluded, let window {
            // A window closed behind a dialog is already occluded, so
            // closing it need not send a second occlusion notification.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                self?.pendingClose = true
                self?.reportVisibility()
            }
        }
        reportVisibility()
    }
    override func viewDidHide() { super.viewDidHide(); reportVisibility() }
    override func viewDidUnhide() { super.viewDidUnhide(); reportVisibility() }

    func reportVisibility() {
        // Keep the close even if a reopen replaces the pending layout read.
        if includeOccluded && (window?.isVisible != true || isHiddenOrHasHiddenAncestor) {
            pendingClose = true
        }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let onChange = self.onChange else { return }
            if self.pendingClose {
                self.pendingClose = false
                if self.includeOccluded && self.reported == true {
                    self.reported = false
                    onChange(false)
                }
            }
            let visible = !self.isHiddenOrHasHiddenAncestor
                && self.window?.isVisible == true
                && (self.includeOccluded || self.window?.occlusionState.contains(.visible) == true)
            guard self.reported != visible else { return }
            self.reported = visible
            onChange(visible)
        }
        pending = work
        DispatchQueue.main.async(execute: work)
    }

    func stop() {
        pending?.cancel()
        pending = nil
        pendingClose = false
        onChange = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
    }
}
