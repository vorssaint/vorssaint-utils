// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI
import UniformTypeIdentifiers

/// Decides what the app puts in the menu bar: a picture of the bar on top and
/// everything that can go in it below. An item moves in with a drag or a
/// click and leaves the same way. Nothing is kept here; it reads and writes
/// the same choices the menu bar itself follows.
struct MenuBarEditor: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var pins = MenuBarPinStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var layout = MenuBarEditorLayout.current
    @State private var barIsTargeted = false
    @State private var showsFeatures = false
    /// Wanted in the bar while its feature is not installed. Asks first.
    @State private var wanted: MenuBarEditorItem?

    private var strings: MenuBarPinStrings { FeatureStrings.menuBarPins(l10n.language) }
    private var hub: FeatureHubStrings { FeatureStrings.hub(l10n.language) }
    private var catalog: MenuBarControlCatalog { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(strings.editorHint)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            bar
            note(strings.moveHint, symbol: "command")
            tray
                .contentShape(Rectangle())
                .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                    receive(providers) { setShown(false, $0) }
                }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: layout)
        .onAppear(perform: reload)
        .onChange(of: pins.ids) { _, _ in reload() }
        .onChange(of: features.revision) { _, _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in reload() }
        .alert(wanted.flatMap(feature(of:)).map(name) ?? "",
               isPresented: Binding(get: { wanted != nil }, set: { if !$0 { wanted = nil } }),
               presenting: wanted) { item in
            Button(hub.installButton) { install(item) }
                .keyboardShortcut(.defaultAction)
            Button(hub.presetConfirmCancel, role: .cancel) {}
        } message: { item in
            Text(feature(of: item)?.hubDescription(hub) ?? "")
        }
    }

    // MARK: - The bar

    private var bar: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    if layout.items.count < 4 {
                        Label(strings.dropHere, systemImage: "plus")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(barIsTargeted ? 0.95 : 0.7))
                            .padding(.leading, 6)
                    }
                    Spacer(minLength: 0)
                    Group {
                        Image(systemName: "wifi")
                        if PowerSampler.hasInternalBattery { Image(systemName: "battery.75") }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.horizontal, 5)
                    .accessibilityHidden(true)
                    ForEach(layout.items, id: \.self) { item in
                        MenuBarEditorChip(item: item, title: title(of: item), hideHint: strings.unpin,
                                          hide: { setShown(false, item) },
                                          drop: { providers in receive(providers) { show($0, before: item) } })
                    }
                }
                .padding(.horizontal, 8)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .defaultScrollAnchor(.trailing)
        }
        .frame(height: 44)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(barIsTargeted ? Color.accentColor : .clear, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .onDrop(of: [UTType.text], isTargeted: $barIsTargeted) { providers in
            receive(providers) { show($0, before: nil) }
        }
    }

    /// What became of an icon that was switched off. It sits below the tiles,
    /// so none of them moves away under the pointer that switched it.
    @ViewBuilder
    private var iconNote: some View {
        if layout.iconIsNeeded {
            note(strings.iconStays, symbol: "info.circle")
        } else if !layout.showsIcon, !layout.items.isEmpty {
            note(strings.iconHidden, symbol: "info.circle")
        }
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - What can go in it

    private var tray: some View {
        // A feature that is not installed still shows what it could add.
        let offered = Dictionary(grouping: catalog.controls.filter {
            $0.isAvailable() || ($0.offersInstall && $0.feature.installBlockedReason == nil)
        }, by: \.group).mapValues { $0.map { MenuBarEditorItem.control($0.id) } }
        let metrics = MenuBarMetric.order(in: .standard).filter {
            ($0.feature.isAvailable || $0.feature.installBlockedReason == nil) && $0.isAvailableOnCurrentHardware
        }
        return VStack(alignment: .leading, spacing: 14) {
            section(strings.title, caption: strings.caption) {
                tiles([.appIcon] + (offered[.button] ?? []))
                iconNote
            }
            section(strings.panelTabs, caption: strings.panelTabsCaption) {
                tiles(offered[.panelTab] ?? [])
            }
            if !metrics.isEmpty {
                section(l10n.s.tabMonitor) {
                    tiles(metrics.map { .metric($0.rawValue) })
                } accessory: {
                    Button(strings.hideReadings) { hideReadings() }
                        .controlSize(.small)
                        .disabled(layout.metrics.isEmpty)
                }
            }
            section(hub.groupTools) { tiles(offered[.tool] ?? []) }
            if let switches = offered[.featureSwitch] {
                DisclosureGroup(isExpanded: $showsFeatures) {
                    tiles(switches).padding(.top, 8)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(hub.pageTitle).font(.headline)
                        // Says there is more in here, and how much of it is in use.
                        Text("\(switches.filter(isShown).count)/\(switches.count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showsFeatures.toggle() }
                }
            }
        }
    }

    private func section<Content: View, Accessory: View>(
        _ title: String, caption: String? = nil, @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory()
            }
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
    }

    private func tiles(_ items: [MenuBarEditorItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
            ForEach(items, id: \.self) { item in
                let missing = missingFeature(of: item)
                MenuBarEditorTile(item: item, title: title(of: item),
                                  hint: missing.map { "\(hub.installButton): \(name($0))" }
                                    ?? (isShown(item) ? strings.unpin : strings.pin),
                                  needsInstall: missing != nil,
                                  shown: Binding(get: { isShown(item) }, set: { setShown($0, item) }),
                                  drag: {
                                      MenuBarDropStrip.shared.provider(for: item, label: strings.pin) {
                                          show(item, before: nil)
                                      }
                                  })
            }
        }
    }

    private func title(of item: MenuBarEditorItem) -> String {
        switch item {
        case .appIcon: return AppInfo.name
        case .control(let id): return catalog.control(for: id).map(catalog.title) ?? ""
        case .metric(let id): return MenuBarMetric(rawValue: id)?.title(l10n.s) ?? ""
        }
    }

    // MARK: - Features that are not installed

    private func feature(of item: MenuBarEditorItem) -> AppFeature? {
        switch item {
        case .appIcon: return nil
        case .control(let id): return catalog.control(for: id)?.feature
        case .metric(let id): return MenuBarMetric(rawValue: id)?.feature
        }
    }

    private func missingFeature(of item: MenuBarEditorItem) -> AppFeature? {
        if case .control(let id) = item, catalog.control(for: id)?.isAvailable() == true { return nil }
        return feature(of: item).flatMap { $0.isAvailable ? nil : $0 }
    }

    private func name(_ feature: AppFeature) -> String {
        feature.hubTitle(l10n.s, hub: hub, language: l10n.language)
    }

    /// Only the button in the question gets here: a pin never installs anything.
    private func install(_ item: MenuBarEditorItem) {
        guard let feature = missingFeature(of: item) else { return }
        features.setAvailable([feature], true)
        if feature.isAvailable { setShown(true, item) }
    }

    // MARK: - Changes

    private func reload() {
        let current = MenuBarEditorLayout.current
        if current != layout { layout = current }
    }

    /// An icon that only stays because the bar would be empty reads as off:
    /// that is what was chosen, and the note below the tiles says why it stays.
    private func isShown(_ item: MenuBarEditorItem) -> Bool {
        item == .appIcon ? layout.showsIcon && !layout.iconIsNeeded : layout.items.contains(item)
    }

    private func setShown(_ shown: Bool, _ item: MenuBarEditorItem) {
        if shown, missingFeature(of: item) != nil {
            wanted = item
            return
        }
        let defaults = UserDefaults.standard
        switch item {
        case .appIcon:
            defaults.set(!shown, forKey: DefaultsKey.menuBarHideIconWithMetrics)
            if shown { defaults.set(false, forKey: DefaultsKey.notchHidesMenuBarIcon) }
        case .control(let id):
            guard catalog.control(for: id) != nil else { return }
            pins.setPinned(shown, id: id)
        case .metric(let id):
            guard let metric = MenuBarMetric(rawValue: id) else { return }
            defaults.set(shown, forKey: metric.defaultsKey)
        }
        reload()
    }

    /// Readings can be put in order. Where a button sits is up to macOS and
    /// the person, who moves it in the real menu bar.
    private func show(_ item: MenuBarEditorItem, before target: MenuBarEditorItem?) {
        if case .metric(let id) = item, case .metric(let other)? = target {
            let order = MenuBarMetric.order(in: .standard)
            let moved = MenuBarEditorLayout.moving(id, before: other, in: order.map(\.rawValue))
                .compactMap(MenuBarMetric.init(rawValue:))
            if moved != order { MenuBarMetric.setOrder(moved) }
        }
        if !isShown(item) { setShown(true, item) }
        reload()
    }

    private func hideReadings() {
        for id in layout.metrics {
            if let metric = MenuBarMetric(rawValue: id) {
                UserDefaults.standard.set(false, forKey: metric.defaultsKey)
            }
        }
        reload()
    }

    /// Reads the item a drag carries; any other text is left alone.
    private func receive(_ providers: [NSItemProvider], _ apply: @escaping (MenuBarEditorItem) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { text, _ in
            guard let text = text as? String, let item = MenuBarEditorItem(payload: text) else { return }
            DispatchQueue.main.async { apply(item) }
        }
        return true
    }
}

