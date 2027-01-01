// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchView: View {
    @ObservedObject var service: NotchService
    @ObservedObject var dismissPresentation: NotchContentDismissPresentation = NotchContentDismissPresentation()
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var launcher = QuickLauncherService.shared
    @ObservedObject private var adaptiveContrast = NotchAdaptiveContrast.shared
    @AppStorage(DefaultsKey.notchLiquidGlassEnabled) private var glass = false
    @AppStorage(DefaultsKey.notchLiquidGlassStyle) private var glassStyleRaw = ""
    @AppStorage(DefaultsKey.notchLevelBelow) private var levelBelow = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var glassNamespace
    private var text: NotchStrings { FeatureStrings.notch(l10n.language) }

    var body: some View {
        let holdingExpanded = showsExpandedSurface || dismissPresentation.isDismissing
        if showsExpandedSurface {
            dismissPresentation.noteExpandedActive(
                kind: service.showingCommandBar ? .commandBar : .page,
                bodyIsLight: bodyIsLight,
                usesGlassSurface: usesGlassSurface,
                upperBodyIsLight: upperBodyIsLight,
                lowerBodyIsLight: lowerBodyIsLight
            )
        } else if !dismissPresentation.isDismissing,
                  service.noticeExpanded || service.captureControls != nil || service.peeking || service.dragPlaceholder {
            dismissPresentation.noteExpandedInactive()
        }
        let effectiveGlassSurface = (!showsExpandedSurface && dismissPresentation.isDismissing)
            ? dismissPresentation.dismissingUsesGlassSurface
            : usesGlassSurface
        let frameSize = holdingExpanded
            ? (showsExpandedSurface ? service.surfaceSize : dismissPresentation.capturedSize)
            : service.surfaceSize
        return Group {
            if holdingExpanded {
                let kind: NotchContentDismissPresentation.ExpandedKind = showsExpandedSurface
                    ? (service.showingCommandBar ? .commandBar : .page)
                    : dismissPresentation.dismissingKind
                let isLight = showsExpandedSurface ? bodyIsLight : dismissPresentation.dismissingBodyIsLight
                expandedSurface(kind: kind, isLight: isLight)
                    .environment(\.notchUpperLightOverride, showsExpandedSurface ? nil : dismissPresentation.dismissingUpperBodyIsLight)
                    .environment(\.notchLowerLightOverride, showsExpandedSurface ? nil : dismissPresentation.dismissingLowerBodyIsLight)
                    .allowsHitTesting(showsExpandedSurface)
                    .accessibilityHidden(!showsExpandedSurface)
            } else {
                nonExpandedSurface
                    // An activity arriving over the resting companion fades in as the
                    // companion fades out, and one ending fades back into it, instead
                    // of cutting from one to the other in a frame. A song leaving has its
                    // own departure. A companion that stays to react is drawn over the
                    // new strip where it stood, so the swap under it is left
                    // unanimated: two of it crossfading in one place would dim it.
                    .transaction(value: service.compactActivity) { transaction in
                        guard !reduceMotion, !service.mascotLingers else { return }
                        let arrives = service.compactActivity != nil && service.mascotJustRested
                        let leaves = service.compactActivity == nil && service.mascotAtRest
                            && service.departingMusic == nil && service.lingeringMusic == nil
                        guard arrives || leaves else { return }
                        transaction.animation = .easeInOut(duration: NotchMascotMotion.restCrossfade)
                    }
            }
        }
        .modifier(NotchGlassIdentity(active: effectiveGlassSurface, id: "notch.surface", namespace: glassNamespace))
        .modifier(NotchGlassContainer(spacing: 12))
        .frame(width: frameSize.width, height: frameSize.height, alignment: .top)
        .foregroundStyle(.white)
        // The window server leaves SwiftUI content that ignores hit tests
        // out of its own hit test unless it is fully opaque. The backdrop
        // ignores them (allowsHitTesting(false) in NotchSurfaceBackground),
        // and open glass has no opaque black beneath it, so a click or a
        // wheel over empty glass would reach the window behind: the page
        // stops scrolling between cards and the island loses focus. A fill
        // too faint to see takes hit tests and keeps the surface in this
        // window, as the opaque black of a black island does.
        .background(alignment: .top) {
            shape.offset(x: service.surfaceShift).fill(Color.black.opacity(0.01))
                .frame(width: service.surfaceSize.width, height: service.surfaceSize.height, alignment: .top)
                .contentShape(shape.offset(x: service.surfaceShift))
                .onTapGesture { }
        }
        .onChange(of: reduceTransparency) {
            DispatchQueue.main.async { service.refreshPresentation(animated: false) }
        }
        .onChange(of: contrast) {
            DispatchQueue.main.async { service.refreshPresentation(animated: false) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .environment(\.notchPresentation, true)
        .environment(\.notchGlassSurface, effectiveGlassSurface)
        .tint(.white)
        .accessibilityIdentifier("notch.surface")
    }

    private var resolvedGlassStyle: NotchLiquidGlassStyle {
        NotchLiquidGlassStyle.resolved(enabled: glass, stored: glassStyleRaw)
    }

    private var usesGlassSurface: Bool {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), resolvedGlassStyle != .normal, !reduceTransparency {
            // Resting wings, compact activities and small status notices keep
            // blending into the physical camera cutout.
            return service.usesGlassSurface
        }
#endif
        return false
    }

    private var glassStyle: NotchLiquidGlassStyle {
        usesGlassSurface ? resolvedGlassStyle : .normal
    }

    private var bodyIsLight: Bool {
        glassStyle == .full && service.expanded && adaptiveContrast.bodyIsLight
    }

    private var upperBodyIsLight: Bool {
        glassStyle == .full && service.expanded && adaptiveContrast.upperBodyIsLight
    }

    private var lowerBodyIsLight: Bool {
        (glassStyle == .full || glassStyle == .semi) && service.expanded && adaptiveContrast.lowerBodyIsLight
    }

    private var shape: NotchShape {
        NotchShape.island(height: service.surfaceSize.height, geometry: service.geometry)
    }

    private var showsExpandedSurface: Bool {
        service.expanded && !service.fullscreenCompact && service.captureControls == nil
    }

    @ViewBuilder private func expandedSurface(kind: NotchContentDismissPresentation.ExpandedKind, isLight: Bool) -> some View {
        switch kind {
        case .commandBar:
            commandBarPage(size: service.expanded ? service.surfaceSize : dismissPresentation.capturedSize)
        case .page:
            expandedView(isLight: isLight)
        }
    }

    @ViewBuilder private var nonExpandedSurface: some View {
        if service.fullscreenCompact {
            Color.clear.accessibilityHidden(true)
        } else if let options = service.captureControls {
            if service.captureControlsCollapsed, floats {
                NotchCapsuleCaptureStrip(symbol: options.selectedTool.systemImageName, geometry: service.geometry,
                                         size: service.surfaceSize)
            } else if service.captureControlsCollapsed {
                HStack(spacing: 0) {
                    Image(systemName: options.selectedTool.systemImageName).frame(width: 28)
                    Color.clear.frame(width: service.geometry.cameraWidth)
                    Image(systemName: "chevron.down").frame(width: 28)
                }
                .font(.system(size: 10, weight: .semibold))
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
            } else {
                NotchCaptureControlsView(options: options, service: service, layout: service.captureControlsLayout)
            }
        } else if service.dragPlaceholder {
            Group {
                if service.mascotOn {
                    // The companion stands by the hint and watches the file come.
                    HStack(spacing: 8) {
                        NotchMascotView(look: NotchMascotSupport.look(), size: 20, followsDrag: true)
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                        Text(text.dropHint)
                    }
                } else {
                    Label(text.dropHint, systemImage: "tray.and.arrow.down")
                }
            }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.24),
                                      style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, 18)
                .padding(.top, service.geometry.safeContentTop)
        } else if let notice = service.stripNotice {
            if service.noticeExpanded, let content = notice.notification {
                NotchNotificationPreviewView(notice: notice, content: content, service: service)
                    .padding(.horizontal, NotchLayout.horizontalInset)
                    .padding(.top, service.geometry.safeContentTop)
                    .padding(.bottom, NotchLayout.bottomInset)
                    .frame(width: service.surfaceSize.width, height: service.surfaceSize.height, alignment: .top)
                    .id(notice.clickTarget)
            } else {
                Button {
                    service.activateNotice(notice)
                } label: {
                    Group {
                        if floats {
                            // A departing notice keeps its own row while the capsule closes.
                            NotchCapsuleNoticeView(notice: notice, geometry: service.geometry,
                                                   size: service.notice == nil ? service.capsuleNoticeSurface(notice)
                                                       : service.surfaceSize)
                        } else {
                            NotchNoticeView(notice: notice, geometry: service.geometry, hidesMascot: service.mascotBridging)
                        }
                    }
                    // Beside a camera the notice reaches further toward its
                    // wider side, and takes clicks all the way to its end.
                    .contentShape(Rectangle().offset(x: floats ? 0
                        : service.geometry.noticeShift(notice.wings(in: service.geometry))))
                }
                // A floating capsule lights up under the pointer. Beside a
                // camera the wash would outline the housing, so the notch keeps
                // its notices plain, as its other strips are.
                .buttonStyle(NotchButtonStyle(cornerRadius: 14, lifts: false, highlights: floats))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(notice.accessibilityText)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { service.activateNotice(notice) }
                .accessibilityHint(text.open)
                .id(notice.clickTarget)
                .transition(.opacity)
            }
        } else if service.peeking {
            HStack {
                navigation
                Spacer(minLength: 8)
                NotchIconButton(symbol: "chevron.down", title: text.open) { service.open() }
            }
            .padding(.horizontal, NotchLayout.horizontalInset).padding(.top, service.geometry.safeContentTop)
        } else if let activity = service.compactActivity {
            if service.showsCompactActivityPicker {
                let layout = service.compactActivityPickerLayout
                VStack(spacing: 0) {
                    let strip = service.compactStripSize(for: activity, companion: service.compactCompanion)
                    ZStack(alignment: .top) {
                        activityStrip(activity, size: strip)
                            .frame(width: strip.width, height: layout.headerHeight, alignment: .top)
                            .id(NotchPickedStrip(activity: activity, companion: service.compactCompanion))
                            .transition(.blurReplace)
                    }
                    .frame(height: layout.headerHeight, alignment: .top)
                    NotchActivityPicker(activities: service.compactActivities, selected: activity,
                                        combinations: service.compactActivityCombinations,
                                        combination: service.compactCompanion.map {
                                            NotchActivityCombination(primary: activity, companion: $0)
                                        },
                                        columns: layout.columns, language: l10n.language,
                                        select: service.selectCompactActivity, combine: service.selectCompactCombination)
                        .padding(.horizontal, NotchActivityPickerLayout.horizontalInset)
                        .padding(.vertical, NotchActivityPickerLayout.verticalInset)
                }
            } else {
                // Hover grows the capsule around its strip, as it grows the
                // notch around its wings. Drawn at the grown size, a song's
                // cover and bars jumped out at once while the shape still grew.
                let strip = service.compactStripSize(for: activity, companion: service.compactCompanion)
                activityStrip(activity, size: strip)
                    .modifier(NotchMascotActivityVisit(service: service,
                                                       track: service.mascotTrack(overActivityStrip: strip),
                                                       ownStrip: true))
                    .transition(companionSwap)
            }
        } else if let departingMusic = service.departingMusic ?? service.lingeringMusic {
            Group {
                if floats { NotchCapsuleMusicStrip(service: service, snapshot: departingMusic) }
                else { NotchMusicStrip(service: service, snapshot: departingMusic) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else if floats {
            NotchCapsuleRestingView(service: service, size: service.surfaceSize)
                .transition(companionSwap)
        } else {
            compact
                .transition(companionSwap)
        }
    }

    /// The island floats as a capsule, whose strips run end to end.
    private var floats: Bool { service.geometry.floats }

    /// A strip and the companion at rest swap through black, where a
    /// crossfade would show it half faded over the strip's text.
    private var companionSwap: AnyTransition { service.mascotAtRest ? .notchFadeThrough : .opacity }

    /// `size` is the capsule's; a hanging strip keeps the camera's geometry.
    @ViewBuilder private func activityStrip(_ activity: NotchCompactActivity, size: CGSize) -> some View {
        if floats {
            switch activity {
            case .timer: NotchCapsuleTimerStrip(service: service, size: size)
            case .watch: NotchCapsuleWatchStrip(service: service, size: size)
            case .downloads: NotchCapsuleDownloadStrip(service: service, size: size)
            case .agents: NotchCapsuleAgentStrip(service: service, size: size)
            case .calendar: NotchCapsuleCalendarStrip(service: service, size: size)
            case .music: NotchCapsuleMusicStrip(service: service, size: size, interactive: true)
            case .keepAwake: NotchCapsuleKeepAwakeStrip(service: service, size: size)
            }
        } else {
            // Handed down, the wings stay as they were drawn while a strip
            // whose activity just ended leaves, instead of following the
            // service to an island with no activity, where they are empty.
            let geometry = service.compactActivityGeometry
            switch activity {
            case .timer: NotchTimerStrip(service: service, displayGeometry: geometry)
            case .watch: NotchWatchStrip(service: service, displayGeometry: geometry)
            case .downloads: NotchDownloadStrip(service: service, displayGeometry: geometry)
            case .agents: NotchAgentStrip(service: service, displayGeometry: geometry)
            case .calendar: NotchCalendarStrip(service: service, displayGeometry: geometry)
            case .music: NotchMusicStrip(service: service, displayGeometry: geometry, interactive: true)
            case .keepAwake: NotchKeepAwakeStrip(service: service, displayGeometry: geometry)
            }
        }
    }

    private var compact: some View { NotchRestingStrip(service: service) }

    /// The Command Bar in the open island: its field below the camera, its
    /// list below the field, and the island as tall as the two.
    private func commandBarPage(size: CGSize) -> some View {
        CommandBarView(presentation: .island)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { service.updateCommandBarHeight($0) }
            .padding(.top, service.geometry.safeContentTop)
            .frame(width: size.width, height: size.height, alignment: .top)
    }

    private var showsDetail: Bool { service.showingAppPanel || service.selectedMetric != nil }

    /// The open island names no page. Its top row holds the page's own
    /// controls, beside the camera where they fit, as a phone's island wraps
    /// its camera, and the page takes the rest; the player wraps the camera
    /// itself. Pin, Settings and Close live in the island's menu, a secondary
    /// click away anywhere on it, and Settings on Command-Comma too.
    private func expandedView(isLight: Bool) -> some View {
        let geometry = service.expandedGeometry
        let pageSize = service.pageExpandedSize
        let contentSize = geometry.contentSize(for: pageSize)
        let expandedSize = service.expandedSize(for: pageSize)
        let band = NotchBand(geometry: geometry, contentWidth: contentSize.width)
        let feedback = headerFeedback
        let readsBelow = feedback != nil && levelBelow && !service.choosingFileDropDestination
            && service.levelRowFits(pageHeight: pageSize.height)
        let topFeedback = readsBelow ? nil : feedback
        let bottomFeedback = readsBelow ? feedback : nil
        let wraps = geometry.pageTop == .wrapsCamera
        return page
            .frame(width: contentSize.width, height: contentSize.height, alignment: .top)
            .clipShape(NotchPageClip(top: geometry.pageTopInset))
            .environment(\.colorScheme, isLight ? .light : .dark)
            .environment(\.notchLightBackground, isLight)
            .foregroundStyle(isLight ? Color.black.opacity(0.88) : .white)
            .tint(isLight ? Color.black.opacity(0.88) : .white)
            .animation(NotchMotionTokens.adaptiveInk(reduceMotion: reduceMotion), value: isLight)
            // With no title on screen, VoiceOver still names the page.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(pageName)
            // The island's own actions sit in its secondary-click menu, with
            // no button of their own in the row; VoiceOver lists them here.
            .accessibilityAction(named: service.pinned ? text.unpin : text.pin) { service.pinned.toggle() }
            .accessibilityAction(named: l10n.s.menuSettings) { service.openSettings() }
            .accessibilityAction(named: text.collapse) { service.collapse() }
            .padding(.top, geometry.pageTopInset - geometry.headerTopInset)
            .overlayPreferenceValue(NotchBandKey.self, alignment: .top) { items in
                if geometry.headerRowHeight > 0 {
                    bandRow(items, band: band, wraps: wraps, feedback: topFeedback)
                        .environment(\.colorScheme, .dark)
                        .environment(\.notchLightBackground, false)
                        .foregroundStyle(.white)
                        .tint(.white)
                } else if let feedback = topFeedback {
                    // With no row, the reading covers the page's top corner on
                    // the side a row would give it, for the moment it shows.
                    NotchExpandedLevelView(notice: feedback)
                        .padding(.horizontal, 10)
                        .frame(width: 170, height: 28)
                        .background(.black, in: Capsule())
                        .frame(maxWidth: .infinity, alignment: wraps ? .trailing : .leading)
                }
            }
            .environment(\.notchBand, band)
            .padding(.horizontal, NotchLayout.horizontalInset)
            .padding(.top, geometry.headerTopInset)
            .padding(.bottom, NotchLayout.bottomInset)
            .frame(width: expandedSize.width, height: expandedSize.height, alignment: .top)
            // The island grows by the row while the reading shows there.
            .overlay(alignment: .bottom) {
                if let feedback = bottomFeedback {
                    NotchExpandedLevelView(notice: feedback)
                        .padding(.horizontal, 10)
                        .frame(width: 170, height: 28)
                        .background(.black, in: Capsule())
                        .padding(.bottom, NotchLayout.bottomInset)
                }
            }
            .onChange(of: bottomFeedback != nil, initial: true) { _, shows in service.setLevelRowVisible(shows) }
            .contentShape(Rectangle())
            .contextMenu { NotchIslandContextMenu() }
            // Opening the island makes its panel key, so Keyboard navigation would ring
            // the first control. Show the ring once keyboard input begins.
            .focusEffectDisabled(!service.showsKeyboardFocus)
            .onAppear { UpdateService.shared.checkIfStale() }
    }

    private var pageName: String {
        if service.showingSections { return text.sectionsTitle }
        if showsDetail || service.modules.isEmpty { return service.detailTitle }
        return service.selected.title(l10n.language)
    }

    @ViewBuilder private var page: some View {
        if service.showingSections {
            NotchSectionsView(service: service)
        } else if scrollsVertically {
            ScrollView {
                content
                    .frame(height: contentOverflows ? pageSize.height : nil)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
            }
            .scrollIndicators(.automatic)
            .notchScrollEdgeFade()
        } else {
            content
        }
    }

    /// The row: the island's way back or to the sections leads it, and an
    /// update or the pin ends it, around what the page puts there. A page
    /// that wraps the camera lays out the leading side itself.
    private func bandRow(_ items: NotchBandItems, band: NotchBand, wraps: Bool, feedback: NotchNotice?) -> some View {
        // Across a full row the home page's levels fill the leading side, so
        // a reading takes the trailing end and they make room for it.
        let homeRow = !band.besideCamera && service.selected == .controls && !showsDetail
            && !service.showingSections && !service.modules.isEmpty
        let homeReading = homeRow
            ? NotchLayout.homeReadingWidth(levels: NotchSupport.controls().filter(\.isLevel).count, side: band.leadingRoom) : nil
        let side: HorizontalEdge = wraps || homeReading != nil ? .trailing : .leading
        let readingWidth = homeReading ?? (band.besideCamera ? band.side : min(band.side, 220))
        let makesRoom = homeReading != nil && feedback != nil
        // A level reading covers its side for the moment it shows; the
        // controls there stay mounted, so a search keeps its focus.
        return NotchBandRow(band: band, covered: feedback == nil ? nil : side) {
            if !wraps {
                bandLeading(band)
                items.leading
            }
        } trailing: {
            if makesRoom {
                Color.clear.frame(width: readingWidth)
            } else {
                // The island's own marks follow the page's controls while they
                // fit their side, never pushing them under the camera; the menu
                // offers the same actions either way.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { items.trailing; trailingSections(band); updateControl(band); pinMark }
                    HStack(spacing: 6) {
                        items.trailing; trailingSections(band)
                        NotchUpdateControl(action: service.showUpdate, compact: true); pinMark
                    }
                    HStack(spacing: 6) { items.trailing; trailingSections(band); pinMark }
                    HStack(spacing: 6) { items.trailing; trailingSections(band) }
                }
            }
        }
        // The levels ease aside for the reading and back.
        .animation(NotchMotionTokens.controlSpring(reduceMotion: reduceMotion, bounce: 0.12), value: makesRoom)
        .overlay(alignment: side == .leading ? .leading : .trailing) {
            if let feedback {
                NotchExpandedLevelView(notice: feedback, showsDetail: readingWidth >= NotchLayout.levelReadingDetailWidth)
                    .frame(width: readingWidth)
            }
        }
        // Drawn here rather than in the page, the row's controls read the
        // island's language for their dates and numbers, as the page does.
        .environment(\.locale, l10n.language.formattingLocale())
    }

    /// A page that lays out its leading side itself ends its row with the
    /// way to the sections, after its own controls, where they fit together.
    @ViewBuilder private func trailingSections(_ band: NotchBand) -> some View {
        if band.trailingSectionsButton { NotchSectionsButton(action: service.toggleSections) }
    }

    private func updateControl(_ band: NotchBand) -> some View {
        NotchUpdateControl(action: service.showUpdate, compact: band.besideCamera)
    }

    /// A kept-open island says so, and one click lets it go.
    @ViewBuilder private var pinMark: some View {
        if service.pinned {
            NotchIconButton(symbol: "pin.fill", title: text.unpin, selected: true) { service.pinned = false }
        }
    }

    @ViewBuilder private func bandLeading(_ band: NotchBand) -> some View {
        if service.showingSections {
            NotchIconButton(symbol: "chevron.left", title: l10n.s.obBack, action: service.toggleSections)
            // Beside the camera the field takes the rest of its side.
            NotchSectionSearch(service: service, maximumFieldWidth: band.besideCamera ? .infinity : 150)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if showsDetail {
            NotchBandBackButton(title: service.detailTitle, action: service.goBack)
        } else if band.sectionsButton {
            // Without the floating button, the sections stay one click away;
            // the row keeps it room before the page's own controls.
            NotchSectionsButton(action: service.toggleSections)
        }
    }

    /// Keep each page's minimum usable layout reachable when a custom height
    /// or the display leaves less room. The outer silhouette stays unchanged.
    private var pageSize: CGSize {
        var size = service.contentSize
        guard !showsDetail else { return size }
        switch service.selected {
        case .controls:
            let items = NotchSupport.controls()
            let shortcuts = items.filter { $0 != .music && !$0.isLevel }
            let levels = items.filter(\.isLevel).count
            let band = NotchBand(geometry: service.expandedGeometry, contentWidth: size.width)
            size.height = max(size.height, NotchLayout.controls(
                hasCards: items.contains(.music), levelRow: NotchLayout.bandLevelCount(levels, band: band) < levels,
                shortcutCount: shortcuts.count, width: size.width, height: size.height).height)
        case .timer:
            let session = NotchTimerService.shared.session
            size.height = max(size.height, NotchLayout.timer(
                mode: session.hasSession ? session.mode : NotchTimerSupport.savedMode(),
                hasSession: session.hasSession, height: size.height))
        case .calendar:
            size.height = max(size.height, NotchLayout.calendarMonthMinimumHeight)
        case .clipboard:
            // A complete card with its action row; the search is in the top row.
            size.height = max(size.height, NotchLayout.clipboardCardHeight)
        case .mixer:
            // Shorten the tracks before pushing mute and level controls offscreen.
            size.height = max(size.height, NotchLayout.mixerMinimumHeight)
        case .music:
            size.height = max(size.height, NotchLayout.musicPlayerHeight(band: service.expandedGeometry.musicBandHeight,
                                                                         playing: music.playback != nil,
                                                                         showVolume: service.musicShowsVolume))
        case .files:
            // One shelf tile and its vertical insets; the actions are in the top row.
            size.height = max(size.height, 88 + 8)
        default: break
        }
        return size
    }

    private var contentOverflows: Bool { pageSize.height > service.contentSize.height }

    private var scrollsVertically: Bool {
        guard !service.showingAppPanel else { return false }
        return contentOverflows || service.selectedMetric != nil
            || (service.selected == .captures && service.captureContent != nil)
            || (service.selected == .tools && launcher.isEditing && launcher.activeUtility == nil)
    }

    private var headerFeedback: NotchNotice? {
        guard let notice = service.notice, notice.level != nil,
              [.volume, .brightness, .keyboardLight].contains(notice.event) else { return nil }
        // The home page shows its levels in the top row, or just below it,
        // where they already move with the key; a reading over one would only
        // repeat it. A level key's event shares its name with the level it moves.
        // Brightness moves there only while its slider shows the display the
        // key moved.
        if service.selected == .controls, !showsDetail, !service.showingSections, !service.modules.isEmpty,
           let level = NotchControlItem(rawValue: notice.event.rawValue),
           NotchSupport.controls().contains(level),
           level != .brightness || BrightnessService.shared.islandSliderShowsFocusedDisplay {
            return nil
        }
        return notice
    }

    private var navigationTitle: String {
        let destination = service.reopeningDestination
        return destination.appPanel || destination.sections
            ? text.sectionsTitle : destination.module.title(l10n.language)
    }

    private var navigation: some View {
        Button(action: service.toggleSections) {
            HStack(spacing: 9) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Text(navigationTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: NotchLayout.navigationHeight)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 12, lifts: false))
        .accessibilityLabel(text.switchSection)
        .accessibilityValue(navigationTitle)
        .accessibilityIdentifier("notch.navigation")
        .help(text.switchSection + "  ⌘K")
    }

    @ViewBuilder private var content: some View {
        if service.showingAppPanel {
            MenuPanelView(notchSize: pageSize)
        } else if let metric = service.selectedMetric {
            if metric == .fan {
                NotchFanControlView()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { service.updateFanDetailHeight($0) }
            } else {
                MetricDetailView(kind: metric)
            }
        } else if service.modules.isEmpty {
            NotchEmptyView(symbol: "slider.horizontal.3", message: text.empty) {
                NotchPillButton(title: l10n.s.menuSettings, prominent: true, action: service.openSettings)
            }
        } else {
            switch service.selected {
            case .timer: NotchTimerView(size: pageSize)
            case .camera:
                NotchCameraView(size: pageSize)
                    .notchBand(leading: { NotchCameraChooser() }, trailing: { NotchCameraStopButton() })
            case .notifications:
                NotchNotificationsView(size: pageSize)
                    .notchBand(trailing: { NotchClearNotificationsButton() })
            case .downloads: NotchDownloadsView(size: pageSize)
            case .calendar: NotchCalendarView(size: pageSize)
            case .controls: NotchControlsView(service: service, size: pageSize)
            case .mixer: NotchMixerView(size: pageSize)
            case .music: NotchMusicView(size: pageSize, extrasHeight: service.geometry.musicExtrasHeight)
            case .clipboard: NotchClipboardView(service: service, size: pageSize)
            case .captures:
                if let capture = service.captureContent {
                    // The capture's own toolbar takes a full row, below a camera.
                    capture.frame(maxWidth: .infinity)
                        .notchBand(trailing: { service.captureActions?.fixedSize() })
                } else {
                    RecentCapturesView(onClose: nil, notchSize: pageSize)
                        .notchBand(trailing: { NotchClearCapturesButton() })
                }
            case .files: NotchFilesView(service: service)
            case .system:
                NotchSystemView(size: pageSize) { service.showMetric($0) }
            // The launcher hands the row its own controls, which a row set
            // here would replace.
            case .tools: QuickLauncherView(notchSize: pageSize)
            case .scratchpad: NotchScratchpadView(service: service)
            case .agents: NotchAgentsView(size: pageSize)
            case .watch: NotchWatchView(size: pageSize)
            }
        }
    }
}

