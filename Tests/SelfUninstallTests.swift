// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

protocol SelfUninstallFanControlXPCProtocol {
    func restoreAutomatic(withReply reply: @escaping (Data) -> Void)
}

/// Runs the production clear, factory reset and uninstall flows against
/// doubles for macOS registrations, permission revocation and app removal.
enum SelfUninstallContract {
    static var events: [String] = []
    static var suspensionAllowed = true
    static var sleepRestoreAllowed = true
    static var detachAllowed = true
    static var ruleRemovalAllowed = true
    static var tccResetAllowed = true
    static var finderResetAllowed = true
    static var fanHelperWasRegistered = true
    static var fanRegistrationRestored = true
    static var schedulingFails = false
    static var cancelFails = false
    static var loginUnregisterThrows = false
    static var loginWanted = true
    static var anotherCopy = false
    static var displayPending = false
    static var microphonePending = false
    static var shortcutsRestore = true

    enum DispatchQueue {
        static let main = Queue()
        static let background = Queue()
        static var current: Queue?
        static var pending: [() -> Void] = []
        enum QoS { case userInitiated }
        static func global(qos: QoS) -> Queue { background }
        final class Queue {
            func async(execute: @escaping () -> Void) {
                pending.append {
                    current = self
                    execute()
                    current = nil
                }
            }
            func flush() {
                while !pending.isEmpty { pending.removeFirst()() }
            }
        }
    }
    enum FactoryReset {
        static func prepare() throws {
            events.append("prepare")
            if anotherCopy {
                throw NSError(domain: "test", code: 3, userInfo: [NSLocalizedDescriptionKey: "quit the other copy"])
            }
        }
        static func cancelPreparation() throws {
            events.append("cancel preparation")
            if cancelFails {
                throw NSError(domain: "test", code: 4, userInfo: [NSLocalizedDescriptionKey: "config restore failed"])
            }
        }
        static func scheduleAndQuit() throws {
            events.append(DispatchQueue.current === DispatchQueue.main ? "schedule reset" : "scheduled off main")
            if schedulingFails {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "schedule failed"])
            }
        }
    }
    struct SMAppService {
        enum Status { case notRegistered, notFound, enabled, requiresApproval }
        static var mainApp = SMAppService()
        var status: Status = .notRegistered
        func unregister() throws {
            events.append("login")
            if loginUnregisterThrows {
                throw NSError(domain: "test", code: 2, userInfo: [NSLocalizedDescriptionKey: "login still registered"])
            }
        }
    }
    enum DefaultsKey { static let launchAtLoginWanted = "launchAtLoginWanted" }
    struct UserDefaults {
        static let standard = UserDefaults()
        func set(_ value: Bool, forKey key: String) {
            if key == DefaultsKey.launchAtLoginWanted { loginWanted = value }
        }
    }
    enum Sudoers {
        static var ruleFilesPresent: Bool { true }
        static func isConfigured() -> Bool { true }
        static func remove(completion: @escaping (Bool) -> Void) {
            events.append("rule")
            DispatchQueue.main.async { completion(ruleRemovalAllowed) }
        }
    }
    enum Shell {
        static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
            events.append("tccutil")
            return (tccResetAllowed ? 0 : 1, "")
        }
    }
    enum FinderNewFileService {
        static func waitForPendingIO() { events.append("finder drain") }
        static func clearExtensionPermission() -> Bool {
            events.append("finder reset")
            return finderResetAllowed
        }
        static func endSystemTeardown() { events.append("finder resume") }
    }
    struct Permissions {
        static let shared = Permissions()
        func refresh() { events.append("refresh permissions") }
    }
    struct BrightnessService {
        static let shared = BrightnessService()
        static var hasDisplaysToRestore: Bool { displayPending }
        func restoreDisplaysLeftOff() { events.append("restore displays") }
        func resumeInputTaps() { events.append("resume brightness") }
    }
    struct MicMuteService {
        static let shared = MicMuteService()
        var hasOutstandingClaims: Bool { microphonePending }
    }
    enum SystemShortcutTakeover {
        static func restoreForRemoval() -> Bool { events.append("restore shortcuts"); return shortcutsRestore }
        static func cancelRemoval() {}
    }
    enum SpacesOrderHold {
        static var restores = true
        static func restoreForRemoval() -> Bool { events.append("spaces"); return restores }
    }
    enum AppFeature: CaseIterable { case any }
    struct FeatureRuntime {
        static let shared = FeatureRuntime()
        func sync(_ features: [AppFeature]) { events.append("resume features") }
    }
    struct KeepAwakeManager {
        static let shared = KeepAwakeManager()
        func resumeAfterSystemTeardown() { events.append("restore keep awake") }
    }
    struct L10n {
        struct Text {
            let advancedUninstallFailedBody = "stopped"
            let advancedClearFailed = "rule kept"
        }
        static let shared = L10n()
        let s = Text()
        let language = "en"
    }
    enum FanControlService {
        static var hasRegisteredHelperForRemoval: Bool {
            events.append("fan registration")
            return fanHelperWasRegistered
        }
        static func restoreRegistrationAfterFailedRemoval() -> Bool {
            events.append("restore fan registration")
            return fanRegistrationRestored
        }
    }
    enum FeatureStrings {
        struct FanStrings { let helperUnavailable = "fan unavailable" }
        static func fanControl(_ language: String) -> FanStrings { FanStrings() }
        struct ResetStrings {
            let restoreFailed = "restore devices and shortcuts"
        }
        static func factoryReset(_ language: String) -> ResetStrings { ResetStrings() }
    }

    static func run(_ suite: TestSuite) {
        func reset(allowRule: Bool, spacesRestore: Bool = true) {
            events = []
            suspensionAllowed = true
            sleepRestoreAllowed = true
            detachAllowed = true
            ruleRemovalAllowed = allowRule
            tccResetAllowed = true
            finderResetAllowed = true
            fanHelperWasRegistered = true
            fanRegistrationRestored = true
            schedulingFails = false
            cancelFails = false
            loginUnregisterThrows = false
            SMAppService.mainApp.status = .notRegistered
            loginWanted = true
            anotherCopy = false
            displayPending = false
            microphonePending = false
            shortcutsRestore = true
            SpacesOrderHold.restores = spacesRestore
        }

        reset(allowRule: true)
        suspensionAllowed = false
        var cleared: Bool?
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == true
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "login", "rule", "tccutil", "refresh permissions", "restore keep awake", "finder resume", "resume brightness"],
                     "a mouse journal kept for a disconnected device does not block clearing permissions, found \(events)")

        reset(allowRule: true)
        sleepRestoreAllowed = false
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == false
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "failed sleep restoration keeps the recovery rule and TCC grants, but still clears Finder enablement, found \(events)")

        reset(allowRule: true)
        detachAllowed = false
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == false
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "failed system detach keeps the recovery rule, rearms closed-lid mode and still clears Finder enablement, found \(events)")

        reset(allowRule: false)
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == false
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "login", "rule", "tccutil", "refresh permissions", "restore keep awake", "finder resume", "resume features", "resume brightness"],
                     "a refused password request reports partial clear and restores closed-lid mode, found \(events)")

        reset(allowRule: true)
        tccResetAllowed = false
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == false
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "login", "rule", "tccutil", "refresh permissions", "restore keep awake", "finder resume", "resume features", "resume brightness"],
                     "a failed TCC reset still attempts the Finder reset and reports partial clear, found \(events)")

        reset(allowRule: true)
        finderResetAllowed = false
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == false
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "login", "rule", "tccutil", "refresh permissions", "restore keep awake", "finder resume", "resume features", "resume brightness"],
                     "failure to disable the Finder extension is a partial permission reset")

        reset(allowRule: true)
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == true
                        && events == ["suspend", "finder drain", "finder reset", "sleep", "fan", "login", "rule", "tccutil", "refresh permissions", "restore keep awake", "finder resume", "resume brightness"],
                     "clear permissions succeeds when the rule and permissions are removed, found \(events)")

        reset(allowRule: false)
        var failure: String?
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "rule kept"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a refused password request stops a full uninstall before anything is removed, found \(events)")

        reset(allowRule: true)
        sleepRestoreAllowed = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "stopped"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "failed sleep restoration does not reset the closed-lid session, found \(events)")

        reset(allowRule: true)
        tccResetAllowed = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "rule kept"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "finder reset", "tccutil", "restore fan registration", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a failed permission reset restores the prior fan helper and keeps login, found \(events)")

        reset(allowRule: true)
        tccResetAllowed = false
        fanRegistrationRestored = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "rule kept\nfan unavailable"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "finder reset", "tccutil", "restore fan registration", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "failed fan registration tells the user the helper is unavailable, found \(events)")

        reset(allowRule: true)
        tccResetAllowed = false
        fanHelperWasRegistered = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "rule kept"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "finder reset", "tccutil", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a failed reset does not register a helper the user never had, found \(events)")

        reset(allowRule: true)
        detachAllowed = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "stopped"
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a failed fan-helper detach keeps permissions and login intact, found \(events)")

        reset(allowRule: true)
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == nil
                        && events == ["suspend", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "finder reset", "tccutil", "login", "preferences", "trash"],
                     "a full uninstall detaches the fan helper before permission reset and login afterward, found \(events)")

        reset(allowRule: true)
        finderResetAllowed = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure != nil && events.contains("finder reset")
                        && !events.contains("preferences") && !events.contains("trash"),
                     "uninstall retains app data when Finder extension disablement fails")

        reset(allowRule: true)
        suspensionAllowed = false
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "stopped"
                        && events == ["suspend", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a full uninstall still waits for mouse acceleration before deleting its journal, found \(events)")

        reset(allowRule: true, spacesRestore: false)
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "stopped"
                        && events == ["suspend", "finder drain", "spaces", "refresh permissions", "finder resume", "resume features", "resume brightness"],
                     "a failed Space restore stops a full uninstall before sleep, the rule or anything else is touched, found \(events)")

        for keepPermissions in [false, true] {
            reset(allowRule: true)
            failure = nil
            loginUnregisterThrows = true  // macOS also throws for an already absent item
            Host.factoryReset(keepPermissions: keepPermissions) { failure = $0 }
            DispatchQueue.main.flush()
            let expected = ["prepare", "suspend", "restore shortcuts", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan"]
                + (keepPermissions ? [] : ["finder reset", "tccutil"]) + ["login", "schedule reset"]
            suite.expect(failure == nil && !loginWanted && events == expected,
                         "reset restores system changes, honors the grant choice and schedules on main, found \(events)")
        }

        for status in [SMAppService.Status.enabled, .requiresApproval] {
            reset(allowRule: true)
            failure = nil
            loginUnregisterThrows = true
            SMAppService.mainApp.status = status
            Host.factoryReset(keepPermissions: true) { failure = $0 }
            DispatchQueue.main.flush()
            suite.expect(failure == "login still registered" && loginWanted
                            && events == ["prepare", "suspend", "restore shortcuts", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "login", "restore fan registration", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness", "cancel preparation"],
                         "a registered login item blocks reset, keeps the intent and restores services, found \(events)")
        }

        reset(allowRule: true)
        schedulingFails = true
        failure = nil
        Host.factoryReset(keepPermissions: true) { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "schedule failed"
                        && events == ["prepare", "suspend", "restore shortcuts", "finder drain", "spaces", "sleep", "rule", "fan registration", "fan", "login", "schedule reset", "restore fan registration", "restore keep awake", "refresh permissions", "finder resume", "resume features", "resume brightness", "cancel preparation"],
                     "failure to schedule reset reports its reason and rearms the running app, found \(events)")

        reset(allowRule: true)
        anotherCopy = true
        failure = nil
        Host.factoryReset(keepPermissions: false) { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "quit the other copy" && events == ["prepare"] && loginWanted,
                     "a second running copy blocks factory reset before any system changes, found \(events)")

        reset(allowRule: true)
        suspensionAllowed = false
        cancelFails = true
        failure = nil
        Host.factoryReset(keepPermissions: true) { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == "stopped\nconfig restore failed" && !events.contains("schedule reset"),
                     "reset reports an unsuccessful configuration rollback alongside the original failure")

        for setPending in [{ microphonePending = true }, { displayPending = true }, { shortcutsRestore = false }] {
            reset(allowRule: true)
            setPending()
            failure = nil
            Host.factoryReset(keepPermissions: false) { failure = $0 }
            DispatchQueue.main.flush()
            suite.expect(failure == "restore devices and shortcuts" && !events.contains("rule")
                            && !events.contains("schedule reset") && events.contains("cancel preparation")
                            && (!displayPending || events.contains("restore displays")),
                         "unresolved microphone, display or system shortcut recovery blocks reset and releases its lock, found \(events)")
        }

        reset(allowRule: true)
        loginUnregisterThrows = true
        SMAppService.mainApp.status = .enabled
        Host.clearPermissions { cleared = $0 }
        DispatchQueue.main.flush()
        suite.expect(cleared == true && !loginWanted && events.contains("rule") && events.contains("tccutil"),
                     "clearing permissions keeps its best-effort login detach and clears grants, found \(events)")

        reset(allowRule: true)
        loginUnregisterThrows = true
        SMAppService.mainApp.status = .enabled
        failure = nil
        Host.uninstallCompletely { failure = $0 }
        DispatchQueue.main.flush()
        suite.expect(failure == nil && !loginWanted && events.contains("trash"),
                     "complete uninstall keeps its best-effort login detach, found \(events)")

        FanControlRemovalContract.run(suite)
    }
}

