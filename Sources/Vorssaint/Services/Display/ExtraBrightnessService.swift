// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import IOKit
import Metal
import QuartzCore

/// Pushes the built-in XDR display past its regular maximum brightness by
/// using the panel's HDR headroom for everything on screen.
///
/// Mechanism: click-through overlay windows covering the screen (its two
/// halves, see `ExtraBrightnessSupport.overlayFrames`) each hold a Metal layer
/// whose compositing filter is "multiply". The layer renders a solid gray
/// above 1.0 in extended linear sRGB, so the window server multiplies every
/// pixel beneath it into the extended range the panel reserves for HDR:
/// whites get brighter, blacks stay black, contrast is preserved. Showing
/// extended range content is also exactly what makes macOS engage the
/// panel's headroom, so the overlay bootstraps itself: it starts with a
/// small boost and ramps up as the reported headroom rises.
///
/// On macOS 27 and later the gamma method replaces the overlay windows (see
/// `ExtraBrightnessSupport.usesGammaMethod`). The display's gamma curve is
/// scaled by a gain, and curve values above 1.0 reach into the headroom. Only
/// the corner trigger stays on screen, transparent, to hold the headroom.
///
/// Rendering uses public APIs; window placement uses the island's runtime-
/// resolved private Space helper, with the previous placement as a fallback.
/// macOS controls the panel: thermal or power pressure can shrink the
/// headroom at any time and the poll adapts.
/// The overlay dies with the app, and macOS restores the gamma curve when the
/// app exits, so no display state can outlive a crash.
/// No windows, timers or observers exist while the feature is off.
final class ExtraBrightnessService: ObservableObject {
    static let shared = ExtraBrightnessService()

    /// A built-in display with EDR headroom exists (feature can work here).
    @Published private(set) var supported = false
    /// The boost is currently visible on the panel.
    @Published private(set) var boosting = false

    /// The multiply windows, one per `ExtraBrightnessSupport.overlayFrames`
    /// piece, and their layers in the same order.
    private var overlayWindows: [NSWindow] = []
    private var overlayLayers: [CAMetalLayer] = []
    /// A one-pixel corner window without the multiply filter. The multiply
    /// layer alone does not reliably make macOS engage the panel's headroom,
    /// but a plain extended range pixel does (verified on this hardware).
    /// Its layer keeps re-presenting on every poll tick: macOS only sustains
    /// the headroom while extended range content keeps being presented, and
    /// revokes it about a second after the last present (the boost visibly
    /// dropped out on XDR hardware when only the first frame was shown).
    private var triggerWindow: NSWindow?
    private var triggerLayer: CAMetalLayer?
    /// A Space of the overlay's own (the island's helper), holding every
    /// window above. On macOS 27 Mission Control drops each window of the
    /// current desktop that a larger window above covers, see-through or
    /// not, so any screen-sized overlay on the desktop emptied that desktop's
    /// thumbnail down to the wallpaper (#3292). Here the overlay belongs to
    /// no desktop and is never counted. Rebuilt with the windows, which must
    /// join before they first show. Nil when the symbols are missing: the
    /// windows then stay on every desktop as before.
    private var overlaySpace: NotchOverlaySpace?
    private var metalDevice: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pollTimer: Timer?
    private var nativeCaptureActive = false
    private var nativeCaptureCheckPending = false
    private var nativeCaptureGeneration = 0
    private var screenObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    /// While the screens sleep the compositor stops recycling drawables and
    /// nextDrawable would stall the main thread, so presents pause and a
    /// fresh render happens on wake.
    private var screensAsleep = false
    /// The factor currently on screen, moved one smoothing step per tick
    /// toward the instantaneous target (see the ramp constants in
    /// ExtraBrightnessSupport): the grant wobbles while HDR video plays and
    /// rendering it raw flashed the whole screen in visible steps.
    private var renderedFactor = 1.0
    /// Consecutive poll ticks that read no engaged headroom.
    private var disengagedTicks = 0
    /// The display the overlay was built for. Fullscreen video makes the
    /// same panel re-announce itself (refresh rate and EDR mode changes);
    /// those must reuse the live windows, not rebuild them.
    private var overlayDisplayID: UInt32?
    /// The gamma method's session on `overlayDisplayID`.
    private var gamma: ExtraBrightnessGamma?

