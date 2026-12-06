// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

/// The Keyboard Layers page: one tab per layer and a drawing of the keyboard
/// whose legends are that layer's, the way firmware configurators show it.
/// Click a key to give it a meaning on the layer.
struct KeyLayersSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = KeyLayersService.shared
    @ObservedObject private var secureInput = SecureInputMonitor.shared
    @AppStorage(DefaultsKey.keyLayersEnabled) private var enabled = false

    @State private var configuration = KeyLayersService.storedConfiguration()
    @State private var selectedLayerID: UUID?
    @State private var editingKey: UInt16?
    @State private var confirmingClear = false
    @State private var confirmingDelete = false
    @State private var importState: ImportState?
    @State private var importError = false

    private var text: KeyLayersStrings { FeatureStrings.keyLayers(l10n.language) }

    static let layerColors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .yellow]

    static func color(_ index: Int) -> Color { layerColors[abs(index) % layerColors.count] }

    var body: some View {
        Form {
            Section(text.pageTitle) {
                Toggle(text.enableToggle, isOn: $enabled)
                    .onChange(of: enabled) { _, value in
                        service.syncWithPreferences()
                        guard value, !permissions.accessibility else { return }
                        permissions.requestAccessibility()
                        permissions.openAccessibilitySettings()
                    }
                Text(text.enableCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if enabled { statusRows }
            }
            Section {
                layerTabs
                if let index = selectedIndex { layerControls(configuration.layers[index].id) }
            }
            if let index = selectedIndex {
                Section {
                    KeyboardDiagramView(
                        layer: configuration.layers[index],
                        color: Self.color(configuration.layers[index].colorIndex),
                        isActive: service.activeLayerIDs.contains(configuration.layers[index].id),
                        pressedKeyCode: service.lastPressedKeyCode,
                        editingKey: $editingKey,
                        text: text,
                        keyName: keyName,
                        onChange: { layer in
                            guard let i = configuration.layers.firstIndex(where: { $0.id == layer.id }) else { return }
                            configuration.layers[i] = layer
                        }
                    )
                    legend(index)
                    actionRow(configuration.layers[index].id)
                }
            }
            if enabled {
                // Its own always-open section, laid out like Quit on close's.
                Section(l10n.s.autoQuitExceptionsTitle) {
                    exceptionsList
                }
            }
        }
        .formStyle(.grouped)
        // Without this the monitor never polls on this page, so the Secure
        // Input warning could not appear.
        .observesSecureInput(isActive: enabled)
        .onAppear {
            // The page can outlive a change made elsewhere (the Super key's
            // hand-over), so it always starts from what is stored.
            configuration = KeyLayersService.storedConfiguration()
            if selectedLayerID == nil { selectedLayerID = configuration.layers.first?.id }
            service.publishesPressedKeys = true
        }
        .onDisappear { service.publishesPressedKeys = false }
        .onChange(of: configuration) { _, value in
            KeyLayerStorage.save(value, to: .standard)
            service.syncWithPreferences()
        }
        .sheet(item: $importState) { state in
            KeymapImportSheet(state: state, text: text, freeLayerKeys: freeLayerKeysForNewLayer,
                              takenNote: capsLockTakenNote, keyName: keyName) { layer in
                configuration = configuration.appending(layer)
                selectedLayerID = layer.id
            }
        }
        .alert(text.importFailed, isPresented: $importError) {
            Button(text.okButton, role: .cancel) {}
        }
    }

    /// A key's name in the page's language.
    private func keyName(_ keyCode: UInt16) -> String {
        text.keyName(keyCode, capsLock: FeatureStrings.superKey(l10n.language).capsLockKey,
                     typed: KeyLegends.shared.legend(for:))
    }

    /// Layer keys a new layer on the built-in keyboard could take.
    private var freeLayerKeysForNewLayer: [UInt16] {
        configuration.triggerChoices(for: UUID(), candidates: KeyLayerKeys.layerKeyChoices)
    }

    /// Caps Lock is what firmware layers usually sit on; when a layer here
    /// already holds it, the import sheet says so before picking another.
    private var capsLockTakenNote: String? {
        guard !freeLayerKeysForNewLayer.contains(KeyLayerKeys.capsLock),
              let owner = configuration.layers.first(where: { $0.trigger?.keyCode == KeyLayerKeys.capsLock })
        else { return nil }
        return String(format: text.importLayerKeyTakenFormat, keyName(KeyLayerKeys.capsLock),
                      text.name(of: owner, in: configuration.layers))
    }

    /// Every layer key spoken for: no layer can be added.
    private var atLayerLimit: Bool {
        configuration.layers.count >= KeyLayerHIDMappingSupport.maximumLayerKeys
    }

    private var selectedIndex: Int? {
        configuration.layers.firstIndex { $0.id == selectedLayerID } ?? (configuration.layers.isEmpty ? nil : 0)
    }

    // MARK: - Exceptions

    @ObservedObject private var exceptions = MouseAppExceptions.shared
    /// Bumped on every change so the rows redraw. The choices themselves live
    /// in `keyLayersExceptionsWhileOpen` as a string array; nothing else may
    /// write that key.
    @State private var whileOpenRevision = 0

    /// Laid out like Quit on close's list. Each app chooses when it pauses
    /// layers; the caption says which kind of app wants which.
    private var exceptionsList: some View {
        let strings = FeatureStrings.mouseExceptions(l10n.language)
        return AppBundleList(title: l10n.s.autoQuitExceptionsTitle,
                             caption: text.exceptionsCaption,
                             addTitle: strings.addButton,
                             removeLabel: strings.removeButton,
                             bundleIDs: exceptions.list(.keyLayers),
                             reachesEveryApp: true,
                             acceptsExecutables: true,
                             onAdd: { exceptions.add($0, to: .keyLayers) },
                             onRemove: { id in
                                 setWhileOpen(false, for: id)
                                 exceptions.remove(id, from: .keyLayers)
                             },
                             collapsible: false) { id in
            Picker(InstalledApps.name(for: id), selection: Binding(
                get: { _ = whileOpenRevision; return whileOpen.contains(id) },
                set: { setWhileOpen($0, for: id) }
            )) {
                Text(text.whenInFront).tag(false)
                Text(text.whenOpen).tag(true)
            }
            .labelsHidden()
            .fixedSize()
            .help(whileOpen.contains(id) ? text.helpOpen : text.helpInFront)
        }
    }

    private var whileOpen: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.keyLayersExceptionsWhileOpen) ?? [])
    }

    private func setWhileOpen(_ on: Bool, for id: String) {
        let updated = KeyLayerAppPause.updatingWhileOpen(Array(whileOpen), exceptions: exceptions.list(.keyLayers),
                                                         app: id, open: on)
        UserDefaults.standard.set(updated, forKey: DefaultsKey.keyLayersExceptionsWhileOpen)
        whileOpenRevision &+= 1
        service.syncWithPreferences()
    }

    // MARK: - Status

    @ViewBuilder
    private var statusRows: some View {
        switch service.status {
        case .needsAccessibility:
            warning(text.statusNeedsAccessibility)
        case .waitingForKeyboard:
            warning(text.statusWaitingForKeyboard)
        case .conflict(let keys):
            warning(String(format: text.statusConflictFormat,
                           ListFormatter.localizedString(byJoining: keys.sorted().map(keyName))))
        case .inconsistentKeyboards:
            warning(text.statusInconsistent)
        case .systemRefused:
            warning(text.statusSystemRefused)
        case .pausedForApplication(let reason):
            Label(reason == .inFront ? text.pausedInFront : text.pausedOpen,
                  systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .off, .running:
            EmptyView()
        }
        switch secureInput.holder {
        case .app(let name, _):
            warning(String(format: text.secureInputPausedFormat, name))
            Button(String(format: l10n.s.secureInputRevealFormat, name)) { secureInput.revealHolder() }
                .controlSize(.small)
        case .unattributed, .unknown:
            warning(text.secureInputPausedUnknown)
        case .off:
            EmptyView()
        }
        if service.scopesWidenedForSuperKey {
            Label(text.superKeyWidened, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
    }

    // MARK: - Layers

    private var layerTabs: some View {
        HStack(spacing: 8) {
            ForEach(configuration.layers) { layer in
                let selected = layer.id == configuration.layers[selectedIndex ?? 0].id
                Button {
                    selectedLayerID = layer.id
                    editingKey = nil
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Self.color(layer.colorIndex)).frame(width: 8, height: 8)
                        Text(text.name(of: layer, in: configuration.layers)).lineLimit(1)
                        if service.activeLayerIDs.contains(layer.id) {
                            Image(systemName: "bolt.fill").font(.caption2)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(selected ? Self.color(layer.colorIndex).opacity(0.25) : .clear))
                    .overlay(Capsule().strokeBorder(.secondary.opacity(0.4)))
                }
                .buttonStyle(.plain)
            }
            Button {
                let layer = KeyLayer(name: String(format: text.newLayerNameFormat, configuration.layers.count + 1),
                                     trigger: nil)
                configuration = configuration.appending(layer)
                selectedLayerID = layer.id
            } label: {
                Image(systemName: "plus")
            }
            .help(text.addLayer)
            .disabled(atLayerLimit)
            Spacer()
            Menu(text.presets) {
                ForEach(KeyLayerPreset.allCases) { preset in
                    Button(presetName(preset)) {
                        let next = preset.applying(to: configuration, name: presetName(preset))
                        configuration = next
                        selectedLayerID = next.layers.last?.id
                    }
                }
            }
            .fixedSize()
            .disabled(atLayerLimit)
            Button(text.importButton) { chooseImportFile() }
                .disabled(atLayerLimit)
        }
    }

    private func scopeName(_ scope: LayerDeviceScope) -> String {
        switch scope {
        case .builtIn: return text.scopeBuiltIn
        case .all: return text.scopeAll
        case .external: return text.scopeExternal
        }
    }

    private func presetName(_ preset: KeyLayerPreset) -> String {
        switch preset {
        case .navigationIJKL: return text.presetIJKL
        case .arrowsHJKL: return text.presetHJKL
        }
    }

    /// Bindings look the layer up by id on every access: a binding that held
    /// an index would read past the end once its layer is deleted.
    private func layerBinding(_ id: UUID) -> Binding<KeyLayer> {
        Binding(
            get: { configuration.layers.first { $0.id == id } ?? KeyLayer(id: id, name: "", trigger: nil) },
            set: { layer in
                guard let index = configuration.layers.firstIndex(where: { $0.id == id }) else { return }
                configuration.layers[index] = layer
            }
        )
    }

    @ViewBuilder
    private func layerControls(_ id: UUID) -> some View {
        let layer = layerBinding(id)
        // An unnamed layer shows the name the tabs show, as a placeholder.
        TextField(text.layerName, text: layer.name,
                  prompt: Text(text.name(of: layer.wrappedValue, in: configuration.layers)))
        Picker(text.layerKey, selection: triggerKeyBinding(layer)) {
            Text(text.noLayerKey).tag(UInt16?.none)
            ForEach(configuration.triggerChoices(for: id, candidates: KeyLayerKeys.layerKeyChoices),
                    id: \.self) { keyCode in
                Text(keyName(keyCode)).tag(UInt16?.some(keyCode))
            }
        }
        if let keyCode = layer.wrappedValue.trigger?.keyCode, KeyLayerKeys.isLeftModifier(keyCode) {
            Text(text.leftModifierWarning).font(.caption).foregroundStyle(.orange)
        }
        if let keyCode = layer.wrappedValue.trigger?.keyCode, service.superKeyConflictKeys.contains(keyCode) {
            superKeyConflict(keyCode: keyCode)
        }
        Picker(text.mode, selection: layer.mode) {
            Text(text.modeHold).tag(LayerMode.hold)
            Text(text.modeHoldLock).tag(LayerMode.holdDoubleTapToLock)
            Text(text.modeToggle).tag(LayerMode.toggle)
        }
        // Only scopes that don't overlap another layer on the same key: the
        // next load would quietly drop one of the two.
        Picker(text.scope, selection: scopeBinding(layer)) {
            ForEach(configuration.allowedScopes(for: id), id: \.self) { scope in
                Text(scopeName(scope)).tag(scope)
            }
        }
        .disabled(layer.wrappedValue.trigger == nil)
        unsetModifiersRow(layer)
        if layer.wrappedValue.mode != .toggle {
            Picker(text.tapAction, selection: tapActionBinding(layer)) {
                Text(text.tapNothing).tag(UInt16?.none)
                ForEach(Self.tapActionKeys, id: \.self) { keyCode in
                    Text(keyName(keyCode)).tag(UInt16?.some(keyCode))
                }
            }
        }
        HStack {
            Spacer()
            Button(text.deleteLayer, role: .destructive) { confirmingDelete = true }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .confirmationDialog(text.deleteConfirmTitle, isPresented: $confirmingDelete) {
                    Button(text.deleteLayer, role: .destructive) {
                        editingKey = nil
                        configuration.layers.removeAll { $0.id == id }
                        selectedLayerID = configuration.layers.first?.id
                    }
                    Button(text.cancel, role: .cancel) {}
                } message: {
                    Text(String(format: text.deleteConfirmMessageFormat, text.name(of: layer.wrappedValue, in: configuration.layers)))
                }
        }
    }

    /// The Super Key already owns this layer key. Offer it to the layer alone
    /// or to both, with the Super Key's modifiers riding on unset keys.
    private func superKeyConflict(keyCode: UInt16) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(String(format: text.superKeyConflictFormat, keyName(keyCode)),
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            HStack {
                Button(text.takeOverButton) { service.takeKeyFromSuperKey(combine: false) }
                Button(text.combineButton) {
                    service.takeKeyFromSuperKey(combine: true)
                    configuration = KeyLayersService.storedConfiguration()
                }
            }
            .controlSize(.small)
            Text(text.combineCaption).font(.caption).foregroundStyle(.secondary)
        }
        .font(.caption)
    }

    /// Modifiers added to the keys a layer doesn't assign: the layer key also
    /// working as a Super key. Drawn with the Super key page's own key caps,
    /// so the two read as the same idea.
    @ViewBuilder
    private func unsetModifiersRow(_ layer: Binding<KeyLayer>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text.unsetModifiersLabel)
            HStack(spacing: 10) {
                VStack(spacing: 3) {
                    KeyCapLabel(title: layer.wrappedValue.trigger.map { keyName($0.keyCode) } ?? text.noLayerKey,
                                symbol: layer.wrappedValue.trigger?.keyCode == KeyLayerKeys.capsLock ? "capslock" : nil,
                                wide: true)
                    Text(FeatureStrings.superKey(l10n.language).holdHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 14)
                HStack(spacing: 5) {
                    ForEach(KeyLayerKeys.modifierChoices, id: \.symbol) { modifier, symbol in
                        ModifierKeyCapButton(symbol: symbol, name: text.modifierName(modifier),
                                             selected: layer.wrappedValue.unsetKeyModifiers.contains(modifier)) {
                            if layer.wrappedValue.unsetKeyModifiers.contains(modifier) {
                                layer.wrappedValue.unsetKeyModifiers.remove(modifier)
                            } else {
                                layer.wrappedValue.unsetKeyModifiers.insert(modifier)
                            }
                        }
                    }
                }
                .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            Text(text.unsetModifiersCaption).font(.caption).foregroundStyle(.secondary)
        }
    }

    private static let tapActionKeys: [UInt16] = [
        UInt16(kVK_Escape), UInt16(kVK_Return), UInt16(kVK_Tab), UInt16(kVK_Delete), UInt16(kVK_Space),
    ]

    private func triggerKeyBinding(_ layer: Binding<KeyLayer>) -> Binding<UInt16?> {
        Binding(
            get: { layer.wrappedValue.trigger?.keyCode },
            set: { layer.wrappedValue = layer.wrappedValue.settingTrigger($0) }
        )
    }

    private func scopeBinding(_ layer: Binding<KeyLayer>) -> Binding<LayerDeviceScope> {
        Binding(
            get: { layer.wrappedValue.trigger?.scope ?? .builtIn },
            set: { scope in layer.wrappedValue.trigger?.scope = scope }
        )
    }

    private func tapActionBinding(_ layer: Binding<KeyLayer>) -> Binding<UInt16?> {
        Binding(
            get: {
                guard case .key(let keyCode, _, _)? = layer.wrappedValue.tapAction else { return nil }
                return keyCode
            },
            set: { keyCode in
                layer.wrappedValue.tapAction = keyCode.map { .key(keyCode: $0, modifiers: [], exact: false) }
            }
        )
    }

    // MARK: - Diagram footer

    private func legend(_ index: Int) -> some View {
        let color = Self.color(configuration.layers[index].colorIndex)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Label(text.legendNormal, systemImage: "triangle").labelStyle(LegendStyle(color: .secondary))
                Label(text.legendBlank, systemImage: "square.dashed").labelStyle(LegendStyle(color: .secondary))
                Label(text.legendAssigned, systemImage: "arrow.left").labelStyle(LegendStyle(color: color))
            }
            // Two sentences, two texts: joining them with a space is wrong in
            // languages that don't separate sentences that way.
            Group {
                Text(text.topRowNote)
                Text(text.tryIt)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func actionRow(_ id: UUID) -> some View {
        let layer = layerBinding(id)
        return HStack {
            Button(text.blankUnset) {
                layer.wrappedValue = layer.wrappedValue.blankingUnsetKeys(allKeyCodes: KeyboardLayoutGeometry.allKeyCodes)
            }
            Button(text.restoreNormal) {
                layer.wrappedValue = layer.wrappedValue.restoringNormalKeys()
            }
            Spacer()
            Button(text.clearLayer, role: .destructive) { confirmingClear = true }
                .confirmationDialog(text.clearConfirmTitle, isPresented: $confirmingClear) {
                    Button(text.clearConfirmButton, role: .destructive) {
                        layer.wrappedValue = layer.wrappedValue.cleared()
                    }
                    Button(text.cancel, role: .cancel) {}
                } message: {
                    Text(text.clearConfirmMessage)
                }
        }
    }

    // MARK: - Import

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "vil") ?? .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let keymap = try? KeymapImport.parse(data) else {
            importError = true
            return
        }
        importState = ImportState(keymap: keymap, name: url.deletingPathExtension().lastPathComponent)
    }
}

private struct LegendStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
        .font(.caption)
    }
}
