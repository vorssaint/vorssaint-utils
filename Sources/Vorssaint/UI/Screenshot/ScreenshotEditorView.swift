// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI
import UniformTypeIdentifiers

/// Screenshot annotation editor with a tool rail, actions, contextual styles
/// and a shared renderer for the canvas and exported image.
struct ScreenshotEditorView: View {
    @ObservedObject var model: ScreenshotEditorModel
    let controller: ScreenshotEditorController
    var inlineContext: ScreenshotInlineEditorContext? = nil
    @ObservedObject private var l10n = L10n.shared
    @StateObject private var keyboard = ScreenshotShortcutContext()

    @FocusState private var textFieldFocused: Bool
    @State private var expansionDragZoom: CGFloat?
    @State private var dragInFlight = false
    @State private var drag = ScreenshotSupport.EditorDrag()
    @State private var dragCanvasArea: CGSize?
    @State private var appeared = false
    @State private var inlineDockAppeared = false
    @State private var inlineDockSize = CGSize(width: 720, height: 92)
    @State private var backdropPopoverShown = false
    @State private var watermarkPopoverShown = false
    @State private var hoveredTool: ScreenshotSupport.Tool?
    @State private var railColumnHeight = CGFloat.infinity
    @State private var footerHeight = ScreenshotSupport.editorWrappedFooterHeight
    @State private var toolOptionsShown = false
    @State private var sharing = false
    @State private var sharedRecord: ScreenshotShareRecord?
    @State private var shareAnchor = ShelfSharePickerAnchor.Anchor()
    @AppStorage(DefaultsKey.screenshotToolOrder) private var toolOrderRaw =
        ScreenshotSupport.Tool.defaultOrderStorage
    @AppStorage(DefaultsKey.screenshotToolShortcuts) private var bindingsRaw = ""
    @AppStorage(DefaultsKey.screenshotToolShortcutsEnabled) private var toolShortcutsEnabled = true
    @AppStorage(DefaultsKey.screenshotSharingEnabled) private var sharingEnabled = true
    @AppStorage(DefaultsKey.shelfEnabled) private var shelfEnabled = false
    @AppStorage(AppFeature.shelf.availabilityKey) private var shelfAvailable = false

    private var strings: ScreenshotFeatureStrings {
        FeatureStrings.screenshot(l10n.language)
    }

    private var recentCapturesTitle: String {
        FeatureStrings.recentCaptures(l10n.language).title
    }

