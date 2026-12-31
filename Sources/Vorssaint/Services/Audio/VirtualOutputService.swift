// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint Audio contributors
import AppKit
import Combine
import CoreAudio
import os

/// Owns one virtual-output session. HAL calls and bridge construction serialize
/// off-main; only published presentation state is changed on the main queue.
final class VirtualOutputService: ObservableObject {
    static let shared = VirtualOutputService()
    private static let log = Logger(subsystem: "com.vorssaint.utils", category: "software-volume")
    @Published private(set) var isActive = false
    @Published private(set) var isStarting = false
    @Published private(set) var componentReady = false
    @Published private(set) var componentPresent = false
    @Published private(set) var componentNeedsUpdate = false
    @Published private(set) var isRemoving = false
    @Published private(set) var physicalOutputUID: String?
    @Published private(set) var requestedOutputUID: String?
    private let outputRequests = VirtualOutputSupport.OutputRequests()
    private var acceptsOutputSelections = false // Main thread, like the published state.
    @Published private(set) var error: String?
    var isInstalled: Bool { VirtualOutputHAL.componentDevice() != nil }
    private let queue = DispatchQueue(label: "com.vorssaint.utils.software-volume.lifecycle", qos: .userInitiated)
    private var bridge: VirtualOutputBridge?
    private var timer: DispatchSourceTimer?
    private var virtual: AudioObjectID?
    private var virtualUID = VirtualOutputSupport.deviceUID
    private var ownsVirtualOutput = false
    private var perceptualVolume = false // Applied driver mode, lifecycle queue only.
    private var volumeCurveVerified = false
    private var previousOutput: String?
    private var deactivationPending = false // Lifecycle queue; keep recovery state until both routes are safe.
    private var lastCycles: Int64 = 0
    private var lastProgress = ProcessInfo.processInfo.systemUptime
    private var suspended = false
    private var installerOpened = false
    private var updateOffered = false
    private var updateAlert: NonModalAlert?

