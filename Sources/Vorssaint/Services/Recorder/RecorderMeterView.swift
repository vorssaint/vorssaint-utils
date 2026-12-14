// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Shares the excluded recording panel. A stopped stream and a stream
/// delivering digital silence have different warnings.
final class RecorderMeterView: NSView {
    private let levels: RecorderAudioLevels
    private var timer: Timer?
    private var rows: [(icon: NSImageView, bar: NSView, name: String)] = []

    init(levels: RecorderAudioLevels) {
        self.levels = levels
        super.init(frame: NSRect(x: 83, y: 0, width: levels.sources.isEmpty ? 0 : 70, height: 32))
        let strings = FeatureStrings.recorder(L10n.shared.language)
        for (index, source) in levels.sources.enumerated() {
            let name = source == .system ? strings.systemAudioTrackLabel : strings.microphoneTrackLabel
            let y: CGFloat = levels.sources.count == 1 ? 16 : (index == 0 ? 22 : 10)
            let icon = NSImageView(frame: NSRect(x: 0, y: y - 6, width: 14, height: 12))
            icon.image = NSImage(systemSymbolName: source == .system ? "speaker.wave.2.fill" : "mic.fill",
                                 accessibilityDescription: name)
            icon.contentTintColor = .white
            addSubview(icon)
            let track = NSView(frame: NSRect(x: 18, y: y - 2, width: 48, height: 4))
            track.wantsLayer = true
            track.layer?.cornerRadius = 2
            track.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
            addSubview(track)
            let bar = NSView(frame: .zero)
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 2
            track.addSubview(bar)
            rows.append((icon, bar, name))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func start() {
        guard !rows.isEmpty, timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.update(self.levels.readings())
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        levels.reset()
        update(Array(repeating: .waiting, count: rows.count))
    }

    private func update(_ readings: [RecorderAudioLevels.Reading]) {
        for (row, reading) in zip(rows, readings) {
            var status = row.name
            var width: CGFloat = 0
            var tint = NSColor.white
            switch reading {
            case .waiting: break
            case .missing:
                status += " — " + RecorderProjectStrings.current.noSignal
                tint = .systemRed
            case .silent:
                status += " — " + RecorderProjectStrings.current.silence
                tint = .systemOrange
            case .signal(let peak):
                let db = 20 * log10(max(peak, 0.001))
                width = 48 * CGFloat(min(1, (db + 60) / 60))
                row.bar.layer?.backgroundColor = (peak >= 1 ? NSColor.systemRed : .systemGreen).cgColor
                if peak > 0 {
                    status += String(format: " %.0f dBFS", locale: MetricFormat.locale, 20 * log10(peak))
                }
            }
            row.icon.contentTintColor = tint
            row.icon.toolTip = status
            row.icon.setAccessibilityLabel(status)
            row.bar.frame = NSRect(x: 0, y: 0, width: width, height: 4)
        }
    }
}
