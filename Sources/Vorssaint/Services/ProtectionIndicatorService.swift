// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the app can do about the macOS 27.3 "System & App Protection Override"
/// indicator that macOS draws while Vorssaint holds a partial Accessibility
/// grant.
///
/// macOS owns the indicator (a Live Activity and a fallback menu-bar icon). The
/// shipping backend in `AXProtectionIndicatorBackend.swift` suppresses both and
/// restores them exactly; the service below owns the opt-in gate, the
/// write-ahead revert marker and the crash-safe restore contract, which the
/// tests exercise against an injected fake backend.
enum ProtectionIndicatorMode: Equatable {
    /// The option is off, unsupported here, or no partial/scoped grant is active.
    case inactive
    /// The option is on and the app offers guidance only.
    case guidanceOnly
    /// The option is on and a backend suppressed the indicator surfaces.
    case suppressed
    /// The option is on, a backend was expected, but the write was refused.
    case unavailable
}

/// The original state of the macOS-owned surfaces a backend touches, captured
/// so a restore can put them back exactly, including keys that were absent.
struct ProtectionIndicatorOrigin: Codable, Equatable {
    var liveActivityHidden: Bool
    /// `nil` means the fallback-icon preference did not exist before Vorssaint
    /// wrote it, so a restore must delete it rather than set a value.
    var fallbackIconPreference: Bool?
    /// The same fallback-icon preference in the any-host scope. The macOS
    /// status item reads whichever scope it finds, so both are captured.
    var fallbackIconPreferenceAnyHost: Bool?
    /// Whether the any-host scope was captured. Markers written before this
    /// field existed leave it false, and restore the current-host scope only.
    var fallbackIconAnyHostCaptured: Bool = false
    /// Whether Control Center's `trackedApplications` allowlist value for
    /// AXVisualSupportAgent was captured.  Markers written before this field
    /// existed leave it false, and restore leaves that list alone.
    var controlCenterAllowlistCaptured: Bool = false
    /// The captured allowlist value: true when the entry existed and was
    /// allowed, false when it existed and was already disallowed, nil when
    /// there was no entry (a restore must remove the entry Vorssaint added).
    var controlCenterAllowlistAllowed: Bool?

    init(liveActivityHidden: Bool,
         fallbackIconPreference: Bool?,
         fallbackIconPreferenceAnyHost: Bool? = nil,
         fallbackIconAnyHostCaptured: Bool = false,
         controlCenterAllowlistCaptured: Bool = false,
         controlCenterAllowlistAllowed: Bool? = nil) {
        self.liveActivityHidden = liveActivityHidden
        self.fallbackIconPreference = fallbackIconPreference
        self.fallbackIconPreferenceAnyHost = fallbackIconPreferenceAnyHost
        self.fallbackIconAnyHostCaptured = fallbackIconAnyHostCaptured
        self.controlCenterAllowlistCaptured = controlCenterAllowlistCaptured
        self.controlCenterAllowlistAllowed = controlCenterAllowlistAllowed
    }

    private enum CodingKeys: String, CodingKey {
        case liveActivityHidden, fallbackIconPreference, fallbackIconPreferenceAnyHost
        case fallbackIconAnyHostCaptured, controlCenterAllowlistCaptured
        case controlCenterAllowlistAllowed
    }

    /// Decode leniently: an older marker has neither the any-host value nor its
    /// capture flag, and deleting a key that was never captured would be wrong.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        liveActivityHidden = try container.decode(Bool.self, forKey: .liveActivityHidden)
        fallbackIconPreference = try container.decodeIfPresent(Bool.self, forKey: .fallbackIconPreference)
        fallbackIconPreferenceAnyHost = try container.decodeIfPresent(Bool.self, forKey: .fallbackIconPreferenceAnyHost)
        fallbackIconAnyHostCaptured = try container.decodeIfPresent(Bool.self, forKey: .fallbackIconAnyHostCaptured) ?? false
        controlCenterAllowlistCaptured = try container.decodeIfPresent(Bool.self, forKey: .controlCenterAllowlistCaptured) ?? false
        controlCenterAllowlistAllowed = try container.decodeIfPresent(Bool.self, forKey: .controlCenterAllowlistAllowed)
    }
}