/// Observes the history on its own, so a new capture does not redraw the island.
struct NotchClearCapturesButton: View {
    @ObservedObject private var history = RecentCaptureService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        NotchIconButton(symbol: "trash", title: FeatureStrings.recentCaptures(l10n.language).clear,
                        action: RecentCapturesView.confirmClearAboveIsland)
            .disabled(RecentCapturesView.visible(history.entries).isEmpty)
    }
}

/// Read-only RPM telemetry stays available when the protected fan helper fails.
private struct NotchFanControlView: View {
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        FanControlSection(collapsible: false, fallbackFanSpeeds: monitor.snapshot.fanSpeeds)
    }
}

/// The charge the closed island rests with, beside a camera or in the capsule.
enum NotchRestingBattery {
    /// Both halves of the charge turn amber, then red, together as it runs low.
    static func tint(for power: PowerReading, tint: Bool, threshold: Int,
                     early: Bool, earlyThreshold: Int) -> Color {
        switch NotchSupport.batteryWarning(percent: power.chargePercent,
                                           externalConnected: power.externalConnected,
                                           tint: tint, threshold: threshold,
                                           early: early, earlyThreshold: earlyThreshold) {
        case .low: return .red
        case .early: return .orange
        case .none: return .white.opacity(0.9)
        }
    }

