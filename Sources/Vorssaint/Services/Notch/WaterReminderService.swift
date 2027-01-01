// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Driven by the island's existing session lifecycle. No extra menu bar item,
/// activity monitor or polling loop. Only inspect the displays at a deadline.
final class WaterReminderService: ObservableObject {
    static let shared = WaterReminderService()
    @Published private(set) var schedule = WaterReminderSchedule()
    private var timer: Timer?
    private var audition: NSSound?
    private(set) lazy var tones = WaterReminderTone.available()

    private init() {}

    func listen(to tone: WaterReminderTone) {
        audition?.stop()
        if let name = tone.fileName, let url = Bundle.main.url(forResource: name, withExtension: nil) {
            audition = NSSound(contentsOf: url, byReference: true)
        } else if let name = tone.systemName {
            audition = NSSound(named: NSSound.Name(name))
        } else {
            audition = nil
            NSSound.beep()
        }
        audition?.play()
    }

    func syncWithPreferences() {
        guard WaterReminderSchedule.enabled() else { stop(); return }
        var next = schedule
        next.sync(minutes: WaterReminderSchedule.minutes(), now: Date())
        apply(next)
    }

    func suspend() {
        audition?.stop()
        audition = nil
        var next = schedule
        next.suspend()
        apply(next)
    }

    func stop() {
        guard timer != nil || audition != nil || schedule.snoozedUntil != nil else { return }
        audition?.stop()
        audition = nil
        apply(WaterReminderSchedule())
    }

    func snooze(hours: Int) {
        guard WaterReminderSchedule.enabled() else { return }
        var next = schedule
        next.snooze(hours: hours, now: Date())
        apply(next)
    }

    func resume() {
        guard WaterReminderSchedule.enabled(), schedule.due != nil else { return }
        var next = schedule
        next.resume(now: Date())
        apply(next)
    }

    private func apply(_ next: WaterReminderSchedule) {
        guard next != schedule || timer?.isValid == false else { return }
        timer?.invalidate()
        timer = nil
        schedule = next
        guard let due = next.due else { return }
        let alarm = Timer(fire: due, interval: 0, repeats: false) { [weak self] alarm in
            guard let self, alarm === self.timer else { return }
            self.fire()
        }
        alarm.tolerance = 5
        timer = alarm
        RunLoop.main.add(alarm, forMode: .common)
    }

    private func quiet(at now: Date) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: DefaultsKey.notchWaterQuietHours), WaterReminderSchedule.isQuietHour(at: now) { return true }
        if ScreenRecorderService.shared.isRecording { return true }
        if defaults.bool(forKey: DefaultsKey.notchWaterSkipMicrophone), MicMuteService.otherAppUsesMicrophone { return true }
        guard defaults.bool(forKey: DefaultsKey.notchWaterSkipFullscreen) else { return false }
        if !NotchAppFullscreen.coveredDisplays().isEmpty { return true }
        let topology = SpaceWindowBridge.topology()
        return NSScreen.screens.contains {
            topology?.isFullscreen(on: $0.notchDisplayID, separateSpaces: NSScreen.screensHaveSeparateSpaces) == true
        }
    }

    private func fire() {
        guard WaterReminderSchedule.enabled() else { stop(); return }
        var next = schedule
        timer?.invalidate()
        let now = Date()
        let deliver = next.consume(now: now, quiet: quiet(at: now))
        apply(next)
        if deliver { post() }
    }

    /// The same transient island presentation, without moving the deadline.
    func preview() {
        guard WaterReminderSchedule.enabled(), schedule.due != nil,
              !ScreenRecorderService.shared.isRecording else { return }
        post()
    }

    private func post() {
        let island = NotchService.shared
        // Never interrupt an open page or replace another alert. An absent
        // island also means no sound. There is no Notification Center fallback.
        guard island.showsSystemFeedback, !island.expanded, !island.peeking,
              island.notice == nil, island.captureControls == nil, !island.dragPlaceholder else { return }
        let message = WaterReminderStrings.localized(L10n.shared.language).message
        let capsule = island.geometry.floats
        guard island.show(NotchNotice(event: .water, title: capsule ? message : "",
                                      detail: capsule ? "" : message, symbol: "drop.fill")),
              UserDefaults.standard.bool(forKey: DefaultsKey.notchWaterSound) else { return }
        let name = UserDefaults.standard.string(forKey: DefaultsKey.notchWaterTone) ?? ""
        listen(to: WaterReminderTone.selected(name, among: tones))
    }
}
