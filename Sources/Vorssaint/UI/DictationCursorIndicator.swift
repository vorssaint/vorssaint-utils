// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Compact, MacWhisper-style floating frosted capsule that smoothly glides
/// beside the mouse pointer while voice dictation is listening, transcribing,
/// or flashing a brief completion badge. Non-activating and click-through so
/// it never steals focus from the text field receiving the transcript.
final class DictationCursorIndicator {
    static let shared = DictationCursorIndicator()

    enum FeedbackAccent: Equatable, Sendable {
        case success
        case neutral
        case error
    }

    enum Phase: Equatable, Sendable {
        case hidden
        case listening
        case transcribing
        case feedback(icon: String, message: String, accent: FeedbackAccent)
    }

    private let model = DictationCursorIndicatorModel()
    private var panel: NSPanel?
    private var hostingController: NSHostingController<DictationCursorIndicatorView>?
    private var trackingTimer: Timer?
    private var dismissWork: DispatchWorkItem?
    private var generation: UInt64 = 0
    private var currentOrigin: CGPoint?

    private init() {}

    func showListening(elapsedSeconds: Int = 0) {
        onMain {
            self.dismissWork?.cancel()
            self.dismissWork = nil
            self.generation &+= 1
            self.model.phase = .listening
            self.model.elapsedSeconds = max(0, elapsedSeconds)
            self.model.livePreviewText = ""
            self.model.detectedLanguageCode = nil
            self.presentOrUpdate(snapToCursorIfHidden: true)
        }
    }

    func updateLivePreview(text: String, languageCode: String?) {
        onMain {
            guard self.model.phase == .listening else { return }
            self.model.livePreviewText = text
            self.model.detectedLanguageCode = languageCode
        }
    }

    func updateListening(level: Float, elapsedSeconds: Int) {
        onMain {
            guard self.model.phase == .listening else { return }
            self.model.targetLevel = min(1, max(0, level))
            self.model.elapsedSeconds = max(0, elapsedSeconds)
        }
    }

    func updateLevel(_ level: Float) {
        onMain {
            guard self.model.phase == .listening else { return }
            self.model.targetLevel = min(1, max(0, level))
        }
    }

    func updateElapsed(seconds: Int) {
        onMain {
            guard self.model.phase == .listening else { return }
            self.model.elapsedSeconds = max(0, seconds)
        }
    }

    func showTranscribing() {
        onMain {
            self.dismissWork?.cancel()
            self.dismissWork = nil
            self.generation &+= 1
            self.model.targetLevel = 0
            self.model.livePreviewText = ""
            self.model.detectedLanguageCode = nil
            self.model.phase = .transcribing
            self.presentOrUpdate(snapToCursorIfHidden: true)
        }
    }

