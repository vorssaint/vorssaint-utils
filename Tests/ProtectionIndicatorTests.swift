// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The opt-in "hide the System & App Protection Override indicator" service.
///
/// The committed baseline is guidance only, so these checks pin down: the
/// default and the gate, that nothing foreign is written when the gate is shut,
/// the write-ahead marker, an enable/disable round trip that restores the
/// captured origin, and recovery from a simulated crash. A fake backend stands
/// in for the private-API layer so no real macOS preference is touched.
enum ProtectionIndicatorTests {
    /// Records every write and captures whether the revert marker already
    /// existed at the moment of the first foreign write.
    final class FakeBackend: ProtectionIndicatorBackend {
        var isAvailable = true
        var hidden = false
        var applyCalls = 0
        var restoreCalls = 0
        var failApply = false
        var lastRestoreOrigin: ProtectionIndicatorOrigin?
        var markerExists: (() -> Bool)?
        var markerWasPresentAtApply: Bool?

        func currentState() -> ProtectionIndicatorOrigin {
            // Pretend the fallback pref exists and is set whenever visible.
            ProtectionIndicatorOrigin(liveActivityHidden: hidden,
                                      fallbackIconPreference: hidden ? false : true)
        }

        func apply(bundleID: String) -> Bool {
            applyCalls += 1
            markerWasPresentAtApply = markerExists?()
            if failApply { return false }
            hidden = true
            return true
        }

        func restore(to origin: ProtectionIndicatorOrigin, bundleID: String) -> Bool {
            restoreCalls += 1
            lastRestoreOrigin = origin
            hidden = origin.liveActivityHidden
            return true
        }
    }

    final class Flags {
        var scoped = true
        var grant = true
    }

    static func run(_ suite: TestSuite) {
        suite.run("protection indicator") {
            suite.expect(Defaults.registeredDefaults[DefaultsKey.hideSystemAppProtectionIndicator] as? Bool == false,
                         "the hide-indicator option is off by default")
            suite.expect(SettingsBackupSupport.exportKeys()
                            .contains(DefaultsKey.hideSystemAppProtectionIndicator),
                         "the opt-in travels in settings backup like other registered preferences")

            func makeDefaults(toggle: Bool) -> (UserDefaults, String) {
                let domain = "vorss.tests.protection-indicator." + UUID().uuidString
                let defaults = UserDefaults(suiteName: domain)!
                defaults.removePersistentDomain(forName: domain)
                defaults.set(toggle, forKey: DefaultsKey.hideSystemAppProtectionIndicator)
                return (defaults, domain)
            }

            func markerURL() -> URL {
                URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("protection-indicator-\(UUID().uuidString).json")
            }

            func makeService(backend: FakeBackend, defaults: UserDefaults,
                             flags: Flags, url: URL) -> ProtectionIndicatorService {
                backend.markerExists = { FileManager.default.fileExists(atPath: url.path) }
                return ProtectionIndicatorService(
                    backend: backend, markerURL: url, defaults: defaults,
                    bundleID: "com.vorssaint.test",
                    supportsScopedAccess: { flags.scoped },
                    hasGrant: { flags.grant })
            }

            // 1. Off, but otherwise eligible: nothing happens.
            do {
                let (defaults, domain) = makeDefaults(toggle: false)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let url = markerURL()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(service.mode == .inactive && backend.applyCalls == 0
                             && !FileManager.default.fileExists(atPath: url.path),
                             "an off option writes nothing")
            }

            // 2. On, but the OS has no scoped access.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let flags = Flags(); flags.scoped = false
                let service = makeService(backend: backend, defaults: defaults, flags: flags, url: markerURL())
                service.start()
                suite.expect(service.mode == .inactive && backend.applyCalls == 0,
                             "no scoped support leaves the option inert")
            }

            // 3. On and scoped, but no Accessibility grant: the option stays
            //    inert and writes nothing.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let flags = Flags(); flags.grant = false
                let service = makeService(backend: backend, defaults: defaults, flags: flags, url: markerURL())
                service.start()
                suite.expect(service.mode == .inactive && backend.applyCalls == 0,
                             "a missing grant leaves the option inert")
            }