    func sync(enabled: Bool) {
        let enabled = enabled && !isRemoving
        acceptsOutputSelections = enabled
        if !enabled {
            updateAlert?.dismiss(with: .alertSecondButtonReturn); updateAlert = nil
            installerOpened = false
            requestedOutputUID = nil; _ = outputRequests.next()
        }
        queue.async { [self] in
            if deactivationPending, !deactivate() { return }
            let device = VirtualOutputHAL.componentDevice()
            let present = VirtualOutputHAL.installedComponentExists()
            let needsUpdate = VirtualOutputSupport.needsComponentUpdate(installed: present,
                build: VirtualOutputHAL.installedComponentBuild, required: VirtualOutputHAL.requiredComponentBuild)
            DispatchQueue.main.async {
                if self.componentReady != (device != nil) { self.componentReady = device != nil }
                if self.componentPresent != present { self.componentPresent = present }
                if self.componentNeedsUpdate != needsUpdate { self.componentNeedsUpdate = needsUpdate }
                self.offerComponentUpdateIfNeeded(enabled: enabled && self.acceptsOutputSelections, needsUpdate: needsUpdate)
                if device != nil { self.installerOpened = false }
            }
            guard enabled else {
                suspended = false
                if bridge != nil || virtual != nil { deactivate() }
                return
            }
            guard let device else {
                if bridge != nil || virtual != nil { deactivate() }
                return
            }
            if let bridge {
                updateVolumeCurve()
                let current = VirtualOutputHAL.defaultUID()
                if current != virtualUID {
                    if let current, VirtualOutputHAL.restorableOutputs(systemSounds: false).contains(current) {
                        routeOutput(current)
                    } else {
                        deactivate(); suspended = false
                    }
                } else if !bridge.configurationIsCurrent() {
                    if VirtualOutputHAL.physicalDevices().contains(where: { $0.uid == bridge.physicalUID }) {
                        replaceBridge(physicalUID: bridge.physicalUID)
                    } else {
                        deactivate(); suspended = false
                        publish(error: .outputUnavailable)
                    }
                }
                return
            }
            let physicals = VirtualOutputHAL.physicalDevices()
            let current = VirtualOutputHAL.defaultUID()
            if let current, !VirtualOutputSupport.isSoftwareOutput(current) {
                if VirtualOutputHAL.hasHardwareVolume(current) { suspended = false; return }
                // A different virtual device belongs to another audio app.
                guard physicals.contains(where: { $0.uid == current }) else { return }
            }
            guard !suspended else { return }
            let saved = UserDefaults.standard.string(forKey: DefaultsKey.softwareVolumePhysicalOutputUID)
            guard let target = physicals.first(where: { $0.uid == current })?.uid
                    ?? physicals.first(where: { $0.uid == saved })?.uid
                    ?? physicals.first?.uid else {
                publish(error: .outputUnavailable); return
            }
            guard VirtualOutputSupport.usesVirtualOutput(enabled: enabled,
                hardwareVolume: VirtualOutputHAL.hasHardwareVolume(target)) else { return }
            virtual = device
            virtualUID = VirtualOutputHAL.uid(device) ?? VirtualOutputSupport.deviceUID
            previousOutput = VirtualOutputSupport.isSoftwareOutput(current) ? target : current
            replaceBridge(physicalUID: target)
        }
    }
    @discardableResult func selectOutput(_ uid: String) -> Bool {
        guard acceptsOutputSelections, !isRemoving, VirtualOutputHAL.componentDevice() != nil,
              VirtualOutputHAL.restorableOutputs(systemSounds: false).contains(uid) else { return false }
        let request = outputRequests.next()
        requestedOutputUID = uid
        queue.async { [self] in
            if outputRequests.isCurrent(request) { routeOutput(uid) }
            DispatchQueue.main.async {
                if self.outputRequests.isCurrent(request) { self.requestedOutputUID = nil }
            }
        }
        return true
    }
    private func routeOutput(_ uid: String) {
        guard VirtualOutputHAL.restorableOutputs(systemSounds: false).contains(uid) else {
            publish(error: .outputUnavailable); return
        }
        if deactivationPending {
            // A new choice can supply a now-available restoration target, but
            // must settle the earlier teardown before opening another bridge.
            previousOutput = uid
            guard deactivate() else { return }
        }
        let physical = VirtualOutputHAL.physicalDevices().contains(where: { $0.uid == uid })
        suspended = false
        let playback = VirtualOutputHAL.defaultUID()
        if bridge?.physicalUID == uid, playback == virtualUID { return }
        previousOutput = uid
        if !physical || VirtualOutputHAL.hasHardwareVolume(uid) {
            let effects = VirtualOutputHAL.defaultUID(kAudioHardwarePropertyDefaultSystemOutputDevice)
            let followsPlayback = effects == virtualUID ? ownsVirtualOutput : effects == playback
            guard deactivate() else { return }
            // An earlier queued choice may already have released the virtual
            // owner, so restoring on deactivation alone is insufficient.
            if VirtualOutputHAL.defaultUID() != uid, !VirtualOutputHAL.select(uid) {
                publish(error: .outputUnavailable); return
            }
            if let effects, followsPlayback, effects != uid,
               VirtualOutputHAL.defaultUID(kAudioHardwarePropertyDefaultSystemOutputDevice) == effects,
               VirtualOutputHAL.restorableOutputs(systemSounds: true).contains(uid) {
                _ = VirtualOutputHAL.select(uid, selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
            }
        } else {
            if virtual == nil {
                guard let device = VirtualOutputHAL.componentDevice() else { publish(error: .setupFailed); return }
                virtual = device
                virtualUID = VirtualOutputHAL.uid(device) ?? VirtualOutputSupport.deviceUID
            }
            replaceBridge(physicalUID: uid)
        }
    }
    func stop() {
        acceptsOutputSelections = false
        updateAlert?.dismiss(with: .alertSecondButtonReturn); updateAlert = nil
        installerOpened = false
        requestedOutputUID = nil; _ = outputRequests.next()
        queue.sync { _ = deactivate() }
    }
    /// Main queue; one offer per app launch, never for an unused optional package.
    private func offerComponentUpdateIfNeeded(enabled: Bool, needsUpdate: Bool) {
        guard VirtualOutputSupport.shouldOfferComponentUpdate(enabled: enabled, needsUpdate: needsUpdate,
            offered: updateOffered, installing: installerOpened, removing: isRemoving) else { return }
        updateOffered = true
        let strings = VirtualOutputStrings.localized(L10n.shared.language)
        let alert = NSAlert()
        alert.messageText = strings.updateTitle
        alert.informativeText = strings.updateBody
        alert.addButton(withTitle: strings.update)
        alert.addButton(withTitle: L10n.shared.s.uninstallerCancel)
        updateAlert = NonModalAlert.present(alert) { [weak self] response in
            guard let self else { return }
            self.updateAlert = nil
            guard self.acceptsOutputSelections,
                  UserDefaults.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled) else { return }
            if response == .alertFirstButtonReturn { self.installForFallback() }
        }
    }
    func installForFallback() {
        guard !isRemoving else { return }
        updateOffered = true
        guard openInstaller() else { installerOpened = false; return }
        installerOpened = !isInstalled
        // Store the user's desired state now, so Off remains authoritative.
        // A later HAL notification never changes this preference.
        UserDefaults.standard.set(true, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        AppVolumeMixer.shared.syncSoftwareOutputWithPreferences()
    }
    @discardableResult func openInstaller() -> Bool {
        // The offer may have stayed open while another installer completed.
        guard VirtualOutputSupport.shouldOpenBundledInstaller(
            installedBuild: VirtualOutputHAL.installedComponentBuild,
            bundledBuild: VirtualOutputHAL.requiredComponentBuild, ready: isInstalled) else { return true }
        guard let installer = Bundle.main.url(forResource: "VorssaintAudio", withExtension: "pkg") else {
            error = VirtualOutputStrings.localized(L10n.shared.language).message(.installerMissing)
            return false
        }
        return NSWorkspace.shared.open(installer)
    }
    /// Disable and restore playback before requesting root removal. Cancelling
    /// authorization restores the prior enabled state if the driver is intact.
    func removeComponent(completion: ((Bool) -> Void)? = nil) {
        guard !isRemoving else { completion?(false); return }
        requestedOutputUID = nil; _ = outputRequests.next()
        installerOpened = false
        guard let script = Bundle.main.url(forResource: "uninstall-software-volume-driver", withExtension: "sh") else {
            error = VirtualOutputStrings.localized(L10n.shared.language).message(.removalFailed)
            completion?(false)
            return
        }
        isRemoving = true
        let wasEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        let installedBuild = VirtualOutputHAL.installedComponentBuild
        acceptsOutputSelections = false
        UserDefaults.standard.set(false, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
        let command = "/bin/zsh '" + script.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        queue.async { [self] in
            guard deactivate() else {
                DispatchQueue.main.async {
                    self.isRemoving = false
                    self.acceptsOutputSelections = wasEnabled
                    UserDefaults.standard.set(wasEnabled, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
                    self.error = VirtualOutputStrings.localized(L10n.shared.language).message(.restoreFailed)
                    completion?(false)
                }
                return
            }
            DispatchQueue.main.async {
                AdminShell.run(command, prompt: VirtualOutputStrings.localized(L10n.shared.language).removeTitle) { success in
                    DispatchQueue.main.async {
                        self.isRemoving = false
                        self.componentReady = self.isInstalled
                        self.componentPresent = VirtualOutputHAL.installedComponentExists()
                        let removed = success && !self.componentPresent
                        self.error = removed ? nil : VirtualOutputStrings.localized(L10n.shared.language).message(.removalFailed)
                        if removed {
                            UserDefaults.standard.removeObject(forKey: DefaultsKey.mixerSoftwareVolumes)
                            UserDefaults.standard.removeObject(forKey: DefaultsKey.mixerSoftwareMutedDecibels)
                            UserDefaults.standard.removeObject(forKey: DefaultsKey.softwareVolumePhysicalOutputUID)
                        } else if wasEnabled, self.componentPresent, self.componentReady,
                                  let installedBuild, installedBuild == VirtualOutputHAL.installedComponentBuild {
                            // Cancellation and a failed, non-destructive uninstall
                            // must not silently change the user's working setup.
                            UserDefaults.standard.set(true, forKey: DefaultsKey.mixerSoftwareVolumeEnabled)
                            self.sync(enabled: true)
                        }
                        completion?(removed)
                    }
                }
            }
        }
    }
    private func publish(error issue: VirtualOutputSupport.Issue? = nil, refreshApps: Bool = true) {
        let active = bridge != nil, uid = bridge?.physicalUID
        let issue = deactivationPending ? .restoreFailed : issue
        DispatchQueue.main.async {
            self.isActive = active
            self.isStarting = false
            self.physicalOutputUID = uid
            self.error = issue.map { VirtualOutputStrings.localized(L10n.shared.language).message($0) }
            if refreshApps { AppVolumeMixer.shared.refreshApps() }
        }
    }

    // HAL can acknowledge a write before its new value is visible. Only the
    // serial lifecycle queue waits, never the audio callback. Do not retry
    // writes: a later user adjustment must not be overwritten.
    private func waitForControls(_ matches: () -> Bool) -> Bool {
        for attempt in 0...20 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.01) }
            if matches() { return true }
        }
        return false
    }

