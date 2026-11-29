// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreGraphics
import Foundation

/// One translation the Fn-Lock performed, for the settings page's key test
/// (issue #1227): which key arrived and what it became. Only the function
/// row ever reaches the translation, so nothing about any other keystroke
/// is ever recorded.
struct FnLockTranslationRecord: Identifiable, Equatable {
    let id = UUID()
    let source: FnLockSupport.KeyRef
    let target: FnLockSupport.KeyRef
    let isKeyDown: Bool
    let at: Date
}

/// Per-app F1-F12 translation (issue #1227). One list of apps; whichever of
/// them is in front gets its function row flipped: real function keys where
/// the system's own checkbox gives the row to the media actions, and the
/// media actions back where that checkbox already hands the row to the
/// function keys.
///
/// The translation runs as the first listener on the shared F-row tap
/// (`FunctionKeyTap`), ahead of the brightness keys, so a listed app's F2
/// reaches the app instead of stepping a display. The decision per event is
/// one dictionary lookup against the frontmost answer `MouseAppExceptions`
/// keeps fresh; nothing here touches AppKit from the tap thread, and the
/// synthetic events carry a marker so they are never translated twice.
final class FnLockService: ObservableObject {
    static let shared = FnLockService()

    /// True while the feature's listener is on the shared tap.
    @Published private(set) var isRunning = false
    /// True while the app in front is on the list, for the settings page
    /// and for the volume features, which stand down while it holds.
    @Published private(set) var engagesFrontmostApp = false
    /// The most recent translations, newest first, for the settings page's
    /// key test. Bounded, so leaving the page open costs nothing.
    @Published private(set) var recentTranslations: [FnLockTranslationRecord] = []
    /// How many translations the key test keeps.
    private static let translationLogLimit = 12
    /// Where the reverse direction's synthetic media events go. Posted at
    /// the session tap point they never act: the system's own media
    /// handling takes them in above that point, which is why the volume
    /// roller posts the fine steps it wants acted on at the HID point. The
    /// session taps still see a HID post on its way down, so the posted
    /// marker keeps the Fn-Lock and the volume features from handling it
    /// twice.
    private static let systemMediaTap = CGEventTapLocation.cghidEventTap

    /// Guards everything the tap thread reads: the engagement, the sampled
    /// system checkbox, the pending releases and the dedup window. Written
    /// on the main thread.
    private let stateLock = NSLock()
    /// The mirror of `engagesFrontmostApp` the tap thread reads; a published
    /// property is not safe to read from the tap thread while the main one
    /// writes it.
    private var engagedSnapshot = false
    private var systemFunctionKeysDefault = false
    /// Function keys whose synthetic press went out and whose release has
    /// not, so a frontmost change mid-press cannot leave one held down.
    private var pendingFunctionKeyUps = Set<Int>()
    /// NX media ids whose synthetic press went out and whose release has not.
    private var pendingMediaUps = Set<Int32>()
    /// NX media ids whose press this side translated into a function key.
    /// Repeats and releases of a press only follow the owner of the original
    /// down: an id not in this set belongs to the system or another
    /// listener, so its repeats and releases pass through untouched instead
    /// of being translated against a function key the app never saw down.
    private var translatedMediaDowns = Set<Int32>()
    /// Plain keycodes whose down was consumed as the echo of a press the NX
    /// side translated moments before. Their repeats and releases are
    /// answered on the NX side, so they never reach the app as a second
    /// half of a press it never saw down.
    private var echoedPlainKeys = Set<Int>()
    /// NX media ids whose down was consumed as the echo of a plain press
    /// this side translated moments before. Their ups are consumed the
    /// same way, so neither the app nor the system sees a half of a press.
    private var echoedDowns = Set<Int32>()
    /// Function-row keycodes whose in-place rewrite went out and whose
    /// release has not, mapped to the target keycode the app received, so a
    /// release that arrives after the engagement ended is rewritten to match
    /// the down the app saw, not the original key the hardware sent.
    private var translatedPresses = [Int: Int]()
    private var dedup = FnLockSupport.TranslationDedup()

