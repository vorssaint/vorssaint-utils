// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI

struct KeyboardRemappingSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var remapping = KeyboardRemappingService.shared
    @AppStorage(DefaultsKey.keyboardRemappingEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keyboardRemappingRules) private var rulesRaw = "[]"
    @State private var rules: [KeyboardRemappingRule] = []
    @State private var saveRefused = false
    @StateObject private var capture = KeyboardRemappingCapture()
    @State private var appPicker: AppPickerRequest?
    @State private var pendingEnable: PendingEnable?

    private enum PendingEnable: Equatable {
        case system
        case rule(UUID)
    }

    /// Which rule the app picker is open for, and which of its two apps.
    private struct AppPickerRequest: Identifiable {
        enum Purpose { case restriction, action }
        let ruleID: UUID
        let purpose: Purpose
        var id: String { "\(ruleID)-\(purpose)" }
    }

    private var strings: KeyboardRemappingStrings {
        FeatureStrings.keyboardRemapping(l10n.language)
    }

    private var hasEnabledRiskyRules: Bool {
        rules.contains { $0.enabled && $0.isValid && $0.sourceRisk != nil }
    }

    private var hasActiveRules: Bool {
        rules.contains { $0.enabled && $0.isValid }
    }

    var body: some View {
        Form {
            Section {
                Toggle(strings[.enabled], isOn: systemEnabledBinding)
                    .toggleStyle(.switch)
                    .onChange(of: enabled) { _, value in
                        if !value { capture.cancel() }
                        remapping.syncWithPreferences()
                        if value { requestAccessibilityIfNeeded() }
                    }
                if enabled { tapStatus }
            }

            if enabled, hasActiveRules, !permissions.accessibility {
                Section(strings[.permissionRequired]) {
                    PermissionRow(kind: .accessibility)
                }
            }

            if rules.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(strings[.emptyTitle], systemImage: "keyboard")
                    } description: {
                        Text(strings[.emptyDescription])
                    } actions: {
                        addButton
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                }
            } else {
                ForEach(rules) { rule in
                    ruleSection(rule)
                }
                Section {
                    addButton
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if saveRefused { warning(strings[.storageLimit]) }
                        Text(strings[.rulesFooter])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            rules = KeyboardRemappingConfig.decode(rulesRaw)
            remapping.syncWithPreferences()
        }
        .onChange(of: rules) { _, value in save(value) }
        .onChange(of: rulesRaw) { _, value in
            // Settings can be restored from a backup while this page is open.
            let stored = KeyboardRemappingConfig.decode(value)
            if stored != rules { rules = stored }
            remapping.syncWithPreferences()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            capture.cancel()
        }
        .onDisappear { capture.cancel() }
        .confirmationDialog(
            strings[.riskDialogTitle],
            isPresented: Binding(
                get: { pendingEnable != nil },
                set: { if !$0 { pendingEnable = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(strings[.enableAnyway]) { confirmPendingEnable() }
            Button(strings[.cancel], role: .cancel) { pendingEnable = nil }
        } message: {
            Text(pendingEnableMessage)
        }
        .sheet(item: $appPicker) { request in
            AppPickerView(canBrowseApplications: true, onCancel: {
                appPicker = nil
            }, onSelect: { url in
                pick(Bundle(url: url)?.bundleIdentifier, for: request)
            }, onSelectApp: { app in
                pick(app.bundleID, for: request)
            }, loadApps: {
                InstalledApps.installedBundleApplications(excluding: [])
            })
        }
    }

    // MARK: - Shared pieces

    @ViewBuilder
    private var tapStatus: some View {
        switch remapping.tapStatus {
        case .inactive:
            EmptyView()
        case .starting:
            status(strings[.starting], symbol: "keyboard", tint: .secondary)
        case .active:
            status(strings[.active], symbol: "checkmark.circle.fill", tint: .green)
        case .failed:
            status(strings[.failed], symbol: "exclamationmark.triangle.fill", tint: .orange)
        }
    }

    /// Only the symbol carries the color: green or orange caption text is too
    /// faint to read on a light window.
    private func status(_ text: String, symbol: String, tint: Color) -> some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .font(.callout)
    }

    private func warning(_ text: String) -> some View {
        status(text, symbol: "exclamationmark.triangle.fill", tint: .orange)
    }

    private var addButton: some View {
        Button {
            rules.append(.draft())
        } label: {
            Label(strings[.addRule], systemImage: "plus")
        }
        .disabled(!enabled || rules.count >= KeyboardRemappingConfig.maximumRules)
    }

    // MARK: - One rule

    private func ruleSection(_ rule: KeyboardRemappingRule) -> some View {
        Section {
            ruleHeader(rule)

            LabeledContent(strings[.sourceKey]) {
                recorder(.source(rule.id), keyCode: rule.sourceKeyCode, modifiers: rule.sourceModifiers,
                         placeholder: strings[.recordKey], name: strings[.recordSource]) { keyCode, modifiers in
                    recordSource(keyCode, modifiers, for: rule.id)
                }
            }
            if let risk = rule.sourceRisk { warning(strings.warning(for: risk)) }
            if KeyboardRemappingConfig.isShadowed(rule, in: rules) { warning(strings[.duplicateWarning]) }

            Picker(strings[.actionPicker], selection: binding(rule, \.resolvedActionKind) {
                $0.actionKind = $1
            }) {
                Text(strings[.sendKeys]).tag(KeyboardRemappingActionKind.keySequence)
                Text(strings[.typeText]).tag(KeyboardRemappingActionKind.typeText)
                Text(strings[.openLink]).tag(KeyboardRemappingActionKind.openLink)
                Text(strings[.openApp]).tag(KeyboardRemappingActionKind.openApp)
                Text(strings[.disableShortcut]).tag(KeyboardRemappingActionKind.disabled)
            }
            .pickerStyle(.menu)
            actionEditor(rule)

            appRestriction(rule)
            if !rule.hasValidBundleIdentifier { warning(strings[.invalidBundle]) }
        }
        .disabled(!enabled)
    }

    private func ruleHeader(_ rule: KeyboardRemappingRule) -> some View {
        HStack(spacing: 12) {
            Text(title(of: rule))
                .font(.headline)
            Spacer(minLength: 12)
            Toggle(strings[.enableRule], isOn: ruleEnabledBinding(for: rule.id))
                .labelsHidden()
                .toggleStyle(.switch)
            Button(role: .destructive) {
                remove(rule.id)
            } label: {
                Image(systemName: "trash")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(strings[.removeRule])
            .accessibilityLabel("\(strings[.removeRule]): \(title(of: rule))")
        }
    }

    private func title(of rule: KeyboardRemappingRule) -> String {
        guard (0..<128).contains(rule.sourceKeyCode) else { return strings[.newRule] }
        return keyName(rule.sourceKeyCode, rule.sourceModifiers)
    }

    /// A modifier recorded on its own has no key cap among the shortcuts'.
    private func keyName(_ keyCode: Int64, _ modifiers: GlobalShortcutModifiers) -> String {
        guard let own = KeyboardRemappingRisk.modifierForSourceKeyCode(keyCode) else {
            return GlobalShortcut(keyCode: keyCode, modifiers: modifiers).displayString
        }
        let right = [kVK_RightCommand, kVK_RightShift, kVK_RightOption, kVK_RightControl].contains(Int(keyCode))
        return String(format: strings[right ? .rightModifier : .leftModifier], own.keyCaps.joined())
    }

    private func recorder(_ target: KeyboardRemappingCapture.Target,
                          keyCode: Int64,
                          modifiers: GlobalShortcutModifiers,
                          placeholder: String,
                          name: String,
                          onCapture: @escaping (Int64, GlobalShortcutModifiers) -> Void) -> some View {
        let recording = capture.target == target
        let value = (0..<128).contains(keyCode)
            ? keyName(keyCode, modifiers) : placeholder
        // Escape can itself be remapped, so it is recorded like any key and
        // pressing the button again is what backs out.
        return Button {
            if recording { capture.cancel() } else { capture.begin(target, onCapture: onCapture) }
        } label: {
            Text(recording ? strings[.captureButton] : value)
                .frame(minWidth: 96)
        }
        .help(recording ? strings[.cancel] : name)
        .accessibilityLabel(name)
        .accessibilityValue(recording ? strings[.capturePrompt] : value)
    }

    @ViewBuilder
    private func actionEditor(_ rule: KeyboardRemappingRule) -> some View {
        switch rule.resolvedActionKind {
        case .keySequence:
            ForEach(Array(rule.output.enumerated()), id: \.element.id) { index, chord in
                // Not LabeledContent: it lines the number up with the top of
                // the taller remove button instead of the key beside it.
                HStack(spacing: 8) {
                    Text("\(index + 1)")
                        .monospacedDigit()
                        .accessibilityHidden(true)
                    Spacer(minLength: 12)
                    recorder(.output(chord.id), keyCode: chord.keyCode, modifiers: chord.modifiers,
                             placeholder: strings[.recordKey],
                             name: "\(strings[.recordKey]) \(index + 1)") { keyCode, modifiers in
                        update(rule.id) { rule in
                            guard let index = rule.output.firstIndex(where: { $0.id == chord.id }) else { return }
                            rule.output[index].keyCode = keyCode
                            rule.output[index].modifierMask = modifiers.rawValue
                        }
                    }
                    Button {
                        if capture.target == .output(chord.id) { capture.cancel() }
                        update(rule.id) { $0.output.removeAll { $0.id == chord.id } }
                    } label: {
                        Image(systemName: "minus.circle")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help(strings[.removeOutputKey])
                    .accessibilityLabel("\(strings[.removeOutputKey]) \(index + 1)")
                }
            }
            Button {
                update(rule.id) { $0.output.append(KeyboardRemappingChord()) }
            } label: {
                Label(strings[.addKey], systemImage: "plus")
            }
            .disabled(rule.output.count >= KeyboardRemappingConfig.maximumOutputChords)
        case .typeText:
            TextField(strings[.textField], text: binding(rule, \.text) { $0.text = $1 }, axis: .vertical)
                .lineLimit(1...4)
        case .openLink:
            TextField(strings[.openLink], text: binding(rule, \.link) { $0.link = $1 },
                      prompt: Text(verbatim: "https://example.com"))
        case .openApp:
            appRow(bundleID: rule.appBundleIdentifier, emptyTitle: strings[.chooseAnApp],
                   emptySymbol: "app.dashed", request: AppPickerRequest(ruleID: rule.id, purpose: .action))
        case .disabled:
            Text(strings[.disabledDescription])
                .foregroundStyle(.secondary)
        }
    }

    private func appRestriction(_ rule: KeyboardRemappingRule) -> some View {
        appRow(bundleID: rule.bundleIdentifier, emptyTitle: strings[.allApps],
               emptySymbol: "square.grid.2x2",
               request: AppPickerRequest(ruleID: rule.id, purpose: .restriction)) {
            update(rule.id) { $0.bundleIdentifier = "" }
        }
    }

    private func appRow(bundleID: String, emptyTitle: String, emptySymbol: String,
                        request: AppPickerRequest, clear: (() -> Void)? = nil) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                if !bundleID.isEmpty, let clear {
                    Button(strings[.applyAllApps], action: clear)
                }
                Button(strings[.chooseApp]) { appPicker = request }
            }
        } label: {
            Label {
                Text(bundleID.isEmpty ? emptyTitle : InstalledApps.name(for: bundleID))
            } icon: {
                if bundleID.isEmpty {
                    Image(systemName: emptySymbol).foregroundStyle(.secondary)
                } else {
                    Image(nsImage: InstalledApps.icon(for: bundleID))
                        .resizable()
                        .frame(width: 18, height: 18)
                }
            }
        }
    }

    // MARK: - Changes

    /// Rules are always found again by id: a capture or a sheet can finish
    /// after its rule moved or was removed.
    private func update(_ id: UUID, _ change: (inout KeyboardRemappingRule) -> Void) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        change(&rules[index])
    }

    private func binding<Value>(_ rule: KeyboardRemappingRule,
                                _ value: KeyPath<KeyboardRemappingRule, Value>,
                                set: @escaping (inout KeyboardRemappingRule, Value) -> Void) -> Binding<Value> {
        Binding(
            get: { (rules.first { $0.id == rule.id } ?? rule)[keyPath: value] },
            set: { new in update(rule.id) { set(&$0, new) } }
        )
    }

    private func save(_ value: [KeyboardRemappingRule]) {
        let stored = KeyboardRemappingConfig.decode(rulesRaw)
        guard value != stored else { return }
        guard let encoded = KeyboardRemappingConfig.encode(value) else {
            // Put the page back to what is stored rather than show an edit
            // that would be gone the next time it opens.
            saveRefused = true
            rules = stored
            return
        }
        saveRefused = false
        rulesRaw = encoded
        remapping.syncWithPreferences()
        // Only the first working rule asks; typing into one must not ask again.
        if !stored.contains(where: { $0.enabled && $0.isValid }) { requestAccessibilityIfNeeded() }
    }

    private func requestAccessibilityIfNeeded() {
        guard enabled, hasActiveRules, !permissions.accessibility else { return }
        permissions.requestAccessibility()
    }

    private func remove(_ id: UUID) {
        capture.cancel()
        rules.removeAll { $0.id == id }
    }

    private func recordSource(_ keyCode: Int64, _ modifiers: GlobalShortcutModifiers, for id: UUID) {
        let needsConfirmation = rules.first { $0.id == id }?.enabled == true
            && KeyboardRemappingRisk.forSourceKeyCode(keyCode) != nil
        update(id) {
            $0.sourceKeyCode = keyCode
            $0.sourceModifierMask = modifiers.rawValue
            if needsConfirmation { $0.enabled = false }
        }
        if needsConfirmation { pendingEnable = .rule(id) }
    }

    private func pick(_ bundleID: String?, for request: AppPickerRequest) {
        appPicker = nil
        guard let bundleID else { return }
        update(request.ruleID) {
            switch request.purpose {
            case .restriction: $0.bundleIdentifier = bundleID
            case .action: $0.appBundleIdentifier = bundleID
            }
        }
    }

    // MARK: - Turning on

    private var systemEnabledBinding: Binding<Bool> {
        Binding(
            get: { enabled },
            set: { value in
                if value, !enabled, hasEnabledRiskyRules {
                    pendingEnable = .system
                } else {
                    enabled = value
                }
            }
        )
    }

    private func ruleEnabledBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { rules.first { $0.id == id }?.enabled ?? false },
            set: { value in
                if value, rules.first(where: { $0.id == id })?.sourceRisk != nil {
                    pendingEnable = .rule(id)
                } else {
                    update(id) { $0.enabled = value }
                }
            }
        )
    }

    private var pendingEnableMessage: String {
        switch pendingEnable {
        case .system:
            return strings[.systemRiskWarning]
        case .rule(let id):
            guard let risk = rules.first(where: { $0.id == id })?.sourceRisk else {
                return strings[.genericRiskWarning]
            }
            return strings.warning(for: risk)
        case nil:
            return ""
        }
    }

    private func confirmPendingEnable() {
        switch pendingEnable {
        case .system: enabled = true
        case .rule(let id): update(id) { $0.enabled = true }
        case nil: break
        }
        pendingEnable = nil
    }
}

