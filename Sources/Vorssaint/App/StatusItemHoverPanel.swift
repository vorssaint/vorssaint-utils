// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What the hover tooltip shows: a headline (the sleep/keep-awake status,
/// same copy as the old plain-text tooltip) plus an optional table of live
/// metric readings (only present in sparkline/bar appearance modes, where
/// the menu bar itself no longer prints the number).
struct StatusItemHoverContent: Equatable {
    let symbolName: String
    let headline: String
    let rows: [MenuBarRenderer.HoverMetricRow]

    var isEmpty: Bool { headline.isEmpty }

    static let empty = StatusItemHoverContent(symbolName: "moon.zzz.fill", headline: "", rows: [])
}

/// A custom-drawn hover tooltip for the status item, replacing the system
/// tooltip (`NSView.toolTip`). The system tooltip's font size and styling
/// aren't configurable through any public API — this exists purely to make
/// the sparkline summary (current CPU/GPU/network values) readable at a
/// glance instead of squinting at the fixed small system tooltip text.
///
/// Styled as a miniature of the app's own popover (same `.popover` material,
/// same rounded card, same secondary-label/primary-label hierarchy) rather
/// than an oversized HUD, so it reads as part of this app instead of a
/// generic overlay.
final class StatusItemHoverPanel {
    private let panel: NSPanel
    private let container: NSStackView
    private let headerIcon: NSImageView
    private let headerLabel: NSTextField
    private let separator: NSBox
    private let rowsStack: NSStackView

    // `show(near:content:)` is called on every hover-poll tick (every 0.15s)
    // and every monitor refresh, almost always with identical content — the
    // values only actually change on the ~2s monitor cadence. Rebuilding
    // `rowsGrid` from scratch and re-measuring `container.fittingSize` on
    // every tick let Auto Layout settle on a slightly different width from
    // one tick to the next (freshly-inserted views vs. a fully-settled
    // pass), which — combined with the right-edge screen clamp below —
    // made the value column visibly alternate position several times a
    // second. Caching the last-applied content and its measured size and
    // skipping the rebuild/re-measure when nothing changed removes that
    // jitter entirely.
    private var lastAppliedContent: StatusItemHoverContent?
    private var lastContentSize: NSSize = .zero

    init() {
        let headerIcon = NSImageView()
        headerIcon.translatesAutoresizingMaskIntoConstraints = false
        headerIcon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        headerIcon.heightAnchor.constraint(equalToConstant: 14).isActive = true
        self.headerIcon = headerIcon

        let headerLabel = NSTextField(labelWithString: "")
        headerLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        headerLabel.textColor = .labelColor
        headerLabel.lineBreakMode = .byClipping
        self.headerLabel = headerLabel

        let headerStack = NSStackView(views: [headerIcon, headerLabel])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 6

        let separator = NSBox()
        separator.boxType = .separator
        self.separator = separator

        // Each row is its own tight icon+label+value stack rather than a
        // shared grid column. A grid's column width is the widest cell
        // across every row, so the Net row's value (whose length changes
        // with throughput, e.g. "↓12K ↑301K" vs "↓658K ↑301K") kept
        // resizing the value column out from under the other rows — moving
        // their values even though those rows' own content never changed.
        // Per-row stacks make each row's layout depend only on its own
        // content, so the value sits immediately after its label and stays
        // there regardless of what any other row is doing.
        let rowsStack = NSStackView()
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 3
        self.rowsStack = rowsStack

        let stack = NSStackView(views: [headerStack, separator, rowsStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.container = stack

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        background.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: background.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -9),
        ])

        let panel = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Above the menu bar and everything else, like a real tooltip.
        panel.level = .popUpMenu
        // Never intercepts the hover it's displaying for, or its own
        // mouseExited would immediately hide it the instant it appears.
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = background
        self.panel = panel
    }

    var isVisible: Bool { panel.isVisible }

    /// Shows the panel below `buttonScreenFrame` (the status item button's
    /// frame converted to screen coordinates), left-edge anchored to it.
    /// Anchoring by center instead would shift the panel horizontally on
    /// every refresh as the live values change width (e.g. "CPU 8%" vs
    /// "CPU 46%") — a distracting wobble while the values it's meant to be
    /// read are updating. A fixed left edge only ever grows/shrinks to the
    /// right, so the panel itself stays put — except when that would run
    /// past the right edge of the screen, which a status item near the end
    /// of a crowded menu bar does routinely; that case pulls the panel back
    /// onto screen instead.
    func show(near buttonScreenFrame: NSRect, content: StatusItemHoverContent) {
        guard !content.isEmpty else { return }
        let contentSize: NSSize
        if content == lastAppliedContent {
            contentSize = lastContentSize
        } else {
            apply(content)
            container.layoutSubtreeIfNeeded()
            let fittingSize = container.fittingSize
            contentSize = NSSize(width: fittingSize.width + 24, height: fittingSize.height + 18)
            lastAppliedContent = content
            lastContentSize = contentSize
        }
        var x = buttonScreenFrame.minX
        var y = buttonScreenFrame.minY - contentSize.height - 4
        if let screenFrame = (NSScreen.screens.first { $0.frame.contains(buttonScreenFrame.origin) }
                              ?? NSScreen.main)?.visibleFrame {
            x = min(x, screenFrame.maxX - contentSize.width)
            x = max(x, screenFrame.minX)
            y = max(y, screenFrame.minY)
        }
        panel.setFrame(NSRect(x: x, y: y, width: contentSize.width, height: contentSize.height),
                       display: true)
        panel.orderFront(nil)
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func apply(_ content: StatusItemHoverContent) {
        let headerConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor]))
        headerIcon.image = NSImage(systemSymbolName: content.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(headerConfiguration)
        headerLabel.stringValue = content.headline

        for rowView in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(rowView)
            rowView.removeFromSuperview()
        }
        separator.isHidden = content.rows.isEmpty

        let rowIconConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.secondaryLabelColor]))
        let labelFont = NSFont.systemFont(ofSize: 11, weight: .regular)
        // Fixed to the widest of this row set's labels (a short, constant
        // vocabulary — "CPU"/"GPU"/"RAM"/"Net"/"DSK" — that never changes
        // between ticks) so every value starts at the same x position and
        // the rows read as a tidy column instead of a ragged one. Unlike
        // the old grid column, this width is never driven by the *value*
        // text, so a changing network reading can't perturb it.
        let labelWidth = content.rows
            .map { ($0.label as NSString).size(withAttributes: [.font: labelFont]).width }
            .max().map { ceil($0) } ?? 0
        for row in content.rows {
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: row.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(rowIconConfiguration)
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.widthAnchor.constraint(equalToConstant: 12).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 12).isActive = true

            let label = NSTextField(labelWithString: row.label)
            label.font = labelFont
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true

            let value = NSTextField(labelWithString: row.value)
            value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            value.textColor = .labelColor

            let rowView = NSStackView(views: [icon, label, value])
            rowView.orientation = .horizontal
            rowView.alignment = .centerY
            rowView.spacing = 6
            rowView.setCustomSpacing(10, after: label)
            rowsStack.addArrangedSubview(rowView)
        }
    }
}
