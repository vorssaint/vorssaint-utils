// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation
import ServiceManagement

/// The connection outlives the settings view. Losing the signed app session
/// tells the helper to restore its changes.
@MainActor
final class BatteryControlService: ObservableObject {
    static let shared = BatteryControlService()

    nonisolated static var wantsHelper: Bool {
        AppFeature.monitorPower.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.batteryControlHelperRequested)
    }

    @Published private(set) var authorized = false
    @Published private(set) var snapshot: BatteryControlSnapshot?
    @Published private(set) var busy = false
    @Published private(set) var failed = false

    private var connection: NSXPCConnection?
    private var requestID: UUID?

    func authorize() {
        guard AppFeature.monitorPower.isAvailable else { return }
        UserDefaults.standard.set(true, forKey: DefaultsKey.batteryControlHelperRequested)
        FanControlService.shared.authorize()
        refresh()
    }

    func refresh() {
        authorized = Self.wantsHelper
            && SMAppService.daemon(plistName: FanControlIdentifiers.plistName).status == .enabled
        guard authorized else { disconnect(); return }
        guard FanControlService.shared.batteryHelperIsCurrent() else { return }
        send(.status)
    }

    func setLimit(_ value: Int?) { send(.setLimit(value)) }

    func disconnect() {
        requestID = nil
        busy = false
        snapshot = nil
        let previous = connection
        connection = nil
        previous?.invalidate()
    }

    private func send(_ request: BatteryControlRequest) {
        guard Self.wantsHelper, authorized, !busy,
              let data = try? JSONEncoder().encode(request) else { return }
        let connection = connect()
        let id = UUID()
        busy = true
        requestID = id
        let finish: (Data?) -> Void = { [weak self] response in
            DispatchQueue.main.async {
                guard let self, self.requestID == id else { return }
                self.requestID = nil
                self.busy = false
                if let response, let value = try? JSONDecoder().decode(BatteryControlSnapshot.self, from: response) {
                    let recovered = self.snapshot == nil
                    self.snapshot = value
                    // Keep a rejected write visible through subsequent read-only polls.
                    if case .status = request {
                        if recovered || value.failed { self.failed = value.failed }
                    } else {
                        self.failed = value.failed
                    }
                } else {
                    self.disconnect()
                    self.failed = true
                }
            }
        }
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in finish(nil) } as? FanControlXPCProtocol
        if let proxy { proxy.batteryControl(data) { finish($0) } }
        else { finish(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { finish(nil) }
    }

    private func connect() -> NSXPCConnection {
        if let connection { return connection }
        let peer = NSXPCConnection(machServiceName: FanControlIdentifiers.helperID, options: .privileged)
        peer.remoteObjectInterface = NSXPCInterface(with: FanControlXPCProtocol.self)
        peer.setCodeSigningRequirement(FanControlIdentifiers.helperCodeRequirement)
        let disconnected: () -> Void = { [weak self, weak peer] in
            DispatchQueue.main.async {
                guard let self, let peer, self.connection === peer else { return }
                self.disconnect()
            }
        }
        peer.interruptionHandler = disconnected
        peer.invalidationHandler = disconnected
        peer.activate()
        connection = peer
        return peer
    }
}