    /// The icon empties with the charge, as the menu bar's does.
    static func symbol(for power: PowerReading) -> String {
        BatteryPowerSupport.menuBarSymbol(percent: power.chargePercent ?? 100,
                                          isCharging: power.isCharging,
                                          externalConnected: power.externalConnected)
    }
}

/// The closed island at rest beside a camera: the wings with the charge,
/// the song or the AI allowance the person chose, when the menus leave room.
/// The companion rests in a wing when nothing else is there, and walks
/// through on its visits.
struct NotchRestingStrip: View {
    @ObservedObject var service: NotchService
    /// Another display's strip, when the island shows on every display.
    var displayGeometry: NotchGeometry? = nil
    @ObservedObject private var music = NotchMusicService.shared
    @AppStorage(DefaultsKey.notchLowBatteryTint) private var lowBatteryTint = false
    @AppStorage(DefaultsKey.notchLowBatteryThreshold) private var lowBatteryThreshold = NotchSupport.defaultLowBatteryThreshold
    @AppStorage(DefaultsKey.notchLowBatteryEarly) private var earlyBatteryWarning = false
    @AppStorage(DefaultsKey.notchLowBatteryEarlyThreshold) private var earlyBatteryThreshold = NotchSupport.defaultEarlyBatteryThreshold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var geometry: NotchGeometry { displayGeometry ?? service.geometry }

