// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// When the menu can be measured, keep the pill next to the island.
/// Without Accessibility only the system-managed right slot is safe.
final class MenuBarLyricsController: NSObject {
    static let shared = MenuBarLyricsController()
    private var item: NSStatusItem?
    private var strip: NSPanel?
    private(set) var left = false
    private var measured = false
    private(set) var needsRoom = false
    var windowNumber: Int { strip?.windowNumber ?? -1 }
    private var lastLines: (current: String, next: String?, tint: NotchArtworkTint?)?

    private func requestRoom(_ needed: Bool) {
        guard needsRoom != needed else { return }
        needsRoom = needed
        DispatchQueue.main.async { NotchService.shared.lyricsVisibilityChanged() }
    }

    func yield(to island: CGRect) {
        guard let strip else { return }
        if left ? strip.frame.maxX + 8 > island.minX : strip.frame.minX - 8 < island.maxX { place(nil) }
    }

    func place(_ frame: CGRect?) {
        guard needsRoom, let frame, let lines = lastLines else {
            if let strip {
                strip.orderOut(nil)
                strip.contentView = nil
                self.strip = nil
                content = nil
            }
            return
        }
        if strip == nil {
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.isExcludedFromWindowsMenu = true
            panel.collectionBehavior = [.stationary, .ignoresCycle, .canJoinAllSpaces]
            // Keep all menu extras and dropdown menus above the lyrics.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
            panel.sharingType = NotchSupport.showsInCaptures() ? .readOnly : .none
            let view = MenuBarLyricsView(frame: CGRect(origin: .zero, size: frame.size))
            view.pill = !left
            view.autoresizingMask = [.width, .height]
            panel.contentView = view
            content = view
            strip = panel
        }
        guard let strip else { return }
        if strip.frame != frame { strip.setFrame(frame, display: true) }
        content?.show(current: lines.current, next: lines.next, tint: lines.tint)
        if !strip.isVisible { strip.orderFrontRegardless() }
    }
    private var content: MenuBarLyricsView?
    private var subscriptions = Set<AnyCancellable>()
    private var boundary: Timer?
    private var previewEnd: Timer?
    private var enabled = false
    private let player = NotchMusicService.shared
    private let lyrics = NotchLyricsService.shared

    private override init() { super.init() }

    func sync(enabled: Bool) {
        guard enabled else { stop(); return }
        let preference = UserDefaults.standard.bool(forKey: DefaultsKey.notchLyricsOnLeft)
        let useMeasurement = preference || AXIsProcessTrusted()
        if preference != left || measured != useMeasurement {
            removeItem()
            left = preference
            measured = useMeasurement
        }
        if !self.enabled {
            self.enabled = true
            player.$playback.removeDuplicates().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.syncSong() }.store(in: &subscriptions)
            lyrics.objectWillChange.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.render() }.store(in: &subscriptions)
            player.$artworkTint.removeDuplicates().receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.render() }.store(in: &subscriptions)
        }
        syncSong()
    }

    func stop() {
        guard enabled else { return }
        enabled = false
        subscriptions.removeAll()
        previewEnd?.invalidate()
        previewEnd = nil
        removeItem()
        lyrics.setStripVisible(false, playback: player.playback)
    }

    private func syncSong() {
        guard enabled else { return }
        let playback = player.playback
        lyrics.setStripVisible(playback?.isPlaying == true, playback: playback)
        render()
    }

    /// Let someone check spacing and contrast without playing music or
    /// enabling online lookup. A real track always takes precedence.
    func preview() {
        guard enabled, player.playback?.isPlaying != true else { return }
        previewEnd?.invalidate()
        previewEnd = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            self?.previewEnd = nil
            self?.render()
        }
        render()
    }

    private func render() {
        guard enabled else { return }
        boundary?.invalidate()
        boundary = nil
        guard let playback = player.playback, playback.isPlaying else {
            guard previewEnd != nil else { removeItem(); return }
            display(current: "The city lights are drifting by", next: "And morning feels so close",
                    tint: nil)
            return
        }
        previewEnd?.invalidate()
        previewEnd = nil
        let title = playback.track.title ?? FeatureStrings.radialMenu(L10n.shared.language).mediaNowPlaying
        let now = Date()
        var current = title
        var next = playback.track.artist
        if let timed = lyrics.syncedLyrics(for: playback) {
            let pair = timed.menuLines(at: playback.position(at: now), offset: lyrics.offset)
            current = pair.current ?? title
            next = pair.next ?? (pair.current == nil ? playback.track.artist : nil)
            if let date = timed.changeDates(for: playback, offset: lyrics.offset, from: now).dropFirst().first,
               date < .distantFuture {
                let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] timer in
                    guard let self, self.boundary === timer else { return }
                    self.render()
                }
                boundary = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        display(current: current, next: next, tint: player.artworkTint)
    }

    private func display(current: String, next: String?, tint: NotchArtworkTint?) {
        if measured {
            lastLines = (current, next, tint)
            requestRoom(true)
            content?.show(current: current, next: next, tint: tint)
            return
        }
        if item == nil {
            let width = min(222, max(148, ((NSScreen.main?.frame.width ?? 1440) * 0.14).rounded()))
            let status = NSStatusBar.system.statusItem(withLength: width)
            item = status
            status.autosaveName = "VorssaintMenuLyrics"
            status.behavior = []
            status.isVisible = true
            guard let button = status.button else { removeItem(); return }
            button.target = self
            button.action = #selector(openPlayer)
            button.identifier = NSUserInterfaceItemIdentifier("VorssaintMenuLyrics")
            let view = MenuBarLyricsView(frame: button.bounds)
            view.pill = true
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
            content = view
        }
        content?.show(current: current, next: next, tint: tint)
        if let button = item?.button {
            let label = [current, next].compactMap { $0 }.joined(separator: "\n")
            if button.toolTip != label {
                button.toolTip = label
                button.setAccessibilityLabel(label)
            }
        }
    }

    @objc private func openPlayer() {
        guard enabled, NotchLyricsSupport.compactEnabled() else { return }
        NotchService.shared.open(.music)
    }

    private func removeItem() {
        boundary?.invalidate()
        boundary = nil
        requestRoom(false)
        lastLines = nil
        place(nil)
        content?.removeFromSuperview()
        content = nil
        if let item {
            self.item = nil
            NSStatusBar.system.removeStatusItem(item)
        }
    }
}
