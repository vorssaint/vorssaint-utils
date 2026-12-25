// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import IOKit.graphics

/// Flexible scaling: installs a display override that makes macOS offer every
/// native-aspect HiDPI size of an external monitor, so the user can pick any
/// "looks like" size with the resolution control in Displays (or in System
/// Settings › Displays) and keep text sharp. The override lives in /Library and is written through one
/// administrator prompt per change; nothing here runs in the background.
final class DisplayScalingService: ObservableObject {
    struct Display: Identifiable, Equatable {
        /// Overrides apply per model, so two identical monitors share one row.
        var id: String { "\(vendorID):\(productID)" }
        let displayID: CGDirectDisplayID
        let name: String
        let vendorID: UInt32
        let productID: UInt32
        let nativeWidth: Int
        let nativeHeight: Int
        let state: DisplayScalingOverrideState
        /// The file another app's override was moved to earlier. While one
        /// waits there, the one in force cannot be moved aside too.
        let waitingOriginal: String?
        /// False when the file in force is a list, which cannot take sizes.
        let isExtendable: Bool
    }

    enum Outcome: Equatable {
        /// `reconnected` is false when the display could not be cycled, so the
        /// user still has to reconnect it for macOS to read the change.
        case installed(reconnected: Bool)
        case removed(reconnected: Bool)
        case failed
    }

    static let shared = DisplayScalingService()

    @Published private(set) var displays: [Display] = []
    @Published private(set) var workingModelID: String?
    @Published private(set) var lastOutcome: Outcome?

    private var screenObserver: NSObjectProtocol?
    private var pendingRefresh: DispatchWorkItem?