    private func verifyMasterControls(_ device: AudioObjectID, level: Double, muted: UInt32) throws {
        let expectedDB = MixerSoftwareVolumeSupport.decibels(for: level, perceptual: perceptualVolume)
        var scalar: Double?, decibels: Double?, mute: UInt32?, curve: Bool?
        let verified = waitForControls {
            // Require one complete matching pass. A scalar from the previous
            // curve can describe the same gain, or mask an incorrect gain.
            var value: UInt32 = 0
            mute = VirtualOutputHAL.read(device, kAudioDevicePropertyMute, into: &value,
                                         scope: kAudioObjectPropertyScopeOutput) ? value : nil
            scalar = VirtualOutputHAL.outputLevel(device)
            decibels = VirtualOutputHAL.outputDecibels(device)
            curve = VirtualOutputHAL.perceptualVolume(device)
            guard let scalar, let decibels else { return false }
            return mute == muted && curve == perceptualVolume
                && abs(scalar - level) < 0.0001 && abs(decibels - expectedDB) < 0.001
        }
        guard verified else {
            func display<T>(_ value: T?) -> String {
                value.map { String(describing: $0) } ?? "unavailable"
            }
            throw VirtualOutputBridge.Failure(
                "Native master controls did not settle (expected/actual): level \(level)/\(display(scalar)), "
                + "dB \(expectedDB)/\(display(decibels)), mute \(muted)/\(display(mute)), "
                + "perceptual \(perceptualVolume)/\(display(curve))")
        }
    }

