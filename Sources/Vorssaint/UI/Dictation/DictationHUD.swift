// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

@MainActor
final class DictationHUD {
    private static let fadeDuration: TimeInterval = 0.18

    private let model = DictationHUDModel()
    private var meter = DictationHUDMeter()
    private var panel: OverlayPanel?
    private var screen: NSScreen?
    private var isVisible = false
    private var fadeGeneration = 0

    func show(_ phase: DictationPhase) {
        let strings = FeatureStrings.dictationControl(L10n.shared.language)
        guard let content = DictationHUDContent.make(for: phase, strings: strings) else { hide(); return }
        if case .failed = phase {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                                 userInfo: [.announcement: content.title,
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        let position = DictationHUDPosition.sanitized(UserDefaults.standard.string(forKey: DefaultsKey.dictationHUDPosition))
        guard position != .hidden else { hide(); return }
        if content.indicator != .level {
            model.transcript = nil
        } else if !isVisible || model.content?.indicator != .level {
            meter = DictationHUDMeter()
            model.levels = nil
            model.transcript = nil
            model.ready = false
        }
        model.position = position
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.content = content
        let panel = ensurePanel()
        layout(panel)
        guard !isVisible else { return }
        isVisible = true
        fadeGeneration += 1
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = Self.fadeDuration; panel.animator().alphaValue = 1 }
    }

    func showInputLevel(_ level: Float) {
        guard isVisible, model.content?.indicator == .level else { return }
        meter.append(level)
        if meter.expanded, model.levels != meter.history { model.levels = meter.history }
    }

    /// The microphone turns from pink to white once speech is being heard.
    func showRecordingReady() {
        guard isVisible, model.content?.indicator == .level, !model.ready else { return }
        model.ready = true
    }

    func showLiveTranscript(_ text: String?) {
        guard isVisible, model.content?.indicator == .level else { return }
        let next = Self.transcriptTail(text)
        if model.transcript != next { model.transcript = next }
    }

    nonisolated static func transcriptTail(_ text: String?) -> String? {
        // Each partial replaces the last one. Bound layout work even for long recordings.
        let tail = String((text ?? "").suffix(512)).trimmingCharacters(in: .whitespacesAndNewlines)
        return tail.isEmpty ? nil : tail
    }

    func hide() {
        guard isVisible, let panel else { return }
        isVisible = false; screen = nil; fadeGeneration += 1
        let gen = fadeGeneration
        NSAnimationContext.runAnimationGroup({ $0.duration = Self.fadeDuration; panel.animator().alphaValue = 0 }) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fadeGeneration == gen else { return }
                panel.orderOut(nil); self.model.content = nil; self.model.transcript = nil
            }
        }
    }

    private func ensurePanel() -> OverlayPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = false; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false; panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let hosting = NSHostingView(rootView: DictationHUDView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel
        return panel
    }

    private func layout(_ panel: OverlayPanel) {
        if screen == nil || !isVisible {
            screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
                ?? NSScreen.main ?? NSScreen.screens.first
        }
        guard let frame = screen?.visibleFrame else { return }
        panel.setFrame(model.position.panelFrame(in: frame), display: true)
    }
}

struct DictationHUDMeter {
    private var voicedSamples = 0
    private(set) var expanded = false
    private(set) var history = DictationLevelHistory()

    mutating func append(_ level: Float) {
        let level = level.isFinite ? level : 0
        // A single loud sample takes six ticks to decay below -46 dB. Require 200 ms at 30 Hz.
        if !expanded {
            voicedSamples = level >= 0.21 ? voicedSamples + 1 : 0
            expanded = voicedSamples >= 7
        }
        // The recorder stops publishing when it reaches zero.
        if level <= 0 { history.reset() }
        else { history.append((level - 0.13) * 1.5) }
    }
}

extension DictationHUDPosition {
    static let pillHeight: CGFloat = 40
    static let inset: CGFloat = 16

    // The transparent area accommodates the transcript and shadows. Anchor the pill itself.
    func panelFrame(in screen: CGRect) -> CGRect {
        guard self != .hidden else { return .zero }
        let bounds = screen.insetBy(dx: 12, dy: 12)
        let width = min(420 + 2 * Self.inset, bounds.width)
        let height = Self.pillHeight + 10 + 96 + 2 * Self.inset
        let x = self == .left ? bounds.minX : self == .right ? bounds.maxX - width : bounds.midX - width / 2
        let y: CGFloat = switch self {
        case .bottom: bounds.minY
        case .top: bounds.maxY - height
        default: bounds.midY - Self.inset - Self.pillHeight / 2
        }
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }

