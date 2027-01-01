// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

enum HomebrewAutoUpdateTests {
    private static let installed = #"""
    {"formulae":[{"name":"shared","installed":[{"version":"1"}]},
                 {"name":"pin","pinned":true,"installed":[{"version":"1"}]},
                 {"name":"fresh","installed":[{"version":"1"}]}],
     "casks":[{"token":"shared","installed":"1","artifacts":[{"app":["Shared.app"]}]},
              {"token":"blocked","installed":"1","artifacts":[]},
              {"token":"docker-desktop","installed":"1","auto_updates":true,"artifacts":[{"app":["Docker.app"]},
                {"postflight_steps":[{"steps":[{"type":"symlink","sudo":"if_needed"}]}]}]},
              {"token":"helper","installed":"1","artifacts":[{"uninstall":[{"delete":["/Library/PrivilegedHelperTools/demo"]}]}]},
              {"token":"ordinary","installed":"1","artifacts":[{"zap":[{"script":{"sudo":true}}]},
                {"postflight_steps":[{"steps":[{"sudo":false}]}]}]},
              {"token":"pkg","installed":"1","artifacts":[{"pkg":["One.pkg"]}]},
              {"token":"wizard","installed":"1","artifacts":[{"installer":[{"manual":"Wizard"}]}]}]}
    """#
    private static let outdated = #"""
    {"formulae":[{"name":"shared","current_version":"2"},{"name":"pin","pinned":true,"current_version":"2"}],
     "casks":[{"name":"blocked","current_version":"2"},{"name":"shared","current_version":"2"},
              {"name":"docker-desktop","current_version":"2"},
              {"name":"pkg","current_version":"2"},{"name":"wizard","current_version":"2"}]}
    """#

    private static func fixture(_ defaults: UserDefaults, path: String? = "/fixture/brew",
                                update: String = "echo updated", info: String = installed,
                                manualInventory: Bool = false) -> HomebrewManager {
        HomebrewManager(detectBrewPath: { path }, processForCommand: { command in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.environment = ["SUDO_ASKPASS": "unexpected", "HOMEBREW_ASK": "1"]
            let script = #"""
            if [ "$NONINTERACTIVE" = 1 ]; then
              test "$SUDO_ASKPASS" = /usr/bin/false && test "$HOMEBREW_NO_ASK" = 1 &&
                test -z "$HOMEBREW_ASK" && test "$HOMEBREW_NO_SUDO" = 1 && test "$HOMEBREW_NO_INSTALL_CLEANUP" = 1 || exit 89
              if read -r line; then exit 90; fi
            else
              case "$*" in
                "info --json=v2 --installed"|"outdated --json=v2") \#(manualInventory) || exit 88 ;;
                "upgrade --cask blocked") echo manual; exit 0 ;;
                "upgrade") echo manual; exec /bin/sleep 3 ;;
                *) exit 88 ;;
              esac
            fi
            case "$*" in
              "update") \#(update) ;;
              "info --json=v2 --installed") echo '\#(info)' ;;
              "outdated --json=v2") echo '\#(outdated)' ;;
              "upgrade --cask blocked") echo 'sudo: a password is required' >&2; exit 1 ;;
              "upgrade --cask shared"|"upgrade --cask docker-desktop"|"upgrade --formula shared") echo "success $*" ;;
              "cleanup") echo cleaned ;;
              *) echo "unexpected $*"; exit 91 ;;
            esac
            """#
            process.arguments = ["-c", script, command.executable] + command.arguments
            return process
        }, scheduleCleanup: { _, _ in }, defaults: defaults)
    }

    private static func wait(_ condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !condition() && Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        return condition()
    }

    static func run(_ suite: TestSuite) {
        let name = "vorss.tests.homebrew-auto.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.register(defaults: Defaults.registeredDefaults)
        func settings() -> HomebrewAutoUpdateSettings { HomebrewAutoUpdateSettings(defaults: defaults) }
        suite.expect(!defaults.bool(forKey: DefaultsKey.homebrewAutoEnabled)
                     && defaults.integer(forKey: DefaultsKey.homebrewAutoHours) == 24
                     && settings().mode == .formulaeOnly && !settings().cleanup && !settings().notify,
                     "only formulae by default and all background options off")
        let router = SettingsRouter()
        router.openHomebrewAutoUpdates()
        suite.expect(router.page == .homebrew && router.showingHomebrewAutoUpdates,
                     "panel opens the Homebrew sheet directly")
        router.showingHomebrewAutoUpdates = false
        router.openHomebrewAutoUpdates()
        suite.expect(router.showingHomebrewAutoUpdates, "same-page request reopens the sheet")
        router.page = .general
        suite.expect(!router.showingHomebrewAutoUpdates, "navigation clears the sheet request")
        let keys = SettingsBackupSupport.exportKeys()
        suite.expect(keys.contains(DefaultsKey.homebrewAutoFrequency) && keys.contains(DefaultsKey.homebrewAutoDays)
                     && keys.contains(DefaultsKey.homebrewAutoACOnly) && keys.contains(DefaultsKey.homebrewAutoTime)
                     && keys.contains(DefaultsKey.homebrewAutoWeekday) && keys.contains(DefaultsKey.homebrewAutoCatchUp)
                     && !keys.contains(DefaultsKey.homebrewAutoDeadlineRule), "calendar settings export without local timer state")
        suite.expect(keys.contains(DefaultsKey.homebrewAutoSelection) && keys.contains(DefaultsKey.homebrewAutoMode)
                     && keys.contains(DefaultsKey.homebrewAutoOnlyUnflagged) && !keys.contains(DefaultsKey.homebrewAutoLastRun)
                     && !keys.contains(DefaultsKey.homebrewAutoDeadline) && !keys.contains(DefaultsKey.homebrewAutoAdminIDs),
                     "backup carries selection but no local schedule state")
        for language in AppLanguage.allCases {
            let text = FeatureStrings.homebrewAutoUpdate(language)
            suite.expect(!text.enabledStatus.isEmpty && String(format: text.nextRunFormat, "14:00").contains("14:00"),
                         "localized panel status and next run for \(language)")
            suite.expect(!text.setup.isEmpty && !text.adminWarning.isEmpty && !text.onlyUnflagged.isEmpty
                         && !text.runNow.isEmpty && !text.confirmRun.isEmpty
                         && String(format: text.lastRunFormat, "14:00").contains("14:00"),
                         "localized controls and history for \(language)")
            let common = Strings.localized(language)
            suite.expect(HomebrewAutoUpdateMode.allCases.map { text.modeTitle($0, common) } ==
                         [text.formulaeOnly, text.customSelection, "\(common.homebrewFormulas) + \(common.homebrewCasks)"],
                         "panel and picker mode names for \(language)")
            suite.expect(text.resultTitle(.cancelled, common) == common.homebrewOperationCancelled
                         && text.resultTitle(.partial, common) == text.partial
                         && text.resultTitle(.failed, common) == text.failed
                         && text.resultTitle(.succeeded, common) == text.completed,
                         "card, history and notification outcomes for \(language)")
            let counts = HomebrewRunSummary(updated: 12, skipped: 3, failed: 7).counts(text)
            suite.expect(counts.contains("12") && counts.contains("3") && counts.contains("7"),
                         "localized automatic counts for \(language)")
            suite.expect(!text.title.isEmpty && !text.manual.isEmpty && !text.interval.isEmpty && !text.pinned.isEmpty,
                         "localized automatic update settings for \(language)")
        }
        let manager = fixture(defaults)
        func start(_ manager: HomebrewManager) -> Bool { manager.startAutomaticUpdate(settings()) { _ in } }
        suite.expect(start(manager) && !start(manager), "only one batch can claim the operation")
        manager.upgradeAll()
        suite.expect(manager.operationStatus?.isAutomatic == true && wait { manager.operation == nil }
                     && manager.operationStatus?.result == .succeeded
                     && manager.log.contains("success upgrade --formula shared") && !manager.log.contains("--cask")
                     && !manager.log.contains(" pin") && !manager.log.contains(" fresh")
                     && !manager.log.contains("cleanup") && !manager.log.contains("artifacts"),
                     "manual overlap refused, formula-only honors pins and excludes current packages and raw JSON")
        let manual = fixture(defaults, info: "warning: {\"diagnostic\":true}\n" + installed, manualInventory: true)
        manual.refreshInstalled()
        suite.expect(wait { !manual.isLoadingInstalled && !manual.isLoadingOutdated }
                     && manual.installed == manager.installed && manual.outdatedPackagesByID == manager.outdatedPackagesByID
                     && manual.log.isEmpty && manual.operation == nil,
                     "manual reads handle diagnostics and reconcile the same inventory without streaming raw data")
        let duplicate = #"{"formulae":[{"name":"a"},{"name":"a"}]}"#
        suite.expect((try? HomebrewParser.parseInstalledPackages(duplicate)) == nil,
                     "duplicate installed IDs are rejected before indexing")
        defaults.set("customSelection", forKey: DefaultsKey.homebrewAutoMode)
        suite.expect(start(manager) && manager.operation == nil, "empty custom list never runs an unscoped upgrade")
        defaults.set(["cask:shared", "formula:removed"], forKey: DefaultsKey.homebrewAutoSelection)
        suite.expect(settings().plan(in: manager.installed).targets.map(\.id) == ["cask:shared"],
                     "custom IDs distinguish kinds and ignore absent or newly installed packages")
        suite.expect(manager.installed.filter(\.selfUpdating).map(\.name) == ["docker-desktop"],
                     "self-updating metadata is independent of admin privileges")
        suite.expect(Set(manager.installed.filter(\.mayRequireAdmin).map(\.name)) == ["docker-desktop", "helper", "pkg", "wizard"],
                     "conditional sudo and helper removal warn, disabled sudo and zap-only actions do not")
        checkSelection(suite, packages: manager.installed)
        defaults.set(["cask:shared", "cask:docker-desktop", "cask:pkg"], forKey: DefaultsKey.homebrewAutoSelection)
        let blocked = settings().plan(in: manager.installed, manualIDs: ["cask:shared"])
        suite.expect(settings().onlyUnflagged && blocked.targets.isEmpty,
                     "filter excludes warnings and previously blocked casks")
        suite.expect(blocked.skipped == 3, "only selected, outdated and filtered packages count as skipped")
        suite.expect(start(manager) && wait { manager.operation == nil } && manager.operationStatus?.result == .succeeded
                     && manager.log.contains("upgrade --cask shared") && !manager.log.contains("docker-desktop")
                     && !manager.log.contains("Skipped pkg"), "filtered packages are excluded without failing the batch")
        defaults.set(false, forKey: DefaultsKey.homebrewAutoOnlyUnflagged)
        suite.expect(settings().plan(in: manager.installed).targets.contains { $0.name == "docker-desktop" },
                     "turning off the filter restores the previous selection")
        defaults.set(true, forKey: DefaultsKey.homebrewAutoCleanup)
        for id in ["cask:pkg", "cask:wizard", "formula:pin", "cask:removed", "cask:docker-desktop"] {
            defaults.set(id == "cask:docker-desktop", forKey: DefaultsKey.homebrewAutoOnlyUnflagged)
            defaults.set([id], forKey: DefaultsKey.homebrewAutoSelection)
            suite.expect(start(manager) && wait { manager.operation == nil }
                         && manager.log.contains("No eligible packages") && !manager.log.contains("$ brew update")
                         && !manager.log.contains("$ brew upgrade") && !manager.log.contains("$ brew cleanup")
                         && settings().selectedIDs == [id], "no metadata refresh for ineligible selection " + id)
        }
        defaults.set(false, forKey: DefaultsKey.homebrewAutoOnlyUnflagged)
        defaults.set("allPackages", forKey: DefaultsKey.homebrewAutoMode)
        suite.expect(start(manager) && wait { manager.operation == nil }
                     && manager.operationStatus?.result == .partial && manager.terminalFallbackCommand == nil
                     && manager.log.contains("Skipped blocked") && manager.log.contains("cleaned")
                     && manager.log.contains("success upgrade --cask shared") && !manager.log.contains("--cask pkg")
                     && manager.adminUpdateIDs == ["cask:blocked", "cask:pkg", "cask:wizard"]
                     && fixture(defaults).adminUpdateIDs == manager.adminUpdateIDs,
                     "installer and sudo skips persist without prompting, later upgrades and cleanup finish")
        if let blocked = manager.installed.first(where: { $0.name == "blocked" }) {
            manager.upgrade(blocked)
            suite.expect(wait { manager.operation == nil && !manager.isLoadingInstalled }
                         && manager.log.contains("manual") && !manager.adminUpdateIDs.contains(blocked.id),
                         "manual success clears the flag and runs without unattended settings")
        }
        let missing = fixture(defaults, path: nil)
        suite.expect(start(missing) && wait { missing.operation == nil } && missing.operationStatus?.result == .failed
                     && missing.log.contains("not found"), "missing brew fails visibly")
        let offline = fixture(defaults, update: "echo offline; exit 1")
        suite.expect(start(offline) && wait { offline.operation == nil } && offline.operationStatus?.result == .failed
                     && offline.log.contains("offline") && !offline.log.contains("upgrade") && !offline.log.contains("cleanup"),
                     "offline metadata update stops before upgrading")
        let malformed = fixture(defaults, info: "{}")
        suite.expect(start(malformed) && wait { malformed.operation == nil }
                     && malformed.operationStatus?.result == .failed && !malformed.log.contains("$ brew upgrade")
                     && malformed.adminUpdateIDs.contains("cask:pkg"),
                     "invalid data fails without upgrading or clearing outstanding manual flags")
        checkScheduler(suite, defaults: defaults)
        checkRunNow(suite, defaults: defaults)
        checkCalendar(suite, defaults: defaults)
        checkPower(suite, defaults: defaults)
        checkProcessGroup(suite, defaults: defaults)
        checkLimits(suite, defaults: defaults)
        checkTermination(suite, defaults: defaults)
    }

    private static func checkSelection(_ suite: TestSuite, packages: [HomebrewPackage]) {
        let casks = packages.filter { $0.kind == .cask }
        let filtered = HomebrewAutoUpdateFilter(onlyUnflagged: true, manualIDs: ["cask:blocked"])
        let unfiltered = HomebrewAutoUpdateFilter(onlyUnflagged: false, manualIDs: ["cask:blocked"])
        let formulae = packages.filter { $0.kind == .formula }
        let eligible: Set<String> = ["formula:shared", "formula:fresh"]
        suite.expect(filtered.selectableIDs(in: formulae) == eligible
                     && unfiltered.selectableIDs(in: formulae) == eligible,
                     "pinned versions stay disabled in either filter mode and during select all")
        if var pinned = formulae.first(where: { $0.id == "formula:pin" }) {
            var saved: Set<String> = [pinned.id]
            saved.subtract(filtered.selectableIDs(in: formulae))
            pinned.isPinned = false
            suite.expect(!unfiltered.canSelect(pinned), "the outdated record alone can pin a package")
            pinned.isPinned = true
            pinned.update = nil
            suite.expect(!filtered.canSelect(pinned), "the installed record alone can pin a package")
            pinned.isPinned = false
            suite.expect(saved.intersection(filtered.selectableIDs(in: [pinned])) == [pinned.id],
                         "clear preserves saved choices until Homebrew reports the package unpinned")
        }
        let allowed = filtered.selectableIDs(in: casks)
        let all = unfiltered.selectableIDs(in: casks)
        suite.expect(allowed == ["cask:shared", "cask:ordinary"],
                     "select all omits predicted and previously observed admin warnings")
        suite.expect(all == allowed.union(["cask:blocked", "cask:docker-desktop", "cask:helper"]),
                     "turning off the filter restores warned packages but never pkg or installer casks")
        var saved: Set<String> = ["cask:docker-desktop", "cask:pkg", "formula:shared"]
        suite.expect(saved.intersection(allowed).isEmpty, "no checkmark for excluded saved choices")
        let matches = filtered.selectableIDs(in: casks.filter { $0.name != "ordinary" })
        saved.formUnion(matches)
        suite.expect(saved.intersection(allowed) == ["cask:shared"], "select all respects search and group")
        saved.subtract(allowed)
        suite.expect(saved.intersection(all) == ["cask:docker-desktop"] && saved.contains("formula:shared"),
                     "clear preserves hidden selections and leaves other groups alone")
    }

    private static func checkRunNow(_ suite: TestSuite, defaults: UserDefaults) {
        let manager = fixture(defaults)
        let scheduler = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager)
        defer { scheduler.stop() }
        let now = Date()
        suite.expect(!scheduler.runNow(), "a disabled schedule cannot be advanced")
        defaults.set(true, forKey: DefaultsKey.homebrewAutoEnabled)
        defaults.set("formulaeOnly", forKey: DefaultsKey.homebrewAutoMode)
        scheduler.configure(now: now)
        let start = now.addingTimeInterval(600)
        suite.expect(scheduler.runNow(now: start) && !scheduler.runNow(now: start.addingTimeInterval(60))
                     && scheduler.nextRun == start.addingTimeInterval(21600),
                     "run now resets the deadline only on acceptance and rejects overlap")
        suite.expect(wait { manager.operation == nil } && scheduler.lastRun?.result == .succeeded
                     && manager.log.contains("success upgrade --formula shared") && !manager.log.contains("--cask"),
                     "an advanced run uses the selected mode and reports success")
        let restored = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager)
        suite.expect(restored.lastRun?.date == scheduler.lastRun?.date && restored.lastRun?.result == .succeeded,
                     "last run date and outcome survive relaunch")
        suite.expect(restored.lastRun?.summary == HomebrewRunSummary(updated: 1)
                     && manager.automaticLog.contains("success upgrade --formula shared"),
                     "last counts persist and the session retains the automatic log")
        manager.clearLog()
        suite.expect(manager.automaticLog.isEmpty, "clear log clears the automatic log too")
        defaults.set("customSelection", forKey: DefaultsKey.homebrewAutoMode)
        defaults.set([String](), forKey: DefaultsKey.homebrewAutoSelection)
        suite.expect(!scheduler.runNow() && scheduler.nextRun == start.addingTimeInterval(21600),
                     "empty selection preserves the pending deadline")
    }

    private static func checkScheduler(_ suite: TestSuite, defaults: UserDefaults) {
        let manager = fixture(defaults, update: "echo working; exec /bin/sleep 5")
        let scheduler = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager)
        defer { scheduler.stop() }
        let now = Date()
        func deadline() -> Date? { defaults.object(forKey: DefaultsKey.homebrewAutoDeadline) as? Date }
        defaults.set(false, forKey: AppFeature.homebrew.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.homebrewAutoEnabled)
        scheduler.configure(now: now, force: true)
        suite.expect(deadline() == nil && scheduler.nextRun == nil, "unavailable Homebrew never schedules")
        defaults.set(true, forKey: AppFeature.homebrew.availabilityKey)
        scheduler.configure(now: now)
        suite.expect(deadline() == now.addingTimeInterval(86400) && manager.operation == nil,
                     "no immediate update on enable")
        defaults.set(6, forKey: DefaultsKey.homebrewAutoHours)
        scheduler.configure(now: now)
        suite.expect(deadline() == now.addingTimeInterval(21600) && scheduler.nextRun == deadline(),
                     "the panel deadline follows frequency changes")
        let relaunched = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager)
        relaunched.configure(now: now.addingTimeInterval(1000), force: true)
        suite.expect(deadline() == now.addingTimeInterval(21600), "relaunch retains a future deadline")
        relaunched.stop()
        manager.upgradeAll()
        let wake = now.addingTimeInterval(100000)
        scheduler.configure(now: wake, force: true)
        suite.expect(deadline() == wake.addingTimeInterval(300) && scheduler.nextRun == deadline()
                     && manager.operationStatus?.isAutomatic == false,
                     "an overdue wake defers to the manual operation")
        manager.cancelOperation()
        suite.expect(wait { manager.operation == nil && !manager.isLoadingInstalled }, "manual cancellation completes")
        let retry = wake.addingTimeInterval(300)
        scheduler.configure(now: retry, force: true)
        scheduler.configure(now: retry, force: true)
        suite.expect(wait { manager.log.contains("working") } && deadline() == retry.addingTimeInterval(21600),
                     "wake and timer coalesce to one run")
        defaults.set(false, forKey: DefaultsKey.homebrewAutoEnabled)
        scheduler.configure(now: retry)
        suite.expect(deadline() == nil && scheduler.nextRun == nil && wait { manager.operation == nil }
                     && manager.operationStatus?.result == .cancelled && scheduler.lastRun?.result == .cancelled
                     && !manager.log.contains("$ brew outdated"),
                     "disabling cancels an active scheduled process and remaining commands")
    }

    private static func checkCalendar(_ suite: TestSuite, defaults: UserDefaults) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
        }
        let start = date(25, 12)
        for hours in [1, 7, 24, 168] {
            defaults.set(hours, forKey: DefaultsKey.homebrewAutoHours)
            suite.expect(HomebrewSchedule(defaults).next(after: start) == start.addingTimeInterval(Double(hours * 3600)),
                         "hourly and legacy intervals \(hours)")
        }
        defaults.set("daily", forKey: DefaultsKey.homebrewAutoFrequency)
        defaults.set(150, forKey: DefaultsKey.homebrewAutoTime)
        let daily = HomebrewSchedule(defaults)
        suite.expect(daily.next(after: date(28, 12), calendar: calendar) == date(29, 3)
                     && daily.next(after: date(29, 3), calendar: calendar) == date(30, 2, 30),
                     "spring forward skips the missing local time and returns to the usual time")
        defaults.set("weekly", forKey: DefaultsKey.homebrewAutoFrequency)
        defaults.set(180, forKey: DefaultsKey.homebrewAutoTime)
        suite.expect(HomebrewSchedule(defaults).next(after: start, calendar: calendar) == date(29, 3),
                     "Sunday at 03:00 survives a daylight saving transition")
        defaults.set("custom", forKey: DefaultsKey.homebrewAutoFrequency)
        defaults.set(2 | 16, forKey: DefaultsKey.homebrewAutoDays)
        let custom = HomebrewSchedule(defaults)
        suite.expect(custom.next(after: start, calendar: calendar) == date(26, 3)
                     && custom.next(after: date(26, 3), calendar: calendar) == date(30, 3),
                     "selected weekdays alternate Thursday and Monday across the weekend")
        defaults.set("weekly", forKey: DefaultsKey.homebrewAutoFrequency)
        defaults.set("allPackages", forKey: DefaultsKey.homebrewAutoMode)
        let manager = fixture(defaults)
        let scheduler = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager)
        defer { scheduler.stop() }
        let now = Date()
        scheduler.configure(now: now, force: true)
        let slot = HomebrewSchedule(defaults).next(after: now)
        suite.expect(scheduler.nextRun == slot, "new calendar rule replaces a persisted interval deadline")
        suite.expect(scheduler.runNow(now: now) && scheduler.nextRun == slot, "manual run preserves calendar time")
        suite.expect(wait { manager.operation == nil }
                     && scheduler.lastRun?.summary == HomebrewRunSummary(updated: 3, skipped: 3, result: .partial),
                     "admin skips reported separately from successful upgrades")
    }

    private static func checkPower(_ suite: TestSuite, defaults: UserDefaults) {
        let manager = fixture(defaults)
        var pluggedIn = false
        let scheduler = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager, onACPower: { pluggedIn })
        defer { scheduler.stop() }
        defaults.set("interval", forKey: DefaultsKey.homebrewAutoFrequency)
        defaults.set(1, forKey: DefaultsKey.homebrewAutoHours)
        defaults.set(true, forKey: DefaultsKey.homebrewAutoOnlyUnflagged)
        defaults.set(true, forKey: DefaultsKey.homebrewAutoACOnly)
        defaults.set(false, forKey: DefaultsKey.homebrewAutoCatchUp)
        defaults.removeObject(forKey: DefaultsKey.homebrewAutoDeadline)
        let now = Date()
        scheduler.configure(now: now)
        let wake = now.addingTimeInterval(7200)
        scheduler.configure(now: wake, force: true)
        let due = wake.addingTimeInterval(3600)
        suite.expect(manager.operation == nil && scheduler.nextRun == due && !scheduler.runNow(now: wake),
                     "missed runs can be skipped and battery power prevents manual starts")
        scheduler.configure(now: due, force: true)
        suite.expect(manager.operation == nil && scheduler.nextRun == due.addingTimeInterval(300),
                     "the scheduled run waits for AC")
        pluggedIn = true
        scheduler.configure(now: due.addingTimeInterval(300), force: true)
        suite.expect(manager.operation != nil && wait { manager.operation == nil }
                     && scheduler.lastRun?.summary == HomebrewRunSummary(updated: 2, skipped: 4),
                     "AC retry completes, admin filter exclusions are counted without failing")
    }

    private static func checkProcessGroup(_ suite: TestSuite, defaults: UserDefaults) {
        defaults.set("formulaeOnly", forKey: DefaultsKey.homebrewAutoMode)
        let manager = fixture(defaults, update: #"(trap '' TERM; exec /bin/sleep 8) & echo child=$!; wait"#)
        suite.expect(manager.startAutomaticUpdate(HomebrewAutoUpdateSettings(defaults: defaults)) { _ in }
                     && wait { manager.log.contains("child=") }, "fixture launches a background child")
        let pid = manager.log.components(separatedBy: "child=").last?.split(separator: "\n").first.flatMap { Int32($0) }
        manager.cancelAutomaticUpdate()
        suite.expect(wait { manager.operation == nil } && manager.operationStatus?.result == .cancelled
                     && pid.map { kill($0, 0) == -1 && errno == ESRCH } == true,
                     "cancellation stops a descendant even if it ignores TERM")
    }

    private static func checkLimits(_ suite: TestSuite, defaults: UserDefaults) {
        var stream = HomebrewAutomaticOutput(reading: false)
        let bytes = HomebrewOperationOutput.byteLimit
        let first = stream.append(Data(repeating: 65, count: bytes * 2))
        let second = stream.append(Data("tail".utf8))
        let text = stream.takePending()
        suite.expect(first && !second && text.utf8.count == bytes && text.hasSuffix("tail")
                     && stream.data.count == bytes && stream.takePending().isEmpty,
                     "unattended logging bounds the tail and coalesces pending UI deliveries")
        suite.expect(stream.append(Data("new".utf8)) && stream.takePending() == "new",
                     "delivery resumes without sending the old tail twice")
        var read = HomebrewAutomaticOutput(reading: true)
        let block = Data(repeating: 32, count: 1024 * 1024)
        for _ in 0..<(HomebrewAutomaticOutput.inventoryLimit / block.count) { _ = read.append(block) }
        suite.expect(!read.overflow && read.data.count == HomebrewAutomaticOutput.inventoryLimit,
                     "valid inventories may exceed the log limit")
        _ = read.append(Data([0]))
        _ = read.append(Data("{}".utf8))
        suite.expect(read.overflow && read.data.isEmpty, "oversized inventory is never partially parsed")
        let manager = fixture(defaults, update: "echo start; /usr/bin/yes abc | /usr/bin/head -c 900000; echo last; exit 1")
        suite.expect(manager.startAutomaticUpdate(HomebrewAutoUpdateSettings(defaults: defaults)) { _ in }
                     && wait { manager.operation == nil } && manager.operationStatus?.result == .failed
                     && manager.automaticLog.utf8.count <= bytes && manager.automaticLog.contains("last"),
                     "large subprocess output retains the diagnostic tail")
    }

    private static func checkTermination(_ suite: TestSuite, defaults: UserDefaults) {
        let manager = fixture(defaults, update: #"(trap '' TERM; exec /bin/sleep 8) & echo child=$!; wait"#)
        let scheduler = HomebrewAutoUpdateScheduler(defaults: defaults, manager: manager, onACPower: { true })
        defer { scheduler.stop() }
        defaults.removeObject(forKey: DefaultsKey.homebrewAutoDeadline)
        scheduler.configure()
        suite.expect(scheduler.runNow() && wait { manager.log.contains("child=") }, "automatic run active at quit")
        let pid = manager.log.components(separatedBy: "child=").last?.split(separator: "\n").first.flatMap { Int32($0) }
        suite.expect(scheduler.beginTermination() && !scheduler.runNow(), "quit stops automatic admission")
        var drained = false
        scheduler.finishBeforeTermination { drained = true }
        let deadline = Date(timeIntervalSinceNow: 4)
        while !drained && Date() < deadline {
            _ = RunLoop.current.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.01))
        }
        suite.expect(drained && pid.map { kill($0, 0) == -1 && errno == ESRCH } == true,
                     "modal quit barrier waits for the stubborn descendant")
        suite.expect(wait { manager.operation == nil } && !scheduler.runNow(), "quit prevents a new run after draining")
        scheduler.cancelTermination()
        suite.expect(scheduler.nextRun != nil && scheduler.runNow(), "declined quit restores scheduler admission")
        scheduler.stop()
        suite.expect(wait { manager.operation == nil }, "restored run cancels before launch")
        manager.upgradeAll()
        suite.expect(!scheduler.beginTermination() && manager.operation != nil && !manager.automaticUpdateCancelled,
                     "scheduler termination leaves manual operations alone")
        manager.cancelOperation()
        suite.expect(wait { manager.operation == nil }, "manual cancel remains available")
    }
}
