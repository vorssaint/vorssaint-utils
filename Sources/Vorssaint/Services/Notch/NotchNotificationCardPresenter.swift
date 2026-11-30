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
    private var screen: NSScreen?
    private var menuBarHeight: CGFloat = 0
    private var placeWork: DispatchWorkItem?

    private init() {}

    /// Returns false when there is no screen to show it on.
    @discardableResult
    func show(_ item: NotchSystemNotification, style: NotchNotificationStyle, on screenFrame: CGRect,
              menuBarHeight: CGFloat) -> Bool {
        guard style.showsCard else { return false }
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
        self.screen = screen
        self.menuBarHeight = menuBarHeight
        panel.setFrame(frame(size: size, style: style, on: screen), display: true)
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

    private func frame(size: CGSize, style: NotchNotificationStyle, on screen: NSScreen) -> CGRect {
        NotchNotificationCardLayout.frame(for: style, size: size, screen: screen.frame, visible: screen.visibleFrame,
                                          menuBarHeight: menuBarHeight,
                                          openIsland: NotchService.shared.openIslandFrame).integral
    }

    private func placeAfterIslandMoves() {
        placeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            // A card under the pointer stays put: moving it would take the
            // pointer off the island, close it, and move the card back.
            guard let self, let panel = self.panel, panel.isVisible, !self.model.hovering,
                  let screen = self.screen else { return }
            let target = self.frame(size: panel.frame.size, style: self.model.style, on: screen)
            guard target != panel.frame else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        }
        placeWork = work
        // Long enough for the island's open spring to reach its size.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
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
        // The open island would lie over the card, so the card moves below
        // it, and back up once it closes; its size settles after the spring.
        islandSubscription = NotchService.shared.$expanded.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.placeAfterIslandMoves()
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
                self.placeAfterIslandMoves()
            }
        }
        return panel
    }
}