    private init() {}

    func syncWithPreferences() {
        refreshSupported()
        let enabled = AppFeature.extraBrightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.extraBrightnessEnabled)
        if enabled, supported {
            start()
        } else if enabled {
            installObserver()
            stop(preservingObservers: true)
        } else {
            stop()
        }
    }

    /// Re-applies a level change immediately instead of waiting for the poll.
    /// The slider is user feedback, so it bypasses the smoothing ramp.
    func levelDidChange() {
        guard pollTimer != nil else { return }
        renderIfNeeded(immediate: true)
    }

    // MARK: - Nits estimate

    /// White in nits on the built-in panel at the level slider's two ends and
    /// at `level` (in percent), for the level slider's scale. Nil when the
    /// panel publishes no backlight reading.
    func nitsScale(level: Int) -> ExtraBrightnessSupport.NitsScale? {
        guard let screen = Self.builtInXDRScreen(), let backlight = Self.backlightNits() else { return nil }
        let headroom = Double(screen.maximumExtendedDynamicRangeColorComponentValue)
        let potential = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard let white = ExtraBrightnessSupport.sdrWhiteNits(backlightNits: backlight, headroom: headroom)
        else { return nil }
        // The gamma gain is not capped at the headroom, but the light is:
        // past it the brightest tones clip to the same white.
        func gain(atPercent percent: Double) -> Double {
            guard !ExtraBrightnessSupport.usesGammaMethod else { return ExtraBrightnessSupport.gammaGain(level: percent) }
            return ExtraBrightnessSupport.renderFactor(level: percent / 100, currentEDR: headroom,
                                                       potentialEDR: potential, reference: Self.panelReference)
        }
        func nits(atPercent percent: Double) -> Int {
            ExtraBrightnessSupport.displayNits(white * min(gain(atPercent: percent), max(headroom, 1)))
        }
        return .init(low: nits(atPercent: ExtraBrightnessSupport.levelRange.lowerBound),
                     current: nits(atPercent: Double(level)),
                     high: nits(atPercent: ExtraBrightnessSupport.levelRange.upperBound),
                     gain: gain(atPercent: Double(level)))
    }

    /// The built-in backlight level in nits, from an undocumented framebuffer
    /// key in 16.16 fixed point. Only the framebuffer that drives a backlight
    /// carries `BLNitsCap`. Divided by the headroom, it matched the standard
    /// white nits WindowServer logs on a Mac14,10 running macOS 27.3.1.
    private static func backlightNits() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferShim"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
            func fixedPoint(_ key: String) -> Double? {
                (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber).map { $0.doubleValue / 65536 }
            }
            guard let cap = fixedPoint("BLNitsCap"), let level = fixedPoint("IOMFBBrightnessLevel"),
                  level > 0, level <= cap * 1.1 else { continue }
            return level
        }
        return nil
    }

    // MARK: - Detection

    /// The Mac's model identifier (for example Mac16,1), the primary signal
    /// for a real XDR panel: names and headroom values from NSScreen proved
    /// unreliable across machines and macOS versions.
    private static let modelIdentifier: String? = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }()

    /// Which sustainable boost curve this panel generation takes.
    private static let panelReference = ExtraBrightnessSupport.panelReference(model: modelIdentifier)

    private static func builtInXDRScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return false }
            return CGDisplayIsBuiltin(number.uint32Value) != 0
                && ExtraBrightnessSupport.isSupportedPanel(
                    model: modelIdentifier,
                    localizedName: screen.localizedName,
                    potentialEDR: Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue))
        }
    }

    /// The screen the overlay was built for. Which panel qualifies moves only
    /// with the display topology, and `didChangeScreenParametersNotification`
    /// already tracks that into `overlayDisplayID`, so the poll looks the
    /// display up instead of re-deriving it with `builtInXDRScreen()` four
    /// times a second. Both walk `NSScreen.screens` reading
    /// `deviceDescription`; what this drops is the per-screen
    /// `CGDisplayIsBuiltin` call and, on the built-in panel, `localizedName`
    /// and `maximumPotentialExtendedDynamicRangeColorComponentValue` through
    /// `isSupportedPanel` — a small saving on the main thread, and an answer
    /// that could not have changed since the last screen-change notification.
    private var overlayScreen: NSScreen? {
        guard let overlayDisplayID else { return nil }
        return NSScreen.screens.first { Self.displayID(of: $0) == overlayDisplayID }
    }

    private func refreshSupported() {
        let now = Self.builtInXDRScreen() != nil
        if supported != now { supported = now }
    }

    // MARK: - Lifecycle

    private func start() {
        guard pollTimer == nil else { return }
        guard let screen = Self.builtInXDRScreen() else { return }
        showOverlay(on: screen)
        installObserver()
        // Four presents a second: the headroom grant follows recent extended
        // range presents and macOS revokes it about a second after they stop,
        // so this heartbeat keeps a comfortable margin while costing nothing.
        // The common modes keep it beating while one of the app's menus,
        // sliders or alerts tracks the mouse; the default mode alone pauses
        // there, long enough for the grant to lapse.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.checkNativeCapture()
            self?.renderIfNeeded()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        checkNativeCapture()
        renderIfNeeded()
    }

    func stop() {
        stop(preservingObservers: false)
    }

    private func stop(preservingObservers: Bool) {
        guard pollTimer != nil || !overlayWindows.isEmpty || screenObserver != nil else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        nativeCaptureGeneration &+= 1
        nativeCaptureCheckPending = false
        nativeCaptureActive = false
        if !preservingObservers { removeObserver() }
        gamma?.restore()
        gamma = nil
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows = []
        overlayLayers = []
        overlayDisplayID = nil
        triggerWindow?.orderOut(nil)
        triggerWindow = nil
        triggerLayer = nil
        overlaySpace?.close()
        overlaySpace = nil
        commandQueue = nil
        metalDevice = nil
        renderedFactor = 1.0
        disengagedTicks = 0
        if boosting { boosting = false }
    }

    private func installObserver() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.handleScreenChange()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                self?.screensAsleep = true
            },
            workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                self?.screensAsleep = false
                self?.renderIfNeeded()
            },
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                  object: nil, queue: .main) { [weak self] _ in
                self?.handleActiveSpaceChange()
            },
        ]
    }

    private func removeObserver() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspace.removeObserver(observer) }
        workspaceObservers = []
        screensAsleep = false
    }

    /// The windows sit in their own Space (or, without it, on every Space), so
    /// a desktop or fullscreen change normally needs nothing beyond a fresh
    /// present. Rebuilding stays as the fallback for what can still move the
    /// ground under it: a different built-in display, or AppKit reporting
    /// that a desktop-resident window is not there. AppKit never reports
    /// windows of the own Space as on the active Space, so that check would
    /// rebuild, and blink the boost, on every switch.
    private func handleActiveSpaceChange() {
        guard pollTimer != nil else { return }
        guard let screen = Self.builtInXDRScreen() else {
            handleScreenChange()
            return
        }
        if windowsAreUp, let triggerWindow,
           ExtraBrightnessSupport.canReuseSpaceWindows(
               sameDisplay: overlayDisplayID == Self.displayID(of: screen),
               inOwnSpace: overlaySpace != nil,
               overlayOnActiveSpace: overlayWindows.allSatisfy(\.isOnActiveSpace),
               triggerOnActiveSpace: triggerWindow.isOnActiveSpace) {
            renderIfNeeded()
            return
        }
        showOverlay(on: screen)
        renderIfNeeded()
    }

    private func handleScreenChange() {
        refreshSupported()
        let enabled = AppFeature.extraBrightness.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.extraBrightnessEnabled)
        guard enabled else {
            stop()
            return
        }
        guard let screen = Self.builtInXDRScreen() else {
            // Built-in display gone (clamshell): release everything; the
            // preference stays on and a later screen change brings it back.
            stop(preservingObservers: true)
            return
        }
        guard pollTimer != nil else {
            start()
            return
        }
        // The same panel re-announces itself in storms: an EDR headroom ramp
        // alone fires this notification over a hundred times in two seconds
        // (measured), and HDR video starting or going fullscreen ramps the
        // headroom every time. Rebuilding the overlay for each one blinked
        // the boost off and on; with the panel and frame unchanged nothing
        // happens here at all and the poll keeps its own pace.
        if windowsAreUp, overlayDisplayID == Self.displayID(of: screen) {
            let frames = ExtraBrightnessSupport.usesGammaMethod
                ? [] : ExtraBrightnessSupport.overlayFrames(for: screen.frame)
            let triggerFrame = Self.triggerFrame(on: screen)
            if overlayWindows.map(\.frame) != frames || triggerWindow?.frame != triggerFrame {
                for (window, frame) in zip(overlayWindows, frames) {
                    window.setFrame(frame, display: false)
                }
                triggerWindow?.setFrame(triggerFrame, display: false)
                renderIfNeeded()
            }
        } else {
            showOverlay(on: screen)
            renderIfNeeded()
        }
    }

    /// The windows the boost method needs are up: the trigger alone for the
    /// gamma method, or the multiply halves for the overlay.
    private var windowsAreUp: Bool {
        ExtraBrightnessSupport.usesGammaMethod ? triggerWindow != nil : !overlayWindows.isEmpty
    }

    private static func displayID(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func triggerFrame(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.maxX - 1, y: screen.frame.minY, width: 1, height: 1)
    }

    /// Neither window list option works for finding the blocked sheet
    /// directly: `.optionOnScreenOnly` never lists it, because failing to
    /// reach the screen while this overlay is up is the bug itself, and
    /// `.optionAll` carries dozens of stale windows AMSUIPaymentViewService
    /// leaves registered from earlier purchase attempts long after they are
    /// dismissed (confirmed live: over 60 on a machine used for nothing but
    /// this repro), so owner name alone over-matches indefinitely.
    ///
    /// SecurityAgent owns the Touch ID / password panel for admin prompts
    /// and is a real running application for as long as its panel is up, so
    /// it can be checked directly. The Mac App Store's purchase sheet has no
    /// equally clean signal, so this falls back to the one thing already
    /// confirmed to fix that case: the Store itself being frontmost.
    private static func systemAuthorizationUIIsActive() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.SecurityAgent").isEmpty {
            return true
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.AppStore"
    }

    private func checkNativeCapture() {
        guard !screensAsleep, !nativeCaptureCheckPending else { return }
        nativeCaptureCheckPending = true
        let generation = nativeCaptureGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let captureWindows = ExtraBrightnessSupport.nativeCaptureWindowNumbers()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.nativeCaptureGeneration == generation else { return }
                self.nativeCaptureCheckPending = false
                let active = ExtraBrightnessSupport.nativeCaptureSelectorReceivesInput(captureWindows)
                guard self.nativeCaptureActive != active else { return }
                self.nativeCaptureActive = active
                self.renderIfNeeded()
            }
        }
    }

    /// The windows belong to every Space and sit out Exposé. Bound to a single
    /// Space it travelled with that Space: swiping to another desktop slid the
    /// overlay off screen for the whole animation, taking the boost with it
    /// until the transition ended and a rebuild brought it back (measured).
    /// Resident everywhere there is no handoff at all, and the presents that
    /// hold the panel's headroom never pause. `.canJoinAllApplications` keeps
    /// the boost from dropping as video enters or leaves full screen; removing
    /// it was tried against the purchase-sheet bug below and did not help, so
    /// it stays.
    private static let overlayCollectionBehavior: NSWindow.CollectionBehavior = [
        .ignoresCycle, .fullScreenAuxiliary, .canJoinAllApplications,
        .canJoinAllSpaces, .stationary,
    ]

    /// Desktop and window-overview transitions composite above ordinary
    /// screen-saver windows, so the multiplier and its headroom trigger stay
    /// at the display-shield level to remain in the final picture.
    private static let overlayWindowLevel = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))

    // MARK: - Overlay

    private func showOverlay(on screen: NSScreen) {
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows = []
        overlayLayers = []
        triggerWindow?.orderOut(nil)
        overlaySpace?.close()
        overlaySpace = NotchOverlaySpace()

        // A rebuild on the same display keeps the boosted curve on screen.
        if let gamma, gamma.display != Self.displayID(of: screen) {
            gamma.restore()
            self.gamma = nil
        }

        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return }
        // The gamma method needs no screen-sized windows, only the trigger.
        let frames = ExtraBrightnessSupport.usesGammaMethod ? [] : ExtraBrightnessSupport.overlayFrames(for: screen.frame)
        for frame in frames {
            let window = NSWindow(contentRect: frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            // Above regular windows and the menu bar so the whole picture is
            // boosted evenly; it ignores clicks, so it is never in the way.
            window.level = Self.overlayWindowLevel
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            // Legacy capture paths should not include the boosted composite;
            // the native window picker can still select this window.
            window.sharingType = .none
            window.collectionBehavior = Self.overlayCollectionBehavior

            let layer = CAMetalLayer()
            layer.device = device
            layer.pixelFormat = .rgba16Float
            layer.wantsExtendedDynamicRangeContent = true
            layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
            layer.isOpaque = false
            // The window server multiplies everything beneath by this layer's
            // pixels. A uniform color needs no resolution: two by two is plenty.
            layer.compositingFilter = "multiply"
            layer.drawableSize = CGSize(width: 2, height: 2)
            layer.frame = CGRect(origin: .zero, size: frame.size)

            let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
            view.wantsLayer = true
            view.layer = layer
            window.contentView = view
            overlayWindows.append(window)
            overlayLayers.append(layer)
        }

        overlayDisplayID = Self.displayID(of: screen)
        metalDevice = device
        commandQueue = queue
        // First frame before the windows show: a rebuild mid-boost must come
        // up already multiplying, never with an empty (neutral) layer.
        render(factor: renderedFactor, waitUntilScheduled: true)
        overlayWindows.forEach { overlaySpace?.add($0) }
        overlayWindows.forEach { $0.orderFrontRegardless() }
        showTrigger(on: screen, device: device, queue: queue)
    }

    /// The one-pixel plain extended range window that makes macOS engage the
    /// panel's headroom (the multiply layer alone does not). It sits in the
    /// bottom right corner of the screen and is kept dim, so at most it reads
    /// as a faint dot there while the boost is on.
    private func showTrigger(on screen: NSScreen, device: MTLDevice, queue: MTLCommandQueue) {
        triggerWindow?.orderOut(nil)
        triggerWindow = nil
        triggerLayer = nil

        let window = NSWindow(contentRect: Self.triggerFrame(on: screen), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.level = Self.overlayWindowLevel
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.sharingType = .none
        window.collectionBehavior = Self.overlayCollectionBehavior

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.wantsExtendedDynamicRangeContent = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.isOpaque = !ExtraBrightnessSupport.usesGammaMethod
        layer.drawableSize = CGSize(width: 1, height: 1)
        layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.wantsLayer = true
        view.layer = layer
        window.contentView = view
        triggerWindow = window
        triggerLayer = layer
        presentTrigger(waitUntilScheduled: true)
        overlaySpace?.add(window)
        window.orderFrontRegardless()
    }

    /// One clear pass of the extended range pixel. Called on every poll tick
    /// while the boost is on: the headroom grant follows recent presents, so
    /// a single frame engages it only to lose it a moment later.
    private func presentTrigger(waitUntilScheduled: Bool = false) {
        guard let layer = triggerLayer,
              let queue = commandQueue,
              let drawable = layer.nextDrawable(),
              let commands = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        // Comfortably in extended range so the headroom engages, but dim
        // enough that the single pixel stays unobtrusive. With the gamma
        // method a transparent extended range layer holds the headroom too,
        // and a lit pixel would be boosted into a bright dot.
        pass.colorAttachments[0].clearColor = ExtraBrightnessSupport.usesGammaMethod
            ? MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            : MTLClearColor(red: 1.8, green: 1.8, blue: 1.8, alpha: 1.0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
        if waitUntilScheduled { commands.waitUntilScheduled() }
    }

    /// Renders the multiply color for the current level and headroom, every
    /// poll tick. Both layers keep presenting for as long as the boost is on:
    /// macOS grants the panel's headroom in response to presented extended
    /// range content and revokes it moments after presents stop, which
    /// visibly dropped the boost after a second on XDR hardware. Two tiny
    /// clear passes per tick cost nothing measurable. The rendered factor
    /// moves one smoothing step per tick (with a grace window over transient
    /// dropouts), so a grant wobbling under HDR video reads as a gentle
    /// drift instead of stepped flashes; `immediate` (the level slider)
    /// snaps straight to the target.
    private func renderIfNeeded(immediate: Bool = false) {
        guard !screensAsleep else { return }
        let usesGamma = ExtraBrightnessSupport.usesGammaMethod
        guard let screen = overlayScreen, usesGamma ? triggerLayer != nil : !overlayLayers.isEmpty else { return }
        // SecurityAgent's Touch ID / password panel and the Mac App Store's
        // PassKit purchase-authorization sheet (used even for free "Get"
        // installs) both stayed permanently hidden behind this overlay while
        // it was up, regardless of window level or collection behavior.
        // `systemAuthorizationUIIsActive()` covers exactly two signals:
        // SecurityAgent running, or the App Store being frontmost. Nothing
        // needs the boost while either is true, so stepping out of the way
        // costs nothing. It does NOT cover a purchase sheet opened from a
        // third-party app's own in-app purchase flow — that would not make
        // the App Store frontmost, and neither signal here is confirmed to
        // catch it; that path is still untested and may still be affected.
        guard !Self.systemAuthorizationUIIsActive(), !nativeCaptureActive else {
            overlayWindows.forEach { $0.orderOut(nil) }
            triggerWindow?.orderOut(nil)
            // Without the trigger the headroom lapses, and a boosted curve
            // would then clip every bright tone to white.
            if usesGamma { setGammaBoost(nil) }
            return
        }
        for window in overlayWindows where !window.isVisible { window.orderFrontRegardless() }
        if let triggerWindow, !triggerWindow.isVisible { triggerWindow.orderFrontRegardless() }
        presentTrigger()
        let percent = Double(UserDefaults.standard.integer(forKey: DefaultsKey.extraBrightnessLevel))
        let level = percent / 100.0
        let headroom = Double(screen.maximumExtendedDynamicRangeColorComponentValue)
        let potential = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        let engaged = headroom > ExtraBrightnessSupport.headroomThreshold
        disengagedTicks = engaged ? 0 : disengagedTicks + 1
        if usesGamma {
            // The curve waits for the headroom, since a gain without it only
            // clips. A boost already on screen rides out a short dropout.
            let holding = gamma?.appliedGain != nil
                && disengagedTicks <= ExtraBrightnessSupport.dropoutGraceTicks
            setGammaBoost(engaged || holding ? ExtraBrightnessSupport.gammaGain(level: percent) : nil)
            return
        }
        let instantaneous = ExtraBrightnessSupport.renderFactor(level: level, currentEDR: headroom,
                                                                potentialEDR: potential,
                                                                reference: Self.panelReference)
        if immediate {
            renderedFactor = instantaneous
        } else {
            let target = ExtraBrightnessSupport.gracedTarget(instantaneous: instantaneous,
                                                             previous: renderedFactor,
                                                             engaged: engaged,
                                                             disengagedTicks: disengagedTicks)
            renderedFactor = ExtraBrightnessSupport.rampedFactor(previous: renderedFactor,
                                                                 target: target)
        }
        render(factor: renderedFactor)
    }

    /// One clear-only render pass per window, no shaders: each drawable is a
    /// uniform gray at `factor`, which the compositing filter multiplies with
    /// the screen. All halves present from one command buffer, or none does,
    /// so they never show different factors.
    private func render(factor: Double, waitUntilScheduled: Bool = false) {
        let drawables = overlayLayers.compactMap { $0.nextDrawable() }
        guard !drawables.isEmpty, drawables.count == overlayLayers.count,
              let queue = commandQueue,
              let commands = queue.makeCommandBuffer() else { return }
        for drawable in drawables {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: factor, green: factor,
                                                                blue: factor, alpha: 1.0)
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.endEncoding()
            commands.present(drawable)
        }
        commands.commit()
        if waitUntilScheduled { commands.waitUntilScheduled() }
        let visible = factor > 1.001
        if boosting != visible { boosting = visible }
    }

    /// Puts `gain` on the built-in display's curve, or the display's own
    /// curve back for nil. While another app's boost holds the curve, this
    /// app's boost stays off.
    private func setGammaBoost(_ gain: Double?) {
        var applied = false
        if let gain, let id = overlayDisplayID {
            if gamma == nil { gamma = ExtraBrightnessGamma(display: id) }
            applied = gamma?.apply(gain: gain) ?? false
        } else {
            gamma?.restore()
        }
        if boosting != applied { boosting = applied }
    }
}