    private var batteryTint: Color {
        NotchRestingBattery.tint(for: service.power, tint: lowBatteryTint, threshold: lowBatteryThreshold,
                                 early: earlyBatteryWarning, earlyThreshold: earlyBatteryThreshold)
    }

    private var batterySymbol: String { NotchRestingBattery.symbol(for: service.power) }

    /// Centre battery content inside the wing's visible area, past its curved shoulder.
    private var restingBatteryInset: CGFloat {
        // Leave enough of the 44-point wing for the full 100% label at every height.
        min(16, NotchLayout.shoulder(height: geometry.stripHeight) + NotchLayout.compactEdgeGap)
    }

    /// A visit walks over what the island rests with, which steps aside
    /// meanwhile. Reacting in its own wing, it takes only that one, as over
    /// an activity, and the other side stays in view.
    private func wingStepsAside(_ side: NotchMascotSide) -> Bool {
        guard service.mascotStepsAside, !service.mascotAtRest else { return false }
        return service.mascotVisit?.kind.takesOnlyItsWing != true || side == service.mascotSide
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if service.idleContent != .none, geometry.restingWingWidth > 0 {
                    // Each wing keeps its width even when it has nothing to
                    // show, or the other one slides toward the camera.
                    ZStack(alignment: .trailing) {
                        Color.clear
                        switch service.idleContent {
                        case .music:
                            if let artwork = music.artwork {
                                Image(nsImage: artwork).resizable().scaledToFill()
                                    .frame(width: min(22, geometry.stripHeight - 6), height: min(22, geometry.stripHeight - 6))
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        case .battery:
                            Image(systemName: batterySymbol).font(.system(size: 12))
                                .foregroundStyle(batteryTint)
                                .padding(.leading, restingBatteryInset)
                        case .agents:
                            NotchAgentRestingWing(leading: true)
                                .padding(.leading, restingBatteryInset)
                        case .none: EmptyView()
                        }
                    }
                    .frame(width: geometry.restingWingWidth)
                    .opacity(wingStepsAside(.left) ? 0 : 1)
                    .animation(NotchMotionTokens.wingSpring(reduceMotion: reduceMotion), value: wingStepsAside(.left))
                    Color.clear.frame(width: geometry.cameraWidth)
                    ZStack(alignment: .leading) {
                        Color.clear
                        switch service.idleContent {
                        case .music:
                            if music.playback?.isPlaying == true {
                                NotchLiveEqualizerBars(bars: 3, barWidth: 2, height: 11,
                                                       tint: music.artworkTint?.color ?? .white)
                            }
                        case .battery:
                            if let percent = service.power.chargePercent {
                                Text("\(percent)%").font(.system(size: 9, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(batteryTint)
                                    .lineLimit(1)
                                    .padding(.trailing, restingBatteryInset)
                            }
                        case .agents:
                            NotchAgentRestingWing(leading: false)
                                .padding(.trailing, restingBatteryInset)
                        case .none: EmptyView()
                        }
                    }
                    .frame(width: geometry.restingWingWidth)
                    .opacity(wingStepsAside(.right) ? 0 : 1)
                    .animation(NotchMotionTokens.wingSpring(reduceMotion: reduceMotion), value: wingStepsAside(.right))
                } else { Color.clear }
            }
            if service.mascotShows(on: geometry) {
                NotchMascotTrackView(look: NotchMascotSupport.look(),
                                     track: NotchMascotSupport.track(stripWidth: geometry.collapsed.width,
                                                                     stripHeight: geometry.stripHeight,
                                                                     wing: geometry.restingWingWidth,
                                                                     cameraWidth: geometry.cameraWidth, floats: false,
                                                                     bodyHeight: geometry.stripBodyHeight,
                                                                     side: service.mascotSide),
                                     rests: service.mascotAtRest, visit: service.mascotVisit,
                                     mood: service.mascotRestingMood, reaction: service.mascotReaction,
                                     yieldsToActivities: true)
                    .frame(width: geometry.collapsed.width, height: geometry.stripHeight)
                    // The window's own layer shows it while the island closes around it.
                    .opacity(service.mascotBridging && displayGeometry == nil ? 0 : 1)
                    .animation(nil, value: service.mascotBridging)
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white.opacity(0.9))
        // The strip stays in its band at the top: hover grows the island
        // around it, and centring it in the taller shape dropped it half
        // the growth in one frame.
        .frame(height: geometry.stripHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}

struct NotchShape: Shape {
    var attached: Bool
    var radius: CGFloat
    /// A capsule floating this far inside the top and bottom of the rect,
    /// with its own corners, instead of the outline hanging from the edge.
    var floatingGap: CGFloat? = nil
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    /// The island's outline at a surface of `height`, as its display draws it.
    static func island(height: CGFloat, geometry: NotchGeometry) -> NotchShape {
        NotchShape(attached: true, radius: NotchLayout.surfaceRadius(height: height), floatingGap: geometry.floatingGap)
    }

    func path(in rect: CGRect) -> Path {
        guard attached else { return Path(roundedRect: rect, cornerRadius: radius, style: .continuous) }
        if let floatingGap { return Path(NotchLayout.capsulePath(in: rect, gap: floatingGap)) }
        let shoulder = NotchLayout.shoulder(height: rect.height)
        let bottom = min(radius, rect.height / 2, (rect.width - shoulder * 2) / 2)
        let tangent: CGFloat = 0.55228475
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: rect.width, y: 0))
        path.addCurve(to: CGPoint(x: rect.width - shoulder, y: shoulder),
                      control1: CGPoint(x: rect.width - shoulder * tangent, y: 0),
                      control2: CGPoint(x: rect.width - shoulder, y: shoulder * (1 - tangent)))
        path.addLine(to: CGPoint(x: rect.width - shoulder, y: rect.height - bottom))
        path.addCurve(to: CGPoint(x: rect.width - shoulder - bottom, y: rect.height),
                      control1: CGPoint(x: rect.width - shoulder, y: rect.height - bottom * (1 - tangent)),
                      control2: CGPoint(x: rect.width - shoulder - bottom * (1 - tangent), y: rect.height))
        path.addLine(to: CGPoint(x: shoulder + bottom, y: rect.height))
        path.addCurve(to: CGPoint(x: shoulder, y: rect.height - bottom),
                      control1: CGPoint(x: shoulder + bottom * (1 - tangent), y: rect.height),
                      control2: CGPoint(x: shoulder, y: rect.height - bottom * (1 - tangent)))
        path.addLine(to: CGPoint(x: shoulder, y: shoulder))
        path.addCurve(to: .zero,
                      control1: CGPoint(x: shoulder, y: shoulder * (1 - tangent)),
                      control2: CGPoint(x: shoulder * tangent, y: 0))
        path.closeSubpath()
        return path
    }
}

extension NotchModule: PanelOrderItem {
    func title(_ language: AppLanguage) -> String {
        switch self {
        case .timer: return FeatureStrings.notchActivities(language).timer
        case .camera: return FeatureStrings.notchActivities(language).camera
        case .notifications: return FeatureStrings.notchNotifications(language).title
        case .downloads: return FeatureStrings.notchFiles(language).downloadsTitle
        case .calendar: return FeatureStrings.notchCalendar(language).title
        case .controls: return FeatureStrings.notch(language).controls
        case .mixer: return Strings.localized(language).mixerSection
        case .music: return FeatureStrings.radialMenu(language).mediaNowPlaying
        case .clipboard: return FeatureStrings.clipboard(language).title
        case .captures: return FeatureStrings.recentCaptures(language).title
        case .files: return FeatureStrings.notch(language).files
        case .system: return FeatureStrings.notch(language).system
        case .tools: return FeatureStrings.notch(language).tools
        case .scratchpad: return FeatureStrings.scratchpad(language).pageTitle
        case .agents: return FeatureStrings.notchAgents(language).title
        case .watch: return FeatureStrings.notchWatch(language).title
        }
    }
}

/// A page may draw into the island's own margins and behind its header, which
/// the silhouette already bounds: the artwork's halo and hover growth fade out
/// there instead of ending at a hard edge. The header stays above the page.
private struct NotchPageClip: Shape {
    /// From the top of the page to the top of the island.
    let top: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - NotchLayout.horizontalInset, y: rect.minY - top,
                    width: rect.width + NotchLayout.horizontalInset * 2,
                    height: rect.height + top + NotchLayout.bottomInset))
    }
}