            // 4. Eligible, but the backend is the baseline unavailable one.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend(); backend.isAvailable = false
                let url = markerURL()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(service.mode == .guidanceOnly && backend.applyCalls == 0
                             && !FileManager.default.fileExists(atPath: url.path),
                             "the baseline backend offers guidance and writes nothing")
            }

            // 5. Eligible and available: write-ahead marker, then apply.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let url = markerURL()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(service.mode == .suppressed && backend.applyCalls == 1,
                             "an opt-in with a partial grant and a backend hides the surfaces")
                suite.expect(backend.markerWasPresentAtApply == true,
                             "the revert marker is written before the first foreign write")
                suite.expect(FileManager.default.fileExists(atPath: url.path),
                             "the revert marker is on disk while the surfaces are hidden")

                // Round trip: turning the option off restores the exact origin.
                defaults.set(false, forKey: DefaultsKey.hideSystemAppProtectionIndicator)
                service.refresh()
                suite.expect(service.mode == .inactive && backend.restoreCalls == 1,
                             "turning the option off restores the surfaces")
                suite.expect(backend.lastRestoreOrigin == ProtectionIndicatorOrigin(
                                liveActivityHidden: false, fallbackIconPreference: true),
                             "restore uses the origin captured before the first write")
                suite.expect(!FileManager.default.fileExists(atPath: url.path),
                             "the marker is cleared after a successful restore")
                try? FileManager.default.removeItem(at: url)
            }

            // 6. A refused write leaves guidance, with no stale marker.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend(); backend.failApply = true
                let url = markerURL()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(service.mode == .unavailable && backend.applyCalls == 1
                             && !FileManager.default.fileExists(atPath: url.path),
                             "a refused write reports unavailable and leaves no marker behind")
            }

            // 7. A crash between apply and restore is recovered on next launch.
            //    Simulate the leftover marker directly, since a living service
            //    would (correctly) restore inline when the option flips off.
            do {
                let (defaults, domain) = makeDefaults(toggle: false)
                defer { defaults.removePersistentDomain(forName: domain) }
                let url = markerURL()
                let origin = ProtectionIndicatorOrigin(liveActivityHidden: false,
                                                       fallbackIconPreference: nil)
                let marker = ProtectionIndicatorRevertMarker(
                    bundleID: "com.vorssaint.test", origin: origin, appliedAt: Date())
                try? JSONEncoder().encode(marker).write(to: url)

                let backend = FakeBackend()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(backend.restoreCalls == 1
                             && backend.lastRestoreOrigin == origin
                             && service.mode == .inactive
                             && !FileManager.default.fileExists(atPath: url.path),
                             "a marker left by an abnormal exit is restored on the next launch")
                try? FileManager.default.removeItem(at: url)
            }

            // 8. Restoring when nothing was ever written is a harmless no-op.
            do {
                let (defaults, domain) = makeDefaults(toggle: false)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: markerURL())
                service.restore()
                suite.expect(backend.restoreCalls == 0 && service.mode == .inactive,
                             "restoring without a marker does nothing")
            }

            // 9. An explicit restore() (quit or uninstall) is final: a
            //    refresh landing afterwards must not re-hide the indicator
            //    while the option is still on.
            do {
                let (defaults, domain) = makeDefaults(toggle: true)
                defer { defaults.removePersistentDomain(forName: domain) }
                let backend = FakeBackend()
                let url = markerURL()
                let service = makeService(backend: backend, defaults: defaults, flags: Flags(), url: url)
                service.start()
                suite.expect(service.mode == .suppressed && backend.applyCalls == 1,
                             "the option applies before the quit")
                service.restore()
                let callsAfterRestore = backend.applyCalls
                service.refresh()
                suite.expect(backend.applyCalls == callsAfterRestore
                             && service.mode == .inactive
                             && !FileManager.default.fileExists(atPath: url.path),
                             "explicit restore is final: a later refresh does not re-apply while quitting")
            }
        }

        suite.run("protection indicator backend") {
            // A fake pair of C entry points, so no real accessibility state is
            // read or written while the domains are temporary.
            ProtectionIndicatorAXFake.hidden = false
            let symbols = AXProtectionIndicatorBackend.Symbols(
                getHidden: protectionIndicatorFakeGet,
                setHidden: protectionIndicatorFakeSet)
            let statusDomain = "vorss.tests.status.visiblecc." + UUID().uuidString
            let libAccessDomain = "vorss.tests.liveactivity." + UUID().uuidString

            // A fake /usr/bin/defaults that answers against an in-memory domain
            // instead of touching real preferences.
            final class FakeDefaults {
                var hiddenClients: [String] = []

                func run(_ args: [String]) -> Data? {
                    if args.count >= 2, args[0] == "export" {
                        let plist: [String: Any] = hiddenClients.isEmpty
                            ? [:] : ["APIUsageLiveActivityHiddenClients": hiddenClients]
                        return try? PropertyListSerialization.data(fromPropertyList: plist,
                                                                   format: .xml, options: 0)
                    }
                    if args.count >= 4, args[0] == "write",
                       args[2] == "APIUsageLiveActivityHiddenClients" {
                        hiddenClients = Array(args.dropFirst(4))
                        return Data()
                    }
                    if args.count >= 2, args[0] == "delete" { return Data() }
                    return nil
                }
            }
            let fakeDefaults = FakeDefaults()
            let defaultsRunner: ([String]) -> Data? = { fakeDefaults.run($0) }

            // Seed a temporary Control Center domain with one other app in
            // trackedApplications, in the key/value-pair shape Control Center
            // itself writes.
            let ccDomain = uniqueTempPlistPath(for: "controlcenter")
            defer {
                CFPreferencesSetValue("trackedApplications" as CFString, nil,
                                      ccDomain as CFString, kCFPreferencesCurrentUser,
                                      kCFPreferencesAnyHost)
            }
            let otherKey: [String: Any] = ["bundle": ["_0": "com.example.other"]]
            let otherValue: [String: Any] = ["isAllowed": true,
                                              "location": otherKey,
                                              "menuItemLocations": [otherKey]]
            let seed = [otherKey, otherValue] as [Any]
            if let seedData = try? PropertyListSerialization.data(
                fromPropertyList: seed, format: .binary, options: 0) {
                CFPreferencesSetValue("trackedApplications" as CFString, seedData as CFData,
                                      ccDomain as CFString, kCFPreferencesCurrentUser,
                                      kCFPreferencesAnyHost)
                CFPreferencesSynchronize(ccDomain as CFString, kCFPreferencesCurrentUser,
                                         kCFPreferencesAnyHost)
            }

            let backend = AXProtectionIndicatorBackend(
                clientID: "com.vorssaint.test",
                symbols: symbols,
                statusItemDomain: statusDomain,
                controlCenterDomainPath: ccDomain,
                universalAccessDomain: libAccessDomain,
                defaultsRunner: defaultsRunner)

            suite.expect(backend.isAvailable, "an injected symbol pair makes the backend available")

            // Fresh state: nothing hidden, no fallback icon pref, no allowlist.
            let origin = backend.currentState()
            suite.expect(origin.liveActivityHidden == false
                         && origin.fallbackIconPreference == nil
                         && origin.fallbackIconAnyHostCaptured
                         && origin.controlCenterAllowlistCaptured
                         && origin.controlCenterAllowlistAllowed == nil,
                         "the origin captures the initial live-activity and fallback-pref state")

            // Apply: hides the Live Activity and the fallback icon preference.
            fakeDefaults.hiddenClients = ["com.other.app"]
            suite.expect(backend.apply(bundleID: "com.vorssaint.test")
                         && ProtectionIndicatorAXFake.hidden,
                         "apply hides the Live Activity and the preferences")
            suite.expect(fakeDefaults.hiddenClients.contains("com.vorssaint.test"),
                         "the live-activity hidden list persists the client id")
            suite.expect(backend.readVisibility(host: kCFPreferencesCurrentHost) == false,
                         "apply clears the fallback icon current-host preference")
            suite.expect(backend.readVisibility(host: kCFPreferencesAnyHost) == false,
                         "apply clears the fallback icon any-host preference")

            func allowlistedValue() -> Bool? {
                guard let raw = CFPreferencesCopyValue("trackedApplications" as CFString,
                                                       ccDomain as CFString,
                                                       kCFPreferencesCurrentUser,
                                                       kCFPreferencesAnyHost) as? Data,
                      let entries = (try? PropertyListSerialization.propertyList(
                          from: raw, format: nil)) as? [Any]
                else { return nil }
                for index in stride(from: 0, to: entries.count - 1, by: 2) {
                    guard let key = entries[index] as? [String: Any],
                          (key["bundle"] as? [String: Any])?["_0"] as? String
                            == "com.apple.accessibility.AXVisualSupportAgent",
                          let value = entries[index + 1] as? [String: Any]
                    else { continue }
                    return value["isAllowed"] as? Bool
                }
                return nil
            }
            suite.expect(allowlistedValue() == false,
                         "apply disallows AXVisualSupportAgent in Control Center's allowlist")

            // Restore: puts the list back to the captured origin.
            suite.expect(backend.restore(to: origin, bundleID: "com.vorssaint.test")
                         && !ProtectionIndicatorAXFake.hidden,
                         "restore shows the Live Activity again")
            suite.expect(!fakeDefaults.hiddenClients.contains("com.vorssaint.test"),
                         "the live-activity hidden list no longer holds the client id")
            suite.expect(backend.readVisibility(host: kCFPreferencesCurrentHost) == nil,
                         "restore deletes the fallback icon preference that was absent")
            suite.expect(allowlistedValue() == nil,
                         "restore removes the allowlist entry that was absent")

            // A refused write (defaultsRunner cannot persist) makes apply
            // report failure instead of claiming success.
            let deniedDefaults: ([String]) -> Data? = { _ in nil }
            let denied = AXProtectionIndicatorBackend(
                clientID: "com.vorssaint.test", symbols: symbols,
                statusItemDomain: statusDomain, controlCenterDomainPath: ccDomain,
                universalAccessDomain: libAccessDomain, defaultsRunner: deniedDefaults)
            suite.expect(!denied.apply(bundleID: "com.vorssaint.test"),
                         "apply reports failure when the persisted list cannot be verified")

            // An older marker decodes leniently instead of blocking a restore.
            let legacy = "{\"liveActivityHidden\":false,\"fallbackIconPreference\":true}"
            let decoded = try? JSONDecoder().decode(ProtectionIndicatorOrigin.self,
                                                   from: Data(legacy.utf8))
            suite.expect(decoded == ProtectionIndicatorOrigin(liveActivityHidden: false,
                                                              fallbackIconPreference: true),
                         "a marker without the any-host fields still decodes")
        }
    }
}

/// Shared fake accessibility state for the backend tests. The C entry points
/// cannot capture context, so the state lives at file scope.
private enum ProtectionIndicatorAXFake {
    static var hidden = false
}

private func protectionIndicatorFakeGet(_ id: CFString) -> Bool {
    ProtectionIndicatorAXFake.hidden
}

private func protectionIndicatorFakeSet(_ id: CFString, _ value: Bool) -> Bool {
    ProtectionIndicatorAXFake.hidden = value
    return true
}

/// A unique temporary file path (no `.plist` suffix) for isolated CFPreferences
/// path-domain tests.
private func uniqueTempPlistPath(for name: String) -> String {
    NSString.path(withComponents: [
        NSTemporaryDirectory(),
        "vorss-tests-\(name)-\(UUID().uuidString)"
    ])
}
