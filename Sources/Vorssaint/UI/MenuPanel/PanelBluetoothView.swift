// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The paired Bluetooth devices, read from the system profiler off the main
/// thread, for the utility page the panel and the island both open. The menu
/// bar item keeps its own list; this one lives only while the page shows.
final class BluetoothDeviceList: ObservableObject {
    @Published private(set) var devices: [BluetoothMenuDevice] = []
    @Published private(set) var loaded = false
    /// Addresses with a connect or disconnect under way.
    @Published private(set) var busy: Set<String> = []
    private var refreshing = false

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BoundedProcessRunner.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"],
                                                 timeout: 3, maxOutputBytes: 4 * 1024 * 1024)
            let devices = result.status == 0 && !result.timedOut
                ? BluetoothMenuSupport.devices(fromSystemProfilerJSON: result.output) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                self.loaded = true
                // A failed read keeps the list it had rather than emptying it.
                if let devices { self.devices = BluetoothMenuSupport.ordered(devices) }
            }
        }
    }

    func toggle(_ device: BluetoothMenuDevice) {
        guard let address = device.address, !busy.contains(address) else { return }
        busy.insert(address)
        BluetoothDeviceActions.perform(BluetoothDeviceActions.action(isConnected: device.isConnected),
                                       address: address) { [weak self] _ in
            self?.busy.remove(address)
            self?.refresh()
        }
    }
}

/// Connect and disconnect paired Bluetooth devices from the panel's utilities
/// or the island's tools, the same list the Bluetooth menu bar item shows.
struct PanelBluetoothView: View {
    @ObservedObject private var l10n = L10n.shared
    @StateObject private var list = BluetoothDeviceList()
    var onClose: () -> Void

    private var strings: BluetoothMenuStrings { FeatureStrings.bluetoothMenu(l10n.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if list.devices.isEmpty {
                Text(list.loaded ? strings.noDevices : "…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 4) {
                    ForEach(list.devices) { device in row(device) }
                }
            }
        }
        .onAppear { list.refresh() }
        // A device connecting from elsewhere shows up without reopening the page.
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in list.refresh() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(strings.pageTitle, systemImage: "dot.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button { list.refresh() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11)).frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(l10n.s.uninstallerCancel)
        }
    }

    private func row(_ device: BluetoothMenuDevice) -> some View {
        let busy = device.address.map(list.busy.contains) ?? false
        let canAct = device.address != nil && BluetoothDeviceActions.isAvailable
        return HStack(spacing: 8) {
            Circle()
                .fill(device.isConnected ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(device.isConnected ? device.percent.map { "\($0)%" } ?? "" : strings.disconnected)
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if busy {
                ProgressView().controlSize(.small)
            } else if canAct {
                Button(device.isConnected ? strings.disconnect : strings.connect) { list.toggle(device) }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
