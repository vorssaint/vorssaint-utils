// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreAudio
import IOKit.graphics
import ObjectiveC.runtime
import os

/// One display the brightness feature can talk to.
struct BrightnessDisplay: Identifiable, Equatable {
    enum Method: Equatable {
        /// The system brightness pipeline: the built-in panel and Apple
        /// external displays.
        case system
        /// DDC/CI over the display's own I2C channel (regular external
        /// monitors).
        case ddc
        /// Gamma-curve dimming for displays whose connection carries no DDC
        /// (HDMI conversions, TVs): the slider darkens the picture itself.
        case software
    }

    /// The speakers built into a monitor, once its channel has answered the
    /// audio controls. Nil for the built-in panel and for every monitor with
    /// no speakers of its own, which is most of them.
    typealias Audio = BrightnessSupport.MonitorSpeakerOutput

    let id: CGDirectDisplayID
    let name: String
    var nameKey: String?
    var customName: String?
    var label: String { customName ?? name }
    let isBuiltIn: Bool
    /// Nil while the display is off, or when it can be switched but does not
    /// expose a brightness route of its own.
    var method: Method?
    var isActive: Bool
    /// 0...1 for the UI slider.
    var brightness: Double
    /// False when the monitor never answered a brightness read: the slider
    /// still works (writes go through), it just starts from the last value
    /// applied here instead of the monitor's own.
    let readable: Bool
    /// Manual dimming choices need a stable display-and-connection key.
    var canChooseDimming = false
    /// The slider must still describe the route when its action reaches the queue.
    var brightnessTarget: UUID?
    /// Captured when an inactive monitor is discovered or before disabling
    /// one. A reused display number must not transfer a power-on request.
    var restorationFingerprint: String? = nil
    /// The monitor's speakers, once its channel has been asked about them.
    var audio: Audio? = nil
}

/// Brightness sliders for every display, built-in and external. The built-in
/// panel and Apple displays go through the system brightness pipeline; other
/// external monitors are driven over DDC/CI, the same protocol their own
/// buttons use, addressed per display through its I2C service.
///
/// Turning display control off removes its screen observer and brightness routes.
/// An accepted speaker unmute finishes verification on its original connection.
/// Pending restores keep wake and lid observation until they succeed.
/// Keyboard light state is read when Quick toggles opens or one of
/// its global shortcuts is pressed.
/// While display control is on, the service observes screen changes, unlock
/// and sleep/wake events, with no standing timers. Everything else
/// happens when a slider moves, a panel opens or the Mac wakes. All I2C work
/// runs on a serial queue with the pacing displays need, and slider drags
/// coalesce to the newest value per display.
final class BrightnessService: ObservableObject {
    static let shared = BrightnessService()
    private static let sharedKeyboardLightBridge = KeyboardLightBridge()
    static var keyboardLightIsSupported: Bool { sharedKeyboardLightBridge != nil }

    /// Field diagnosis channel: external display trouble is invisible from
    /// here (issue #301 kind of reports), so the display pipeline narrates
    /// its decisions to the unified log, where a user can collect them with
    /// one `log show` command after something goes wrong.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "display")

    @Published private(set) var displays: [BrightnessDisplay] = [] {
        didSet {
            guard displays.map(SpeakerRoute.init) != oldValue.map(SpeakerRoute.init) else { return }
            AppVolumeMixer.shared.refreshMonitorOutput()
        }
    }

    /// The displays that currently put a picture in front of a person, as the
    /// last rebuild found them. The panel decides from this snapshot instead
    /// of asking the display server itself: `canToggleDisplay` is read from a
    /// SwiftUI body, and a body is laid out again from inside the display
    /// reconfiguration this app drives on the main thread, where a question
    /// for the display server is one the same thread is already busy
    /// answering (issue #969).
    @Published private(set) var drawableDisplays = Set<CGDirectDisplayID>()
    @Published private(set) var pendingDisplayIDs = Set<CGDirectDisplayID>()
    /// Displays a person has told this app to dim in software. A channel that
    /// accepts writes and answers no reads is indistinguishable on the bus
    /// from one that swallows them, so the only witness is someone watching
    /// the panel (issue #1589).
    @Published private(set) var softwareDimmingPreferred = Set<CGDirectDisplayID>()
    @Published private(set) var extendedDimmingPreferred = Set<CGDirectDisplayID>()
    @Published private(set) var displayControlFailure: DisplayControlFailure?
    @Published private(set) var brightnessOSDSupported = false
    @Published private(set) var keyboardLightEnabled: Bool?
    @Published private(set) var displayBrightnessShortcutRegistrationFailed = false
    @Published private(set) var keyboardBrightnessShortcutRegistrationFailed = false
    @Published private(set) var monitorInputShortcutRegistrationFailed = false
    /// The monitors the settings picker offers, from the last scan: the ones
    /// that answered the input control and list more than one input.
    @Published private(set) var monitorInputMonitors: [MonitorInputSupport.Monitor] = []
    @Published private(set) var monitorInputScanning = false
    /// The display the island's brightness level shows: the one the
    /// brightness keys last moved, or the one picked there. Nil shows the
    /// built-in panel.
    @Published var focusedDisplayID: CGDirectDisplayID?

