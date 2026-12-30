// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import SwiftUI

/// Presents a scannable, locally generated QR code for copied clipboard text
/// inside a lightweight floating panel. Mirrors `QRResultController`: stays
/// non-activating so the previous app keeps focus, renders on a white card so
/// phone cameras scan cleanly in Dark Mode, and dismisses on Escape or a click
/// outside.
final class ClipboardQRCodeController {
    static let shared = ClipboardQRCodeController()

    private var panel: ClipboardQRCodePanel?
    private var keyMonitor: Any?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var presentationGeneration = 0

    private init() {}

    /// Reads the current general pasteboard text on the shared serial lane so
    /// a stalled pasteboard provider never blocks the main thread.
    func showForCurrentPasteboard() {
        GeneralPasteboardAccess.shared.async({
            NSPasteboard.general.string(forType: .string)
        }, then: { [weak self] text in
            guard let self else { return }
            let strings = FeatureStrings.clipboardQRCode(L10n.shared.language)
            guard let text else {
                QuickToolHUD.show(icon: "qrcode", message: strings.noText)
                return
            }
            self.show(text: text)
        })
    }

    func show(text: String) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.show(text: text) }
            return
        }

        let qrStrings = FeatureStrings.clipboardQRCode(L10n.shared.language)
        switch ClipboardQRCodeSupport.validate(text) {
        case .invalid(.empty):
            QuickToolHUD.show(icon: "qrcode", message: qrStrings.noText)
            return
        case .invalid(.tooLong):
            QuickToolHUD.show(icon: "qrcode", message: qrStrings.tooLong)
            return
        case .valid:
            break
        }

        presentationGeneration &+= 1
        let generation = presentationGeneration
        let anchor = NSEvent.mouseLocation

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = ClipboardQRCodeSupport.generateImage(for: text)
            DispatchQueue.main.async {
                guard let self, self.presentationGeneration == generation else { return }
                guard let image else {
                    let strings = FeatureStrings.clipboardQRCode(L10n.shared.language)
                    QuickToolHUD.show(icon: "qrcode", message: strings.tooLong)
                    return
                }
                self.present(image: image, text: text, near: anchor)
            }
        }
    }

    func close() {
        presentationGeneration &+= 1
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }

    private func present(image: CGImage, text: String, near anchor: CGPoint) {
        close()

        let language = L10n.shared.language
        let content = ClipboardQRCodeView(
            image: image,
            payload: text,
            qrStrings: FeatureStrings.clipboardQRCode(language),
            closeTitle: L10n.shared.s.menuClose,
            copyImage: { [weak self] completion in
                self?.copyQRImage(image, completion: completion)
            },
            close: { [weak self] in
                self?.close()
            }
        )
        let host = NSHostingController(rootView: content)
        host.view.layoutSubtreeIfNeeded()
        let size = host.view.fittingSize

        let panel = ClipboardQRCodePanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = host
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                                    .transient, .ignoresCycle]

        let visible = NSScreen.pointerVisibleFrame
        var origin = CGPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height - 18)
        origin.x = min(max(origin.x, visible.minX + 12), visible.maxX - size.width - 12)
        origin.y = min(max(origin.y, visible.minY + 12), visible.maxY - size.height - 12)
        panel.setFrame(CGRect(origin: origin, size: size), display: false)
        self.panel = panel

        installMonitors(for: panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    private func copyQRImage(_ image: CGImage, completion: @escaping (Bool) -> Void) {
        GeneralPasteboardAccess.shared.async({
            guard let pngData = ClipboardQRCodeSupport.pngData(from: image) else { return false }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            return pasteboard.setData(pngData, forType: .png)
        }, then: completion)
    }

    private func installMonitors(for panel: NSPanel) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.window === panel else { return event }
            if Int(event.keyCode) == kVK_Escape {
                self?.close()
                return nil
            }
            return event
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            if event.window !== self?.panel { self?.close() }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            self?.close()
        }
    }
}

/// A non-activating panel that can still take key focus so Escape, buttons and
/// selectable preview text respond without pulling the whole app forward.
private final class ClipboardQRCodePanel: OverlayPanel {
    override var canBecomeKey: Bool { true }
}

private struct ClipboardQRCodeView: View {
    let image: CGImage
    let payload: String
    let qrStrings: ClipboardQRCodeStrings
    let closeTitle: String
    let copyImage: (@escaping (Bool) -> Void) -> Void
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "qrcode")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(qrStrings.panelTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(closeTitle)
                .accessibilityLabel(closeTitle)
            }

            HStack {
                Spacer(minLength: 0)
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 224, height: 224)
                    .padding(6)
                    .background(Color.white,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
                    )
                Spacer(minLength: 0)
            }

            ScrollView(.vertical) {
                Text(payload)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
            }
            .frame(maxHeight: 72)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )

            Text(qrStrings.scanHint)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    copyImage { success in
                        guard success else {
                            NSSound.beep()
                            return
                        }
                        copied = true
                    }
                } label: {
                    Label(copied ? qrStrings.imageCopied : qrStrings.copyImage,
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
                Button(closeTitle, action: close)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 300)
        .background(.regularMaterial,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
