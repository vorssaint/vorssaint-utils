// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import IOKit.ps
import SwiftUI
import notify

@MainActor
final class ChargeLimitControl: NSObject, ObservableObject {
    static let shared = ChargeLimitControl()
    @Published private(set) var state: ChargeLimit?
    @Published private(set) var changing = false
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var loaded = false
    private var observers = 0
    private var tokens: [Int32] = []

    static var available: Bool {
        guard #available(macOS 26.4, *) else { return false }
        return AppFeature.chargeLimit.isAvailable && PowerSampler.hasInternalBattery
    }

    // A settings window and a panel can both be open. Subscribe once and
    // stop observing when the last control disappears.
    func appear() {
        observers += 1
        if observers == 1 {
            for name in ["com.apple.powerui.mclstatuschanged", "com.apple.system.powersources.chargingiconography",
                         kIOPSNotifyPowerSource, kIOPSNotifyTimeRemaining] {
                var token = NOTIFY_TOKEN_INVALID
                if notify_register_dispatch(name, &token, .main, { [weak self] _ in
                    Task { @MainActor in await self?.refresh() }
                }) == NOTIFY_STATUS_OK {
                    tokens.append(token)
                }
            }
        }
        Task { await refresh() }
    }

    func disappear() {
        observers -= 1
        guard observers == 0 else { return }
        tokens.forEach { notify_cancel($0) }
        tokens.removeAll()
    }

    func refresh() async {
        guard Self.available else { return }
        let snapshot = await ChargeLimitService.shared.snapshot()
        guard Self.available else { return }
        state = snapshot
        battery = SystemInfo.batterySnapshot()
        loaded = true
    }

    func select(_ value: Int) {
        change { await ChargeLimitService.shared.select(value) }
    }

    func toggleOptimization(_ enabled: Bool) {
        guard Self.available, !changing else { return }
        if enabled {
            setOptimization(.on)
            return
        }
        let strings = FeatureStrings.chargeLimit(L10n.shared.language)
        let alert = NSAlert()
        alert.messageText = strings.optimized
        alert.informativeText = strings.explanation
        alert.addButton(withTitle: strings.temporary)
        alert.addButton(withTitle: strings.disable)
        alert.addButton(withTitle: FeatureStrings.clipboard(L10n.shared.language).cancel).keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: setOptimization(.untilTomorrow)
        case .alertSecondButtonReturn: setOptimization(.off)
        default: break
        }
    }

    private func setOptimization(_ mode: ChargeLimit.Optimization) {
        change(optimization: true) { await ChargeLimitService.shared.setOptimization(mode) }
    }

    private func change(optimization: Bool = false, _ perform: @escaping () async -> Bool) {
        guard Self.available, !changing else { return }
        changing = true
        Task {
            let success = await perform()
            await refresh()
            changing = false
            if !success {
                let strings = FeatureStrings.chargeLimit(L10n.shared.language)
                let alert = NSAlert()
                alert.messageText = optimization ? strings.optimized : strings.title
                alert.informativeText = optimization ? L10n.shared.s.audioPriorityUnavailable : strings.failure
                alert.runModal()
            }
        }
    }

    @objc private func toggleFromMenu(_ sender: NSMenuItem) {
        toggleOptimization(sender.state != .on)
    }

    @objc func suspendUntilTomorrow() {
        setOptimization(.untilTomorrow)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        select(sender.tag)
    }

    func addSubmenu(to menu: NSMenu) {
        guard Self.available else { return }
        let title = FeatureStrings.chargeLimit(L10n.shared.language).title
        let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        parent.submenu = submenu
        submenu.addItem(withTitle: "…", action: nil, keyEquivalent: "")
        let populate: @MainActor @Sendable (ChargeLimit?) -> Void = { [weak parent] snapshot in
            guard let parent, let submenu = parent.submenu else { return }
            guard let snapshot, Self.available else {
                parent.isHidden = true
                return
            }
            parent.title = "\(title)  \(snapshot.current)%"
            submenu.removeAllItems()
            for value in snapshot.options {
                let item = submenu.addItem(withTitle: "\(value)%", action: #selector(self.choose(_:)), keyEquivalent: "")
                item.target = self
                item.tag = value
                item.state = value == snapshot.current ? .on : .off
            }
            if let mode = snapshot.optimization {
                let strings = FeatureStrings.chargeLimit(L10n.shared.language)
                submenu.addItem(.separator())
                let toggle = submenu.addItem(withTitle: strings.optimized,
                                             action: #selector(self.toggleFromMenu(_:)), keyEquivalent: "")
                toggle.target = self
                toggle.state = mode == .on ? .on : .off
                if mode == .on {
                    submenu.addItem(withTitle: strings.temporary,
                                    action: #selector(self.suspendUntilTomorrow), keyEquivalent: "").target = self
                } else if mode == .untilTomorrow {
                    submenu.addItem(withTitle: strings.suspended, action: nil, keyEquivalent: "")
                }
            }
        }

        // AppKit can track this menu inside the panel's close completion.
        // In that case the main queue cannot drain until the menu closes.
        Task.detached {
            let snapshot = await ChargeLimitService.shared.snapshot()
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { populate(snapshot) }
            }
        }
    }
}

struct ChargeLimitPicker: View {
    var inSettings = false
    @ObservedObject private var control = ChargeLimitControl.shared
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared

    var body: some View {
        if ChargeLimitControl.available {
            VStack(alignment: .leading, spacing: inSettings ? 10 : 4) {
                if let state = control.state {
                    let title = FeatureStrings.chargeLimit(l10n.language).title
                    Text(title)
                        .font(inSettings ? .subheadline.weight(.medium) : .system(size: 11))
                        .foregroundStyle(inSettings ? Color.primary : Color.secondary)
                    Picker(title, selection: Binding(get: { state.current }, set: control.select)) {
                        ForEach(state.options, id: \.self) { value in
                            Text("\(value)%").tag(value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(inSettings ? .regular : .small)
                    .disabled(control.changing)
                    if state.onHold, let battery = control.battery, battery.isOnExternalPower,
                       !battery.isCharging, battery.percent < state.current {
                        let strings = FeatureStrings.chargeLimit(l10n.language)
                        if !inSettings { Text(strings.hold).font(.caption).foregroundStyle(.secondary) }
                        Button(strings.temporary, action: control.suspendUntilTomorrow)
                            .controlSize(.small)
                            .disabled(control.changing)
                    }
                } else if inSettings {
                    if control.loaded {
                        SettingsRow(symbol: "battery.0", title: l10n.s.audioPriorityUnavailable) {
                            Button(l10n.s.homebrewRefresh) { Task { await control.refresh() } }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .onAppear { control.appear() }
            .onDisappear { control.disappear() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await control.refresh() }
            }
        }
    }
}
