// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// What one slide is changing, settled when it begins: a slide keeps to its
/// display even if the pointer's display changes meanwhile. Main thread only.
enum TrackpadEdgeTarget: Equatable {
    /// A display Vorssaint's own brightness controls look after.
    case managedDisplay(CGDirectDisplayID)
    /// One macOS dims itself, while those controls are off.
    case systemDisplay(CGDirectDisplayID)
    case volume
    case keyboardLight

    /// The target for a level and where it stands now; nil when this Mac has
    /// nothing to change.
    static func current(for level: TrackpadLevel) -> (target: TrackpadEdgeTarget, value: Double)? {
        switch level {
        case .nothing: return nil
        case .brightness: return display()
        case .volume:
            guard let value = AppVolumeMixer.shared.systemOutputVolume ?? AppVolumeMixer.systemOutputLevel()
            else { return nil }
            return (.volume, value)
        case .keyboardLight:
            BrightnessService.shared.refreshKeyboardLight()
            return BrightnessService.shared.keyboardLightLevel.map { (.keyboardLight, Double($0)) }
        }
    }

    /// The display under the pointer when it can be dimmed, then the main one,
    /// then any other.
    private static func display() -> (target: TrackpadEdgeTarget, value: Double)? {
        let service = BrightnessService.shared
        let managed = service.displays.filter {
            $0.isActive && $0.method != nil && !service.isDisplayPending($0.id)
        }
        let preferred = [pointerDisplay, CGMainDisplayID()].compactMap { $0 }
        if let display = preferred.lazy.compactMap({ id in managed.first { $0.id == id } }).first
            ?? managed.first {
            // macOS moves its own displays with the room's light, so ask it.
            let reading = display.method == .system ? systemLevel(of: display.id) : nil
            return (.managedDisplay(display.id), reading ?? display.brightness)
        }
        for id in preferred + onlineDisplays {
            if let value = systemLevel(of: id) { return (.systemDisplay(id), value) }
        }
        return nil
    }

    func apply(_ value: Double, display: TrackpadLevelDisplay) {
        let shows = display == .standard
        switch self {
        case .managedDisplay(let id):
            BrightnessService.shared.setBrightness(value, for: id, showOSD: shows, announces: shows)
        case .systemDisplay(let id):
            guard BrightnessBridge.setBrightness?(id, Float(value)) == 0 else { return }
            if shows { BrightnessOSD.show(displayID: id, level: value) }
        case .volume:
            Self.setVolume(value)
            if shows { Self.showVolume(value, muted: value == 0) }
        case .keyboardLight:
            BrightnessService.shared.setKeyboardLightLevel(Float(value))
            // The service itself reports to the island.
            if shows, !NotchSupport.routes(.keyboardLight), let screen = Self.pointerDisplay {
                BrightnessOSD.show(displayID: screen, level: value, kind: .keyboardLight)
            }
        }
    }

    static func toggleMute(display: TrackpadLevelDisplay) {
        let mixer = AppVolumeMixer.shared
        let muted = mixer.systemOutputMuted ?? AppVolumeMixer.systemOutputIsMuted()
        guard let muted else { NSSound.beep(); return }
        let level = mixer.systemOutputVolume ?? AppVolumeMixer.systemOutputLevel() ?? 0
        if mixer.systemOutputMuted != nil {
            mixer.requestOutputMuteToggle { if $0 == .fallback { AppVolumeMixer.setSystemOutputMuted(!muted) } }
        } else {
            AppVolumeMixer.setSystemOutputMuted(!muted)
        }
        if display != .off { showVolume(level, muted: !muted) }
    }

    /// The mixer already keeps only the newest of a burst. Without it, the
    /// same is done here, off the main thread: some outputs answer slowly.
    private static func setVolume(_ value: Double) {
        guard AppVolumeMixer.shared.systemOutputVolume == nil else {
            AppVolumeMixer.shared.requestOutputAdjustment(volume: value)
            return
        }
        let schedules = volumeLock.withLock { () -> Bool in
            defer { pendingVolume = value }
            return pendingVolume == nil
        }
        guard schedules else { return }
        volumeQueue.async {
            guard let newest = volumeLock.withLock({ () -> Double? in
                defer { pendingVolume = nil }
                return pendingVolume
            }) else { return }
            AppVolumeMixer.setSystemOutputVolume(newest)
        }
    }

    private static let volumeQueue = DispatchQueue(label: "Vorssaint.TrackpadEdges.volume", qos: .userInteractive)
    private static let volumeLock = NSLock()
    private static var pendingVolume: Double?

    private static func showVolume(_ value: Double, muted: Bool) {
        if NotchSupport.routes(.volume), NotchService.shared.showVolume(value, muted: muted) { return }
        guard let screen = pointerDisplay else { return }
        BrightnessOSD.show(displayID: screen, level: value, kind: muted ? .mutedVolume : .volume)
    }

    private static var pointerDisplay: CGDirectDisplayID? {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        return (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static var onlineDisplays: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func systemLevel(of id: CGDirectDisplayID) -> Double? {
        var value: Float = -1
        guard BrightnessBridge.getBrightness?(id, &value) == 0, value.isFinite, (0...1).contains(value)
        else { return nil }
        return Double(value)
    }
}