    func showFeedback(icon: String,
                      message: String,
                      accent: FeedbackAccent,
                      duration: TimeInterval = 1.05) {
        onMain { [weak self] in
            guard let self else { return }
            self.dismissWork?.cancel()
            self.generation &+= 1
            let activeGeneration = self.generation
            self.model.targetLevel = 0
            self.model.livePreviewText = ""
            self.model.detectedLanguageCode = nil
            self.model.phase = .feedback(icon: icon, message: message, accent: accent)
            self.presentOrUpdate(snapToCursorIfHidden: true)

            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == activeGeneration else { return }
                self.fadeOutAndHide()
            }
            self.dismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func hideImmediately() {
        onMain {
            self.dismissWork?.cancel()
            self.dismissWork = nil
            self.generation &+= 1
            self.stopTrackingTimer()
            self.model.phase = .hidden
            self.model.targetLevel = 0
            self.model.smoothedLevel = 0
            self.model.livePreviewText = ""
            self.model.detectedLanguageCode = nil
            self.currentOrigin = nil
            self.panel?.orderOut(nil)
        }
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    // MARK: - Window & Cursor Tracking

    private func presentOrUpdate(snapToCursorIfHidden: Bool) {
        let panel = ensurePanel()
        let wasVisible = panel.isVisible && panel.alphaValue > 0.05
        let size = measuredPanelSize()
        let targetOrigin = desiredOrigin(for: size)

        if !wasVisible && snapToCursorIfHidden || currentOrigin == nil {
            currentOrigin = targetOrigin
            panel.setFrame(CGRect(origin: targetOrigin, size: size), display: true)
        } else if let origin = currentOrigin {
            panel.setFrame(CGRect(origin: origin, size: size), display: true)
        }

        startTrackingTimerIfNeeded()

        if !wasVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }

    private func fadeOutAndHide() {
        dismissWork = nil
        guard let panel, panel.isVisible else {
            stopTrackingTimer()
            model.phase = .hidden
            currentOrigin = nil
            return
        }
        let dismissedGeneration = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.generation == dismissedGeneration else { return }
            self.stopTrackingTimer()
            self.model.phase = .hidden
            self.model.targetLevel = 0
            self.model.smoothedLevel = 0
            self.model.livePreviewText = ""
            self.model.detectedLanguageCode = nil
            self.currentOrigin = nil
            panel.orderOut(nil)
        })
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.sharingType = .none
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
        ]
        let host = NSHostingController(rootView: DictationCursorIndicatorView(model: model))
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = host
        self.hostingController = host
        self.panel = panel
        return panel
    }

    private func measuredPanelSize() -> CGSize {
        if let host = hostingController {
            host.view.layoutSubtreeIfNeeded()
            let fitting = host.view.fittingSize
            if fitting.width > 20, fitting.height > 16 {
                return CGSize(width: ceil(fitting.width), height: ceil(fitting.height))
            }
        }
        switch model.phase {
        case .listening:
            return CGSize(width: 120, height: 34)
        case .transcribing:
            return CGSize(width: 140, height: 34)
        case .feedback:
            return CGSize(width: 122, height: 34)
        case .hidden:
            return CGSize(width: 120, height: 34)
        }
    }

    private func desiredOrigin(for size: CGSize) -> CGPoint {
        let pointer = NSEvent.mouseLocation
        let screenFrame = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return AudioTranscriptionSupport.dictationCursorPillOrigin(
            pointer: pointer,
            panelSize: size,
            visibleFrame: screenFrame
        )
    }

    private func startTrackingTimerIfNeeded() {
        guard trackingTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer
    }

    private func stopTrackingTimer() {
        trackingTimer?.invalidate()
        trackingTimer = nil
    }

    private func tick() {
        guard let panel, panel.isVisible else { return }

        // Smooth animation phase and responsive voice level envelope.
        model.wavePhase += 0.13
        if model.wavePhase > .pi * 200 {
            model.wavePhase.formTruncatingRemainder(dividingBy: .pi * 2)
        }
        let attack: Float = model.targetLevel > model.smoothedLevel ? 0.45 : 0.16
        model.smoothedLevel += (model.targetLevel - model.smoothedLevel) * attack

        // Gently glide the capsule beside the mouse cursor.
        let size = measuredPanelSize()
        let target = desiredOrigin(for: size)
        let current = currentOrigin ?? target
        let dx = target.x - current.x
        let dy = target.y - current.y
        let next: CGPoint
        if abs(dx) < 0.4, abs(dy) < 0.4 {
            next = target
        } else {
            let smoothing: CGFloat = 0.28
            next = CGPoint(x: current.x + dx * smoothing, y: current.y + dy * smoothing)
        }
        currentOrigin = next
        let newFrame = CGRect(origin: next, size: size)
        if abs(panel.frame.origin.x - newFrame.origin.x) > 0.15
            || abs(panel.frame.origin.y - newFrame.origin.y) > 0.15
            || abs(panel.frame.size.width - newFrame.size.width) > 0.5
            || abs(panel.frame.size.height - newFrame.size.height) > 0.5 {
            panel.setFrame(newFrame, display: false)
        }
    }
}

private final class DictationCursorIndicatorModel: ObservableObject {
    @Published var phase: DictationCursorIndicator.Phase = .hidden
    @Published var elapsedSeconds: Int = 0
    @Published var smoothedLevel: Float = 0
    @Published var wavePhase: Double = 0
    @Published var livePreviewText: String = ""
    @Published var detectedLanguageCode: String?
    var targetLevel: Float = 0
}

