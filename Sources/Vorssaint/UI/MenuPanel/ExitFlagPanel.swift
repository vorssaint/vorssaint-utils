// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct ExitFlagPanel: View {
    @ObservedObject private var service = ExitCountryService.shared
    @ObservedObject private var l10n = L10n.shared
    @StateObject private var addresses = NetworkAddressService()
    @AppStorage(DefaultsKey.exitFlagShowIP) private var showIP = false
    @AppStorage(DefaultsKey.exitFlagShowLocal) private var showLocal = false
    @State private var showSettings = false
    @State private var reveal: Bool?
    @State private var copyResult: Bool?

    private var text: ExitFlagStrings { .localized(l10n.language) }
    private var country: ExitCountryStrings { .localized(l10n.language) }
    private var visible: Bool { reveal ?? showIP }
    private var pending: Bool { service.state == .checking || service.state == .idle }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(text.publicIP).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        reveal = !visible
                    } label: {
                        Label(visible ? text.hideIP : text.revealIP, systemImage: visible ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                }
                if visible {
                    if let ip = service.publicIP {
                        Text(displayAddress(ip))
                            .font(.system(size: ip.count > 22 ? 15 : 18, weight: .medium, design: .monospaced))
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .accessibilityLabel(ip)
                            .privacySensitive()
                    } else {
                        Text(pending ? l10n.s.networkMeasuring : country.unknown)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(text.ipHint)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                actions
            }
            .panelCard(interactive: false)
            if showLocal { localAddresses }
            if showSettings {
                VStack(alignment: .leading, spacing: 8) {
                    setting(text.showIP, isOn: $showIP)
                    setting(text.showLocal, isOn: $showLocal)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))
                .panelCard(interactive: false)
            }
        }
        .padding(12)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .panelGlassSurface()
        .onChange(of: showIP) { _, _ in reveal = nil }
        .onChange(of: visible, initial: true) { _, value in service.setAddressVisible(value) }
        .onChange(of: service.publicIP) { _, _ in copyResult = nil }
        .onChange(of: service.state) { _, _ in
            if showLocal { addresses.refreshLocalAddresses() }
        }
        .onChange(of: showLocal, initial: true) { _, enabled in
            if enabled { addresses.refreshLocalAddresses() } else { addresses.cancel() }
        }
        .task(id: copyResult) {
            guard copyResult != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copyResult = nil }
        }
    }

    private func setting(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Toggle(label, isOn: isOn).labelsHidden()
        }
    }

    // Keep IPv6 groups intact when an address needs two lines. Copy and
    // VoiceOver always use the original, unformatted value.
    private func displayAddress(_ address: String) -> String {
        guard address.count > 28, let split = address.prefix(address.count / 2 + 2).lastIndex(of: ":")
        else { return address }
        return String(address[...split]) + "\n" + address[address.index(after: split)...]
    }

    private var header: some View {
        HStack(spacing: 10) {
            if case .known(let value) = service.state {
                Text(value.flag).font(.system(size: 30)).accessibilityHidden(true)
            } else {
                Image(systemName: "globe").font(.system(size: 25)).foregroundStyle(.secondary)
                    .frame(width: 36).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(country.title).font(.system(size: 11)).foregroundStyle(.secondary)
                Group {
                    if case .known(let value) = service.state {
                        Text(value.name(in: l10n.language))
                    } else {
                        Text(pending ? l10n.s.networkMeasuring : country.unknown)
                    }
                }
                .font(.system(size: 16, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            Toggle(isOn: $showSettings) {
                Label(text.settings, systemImage: "gearshape").labelStyle(.iconOnly)
            }
            .toggleStyle(.button).help(text.settings)
        }
        .padding(.horizontal, 3)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if visible {
                Button {
                    guard let address = service.publicIP else { return }
                    ExitFlagClipboard.copy(address) { success in
                        if service.publicIP == address { copyResult = success }
                    }
                } label: {
                    Label(copyResult.map { $0 ? text.copied : text.copyFailed } ?? text.copyIP,
                          systemImage: copyResult == true ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.publicIP == nil)
            }
            Button(action: service.refresh) {
                Label(text.refresh, systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!service.canRefresh)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var localAddresses: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text.local).foregroundStyle(.secondary)
            if addresses.localAddresses.isEmpty {
                Text(text.empty)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(addresses.localAddresses, id: \.self) { address in
                            Text(address).monospacedDigit().lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: CGFloat(min(4, addresses.localAddresses.count)) * 20)
                .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.system(size: 12))
        .panelCard(interactive: false)
    }
}