    private var exceptionObservation: AnyCancellable?
    /// Observes the global keyboard preference from outside this process
    /// (System Settings writes it there), so a change in the checkbox is
    /// picked up without waiting for the next frontmost switch. The local
    /// defaults notification alone sees only this process's own writes.
    private var defaultsObservation: AnyCancellable?
    /// The Darwin notification observer behind the same watch: the window
    /// server posts it when the keyboard preference changes, from whichever
    /// process made the change.
    private var darwinObserverEnabled = false
    /// Re-samples the checkbox on every frontmost change. Membership in the
    /// published answer does not change when one listed app replaces
    /// another, so the direction would otherwise stay stale between two
    /// listed apps until some other event refreshes it.
    private var frontmostObserver: NSObjectProtocol?
    /// Observes the app list so adding the first app or removing the last
    /// one starts or stops the listener without waiting for a full sync.
    private var listObservation: AnyCancellable?

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        let enabled = AppFeature.fnLock.isAvailable
            && defaults.bool(forKey: DefaultsKey.fnLockEnabled)
            && SessionActivity.shared.isActive
        let granted = AXIsProcessTrusted()
        let listArmed = granted && !MouseAppExceptions.shared.list(.fnLock).isEmpty
        syncExceptionMonitoring(enabled: enabled && granted)
        syncDefaultsObservation(enabled: enabled, activationArmed: enabled && listArmed)
        syncListObservation(enabled: enabled && granted)
        // The workspace bookkeeping for the frontmost answer is gated the
        // same way as the source tracking: with the feature or the
        // accessibility grant off, or an empty list, no observer stays
        // behind.
        MouseAppExceptions.shared.setFrontmostTracking(enabled && granted, for: .fnLock)
        // An empty list has nothing to translate for anyone, so the listener
        // is not registered at all and the shared tap stays down when no
        // other feature wants it.
        let listWanted = enabled && AXIsProcessTrusted()
            && !MouseAppExceptions.shared.list(.fnLock).isEmpty
            && SessionActivitySupport.tapShouldRun(
                featureWanted: true,
                accessibilityGranted: true,
                sessionIsActive: SessionActivity.shared.isActive)
        if listWanted {
            syncEngagement()
            FunctionKeyTap.shared.addListener(
                named: "fnLock", priority: 0,
                route: { [weak self] type, event in
                    guard let self else { return Unmanaged.passUnretained(event) }
                    return self.route(type: type, event: event)
                },
                // The listener finishes any press it translated when it stops
                // answering, whatever took it down: the feature turning off,
                // a permission reset or the session ending. The flush closes
                // admission with the same lock, so a callback already past
                // its listener copy cannot admit a new press after it.
                teardown: { [weak self] in self?.flushPendingReleases() },
                // And when the tap comes back from a suspension, the flush
                // above closed admission; the engagement is re-sampled so
                // the listener arms again only while it still should.
                resume: { [weak self] in self?.syncEngagement() })
        } else {
            FunctionKeyTap.shared.removeListener(named: "fnLock")
            // A press that went out under an engagement that just ended gets
            // its release, so no app is left holding a key.
            stateLock.withLock { engagedSnapshot = false }
            flushPendingReleases()
            if engagesFrontmostApp { engagesFrontmostApp = false }
        }
        let running = listWanted
        if isRunning != running { isRunning = running }
    }

    /// Keeps the shared workspace bookkeeping alive for this list and follows
    /// the app in front: the published answer drives the engagement, and the
    /// source ids make a helper shipped inside a listed app match (issue
    /// #1009).
    private func syncExceptionMonitoring(enabled: Bool) {
        let exceptions = MouseAppExceptions.shared
        if enabled {
            if exceptionObservation == nil {
                exceptionObservation = exceptions.$frontmostScopes
                    .map { $0.contains(.fnLock) }
                    .removeDuplicates()
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in self?.syncEngagement() }
            }
        } else {
            exceptionObservation = nil
        }
        exceptions.setSourceTracking(enabled, for: .fnLock)
    }

    /// Observes the global F-keys preference from wherever it may be
    /// written: this process's own defaults writes, the Darwin notification
    /// the window server posts when System Settings changes the checkbox,
    /// and every frontmost change, which re-samples the value even when one
    /// listed app merely replaces another.
    private func syncDefaultsObservation(enabled: Bool, activationArmed: Bool) {
        if enabled {
            if defaultsObservation == nil {
                defaultsObservation = NotificationCenter.default
                    .publisher(for: UserDefaults.didChangeNotification)
                    .debounce(for: .seconds(0.3), scheduler: DispatchQueue.main)
                    .sink { [weak self] _ in self?.syncEngagement() }
            }
        } else {
            defaultsObservation = nil
        }
        // The Darwin notification and the workspace activation observers
        // are only earned while the feature is really answering: on, with
        // the permission granted and a list to answer for. The list watcher
        // itself stays up (it is gated on the preference and the permission
        // alone), so adding the first app arms everything above.
        if activationArmed {
            if !darwinObserverEnabled {
                darwinObserverEnabled = true
                CFNotificationCenterAddObserver(
                    CFNotificationCenterGetDarwinNotifyCenter(),
                    Unmanaged.passUnretained(self).toOpaque(),
                    { _, observer, _, _, _ in
                        guard let observer else { return }
                        let service = Unmanaged<FnLockService>.fromOpaque(observer)
                            .takeUnretainedValue()
                        DispatchQueue.main.async { service.syncEngagement() }
                    },
                    "AppleKeyboardPreferencesChanged" as CFString, nil, .deliverImmediately)
            }
            if frontmostObserver == nil {
                frontmostObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification,
                    object: nil, queue: .main) { [weak self] _ in
                        self?.syncEngagement()
                }
            }
        } else {
            if darwinObserverEnabled {
                darwinObserverEnabled = false
                CFNotificationCenterRemoveEveryObserver(
                    CFNotificationCenterGetDarwinNotifyCenter(),
                    Unmanaged.passUnretained(self).toOpaque())
            }
            if let frontmostObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(frontmostObserver)
                self.frontmostObserver = nil
            }
        }
    }

    /// Observes the app list so the listener starts the moment the first app
    /// is added and stops the moment the last is removed, without waiting
    /// for another full sync.
    private func syncListObservation(enabled: Bool) {
        if enabled {
            if listObservation == nil {
                listObservation = MouseAppExceptions.shared.$lists
                    .map { !($0[.fnLock]?.isEmpty ?? true) }
                    .removeDuplicates()
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in self?.syncWithPreferences() }
            }
        } else {
            listObservation = nil
        }
    }

    /// Reads the engagement from the published answer and samples the
    /// system's own checkbox with it, so a change in System Settings is
    /// picked up on the next frontmost change at the latest. Main thread.
    private func syncEngagement() {
        let engaged = MouseAppExceptions.shared.frontmostScopes.contains(.fnLock)
        var directionFlipped = false
        let wasEngaged = stateLock.withLock { () -> Bool in
            let was = engagedSnapshot
            let wasForward = systemFunctionKeysDefault
            engagedSnapshot = engaged
            systemFunctionKeysDefault = FnLockSupport.systemFunctionKeysDefault()
            directionFlipped = wasForward != systemFunctionKeysDefault
            return was
        }
        if engagesFrontmostApp != engaged { engagesFrontmostApp = engaged }
        if wasEngaged && (!engaged || directionFlipped) {
            flushPendingReleases()
            // The flush closes admission with its own lock; with the app in
            // front still listed, or the row simply flipped, the listener
            // keeps answering and re-arms right here. The disengage path
            // stays closed until the engagement returns.
            if engaged { syncEngagementWithAdmission() }
        }
    }

    /// Samples the checkbox without touching the pending bookkeeping, for
    /// re-arming admission after a flush the engagement itself survived.
    private func syncEngagementWithAdmission() {
        stateLock.withLock {
            engagedSnapshot = MouseAppExceptions.shared.frontmostScopes.contains(.fnLock)
            if engagedSnapshot {
                systemFunctionKeysDefault = FnLockSupport.systemFunctionKeysDefault()
            }
        }
    }

    /// Posts the releases of any press whose engagement ended or whose
    /// direction flipped while it was held. Ending the engagement leaves the
    /// app holding a translated key whose hardware release then goes to the
    /// system, and flipping the system's own checkbox makes the hardware
    /// send the release in the other delivery form, which the tables cannot
    /// pair with the press they translated. Flushing completes both halves.
    /// Main thread.
    private func flushPendingReleases() {
        let (keyUps, mediaUps, rewritten) = stateLock.withLock { () -> (Set<Int>, Set<Int32>, [Int: Int]) in
            // Closing admission here, inside the same critical section as
            // the flush, is what makes the flush take effect: a callback
            // already past its listener copy either finishes before this
            // lock or finds admission closed and passes the event through.
            engagedSnapshot = false
            let keyUps = pendingFunctionKeyUps
            let mediaUps = pendingMediaUps
            let rewritten = translatedPresses
            pendingFunctionKeyUps = []
            pendingMediaUps = []
            translatedPresses = [:]
            translatedMediaDowns = []
            echoedDowns = []
            echoedPlainKeys = []
            dedup.reset()
            return (keyUps, mediaUps, rewritten)
        }
        guard !keyUps.isEmpty || !mediaUps.isEmpty || !rewritten.isEmpty else { return }
        for keyCode in keyUps {
            FnLockKeyEvents.functionKeyEvent(keyCode: keyCode, isKeyDown: false,
                                             isRepeat: false, flags: [.maskSecondaryFn])?
                .post(tap: .cgSessionEventTap)
        }
        for nxKey in mediaUps {
            FnLockKeyEvents.mediaEvent(nxKey: nxKey, isKeyDown: false)?
                .post(tap: Self.systemMediaTap)
        }
        // Post the releases of in-place rewrites so the app that received
        // the target keycode also gets its up.
        for (_, target) in rewritten {
            FnLockKeyEvents.functionKeyEvent(keyCode: target, isKeyDown: false,
                                             isRepeat: false, flags: [.maskSecondaryFn])?
                .post(tap: .cgSessionEventTap)
        }
    }

    // MARK: - Key test

    /// Notes one translation for the settings page's key test. Called on the
    /// tap thread; the record is an immutable value, so it crosses to the
    /// main thread and only the published array mutates there.
    private func recordTranslation(source: FnLockSupport.KeyRef,
                                   target: FnLockSupport.KeyRef,
                                   isKeyDown: Bool) {
        let record = FnLockTranslationRecord(source: source, target: target,
                                             isKeyDown: isKeyDown, at: Date())
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recentTranslations.insert(record, at: 0)
            if self.recentTranslations.count > Self.translationLogLimit {
                self.recentTranslations.removeLast(self.recentTranslations.count
                                                   - Self.translationLogLimit)
            }
        }
    }

    /// Empties the key test's log.
    func clearTranslationLog() {
        if !recentTranslations.isEmpty { recentTranslations = [] }
    }

    // MARK: - The tap listener

    /// Runs on the shared F-row tap's thread. Reads only the lock-guarded
    /// engagement and the event itself; the synthetic events are posted
    /// from right here, which the window server accepts from a tap
    /// callback, and they carry the marker that brings them back through
    /// untouched.
    private func route(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard !FnLockKeyEvents.isPosted(event) else { return Unmanaged.passUnretained(event) }
        if type == .keyDown || type == .keyUp {
            return routeKey(type: type, event: event)
        }
        if type.rawValue == CleaningSystemKeyEvent.systemDefinedEventTypeRawValue {
            return routeSystemDefined(event: event)
        }
        return Unmanaged.passUnretained(event)
    }

    private func routeKey(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let isKeyDown = type == .keyDown
        // Complete any release we own before checking engagement: a press
        // we translated while engaged must have its release translated the
        // same way even if the app in front has since changed, so no key is
        // left held in one form and released in another.
        if !isKeyDown {
            if let owned = stateLock.withLock({ translatedPresses.removeValue(forKey: keyCode) }) {
                event.setIntegerValueField(.keyboardEventKeycode, value: Int64(owned))
                var flags = event.flags
                flags.insert(.maskSecondaryFn)
                event.flags = flags
                recordTranslation(source: .keyCode(keyCode), target: .keyCode(owned), isKeyDown: false)
                return Unmanaged.passUnretained(event)
            }
            // A release whose down was consumed as the echo of a press the
            // other side owns; it is answered there, so this half never
            // reaches the app.
            if stateLock.withLock({ echoedPlainKeys.remove(keyCode) != nil }) {
                return nil
            }
            if let nxKey = FnLockSupport.functionToNXKey[keyCode],
               stateLock.withLock({ pendingMediaUps.remove(nxKey) }) != nil {
                recordTranslation(source: .keyCode(keyCode), target: .nxKey(nxKey), isKeyDown: false)
                FnLockKeyEvents.mediaEvent(nxKey: nxKey, isKeyDown: false, flags: event.flags)?
                    .post(tap: Self.systemMediaTap)
                return nil
            }
        }
        // Admission, decision, bookkeeping and post share one critical
        // section, so a teardown flush cannot slip between the engagement
        // read and the record and leave a translated down stranded after
        // its release was already sent. The outcome is one bit: anything
        // not swallowed keeps flowing, rewritten in place.
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let now = ProcessInfo.processInfo.systemUptime
        var swallowed = false
        stateLock.withLock {
            guard engagedSnapshot else { return }
            let action = FnLockSupport.keyDownAction(
                keyCode: keyCode, isKeyDown: isKeyDown,
                systemFunctionKeysDefault: systemFunctionKeysDefault)
            switch action {
            case .passThrough:
                return
            case .rewrite(let target):
                // A repeat needs no echo check: it is one press this side
                // already owns being held. A second down inside the window
                // is an echo only when it arrives in the delivery form this
                // key was first translated from, so a genuine second press
                // of the same key keeps its own translation. The window is
                // keyed on the function key the pair shares, whichever
                // direction the row runs in, and the echo's own repeats and
                // release are answered on the winning side, in either
                // order the two forms arrive in.
                let functionKey = systemFunctionKeysDefault ? keyCode : target
                if isKeyDown, !isRepeat,
                   dedup.blocks(functionKey: functionKey, form: .plain, at: now) {
                    dedup.consumeEcho(functionKey: functionKey, form: .plain, at: now)
                    echoedPlainKeys.insert(keyCode)
                    swallowed = true
                    return
                }
                if dedup.ownsEchoContinuation(functionKey: functionKey, form: .plain, at: now) {
                    // A repeat or release of the plain form whose down was
                    // the echo of a press the NX side owns; it is answered
                    // there and does not reach the app.
                    swallowed = true
                    return
                }
                event.setIntegerValueField(.keyboardEventKeycode, value: Int64(target))
                var flags = event.flags
                flags.insert(.maskSecondaryFn)
                event.flags = flags
                recordTranslation(source: .keyCode(keyCode), target: .keyCode(target),
                                  isKeyDown: isKeyDown)
                if isKeyDown {
                    translatedPresses[keyCode] = target
                    if !isRepeat {
                        dedup.record(functionKey: functionKey, form: .plain, at: now)
                    }
                }
            case .postMediaDown(let nxKey):
                // This direction rewrites the plain function key into the
                // media action; the hardware posts it alone, and no NX
                // record exists to echo, so the window never applies here.
                _ = pendingMediaUps.insert(nxKey)
                FnLockKeyEvents.mediaEvent(nxKey: nxKey, isKeyDown: true,
                                           flags: event.flags, isRepeat: isRepeat)?
                    .post(tap: Self.systemMediaTap)
                recordTranslation(source: .keyCode(keyCode), target: .nxKey(nxKey), isKeyDown: true)
                swallowed = true
            case .postMediaUp(let nxKey):
                if echoedPlainKeys.remove(keyCode) != nil {
                    // A release of a plain key whose down was consumed as
                    // an echo on the other side; it belongs there too.
                    swallowed = true
                    return
                }
                guard pendingMediaUps.remove(nxKey) != nil else { return }
                FnLockKeyEvents.mediaEvent(nxKey: nxKey, isKeyDown: false,
                                           flags: event.flags)?
                    .post(tap: Self.systemMediaTap)
                recordTranslation(source: .keyCode(keyCode), target: .nxKey(nxKey), isKeyDown: false)
                swallowed = true
            }
        }
        if swallowed { return nil }
        // The rewrite family mutates the event in place and keeps flowing;
        // everything else untouched went back before the lock.
        return Unmanaged.passUnretained(event)
    }

    private func routeSystemDefined(event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
        let raw = Int32(truncatingIfNeeded: nsEvent.data1)
        let nxKey = Int32((raw >> 16) & 0xFFFF)
        let state = Int((raw >> 8) & 0xFF)
        let isRepeat = raw & 0x1 != 0
        // Complete any release we own before checking engagement: a
        // synthetic function-key down we posted while engaged must have
        // its up posted too, even if the app in front has since changed.
        // Only the actual up state finishes a held press; any other
        // subtype-8 state is not a release and passes on without touching
        // the ownership.
        if state == FnLockSupport.nxKeyUpState,
           let function = FnLockSupport.nxKeyToFunction[nxKey] {
            let owned = stateLock.withLock { () -> Bool in
                let was = pendingFunctionKeyUps.remove(function) != nil
                if was { translatedMediaDowns.remove(nxKey) }
                return was
            }
            if owned {
                recordTranslation(source: .nxKey(nxKey), target: .keyCode(function), isKeyDown: false)
                FnLockKeyEvents.functionKeyEvent(keyCode: function, isKeyDown: false,
                                                 isRepeat: false, flags: event.flags)?
                    .post(tap: .cgSessionEventTap)
                return nil
            }
        }
        // Admission, decision, bookkeeping and post share one critical
        // section, so a teardown flush cannot slip between the engagement
        // read and the record and leave a translated down stranded after
        // its release was already sent.
        let now = ProcessInfo.processInfo.systemUptime
        enum Outcome { case untouched, consumed, translated }
        var outcome = Outcome.untouched
        stateLock.withLock {
            guard engagedSnapshot else { return }
            guard let functionKey = FnLockSupport.nxKeyToFunction[nxKey] else { return }
            // The NX twin of a press this side already translated in the
            // plain form: an echo, consumed in both halves, in either
            // direction of the row. An NX event whose press no side
            // translated belongs to whoever owned its down; the system, or
            // another listener that claimed the media key. It passes
            // through untouched instead of gaining a function key the app
            // never saw down.
            if state == FnLockSupport.nxKeyDownState {
                if isRepeat {
                    // A repeat follows the down: consumed with an echoed
                    // press, translated with an owned one.
                    if echoedDowns.contains(nxKey) {
                        outcome = .consumed
                        return
                    }
                    guard translatedMediaDowns.contains(nxKey) else { return }
                } else {
                    if dedup.blocks(functionKey: functionKey, form: .nx, at: now) {
                        // This down is the echo of a plain press this side
                        // translated moments ago; consume it, and its up
                        // with it, so the app and the system each see one
                        // press.
                        _ = echoedDowns.insert(nxKey)
                        outcome = .consumed
                        return
                    }
                    // Anything else in the system-default direction is a
                    // genuine media request (Fn held on a function row) or
                    // another feature's press, and passes.
                    guard !systemFunctionKeysDefault else { return }
                    _ = translatedMediaDowns.insert(nxKey)
                    dedup.record(functionKey: functionKey, form: .nx, at: now)
                    _ = pendingFunctionKeyUps.insert(functionKey)
                }
                FnLockKeyEvents.functionKeyEvent(keyCode: functionKey, isKeyDown: true,
                                                 isRepeat: isRepeat, flags: event.flags)?
                    .post(tap: .cgSessionEventTap)
                outcome = .translated
            } else if state == FnLockSupport.nxKeyUpState {
                if echoedDowns.remove(nxKey) != nil {
                    outcome = .consumed
                    return
                }
                guard translatedMediaDowns.contains(nxKey) else { return }
                translatedMediaDowns.remove(nxKey)
                _ = pendingFunctionKeyUps.remove(functionKey)
                FnLockKeyEvents.functionKeyEvent(keyCode: functionKey, isKeyDown: false,
                                                 isRepeat: isRepeat, flags: event.flags)?
                    .post(tap: .cgSessionEventTap)
                outcome = .translated
            }
        }
        switch outcome {
        case .untouched:
            return Unmanaged.passUnretained(event)
        case .consumed:
            return nil
        case .translated:
            if let function = FnLockSupport.nxKeyToFunction[nxKey] {
                recordTranslation(source: .nxKey(nxKey), target: .keyCode(function),
                                  isKeyDown: state == FnLockSupport.nxKeyDownState)
            }
            return nil
        }
    }
}