    var body: some View {
        Group {
            if let inlineContext {
                inlineBody(inlineContext)
            } else {
                windowBody
            }
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: model.tool)
        .animation(.easeOut(duration: 0.16), value: model.annotationShadowsEnabled)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: model.backdropStyle)
        .onChange(of: model.tool) { old, new in
            if old == .expandCanvas, new != .expandCanvas { expansionDragZoom = nil }
        }
        .onChange(of: model.expansionDraft) { _, draft in
            if draft == nil, !model.expansionRejected { expansionDragZoom = nil }
        }
        .onAppear { keyboard.start() }
        .onDisappear { keyboard.stop() }
        .sheet(item: $sharedRecord) { record in
            ScreenshotEditorSharedLinkView(record: record,
                                           strings: strings,
                                           close: { sharedRecord = nil })
        }
    }

    private var windowBody: some View {
        // Real rows and columns, not overlays: the canvas scrolls in its own
        // region, so zoomed content can never slide under the controls.
        ZStack {
            artboard
            VStack(spacing: 0) {
                topBand
                    .padding(.top, 10)
                    .padding(.horizontal, 12)
                HStack(spacing: 0) {
                    ScrollView(.vertical) {
                        toolRail
                    }
                    .scrollIndicators(.never)
                    .fixedSize(horizontal: true, vertical: false)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { railColumnHeight = $0 }
                    .padding(.leading, 10)
                    canvasArea
                }
                .padding(.top, 6)
                bottomRow
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Inline region editor

    private func inlineBody(_ context: ScreenshotInlineEditorContext) -> some View {
        let screenSize = context.screenFrame.size
        let layout = ScreenshotSupport.inlineCanvasLayout(
            anchorRect: context.anchorRect,
            screenFrame: context.screenFrame,
            contentPixelSize: contentPixelSize,
            scale: model.scale,
            hasBackdrop: model.showsBackdrop,
            zoomOverride: model.zoomOverride)
        let zoom = expansionDragZoom ?? layout.zoom
        let canvasRect = layout.rect
        let placement = ScreenshotSupport.inlineToolbarPlacement(
            canvasRect: canvasRect,
            screenSize: screenSize,
            barSize: inlineDockSize)
        return ZStack(alignment: .topLeading) {
            inlineBackdrop(context, screenSize: screenSize)
                .contentShape(Rectangle())
                .onTapGesture {
                    commitEditingTextIfNeeded()
                    model.selectedID = nil
                    model.clearTextSelection()
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            let base = magnifyBase ?? (model.zoomOverride ?? model.currentDisplayZoom)
                            magnifyBase = base
                            model.setZoom(base * value)
                        }
                        .onEnded { _ in magnifyBase = nil }
                )

            canvas(zoom: zoom, canvasSize: canvasRect.size, available: screenSize)
                .frame(width: canvasRect.width, height: canvasRect.height)
                .overlay {
                    if !model.showsBackdrop, model.tool != .expandCanvas {
                        RoundedRectangle(cornerRadius: max(4, model.cardCornerPixels * zoom), style: .continuous)
                            .strokeBorder(Color(.sRGB, red: 0.18, green: 0.55, blue: 1, opacity: 0.92), lineWidth: 1.5)
                            .allowsHitTesting(false)
                    }
                }
                .offset(x: canvasRect.minX, y: canvasRect.minY)
                .onAppear { model.currentDisplayZoom = zoom }
                .onChange(of: zoom) { _, next in model.currentDisplayZoom = next }

            if placement.edge != .above, canvasRect.minY >= 40 {
                infoChip
                    .offset(x: max(10, min(canvasRect.minX, screenSize.width - 170)),
                            y: max(10, canvasRect.minY - 36))
                    .opacity(inlineDockAppeared ? 1 : 0)
            }

            inlineDock(edge: placement.edge, maxWidth: max(320, screenSize.width - 20))
                .onGeometryChange(for: CGSize.self) { $0.size } action: { inlineDockSize = $0 }
                .offset(x: placement.origin.x, y: placement.origin.y)
                .opacity(inlineDockAppeared ? 1 : 0)
                .scaleEffect(inlineDockAppeared ? 1 : 0.96,
                             anchor: placement.edge == .above ? .bottomLeading : .topLeading)
        }
        .frame(width: screenSize.width, height: screenSize.height, alignment: .topLeading)
        .onAppear {
            model.currentDisplayZoom = zoom
            withAnimation(.easeOut(duration: 0.16)) {
                inlineDockAppeared = true
            }
        }
    }

    @ViewBuilder
    private func inlineBackdrop(_ context: ScreenshotInlineEditorContext, screenSize: CGSize) -> some View {
        ZStack {
            if let frozen = context.frozenBackground {
                Image(decorative: frozen, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: screenSize.width, height: screenSize.height)
                Color.black.opacity(0.45)
            } else {
                Color.black.opacity(0.32)
            }
        }
        .frame(width: screenSize.width, height: screenSize.height)
    }

    private func inlineDock(edge: ScreenshotSupport.InlineToolbarEdge, maxWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if edge == .above {
                contextualBar
                inlinePrimaryBar(maxWidth: maxWidth)
            } else {
                inlinePrimaryBar(maxWidth: maxWidth)
                contextualBar
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func inlinePrimaryBar(maxWidth: CGFloat) -> some View {
        let tools = orderedTools
        // Reserve room for the action buttons and padding so the bar stays
        // inside narrow displays and overflows extra tools into a menu.
        let toolsBudget = max(120, maxWidth - 360)
        let visibleCount = ScreenshotSupport.inlineVisibleToolCount(
            total: tools.count,
            availableWidth: toolsBudget,
            buttonWidth: 28,
            spacing: 2)
        return HStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(tools.prefix(visibleCount), id: \.self) { tool in
                    inlineToolButton(tool)
                }
                if visibleCount < tools.count {
                    inlineToolOverflowMenu(Array(tools.dropFirst(visibleCount)))
                }
            }

            Divider().frame(height: 18).padding(.horizontal, 2)

            Button {
                commitEditingTextIfNeeded()
                model.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canUndo)
            .screenshotSafeHelp("⌘Z")

            Button {
                commitEditingTextIfNeeded()
                model.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canRedo)
            .screenshotSafeHelp("⌘⇧Z")

            if model.qrReading != nil {
                Divider().frame(height: 18).padding(.horizontal, 2)
                qrControl
                    .transition(.scale.combined(with: .opacity))
            }

            Divider().frame(height: 18).padding(.horizontal, 2)

            Button {
                commitEditingTextIfNeeded()
                controller.pin()
            } label: {
                Image(systemName: "pin")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.pinButton + "  (⌘P)")
            .accessibilityLabel(strings.pinButton)

            Button {
                commitEditingTextIfNeeded()
                guard let url = controller.shareFile() else {
                    NSSound.beep()
                    return
                }
                shareAnchor.present([url]) { chosen in
                    if chosen { model.markExported() }
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .background(ShelfSharePickerAnchor(anchor: shareAnchor))
            .screenshotSafeHelp(strings.shareButton)
            .accessibilityLabel(strings.shareButton)

            if sharingEnabled {
                shareMenu
            }

            Button {
                commitEditingTextIfNeeded()
                controller.switchToWindow()
            } label: {
                Image(systemName: "macwindow")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.editorTitle)
            .accessibilityLabel(strings.editorTitle)

            Divider().frame(height: 18).padding(.horizontal, 2)

            Menu {
                Button(strings.saveButton) {
                    commitEditingTextIfNeeded()
                    controller.save()
                }
                Button(strings.saveAsButton) {
                    commitEditingTextIfNeeded()
                    controller.saveAs()
                }
                if shelfEnabled, shelfAvailable {
                    Button(strings.addToShelfButton) {
                        commitEditingTextIfNeeded()
                        controller.addToShelf()
                    }
                }
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 24, height: 24)
            } primaryAction: {
                commitEditingTextIfNeeded()
                controller.save()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .screenshotSafeHelp(strings.saveButton + "  (⌘S)")
            .accessibilityLabel(strings.saveButton)

            Button {
                controller.discardAndClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.discardConfirm + "  (esc)")
            .accessibilityLabel(strings.discardConfirm)

            Button {
                commitEditingTextIfNeeded()
                controller.copyToClipboard()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(strings.copyButton)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .screenshotSafeHelp(strings.copyButton + "  (⏎)")
            .accessibilityLabel(strings.copyButton)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 18, y: 6)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func inlineToolButton(_ tool: ScreenshotSupport.Tool) -> some View {
        let isActive = model.tool == tool
        let isHovered = hoveredTool == tool
        let shortcutLabel = ScreenshotSupport.Tool.shortcutLabel(
            for: tool, orderRaw: toolOrderRaw, bindingsRaw: bindingsRaw, enabled: toolShortcutsEnabled,
            capsLockOn: keyboard.capsLockOn)
        return Button {
            selectTool(tool)
        } label: {
            Image(systemName: tool.screenshotSymbolName)
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive
                                ? Color.accentColor.opacity(0.24)
                                : isHovered ? Color.primary.opacity(0.10) : .clear)
                )
                .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(0.88))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.borderless)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) {
                hoveredTool = inside ? tool : (hoveredTool == tool ? nil : hoveredTool)
            }
        }
        .screenshotSafeHelp(tool.screenshotTitle(strings)
            + (shortcutLabel.map { "  (\($0))" } ?? ""))
        .accessibilityLabel(tool.screenshotTitle(strings)
            + (shortcutLabel.map { "  (\($0))" } ?? ""))
    }

    private func inlineToolOverflowMenu(_ tools: [ScreenshotSupport.Tool]) -> some View {
        let holdsActive = tools.contains(model.tool)
        return Menu {
            ForEach(tools, id: \.self) { tool in
                Toggle(isOn: Binding(get: { model.tool == tool }, set: { _ in selectTool(tool) })) {
                    Label(tool.screenshotTitle(strings), systemImage: tool.screenshotSymbolName)
                }
            }
        } label: {
            Image(systemName: "chevron.forward.2")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(holdsActive ? Color.accentColor.opacity(0.24) : .clear)
                )
                .foregroundStyle(holdsActive ? Color.accentColor : Color.secondary)
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .screenshotSafeHelp(strings.moreTools)
        .accessibilityLabel(strings.moreTools)
    }

    /// The window's crown: the brand centered like the menu bar panel, the
    /// actions on the right, the trash for a capture not worth keeping.
    private var topBand: some View {
        ZStack {
            BrandMark(width: 40, tint: Color(white: 0.92))
            HStack {
                Spacer()
                actionCluster
            }
        }
        .frame(height: 38)
    }

    // MARK: - Artboard

    /// Dark canvas surface shared by the editor chrome.
    private var artboard: some View {
        Rectangle()
            .fill(Color(white: 0.115))
            .overlay {
                LinearGradient(colors: [Color.white.opacity(0.035), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
    }

    // MARK: - Canvas

    private var contentPixelSize: CGSize {
        let pad = model.backdropPaddingPixels
        return CGSize(width: model.imageSize.width + pad * 2,
                      height: model.imageSize.height + pad * 2)
    }

    private var canvasArea: some View {
        GeometryReader { proxy in
            // A click can change the selection, and with it the footer's
            // controls and row count. Until the drag ends the canvas and its
            // scroll view keep the region they started in, so neither the
            // fit nor a scroll offset clamped to a new height moves the
            // canvas under a still cursor and turns the click into a drag.
            let available = dragCanvasArea ?? proxy.size
            let zoom = zoomFactor(available: available)
            let canvasSize = CGSize(width: contentPixelSize.width * zoom,
                                    height: contentPixelSize.height * zoom)
            ScrollView([.horizontal, .vertical]) {
                canvas(zoom: zoom, canvasSize: canvasSize, available: available)
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .padding(canvasInsets(available: available, canvas: canvasSize))
            }
            .scrollIndicators(.never)
            .frame(width: available.width, height: available.height, alignment: .topLeading)
            // Trackpad pinch, anchored at the zoom the gesture started from.
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        let base = magnifyBase
                            ?? (model.zoomOverride ?? model.currentDisplayZoom)
                        magnifyBase = base
                        model.setZoom(base * value)
                    }
                    .onEnded { _ in magnifyBase = nil }
            )
        }
        .clipped()
    }

    @State private var magnifyBase: CGFloat?

    // Margin around the capture inside its scroll region.
    private static let canvasMargin: CGFloat = 14

    private func zoomFactor(available: CGSize) -> CGFloat {
        if let expansionDragZoom { return expansionDragZoom }
        let zoom: CGFloat
        if let override = model.zoomOverride {
            zoom = override
        } else {
            let margin: CGFloat = model.tool == .expandCanvas ? 64 : Self.canvasMargin
            let width = max(available.width - margin * 2, 80)
            let height = max(available.height - margin * 2, 80)
            let fit = min(width / max(contentPixelSize.width, 1),
                          height / max(contentPixelSize.height, 1))
            // Small captures grow to a practical editing size. This affects
            // only the canvas; exported pixels stay untouched.
            zoom = min(fit, 1)
        }
        // Pinch and scroll zoom start from what is actually on screen.
        model.currentDisplayZoom = zoom
        return zoom
    }

    private func canvasInsets(available: CGSize, canvas: CGSize) -> EdgeInsets {
        EdgeInsets(top: max((available.height - canvas.height) / 2, Self.canvasMargin),
                   leading: max((available.width - canvas.width) / 2, Self.canvasMargin),
                   bottom: max((available.height - canvas.height) / 2, Self.canvasMargin),
                   trailing: max((available.width - canvas.width) / 2, Self.canvasMargin))
    }

    private func canvas(zoom: CGFloat, canvasSize: CGSize, available: CGSize) -> some View {
        let outerRadius = model.showsBackdrop
            ? 6
            : max(4, model.cardCornerPixels * zoom)
        return ZStack {
            if model.showsBackdrop {
                backdropFillView
                    .scaleEffect(1 + CGFloat(model.backdropStyle.blur) * 0.08)
                    .blur(radius: ScreenshotSupport.backdropBlurRadius(
                        for: contentPixelSize,
                        factor: CGFloat(model.backdropStyle.blur)) * zoom)
            }
            Canvas { context, size in
                context.withCGContext { cg in
                    drawContent(cg, size: size, zoom: zoom)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.30), radius: 24, y: 10)
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .scaleEffect(inlineContext != nil || appeared ? 1 : 0.965)
        .opacity(inlineContext != nil || appeared ? 1 : 0)
        .onAppear {
            guard inlineContext == nil else {
                appeared = true
                return
            }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                appeared = true
            }
        }
        .overlay(alignment: .topLeading) {
            if model.tool == .expandCanvas {
                // Both layers place themselves from the canvas's top left;
                // the overlay's own stack would center them on each other.
                ZStack(alignment: .topLeading) {
                    // The grips straddle the capture's edge. Without a backdrop the
                    // canvas ends there, so this takes presses and hover for the
                    // grips' outer half; the canvas gesture below handles them.
                    let reach = ScreenshotCanvasSupport.expansionGripReach
                    Color.clear
                        .frame(width: canvasSize.width + reach * 2, height: canvasSize.height + reach * 2)
                        .contentShape(Rectangle())
                        .offset(x: -reach, y: -reach)
                    let draft = model.expansionDraft ?? CGRect(origin: .zero, size: model.imageSize)
                    // The capture's own corners: the canvas clip alone, or the
                    // rounded card drawn on a backdrop.
                    ScreenshotCanvasExpansionPreview(originalSize: model.imageSize,
                                                     draft: draft, fill: model.expansionFill,
                                                     zoom: zoom, scale: model.scale,
                                                     cardCornerRadius: model.showsBackdrop
                                                         ? model.cardCornerPixels * zoom
                                                         : outerRadius)
                        .offset(x: (draft.minX + model.backdropPaddingPixels) * zoom,
                                y: (draft.minY + model.backdropPaddingPixels) * zoom)
                }
            }
        }
        .gesture(canvasGesture(zoom: zoom, available: available))
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                updateHoverCursor(at: imagePoint(from: location, zoom: zoom))
            case .ended:
                NSCursor.arrow.set()
            }
        }
        .overlay(alignment: .topLeading) {
            textEditorOverlay(zoom: zoom)
        }
        .overlay(alignment: .topLeading) {
            cropLoupeOverlay(zoom: zoom, canvasSize: canvasSize)
        }
    }

    /// The live backdrop layer, matching exactly what the exporter paints.
    @ViewBuilder
    private var backdropFillView: some View {
        switch model.backdropFill {
        case .none:
            EmptyView()
        case .colors(let components):
            if components.count == 1, let single = components.first {
                Color(.sRGB, red: single.red, green: single.green, blue: single.blue, opacity: 1)
            } else {
                LinearGradient(colors: components.map {
                    Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue, opacity: 1)
                }, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        case .image(let image):
            // The overlay clips aspect-fill overflow to the backdrop bounds.
            Rectangle()
                .fill(.clear)
                .overlay {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
                .clipped()
        }
    }

    private func drawContent(_ cg: CGContext, size: CGSize, zoom: CGFloat) {
        let pad = model.backdropPaddingPixels * zoom
        let imageRect = CGRect(x: pad, y: pad,
                               width: model.imageSize.width * zoom,
                               height: model.imageSize.height * zoom)

        var cardPath: CGPath?
        if model.showsBackdrop {
            // The capture sits on the fill like a card: soft shadow and the
            // user's corner rounding, exactly what the exporter composes.
            let corner = model.cardCornerPixels * zoom
            let path = CGPath(roundedRect: imageRect,
                              cornerWidth: corner, cornerHeight: corner, transform: nil)
            cardPath = path
            let outlineCorner = model.cardOutlineCornerPixels * zoom
            let outline = CGPath(roundedRect: imageRect,
                                 cornerWidth: outlineCorner, cornerHeight: outlineCorner, transform: nil)
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: -5), blur: 18,
                         color: CGColor(gray: 0, alpha: 0.38))
            cg.addRect(CGRect(origin: .zero, size: size))
            cg.addPath(outline)
            cg.clip(using: .evenOdd)
            cg.addPath(outline)
            cg.setFillColor(CGColor(gray: 1, alpha: 1))
            cg.fillPath()
            cg.restoreGState()
        }

        func enterImageSpace() {
            cg.scaleBy(x: zoom, y: zoom)
            cg.translateBy(x: model.backdropPaddingPixels, y: model.backdropPaddingPixels)
            if model.showsBackdrop {
                // The exporter composes annotations before the backdrop, so they
                // never spill onto the margin; the live canvas must agree.
                cg.clip(to: CGRect(origin: .zero, size: model.imageSize))
            }
        }

        // The checkerboard shows where the picture is transparent. With a
        // backdrop on, the export shows the backdrop there, and so does this.
        let showsChecker = !model.showsBackdrop
        if showsChecker {
            cg.setFillColor(ScreenshotCanvasExpansionPreview.checker)
            cg.fill(imageRect)
        }

        // Blur areas replace the pixels under them. With any on the canvas,
        // the capture and its annotations draw in a layer of their own, as
        // the exporter flattens them, so that never reaches the card's
        // shadow, the backdrop or the checkerboard. A spotlight dims only
        // what is painted below it, so over the checkerboard it needs the
        // layer too, or transparent parts the export keeps would darken here.
        // Without either, the layer is skipped, since it costs a canvas-sized
        // buffer on every redraw.
        let isolatesContent = model.annotations.contains {
            $0.tool == .pixelate || (showsChecker && $0.tool == .spotlight)
        }
        if isolatesContent { cg.beginTransparencyLayer(auxiliaryInfo: nil) }
        if let cardPath {
            cg.saveGState()
            cg.addPath(cardPath)
            cg.clip()
            drawImageUpright(cg, in: imageRect, canvasHeight: size.height)
            cg.restoreGState()
        } else {
            drawImageUpright(cg, in: imageRect, canvasHeight: size.height)
        }
        cg.saveGState()
        enterImageSpace()
        ScreenshotRenderer.drawAnnotations(model.annotations,
                                           in: cg,
                                           blurSources: model.blurSources,
                                           imageSize: model.imageSize,
                                           scale: model.scale,
                                           annotationShadowsEnabled: model.annotationShadowsEnabled,
                                           skippingText: model.editingTextID,
                                           spotlightDimStrength: model.spotlightDimStrength)
        cg.restoreGState()
        if isolatesContent { cg.endTransparencyLayer() }

        cg.saveGState()
        enterImageSpace()
        ScreenshotRenderer.drawWatermark(model.watermarkStyle,
                                         image: model.watermarkImage,
                                         in: cg,
                                         imageSize: model.imageSize,
                                         scale: model.scale,
                                         shadowsEnabled: model.annotationShadowsEnabled,
                                         cornerRadius: model.cardCornerPixels)
        drawTextSelection(cg)
        drawSelectionChrome(cg)
        drawCropChrome(cg, canvasSize: size, zoom: zoom)
        cg.restoreGState()
    }

    /// Highlight for recognized words selected on the canvas.
    private func drawTextSelection(_ cg: CGContext) {
        guard !model.selectedWordIndexes.isEmpty else { return }
        cg.setFillColor(CGColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 0.32))
        for index in model.selectedWordIndexes where model.textWords.indices.contains(index) {
            let rect = model.textWords[index].rect.insetBy(dx: -1.5 * model.scale,
                                                           dy: -1.5 * model.scale)
            let path = CGPath(roundedRect: rect,
                              cornerWidth: 2 * model.scale, cornerHeight: 2 * model.scale,
                              transform: nil)
            cg.addPath(path)
            cg.fillPath()
        }
    }

    private func drawImageUpright(_ cg: CGContext, in rect: CGRect, canvasHeight: CGFloat) {
        cg.saveGState()
        cg.translateBy(x: 0, y: canvasHeight)
        cg.scaleBy(x: 1, y: -1)
        let flipped = CGRect(x: rect.minX,
                             y: canvasHeight - rect.maxY,
                             width: rect.width,
                             height: rect.height)
        cg.draw(model.baseImage, in: flipped)
        cg.restoreGState()
    }

    // MARK: - Gestures

    private func canvasGesture(zoom: CGFloat, available: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let point = imagePoint(from: value.location, zoom: zoom)
                if !dragInFlight {
                    if model.tool == .expandCanvas { expansionDragZoom = zoom }
                    dragInFlight = true
                    drag.begin(at: value.startLocation)
                    dragCanvasArea = available
                    commitEditingTextIfNeeded()
                    model.beginDrag(at: imagePoint(from: value.startLocation, zoom: zoom))
                    if value.location != value.startLocation {
                        model.continueDrag(to: point)
                    }
                } else {
                    model.continueDrag(to: point)
                }
                drag.update(to: value.location)
            }
            .onEnded { value in
                defer { expansionDragZoom = nil }
                dragInFlight = false
                dragCanvasArea = nil
                let point = imagePoint(from: value.location, zoom: zoom)
                drag.update(to: value.location)
                if model.tool == .expandCanvas { model.continueDrag(to: point) }
                let isTap = drag.isTap(for: model.tool)
                if isTap, model.tool == .text || model.tool == .sticker || model.tool == .counter,
                   !CGRect(origin: .zero, size: model.imageSize).contains(point) {
                    return
                }
                model.endDrag(at: point, isTap: isTap)
                if model.editingTextID != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        textFieldFocused = true
                    }
                }
            }
    }

    private func imagePoint(from viewPoint: CGPoint, zoom: CGFloat) -> CGPoint {
        let pad = model.backdropPaddingPixels
        return CGPoint(x: viewPoint.x / zoom - pad, y: viewPoint.y / zoom - pad)
    }

    private func updateHoverCursor(at point: CGPoint) {
        // The same rule a press follows: a spotlight region offers only its
        // handles and edge while its tool is active, and expanding the canvas
        // never moves a mark.
        if model.tool != .select, model.tool != .expandCanvas,
           model.selectedAnnotationOwns(point, includingInterior: model.tool != .spotlight) {
            NSCursor.openHand.set()
        } else if model.tool != .select {
            NSCursor.crosshair.set()
        } else if model.wordIndex(at: point) != nil {
            // Recognized text under the cursor reads as text.
            NSCursor.iBeam.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: - Crop loupe

    private static let cropLoupeSize: CGFloat = 72

    @ViewBuilder
    private func cropLoupeOverlay(zoom: CGFloat, canvasSize: CGSize) -> some View {
        if let point = model.cropLoupePoint {
            // A crop edge sits between pixels, not on one, so this loupe wants an
            // even sample side to put that edge in the middle of the frame — the
            // opposite of what the capture loupe's color read needs.
            let sourceRect = ScreenshotSupport.cropLoupeSampleRect(
                around: point,
                imageSize: model.imageSize,
                sideLength: 14,
                centredOnPixel: false)
            if let sample = model.baseImage.cropping(to: sourceRect) {
                let size = Self.cropLoupeSize
                let crossX = min(max((point.x - sourceRect.minX) / sourceRect.width * size, 0.5),
                                 size - 0.5)
                let crossY = min(max((point.y - sourceRect.minY) / sourceRect.height * size, 0.5),
                                 size - 0.5)
                ZStack(alignment: .topLeading) {
                    Image(decorative: sample, scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: size, height: size)
                    Rectangle()
                        .fill(Color.black.opacity(0.72))
                        .frame(width: 1, height: size)
                        .offset(x: crossX - 0.5)
                    Rectangle()
                        .fill(Color.black.opacity(0.72))
                        .frame(width: size, height: 1)
                        .offset(y: crossY - 0.5)
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 1)
                        .background(Circle().fill(Color.black.opacity(0.3)))
                        .frame(width: 7, height: 7)
                        .offset(x: crossX - 3.5, y: crossY - 3.5)
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .position(cropLoupePosition(for: point, zoom: zoom, canvasSize: canvasSize))
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
    }

    private func cropLoupePosition(for point: CGPoint,
                                   zoom: CGFloat,
                                   canvasSize: CGSize) -> CGPoint {
        let size = Self.cropLoupeSize
        let half = size / 2
        let gap: CGFloat = 14
        let pad = model.backdropPaddingPixels
        let anchor = CGPoint(x: (point.x + pad) * zoom,
                             y: (point.y + pad) * zoom)
        var x = anchor.x + half + gap
        var y = anchor.y - half - gap
        if x + half > canvasSize.width { x = anchor.x - half - gap }
        if y - half < 0 { y = anchor.y + half + gap }
        if canvasSize.width >= size {
            x = min(max(x, half), canvasSize.width - half)
        } else {
            x = canvasSize.width / 2
        }
        if canvasSize.height >= size {
            y = min(max(y, half), canvasSize.height - half)
        } else {
            y = canvasSize.height / 2
        }
        return CGPoint(x: x, y: y)
    }

    // MARK: - Selection and crop chrome

    private func drawSelectionChrome(_ cg: CGContext) {
        guard let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return }
        let scale = model.scale
        cg.setStrokeColor(CGColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 0.9))
        cg.setLineWidth(1.5 * scale)
        cg.setLineDash(phase: 0, lengths: [4 * scale, 3 * scale])
        if selected.points.count >= 2, selected.tool != .freehand {
            for point in selected.points.prefix(2) {
                cg.setFillColor(CGColor(gray: 1, alpha: 1))
                let handle = CGRect(x: point.x - 4 * scale, y: point.y - 4 * scale,
                                    width: 8 * scale, height: 8 * scale)
                cg.fillEllipse(in: handle)
                cg.strokeEllipse(in: handle)
            }
            return
        }
        let box = selected.tool == .counter
            ? counterBox(selected)
            : selected.rect.insetBy(dx: -3 * scale, dy: -3 * scale)
        cg.stroke(box)
        cg.setLineDash(phase: 0, lengths: [])
        if selected.tool.resizesWithHandles {
            for handle in ScreenshotSupport.Handle.allCases {
                let position = handle.position(in: selected.rect)
                let dot = CGRect(x: position.x - 3.5 * scale, y: position.y - 3.5 * scale,
                                 width: 7 * scale, height: 7 * scale)
                cg.setFillColor(CGColor(gray: 1, alpha: 1))
                cg.fillEllipse(in: dot)
                cg.strokeEllipse(in: dot)
            }
        }
    }

    private func counterBox(_ annotation: ScreenshotSupport.Annotation) -> CGRect {
        let diameter = ScreenshotSupport.counterDiameter(for: annotation.renderReferenceSize ?? model.imageSize, scale: 1)
        return CGRect(x: annotation.rect.midX - diameter / 2,
                      y: annotation.rect.midY - diameter / 2,
                      width: diameter,
                      height: diameter).insetBy(dx: -3, dy: -3)
    }

    private func drawCropChrome(_ cg: CGContext, canvasSize: CGSize, zoom: CGFloat) {
        guard model.tool == .crop, let draft = model.cropDraft else { return }
        let scale = model.scale
        let pad = model.backdropPaddingPixels
        cg.setFillColor(CGColor(gray: 0, alpha: 0.45))
        cg.beginPath()
        cg.addRect(CGRect(x: -pad, y: -pad,
                          width: canvasSize.width / zoom, height: canvasSize.height / zoom))
        cg.addRect(draft)
        cg.fillPath(using: .evenOdd)
        cg.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        cg.setLineWidth(1.5 * scale)
        cg.stroke(draft)
        for handle in ScreenshotSupport.Handle.allCases {
            let position = handle.position(in: draft)
            let radius = 4 * scale
            // A crop grip belongs to the edge itself. Do not push full-image
            // grips inward just to keep the entire circle visible.
            let dot = CGRect(x: position.x - radius, y: position.y - radius,
                             width: 8 * scale, height: 8 * scale)
            cg.setFillColor(CGColor(gray: 1, alpha: 1))
            cg.fillEllipse(in: dot)
        }
    }

    // MARK: - Inline text editing

    @ViewBuilder
    private func textEditorOverlay(zoom: CGFloat) -> some View {
        if let editingID = model.editingTextID,
           let annotation = model.annotations.first(where: { $0.id == editingID }) {
            let fontSize = max(11, ScreenshotRenderer.fontSize(for: annotation.textSize,
                                                               scale: model.scale) * zoom)
            let pad = model.backdropPaddingPixels
            TextField(strings.textPlaceholder, text: $model.editingText)
                .textFieldStyle(.plain)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Color(nsColor: ScreenshotRenderer.nsColor(annotation.color)))
                .focused($textFieldFocused)
                .frame(minWidth: 130)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.black.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1)
                )
                .offset(x: (annotation.rect.minX + pad) * zoom - 6,
                        y: (annotation.rect.minY + pad) * zoom - 3)
                .onAppear {
                    DispatchQueue.main.async { textFieldFocused = true }
                }
                .onSubmit {
                    model.commitText(editingID)
                }
                .onExitCommand {
                    model.commitText(editingID)
                }
        }
    }

    private func commitEditingTextIfNeeded() {
        if let editingID = model.editingTextID {
            model.commitText(editingID)
        }
    }

    // MARK: - Tool rail

    private var orderedTools: [ScreenshotSupport.Tool] {
        ScreenshotSupport.Tool.ordered(from: toolOrderRaw)
    }

    private var toolRail: some View {
        let tools = orderedTools
        let layout = ScreenshotSupport.ToolRailLayout(
            toolCount: tools.count,
            height: ScreenshotSupport.toolRailHeight(column: railColumnHeight, footer: footerHeight))
        return VStack(spacing: layout.spacing) {
            ForEach(tools.prefix(layout.visibleTools), id: \.self) { tool in
                railButton(tool, height: layout.rowHeight)
            }
            if layout.visibleTools < tools.count {
                railOverflowMenu(Array(tools.dropFirst(layout.visibleTools)), height: layout.rowHeight)
            }
            Divider()
                .frame(width: 22)
                .padding(.vertical, 2)
            Button {
                toolOptionsShown.toggle()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 33, height: layout.rowHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(toolOptionsShown
                                    ? Color.accentColor.opacity(0.22) : .clear)
                    )
                    .foregroundStyle(toolOptionsShown ? Color.accentColor : Color.secondary)
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.toolShortcutsTitle)
            .accessibilityLabel(strings.toolShortcutsTitle)
            .popover(isPresented: $toolOptionsShown, arrowEdge: .leading) {
                ScreenshotToolOrderControls(orderRaw: $toolOrderRaw,
                                            shortcutsEnabled: $toolShortcutsEnabled)
                    .padding(14)
                    .frame(width: 340)
            }
        }
        .padding(5)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: 5)
    }

    private func selectTool(_ tool: ScreenshotSupport.Tool) {
        commitEditingTextIfNeeded()
        model.tool = tool
    }

    private func railButton(_ tool: ScreenshotSupport.Tool, height: CGFloat) -> some View {
        let isActive = model.tool == tool
        let isHovered = hoveredTool == tool
        let shortcutLabel = ScreenshotSupport.Tool.shortcutLabel(
            for: tool, orderRaw: toolOrderRaw, bindingsRaw: bindingsRaw, enabled: toolShortcutsEnabled,
            capsLockOn: keyboard.capsLockOn)
        return Button {
            selectTool(tool)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: tool.screenshotSymbolName)
                    .font(.system(size: 13.5, weight: .medium))
                    .symbolEffect(.bounce, value: isActive)
                    .frame(width: 33, height: height)
                if let shortcutLabel {
                    Text(shortcutLabel)
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .fixedSize()
                        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                        .padding(2)
                        .opacity(isHovered || isActive ? 0.9 : 0.55)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isActive
                            ? Color.accentColor.opacity(0.22)
                            : isHovered ? Color.primary.opacity(0.08) : .clear)
            )
            .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(0.85))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(isHovered && !isActive ? 1.06 : 1)
        }
        .buttonStyle(.borderless)
        .onHover { inside in
            withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                hoveredTool = inside ? tool : (hoveredTool == tool ? nil : hoveredTool)
            }
        }
        .screenshotSafeHelp(tool.screenshotTitle(strings)
            + (shortcutLabel.map { "  (\($0))" } ?? ""))
        .accessibilityLabel(tool.screenshotTitle(strings)
            + (shortcutLabel.map { "  (\($0))" } ?? ""))
    }

    /// The tools past the rail's last row, behind the chevron a toolbar shows
    /// for items that do not fit. It stays lit while one of them is active.
    private func railOverflowMenu(_ tools: [ScreenshotSupport.Tool], height: CGFloat) -> some View {
        let holdsActive = tools.contains(model.tool)
        return Menu {
            ForEach(tools, id: \.self) { tool in
                Toggle(isOn: Binding(get: { model.tool == tool }, set: { _ in selectTool(tool) })) {
                    Label(tool.screenshotTitle(strings), systemImage: tool.screenshotSymbolName)
                }
            }
        } label: {
            Image(systemName: "chevron.forward.2")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 33, height: height)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(holdsActive ? Color.accentColor.opacity(0.22) : .clear)
                )
                .foregroundStyle(holdsActive ? Color.accentColor : Color.secondary)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        // A borderless menu draws its label as a small pop-up button; a
        // plain one keeps the whole row as the target, like the other tools.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .screenshotSafeHelp(strings.moreTools)
        .accessibilityLabel(strings.moreTools)
    }

    // MARK: - QR code (shown only when the capture holds one)

    /// Opens the shared result panel that spells out the code's content, with
    /// copy and open actions.
    private var qrControl: some View {
        Button {
            controller.showQRResult()
        } label: {
            Image(systemName: "qrcode")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .tint(.accentColor)
        .screenshotSafeHelp(l10n.s.qrResultTitle)
        .accessibilityLabel(l10n.s.qrResultTitle)
    }

    // MARK: - Action cluster (top right)

    private var actionCluster: some View {
        HStack(spacing: 4) {
            Button {
                RecentCaptureService.shared.showHistoryWindow()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(recentCapturesTitle)
            .accessibilityLabel(recentCapturesTitle)

            Divider().frame(height: 16).padding(.horizontal, 3)

            Button {
                controller.discardAndClose()
            } label: {
                Image(systemName: "trash")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.discardConfirm)
            .accessibilityLabel(strings.discardConfirm)

            Divider().frame(height: 16).padding(.horizontal, 3)

            Button {
                commitEditingTextIfNeeded()
                model.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canUndo)
            Button {
                commitEditingTextIfNeeded()
                model.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canRedo)

            if model.qrReading != nil {
                Divider().frame(height: 16).padding(.horizontal, 3)
                qrControl
                    .transition(.scale.combined(with: .opacity))
            }

            Divider().frame(height: 16).padding(.horizontal, 3)

            Button {
                commitEditingTextIfNeeded()
                controller.pin()
            } label: {
                Image(systemName: "pin")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .screenshotSafeHelp(strings.pinButton + "  (⌘P)")
            .accessibilityLabel(strings.pinButton)

            Divider().frame(height: 16).padding(.horizontal, 3)

            Button {
                commitEditingTextIfNeeded()
                guard let url = controller.shareFile() else {
                    NSSound.beep()
                    return
                }
                shareAnchor.present([url]) { chosen in
                    if chosen { model.markExported() }
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .background(ShelfSharePickerAnchor(anchor: shareAnchor))
            .screenshotSafeHelp(strings.shareButton)
            .accessibilityLabel(strings.shareButton)

            if sharingEnabled {
                shareMenu
            }
            Divider().frame(height: 16).padding(.horizontal, 3)

            Menu {
                Button(strings.saveButton) {
                    commitEditingTextIfNeeded()
                    controller.save()
                }
                Button(strings.saveAsButton) {
                    commitEditingTextIfNeeded()
                    controller.saveAs()
                }
                if shelfEnabled, shelfAvailable {
                    Button(strings.addToShelfButton) {
                        commitEditingTextIfNeeded()
                        controller.addToShelf()
                    }
                }
            } label: {
                Text(strings.saveButton)
            } primaryAction: {
                commitEditingTextIfNeeded()
                controller.save()
            }
            .fixedSize()
            .screenshotSafeHelp("⌘S")

            Button(strings.copyButton) {
                commitEditingTextIfNeeded()
                controller.copyToClipboard()
            }
            .buttonStyle(.borderedProminent)
            .screenshotSafeHelp("⏎")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 14, y: 4)
    }

    private var shareMenu: some View {
        Menu {
            ForEach(ScreenshotShareDuration.allCases) { duration in
                Button(duration.title(strings)) {
                    commitEditingTextIfNeeded()
                    sharing = true
                    controller.share(duration: duration) { record in
                        sharing = false
                        sharedRecord = record
                    }
                }
            }
        } label: {
            Group {
                if sharing {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "link")
                }
            }
            .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(sharing)
        .screenshotSafeHelp(sharing ? strings.sharingHUD : strings.shareSectionTitle)
        .accessibilityLabel(strings.shareSectionTitle)
    }

    // MARK: - Bottom row

    private var showsColorControls: Bool {
        switch model.tool {
        case .arrow, .line, .rect, .ellipse, .freehand, .highlight, .text, .counter, .redact:
            return true
        case .select:
            guard let selectedID = model.selectedID,
                  let selected = model.annotations.first(where: { $0.id == selectedID })
            else { return false }
            return selected.tool != .sticker
                && selected.tool != .image
                && selected.tool != .pixelate
                && selected.tool != .spotlight
        case .sticker, .pixelate, .crop, .spotlight, .image, .expandCanvas:
            return false
        }
    }

    /// A picked region keeps the dim control, so its strength changes
    /// without going back to the tool.
    private var showsSpotlightControls: Bool {
        if model.tool == .spotlight { return true }
        guard model.tool == .select,
              let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return false }
        return selected.tool == .spotlight
    }

    private var showsBlurControls: Bool {
        if model.tool == .pixelate { return true }
        guard model.tool == .select,
              let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return false }
        return selected.tool == .pixelate
    }

    /// Text takes a point size where shapes take a thickness.
    private var showsTextSizeControls: Bool {
        if model.tool == .text { return true }
        guard model.tool == .select,
              let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return false }
        return selected.tool == .text
    }

    private var showsArrowStyleControls: Bool {
        if model.tool == .arrow { return true }
        guard model.tool == .select,
              let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return false }
        return selected.tool == .arrow
    }

    /// Depth only means something when there is another shape to pass. The
    /// buttons stay while there is, dimmed until a shape is picked, so picking
    /// or dropping a shape never adds or removes them, and an empty editor
    /// keeps no gap for them. A shape still being drawn counts once it lands.
    private var showsLayerControls: Bool {
        model.annotations.lazy.filter { $0.id != model.draftID }.count > 1
    }

    /// Each direction dims on its own once the shape reaches that end, so the
    /// buttons never offer a move that would do nothing.
    private func canMoveSelected(_ move: ScreenshotSupport.LayerMove) -> Bool {
        guard let selectedID = model.selectedID else { return false }
        return ScreenshotSupport.canReorder(model.annotations, moving: selectedID, move)
    }

    private func layerButton(_ move: ScreenshotSupport.LayerMove,
                             symbol: String,
                             label: String) -> some View {
        Button {
            commitEditingTextIfNeeded()
            model.moveSelected(move)
        } label: {
            Image(systemName: symbol)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .disabled(!canMoveSelected(move))
        .screenshotSafeHelp(label)
        .accessibilityLabel(label)
    }

    private var showsStickerControls: Bool {
        if model.tool == .sticker { return true }
        guard model.tool == .select,
              let selectedID = model.selectedID,
              let selected = model.annotations.first(where: { $0.id == selectedID })
        else { return false }
        return selected.tool == .sticker
    }

    private var bottomRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                infoChip
                Spacer(minLength: 6)
                contextualBar
                Spacer(minLength: 6)
                zoomChip
            }
            // Small captures open at the minimum window width. Keep the
            // controls inside it rather than letting this row widen the root.
            VStack(spacing: 6) {
                contextualBar
                HStack {
                    infoChip
                    Spacer()
                    zoomChip
                }
            }
        }
    }

    @ViewBuilder
    private var contextualBar: some View {
        if model.tool == .expandCanvas {
            expansionControls
        } else if model.tool == .crop, model.cropDraft != nil {
            cropBar
        } else {
            styleBar
        }
    }

    @State private var expansionFillChoice = 0
    @State private var expansionCustomColor = Color.white

    private var expansionControls: some View {
        HStack(spacing: 10) {
            Picker(strings.colorLabel, selection: $expansionFillChoice) {
                Text(strings.canvasFillWhite).tag(0)
                Text(strings.canvasFillTransparent).tag(1)
                Text(strings.canvasFillCustom).tag(2)
            }
            // The choices name themselves; the label stays for VoiceOver.
            .labelsHidden()
            .fixedSize()
            .onChange(of: expansionFillChoice) { _, _ in updateExpansionFill() }
            if expansionFillChoice == 2 {
                // The fill picker beside it already names the custom color.
                ColorPicker(strings.canvasFillCustom, selection: $expansionCustomColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: expansionCustomColor) { _, _ in updateExpansionFill() }
            }
            let size = model.expansionDraft?.size ?? model.imageSize
            Text("\(Int(size.width)) × \(Int(size.height)) px")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 3)
    }

    private func updateExpansionFill() {
        switch expansionFillChoice {
        case 1: model.expansionFill = .transparent
        case 2:
            let color = NSColor(expansionCustomColor).usingColorSpace(.sRGB) ?? .white
            model.expansionFill = .color(red: Double(color.redComponent),
                                        green: Double(color.greenComponent), blue: Double(color.blueComponent))
        default: model.expansionFill = .white
        }
    }

    private var styleBar: some View {
        HStack(spacing: 10) {
            if showsArrowStyleControls {
                arrowStyleMenu
                Divider().frame(height: 16)
            }
            if showsStickerControls {
                stickerMenu
                Divider().frame(height: 16)
            }
            if showsBlurControls {
                blurStyleMenu
                blurTextOnlyButton
                if model.blurStyle.usesStrength {
                    blurLevelControl
                }
                Divider().frame(height: 16)
            }
            if showsSpotlightControls {
                spotlightDimControl
                Divider().frame(height: 16)
            }
            if showsColorControls {
                HStack(spacing: 4) {
                    ForEach(ScreenshotSupport.ColorID.allCases, id: \.self) { colorID in
                        colorDot(colorID)
                    }
                }
                Divider().frame(height: 16)
                if showsTextSizeControls {
                    textSizeControl
                } else {
                    HStack(spacing: 3) {
                        ForEach(ScreenshotSupport.StrokeID.allCases, id: \.self) { stroke in
                            strokeGlyph(stroke)
                        }
                    }
                }
                Divider().frame(height: 16)
            }
            if showsLayerControls {
                layerButton(.backward, symbol: "square.2.layers.3d.bottom.filled",
                            label: strings.sendBackward)
                layerButton(.forward, symbol: "square.2.layers.3d.top.filled",
                            label: strings.bringForward)
                Divider().frame(height: 16)
            }
            annotationShadowButton
            Divider().frame(height: 16)
            backdropButton
            Divider().frame(height: 16)
            watermarkButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 3)
    }

    /// The same kind of menu as the sticker picker: an inline picker gives
    /// each style a native row with a checkmark, and the sample images come
    /// from the editor's own renderer, so the menu shows exactly what draws.
    private var arrowStyleMenu: some View {
        Menu {
            Picker(strings.arrowStyleLabel, selection: $model.arrowStyle) {
                ForEach(ScreenshotSupport.ArrowStyleID.allCases, id: \.self) { style in
                    Label {
                        Text(strings.arrowStyleTitle(style))
                    } icon: {
                        Image(nsImage: ScreenshotArrowStyleSamples.image(for: style))
                    }
                    .tag(style)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Image(nsImage: ScreenshotArrowStyleSamples.image(for: model.arrowStyle))
                    .renderingMode(.template)
                Text(strings.arrowStyleTitle(model.arrowStyle))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .screenshotSafeHelp(strings.arrowStyleLabel)
        .accessibilityLabel(strings.arrowStyleLabel)
    }

    private var stickerMenu: some View {
        Menu {
            ForEach(ScreenshotSupport.StickerID.allCases, id: \.self) { sticker in
                Button {
                    model.sticker = sticker
                } label: {
                    HStack {
                        Text(sticker.glyph)
                        if model.sticker == sticker {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(model.sticker.glyph)
                    .font(.system(size: 16))
                Text(strings.toolSticker)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .screenshotSafeHelp(strings.toolSticker)
        .accessibilityLabel(strings.toolSticker)
    }

    private var cropBar: some View {
        HStack(spacing: 8) {
            Button(strings.cancel) {
                model.tool = .select
            }
            Button(strings.cropApply) {
                model.applyCrop()
            }
            .buttonStyle(.borderedProminent)
            .screenshotSafeHelp("⏎")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 3)
    }

    private func colorDot(_ colorID: ScreenshotSupport.ColorID) -> some View {
        let selected = model.color == colorID
        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                model.color = colorID
            }
        } label: {
            ZStack {
                Circle()
                    .fill(Color(nsColor: ScreenshotRenderer.nsColor(colorID)))
                    .frame(width: 17, height: 17)
                    .overlay(
                        Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5)
                    )
                if selected {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.9), lineWidth: 1.5)
                        .frame(width: 23, height: 23)
                }
            }
            .frame(width: 24, height: 24)
            .scaleEffect(selected ? 1.05 : 1)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(strings.colorLabel)
    }

    /// Line-weight glyphs with three increasing stroke widths.
    private func strokeGlyph(_ stroke: ScreenshotSupport.StrokeID) -> some View {
        let selected = model.stroke == stroke
        let height: CGFloat = switch stroke {
        case .small: 1.8
        case .medium: 3.4
        case .large: 5.4
        }
        return Button {
            model.stroke = stroke
        } label: {
            Capsule()
                .fill(selected ? Color.accentColor : Color.primary.opacity(0.6))
                .frame(width: 15, height: height)
                .frame(width: 25, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.18) : .clear)
                )
        }
        .buttonStyle(.borderless)
        .screenshotSafeHelp(strings.strokeLabel)
        .accessibilityLabel(strings.strokeLabel)
    }

    /// Smaller and larger buttons step through the presets; the menu jumps
    /// straight to any of them.
    private var textSizeControl: some View {
        HStack(spacing: 1) {
            textSizeStepButton(up: false)
            Menu {
                Picker(strings.fontSizeLabel, selection: $model.textSize) {
                    ForEach(ScreenshotSupport.textSizes, id: \.self) { size in
                        Text("\(size) pt").tag(size)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text("\(model.textSize) pt")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            textSizeStepButton(up: true)
        }
        .screenshotSafeHelp(strings.fontSizeLabel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(strings.fontSizeLabel)
    }

    /// Pixelate, blur or erase, picked the way an arrow style is.
    private var blurStyleMenu: some View {
        Menu {
            Picker(strings.blurStyleLabel, selection: $model.blurStyle) {
                ForEach(ScreenshotSupport.BlurStyleID.allCases, id: \.self) { style in
                    Label(strings.blurStyleTitle(style), systemImage: style.screenshotSymbolName)
                        .tag(style)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.blurStyle.screenshotSymbolName)
                    .font(.system(size: 12, weight: .medium))
                Text(strings.blurStyleTitle(model.blurStyle))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .screenshotSafeHelp(strings.blurStyleLabel)
        .accessibilityLabel(strings.blurStyleLabel)
    }

    /// Covers only the text recognized inside the area and leaves the rest of
    /// the picture as it was. The name shows beside the icon because tooltips
    /// are off on macOS 27.
    private var blurTextOnlyButton: some View {
        Button {
            model.blurTextOnly.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "character.textbox")
                    .font(.system(size: 12, weight: .medium))
                Text(strings.blurTextOnly)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(model.blurTextOnly ? Color.accentColor.opacity(0.20) : .clear)
            )
            .foregroundStyle(model.blurTextOnly ? Color.accentColor : Color.primary.opacity(0.65))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.borderless)
        .fixedSize()
        .screenshotSafeHelp(strings.blurTextOnly)
        .accessibilityLabel(strings.blurTextOnly)
        .accessibilityAddTraits(model.blurTextOnly ? .isSelected : [])
    }

    /// Five steps from a light blur to a heavy one; the middle is the
    /// strength the tool always had.
    private var blurLevelControl: some View {
        let levels = ScreenshotSupport.BlurStrength.levels
        return HStack(spacing: 5) {
            Image(systemName: "aqi.low")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(model.blurLevel) },
                                  set: { model.blurLevel = Int($0.rounded()) }),
                   in: Double(levels.lowerBound)...Double(levels.upperBound),
                   step: 1)
                .controlSize(.mini)
                .frame(width: 84)
            Image(systemName: "aqi.high")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(height: 24)
        .screenshotSafeHelp(strings.blurStrengthLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(strings.blurStrengthLabel)
        .accessibilityValue("\(model.blurLevel)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.blurLevel = min(levels.upperBound, model.blurLevel + 1)
            case .decrement: model.blurLevel = max(levels.lowerBound, model.blurLevel - 1)
            @unknown default: break
            }
        }
    }

    /// From leaving the outside untouched to turning it black, shaped like
    /// the blur strength control beside it. A stepped slider would draw 21
    /// tick marks, so it stays continuous and its value settles on 5% steps.
    private var spotlightDimControl: some View {
        let step: CGFloat = 0.05
        return HStack(spacing: 5) {
            // Daylight to night reads at 11 pt; sun.max and sun.min do not.
            Image(systemName: "sun.max.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Slider(value: spotlightDimValue, in: 0...1)
                .controlSize(.mini)
                .frame(width: 84)
            Image(systemName: "moon.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(height: 24)
        .screenshotSafeHelp(strings.spotlightDimStrengthLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(strings.spotlightDimStrengthLabel)
        .accessibilityValue(Double(model.spotlightDimStrength)
            .formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: spotlightDimValue.wrappedValue = model.spotlightDimStrength + step
            case .decrement: spotlightDimValue.wrappedValue = model.spotlightDimStrength - step
            @unknown default: break
            }
        }
    }

    private var spotlightDimValue: Binding<CGFloat> {
        Binding(get: { model.spotlightDimStrength },
                set: { model.spotlightDimStrength = ScreenshotSupport.steppedSpotlightDim($0) })
    }

    private func textSizeStepButton(up: Bool) -> some View {
        let next = ScreenshotSupport.steppedTextSize(from: model.textSize, up: up)
        return Button {
            if let next { model.textSize = next }
        } label: {
            Image(systemName: up ? "textformat.size.larger" : "textformat.size.smaller")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .disabled(next == nil)
        .accessibilityLabel(strings.fontSizeLabel + (up ? " +" : " −"))
    }

    private var annotationShadowButton: some View {
        Button {
            model.annotationShadowsEnabled.toggle()
        } label: {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 25, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(model.annotationShadowsEnabled
                                ? Color.accentColor.opacity(0.20) : .clear)
                )
                .foregroundStyle(model.annotationShadowsEnabled
                                    ? Color.accentColor : Color.primary.opacity(0.65))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.borderless)
        .screenshotSafeHelp(strings.shadowLabel)
        .accessibilityLabel(strings.shadowLabel)
        .accessibilityAddTraits(model.annotationShadowsEnabled ? .isSelected : [])
    }

    private var backdropButton: some View {
        // A plain view with an explicit tap gesture: every point of the
        // control opens the popover, swatch included, with a hover wash so
        // it reads as one button.
        HStack(spacing: 6) {
            Group {
                switch model.backdropStyle.sanitized().kind {
                case .none:
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.85))
                case .image:
                    Image(systemName: "photo.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.85))
                case .preset, .solid, .gradient:
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(fillPreview(for: model.backdropStyle))
                        .frame(width: 21, height: 14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(.white.opacity(0.7), lineWidth: 1)
                        )
                }
            }
            Text(strings.backdropLabel)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(backdropButtonHovered ? Color.primary.opacity(0.10) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { inside in backdropButtonHovered = inside }
        .onTapGesture { backdropPopoverShown.toggle() }
        .screenshotSafeHelp(strings.backdropLabel)
        .accessibilityLabel(strings.backdropLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { backdropPopoverShown.toggle() }
        .popover(isPresented: $backdropPopoverShown, arrowEdge: .top) {
            ScreenshotBackdropPopover(model: model)
        }
    }

    @State private var backdropButtonHovered = false

    private var watermarkButton: some View {
        // Built like the backdrop button: one tappable surface with a hover
        // wash, tinted while a mark is actually on the capture.
        let active = model.showsWatermark
        return HStack(spacing: 6) {
            Image(systemName: "signature")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(0.85))
            Text(strings.watermarkLabel)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(watermarkButtonHovered ? Color.primary.opacity(0.10) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { inside in watermarkButtonHovered = inside }
        .onTapGesture { watermarkPopoverShown.toggle() }
        .screenshotSafeHelp(strings.watermarkLabel)
        .accessibilityLabel(strings.watermarkLabel)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { watermarkPopoverShown.toggle() }
        .popover(isPresented: $watermarkPopoverShown, arrowEdge: .top) {
            ScreenshotWatermarkPopover(model: model)
        }
    }

    @State private var watermarkButtonHovered = false

    private func fillPreview(for style: ScreenshotSupport.BackdropStyle) -> LinearGradient {
        let colors = BackdropPickerAssets.previewColors(for: style)
        return LinearGradient(colors: colors,
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - Corner chips

    private var infoChip: some View {
        HStack(spacing: 8) {
            dragOutHandle
            Text(dimensionsLabel)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private var zoomChip: some View {
        HStack(spacing: 3) {
            zoomButton(active: model.zoomOverride == nil, help: "⌘0") {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 11, weight: .medium))
            } action: {
                model.zoomOverride = nil
            }
            Text(zoomPercentLabel)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 38)
                .lineLimit(1)
                .fixedSize()
            zoomButton(active: isActualZoom, help: "⌘1") {
                Text("1:1")
                    .font(.system(size: 11, weight: .medium))
            } action: {
                model.zoomOverride = 1 / model.scale
            }
        }
        .padding(4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .screenshotSafeHelp("⌃ scroll · ⌘+ ⌘-")
    }

    private func zoomButton<Label: View>(active: Bool,
                                         help: String,
                                         @ViewBuilder label: () -> Label,
                                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .frame(width: 30, height: 20)
                .background(active ? Color.accentColor : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.borderless)
        .screenshotSafeHelp(help)
    }

    private var isActualZoom: Bool {
        guard let override = model.zoomOverride else { return false }
        return abs(override - 1 / model.scale) < 0.001
    }

    private var zoomPercentLabel: String {
        let zoom = model.zoomOverride ?? model.currentDisplayZoom
        return "\(Int((zoom * model.scale * 100).rounded()))%"
    }

    private var dimensionsLabel: String {
        let width = Int(model.imageSize.width)
        let height = Int(model.imageSize.height)
        let retina = model.scale > 1 ? "  @\(Int(model.scale))x" : ""
        return "\(width) × \(height) px\(retina)"
    }

    /// A draggable control that exports the flattened image. Lives in infoChip
    /// (bottom row), not the top toolbar — that region overlaps the
    /// window's real system title bar, where no subview-level override
    /// can reliably stop AppKit from treating a click as "move the
    /// window."
    private var dragOutHandle: some View {
        Label(strings.dragOutHandleLabel, systemImage: "arrow.up.doc")
            .labelStyle(.iconOnly)
            .font(.system(size: 11, weight: .medium))
            .frame(width: 26, height: 18)
            .contentShape(Rectangle())
            .onDrag {
                commitEditingTextIfNeeded()
                guard let export = model.exportImage(),
                      let provider = ScreenshotService.dragItemProvider(
                          image: export.image,
                          scale: export.scale,
                          strings: strings,
                          preferredFormat: controller.sourceFormat
                      )
                else { return NSItemProvider() }
                model.markExported()
                return provider
            }
            .screenshotSafeHelp(strings.dragOutHandleLabel)
            .accessibilityLabel(strings.dragOutHandleLabel)
    }
}

private struct ScreenshotEditorSharedLinkView: View {
    let record: ScreenshotShareRecord
    let strings: ScreenshotFeatureStrings
    let close: () -> Void
    @State private var deleting = false
    @State private var showingDeleteError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(strings.sharedLinksTitle, systemImage: "link")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(strings.done, action: close)
                    .keyboardShortcut(.defaultAction)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(record.url.absoluteString)
                    .font(.system(.body, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: 4) {
                    Text(strings.expiresLabel)
                    Text(record.expiresAt, style: .relative)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            }

            HStack {
                Spacer()
                Button {
                    if ScreenshotShareService.shared.copy(record.url) {
                        QuickToolHUD.show(icon: "link", message: strings.sharedHUD)
                    } else {
                        NSSound.beep()
                    }
                } label: {
                    Label(strings.copyLink, systemImage: "doc.on.doc")
                }
                .keyboardShortcut("c", modifiers: .command)
                Button(role: .destructive) {
                    deleteLink()
                } label: {
                    if deleting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(strings.deleteLink, systemImage: "trash")
                    }
                }
                .disabled(deleting)
            }
        }
        .padding(20)
        .frame(width: 480)
        .alert(strings.deleteFailedHUD, isPresented: $showingDeleteError) {
            Button(strings.done, role: .cancel) {}
        }
    }

    private func deleteLink() {
        deleting = true
        Task { @MainActor in
            do {
                try await ScreenshotShareService.shared.delete(record)
                QuickToolHUD.show(icon: "link", message: strings.linkDeletedHUD)
                close()
            } catch {
                deleting = false
                showingDeleteError = true
            }
        }
    }
}

extension ScreenshotSupport.Tool {
    var screenshotSymbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .freehand: return "scribble.variable"
        case .highlight: return "highlighter"
        case .text: return "textformat"
        case .sticker: return "face.smiling"
        case .counter: return "1.circle"
        case .pixelate: return "aqi.medium"
        case .redact: return "rectangle.fill"
        case .crop: return "crop"
        case .spotlight: return "viewfinder"
        case .image: return "photo"
        case .expandCanvas: return "arrow.up.left.and.arrow.down.right"
        }
    }

    func screenshotTitle(_ strings: ScreenshotFeatureStrings) -> String {
        switch self {
        case .select: return strings.toolSelect
        case .arrow: return strings.toolArrow
        case .line: return strings.toolLine
        case .rect: return strings.toolRect
        case .ellipse: return strings.toolEllipse
        case .freehand: return strings.toolFreehand
        case .highlight: return strings.toolHighlight
        case .text: return strings.toolText
        case .sticker: return strings.toolSticker
        case .counter: return strings.toolCounter
        case .pixelate: return strings.toolBlur
        case .redact: return strings.toolRedact
        case .crop: return strings.toolCrop
        case .spotlight: return strings.toolSpotlight
        case .image: return strings.pastedImage
        case .expandCanvas: return strings.toolExpandCanvas
        }
    }
}

extension ScreenshotSupport.BlurStyleID {
    var screenshotSymbolName: String {
        switch self {
        case .pixelate: return "aqi.medium"
        case .blur: return "drop.halffull"
        case .erase: return "eraser"
        }
    }
}

/// Small samples of each arrow style, drawn by the editor's own renderer so
/// the menu and the toolbar show exactly what a stroke will look like. They
/// are templates, so menus tint them like their text.
private enum ScreenshotArrowStyleSamples {
    private static let images: [ScreenshotSupport.ArrowStyleID: NSImage] = Dictionary(
        uniqueKeysWithValues: ScreenshotSupport.ArrowStyleID.allCases.map { ($0, render($0)) })

    static func image(for style: ScreenshotSupport.ArrowStyleID) -> NSImage {
        images[style] ?? render(style)
    }

    private static func render(_ style: ScreenshotSupport.ArrowStyleID) -> NSImage {
        let size = NSSize(width: 36, height: 16)
        let image = NSImage(size: size)
        image.isTemplate = true
        // Rasterized at 2x so the sample stays crisp on Retina displays.
        let scale: CGFloat = 2
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                            pixelsWide: Int(pixels.width),
                                            pixelsHigh: Int(pixels.height),
                                            bitsPerSample: 8,
                                            samplesPerPixel: 4,
                                            hasAlpha: true,
                                            isPlanar: false,
                                            colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0,
                                            bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
        else { return image }
        bitmap.size = size
        // The renderer works in top-down image pixels.
        context.translateBy(x: 0, y: pixels.height)
        context.scaleBy(x: 1, y: -1)
        // A thin sample; the fixed seed keeps the scribbly one stable.
        let sample = ScreenshotSupport.Annotation(
            tool: .arrow,
            points: [CGPoint(x: 3 * scale, y: pixels.height / 2),
                     CGPoint(x: pixels.width - 3 * scale, y: pixels.height / 2)],
            color: .black,
            stroke: .small,
            arrowStyle: style,
            scribbleSeed: 0x5343524942424C59)
        ScreenshotRenderer.drawAnnotations([sample],
                                           in: context,
                                           blurSources: .none,
                                           imageSize: pixels,
                                           scale: scale,
                                           annotationShadowsEnabled: false)
        image.addRepresentation(bitmap)
        return image
    }
}

extension View {
    /// SwiftUI's system tooltip bridge crashes on the current macOS 27 beta
    /// while routing hover events. Keep accessibility labels everywhere and
    /// use native hover help on earlier systems.
    @ViewBuilder
    func screenshotSafeHelp(_ text: String) -> some View {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            self
        } else {
            help(text)
        }
    }
}
