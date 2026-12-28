// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Transparent content for a click-through panel or a system status button.
/// The two text fields update at line boundaries. Only the five small layers
/// receive spectrum updates, using the same audio tap as the island.
final class MenuBarLyricsView: NSView {
    private let wave = NotchEqualizerView(frame: .zero)
    private let headline = NSTextField(labelWithString: "")
    private let upcoming = NSTextField(labelWithString: "")
    private var tint: NotchArtworkTint?
    private var levels: AnyCancellable?
    private var motionObserver: NSObjectProtocol?
    private var color = NSColor.labelColor
    var pill = false {
        didSet {
            needsDisplay = true
            needsLayout = true
            restyle()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard pill else { return }
        let rect = bounds.insetBy(dx: 1, dy: bounds.height >= 28 ? 2 : 1)
        let capsule = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.black.setFill()
        capsule.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        capsule.lineWidth = 0.5
        capsule.stroke()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
        addSubview(wave)
        for label in [headline, upcoming] {
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.alignment = .natural
            label.setAccessibilityElement(false)
            addSubview(label)
        }
        motionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.restyle() }
        restyle()
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit {
        if let motionObserver { NSWorkspace.shared.notificationCenter.removeObserver(motionObserver) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        levels = nil
        guard window != nil else { wave.stop(); return }
        levels = NotchAudioLevelService.shared.$levels.sink { [weak self] in self?.updateWave($0) }
        restyle()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        let dark = pill || effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink: NSColor = dark ? .white : .black
        let source = tint.map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
            ?? NSColor(srgbRed: 0.12, green: 0.53, blue: 1, alpha: 1)
        // Keep the song's hue, with enough menu-bar ink to read pale covers.
        color = source.blended(withFraction: dark ? 0.58 : 0.43, of: ink) ?? ink
        headline.textColor = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? ink : color
        upcoming.textColor = ink.withAlphaComponent(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 0.90 : 0.66)
        updateWave(NotchAudioLevelService.shared.levels)
    }

    private func updateWave(_ values: [Double]?) {
        wave.configure(animates: window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                       bars: 5, barWidth: 2.2, height: 15, tint: color, levels: values)
    }

    func show(current: String, next: String?, tint: NotchArtworkTint?) {
        if self.tint != tint { self.tint = tint; restyle() }
        guard headline.stringValue != current || upcoming.stringValue != (next ?? "") else { return }
        headline.stringValue = current
        upcoming.stringValue = next ?? ""
        needsLayout = true
    }

    override func layout() {
        super.layout()
        if pill {
            let compact = bounds.width < 118
            let paired = !compact && !upcoming.stringValue.isEmpty && bounds.height >= 30 && bounds.width >= 162
            let top: CGFloat = paired ? 13 : 16
            let bottom: CGFloat = paired ? 11 : 0
            let base = floor((bounds.height - top - bottom) / 2)
            let x = compact ? (bounds.width - 19) / 2 : 10
            wave.frame = CGRect(x: x, y: bounds.midY - 8, width: 19, height: 16)
            headline.isHidden = compact
            upcoming.isHidden = !paired
            headline.font = .systemFont(ofSize: paired ? 11 : 11.5, weight: .semibold)
            upcoming.font = .systemFont(ofSize: 9, weight: .medium)
            headline.frame = CGRect(x: 34, y: base + bottom, width: max(0, bounds.width - 46), height: top)
            upcoming.frame = CGRect(x: 34, y: base, width: max(0, bounds.width - 46), height: bottom)
            return
        }
        let tall = bounds.height >= 27
        let paired = !upcoming.stringValue.isEmpty && bounds.height >= 21 && bounds.width >= 162
        let top: CGFloat = paired ? (tall ? 14 : 11) : 16
        let bottom: CGFloat = paired ? (tall ? 12 : 10) : 0
        let y = ((bounds.height - top - bottom) / 2).rounded(.down)
        let width = max(0, bounds.width - 33)
        wave.frame = CGRect(x: 5, y: bounds.midY - 8, width: 19, height: 16)
        headline.font = .systemFont(ofSize: paired ? (tall ? 11.5 : 10) : 12, weight: .semibold)
        upcoming.font = .systemFont(ofSize: tall ? 10 : 9, weight: .regular)
        headline.frame = CGRect(x: 28, y: y + bottom, width: width, height: top)
        upcoming.frame = CGRect(x: 28, y: y, width: width, height: bottom)
        upcoming.isHidden = !paired
    }
}
