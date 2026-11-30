// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// Shows a mirrored notification as a card below the island or in the
/// screen's corner, in a panel of its own at the island's level. The panel
/// never takes the keyboard; clicking the card opens the message, hovering
/// holds it, and a newer message replaces it.
final class NotchNotificationCardPresenter {
    static let shared = NotchNotificationCardPresenter()

    private let model = NotchNotificationCardModel()
    private var panel: NSPanel?
    private var hosting: NSHostingView<NotchNotificationCardView>?
    private var dismissWork: DispatchWorkItem?
    private var hoverSubscription: AnyCancellable?
    private var islandSubscription: AnyCancellable?

    private init() {}

    /// Returns false when there is no screen to show it on.
    @discardableResult
    func show(_ item: NotchSystemNotification, style: NotchNotificationStyle, on screenFrame: CGRect,
              menuBarHeight: CGFloat) -> Bool {
        // An open island has the message in its own list, and a card would
        // lie over the page; the island's usual handling takes it instead.
        guard style.showsCard, !NotchService.shared.expanded else { return false }
        let screen = NSScreen.screens.first { $0.frame == screenFrame } ?? NSScreen.main
        guard let screen else { return false }
        let panel = self.panel ?? makePanel()
        model.style = style
        model.item = item
        model.hovering = false
        model.duration = NotchNotificationCardLayout.duration
        model.shownAt = Date()
        panel.sharingType = NotchSupport.showsInCaptures() ? .readOnly : .none
        // A fresh root view applies the message at once, so it is measured
        // with its own text rather than the last one's.
        hosting?.rootView = makeView()
        hosting?.layoutSubtreeIfNeeded()
        let size = hosting?.fittingSize ?? CGSize(width: NotchNotificationCardLayout.width(for: style), height: 96)
        let frame = NotchNotificationCardLayout.frame(for: style, size: size, screen: screen.frame,
                                                      visible: screen.visibleFrame, menuBarHeight: menuBarHeight)
        panel.setFrame(frame.integral, display: true)
        if !panel.isVisible {
            model.presented = false
            panel.orderFrontRegardless()
            DispatchQueue.main.async { [weak self] in self?.model.presented = true }
        } else {
            model.presented = true
        }
        schedule(after: NotchNotificationCardLayout.duration)
        return true
    }

    func dismiss() {
        dismissWork?.cancel(); dismissWork = nil
        guard let panel, panel.isVisible else { return }
        model.presented = false
        let shown = model.item?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            // A newer message that arrived meanwhile keeps the panel.
            guard let self, !self.model.presented, self.model.item?.id == shown else { return }
            panel.orderOut(nil)
            self.model.item = nil
        }
    }

    private func schedule(after delay: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func open() {
        guard let id = model.item?.id else { return }
        dismiss()
        NotchNotificationService.shared.open(id) { _ in }
    }

    private func makeView() -> NotchNotificationCardView {
        NotchNotificationCardView(model: model, open: { [weak self] in self?.open() },
                                  close: { [weak self] in self?.dismiss() })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = NotchPanel.normalLevel
        panel.collectionBehavior = NotchPanel.overlayCollectionBehavior
        let hosting = NSHostingView(rootView: makeView())
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        self.hosting = hosting
        self.panel = panel
        // Opening the island takes the card away rather than covering its page.
        islandSubscription = NotchService.shared.$expanded.removeDuplicates().sink { [weak self] expanded in
            if expanded { self?.dismiss() }
        }
        // Hovering holds the card; leaving gives it a short while more.
        hoverSubscription = model.$hovering.removeDuplicates().dropFirst().sink { [weak self] hovering in
            guard let self, self.model.presented else { return }
            if hovering {
                self.dismissWork?.cancel(); self.dismissWork = nil
            } else {
                self.model.duration = NotchNotificationCardLayout.durationAfterHover
                self.model.shownAt = Date()
                self.schedule(after: NotchNotificationCardLayout.durationAfterHover)
            }
        }
        return panel
    }
}