    /// Whether the island's brightness slider is on and shows the focused
    /// display, so a key that moved it moves the slider.
    var islandSliderShowsFocusedDisplay: Bool {
        BrightnessSupport.sliderShowsFocusedDisplay(
            controlEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.brightnessControlEnabled),
            shown: displays.filter { $0.isActive && $0.method != nil }.map(\.id), focused: focusedDisplayID)
    }

    private func focusKeyDisplay(_ id: CGDirectDisplayID) {
        guard BrightnessSupport.keyMovesFocus(islandOpen: NotchService.shared.expanded,
                                              focused: focusedDisplayID, key: id) else { return }
        focusedDisplayID = id
    }

    enum DisplayControlFailure: Equatable {
        case unavailable
        case lastActive
        case failed
        case closedLid
    }

    /// What a monitor's speakers accept, once its channel has been asked.
    private struct AudioRoute {
        let path: String
        let fingerprint: String
        let service: CFTypeRef
        let registryEntryID: UInt64?
        let chipAddress: UInt32
        let hasNativeMute: Bool
        let unmutesLeavingZero: Bool
        var muteVersion: UInt16? = nil

        var sliderEndpoint: SpeakerSliderFeedback.Endpoint {
            let id = registryEntryID == 0 ? nil : registryEntryID
            return .init(registryEntryID: id, fallbackService: id == nil ? service : nil, chipAddress: chipAddress)
        }
    }

    private struct Route {
        let fingerprint: String
        /// Valid only while both the connection and its slider scale survive.
        var target = UUID()
        var method: BrightnessDisplay.Method
        var service: CFTypeRef?
        var maximum: UInt16
        var ddcReadable = false
        var ddcPathKey: String?
        var extendedDimming = false
        var lastDDCValue: UInt16?
        var chipAddress: UInt32
    }

    private let deferredRestoration = BrightnessSupport.DeferredDisplayRestoration()
    private var lidNotificationPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0
    private var screenObserver: NSObjectProtocol?
    private var screenUnlockObserver: NSObjectProtocol?
    private var rebuildDebounce: DispatchWorkItem? {
        didSet { if rebuildDebounce != nil { stateLock.withLock { speakerReads.removeAll() } } }
    }
    private var wakeObservers: [NSObjectProtocol] = []
    private var wakeRebuild: DispatchWorkItem?
    /// Sleep and the wake settle window can temporarily report no displays.
    /// Main thread only; that gap must never be treated as an unplug.
    private var displayPowerIsSuspended = false
    /// How long displays are given to finish coming back before they are
    /// spoken to again. A monitor still bringing its connection up answers
    /// nothing, and taking that silence at face value would move it off the
    /// protocol its own buttons use.
    private static let wakeSettleDelay: TimeInterval = 3
    /// Media-key tap, alive while pointer routing, the optional overlay or a
    /// finer key step is on and Accessibility is granted. Its mask covers
    /// system-defined events only, so ordinary typing never touches it.
    private var keyTap: CFMachPort?
    private var keyTapSource: CFRunLoopSource?
    private var keyOwnership = BrightnessSupport.BrightnessKeyOwnership()
    /// Directions whose media-key down was actually consumed. Modifier
    /// eligibility alone cannot pair events across route or visibility changes.
    private var swallowedMediaKeys = Set<Bool>()
    /// Second tap for keyboards that send brightness as an ordinary key
    /// press instead of a media key. Every keystroke in the session passes
    /// through it, so it runs on its own thread: the window server waits for
    /// a tap to answer, and waiting on the main run loop is what made typing
    /// stutter once already.
    private let keyThreadLock = NSLock()
    private var functionKeyTap: CFMachPort?
    private var functionKeyRunLoop: CFRunLoop?
    private var functionKeyThread: Thread?
    private var shouldStopFunctionKeyThread = false
    private var pendingFunctionKeyRestart = false
    /// Whether F14 and F15 still mean brightness for the system. Sampled when
    /// the tap goes up, never from the tap thread.
    private var functionKeysAdjustBrightness = true
    /// Whether the app's own overlay stands in for the system's, sampled with
    /// the tap so the tap thread never reads published state.
    private var overlayReplacesNativeOSD = false
    /// Where a plain key press lands, sampled the same way: the display under
    /// the pointer, or the one the system's own keys move.
    private var functionKeysFollowPointer = false
    private var functionKeySystemTarget: CGDirectDisplayID?
    /// The chosen key step, sampled the same way, for the presses this app
    /// sends on to the system as its own quarter steps.
    private var functionKeyStep = BrightnessSupport.KeyStep.standard
    /// Codes whose press this app consumed, so the matching release is
    /// consumed as well and the system never sees half a key.
    private var swallowedKeyCodes = Set<Int>()
    /// Serializes every I2C transaction and rebuild; DDC displays drop
    /// commands that interleave.
    private let workQueue = DispatchQueue(label: "com.vorssaint.utils.brightness", qos: .userInitiated)
    private let stateLock = NSLock()
    private var routes: [CGDirectDisplayID: Route] = [:]
    private struct PendingWrite {
        let target: UUID
        let value: Double
        let showOSD: Bool
        let sequence: UInt64
        /// A key step, which a system display eases into like the system's
        /// own keys. Slider drags land at once.
        let smooth: Bool
    }
    private var pendingLevels: [CGDirectDisplayID: PendingWrite] = [:]
    private var audioRoutes: [CGDirectDisplayID: AudioRoute] = [:]
    private var audioLifetime: UInt64 = 0
    private var disabledSpeakerLifetime: UInt64?
    private var speakerLevelRevisions: [String: UInt64] = [:]
    private var speakerSliderIntents: [String: SpeakerSliderFeedback.Request] = [:]
    /// Includes real external displays that have no controllable row in the panel.
    private var audioDisplayNames: [(id: UInt32, name: String)] = []
    /// Only the DDC queue touches these records. The path includes the display
    /// fingerprint and I/O location. A new registry endpoint on the same port
    /// must prove its own zero readback.
    private var confirmedZeroUnmutes: [String: (entryID: UInt64, chip: UInt32)] = [:]
    /// The level and unmute are separate DDC writes. A newer slider request
    /// inherits the unfinished unmute only on this physical connection.
    private var pendingSpeakerUnmutes: [String: UInt64] = [:]
    private struct PendingAudio {
        let target: BrightnessSupport.SpeakerTarget
        let change: BrightnessSupport.SpeakerChange
        let requiresKeys: Bool
        let levelRevision: UInt64?
        let sliderFeedback: SpeakerSliderFeedback.Request?
        let completion: (Bool) -> Void
    }
    /// Main-thread queue. One DDC transaction at a time shares workQueue with brightness.
    private var pendingAudio: [PendingAudio] = []
    private var audioWriteInFlight = false
    private let editingSpeakerRows = NSHashTable<SpeakerSliderFeedback>(options: [.weakMemory, .objectPointerPersonality])
    private var endingSpeakerReads = false
    /// Under stateLock. The menu and Settings can share a sample until both rows leave.
    private var speakerReads: [CGDirectDisplayID: (ticket: UUID, owners: NSHashTable<SpeakerSliderFeedback>)] = [:]
    private var lastSpeakerRead: [CGDirectDisplayID: TimeInterval] = [:]
    /// Whether the last completed scan asked the monitors about their
    /// speakers. The routes cannot answer this on their own: a desk where no
    /// monitor has speakers looks exactly like a scan that never asked, and
    /// taking one for the other would rescan on every preference read.
    private var scannedAudio = false
    /// The speaker setting a forced scan has already been queued for, until a
    /// scan completes. Without it every preference sync during that scan
    /// forced another, which superseded the one in flight, so none finished
    /// and the monitors were read over and over at launch. Under stateLock.
    private var audioScanQueued: Bool?
    /// Remembered write-only brightness paths rechecked since the last wake
    /// or display change. A truly write-only path should not delay every scan. Touched only on the work queue.
    private var recheckedWriteOnlyPaths = Set<String>()
    /// Paths whose luminance or speaker control answered since launch. The
    /// speaker prefix gives each control its own retry budget. Touched only on the work queue.
    private var ddcRepliedPaths = Set<String>()
    /// Retries spent per path since the last wake or display change. Touched
    /// only on the work queue.
    private var ddcRetryAttempts: [String: Int] = [:]
    private var serviceDiscoveryRetries = BrightnessSupport.ServiceDiscoveryRetries()
    /// Only published scans change system-route retry state. Main thread only.
    private var systemRouteRechecks = BrightnessSupport.SystemRouteRechecks()
    /// The scan waiting to read a failed monitor again. Main thread only.
    private var ddcRetry: DispatchWorkItem?
    /// Uptime of the last rescan a volume key started. Main thread only.
    private var lastVolumeKeyRescan: TimeInterval?
    /// The key tap uses the observer's snapshot. Its HAL checks run off the main loop.
    private let audioOutputQueue = DispatchQueue(label: "com.vorssaint.utils.display-audio")
    private var audioOutputGeneration = 0
    private var selectedAudioOutput: (id: AudioObjectID, monitorName: String?, uid: String?)?
    private var audioOutputListener: AudioObjectPropertyListenerBlock?
    private var writeSequence: UInt64 = 0
    /// Keeps fast system-key repeats based on the newest requested value while
    /// DisplayServices is still applying the previous asynchronous write.
    private var systemWritesInFlight: [CGDirectDisplayID: Double] = [:]
    /// Steps that arrived while the monitor behind a display was being read,
    /// waiting to be added to the step that read commits. An entry existing at
    /// all means a read is in flight for that display. Main thread only, like
    /// the key presses that fill it (issue #370).
    private var ddcPendingSteps: [CGDirectDisplayID: (request: UUID, target: UUID, delta: Double)] = [:] {
        didSet {
            // A brightness key can need the bus before it knows what level to write.
            if oldValue.isEmpty, !ddcPendingSteps.isEmpty { stateLock.withLock { speakerReads.removeAll() } }
        }
    }
    private var drainScheduled = false
    private var backlights = BrightnessSupport.BacklightMemory()
    /// Picture factors belong to the gamma table captured for this connection.
    private var lastApplied: [CGDirectDisplayID: Double] = [:]
    /// When each display's remembered level was last known to match the
    /// monitor, so a step can tell a value it just wrote from one that has
    /// been sitting around while the monitor moved on without it.
    private var levelKnownAt: [CGDirectDisplayID: Date] = [:]
    /// How long a remembered level is taken at face value. Long enough that
    /// holding a key steps smoothly off the running value, short enough that
    /// the first press after a pause asks the monitor where it actually is.
    private static let levelTrustWindow: TimeInterval = 3
    /// When the previous DDC command to each display finished, so the next
    /// one keeps the standard's spacing. Touched only on the work queue.
    private var ddcCommandEnds: [CGDirectDisplayID: UInt64] = [:]
    /// The unmodified gamma curve of each software-dimmed display, captured
    /// before the first change so restoring is exact. Touched only on the
    /// work queue.
    private var gammaBaselines: [CGDirectDisplayID: GammaTable] = [:]
    /// How many untouched curves are worth keeping for displays that are not
    /// attached right now. A curve is a few kilobytes and keeping it is what
    /// makes a reconnection safe, so the cap only exists so a long session
    /// full of different monitors cannot grow without bound.
    private static let rememberedGammaBaselines = 16
    /// Displays whose picture is currently scaled by this app. While a display
    /// is in here its live curve is ours, not its own, so it is never read
    /// back as a baseline. Touched only on the work queue.
    private var dimmedDisplays = Set<CGDirectDisplayID>()

    private struct GammaTable {
        var red: [CGGammaValue]
        var green: [CGGammaValue]
        var blue: [CGGammaValue]
        var count: UInt32
        /// Which monitor the curve was read from. Display numbers are handed
        /// out again after a reconnection, so this is what stops one
        /// monitor's curve from ever being written to another.
        var fingerprint: String
        var needsVerification = false

        func matches(_ original: GammaTable, scaledBy factor: Float) -> Bool {
            // Allow one quantization step on a 10-bit transfer table.
            func matchesChannel(_ live: [Float], _ clean: [Float]) -> Bool {
                zip(live, clean).allSatisfy { abs($0 - $1 * factor) <= 1.0 / 1023 }
            }
            return count == original.count && fingerprint == original.fingerprint
                && matchesChannel(red, original.red) && matchesChannel(green, original.green)
                && matchesChannel(blue, original.blue)
        }
    }

    /// Identifies the physical monitor behind a display number.
    private static func displayFingerprint(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id)):\(CGDisplaySerialNumber(id))"
    }

    /// Nil when CoreGraphics names no monitor: zeroes for a connection with
    /// nothing identified on it, all ones for a number no display uses, and
    /// the unknown vendor ('unkn') for a monitor IOKit could not identify.
    private static func restorationDisplayFingerprint(_ id: CGDirectDisplayID) -> String? {
        let fingerprint = displayFingerprint(id)
        guard fingerprint != "0:0:0", !fingerprint.contains(String(UInt32.max)),
              !fingerprint.hasPrefix("\(0x756E6B6E):") else { return nil }
        return fingerprint
    }

    private var knownTopology = Set<CGDirectDisplayID>()
    private var knownActiveTopology = Set<CGDirectDisplayID>()
    private var knownMirrorSources: [CGDirectDisplayID: CGDirectDisplayID] = [:]
    /// Main thread only, like `NSScreen` it is read from.
    private var builtInScreenName: String?
    /// Keep a managed display's latest identified monitor across connection
    /// gaps, when CoreGraphics may answer zeroes or all ones for its display number.
    private var knownDisplayFingerprints: [CGDirectDisplayID: String] = [:]
    /// Only displays disabled by this process are restored when the feature
    /// is switched off. A display another app disabled is never changed
    /// without a direct click from the user.
    private var managedDisabledIDs = Set<CGDirectDisplayID>()
    /// A disabled display leaves even CoreGraphics' online list. Keep its
    /// last row for that monitor until an enable succeeds, so a transient active
    /// reading during sleep or an input change cannot take its button away.
    private var managedDisabledDisplays: [CGDirectDisplayID: BrightnessDisplay] = [:]
    private var running = false
    /// Permission reset removes only the two Accessibility event taps. The
    /// display routes, disabled-display journal and gamma state stay live so
    /// revoking permission cannot undo a user's current brightness setup.
    private var inputTapsSuspended = false
    private func tapsAreSuspended() -> Bool {
        keyThreadLock.withLock { inputTapsSuspended }
    }
    @Published private(set) var keyboardLightLevel: Float?
    private var keyboardNoticeWork: DispatchWorkItem?
    /// A drag folds into one write of its newest value, like the display
    /// sliders. Non-nil means a write is already scheduled.
    private var keyboardLevelWork: DispatchWorkItem?
    /// Set between the slider's begin and end events. Holds the level the
    /// light was at before the drag, which is what the switch brings back
    /// when the drag ends at 0 (nil inside when it started off).
    private var keyboardDragStart: Float??
    private var lastKeyboardLightLevel: Float = BrightnessSupport.defaultKeyboardLightLevel
    private var keyboardLightBridge: KeyboardLightBridge? { Self.sharedKeyboardLightBridge }
    private let displayBrightnessDecreaseHotkey = QuickToolHotkey(id: 59)
    private let displayBrightnessIncreaseHotkey = QuickToolHotkey(id: 60)
    private let keyboardBrightnessDecreaseHotkey = QuickToolHotkey(id: 57)
    private let keyboardBrightnessIncreaseHotkey = QuickToolHotkey(id: 58)
    private let monitorInputHotkey = QuickToolHotkey(id: 64)
    /// The inputs each monitor listed in its capability string, by connection
    /// path. Asking for the string takes several bus transactions and it does
    /// not change while the monitor stays connected, so it is read once.
    /// Touched only on the work queue.
    private var monitorInputCapabilities: [String: [UInt16]] = [:]
    /// Bumped by every press, pick and stop, so a confirmation that was
    /// overtaken ends without a word. Main thread only.
    private var monitorInputGeneration = 0
    /// A press or a pick is being carried out. Main thread only.
    private var monitorInputBusy = false
    private var monitorInputScansInFlight = 0
    /// Stale rebuilds (an unplug mid-scan) must not overwrite fresh state.
    private var rebuildGeneration = 0
    /// The topology a queued or running rebuild already covers. Opening the
    /// panel must not put the same slow monitor probe behind itself again.
    private var rebuildingTopology: BrightnessSupport.DisplayTopology?
    private var incompleteScans = 0

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncKeyTap() }
        displayBrightnessDecreaseHotkey.onPress = { [weak self] in
            self?.stepDisplayBrightness(delta: -BrightnessSupport.brightnessKeyStep)
        }
        displayBrightnessIncreaseHotkey.onPress = { [weak self] in
            self?.stepDisplayBrightness(delta: BrightnessSupport.brightnessKeyStep)
        }
        keyboardBrightnessDecreaseHotkey.onPress = { [weak self] in
            self?.stepKeyboardLight(direction: -1)
        }
        keyboardBrightnessIncreaseHotkey.onPress = { [weak self] in
            self?.stepKeyboardLight(direction: 1)
        }
        monitorInputHotkey.onPress = { [weak self] in
            self?.switchMonitorInput()
        }
    }

    func setKeyboardLightEnabled(_ enabled: Bool) {
        guard keyboardLightEnabled != nil, let keyboardLightBridge else { return }
        finishKeyboardLightDrag()
        if !enabled, let level = keyboardLightLevel, level > 0 {
            lastKeyboardLightLevel = level
        }
        let target = enabled
            ? BrightnessSupport.keyboardLightOnLevel(lastNonzero: lastKeyboardLightLevel)
            : 0
        guard keyboardLightBridge.setBrightness(target) else {
            refreshKeyboardLight()
            return
        }
        keyboardLightLevel = target
        keyboardLightEnabled = target > 0
        showKeyboardLightNotice(target)
    }

    /// Writes an absolute level, for the sliders in the panel and in Settings.
    /// The published value moves on the spot for a responsive slider; the
    /// write is folded so a drag reaches the keyboard once, with its newest
    /// value. The Quick toggles switch keeps to `setKeyboardLightEnabled`,
    /// which restores the last level rather than naming one.
    func setKeyboardLightLevel(_ level: Float) {
        guard keyboardLightEnabled != nil,
              let target = BrightnessSupport.sliderKeyboardLightLevel(level)
        else { return }
        keyboardLightLevel = target
        keyboardLightEnabled = target > 0
        // A step with no drag around it (VoiceOver, arrow keys) settles now.
        if keyboardDragStart == nil, target > 0 { lastKeyboardLightLevel = target }
        guard keyboardLevelWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.keyboardLevelWork = nil
            self.commitKeyboardLightLevel()
        }
        keyboardLevelWork = work
        // One frame of folding; a real throttle if a drag ever outruns the
        // private setter by more than this.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60.0, execute: work)
    }

    private func commitKeyboardLightLevel() {
        guard let target = keyboardLightLevel, let keyboardLightBridge else { return }
        guard keyboardLightBridge.setBrightness(target) else {
            refreshKeyboardLight()
            return
        }
        showKeyboardLightNotice(target)
    }

    /// The slider's own begin and end events bracket a drag. A pause while
    /// still holding it is not an end.
    func keyboardLightDragChanged(_ editing: Bool) {
        if editing {
            finishKeyboardLightDrag()
            let current = keyboardLightLevel
            keyboardDragStart = .some(current.flatMap { $0 > 0 ? $0 : nil })
        } else {
            finishKeyboardLightDrag()
        }
    }

    /// Settles the level the switch brings back: where the drag left it, or,
    /// if it went all the way off, the level held before the drag rather than
    /// whatever it passed on the way down. Anything else that takes over the
    /// light (the switch, a key step) calls this first.
    private func finishKeyboardLightDrag() {
        guard let start = keyboardDragStart else { return }
        keyboardDragStart = nil
        if let level = keyboardLightLevel, level > 0 {
            lastKeyboardLightLevel = level
        } else if let start {
            lastKeyboardLightLevel = start
        }
    }

    /// Reads this Mac's keyboard light when a surface that shows it opens.
    func refreshKeyboardLight() {
        // A read landing mid-drag would show the level the keyboard is still
        // catching up to, so the slider keeps its own value until the write lands.
        guard keyboardLevelWork == nil else { return }
        guard let level = keyboardLightBridge?.brightness(), level >= 0, level <= 1 else {
            keyboardLightLevel = nil
            keyboardLightEnabled = nil
            return
        }
        keyboardLightLevel = level
        if level > 0 { lastKeyboardLightLevel = level }
        keyboardLightEnabled = level > 0
    }

    func stepKeyboardLight(direction: Int) {
        guard AppFeature.brightness.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.keyboardBrightnessShortcutsEnabled),
              direction != 0,
              let keyboardLightBridge,
              let current = keyboardLightLevel(using: keyboardLightBridge)
        else { return }
        finishKeyboardLightDrag()
        let target = BrightnessSupport.steppedKeyboardLightLevel(
            current: current, direction: direction)
        guard keyboardLightBridge.setBrightness(target) else {
            refreshKeyboardLight()
            return
        }
        keyboardLightLevel = target
        if target > 0 { lastKeyboardLightLevel = target }
        keyboardLightEnabled = target > 0
        showKeyboardLightNotice(target)
    }

    private func showKeyboardLightNotice(_ level: Float) {
        guard NotchSupport.routes(.keyboardLight), SessionActivity.shared.isActive,
              level.isFinite, (0...1).contains(level) else { return }
        NotchService.shared.showKeyboardLight(Double(level))
    }

    /// Observe native keys without consuming them. A bounded, coalesced read
    /// follows the system's own adjustment and never predicts a percentage.
    private func scheduleKeyboardLightNotice() {
        guard keyboardNoticeWork == nil, NotchSupport.routes(.keyboardLight),
              SessionActivity.shared.isActive, keyboardLightBridge != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.keyboardNoticeWork = nil
            guard NotchSupport.routes(.keyboardLight), SessionActivity.shared.isActive else { return }
            self.refreshKeyboardLight()
            if let level = self.keyboardLightLevel { self.showKeyboardLightNotice(level) }
        }
        keyboardNoticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// Read at the press, not from the last value this app wrote. Control
    /// Center and ambient-light changes can move the backlight between two
    /// shortcut presses.
    private func keyboardLightLevel(using bridge: KeyboardLightBridge) -> Float? {
        let level = bridge.brightness()
        guard level >= 0, level <= 1 else {
            keyboardLightEnabled = nil
            return nil
        }
        return level
    }

    func syncWithPreferences() {
        let wanted = AppFeature.brightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.brightnessControlEnabled)
        if wanted { start() } else if running { stop(disablingControls: true) }
        // Switching the speaker controls on has to ask the monitors about
        // them, and switching them off has to drop what was found: neither is
        // a topology change, so the scan has to be forced.
        stateLock.lock()
        let needsAudioScan = wanted && running && BrightnessSupport.needsAudioScan(
            wanted: wantsMonitorVolume, scanned: scannedAudio, queued: audioScanQueued)
        if needsAudioScan { audioScanQueued = wantsMonitorVolume }
        stateLock.unlock()
        if !wantsMonitorVolume {
            stateLock.withLock { invalidateSpeakerRoutes(disablingControls: true) }
            cancelPendingAudio()
            if displays.contains(where: { $0.audio != nil }) {
                displays = displays.map { var display = $0; display.audio = nil; return display }
            }
        }
        if needsAudioScan { refresh(force: true) }
        // Knowing which monitor carries the sound is only worth a CoreAudio
        // observer while its speakers are on: the level shown and the keys follow it.
        if running, wantsMonitorVolume { installAudioOutputObserver() } else { removeAudioOutputObserver() }
        AppVolumeMixer.shared.refreshMonitorOutput()
        syncKeyTap()
        syncKeyboardBrightnessHotkeys()
        syncDisplayBrightnessHotkeys()
        syncMonitorInputHotkey()
        PreciseVolumeRollerService.shared.syncWithPreferences()
    }

    private func syncDisplayBrightnessHotkeys() {
        let enabled = running && AppFeature.brightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.displayBrightnessShortcutsEnabled)
        let decrease = GlobalShortcutRole.displayBrightnessDecrease.savedShortcut
        let increase = GlobalShortcutRole.displayBrightnessIncrease.savedShortcut
        let decreaseConflicts = enabled && decrease.conflictsWithSystemShortcut
            && !SystemShortcutTakeover.isTakenOver(GlobalShortcutRole.displayBrightnessDecrease.storageKey)
        let increaseConflicts = enabled && increase.conflictsWithSystemShortcut
            && !SystemShortcutTakeover.isTakenOver(GlobalShortcutRole.displayBrightnessIncrease.storageKey)
        let decreaseRegistered = displayBrightnessDecreaseHotkey.sync(
            enabled: enabled && !decreaseConflicts, shortcut: decrease,
            storageKey: GlobalShortcutRole.displayBrightnessDecrease.storageKey)
        let increaseRegistered = displayBrightnessIncreaseHotkey.sync(
            enabled: enabled && !increaseConflicts, shortcut: increase,
            storageKey: GlobalShortcutRole.displayBrightnessIncrease.storageKey)
        displayBrightnessShortcutRegistrationFailed = decreaseConflicts || increaseConflicts
            || !(decreaseRegistered && increaseRegistered)
    }

    private func stepDisplayBrightness(delta: Double) {
        guard running, AppFeature.brightness.isAvailable, SessionActivity.shared.isActive,
              UserDefaults.standard.bool(forKey: DefaultsKey.displayBrightnessShortcutsEnabled)
        else { return }
        let pointer = NSEvent.mouseLocation
        let pointerDisplay = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            .flatMap { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
        let eligible = Set(displays.filter { $0.isActive && $0.method != nil
            && !pendingDisplayIDs.contains($0.id) }.map(\.id))
        guard let id = BrightnessSupport.shortcutDisplay(
            followsPointer: UserDefaults.standard.bool(forKey: DefaultsKey.brightnessKeysEnabled),
            pointerDisplay: pointerDisplay, primaryDisplay: CGMainDisplayID(), eligible: eligible),
              let method = displays.first(where: { $0.id == id })?.method else { return }
        step(id, method: method, delta: keyStep.limited(delta),
             showOSD: UserDefaults.standard.bool(forKey: DefaultsKey.brightnessOSDEnabled))
    }

    /// Read at each press, like the other key options.
    private var keyStep: BrightnessSupport.KeyStep {
        .sanitized(UserDefaults.standard.string(forKey: DefaultsKey.brightnessKeyStep))
    }

    private func syncKeyboardBrightnessHotkeys() {
        let enabled = AppFeature.brightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.keyboardBrightnessShortcutsEnabled)
            && keyboardLightBridge != nil
        let decreaseShortcut = GlobalShortcutRole.keyboardBrightnessDecrease.savedShortcut
        let increaseShortcut = GlobalShortcutRole.keyboardBrightnessIncrease.savedShortcut
        let decreaseConflicts = enabled && decreaseShortcut.conflictsWithSystemShortcut
            && !SystemShortcutTakeover.isTakenOver(GlobalShortcutRole.keyboardBrightnessDecrease.storageKey)
        let increaseConflicts = enabled && increaseShortcut.conflictsWithSystemShortcut
            && !SystemShortcutTakeover.isTakenOver(GlobalShortcutRole.keyboardBrightnessIncrease.storageKey)
        let decreaseRegistered = keyboardBrightnessDecreaseHotkey.sync(
            enabled: enabled && !decreaseConflicts, shortcut: decreaseShortcut,
            storageKey: GlobalShortcutRole.keyboardBrightnessDecrease.storageKey)
        let increaseRegistered = keyboardBrightnessIncreaseHotkey.sync(
            enabled: enabled && !increaseConflicts, shortcut: increaseShortcut,
            storageKey: GlobalShortcutRole.keyboardBrightnessIncrease.storageKey)
        keyboardBrightnessShortcutRegistrationFailed = decreaseConflicts || increaseConflicts
            || !(decreaseRegistered && increaseRegistered)
    }

    // MARK: - Monitor input (main thread)

    /// A monitor that can be asked to switch input, with the DDC service that
    /// reaches it.
    private struct MonitorInputTarget {
        let id: CGDirectDisplayID
        let name: String
        let service: CFTypeRef
        /// The I2C address its DDC service answers on. A monitor behind the
        /// built-in HDMI port's converter does not use the standard one.
        let chip: UInt32
        /// Nil when the monitor or its connection cannot be told apart, so
        /// nothing is remembered about it.
        let pathKey: String?
    }

    private enum MonitorInputOutcome {
        /// The monitor accepted the write. Whether it switched is checked after.
        case written(UInt16, MonitorInputTarget)
        case noMonitor
        /// Several monitors can switch and the pointer is on none of them.
        case ambiguous
        case unreadable
        case noOtherInput
        case failed
    }

    private func syncMonitorInputHotkey() {
        let enabled = running && AppFeature.brightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.monitorInputShortcutEnabled)
        let shortcut = GlobalShortcutRole.monitorInput.savedShortcut
        let conflicts = enabled && shortcut.conflictsWithSystemShortcut
            && !SystemShortcutTakeover.isTakenOver(GlobalShortcutRole.monitorInput.storageKey)
        let registered = monitorInputHotkey.sync(
            enabled: enabled && !conflicts, shortcut: shortcut,
            storageKey: GlobalShortcutRole.monitorInput.storageKey)
        monitorInputShortcutRegistrationFailed = conflicts || !registered
    }

    /// The shortcut: the monitor under the pointer moves to its next input.
    private func switchMonitorInput() {
        guard running, AppFeature.brightness.isAvailable, SessionActivity.shared.isActive,
              UserDefaults.standard.bool(forKey: DefaultsKey.monitorInputShortcutEnabled),
              !monitorInputBusy else { return }
        let pointerDisplay = Self.displayUnderPointer()
        carryOutMonitorInputChange { [self] in
            moveToNextInput(pointerDisplay: pointerDisplay)
        }
    }

    /// The settings picker: one monitor moves to the input that was chosen.
    func selectMonitorInput(_ value: UInt16, on id: CGDirectDisplayID) {
        guard running, AppFeature.brightness.isAvailable, SessionActivity.shared.isActive,
              !monitorInputBusy else { return }
        carryOutMonitorInputChange { [self] in
            guard let target = monitorInputTargets().first(where: { $0.id == id }) else { return .noMonitor }
            return writeMonitorInput(value, to: target)
        }
    }

    /// Reads which monitors can switch and what inputs they have, for the
    /// picker. A monitor that does not answer is simply not listed.
    func refreshMonitorInputs() {
        guard running, AppFeature.brightness.isAvailable else {
            if !monitorInputMonitors.isEmpty { monitorInputMonitors = [] }
            return
        }
        monitorInputScansInFlight += 1
        monitorInputScanning = true
        workQueue.async { [weak self] in
            guard let self else { return }
            let monitors = self.monitorInputTargets().compactMap { target in
                let state = self.monitorInputState(of: target)
                return MonitorInputSupport.pickerMonitor(id: target.id, name: target.name,
                                                         current: state.current, supported: state.supported)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.monitorInputScansInFlight -= 1
                self.monitorInputScanning = self.monitorInputScansInFlight > 0
                guard self.running else { return }
                if self.monitorInputMonitors != monitors { self.monitorInputMonitors = monitors }
            }
        }
    }

    /// Runs one change on the work queue, shows what came of it and, when the
    /// monitor took the write, keeps an eye on whether it really switched.
    private func carryOutMonitorInputChange(_ change: @escaping () -> MonitorInputOutcome) {
        monitorInputBusy = true
        monitorInputGeneration &+= 1
        let generation = monitorInputGeneration
        workQueue.async { [weak self] in
            guard let self else { return }
            let outcome = change()
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.monitorInputGeneration else { return }
                self.monitorInputBusy = false
                self.showMonitorInputOutcome(outcome, generation: generation)
            }
        }
    }

    private func showMonitorInputOutcome(_ outcome: MonitorInputOutcome, generation: Int) {
        let strings = FeatureStrings.brightness(L10n.shared.language)
        let problem: String
        switch outcome {
        case .written(let value, let target):
            // The monitor leaves for another input a moment after this, so the
            // name goes up at once: waiting for the confirmation would show
            // it on a screen that is no longer there.
            QuickToolHUD.show(icon: "display", message: MonitorInputSupport.name(of: value))
            if let index = monitorInputMonitors.firstIndex(where: { $0.id == target.id }) {
                monitorInputMonitors[index].current = value
            }
            confirmMonitorInput(target, expecting: value, generation: generation, readings: [])
            return
        case .noMonitor: problem = strings.monitorInputNoMonitor
        case .ambiguous: problem = strings.monitorInputPointAtMonitor
        case .unreadable: problem = strings.monitorInputUnreadable
        case .noOtherInput: problem = strings.monitorInputNoOther
        case .failed: problem = strings.monitorInputNotSwitched
        }
        QuickToolHUD.show(icon: "exclamationmark.triangle", message: problem)
    }

    /// Reads the input again at a spacing, until it shows the wanted one or
    /// the reads run out. A monitor that kept answering with the old input is
    /// reported; one that went quiet is not, because nobody saw it refuse.
    private func confirmMonitorInput(_ target: MonitorInputTarget, expecting value: UInt16,
                                     generation: Int, readings: [UInt16?]) {
        guard readings.count < MonitorInputSupport.confirmationReads else {
            if MonitorInputSupport.result(readings: readings, target: value) == .notSwitched {
                let strings = FeatureStrings.brightness(L10n.shared.language)
                QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.monitorInputNotSwitched)
                refreshMonitorInputs()
            }
            return
        }
        workQueue.asyncAfter(deadline: .now() + MonitorInputSupport.confirmationInterval) { [weak self] in
            guard let self else { return }
            // A monitor that was unplugged or turned off has nothing left to
            // say, and asking its old service would only hold the bus.
            guard CGDisplayIsOnline(target.id) != 0 else { return }
            var reading: UInt16?
            if case .replied(let reported, _) = self.ddcProbe(MonitorInputSupport.inputCode,
                                                              for: target.id, service: target.service,
                                                              chip: target.chip) {
                reading = MonitorInputSupport.inputValue(fromReply: reported)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, generation == self.monitorInputGeneration else { return }
                let readings = readings + [reading]
                if MonitorInputSupport.result(readings: readings, target: value) == .switched { return }
                self.confirmMonitorInput(target, expecting: value, generation: generation, readings: readings)
            }
        }
    }

    /// Main thread only, like the screens it is read from.
    private static func displayUnderPointer() -> CGDirectDisplayID? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            .flatMap { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
    }

    private func start() {
        guard !running else { return }
        running = true
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        screenUnlockObserver = observeScreenUnlock(in: DistributedNotificationCenter.default())
        installWakeObservers()
        refresh()
    }

    func stop(disablingControls: Bool = false) {
        stateLock.withLock {
            rebuildGeneration += 1
            invalidateSpeakerRoutes(disablingControls: disablingControls)
        }
        tearDownDisplayControls()
    }

    private func tearDownDisplayControls() {
        // Keep the reset guard intact while preferences or feature state
        // changes during the asynchronous permission teardown. The reset
        // owner releases it explicitly through resumeInputTaps().
        keyboardNoticeWork?.cancel(); keyboardNoticeWork = nil
        keyboardLevelWork?.cancel(); keyboardLevelWork = nil
        keyboardDragStart = nil
        removeKeyTap()
        displayBrightnessDecreaseHotkey.unregister()
        displayBrightnessIncreaseHotkey.unregister()
        displayBrightnessShortcutRegistrationFailed = false
        monitorInputHotkey.unregister()
        monitorInputShortcutRegistrationFailed = false
        monitorInputGeneration &+= 1
        monitorInputBusy = false
        if !monitorInputMonitors.isEmpty { monitorInputMonitors = [] }
        guard running else { return }
        running = false
        systemRouteRechecks = .init()
        incompleteScans = 0
        removeFunctionKeyTap()
        removeAudioOutputObserver()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let screenUnlockObserver { DistributedNotificationCenter.default().removeObserver(screenUnlockObserver) }
        screenUnlockObserver = nil
        removeWakeObservers()
        rebuildDebounce?.cancel()
        rebuildDebounce = nil
        stateLock.lock()
        rebuildingTopology = nil
        routes = [:]
        pendingLevels = [:]
        speakerLevelRevisions.removeAll()
        scannedAudio = false
        audioScanQueued = nil
        writeSequence = 0
        systemWritesInFlight = [:]
        levelKnownAt = [:]
        backlights = .init()
        lastApplied = [:]
        knownTopology = []
        knownActiveTopology = []
        knownMirrorSources = [:]
        stateLock.unlock()
        cancelPendingAudio()
        workQueue.async { [weak self] in
            self?.pendingSpeakerUnmutes = [:]
            self?.confirmedZeroUnmutes = [:]
        }
        ddcPendingSteps = [:]
        pendingDisplayIDs = []
        displayControlFailure = nil
        brightnessOSDSupported = false
        BrightnessOSD.teardown()
        if !displays.isEmpty { displays = [] }
        if !drawableDisplays.isEmpty { drawableDisplays = [] }
        // Queue on the work queue first so this lands AFTER any operation
        // already in flight, then hand the reconfigurations to the main
        // thread, which is the only place they may run (see
        // `configureDisplay`), and put the gamma curves back behind them.
        // Normal app termination uses the synchronous restoration below;
        // gamma also reverts with the process.
        workQueue.async { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.restoreManagedDisplays()
                self.workQueue.async { [weak self] in
                    guard let self else { return }
                    self.restoreAllGamma()
                    self.ddcCommandEnds = [:]
                    Self.log.log("brightness service stopped; displays and gamma restored")
                }
            }
        }
    }

    private func publishDisplayNames(_ rows: [BrightnessDisplay], keys: [UInt32: String]) {
        let names = UserDefaults.standard.dictionary(forKey: DefaultsKey.brightnessDisplayNames) as? [String: String] ?? [:]
        let updated = rows.map { row in
            var row = row
            row.nameKey = row.isBuiltIn ? nil : keys[row.id]
            row.customName = row.nameKey.flatMap { names[$0] }
            return row
        }
        if displays != updated { displays = updated }
    }

    func renameDisplay(_ display: BrightnessDisplay, to input: String) {
        guard let key = display.nameKey,
              let index = displays.firstIndex(where: { $0.id == display.id && $0.nameKey == key }) else { return }
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var names = UserDefaults.standard.dictionary(forKey: DefaultsKey.brightnessDisplayNames) as? [String: String] ?? [:]
        names[key] = name.isEmpty ? nil : name
        UserDefaults.standard.set(names, forKey: DefaultsKey.brightnessDisplayNames)
        displays[index].customName = names[key]
    }

    /// Re-reads every display. Called when the panel section or the Settings
    /// page appears, so the sliders match changes made elsewhere (brightness
    /// keys, System Settings, the monitor's own buttons).
    func refresh(force: Bool = false) {
        guard running, !displayPowerIsSuspended else { return }
        let topology = Self.currentTopology()
        let previousDisplays = displays
        stateLock.lock()
        guard BrightnessSupport.shouldQueueRebuild(topology: topology,
                                                   pending: rebuildingTopology,
                                                   force: force) else {
            stateLock.unlock()
            return
        }
        rebuildGeneration += 1
        let generation = rebuildGeneration
        rebuildingTopology = topology
        stateLock.unlock()
        ddcRetry?.cancel()
        ddcRetry = nil
        var screenNames = Self.localizedScreenNames()
        // A panel mirroring another display has no screen of its own, so the
        // name it had before mirroring started labels its row.
        if let id = screenNames.keys.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
            builtInScreenName = screenNames[id]
        } else if let name = builtInScreenName {
            for id in topology.online where CGDisplayIsBuiltin(id) != 0 { screenNames[id] = name }
        }
        workQueue.async { [weak self] in
            self?.rebuild(generation: generation, previousDisplays: previousDisplays,
                          screenNames: screenNames)
        }
    }

    /// The display names a person sees in System Settings, which is what the
    /// sliders are labelled with. `NSScreen` is main thread only while the
    /// rebuild runs on `workQueue`, so the whole set is read here and carried
    /// into the rebuild rather than looked up from it.
    private static func localizedScreenNames() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                             as? NSNumber)?.uint32Value else { continue }
            names[id] = screen.localizedName
        }
        return names
    }

    /// Moves one display's brightness. The published value updates on the
    /// spot for a responsive slider; the hardware write happens on the work
    /// queue, and a drag folds into one write of the newest value. A key
    /// step passes `smooth`, so a system display eases into it. A slider
    /// that shows the level itself passes `announces: false`.
    func setBrightness(_ value: Double, for id: CGDirectDisplayID, target: UUID? = nil,
                       showOSD: Bool = false, smooth: Bool = false, announces: Bool = true) {
        guard value.isFinite, !displayPowerIsSuspended,
              let index = displays.firstIndex(where: { $0.id == id }),
              let published = displays[index].brightnessTarget,
              target == nil || target == published else { return }
        let fingerprint = Self.displayFingerprint(id)
        guard stateLock.withLock({
            routes[id]?.target == published && routes[id]?.fingerprint == fingerprint
                && backlights.online[id] == fingerprint
        }) else { return }
        let clamped = min(max(value, 0), 1)
        // Notch presentation may reenter the service. Never hold the lock
        // across UI work, and check the owner again before queuing a write.
        let shownInNotch = announces && NotchService.shared.showBrightness(clamped)
        stateLock.lock()
        guard routes[id]?.target == published, backlights.online[id] == fingerprint,
              displays.indices.contains(index), displays[index].brightnessTarget == published else {
            stateLock.unlock()
            return
        }
        writeSequence &+= 1
        pendingLevels[id] = PendingWrite(target: published, value: clamped,
                                         showOSD: showOSD && !shownInNotch,
                                         sequence: writeSequence, smooth: smooth)
        levelKnownAt[id] = Date()
        let schedule = !drainScheduled
        if schedule { drainScheduled = true }
        stateLock.unlock()
        if displays[index].brightness != clamped { displays[index].brightness = clamped }
        guard schedule else { return }
        workQueue.async { [weak self] in
            self?.drainPendingLevels()
        }
    }

    // MARK: - Display power

    var displaySwitchingAvailable: Bool { DisplayConfigurationBridge.configureEnabled != nil }

    func isDisplayPending(_ id: CGDirectDisplayID) -> Bool {
        pendingDisplayIDs.contains(id)
    }

    func canToggleDisplay(_ display: BrightnessDisplay) -> Bool {
        guard displaySwitchingAvailable, !isDisplayPending(display.id) else { return false }
        guard display.isActive else { return true }
        return BrightnessSupport.canDisableDisplay(drawableDisplayIDs: drawableDisplays,
                                                  target: display.id)
    }

    /// Enables or disables one connected display without changing the saved
    /// system arrangement. The transaction is app-only and never overwrites
    /// the user's saved display configuration.
    func toggleDisplay(_ display: BrightnessDisplay) {
        guard !isDisplayPending(display.id) else { return }
        guard displaySwitchingAvailable else {
            displayControlFailure = .unavailable
            return
        }
        let targetEnabled = !display.isActive
        if !targetEnabled {
            stateLock.lock()
            let online = knownTopology
            let active = knownActiveTopology
            stateLock.unlock()
            let drawable = Self.drawableDisplayIDs(online: online, active: active)
            guard BrightnessSupport.canDisableDisplay(drawableDisplayIDs: drawable,
                                                       target: display.id) else {
                displayControlFailure = .lastActive
                return
            }
        }

        displayControlFailure = nil
        pendingDisplayIDs.insert(display.id)
        stateLock.withLock { speakerReads[display.id] = nil }
        workQueue.async { [weak self] in
            guard let self else { return }
            if !targetEnabled {
                let topology = Self.currentTopology()
                let drawable = Self.drawableDisplayIDs(online: topology.online,
                                                       active: topology.active)
                guard BrightnessSupport.canDisableDisplay(drawableDisplayIDs: drawable,
                                                           target: display.id) else {
                    self.finishDisplayToggle(id: display.id, enabled: targetEnabled,
                                             failure: .lastActive)
                    return
                }
                // A software-dimmed screen should return with its clean gamma
                // before the saved dim level is reapplied by the rebuild. The
                // number may already belong to another monitor (see `GammaTable`).
                if let baseline = self.gammaBaselines[display.id], !baseline.needsVerification,
                   baseline.fingerprint == Self.displayFingerprint(display.id) {
                    CGSetDisplayTransferByTable(display.id, baseline.count, baseline.red,
                                                baseline.green, baseline.blue)
                }
            }

            // The gamma curve above is work-queue state; the reconfiguration
            // itself belongs to the main thread (see `configureDisplay`).
            DispatchQueue.main.async { [weak self] in
                self?.commitDisplayToggle(display, enabled: targetEnabled)
            }
        }
    }

    /// Second half of `toggleDisplay`, on the main thread: the display
    /// reconfiguration and the bookkeeping that follows it.
    private func commitDisplayToggle(_ display: BrightnessDisplay, enabled: Bool) {
        if !enabled {
            // Another monitor can disconnect after the worker's check but
            // before this main-thread transaction. Never turn off the last
            // drawable display using that earlier snapshot.
            let topology = Self.currentTopology()
            let drawable = Self.drawableDisplayIDs(online: topology.online, active: topology.active)
            guard BrightnessSupport.canDisableDisplay(drawableDisplayIDs: drawable, target: display.id) else {
                finishDisplayToggle(id: display.id, enabled: enabled, failure: .lastActive)
                return
            }
        }
        // The built-in's number never passes to another monitor, so it keeps
        // no identity that could later retire its row.
        let fingerprint = display.isBuiltIn ? nil : Self.restorationDisplayFingerprint(display.id)
        let unmanaged = enabled && !display.isBuiltIn
            && !stateLock.withLock { managedDisabledIDs.contains(display.id) }
        let requested = unmanaged ? display.restorationFingerprint : nil
        if !enabled { Self.rememberDisplaySwitchedOff(display.id, fingerprint: fingerprint) }
        var retryable = false
        let result = Self.configureDisplay(display.id, enabled: enabled) {
            guard enabled else { return .success }
            guard unmanaged else { return discardReplacedDisplay(display.id) ? .changedDisplay : .success }
            // The tap belongs to the row, never to an identity first read
            // after the work queue drained. Only a retry needs a unique serial.
            let online = Self.currentTopology().online
            guard online.contains(display.id) else { return .changedDisplay }
            if let requested {
                retryable = canRestoreDisplay(display.id, matching: requested, online: online)
                guard Self.displayFingerprint(display.id) == requested else { return .changedDisplay }
            } else if Self.restorationDisplayFingerprint(display.id) != nil {
                return .changedDisplay
            }
            return .success
        }
        guard result == .success else {
            if !enabled { Self.forgetDisplaySwitchedOff(display.id) }
            if enabled {
                // A refused enable supersedes our saved off choice (#4425).
                // For a monitor we never disabled, only a direct tap may
                // target a connection without a unique identity.
                if result != .changedDisplay && (!unmanaged || retryable) {
                    deferredRestoration.keep(display.id, externalFingerprint: requested)
                    deferredRestoration.record(display.id, result: result)
                } else {
                    deferredRestoration.record(display.id, result: .changedDisplay)
                    if result == .changedDisplay { refresh(force: true) }
                }
                syncLidObserver()
            }
            finishDisplayToggle(id: display.id, enabled: enabled,
                                failure: result == .closedLid ? .closedLid : .failed)
            return
        }

        stateLock.lock()
        if let fingerprint { knownDisplayFingerprints[display.id] = fingerprint }
        pendingLevels.removeValue(forKey: display.id)
        if enabled {
            managedDisabledIDs.remove(display.id)
            managedDisabledDisplays.removeValue(forKey: display.id)
            knownActiveTopology.insert(display.id)
        } else {
            managedDisabledIDs.insert(display.id)
            var disabled = display
            disabled.method = nil
            disabled.isActive = false
            disabled.restorationFingerprint = fingerprint
            managedDisabledDisplays[display.id] = disabled
            knownActiveTopology.remove(display.id)
        }
        stateLock.unlock()
        // The stored list is written with the lock released, like every other
        // place that touches it. A `UserDefaults` write posts
        // `didChangeNotification`, and the observers registered with
        // `queue: .main` make that post wait for the main thread; held under
        // `stateLock` it waits on a main thread that is itself waiting for the
        // same lock inside `canToggleDisplay`, called from a SwiftUI body
        // (issue #647). Running here on the main thread is what keeps that from
        // happening today, and the thread this runs on is not something the
        // lock should have to depend on.
        deferredRestoration.record(display.id, result: .success)
        syncLidObserver()
        if enabled && !unmanaged { Self.forgetDisplaySwitchedOff(display.id) }
        finishDisplayToggle(id: display.id, enabled: enabled, failure: nil)
    }

    private func finishDisplayToggle(id: CGDirectDisplayID, enabled: Bool,
                                     failure: DisplayControlFailure?) {
        let finish = { [weak self] in
            guard let self else { return }
            self.pendingDisplayIDs.remove(id)
            self.displayControlFailure = failure
            if failure == nil, let index = self.displays.firstIndex(where: { $0.id == id }) {
                self.displays[index].isActive = enabled
                if !enabled { self.displays[index].method = nil }
                // Ownership changed even if macOS briefly reports the same
                // topology. Invalidate probes started before this transaction.
                self.refresh(force: true)
            }
        }
        // Publish a main-thread transaction before queued lid recovery can
        // succeed, otherwise its old failure could overwrite that success.
        if Thread.isMainThread { finish() } else { DispatchQueue.main.async(execute: finish) }
    }

    /// The active list can include virtual devices with no picture a person
    /// can use. Those must not hide a stranded physical display.
    private static func drawableDisplayIDs(online: Set<CGDirectDisplayID>,
                                           active: Set<CGDirectDisplayID>) -> Set<CGDirectDisplayID> {
        let virtual = Set(online.filter {
            displayInfoDictionary($0)?["kCGDisplayIsVirtualDevice"] as? Bool ?? false
        })
        return BrightnessSupport.drawableDisplayIDs(
            onlineDisplayIDs: online, activeDisplayIDs: active, virtualDisplayIDs: virtual)
    }

    /// Switches one display on or off inside a display reconfiguration
    /// transaction. **Main thread only.** CoreGraphics runs a
    /// reconfiguration's callbacks inline on whichever thread drives the
    /// transaction, and in this process those callbacks are AppKit's: they
    /// rebuild `NSScreen` and post the screen-parameters notification, which
    /// is main-thread work. Driven from the work queue they run off the main
    /// thread while the main thread is itself inside CoreGraphics asking for
    /// the display list, and neither side can finish, so the app freezes with
    /// nothing left that can end it (issue #747). A caller on the wrong
    /// thread is refused and logged rather than allowed to hang.
    private static func configureDisplay(
        _ id: CGDirectDisplayID, enabled: Bool,
        validate: () -> BrightnessSupport.DisplayConfigurationResult = { .success }
    ) -> BrightnessSupport.DisplayConfigurationResult {
        guard Thread.isMainThread else {
            log.error("refused to reconfigure display \(id) off the main thread")
            return .failed
        }
        guard let configure = DisplayConfigurationBridge.configureEnabled else { return .failed }
        guard BrightnessSupport.canConfigureDisplay(
            enabled: enabled, isBuiltIn: CGDisplayIsBuiltin(id) != 0,
            lidClosed: enabled ? lidClosed() : nil) else { return .closedLid }
        // The lid read can itself outlast a connection change. Validate the
        // target here, including the immediate recheck after subscribing.
        let validation = validate()
        guard validation == .success else { return validation }
        // Each refusal names its step and code: the panel can only say that
        // the display did not change, and the step is what tells a display
        // number macOS no longer knows from a transaction it would not finish.
        var reference: CGDisplayConfigRef?
        let began = CGBeginDisplayConfiguration(&reference)
        guard began == .success, let configuration = reference else {
            log.error("display \(id) enabled=\(enabled): transaction did not begin (\(began.rawValue))")
            return .failed
        }
        let configured = configure(configuration, id, enabled)
        guard configured == 0 else {
            CGCancelDisplayConfiguration(configuration)
            log.error("display \(id) enabled=\(enabled): change refused (\(configured))")
            return .failed
        }
        let completed = CGCompleteDisplayConfiguration(configuration, .forAppOnly)
        guard completed == .success else {
            log.error("display \(id) enabled=\(enabled): transaction did not complete (\(completed.rawValue))")
            return .failed
        }
        return .success
    }

    static func lidClosed() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString,
                                              kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    /// These requests outlive the brightness feature, but never the app.
    private func restoreDisplay(_ id: CGDirectDisplayID) -> BrightnessSupport.DisplayConfigurationResult {
        let result = Self.configureDisplay(id, enabled: true) {
            guard let request = deferredRestoration.externalRequest(for: id) else {
                // Only a known replacement vetoes recovery of a display we
                // switched off. It can report no identity while disabled.
                return discardReplacedDisplay(id) ? .changedDisplay : .success
            }
            let online = Self.currentTopology().online
            guard case .waiting(let fingerprint) = request,
                  canRestoreDisplay(id, matching: fingerprint, online: online) else { return .changedDisplay }
            guard online.contains(id), let current = Self.restorationDisplayFingerprint(id),
                  !BrightnessSupport.DeferredDisplayRestoration.missingSerial(current, for: fingerprint)
            else { return .failed }
            return current == fingerprint ? .success : .changedDisplay
        }
        deferredRestoration.record(id, result: result)
        syncLidObserver()
        if result == .success { displayControlFailure = nil }
        return result
    }

    private func canRestoreDisplay(_ id: CGDirectDisplayID, matching requested: String,
                                   online: Set<CGDirectDisplayID>) -> Bool {
        // Check both the live connections and conflicts seen by discovery.
        guard !online.contains(where: {
            $0 != id && Self.restorationDisplayFingerprint($0) == requested
        }) else { return false }
        return stateLock.withLock {
            backlights.canReconnect(requested)
                && !BrightnessSupport.DeferredDisplayRestoration.conflicts(
                    id, with: requested, in: knownDisplayFingerprints)
        }
    }

    private func syncLidObserver() {
        // Failed recovery outlives the feature, like closed-lid recovery.
        // Keep wake observation only while either has work left to do.
        if running || !deferredRestoration.ids.isEmpty {
            installWakeObservers()
        } else {
            removeWakeObservers()
        }
        if deferredRestoration.ids.isEmpty {
            if lidNotification != 0 { IOObjectRelease(lidNotification) }
            lidNotification = 0
            if let lidNotificationPort { IONotificationPortDestroy(lidNotificationPort) }
            lidNotificationPort = nil
            return
        }
        guard lidNotificationPort == nil else { return }
        let root = IOServiceGetMatchingService(kIOMainPortDefault,
                                               IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let result = IOServiceAddInterestNotification(
            port, root, kIOGeneralInterest, { context, _, _, _ in
                guard let context else { return }
                let service = Unmanaged<BrightnessService>.fromOpaque(context).takeUnretainedValue()
                // Root-domain general interest includes clamshell changes. Read
                // the current property outside the callback before configuring.
                DispatchQueue.main.async { [weak service] in service?.restoreDeferredDisplays() }
            }, Unmanaged.passUnretained(self).toOpaque(), &lidNotification)
        guard result == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            Self.log.error("could not observe deferred display restoration: \(result)")
            return
        }
        lidNotificationPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        // Subscribe before rechecking: the lid may have opened since denial.
        DispatchQueue.main.async { [weak self] in self?.restoreDeferredDisplays() }
    }

    private func restoreDeferredDisplays(retryFailures: Bool = false) {
        guard !displayPowerIsSuspended else { return }
        for id in deferredRestoration.candidates(lidClosed: Self.lidClosed(),
                                                 retryFailures: retryFailures) {
            let unmanaged = deferredRestoration.externalRequest(for: id) != nil
            guard restoreDisplay(id) == .success else { continue }
            if !unmanaged {
                stateLock.lock()
                managedDisabledIDs.remove(id)
                managedDisabledDisplays.removeValue(forKey: id)
                stateLock.unlock()
                Self.forgetDisplaySwitchedOff(id)
            }
            refresh(force: true)
        }
    }

    private static func activeDisplayIDs() -> Set<CGDirectDisplayID> {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return Set(ids.prefix(Int(count)))
    }

    /// Active counts the displays mirroring an active one, which the active
    /// list leaves out (see `BrightnessSupport.participatingDisplayIDs`).
    private static func topology(online: Set<CGDirectDisplayID>) -> BrightnessSupport.DisplayTopology {
        let mirrorSources = Dictionary(uniqueKeysWithValues: online.compactMap { id in
            let source = CGDisplayMirrorsDisplay(id)
            return source == kCGNullDirectDisplay ? nil : (id, source)
        })
        return BrightnessSupport.DisplayTopology(
            online: online,
            active: BrightnessSupport.participatingDisplayIDs(
                activeDisplayIDs: activeDisplayIDs(), mirrorSources: mirrorSources),
            mirrorSources: mirrorSources)
    }

    private static func currentTopology() -> BrightnessSupport.DisplayTopology {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return topology(online: Set(ids.prefix(Int(count))))
    }

    /// Callers hold the state lock. Discovery is an observation, not a
    /// completed enable: a disabled display can appear active briefly while
    /// macOS rebuilds its connections. An enable or a different physical
    /// monitor retires its saved row.
    private func recordDiscoveredTopology(online: Set<CGDirectDisplayID>,
                                          active: Set<CGDirectDisplayID>,
                                          mirrorSources: [CGDirectDisplayID: CGDirectDisplayID],
                                          fingerprints: [CGDirectDisplayID: String] = [:]) {
        knownTopology = online
        knownActiveTopology = active
        knownMirrorSources = mirrorSources
        knownDisplayFingerprints = knownDisplayFingerprints.filter {
            online.contains($0.key) || managedDisabledIDs.contains($0.key)
        }
        knownDisplayFingerprints.merge(fingerprints) { _, discovered in discovered }
        deferredRestoration.observe(fingerprints)
        let replaced = fingerprints.keys.filter { id in
            guard let original = managedDisabledDisplays[id]?.restorationFingerprint else { return false }
            return original != fingerprints[id]
        }
        if !replaced.isEmpty {
            // Preferences and restoration observers belong to main and must
            // never be changed while this caller holds the state lock.
            DispatchQueue.main.async { [weak self] in
                for id in replaced { _ = self?.discardReplacedDisplay(id) }
            }
        }
    }

    /// Main thread only, before any recovery transaction. Recheck the current
    /// owner so queued discovery cannot discard a newer explicit disable.
    private func discardReplacedDisplay(_ id: CGDirectDisplayID) -> Bool {
        let fingerprint = Self.restorationDisplayFingerprint(id)
        stateLock.lock()
        if let fingerprint { knownDisplayFingerprints[id] = fingerprint }
        guard let original = managedDisabledDisplays[id]?.restorationFingerprint,
              let current = knownDisplayFingerprints[id], original != current else {
            stateLock.unlock()
            return false
        }
        managedDisabledIDs.remove(id)
        managedDisabledDisplays.removeValue(forKey: id)
        stateLock.unlock()
        deferredRestoration.record(id, result: .success)
        Self.forgetDisplaySwitchedOff(id)
        syncLidObserver()
        displays.removeAll { $0.id == id && $0.restorationFingerprint == original }
        return true
    }

    /// AppKit gives termination hooks only a brief synchronous window. Put
    /// every dimmed picture back first, queued behind any operation already in
    /// flight: leaving one behind is the difference between quitting the app
    /// and a screen that stays dark with nothing left running to explain it.
    /// The reconfigurations then run here, on the main thread AppKit calls
    /// this from, which is where they have to run anyway (see
    /// `configureDisplay`).
    func restoreDisplaysBeforeTermination() {
        endingSpeakerReads = true
        stateLock.withLock { speakerReads.removeAll() }
        workQueue.sync { restoreAllGamma() }
        restoreManagedDisplays()
    }

    /// Switches every display this process disabled back on. Main thread only,
    /// like every other reconfiguration here.
    private func restoreManagedDisplays() {
        stateLock.lock()
        let ids = managedDisabledIDs
        stateLock.unlock()
        for id in ids {
            deferredRestoration.keep(id)
            guard restoreDisplay(id) == .success else { continue }
            stateLock.lock()
            managedDisabledIDs.remove(id)
            managedDisabledDisplays.removeValue(forKey: id)
            stateLock.unlock()
            Self.forgetDisplaySwitchedOff(id)
        }
    }

    /// Restores only curves this app dimmed, skipping any display number that
    /// now belongs to a different monitor. Runs on the work queue.
    private func restoreAllGamma() {
        for id in dimmedDisplays {
            guard let baseline = gammaBaselines[id], !baseline.needsVerification,
                  Self.displayFingerprint(id) == baseline.fingerprint else { continue }
            CGSetDisplayTransferByTable(id, baseline.count, baseline.red,
                                        baseline.green, baseline.blue)
            Self.log.log("restored gamma baseline for display \(id)")
        }
        gammaBaselines = [:]
        dimmedDisplays = []
    }

    // MARK: - Displays switched off by this app

    /// A display switched off here disappears from the system entirely, and
    /// the row offering to switch it back on lived only in memory. If the app
    /// went away without putting it back, whether by a crash or by being
    /// forced to quit, the only way left was to unplug the screen. The
    /// intention is written down instead, and honoured on the next start.
    private static func rememberDisplaySwitchedOff(_ id: CGDirectDisplayID, fingerprint: String?) {
        let defaults = UserDefaults.standard
        var fingerprints = defaults.dictionary(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
            as? [String: String] ?? [:]
        fingerprints[String(id)] = fingerprint
        // Save identity first, before the display transaction can make it
        // unavailable. A crash before writing the id cannot disable a display.
        if fingerprints.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
        } else {
            defaults.set(fingerprints, forKey: DefaultsKey.displaysSwitchedOffFingerprints)
        }
        var stored = defaults.array(forKey: DefaultsKey.displaysSwitchedOff) as? [Int] ?? []
        if !stored.contains(Int(id)) { stored.append(Int(id)) }
        defaults.set(stored, forKey: DefaultsKey.displaysSwitchedOff)
    }

    private static func forgetDisplaySwitchedOff(_ id: CGDirectDisplayID) {
        let defaults = UserDefaults.standard
        let stored = defaults.array(forKey: DefaultsKey.displaysSwitchedOff) as? [Int] ?? []
        let remaining = stored.filter { $0 != Int(id) }
        if remaining.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.displaysSwitchedOff)
            defaults.removeObject(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
        } else {
            defaults.set(remaining, forKey: DefaultsKey.displaysSwitchedOff)
            var fingerprints = defaults.dictionary(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
                as? [String: String] ?? [:]
            fingerprints.removeValue(forKey: String(id))
            if fingerprints.isEmpty {
                defaults.removeObject(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
            } else {
                defaults.set(fingerprints, forKey: DefaultsKey.displaysSwitchedOffFingerprints)
            }
        }
    }

    /// Launch creates the service for recovery only when the saved list contains
    /// a valid display ID, even if display controls are no longer installed.
    static var hasDisplaysToRestore: Bool {
        BrightnessSupport.hasDisplaysToRestore(
            stored: UserDefaults.standard.array(forKey: DefaultsKey.displaysSwitchedOff) as? [Int])
    }

    /// Recovers displays a previous run left off, using the identity saved
    /// before the connection disappeared. Called at startup on main, before
    /// display work. A display that cannot be switched back on yet keeps its
    /// power-on control and is tried again when the screens wake.
    func restoreDisplaysLeftOff() {
        let stored = UserDefaults.standard.array(forKey: DefaultsKey.displaysSwitchedOff) as? [Int] ?? []
        guard BrightnessSupport.hasDisplaysToRestore(stored: stored) else { return }
        guard DisplayConfigurationBridge.configureEnabled != nil else { return }
        let fingerprints = UserDefaults.standard.dictionary(forKey: DefaultsKey.displaysSwitchedOffFingerprints)
            as? [String: String] ?? [:]
        for id in stored {
            guard let displayID = BrightnessSupport.restorableDisplayID(id) else { continue }
            let currentFingerprint = Self.restorationDisplayFingerprint(displayID)
            let display = BrightnessDisplay(
                id: displayID,
                name: Self.displayName(displayID, info: Self.displayInfoDictionary(displayID),
                                       screenNames: [:]),
                isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                method: nil, isActive: false, brightness: 1, readable: false,
                restorationFingerprint: fingerprints[String(displayID)])
            stateLock.lock()
            if let currentFingerprint {
                knownDisplayFingerprints[displayID] = currentFingerprint
            }
            managedDisabledIDs.insert(displayID)
            if managedDisabledDisplays[displayID] == nil {
                managedDisabledDisplays[displayID] = display
            }
            stateLock.unlock()
            deferredRestoration.keep(displayID)
            guard restoreDisplay(displayID) == .success else { continue }
            stateLock.lock()
            managedDisabledIDs.remove(displayID)
            managedDisabledDisplays.removeValue(forKey: displayID)
            stateLock.unlock()
            Self.forgetDisplaySwitchedOff(displayID)
        }
    }

    // MARK: - Brightness keys (follow the pointer)

    private func syncKeyTap() {
        guard !tapsAreSuspended() else { return }
        let defaults = UserDefaults.standard
        let wantsKeyRouting = defaults.bool(forKey: DefaultsKey.brightnessKeysEnabled)
        // An island away in full screen, or set to stay hidden until hover
        // without showing activity, shows no notices while closed, so its
        // keys keep the system's own feedback. The plain key tap runs on its
        // own thread and keeps this sample; the island asks for a new one
        // when full screen hides it.
        let wantsBrightnessOSD = BrightnessSupport.overlayReplacesNative(
            overlayEnabled: defaults.bool(forKey: DefaultsKey.brightnessOSDEnabled),
            islandRoutes: NotchSupport.routes(.brightness),
            islandShowsNotices: NotchService.shared.acceptsSystemFeedback
                && !NotchSupport.hidesNoticesUntilHover(in: defaults)) && brightnessOSDSupported
        let wantsKeyboardLight = NotchSupport.routes(.keyboardLight) && keyboardLightBridge != nil
        if !wantsKeyboardLight || !SessionActivity.shared.isActive {
            keyboardNoticeWork?.cancel(); keyboardNoticeWork = nil
        }
        let keyStep = self.keyStep
        let wantsFinerSteps = keyStep != .standard
        let wanted = SessionActivitySupport.tapShouldRun(
            featureWanted: (running && (wantsKeyRouting || wantsBrightnessOSD || wantsFinerSteps))
                || wantsKeyboardLight,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive)
        if wanted { installKeyTap() } else { removeKeyTap() }
        // Other keyboards send brightness as plain key presses. Their
        // keystroke tap is only earned when this app answers a brightness key
        // instead of the system: the pointer decides the target, an overlay
        // or the island stands in for the system's own, or a finer step.
        if wanted, running, BrightnessSupport.answersPlainBrightnessKeys(followsPointer: wantsKeyRouting,
                                                                          overlayReplacesNative: wantsBrightnessOSD,
                                                                          finerSteps: wantsFinerSteps) {
            let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
                .dictionary(forKey: "AppleSymbolicHotKeys")
            let adjusts = BrightnessSupport.functionKeysAdjustBrightness(symbolicHotKeys: hotKeys)
            let overlayReplaces = wantsBrightnessOSD
            let systemTarget = systemKeyTarget?.id
            keyThreadLock.withLock {
                functionKeysAdjustBrightness = adjusts
                overlayReplacesNativeOSD = overlayReplaces
                functionKeysFollowPointer = wantsKeyRouting
                functionKeySystemTarget = systemTarget
                functionKeyStep = keyStep
            }
            installFunctionKeyTap()
        } else {
            removeFunctionKeyTap()
        }
    }

    /// The display the system's own brightness keys move: the built-in panel,
    /// or in clamshell mode a display on the same system pipeline.
    private var systemKeyTarget: BrightnessDisplay? {
        displays.first(where: { $0.isBuiltIn && $0.isActive && $0.method == .system })
            ?? displays.first(where: { $0.isActive && $0.method == .system })
    }

    private func installKeyTap() {
        guard !tapsAreSuspended(), keyTap == nil else { return }
        let systemDefined = CGEventType(rawValue: CleaningSystemKeyEvent.systemDefinedEventTypeRawValue)!
        let callback: MainHandledTap.Callback = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let service = Unmanaged<BrightnessService>.fromOpaque(userInfo).takeUnretainedValue()
            return service.handleKeyEvent(type: type, event: event)
        }
        guard let tap = MainHandledTap.create(tap: .cgSessionEventTap,
                                              place: .headInsertEventTap,
                                              options: .defaultTap,
                                              eventsOfInterest: CGEventMask(1 << systemDefined.rawValue),
                                              callback: callback,
                                              userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        keyTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        keyTapSource = source
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeKeyTap() {
        guard let tap = keyTap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        MainHandledTap.retire(tap, source: keyTapSource)
        keyTapSource = nil
        keyTap = nil
        keyOwnership = BrightnessSupport.BrightnessKeyOwnership()
        swallowedMediaKeys.removeAll()
    }

    // MARK: - Brightness keys on other keyboards

    /// Stops only the media-key and ordinary-function-key event taps before a
    /// permission reset. This intentionally leaves display routes, observers,
    /// OSD state, disabled displays and gamma curves untouched. The guard
    /// keeps session/rebuild callbacks from bringing either tap back while
    /// the reset is in progress. MUST run on the main thread.
    func suspendInputTaps() {
        keyThreadLock.withLock { inputTapsSuspended = true }
        removeKeyTap()
        removeFunctionKeyTap()
    }

    /// Ends the reset-only guard after TCC work has completed (or an
    /// uninstall aborts before TCC is touched), then lets the normal
    /// preference and permission checks decide whether to reinstall the taps.
    /// MUST run on the main thread.
    func resumeInputTaps() {
        keyThreadLock.withLock { inputTapsSuspended = false }
        syncKeyTap()
    }

    private func installFunctionKeyTap() {
        let thread = keyThreadLock.withLock { () -> Thread? in
            guard !inputTapsSuspended else { return nil }
            if functionKeyThread != nil {
                if shouldStopFunctionKeyThread { pendingFunctionKeyRestart = true }
                return nil
            }
            shouldStopFunctionKeyThread = false
            pendingFunctionKeyRestart = false
            let thread = Thread { [weak self] in self?.runFunctionKeyTap() }
            thread.name = "Vorssaint Brightness Keys"
            thread.qualityOfService = .userInteractive
            functionKeyThread = thread
            return thread
        }
        thread?.start()
    }

    private func removeFunctionKeyTap() {
        let snapshot = keyThreadLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopFunctionKeyThread = true
            pendingFunctionKeyRestart = false
            swallowedKeyCodes.removeAll()
            return (functionKeyRunLoop, functionKeyTap, functionKeyThread != nil)
        }
        if let tap = snapshot.tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            keyThreadLock.withLock {
                shouldStopFunctionKeyThread = false
                functionKeyThread = nil
            }
        }
    }

    private func runFunctionKeyTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            keyThreadLock.withLock { functionKeyRunLoop = runLoop }
            let stopBeforeCreating = keyThreadLock.withLock { shouldStopFunctionKeyThread }
            guard !stopBeforeCreating else {
                if clearFunctionKeyThread() { installFunctionKeyTap() }
                return
            }
            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.keyUp.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<BrightnessService>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                    return service.routeFunctionKey(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearFunctionKeyThread()
                return
            }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            keyThreadLock.withLock { functionKeyTap = tap }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            if keyThreadLock.withLock({ shouldStopFunctionKeyThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                CFRunLoopRun()
            }
            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            if clearFunctionKeyThread() { installFunctionKeyTap() }
        }
    }

    private func clearFunctionKeyThread() -> Bool {
        keyThreadLock.withLock {
            let restart = pendingFunctionKeyRestart
            functionKeyTap = nil
            functionKeyRunLoop = nil
            functionKeyThread = nil
            shouldStopFunctionKeyThread = false
            pendingFunctionKeyRestart = false
            swallowedKeyCodes.removeAll()
            return restart
        }
    }

    /// Runs on the tap thread. The window server holds every keystroke in the
    /// session until this returns, so anything that is not one of the four
    /// brightness codes leaves immediately, and nothing here reads state that
    /// belongs to the main thread: the target display comes from the display
    /// server and the route from behind the state lock.
    private func routeFunctionKey(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let shouldSync = keyThreadLock.withLock { () -> Bool in
                guard SessionActivity.shared.isActive, AXIsProcessTrusted(),
                      !shouldStopFunctionKeyThread, let tap = functionKeyTap else {
                    return true
                }
                guard !inputTapsSuspended else { return false }
                // Keep the lock through the enable so a main-thread suspend
                // cannot disable the tap and then lose a race to re-enable it.
                CGEvent.tapEnable(tap: tap, enable: true)
                return false
            }
            if shouldSync {
                DispatchQueue.main.async { [weak self] in self?.syncKeyTap() }
            }
            return Unmanaged.passUnretained(event)
        }
        guard !tapsAreSuspended() else {
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown || type == .keyUp else {
            return Unmanaged.passUnretained(event)
        }
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        guard BrightnessSupport.isBrightnessKeyCode(keyCode) else {
            return Unmanaged.passUnretained(event)
        }
        // A release is consumed only when its press was, so the system never
        // receives half a key.
        guard type == .keyDown else {
            let consumed = keyThreadLock.withLock { swallowedKeyCodes.remove(keyCode) != nil }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }

        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let consumed = keyThreadLock.withLock {
            if !isRepeat { swallowedKeyCodes.remove(keyCode) }
            return swallowedKeyCodes.contains(keyCode)
        }
        // Never take over a native held key after the pointer, routes or
        // island visibility changes. Its release still belongs to macOS.
        if isRepeat, !consumed { return Unmanaged.passUnretained(event) }
        let (adjusts, keyStep) = keyThreadLock.withLock { (functionKeysAdjustBrightness, functionKeyStep) }
        let modifiers = event.flags.intersection([.maskCommand, .maskControl,
                                                  .maskAlternate, .maskShift])
        guard let press = BrightnessSupport.brightnessFunctionKeyEvent(
            keyCode: keyCode,
            isKeyDown: true,
            isRepeat: isRepeat,
            hasModifiers: !modifiers.isEmpty,
            functionKeysAdjustBrightness: adjusts)
        else { return consumed ? nil : Unmanaged.passUnretained(event) }
        // A press the system performs itself still takes a finer step, as
        // the system's own quarter steps. Modified presses never got here.
        func leaveToSystem() -> Unmanaged<CGEvent>? {
            guard let count = keyStep.systemQuarterSteps else {
                return consumed ? nil : Unmanaged.passUnretained(event)
            }
            keyThreadLock.withLock { _ = swallowedKeyCodes.insert(keyCode) }
            let increase = press.delta > 0
            DispatchQueue.main.async { Self.postSystemQuarterSteps(increase: increase, count: count) }
            return nil
        }

        let (followsPointer, systemTarget, overlayReplacesNative) = keyThreadLock.withLock {
            (functionKeysFollowPointer, functionKeySystemTarget, overlayReplacesNativeOSD)
        }
        var pointerDisplay: CGDirectDisplayID = 0
        var matched: UInt32 = 0
        let underPointer = followsPointer
            && CGGetDisplaysWithPoint(event.location, 1, &pointerDisplay, &matched) == .success && matched > 0
        guard let displayID = BrightnessSupport.plainKeyTarget(followsPointer: followsPointer,
                                                               pointerDisplay: underPointer ? pointerDisplay : nil,
                                                               systemTarget: systemTarget)
        else { return leaveToSystem() }

        stateLock.lock()
        let route = routes[displayID]
        stateLock.unlock()
        guard let route, followsPointer || route.method == .system else { return leaveToSystem() }
        if route.method == .system {
            // Same rule the media keys follow, so both kinds of keyboard
            // behave alike: the built-in panel keeps the system's own handling
            // and its animation unless the app's own overlay replaces it, and
            // every other system-routed display has to be stepped here,
            // because the system only ever moves its native target.
            guard BrightnessSupport.stepsSystemRoutedDisplay(
                followsPointer: followsPointer,
                displayIsBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                overlayReplacesNative: overlayReplacesNative
            ), BrightnessBridge.setBrightness != nil else {
                return leaveToSystem()
            }
        }
        keyThreadLock.withLock { _ = swallowedKeyCodes.insert(keyCode) }
        DispatchQueue.main.async { [weak self] in
            self?.applyKeyStep(press, to: displayID, method: route.method)
        }
        return nil
    }

    /// The actual step, always on the main thread, shared by both key paths.
    private func applyKeyStep(_ press: BrightnessSupport.BrightnessKeyEvent,
                              to displayID: CGDirectDisplayID,
                              method: BrightnessDisplay.Method) {
        // The island shows the step on its own; the overlay needs its option.
        let showOSD = UserDefaults.standard.bool(forKey: DefaultsKey.brightnessOSDEnabled)
        step(displayID, method: method, delta: keyStep.limited(press.delta), showOSD: showOSD)
    }

    /// One brightness key press sent on as the system's own Option-Shift
    /// quarter steps: the system moves its display and shows its usual
    /// feedback, only in finer steps. Main thread only.
    private static func postSystemQuarterSteps(increase: Bool, count: Int) {
        for event in BrightnessSupport.systemQuarterStepEvents(increase: increase, count: count) {
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// Moves a display one step from where it actually is.
    ///
    /// A step is only as good as the value it starts from, and a remembered
    /// one goes out of date on its own: the monitor has buttons of its own,
    /// and its level is read once when the routes are built, which can be a
    /// moment when the panel answers badly. Starting from a stale value and
    /// writing the result is what threw a monitor sitting at 80% down to one
    /// step above nothing (issue #370). So a step that follows a pause asks
    /// the monitor where it is first, exactly as the system-routed path
    /// already did; steps in a burst keep using the running value, so holding
    /// a key stays smooth and does not put a read between every press.
    private func step(_ displayID: CGDirectDisplayID,
                      method: BrightnessDisplay.Method,
                      delta: Double,
                      showOSD: Bool) {
        focusKeyDisplay(displayID)
        let display = displays.first(where: { $0.id == displayID })
        let cached = display?.brightness
        if method == .system {
            guard let current = currentSystemBrightness(for: displayID, fallback: cached) else { return }
            commitStep(from: current, delta: delta, to: displayID, method: method, showOSD: showOSD)
            return
        }
        stateLock.lock()
        let known = levelKnownAt[displayID]
        let generation = rebuildGeneration
        let route = routes[displayID]
        stateLock.unlock()
        // A route can change before its new slider scale reaches the main
        // thread. Wait for that publication instead of stepping the old scale.
        guard route?.method == method, display?.method == method,
              route?.fingerprint == Self.displayFingerprint(displayID) else { return }
        if let published = display?.brightnessTarget, route?.target != published { return }
        // The preference changes before the queued rebuild replaces DDC.
        // Keys in that gap must not start another hardware-scale step.
        if route?.method == .ddc, let pathKey = route?.ddcPathKey,
           forcedSoftwarePaths().contains(pathKey) { return }
        let fresh = BrightnessSupport.trustsRememberedLevel(lastKnownAt: known, now: Date(),
                                                            window: Self.levelTrustWindow)
        // Gamma dimming is this app's own doing, so the remembered value is
        // the truth by construction and there is nothing to ask.
        guard method == .ddc, let route, route.ddcReadable, !fresh,
              (!route.extendedDimming || (cached ?? 1) >= BrightnessSupport.extendedDimmingRange),
              let service = route.service else {
            guard let current = cached else { return }
            commitStep(from: current, delta: delta, to: displayID, method: method, showOSD: showOSD)
            return
        }
        // A press that lands while the monitor is being read joins the step
        // that read is about to commit. Starting a second read instead would
        // begin from the same value the first press has not written yet, and
        // two taps would move the monitor a single step.
        if var pending = ddcPendingSteps[displayID], pending.target == route.target {
            pending.delta += delta
            ddcPendingSteps[displayID] = pending
            return
        }
        let request = UUID()
        ddcPendingSteps[displayID] = (request, route.target, 0)
        // Reading a monitor takes long enough to be felt, so it happens off
        // the main thread and the step follows the answer.
        workQueue.async { [weak self] in
            guard let self else { return }
            let probe = self.ddcProbe(BrightnessSupport.luminanceCode, for: displayID, service: service,
                                      chip: route.chipAddress) {
                self.stateLock.withLock { self.routes[displayID]?.target == route.target }
                    && Self.displayFingerprint(displayID) == route.fingerprint
            }
            // A queued extended write needs the actual device value before
            // it decides whether it can skip a duplicate command.
            self.stateLock.withLock {
                guard self.routes[displayID]?.target == route.target,
                      self.routes[displayID]?.ddcPathKey == route.ddcPathKey,
                      Self.displayFingerprint(displayID) == route.fingerprint else { return }
                if case let .replied(value, _) = probe {
                    self.routes[displayID]?.lastDDCValue = value
                } else {
                    self.routes[displayID]?.lastDDCValue = nil
                }
            }
            DispatchQueue.main.async {
                // A dimming choice cancels the old read even before the
                // rebuild runs. Its late reply must not consume a newer read.
                guard self.ddcPendingSteps[displayID]?.request == request,
                      let pending = self.ddcPendingSteps.removeValue(forKey: displayID) else { return }
                let queued = pending.delta
                var current = cached
                self.stateLock.lock()
                let superseded = self.levelKnownAt[displayID] != known
                let routeChanged = self.routes[displayID]?.target != route.target
                    || self.routes[displayID]?.method != route.method
                    || self.routes[displayID]?.ddcPathKey != route.ddcPathKey
                    || self.routes[displayID]?.extendedDimming != route.extendedDimming
                self.stateLock.unlock()
                guard !routeChanged, route.fingerprint == Self.displayFingerprint(displayID) else { return }
                // Only the owner of the outstanding key request may change
                // the connection's persisted read capability.
                if !superseded, generation == self.rebuildGeneration {
                    if case .replied = probe {
                        self.forgetWriteOnlyDDCPath(route.ddcPathKey)
                    } else {
                        if case .writeOnly = probe { self.rememberWriteOnlyDDCPath(route.ddcPathKey) }
                        self.stateLock.withLock {
                            if self.routes[displayID]?.target == route.target {
                                self.routes[displayID]?.ddcReadable = false
                            }
                        }
                    }
                }
                if superseded {
                    // A level set while the monitor was being read is newer than the read.
                    current = self.displays.first(where: { $0.id == displayID })?.brightness ?? cached
                } else if case let .replied(value, maximum) = probe {
                    let hardware = BrightnessSupport.normalized(
                        current: value, maximum: BrightnessSupport.sanitizedMaximum(maximum))
                    let level = route.extendedDimming
                        ? BrightnessSupport.extendedDimmingLevel(
                            hardware: hardware, remembered: nil, pictureDimmed: false)
                        : hardware
                    Self.log.log("display \(displayID) reads \(level) before stepping")
                    current = level
                    if let index = self.displays.firstIndex(where: { $0.id == displayID }) {
                        self.displays[index].brightness = level
                    }
                }
                guard let current else { return }
                self.commitStep(from: current, delta: delta + queued, to: displayID,
                                method: method, showOSD: showOSD)
            }
        }
    }

    private func commitStep(from current: Double,
                            delta: Double,
                            to displayID: CGDirectDisplayID,
                            method: BrightnessDisplay.Method,
                            showOSD: Bool) {
        let stepped = BrightnessSupport.steppedBrightness(current, delta: delta)
        Self.log.log("key step display \(displayID) route \(String(describing: method), privacy: .public) \(current) to \(stepped)")
        setBrightness(stepped, for: displayID, showOSD: showOSD, smooth: true)
    }

    /// Routes a handled brightness key press to the pointer display when that
    /// option is on, otherwise replacing only the system target's overlay.
    /// Both halves are swallowed so the system never performs the same step.
    /// With a finer step, a press left to the system becomes its own quarter
    /// steps instead.
    private func handleKeyEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard !tapsAreSuspended() else { return Unmanaged.passUnretained(event) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let keyTap {
                CGEvent.tapEnable(tap: keyTap, enable: true)
            } else {
                DispatchQueue.main.async { [weak self] in self?.syncKeyTap() }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == CleaningSystemKeyEvent.systemDefinedEventTypeRawValue,
              let nsEvent = NSEvent(cgEvent: event) else { return Unmanaged.passUnretained(event) }
        if BrightnessSupport.isKeyboardLightPress(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1) {
            let modifiers = nsEvent.modifierFlags
            if modifiers.intersection([.command, .control]).isEmpty,
               !modifiers.contains(.option) || modifiers.contains(.shift) {
                scheduleKeyboardLightNotice()
            }
            return Unmanaged.passUnretained(event)
        }
        // The quarter steps this app sends on below belong to the system.
        guard event.getIntegerValueField(.eventSourceUserData) != BrightnessSupport.systemQuarterStepMarker else {
            return Unmanaged.passUnretained(event)
        }
        guard running, let press = BrightnessSupport.brightnessKeyEvent(subtype: Int(nsEvent.subtype.rawValue),
                                                               data1: nsEvent.data1)
        else { return Unmanaged.passUnretained(event) }
        let owner = keyOwnership.owner(
            of: press,
            option: event.flags.contains(.maskAlternate),
            shift: event.flags.contains(.maskShift),
            commandOrControl: !event.flags.isDisjoint(with: [.maskCommand, .maskControl]))
        let increases = press.delta > 0
        guard press.isKeyDown else {
            return swallowedMediaKeys.remove(increases) != nil ? nil : Unmanaged.passUnretained(event)
        }
        if !press.isRepeat { swallowedMediaKeys.remove(increases) }
        let consumed = swallowedMediaKeys.contains(increases)
        if press.isRepeat, !consumed { return Unmanaged.passUnretained(event) }
        guard case .app(let ownedDelta) = owner
        else { return Unmanaged.passUnretained(event) }

        let defaults = UserDefaults.standard
        let followsPointer = defaults.bool(forKey: DefaultsKey.brightnessKeysEnabled)
        let showsOverlay = defaults.bool(forKey: DefaultsKey.brightnessOSDEnabled)
        let keyStep = self.keyStep
        let delta = keyStep.limited(ownedDelta)
        // A press left to the system still takes a finer step, as the
        // system's own quarter steps, and both of its halves are replaced.
        func leaveToSystem() -> Unmanaged<CGEvent>? {
            guard let count = BrightnessSupport.systemQuarterSteps(
                for: keyStep, command: event.flags.contains(.maskCommand),
                control: event.flags.contains(.maskControl),
                option: event.flags.contains(.maskAlternate))
            else { return consumed ? nil : Unmanaged.passUnretained(event) }
            swallowedMediaKeys.insert(increases)
            Self.postSystemQuarterSteps(increase: increases, count: count)
            return nil
        }
        // This tap runs on the main thread, so every press asks the island
        // whether it shows notices right now.
        let wantsBrightnessOSD = BrightnessSupport.overlayReplacesNative(
            overlayEnabled: showsOverlay, islandRoutes: NotchSupport.routes(.brightness),
            islandShowsNotices: NotchService.shared.showsSystemFeedback)
        let displayID: CGDirectDisplayID
        if followsPointer {
            let pointer = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: {
                NSMouseInRect(pointer, $0.frame, false)
            }), let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                           as? NSNumber)?.uint32Value else {
                return leaveToSystem()
            }
            displayID = id
        } else if wantsBrightnessOSD, let systemTarget = systemKeyTarget {
            // With pointer routing off, keep the native target. In clamshell
            // mode this can be a system-managed external display.
            displayID = systemTarget.id
        } else {
            return leaveToSystem()
        }

        stateLock.lock()
        let route = routes[displayID]
        stateLock.unlock()
        guard let route else { return leaveToSystem() }
        if route.method == .system {
            // The system's own key handling only ever steps its native
            // target, never the display under the pointer, so a pointer
            // routed press on a system-routed external display (Apple
            // pipeline monitors, or any display in clamshell mode) is
            // stepped here instead of passed through (issue #268).
            // The published list can lag a rebuild by a beat; resolve the
            // panel kind from the display server so a press never lands on
            // the wrong side of the built-in check.
            let isBuiltIn = displays.first(where: { $0.id == displayID })?.isBuiltIn
                ?? (CGDisplayIsBuiltin(displayID) != 0)
            guard BrightnessSupport.stepsSystemRoutedDisplay(
                followsPointer: followsPointer,
                displayIsBuiltIn: isBuiltIn,
                overlayReplacesNative: wantsBrightnessOSD && brightnessOSDSupported
            ), BrightnessBridge.setBrightness != nil else {
                // The built-in panel keeps the system's native brightness
                // handling and animation unless the overlay replaces it.
                return leaveToSystem()
            }
            swallowedMediaKeys.insert(increases)
            focusKeyDisplay(displayID)
            if let current = currentSystemBrightness(
                for: displayID,
                fallback: displays.first(where: { $0.id == displayID })?.brightness
            ) {
                let stepped = BrightnessSupport.steppedBrightness(current, delta: delta)
                Self.log.log("key step display \(displayID) route system \(current) to \(stepped)")
                setBrightness(stepped, for: displayID, showOSD: showsOverlay, smooth: true)
            }
            // Both halves are replaced so the system never draws a second OSD.
            return nil
        }
        guard followsPointer else {
            return leaveToSystem()
        }
        swallowedMediaKeys.insert(increases)
        step(displayID, method: route.method, delta: delta, showOSD: showsOverlay)
        return nil
    }

    private func currentSystemBrightness(for id: CGDirectDisplayID,
                                         fallback: Double?) -> Double? {
        stateLock.lock()
        let queued = pendingLevels[id]?.value
        let requested = systemWritesInFlight[id]
        stateLock.unlock()
        if let queued { return queued }
        if let requested { return requested }
        // Same reason as the rebuild: a sleeping panel answers a number it
        // cannot honour, so the last value known good is the better base.
        var live: Float = -1
        if CGDisplayIsAsleep(id) == 0, let read = BrightnessBridge.getBrightness,
           read(id, &live) == 0, live >= 0, live <= 1 {
            return Double(live)
        }
        return fallback
    }

    // MARK: - Screen changes

    private func observeScreenUnlock(in center: NotificationCenter) -> NSObjectProtocol {
        center.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"),
                           object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let hasDisabledPanel = self.stateLock.withLock {
                self.managedDisabledDisplays.values.contains(where: \.isBuiltIn)
            }
            // Unlock can leave the display list unchanged. Retry the saved
            // choice through the same checks as a screen change.
            if hasDisabledPanel { self.screensChanged() }
        }
    }

    /// EDR ramps fire this notification in storms with no topology change
    /// (over a hundred times in two seconds, measured). Use one fixed settle
    /// window from the first event: resetting it for every notification made
    /// a newly connected display wait behind the whole storm.
    private func screensChanged() {
        guard running, !displayPowerIsSuspended, rebuildDebounce == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.rebuildDebounce = nil
            guard self.running, !self.displayPowerIsSuspended else { return }
            // Discovery may already have cached an active monitor before
            // this notification settles. Enforce the choice independently
            // of whether the cached topology still looks different.
            let reapplied = self.reapplyManagedDisplayDisables()
            let topology = Self.currentTopology()
            self.stateLock.lock()
            let changed = topology.online != self.knownTopology
                || topology.active != self.knownActiveTopology
                || topology.mirrorSources != self.knownMirrorSources
                || topology.online.contains { id in
                    guard let previous = self.backlights.online[id] else { return false }
                    return previous != Self.displayFingerprint(id)
                }
            self.stateLock.unlock()
            if changed || reapplied {
                Self.log.log("topology changed to \(topology.online.sorted().map(String.init).joined(separator: ","), privacy: .public); rebuilding")
                let drawable = Self.drawableDisplayIDs(online: topology.online,
                                                       active: topology.active)
                // Closing the lid is allowed to leave no drawable displays.
                // It is not a request to bring an intentionally disabled
                // external monitor back onto this Mac's input.
                if Self.lidClosed() == true
                    || !self.restoreManagedDisplayIfHeadless(drawableDisplayIDs: drawable) {
                    self.refresh()
                }
            }
        }
        rebuildDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// A user can intentionally turn off the built-in panel while an external
    /// display remains. If that last active display is then unplugged, there
    /// is no UI left to reverse the choice, so restore one display that this
    /// process disabled and leave every unrelated display configuration alone.
    private func restoreManagedDisplayIfHeadless(drawableDisplayIDs: Set<CGDirectDisplayID>) -> Bool {
        guard running, !displayPowerIsSuspended, Self.lidClosed() != true else { return false }
        stateLock.lock()
        let candidates = BrightnessSupport.headlessRecoveryCandidates(
            drawableDisplayIDs: drawableDisplayIDs,
            managedDisabledIDs: managedDisabledIDs,
            builtInDisabledIDs: Set(managedDisabledDisplays.values
                .filter(\.isBuiltIn).map(\.id)))
        stateLock.unlock()
        guard !candidates.isEmpty else { return false }

        pendingDisplayIDs.formUnion(candidates)
        // Already on the main thread, which is where the reconfiguration has
        // to run (see `configureDisplay`); the hop only lets the pending state
        // reach the panel before the transaction blocks it.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.running, !self.displayPowerIsSuspended, Self.lidClosed() != true else {
                self.pendingDisplayIDs.subtract(candidates)
                return
            }
            let topology = Self.currentTopology()
            guard Self.drawableDisplayIDs(online: topology.online, active: topology.active).isEmpty else {
                self.pendingDisplayIDs.subtract(candidates)
                self.refresh(force: true)
                return
            }
            self.stateLock.lock()
            let stillDisabled = candidates.filter { self.managedDisabledIDs.contains($0) }
            self.stateLock.unlock()
            defer { self.pendingDisplayIDs.subtract(candidates) }
            guard !stillDisabled.isEmpty else { return }
            self.performHeadlessDisplayRestoration(candidates: stillDisabled)
        }
        return true
    }

    /// Main-thread transactions after the automatic recovery policy has
    /// checked the current power state and topology. Explicit restoration
    /// still shares the closed-lid/deferred bookkeeping with this path.
    private func performHeadlessDisplayRestoration(candidates: [CGDirectDisplayID]) {
        defer { pendingDisplayIDs.subtract(candidates) }
        var restored: CGDirectDisplayID?
        var failure: DisplayControlFailure = .closedLid
        for id in candidates {
            stateLock.lock()
            let stillDisabled = managedDisabledIDs.contains(id)
            stateLock.unlock()
            guard stillDisabled else { continue }
            let result = Self.configureDisplay(id, enabled: true) {
                discardReplacedDisplay(id) ? .changedDisplay : .success
            }
            if result == .changedDisplay {
                failure = .failed
                continue
            }
            deferredRestoration.recordHeadless(id, result: result)
            syncLidObserver()
            if result == .success { displayControlFailure = nil }
            if result == .success {
                restored = id
                break
            }
            if result == .failed { failure = .failed }
        }
        if let restored {
            deferredRestoration.cancelHeadless()
            syncLidObserver()
            stateLock.lock()
            managedDisabledIDs.remove(restored)
            managedDisabledDisplays.removeValue(forKey: restored)
            stateLock.unlock()
            Self.forgetDisplaySwitchedOff(restored)
            Self.log.log("restored display \(restored) after the active display set became empty")
        } else {
            Self.log.error("could not restore a display after the active display set became empty")
        }
        displayControlFailure = restored == nil ? failure : nil
        refresh(force: true)
    }

    // MARK: - Waking up

    /// Sleep takes the connection to every external monitor down with it, and
    /// the channel this app speaks to each one through is a new one once the
    /// connection returns. The channels held from before the sleep then lead
    /// nowhere: the sliders and the brightness keys go through the motions
    /// and the monitor never hears any of it, until opening the panel looks
    /// everything up again. Nothing else can catch this, because the list of
    /// displays is exactly the same on both sides of the sleep and the check
    /// above has nothing to compare. Waking is the signal (issue #366).
    private func installWakeObservers() {
        guard wakeObservers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        wakeObservers = [NSWorkspace.didWakeNotification,
                         NSWorkspace.screensDidWakeNotification].map { name in
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.displaysWokeUp()
            }
        }
        wakeObservers += [NSWorkspace.willSleepNotification,
                          NSWorkspace.screensDidSleepNotification].map { name in
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.displaysWillSleep()
            }
        }
    }

    private func removeWakeObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in wakeObservers { workspace.removeObserver(observer) }
        wakeObservers = []
        wakeRebuild?.cancel()
        wakeRebuild = nil
        displayPowerIsSuspended = false
    }

    private func displaysWillSleep() {
        displayPowerIsSuspended = true
        ddcPendingSteps = [:]
        suspendSpeakerRoutes()
        wakeRebuild?.cancel()
        wakeRebuild = nil
        rebuildDebounce?.cancel()
        rebuildDebounce = nil
        stateLock.lock()
        rebuildGeneration += 1
        rebuildingTopology = nil
        pendingLevels = [:]
        let panel = backlights.online.filter { CGDisplayIsBuiltin($0.key) != 0 }
        _ = backlights.discover(panel)
        stateLock.unlock()
    }

    /// One wake arrives as both notifications, and the screens usually wake a
    /// moment before the monitors have finished negotiating, so the two fold
    /// into a single pass that waits for the connections to settle.
    private func displaysWokeUp() {
        guard running || !deferredRestoration.ids.isEmpty else { return }
        displayPowerIsSuspended = true
        suspendSpeakerRoutes()
        rebuildDebounce?.cancel()
        rebuildDebounce = nil
        wakeRebuild?.cancel()
        ddcRetry?.cancel()
        ddcRetry = nil
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.running || !self.deferredRestoration.ids.isEmpty else { return }
            self.wakeRebuild = nil
            self.displayPowerIsSuspended = false
            self.restoreDeferredDisplays(retryFailures: true)
            guard self.running else { return }
            _ = self.reapplyManagedDisplayDisables()
            Self.log.log("woke from sleep; rebuilding display routes")
            self.forgetWriteOnlyRechecks()
            self.readSelectedAudioOutput()
            let topology = Self.currentTopology()
            let drawable = Self.drawableDisplayIDs(online: topology.online, active: topology.active)
            if self.restoreManagedDisplayIfHeadless(drawableDisplayIDs: drawable) { return }
            self.refresh(force: true)
        }
        wakeRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.wakeSettleDelay, execute: work)
    }

    /// A wake can bring a monitor back able to answer, so a path remembered as
    /// write-only is read once more on the scans that follow, with a fresh
    /// retry budget.
    private func forgetWriteOnlyRechecks() {
        systemRouteRechecks.resetDeadlines()
        workQueue.async { [weak self] in
            self?.recheckedWriteOnlyPaths = []
            self?.ddcRetryAttempts = [:]
            self?.serviceDiscoveryRetries = .init()
        }
    }

    private func scheduleDDCRetry(after delay: TimeInterval) {
        ddcRetry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh(force: true) }
        ddcRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// macOS may re-enable an app-only disabled display after sleep or a
    /// connection change. Keep the person's choice until an explicit enable
    /// or safety recovery retires it. Unknown identities are safe to enable
    /// during recovery, but must never be automatically switched off.
    private func reapplyManagedDisplayDisables() -> Bool {
        guard running, !displayPowerIsSuspended else { return false }
        var reapplied = false
        stateLock.lock()
        let disabled = managedDisabledDisplays
        stateLock.unlock()
        for (id, display) in disabled.sorted(by: { $0.key < $1.key }) {
            guard !deferredRestoration.ids.contains(id), !pendingDisplayIDs.contains(id) else { continue }
            if !display.isBuiltIn {
                guard let original = display.restorationFingerprint,
                      Self.restorationDisplayFingerprint(id) == original else { continue }
            }
            // Re-read before every transaction: the previous disable or a
            // cable removal may have changed which displays remain usable.
            let topology = Self.currentTopology()
            let drawable = Self.drawableDisplayIDs(online: topology.online, active: topology.active)
            guard BrightnessSupport.canDisableDisplay(drawableDisplayIDs: drawable, target: id) else { continue }
            if display.isBuiltIn {
                // An active HDMI display may still be coming back while the
                // lock screen is on the built-in panel. Leave that panel up
                // until the user has unlocked, even on late topology changes.
                guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
                      !KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: session) else { continue }
            }
            let result = Self.configureDisplay(id, enabled: false)
            guard result == .success else {
                Self.log.error("could not reapply disabled state for display \(id); keeping the saved choice")
                continue
            }
            stateLock.lock()
            knownActiveTopology.remove(id)
            pendingLevels.removeValue(forKey: id)
            stateLock.unlock()
            reapplied = true
            Self.log.log("reapplied disabled state for display \(id) after a connection change")
        }
        return reapplied
    }

    // MARK: - Rebuild (work queue)

    private func retryIncompleteScan(_ generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, generation == self.rebuildGeneration else { return }
            self.stateLock.withLock { self.rebuildingTopology = nil }
            let delays = BrightnessSupport.ddcRetryDelays
            guard delays.indices.contains(self.incompleteScans) else { return }
            self.scheduleDDCRetry(after: delays[self.incompleteScans])
            self.incompleteScans += 1
        }
    }

    private func rebuild(generation: Int, previousDisplays: [BrightnessDisplay],
                         screenNames: [CGDirectDisplayID: String]) {
        confirmedZeroUnmutes = confirmedZeroUnmutes.filter { Self.speakerEndpointIsConnected($0.value.entryID) }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else {
            retryIncompleteScan(generation)
            return
        }
        let onlineIDs = Array(ids.prefix(Int(count)))
        let identities = Dictionary(uniqueKeysWithValues: onlineIDs.map { ($0, Self.displayFingerprint($0)) })
        // Discovery can precede the DDC answers by seconds. Only commit this
        // snapshot and the values it observed if both are still current.
        var memory = stateLock.withLock { backlights }
        let continuing = memory.discover(identities).subtracting(
            gammaBaselines.filter { $0.value.needsVerification }.keys)
        var needsGammaRetry = false
        var readings: [UInt32: Double] = [:]
        var pathChanges: [UInt32: (path: String, writeOnly: Bool)] = [:]
        let fingerprints = Dictionary(uniqueKeysWithValues: onlineIDs.compactMap { id in
            Self.restorationDisplayFingerprint(id).map { (id, $0) }
        })

        let seenTopology = Set(onlineIDs)
        let topology = Self.topology(online: seenTopology)
        let activeTopology = topology.active
        var built: [BrightnessDisplay] = []
        var newRoutes: [CGDirectDisplayID: Route] = [:]
        var ddcCandidates: [(index: Int, identity: BrightnessSupport.DisplayIdentity)] = []
        let probesAudio = wantsMonitorVolume
        var externalDisplays: [(index: Int, identity: BrightnessSupport.DisplayIdentity)] = []
        var newAudioRoutes: [CGDirectDisplayID: AudioRoute] = [:]
        var externalNames: [(id: UInt32, name: String)] = []
        var virtualIDs = Set<CGDirectDisplayID>()
        var systemResponses: [CGDirectDisplayID: Bool] = [:]

        for id in onlineIDs {
            guard let fingerprint = identities[id] else { continue }
            let info = Self.displayInfoDictionary(id)
            // Read before the guard below, so the snapshot the panel decides
            // from covers every online display, exactly like the live reading
            // it replaces.
            if (info?["kCGDisplayIsVirtualDevice"] as? Bool ?? false) { virtualIDs.insert(id) }
            // A display mirroring another keeps its own row, unlike virtual
            // and AirPlay ones: the picture is shared, the backlight is not.
            // Skipping mirrors took a MacBook panel mirroring a monitor off
            // every Displays surface.
            if let info,
               (info["kCGDisplayIsVirtualDevice"] as? Bool ?? false)
                || (info["kCGDisplayIsAirPlay"] as? Bool ?? false) {
                continue
            }
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let name = Self.displayName(id, info: info, screenNames: screenNames)
            let externalIdentity = isBuiltIn ? nil : Self.displayIdentity(id, info: info)
            if let externalIdentity {
                externalDisplays.append((built.count, externalIdentity))
                if probesAudio { externalNames.append((id, name)) }
            }
            let isActive = activeTopology.contains(id)

            if !isActive {
                let level = memory.level(for: id, fingerprint: fingerprint) ?? 1.0
                built.append(BrightnessDisplay(id: id, name: name, isBuiltIn: isBuiltIn,
                                               method: nil, isActive: false,
                                               brightness: level, readable: false,
                                               restorationFingerprint: isBuiltIn ? nil : fingerprint))
                continue
            }

            // A panel that is asleep answers a reading it cannot honour, and
            // it has been measured answering zero for a display sitting at a
            // third of its range. Taking that as the truth is what leaves a
            // later key press stepping up from nothing (issue #370).
            let asleep = CGDisplayIsAsleep(id) != 0
            var level: Float = -1
            if let read = BrightnessBridge.getBrightness,
               read(id, &level) == 0, level >= 0, level <= 1 {
                // The system pipeline answers for this display (built-in
                // panel or an Apple external display). A reading taken while
                // the panel sleeps is kept out of the remembered level: it
                // has been measured answering zero for a display sitting at a
                // third of its range, and a later key press would step up
                // from that nothing (issue #370).
                let remembered = memory.level(for: id, fingerprint: fingerprint)
                let trusted = asleep ? (remembered ?? Double(level)) : Double(level)
                built.append(BrightnessDisplay(id: id, name: name, isBuiltIn: isBuiltIn,
                                               method: .system, isActive: true,
                                               brightness: trusted, readable: !asleep))
                newRoutes[id] = Route(fingerprint: fingerprint, method: .system, service: nil, maximum: 100,
                                      chipAddress: BrightnessSupport.chipAddress)
                if !isBuiltIn { systemResponses[id] = true }
                if !asleep { readings[id] = Double(level) }
                continue
            }
            guard let externalIdentity else { continue }
            systemResponses[id] = false
            ddcCandidates.append((built.count, externalIdentity))
            // Placeholder; the DDC pass below fills brightness and route.
            built.append(BrightnessDisplay(id: id, name: name, isBuiltIn: false,
                                           method: .ddc, isActive: true,
                                           brightness: 0.5, readable: false))
        }

        let drawableIDs = BrightnessSupport.drawableDisplayIDs(
            onlineDisplayIDs: seenTopology, activeDisplayIDs: activeTopology,
            virtualDisplayIDs: virtualIDs)

        stateLock.lock()
        let disabledSnapshots = managedDisabledDisplays
        let topologyChanged = seenTopology != knownTopology
            || activeTopology != knownActiveTopology
            || topology.mirrorSources != knownMirrorSources
            || identities != backlights.online
        let discoveryIsCurrent = generation == rebuildGeneration
        let canPublishDiscovery = discoveryIsCurrent && topologyChanged
        if discoveryIsCurrent {
            if topologyChanged {
                invalidateSpeakerRoutes()
                recheckedWriteOnlyPaths = []
                ddcRetryAttempts = [:]
                serviceDiscoveryRetries = .init()
            }
            // The power control only becomes safe when it sees the new active
            // set. Brightness routes remain untouched until probing finishes.
            recordDiscoveredTopology(online: seenTopology, active: activeTopology,
                                     mirrorSources: topology.mirrorSources,
                                     fingerprints: fingerprints)
        }
        stateLock.unlock()

        guard discoveryIsCurrent else { return }
        // Keep the original curve across sleep only if the screen still
        // carries our dim. A missing or shared serial alone proves nothing.
        for (id, baseline) in gammaBaselines where !continuing.contains(id) {
            // A dock may disappear for one scan without resetting gamma.
            guard let current = identities[id] else { continue }
            if current == baseline.fingerprint {
                if memory.canReconnect(current) { continue }
                if dimmedDisplays.contains(id), let factor = stateLock.withLock({ lastApplied[id] }) {
                    guard let live = readGammaTable(id) else {
                        // Withhold only this slider. Keep the display in the
                        // DDC assignment so its endpoint stays reserved.
                        gammaBaselines[id]?.needsVerification = true
                        newRoutes[id] = nil
                        ddcCandidates.removeAll { built[$0.index].id == id }
                        needsGammaRetry = true
                        continue
                    }
                    if live.matches(baseline, scaledBy: Float(factor)) {
                        gammaBaselines[id]?.needsVerification = false
                        continue
                    }
                }
            }
            gammaBaselines[id] = nil
            dimmedDisplays.remove(id)
            stateLock.withLock { lastApplied[id] = nil }
        }

        let offline = disabledSnapshots.filter { !seenTopology.contains($0.key) }
        built.append(contentsOf: offline.values)
        let nameKeys = BrightnessSupport.renameableDisplays(
            fingerprints, offline: offline.compactMapValues(\.restorationFingerprint))

        if canPublishDiscovery {
            let previousByID = Dictionary(uniqueKeysWithValues: previousDisplays.map { ($0.id, $0) })
            let discovered = built.map { display -> BrightnessDisplay in
                guard display.isActive, continuing.contains(display.id),
                      let previous = previousByID[display.id], previous.isActive else {
                    var pending = display
                    if pending.isActive { pending.method = nil }
                    return pending
                }
                return BrightnessDisplay(id: display.id, name: display.name,
                                         isBuiltIn: display.isBuiltIn,
                                         method: previous.method, isActive: true,
                                         brightness: previous.brightness,
                                         readable: previous.readable,
                                         canChooseDimming: previous.canChooseDimming,
                                         brightnessTarget: previous.brightnessTarget)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, generation == self.rebuildGeneration else { return }
                self.publishDisplayNames(discovered, keys: nameKeys)
                if self.drawableDisplays != drawableIDs { self.drawableDisplays = drawableIDs }
            }
        }

        // DDC pass: walk the IORegistry once, score services against the
        // remaining displays and read each matched monitor's brightness.
        // Whatever ends up without a live DDC channel falls back to gamma
        // dimming, so every real display keeps a working slider.
        let speakerCandidates = probesAudio ? externalDisplays : []
        let services = BrightnessBridge.ddcAvailable && (!ddcCandidates.isEmpty || !speakerCandidates.isEmpty)
            ? Self.externalServices() : []
        var softwareIndices = Set(ddcCandidates.map(\.index))
        var forcedSoftwareIDs = Set<CGDirectDisplayID>()
        var extendedDimmingIDs = Set<CGDirectDisplayID>()
        var softwarePathKeys: [CGDirectDisplayID: String] = [:]
        var retryDelay: TimeInterval?
        // Candidates the pass found no service for. Without a note here they
        // fall to software dimming silently, which hid why one launch never
        // probed a monitor that answered on every launch after it.
        var unserved = services.isEmpty ? ddcCandidates : []
        if !ddcCandidates.isEmpty, !services.isEmpty {
            let assignment = BrightnessSupport.brightnessServices(
                displays: externalDisplays, candidates: Set(ddcCandidates.map(\.index)),
                services: services.map(\.identity))
            for candidate in ddcCandidates {
                guard let ordinal = assignment[candidate.index],
                      let matched = services.first(where: { $0.identity.ordinal == ordinal }) else {
                    unserved.append(candidate)
                    continue
                }
                let id = built[candidate.index].id
                guard let fingerprint = identities[id], fingerprint == Self.displayFingerprint(id) else { continue }
                serviceDiscoveryRetries.found(id)
                let ioDisplayLocation = candidate.identity.ioDisplayLocation.flatMap {
                    $0.isEmpty ? nil : $0
                } ?? matched.identity.ioDisplayLocation
                let pathKey = BrightnessSupport.ddcPathKey(
                    displayFingerprint: fingerprint,
                    ioDisplayLocation: ioDisplayLocation)
                if let pathKey, forcedSoftwarePaths().contains(pathKey) {
                    // Chosen by hand: leave the display in `softwareIndices`
                    // so it takes the gamma route below, and do not spend a
                    // probe on a channel whose answer was already rejected.
                    forcedSoftwareIDs.insert(id)
                    softwarePathKeys[id] = pathKey
                    continue
                }
                let writeOnlyPaths = writeOnlyDDCPaths()
                let rememberedWriteOnly = !BrightnessSupport.shouldProbeLuminance(
                    pathKey: pathKey, writeOnlyPaths: writeOnlyPaths,
                    probesAudio: probesAudio, recheckedPaths: recheckedWriteOnlyPaths)
                let probe: DDCProbe
                if rememberedWriteOnly {
                    probe = .writeOnly
                    Self.log.log("ddc cached display \(id): writeOnly")
                } else {
                    if let pathKey, writeOnlyPaths.contains(pathKey) {
                        recheckedWriteOnlyPaths.insert(pathKey)
                    }
                    probe = ddcProbe(BrightnessSupport.luminanceCode, for: id, service: matched.service,
                                     chip: matched.chipAddress, classifyingChannel: true) {
                        self.stateLock.withLock { generation == self.rebuildGeneration }
                            && Self.displayFingerprint(id) == fingerprint
                    }
                    Self.log.log("ddc probe display \(id): \(String(describing: probe), privacy: .public)")
                }
                guard stateLock.withLock({ generation == rebuildGeneration }) else { return }
                guard fingerprint == Self.displayFingerprint(id) else { continue }
                let keepDim = continuing.contains(id) && stateLock.withLock {
                    BrightnessSupport.keepsSoftwareDimOnDiscovery(
                        previouslySoftware: routes[id]?.method == .software,
                        dimmed: dimmedDisplays.contains(id) && gammaBaselines[id]?.fingerprint == Self.displayFingerprint(id),
                        pending: pendingLevels[id]?.value)
                }
                if keepDim, probe != .dead {
                    // Keep the current picture and expose the existing switch
                    // back to hardware now that the transport is available.
                    forcedSoftwareIDs.insert(id)
                    softwarePathKeys[id] = pathKey
                    continue
                }
                if let pathKey { pathChanges[id] = (pathKey, probe == .writeOnly) }
                switch probe {
                case .replied(let current, let maximum):
                    if let pathKey {
                        ddcRepliedPaths.insert(pathKey)
                        ddcRetryAttempts[pathKey] = nil
                    }
                    let ceiling = BrightnessSupport.sanitizedMaximum(maximum)
                    let hardware = BrightnessSupport.normalized(current: current, maximum: ceiling)
                    readings[id] = hardware
                    let wantsExtendedDimming = pathKey.map {
                        extendedDimmingPaths().contains($0)
                    } ?? false
                    if wantsExtendedDimming { extendedDimmingIDs.insert(id) }
                    if wantsExtendedDimming { captureGammaBaselineIfNeeded(id) }
                    let extendsDimming = wantsExtendedDimming
                        && gammaBaselines[id]?.fingerprint == Self.displayFingerprint(id)
                    let remembered = stateLock.withLock {
                        lastApplied[id].map { $0 * BrightnessSupport.extendedDimmingRange }
                    }
                    var level = extendsDimming
                        ? BrightnessSupport.extendedDimmingLevel(
                            hardware: hardware, remembered: remembered,
                            pictureDimmed: dimmedDisplays.contains(id))
                        : hardware
                    if extendsDimming {
                        if !continuing.contains(id) {
                            level = BrightnessSupport.reconnectedDimLevel(level)
                        }
                        let picture = BrightnessSupport.extendedDimmingComponents(for: level).picture
                        if picture < 0.999 || dimmedDisplays.contains(id) {
                            _ = applySoftwareDim(id, value: picture)
                        }
                    }
                    built[candidate.index] = BrightnessDisplay(
                        id: id, name: built[candidate.index].name, isBuiltIn: false,
                        method: .ddc, isActive: true, brightness: level,
                        readable: true, canChooseDimming: pathKey != nil)
                    newRoutes[id] = Route(fingerprint: fingerprint, method: .ddc, service: matched.service,
                                          maximum: ceiling, ddcReadable: true,
                                          ddcPathKey: pathKey, extendedDimming: extendsDimming,
                                          lastDDCValue: current, chipAddress: matched.chipAddress)
                    softwareIndices.remove(candidate.index)
                case .writeOnly:
                    if let pathKey, extendedDimmingPaths().contains(pathKey) {
                        extendedDimmingIDs.insert(id)
                    }
                    if !rememberedWriteOnly, let pathKey {
                        let attempt = (ddcRetryAttempts[pathKey] ?? 0) + 1
                        if let delay = BrightnessSupport.ddcRetryDelay(
                            attempt: attempt, probesAudio: probesAudio,
                            repliedThisSession: ddcRepliedPaths.contains(pathKey)) {
                            ddcRetryAttempts[pathKey] = attempt
                            recheckedWriteOnlyPaths.remove(pathKey)
                            retryDelay = min(retryDelay ?? delay, delay)
                            Self.log.log("ddc retry display \(id) attempt \(attempt) in \(delay)s")
                        }
                    }
                    // Reads fail on some monitors whose writes still work:
                    // keep the slider, seeded from this session's last value.
                    let seed = memory.level(for: id, fingerprint: fingerprint) ?? 0.5
                    built[candidate.index] = BrightnessDisplay(
                        id: id, name: built[candidate.index].name, isBuiltIn: false,
                        method: .ddc, isActive: true, brightness: seed,
                        readable: false, canChooseDimming: pathKey != nil)
                    newRoutes[id] = Route(fingerprint: fingerprint, method: .ddc, service: matched.service,
                                          maximum: 100, ddcPathKey: pathKey,
                                          chipAddress: matched.chipAddress)
                    softwareIndices.remove(candidate.index)
                case .dead:
                    // The channel rejects every write (typically an HDMI
                    // conversion in the path): dim in the video pipeline
                    // instead, which works on any connection.
                    break
                }
            }
        }
        if BrightnessBridge.ddcAvailable, !unserved.isEmpty {
            let ordinals = services.map { String($0.identity.ordinal) }.joined(separator: ",")
            for candidate in unserved {
                let id = built[candidate.index].id
                let delay = serviceDiscoveryRetries.missing(id, now: ProcessInfo.processInfo.systemUptime)
                if let delay { retryDelay = min(retryDelay ?? delay, delay) }
                let retry = delay.map { "retry in \($0)s" } ?? "no retry left"
                Self.log.log("ddc no service for display \(id): \(services.count) external service(s) [\(ordinals, privacy: .public)], \(ddcCandidates.count) candidate(s); \(retry, privacy: .public)")
            }
        }

        // Software route for everything left over: capture the display's
        // clean gamma curve and put back a dim this app applied itself
        // (reconfigurations and wake reset gamma behind our back).
        // A display that drops off for a moment, which is what a hub
        // renegotiating or a cable settling looks like, comes back needing
        // the same untouched curve it had before. Forgetting it here is what
        // would force a fresh reading from a screen that is still dimmed, so
        // curves are kept across the gap and only trimmed once far more have
        // piled up than any desk has monitors.
        for index in softwareIndices.sorted() {
            let id = built[index].id
            guard let fingerprint = identities[id], fingerprint == Self.displayFingerprint(id) else { continue }
            let softwareLevel = stateLock.withLock { lastApplied[id] }
            var value = BrightnessSupport.softwareDimToRestore(
                remembered: softwareLevel, appliedByApp: dimmedDisplays.contains(id))
            captureGammaBaselineIfNeeded(id)
            guard gammaBaselines[id]?.fingerprint == fingerprint else { continue }
            // A display that was not here a moment ago may have been
            // replugged precisely to recover a black picture, so the saved
            // dim returns floored to a visible level (issue #301).
            if !continuing.contains(id) {
                let floored = BrightnessSupport.reconnectedDimLevel(value)
                if floored != value {
                    Self.log.log("display \(id) returned dimmed to \(value); raising to \(floored)")
                    value = floored
                }
            }
            built[index] = BrightnessDisplay(
                id: id, name: built[index].name, isBuiltIn: false,
                method: .software, isActive: true, brightness: value, readable: true,
                canChooseDimming: softwarePathKeys[id] != nil)
            newRoutes[id] = Route(fingerprint: fingerprint, method: .software, service: nil, maximum: 100,
                                  ddcPathKey: softwarePathKeys[id],
                                  chipAddress: BrightnessSupport.chipAddress)
            if value < 0.999 || dimmedDisplays.contains(id) {
                _ = applySoftwareDim(id, value: value)
            }
        }
        // Speaker and luminance controls are independent VCP codes. Use the
        // same registry snapshot and paced queue for every brightness route.
        let speakerScores = speakerCandidates.flatMap { candidate in
            services.map { service in
                (displayIndex: candidate.index, serviceOrdinal: service.identity.ordinal,
                 score: BrightnessSupport.matchScore(service: service.identity, display: candidate.identity,
                                                     requireIdentity: true))
            }
        }
        for candidate in speakerCandidates {
            let id = built[candidate.index].id
            guard built[candidate.index].isActive, CGDisplayIsAsleep(id) == 0,
                  let ordinal = BrightnessSupport.speakerService(for: candidate.index, scores: speakerScores),
                  let matched = services.first(where: { $0.identity.ordinal == ordinal }),
                  let fingerprint = fingerprints[id],
                  let path = BrightnessSupport.ddcPathKey(displayFingerprint: fingerprint,
                                                          ioDisplayLocation: matched.identity.ioDisplayLocation) else { continue }
            let speakerKey = "audio:" + path
            guard let probed = probeAudio(for: id, service: matched.service, chip: matched.chipAddress,
                                          path: path, registryEntryID: matched.registryEntryID) else {
                let attempt = (ddcRetryAttempts[speakerKey] ?? 0) + 1
                if let delay = BrightnessSupport.ddcRetryDelay(attempt: attempt, probesAudio: probesAudio,
                                                              repliedThisSession: ddcRepliedPaths.contains(speakerKey)) {
                    ddcRetryAttempts[speakerKey] = attempt
                    retryDelay = min(retryDelay ?? delay, delay)
                }
                continue
            }
            ddcRepliedPaths.insert(speakerKey)
            ddcRetryAttempts[speakerKey] = nil
            built[candidate.index].audio = probed.state
            newAudioRoutes[id] = AudioRoute(path: path, fingerprint: fingerprint, service: matched.service,
                                           registryEntryID: matched.registryEntryID, chipAddress: matched.chipAddress,
                                           hasNativeMute: probed.hasNativeMute,
                                           unmutesLeavingZero: probed.unmutesLeavingZero, muteVersion: probed.muteVersion)
        }

        if gammaBaselines.count > Self.rememberedGammaBaselines {
            gammaBaselines = gammaBaselines.filter { seenTopology.contains($0.key) }
            dimmedDisplays.formIntersection(gammaBaselines.keys)
            stateLock.withLock { lastApplied = lastApplied.filter { dimmedDisplays.contains($0.key) } }
        }
        guard Self.currentTopology() == topology,
              identities.allSatisfy({ Self.displayFingerprint($0.key) == $0.value }) else {
            retryIncompleteScan(generation)
            return
        }
        // A DDC or system route owns the picture again. A gamma curve left
        // from an earlier extended route would otherwise keep it dark.
        for id in Array(dimmedDisplays) where newRoutes[id]?.method != .software
            && newRoutes[id]?.extendedDimming != true && seenTopology.contains(id) {
            _ = applySoftwareDim(id, value: 1)
        }
        var resolved: [BrightnessDisplay] = []
        var supportsBrightnessOSD = false
        let stale: Bool
        stateLock.lock()
        stale = generation != rebuildGeneration
        if !stale {
            resolved = built.compactMap { display -> BrightnessDisplay? in
                if !display.isActive || newRoutes[display.id] != nil { return display }
                // Even without a brightness route, an active physical display is
                // useful in the generalized Displays surface when it can be
                // switched on or off.
                guard display.audio != nil || DisplayConfigurationBridge.configureEnabled != nil else { return nil }
                var display = display
                display.method = nil
                return display
            }
            for id in continuing {
                guard let previous = routes[id], let next = newRoutes[id],
                      previous.fingerprint == next.fingerprint, previous.method == next.method,
                      previous.ddcPathKey == next.ddcPathKey,
                      previous.extendedDimming == next.extendedDimming else { continue }
                newRoutes[id]?.target = previous.target
            }
            pendingLevels = pendingLevels.filter { newRoutes[$0.key]?.target == $0.value.target }
            levelKnownAt = levelKnownAt.filter { continuing.contains($0.key) }
            for (id, level) in readings {
                guard let route = newRoutes[id] else { continue }
                memory.record(level, for: id, fingerprint: route.fingerprint)
                levelKnownAt[id] = Date()
            }
            backlights = memory
            for index in resolved.indices {
                let id = resolved[index].id
                resolved[index].brightnessTarget = newRoutes[id]?.target
                resolved[index].brightness = BrightnessSupport.brightnessAfterRebuild(
                    probed: resolved[index].brightness,
                    pending: pendingLevels[id]?.value)
            }
            supportsBrightnessOSD = resolved.contains { display in
                guard display.isActive, newRoutes[display.id] != nil else { return false }
                switch display.method {
                case .system:
                    return BrightnessBridge.setBrightness != nil
                case .ddc, .software:
                    return true
                case nil:
                    return false
                }
            }
            routes = newRoutes
            audioRoutes = newAudioRoutes
            audioDisplayNames = externalNames
            let connectedPaths = Set(newAudioRoutes.values.map(\.path))
            speakerLevelRevisions = speakerLevelRevisions.filter { connectedPaths.contains($0.key) }
            pendingSpeakerUnmutes = pendingSpeakerUnmutes.filter { connectedPaths.contains($0.key) }
            scannedAudio = probesAudio
            audioScanQueued = nil
            recordDiscoveredTopology(online: seenTopology, active: activeTopology,
                                     mirrorSources: topology.mirrorSources,
                                     fingerprints: fingerprints)
            rebuildingTopology = nil
        }
        stateLock.unlock()
        guard !stale else { return }
        for display in resolved where display.isActive {
            let route = display.method.map { String(describing: $0) } ?? "none"
            Self.log.log("display \(display.id) route \(route, privacy: .public) level \(display.brightness)")
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.acceptRebuildForPublication(
                generation: generation, online: seenTopology, fingerprints: fingerprints,
                systemResponses: systemResponses, ddcRetryDelay: retryDelay) else { return }
            if needsGammaRetry { self.retryIncompleteScan(generation) }
            else { self.incompleteScans = 0 }
            for (id, change) in pathChanges where identities[id] == Self.displayFingerprint(id) {
                if change.writeOnly { self.rememberWriteOnlyDDCPath(change.path) }
                else { self.forgetWriteOnlyDDCPath(change.path) }
            }
            if !self.wantsMonitorVolume {
                for index in resolved.indices { resolved[index].audio = nil }
            }
            self.publishDisplayNames(resolved, keys: nameKeys)
            if self.softwareDimmingPreferred != forcedSoftwareIDs {
                self.softwareDimmingPreferred = forcedSoftwareIDs
            }
            if self.extendedDimmingPreferred != extendedDimmingIDs {
                self.extendedDimmingPreferred = extendedDimmingIDs
            }
            if self.drawableDisplays != drawableIDs { self.drawableDisplays = drawableIDs }
            if self.brightnessOSDSupported != supportsBrightnessOSD {
                self.brightnessOSDSupported = supportsBrightnessOSD
            }
            self.refreshKeyboardLight()
            AppVolumeMixer.shared.refreshMonitorOutput()
            self.syncKeyTap()
        }
    }

    /// Commit retry state with the same generation that publishes the routes, on main.
    private func acceptRebuildForPublication(generation: Int, online: Set<CGDirectDisplayID>,
                                             fingerprints: [CGDirectDisplayID: String],
                                             systemResponses: [CGDirectDisplayID: Bool],
                                             ddcRetryDelay: TimeInterval?,
                                             now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard running, generation == rebuildGeneration else { return false }
        let systemDelay = systemRouteRechecks.record(online: online, fingerprints: fingerprints,
                                                     responses: systemResponses, now: now)
        if let delay = [ddcRetryDelay, systemDelay].compactMap({ $0 }).min() {
            scheduleDDCRetry(after: delay)
        }
        return true
    }

    // MARK: - Writes (work queue)

    private func drainPendingLevels() {
        while true {
            stateLock.lock()
            guard let (id, pending) = pendingLevels.first else {
                drainScheduled = false
                stateLock.unlock()
                return
            }
            pendingLevels.removeValue(forKey: id)
            let value = pending.value
            let osdLevel = pending.showOSD ? value : nil
            let route = routes[id]
            let writeGeneration = rebuildGeneration
            guard let route, pending.target == route.target,
                  route.fingerprint == Self.displayFingerprint(id),
                  backlights.online[id] == route.fingerprint else {
                stateLock.unlock()
                continue
            }
            if route.method == .system { systemWritesInFlight[id] = value }
            stateLock.unlock()
            var writeSucceeded = false
            switch route.method {
            case .system:
                writeSucceeded = Self.writeSystemBrightness(value, to: id, smooth: pending.smooth)
            case .ddc:
                guard let service = route.service else { continue }
                if route.extendedDimming {
                    writeSucceeded = writeExtendedBrightness(value, to: id,
                                                             route: route, service: service)
                    break
                }
                let deviceValue = BrightnessSupport.deviceValue(for: value,
                                                                maximum: route.maximum)
                writeSucceeded = writeDDCLuminance(deviceValue, to: id, route: route, service: service)
            case .software:
                writeSucceeded = applySoftwareDim(id, value: value)
            }
            Self.log.log("wrote display \(id) route \(String(describing: route.method), privacy: .public) level \(value) ok \(writeSucceeded)")
            if route.method == .ddc, !writeSucceeded, !route.ddcReadable, let pathKey = route.ddcPathKey {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.running, writeGeneration == self.rebuildGeneration,
                          self.stateLock.withLock({ self.routes[id]?.target == pending.target }),
                          route.fingerprint == Self.displayFingerprint(id),
                          !self.forcedSoftwarePaths().contains(pathKey) else { return }
                    self.forgetWriteOnlyDDCPath(pathKey)
                    self.refresh(force: true)
                }
            }
            stateLock.withLock {
                if route.method == .system { systemWritesInFlight[id] = nil }
                if writeSucceeded, route.method != .software, routes[id]?.target == pending.target,
                   route.fingerprint == Self.displayFingerprint(id) {
                    let hardware = route.extendedDimming
                        ? BrightnessSupport.extendedDimmingComponents(for: value).hardware : value
                    backlights.record(hardware, for: id, fingerprint: route.fingerprint)
                }
            }
            if writeSucceeded, let osdLevel {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.running,
                          UserDefaults.standard.bool(forKey: DefaultsKey.brightnessOSDEnabled) else { return }
                    self.stateLock.lock()
                    let current = self.rebuildGeneration
                    let latestWrite = self.writeSequence
                    let target = self.routes[id]?.target
                    self.stateLock.unlock()
                    guard current == writeGeneration, target == pending.target,
                          latestWrite == pending.sequence,
                          route.fingerprint == Self.displayFingerprint(id) else { return }
                    BrightnessOSD.show(displayID: id, level: osdLevel)
                }
            }
        }
    }

    /// A key step reaches a system display the way the system's own keys do:
    /// the level moves at once and the backlight eases after it, instead of
    /// jumping (issue #2149). The easing call takes a change, measured from
    /// the level the system reports, which is already the end of any ramp
    /// still running. A display that is asleep, refuses the change or does
    /// not land on the level gets the level directly.
    private static func writeSystemBrightness(_ value: Double, to id: CGDirectDisplayID,
                                              smooth: Bool) -> Bool {
        var current: Float = -1
        if smooth, CGDisplayIsAsleep(id) == 0,
           let ease = BrightnessBridge.setBrightnessSmooth, let read = BrightnessBridge.getBrightness,
           read(id, &current) == 0,
           let change = BrightnessSupport.easedBrightnessChange(to: value, from: current),
           ease(id, change) == 0, read(id, &current) == 0,
           BrightnessSupport.easedBrightnessLanded(on: value, reported: current) {
            return true
        }
        return BrightnessBridge.setBrightness?(id, Float(value)) == 0
    }

    /// The monitor stays at its hardware minimum while the lower part of the
    /// slider scales its picture. Restoring the picture before a brighter DDC
    /// write keeps a failed gamma restore from leaving a black screen at high
    /// backlight power.
    private func writeExtendedBrightness(_ value: Double, to id: CGDirectDisplayID,
                                         route: Route, service: CFTypeRef) -> Bool {
        let components = BrightnessSupport.extendedDimmingComponents(for: value)
        if components.picture >= 0.999, dimmedDisplays.contains(id),
           !applySoftwareDim(id, value: 1) { return false }

        let deviceValue = BrightnessSupport.deviceValue(for: components.hardware,
                                                        maximum: route.maximum)
        if route.lastDDCValue != deviceValue {
            guard writeDDCLuminance(deviceValue, to: id, route: route, service: service) else { return false }
            stateLock.lock()
            if routes[id]?.ddcPathKey == route.ddcPathKey,
               routes[id]?.extendedDimming == true {
                routes[id]?.lastDDCValue = deviceValue
            }
            stateLock.unlock()
        }
        return components.picture >= 0.999 || applySoftwareDim(id, value: components.picture)
    }

    private func writeDDCLuminance(_ value: UInt16, to id: CGDirectDisplayID,
                                   route: Route, service: CFTypeRef) -> Bool {
        let packet = BrightnessSupport.writePacket(code: BrightnessSupport.luminanceCode, value: value)
        return ddcSend(to: id, service: service, chip: route.chipAddress, packet: packet) {
            // A dequeued write can still be waiting for the bus when the user
            // switches to software dimming. Recheck before every physical send.
            guard route.fingerprint == Self.displayFingerprint(id),
                  self.stateLock.withLock({ self.backlights.online[id] == route.fingerprint }) else { return false }
            guard let path = route.ddcPathKey else { return true }
            return !self.forcedSoftwarePaths().contains(path)
        }
    }

    // MARK: - Software dimming (work queue)

    /// Remembers the display's untouched curve, once. While a dim is applied
    /// the live table is a scaled copy of it, and after a reconnection there
    /// is no way to tell a scaled copy from the real thing.
    private func captureGammaBaselineIfNeeded(_ id: CGDirectDisplayID) {
        let fingerprint = Self.displayFingerprint(id)
        // A curve is only read while the screen is still showing its own. Once
        // a dim is applied the live curve is a scaled copy, and reading that
        // back would take the dim as the new normal and darken the screen
        // again on every reconnection until it is black. A display this app is
        // not dimming is read again, so a colour profile the user changes, or
        // a warm evening tint, becomes what everything else scales from.
        if gammaBaselines[id]?.fingerprint == fingerprint, dimmedDisplays.contains(id) { return }
        if let table = readGammaTable(id) { gammaBaselines[id] = table }
    }

    private func readGammaTable(_ id: CGDirectDisplayID) -> GammaTable? {
        let fingerprint = Self.displayFingerprint(id)
        let capacity = 256
        var red = [CGGammaValue](repeating: 0, count: capacity)
        var green = [CGGammaValue](repeating: 0, count: capacity)
        var blue = [CGGammaValue](repeating: 0, count: capacity)
        var sampleCount: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, UInt32(capacity), &red, &green, &blue,
                                          &sampleCount) == .success,
              sampleCount > 0, fingerprint == Self.displayFingerprint(id) else { return nil }
        let count = Int(min(sampleCount, UInt32(capacity)))
        return GammaTable(red: Array(red.prefix(count)), green: Array(green.prefix(count)),
                          blue: Array(blue.prefix(count)), count: UInt32(count), fingerprint: fingerprint)
    }

    @discardableResult
    private func applySoftwareDim(_ id: CGDirectDisplayID, value: Double) -> Bool {
        guard let baseline = gammaBaselines[id], !baseline.needsVerification,
              baseline.fingerprint == Self.displayFingerprint(id) else { return false }
        if value >= 0.999 {
            let restored = CGSetDisplayTransferByTable(id, baseline.count, baseline.red,
                                                       baseline.green, baseline.blue) == .success
            if restored {
                dimmedDisplays.remove(id)
                stateLock.withLock { lastApplied[id] = nil }
            }
            return restored
        }
        let factor = BrightnessSupport.softwareDimFactor(for: value)
        let red = BrightnessSupport.scaledGammaTable(baseline.red, factor: factor)
        let green = BrightnessSupport.scaledGammaTable(baseline.green, factor: factor)
        let blue = BrightnessSupport.scaledGammaTable(baseline.blue, factor: factor)
        let applied = CGSetDisplayTransferByTable(id, baseline.count, red, green, blue) == .success
        if applied {
            dimmedDisplays.insert(id)
            stateLock.withLock { lastApplied[id] = value }
        }
        return applied
    }

    // MARK: - DDC transactions (work queue)

    /// Holds the standard's 50ms gap between whole commands to one display.
    /// The pauses inside a command are not enough on their own: without this
    /// gap a slider drag chains commands at the write pause, and monitors
    /// exist that answer a stream that fast by dropping their signal until
    /// they are power cycled (issue #301).
    private func paceDDCCommand(for id: CGDirectDisplayID) {
        let now = DispatchTime.now().uptimeNanoseconds / 1_000
        let delay = BrightnessSupport.ddcCommandDelay(
            nowMicroseconds: now,
            lastCommandEndMicroseconds: ddcCommandEnds[id])
        if delay > 0 { usleep(delay) }
    }

    private func recordDDCCommandEnd(for id: CGDirectDisplayID) {
        ddcCommandEnds[id] = DispatchTime.now().uptimeNanoseconds / 1_000
    }

    private func ddcSend(to id: CGDirectDisplayID, service: CFTypeRef, chip: UInt32, packet: @autoclosure () -> [UInt8]?,
                         acceptPartialWrite: Bool = false, once: Bool = false,
                         whileCurrent: () -> Bool = { true }) -> Bool {
        guard let write = BrightnessBridge.writeI2C else { return false }
        paceDDCCommand(for: id)
        defer { recordDDCCommandEnd(for: id) }
        var success = false
        let retries = once ? 0 : BrightnessSupport.retryAttempts
        let cycles = once ? 1 : BrightnessSupport.writeCycles
        for attempt in 0...retries {
            for _ in 0..<cycles {
                usleep(BrightnessSupport.writePauseMicroseconds)
                guard whileCurrent(), var bytes = packet() else { return acceptPartialWrite && success }
                let accepted = write(service, chip,
                                     BrightnessSupport.dataAddress,
                                     &bytes, UInt32(bytes.count)) == KERN_SUCCESS
                success = accepted || success
            }
            if success { return true }
            if attempt < retries {
                usleep(BrightnessSupport.retryPauseMicroseconds)
            }
        }
        return success
    }

    private enum DDCProbe: Equatable {
        case replied(current: UInt16, maximum: UInt16)
        case writeOnly
        case dead
    }

    private func forcedSoftwarePaths() -> Set<String> {
        Set(UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessForcedSoftwarePaths
        ) ?? [])
    }

    private func extendedDimmingPaths() -> Set<String> {
        Set(UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessExtendedDimmingPaths
        ) ?? [])
    }

    /// Keeps the ordinary DDC route above the monitor's minimum and adds a
    /// software range below it only for this monitor on this connection.
    func setExtendedDimmingPreferred(_ preferred: Bool, for id: CGDirectDisplayID) {
        stateLock.lock()
        let pathKey = routes[id]?.ddcPathKey
        if pathKey != nil {
            pendingLevels.removeValue(forKey: id)
        }
        if pathKey != nil && !preferred {
            lastApplied[id] = nil
            levelKnownAt[id] = nil
        }
        stateLock.unlock()
        guard let pathKey else { return }
        ddcPendingSteps.removeValue(forKey: id)
        let defaults = UserDefaults.standard
        let stored = defaults.stringArray(forKey: DefaultsKey.brightnessExtendedDimmingPaths) ?? []
        let updated = BrightnessSupport.updatedRememberedPaths(
            stored, path: pathKey, remembered: preferred)
        if updated != stored {
            defaults.set(updated, forKey: DefaultsKey.brightnessExtendedDimmingPaths)
        }
        Self.log.log("display \(id) extended dimming preferred \(preferred)")
        guard !preferred else {
            refresh(force: true)
            return
        }
        workQueue.async { [weak self] in
            guard let self else { return }
            if self.dimmedDisplays.contains(id) {
                _ = self.applySoftwareDim(id, value: 1)
            }
            DispatchQueue.main.async { [weak self] in self?.refresh(force: true) }
        }
    }

    /// Moves one display between the DDC and the gamma route by hand. Clearing
    /// the cached write-only verdict matters as much as the preference itself:
    /// turning the choice back off has to let the channel be probed again
    /// rather than reuse the answer that pinned the display here.
    func setSoftwareDimmingPreferred(_ preferred: Bool, for id: CGDirectDisplayID) {
        stateLock.lock()
        let pathKey = routes[id]?.ddcPathKey
        if pathKey != nil {
            pendingLevels.removeValue(forKey: id)
        }
        stateLock.unlock()
        guard let pathKey else { return }
        ddcPendingSteps.removeValue(forKey: id)
        let defaults = UserDefaults.standard
        let stored = defaults.stringArray(forKey: DefaultsKey.brightnessForcedSoftwarePaths) ?? []
        let updated = BrightnessSupport.updatedRememberedPaths(
            stored, path: pathKey, remembered: preferred)
        if updated != stored {
            defaults.set(updated, forKey: DefaultsKey.brightnessForcedSoftwarePaths)
        }
        forgetWriteOnlyDDCPath(pathKey)
        Self.log.log("display \(id) software dimming preferred \(preferred)")
        guard !preferred else {
            refresh(force: true)
            return
        }
        // Handing the display back to DDC has to hand the picture back with
        // it. The scaled curve belongs to this app, and the level behind it
        // describes the gamma route, not the monitor: left in place they show
        // a dark screen the monitor's own controls cannot explain, and the
        // first write to the panel then dims what is already dimmed. The
        // curve goes back before the rebuild, so the probe reads a display
        // showing its own picture.
        stateLock.lock()
        lastApplied[id] = nil
        levelKnownAt[id] = nil
        stateLock.unlock()
        workQueue.async { [weak self] in
            guard let self else { return }
            _ = self.applySoftwareDim(id, value: 1)
            DispatchQueue.main.async { [weak self] in self?.refresh(force: true) }
        }
    }

    private func rememberedPaths(_ key: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    private func writeOnlyDDCPaths() -> Set<String> {
        rememberedPaths(DefaultsKey.brightnessDDCWriteOnlyPaths)
    }

    private func rememberPath(_ path: String?, key: String, remembered: Bool) {
        guard let path, !path.isEmpty else { return }
        let defaults = UserDefaults.standard
        let stored = defaults.stringArray(forKey: key) ?? []
        let updated = BrightnessSupport.updatedRememberedPaths(
            stored, path: path, remembered: remembered)
        if updated != stored {
            defaults.set(updated, forKey: key)
        }
    }

    private func rememberWriteOnlyDDCPath(_ path: String?) {
        rememberPath(path, key: DefaultsKey.brightnessDDCWriteOnlyPaths, remembered: true)
    }

    private func forgetWriteOnlyDDCPath(_ path: String?) {
        rememberPath(path, key: DefaultsKey.brightnessDDCWriteOnlyPaths, remembered: false)
    }

    /// Reads one VCP control while also judging the channel itself: the
    /// request write's own return value is the only reliable signal of a path
    /// that cannot carry DDC at all (HDMI conversions reject every write,
    /// while their reads "succeed" with cached EDID bytes).
    private func ddcProbe(_ code: UInt8,
                          for id: CGDirectDisplayID,
                          service: CFTypeRef,
                          chip: UInt32,
                          classifyingChannel: Bool = false,
                          attempts: Int = BrightnessSupport.ddcProbeAttempts(),
                          whileCurrent: () -> Bool = { true }) -> DDCProbe {
        guard let write = BrightnessBridge.writeI2C,
              let read = BrightnessBridge.readI2C else { return .dead }
        paceDDCCommand(for: id)
        defer { recordDDCCommandEnd(for: id) }
        var request = BrightnessSupport.readRequestPacket(code: code)
        var writeAccepted = false
        for attempt in 0..<attempts {
            let writeCycles = BrightnessSupport.ddcProbeWriteCycles(
                classifyingChannel: classifyingChannel,
                isFinalAttempt: attempt + 1 == attempts)
            var requestAccepted = false
            for _ in 0..<writeCycles {
                usleep(BrightnessSupport.writePauseMicroseconds)
                guard whileCurrent() else { return .dead }
                if write(service, chip,
                         BrightnessSupport.dataAddress,
                         &request, UInt32(request.count)) == KERN_SUCCESS {
                    requestAccepted = true
                    writeAccepted = true
                }
            }
            usleep(BrightnessSupport.readPauseMicroseconds)
            guard whileCurrent() else { return .dead }
            var reply = [UInt8](repeating: 0, count: BrightnessSupport.replyLength)
            if requestAccepted, read(service, chip, 0,
                    &reply, UInt32(reply.count)) == KERN_SUCCESS,
               let parsed = BrightnessSupport.parseReply(reply, code: code) {
                return .replied(current: parsed.current, maximum: parsed.maximum)
            }
            if attempt + 1 < attempts {
                usleep(BrightnessSupport.retryPauseMicroseconds)
            }
        }
        switch BrightnessSupport.channelOutcome(writeAccepted: writeAccepted, replyParsed: false) {
        case .writeOnly: return .writeOnly
        case .live, .dead: return .dead
        }
    }

    // MARK: - Monitor speakers

    /// Whether the speakers built into monitors are wanted at all. Read on the
    /// work queue during a scan, so it stays a plain defaults lookup.
    private var wantsMonitorVolume: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.displayVolumeEnabled)
    }

    /// Whether the volume keys may reach a monitor's speakers. The volume tap
    /// asks this to decide whether it listens at all.
    var wantsMonitorVolumeKeys: Bool {
        running && wantsMonitorVolume
            && UserDefaults.standard.bool(forKey: DefaultsKey.displayVolumeKeysEnabled)
    }

    var monitorVolumeKeySettings: MonitorVolumeKeySettings { MonitorVolumeKeySettings(in: .standard) }

    /// A row can outlive its window. Only a visible return or a pointer entry
    /// requests a sample. A drag in either surface takes precedence.
    func speakerRowEditing(_ row: SpeakerSliderFeedback, editing: Bool) {
        if editing {
            autoreleasepool { editingSpeakerRows.add(row) }
            stateLock.withLock { speakerReads.removeAll() }
        } else {
            editingSpeakerRows.remove(row)
        }
    }

    func hideSpeakerRow(_ row: SpeakerSliderFeedback, endingEdit: Bool = true) {
        if endingEdit { editingSpeakerRows.remove(row) }
        stateLock.withLock {
            for read in speakerReads.values { read.owners.remove(row) }
        }
    }

    func refreshSpeakerVolume(_ audio: BrightnessDisplay.Audio, row: SpeakerSliderFeedback) {
        // A weak-table lookup must not retain the last slider until the queue drains.
        func hasRows(_ rows: NSHashTable<SpeakerSliderFeedback>) -> Bool {
            autoreleasepool { rows.anyObject != nil }
        }
        let target = audio.target
        let id = target.displayID
        guard !endingSpeakerReads, target.deviceID == nil, audio.muted != true, !hasRows(editingSpeakerRows),
              audioOutputListener == nil || selectedAudioOutput != nil,
              !audioWriteInFlight, pendingAudio.isEmpty, !isDisplayPending(id),
              rebuildDebounce == nil, ddcPendingSteps.isEmpty,
              displays.contains(where: { $0.id == id && $0.audio == audio }),
              acceptsSpeakerTarget(target, requiresKeys: false) else { return }
        let selected = monitorSpeakerOutput()?.target.displayID == id ? selectedAudioOutput : nil
        if let selected, selected.uid?.isEmpty != false { return }
        let start = ProcessInfo.processInfo.systemUptime
        let ticket = UUID()
        guard let (route, generation, output, sequence) = stateLock.withLock({ () -> (AudioRoute, Int, Int, UInt64)? in
            if let pending = speakerReads[id] {
                // Adding the same object again also performs a weak lookup.
                autoreleasepool {
                    if pending.owners.anyObject != nil { pending.owners.add(row) }
                }
                return nil
            }
            guard rebuildingTopology == nil, !drainScheduled,
                  start - (lastSpeakerRead[id] ?? -.infinity) >= 1,
                  let route = audioRoutes[id], route.path == target.path, !route.unmutesLeavingZero,
                  (route.registryEntryID ?? 0) != 0 else { return nil }
            let owners = NSHashTable<SpeakerSliderFeedback>(options: [.weakMemory, .objectPointerPersonality])
            owners.add(row)
            speakerReads[id] = (ticket, owners)
            lastSpeakerRead[id] = start
            return (route, rebuildGeneration, audioOutputGeneration, writeSequence)
        }) else { return }
        func valid(finishing: Bool = false) -> Bool {
            stateLock.withLock {
                guard let pending = speakerReads[id], pending.ticket == ticket else { return false }
                if finishing { speakerReads[id] = nil }
                guard hasRows(pending.owners), rebuildGeneration == generation, audioOutputGeneration == output,
                      audioLifetime == target.connectionGeneration, writeSequence == sequence,
                      let live = audioRoutes[id], live.path == route.path, live.fingerprint == route.fingerprint,
                      live.service === route.service, live.registryEntryID == route.registryEntryID,
                      live.chipAddress == route.chipAddress else { return false }
                return true
            }
        }
        func finish(_ volume: Double?) {
            guard valid(finishing: true), let volume, acceptsSpeakerTarget(target, requiresKeys: false),
                  rebuildDebounce == nil, !isDisplayPending(id), ddcPendingSteps.isEmpty,
                  ProcessInfo.processInfo.systemUptime - start < 1,
                  let index = displays.firstIndex(where: { $0.id == id && $0.audio == audio }) else { return }
            displays[index].audio = .init(target: target, volume: volume, muted: audio.muted,
                                          canToggleMute: audio.canToggleMute)
        }
        workQueue.async {
            func current() -> Bool {
                valid() && self.wantsMonitorVolume
                    && ProcessInfo.processInfo.systemUptime - start < 1
                    && Self.speakerEndpointIsConnected(route.registryEntryID)
                    && Self.restorationDisplayFingerprint(id) == route.fingerprint
                    && CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0
            }
            func read(_ code: UInt8) -> BrightnessSupport.VCPReading? {
                guard current(), case let .replied(value, maximum) = self.ddcProbe(
                    code, for: id, service: route.service, chip: route.chipAddress,
                    attempts: 1, whileCurrent: current) else { return nil }
                return (value, maximum)
            }
            // Discard ambiguous zeroes and late replies. Discovery alone learns
            // capabilities or updates the silent-path and unmute records.
            func changedLevel() -> Double? {
                guard self.pendingSpeakerUnmutes[target.path] == nil,
                      let first = BrightnessSupport.SpeakerLevel(read(BrightnessSupport.audioVolumeCode)),
                      first.raw > 0, first.volume != audio.volume else { return nil }
                if route.hasNativeMute {
                    guard let mute = read(BrightnessSupport.audioMuteCode),
                          BrightnessSupport.muteReply(current: mute.current, maximum: mute.maximum,
                                                      mccsVersion: route.muteVersion) == false else { return nil }
                }
                guard BrightnessSupport.SpeakerLevel(read(BrightnessSupport.audioVolumeCode)) == first else { return nil }
                return first.volume
            }
            func sameOutput() -> Bool {
                guard let selected else { return true }
                guard let live = Self.defaultOutputDevice(), live.id == selected.id,
                      live.monitorName == selected.monitorName else { return false }
                return AppVolumeMixer.outputDeviceUID(for: live.id) == selected.uid
            }
            let volume = changedLevel()
            DispatchQueue.main.async {
                // The UI may have been busy since the read. Confirm the endpoint
                // after that wait, keeping HAL and IOKit off the main queue.
                guard let volume, valid() else { finish(nil); return }
                self.audioOutputQueue.async {
                    let confirmed = valid() && sameOutput() && current()
                    let checked = ProcessInfo.processInfo.systemUptime
                    DispatchQueue.main.async {
                        // A stalled UI can also be holding an unplug notification.
                        let delay = ProcessInfo.processInfo.systemUptime - checked
                        finish(confirmed && delay < 0.05 ? volume : nil)
                    }
                }
            }
        }
    }

    func requestSpeakers(_ change: BrightnessSupport.SpeakerChange,
                         target: BrightnessSupport.SpeakerTarget, requiresKeys: Bool = false,
                         sliderFeedback: SpeakerSliderFeedback.Request? = nil,
                         completion: @escaping (Bool) -> Void = { _ in }) {
        guard acceptsSpeakerTarget(target, requiresKeys: requiresKeys) else { completion(false); return }
        switch change {
        case .set(_, .some), .toggleMute:
            guard displays.first(where: { $0.id == target.displayID })?.audio?.canToggleMute == true else {
                completion(false)
                return
            }
        default: break
        }
        // A newer absolute setting also cancels the unmute of an older write
        // that is already waiting for its readback.
        let revision: UInt64? = stateLock.withLock {
            speakerReads.removeAll()
            if let sliderFeedback, let previous = speakerSliderIntents[target.path],
               sliderFeedback.previous === previous {
                sliderFeedback.writes = previous.writes
            }
            speakerSliderIntents[target.path] = sliderFeedback
            switch change {
            case .set(.some, nil):
                speakerLevelRevisions[target.path, default: 0] &+= 1
            case .step:
                break
            default:
                return nil
            }
            return speakerLevelRevisions[target.path, default: 0]
        }
        var next = change
        var superseded: PendingAudio?
        if let previous = pendingAudio.last, previous.target == target,
           previous.requiresKeys == requiresKeys, let combined = change.replacing(previous.change) {
            superseded = pendingAudio.removeLast()
            next = combined
        }
        pendingAudio.append(PendingAudio(target: target, change: next, requiresKeys: requiresKeys,
                                         levelRevision: revision, sliderFeedback: sliderFeedback, completion: completion))
        superseded?.completion(false)
        drainPendingAudio()
    }

    private func acceptsSpeakerTarget(_ target: BrightnessSupport.SpeakerTarget, requiresKeys: Bool) -> Bool {
        guard running, !displayPowerIsSuspended, wantsMonitorVolume,
              !requiresKeys || wantsMonitorVolumeKeys,
              stateLock.withLock({ audioLifetime == target.connectionGeneration }),
              displays.contains(where: { $0.id == target.displayID && $0.isActive && $0.audio?.target.path == target.path })
        else { return false }
        return target.deviceID == nil || monitorSpeakerOutput()?.target == target
    }

    /// A confirmed drag can still be held when the monitor disconnects or another control moves it.
    private func confirmSliderWrite(_ request: SpeakerSliderFeedback.Request, target: BrightnessSupport.SpeakerTarget,
                                    requiresKeys: Bool, confirmation: SpeakerSliderFeedback.Confirmation) {
        request.confirmed { [weak self] in
            guard let self, let output = request.output, PreciseVolumeRollerService.volumeFeedbackEnabled else { return }
            self.confirmOutputUID(output.uid, for: output.id, requiresDefault: false) { uid in
                let id = target.displayID
                guard let uid, request.isCurrent, self.acceptsSpeakerTarget(target, requiresKeys: requiresKeys),
                      let route = self.stateLock.withLock({
                          self.speakerSliderIntents[target.path] === request ? self.audioRoutes[id] : nil
                      }), route.path == target.path,
                      confirmation.endpoint.matches(route.sliderEndpoint, confirmedOwnWrite: confirmation.wrote),
                      Self.restorationDisplayFingerprint(id) == route.fingerprint,
                      CGDisplayIsActive(id) != 0, CGDisplayIsAsleep(id) == 0 else { return }
                if let entryID = route.sliderEndpoint.registryEntryID ?? confirmation.endpoint.registryEntryID,
                   !Self.speakerEndpointIsConnected(entryID) { return }
                PreciseVolumeRollerService.playVolumeFeedback(on: uid)
            }
        }
    }

    /// Called under stateLock. Only turning the controls off can leave an
    /// accepted unmute to verify. A physical invalidation or an explicit stop revokes it.
    private func invalidateSpeakerRoutes(disablingControls: Bool = false) {
        if disablingControls && audioRoutes.isEmpty { return }
        disabledSpeakerLifetime = disablingControls ? audioLifetime : nil
        audioLifetime &+= 1
        speakerReads.removeAll()
        lastSpeakerRead.removeAll()
        audioRoutes.removeAll()
        speakerSliderIntents.removeAll()
    }

    private func suspendSpeakerRoutes() {
        stateLock.withLock { invalidateSpeakerRoutes() }
        cancelPendingAudio()
        AppVolumeMixer.shared.refreshMonitorOutput()
    }

    private func cancelPendingAudio() {
        let cancelled = pendingAudio
        pendingAudio.removeAll()
        for change in cancelled { change.completion(false) }
    }

    private func drainPendingAudio() {
        guard !audioWriteInFlight, !pendingAudio.isEmpty else { return }
        let pending = pendingAudio.removeFirst()
        audioWriteInFlight = true
        workQueue.async {
            let result = self.writeSpeakers(pending)
            DispatchQueue.main.async {
                let current = self.isCurrentSpeakerChange(pending)
                    && self.acceptsSpeakerTarget(pending.target, requiresKeys: pending.requiresKeys)
                if current, let index = self.displays.firstIndex(where: { $0.id == pending.target.displayID }) {
                    if self.displays[index].audio != result?.audio { self.displays[index].audio = result?.audio }
                    if result == nil { self.refresh(force: true) }
                }
                if current, let confirmation = result?.sliderConfirmation, let feedback = pending.sliderFeedback {
                    self.confirmSliderWrite(feedback, target: pending.target, requiresKeys: pending.requiresKeys,
                                            confirmation: confirmation)
                }
                pending.completion(current && result?.accepted == true)
                self.audioWriteInFlight = false
                self.drainPendingAudio()
            }
        }
    }

    private func isCurrentSpeakerChange(_ pending: PendingAudio) -> Bool {
        let target = pending.target
        return stateLock.withLock {
            audioLifetime == target.connectionGeneration && audioRoutes[target.displayID]?.path == target.path
                && (target.deviceID == nil || target.outputGeneration == audioOutputGeneration)
                && (pending.levelRevision == nil || pending.levelRevision == speakerLevelRevisions[target.path, default: 0])
        }
    }

    /// Capture the physical service for the whole transaction. A route
    /// change while the paced read/write is waiting must not transfer it.
    private func writeSpeakers(_ pending: PendingAudio)
        -> (audio: BrightnessDisplay.Audio, accepted: Bool, sliderConfirmation: SpeakerSliderFeedback.Confirmation?)? {
        let target = pending.target
        let id = target.displayID
        guard let route = stateLock.withLock({ audioRoutes[id] }), route.path == target.path else { return nil }
        let sliderWrites = pending.sliderFeedback?.writes
        var wrote = false
        var volumeMaximum: UInt16 = 0
        var sentUnmute = false
        let knownZeroUnmute = confirmsZeroUnmute(path: target.path, registryEntryID: route.registryEntryID,
                                                 chip: route.chipAddress)
        func endpointIsConnected() -> Bool { Self.speakerEndpointIsConnected(route.registryEntryID) }
        func originalMonitorIsConnected() -> Bool {
            let identifiedScalar = BrightnessSupport.usesScalarMute(mccsVersion: route.muteVersion)
                && (route.registryEntryID ?? 0) != 0
            if (sentUnmute || knownZeroUnmute || identifiedScalar) && !endpointIsConnected() { return false }
            let connected = stateLock.withLock {
                guard let live = audioRoutes[id] else {
                    return sentUnmute && disabledSpeakerLifetime == target.connectionGeneration
                }
                return audioLifetime == target.connectionGeneration && live.path == route.path
                    && live.fingerprint == route.fingerprint && live.service === route.service
                    && live.registryEntryID == route.registryEntryID && live.chipAddress == route.chipAddress
            }
            return connected && Self.restorationDisplayFingerprint(id) == route.fingerprint
                && CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0
        }
        func current() -> Bool {
            guard wantsMonitorVolume,
                  !pending.requiresKeys || UserDefaults.standard.bool(forKey: DefaultsKey.displayVolumeKeysEnabled),
                  isCurrentSpeakerChange(pending), originalMonitorIsConnected() else { return false }
            guard let device = target.deviceID else { return true }
            guard let output = Self.defaultOutputDevice(), output.id == device,
                  let name = output.monitorName else { return false }
            return stateLock.withLock {
                BrightnessSupport.displayForAudioOutput(deviceName: name, candidates: audioDisplayNames) == id
            }
        }
        guard current() else { return nil }
        sliderWrites?.begin(on: route.sliderEndpoint)
        var needsUnmute = pendingSpeakerUnmutes[target.path] == target.connectionGeneration
        var confirmedZeroUnmute = knownZeroUnmute
        let keySettings = pending.requiresKeys ? monitorVolumeKeySettings : MonitorVolumeKeySettings()
        func unmuteCeiling(_ maximum: UInt16) -> UInt16 {
            let original = keySettings.ceiling(for: maximum)
            guard pending.requiresKeys else { return original }
            return min(original, monitorVolumeKeySettings.ceiling(for: maximum))
        }
        let result = BrightnessSupport.applySpeakerChange(pending.change, hasNativeMute: route.hasNativeMute,
            unmutesLeavingZero: route.unmutesLeavingZero, muteVersion: route.muteVersion,
            hasEndpointID: (route.registryEntryID ?? 0) != 0,
            keySettings: keySettings, unmuteCeiling: unmuteCeiling,
            canVerifyUnmute: endpointIsConnected, needsUnmute: &needsUnmute,
            confirmedZeroUnmute: &confirmedZeroUnmute, read: { code in
                guard sentUnmute || current() else { return nil }
                let reply = self.ddcProbe(code, for: id, service: route.service, chip: route.chipAddress,
                                          whileCurrent: originalMonitorIsConnected)
                guard case let .replied(value, maximum) = reply else { return nil }
                if code == BrightnessSupport.audioVolumeCode { volumeMaximum = maximum }
                return (value, maximum)
            }, write: { code, value in
                let unmutes = code == BrightnessSupport.audioMuteCode && value == BrightnessSupport.audioUnmutedValue
                let mutes = code == BrightnessSupport.audioMuteCode && value == BrightnessSupport.audioMutedValue
                let canLatchAtZero = code == BrightnessSupport.audioVolumeCode && value == 0
                    && (route.hasNativeMute || route.unmutesLeavingZero)
                let recoversVolume = sentUnmute && code == BrightnessSupport.audioVolumeCode
                var sentValue = value
                func packetAtSend() -> [UInt8]? {
                    // DDC pacing and endpoint validation can outlast a change to the key ceiling.
                    if recoversVolume {
                        sentValue = min(value, unmuteCeiling(volumeMaximum))
                        guard sentValue > 0 else { return nil }
                    }
                    return BrightnessSupport.writePacket(code: code, value: sentValue)
                }
                let accepted = self.ddcSend(to: id, service: route.service, chip: route.chipAddress,
                                            packet: packetAtSend(), acceptPartialWrite: unmutes || sliderWrites != nil,
                                            once: recoversVolume) {
                    // Once the monitor has accepted unmute, finish protecting that
                    // connection even if the keys now belong to another output.
                    if sentUnmute && (mutes || recoversVolume) {
                        return originalMonitorIsConnected()
                    }
                    // Both directions need a verifiable endpoint. A zero volume
                    // write can also latch mute until a separate unmute command.
                    if (mutes || unmutes || canLatchAtZero) && !endpointIsConnected() { return false }
                    return current() && (!pending.requiresKeys || mutes || self.monitorVolumeKeySettings == keySettings)
                }
                guard accepted else { return nil }
                wrote = true
                if code == BrightnessSupport.audioVolumeCode {
                    sliderWrites?.volume = BrightnessSupport.SpeakerLevel((sentValue, volumeMaximum))
                } else if code == BrightnessSupport.audioMuteCode {
                    sliderWrites?.muted = mutes
                }
                if unmutes { sentUnmute = true }
                return sentValue
            })
        pendingSpeakerUnmutes[target.path] = needsUnmute ? target.connectionGeneration : nil
        if !knownZeroUnmute, confirmedZeroUnmute, let entryID = route.registryEntryID, entryID != 0 {
            confirmedZeroUnmutes[target.path] = (entryID, route.chipAddress)
        }
        // Only a newer slider request can finish confirming an interrupted write.
        // A failed transaction or its safety mute cannot authorize a later click.
        if let sliderWrites, result?.accepted != true, sentUnmute || isCurrentSpeakerChange(pending) {
            sliderWrites.volume = nil
            sliderWrites.muted = nil
        }
        guard let result, current() else { return nil }
        let panel = BrightnessSupport.SpeakerTarget(displayID: id, path: target.path,
                                                   connectionGeneration: target.connectionGeneration)
        let confirmed = sliderWrites?.volume == result.level
            || (sliderWrites?.muted != nil && sliderWrites?.muted == result.muted)
        return (BrightnessDisplay.Audio(target: panel, volume: result.level.volume, muted: result.muted,
                                        canToggleMute: result.muted != nil && endpointIsConnected()), result.accepted,
                confirmed ? (route.sliderEndpoint, wrote) : nil)
    }

    func rescanForUnclaimedVolumeKey() {
        guard wantsMonitorVolumeKeys, !displayPowerIsSuspended else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard BrightnessSupport.rescansForVolumeKey(
            hasTarget: monitorSpeakerOutput() != nil, displayOwnsOutput: selectedAudioOutput?.monitorName != nil,
            now: now, lastRescan: lastVolumeKeyRescan) else { return }
        lastVolumeKeyRescan = now
        workQueue.async { [weak self] in self?.recheckedWriteOnlyPaths = [] }
        refresh(force: true)
    }

    /// Sample once at the start of a panel edit. The default can change before
    /// its notification arrives or before a queued read gets to run.
    var sliderFeedbackOutput: SpeakerSliderFeedback.Output? {
        guard let device = AppVolumeMixer.defaultOutputDeviceID(),
              let uid = AppVolumeMixer.outputDeviceUID(for: device), !uid.isEmpty else { return nil }
        return (device, uid)
    }

    /// Main-thread snapshot used to route volume keys without querying HAL.
    func monitorSpeakerOutput() -> BrightnessSupport.MonitorSpeakerOutput? {
        guard running, !displayPowerIsSuspended, wantsMonitorVolume,
              let output = selectedAudioOutput, let name = output.monitorName else { return nil }
        guard let id = stateLock.withLock({ BrightnessSupport.displayForAudioOutput(
            deviceName: name, candidates: audioDisplayNames) }),
              var audio = displays.first(where: { $0.id == id && $0.isActive })?.audio else { return nil }
        audio.target.deviceID = output.id
        audio.target.outputGeneration = audioOutputGeneration
        return audio
    }

    /// The fields of a display that decide where the volume keys go and what
    /// the monitor's levels read. Brightness is left out on purpose, so a
    /// brightness drag does not ask CoreAudio again.
    private struct SpeakerRoute: Equatable {
        let id: CGDirectDisplayID
        let name: String
        let isActive: Bool
        let audio: BrightnessDisplay.Audio?

        init(_ display: BrightnessDisplay) {
            id = display.id
            name = display.name
            isActive = display.isActive
            audio = display.audio
        }
    }

    // MARK: - Which monitor the sound leaves through

    /// The default output's address, shared by the listener and its removal.
    private static let defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    /// Watches which device the Mac plays through, so the volume keys know
    /// whether they are aimed at a monitor before one is pressed.
    private func installAudioOutputObserver() {
        guard audioOutputListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readSelectedAudioOutput() }
        var address = Self.defaultOutputAddress
        guard AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                                  DispatchQueue.main, listener) == noErr else { return }
        audioOutputListener = listener
        readSelectedAudioOutput()
    }

    private func removeAudioOutputObserver() {
        guard let listener = audioOutputListener else { return }
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address,
                                               DispatchQueue.main, listener)
        audioOutputListener = nil
        invalidateSelectedAudioOutput()
    }

    private func invalidateSelectedAudioOutput() {
        stateLock.withLock { audioOutputGeneration &+= 1 }
        selectedAudioOutput = nil
        AppVolumeMixer.shared.refreshMonitorOutput()
    }

    private func readSelectedAudioOutput() {
        guard audioOutputListener != nil else { return }
        invalidateSelectedAudioOutput()
        let generation = audioOutputGeneration
        audioOutputQueue.async {
            let selected = Self.defaultOutputDevice().map { output in
                (id: output.id, monitorName: output.monitorName, uid: AppVolumeMixer.outputDeviceUID(for: output.id))
            }
            DispatchQueue.main.async {
                guard self.audioOutputListener != nil, self.audioOutputGeneration == generation else { return }
                self.selectedAudioOutput = selected
                AppVolumeMixer.shared.refreshMonitorOutput()
            }
        }
    }

    /// A key release can precede the default-output notification on the main queue.
    func confirmDefaultOutputUID(for device: AudioObjectID, completion: @escaping (String?) -> Void) {
        guard let selected = selectedAudioOutput, selected.monitorName != nil, selected.id == device,
              let expectedUID = selected.uid, !expectedUID.isEmpty else { completion(nil); return }
        confirmOutputUID(expectedUID, for: device, requiresDefault: true, completion: completion)
    }

    /// Keys follow the default. A panel drag keeps its original playback device while it is available.
    private func confirmOutputUID(_ expectedUID: String, for device: AudioObjectID, requiresDefault: Bool,
                                  completion: @escaping (String?) -> Void) {
        audioOutputQueue.async {
            let uid = AppVolumeMixer.outputDeviceUID(for: device)
            let available = requiresDefault ? AppVolumeMixer.defaultOutputDeviceID() == device
                                            : AppVolumeMixer.isOutputDeviceAlive(device)
            let confirmedUID = available && uid == expectedUID ? uid : nil
            DispatchQueue.main.async { completion(confirmedUID) }
        }
    }

    /// Only a display output controlled through DDC needs a name. An empty
    /// name keeps it eligible for a rescan without identifying a monitor.
    private static func defaultOutputDevice() -> (id: AudioObjectID, monitorName: String?)? {
        guard let deviceID = AppVolumeMixer.defaultOutputDeviceID() else { return nil }
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr,
              BrightnessSupport.isDisplayAudioTransport(transport),
              !AppVolumeMixer.hasSettableOutputVolume(for: deviceID) else {
            return (deviceID, nil)
        }
        // CoreAudio hands the name over already retained, so it is taken as
        // such rather than read into a bridged CFString and leaked.
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &name) == noErr,
              let name else { return (deviceID, "") }
        return (deviceID, name.takeRetainedValue() as String)
    }

    // MARK: - Speaker probing (work queue)

    private func confirmsZeroUnmute(path: String, registryEntryID: UInt64?, chip: UInt32) -> Bool {
        guard let known = confirmedZeroUnmutes[path] else { return false }
        return known.entryID == registryEntryID && known.chip == chip
    }

    private func probeAudio(for id: CGDirectDisplayID, service: CFTypeRef, chip: UInt32, path: String,
                            registryEntryID: UInt64? = nil)
        -> (hasNativeMute: Bool, unmutesLeavingZero: Bool, muteVersion: UInt16?, state: BrightnessDisplay.Audio)? {
        let knownZeroUnmute = confirmsZeroUnmute(path: path, registryEntryID: registryEntryID, chip: chip)
        if !knownZeroUnmute { confirmedZeroUnmutes[path] = nil }
        guard wantsMonitorVolume, BrightnessSupport.shouldProbe(
            pathKey: path, rememberedPaths: rememberedPaths(DefaultsKey.displayAudioSilentPaths)),
              case let .replied(current, maximum) = ddcProbe(BrightnessSupport.audioVolumeCode,
                                                             for: id, service: service, chip: chip) else { return nil }
        guard let level = BrightnessSupport.SpeakerLevel((current, maximum)) else {
            if current == 0 && maximum == 0 {
                rememberPath(path, key: DefaultsKey.displayAudioSilentPaths, remembered: true)
            }
            return nil
        }
        var nativeMute: Bool?
        var unmutesLeavingZero = false
        var muteVersion: UInt16? = stateLock.withLock {
            guard let prior = audioRoutes[id], prior.path == path, prior.chipAddress == chip,
                  prior.registryEntryID == registryEntryID,
                  (registryEntryID ?? 0) != 0 || prior.service === service else { return nil }
            return prior.muteVersion
        }
        func versionEndpointIsCurrent() -> Bool {
            wantsMonitorVolume && ((registryEntryID ?? 0) == 0 || Self.speakerEndpointIsConnected(registryEntryID))
        }
        if case let .replied(value, range) = ddcProbe(BrightnessSupport.audioMuteCode, for: id, service: service, chip: chip) {
            // Ask the version only when the two interpretations disagree. A
            // failed optional read leaves ordinary volume available.
            let ambiguous = BrightnessSupport.muteReply(current: value, maximum: range) == nil
                && (value == BrightnessSupport.audioMutedValue || value == BrightnessSupport.audioUnmutedValue)
            if ambiguous, muteVersion == nil,
               case let .replied(version, _) = ddcProbe(BrightnessSupport.mccsVersionCode, for: id, service: service,
                                                       chip: chip, attempts: 1, whileCurrent: versionEndpointIsCurrent) {
                muteVersion = version
            }
            if (ambiguous || muteVersion != nil) && !versionEndpointIsCurrent() { return nil }
            nativeMute = BrightnessSupport.muteReply(current: value, maximum: range, mccsVersion: muteVersion)
            unmutesLeavingZero = BrightnessSupport.unmutesLeavingZero(muteReply: value, maximum: range, mccsVersion: muteVersion)
            if unmutesLeavingZero && knownZeroUnmute && Self.speakerEndpointIsConnected(registryEntryID) {
                nativeMute = false
            }
        }
        guard wantsMonitorVolume else { return nil }
        let target = BrightnessSupport.SpeakerTarget(displayID: id, path: path,
                                                     connectionGeneration: stateLock.withLock { audioLifetime })
        let canToggleMute = nativeMute != nil && Self.speakerEndpointIsConnected(registryEntryID)
        return (nativeMute != nil, unmutesLeavingZero, muteVersion,
                BrightnessDisplay.Audio(target: target, volume: level.volume, muted: nativeMute, canToggleMute: canToggleMute))
    }

    // MARK: - Monitor input (work queue)

    /// Work queue. The press itself: pick the monitor, read where it is and
    /// what else it has, and write the next input.
    private func moveToNextInput(pointerDisplay: CGDirectDisplayID?) -> MonitorInputOutcome {
        let targets = monitorInputTargets()
        // Each monitor is read at most once: the read that tells which of
        // several can switch is the one the press then plans from.
        var reads: [CGDirectDisplayID: (current: UInt16?, supported: [UInt16])] = [:]
        func read(_ target: MonitorInputTarget) -> (current: UInt16?, supported: [UInt16]) {
            if let known = reads[target.id] { return known }
            let fresh = monitorInputState(of: target)
            reads[target.id] = fresh
            return fresh
        }
        let picked = MonitorInputSupport.target(pointerDisplay: pointerDisplay, candidates: targets.map(\.id),
                                                switchable: {
            Set(targets.filter { target in
                let state = read(target)
                return MonitorInputSupport.canSwitch(current: state.current, supported: state.supported)
            }.map(\.id))
        })
        let id: CGDirectDisplayID
        switch picked {
        case .monitor(let chosen): id = chosen
        case .ambiguous: return .ambiguous
        case .noMonitor: return .noMonitor
        }
        guard let target = targets.first(where: { $0.id == id }) else { return .noMonitor }
        let state = read(target)
        switch MonitorInputSupport.plan(current: state.current, supported: state.supported) {
        case .unreadable: return .unreadable
        case .noOtherInput: return .noOtherInput
        case .switchTo(let value): return writeMonitorInput(value, to: target)
        }
    }

    /// Work queue.
    private func writeMonitorInput(_ value: UInt16, to target: MonitorInputTarget) -> MonitorInputOutcome {
        guard ddcSend(to: target.id, service: target.service, chip: target.chip,
                      packet: MonitorInputSupport.setInputPacket(value)) else {
            Self.log.log("display \(target.id) refused the input write")
            return .failed
        }
        Self.log.log("display \(target.id) asked to switch input to \(MonitorInputSupport.name(of: value))")
        return .written(value, target)
    }

    /// Work queue. Which input the monitor shows now and which it lists. The
    /// list is only asked for once the monitor has answered the input read, so
    /// a monitor that does not do input control costs one failed read.
    private func monitorInputState(of target: MonitorInputTarget) -> (current: UInt16?, supported: [UInt16]) {
        guard case .replied(let reported, _) = ddcProbe(MonitorInputSupport.inputCode,
                                                        for: target.id, service: target.service,
                                                        chip: target.chip) else {
            return (nil, [])
        }
        let current = MonitorInputSupport.inputValue(fromReply: reported)
        if let key = target.pathKey, let cached = monitorInputCapabilities[key] { return (current, cached) }
        guard let text = MonitorInputSupport.capabilities(fetch: { [self] offset in
            ddcCapabilitiesFragment(at: offset, for: target.id, service: target.service, chip: target.chip)
        }) else { return (current, []) }
        let inputs = MonitorInputSupport.supportedInputs(fromCapabilities: text)
        if let key = target.pathKey, !inputs.isEmpty { monitorInputCapabilities[key] = inputs }
        return (current, inputs)
    }

    /// Work queue. One Get Capabilities exchange: the request, the settling
    /// pause, then the reply, tried again a few times like the other reads.
    private func ddcCapabilitiesFragment(at offset: Int, for id: CGDirectDisplayID,
                                         service: CFTypeRef, chip: UInt32) -> [UInt8]? {
        guard let write = BrightnessBridge.writeI2C,
              let read = BrightnessBridge.readI2C else { return nil }
        paceDDCCommand(for: id)
        defer { recordDDCCommandEnd(for: id) }
        var request = MonitorInputSupport.capabilitiesRequestPacket(offset: offset)
        for attempt in 0...BrightnessSupport.retryAttempts {
            usleep(BrightnessSupport.writePauseMicroseconds)
            let accepted = write(service, chip, BrightnessSupport.dataAddress,
                                 &request, UInt32(request.count)) == KERN_SUCCESS
            usleep(BrightnessSupport.readPauseMicroseconds)
            var reply = [UInt8](repeating: 0, count: MonitorInputSupport.capabilitiesReplyLength)
            if accepted, read(service, chip, 0,
                              &reply, UInt32(reply.count)) == KERN_SUCCESS,
               let fragment = MonitorInputSupport.parseCapabilitiesReply(reply, offset: offset) {
                return fragment
            }
            if attempt < BrightnessSupport.retryAttempts {
                usleep(BrightnessSupport.retryPauseMicroseconds)
            }
        }
        return nil
    }

    /// Work queue. Every external monitor that is on, with the service that
    /// reaches it. A service is only given to a monitor it clearly belongs to:
    /// a wrong guess here switches the input of a monitor nobody pointed at.
    private func monitorInputTargets() -> [MonitorInputTarget] {
        guard BrightnessBridge.ddcAvailable else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        let online = ids.prefix(Int(count))
        let active = Self.topology(online: Set(online)).active
        var candidates: [(id: CGDirectDisplayID, name: String, identity: BrightnessSupport.DisplayIdentity)] = []
        for id in online where active.contains(id) && CGDisplayIsBuiltin(id) == 0 {
            let info = Self.displayInfoDictionary(id)
            if let info, (info["kCGDisplayIsVirtualDevice"] as? Bool ?? false)
                || (info["kCGDisplayIsAirPlay"] as? Bool ?? false) { continue }
            candidates.append((id, Self.displayName(id, info: info, screenNames: [:]),
                               Self.displayIdentity(id, info: info)))
        }
        guard !candidates.isEmpty else { return [] }
        let services = Self.externalServices()
        guard !services.isEmpty else { return [] }
        let scores = candidates.indices.flatMap { index in
            services.map { service in
                (displayIndex: index, serviceOrdinal: service.identity.ordinal,
                 score: BrightnessSupport.matchScore(service: service.identity,
                                                     display: candidates[index].identity,
                                                     requireIdentity: true))
            }
        }
        let ordinals = services.map(\.identity.ordinal)
        return candidates.indices.compactMap { index in
            guard let ordinal = MonitorInputSupport.serviceOrdinal(
                    for: index, scores: scores, displayCount: candidates.count, serviceOrdinals: ordinals),
                  let matched = services.first(where: { $0.identity.ordinal == ordinal }) else { return nil }
            let candidate = candidates[index]
            let location = candidate.identity.ioDisplayLocation.flatMap { $0.isEmpty ? nil : $0 }
                ?? matched.identity.ioDisplayLocation
            return MonitorInputTarget(
                id: candidate.id, name: candidate.name, service: matched.service, chip: matched.chipAddress,
                pathKey: BrightnessSupport.ddcPathKey(displayFingerprint: Self.displayFingerprint(candidate.id),
                                                      ioDisplayLocation: location))
        }
    }

    // MARK: - Display identity

    private static func displayInfoDictionary(_ id: CGDirectDisplayID) -> NSDictionary? {
        guard let create = BrightnessBridge.createInfoDictionary else { return nil }
        return create(id)?.takeRetainedValue() as NSDictionary?
    }

    private static func displayName(_ id: CGDirectDisplayID, info: NSDictionary?,
                                    screenNames: [CGDirectDisplayID: String]) -> String {
        if let name = screenNames[id] { return name }
        if let names = info?["DisplayProductName"] as? [String: String],
           let name = names["en_US"] ?? names.first?.value {
            return name
        }
        return "Display"
    }

    private static func displayIdentity(_ id: CGDirectDisplayID,
                                        info: NSDictionary?) -> BrightnessSupport.DisplayIdentity {
        var identity = BrightnessSupport.DisplayIdentity()
        guard let info else { return identity }
        identity.vendorID = (info[kDisplayVendorID] as? NSNumber)?.int64Value
        identity.productID = (info[kDisplayProductID] as? NSNumber)?.int64Value
        identity.weekOfManufacture = (info[kDisplayWeekOfManufacture] as? NSNumber)?.int64Value
        identity.yearOfManufacture = (info[kDisplayYearOfManufacture] as? NSNumber)?.int64Value
        identity.horizontalImageSize = (info[kDisplayHorizontalImageSize] as? NSNumber)?.int64Value
        identity.verticalImageSize = (info[kDisplayVerticalImageSize] as? NSNumber)?.int64Value
        identity.ioDisplayLocation = info[kIODisplayLocationKey] as? String
        if let names = info["DisplayProductName"] as? [String: String] {
            identity.productName = names["en_US"] ?? names.first?.value
        }
        identity.serialNumber = (info[kDisplaySerialNumber] as? NSNumber)?.int64Value
        return identity
    }

    // MARK: - IORegistry walk

    private struct ExternalService {
        var identity: BrightnessSupport.ServiceIdentity
        var service: CFTypeRef
        var registryEntryID: UInt64?
        var chipAddress: UInt32
    }

    private static func speakerEndpointIsConnected(_ entryID: UInt64?) -> Bool {
        guard let entryID, entryID != 0, let matching = IORegistryEntryIDMatching(entryID) else { return false }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != IO_OBJECT_NULL else { return false }
        IOObjectRelease(service)
        return true
    }

    /// External displays hang off the IORegistry as a framebuffer entry
    /// (identity: EDID UUID, product attributes) followed by its AV service
    /// proxy (the I2C endpoint, tagged with its location). Only proxies
    /// marked External accept DDC; the built-in panel's proxy is Embedded.
    private static func externalServices() -> [ExternalService] {
        guard let createWithService = BrightnessBridge.createWithService else { return [] }
        var results: [ExternalService] = []
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator = io_iterator_t()
        guard IORegistryEntryCreateIterator(root, kIOServicePlane,
                                            IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var pending = BrightnessSupport.ServiceIdentity()
        var ordinal = 0
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(entry) }
            var nameBuffer = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(entry, &nameBuffer) == KERN_SUCCESS else { continue }
            let name = String(cString: nameBuffer)

            if name.contains("AppleCLCD2") || name.contains("IOMobileFramebufferShim") {
                ordinal += 1
                pending = BrightnessSupport.ServiceIdentity()
                pending.ordinal = ordinal
                if let uuid = Self.property(entry, "EDID UUID") as? String {
                    pending.edidUUID = uuid
                }
                var path = [CChar](repeating: 0, count: 512)
                if IORegistryEntryGetPath(entry, kIOServicePlane, &path) == KERN_SUCCESS {
                    pending.ioDisplayLocation = String(cString: path)
                }
                if let attributes = Self.property(entry, "DisplayAttributes") as? NSDictionary,
                   let product = attributes["ProductAttributes"] as? NSDictionary {
                    pending.productName = product["ProductName"] as? String ?? ""
                    pending.serialNumber = (product["SerialNumber"] as? NSNumber)?.int64Value ?? 0
                }
            } else if name == "DCPAVServiceProxy" {
                guard let location = Self.property(entry, "Location") as? String,
                      location == "External",
                      let service = createWithService(kCFAllocatorDefault, entry)?.takeRetainedValue()
                else { continue }
                var entryID: UInt64 = 0
                let hasID = IORegistryEntryGetRegistryEntryID(entry, &entryID) == KERN_SUCCESS
                results.append(ExternalService(
                    identity: pending, service: service, registryEntryID: hasID ? entryID : nil,
                    chipAddress: BrightnessSupport.ddcChipAddress(
                        epicProviderClass: Self.ancestorProperty(entry, "EPICProviderClass") as? String)))
            }
        }
        return results
    }

    /// The EPIC endpoint a proxy hangs from names the hardware behind it,
    /// which tells a service behind the HDMI converter apart from the rest.
    /// Search upward rather than trust one exact registry shape.
    private static func ancestorProperty(_ entry: io_service_t, _ key: String) -> AnyObject? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }

    private static func property(_ entry: io_service_t, _ key: String) -> AnyObject? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively))?
            .takeRetainedValue()
    }
}