enum FanControlRemovalContract {
    enum FanControlRemovalError: Error { case operationNotPermitted }

    final class SMAppService {
        enum Status { case notRegistered, enabled, requiresApproval, notFound }
        var status: Status = .notFound
        var unregisterFails = false
        var unregisterAttempts = 0
        func unregister() throws {
            unregisterAttempts += 1
            if unregisterFails { throw FanControlRemovalError.operationNotPermitted }
            status = .notRegistered
        }
    }

    enum DefaultsKey {
        static let fanControlRecoveryNeeded = "fanControlRecoveryNeeded"
    }

    final class UserDefaults {
        static let standard = UserDefaults()
        var values: [String: Bool] = [:]
        func bool(forKey key: String) -> Bool { values[key] ?? false }
    }

    enum FanControlIdentifiers {
        static let helperID = "com.vorssaint.tests.fan-control"
        static let helperCodeRequirement = "identifier \"com.vorssaint.tests.fan-control\""
    }

    typealias FanControlXPCProtocol = SelfUninstallFanControlXPCProtocol

    struct NSXPCInterface {
        init(with protocol: Any.Type) {}
    }

    final class NSXPCConnection {
        enum Options { case privileged }
        static var restoreReply: Data?
        static var restoreCalls = 0
        var remoteObjectInterface: NSXPCInterface?
        init(machServiceName: String, options: Options) {}
        func setCodeSigningRequirement(_ requirement: String) {}
        func activate() {}
        func invalidate() {}
        func remoteObjectProxyWithErrorHandler(_ handler: @escaping (Error) -> Void) -> Any {
            Proxy(handler: handler)
        }
        private struct Proxy: FanControlXPCProtocol {
            let handler: (Error) -> Void
            func restoreAutomatic(withReply reply: @escaping (Data) -> Void) {
                NSXPCConnection.restoreCalls += 1
                if let data = NSXPCConnection.restoreReply { reply(data) }
                else { handler(FanControlRemovalError.operationNotPermitted) }
            }
        }
    }

