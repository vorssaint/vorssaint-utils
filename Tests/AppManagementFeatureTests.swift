// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum AppManagementFeatureTests {
    static func run(_ suite: TestSuite) {
        let registeredDefaults = Defaults.registeredDefaults
        suite.expect(registeredDefaults[DefaultsKey.extraBrightnessEnabled] as? Bool == false,
               "extra brightness is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.extraBrightnessLevel] as? Int == 100,
               "extra brightness starts at full intensity once enabled")
        suite.expect(registeredDefaults[DefaultsKey.bluetoothSleepEnabled] as? Bool == false,
               "switching Bluetooth off on sleep is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.bluetoothSleepRestoreOnWake] as? Bool == true,
               "an enabled Bluetooth sleep feature puts Bluetooth back on wake")
        suite.expect(registeredDefaults[DefaultsKey.bluetoothSleepRestorePending] as? Bool == false,
               "no Bluetooth restore is owed before the first sleep")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.bluetoothSleepRestorePending),
               "a Bluetooth restore owed by one sleeping Mac never travels to another")
        suite.expect(registeredDefaults[DefaultsKey.musicBlockEnabled] as? Bool == false,
               "blocking the music app from launching is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.musicBlockReplacementPath] as? String == "",
               "the music replacement app starts unset")
        suite.expect(registeredDefaults[DefaultsKey.panelUtilityCleaner] as? Bool == true,
               "the cleaner row is visible in the panel utilities like its siblings")
        suite.expect(registeredDefaults[DefaultsKey.cleanerScheduleFrequency] as? String == "off",
               "automatic cleanup is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.cleanerScheduleHour] as? Int == 9
               && registeredDefaults[DefaultsKey.cleanerScheduleMinute] as? Int == 0
               && registeredDefaults[DefaultsKey.cleanerScheduleWeekday] as? Int == 2,
               "the schedule defaults to nine in the morning on Mondays")
        suite.expect(registeredDefaults[DefaultsKey.cleanerScheduleNotify] as? Bool == true,
               "the schedule reports its outcome unless the user opts out")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppDownloadsEnabled] as? Bool == false,
               "WhatsApp downloads stay hidden until the user turns them on")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppDownloadsAutomaticEnabled] as? Bool == false,
               "WhatsApp automatic cleanup is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppDownloadsCategories] as? String
               == "image,video,audio",
               "WhatsApp cleanup starts with conservative media categories")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppDownloadsRetentionDays] as? Int == 7,
               "WhatsApp downloads keep a seven day default window")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppDownloadsAccessConfirmed] as? Bool == false,
               "WhatsApp cleanup never probes Downloads in the background before explicit access")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppOrganizerEnabled] as? Bool == false,
               "the experimental WhatsApp organizer is opt-in")
        suite.expect(registeredDefaults[DefaultsKey.whatsAppOrganizerDelayMinutes] as? Int == 5
                && registeredDefaults[DefaultsKey.whatsAppOrganizerLayout] as? String == "flat"
                && registeredDefaults[DefaultsKey.whatsAppOrganizerDuplicateAction] as? String
                    == "trashNew",
               "the organizer starts with a five minute grace period and safe duplicate policy")
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        func scheduleDate(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            utcCalendar.date(from: DateComponents(year: 2026, month: 7, day: day,
                                                  hour: hour, minute: minute)) ?? Date()
        }
        suite.expect(CleanerSchedule.nextFireDate(after: scheduleDate(9, 8, 0), frequency: .daily,
                                            hour: 9, minute: 0, weekday: 2,
                                            calendar: utcCalendar) == scheduleDate(9, 9, 0),
               "a daily schedule still due today fires today")
        suite.expect(CleanerSchedule.nextFireDate(after: scheduleDate(9, 10, 0), frequency: .daily,
                                            hour: 9, minute: 0, weekday: 2,
                                            calendar: utcCalendar) == scheduleDate(10, 9, 0),
               "a daily schedule already past fires tomorrow")
        suite.expect(CleanerSchedule.nextFireDate(after: scheduleDate(9, 10, 0), frequency: .weekly,
                                            hour: 9, minute: 0, weekday: 2,
                                            calendar: utcCalendar) == scheduleDate(13, 9, 0),
               "a weekly Monday schedule queried on Thursday fires next Monday")
        suite.expect(CleanerSchedule.nextFireDate(after: scheduleDate(9, 10, 0), frequency: .off,
                                            hour: 9, minute: 0, weekday: 2,
                                            calendar: utcCalendar) == nil,
               "an off schedule never fires")
        suite.expect(CleanerSchedule.missedRun(now: scheduleDate(9, 10, 0),
                                         lastRun: scheduleDate(8, 9, 30),
                                         frequency: .daily, hour: 9, minute: 0, weekday: 2,
                                         calendar: utcCalendar),
               "a fire that passed while the Mac was off counts as missed")
        suite.expect(!CleanerSchedule.missedRun(now: scheduleDate(9, 10, 0),
                                          lastRun: scheduleDate(9, 9, 30),
                                          frequency: .daily, hour: 9, minute: 0, weekday: 2,
                                          calendar: utcCalendar),
               "a run that already happened today is not missed")
        suite.expect(!CleanerSchedule.missedRun(now: scheduleDate(9, 10, 0), lastRun: nil,
                                          frequency: .daily, hour: 9, minute: 0, weekday: 2,
                                          calendar: utcCalendar),
               "enabling the schedule never triggers a surprise first run")
        suite.expect(CleanerSchedule.hour24(hour12: 12, isPM: false) == 0
               && CleanerSchedule.hour24(hour12: 12, isPM: true) == 12
               && CleanerSchedule.hour24(hour12: 1, isPM: true) == 13
               && CleanerSchedule.hour24(hour12: 11, isPM: false) == 11,
               "twelve hour picks map to the right clock hours, midnight and noon included")
        suite.expect(CleanerSchedule.hour12Components(fromHour24: 0) == (12, false)
               && CleanerSchedule.hour12Components(fromHour24: 12) == (12, true)
               && CleanerSchedule.hour12Components(fromHour24: 18) == (6, true)
               && CleanerSchedule.hour12Components(fromHour24: 9) == (9, false),
               "clock hours split back into the twelve hour pickers")
        suite.expect((0...23).allSatisfy { hour in
                   let parts = CleanerSchedule.hour12Components(fromHour24: hour)
                   return CleanerSchedule.hour24(hour12: parts.hour12, isPM: parts.isPM) == hour
               },
               "every hour of the day round trips through the twelve hour pickers")

        // MARK: WhatsApp downloads

        let whatsAppEnabledSuite = "vorss.tests.whatsapp.enabled"
        if let migrationDefaults = UserDefaults(suiteName: whatsAppEnabledSuite) {
            migrationDefaults.removePersistentDomain(forName: whatsAppEnabledSuite)
            Defaults.migrateWhatsAppDownloadsEnabled(in: migrationDefaults)
            suite.expect(migrationDefaults.object(forKey: DefaultsKey.whatsAppDownloadsEnabled) == nil,
                   "an untouched setup keeps WhatsApp downloads off by leaving the new switch unset")
            migrationDefaults.set(true, forKey: DefaultsKey.whatsAppDownloadsAutomaticEnabled)
            Defaults.migrateWhatsAppDownloadsEnabled(in: migrationDefaults)
            suite.expect(migrationDefaults.bool(forKey: DefaultsKey.whatsAppDownloadsEnabled),
                   "an existing automatic WhatsApp cleanup keeps its Cleaner surface")
            migrationDefaults.removePersistentDomain(forName: whatsAppEnabledSuite)
            migrationDefaults.set(true, forKey: DefaultsKey.whatsAppOrganizerEnabled)
            Defaults.migrateWhatsAppDownloadsEnabled(in: migrationDefaults)
            suite.expect(migrationDefaults.bool(forKey: DefaultsKey.whatsAppDownloadsEnabled),
                   "an existing WhatsApp organizer keeps its Cleaner surface")
            migrationDefaults.removePersistentDomain(forName: whatsAppEnabledSuite)
            migrationDefaults.set(true, forKey: DefaultsKey.whatsAppDownloadsAccessConfirmed)
            Defaults.migrateWhatsAppDownloadsEnabled(in: migrationDefaults)
            suite.expect(migrationDefaults.object(forKey: DefaultsKey.whatsAppDownloadsEnabled) == nil,
                   "only opening Downloads does not keep the WhatsApp Cleaner surface")
            migrationDefaults.set(false, forKey: DefaultsKey.whatsAppDownloadsEnabled)
            Defaults.migrateWhatsAppDownloadsEnabled(in: migrationDefaults)
            suite.expect(!migrationDefaults.bool(forKey: DefaultsKey.whatsAppDownloadsEnabled),
                   "the WhatsApp downloads migration preserves a newer off choice")
            migrationDefaults.removePersistentDomain(forName: whatsAppEnabledSuite)
        } else {
            suite.expect(false, "WhatsApp downloads migration suite can be created")
        }
        suite.expect(WhatsAppDownloadSupport.isWhatsAppAgent("WhatsApp")
                && WhatsAppDownloadSupport.isWhatsAppAgent(" whatsapp ")
                && !WhatsAppDownloadSupport.isWhatsAppAgent("SomeBrowser")
                && !WhatsAppDownloadSupport.isWhatsAppAgent(nil),
               "only an explicit WhatsApp quarantine agent is trusted")
        suite.expect(WhatsAppDownloadSupport.category(contentTypeIdentifier: "public.jpeg",
                                                 extension: "jpeg") == .image
                && WhatsAppDownloadSupport.category(contentTypeIdentifier: "public.mpeg-4",
                                                     extension: "mp4") == .video
                && WhatsAppDownloadSupport.category(contentTypeIdentifier: "public.mp3",
                                                     extension: "mp3") == .audio
                && WhatsAppDownloadSupport.category(contentTypeIdentifier: "com.adobe.pdf",
                                                     extension: "pdf") == .document
                && WhatsAppDownloadSupport.category(contentTypeIdentifier: nil,
                                                     extension: "zip") == .archive,
               "WhatsApp files land in the expected user-facing buckets")
        suite.expect(WhatsAppDownloadSupport.isIncompleteFile(extension: "download")
                && WhatsAppDownloadSupport.isIncompleteFile(extension: "PART")
                && !WhatsAppDownloadSupport.isIncompleteFile(extension: "pdf"),
               "partial downloads can never become cleanup candidates")
        let whatsNow = scheduleDate(20, 12, 0)
        let whatsOld = scheduleDate(10, 12, 0)
        let whatsRecent = scheduleDate(19, 12, 0)
        suite.expect(WhatsAppDownloadSupport.isOldEnough(downloadedAt: whatsOld,
                                                   modifiedAt: whatsOld,
                                                   now: whatsNow, retentionDays: 7,
                                                   calendar: utcCalendar),
               "an untouched old WhatsApp download passes retention")
        suite.expect(!WhatsAppDownloadSupport.isOldEnough(downloadedAt: whatsOld,
                                                    modifiedAt: whatsRecent,
                                                    now: whatsNow, retentionDays: 7,
                                                    calendar: utcCalendar),
               "a recent edit postpones WhatsApp cleanup")
        suite.expect(!WhatsAppDownloadSupport.isEligibleForAutomaticCleanup(
                    category: .image, downloadedAt: whatsOld, modifiedAt: whatsOld,
                    now: whatsNow, retentionDays: 7, enabledCategories: [.image],
                    includeExisting: false, automaticStartDate: whatsRecent),
               "future-only automation leaves pre-existing downloads alone")
        suite.expect(WhatsAppDownloadSupport.isEligibleForAutomaticCleanup(
                    category: .image, downloadedAt: whatsOld, modifiedAt: whatsOld,
                    now: whatsNow, retentionDays: 7, enabledCategories: [.image],
                    includeExisting: true, automaticStartDate: whatsRecent),
               "explicitly including existing downloads admits old matches")
        let downloadsRoot = URL(fileURLWithPath: "/Users/test/Downloads")
        suite.expect(WhatsAppDownloadSupport.isDirectChild(
                    URL(fileURLWithPath: "/Users/test/Downloads/file.pdf"), of: downloadsRoot)
                && !WhatsAppDownloadSupport.isDirectChild(
                    URL(fileURLWithPath: "/Users/test/Downloads/folder/file.pdf"), of: downloadsRoot)
                && !WhatsAppDownloadSupport.isDirectChild(
                    URL(fileURLWithPath: "/Users/test/Documents/file.pdf"), of: downloadsRoot),
               "WhatsApp cleanup accepts only direct children of Downloads")
        let organizedFile = URL(fileURLWithPath: "/Users/test/Downloads/WhatsApp/2026/07/file.pdf")
        suite.expect(WhatsAppDownloadSupport.isDescendant(organizedFile, of: downloadsRoot)
                && !WhatsAppDownloadSupport.isDescendant(downloadsRoot, of: downloadsRoot)
                && !WhatsAppDownloadSupport.isDescendant(
                    URL(fileURLWithPath: "/Users/test/Download/file.pdf"), of: downloadsRoot),
               "organized cleanup accepts descendants without path-prefix confusion")
        let fourMinutesAgo = whatsNow.addingTimeInterval(-4 * 60)
        let sixMinutesAgo = whatsNow.addingTimeInterval(-6 * 60)
        suite.expect(!WhatsAppDownloadSupport.isStableForOrganization(
                    downloadedAt: sixMinutesAgo, modifiedAt: fourMinutesAgo,
                    now: whatsNow, delayMinutes: 5)
                && WhatsAppDownloadSupport.isStableForOrganization(
                    downloadedAt: sixMinutesAgo, modifiedAt: sixMinutesAgo,
                    now: whatsNow, delayMinutes: 5)
                && WhatsAppDownloadSupport.sanitizedOrganizerDelayMinutes(999) == 5,
               "organization waits for both download and modification activity to settle")
        let undoCreatedAt = whatsNow.addingTimeInterval(-6 * 86_400)
        suite.expect(WhatsAppDownloadSupport.organizerUndoIsValid(
                    createdAt: undoCreatedAt, now: whatsNow)
                && !WhatsAppDownloadSupport.organizerUndoIsValid(
                    createdAt: whatsNow.addingTimeInterval(-7 * 86_400), now: whatsNow)
                && !WhatsAppDownloadSupport.organizerUndoIsValid(
                    createdAt: whatsNow.addingTimeInterval(1), now: whatsNow),
               "organizer undo is executable only during its seven day window")
        suite.expect(WhatsAppDownloadSupport.organizerRelativeComponents(
                    layout: .flat, category: .image, date: whatsNow,
                    calendar: utcCalendar).isEmpty
                && WhatsAppDownloadSupport.organizerRelativeComponents(
                    layout: .category, category: .image, date: whatsNow,
                    calendar: utcCalendar) == ["Images"]
                && WhatsAppDownloadSupport.organizerRelativeComponents(
                    layout: .month, category: .image, date: whatsNow,
                    calendar: utcCalendar) == ["2026", "07"],
               "the organizer produces stable flat, type and month folder layouts")
        let volumeA = NSData(bytes: [0x67, 0x45, 0x64, 0x00] as [UInt8], length: 4)
        let volumeB = NSData(bytes: [0x69, 0x98, 0x66, 0x00] as [UInt8], length: 4)
        suite.expect(WhatsAppDownloadSupport.isSameVolume(
                    source: volumeA,
                    destination: NSData(bytes: [0x67, 0x45, 0x64, 0x00] as [UInt8], length: 4)),
               "two equal volume identifiers are one volume even as separate objects")
        suite.expect(!WhatsAppDownloadSupport.isSameVolume(source: volumeA, destination: volumeB),
               "two different volume identifiers never skip the destination check")
        suite.expect(!WhatsAppDownloadSupport.isSameVolume(source: NSNumber(value: 1),
                                                     destination: NSString(string: "1")),
               "unequal identities that print the same string still take the verified path")
        suite.expect(!WhatsAppDownloadSupport.isSameVolume(source: volumeA, destination: nil)
                && !WhatsAppDownloadSupport.isSameVolume(source: nil, destination: volumeB)
                && !WhatsAppDownloadSupport.isSameVolume(source: nil, destination: nil),
               "an unknown volume identity keeps the verified copy rather than an unchecked rename")
        suite.expect(WhatsAppDownloadSupport.nextAutomaticCheck(
                    after: scheduleDate(20, 8, 0), calendar: utcCalendar) == scheduleDate(20, 9, 0)
                && WhatsAppDownloadSupport.nextAutomaticCheck(
                    after: scheduleDate(20, 10, 0), calendar: utcCalendar) == scheduleDate(21, 9, 0),
               "the hidden daily WhatsApp check targets nine in the morning")
        suite.expect(WhatsAppDownloadSupport.missedAutomaticCheck(
                    now: scheduleDate(20, 12, 0), lastRun: scheduleDate(19, 9, 0),
                    calendar: utcCalendar)
                && !WhatsAppDownloadSupport.missedAutomaticCheck(
                    now: scheduleDate(20, 8, 0), lastRun: scheduleDate(19, 9, 0),
                    calendar: utcCalendar)
                && !WhatsAppDownloadSupport.missedAutomaticCheck(
                    now: scheduleDate(20, 12, 0), lastRun: nil, calendar: utcCalendar),
               "missed WhatsApp checks recover after nine without a first-enable surprise")
        let panel500 = ExtraBrightnessSupport.panelReference(model: "MacBookPro18,1")
        let panel600 = ExtraBrightnessSupport.panelReference(model: "Mac16,7")
        func captureWindow(_ owner: String, _ layer: Int) -> Bool {
            ExtraBrightnessSupport.isNativeCaptureWindow(owner, layer)
        }
        suite.expect(captureWindow("screencapture", 1498)
                && captureWindow("screencaptureui", 1498)
                && !captureWindow("Screenshot", 1498)
                && !captureWindow("Vorssaint", 1498),
               "capture window candidates belong to a native capture process")
        suite.expect(!captureWindow("screencapture", 0)
                && !captureWindow("screencaptureui", 25)
                && !captureWindow("Screenshot", 1499),
               "ordinary capture windows are outside the picker layer")
        suite.expect(panel500.referenceEDR == 3.2 && panel500.bonus == 0.58,
               "the 2021/2023 500 nit panels take the stronger curve")
        suite.expect(panel600.referenceEDR == 2.66 && panel600.bonus == 0.48,
               "600 nit panels from M3 onwards take the gentler curve")
        suite.expect(ExtraBrightnessSupport.panelReference(model: "Mac99,9").bonus == 0.48
               && ExtraBrightnessSupport.panelReference(model: nil).bonus == 0.48,
               "unknown and future models fall back to the conservative curve")
        suite.expect(ExtraBrightnessSupport.boostFactor(level: 0, maxEDR: 2.66, reference: panel600) == 1.0,
               "zero level applies no brightness boost")
        suite.expect(abs(ExtraBrightnessSupport.boostFactor(level: 1, maxEDR: 2.66, reference: panel600) - 1.48) < 0.0001,
               "full level on a 600 nit panel tops out at the sustainable 1.48x")
        suite.expect(abs(ExtraBrightnessSupport.boostFactor(level: 1, maxEDR: 16.0, reference: panel600) - 1.48) < 0.0001,
               "huge reported headroom never pushes past what the panel sustains")
        suite.expect(abs(ExtraBrightnessSupport.boostFactor(level: 1, maxEDR: 3.2, reference: panel500) - 1.58) < 0.0001,
               "full level on a 500 nit panel tops out at 1.58x")
        suite.expect(abs(ExtraBrightnessSupport.boostFactor(level: 1, maxEDR: 1.33, reference: panel600) - 1.24) < 0.0001,
               "a partial headroom grant scales the boost down proportionally")
        suite.expect(abs(ExtraBrightnessSupport.boostFactor(level: 0.5, maxEDR: 2.66, reference: panel600) - 1.24) < 0.0001,
               "half level applies half the panel bonus")
        suite.expect(ExtraBrightnessSupport.renderFactor(level: 1, currentEDR: 1.0, potentialEDR: 16.0,
                                                   reference: panel600)
               == ExtraBrightnessSupport.engagementFactor,
               "before the panel engages, the overlay shows only the small engagement boost")
        suite.expect(abs(ExtraBrightnessSupport.renderFactor(level: 0.1, currentEDR: 1.0, potentialEDR: 16.0,
                                                       reference: panel600) - 1.048) < 0.0001,
               "the engagement nudge never exceeds the level's own target")
        suite.expect(abs(ExtraBrightnessSupport.renderFactor(level: 1, currentEDR: 2.66, potentialEDR: 16.0,
                                                       reference: panel600) - 1.48) < 0.0001,
               "with the reference headroom engaged the full level renders the full bonus")
        suite.expect(ExtraBrightnessSupport.renderFactor(level: 0, currentEDR: 2.66, potentialEDR: 16.0,
                                                   reference: panel600) == 1.0,
               "zero level renders no boost even with headroom engaged")
        suite.expect(abs(ExtraBrightnessSupport.renderFactor(level: 1, currentEDR: 1.2, potentialEDR: 16.0,
                                                       reference: panel600) - 1.2) < 0.0001,
               "the rendered factor never exceeds the headroom macOS is granting right now")
        suite.expect(ExtraBrightnessSupport.renderFactor(level: 1, currentEDR: 1.0, potentialEDR: 1.0,
                                                   reference: panel600) == 1.0,
               "a mode without any potential headroom gets no boost attempt at all")
        for model in ["MacBookPro18,1", "MacBookPro18,4", "Mac14,5", "Mac14,10",
                      "Mac15,3", "Mac15,11", "Mac16,1", "Mac16,7", "Mac17,2", "Mac17,9"] {
            suite.expect(ExtraBrightnessSupport.isSupportedPanel(model: model,
                                                           localizedName: "Built-in Retina Display",
                                                           potentialEDR: 2.0),
                   "\(model) is a MacBook Pro with an XDR panel, whatever the screen reports")
        }
        for model in ["Mac16,12", "Mac16,13", "Mac15,12", "Mac14,2", "Mac14,7",
                      "Mac17,3", "MacBookPro17,1", "Mac16,2"] {
            suite.expect(!ExtraBrightnessSupport.isSupportedPanel(model: model,
                                                            localizedName: "Built-in Retina Display",
                                                            potentialEDR: 2.0),
                   "\(model) has no XDR panel and its fake 2x headroom does not qualify")
        }
        suite.expect(ExtraBrightnessSupport.isSupportedPanel(model: "Mac99,1",
                                                       localizedName: "Built-in Display",
                                                       potentialEDR: 16.0),
               "future XDR MacBooks qualify by real headroom without a model list update")
        suite.expect(!ExtraBrightnessSupport.isSupportedPanel(model: nil,
                                                        localizedName: "Built-in Retina Display",
                                                        potentialEDR: 1.0),
               "unknown model without headroom or an XDR name stays unsupported")
        suite.expect(ExtraBrightnessSupport.isSupportedPanel(model: nil,
                                                       localizedName: "Liquid Retina XDR Display",
                                                       potentialEDR: 1.0),
               "an explicit XDR product name is accepted even without other signals")
        suite.expect(ExtraBrightnessSupport.isXDRPanelName("Built-in Liquid Retina XDR Display")
               && ExtraBrightnessSupport.isXDRPanelName("Liquid Retina XDR"),
               "the XDR token is recognized wherever a product name exposes it")
        suite.expect(!ExtraBrightnessSupport.isXDRPanelName("Built-in Liquid Retina Display")
               && !ExtraBrightnessSupport.isXDRPanelName("Built-in Retina Display"),
               "generic built-in panel names do not qualify by name")
        suite.expect(abs(ExtraBrightnessSupport.rampedFactor(previous: 1.0, target: 1.48) - 1.03) < 0.0001,
               "the factor climbs one small step per tick")
        suite.expect(ExtraBrightnessSupport.rampedFactor(previous: 1.46, target: 1.48) == 1.48,
               "the last upward step lands exactly on the target")
        suite.expect(abs(ExtraBrightnessSupport.rampedFactor(previous: 1.48, target: 1.10) - 1.385) < 0.0001,
               "downward moves take a share of the gap, never the whole drop at once")
        suite.expect(ExtraBrightnessSupport.rampedFactor(previous: 1.105, target: 1.10) == 1.10,
               "tiny downward gaps snap to the target instead of hovering")
        suite.expect(ExtraBrightnessSupport.rampedFactor(previous: 1.48, target: 1.48) == 1.48,
               "a settled factor stays put")
        suite.expect(ExtraBrightnessSupport.gracedTarget(instantaneous: 1.10, previous: 1.48,
                                                   engaged: false, disengagedTicks: 1) == 1.48
               && ExtraBrightnessSupport.gracedTarget(instantaneous: 1.10, previous: 1.48,
                                                      engaged: false,
                                                      disengagedTicks: ExtraBrightnessSupport.dropoutGraceTicks) == 1.48,
               "a grant that just vanished keeps the previous factor through the grace window")
        suite.expect(ExtraBrightnessSupport.gracedTarget(instantaneous: 1.10, previous: 1.48,
                                                   engaged: false,
                                                   disengagedTicks: ExtraBrightnessSupport.dropoutGraceTicks + 1) == 1.10,
               "a dropout that outlives the grace window is believed")
        suite.expect(ExtraBrightnessSupport.gracedTarget(instantaneous: 1.40, previous: 1.48,
                                                   engaged: true, disengagedTicks: 0) == 1.40,
               "an engaged reading is always taken at face value")
        suite.expect(ExtraBrightnessSupport.gracedTarget(instantaneous: 1.10, previous: 1.0,
                                                   engaged: false, disengagedTicks: 1) == 1.10,
               "grace never lifts a factor that had no boost to protect")
        suite.expect(ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: true, inOwnSpace: false, overlayOnActiveSpace: true, triggerOnActiveSpace: true),
               "fullscreen handoff keeps the live overlay pair when both windows followed")
        suite.expect(!ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: false, inOwnSpace: false, overlayOnActiveSpace: true, triggerOnActiveSpace: true)
               && !ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: true, inOwnSpace: false, overlayOnActiveSpace: false, triggerOnActiveSpace: true)
               && !ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: true, inOwnSpace: false, overlayOnActiveSpace: true, triggerOnActiveSpace: false),
               "display changes and incomplete Space handoffs still rebuild the overlay pair")
        // AppKit never reports windows of the overlay's own Space as on the
        // active Space; rebuilding on that blinked the boost on every switch.
        suite.expect(ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: true, inOwnSpace: true, overlayOnActiveSpace: false, triggerOnActiveSpace: false),
               "the overlay's own Space keeps the live windows across desktop switches")
        suite.expect(!ExtraBrightnessSupport.canReuseSpaceWindows(
                   sameDisplay: false, inOwnSpace: true, overlayOnActiveSpace: false, triggerOnActiveSpace: false),
               "a different display still rebuilds the overlay in its own Space")
        for ebScreen in [CGRect(x: 0, y: 0, width: 1512, height: 982),
                         CGRect(x: 0, y: 0, width: 1728, height: 1117),
                         CGRect(x: -1800, y: 140, width: 1800, height: 1169)] {
            let ebFrames = ExtraBrightnessSupport.overlayFrames(for: ebScreen)
            let ebArea = ebFrames.reduce(CGFloat(0)) { $0 + $1.width * $1.height }
            let ebOverlap = ebFrames.indices.contains { first in
                ebFrames.indices.contains { second in
                    first < second && !ebFrames[first].intersection(ebFrames[second]).isEmpty
                }
            }
            suite.expect(ebFrames.reduce(CGRect.null) { $0.union($1) } == ebScreen
                   && ebArea == ebScreen.width * ebScreen.height && !ebOverlap
                   && ebFrames.allSatisfy { $0 == $0.integral },
                   "the extra brightness overlay windows tile \(ebScreen) on whole points")
            // AppKit reports a window above the main menu whose frame contains
            // the screen's safe area (the screen below the camera housing) as a
            // full screen window. A generous 64 pt housing covers every notch.
            let ebSafeArea = CGRect(x: ebScreen.minX, y: ebScreen.minY,
                                    width: ebScreen.width, height: ebScreen.height - 64)
            suite.expect(!ebFrames.contains { $0.contains(ebSafeArea) },
                   "no extra brightness overlay window reads as a full screen window on \(ebScreen)")
        }
        var ebFactor = 1.48
        var ebLow = 0
        for ebEngaged in [true, false, false, false, true, true] {
            ebLow = ebEngaged ? 0 : ebLow + 1
            let ebTarget = ExtraBrightnessSupport.gracedTarget(instantaneous: ebEngaged ? 1.48 : 1.10,
                                                               previous: ebFactor,
                                                               engaged: ebEngaged, disengagedTicks: ebLow)
            ebFactor = ExtraBrightnessSupport.rampedFactor(previous: ebFactor, target: ebTarget)
            suite.expect(ebFactor == 1.48,
                   "a fullscreen transition blackout leaves the boost visually untouched")
        }
        var ebDrop = 1.48
        var ebDropLow = 0
        var ebBiggestStep = 0.0
        for _ in 0..<12 {
            ebDropLow += 1
            let ebTarget = ExtraBrightnessSupport.gracedTarget(instantaneous: 1.10, previous: ebDrop,
                                                               engaged: false, disengagedTicks: ebDropLow)
            let ebNext = ExtraBrightnessSupport.rampedFactor(previous: ebDrop, target: ebTarget)
            ebBiggestStep = max(ebBiggestStep, ebDrop - ebNext)
            ebDrop = ebNext
        }
        suite.expect(ebDrop >= 1.10 && ebDrop < 1.13 && ebBiggestStep < 0.0951,
               "a real revocation ramps the boost down over seconds without one visible slam")
        var ebWobble = 1.48
        var ebWobbleStep = 0.0
        for tick in 0..<20 {
            let ebNext = ExtraBrightnessSupport.rampedFactor(previous: ebWobble,
                                                             target: tick % 4 < 2 ? 1.48 : 1.40)
            ebWobbleStep = max(ebWobbleStep, abs(ebNext - ebWobble))
            ebWobble = ebNext
            suite.expect(ebWobble >= 1.40 && ebWobble <= 1.48,
                   "a wobbling grant keeps the factor inside the grant's own range")
        }
        suite.expect(ebWobbleStep < 0.0301,
               "a wobbling grant moves the factor in imperceptible steps, not flashes")
        var ebGlide = 1.0
        for _ in 0..<16 { ebGlide = ExtraBrightnessSupport.rampedFactor(previous: ebGlide, target: 1.48) }
        suite.expect(ebGlide == 1.48,
               "switching the boost on glides to full strength within about four seconds")
        suite.expect(CleanerSupport.isProtectedBundleID("com.apple.Music")
               && CleanerSupport.isProtectedBundleID("com.apple")
               && CleanerSupport.isProtectedBundleID("group.com.apple.notes")
               && CleanerSupport.isProtectedBundleID("com.vorssaint.utils"),
               "system domains and this app can never be junk owners")
        suite.expect(!CleanerSupport.isProtectedBundleID("com.vendor.editor"),
               "third party identifiers are eligible for the leftover check")
        suite.expect(UninstallerSupport.verifiedBundleID("com.vendor.editor") == "com.vendor.editor"
               && UninstallerSupport.verifiedBundleID("com.vendor.editor.helper") == "com.vendor.editor.helper"
               && UninstallerSupport.verifiedBundleID("test.editor") == "test.editor"
               && UninstallerSupport.verifiedBundleID("editor.test") == "editor.test",
               "the uninstaller accepts exact third party bundle identifiers, two-component IDs, and embedded helpers")
        suite.expect(UninstallerSupport.verifiedBundleID(nil) == nil
               && UninstallerSupport.verifiedBundleID("") == nil
               && UninstallerSupport.verifiedBundleID("plain-name") == nil
               && UninstallerSupport.verifiedBundleID("com.vendor../escape") == nil
               && UninstallerSupport.verifiedBundleID("com.vorssaint.utils") == nil
               && UninstallerSupport.verifiedBundleID("com.apple.system") == nil,
               "malformed, protected and current app identifiers never enter uninstall paths")
        let selectionFixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-uninstaller-selection-\(UUID().uuidString)",
                                    isDirectory: true)
        try? FileManager.default.createDirectory(at: selectionFixture, withIntermediateDirectories: true)
        func selectionBundle(_ name: String, bundleID: String) -> URL {
            let app = selectionFixture.appendingPathComponent(name, isDirectory: true)
            let info = app.appendingPathComponent("Contents/Info.plist")
            try? FileManager.default.createDirectory(at: info.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": bundleID]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist,
                                                               format: .xml, options: 0) {
                try? data.write(to: info)
            }
            return app
        }
        let editorApp = selectionBundle("Editor.app", bundleID: "com.vendor.editor")
        suite.expect(UninstallerSupport.selection(for: URL(string: "https://example.com/App.app")!) == nil,
               "a web address is refused before loading an app bundle")
        let editorSelection = UninstallerSupport.selection(for: editorApp)
        suite.expect(editorSelection?.bundleID == "com.vendor.editor"
               && editorSelection?.url == editorApp.standardizedFileURL,
               "a complete third party app bundle is accepted with its standardized path")
        let appleEditorApp = selectionBundle("AppleEditor.app", bundleID: "com.apple.editor")
        suite.expect(UninstallerSupport.selection(for: appleEditorApp) == nil,
               "an Apple bundle identifier is refused before it can claim uninstall paths")
        let aliasApp = selectionFixture.appendingPathComponent("Alias.app")
        try? FileManager.default.createSymbolicLink(at: aliasApp, withDestinationURL: editorApp)
        suite.expect(UninstallerSupport.selection(for: aliasApp) == nil,
               "an app symlink is refused instead of selecting its destination")
        let bareApp = selectionFixture.appendingPathComponent("Bare.app", isDirectory: true)
        try? FileManager.default.createDirectory(at: bareApp, withIntermediateDirectories: true)
        suite.expect(UninstallerSupport.selection(for: bareApp) == nil,
               "a bundle without Info.plist is refused before a scan starts")
        func writeInfo(_ bundleID: String, to info: URL) {
            try? FileManager.default.createDirectory(at: info.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": bundleID], format: .xml, options: 0) {
                try? data.write(to: info)
            }
        }
        // A bundle with its Info.plist at the top and nothing else is an
        // iPhone app's own bundle out of its wrapper, not a Mac app.
        let flatApp = selectionFixture.appendingPathComponent("Flat.app", isDirectory: true)
        writeInfo("com.vendor.flat", to: flatApp.appendingPathComponent("Info.plist"))
        suite.expect(Bundle(url: flatApp)?.bundleIdentifier == "com.vendor.flat"
               && UninstallerSupport.selection(for: flatApp) == nil,
               "a bare iPhone-style bundle with no Contents/Info.plist is refused")
        // Bundle(url:) caches by path for the whole process, so a different
        // app that later sits at a path already read (a Trash name reused
        // after Empty Trash) must still be read from disk.
        let reusedApp = selectionFixture.appendingPathComponent("Reused.app", isDirectory: true)
        writeInfo("com.vendor.first", to: reusedApp.appendingPathComponent("Contents/Info.plist"))
        let firstReused = UninstallerSupport.selection(for: reusedApp)?.bundleID
        _ = Bundle(url: reusedApp)?.bundleIdentifier
        try? FileManager.default.removeItem(at: reusedApp)
        writeInfo("com.vendor.second", to: reusedApp.appendingPathComponent("Contents/Info.plist"))
        suite.expect(firstReused == "com.vendor.first"
               && UninstallerSupport.selection(for: reusedApp)?.bundleID == "com.vendor.second"
               && UninstallerSupport.bundleIdentifier(of: reusedApp) == "com.vendor.second",
               "a different app at a path already read is selected by its own bundle ID")
        let reviewed = UninstallerSupport.selection(for: reusedApp)
        suite.expect(reviewed?.isCurrent == true, "the current selection matches its app on disk")
        let reusedInfo = reusedApp.appendingPathComponent("Contents/Info.plist")
        try? Data(contentsOf: reusedInfo).write(to: reusedInfo, options: .atomic)
        suite.expect(reviewed?.isCurrent == false,
               "replacing the Info.plist invalidates the earlier selection")
        // An iPhone or iPad app installed on a Mac with Apple silicon (#1582):
        // the App Store keeps the real bundle in Wrapper with its Info.plist at
        // the top, and Bundle reads it through the WrappedBundle link.
        func wrapper(_ name: String, link: String, bundleID: String, bundle: String? = nil) -> URL {
            let app = selectionFixture.appendingPathComponent(name + ".app", isDirectory: true)
            writeInfo(bundleID, to: app.appendingPathComponent((bundle ?? "Wrapper/\(name).app") + "/Info.plist"))
            try? FileManager.default.createSymbolicLink(
                atPath: app.appendingPathComponent("WrappedBundle").path, withDestinationPath: link)
            return app
        }
        let mimoApp = wrapper("Mimo", link: "Wrapper/Mimo.app", bundleID: "com.vendor.mimo")
        let mimoInfo = mimoApp.appendingPathComponent("Wrapper/Mimo.app/Info.plist")
        let mimoSelection = UninstallerSupport.selection(for: mimoApp)
        suite.expect(Bundle(url: mimoApp)?.bundleIdentifier == "com.vendor.mimo"
               && mimoSelection?.bundleID == "com.vendor.mimo"
               && mimoSelection?.url == mimoApp.standardizedFileURL
               && mimoSelection?.infoIdentity == UninstallerSupport.fileIdentity(at: mimoInfo),
               "an iPhone or iPad app's wrapper is accepted and keeps its inner Info.plist as proof")
        // The scan and the removal trust a selection again only while the
        // wrapper and its inner Info.plist are the files it verified.
        func stillSelected(_ app: URL, _ selection: UninstallerSupport.Selection?) -> Bool {
            UninstallerSupport.applicationIdentityMatches(app, appIdentity: selection?.identity,
                                                          infoIdentity: selection?.infoIdentity)
        }
        suite.expect(stillSelected(mimoApp, mimoSelection),
               "a selected iPhone or iPad app still matches its selection when the scan ends")
        let swappedApp = wrapper("Swapped", link: "Wrapper/Swapped.app", bundleID: "com.vendor.swapped")
        let swappedInfo = swappedApp.appendingPathComponent("Wrapper/Swapped.app/Info.plist")
        let swappedSelection = UninstallerSupport.selection(for: swappedApp)
        // An atomic write puts the same contents in a new file.
        try? Data(contentsOf: swappedInfo).write(to: swappedInfo, options: .atomic)
        suite.expect(swappedSelection != nil && !stillSelected(swappedApp, swappedSelection),
               "a wrapper whose inner Info.plist was replaced no longer matches its selection")
        let resealedSelection = UninstallerSupport.selection(for: swappedApp)
        // A new wrapper folder takes over the same inner bundle, so only the
        // wrapper itself changes. The old folder stays aside so the new one
        // cannot reuse its inode.
        let oldSwappedApp = selectionFixture.appendingPathComponent("Swapped Old.app", isDirectory: true)
        try? FileManager.default.moveItem(at: swappedApp, to: oldSwappedApp)
        try? FileManager.default.createDirectory(at: swappedApp, withIntermediateDirectories: true)
        for item in ["Wrapper", "WrappedBundle"] {
            try? FileManager.default.moveItem(at: oldSwappedApp.appendingPathComponent(item),
                                              to: swappedApp.appendingPathComponent(item))
        }
        suite.expect(resealedSelection != nil
               && UninstallerSupport.selection(for: swappedApp)?.infoIdentity == resealedSelection?.infoIdentity
               && !stillSelected(swappedApp, resealedSelection),
               "a wrapper replaced by another copy no longer matches its selection")
        // Bundle prefers the wrapped bundle over a Contents folder, so the
        // proof has to be the Info.plist the verified identifier came from.
        let mixedApp = wrapper("Mixed", link: "Wrapper/Mixed.app", bundleID: "com.vendor.mixed")
        writeInfo("com.vendor.contents", to: mixedApp.appendingPathComponent("Contents/Info.plist"))
        suite.expect(Bundle(url: mixedApp)?.bundleIdentifier == "com.vendor.mixed"
               && UninstallerSupport.infoPlistURL(in: mixedApp).path
                   == mixedApp.appendingPathComponent("Wrapper/Mixed.app/Info.plist").path,
               "a wrapper with a Contents folder too is proved by the bundle Bundle reads")
        // Bundle follows only a relative link, with no trailing slash, to a
        // lowercase .app inside Wrapper. Each other link must read as no
        // wrapper too.
        // Appended to the wrapper, "/Wrapper/Rooted.app" lands inside Wrapper,
        // so only the leading slash turns that one down.
        let refusedLinks = [
            ("leaves the Wrapper folder",
             wrapper("Escaping", link: "../Editor.app", bundleID: "com.vendor.escaping")),
            ("is absolute",
             wrapper("Absolute", link: selectionFixture
                 .appendingPathComponent("Absolute.app/Wrapper/Absolute.app").path,
                 bundleID: "com.vendor.absolute")),
            ("starts with a slash",
             wrapper("Rooted", link: "/Wrapper/Rooted.app", bundleID: "com.vendor.rooted")),
            ("ends in a slash",
             wrapper("Slashed", link: "Wrapper/Slashed.app/", bundleID: "com.vendor.slashed")),
            ("names no .app",
             wrapper("Plain", link: "Wrapper/Plain", bundleID: "com.vendor.plain", bundle: "Wrapper/Plain")),
            ("names an uppercase .APP",
             wrapper("Upper", link: "Wrapper/Upper.APP", bundleID: "com.vendor.upper", bundle: "Wrapper/Upper.APP")),
            ("points to another folder",
             wrapper("Elsewhere", link: "Other/Elsewhere.app", bundleID: "com.vendor.elsewhere",
                     bundle: "Other/Elsewhere.app")),
        ]
        for (rule, app) in refusedLinks {
            suite.expect(Bundle(url: app)?.bundleIdentifier == nil
                   && UninstallerSupport.wrappedBundleURL(in: app) == nil
                   && UninstallerSupport.selection(for: app) == nil,
                   "a WrappedBundle link that \(rule) is no wrapper, as Bundle reads it")
        }
        // A tool or helper inside another app's bundle belongs to that app:
        // removing it alone would break the app it ships in.
        let hostedApp = selectionBundle("Host.app/Contents/Applications/Tool.app", bundleID: "com.vendor.host.tool")
        suite.expect(Bundle(url: hostedApp)?.bundleIdentifier == "com.vendor.host.tool"
               && UninstallerSupport.selection(for: hostedApp) == nil,
               "an app inside another app's bundle is refused")
        // Every refusal names its rule, so the drop zone can say it (#1582).
        func refusal(_ url: URL) -> UninstallerSupport.Refusal? {
            if case let .failure(reason) = UninstallerSupport.evaluate(url) { return reason }
            return nil
        }
        let ownApp = selectionBundle("Copy.app", bundleID: "com.vorssaint.utils.dev")
        let plainFolder = selectionFixture.appendingPathComponent("Folder", isDirectory: true)
        try? FileManager.default.createDirectory(at: plainFolder, withIntermediateDirectories: true)
        let document = selectionFixture.appendingPathComponent("Notes.txt")
        try? Data("notes".utf8).write(to: document)
        suite.expect(refusal(URL(string: "https://example.com/App.app")!) == .notAnApp
               && refusal(document) == .notAnApp
               && refusal(plainFolder) == .notAnApp
               && refusal(appleEditorApp) == .sharedIdentifier
               && refusal(ownApp) == .thisApp
               && refusal(aliasApp) == .link
               && refusal(bareApp) == .unidentified
               && refusal(flatApp) == .unidentified
               && refusal(hostedApp) == .insideAnotherApp
               && refusal(editorApp) == nil && refusal(mimoApp) == nil,
               "each refused selection reports the rule that refused it")
        let systemApp = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        suite.expect(!FileManager.default.fileExists(atPath: systemApp.path) || refusal(systemApp) == .systemApp,
               "an app that is part of macOS is refused as a system app")
        for language in AppLanguage.allCases {
            let strings = Strings.localized(language)
            let named: [UninstallerSupport.Refusal] = [.systemApp, .sharedIdentifier, .insideAnotherApp,
                                                       .link, .unidentified]
            suite.expect(named.allSatisfy {
                       UninstallerSupport.RefusedApp(name: "Editor 7", refusal: $0)
                           .message(strings).contains("Editor 7")
                   }
                   && UninstallerSupport.RefusedApp(name: "Editor 7", refusal: .thisApp)
                       .message(strings).contains(strings.tabAdvanced)
                   && !UninstallerSupport.RefusedApp(name: "Editor 7", refusal: .notAnApp)
                       .message(strings).isEmpty,
                   "every refusal reads as a sentence that names the app in \(language.rawValue)")
        }
        let listedApps = [editorApp, appleEditorApp, bareApp, flatApp, mimoApp].map {
            InstalledApps.InstalledApp(id: $0.standardizedFileURL.path, name: $0.lastPathComponent,
                                      bundleID: nil, url: $0, isSystem: false)
        }
        suite.expect(UninstallerSupport.acceptedApplicationIDs(listedApps)
                == [editorApp.standardizedFileURL.path, mimoApp.standardizedFileURL.path],
               "the command bar's uninstall list keeps only the apps the uninstaller accepts")
        let listedRoot = selectionFixture.appendingPathComponent("Listed", isDirectory: true)
        try? FileManager.default.createDirectory(at: listedRoot, withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: mimoApp, to: listedRoot.appendingPathComponent("Mimo.app"))
        suite.expect(InstalledApps.installedApplications(roots: [listedRoot]).map(\.name) == ["Mimo"],
               "the application walk lists a wrapper once, not the bundle inside it")
        let injectedApps = InstalledApps.installedApplications(includeSystemApplications: true,
                                                               roots: [listedRoot, listedRoot])
        suite.expect(injectedApps.map(\.identity) == ["com.vendor.mimo"],
               "explicit roots list each app once without adding Finder or the default folders")
        // A folder added for the Command Bar, such as one on an external disk,
        // is walked only as deep as an application folder's vendor folders (#3604).
        let addedRoot = selectionFixture.appendingPathComponent("Added", isDirectory: true)
        for path in ["Direct.app", "Vendor/Nested.app", "Projects/build/Release/Deep.app"] {
            try? FileManager.default.createDirectory(at: addedRoot.appendingPathComponent(path, isDirectory: true),
                                                     withIntermediateDirectories: true)
        }
        let addedApps = InstalledApps.installedApplications(roots: [], addedFolders: [addedRoot])
        suite.expect(addedApps.map(\.name) == ["Direct", "Nested"],
               "an added folder lists its apps and those one folder down, but not a deep build product")
        let addedTags: [String?] = addedApps.map(\.addedFolder)
        let rootTags: [String?] = InstalledApps.installedApplications(roots: [addedRoot]).map(\.addedFolder)
        suite.expect(addedTags == [addedRoot.path, addedRoot.path] && rootTags.compactMap { $0 }.isEmpty,
               "an app knows the added folder it came from, so taking the folder off can drop it")
        suite.expect(InstalledApps.installedApplications(roots: [addedRoot], addedFolders: [addedRoot])
                .allSatisfy { $0.addedFolder == nil },
               "an app an application folder already lists stays listed, and keyed, as before its folder was added")
        suite.expect(InstalledApps.installedApplications(roots: [], addedFolders: [addedRoot],
                                                         homeDirectory: selectionFixture.path)
                .allSatisfy { $0.addedFolder == nil },
               "an app the Spotlight home pass covers keeps its key whether or not Spotlight answered")
        let home = "/Users/someone"
        let shallow: [String] = [home + "/Apps/Tool.app", home + "/a/b/c/Tool.app", "/Volumes/Disk/Apps/Tool.app"]
        let covered: [Bool] = shallow.map { InstalledApps.spotlightPassCovers($0, homeDirectory: home) }
        suite.expect(covered == [true, false, false],
               "the Spotlight home pass covers shallow home paths only")
        // A tool an app ships, as Xcode ships Instruments, goes with that app.
        let hostRoot = selectionFixture.appendingPathComponent("AddedHost", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: hostRoot.appendingPathComponent("Host.app/Contents/Applications/Tool.app", isDirectory: true),
            withIntermediateDirectories: true)
        let shipped = InstalledApps.installedApplications(includeBundledApplications: true, roots: [],
                                                          addedFolders: [hostRoot], homeDirectory: selectionFixture.path)
        let shippedAway = InstalledApps.installedApplications(includeBundledApplications: true, roots: [],
                                                              addedFolders: [hostRoot])
        let shippedNames: [String] = shipped.map(\.name).sorted()
        let shippedTags: [String?] = shipped.map(\.addedFolder)
        let shippedAwayTags: [String?] = shippedAway.map(\.addedFolder)
        suite.expect(shippedNames == ["Host", "Tool"] && shippedTags == [nil, nil]
                && shippedAwayTags == [hostRoot.path, hostRoot.path],
               "a tool an app ships is tagged as its app is, so neither changes key between scans")
        // Taking a folder off keeps only what a remaining folder's walk reaches.
        func reached(_ app: InstalledApps.InstalledApp) -> Bool {
            guard let tag = app.addedFolder else { return false }
            return InstalledApps.addedFolderWalk(from: URL(fileURLWithPath: tag).standardizedFileURL.path, reaches: app.id)
        }
        let deepProduct = addedRoot.appendingPathComponent("Projects/build/Release/Deep.app").standardizedFileURL.path
        suite.expect((addedApps + shippedAway).allSatisfy(reached)
                && !InstalledApps.addedFolderWalk(from: addedRoot.standardizedFileURL.path, reaches: deepProduct),
               "removing a folder drops exactly the apps its walk can no longer reach")
        suite.expect(InstalledApps.addedFolderWalk(from: "/", reaches: "/Volumes/Tool.app"),
               "an added folder at the root of the disk still reaches its apps")
        suite.expect(InstalledApps.installedApplications(
                roots: [], addedFolders: [selectionFixture.appendingPathComponent("Unplugged", isDirectory: true)]).isEmpty,
               "an added folder on a disk that is not connected lists nothing")
        try? FileManager.default.removeItem(at: selectionFixture)
        checkCoreServicesDiscovery(suite)
        // While the Finder shows every extension, the file manager spells an
        // app's name with its ".app" ("Google Chrome.app"). The lists read it
        // without, as the application walk above already does.
        suite.expect(InstalledApps.displayName(fromFinderName: "Google Chrome.app") == "Google Chrome",
               "an app's name is shown without the .app the file manager adds while the Finder shows every extension")
        suite.expect(InstalledApps.displayName(fromFinderName: "Calculadora") == "Calculadora",
               "an app's name that carries no extension is shown as it is")
        suite.expect(InstalledApps.displayName(fromFinderName: "Foo.App") == "Foo.App",
               "only a lowercase .app at the end of a name is taken off, as the application walk does")
        if InstalledApps.url(for: "com.apple.finder") != nil {
            suite.expect(!InstalledApps.name(for: "com.apple.finder").hasSuffix(".app"),
                   "an installed app is named without .app, whatever the Finder's setting for extensions")
        }
        suite.expect(InstalledApps.name(for: "/opt/game/runtime/bin/java", finderName: { _ in "java.app" }) == "java",
               "an app is named from the file manager's name without its .app")
        suite.expect(InstalledApps.name(for: "com.example.not-installed.app") == "com.example.not-installed.app",
               "an identifier that names no installed app is shown as it is, even when it ends in .app")
        for path in ["Sources/Vorssaint/UI/Uninstall/UninstallerView.swift",
                     "Sources/Vorssaint/UI/MenuPanel/PanelUninstallerView.swift"] {
            let pickerSource = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(pickerSource.contains("UninstallerSupport.offeredApplications()"),
                   "\(path) offers only the apps the shared selection checks accept")
            let host = path.hasSuffix("/PanelUninstallerView.swift") ? ", host: scanHost" : ""
            suite.expect(pickerSource.contains("return uninstaller.select(appURL: app\(host))"),
                   "\(path) springs a refused drop back instead of accepting it")
            suite.expect(pickerSource.contains("UninstallRefusalNote(refusal: refusal")
                   && pickerSource.contains("emptyNote: l10n.s.uninstallerPickerHiddenNote"),
                   "\(path) says why a drop was refused and why an app is not listed")
            suite.expect(pickerSource.components(separatedBy: "uninstaller.clearRefusal()").count == 3,
                   "\(path) drops an old refusal note when it opens and when it closes")
        }
        let uninstallAppURL = URL(fileURLWithPath: "/Applications/Editor.app")
        suite.expect(UninstallerSupport.isNestedBundle(
                   URL(fileURLWithPath: "/Applications/Editor.app/Contents/Library/LoginItems/Background.app"),
                   in: uninstallAppURL)
               && !UninstallerSupport.isNestedBundle(uninstallAppURL, in: uninstallAppURL)
               && !UninstallerSupport.isNestedBundle(
                   URL(fileURLWithPath: "/Applications/Editor.app-copy/Contents/Background.app"),
                   in: uninstallAppURL)
               && !UninstallerSupport.isNestedBundle(nil, in: uninstallAppURL),
               "the uninstaller stops only background apps nested inside the selected bundle")
        suite.expect(!UninstallerSupport.sharedDataIsExclusive(
            selectedURL: URL(fileURLWithPath: "/Users/test/Downloads/Editor.app"),
            bundleID: "com.vendor.editor",
            knownApplications: [
                (URL(fileURLWithPath: "/Users/test/Downloads/Editor.app"), "com.vendor.editor"),
                (URL(fileURLWithPath: "/Applications/Editor.app"), "com.vendor.editor"),
            ])
            && UninstallerSupport.sharedDataIsExclusive(
                selectedURL: URL(fileURLWithPath: "/Applications/Editor.app"),
                bundleID: "com.vendor.editor",
                knownApplications: [
                    (URL(fileURLWithPath: "/Applications/Editor.app"), "com.vendor.editor"),
                    (URL(fileURLWithPath: "/Applications/Other.app"), "com.vendor.other"),
                ]),
               "shared app data is eligible only when no other installed copy owns the bundle identifier")
        suite.expect(UninstallerSupport.sharedDataIsExclusive(
            selectedURL: URL(fileURLWithPath: "/Applications/Editor.app"),
            bundleID: "com.vendor.editor.helper",
            knownApplications: [
                (URL(fileURLWithPath: "/Applications/Editor.app/Contents/Helpers/Helper.app"),
                 "com.vendor.editor.helper"),
            ])
            && UninstallerSupport.applicationIsInTrustedInstallRoot(
                URL(fileURLWithPath: "/Applications/Editor.app"),
                home: URL(fileURLWithPath: "/Users/test"))
            && !UninstallerSupport.applicationIsInTrustedInstallRoot(
                URL(fileURLWithPath: "/Users/test/Downloads/Editor.app"),
                home: URL(fileURLWithPath: "/Users/test")),
               "embedded helpers belong to the selected app while unregistered download copies never own shared data")
        let trashHome = URL(fileURLWithPath: "/Users/test")
        suite.expect(!UninstallerSupport.applicationIsInTrustedInstallRoot(
                URL(fileURLWithPath: "/Users/test/.Trash/Editor.app"), home: trashHome)
            && !UninstallerSupport.applicationIsInTrustedInstallRoot(
                URL(fileURLWithPath: "/Users/test/.Trash/Old Stuff/Editor.app"), home: trashHome)
            && !UninstallerSupport.isInTrash(
                URL(fileURLWithPath: "/Users/test/.Trash"), home: trashHome),
               "a Trash path alone never grants ownership of shared data")
        let uninstallCandidateIDs: Set<String> = ["com.vendor.editor", "com.vendor.editor.helper"]
        suite.expect(UninstallerSupport.exclusiveBundleIDs(
                   uninstallCandidateIDs,
                   selectedURL: uninstallAppURL,
                   knownApplications: []) == uninstallCandidateIDs
               && UninstallerSupport.exclusiveBundleIDs(
                   uninstallCandidateIDs,
                   selectedURL: uninstallAppURL,
                   knownApplications: [
                       (URL(fileURLWithPath: "/Applications/Other.app"),
                        "com.vendor.editor.helper"),
                   ]) == ["com.vendor.editor"],
               "package removal preserves helper candidates while excluding an owner installed elsewhere")
        let uninstallIDs: Set<String> = ["com.vendor.editor", "com.vendor.editor.helper"]
        let leftoverIdentity = UninstallerSupport.identity(
            bundleIDs: uninstallIDs, displayNames: ["Editor", "Editor.app"])
        suite.expect(leftoverIdentity.nameTokens.contains("editor")
               && !leftoverIdentity.nameTokens.contains("helper"),
               "display names become match tokens and helper suffixes do not")
        suite.expect(UninstallerSupport.leftoverMatch("Editor", identity: leftoverIdentity) == .related
               && UninstallerSupport.leftoverMatch("com.vendor.editor.plist", identity: leftoverIdentity) == .exact
               && UninstallerSupport.leftoverMatch(
                   "com.vendor.editor.B787EFF9-B8E2-5296-96AF-DF9D3CD3AC4F.plist",
                   identity: leftoverIdentity) == .exact
               && UninstallerSupport.leftoverMatch("COM.VENDOR.EDITOR.PLIST", identity: leftoverIdentity) == .exact
               && UninstallerSupport.leftoverMatch("Editor.prefPane", identity: leftoverIdentity) == .related
               && UninstallerSupport.leftoverMatch(
                   "ABCD123456.com.vendor.editor", identity: leftoverIdentity) == .none
               && UninstallerSupport.leftoverMatch(
                   "group.com.vendor.editor", identity: leftoverIdentity) == .none
               && UninstallerSupport.leftoverMatch(
                   "com.wrapper.com.vendor.editor", identity: leftoverIdentity) == .none
               && UninstallerSupport.leftoverMatch("Google", identity: leftoverIdentity) == .none
               && UninstallerSupport.leftoverMatch("com.vendor.editor2", identity: leftoverIdentity) == .none
               && UninstallerSupport.leftoverMatch(
                   "com.vendor.editor.extra", identity: leftoverIdentity) == .related
               && UninstallerSupport.leftoverMatch(
                   "com.vendor.editor.helper.plist", identity: leftoverIdentity) == .exact
               && UninstallerSupport.leftoverMatch("Editorial", identity: leftoverIdentity) == .related
               && UninstallerSupport.leftoverMatch("Editor/Nested", identity: leftoverIdentity) == .none,
               "owned identifiers are exact, while prefixes and names stay optional without unsigned wrappers")
        let technicalIdentity = UninstallerSupport.technicalIdentity(leftoverIdentity)
        suite.expect(UninstallerSupport.leftoverMatch("Editor", identity: technicalIdentity) == .none
               && UninstallerSupport.leftoverMatch(
                   "com.vendor.editor.plist", identity: technicalIdentity) == .exact,
               "sensitive roots accept technical ownership and never a display name")
        suite.expect(UninstallerSupport.leftoverEntryMatches(
                   "Editor_2024-01-01-120000_Mac.plist",
                   identity: leftoverIdentity, crashReporter: true)
               && !UninstallerSupport.leftoverEntryMatches(
                   "Editor_2024-01-01-120000_Mac.plist",
                   identity: leftoverIdentity, crashReporter: false),
               "crash reports may use the app name as a prefix only in that folder")
        suite.expect(UninstallerSupport.ownerBundleID(for: "com.vendor.editor.helper.plist",
                                                identity: leftoverIdentity)
                == "com.vendor.editor.helper"
               && UninstallerSupport.ownerBundleID(for: "Editor", identity: leftoverIdentity)
                == "com.vendor.editor",
               "a helper identifier wins when it is in the name, otherwise the app identifier owns a name match")
        suite.expect(UninstallerSupport.normalizedToken("Example App 2") == "exampleapp2"
               && UninstallerSupport.nameWithoutTrailingVersion("Example App 2") == "Example App"
               && UninstallerSupport.nameWithoutTrailingVersion("Example App Nightly") == "Example App"
               && UninstallerSupport.leftoverMatch(
                   "Example App",
                   identity: UninstallerSupport.identity(bundleIDs: ["com.vendor.exampleapp"],
                                                         displayNames: ["Example App 2"])) == .related
               && UninstallerSupport.leftoverEntryMatches(
                   "ExampleApp2.plist",
                   identity: UninstallerSupport.identity(bundleIDs: ["com.vendor.exampleapp"],
                                                         displayNames: ["Example App 2"])),
               "spaces and trailing version numbers do not hide a leftover named after the app")
        let twoPartIdentity = UninstallerSupport.identity(
            primaryBundleID: "test.editor",
            bundleIDs: ["test.editor"],
            displayNames: ["Editor", "Editor.app"])
        suite.expect(twoPartIdentity.nameTokens.contains("editor")
               && twoPartIdentity.bundleIDs.contains("test.editor"),
               "two-part bundle identifiers yield both display name tokens and exact bundle IDs")
        suite.expect(UninstallerSupport.leftoverMatch("Editor", identity: twoPartIdentity) == .related
               && UninstallerSupport.leftoverMatch("editor", identity: twoPartIdentity) == .related
               && UninstallerSupport.leftoverMatch("test.editor.plist", identity: twoPartIdentity) == .exact
               && UninstallerSupport.leftoverMatch("test.editor", identity: twoPartIdentity) == .exact
               && UninstallerSupport.leftoverMatch("test.editor.helper", identity: twoPartIdentity) == .related
               && UninstallerSupport.leftoverMatch("Unrelated", identity: twoPartIdentity) == .none,
               "two-part bundle identifiers match exact and related leftovers correctly")
        suite.expect(UninstallerSupport.identity(primaryBundleID: "com.vendor.browser",
                                           bundleIDs: ["com.vendor.browser"],
                                           displayNames: ["Vendor Browser"]).nameTokens.contains("browser"),
               "the last identifier component is a token when it names the app")
        let browserIdentity = UninstallerSupport.identity(primaryBundleID: "com.vendor.browser",
                                                          bundleIDs: ["com.vendor.browser"],
                                                          displayNames: ["Vendor Browser"])
        let browserListings = [
            UninstallerSupport.DirListing(name: "Vendor", children: [
                UninstallerSupport.DirListing(name: "Browser", children: []),
                UninstallerSupport.DirListing(name: "Docs", children: []),
            ]),
            UninstallerSupport.DirListing(name: "SuiteApp", children: [
                UninstallerSupport.DirListing(name: "logs", children: []),
            ]),
            UninstallerSupport.DirListing(name: "com.vendor.browser", children: []),
        ]
        suite.expect(UninstallerSupport.leftoverHitRecords(
                   listings: browserListings,
                   identity: browserIdentity,
                   extraChildDepth: 1).map(\.path) == ["Vendor/Browser", "com.vendor.browser"],
               "a leftover nested under a vendor folder is found without taking the whole vendor folder")
        suite.expect(UninstallerSupport.leftoverHitRecords(
                   listings: browserListings,
                   identity: browserIdentity,
                   extraChildDepth: 0).map(\.path) == ["com.vendor.browser"],
               "vendor nesting is not searched when the folder is a leaf location")
        suite.expect(UninstallerSupport.leftoverHitRecords(
                   listings: [UninstallerSupport.DirListing(name: "Browser", children: [
                       UninstallerSupport.DirListing(name: "com.vendor.browser", children: [])
                   ])],
                   identity: browserIdentity,
                   extraChildDepth: 1).map(\.path) == ["Browser/com.vendor.browser"],
               "an exact child wins over a broader related parent folder")
        suite.expect(UninstallerSupport.leftoverHitRecords(
                   listings: [UninstallerSupport.DirListing(
                       name: "Unrelated.component", children: [],
                       bundleIdentifier: "com.vendor.browser")],
                   identity: browserIdentity,
                   extraChildDepth: 0).first?.confidence == .exact,
               "plugin bundle metadata finds a component whose filename does not identify the app")
        suite.expect(UninstallerSupport.leftoverHitRecords(
                   listings: [UninstallerSupport.DirListing(name: "Vendor", children: [
                       UninstallerSupport.DirListing(name: "Mid", children: [
                           UninstallerSupport.DirListing(name: "Editor", children: [])
                       ])
                   ])],
                   identity: leftoverIdentity,
                   extraChildDepth: 2).map(\.path) == ["Vendor/Mid/Editor"],
               "Application Support is searched two levels for vendor/mid/app nesting")
        let teamedIdentity = UninstallerSupport.identity(
            bundleIDs: ["com.vendor.editor"], displayNames: [],
            teamIDs: ["abcd123456"], groupIDs: ["group.com.vendor.editor"])
        suite.expect(UninstallerSupport.leftoverMatch("ABCD123456.com.other", identity: teamedIdentity) == .related
               && UninstallerSupport.leftoverMatch(
                   "ABCD123456.com.vendor.editor", identity: teamedIdentity) == .exact
               && UninstallerSupport.leftoverMatch(
                   "ZZZZ123456.com.vendor.editor", identity: teamedIdentity) == .none
               && UninstallerSupport.leftoverMatch("group.com.vendor.editor", identity: teamedIdentity) == .exact
               && UninstallerSupport.matchingGroupID(
                   "group.com.vendor.editor", identity: teamedIdentity) == "group.com.vendor.editor"
               && UninstallerSupport.containerMetadataMatches("com.vendor.editor",
                                                              identity: leftoverIdentity) == .exact,
               "team prefixes are related, app groups and container metadata keep the exact owner")
        let leftoverFolders = UninstallerSupport.searchFolders(
            home: URL(fileURLWithPath: "/Users/tester"), darwinCache: nil, darwinTemp: nil)
        suite.expect(leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/Library/Group Containers" && $0.kind == .containers
                   && $0.readsContainerMetadata && !$0.allowsNameMatches
                   && $0.requiresSignedGroup
               })
               && leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/Library/PreferencePanes" && $0.kind == .other
               })
               && leftoverFolders.contains(where: {
                   $0.url.path.hasSuffix("CrashReporter") && $0.crashReporter
               })
               && leftoverFolders.contains(where: { $0.url.path == "/private/var/db/receipts" })
               && leftoverFolders.contains(where: { $0.url.path.hasSuffix("/Automator") })
               && leftoverFolders.contains(where: { $0.url.path.hasSuffix("/Frameworks") })
               && leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/.config" && !$0.allowsNameMatches
               })
               && leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/Library/Preferences/ByHost"
                       && !$0.allowsNameMatches
               })
               && leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/Library/Caches/com.apple.nsurlsessiond/Downloads"
                       && !$0.allowsNameMatches
               })
               && !leftoverFolders.contains(where: { $0.url.path.contains("/Desktop") })
               && leftoverFolders.contains(where: {
                   $0.url.path == "/Users/tester/Library/Application Support" && $0.extraChildDepth == 2
               }),
               "leftover search covers Library support, plugins and receipts, not the Desktop")
        let spotlightQuery = UninstallerSupport.leftoverSpotlightExpression(identity: leftoverIdentity) ?? ""
        suite.expect(spotlightQuery.contains("com.vendor.editor")
               && spotlightQuery.contains("editor")
               && UninstallerSupport.leftoverSpotlightPathIsAllowed(
                    "/Users/tester/Library/Caches/Editor",
                    roots: [URL(fileURLWithPath: "/Users/tester/Library")])
               && !UninstallerSupport.leftoverSpotlightPathIsAllowed(
                    "/Users/tester/Desktop/Editor",
                    roots: [URL(fileURLWithPath: "/Users/tester/Library")]),
               "Spotlight leftovers stay inside Library-like roots")
        let spotlightGroupIdentity = UninstallerSupport.spotlightIdentity(
            for: "/Users/tester/Library/Group Containers/group.com.vendor.editor",
            identity: teamedIdentity)
        let spotlightLaunchIdentity = UninstallerSupport.spotlightIdentity(
            for: "/Users/tester/Library/LaunchAgents/Editor.plist",
            identity: teamedIdentity)
        suite.expect(spotlightGroupIdentity.bundleIDs.isEmpty
               && spotlightGroupIdentity.groupIDs == ["group.com.vendor.editor"]
               && spotlightLaunchIdentity.nameTokens.isEmpty,
               "Spotlight preserves signed-group and technical-only rules for sensitive roots")
        let safetyFixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-uninstaller-\(UUID().uuidString)", isDirectory: true)
        let safetyRoot = safetyFixture.appendingPathComponent("root", isDirectory: true)
        let outsideRoot = safetyFixture.appendingPathComponent("outside", isDirectory: true)
        let safeFile = safetyRoot.appendingPathComponent("safe.plist")
        let replacementFile = safetyRoot.appendingPathComponent("replacement.plist")
        let outsideFile = outsideRoot.appendingPathComponent("foreign.plist")
        let link = safetyRoot.appendingPathComponent("link", isDirectory: true)
        try? FileManager.default.createDirectory(at: safetyRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: outsideRoot, withIntermediateDirectories: true)
        _ = FileManager.default.createFile(atPath: safeFile.path, contents: Data("old".utf8))
        _ = FileManager.default.createFile(atPath: replacementFile.path, contents: Data("new".utf8))
        _ = FileManager.default.createFile(atPath: outsideFile.path, contents: Data("foreign".utf8))
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsideRoot)
        let originalFileIdentity = UninstallerSupport.fileIdentity(at: safeFile)
        let safePathWasAccepted = UninstallerSupport.removalPathIsSafe(safeFile, within: safetyRoot)
        let linkedPathWasRejected = !UninstallerSupport.removalPathIsSafe(
            link.appendingPathComponent("foreign.plist"), within: safetyRoot)
        try? FileManager.default.removeItem(at: safeFile)
        try? FileManager.default.moveItem(at: replacementFile, to: safeFile)
        suite.expect(safePathWasAccepted && linkedPathWasRejected
               && originalFileIdentity != nil
               && UninstallerSupport.fileIdentity(at: safeFile) != originalFileIdentity,
               "removal stays inside its scan root, rejects symlink escapes and detects path replacement")
        // A failed lookup is not necessarily absence, and links can remain
        // even after their destination has disappeared.
        let absentFixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-absent-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: absentFixture, withIntermediateDirectories: true)
        let presentChild = absentFixture.appendingPathComponent("StillHere.app")
        try? "bundle".write(to: presentChild, atomically: true, encoding: .utf8)
        suite.expect(!UninstallerSupport.isConfirmedAbsent(at: presentChild),
               "a path that still exists is not confirmed absent")
        try? FileManager.default.removeItem(at: presentChild)
        suite.expect(UninstallerSupport.isConfirmedAbsent(at: presentChild),
               "a missing child under a readable parent is confirmed absent")
        let danglingLink = absentFixture.appendingPathComponent("Dangling.app")
        let danglingMade = symlink("/tmp/vorssaint-missing-target-\(UUID().uuidString)",
                                   danglingLink.path) == 0
        suite.expect(danglingMade
               && !UninstallerSupport.isConfirmedAbsent(at: danglingLink),
               "a dangling symlink still occupies an entry and is not confirmed absent")
        try? FileManager.default.removeItem(at: danglingLink)
        let nestedParent = absentFixture.appendingPathComponent("NestedParent", isDirectory: true)
        let nestedChild = nestedParent.appendingPathComponent("Gone.app")
        try? FileManager.default.createDirectory(at: nestedParent, withIntermediateDirectories: true)
        try? "x".write(to: nestedChild, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: nestedParent)
        suite.expect(UninstallerSupport.isConfirmedAbsent(at: nestedChild),
               "when the item and its parent folder are both gone, absence is confirmed")
        let inaccessibleParent = absentFixture.appendingPathComponent("Restricted", isDirectory: true)
        let inaccessibleChild = inaccessibleParent.appendingPathComponent("StillHere.app")
        try? FileManager.default.createDirectory(at: inaccessibleParent, withIntermediateDirectories: true)
        let restrictedCreated = FileManager.default.createFile(atPath: inaccessibleChild.path, contents: Data("x".utf8))
        suite.expect(restrictedCreated, "the permission fixture exists before access changes")
        if geteuid() != 0 {
            let accessRestricted = chmod(inaccessibleParent.path, 0) == 0
            suite.expect(accessRestricted && !UninstallerSupport.isConfirmedAbsent(at: inaccessibleChild),
                   "a file that becomes inaccessible after selection remains a failure")
            let missingInRestrictedParent = inaccessibleParent.appendingPathComponent("Absent.app")
            suite.expect(!UninstallerSupport.isConfirmedAbsent(at: missingInRestrictedParent),
                   "absence below an inaccessible parent is not assumed")
            suite.expect(chmod(inaccessibleParent.path, 0o700) == 0,
                   "the permission fixture restores access")
        }
        suite.expect(UninstallerSupport.fileIdentity(at: inaccessibleChild) != nil,
               "the inaccessible file remains present")
        let invalidChild = inaccessibleChild.appendingPathComponent("Child")
        suite.expect(!UninstallerSupport.isConfirmedAbsent(at: invalidChild),
               "a parent replaced by a regular file is not treated as a confirmed removal")
        let loop = absentFixture.appendingPathComponent("Loop")
        let loopCreated = symlink("Loop", loop.path) == 0
        suite.expect(loopCreated && !UninstallerSupport.isConfirmedAbsent(at: loop.appendingPathComponent("Child")),
               "a symbolic link loop is an error, not confirmed absence")
        try? FileManager.default.removeItem(at: inaccessibleChild)
        suite.expect(UninstallerSupport.isConfirmedAbsent(at: inaccessibleChild),
               "the previously inaccessible file is recognized as absent only after removal")
        try? FileManager.default.removeItem(at: absentFixture)
        try? FileManager.default.removeItem(at: safetyFixture)
        func sourceBody(of source: String, from opening: String, to closing: String) -> String {
            guard let start = source.range(of: opening),
                  let end = source.range(of: closing, range: start.upperBound..<source.endIndex)
            else { return "" }
            return String(source[start.upperBound..<end.lowerBound])
        }
        let junkCleanerSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Cleaner/JunkCleaner.swift",
            encoding: .utf8)) ?? ""
        let removalCheck = sourceBody(of: junkCleanerSource, from: "private static func removalCheck(",
                                      to: "func cleanSelected(")
        suite.expect(removalCheck.contains("[.leftovers, .loginItems, .caches, .logs].contains($0.category)")
               && removalCheck.contains("needsPluginIDs ? installedAudioPluginBundleIDs() : []"),
               "a clean refreshes plugin ownership for selections limited to login items, caches or logs")
        // The known-application roster opens every installed app, and only the
        // shared-data claims read it. AppUninstaller is not part of this test
        // binary either, so pin the gate that keeps a removal that cannot claim
        // shared data from paying for the roster.
        let appUninstallerSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Uninstall/AppUninstaller.swift",
            encoding: .utf8)) ?? ""
        let removeSelectedBody = sourceBody(of: appUninstallerSource, from: "func removeSelected()",
                                            to: "func removeSelectedWithHomebrew(")
        suite.expect(removeSelectedBody.contains("guard canRemoveSelected, selectedHomebrewPackage == nil else { return }"),
               "ordinary removal enforces the tested verification gate and cannot bypass a managed package")
        suite.expect(removeSelectedBody.contains("let knownApplications = mayClaimSharedData"),
               "a removal builds the known-application roster only when it may claim shared data")
        let finishHomebrewBody = sourceBody(of: appUninstallerSource,
                                            from: "private func finishRemovalAfterHomebrew",
                                            to: "private static func removeCommandBarState")
        suite.expect(!finishHomebrewBody.isEmpty,
               "the Homebrew follow-up removal source reads back for its shape check")
        // Package completion must preserve ownership of the remaining choices
        // while counting the app only after its removal is confirmed.
        let markedPackageRemoval = finishHomebrewBody.range(of: "homebrewRemovedApplication = true")
        let firstRemoveSelected = finishHomebrewBody.range(of: "removeSelected()")
        suite.expect(markedPackageRemoval != nil
                && firstRemoveSelected.map { markedPackageRemoval!.upperBound < $0.lowerBound } == true
                && finishHomebrewBody.contains("setInclude(false, for: app.id)")
                && finishHomebrewBody.contains("isConfirmedAbsent")
                && finishHomebrewBody.contains("homebrewRemovalSize = app.size"),
               "after package removal the flag is set before trash, and size is credited only after confirmed absence")
        suite.expect(removeSelectedBody.contains("try fm.trashItem(at: item.url, resultingItemURL: nil)")
                && removeSelectedBody.contains("isConfirmedAbsent")
                && removeSelectedBody.contains("stubborn.append(item)")
                && removeSelectedBody.contains("freed += item.size"),
               "a path is counted freed only when its absence is confirmed, not on a bare fileExists miss")
        // Copy detection belongs to the background cleanup shared by both
        // removal paths, and is needed only for bundle-wide preferences.
        let cleanupBody = sourceBody(of: appUninstallerSource,
                                     from: "private static func removeCommandBarState",
                                     to: "private static func trashViaFinder")
        let storedStateCheck = cleanupBody.range(of: "hasStoredApplicationState(")
        let leavesMainThread = cleanupBody.range(of: "DispatchQueue.global(")
        let absenceCheck = cleanupBody.range(of: "isConfirmedAbsent")
        let folderWalk = cleanupBody.range(of: "installedApplications(")
        suite.expect(storedStateCheck != nil && leavesMainThread != nil
                && storedStateCheck!.upperBound < leavesMainThread!.lowerBound
                && cleanupBody.contains("bundleIDs.isEmpty ? []"),
               "a removal scans for another copy only when the app has shared Command Bar state")
        suite.expect(absenceCheck != nil && folderWalk != nil
                && absenceCheck!.upperBound < folderWalk!.lowerBound,
               "a removed app's shortcut is freed only after its absence is confirmed")
        // The bar also lists apps Spotlight finds in the home folder, such as
        // a second copy in Downloads, and that copy answers to the same row.
        suite.expect(cleanupBody.contains(
                    "spotlightPaths: CommandBarService.spotlightApplicationPaths()"),
               "a copy the Command Bar finds through Spotlight keeps the removed app's shortcut")
        suite.expect(removeSelectedBody.components(separatedBy: "Self.removeCommandBarState(").count == 2
                && finishHomebrewBody.components(separatedBy: "Self.removeCommandBarState(").count == 2,
               "both the Trash and the Homebrew removals schedule the same cleanup exactly once")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.editor.prefPane")
                == "com.vendor.editor",
               "preference panes map to their owning bundle identifier")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "im.riot.app.plist") == "im.riot.app"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.Service.plist") == "com.vendor.Service"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.Dictionary.savedState")
                == "com.vendor.Dictionary"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "io.app.plist") == "io.app",
               "only the entry's own extension is removed, not an identifier component spelled like one")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.editor.app") == "com.vendor.editor"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.editor.PLIST") == "com.vendor.editor",
               "a single payload extension still unwraps to its owner in any letter case")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "app-0.0.409") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "0.0.409") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "1.57.0") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.v2.editor")
                == "com.v2.editor",
               "version directories never become deletion ownership evidence")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "MCXTools.log") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "LKDC-setup.log") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "install.LOG") == nil,
               "a plain log file name is never read as an uninstalled app's identifier")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.editor.log")
                == "com.vendor.editor",
               "a log named after its app still unwraps to that app")
        let supportRoot = URL(fileURLWithPath: "/Users/tester/Library/Application Support")
        suite.expect(CleanerSupport.isDirectChild(
                   supportRoot.appendingPathComponent("com.vendor.editor"), of: supportRoot)
               && !CleanerSupport.isDirectChild(
                   supportRoot.appendingPathComponent("vendor/app-0.0.409"), of: supportRoot),
               "the general Cleaner accepts only direct children of each leftover root")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName:
               "com.vendor.editor.Helper.B787EFF9-B8E2-5296-96AF-DF9D3CD3AC4F.plist")
                == "com.vendor.editor.Helper"
               && CleanerSupport.bundleIDCandidate(fromEntryName:
               "com.vendor.B787EFF9-B8E2-5296-96AF-DF9D3CD3AC4F.editor") == nil
               && CleanerSupport.bundleIDCandidate(fromEntryName: "ABCD123456.com.vendor.editor")
                == "com.vendor.editor",
               "ByHost UUIDs and team prefixes unwrap to the owning identifier")
        suite.expect(CleanerSupport.hasSharedContainerWrapper("group.com.vendor.editor")
               && CleanerSupport.hasSharedContainerWrapper("ABCD123456.com.vendor.editor")
               && !CleanerSupport.hasSharedContainerWrapper("abcd123456.com.vendor.editor")
               && !CleanerSupport.hasSharedContainerWrapper("com.vendor.editor"),
               "the general Cleaner leaves shared-container wrappers to signed app-specific scans")
        let helperAppIdentity = UninstallerSupport.identity(
            primaryBundleID: "com.vendor.chat",
            bundleIDs: ["com.vendor.chat", "com.vendor.chat.helper.Renderer", "com.vendor.chat.helper.GPU"],
            displayNames: ["Chat App"])
        suite.expect(!helperAppIdentity.nameTokens.contains("renderer")
               && !helperAppIdentity.nameTokens.contains("gpu")
               && helperAppIdentity.nameTokens.contains("chatapp")
               && UninstallerSupport.leftoverMatch("renderer.log", identity: helperAppIdentity) == .none
               && !UninstallerSupport.leftoverSpotlightPathIsAllowed(
                    "/Users/tester/Library/Application Support/OtherApp/logs/sub/renderer.log",
                    roots: [URL(fileURLWithPath: "/Users/tester/Library/Application Support")]),
               "helper subprocess roles and deeply nested foreign logs are never claimed as leftovers")
        suite.expect(CleanerSupport.isProtectedBundleID("systemgroup.com.apple.icloud.searchpartyd.sharedsettings")
               && CleanerSupport.isProtectedBundleID("243LU875E5.groups.com.apple.podcasts")
               && CleanerSupport.isProtectedBundleID("developer.apple.wwdc")
               && CleanerSupport.isProtectedBundleID("is.workflow.my.app")
               && CleanerSupport.isProtectedBundleID("vorss.tests.switcher.shortcut"),
               "system domains stay protected in every wrapping, team prefixes included")
        suite.expect(CleanerSupport.sharedInfrastructurePrefixes.allSatisfy {
                   CleanerSupport.isProtectedBundleID($0)
               },
               "embedded updaters and crash reporters can never be junk owners")
        suite.expect(CleanerSupport.isProtectedBundleID("io.sentry.Native")
               && CleanerSupport.isProtectedBundleID("ORG.SPARKLE-PROJECT.Sparkle")
               && CleanerSupport.isProtectedBundleID("com.google.Keystone.Agent"),
               "anything inside a shared infrastructure domain stays protected, in any letter case")
        suite.expect(!CleanerSupport.isProtectedBundleID("com.segmentfault.reader")
               && !CleanerSupport.isProtectedBundleID("com.amplitudestudios.Humankind")
               && !CleanerSupport.isProtectedBundleID("io.sentrybox.Mac")
               && !CleanerSupport.isProtectedBundleID("org.swiftbar.app")
               && UninstallerSupport.verifiedBundleID("com.amplitudestudios.Humankind")
                == "com.amplitudestudios.Humankind",
               "another vendor whose name merely starts like a shared domain is an ordinary app")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "systemgroup.com.apple.icloud.sharedsettings.plist")
               == "com.apple.icloud.sharedsettings",
               "systemgroup wrappers unwrap to the real owner")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName:
               "com.vendor.B787EFF9-B8E2-5296-96AF-DF9D3CD3AC4F.editor") == nil,
               "a UUID in the middle of a name stays unattributable")
        suite.expect(CleanerSupport.containsUUIDComponent("x.B787EFF9-B8E2-5296-96AF-DF9D3CD3AC4F")
               && !CleanerSupport.containsUUIDComponent("com.vendor.editor"),
               "the UUID detector matches dashed UUIDs and nothing else")
        suite.expect(CleanerSupport.sharesVendorNamespace(candidate: "com.vendor.backgroundtool",
                                                    withInstalled: ["com.vendor.editor"])
               && CleanerSupport.sharesVendorNamespace(candidate: "com.publisher.agent",
                                                       withInstalled: ["com.publisher.browser"]),
               "a vendor's updaters are owned while any app of that vendor is installed")
        suite.expect(!CleanerSupport.sharesVendorNamespace(candidate: "com.vendor.editor",
                                                     withInstalled: ["com.publisher.browser"]),
               "different vendors never own each other")
        suite.expect(!CleanerSupport.sharesVendorNamespace(candidate: "io.github.account.tool",
                                                     withInstalled: ["io.github.other.app"]),
               "code hosting namespaces are shared by unrelated developers and never match")
        suite.expect(CleanerPolicy.precheckCacheEntry("Homebrew")
               && CleanerPolicy.precheckCacheEntry("com.vendor.editor"),
               "download caches and third party app caches start checked")
        suite.expect(!CleanerPolicy.precheckCacheEntry("PlainVendorFolder")
               && !CleanerPolicy.precheckCacheEntry("com.apple.Music")
               && !CleanerPolicy.precheckCacheEntry("com.spotify.client")
               && !CleanerPolicy.precheckCacheEntry("ms-playwright"),
               "system, sensitive and unattributable caches start unchecked")
        suite.expect(CleanerPolicy.isExcludedCacheEntry("com.spotify.client")
               && CleanerPolicy.isExcludedCacheEntry("COM.SPOTIFY.CLIENT")
               && CleanerPolicy.isExcludedCacheEntry("com.spotify.client.helper"),
               "caches holding installed customizations are excluded even when all caches are selected")
        suite.expect(!CleanerPolicy.isExcludedCacheEntry("com.vendor.editor")
               && !CleanerPolicy.isExcludedCacheEntry("ms-playwright"),
               "ordinary and downloadable sensitive caches remain available for review")
        suite.expect(CleanerSupport.Category.deviceBackups.rawValue == 6
               && CleanerSupport.Category.screenshots.rawValue == 7
               && CleanerSupport.Category.allCases.count == 8,
               "device backups and screenshots joined the cleaner with stable category ids")
        suite.expect(!CleanerPolicy.precheckDeviceBackups,
               "device backups never start checked, they are the user's safety net")
        suite.expect(!CleanerPolicy.precheckScreenshots
               && registeredDefaults[DefaultsKey.cleanerScreenshotAgeDays] as? Int == 30
               && CleanerPolicy.sanitizedScreenshotAgeDays(-3) == 0,
               "forgotten screenshots start unchecked after a 30 day default")
        // CleanerScheduler and CleanerView are outside this test binary, so
        // pin escalation at the call sites: the unattended pass must never
        // reach Finder's administrator prompt, and no default lets a later
        // automatic caller inherit it.
        let compact = { (path: String) -> String in
            ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
                .split(whereSeparator: \.isWhitespace).joined()
        }
        let schedulerCode = compact("Sources/Vorssaint/Services/Cleaner/CleanerScheduler.swift")
        let cleanerViewCode = compact("Sources/Vorssaint/UI/Cleaner/CleanerView.swift")
        suite.expect(schedulerCode.components(separatedBy: "cleanSelected(").count == 2
               && schedulerCode.contains("cleanSelected(escalate:false)")
               && schedulerCode.contains("notifyIfWanted(freed:freed,failed:failed)"),
               "the scheduled clean never escalates and reports what it left in place")
        suite.expect(junkCleanerSource.contains("func cleanSelected(escalate: Bool) {")
               && cleanerViewCode.components(separatedBy: "cleanSelected(").count == 2
               && cleanerViewCode.contains("cleanSelected(escalate:true)"),
               "cleanSelected has no default escalation and the manual clean still asks")
        suite.expect(schedulerCode.contains("cleaner.scan(attended:false,token:token)")
               && cleanerViewCode.contains("cleaner.scan(attended:true,host:scanHost)"),
               "only a scan someone started reads the screenshot folders")
        suite.expect(CleanerPolicy.developerJunkPaths.contains("/Library/Developer/Xcode/iOS DeviceSupport")
               && CleanerPolicy.developerJunkPaths.contains("/Library/Developer/Xcode/watchOS DeviceSupport"),
               "stale DeviceSupport symbol caches count as developer junk")
        let xcode = "/Library/Developer/Xcode/"
        suite.expect(!CleanerPolicy.precheckDeveloperPath(xcode + "DerivedData", xcodeRunning: true)
               && CleanerPolicy.precheckDeveloperPath(xcode + "DerivedData", xcodeRunning: false)
               && !CleanerPolicy.precheckDeveloperPath(xcode + "iOS DeviceSupport", xcodeRunning: false)
               && CleanerPolicy.precheckDeveloperPath(xcode + "Other DeviceSupport", xcodeRunning: true)
               && CleanerPolicy.precheckDeveloperPath("/Library/Other/iOS DeviceSupport", xcodeRunning: true)
               && CleanerPolicy.precheckDeveloperPath("/Library/Other/DerivedData", xcodeRunning: true),
               "only the exact Xcode paths change the default developer selection")
        suite.expect(CleanerSupport.looksLikeBundleID("com.vendor.editor")
               && CleanerSupport.looksLikeBundleID("com.foo.Bar-Helper_2")
               && CleanerSupport.looksLikeBundleID("test.editor")
               && CleanerSupport.looksLikeBundleID("editor.test")
               && CleanerSupport.looksLikeBundleID("com.foo"),
               "reverse DNS names and two-component bundle identifiers are recognized")
        suite.expect(!CleanerSupport.looksLikeBundleID("VendorFolder")
               && !CleanerSupport.looksLikeBundleID("Editor")
               && !CleanerSupport.looksLikeBundleID("com..foo")
               && !CleanerSupport.looksLikeBundleID(".com.foo")
               && !CleanerSupport.looksLikeBundleID("com.foo.")
               && !CleanerSupport.looksLikeBundleID("com.foo.bár"),
               "plain names, empty parts and odd characters never match by name")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "com.vendor.editor.plist") == "com.vendor.editor"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "test.editor.plist") == "test.editor"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "group.com.foo.bar") == "com.foo.bar"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "group.test.editor") == "test.editor"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "ABCD123456.test.editor") == "test.editor"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.foo.bar.savedState") == "com.foo.bar"
               && CleanerSupport.bundleIDCandidate(fromEntryName: "com.foo.bar.binarycookies") == "com.foo.bar",
               "entry names map to their owning bundle identifier")
        suite.expect(CleanerSupport.bundleIDCandidate(fromEntryName: "VendorFolder") == nil,
               "folders without a bundle shaped name are never candidates")
        suite.expect(CleanerSupport.isOwned(candidate: "com.vendor.editor.startuphelper",
                                      byInstalled: ["com.vendor.editor"]),
               "embedded helper identifiers are owned by their installed app")
        suite.expect(CleanerSupport.isOwned(candidate: "com.maker",
                                      byInstalled: ["com.maker.app"]),
               "a family prefix of an installed app counts as owned")
        suite.expect(!CleanerSupport.isOwned(candidate: "com.vendor.editor", byInstalled: ["com.publisher.browser"]),
               "identifiers with no installed relative are unowned")
        suite.expect(!CleanerSupport.isOwned(candidate: "com.makerapp.tool", byInstalled: ["com.maker.app"]),
               "prefix ownership requires a dot boundary, not a string prefix")
        suite.expect(CleanerSupport.isOwnedSupportDomain("Battle.net", byInstalled: ["net.battle.app"])
               && CleanerSupport.isOwnedSupportDomain("maker.com", byInstalled: ["com.maker"]),
               "a domain named support folder is owned by the installed app under its reverse")
        suite.expect(!CleanerSupport.isOwnedSupportDomain("battle.net", byInstalled: ["net.battlefield.app"])
               && !CleanerSupport.isOwnedSupportDomain("battle.net", byInstalled: ["com.battle.app"])
               && !CleanerSupport.isOwnedSupportDomain("github.io", byInstalled: ["io.github.someone.tool"])
               && !CleanerSupport.isOwnedSupportDomain("com.maker.app", byInstalled: ["app.maker.com"]),
               "reverse ownership needs a dot boundary, two parts and no hosting namespace")
        suite.expect(CleanerSupport.executablePaths(inLaunchPlist: [
                   "Program": "/Applications/Gone.app/Contents/MacOS/agent",
                   "ProgramArguments": ["/usr/local/bin/gone-tool", "--flag"],
                   "BundleProgram": "Contents/MacOS/relative",
               ]) == ["/Applications/Gone.app/Contents/MacOS/agent", "/usr/local/bin/gone-tool"],
               "launch plists yield their absolute executables and skip relative ones")
        let bareCommand = CleanerSupport.executablePaths(inLaunchPlist: [
                   "Program": "rsync", "ProgramArguments": ["sh", "-c", "rsync -a ~/a /Volumes/b"],
               ])
        suite.expect(bareCommand.isEmpty
               && !CleanerSupport.launchPlistIsRemovableOrphan(label: "local.backup", executables: bareCommand,
                                                               executableIsConfirmedAbsent: { _ in true }),
               "an agent that runs a bare command from launchd's search path is never offered as an orphan")
        suite.expect(CleanerSupport.launchPlistIsRemovableOrphan(label: "com.vendor.editor.launchdaemon",
                                                           executables: ["/Applications/Gone.app/x"],
                                                           executableIsConfirmedAbsent: { _ in true }),
               "a plist whose executables are all gone is a removable orphan")
        suite.expect(!CleanerSupport.launchPlistIsRemovableOrphan(label: "com.vendor.editor.launchdaemon",
                                                            executables: ["/bin/ls"],
                                                            executableIsConfirmedAbsent: { _ in false }),
               "a plist with a living executable is never an orphan")
        suite.expect(!CleanerSupport.launchPlistIsRemovableOrphan(label: "local.backup",
                                                           executables: ["/missing", "/Volumes/Work/backup"],
                                                           executableIsConfirmedAbsent: { _ in true }),
               "an agent with an executable on a possibly unmounted volume remains protected")
        suite.expect(!CleanerSupport.launchPlistIsRemovableOrphan(label: "com.apple.something",
                                                            executables: ["/gone"],
                                                            executableIsConfirmedAbsent: { _ in true })
               && !CleanerSupport.launchPlistIsRemovableOrphan(label: nil,
                                                               executables: [],
                                                               executableIsConfirmedAbsent: { _ in true }),
               "system agents and undecidable plists are never offered")
        suite.expect(registeredDefaults[DefaultsKey.mediaLastTool] as? String == MediaTool.videoCompressor.rawValue,
               "Media defaults to video compressor")
        suite.expect(registeredDefaults[DefaultsKey.mediaVideoCodec] as? String == MediaVideoCodec.h264.rawValue,
               "Media video codec defaults to H.264")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageFormat] as? String == MediaImageFormat.jpeg.rawValue,
               "Media image format defaults to JPEG")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageResizeKind] as? String == MediaImageResizeKind.maxDimension.rawValue,
               "Media image resize defaults to max side")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageExactResizeMode] as? String == MediaImageExactResizeMode.stretch.rawValue,
               "Media image exact resize defaults to stretch for existing behavior")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageWatermarkKind] as? String == MediaImageWatermarkKind.off.rawValue,
               "Media image watermark starts off")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageBackground] as? String == MediaImageBackground.transparent.rawValue,
               "Media image background starts transparent")
        suite.expect(registeredDefaults[DefaultsKey.mediaImagePreserveModificationDate] as? Bool == false,
               "Media image conversion does not preserve modification dates by default")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageSaveInSubfolder] as? Bool == false,
               "Media image batches keep their current output folder by default")
        suite.expect(registeredDefaults[DefaultsKey.mediaImageProfiles] as? String == "[]",
               "Media image profiles start empty")
        suite.expect((registeredDefaults[DefaultsKey.autoQuitExceptions] as? [String]) == Defaults.mandatoryAutoQuitExceptionBundleIDs,
               "Finder and Phone stay in the default auto-quit exception list")
        suite.expect(registeredDefaults[DefaultsKey.autoQuitDockApps] as? [String] == [],
               "no menu bar app opts into Quit on close by default")
        suite.expect(Defaults.mandatoryAutoQuitExceptionBundleIDs.contains(Defaults.finderBundleIdentifier)
                && Defaults.mandatoryAutoQuitExceptionBundleIDs.contains(Defaults.phoneBundleIdentifier),
               "Quit on close never terminates Finder or Phone (Continuity calls)")
        suite.expect(Defaults.sanitizedAutoQuitExceptions([Defaults.finderBundleIdentifier])
                .contains(Defaults.phoneBundleIdentifier),
               "existing auto-quit exception lists gain Phone on sanitize")
        suite.expect(AutoQuitSupport.shouldDisplayException(
            bundleID: Defaults.phoneBundleIdentifier, isInstalled: false) == false,
               "Phone stays out of the exceptions UI when the app is not installed")
        suite.expect(AutoQuitSupport.shouldDisplayException(
            bundleID: Defaults.phoneBundleIdentifier, isInstalled: true),
               "Phone appears in the exceptions UI when the app is present")
        suite.expect(AutoQuitSupport.shouldDisplayException(
            bundleID: Defaults.finderBundleIdentifier, isInstalled: true),
               "Finder remains visible in the exceptions UI")
        suite.expect(AutoQuitSupport.visibleExceptions(
            [Defaults.finderBundleIdentifier, Defaults.phoneBundleIdentifier, "com.example.app"],
            isInstalled: { $0 != Defaults.phoneBundleIdentifier }
        ) == [Defaults.finderBundleIdentifier, "com.example.app"],
               "hiding Phone leaves other exceptions, including mandatory Finder, visible")
        suite.expect(Defaults.mandatoryAutoQuitExceptionBundleIDs.contains(Defaults.phoneBundleIdentifier),
               "Phone remains a mandatory quit exception even when hidden from the UI")
        let autoQuitSettingsSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/AutoQuitSettings.swift",
            encoding: .utf8)) ?? ""
        suite.expect(autoQuitSettingsSource.contains("AutoQuitSupport.visibleExceptions")
                && autoQuitSettingsSource.contains("InstalledApps.url(for:"),
               "the AutoQuit settings list filters exceptions through installation-aware visibility")
        suite.expect(registeredDefaults[DefaultsKey.panelCollapsedSections] == nil,
               "panel collapsed sections intentionally has no registered default")
        suite.expect(registeredDefaults[DefaultsKey.panelUtilityOrder] == nil,
               "panel utility order intentionally has no registered default")
        suite.expect(registeredDefaults[DefaultsKey.panelToggleOrder] == nil,
               "panel toggle order intentionally has no registered default")
        suite.expect(Defaults.sanitizedDefaultDuration(60) == 60, "valid default duration is preserved")
        suite.expect(Defaults.sanitizedDefaultDuration(999) == 0, "invalid default duration falls back to indefinite")
        suite.expect(Defaults.sanitizedBatteryLimit(15) == 15, "valid battery limit is preserved")
        suite.expect(Defaults.sanitizedBatteryLimit(100) == 10, "invalid battery limit falls back to default")
        suite.expect(Defaults.sanitizedClipboardHistoryLimit(1_000) == 1_000,
               "larger clipboard history limits are preserved")
        suite.expect(Defaults.sanitizedClipboardHistoryLimit(999) == 50,
               "unsupported clipboard history limits fall back to default")
        suite.expect(Defaults.sanitizedMonitorInterval(5) == 5, "valid monitor interval is preserved")
        suite.expect(Defaults.sanitizedMonitorInterval(7) == 2, "invalid monitor interval falls back to default")
        suite.expect(Defaults.sanitizedKeyboardDebounceWindow(80) == 80,
               "valid debounce window is preserved")
        suite.expect(Defaults.sanitizedKeyboardDebounceWindow(1) == 1,
               "sub-5 ms keyboard debounce windows are preserved")
        suite.expect(Defaults.sanitizedKeyboardDebounceWindow(3) == 3,
               "magnetic-keyboard debounce windows below 5 ms stay available")
        suite.expect(Defaults.sanitizedKeyboardDebounceWindow(999) == Defaults.defaultKeyboardDebounceWindowMs,
               "invalid debounce window falls back to default")
        suite.expect(Defaults.sanitizedMenuBarLabelStyle("classic") == "classic", "valid label style is preserved")
        suite.expect(Defaults.sanitizedMenuBarLabelStyle("bad") == "compact", "invalid label style falls back to compact")
        suite.expect(Defaults.sanitizedMenuBarMemoryStyle("percent") == "percent", "percent memory style is preserved")
        suite.expect(Defaults.sanitizedMenuBarMemoryStyle("dot") == "dot", "valid memory style is preserved")
        suite.expect(Defaults.sanitizedMenuBarMemoryStyle("both") == "both", "combined memory style is preserved")
        suite.expect(Defaults.sanitizedMenuBarMemoryStyle("bad") == "percent", "invalid memory style falls back to percent")
        suite.expect(Defaults.sanitizedMenuBarMetricOrder("cpu,gpu,memory,network,battery,power")
               == ["cpu", "gpu", "memory", "network", "battery", "power",
                   "cpuTemperature", "gpuTemperature", "batteryTime", "batteryTemperature", "peripheralBattery", "diskUsage", "diskActivity", "connectedDevices", "fanSpeed"],
               "menu bar metric order appends temperature sensors without rewriting existing saved order")
        suite.expect(Defaults.sanitizedMenuBarMetricOrder("temperature,cpu,cpu,bad")
               == ["cpuTemperature", "gpuTemperature", "batteryTemperature",
                   "cpu", "gpu", "memory", "battery", "batteryTime", "peripheralBattery", "network", "diskUsage", "diskActivity", "connectedDevices", "power", "fanSpeed"],
               "menu bar metric order migrates the old generic temperature value")
        suite.expect(Defaults.sanitizedBundleIdentifierList([" com.example.One ", "", "com.example.One", "com.example.Two"])
               == ["com.example.One", "com.example.Two"],
               "bundle id lists are trimmed and deduplicated")
        suite.expect(Defaults.sanitizedAutoQuitExceptions(["com.example.One", Defaults.finderBundleIdentifier])
               == [Defaults.finderBundleIdentifier, Defaults.phoneBundleIdentifier, "com.example.One"],
               "Finder and Phone are mandatory in the auto-quit exception list")
        suite.expect(Defaults.sanitizedAutoQuitDockApps([
            " com.example.One ", "", "\n", "com.example.One", "com.example.Two",
            Defaults.finderBundleIdentifier, " \(Defaults.phoneBundleIdentifier) ",
        ]) == ["com.example.One", "com.example.Two"],
               "menu bar opt-ins are trimmed and deduplicated without permitting mandatory exceptions")
        suite.expect(AutoQuitSupport.isExcepted(bundleIdentifier: "com.example.direct",
                                          bundleURL: nil,
                                          exceptions: ["com.example.direct"]),
               "AutoQuit recognizes a direct bundle identifier exception")
        suite.expect(AutoQuitSupport.isExcepted(
            bundleIdentifier: "com.parallels.winapp.0123456789abcdef.guest",
            bundleURL: nil,
            exceptions: ["com.parallels.desktop.console"]
        ), "AutoQuit extends a guest-window host exception to its generated app helpers")
        suite.expect(!AutoQuitSupport.isExcepted(
            bundleIdentifier: "com.parallels.winapp.0123456789abcdef.guest",
            bundleURL: nil,
            exceptions: ["com.example.unrelated"]
        ), "AutoQuit does not protect a generated guest app without its host exception")
        let outerApp = FileManager.default.temporaryDirectory
            .appendingPathComponent("VorssaintAutoQuitTests-\(UUID().uuidString)")
            .appendingPathComponent("Container.app")
        let nestedApp = outerApp.appendingPathComponent("Contents/MacOS/WindowHost.app")
        try? FileManager.default.createDirectory(at: nestedApp.appendingPathComponent("Contents"),
                                                 withIntermediateDirectories: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": "com.example.container"])
            .write(to: outerApp.appendingPathComponent("Contents/Info.plist"), atomically: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": "com.example.window-host", "LSUIElement": true])
            .write(to: nestedApp.appendingPathComponent("Contents/Info.plist"), atomically: true)
        suite.expect(AutoQuitSupport.isExcepted(bundleIdentifier: "com.example.window-host",
                                          bundleURL: nestedApp,
                                          exceptions: ["com.example.container"]),
               "AutoQuit extends an outer app exception to its bundled window host")
        suite.expect(!AutoQuitSupport.isExcepted(bundleIdentifier: "com.example.window-host",
                                           bundleURL: nestedApp,
                                           exceptions: ["com.example.unrelated"]),
               "AutoQuit does not extend unrelated exceptions to a bundled window host")
        let dependentApp = outerApp.appendingPathComponent("Contents/Hosted.app")
        try? FileManager.default.createDirectory(at: dependentApp.appendingPathComponent("Contents"),
                                                 withIntermediateDirectories: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": "com.example.dependent",
                                  "CrBundleIdentifier": "com.example.host"])
            .write(to: dependentApp.appendingPathComponent("Contents/Info.plist"), atomically: true)
        suite.expect(AutoQuitSupport.hasDependentApplication(hostBundleIdentifier: "com.example.host",
                                                       applicationBundleURLs: [dependentApp]),
               "AutoQuit keeps a host running while a declared dependent app is open")
        suite.expect(!AutoQuitSupport.hasDependentApplication(hostBundleIdentifier: "com.example.unrelated",
                                                        applicationBundleURLs: [dependentApp]),
               "AutoQuit does not protect an unrelated host")
        func agentBundle(_ name: String, _ info: [String: Any]) -> URL {
            let url = outerApp.deletingLastPathComponent().appendingPathComponent("\(name).app")
            try? FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"),
                                                     withIntermediateDirectories: true)
            NSDictionary(dictionary: info).write(to: url.appendingPathComponent("Contents/Info.plist"), atomically: true)
            return url
        }
        let menuBarApp = agentBundle("MenuBar", ["LSUIElement": true])
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: menuBarApp, isInDock: false),
               "AutoQuit leaves a menu bar app running when its settings window closes")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: menuBarApp, isInDock: true),
               "AutoQuit protects an unselected menu bar app while it is still in the Dock")
        suite.expect(!AutoQuitSupport.isBackgroundApp(bundleURL: menuBarApp, isInDock: true,
                                                      allowsMenuBarQuit: true),
               "an explicit opt-in removes the menu bar exemption only while the app is in the Dock")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: menuBarApp, isInDock: false,
                                                     allowsMenuBarQuit: true),
               "an opted-in menu bar app is protected again after it leaves the Dock")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("MenuBarString", ["LSUIElement": "1"]),
                                                     isInDock: false),
               "AutoQuit reads a string LSUIElement the way Launch Services does")
        suite.expect(!AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("DockMenuBarString", ["LSUIElement": "1"]),
                                                      isInDock: true, allowsMenuBarQuit: true),
               "a string-valued menu bar declaration accepts an explicit Dock opt-in")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("Daemon", ["LSBackgroundOnly": true]),
                                                     isInDock: false),
               "AutoQuit leaves a background-only app running")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("DockDaemon", ["LSBackgroundOnly": true]),
                                                     isInDock: true, allowsMenuBarQuit: true),
               "AutoQuit preserves the background-only exemption even with a Dock opt-in")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("DockDaemonString", ["LSBackgroundOnly": "1"]),
                                                     isInDock: true, allowsMenuBarQuit: true),
               "AutoQuit preserves string-valued background-only declarations in the Dock")
        suite.expect(AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("BothFlags", ["LSUIElement": true,
                                                                                       "LSBackgroundOnly": true]),
                                                     isInDock: true, allowsMenuBarQuit: true),
               "background-only protection takes precedence over the optional Dock icon")
        suite.expect(!AutoQuitSupport.isBackgroundApp(bundleURL: agentBundle("Regular", ["LSUIElement": false]),
                                                      isInDock: false),
               "AutoQuit still quits a regular app when its last window closes")
        suite.expect(!AutoQuitSupport.isBackgroundApp(bundleURL: nil, isInDock: false),
               "AutoQuit treats a process without a bundle as a regular app")
        suite.expect(AutoQuitSupport.canAllowMenuBarQuit(bundleURL: menuBarApp)
                && AutoQuitSupport.canAllowMenuBarQuit(bundleURL: agentBundle("PickerMenuBarString", ["LSUIElement": "1"])),
               "the menu bar opt-in picker accepts boolean and string agent declarations")
        suite.expect(!AutoQuitSupport.canAllowMenuBarQuit(bundleURL: nil)
                && !AutoQuitSupport.canAllowMenuBarQuit(bundleURL: agentBundle("PickerRegular", [:]))
                && !AutoQuitSupport.canAllowMenuBarQuit(bundleURL: agentBundle("PickerFalseAgent", ["LSUIElement": false]))
                && !AutoQuitSupport.canAllowMenuBarQuit(bundleURL: agentBundle("PickerDaemon", ["LSBackgroundOnly": true]))
                && !AutoQuitSupport.canAllowMenuBarQuit(bundleURL: agentBundle("PickerBothFlags", ["LSUIElement": true,
                                                                                                          "LSBackgroundOnly": "1"])),
               "the menu bar opt-in picker excludes unidentified, regular and background-only apps")

        let menuBarID = "com.example.menu-bar"
        func menuBarIsExempt(isInDock: Bool = true,
                             exceptions: [String] = [],
                             dockApps: [String] = []) -> Bool {
            AutoQuitSupport.isQuitExempt(bundleIdentifier: menuBarID,
                                         bundleURL: menuBarApp,
                                         isInDock: isInDock,
                                         exceptions: exceptions,
                                         dockApps: dockApps)
        }
        // The production decision must protect an unselected app throughout
        // a delayed return to the menu bar, including when watching begins
        // with its settings window already open and its Dock icon present.
        suite.expect([true, true, true, false].allSatisfy { menuBarIsExempt(isInDock: $0) },
               "an unselected menu bar app stays protected regardless of when it drops its Dock icon")
        suite.expect(!menuBarIsExempt(dockApps: [menuBarID]),
               "the production decision permits a selected menu bar app that remains in the Dock")
        suite.expect(menuBarIsExempt(isInDock: false, dockApps: [menuBarID]),
               "the production decision rechecks a selected app's current Dock policy")
        suite.expect(menuBarIsExempt(dockApps: ["com.example.other", menuBarID + ".helper"]),
               "a menu bar opt-in matches the exact app identifier, not another app or a prefix")
        var selectedDockApps = [menuBarID]
        let exemptBeforeRemoval = menuBarIsExempt(dockApps: selectedDockApps)
        selectedDockApps.removeAll()
        suite.expect(!exemptBeforeRemoval && menuBarIsExempt(dockApps: selectedDockApps),
               "removing a Dock opt-in restores protection on the next decision")
        suite.expect(menuBarIsExempt(exceptions: [menuBarID], dockApps: [menuBarID]),
               "an explicit keep-running exception takes precedence over a Dock opt-in")
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: nil,
                                                 bundleURL: menuBarApp,
                                                 isInDock: true,
                                                 exceptions: [],
                                                 dockApps: [menuBarID]),
               "a menu bar app without a known identifier cannot inherit another app's opt-in")
        for bundleID in Defaults.mandatoryAutoQuitExceptionBundleIDs {
            suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: bundleID,
                                                     bundleURL: nil,
                                                     isInDock: true,
                                                     exceptions: [],
                                                     dockApps: [bundleID]),
                   "a raw Dock opt-in never bypasses mandatory protection for \(bundleID)")
        }
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: "com.example.window-host",
                                                 bundleURL: nestedApp,
                                                 isInDock: true,
                                                 exceptions: [],
                                                 dockApps: ["com.example.container"]),
               "opting in an outer app does not opt in its menu bar helper")
        suite.expect(!AutoQuitSupport.isQuitExempt(bundleIdentifier: "com.example.window-host",
                                                  bundleURL: nestedApp,
                                                  isInDock: true,
                                                  exceptions: [],
                                                  dockApps: ["com.example.window-host"]),
               "a menu bar helper can be opted in by its own exact identifier")
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: "com.example.window-host",
                                                 bundleURL: nestedApp,
                                                 isInDock: true,
                                                 exceptions: ["com.example.container"],
                                                 dockApps: ["com.example.window-host"]),
               "an outer app's keep-running exception still protects an opted-in helper")
        let guestAppID = "com.parallels.winapp.0123456789abcdef.guest"
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: guestAppID,
                                                 bundleURL: menuBarApp,
                                                 isInDock: true,
                                                 exceptions: ["com.parallels.desktop.console"],
                                                 dockApps: [guestAppID]),
               "a guest-window host exception still protects an opted-in guest app")
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: guestAppID,
                                                 bundleURL: menuBarApp,
                                                 isInDock: true,
                                                 exceptions: [],
                                                 dockApps: ["com.parallels.desktop.console"]),
               "opting in a guest-window host does not opt in its generated menu bar apps")
        let regularApp = agentBundle("RegularDecision", [:])
        suite.expect([false, true].allSatisfy {
            !AutoQuitSupport.isQuitExempt(bundleIdentifier: "com.example.regular",
                                          bundleURL: regularApp,
                                          isInDock: $0,
                                          exceptions: [],
                                          dockApps: [])
        }, "apps without a background declaration remain eligible with or without a Dock icon")
        suite.expect(AutoQuitSupport.isQuitExempt(bundleIdentifier: "com.example.daemon",
                                                 bundleURL: agentBundle("DaemonDecision", ["LSBackgroundOnly": true]),
                                                 isInDock: true,
                                                 exceptions: [],
                                                 dockApps: ["com.example.daemon"]),
               "the production decision preserves background-only protection for an opted-in app")
        try? FileManager.default.removeItem(at: outerApp.deletingLastPathComponent())
        suite.expect(!AutoQuitSupport.shouldScheduleWindowCheck(for: .appDeactivated,
                                                          hasRecentCloseRequest: false),
               "AutoQuit does not treat app deactivation as a window close")
        suite.expect(!AutoQuitSupport.shouldScheduleWindowCheck(for: .appActivated,
                                                          hasRecentCloseRequest: false),
               "AutoQuit does not treat app activation as a window close")
        suite.expect(!AutoQuitSupport.shouldScheduleWindowCheck(for: .mainWindowChanged,
                                                          hasRecentCloseRequest: false),
               "AutoQuit does not treat main window changes as a window close")
        suite.expect(!AutoQuitSupport.shouldScheduleWindowCheck(for: .focusedWindowChanged,
                                                          hasRecentCloseRequest: false),
               "AutoQuit does not treat focused window changes as a window close")
        suite.expect(AutoQuitSupport.shouldScheduleWindowCheck(for: .windowDestroyed,
                                                         hasRecentCloseRequest: false),
               "AutoQuit checks windows after a destroyed window")
        suite.expect(!AutoQuitSupport.shouldScheduleWindowCheck(for: .appHidden,
                                                          hasRecentCloseRequest: false),
               "AutoQuit ignores hidden apps without a recent close request")
        suite.expect(AutoQuitSupport.shouldScheduleWindowCheck(for: .appHidden,
                                                         hasRecentCloseRequest: true),
               "AutoQuit checks hidden apps after a recent close request")
        suite.expect(AutoQuitSupport.isCommandW(keyCode: 13, command: true, control: false),
               "AutoQuit treats Command W as a close request")
        suite.expect(!AutoQuitSupport.isCommandW(keyCode: 18, command: true, control: true),
               "AutoQuit does not treat Control number Space switching as a close request")

        // Traffic light centers measured on macOS 27, in points from the
        // window's top left: title bar, compact and unified toolbar, linked
        // against the current SDK and stamped with the macOS 15 one. Expanded
        // toolbars and full-size content repeat the title bar or the unified
        // toolbar. Each dot is 7 pt in radius. Without Accessibility the
        // click's place is all there is, and a minimize taken for the last
        // close quit Premiere Pro with its project open (#3249).
        let trafficLightLayouts: [(name: String, close: CGPoint, others: [CGPoint])] = [
            ("title bar", CGPoint(x: 16, y: 16), [CGPoint(x: 39, y: 16), CGPoint(x: 62, y: 16)]),
            ("compact toolbar", CGPoint(x: 19, y: 20), [CGPoint(x: 42, y: 20), CGPoint(x: 65, y: 20)]),
            ("unified toolbar", CGPoint(x: 26, y: 26), [CGPoint(x: 49, y: 26), CGPoint(x: 72, y: 26)]),
            ("macOS 15 title bar", CGPoint(x: 16, y: 14), [CGPoint(x: 36, y: 14), CGPoint(x: 56, y: 14)]),
            ("macOS 15 compact toolbar", CGPoint(x: 19, y: 19), [CGPoint(x: 39, y: 19), CGPoint(x: 59, y: 19)]),
            ("macOS 15 unified toolbar", CGPoint(x: 26, y: 26), [CGPoint(x: 46, y: 26), CGPoint(x: 66, y: 26)]),
        ]
        let trafficLightWindow = CGRect(x: -1200, y: 300, width: 800, height: 500)
        func isOnCloseButton(_ point: CGPoint) -> Bool {
            let click = CGPoint(x: trafficLightWindow.minX + point.x, y: trafficLightWindow.minY + point.y)
            return WindowServerSupport.contains(click, inCloseButtonOf: trafficLightWindow)
        }
        // Plain loops and typed steps: Swift 6.0.3 cannot type-check nested
        // stride closures with this arithmetic in time.
        func dotPoints(around center: CGPoint, radius: CGFloat) -> [CGPoint] {
            var points: [CGPoint] = []
            var x: CGFloat = -radius
            while x <= radius {
                var y: CGFloat = -radius
                while y <= radius {
                    let distanceSquared: CGFloat = x * x + y * y
                    if distanceSquared <= radius * radius {
                        points.append(CGPoint(x: center.x + x, y: center.y + y))
                    }
                    y += 0.25
                }
                x += 0.25
            }
            return points
        }
        var otherButtonsTakenForClose: [String] = []
        var closeButtonsMissed: [String] = []
        for layout in trafficLightLayouts {
            for other in layout.others where dotPoints(around: other, radius: 7).contains(where: isOnCloseButton) {
                otherButtonsTakenForClose.append(layout.name)
            }
            let dot: [CGPoint] = dotPoints(around: layout.close, radius: 7)
            let countedShare: Double = Double(dot.filter(isOnCloseButton).count) / Double(dot.count)
            let centerCounts: Bool = dotPoints(around: layout.close, radius: 4).allSatisfy(isOnCloseButton)
            if !centerCounts || countedShare < 0.9 {
                closeButtonsMissed.append(layout.name)
            }
        }
        suite.expect(otherButtonsTakenForClose.isEmpty,
               "without Accessibility, a click on the minimize or zoom button is never taken for the close button (#3249): \(otherButtonsTakenForClose)")
        suite.expect(closeButtonsMissed.isEmpty,
               "without Accessibility, a click on the close button still counts in every title bar style: \(closeButtonsMissed)")
        suite.expect(!isOnCloseButton(CGPoint(x: 8, y: 40)) && !isOnCloseButton(CGPoint(x: 40, y: 40))
                && !isOnCloseButton(CGPoint(x: 16, y: -2)),
               "a click below the traffic lights, or above the window, is not a close")
        let trafficLightEntry: [String: Any] = [
            kCGWindowBounds as String: ["X": NSNumber(value: Double(trafficLightWindow.minX)),
                                        "Y": NSNumber(value: Double(trafficLightWindow.minY)),
                                        "Width": NSNumber(value: Double(trafficLightWindow.width)),
                                        "Height": NSNumber(value: Double(trafficLightWindow.height))] as [String: Any],
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowOwnerPID as String: NSNumber(value: 1001),
            kCGWindowNumber as String: NSNumber(value: 11),
        ]
        let minimizeClick = CGPoint(x: trafficLightWindow.minX + 39, y: trafficLightWindow.minY + 16)
        let minimizeClickCandidate = WindowServerSupport.trafficLightCandidate(
            in: [trafficLightEntry], at: minimizeClick, button: .close,
            ownProcessID: 501, pidIsEligible: { _ in true })
        suite.expect(minimizeClickCandidate?.frame == trafficLightWindow,
               "a traffic light click carries the window's frame, so the close button's place can be judged")
        suite.expect(AutoQuitSupport.isWindowButtonOtherThanClose(subrole: kAXMinimizeButtonSubrole)
                && AutoQuitSupport.isWindowButtonOtherThanClose(subrole: kAXZoomButtonSubrole)
                && AutoQuitSupport.isWindowButtonOtherThanClose(subrole: kAXFullScreenButtonSubrole),
               "a click Accessibility names as the minimize, zoom or full screen button is never a close")
        suite.expect(!AutoQuitSupport.isWindowButtonOtherThanClose(subrole: kAXCloseButtonSubrole)
                && !AutoQuitSupport.isWindowButtonOtherThanClose(subrole: nil),
               "the close button, or an element without a subrole, is left to the close button checks")
        // One probe window's tags on macOS 27.2, read from another process:
        // on screen, minimizing and minimized, then restored or closed with
        // orderOut (the same tags). Then Terminal's minimized window, and a
        // window hidden along with its app.
        suite.expect(SpaceHopSupport.isMinimized(windowTags: 0x1300000100482201)
                && SpaceHopSupport.isMinimized(windowTags: 0x1300000100480201)
                && SpaceHopSupport.isMinimized(windowTags: 0x1300000100480001),
               "a window minimizing or minimized into the Dock carries the window server's minimized tag")
        suite.expect(!SpaceHopSupport.isMinimized(windowTags: 0x300000100482201)
                && !SpaceHopSupport.isMinimized(windowTags: 0x300000100480201)
                && !SpaceHopSupport.isMinimized(windowTags: 0x208100480201),
               "a window on screen, restored, closed or hidden with its app does not count as minimized")
        // The bridge's window query cannot run here, so its answer must go
        // through that filter, and only on macOS 26 and later.
        let minimizedBody = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Switcher/SpaceWindowBridge.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "static func isMinimized(_ windowID: CGWindowID) -> Bool? {\n")
            .dropFirst().first?
            .components(separatedBy: "\n    }\n").first?
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        suite.expect(minimizedBody == [
            "guard #available(macOS 26.0, *) else { return false }",
            "guard let windows = windowTags(of: [windowID]) else { return nil }",
            "guard let tags = windows[windowID] else { return false }",
            "guard tags != 0 else { return nil }",
            "return SpaceHopSupport.isMinimized(windowTags: tags)"],
               "the bridge preserves unknown minimized states and reads available tags through the tested filter")
        suite.expect(AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: true,
                                                          appIsTerminated: false,
                                                          appIsExcepted: false,
                                                          appIsHidden: false,
                                                          hiddenByCloseRequest: false,
                                                          hasKnownMinimizedWindow: false,
                                                          hasUserFacingWindow: false),
               "AutoQuit can quit when an app that had windows is now windowless")
        suite.expect(!AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: false,
                                                           appIsTerminated: false,
                                                           appIsExcepted: false,
                                                           appIsHidden: false,
                                                           hiddenByCloseRequest: false,
                                                           hasKnownMinimizedWindow: false,
                                                           hasUserFacingWindow: false),
               "AutoQuit does not quit apps that started windowless")
        suite.expect(!AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: true,
                                                           appIsTerminated: false,
                                                           appIsExcepted: true,
                                                           appIsHidden: false,
                                                           hiddenByCloseRequest: false,
                                                           hasKnownMinimizedWindow: false,
                                                           hasUserFacingWindow: false),
               "AutoQuit keeps excepted apps running")
        suite.expect(!AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: true,
                                                           appIsTerminated: false,
                                                           appIsExcepted: false,
                                                           appIsHidden: true,
                                                           hiddenByCloseRequest: false,
                                                           hasKnownMinimizedWindow: false,
                                                           hasUserFacingWindow: false),
               "AutoQuit keeps hidden apps running without explicit close intent")
        suite.expect(!AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: true,
                                                           appIsTerminated: false,
                                                           appIsExcepted: false,
                                                           appIsHidden: false,
                                                           hiddenByCloseRequest: false,
                                                           hasKnownMinimizedWindow: true,
                                                           hasUserFacingWindow: false),
               "AutoQuit keeps apps running when a minimized window is known")
        suite.expect(!AutoQuitSupport.shouldQuitAfterWindowCheck(hadWindows: true,
                                                           appIsTerminated: false,
                                                           appIsExcepted: false,
                                                           appIsHidden: false,
                                                           hiddenByCloseRequest: false,
                                                           hasKnownMinimizedWindow: false,
                                                           hasUserFacingWindow: true),
               "AutoQuit keeps apps with user-facing windows running")
        suite.expect(AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [4],
                                                            visibleSpaces: [3]),
               "a window parked on another Space keeps its app running")
        suite.expect(!AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [3],
                                                             visibleSpaces: [3]),
               "a window the app hid on the Space in front does not keep it running")
        suite.expect(!AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [],
                                                             visibleSpaces: [3])
                && !AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [],
                                                                 visibleSpaces: nil),
               "a confirmed surface without a Space lets its app quit even when topology is unavailable (#2696)")
        suite.expect(AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: nil,
                                                                visibleSpaces: [3])
                && AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: nil,
                                                                visibleSpaces: nil),
               "a failed window Space query never proves that an off-screen window was closed")
        suite.expect(AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [3],
                                                            visibleSpaces: nil)
                && AutoQuitSupport.offscreenWindowKeepsAppAlive(windowSpaces: [3],
                                                                visibleSpaces: []),
               "an assigned window keeps its app running when visible Spaces are unknown")

        func windowRole(layer: Int = 0,
                        alpha: Double = 1,
                        width: Double = 600,
                        height: Double = 400,
                        isOnScreen: Bool = true,
                        isAppsOwnWindow: Bool = true,
                        beforeQuit: Bool) -> AutoQuitSupport.WindowServerWindowRole {
            AutoQuitSupport.windowServerWindowRole(layer: layer,
                                                   alpha: alpha,
                                                   width: width,
                                                   height: height,
                                                   isOnScreen: isOnScreen,
                                                   isAppsOwnWindow: isAppsOwnWindow,
                                                   countsEverythingShown: beforeQuit)
        }
        let floatingLayer = Int(CGWindowLevelForKey(.floatingWindow))
        let modalPanelLayer = Int(CGWindowLevelForKey(.modalPanelWindow))
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        let screenSaverLayer = Int(CGWindowLevelForKey(.screenSaverWindow))
        let shieldingLayer = Int(CGShieldingWindowLevel())
        suite.expect(windowRole(beforeQuit: false) == .shownOnScreen
                && windowRole(beforeQuit: true) == .shownOnScreen,
               "a normal window on screen keeps its app running")
        suite.expect(windowRole(isOnScreen: false, beforeQuit: false) == .normalWindowOffScreen
                && windowRole(isOnScreen: false, beforeQuit: true) == .normalWindowOffScreen,
               "a normal window off screen is still judged by its Space")
        suite.expect(windowRole(layer: floatingLayer, width: 913, height: 696, beforeQuit: true) == .shownOnScreen,
               "a screen recorder's floating control bar keeps the app running (#2941)")
        suite.expect(windowRole(layer: modalPanelLayer, beforeQuit: true) == .shownOnScreen,
               "a modal panel on screen keeps the app running")
        suite.expect(windowRole(layer: screenSaverLayer, width: 1470, height: 956, beforeQuit: true) == .shownOnScreen
                && windowRole(layer: shieldingLayer, width: 1470, height: 956, beforeQuit: true) == .shownOnScreen,
               "a slideshow covering the screen above the menu bar keeps the app running (#1721, #2013)")
        suite.expect(windowRole(width: 880, height: 448, isAppsOwnWindow: false, beforeQuit: true) == .shownOnScreen,
               "an Open panel drawn by a helper for the app keeps it running (#1869)")
        suite.expect(windowRole(layer: floatingLayer, beforeQuit: false) == .unrelated
                && windowRole(isAppsOwnWindow: false, beforeQuit: false) == .unrelated,
               "deciding whether an app had a window still reads only its normal windows")
        suite.expect(windowRole(layer: floatingLayer, isOnScreen: false, beforeQuit: true) == .unrelated
                && windowRole(isOnScreen: false, isAppsOwnWindow: false, beforeQuit: true) == .unrelated,
               "a palette the app hid, or a helper window off screen, does not keep the app running")
        suite.expect(windowRole(layer: statusLayer, width: 30, height: 24, beforeQuit: true) == .unrelated,
               "a menu bar item does not keep its app running")
        suite.expect(windowRole(layer: floatingLayer, alpha: 0, beforeQuit: true) == .unrelated
                && windowRole(alpha: 0, beforeQuit: true) == .unrelated,
               "a fully transparent window does not keep its app running")
        suite.expect(windowRole(layer: Int(CGWindowLevelForKey(.desktopWindow)), beforeQuit: true) == .unrelated,
               "a window at the desktop's level does not keep its app running")

        // The whole check over a window list, as the service runs it, with the
        // responsibility and Space lookups faked and counted.
        let appPID: pid_t = 100
        let helperPID: pid_t = 200
        let otherAppPID: pid_t = 300
        func listedWindow(owner: pid_t = appPID,
                          id: CGWindowID = 1,
                          layer: Int = 0,
                          width: Double = 600,
                          height: Double = 400,
                          isOnScreen: Bool = true,
                          title: String = "Document") -> [String: Any] {
            var window: [String: Any] = [
                kCGWindowOwnerPID as String: NSNumber(value: owner),
                kCGWindowNumber as String: NSNumber(value: id),
                kCGWindowLayer as String: NSNumber(value: layer),
                kCGWindowAlpha as String: NSNumber(value: 1.0),
                kCGWindowBounds as String: ["X": NSNumber(value: 0.0), "Y": NSNumber(value: 0.0),
                                            "Width": NSNumber(value: width), "Height": NSNumber(value: height)],
                kCGWindowName as String: title,
            ]
            // The window server leaves the key out for a window off screen.
            if isOnScreen { window[kCGWindowIsOnscreen as String] = NSNumber(value: true) }
            return window
        }
        func windowListCheck(_ windows: [[String: Any]],
                             beforeQuit: Bool = true,
                             drawingForApp: Set<pid_t> = [],
                             minimizedWindows: Set<CGWindowID> = [],
                             unknownMinimizedWindows: Set<CGWindowID> = [],
                             windowSpaces: [CGWindowID: [UInt64]] = [:],
                             visibleSpaces: Set<UInt64>? = [3])
            -> (keepsApp: Bool, drawLookups: [pid_t], spaceLookups: Int) {
            var drawLookups: [pid_t] = []
            var spaceLookups = 0
            let keepsApp = AutoQuitSupport.windowListHasUserWindow(
                windows,
                pid: appPID,
                countsEverythingShown: beforeQuit,
                processDrawsForApp: { drawLookups.append($0); return drawingForApp.contains($0) },
                windowIsMinimized: { unknownMinimizedWindows.contains($0) ? nil : minimizedWindows.contains($0) },
                visibleSpaces: { spaceLookups += 1; return visibleSpaces },
                windowSpaces: { windowSpaces[$0] })
            return (keepsApp, drawLookups, spaceLookups)
        }
        let ownWindowCheck = windowListCheck([listedWindow()])
        suite.expect(ownWindowCheck.keepsApp && ownWindowCheck.drawLookups.isEmpty
                && ownWindowCheck.spaceLookups == 0,
               "the app's own window on screen keeps it running without asking about helpers or Spaces")
        let openPanelCheck = windowListCheck([listedWindow(owner: helperPID, width: 880, height: 448)],
                                             drawingForApp: [helperPID])
        suite.expect(openPanelCheck.keepsApp && openPanelCheck.drawLookups == [helperPID],
               "a helper's window on screen keeps the app running when the helper draws for it (#1869)")
        suite.expect(!windowListCheck([listedWindow(owner: helperPID, width: 880, height: 448)]).keepsApp,
               "another process's window on screen does not keep the app running when it does not draw for it")
        let helperBeforeEligibility = windowListCheck([listedWindow(owner: helperPID)],
                                                      beforeQuit: false,
                                                      drawingForApp: [helperPID])
        suite.expect(!helperBeforeEligibility.keepsApp && helperBeforeEligibility.drawLookups.isEmpty,
               "deciding whether an app had a window never reads another process's windows")
        let repeatedHelperCheck = windowListCheck([
            listedWindow(owner: helperPID, id: 1),
            listedWindow(owner: otherAppPID, id: 2),
            listedWindow(owner: helperPID, id: 3),
        ])
        suite.expect(!repeatedHelperCheck.keepsApp && repeatedHelperCheck.drawLookups == [helperPID, otherAppPID],
               "each other process is asked once per check whether it draws for the app")
        let otherAppOffScreen = windowListCheck([listedWindow(owner: otherAppPID, id: 7, isOnScreen: false)],
                                                windowSpaces: [7: [4]])
        suite.expect(!otherAppOffScreen.keepsApp && otherAppOffScreen.spaceLookups == 0,
               "another app's normal window on another Space never keeps this app running")
        suite.expect(windowListCheck([listedWindow(id: 7, isOnScreen: false)], windowSpaces: [7: [4]]).keepsApp,
               "the app's own window on another Space keeps it running")
        // Mail and Xcode can retain normal-sized off-screen surfaces after
        // their last window closes (#2696). A successful empty Space answer
        // must not be confused with an unanswered query or depend on a title.
        for title in ["Document", ""] {
            let residuals = [(420.0, 632.0), (1018.0, 600.0), (800.0, 800.0), (500.0, 500.0)]
                .enumerated().map { index, size in
                    listedWindow(id: CGWindowID(index + 10), width: size.0, height: size.1,
                                 isOnScreen: false, title: title)
                }
            let noSpaces: [CGWindowID: [UInt64]] = [10: [], 11: [], 12: [], 13: []]
            suite.expect(!windowListCheck(residuals, windowSpaces: noSpaces).keepsApp
                    && !windowListCheck(residuals, windowSpaces: noSpaces, visibleSpaces: nil).keepsApp,
                   "closed surfaces with no Space do not keep their app running, title: '\(title)' (#2696)")
            suite.expect(windowListCheck(residuals, windowSpaces: [10: [], 11: [], 12: []]).keepsApp,
                   "one failed Space query among confirmed leftovers keeps the app running, title: '\(title)'")
            suite.expect(windowListCheck(residuals, windowSpaces: [10: [], 11: [], 12: [], 13: [4]]).keepsApp,
                   "one real window on another Space among leftovers keeps the app running, title: '\(title)'")
            suite.expect(windowListCheck(residuals, minimizedWindows: [13], windowSpaces: noSpaces).keepsApp,
                   "a minimized window keeps the app running even with an empty Space answer, title: '\(title)'")
            suite.expect(windowListCheck(residuals, unknownMinimizedWindows: [13], windowSpaces: noSpaces).keepsApp,
                   "an unknown minimized state prevents discarding a surface with no Space, title: '\(title)'")
        }
        var windowWithoutTitle = listedWindow(id: 7, isOnScreen: false)
        windowWithoutTitle.removeValue(forKey: kCGWindowName as String)
        suite.expect(windowListCheck([windowWithoutTitle]).keepsApp
                && windowListCheck([windowWithoutTitle], windowSpaces: [7: [4]]).keepsApp
                && windowListCheck([windowWithoutTitle], windowSpaces: [7: [4]], visibleSpaces: nil).keepsApp,
               "unavailable window titles never turn an unknown or parked window into a closed one")
        suite.expect(windowListCheck([windowWithoutTitle], unknownMinimizedWindows: [7],
                                     windowSpaces: [7: [3]]).keepsApp,
               "unavailable minimized tags protect a window on the current Space when AX cannot see it")
        let hiddenWindowsCheck = windowListCheck([
            listedWindow(id: 7, isOnScreen: false),
            listedWindow(id: 8, isOnScreen: false),
        ], windowSpaces: [7: [3], 8: [3]])
        suite.expect(!hiddenWindowsCheck.keepsApp && hiddenWindowsCheck.spaceLookups == 1,
               "windows the app hid on the Space in front let it quit, and the Spaces showing are asked once")
        // Before macOS 26, a minimized B looks just like a surface left
        // behind by closing A, on either display's visible Space.
        typealias Evidence = AutoQuitSupport.WindowEvidence
        let older = NSObject()
        let newer = NSObject()
        for id: CGWindowID? in [nil, 7] {
            var tracked = AutoQuitSupport.MinimizedWindows<NSObject>()
            tracked.record(older, id: id)
            tracked.record(newer, id: id)
            tracked.remove(older)
            tracked.remove(older)
            suite.expect(tracked.contains(newer) && !tracked.contains(older),
                   "a delayed destroy cannot clear another minimized window with a missing or reused number")
            tracked.record(newer, id: 8)
            tracked.remove(newer)
            suite.expect(tracked.entries.isEmpty,
                   "a minimized window stays removable after its number becomes available or changes")
        }
        // A closes between checks. The next list omits minimized B, so the
        // first check must have reached B even though A already vetoed it.
        for first in [Evidence.present, .uncertain] {
            var minimized: Set<CGWindowID> = [8]
            let initial = Evidence.scan(status: .success, listed: [CGWindowID(8), 7],
                                        fallback: { _, _ in nil }) { id, evidence in
                if id == 7 { minimized.insert(id) }
                evidence = id == 8 ? first : .present
            }
            minimized.remove(8)
            suite.expect(initial.keepsAppAlive { _ in false }
                    && !AutoQuitSupport.shouldQuitAfterWindowCheck(
                        hadWindows: true, appIsTerminated: false, appIsExcepted: false,
                        appIsHidden: false, hiddenByCloseRequest: false,
                        hasKnownMinimizedWindow: !minimized.isEmpty, hasUserFacingWindow: false),
                   "a prior veto must not hide a later minimized window from the next check")
        }
        var fallbacks: [Int] = []
        let failedList = Evidence.scan(status: .cannotComplete, listed: [Int]?.none, fallback: { attribute, _ in
            attribute == kAXMainWindowAttribute as String ? 1 : 2
        }) { window, _ in fallbacks.append(window) }
        suite.expect(fallbacks == [1, 2] && failedList.keepsAppAlive { _ in false },
               "a failed list still collects both fallback windows without authorizing a quit")
        let restored = listedWindow(id: 7)
        func confirmsRestore(_ window: [String: Any], tag: Bool? = false) -> Bool {
            AutoQuitSupport.confirmsRestore(windowID: 7, pid: appPID, windows: [window], minimized: tag)
        }
        suite.expect(confirmsRestore(restored) && !confirmsRestore(restored, tag: nil)
                && !confirmsRestore(restored, tag: true)
                && !confirmsRestore(listedWindow(id: 7, isOnScreen: false))
                && !confirmsRestore(listedWindow(owner: helperPID, id: 7))
                && !confirmsRestore(listedWindow(id: 8)),
               "a missed restore needs the same visible window and no conflicting or unknown minimized tag")
        let emptyList = Evidence(status: .success, decodedList: true)
        let unsupported = Evidence(status: .attributeUnsupported, decodedList: false)
        var serverReads = 0
        func keepsAfterClose(_ evidence: Evidence, spaces: [UInt64], hasTags: Bool = false) -> Bool {
            evidence.keepsAppAlive { requireTag in
                serverReads += 1
                return windowListCheck([listedWindow(id: 7, isOnScreen: false)],
                                       unknownMinimizedWindows: requireTag && !hasTags ? [7] : [],
                                       windowSpaces: [7: spaces], visibleSpaces: [3, 4]).keepsApp
            }
        }
        for evidence in [Evidence(status: .cannotComplete, decodedList: false),
                         Evidence(status: .success, decodedList: false), .present] {
            suite.expect(keepsAfterClose(evidence, spaces: [3]) && serverReads == 0,
                   "an incomplete read or a remaining AX window vetoes quitting before scanning the server")
        }
        for spaces: [UInt64] in [[3], [4], []] {
            suite.expect(!keepsAfterClose(emptyList, spaces: spaces)
                    && !keepsAfterClose(emptyList, spaces: spaces, hasTags: true),
                   "a valid empty AX list permits quitting with only a hidden surface (#2696, #4580)")
            suite.expect(keepsAfterClose(unsupported, spaces: spaces)
                    && !keepsAfterClose(unsupported, spaces: spaces, hasTags: true),
                   "without AXWindows only a confirmed non-minimized surface can be discarded")
        }
        suite.expect(keepsAfterClose(emptyList, spaces: [5]) && emptyList.keepsAppAlive { _ in nil },
               "an empty AX list cannot rule out a window on another Space or replace a failed server query")
        for evidence in [unsupported, Evidence(status: .notImplemented, decodedList: false),
                         Evidence(status: .noValue, decodedList: false)] {
            suite.expect(!evidence.keepsAppAlive { _ in windowListCheck([]).keepsApp },
                   "an app without AXWindows can quit when there are no server windows")
            suite.expect(keepsAfterClose(evidence, spaces: [3]),
                   "an app without AXWindows stays open while the server shows a surface it cannot explain")
        }
        var missingID = listedWindow(isOnScreen: false)
        missingID.removeValue(forKey: kCGWindowNumber as String)
        suite.expect(windowListCheck([missingID]).keepsApp && !windowListCheck([missingID], beforeQuit: false).keepsApp,
               "a surface without an ID cannot be confirmed closed")

        func projectWindow(role: String? = "AXLayoutArea", subrole: String? = "AXDialog",
                           minimized: Bool? = true, owner: pid_t? = appPID,
                           bundle: String? = "com.adobe.PremierePro.26") -> Bool? {
            AutoQuitSupport.isStandardWindow(minimized: minimized, role: role, subrole: subrole,
                                            ownerPID: owner, appPID: appPID, bundleIdentifier: bundle)
        }
        suite.expect(projectWindow(role: "AXWindow", bundle: nil) == true && projectWindow() == true,
               "both a minimized window and Premiere's minimized project keep their app running")
        suite.expect(projectWindow(bundle: "com.example.Editor") == false
                && projectWindow(owner: helperPID) == false && projectWindow(role: "AXGroup") == false
                && projectWindow(minimized: false) == false,
               "helpers, unrelated apps and ordinary dialogs do not inherit the minimized project exception")
        suite.expect(projectWindow(role: nil) == nil && projectWindow(minimized: nil) == nil
                && projectWindow(subrole: nil, minimized: false) == nil
                && projectWindow(owner: nil) == nil && projectWindow(bundle: nil) == nil,
               "unreadable window properties are not evidence that the project was closed")
        // A minimized window sits off screen on the Space in front too, so for
        // an app Accessibility cannot read, only the minimized tag keeps
        // minimizing its last window from reading as closing it (#3249).
        suite.expect(windowListCheck([listedWindow(id: 7, isOnScreen: false)],
                                     minimizedWindows: [7], windowSpaces: [7: [3]]).keepsApp
                && windowListCheck([listedWindow(id: 7, isOnScreen: false)], beforeQuit: false,
                                   minimizedWindows: [7], windowSpaces: [7: [3]]).keepsApp,
               "a window minimized into the Dock keeps its app running when Accessibility cannot see it (#3249)")
        suite.expect(!windowListCheck([listedWindow(owner: otherAppPID, id: 7, isOnScreen: false)],
                                      minimizedWindows: [7]).keepsApp,
               "another app's minimized window does not keep this app running")
        suite.expect(!windowListCheck([listedWindow(layer: statusLayer, width: 220, height: 24)]).keepsApp
                && !windowListCheck([listedWindow(owner: helperPID, layer: statusLayer, width: 220, height: 24)],
                                    drawingForApp: [helperPID]).keepsApp,
               "a wide menu bar item does not keep its app running")
        suite.expect(!windowListCheck([listedWindow(layer: floatingLayer)], beforeQuit: false).keepsApp
                && windowListCheck([listedWindow(layer: floatingLayer)]).keepsApp,
               "a floating panel on screen counts only in the check before a quit")

        suite.expect(AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 0,
                                                     listedWindows: 0,
                                                     foundUserWindow: true,
                                                     hadPriorWindows: false),
               "an app the window server still shows a window for is watched again")
        suite.expect(AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 1,
                                                     listedWindows: 2,
                                                     foundUserWindow: true,
                                                     hadPriorWindows: false),
               "a listed window whose notification failed is watched again")
        suite.expect(!AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 2,
                                                       listedWindows: 2,
                                                       foundUserWindow: true,
                                                       hadPriorWindows: false),
               "two registered windows cover the two Accessibility listed windows")
        suite.expect(!AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 1,
                                                       listedWindows: 1,
                                                       foundUserWindow: true,
                                                       hadPriorWindows: false),
               "a registered window is the watch, so nothing is retried")
        suite.expect(AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 0,
                                                     listedWindows: 0,
                                                     foundUserWindow: false,
                                                     hadPriorWindows: false),
               "an app with no window on launch is retried during the initial watch window")
        suite.expect(!AutoQuitSupport.needsWindowWatchRetry(registeredWindows: 0,
                                                       listedWindows: 0,
                                                       foundUserWindow: false,
                                                       hadPriorWindows: true),
               "an app that had prior windows and now closed its last window needs no watch retry")
        suite.expect(AutoQuitSupport.isWindowNotificationRegistered(.success),
               "a window whose notification was accepted is watched")
        suite.expect(AutoQuitSupport.isWindowNotificationRegistered(.notificationAlreadyRegistered),
               "a window already registered on this observer stays watched across refreshes")
        suite.expect(!AutoQuitSupport.isWindowNotificationRegistered(.cannotComplete),
               "a window whose registration was refused is not watched")
        let autoQuitServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/AutoQuit/AutoQuitService.swift",
            encoding: .utf8)) ?? ""
        let autoQuitServiceLines = autoQuitServiceSource.components(separatedBy: "\n")
        func autoQuitServiceCodeLines(containing fragment: String) -> [Int] {
            autoQuitServiceLines.enumerated().compactMap { index, line in
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), code.contains(fragment) else { return nil }
                return index + 1
            }
        }
        // The retry has to stop: an app whose windows Accessibility can never
        // describe would otherwise be polled for as long as it runs. The
        // service is not part of this test binary, so pin the load-bearing
        // timing, stale-timer guard, and Space re-arm at their source lines.
        let windowWatchRetryCode = [
            "let serverWindow = windows.isEmpty ? hasWindowServerUserWindow(pid: pid) : nil",
            "let foundUserWindow = !windows.isEmpty || serverWindow == true",
            "private static let windowWatchRetryOffsets: [TimeInterval] = [0.5, 1.5, 4.0]",
            "retry.attemptsScheduled < Self.windowWatchRetryOffsets.count else { return }",
            "deadline: retry.origin + Self.windowWatchRetryOffsets[attempt]",
            "retry.pendingTimerID == timerID",
            "windowWatchRetries.removeAll()",
            "NSWorkspace.activeSpaceDidChangeNotification",
            "rearmWindowWatchRetries()",
            // The count the retry reads must be windows actually watched, not
            // windows Accessibility listed: AXObserverAddNotification can
            // refuse, and a refused registration is exactly the state the
            // retry exists for. Only the destroyed notification decides it.
            "if watch(window: window, observer: observer, refcon: refcon, deadline: deadline) { watchedWindows += 1 }",
            "needsWindowWatchRetry(registeredWindows: watchedWindows,",
            "listedWindows: windows.count,",
            "if notification == kAXUIElementDestroyedNotification {",
            "watched = AutoQuitSupport.isWindowNotificationRegistered(result)",
        ]
        let missingWindowWatchRetryCode = windowWatchRetryCode.filter {
            autoQuitServiceCodeLines(containing: $0).isEmpty
        }
        suite.expect(missingWindowWatchRetryCode.isEmpty,
               "the AutoQuit window-watch retry stays bounded, origin-based, re-armed by Space changes, and counts only windows whose destroy notification registered: missing \(missingWindowWatchRetryCode)")
        // Coalescing is only safe while the state it reads is torn down with
        // the app: a refresh left pending for a detached app would run against
        // an observer that is gone.
        let refreshCoalescingCode = [
            "guard pendingRefreshes.insert(pid).inserted else { return }",
            "self.pendingRefreshes.remove(pid) != nil",
            "pendingRefreshes.removeAll()",
        ]
        let missingRefreshCoalescingCode = refreshCoalescingCode.filter {
            autoQuitServiceCodeLines(containing: $0).isEmpty
        }
        suite.expect(missingRefreshCoalescingCode.isEmpty,
               "AutoQuit collapses a burst of notifications into one refresh and drops it when the app goes: missing \(missingRefreshCoalescingCode)")
        // Two lines drop the pending refresh: the deferred block's own guard
        // and `detach`. Losing the second is the case this counts.
        suite.expect(autoQuitServiceCodeLines(containing: "pendingRefreshes.remove(pid)").count == 2,
               "a pending AutoQuit refresh is dropped both when it runs and when the app is detached")
        let closeCheckOffsetCode = [
            "private static let closeCheckOffsets: [TimeInterval] = [0.35, 1.0, 2.2]",
            "for offset in Self.closeCheckOffsets",
            "DispatchQueue.main.asyncAfter(deadline: origin + offset)",
        ]
        let missingCloseCheckOffsetCode = closeCheckOffsetCode.filter {
            autoQuitServiceCodeLines(containing: $0).isEmpty
        }
        suite.expect(missingCloseCheckOffsetCode.isEmpty,
               "AutoQuit close checks remain offsets from one origin: missing \(missingCloseCheckOffsetCode)")
        // The check before a quit counts everything the app and the helpers
        // drawing for it show on screen, while the refresh that makes an app
        // eligible keeps reading normal windows only (pinned above). The
        // decision runs in `windowListHasUserWindow` (tested above); these are
        // the system lookups the service hands it.
        let shownWindowCode = [
            "hasWindowServerUserWindow(pid: pid, countsEverythingShown: true, requireMinimizedTag: requireMinimizedTag)",
            // The refresh's call pinned above relies on this default.
            "private func hasWindowServerUserWindow(pid: pid_t, countsEverythingShown: Bool = false,",
            "guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],",
            "kCGNullWindowID) as? [[String: Any]] else { return nil }",
            "countsEverythingShown: countsEverythingShown,",
            "processDrawsForApp: { Self.process($0, drawsFor: pid) },",
            "windowIsMinimized: { requireMinimizedTag ? SpaceWindowBridge.minimizedState(of: $0)",
            "visibleSpaces: { SpaceWindowBridge.topology()?.visibleSpaces },",
            "windowSpaces: { SpaceWindowBridge.resolvedSpaces(of: $0) })",
            "guard ResponsibleProcess.owner(of: processID) == appPID else { return false }",
            "return NSRunningApplication(processIdentifier: processID)?.activationPolicy != .regular",
        ]
        let missingShownWindowCode = shownWindowCode.filter {
            autoQuitServiceCodeLines(containing: $0).isEmpty
        }
        suite.expect(missingShownWindowCode.isEmpty,
               "AutoQuit's quit check counts what the app and its helpers show on screen: missing \(missingShownWindowCode)")
        // Accessibility cannot always confirm the close button, and the area
        // that sends a click there also covers the minimize button. Every
        // unconfirmed answer goes through the close button's place and the
        // other-button check, both tested above, never straight to the app
        // (#3249).
        let unconfirmedCloseCode = [
            "func unconfirmedClose() -> pid_t? {",
            "guard WindowServerSupport.contains(point, inCloseButtonOf: candidate.frame) else { return nil }",
            "if let element, Self.isOtherWindowButton(element) { return nil }",
            "return AutoQuitSupport.isWindowButtonOtherThanClose(subrole: value as? String)",
        ]
        let missingUnconfirmedCloseCode = unconfirmedCloseCode.filter {
            autoQuitServiceCodeLines(containing: $0).isEmpty
        }
        suite.expect(missingUnconfirmedCloseCode.isEmpty
                && autoQuitServiceCodeLines(containing: "return candidate.pid").count == 1
                && autoQuitServiceCodeLines(containing: "return unconfirmedClose()").count == 3,
               "a traffic light click Accessibility cannot confirm counts as a close only on the close button's place: missing \(missingUnconfirmedCloseCode)")

        // Attaching to a watched app must never ask its application element for
        // a role. A Chromium app (Electron, and the browsers) answers that by
        // switching its renderers into full accessibility mode, and then pays
        // to rebuild and ship an accessibility tree on every DOM change for the
        // rest of its life — measured on an idle app that this feature only
        // ever needed a window count from (issue #953). Windows are the same
        // liveness signal and leave that mode alone. Comments are stripped
        // first: the note above the probe names the attribute it avoids, and a
        // check that cannot tell prose from a call would go red for it.
        let autoQuitServiceCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/AutoQuit/AutoQuitService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(autoQuitServiceCode.contains(
                   "AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windows) == .cannotComplete"),
               "AutoQuit probes a watched app for liveness by asking for its windows")
        // The same read reached the application element a second way, up the
        // parent chain of an element that never yields a window. Two files
        // carried that walk, so both the rule and its guard are repo wide
        // further down rather than a grep per copy here.
        suite.expect(Defaults.sanitizedPanelItemOrder("uninstaller,homebrew,homebrew,bad",
                                                defaultOrder: ["homebrew", "media", "uninstaller", "cleanURL", "cleaning"])
               == ["uninstaller", "homebrew", "media", "cleanURL", "cleaning"],
               "panel item order keeps saved valid items first and appends defaults")

        runNonModalAlertChecks(suite)
    }

    private static func checkCoreServicesDiscovery(_ suite: TestSuite) {
        let folder = URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true)
        let ordinaryRoots = InstalledApps.applicationRoots(includeSystemApplications: false,
                                                           homeDirectory: "/Users/tester")
        let systemRoots = InstalledApps.applicationRoots(includeSystemApplications: true,
                                                         homeDirectory: "/Users/tester")
        suite.expect(ordinaryRoots.map(\.path) == ["/Applications", "/Users/tester/Applications"],
               "ordinary discovery walks only the two Applications folders")
        suite.expect(systemRoots.map(\.path) == ordinaryRoots.map(\.path) + ["/System/Applications", folder.path],
               "system discovery adds only the two system Applications folders in order")

        // A link in Applications may be found first. Count the target once,
        // then check the original bundle independently of the link's name.
        let apps = InstalledApps.installedApplications(includeSystemApplications: true,
                                                        includeBundledApplications: true)
        if InstalledApps.url(for: "com.apple.finder") != nil {
            suite.expect(apps.contains { $0.identity == "com.apple.finder" },
                   "default system discovery still includes Finder outside the application folders")
        }
        let keychain = folder.appendingPathComponent("Keychain Access.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: keychain.path) else { return }
        let matches = apps.filter { $0.url.resolvingSymlinksInPath().path == keychain.path }
        suite.expect(matches.count == 1, "system app search finds Keychain Access in CoreServices exactly once")
        let tools = InstalledApps.installedApplications(includeSystemApplications: true, roots: [folder])
        guard let app = tools.first(where: { $0.url.path == keychain.path }) else {
            suite.expect(false, "whole-app pickers discover Keychain Access without searching inside bundles")
            return
        }
        suite.expect(app.isSystem && app.identity == "com.apple.keychainaccess"
                && app.id == app.url.standardizedFileURL.path,
               "Keychain Access keeps its system classification, bundle identity and row path")
        let keywords = CommandBarSearch.applicationKeywords(title: app.name,
                                                           diskName: app.url.deletingPathExtension().lastPathComponent,
                                                           alternateNames: app.alternateNames)
        suite.expect(CommandBarSearch.matches(title: app.name, keywords: keywords, query: "Keychain Access"),
               "Keychain Access is searchable by its on-disk name even when its title is localized")
        suite.expect(InstalledApps.deduplicatedAndFiltered([app], excluding: ["com.apple.keychainaccess"]).isEmpty,
               "bundle pickers honor exclusions for CoreServices apps")
        suite.expect(UninstallerSupport.acceptedApplicationIDs(tools).isEmpty
                && UninstallerSupport.selection(for: app.url) == nil,
               "a discoverable CoreServices app cannot be uninstalled")
        suite.expect(InstalledApps.installedApplications(roots: [folder]).isEmpty
                && InstalledApps.applicationScanPaths(folderPaths: [keychain.path], spotlightPaths: [],
                                                      homeDirectory: "/Users/tester").isEmpty,
               "ordinary discovery and app updates both exclude system tools")
    }

    /// The disk image installer's alerts used to run modal inside a main-queue
    /// block (the hop after the mount check and the one after the install).
    /// A modal loop started there holds back later main-queue work, such as a
    /// Window Layout shortcut, until the alert closes, and its modal panel
    /// mode stops default-mode timers (issue #1665). The alert is never
    /// ordered on screen here.
    private static func runNonModalAlertChecks(_ suite: TestSuite) {
        func makeAlert() -> NSAlert {
            let alert = NSAlert()
            alert.messageText = "Install?"
            alert.addButton(withTitle: "Install")
            alert.addButton(withTitle: "Cancel")
            return alert
        }

        let alert = makeAlert()
        var shownWindows: [NSWindow] = []
        var responses: [NSApplication.ModalResponse] = []
        var queuedWorkRan = false
        DispatchQueue.main.async { queuedWorkRan = true }
        let presentation = NonModalAlert.present(alert, show: { shownWindows.append($0) }) {
            responses.append($0)
        }
        // One pass of the run loop returns after the first source it handles,
        // which on a busy runner need not be the main queue, so keep turning it.
        let queuedWorkDeadline = Date(timeIntervalSinceNow: 2)
        while !queuedWorkRan && Date() < queuedWorkDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
        suite.expect(queuedWorkRan && responses.isEmpty && presentation.isOpen,
               "main-queue work runs while an installer alert is still waiting for an answer")
        suite.expect(shownWindows.count == 1 && shownWindows.first === alert.window
               && alert.window.level == .modalPanel,
               "the alert shows its own window at the level a modal alert would use")
        suite.expect(!alert.window.hidesOnDeactivate,
               "the alert stays on screen when another app becomes active")
        suite.expect(alert.window.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary],
               "the alert can activate and accept clicks over full-screen Spaces")
        suite.expect(alert.buttons.map(\.keyEquivalent) == ["\r", "\u{1b}"],
               "Return and Escape still answer the alert")

        alert.buttons[0].performClick(nil)
        alert.buttons[1].performClick(nil)
        suite.expect(responses == [.alertFirstButtonReturn] && !presentation.isOpen,
               "the first button answers once and later clicks are ignored")

        let cancelled = makeAlert()
        var cancelResponses: [NSApplication.ModalResponse] = []
        NonModalAlert.present(cancelled, show: { _ in }) { cancelResponses.append($0) }
        cancelled.buttons[1].performClick(nil)
        suite.expect(cancelResponses == [.alertSecondButtonReturn],
               "the second button answers with the second button's response")

        let result = NSAlert()
        result.messageText = "Installed"
        var resultResponses: [NSApplication.ModalResponse] = []
        let resultPresentation = NonModalAlert.present(result, show: { _ in }) { resultResponses.append($0) }
        result.buttons.first?.performClick(nil)
        suite.expect(result.buttons.count == 1 && result.buttons.first?.keyEquivalent == "\r"
               && resultResponses == [.alertFirstButtonReturn] && !resultPresentation.isOpen,
               "an alert without buttons answers through its OK button, like the installer's result alert")

        weak var weakTarget: NSObject?
        var dismissed: NonModalAlert?
        var dismissResponses: [NSApplication.ModalResponse] = []
        let dismissedAlert = makeAlert()
        autoreleasepool {
            let target = NSObject()
            weakTarget = target
            dismissed = NonModalAlert.present(dismissedAlert, retaining: [target], show: { _ in }) {
                dismissResponses.append($0)
            }
        }
        suite.expect(weakTarget != nil,
               "a checkbox target the alert references weakly stays alive while the alert is open")
        autoreleasepool {
            dismissed?.dismiss(with: .alertSecondButtonReturn)
            dismissedAlert.buttons[0].performClick(nil)
            dismissed = nil
        }
        suite.expect(dismissResponses == [.alertSecondButtonReturn] && weakTarget == nil,
               "dismissing answers once, ignores later clicks and releases what the alert retained")

        let installerSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/DiskImageInstaller/DiskImageInstallerService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(!installerSource.isEmpty && !installerSource.contains(".runModal()")
               && installerSource.components(separatedBy: "NonModalAlert.present(").count == 3,
               "the install prompt and the result alert both open without a modal session")
    }
}
