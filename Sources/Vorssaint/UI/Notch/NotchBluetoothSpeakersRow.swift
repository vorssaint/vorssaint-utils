// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import IOBluetooth
import SwiftUI

/// A paired Bluetooth speaker or headset of this Mac, such as an Echo used as
/// a speaker. Home Assistant cannot see the Mac's own Bluetooth link, so the
/// Home Assistant page shows these beside its entities, read locally.
struct NotchBluetoothSpeaker: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: ConnectedDeviceKind
    let connected: Bool
}

/// Reads paired audio devices while the page is on screen and connects or
/// disconnects one on request. IOBluetooth calls that open a link block, so
/// they run off the main thread; the list is re-read when each one ends.
final class NotchBluetoothSpeakersModel: ObservableObject {
    @Published private(set) var speakers: [NotchBluetoothSpeaker] = []
    @Published private(set) var busy: Set<String> = []
    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.vorssaint.notch.bluetooth-speakers", qos: .userInitiated)

    func start() {
        guard timer == nil else { return }
        read()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.read() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func toggle(_ speaker: NotchBluetoothSpeaker) {
        guard !busy.contains(speaker.id) else { return }
        busy.insert(speaker.id)
        queue.async { [weak self] in
            if let device = Self.pairedAudio().first(where: { Self.identifier($0) == speaker.id }) {
                if device.isConnected() { device.closeConnection() } else { device.openConnection() }
            }
            DispatchQueue.main.async {
                self?.busy.remove(speaker.id)
                self?.read()
            }
        }
    }

    private func read() {
        queue.async { [weak self] in
            let speakers = Self.pairedAudio().map { device in
                let name = (device.name ?? device.nameOrAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return NotchBluetoothSpeaker(
                    id: Self.identifier(device), name: name,
                    kind: BluetoothDeviceSampler.kind(major: device.deviceClassMajor, minor: device.deviceClassMinor, name: name),
                    connected: device.isConnected())
            }
            // Connected first, then by name, so the order holds between reads.
            .sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
            DispatchQueue.main.async {
                guard let self, self.speakers != speakers else { return }
                self.speakers = speakers
            }
        }
    }

    private static func identifier(_ device: IOBluetoothDevice) -> String {
        device.addressString ?? device.nameOrAddress ?? ""
    }

    /// Paired devices whose class of device is audio (major class 0x04).
    private static func pairedAudio() -> [IOBluetoothDevice] {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.prefix(64).filter { $0.deviceClassMajor == 0x04 }
    }
}

struct NotchBluetoothSpeakersRow: View {
    @ObservedObject var model: NotchBluetoothSpeakersModel
    let text: HomeAssistantStrings
    let disabled: Bool
    static let height: CGFloat = 30

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.speakers) { speaker in
                    Button { model.toggle(speaker) } label: {
                        HStack(spacing: 6) {
                            if model.busy.contains(speaker.id) {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: speaker.kind == .speaker ? "hifispeaker.fill" : "headphones")
                            }
                            Text(speaker.name).lineLimit(1)
                            Text(speaker.connected ? text[.on] : text[.off])
                                .foregroundStyle(.secondary)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(height: Self.height - 4)
                        .background(Capsule().fill(.white.opacity(speaker.connected ? 0.18 : 0.07)))
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled || model.busy.contains(speaker.id))
                    .help(speaker.name)
                    .accessibilityLabel(speaker.name + ", " + (speaker.connected ? text[.on] : text[.off]))
                }
            }
        }
        .frame(height: Self.height)
    }
}