extension MenuBarEditorLayout {
    static var current: MenuBarEditorLayout {
        let defaults = UserDefaults.standard
        let catalog = MenuBarControlCatalog.shared
        return MenuBarEditorLayout(
            controls: MenuBarPinStore.shared.ids.filter { catalog.control(for: $0)?.isAvailable() == true },
            metrics: MenuBarMetric.enabled(in: defaults).map(\.rawValue),
            separateMetrics: defaults.bool(forKey: DefaultsKey.menuBarSeparateMetrics),
            hidesIcon: defaults.bool(forKey: DefaultsKey.menuBarHideIconWithMetrics),
            islandHidesIcon: MenuBarSpacingSupport.islandHidesStatusIcon(in: defaults))
    }
}

/// One item in the picture of the bar.
private struct MenuBarEditorChip: View {
    let item: MenuBarEditorItem
    let title: String
    let hideHint: String
    let hide: () -> Void
    let drop: ([NSItemProvider]) -> Bool
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        content
            .foregroundStyle(.white)
            .frame(minWidth: 26, minHeight: 30)
            .padding(.horizontal, 4)
            .background(.white.opacity(isHovered ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    Image(systemName: "minus.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                        .font(.system(size: 12))
                        .offset(x: 3, y: -3)
                }
            }
            .overlay(alignment: .leading) {
                if isTargeted {
                    Capsule().fill(Color.accentColor).frame(width: 3, height: 26).offset(x: -2)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture(perform: hide)
            .onDrag { NSItemProvider(object: item.payload as NSString) }
            .onDrop(of: [UTType.text], isTargeted: $isTargeted, perform: drop)
            .help("\(title)\n\(hideHint)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityHint(hideHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, hide)
    }

    @ViewBuilder
    private var content: some View {
        if case .metric(let id) = item, let metric = MenuBarMetric(rawValue: id) {
            MenuBarEditorReading(metric: metric)
        } else {
            MenuBarEditorSymbol(item: item, size: 15)
        }
    }
}

/// A reading with its live value, or its symbol until the first sample lands.
private struct MenuBarEditorReading: View {
    let metric: MenuBarMetric
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let lines = MenuBarRenderer.lines(for: monitor.snapshot, metrics: [metric])
        if lines.isEmpty {
            MenuBarEditorSymbol(item: .metric(metric.rawValue), size: 15)
        } else {
            MenuBarLinesView(lines: lines)
        }
    }
}

/// The picture of an item, taken from the same metadata the menu bar uses.
private struct MenuBarEditorSymbol: View {
    let item: MenuBarEditorItem
    let size: CGFloat
    @AppStorage(DefaultsKey.menuBarIconSymbol) private var iconSymbol = ""

    var body: some View {
        if let image {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size * 1.5, height: size * 1.25)
        } else {
            Image(systemName: symbolName).font(.system(size: size, weight: .medium))
        }
    }

    private var image: NSImage? {
        switch item {
        case .appIcon:
            _ = iconSymbol
            return BlackHoleGlyph.image(active: false)
        case .control(let id):
            return MenuBarControlCatalog.shared.control(for: id)?.imageName.flatMap(PinnedStatusItem.bundledImage)
        case .metric:
            return nil
        }
    }

    private var symbolName: String {
        switch item {
        case .appIcon: return "circle.fill"
        case .control(let id): return MenuBarControlCatalog.shared.control(for: id)?.symbolName ?? "questionmark"
        case .metric(let id): return MenuBarMetric(rawValue: id)?.symbolName ?? "questionmark"
        }
    }
}

/// One thing that can go in the bar. The whole tile is a drag source and a
/// click target; the corner button does the same for the keyboard.
private struct MenuBarEditorTile: View {
    let item: MenuBarEditorItem
    let title: String
    let hint: String
    let needsInstall: Bool
    @Binding var shown: Bool
    let drag: () -> NSItemProvider
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 7) {
            MenuBarEditorSymbol(item: item, size: 17)
                .foregroundStyle(shown ? Color.accentColor : .primary)
                .opacity(needsInstall ? 0.5 : 1)
                .frame(height: 24)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 28, alignment: .top)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background(shown ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(isHovered ? 0.13 : 0.07),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(shown ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
        .onTapGesture { shown.toggle() }
        .onDrag(drag)
        .overlay(alignment: .topTrailing) {
            Button { shown.toggle() } label: {
                Image(systemName: shown ? "checkmark.circle.fill" : needsInstall ? "arrow.down.circle" : "plus.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(shown ? Color.accentColor : .secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint(hint)
            .accessibilityAddTraits(shown ? .isSelected : [])
        }
        .help("\(title)\n\(hint)")
    }
}