    private func replaceBridge(physicalUID: String) {
        guard let virtual else { return }
        DispatchQueue.main.async { self.isStarting = true; self.error = nil }
        rememberLevel()
        timer?.cancel(); timer = nil
        // Keep the virtual default during a format change. It stays silent
        // until the replacement bridge is ready, avoiding a raw-volume spike.
        bridge?.stop(); bridge = nil
        let ownerStatus = VirtualOutputHAL.write(virtual, VirtualOutputSupport.ownerSelector, value: kCFBooleanTrue!)
        guard ownerStatus == noErr else {
            let message = VirtualOutputBridge.Failure("Could not claim output transport", status: ownerStatus).localizedDescription
            Self.log.error("\(message, privacy: .public)")
            deactivate(); suspended = true
            publish(error: ownerStatus == kAudioDevicePermissionsError ? .privacyUnverified : .inUse)
            return
        }
        ownsVirtualOutput = true
        do {
            try applyVolumeCurve()
            let levels = UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerSoftwareVolumes)
            var level = MixerSoftwareVolumeSupport.savedLevel(levels?[physicalUID], perceptual: perceptualVolume)
            let muted: UInt32 = level == 0 ? 1 : 0
            let mutedDecibels = UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerSoftwareMutedDecibels)
            if muted != 0, let decibels = mutedDecibels?[physicalUID] as? Double, (-64.0...0.0).contains(decibels) {
                level = MixerSoftwareVolumeSupport.level(forDecibels: decibels, perceptual: perceptualVolume)
            }
            // The virtual default may already carry playback from another
            // physical destination. Its pump must see the new controls before
            // the bridge constructor starts physical IO, including mute.
            guard VirtualOutputHAL.setOutputLevel(virtual, level: level) else {
                throw VirtualOutputBridge.Failure("Could not initialize native master volume")
            }
            let muteStatus = VirtualOutputHAL.write(virtual, kAudioDevicePropertyMute, value: muted, scope: kAudioObjectPropertyScopeOutput)
            guard muteStatus == noErr else {
                throw VirtualOutputBridge.Failure("Could not initialize native master mute", status: muteStatus)
            }
            try verifyMasterControls(virtual, level: level, muted: muted)
            let next = try VirtualOutputBridge(virtual: virtual, physicalUID: physicalUID)
            bridge = next
            let playback = VirtualOutputHAL.defaultUID()
            let effects = VirtualOutputHAL.defaultUID(kAudioHardwarePropertyDefaultSystemOutputDevice)
            if playback != virtualUID, !VirtualOutputHAL.select(virtualUID) {
                throw VirtualOutputBridge.Failure("Could not select the Vorssaint Audio system output")
            }
            // Follow playback only while alerts still use its previous destination.
            if let effects, effects == playback, effects != virtualUID,
               VirtualOutputHAL.defaultUID(kAudioHardwarePropertyDefaultSystemOutputDevice) == effects,
               !VirtualOutputHAL.select(virtualUID, selector: kAudioHardwarePropertyDefaultSystemOutputDevice) {
                throw VirtualOutputBridge.Failure("Could not route system sound effects")
            }
            deactivationPending = false
            UserDefaults.standard.set(physicalUID, forKey: DefaultsKey.softwareVolumePhysicalOutputUID)
            lastCycles = next.progress.cycles
            lastProgress = ProcessInfo.processInfo.systemUptime
            startHeartbeat()
            publish()
        } catch {
            let message = (error as? VirtualOutputBridge.Failure)?.errorDescription ?? "Unexpected output setup failure"
            Self.log.error("Software volume setup failed: \(message, privacy: .public)")
            deactivate(); suspended = true
            publish(error: (error as? VirtualOutputBridge.Failure)?.issue ?? .setupFailed)
        }
    }
    private func heartbeat() {
        if deactivationPending { deactivate(); return }
        guard let bridge, let virtual else { return }
        let now = ProcessInfo.processInfo.systemUptime, cycles = bridge.progress.cycles
        guard bridge.configurationIsCurrent() else {
            // The next sync either rebuilds for a changed format or restores
            // a remaining physical output after a disconnection.
            DispatchQueue.main.async { self.sync(enabled: self.acceptsOutputSelections) }
            return
        }
        rememberLevel()
        if cycles != lastCycles {
            lastCycles = cycles; lastProgress = now
            let ownerStatus = VirtualOutputHAL.write(virtual, VirtualOutputSupport.ownerSelector, value: kCFBooleanTrue!)
            guard ownerStatus == noErr else {
                let message = VirtualOutputBridge.Failure("Output owner renewal failed", status: ownerStatus).localizedDescription
                Self.log.error("\(message, privacy: .public)")
                deactivate(); suspended = true
                publish(error: .stopped)
                return
            }
        } else if now - lastProgress > 3 {
            Self.log.error("Output playback health stopped progressing for more than three seconds")
            deactivate(); suspended = true
            publish(error: .stopped)
        }
    }
    private func startHeartbeat() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.heartbeat() }
        self.timer = timer
        timer.resume()
    }
    private func rememberLevel() {
        guard ownsVirtualOutput, let virtual, let uid = bridge?.physicalUID,
              let decibels = VirtualOutputHAL.outputDecibels(virtual) else { return }
        var muted: UInt32 = 0
        guard VirtualOutputHAL.read(virtual, kAudioDevicePropertyMute, into: &muted,
                                    scope: kAudioObjectPropertyScopeOutput) else { return }
        var saved = UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerSoftwareVolumes) ?? [:]
        // Keep the original numeric, linear-dB storage coordinate. It is
        // independent of the selected UI curve and remains readable by older
        // builds, so rolling back cannot reinterpret a louder slider position.
        let stored = MixerSoftwareVolumeSupport.level(forDecibels: muted != 0 ? -64 : decibels)
        if (saved[uid] as? NSNumber)?.doubleValue != stored {
            saved[uid] = stored
            UserDefaults.standard.set(saved, forKey: DefaultsKey.mixerSoftwareVolumes)
        }
        // Older builds read zero as mute. Keep the gain for unmuting separately.
        var mutedDecibels = UserDefaults.standard.dictionary(forKey: DefaultsKey.mixerSoftwareMutedDecibels) ?? [:]
        if muted != 0 {
            guard (mutedDecibels[uid] as? Double) != decibels else { return }
            mutedDecibels[uid] = decibels
        } else {
            guard mutedDecibels.removeValue(forKey: uid) != nil else { return }
        }
        UserDefaults.standard.set(mutedDecibels, forKey: DefaultsKey.mixerSoftwareMutedDecibels)
    }
    private func updateVolumeCurve() {
        guard bridge != nil, ownsVirtualOutput else { return }
        if !volumeCurveVerified || perceptualVolume != UserDefaults.standard.bool(forKey: DefaultsKey.mixerPerceptualVolumeEnabled) {
            rememberLevel()
            do { try applyVolumeCurve(); publish() }
            catch {
                // The driver only re-labels unchanged gain. Losing attenuation
                // by restoring the raw physical path would be unsafe here.
                // refreshApps synchronizes this service again. Do not create
                // a self-triggering retry loop while the property is failing.
                publish(error: .curveFailed, refreshApps: false)
            }
        }
    }
    private func applyVolumeCurve() throws {
        guard let virtual, ownsVirtualOutput else {
            throw VirtualOutputBridge.Failure("Cannot configure an unowned volume control")
        }
        let requested = UserDefaults.standard.bool(forKey: DefaultsKey.mixerPerceptualVolumeEnabled)
        volumeCurveVerified = false
        guard VirtualOutputHAL.setPerceptualVolume(virtual, enabled: requested) else {
            throw VirtualOutputBridge.Failure("Could not set native volume curve")
        }
        guard waitForControls({ VirtualOutputHAL.perceptualVolume(virtual) == requested }) else {
            throw VirtualOutputBridge.Failure("Could not verify native volume curve (perceptual: \(requested))")
        }
        perceptualVolume = requested
        volumeCurveVerified = true
    }
    @discardableResult private func deactivate() -> Bool {
        rememberLevel()
        let physicals = VirtualOutputHAL.physicalDevices().map(\.uid)
        func restore(_ selector: AudioObjectPropertySelector, systemSounds: Bool) -> Bool {
            guard let current = VirtualOutputHAL.defaultUID(selector) else { return false }
            guard current == virtualUID else { return true } // Preserve external/manual choices.
            let available = VirtualOutputHAL.restorableOutputs(systemSounds: systemSounds)
            guard let target = VirtualOutputSupport.restoreUID(current: current, virtual: virtualUID,
                previous: previousOutput, available: available, fallback: physicals.filter(available.contains)),
                VirtualOutputHAL.select(target, selector: selector) else { return false }
            return VirtualOutputHAL.defaultUID(selector) == target
        }
        if ownsVirtualOutput {
            // Try both even if one fails; retain the bridge until neither default
            // needs it. A successful setter alone does not confirm HAL switched.
            let playback = restore(kAudioHardwarePropertyDefaultOutputDevice, systemSounds: false)
            let effects = restore(kAudioHardwarePropertyDefaultSystemOutputDevice, systemSounds: true)
            guard playback, effects,
                  let current = VirtualOutputHAL.defaultUID(), current != virtualUID,
                  let alerts = VirtualOutputHAL.defaultUID(kAudioHardwarePropertyDefaultSystemOutputDevice), alerts != virtualUID else {
                deactivationPending = true
                if let virtual {
                    _ = VirtualOutputHAL.write(virtual, VirtualOutputSupport.ownerSelector, value: kCFBooleanTrue!)
                }
                startHeartbeat()
                publish(error: .restoreFailed, refreshApps: false)
                return false
            }
        }
        deactivationPending = false
        timer?.cancel(); timer = nil
        bridge?.stop(); bridge = nil
        if ownsVirtualOutput, let virtual {
            _ = VirtualOutputHAL.write(virtual, VirtualOutputSupport.ownerSelector, value: kCFBooleanFalse!)
        }
        ownsVirtualOutput = false
        virtual = nil
        previousOutput = nil
        publish()
        return true
    }
}
