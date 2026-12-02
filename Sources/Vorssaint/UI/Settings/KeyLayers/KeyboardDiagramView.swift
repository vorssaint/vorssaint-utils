// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The keyboard drawn with one layer's legends. A normal key shows a faint ▽
/// over its own legend, a blank key is empty, an assigned key shows what it
/// sends in the layer's colour, and the layer key is filled.
struct KeyboardDiagramView: View {
    let layer: KeyLayer
    let color: Color
    let isActive: Bool
    let pressedKeyCode: UInt16?
    @Binding var editingKey: UInt16?
    let text: KeyLayersStrings
    /// Localized key names, for VoiceOver and the popover.
    let keyName: (UInt16) -> String
    let onChange: (KeyLayer) -> Void
    @ObservedObject private var legends = KeyLegends.shared
    /// The Mac's own layout, so ISO and JIS keys can be clicked too.
    private let caps = KeyboardLayoutGeometry.macBook(.current())
    /// The key under the pointer. Its meaning shows at once in a label above
    /// it: a legend like ↘ isn't obviously End, and system tooltips take
    /// about a second to appear.
    @State private var hoveredKey: UInt16?

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / KeyboardLayoutGeometry.width
            ZStack(alignment: .topLeading) {
                ForEach(caps, id: \.keyCode) { cap in
                    capView(cap, unit: unit)
                        .frame(width: cap.frame.width * unit - 4, height: cap.frame.height * unit - 4)
                        .offset(x: cap.frame.minX * unit + 2, y: cap.frame.minY * unit + 2)
                }
                if let hovered = hoveredKey, let cap = caps.first(where: { $0.keyCode == hovered }) {
                    hoverLabel(hovered)
                        // Above the key, or below it on the top row.
                        .position(x: cap.frame.midX * unit,
                                  y: cap.frame.minY > 0 ? cap.frame.minY * unit - 12 : cap.frame.maxY * unit + 12)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .aspectRatio(KeyboardLayoutGeometry.width / KeyboardLayoutGeometry.height, contentMode: .fit)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(isActive ? color : .secondary.opacity(0.25), lineWidth: isActive ? 2 : 1))
    }

    private enum CapState { case layerKey, fixed, normal, blank, assigned(String) }

    private func state(of keyCode: UInt16) -> CapState {
        if layer.trigger?.keyCode == keyCode { return .layerKey }
        guard KeyLayerKeys.canBeMapped(keyCode) else { return .fixed }
        switch layer.mapping(for: keyCode)?.output {
        case nil: return .normal
        case .blocked?: return .blank
        case let output?: return .assigned(KeyLayerKeys.legend(for: output, translate: legends.legend(for:)))
        }
    }

    private func baseLegend(_ keyCode: UInt16) -> String {
        keyCode == UInt16(kVK_Function) ? "fn"
            : legends.legend(for: keyCode) ?? KeyLayerKeys.names[keyCode]?.legend ?? ""
    }

    @ViewBuilder
    private func capView(_ cap: LayerKeyCap, unit: CGFloat) -> some View {
        let keyCode = cap.keyCode
        let capState = state(of: keyCode)
        let pressed = pressedKeyCode == keyCode
        let fontSize = max(9, unit * 0.26)
        let editable = KeyLayerKeys.canBeMapped(keyCode) && layer.trigger?.keyCode != keyCode
        Button {
            editingKey = keyCode
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(fill(capState))
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(pressed ? color : .secondary.opacity(0.3), lineWidth: pressed ? 2 : 0.5)
                switch capState {
                case .layerKey:
                    Text(baseLegend(keyCode)).font(.system(size: fontSize, weight: .bold)).foregroundStyle(.white)
                case .fixed:
                    Text(baseLegend(keyCode)).font(.system(size: fontSize * 0.85)).foregroundStyle(.secondary)
                case .normal:
                    VStack(spacing: 0) {
                        Text("▽").font(.system(size: fontSize * 0.8)).foregroundStyle(.tertiary)
                        Text(baseLegend(keyCode)).font(.system(size: fontSize * 0.6)).foregroundStyle(.tertiary)
                    }
                case .blank:
                    EmptyView()
                case .assigned(let legend):
                    VStack(spacing: 0) {
                        Text(legend).font(.system(size: fontSize, weight: .semibold)).foregroundStyle(color)
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text(baseLegend(keyCode)).font(.system(size: fontSize * 0.55)).foregroundStyle(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!editable)
        .onHover { inside in
            if inside { hoveredKey = keyCode } else if hoveredKey == keyCode { hoveredKey = nil }
        }
        .accessibilityLabel(accessibilityLabel(keyCode, capState))
        .popover(isPresented: Binding(
            get: { editingKey == keyCode },
            set: { if !$0, editingKey == keyCode { editingKey = nil } }
        )) {
            KeyAssignmentPopover(keyCode: keyCode, layer: layer, text: text, keyName: keyName, onChange: onChange)
        }
    }

    private func hoverLabel(_ keyCode: UInt16) -> some View {
        Text(hoverText(keyCode))
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary.opacity(0.3)))
            .fixedSize()
    }

    /// "S → Home", "Q → Blank", "Caps Lock → Layer key".
    private func hoverText(_ keyCode: UInt16) -> String {
        let name = keyCode == UInt16(kVK_Function) ? "fn" : keyName(keyCode)
        switch state(of: keyCode) {
        case .layerKey: return "\(name) → \(text.layerKey)"
        case .fixed: return name
        case .normal: return "\(name) → \(text.assignNormal)"
        case .blank: return "\(name) → \(text.assignBlank)"
        case .assigned:
            guard case .key(let code, let modifiers, _)? = layer.mapping(for: keyCode)?.output else { return name }
            return "\(name) → \(modifiers.keyCaps.joined())\(keyName(code))"
        }
    }

    private func fill(_ state: CapState) -> Color {
        switch state {
        case .layerKey: return color
        case .blank: return Color.black.opacity(0.18)
        case .assigned: return color.opacity(0.12)
        case .fixed, .normal: return Color(nsColor: .controlBackgroundColor)
        }
    }

    private func accessibilityLabel(_ keyCode: UInt16, _ state: CapState) -> String {
        let name = keyCode == UInt16(kVK_Function) ? "fn" : keyName(keyCode)
        switch state {
        case .layerKey: return "\(name), \(text.layerKey)"
        case .fixed: return name
        case .normal: return "\(name), \(text.legendNormal)"
        case .blank: return "\(name), \(text.legendBlank)"
        case .assigned:
            guard let output = layer.mapping(for: keyCode)?.output,
                  case .key(let code, let modifiers, _) = output else { return name }
            let target = (modifiers.keyCaps + [keyName(code)]).joined(separator: " ")
            return "\(name), \(target)"
        }
    }
}

/// What one key sends on a layer: record it, pick it, or set it normal or blank.
struct KeyAssignmentPopover: View {
    let keyCode: UInt16
    let layer: KeyLayer
    let text: KeyLayersStrings
    let keyName: (UInt16) -> String
    let onChange: (KeyLayer) -> Void
    @State private var recording = false
    @State private var monitor: Any?
    /// Named under the palette at once; legends alone are cryptic.
    @State private var hoveredPaletteKey: UInt16?