/// The strip the picker shows, a new one for each choice.
private struct NotchPickedStrip: Hashable {
    let activity: NotchCompactActivity
    let companion: NotchCompactActivity?
}

/// Named choices appear below the camera, with the current activity highlighted.
struct NotchActivityPicker: View {
    @Namespace private var choice
    let activities: [NotchCompactActivity]
    let selected: NotchCompactActivity
    let combinations: [NotchActivityCombination]
    let combination: NotchActivityCombination?
    let columns: Int
    let language: AppLanguage
    let select: (NotchCompactActivity) -> Void
    let combine: (NotchActivityCombination) -> Void

    var body: some View {
        VStack(spacing: NotchActivityPickerLayout.spacing) {
            individualChoices
            if !combinations.isEmpty {
                Menu {
                    ForEach(combinations) { pair in
                        Button { combine(pair) } label: {
                            Label(pair.title(language),
                                  systemImage: combination == pair ? "checkmark" : pair.companion.symbol)
                        }
                    }
                } label: {
                    Label(combination?.title(language) ?? FeatureStrings.notch(language).combineActivities,
                          systemImage: combination == nil ? "plus" : "checkmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(combination == nil ? 0.75 : 1))
                        .frame(height: NotchActivityPickerLayout.combinationHeight)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityIdentifier("notch.activity.combine")
            }
        }
    }

    private var individualChoices: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NotchActivityPickerLayout.spacing),
                                 count: columns), spacing: NotchActivityPickerLayout.spacing) {
            ForEach(activities) { activity in
                let chosen = activity == selected && combination == nil
                Button { select(activity) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: activity.symbol)
                        Text(activity.title(language)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(height: NotchActivityPickerLayout.rowHeight)
                    .foregroundStyle(chosen ? Color.black : Color.white)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12))
                            if chosen {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white)
                                    .matchedGeometryEffect(id: "choice", in: choice)
                            }
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(activity.title(language))
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("notch.activity.\(activity.rawValue)")
            }
        }
    }
}

private struct NotchGlassIdentity: ViewModifier {
    let active: Bool
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), active {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
#else
        content
#endif
    }
}