    typealias FanControlIPC = FanControlResumeContract.FanControlIPC

    static var appService = SMAppService()

    static func run(_ suite: TestSuite) {
        func reset(status: SMAppService.Status, recoveryNeeded: Bool = false,
                   unregisterFails: Bool = false, restoreReply: Data? = nil) {
            let service = SMAppService()
            service.status = status
            service.unregisterFails = unregisterFails
            appService = service
            UserDefaults.standard.values = recoveryNeeded ? [DefaultsKey.fanControlRecoveryNeeded: true] : [:]
            NSXPCConnection.restoreCalls = 0
            NSXPCConnection.restoreReply = restoreReply
        }

        // Fresh install: macOS reports `.notFound` for an unregistered bundled
        // daemon and throws `Operation not permitted` if unregister() is called.
        reset(status: .notFound, unregisterFails: true)
        suite.expect(!FanControlRemoval.hasRegisteredHelperForRemoval
                        && FanControlRemoval.restoreAndUnregisterForRemoval()
                        && appService.unregisterAttempts == 0,
                     "an unregistered bundled daemon reporting notFound detaches cleanly without calling unregister")

        reset(status: .notFound, recoveryNeeded: true, unregisterFails: true)
        suite.expect(!FanControlRemoval.restoreAndUnregisterForRemoval() && appService.unregisterAttempts == 0,
                     "a missing helper with pending fan recovery stops removal without unregistering")

        reset(status: .notRegistered, unregisterFails: true)
        suite.expect(!FanControlRemoval.hasRegisteredHelperForRemoval
                        && FanControlRemoval.restoreAndUnregisterForRemoval()
                        && appService.unregisterAttempts == 0,
                     "a notRegistered daemon detaches cleanly without calling unregister")

        reset(status: .requiresApproval, recoveryNeeded: false, unregisterFails: false)
        suite.expect(FanControlRemoval.hasRegisteredHelperForRemoval
                        && FanControlRemoval.restoreAndUnregisterForRemoval()
                        && appService.unregisterAttempts == 1 && appService.status == .notRegistered,
                     "a pending approval registration is unregistered during removal")

        reset(status: .requiresApproval, recoveryNeeded: false, unregisterFails: true)
        suite.expect(!FanControlRemoval.restoreAndUnregisterForRemoval() && appService.unregisterAttempts == 1,
                     "a failed unregister on a pending approval registration stops removal")

        reset(status: .requiresApproval, recoveryNeeded: true, unregisterFails: false)
        suite.expect(!FanControlRemoval.restoreAndUnregisterForRemoval() && appService.unregisterAttempts == 0,
                     "a pending fan recovery keeps an unapproved helper registered and stops removal")

        let restoredAutomatic = FanControlIPC.encode(FanControlResponse(
            succeeded: true, snapshot: .empty, error: nil,
            supportsOwnedRestore: nil, localStopReason: nil, retryableApply: nil))
        reset(status: .enabled, restoreReply: restoredAutomatic)
        suite.expect(FanControlRemoval.hasRegisteredHelperForRemoval
                        && FanControlRemoval.restoreAndUnregisterForRemoval()
                        && NSXPCConnection.restoreCalls == 1 && appService.unregisterAttempts == 1,
                     "an enabled helper restores automatic control before unregistering")

        let stillCooling = FanControlIPC.encode(FanControlResponse(
            succeeded: true,
            snapshot: FanControlSnapshot(fans: [], isCooling: true, endsAt: nil, stopReason: nil,
                                         coolingLevel: 50, configuration: nil),
            error: nil, supportsOwnedRestore: nil, localStopReason: nil, retryableApply: nil))
        reset(status: .enabled, restoreReply: stillCooling)
        suite.expect(!FanControlRemoval.restoreAndUnregisterForRemoval()
                        && NSXPCConnection.restoreCalls == 1 && appService.unregisterAttempts == 0,
                     "an enabled helper that remains in manual control is never unregistered")
    }
}