private struct DictationCursorIndicatorView: View {
    @ObservedObject var model: DictationCursorIndicatorModel

    private var accentColor: Color {
        switch model.phase {
        case .listening:
            return Color(red: 1.0, green: 0.34, blue: 0.42)
        case .transcribing:
            return Color(red: 0.54, green: 0.58, blue: 1.0)
        case .feedback(_, _, let accent):
            switch accent {
            case .success:
                return Color(red: 0.24, green: 0.86, blue: 0.56)
            case .neutral:
                return Color(red: 1.0, green: 0.76, blue: 0.34)
            case .error:
                return Color(red: 1.0, green: 0.40, blue: 0.42)
            }
        case .hidden:
            return .clear
        }
    }

    var body: some View {
        let strings = FeatureStrings.dictationOverlay(L10n.shared.language)

        HStack(spacing: 7) {
            switch model.phase {
            case .listening:
                listeningContent
            case .transcribing:
                transcribingContent(label: strings.pillTranscribing)
            case .feedback(let icon, let message, _):
                feedbackContent(icon: icon, message: message)
            case .hidden:
                EmptyView()
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(
            ZStack {
                Capsule(style: .continuous)
                    .fill(Color(nsColor: NSColor(calibratedWhite: 0.10, alpha: 0.90)))
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                accentColor.opacity(0.20),
                                Color.white.opacity(0.05),
                                Color.clear,
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.28),
                                accentColor.opacity(0.42),
                                Color.white.opacity(0.12),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        )
        .shadow(color: Color.black.opacity(0.32), radius: 8, x: 0, y: 4)
        .padding(4)
        .fixedSize()
    }

    private var listeningContent: some View {
        let pulse = 0.72 + 0.28 * sin(model.wavePhase * 0.9)
        let heights = AudioTranscriptionSupport.dictationWaveformBarHeights(
            level: model.smoothedLevel,
            phase: model.wavePhase,
            barCount: 7
        )
        return HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.30 * pulse))
                    .frame(width: 18, height: 18)
                Circle()
                    .fill(accentColor)
                    .frame(width: 12, height: 12)
                Image(systemName: "mic.fill")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundStyle(.white)
            }

            HStack(spacing: 2.2) {
                ForEach(Array(heights.enumerated()), id: \.offset) { _, norm in
                    RoundedRectangle(cornerRadius: 1.4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.52, blue: 0.60),
                                    Color(red: 1.0, green: 0.30, blue: 0.42),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.6, height: max(3.5, 16 * norm))
                }
            }
            .frame(height: 16)

            Text(MeetingRecorderSupport.elapsedLabel(seconds: model.elapsedSeconds))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.88))

            if let lang = model.detectedLanguageCode, lang == "he" || lang == "en" {
                Text(lang == "he" ? "עב" : "EN")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(accentColor.opacity(0.32))
                    )
            }

            if !model.livePreviewText.isEmpty {
                let isRTL = AudioTranscriptionSupport.isPredominantlyHebrew(model.livePreviewText)
                Text(model.livePreviewText)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: 220, alignment: isRTL ? .trailing : .leading)
                    .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            }
        }
    }

    private func transcribingContent(label: String) -> some View {
        let shimmer = 0.65 + 0.35 * sin(model.wavePhase * 1.1)
        return HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.24 * shimmer))
                    .frame(width: 18, height: 18)
                Image(systemName: "sparkles")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .scaleEffect(0.92 + 0.14 * shimmer)
            }

            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    let dotWave = 0.45 + 0.55 * (0.5 + 0.5 * sin(model.wavePhase * 1.4 - Double(index) * 0.9))
                    Circle()
                        .fill(accentColor.opacity(dotWave))
                        .frame(width: 3.5, height: 3.5)
                        .offset(y: -2.2 * (dotWave - 0.45))
                }
            }

            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
        }
    }

    private func feedbackContent(icon: String, message: String) -> some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.22))
                    .frame(width: 18, height: 18)
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(accentColor)
            }
            Text(message)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        }
    }
}
