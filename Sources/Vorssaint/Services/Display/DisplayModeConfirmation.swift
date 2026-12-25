// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ColorSync
import CoreGraphics
import Foundation
import IOKit.graphics
import os

/// Keeps a resolution or refresh rate chosen in Vorssaint on trial until the
/// person keeps it. The trial mode is applied for the login session, and only
/// Keep saves it. Left alone, the trial ends after `seconds` and the previous
/// mode returns, so a mode that leaves the panel without a usable picture
/// undoes itself on a Mac whose only screen it is.
///
/// An app-only change would undo itself on a crash too, but macOS drops an
/// app-only size within about two seconds while the app is not the active
/// one, which a menu bar app rarely is. So an open trial is written down
/// first, and `recover(online:)` undoes one that ended without an answer:
/// after a crash, or once its display is connected again.
///
/// One change at a time: a second change while one is on trial is refused,
/// so Revert always restores the mode the person last saw.
final class DisplayModeConfirmation: ObservableObject {
    /// A mode by number and by what it shows. macOS numbers a display's modes
    /// again when it reconnects with a changed display override, so by the
    /// time of a revert the number alone can name another resolution.
    struct Mode: Equatable {
        let id: Int32
        let shape: String
    }

    struct Change: Equatable {
        let displayID: CGDirectDisplayID
        let previous: Mode
        let mode: Mode
    }

    enum Commit: Equatable {
        /// Applied for the login session, until Keep or Revert.
        case trial
        /// The same mode, saved the way System Settings saves it.
        case keep
        /// The mode from before the trial, again for the session: the saved
        /// configuration was never changed.
        case revert
    }

    /// Open trials as saved, one per display. Display IDs can change between
    /// connections, so each is filed under the display's UUID.
    private enum RecordKey {
        static let previous = "previousShape"
        static let mode = "shape"
    }

