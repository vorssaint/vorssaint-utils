// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Floating HUD that shows which files are held for a move (after ⌘X) and then
/// confirms the move (after ⌘V). Lives in a borderless panel managed by
/// `FinderCutPaste`.
struct CutFeedbackView: View {
    @EnvironmentObject private var service: FinderCutPaste
    @ObservedObject private var l10n = L10n.shared

    private let maxRows = 5

    var body: some View {
        Group {
            if let result = service.lastResult {
                resultBody(result)
            } else if let progress = service.moveProgress {
                movingBody(progress)
            } else {
                markedBody
            }
        }
        .padding(14)
        .frame(width: 286)
        .background(HUDBackdrop(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                // Decoration only: a hit-testable shape here swallows the
                // drag handle's first click.
                .allowsHitTesting(false)
        )
        .overlayPreferenceValue(CutCancelButtonBoundsKey.self) { anchor in
            GeometryReader { proxy in
                CutPanelDragHandle(interactiveRects: anchor.map { [proxy[$0]] } ?? [])
            }
        }
        .animation(.easeOut(duration: 0.18), value: service.marked)
        .animation(.easeOut(duration: 0.18), value: service.lastResult)
    }

    // MARK: Marked for move

    private var markedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "scissors")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(l10n.s.cutReadyTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(service.marked.count)")
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                    .foregroundStyle(.orange)
                Button {
                    service.cancelPendingCut()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(l10n.s.cutCancel)
                .accessibilityLabel(l10n.s.cutCancel)
                .anchorPreference(key: CutCancelButtonBoundsKey.self, value: .bounds) { $0 }
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(service.marked.prefix(maxRows)) { item in
                    HStack(spacing: 7) {
                        Image(nsImage: item.icon)
                            .resizable().frame(width: 17, height: 17)
                        Text(item.name)
                            .font(.system(size: 12))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                if service.marked.count > maxRows {
                    Text("+\(service.marked.count - maxRows)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 24)
                }
            }

            HStack(spacing: 6) {
                ShortcutCaps(keys: ["⌘", "V"])
                Text(l10n.s.cutReadyHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 1)
        }
    }

    // MARK: Moving (cross-volume, issue #168)

    private func movingBody(_ progress: FinderCutPaste.MoveProgress) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.forward.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.blue)
                Text(l10n.s.cutMovingTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if progress.total > 1 {
                    Text(String(format: l10n.s.cutMovingCountFormat,
                                CutPasteProgressSupport.displayPosition(completed: progress.completed,
                                                                        total: progress.total),
                                progress.total))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            Text(progress.currentName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    // MARK: Move confirmed

    private func resultBody(_ result: FinderCutPaste.MoveResult) -> some View {
        HStack(spacing: 10) {
            Image(systemName: result.failed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(result.failed == 0 ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.s.cutDoneTitle)
                    .font(.system(size: 13, weight: .semibold))
                Text(movedText(result.moved))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                if result.failed > 0 {
                    Text(l10n.s.cutSomeFailed)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func movedText(_ count: Int) -> String {
        count == 1 ? l10n.s.cutMovedSingular : String(format: l10n.s.cutMovedPluralFormat, count)
    }
}

/// Where the cancel button sits inside the card, so the drag handle can leave
/// that spot to SwiftUI. Resolved against the card's own geometry by the
/// overlay, which is also the handle's coordinate space.
private struct CutCancelButtonBoundsKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Transparent AppKit handle over the card that starts AppKit's own window
/// drag. The card is shown while Finder has focus, so a SwiftUI drag gesture
/// or the material view would either fight the moving window or swallow the
/// first click; this view accepts that first click and lets the window
/// background-drag from there, without activating Vorssaint or taking focus
/// from Finder. Clicks inside `interactiveRects` (the cancel button) pass
/// through to the SwiftUI controls underneath.
private struct CutPanelDragHandle: NSViewRepresentable {
    var interactiveRects: [CGRect]

    func makeNSView(context: Context) -> HandleView {
        let view = HandleView()
        view.interactiveRects = interactiveRects
        return view
    }

    func updateNSView(_ view: HandleView, context: Context) {
        view.interactiveRects = interactiveRects
    }

    final class HandleView: NSView {
        var interactiveRects: [CGRect] = []

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            let local = superview.map { convert(point, from: $0) } ?? point
            guard !interactiveRects.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(local) }) else {
                return nil
            }
            return super.hitTest(point)
        }
    }
}