    private static let palette: [UInt16] = [
        UInt16(kVK_LeftArrow), UInt16(kVK_DownArrow), UInt16(kVK_UpArrow), UInt16(kVK_RightArrow),
        UInt16(kVK_Home), UInt16(kVK_End), UInt16(kVK_PageUp), UInt16(kVK_PageDown),
        UInt16(kVK_Delete), UInt16(kVK_ForwardDelete), UInt16(kVK_Return), UInt16(kVK_Escape),
        UInt16(kVK_Tab), UInt16(kVK_Space),
    ]

    private var current: (keyCode: UInt16, modifiers: GlobalShortcutModifiers, exact: Bool)? {
        guard case .key(let code, let modifiers, let exact)? = layer.mapping(for: keyCode)?.output
        else { return nil }
        return (code, modifiers, exact)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(format: text.assignTitleFormat, keyName(keyCode)))
                .font(.headline)
            Button(recording ? text.assignListening : text.assignRecord) {
                recording ? stopRecording() : startRecording()
            }
            Text(text.assignPalette).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44)), count: 7), spacing: 6) {
                ForEach(Self.palette, id: \.self) { code in
                    Button(KeyLayerKeys.names[code]?.legend ?? "?") {
                        set(.key(keyCode: code, modifiers: current?.modifiers ?? [], exact: current?.exact ?? false))
                    }
                    .onHover { inside in
                        if inside { hoveredPaletteKey = code } else if hoveredPaletteKey == code { hoveredPaletteKey = nil }
                    }
                    .accessibilityLabel(keyName(code))
                }
            }
            // Always laid out, so hovering doesn't make the popover jump.
            Text(hoveredPaletteKey.map(keyName) ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let current {
                HStack {
                    Text(text.assignModifiers).font(.caption).foregroundStyle(.secondary)
                    // In legend order (⌃⌥⇧⌘), so the toggles read like the
                    // output they build.
                    ForEach([(GlobalShortcutModifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"),
                             (.command, "⌘")], id: \.1) { modifier, symbol in
                        Toggle(symbol, isOn: Binding(
                            get: { current.modifiers.contains(modifier) },
                            set: { on in
                                var modifiers = current.modifiers
                                if on { modifiers.insert(modifier) } else { modifiers.remove(modifier) }
                                set(.key(keyCode: current.keyCode, modifiers: modifiers, exact: current.exact))
                            }
                        ))
                        .toggleStyle(.button)
                        .help(text.modifierName(modifier))
                        .accessibilityLabel(text.modifierName(modifier))
                    }
                }
                Toggle(text.assignExact, isOn: Binding(
                    get: { current.exact },
                    set: { set(.key(keyCode: current.keyCode, modifiers: current.modifiers, exact: $0)) }
                ))
            }
            Divider()
            HStack {
                Button(text.assignNormal) { set(nil) }
                Button(text.assignBlank) { set(.blocked) }
            }
        }
        .padding(14)
        .frame(width: 380)
        .onDisappear(perform: stopRecording)
    }

    private func set(_ output: LayerOutput?) {
        var next = layer
        next.setOutput(output, for: keyCode)
        onChange(next)
    }

    /// The next key pressed in this window is the output, with its modifiers.
    private func startRecording() {
        stopRecording()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = UInt16(event.keyCode)
            guard KeyLayerKeys.canBeOutput(code), code != layer.trigger?.keyCode else { return nil }
            set(.key(keyCode: code, modifiers: GlobalShortcutModifiers(eventFlags: event.modifierFlags),
                     exact: false))
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }
}