    static let seconds = 15
    static let shared = DisplayModeConfirmation()
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "display-mode")

    @Published private(set) var pending: Change?
    @Published private(set) var remainingSeconds = 0
    /// Revert could not put the previous mode back. The trial stays open with
    /// no countdown, so the person can try again or keep what they see.
    @Published private(set) var revertFailed = false

    /// Runs after a trial ends either way, for the caller to read the
    /// display's modes again.
    var onFinish: (() -> Void)?

    private let apply: (CGDirectDisplayID, Int32, Commit) -> Bool
    private let modes: (CGDirectDisplayID) -> [Mode]
    private let currentMode: (CGDirectDisplayID) -> Mode?
    private let identity: (CGDirectDisplayID) -> String?
    private let defaults: UserDefaults
    private let startsTimer: Bool
    private var timer: Timer?
    /// CoreGraphics runs the screen callbacks inside the transaction, before
    /// `begin` has stored the trial. They must not read it as an abandoned one.
    private var isApplying = false

    init(apply: @escaping (CGDirectDisplayID, Int32, Commit) -> Bool = DisplayModeConfirmation.configure,
         modes: @escaping (CGDirectDisplayID) -> [Mode] = { id in
             DisplayModeConfirmation.allModes(id).map { DisplayModeConfirmation.describe($0, on: id) }
         },
         currentMode: @escaping (CGDirectDisplayID) -> Mode? = { id in
             CGDisplayCopyDisplayMode(id).map { DisplayModeConfirmation.describe($0, on: id) }
         },
         identity: @escaping (CGDirectDisplayID) -> String? = DisplayModeConfirmation.uuid,
         defaults: UserDefaults = .standard,
         startsTimer: Bool = true) {
        self.apply = apply
        self.modes = modes
        self.currentMode = currentMode
        self.identity = identity
        self.defaults = defaults
        self.startsTimer = startsTimer
    }

    deinit { timer?.invalidate() }

    var isPending: Bool { pending != nil }

    /// Applies `modeID` on trial. False, with nothing changed, when another
    /// change is still on trial or macOS refuses the mode.
    @discardableResult
    func begin(displayID: CGDirectDisplayID, from previousModeID: Int32, to modeID: Int32) -> Bool {
        guard pending == nil, previousModeID != modeID else { return false }
        let known = modes(displayID)
        // What is on screen now, which System Settings can have changed since
        // the caller last read the display.
        guard let previous = currentMode(displayID) ?? known.first(where: { $0.id == previousModeID }),
              let mode = known.first(where: { $0.id == modeID }), previous.shape != mode.shape else { return false }
        let change = Change(displayID: displayID, previous: previous, mode: mode)
        record(change)
        guard perform(displayID, mode, .trial) else {
            clearRecord(displayID)
            return false
        }
        pending = change
        revertFailed = false
        remainingSeconds = Self.seconds
        startTimer()
        return true
    }

    func keep() {
        guard let change = pending else { return }
        stopTimer()
        if !perform(change.displayID, change.mode, .keep) {
            // The mode is on screen and stays for this session; macOS falls
            // back to the saved one at the next login.
            Self.log.error("display \(change.displayID) kept mode \(change.mode.shape) but it could not be saved")
        }
        clearRecord(change.displayID)
        finish()
    }

    func revert() {
        guard let change = pending else { return }
        stopTimer()
        guard perform(change.displayID, change.previous, .revert) else {
            Self.log.error("display \(change.displayID) could not go back to mode \(change.previous.shape)")
            remainingSeconds = 0
            revertFailed = true
            return
        }
        clearRecord(change.displayID)
        finish()
    }

    /// One second of the countdown. The timer calls it; tests call it directly.
    func tick() {
        guard pending != nil, !revertFailed else { return }
        remainingSeconds = max(0, remainingSeconds - 1)
        if remainingSeconds == 0 { revert() }
    }

    /// A display that went away ends its trial. The session still holds the
    /// trial mode, so the record stays and the display goes back to its
    /// previous mode when it returns. A display that shows another mode by
    /// now, chosen in System Settings, ends its trial too, and keeps it.
    func displaysChanged(online: Set<CGDirectDisplayID>) {
        guard !isApplying else { return }
        guard let change = pending else { return recover(online: online) }
        if online.contains(change.displayID) {
            guard let current = currentMode(change.displayID), current.shape != change.mode.shape else { return }
            clearRecord(change.displayID)
        }
        stopTimer()
        finish()
    }

    /// Undoes trials that ended without an answer. It writes only while a
    /// display still shows its trial mode: any other mode was chosen since,
    /// or came back with a new login. A display that is not connected keeps
    /// its record for later.
    func recover(online: Set<CGDirectDisplayID>) {
        guard pending == nil, !isApplying else { return }
        let saved = records
        guard !saved.isEmpty else { return }
        for id in online.sorted() {
            guard let display = identity(id), let record = saved[display] else { continue }
            recover(id, record)
        }
    }

    private func recover(_ id: CGDirectDisplayID, _ record: [String: String]) {
        guard let current = currentMode(id) else { return }
        if let previousShape = record[RecordKey.previous], current.shape == record[RecordKey.mode],
           let previous = modes(id).first(where: { $0.shape == previousShape }) {
            guard perform(id, previous, .revert) else {
                Self.log.error("display \(id) could not go back to mode \(previousShape) after an unfinished trial")
                return
            }
            onFinish?()
        }
        clearRecord(id)
    }

    /// The number of the mode on screen now, nil when macOS does not say.
    func currentModeID(of id: CGDirectDisplayID) -> Int32? { currentMode(id)?.id }

    /// Display control is turning off: nothing would be left to keep the
    /// trial with, so it reverts now.
    func revertForShutdown() {
        guard pending != nil else { return }
        revert()
        if revertFailed {
            // Nothing in the panel can offer another try once display control
            // is off. The record stays, so the next launch tries again.
            stopTimer()
            finish()
        }
    }

    private func finish() {
        pending = nil
        revertFailed = false
        remainingSeconds = 0
        onFinish?()
    }

    private func perform(_ id: CGDirectDisplayID, _ mode: Mode, _ commit: Commit) -> Bool {
        let known = modes(id)
        guard let target = known.first(where: { $0 == mode }) ?? known.first(where: { $0.shape == mode.shape }) else {
            return false
        }
        isApplying = true
        defer { isApplying = false }
        return apply(id, target.id, commit)
    }

    private var records: [String: [String: String]] {
        defaults.dictionary(forKey: DefaultsKey.displayModeTrial) as? [String: [String: String]] ?? [:]
    }

    private func record(_ change: Change) {
        guard let display = identity(change.displayID) else { return }
        var saved = records
        saved[display] = [RecordKey.previous: change.previous.shape, RecordKey.mode: change.mode.shape]
        defaults.set(saved, forKey: DefaultsKey.displayModeTrial)
    }

    private func clearRecord(_ id: CGDirectDisplayID) {
        guard let display = identity(id) else { return }
        var saved = records
        guard saved.removeValue(forKey: display) != nil else { return }
        if saved.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.displayModeTrial)
        } else {
            defaults.set(saved, forKey: DefaultsKey.displayModeTrial)
        }
    }

    private func startTimer() {
        stopTimer()
        guard startsTimer else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    static func uuid(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Every mode of a display, HiDPI sizes included. If macOS answers that
    /// question with nothing, its default list still offers usable modes.
    static func allModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        if let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode], !modes.isEmpty { return modes }
        return CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode] ?? []
    }

    /// The lowest rate of a variable refresh mode, nil for a fixed one.
    /// CoreGraphics lists a fixed and a variable mode of the same size and
    /// rate without saying which is which. The private read that tells them
    /// apart is resolved dynamically: without it both count as fixed.
    static func minimumRefreshRate(of mode: CGDisplayMode, on id: CGDirectDisplayID) -> Double? {
        var minimum: Float = 0
        guard let read = readMinimumRefreshRate, read(id, mode.ioDisplayModeID, &minimum) == 0,
              minimum > 0, Double(minimum) < mode.refreshRate - 1 else { return nil }
        return Double(minimum)
    }

    private typealias MinimumRefreshRateFn = @convention(c) (UInt32, Int32, UnsafeMutablePointer<Float>) -> Int32
    private static let readMinimumRefreshRate: MinimumRefreshRateFn? = {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(skyLight, "SLSGetDisplayModeMinRefreshRate") else { return nil }
        return unsafeBitCast(symbol, to: MinimumRefreshRateFn.self)
    }()

    private static func describe(_ mode: CGDisplayMode, on id: CGDirectDisplayID) -> Mode {
        // A mirror-only twin of a size is not that size (see `isMirrorOnly`).
        let mirrorOnly = mode.ioFlags & UInt32(kDisplayModeValidForMirroringFlag) != 0
            && mode.ioFlags & UInt32(kDisplayModeNativeFlag | kDisplayModeDefaultFlag) == 0
        return Mode(id: mode.ioDisplayModeID,
                    shape: "\(mode.width)x\(mode.height) \(mode.pixelWidth)x\(mode.pixelHeight)"
                        + " \(Int((mode.refreshRate * 100).rounded()))" + (minimumRefreshRate(of: mode, on: id) == nil ? "" : " variable")
                        + (mirrorOnly ? " mirror" : ""))
    }

    /// Applies one of the display's modes in its own transaction. **Main
    /// thread only**: CoreGraphics runs the reconfiguration callbacks inline,
    /// and in this process they are AppKit's (see `BrightnessService`).
    static func configure(_ id: CGDirectDisplayID, modeID: Int32, commit: Commit) -> Bool {
        guard Thread.isMainThread else {
            log.error("refused to change the mode of display \(id) off the main thread")
            return false
        }
        guard let mode = allModes(id).first(where: { $0.ioDisplayModeID == modeID }) else { return false }
        var reference: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&reference) == .success,
              let configuration = reference else { return false }
        guard CGConfigureDisplayWithDisplayMode(configuration, id, mode, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        let option: CGConfigureOption = commit == .keep ? .permanently : .forSession
        let completed = CGCompleteDisplayConfiguration(configuration, option)
        if completed != .success {
            log.error("display \(id) mode \(modeID): transaction did not complete (\(completed.rawValue))")
        }
        return completed == .success
    }
}