// MARK: - Private symbol bridge

/// The brightness pipelines have no public API. Every symbol resolves once
/// through dlopen/dlsym and the feature degrades gracefully wherever one is
/// missing: no system brightness symbol means no built-in slider, no I2C
/// symbols mean no external sliders, never a crash.
/// Also used by `LidDisplayDimmer` to write the built-in panel directly by
/// ID while the lid is closed, when it is off `CGGetOnlineDisplayList`'s
/// active subset and this class's own display rows do not cover it.
enum BrightnessBridge {
    typealias GetBrightnessFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightnessFn = @convention(c) (UInt32, Float) -> Int32
    typealias CreateInfoDictionaryFn = @convention(c) (UInt32) -> Unmanaged<CFDictionary>?
    typealias CreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias WriteI2CFn = @convention(c)
        (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    typealias ReadI2CFn = @convention(c)
        (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let displayServicesHandle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let coreDisplayHandle = dlopen(
        "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY)

    static let getBrightness: GetBrightnessFn? =
        symbol(displayServicesHandle, "DisplayServicesGetBrightness")
    static let setBrightness: SetBrightnessFn? =
        symbol(displayServicesHandle, "DisplayServicesSetBrightness")
    /// What the system's own brightness keys call. It takes a change, not a
    /// level: the reported level moves by that much at once and the
    /// backlight eases after it.
    static let setBrightnessSmooth: SetBrightnessFn? =
        symbol(displayServicesHandle, "DisplayServicesSetBrightnessSmooth")
    static let createInfoDictionary: CreateInfoDictionaryFn? =
        symbol(coreDisplayHandle, "CoreDisplay_DisplayCreateInfoDictionary")
    static let createWithService: CreateWithServiceFn? =
        symbol(coreDisplayHandle, "IOAVServiceCreateWithService")
    static let writeI2C: WriteI2CFn? =
        symbol(coreDisplayHandle, "IOAVServiceWriteI2C")
    static let readI2C: ReadI2CFn? =
        symbol(coreDisplayHandle, "IOAVServiceReadI2C")

    static var ddcAvailable: Bool {
        createWithService != nil && writeI2C != nil && readI2C != nil
    }

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}

/// Keyboard backlighting has no public setter. Resolve the system client and
/// its methods at runtime so unsupported hardware or a future removal simply
/// hides the control instead of affecting launch.
private final class KeyboardLightBridge {
    private typealias CopyIDsFn = @convention(c) (NSObject, Selector) -> Unmanaged<AnyObject>?
    private typealias IsBuiltInFn = @convention(c) (NSObject, Selector, UInt64) -> ObjCBool
    private typealias GetBrightnessFn = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias SetBrightnessFn = @convention(c)
        (NSObject, Selector, Float, Int32, Bool, UInt64) -> ObjCBool
    private typealias SuspendIdleDimmingFn = @convention(c)
        (NSObject, Selector, Bool, UInt64) -> ObjCBool

    private let client: NSObject
    private let keyboardID: UInt64
    private let getBrightness: GetBrightnessFn
    private let setBrightnessValue: SetBrightnessFn
    private let suspendIdleDimming: SuspendIdleDimmingFn
    private let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let setSelector = NSSelectorFromString(
        "setBrightness:fadeSpeed:commit:forKeyboard:")
    private let suspendSelector = NSSelectorFromString("suspendIdleDimming:forKeyboard:")

    init?() {
        guard let framework = Bundle(
            path: "/System/Library/PrivateFrameworks/CoreBrightness.framework"),
              framework.load(),
              let clientClass = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else { return nil }

        let client = clientClass.init()
        let copySelector = NSSelectorFromString("copyKeyboardBacklightIDs")
        let builtInSelector = NSSelectorFromString("isKeyboardBuiltIn:")
        guard let copyIDs: CopyIDsFn = Self.implementation(
            client, selector: copySelector, as: CopyIDsFn.self),
              let isBuiltIn: IsBuiltInFn = Self.implementation(
                client, selector: builtInSelector, as: IsBuiltInFn.self),
              let getBrightness: GetBrightnessFn = Self.implementation(
                client, selector: getSelector, as: GetBrightnessFn.self),
              let setBrightness: SetBrightnessFn = Self.implementation(
                client, selector: setSelector, as: SetBrightnessFn.self),
              let suspendIdleDimming: SuspendIdleDimmingFn = Self.implementation(
                client, selector: suspendSelector, as: SuspendIdleDimmingFn.self),
              let ids = copyIDs(client, copySelector)?.takeRetainedValue() as? [NSNumber],
              let keyboardID = ids.map(\.uint64Value).first(where: {
                  isBuiltIn(client, builtInSelector, $0).boolValue
              })
        else { return nil }

        self.client = client
        self.keyboardID = keyboardID
        self.getBrightness = getBrightness
        self.setBrightnessValue = setBrightness
        self.suspendIdleDimming = suspendIdleDimming
    }

    func brightness() -> Float {
        getBrightness(client, getSelector, keyboardID)
    }

    func setBrightness(_ value: Float) -> Bool {
        _ = suspendIdleDimming(client, suspendSelector, true, keyboardID)
        defer { _ = suspendIdleDimming(client, suspendSelector, false, keyboardID) }
        return setBrightnessValue(client, setSelector, min(max(value, 0), 1), 350,
                                  true, keyboardID).boolValue
    }

    private static func implementation<Function>(
        _ object: NSObject,
        selector: Selector,
        as type: Function.Type
    ) -> Function? {
        guard let cls = object_getClass(object),
              let method = class_getInstanceMethod(cls, selector) else { return nil }
        return unsafeBitCast(method_getImplementation(method), to: type)
    }
}

/// CoreGraphics exposes display reconfiguration publicly but keeps the one
/// operation that marks a connected display enabled or disabled private. The
/// symbol is resolved dynamically so an OS that removes it simply disables
/// the button instead of preventing the app from launching.
private enum DisplayConfigurationBridge {
    typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef, UInt32, Bool) -> Int32

    private static let coreGraphicsHandle = dlopen(
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)

    static let configureEnabled: ConfigureEnabledFn? = {
        guard let coreGraphicsHandle,
              let pointer = dlsym(coreGraphicsHandle, "CGSConfigureDisplayEnabled") else { return nil }
        return unsafeBitCast(pointer, to: ConfigureEnabledFn.self)
    }()
}