    private init() {}

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    func syncWithPreferences() {
        if AppFeature.displayScaling.isAvailable,
           UserDefaults.standard.bool(forKey: DefaultsKey.displayScalingEnabled) {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main) { [weak self] _ in self?.screensChanged() }
        }
        refresh()
    }

    /// Turning the feature off hides the controls and stops listening. Installed
    /// overrides stay: they are system configuration the user chose, and
    /// removing them needs the password, which a switch must not ask for.
    private func stop() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
        displays = []
        lastOutcome = nil
    }

    func refresh() {
        dispatchPrecondition(condition: .onQueue(.main))
        let found = Self.externalDisplays()
        if found != displays { displays = found }
    }

    /// HDR ramps post the notification in storms, so one fixed window from
    /// the first event covers them, as in `BrightnessService`.
    private func screensChanged() {
        guard pendingRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingRefresh = nil
            self?.refresh()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Installs (or updates) Vorssaint's sizes for this model. A foreign
    /// override is moved aside and comes back when Vorssaint's is removed.
    func install(_ display: Display) {
        let minimumPercent = Defaults.sanitizedDisplayScalingMinimumPercent(
            UserDefaults.standard.integer(forKey: DefaultsKey.displayScalingMinimumPercent))
        let sizes = DisplayScalingSupport.installableResolutions(nativeWidth: display.nativeWidth,
                                                                 nativeHeight: display.nativeHeight,
                                                                 minimumPercent: minimumPercent)
        guard let base = Self.baseSettings(vendorID: display.vendorID, productID: display.productID),
              let plist = DisplayScalingSupport.overrideData(vendorID: display.vendorID,
                                                            productID: display.productID,
                                                            sizes: sizes, base: base),
              let command = DisplayScalingSupport.installCommand(vendorID: display.vendorID,
                                                                productID: display.productID,
                                                                plist: plist) else {
            lastOutcome = .failed
            return
        }
        run(command, for: display, prompt: strings.installPrompt(display.name)) { .installed(reconnected: $0) }
    }

    private static func baseSettings(vendorID: UInt32, productID: UInt32) -> [String: Any]? {
        func contents(_ root: String) -> Data? {
            FileManager.default.contents(atPath: DisplayScalingSupport.overridePath(
                vendorID: vendorID, productID: productID, root: root))
        }
        return DisplayScalingSupport.baseSettings(
            active: contents(DisplayScalingSupport.overridesDirectory),
            system: contents(DisplayScalingSupport.systemOverridesDirectory))
    }

    func remove(_ display: Display) {
        guard case .vorssaint = display.state,
              let command = DisplayScalingSupport.removeCommand(vendorID: display.vendorID,
                                                               productID: display.productID) else { return }
        run(command, for: display, prompt: strings.removePrompt(display.name)) { .removed(reconnected: $0) }
    }

    /// Runs the administrator command, then reconnects every display of the
    /// model: WindowServer reads an override only when a display connects.
    private func run(_ command: String, for display: Display, prompt: String,
                     success: @escaping (_ reconnected: Bool) -> Outcome) {
        guard workingModelID == nil else { return }
        workingModelID = display.id
        lastOutcome = nil
        AdminShell.run(command, prompt: prompt) { [weak self] succeeded in
            DispatchQueue.main.async {
                guard let self else { return }
                guard succeeded else {
                    self.finish(.failed)
                    return
                }
                let ids = Self.onlineDisplayIDs(vendorID: display.vendorID, productID: display.productID)
                guard !ids.isEmpty else {
                    self.finish(success(false))
                    return
                }
                // Cycling a display ends a resolution trial on it, and its
                // modes can come back under other numbers.
                let confirmation = DisplayModeConfirmation.shared
                if confirmation.isPending { confirmation.revert() }
                guard !confirmation.isPending else {
                    self.finish(success(false))
                    return
                }
                self.cycle(ids) { self.finish(success($0)) }
            }
        }
    }

    private func finish(_ outcome: Outcome) {
        workingModelID = nil
        lastOutcome = outcome
        refresh()
    }

    /// One display at a time, so two identical monitors never go dark together.
    private func cycle(_ ids: [CGDirectDisplayID], allReconnected: Bool = true,
                       completion: @escaping (Bool) -> Void) {
        guard let id = ids.first else {
            completion(allReconnected)
            return
        }
        BrightnessService.cycleDisplay(id) { [weak self] reconnected in
            self?.cycle(Array(ids.dropFirst()), allReconnected: allReconnected && reconnected,
                        completion: completion)
        }
    }

    private static func onlineDisplayIDs(vendorID: UInt32, productID: UInt32) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).filter {
            CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) == vendorID
                && CGDisplayModelNumber($0) == productID
        }
    }

    private var strings: DisplayScalingStrings {
        FeatureStrings.displayScaling(L10n.shared.language)
    }

    // MARK: - Uninstall

    /// Removes every override Vorssaint wrote, restoring what each replaced,
    /// with one password prompt. Succeeds at once when there is nothing to do.
    static func removeAllForUninstall(completion: @escaping (Bool) -> Void) {
        let commands = DisplayScalingSupport.managedModels().compactMap {
            DisplayScalingSupport.removeCommand(vendorID: $0.vendorID, productID: $0.productID)
        }
        guard !commands.isEmpty else { completion(true); return }
        let strings = FeatureStrings.displayScaling(L10n.shared.language)
        // Each removal ends in `exit`; a subshell per model keeps one from
        // ending the others.
        let command = commands.map { "( \($0) )" }.joined(separator: " && ")
        AdminShell.run(command, prompt: strings.uninstallPrompt, completion: completion)
    }

    // MARK: - Displays

    private static func externalDisplays() -> [Display] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        let names = screenNames()
        var seen = Set<String>()
        var displays: [Display] = []
        for id in ids.prefix(Int(count)) {
            // Built-in panels already offer HiDPI, and an override written for
            // one could leave the only screen unusable.
            guard CGDisplayIsBuiltin(id) == 0, let native = nativePixelSize(id) else { continue }
            let vendorID = CGDisplayVendorNumber(id), productID = CGDisplayModelNumber(id)
            guard vendorID != 0, productID != 0, vendorID != 0xFFFF_FFFF else { continue }
            let path = DisplayScalingSupport.overridePath(vendorID: vendorID, productID: productID)
            let original = DisplayScalingSupport.originalPath(vendorID: vendorID, productID: productID)
            let display = Display(
                displayID: id,
                name: names[id] ?? FeatureStrings.displayScaling(L10n.shared.language).unnamedDisplay,
                vendorID: vendorID, productID: productID,
                nativeWidth: native.width, nativeHeight: native.height,
                state: DisplayScalingSupport.state(ofOverride: FileManager.default.contents(atPath: path)),
                waitingOriginal: FileManager.default.fileExists(atPath: original) ? original : nil,
                isExtendable: baseSettings(vendorID: vendorID, productID: productID) != nil)
            guard seen.insert(display.id).inserted else { continue }
            displays.append(display)
        }
        return displays
    }

    /// The panel's own resolution: the mode macOS flags as native. Taking the
    /// largest mode instead would pick a HiDPI backing store an override added.
    private static func nativePixelSize(_ id: CGDirectDisplayID) -> (width: Int, height: Int)? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] else { return nil }
        let native = modes.filter { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }
            .max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
        guard let native else { return nil }
        let panel = DisplayScalingSupport.panelSize(width: native.pixelWidth, height: native.pixelHeight,
                                                    rotation: CGDisplayRotation(id))
        return panel.width >= DisplayScalingSupport.minimumNativeWidth ? panel : nil
    }

    private static func screenNames() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                             as? NSNumber)?.uint32Value else { continue }
            names[id] = screen.localizedName
        }
        return names
    }
}