/// The one seam tests replace. `AXProtectionIndicatorBackend` suppresses the
/// macOS-owned surfaces; `UnavailableProtectionIndicatorBackend` keeps the
/// guidance-only behavior on Macs where the private entry points are missing.
protocol ProtectionIndicatorBackend {
    /// Whether this Mac exposes a working suppression mechanism.
    var isAvailable: Bool { get }
    /// Read the current surface state without trusting a cached snapshot.
    func currentState() -> ProtectionIndicatorOrigin
    /// Hide the indicator surfaces. Returns whether the write was accepted.
    func apply(bundleID: String) -> Bool
    /// Put the surfaces back exactly as they were. Returns whether it worked.
    func restore(to origin: ProtectionIndicatorOrigin, bundleID: String) -> Bool
}

/// The fallback backend for Macs without the private entry points. It never
/// hides anything, so the service stays on guidance and writes nothing.
struct UnavailableProtectionIndicatorBackend: ProtectionIndicatorBackend {
    var isAvailable: Bool { false }
    func currentState() -> ProtectionIndicatorOrigin {
        ProtectionIndicatorOrigin(liveActivityHidden: false, fallbackIconPreference: nil)
    }
    func apply(bundleID: String) -> Bool { false }
    func restore(to origin: ProtectionIndicatorOrigin, bundleID: String) -> Bool { false }
}

/// Crash-safe record of the foreign state Vorssaint changed, written BEFORE the
/// first foreign write so an abnormal exit can still be undone on next launch.
struct ProtectionIndicatorRevertMarker: Codable, Equatable {
    var bundleID: String
    var origin: ProtectionIndicatorOrigin
    var appliedAt: Date
}

/// Owns the "Hide the System & App Protection Override indicator" option.
///
/// Thread-safe: `refresh()`/`restore()` run from the main thread (defaults
/// change, wake, unlock, timer) and from the uninstall teardown queue.
final class ProtectionIndicatorService {
    private let backend: ProtectionIndicatorBackend
    private let markerURL: URL
    private let defaults: UserDefaults
    private let bundleID: String
    private let supportsScopedAccess: () -> Bool
    private let hasGrant: () -> Bool
    private let now: () -> Date
    private let fileManager: FileManager

    private let lock = NSLock()
    private var defaultsObserver: NSObjectProtocol?
    private(set) var mode: ProtectionIndicatorMode = .inactive
    /// Set by an explicit `restore()` (quit, uninstall): no later refresh may
    /// re-apply the suppression while the process is shutting down. Without
    /// this, a defaults-change observer tick after `applicationWillTerminate`
    /// called restore() re-ran evaluateLocked() with the option still on and
    /// wrote the suppression straight back.
    private var isFinalRestore = false

    /// Posted on the main queue whenever `mode` changes, so the General page can
    /// show what the backend actually did.
    static let modeDidChange = Notification.Name("Vorssaint.protectionIndicatorModeDidChange")
    /// Posted when the backend found the Live Activity write was refused and the
    /// user should grant file access so `defaults write` can be used instead.
    static let accessNeeded = Notification.Name("Vorssaint.protectionIndicatorAccessNeeded")

    /// Set while the backend is asking the UI to grant file access; cleared
    /// once access is granted and the write is applied.
    private(set) var needsAccess: Bool = false

    init(backend: ProtectionIndicatorBackend,
         markerURL: URL,
         defaults: UserDefaults,
         bundleID: String,
         supportsScopedAccess: @escaping () -> Bool,
         hasGrant: @escaping () -> Bool,
         now: @escaping () -> Date = Date.init,
         fileManager: FileManager = .default) {
        self.backend = backend
        self.markerURL = markerURL
        self.defaults = defaults
        self.bundleID = bundleID
        self.supportsScopedAccess = supportsScopedAccess
        self.hasGrant = hasGrant
        self.now = now
        self.fileManager = fileManager
    }

    deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    /// Where the revert marker lives for the shipping app: the app's own
    /// Application Support directory, which `SelfUninstall.removePreferences()`
    /// removes on uninstall and which is independent of every foreign domain.
    static var defaultMarkerURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let id = Bundle.main.bundleIdentifier ?? "com.vorssaint.utils"
        return base.appendingPathComponent(id, isDirectory: true)
            .appendingPathComponent("protection-indicator-revert.json")
    }

    /// The option is on only when the user opted in, the OS supports scoped
    /// access, and Vorssaint actually holds an Accessibility grant. A missing
    /// grant keeps the option inert; both partial and full grants show the
    /// indicator, so both can hide it.
    var isEnabled: Bool {
        defaults.bool(forKey: DefaultsKey.hideSystemAppProtectionIndicator)
            && supportsScopedAccess()
            && hasGrant()
    }

    /// Recover an interrupted run, apply the current choice, and start watching
    /// for changes. Safe to call once at launch.
    func start() {
        lock.lock()
        defer { lock.unlock() }
        // An abnormal exit can leave a marker with the option off now; put the
        // system back before doing anything else.
        if markerExists() && !isEnabled {
            restoreLocked()
        }
        evaluateLocked()
        if defaultsObserver == nil {
            defaultsObserver = DefaultsChangeObserver.observe { [weak self] in
                self?.refresh()
            }
        }
    }

    /// Re-evaluate and apply or restore as the current state requires. Cheap and
    /// idempotent: it does nothing when the option is off.
    func refresh() {
        lock.lock()
        defer { lock.unlock() }
        evaluateLocked()
    }

    /// Call after the user granted file access in the Open panel: re-runs the
    /// apply so the Live Activity write uses `/usr/bin/defaults write`, which
    /// bypasses the in-process CFPreferences cache that made the first attempt
    /// look like a success.
    func grantAccessAndApply() {
        lock.lock()
        defer { lock.unlock() }
        needsAccess = false
        evaluateLocked()
    }

    /// Undo any foreign state Vorssaint wrote, from the marker. Idempotent and a
    /// no-op when nothing was written. Safe from any thread.
    func restore() {
        lock.lock()
        defer { lock.unlock() }
        // This is the shutdown/uninstall restore: nothing after it may re-apply.
        isFinalRestore = true
        restoreLocked()
    }

    // MARK: - Internals (call with `lock` held)

    /// Update `mode` under the lock and tell observers after releasing it.
    private func setMode(_ newMode: ProtectionIndicatorMode) {
        guard mode != newMode else { return }
        mode = newMode
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: ProtectionIndicatorService.modeDidChange, object: nil)
        }
    }

    private func evaluateLocked() {
        guard !isFinalRestore else { return }
        guard isEnabled else {
            needsAccess = false
            if markerExists() { restoreLocked() }
            setMode(.inactive)
            return
        }
        guard backend.isAvailable else {
            // Baseline: macOS owns the indicator, so guidance is all we offer.
            needsAccess = false
            setMode(.guidanceOnly)
            return
        }
        // Write-ahead: record the origin BEFORE the first foreign write so a
        // crash between here and restore can still be undone on next launch.
        let hadMarker = markerExists()
        if !hadMarker {
            writeMarker(ProtectionIndicatorRevertMarker(
                bundleID: bundleID,
                origin: backend.currentState(),
                appliedAt: now()))
        }
        if backend.apply(bundleID: bundleID) {
            needsAccess = false
            setMode(.suppressed)
        } else {
            // A fresh marker with nothing hidden would restore a no-op, so drop
            // it. Keep an older marker: the surfaces may still be hidden.
            if !hadMarker { removeMarker() }
            // The verification read found the write was refused. Ask the UI to
            // open the access panel so the next apply can use `defaults write`.
            needsAccess = true
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.accessNeeded, object: nil)
            }
            setMode(.unavailable)
        }
    }

    private func restoreLocked() {
        needsAccess = false
        guard let marker = readMarker() else {
            setMode(.inactive)
            return
        }
        _ = backend.restore(to: marker.origin, bundleID: marker.bundleID)
        removeMarker()
        setMode(.inactive)
    }

    private func markerExists() -> Bool {
        fileManager.fileExists(atPath: markerURL.path)
    }

    private func readMarker() -> ProtectionIndicatorRevertMarker? {
        guard let data = try? Data(contentsOf: markerURL) else { return nil }
        return try? JSONDecoder().decode(ProtectionIndicatorRevertMarker.self, from: data)
    }

    private func writeMarker(_ marker: ProtectionIndicatorRevertMarker) {
        do {
            try fileManager.createDirectory(at: markerURL.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(marker)
            try data.write(to: markerURL, options: [.atomic])
        } catch {
            NSLog("Vorssaint protection indicator marker write failed: %@", "\(error)")
        }
    }

    private func removeMarker() {
        try? fileManager.removeItem(at: markerURL)
    }
}
