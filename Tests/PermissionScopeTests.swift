// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

enum PermissionScopeTests {
    static func run(_ suite: TestSuite) {
        var queries = 0
        let missing = AccessibilityScope.resolve(trusted: false) {
            queries += 1
            return true
        }
        suite.expect(missing == .missing && !missing.isGranted && queries == 0,
                     "no access needs no extra check or permission prompt")
        let legacy = AccessibilityScope.resolve(trusted: true) { nil }
        suite.expect(legacy == .granted && legacy.isGranted, "older grants survive without new SDK symbols")
        let partial = AccessibilityScope.resolve(trusted: true) { false }
        let full = AccessibilityScope.resolve(trusted: true) { true }
        suite.expect(partial == .partial && partial.isGranted, "selected apps stay usable")
        suite.expect(full == .granted && full.isGranted && partial != full,
                     "widening access can restart previously unavailable features")
        suite.expect(AccessibilityScope.current().isGranted == AXIsProcessTrusted(),
                     "the local API and the feature gate agree without prompting")

        // Compare the complete URLs passed to NSWorkspace. Older Foundation
        // versions don't consistently expose a query for this URL scheme.
        let legacySettings = "x-apple.systempreferences:com.apple.preference.security"
        for pane in ["Privacy_Accessibility", "Privacy_AllFiles"] {
            let original = PrivacySettings.url(for: pane, scoped: false)
            suite.expect(original.absoluteString == "\(legacySettings)?\(pane)",
                         "older macOS keeps the original Settings URL for \(pane)")
            let modern = PrivacySettings.url(for: pane, scoped: true)
            suite.expect(modern.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)",
                         "27.3 uses the Settings extension and leaves any unrelated subpane")
        }
        let capture = PrivacySettings.url(for: "Privacy_ScreenCapture", scoped: true)
        suite.expect(capture.absoluteString == "\(legacySettings)?Privacy_ScreenCapture",
                     "the independent Screen Recording route is unchanged")

        suite.expect(PermissionPreflight.diskStatus(0) == true && PermissionPreflight.diskStatus(1) == false,
                     "preflight distinguishes a full grant and a refusal")
        for code in [nil, 2, -1, Int32.max] as [Int32?] {
            suite.expect(PermissionPreflight.diskStatus(code) == nil,
                         "an unavailable or unfamiliar preflight cannot assert a grant or a denial")
        }
        var trashReads = 0
        let inactive = DiskAccess.read(watchingTrash: false, fullAccess: { nil }) {
            trashReads += 1
            return .allowed
        }
        suite.expect(trashReads == 0 && inactive.full == nil && !inactive.limited,
                     "opening permissions does not touch the Trash or invent a denial")
        for fullAccess in [true, false, nil] as [Bool?] {
            for trash in [TrashAccess.allowed, .denied, .unknown] {
                let state = DiskAccess.read(watchingTrash: true, fullAccess: { fullAccess }) { trash }
                suite.expect(state.full == fullAccess && state.trash == trash,
                             "a directory never determines full disk access")
                suite.expect(state.limited == (fullAccess == false && trash == .allowed),
                             "show a folder-only grant only when both signals are known")
                for running in [false, true] {
                    let allowed = trash.permitsWatching(alreadyWatching: running, fullDiskAccess: fullAccess == true)
                    let expected = trash == .allowed || (trash == .unknown && (running || fullAccess == true))
                    suite.expect(allowed == expected, "a temporary error preserves a running watcher, denial stops it")
                }
            }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let trash = root.appendingPathComponent(".Trash")
            suite.expect(TrashAccess.check(trash) == .unknown, "absent Trash is not a denial")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
            suite.expect(TrashAccess.check(trash) == .allowed, "an accessible empty folder works")
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: trash.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path) }
            if geteuid() != 0 {
                suite.expect(TrashAccess.check(trash) == .denied, "a real filesystem refusal is not a missing folder")
            }
        } catch {
            suite.expect(false, "could not build an isolated Trash fixture: \(error)")
        }

        // Inject AX results without asking for or clearing any live permission.
        let element = AXUIElementCreateSystemWide()
        for result in [AXError.success, .apiDisabled, .noValue, .cannotComplete, .attributeUnsupported] {
            do {
                let value = try AccessibilityRead.attribute(element, "AXFocusedWindow") { _, _, value in
                    value.pointee = "window" as CFString
                    return result
                }
                suite.expect(result != .apiDisabled && (value as? String) == (result == .success ? "window" : nil),
                             "only missing attributes permit the ordinary fallback")
            } catch is AccessibilityRead.Denied {
                suite.expect(result == .apiDisabled, "only permission denial stops the search")
            } catch {
                suite.expect(false, "unexpected AX failure: \(error)")
            }
        }
        for language in AppLanguage.allCases {
            let guide = FeatureStrings.permissionGuide(language)
            let hub = FeatureStrings.hub(language)
            suite.expect(guide.partial != hub.statusGranted && guide.partial != hub.statusMissing
                         && !guide.partial.isEmpty, "distinct partial status in \(language)")
            suite.expect(!guide.partialHint.isEmpty && !guide.overrideStaleHint.isEmpty
                         && guide.appControlInstructions.contains(guide.appControl)
                         && guide.diskInstructions(hub).contains(hub.permFullDisk)
                         && guide.diskHint.contains("+") && !guide.trashHint.isEmpty,
                         "both new privacy routes include the localized instructions in \(language)")
        }
    }
}