/// The gamma method's hold on the built-in display's curve. Each apply reads
/// the live curve back, because macOS puts the display's own curve back on
/// wake and another app can boost the same curve. macOS also restores the
/// curve when the process exits, even after a crash, so only turning the
/// boost off needs `restore()`.
private final class ExtraBrightnessGamma {
    private static let sampleCount = 256
    let display: CGDirectDisplayID
    /// The display's own curve at full precision, which `restore()` puts back.
    private var original: [[CGGammaValue]] = []
    /// The same curve at `sampleCount` entries, which the gain scales.
    private var baseline: [[CGGammaValue]] = []
    /// The gain on screen now, or nil while the curve is not this app's.
    private(set) var appliedGain: Float?

    init(display: CGDirectDisplayID) {
        self.display = display
    }

    /// Puts the baseline times `gain` on the display. A live curve that is
    /// not this app's is either the display's own, which becomes the new
    /// baseline, or another app's boost. That one is left alone, since
    /// writing over it would start a tug of war, and the next tick retries.
    func apply(gain: Double) -> Bool {
        guard let live = Self.read(display, capacity: Self.sampleCount) else { return false }
        let target = Float(gain)
        if let appliedGain, carries(live, gain: appliedGain) {
            if appliedGain == target { return true }
        } else if ExtraBrightnessSupport.isUnboostedGammaTable(live),
                  let full = Self.read(display, capacity: max(Int(CGDisplayGammaTableCapacity(display)),
                                                              Self.sampleCount)),
                  ExtraBrightnessSupport.isUnboostedGammaTable(full) {
            baseline = live
            original = full
        } else {
            appliedGain = nil
            return false
        }
        let scaled = baseline.map { channel in channel.map { $0 * target } }
        guard CGSetDisplayTransferByTable(display, UInt32(scaled[0].count), scaled[0], scaled[1],
                                          scaled[2]) == .success else { return false }
        appliedGain = target
        return true
    }

    /// Puts the display's own curve back if the live one is still this app's.
    func restore() {
        defer { appliedGain = nil }
        guard let gain = appliedGain, original.count == 3,
              let live = Self.read(display, capacity: Self.sampleCount), carries(live, gain: gain) else { return }
        _ = CGSetDisplayTransferByTable(display, UInt32(original[0].count), original[0], original[1], original[2])
    }

    private func carries(_ live: [[CGGammaValue]], gain: Float) -> Bool {
        guard let liveRed = live.first, let baseRed = baseline.first else { return false }
        return ExtraBrightnessSupport.gammaTableCarriesGain(live: liveRed, baseline: baseRed, gain: gain)
    }

    private static func read(_ display: CGDirectDisplayID, capacity: Int) -> [[CGGammaValue]]? {
        var red = [CGGammaValue](repeating: 0, count: capacity)
        var green = red
        var blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, UInt32(capacity), &red, &green, &blue, &count) == .success,
              count > 1 else { return nil }
        let length = Int(min(count, UInt32(capacity)))
        return [red, green, blue].map { Array($0.prefix(length)) }
    }
}
