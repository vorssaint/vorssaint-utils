// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import IOKit

/// Coordinates Bluetooth power with system sleep, display sleep and the lid.
/// A pending restore survives app termination so Bluetooth taken away by a
/// sleep rule can still be returned the next time the app starts.
final class BluetoothSleepService {
    static let shared = BluetoothSleepService()

    /// A Bluetooth controller is soldered in or it is not; the answer cannot
    /// change while the Mac is running, so resolve it once.
    static let isSupported: Bool = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("IOBluetoothHCIController"))
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return controllerPower != nil
    }()

    static let supportsLid = BrightnessService.lidClosed() != nil

    static var isPausedForKeepAwake: Bool {
        BluetoothSleepSupport.pausesForKeepAwake(
            keepAwakeAvailable: AppFeature.keepAwake.isAvailable,
            clamshellPreferred: UserDefaults.standard.bool(forKey: DefaultsKey.clamshellPreferred))
    }

    private let defaults = UserDefaults.standard
    private var observers: [NSObjectProtocol] = []
    private var keepAwakeObserver: NSObjectProtocol?
    private var appliedKeepAwakePause = false
    private var lidPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0
    private var lidState = BluetoothSleepSupport.LidState()
    private var screenSleepDelay = BluetoothSleepSupport.ScreenSleepDelay.awake
    private var screenSleepTimer: Timer?
    private var systemSleeping = false
    private var reconnect: BluetoothReconnectService?
    private var restoringKeys = Set<String>()
    private lazy var powerRestore = BluetoothPowerRestore(
        readPower: { BluetoothSleepService.controllerPowerIsOn },
        turnOn: { BluetoothSleepService.setPowered(true) },
        finished: { [weak self] confirmed in self?.finishPowerRestore(confirmed: confirmed) },
        schedule: { [weak self] action in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                guard self.canRestoreBluetooth else {
                    self.cancelPowerRestore()
                    return
                }
                action()
            }
        })

    private init() {}

    func syncWithPreferences() {
        guard Self.isSupported else { return }
        let isAvailable = AppFeature.bluetoothSleep.isAvailable
        appliedKeepAwakePause = Self.isPausedForKeepAwake
        syncKeepAwakeObserver(available: isAvailable)
        if appliedKeepAwakePause {
            stop()
            stopReconnecting()
            defaults.removeObject(forKey: DefaultsKey.bluetoothReconnectPendingAddresses)
            // Return power this feature previously took away before handing
            // the controller back to the user for the duration of the pause.
            restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothLidRestorePending)
            restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothSleepRestorePending)
            return
        }
        guard BluetoothPermissionRequest.status == .granted else {
            cancelPowerRestore()
            stopReconnecting()
            stop()
            return
        }
        let reconnectEnabled = isAvailable
            && BluetoothSleepSupport.shouldReconnect(
                enabled: defaults.bool(forKey: DefaultsKey.bluetoothReconnectEnabled),
                restoresOnWake: restoresOnWake)
        if reconnectEnabled {
            if reconnect == nil {
                let service = BluetoothReconnectService()
                reconnect = service
                service.start()
            }
        } else {
            stopReconnecting()
            defaults.removeObject(forKey: DefaultsKey.bluetoothReconnectPendingAddresses)
        }

        let wasObserving = !observers.isEmpty
        if sleepEnabled || lidEnabled {
            start()
            syncLidObserver()
        } else {
            stop()
        }
        if !lidEnabled { restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothLidRestorePending) }
        if !wasObserving || !sleepEnabled { restoreAfterSleep() }
        if sleepEnabled {
            scheduleScreenSleepTimer()
        } else {
            resetScreenSleep()
        }
    }

    private func syncKeepAwakeObserver(available: Bool) {
        if available, keepAwakeObserver == nil {
            keepAwakeObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.appliedKeepAwakePause != Self.isPausedForKeepAwake else { return }
                self.syncWithPreferences()
            }
        } else if !available, let keepAwakeObserver {
            NotificationCenter.default.removeObserver(keepAwakeObserver)
            self.keepAwakeObserver = nil
        }
    }

    private func stopReconnecting() {
        reconnect?.stop()
        reconnect = nil
    }

    private var canAutomate: Bool {
        !Self.isPausedForKeepAwake && AppFeature.bluetoothSleep.isAvailable
            && BluetoothPermissionRequest.status == .granted
    }

    private var sleepEnabled: Bool {
        canAutomate && defaults.bool(forKey: DefaultsKey.bluetoothSleepEnabled)
    }

    private var lidEnabled: Bool {
        Self.supportsLid && canAutomate && defaults.bool(forKey: DefaultsKey.bluetoothLidEnabled)
    }

    private var lidKeepsBluetoothOff: Bool {
        lidEnabled && lidState.keepsBluetoothOff(
            owesLidRestore: defaults.bool(forKey: DefaultsKey.bluetoothLidRestorePending))
    }

    private var delayMinutes: Int {
        BluetoothSleepSupport.Delay.minutes(for: defaults.integer(forKey: DefaultsKey.bluetoothSleepDelay),
                                            customMinutes: defaults.integer(forKey: DefaultsKey.bluetoothSleepCustomMinutes))
    }

    private var restoresOnWake: Bool {
        defaults.bool(forKey: DefaultsKey.bluetoothSleepRestoreOnWake)
    }

    private func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.macWillSleep()
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.macDidWake()
            },
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.screensDidSleep()
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.screensDidWake()
            },
        ]
    }

    private func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer) }
        observers = []
        stopObservingLid()
        resetScreenSleep()
        systemSleeping = false
    }

    private func macWillSleep() {
        systemSleeping = true
        cancelPowerRestore()
        resetScreenSleep()
        checkLidState()
        if sleepEnabled, delayMinutes == 0, !lidKeepsBluetoothOff {
            powerOffForSleep()
        }
    }

    private func macDidWake() {
        systemSleeping = false
        checkLidState()
        restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothLidRestorePending)
        restoreAfterSleep()
    }

    private func screensDidSleep() {
        guard sleepEnabled, !systemSleeping, !lidKeepsBluetoothOff else { return }
        screenSleepDelay.begin(at: ProcessInfo.processInfo.systemUptime)
        scheduleScreenSleepTimer()
    }

    private func screensDidWake() {
        defer { resetScreenSleep() }
        checkLidState()
        guard case .elapsed = screenSleepDelay, !systemSleeping else { return }
        restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothLidRestorePending)
        restoreAfterSleep()
    }

    private func resetScreenSleep() {
        screenSleepDelay = .awake
        screenSleepTimer?.invalidate()
        screenSleepTimer = nil
    }

    private func scheduleScreenSleepTimer() {
        screenSleepTimer?.invalidate()
        screenSleepTimer = nil
        guard !systemSleeping, !lidKeepsBluetoothOff, let remaining = screenSleepDelay.remaining(
            minutes: delayMinutes, at: ProcessInfo.processInfo.systemUptime) else { return }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            self?.screenSleepTimerDidFire()
        }
        screenSleepTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func screenSleepTimerDidFire() {
        screenSleepTimer = nil
        guard sleepEnabled, !systemSleeping, !lidKeepsBluetoothOff else { return }
        guard screenSleepDelay.takeAction(minutes: delayMinutes, at: ProcessInfo.processInfo.systemUptime) else {
            scheduleScreenSleepTimer()
            return
        }
        cancelPowerRestore()
        powerOffForSleep()
    }

    private func syncLidObserver() {
        guard lidEnabled else {
            stopObservingLid()
            return
        }
        defer { checkLidState() }
        guard lidPort == nil else { return }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let result = IOServiceAddInterestNotification(
            port, root, kIOGeneralInterest, { context, _, _, _ in
                guard let context else { return }
                Unmanaged<BluetoothSleepService>.fromOpaque(context).takeUnretainedValue().checkLidState()
            }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
        guard result == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            return
        }
        lidPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
    }

    private func stopObservingLid() {
        if lidNotification != 0 { IOObjectRelease(lidNotification) }
        lidNotification = 0
        if let lidPort { IONotificationPortDestroy(lidPort) }
        lidPort = nil
        lidState = BluetoothSleepSupport.LidState()
    }

    private func checkLidState() {
        guard lidEnabled, let change = lidState.update(closed: BrightnessService.lidClosed()) else { return }
        switch change {
        case .closed:
            cancelPowerRestore()
            resetScreenSleep()
            let plan = BluetoothSleepSupport.lidClosePlan(
                isPoweredOn: Self.isPoweredOn,
                owesSleepRestore: defaults.bool(forKey: DefaultsKey.bluetoothSleepRestorePending))
            if plan.owesRestore {
                // A sleep rule may already have turned Bluetooth off. Hold
                // that restore until the lid opens, even on a docked wake.
                defaults.set(true, forKey: DefaultsKey.bluetoothLidRestorePending)
                defaults.set(false, forKey: DefaultsKey.bluetoothSleepRestorePending)
            }
            if plan.powersOff { turnBluetoothOff() }
        case .opened:
            restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothLidRestorePending)
        }
    }

    private func powerOffForSleep() {
        let plan = BluetoothSleepSupport.sleepPlan(
            isPoweredOn: Self.isPoweredOn, restoresOnWake: restoresOnWake)
        guard plan.powersOff else { return }
        defaults.set(plan.owesRestore, forKey: DefaultsKey.bluetoothSleepRestorePending)
        turnBluetoothOff()
    }

    private func turnBluetoothOff() {
        reconnect?.rememberBeforePowerOff()
        Self.setPowered(false)
    }

    private func restoreAfterSleep() {
        guard !Self.isPausedForKeepAwake else { return }
        restoreBluetooth(ifOwedBy: DefaultsKey.bluetoothSleepRestorePending)
    }

    private var canRestoreBluetooth: Bool {
        !systemSleeping && !lidKeepsBluetoothOff && BluetoothPermissionRequest.status == .granted
    }

    private func restoreBluetooth(ifOwedBy key: String) {
        guard canRestoreBluetooth else { return }
        if defaults.bool(forKey: key) { restoringKeys.insert(key) }
        powerRestore.start(ifOwed: !restoringKeys.isEmpty)
    }

    private func finishPowerRestore(confirmed: Bool) {
        let finishedKeys = restoringKeys
        restoringKeys.removeAll()
        // Expire failed requests too, so a later manual switch-off stays off.
        for key in finishedKeys { defaults.set(false, forKey: key) }
        if confirmed { reconnect?.powerRestored() }
    }

    private func cancelPowerRestore() {
        powerRestore.cancel()
        // Interruptions leave the recorded power change for the next wake.
        restoringKeys.removeAll()
    }

    // MARK: Controller power

    private typealias PowerGet = @convention(c) () -> Int32
    private typealias PowerSet = @convention(c) (Int32) -> Void

    /// The Bluetooth controller's power switch, the same pair the menu bar
    /// item uses. Resolved once and guarded: without it the feature simply
    /// does nothing rather than pretending to work.
    private static let controllerPower: (get: PowerGet, set: PowerSet)? = {
        let path = "/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth"
        guard let handle = dlopen(path, RTLD_LAZY),
              let getSymbol = dlsym(handle, "IOBluetoothPreferenceGetControllerPowerState"),
              let setSymbol = dlsym(handle, "IOBluetoothPreferenceSetControllerPowerState")
        else { return nil }
        return (unsafeBitCast(getSymbol, to: PowerGet.self),
                unsafeBitCast(setSymbol, to: PowerSet.self))
    }()

    static var isPoweredOn: Bool {
        controllerPowerIsOn == true
    }

    private static var controllerPowerIsOn: Bool? {
        switch controllerPower?.get() {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }

    private static func setPowered(_ on: Bool) {
        controllerPower?.set(on ? 1 : 0)
    }
}