@MainActor
private final class KeyboardRemappingCapture: ObservableObject {
    /// The one key being recorded, so only its own button says so.
    enum Target: Equatable {
        case source(UUID)
        case output(UUID)
    }

    @Published private(set) var target: Target?
    private var monitor: Any?
    private var modifierPress = KeyboardRemappingModifierPress()
    private var onCapture: ((Int64, GlobalShortcutModifiers) -> Void)?

    func begin(_ target: Target, onCapture: @escaping (Int64, GlobalShortcutModifiers) -> Void) {
        cancel()
        self.onCapture = onCapture
        self.target = target
        // The app's own global shortcuts would otherwise act on the press
        // that is meant for the recorder.
        ShortcutCapture.begin()
        KeyboardRemappingService.shared.setCaptureInProgress(true)
        modifierPress = KeyboardRemappingModifierPress()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, let target = self.target else { return event }
            let modifiers = GlobalShortcutModifiers(eventFlags: event.modifierFlags)
            if event.type == .flagsChanged {
                // Only a source can be a lone modifier; an output is a key press.
                guard case .source = target,
                      let keyCode = self.modifierPress.modifierChanged(keyCode: Int64(event.keyCode),
                                                                       held: modifiers)
                else { return event }
                self.finish(keyCode, [])
                return event
            }
            self.modifierPress.keyPressed()
            self.finish(Int64(event.keyCode), modifiers)
            return nil
        }
    }

    private func finish(_ keyCode: Int64, _ modifiers: GlobalShortcutModifiers) {
        let capture = onCapture
        cancel()
        capture?(keyCode, modifiers)
    }

    func cancel() {
        guard target != nil else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onCapture = nil
        target = nil
        KeyboardRemappingService.shared.setCaptureInProgress(false)
        ShortcutCapture.end()
    }
}