    fileprivate var alignment: Alignment {
        switch self {
        case .top: .top
        case .left: .bottomLeading
        case .right: .bottomTrailing
        default: .bottom
        }
    }
}

@MainActor
private final class DictationHUDModel: ObservableObject {
    @Published var content: DictationHUDContent?
    @Published var levels: DictationLevelHistory?
    @Published var transcript: String?
    @Published var position = DictationHUDPosition.defaultValue
    @Published var reduceMotion = false
    @Published var ready = false
}

private struct DictationHUDView: View {
    @ObservedObject var model: DictationHUDModel

    var body: some View {
        if let content = model.content {
            let below = model.position == .top
            ZStack(alignment: model.position.alignment) {
                if let transcript = model.transcript {
                    DictationTranscript(text: transcript, reduceMotion: model.reduceMotion)
                        .transition(model.reduceMotion ? .opacity : .opacity.combined(with: .scale(
                            scale: 0.94, anchor: below ? .top : .bottom)))
                        .padding(below ? .top : .bottom, DictationHUDPosition.pillHeight + 10)
                }
                status(content)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(content.title)
                    .accessibilityHint(content.detail ?? "")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.position.alignment)
            .padding(DictationHUDPosition.inset)
            .foregroundStyle(.white)
            .colorScheme(.dark)
            .animation(.easeOut(duration: 0.17), value: model.transcript != nil)
        }
    }

    @ViewBuilder
    private func status(_ content: DictationHUDContent) -> some View {
        if content.tone == .failure {
            HStack(spacing: 10) {
                Image(systemName: content.symbolName).foregroundStyle(.orange)
                Text(content.title).font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(DictationGlass())
        } else {
            let working = content.indicator == .progress
            let width: CGFloat = working ? 66 : model.levels == nil ? DictationHUDPosition.pillHeight : 150
            let microphone = Image(systemName: content.symbolName)
                .foregroundStyle(model.ready ? Color.white : Color.pink)
                .animation(model.reduceMotion ? nil : .easeOut(duration: 0.2), value: model.ready)
            ZStack {
                if working {
                    Image(systemName: model.reduceMotion ? content.symbolName : "waveform")
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !model.reduceMotion)
                } else if let levels = model.levels {
                    HStack(spacing: 8) {
                        microphone.font(.system(size: 13, weight: .semibold))
                        waveform(levels)
                    }
                } else {
                    microphone
                }
            }
            .font(.system(size: 17, weight: .medium))
            .frame(width: width, height: DictationHUDPosition.pillHeight)
            .clipShape(Capsule())
            .background(DictationGlass())
            .id(model.reduceMotion ? width : 0)
            .transition(.opacity)
            .animation(model.reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.35, dampingFraction: 0.82),
                       value: width)
        }
    }

    private func waveform(_ levels: DictationLevelHistory) -> some View {
        // Mirror recent samples out from the center, tapering toward the ends.
        let center = levels.bars.count - 1
        return HStack(spacing: 3) {
            ForEach(0..<(2 * center + 1), id: \.self) { index in
                let distance = abs(index - center)
                let amplitude = CGFloat(levels.bars[center - distance])
                let scale = (1 - CGFloat(distance) * 0.065) * (index.isMultiple(of: 2) ? 1 : 0.73)
                Capsule().frame(width: 3, height: 3 + 23 * amplitude * scale)
                    .opacity(0.6 + 0.4 * amplitude)
            }
        }
        .animation(model.reduceMotion ? nil : .linear(duration: 0.08), value: levels)
    }
}

private struct DictationTranscript: View {
    let text: String
    let reduceMotion: Bool
    @State private var height: CGFloat = 18

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 14, weight: .medium))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = min($0, 76) }
            .frame(height: height, alignment: .bottom)
            .mask {
                LinearGradient(stops: [
                    .init(color: .white.opacity(height >= 76 ? 0.08 : 1), location: 0),
                    .init(color: .white, location: 0.32)
                ], startPoint: .top, endPoint: .bottom)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(DictationGlass())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: height)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: text)
    }
}

private struct DictationGlass: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .circular)
        shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(LinearGradient(colors: [.black.opacity(0.48), .black.opacity(0.72)],
                                               startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 7, y: 3)
    }
}
