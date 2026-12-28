// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import CoreGraphics
import Foundation

/// Exercises the production snapshot collector with simulated AX replies.
/// WindowServer identifiers and remote window reads are the only test doubles.
enum SwitcherAccessibilitySnapshotTests {
    final class Window: NSObject {
        let id: CGWindowID?
        var attributes: [String: Any]
        var batchResult: AXError
        var batchValues: [Any]?
        var reads = 0
        var windowIDReads = 0
        var singleReads: [String: Int] = [:]
        var minimizeButton: Window?
        var afterBatchRead: (() -> Void)?
        var isApplication = false

        init(_ id: CGWindowID?, _ reading: Reader.WindowReading = .userFacing,
             attributes: [String: Any] = [:], batchResult: AXError = .success) {
            self.id = id
            self.batchResult = reading == .unanswered ? .cannotComplete : batchResult
            self.attributes = [
                kAXRoleAttribute as String: reading == .notUserFacing ? "AXButton" : "AXWindow",
                kAXSubroleAttribute as String: reading == .notUserFacing ? "AXUnknown" : "AXStandardWindow",
                "AXFullScreen": false,
                kAXMinimizedAttribute as String: false,
                kAXPositionAttribute as String: SwitcherAccessibilitySnapshotTests.pointValue(CGPoint(x: 20, y: 30)),
                kAXSizeAttribute as String: SwitcherAccessibilitySnapshotTests.sizeValue(CGSize(width: 600, height: 400)),
                kAXTitleAttribute as String: "Workspace"
            ].merging(attributes) { _, replacement in replacement }
        }
    }

    enum Reader {
        typealias AXUIElement = Window
        static let messagingTimeout: Float = 0.35
        static var windows: [Window] = []
        static var application: Window?
        static var main: Window?
        static var focused: Window?
        static var listResult: AXError = .success
        static var batchRequests: [[String]] = []
        static var batchOptions: [AXCopyMultipleAttributeOptions] = []
        static let elementType = CFGetTypeID(Window(nil))

        enum AXWindowResolver {
            static func windowID(for window: Window) -> CGWindowID? {
                window.windowIDReads += 1
                return window.id
            }
        }

        enum SpaceWindowBridge {
            static var excludedIDs: Set<CGWindowID> = []
            static func isExcludedFromWindowCycle(_ id: CGWindowID) -> Bool {
                excludedIDs.contains(id)
            }
        }

        static func AXUIElementCreateApplication(_ pid: pid_t) -> Window {
            let app = Window(nil, .notUserFacing)
            app.isApplication = true
            application = app
            return app
        }
        static func AXUIElementGetTypeID() -> CFTypeID { elementType }
        static func AXUIElementSetMessagingTimeout(_ window: Window, _ timeout: Float) {}
        static func AXUIElementCopyAttributeValue(_ window: Window, _ attribute: CFString,
                                                  _ value: inout CFTypeRef?) -> AXError {
            let name = attribute as String
            window.singleReads[name, default: 0] += 1
            if window.isApplication {
                if name == kAXWindowsAttribute as String {
                    value = windows as NSArray
                    return listResult
                }
                let result = name == kAXMainWindowAttribute as String ? main : focused
                value = result
                return result == nil ? .noValue : .success
            }
            if name == kAXMinimizeButtonAttribute as String {
                value = window.minimizeButton
                return window.minimizeButton == nil ? .noValue : .success
            }
            value = window.attributes[name] as AnyObject?
            return value == nil ? .attributeUnsupported : .success
        }

        static func AXUIElementCopyMultipleAttributeValues(_ window: Window, _ attributes: CFArray,
                                                           _ options: AXCopyMultipleAttributeOptions,
                                                           _ values: inout CFArray?) -> AXError {
            window.reads += 1
            let names = attributes as? [String] ?? []
            batchRequests.append(names)
            batchOptions.append(options)
            if window.batchResult == .success {
                values = (window.batchValues ?? names.map { window.attributes[$0] ?? NSNull() }) as CFArray
            }
            window.afterBatchRead?()
            return window.batchResult
        }
    }

    private static func pointValue(_ value: CGPoint) -> AXValue {
        var value = value
        return AXValueCreate(.cgPoint, &value)!
    }

    private static func sizeValue(_ value: CGSize) -> AXValue {
        var value = value
        return AXValueCreate(.cgSize, &value)!
    }

    private static func errorValue(_ error: AXError) -> AXValue {
        var error = error
        return AXValueCreate(.axError, &error)!
    }

    static func run(_ suite: TestSuite) {
        defer {
            Reader.windows = []
            Reader.application = nil
            Reader.main = nil
            Reader.focused = nil
            Reader.listResult = .success
            Reader.batchRequests = []
            Reader.batchOptions = []
            Reader.SpaceWindowBridge.excludedIDs = []
        }
        func snapshot(_ windows: [Window], bundleIdentifier: String? = nil, screenFrames: [CGRect] = [],
                      isCancelled: () -> Bool = { false }) -> Reader.AccessibilityWindowSnapshotList? {
            Reader.windows = windows
            return Reader.accessibilityWindows(for: 1, bundleIdentifier: bundleIdentifier,
                                                normalLevelWindowIDs: Set(windows.compactMap(\.id)),
                                                screenFrames: screenFrames, isCancelled: isCancelled)
        }
        func keeps(_ id: CGWindowID, in answer: Reader.AccessibilityWindowSnapshotList?,
                   excluded: Bool = false, onHiddenSpace: Bool = false, appHidden: Bool = false,
                   onScreen: Bool = false) -> Bool {
            return SwitcherSupport.keepsSurface(witness: answer?.witness(for: id), keepsUnmatched: {
                SwitcherSupport.keepsUnmatchedWindow(isOnHiddenSpace: onHiddenSpace,
                    isConfirmedHiddenAppWindow: appHidden, isExcludedFromWindowCycle: excluded,
                    isOrderedIn: onHiddenSpace ? true : nil, allowsUnverifiedHiddenSpace: answer?.ordered.isEmpty == true,
                    isOmittedWindow: onScreen && answer?.listOmitsOwnWindow == true
                        && answer?.rejectedWindowIDs.contains(id) == false)
            }, isExcludedFromWindowCycle: { excluded }, isLeftover: { false })
        }

        let described = Window(1, .userFacing)
        let unanswered = Window(nil, .unanswered)
        Reader.focused = unanswered
        let partial = snapshot([described, unanswered, Window(3, .notUserFacing)])
        suite.expect(partial?.everyWindowUnanswered == true && keeps(2, in: partial),
                     "an unresolved timed-out window stays visible beside a described sibling")
        suite.expect(keeps(1, in: partial) && !keeps(3, in: partial, excluded: true),
                     "the partial-answer fallback preserves described windows and rejects cycle-excluded helpers")

        Reader.focused = nil
        let resolved = snapshot([Window(1, .userFacing), Window(2, .unanswered), Window(3, .notUserFacing)])
        suite.expect(resolved?.everyWindowUnanswered == false && keeps(2, in: resolved)
                        && !keeps(3, in: resolved),
                     "resolved timeouts retain each sibling's rejection instead of broadening the fallback")
        let empty = snapshot([Window(nil, .unanswered)])
        suite.expect(empty?.everyWindowUnanswered == true && keeps(2, in: empty)
                        && !keeps(3, in: empty, excluded: true),
                     "a wholly unanswered snapshot keeps the same cycle-filtered fallback")
        let ordinary = snapshot([Window(1, .userFacing)])
        suite.expect(ordinary?.everyWindowUnanswered == false && keeps(1, in: ordinary)
                        && !keeps(2, in: ordinary),
                     "fully answered snapshots still reject unmatched current-space surfaces")
        // Finder can answer with an empty list and no error while two of its
        // windows are on screen and its focused window still resolves.
        Reader.main = Window(1)
        Reader.focused = Reader.main
        let omitted = snapshot([])
        suite.expect(keeps(1, in: omitted) && keeps(2, in: omitted, onScreen: true),
                     "an empty list beside a real focused window keeps the app's other visible window")
        suite.expect(!keeps(2, in: omitted) && !keeps(2, in: omitted, excluded: true, onScreen: true),
                     "an empty list brings back neither off-screen leftovers nor cycle-excluded helpers")
        let listed = snapshot([Window(1)])
        suite.expect(!keeps(2, in: listed, onScreen: true),
                     "a list that names a window still rejects an unmatched visible surface")
        Reader.main = nil
        Reader.focused = nil
        let windowless = snapshot([])
        suite.expect(windowless?.listIsEmpty == true && listed?.listIsEmpty == false,
                     "an empty list is told apart from one that names a window")
        suite.expect(!keeps(2, in: windowless, onScreen: true),
                     "an empty list without a main or focused window keeps its verdict")
        let panel = Window(3, attributes: [kAXSubroleAttribute as String: "AXFloatingWindow"])
        Reader.windows = [Window(1), panel, Window(4, .unanswered)]
        Reader.main = Reader.windows[0]
        Reader.focused = panel
        let classified = Reader.accessibilityWindows(for: 1, normalLevelWindowIDs: [1, 2, 3, 4],
                                                     screenFrames: [], isCancelled: { false })
        suite.expect(classified?.rejectedWindowIDs == [3] && classified?.unansweredIDs == [4],
                     "only the explicitly classified normal-level panel is vetoed beside an omitted CG window and a timed-out sibling")
        suite.expect(classified?.byID[1] != nil && classified?.focusedWindowID == nil && panel.windowIDReads == 1,
                     "a rejected focused panel supplies no source and leaves the separate main window unfocused")
        Reader.main = nil
        Reader.focused = nil
        let maximized = snapshot([Window(1)],
                                 screenFrames: [CGRect(x: 0, y: 0, width: 600, height: 400)])?.byID[1]
        suite.expect(maximized?.isFullscreen == true && maximized?.isNativeFullscreen == false,
                     "a screen-sized AX window keeps the frame hint separate from native fullscreen state")
        let fullscreen = snapshot([Window(1, attributes: ["AXFullScreen": true])])?.byID[1]
        suite.expect(fullscreen?.isFullscreen == true && fullscreen?.isNativeFullscreen == true,
                     "an AX fullscreen flag survives in both fullscreen metadata fields")

        // The early read answers the application level question for its app, so
        // the batch consumes that answer instead of asking the app again.
        let windows = [Window(1, .userFacing), Window(2, .unanswered),
                       Window(3, .notUserFacing), Window(4, .userFacing)]
        let direct = snapshot(windows)
        Reader.listResult = .cannotComplete
        Reader.windows = []
        let prefetched = WindowEnumeratorAccessibilityPrefetch<Window>.Query(
            windows: windows, error: .success)
        let early = Reader.accessibilityWindows(for: 1, normalLevelWindowIDs: [1, 2, 3],
                                                 screenFrames: [], isCancelled: { false },
                                                 prefetchedQuery: prefetched)
        suite.expect(early?.ordered.map(\.0) == [1, 4]
                        && Set(early?.byID.keys.map { $0 } ?? []) == Set(direct?.byID.keys.map { $0 } ?? [])
                        && early?.unansweredIDs == [2],
                     "a prefetched query preserves classified AX-only windows and unanswered siblings")
        suite.expect(keeps(2, in: early) && !keeps(3, in: early),
                     "prefetched window classification retains the same ghost-filtering fallback")
        Reader.listResult = .success
        Reader.windows = windows
        let failed = WindowEnumeratorAccessibilityPrefetch<Window>.Query(
            windows: nil, error: .cannotComplete)
        suite.expect(Reader.accessibilityWindows(for: 1, normalLevelWindowIDs: [1, 2, 3],
                                                 screenFrames: [], isCancelled: { false },
                                                 prefetchedQuery: failed) == nil,
                     "an unanswered prefetch is not retried as a second app query or replaced with unrelated windows")

        // Normal, fullscreen and minimized windows share the same one-read
        // path, including the metadata that used to be fetched a second time.
        Reader.batchRequests = []
        Reader.batchOptions = []
        let manyWindows = (1...48).map { (index: Int) -> Window in
            let attributes: [String: Any] = [
                kAXTitleAttribute as String: "Window \(index)",
                "AXFullScreen": index % 3 == 1,
                kAXMinimizedAttribute as String: index % 3 == 2
            ]
            return Window(CGWindowID(index), attributes: attributes)
        }
        Reader.main = manyWindows[0]
        Reader.focused = manyWindows[2]
        let many = snapshot(manyWindows)
        suite.expect(many?.focusedWindowID == manyWindows[2].id && manyWindows.allSatisfy { $0.windowIDReads == 1 }
                        && Reader.application?.singleReads == [kAXWindowsAttribute as String: 1,
                                                               kAXMainWindowAttribute as String: 1,
                                                               kAXFocusedWindowAttribute as String: 1],
                     "a separate focused window reuses its classified ID and the app's one focus read")
        suite.expect(many?.ordered.count == 48 && manyWindows.allSatisfy { $0.reads == 1 },
                     "48 normal, fullscreen and minimized windows each need only one attribute round trip")
        suite.expect(manyWindows.allSatisfy { $0.singleReads.isEmpty }
                        && Reader.batchRequests.count == 48
                        && Reader.batchRequests.allSatisfy {
                            Set($0) == Set([kAXRoleAttribute as String, kAXSubroleAttribute as String,
                                           "AXFullScreen", kAXMinimizedAttribute as String,
                                           kAXPositionAttribute as String, kAXSizeAttribute as String,
                                           kAXTitleAttribute as String]) && $0.count == 7
                        } && Reader.batchOptions.allSatisfy { $0.isEmpty },
                     "the shared read requests every snapshot field without stopping at an unsupported attribute")
        suite.expect(manyWindows.allSatisfy { window in
            guard let id = window.id, let entry = many?.byID[id] else { return false }
            return entry.title == "Window \(id)"
                && entry.frame == CGRect(x: 20, y: 30, width: 600, height: 400)
                && entry.isMinimized == (id % 3 == 2)
                && entry.isNativeFullscreen == (id % 3 == 1)
        }, "batch snapshots retain each window's title, frame, minimized and fullscreen state")

        let rejectedAlias = Window(3, .notUserFacing)
        Reader.main = rejectedAlias
        Reader.focused = rejectedAlias
        let duplicate = snapshot([Window(1), rejectedAlias, rejectedAlias])
        suite.expect(duplicate?.ordered.count == 1 && rejectedAlias.reads == 1,
                     "rejected aliases in the list, main and focused attributes are read only once")
        Reader.main = nil
        Reader.focused = nil

        let unsupportedFullscreen = Window(1, attributes: ["AXFullScreen": errorValue(.attributeUnsupported)])
        let missingOptional = Window(2, attributes: [
            "AXFullScreen": NSNull(),
            kAXPositionAttribute as String: NSNull(),
            kAXSizeAttribute as String: errorValue(.noValue),
            kAXTitleAttribute as String: errorValue(.cannotComplete)
        ])
        let optional = snapshot([unsupportedFullscreen, missingOptional])
        suite.expect(optional?.byID.count == 2 && optional?.byID[1]?.isNativeFullscreen == false
                        && optional?.byID[2]?.frame == nil && optional?.byID[2]?.title == "",
                     "unsupported, missing and timed-out optional fields do not reject a standard window")

        let subroleTimeout = Window(1, attributes: [kAXSubroleAttribute as String: errorValue(.cannotComplete)])
        let roleTimeout = Window(2, attributes: [
            kAXRoleAttribute as String: errorValue(.cannotComplete),
            kAXSubroleAttribute as String: NSNull()
        ])
        let subroleMissing = Window(3, attributes: [kAXSubroleAttribute as String: NSNull()])
        let partialErrors = snapshot([subroleTimeout, roleTimeout, subroleMissing])
        suite.expect(partialErrors?.unansweredIDs == [1, 2]
                        && partialErrors?.byID[3] != nil && keeps(1, in: partialErrors) && keeps(2, in: partialErrors),
                     "partial role and subrole timeouts remain unanswered while a missing subrole still accepts AXWindow")

        let independentFields = snapshot([
            Window(1, attributes: [
                "AXFullScreen": true,
                kAXRoleAttribute as String: errorValue(.cannotComplete),
                kAXSubroleAttribute as String: errorValue(.cannotComplete)
            ]),
            Window(2, attributes: [
                kAXMinimizedAttribute as String: true,
                kAXSubroleAttribute as String: errorValue(.cannotComplete)
            ]),
            Window(3, attributes: [kAXRoleAttribute as String: errorValue(.cannotComplete)]),
            Window(4, attributes: [
                "AXFullScreen": errorValue(.attributeUnsupported),
                kAXRoleAttribute as String: errorValue(.cannotComplete),
                kAXSubroleAttribute as String: "AXFullScreenWindow"
            ])
        ])
        suite.expect(independentFields?.byID.count == 4 && independentFields?.unansweredIDs.isEmpty == true
                        && independentFields?.byID[4]?.isNativeFullscreen == true,
                     "fullscreen, minimized and standard windows keep their independent classification evidence")

        let shortResponse = Window(1)
        shortResponse.batchValues = ["AXWindow", "AXStandardWindow"]
        let wrongTypes = Window(2, attributes: [
            "AXFullScreen": "unsupported",
            kAXMinimizedAttribute as String: NSNull(),
            kAXSizeAttribute as String: pointValue(CGPoint(x: 600, y: 400)),
            kAXTitleAttribute as String: NSNumber(value: 42)
        ])
        let malformed = snapshot([shortResponse, wrongTypes])
        suite.expect(malformed?.byID.count == 2 && malformed?.byID[1]?.title == ""
                        && malformed?.byID[1]?.frame == nil && malformed?.byID[2]?.frame == nil
                        && malformed?.byID[2]?.isMinimized == false && malformed?.byID[2]?.title == "",
                     "short or mistyped optional values keep safe metadata defaults without additional reads")

        // Feishu reports both surfaces at level zero with the same bounds, below
        // the menu bar. Only its workspace has standard chrome (issue #4428).
        let desktop = [CGRect(x: 0, y: 0, width: 1920, height: 1080)]
        let feishu = "com.electron.lark"
        let controls = [kAXCloseButtonAttribute as String, kAXMinimizeButtonAttribute as String,
                        kAXZoomButtonAttribute as String]
        let watermarkAttributes: [String: Any] = [
            kAXTitleAttribute as String: "WatermarkWidget",
            kAXSubroleAttribute as String: "AXUnknown",
            kAXPositionAttribute as String: pointValue(CGPoint(x: 0, y: 30)),
            kAXSizeAttribute as String: sizeValue(CGSize(width: 1920, height: 1050)),
            kAXMainAttribute as String: false,
            kAXCloseButtonAttribute as String: errorValue(.noValue),
            kAXMinimizeButtonAttribute as String: errorValue(.noValue),
            kAXZoomButtonAttribute as String: errorValue(.noValue)
        ]
        func watermark(_ overrides: [String: Any] = [:]) -> Window {
            Window(1, attributes: watermarkAttributes.merging(overrides) { _, replacement in replacement })
        }
        let workspace = Window(2, attributes: watermarkAttributes.merging([
            kAXTitleAttribute as String: "飞书", kAXSubroleAttribute as String: "AXStandardWindow",
            kAXMainAttribute as String: true, kAXCloseButtonAttribute as String: Window(nil),
            kAXMinimizeButtonAttribute as String: Window(nil), kAXZoomButtonAttribute as String: Window(nil)
        ]) { _, replacement in replacement })
        Reader.main = workspace
        Reader.focused = workspace
        for bundle in [feishu, "com.larksuite.larkApp", "com.bytedance.macos.feishu", "com.larksuite.macos.lark"] {
            let helper = watermark()
            let answer = snapshot([helper, workspace], bundleIdentifier: bundle, screenFrames: desktop)
            suite.expect(answer?.ordered.map(\.id) == [2] && answer?.byID[2]?.title == "飞书"
                            && answer?.byID[2]?.frame == CGRect(x: 0, y: 30, width: 1920, height: 1050)
                            && answer?.byID[2]?.isFullscreen == false && answer?.focusedWindowID == 2
                            && answer?.overlayWindowIDs == [1] && answer?.rejectedWindowIDs == [1]
                            && !keeps(1, in: answer) && keeps(2, in: answer),
                         "\(bundle) keeps the workspace and filters its named WatermarkWidget (issue #4428)")
            suite.expect(helper.reads == 1 && helper.singleReads.isEmpty,
                         "checking the watermark controls needs no second AX round trip")
        }

        let otherSpace = snapshot([watermark(), workspace], bundleIdentifier: feishu, screenFrames: desktop)
        suite.expect(keeps(3, in: otherSpace, onHiddenSpace: true) && keeps(3, in: otherSpace, appHidden: true)
                        && !keeps(1, in: otherSpace, onHiddenSpace: true) && !keeps(1, in: otherSpace, appHidden: true),
                     "both hidden-window fallbacks still admit omitted windows and veto a confirmed watermark")
        let partialWatermark = snapshot([watermark(), Window(nil, .unanswered), workspace],
                                        bundleIdentifier: feishu, screenFrames: desktop)
        suite.expect(partialWatermark?.everyWindowUnanswered == true && keeps(3, in: partialWatermark)
                        && !keeps(1, in: partialWatermark) && keeps(2, in: partialWatermark),
                     "an unrelated timeout without a WindowServer ID cannot restore the confirmed watermark")

        let interactiveWindows = [watermark([kAXTitleAttribute as String: "Meeting"]),
                                  watermark([kAXMainAttribute as String: true])]
            + controls.map { watermark([$0: Window(nil)]) }
        for window in interactiveWindows {
            let answer = snapshot([window, workspace], bundleIdentifier: feishu, screenFrames: desktop)
            suite.expect(answer?.byID[1] != nil && answer?.overlayWindowIDs.isEmpty == true,
                         "ordinary Feishu titles, main windows and any window button preserve a real window")
        }
        for bundle in [nil, "com.example.player", "com.electron.lark.helper"] as [String?] {
            let answer = snapshot([watermark(), workspace], bundleIdentifier: bundle, screenFrames: desktop)
            suite.expect(answer?.byID[1] != nil && answer?.overlayWindowIDs.isEmpty == true,
                         "a window named WatermarkWidget from an unknown or unrelated owner remains switchable")
        }
        for attribute in [kAXTitleAttribute as String, kAXMainAttribute as String] + controls {
            let slow = watermark([attribute: errorValue(.cannotComplete)])
            let answer = snapshot([slow, workspace], bundleIdentifier: feishu, screenFrames: desktop)
            suite.expect(answer?.unansweredIDs == [1] && keeps(1, in: answer) && answer?.overlayWindowIDs.isEmpty == true
                            && answer?.rejectedWindowIDs.isEmpty == true,
                         "a timed-out \(attribute) cannot prove that a Feishu window is a watermark")
        }

        let named = watermark()
        Reader.focused = named
        let focused = snapshot([named, workspace], bundleIdentifier: feishu, screenFrames: desktop)
        suite.expect(focused?.byID[1] != nil && focused?.focusedWindowID == 1,
                     "the app's focused window remains switchable even with the watermark signature")
        Reader.focused = nil
        Reader.main = named
        let main = snapshot([named, workspace], bundleIdentifier: feishu, screenFrames: desktop)
        suite.expect(main?.byID[1] != nil && main?.overlayWindowIDs.isEmpty == true,
                     "the app's main window remains switchable even with the watermark signature")
        // The walk keeps the same exception for a surface this list left out,
        // so the answer carries the ids of the app's main and focused window.
        suite.expect(focused?.appNamedWindowIDs == [1, 2] && main?.appNamedWindowIDs == [1],
                     "the answer names the app's main and focused window for the walk")
        Reader.main = nil
        let alone = snapshot([named], bundleIdentifier: feishu, screenFrames: desktop)
        suite.expect(alone?.ordered.map(\.id) == [1] && alone?.overlayWindowIDs.isEmpty == true,
                     "a watermark candidate stays selectable when the app offered no other window")

        let player = Window(1, attributes: [
            kAXSubroleAttribute as String: "AXUnknown", kAXTitleAttribute as String: "",
            kAXMainAttribute as String: false, kAXPositionAttribute as String: pointValue(.zero),
            kAXSizeAttribute as String: sizeValue(desktop[0].size)
        ])
        let library = Window(2, attributes: [kAXTitleAttribute as String: "Player Library"])
        Reader.main = library
        Reader.focused = library
        let playback = snapshot([player, library], bundleIdentifier: "com.example.player", screenFrames: desktop)
        suite.expect(playback?.ordered.map(\.id) == [1, 2] && playback?.focusedWindowID == 2
                        && playback?.byID[1]?.isFullscreen == true && playback?.overlayWindowIDs.isEmpty == true,
                     "an untitled buttonless player remains switchable while its library has focus")
        Reader.main = nil
        Reader.focused = nil
        Reader.SpaceWindowBridge.excludedIDs = [1]
        let excludedAlone = snapshot([player], screenFrames: desktop)
        suite.expect(excludedAlone?.byID[1] == nil && excludedAlone?.rejectedWindowIDs == [1],
                     "a lone screen-sized surface explicitly excluded from window cycling stays out")
        Reader.SpaceWindowBridge.excludedIDs = []

        // A window parked on another desktop is missing from the app's list,
        // so the walk reads its own element with the same rule (issue #4959).
        func readsAsOverlay(_ window: Window, bundle: String? = feishu, normalLevel: Bool = true) -> Bool {
            Reader.isWatermarkOverlay(window, id: 1, bundleIdentifier: bundle,
                                      normalLevelWindowIDs: normalLevel ? [1] : [], screenFrames: desktop,
                                      isCancelled: { false })
        }
        let parkedWatermark = watermark()
        suite.expect(readsAsOverlay(parkedWatermark) && parkedWatermark.reads == 1
                        && parkedWatermark.singleReads.isEmpty,
                     "a parked watermark reads as an overlay through its own element, in one batched read")
        let realWindows = interactiveWindows + [
            watermark([kAXTitleAttribute as String: ""]),
            watermark([kAXTitleAttribute as String: "", kAXPositionAttribute as String: pointValue(.zero),
                       kAXSizeAttribute as String: sizeValue(desktop[0].size)]),
            watermark(["AXFullScreen": true]),
            watermark([kAXSubroleAttribute as String: "AXFullScreenWindow"]),
            watermark([kAXMinimizedAttribute as String: true]),
            watermark([kAXSubroleAttribute as String: "AXStandardWindow"]),
            watermark([kAXSubroleAttribute as String: "AXDialog"])
        ]
        suite.expect(realWindows.allSatisfy { !readsAsOverlay($0) },
                     "titled, main, buttoned, untitled, frameless, full-screen, minimized and described windows never read as overlays")
        suite.expect(!readsAsOverlay(watermark(), bundle: nil) && !readsAsOverlay(watermark(), bundle: "com.example.player")
                        && !readsAsOverlay(watermark(), bundle: "com.electron.lark.helper"),
                     "another owner's window with the watermark's signature never reads as an overlay")
        suite.expect(!readsAsOverlay(watermark(), normalLevel: false),
                     "a surface above the normal window level keeps its existing treatment")
        Reader.SpaceWindowBridge.excludedIDs = [1]
        suite.expect(!readsAsOverlay(watermark()), "a surface excluded from window cycling is left to that rule")
        Reader.SpaceWindowBridge.excludedIDs = []
        let slowReads = ([kAXTitleAttribute as String, kAXMainAttribute as String] + controls)
            .map { watermark([$0: errorValue(.cannotComplete)]) } + [Window(1, .unanswered)]
        suite.expect(slowReads.allSatisfy { !readsAsOverlay($0) },
                     "a parked window whose read timed out is not confirmed as an overlay")

        let hung = Window(1, .unanswered)
        Reader.focused = hung
        let hungAnswer = snapshot([hung])
        suite.expect(hungAnswer?.unansweredIDs == [1] && hung.reads == 1 && hung.singleReads.isEmpty,
                     "a failed batch remains unanswered without repeating individual attribute timeouts")
        Reader.focused = nil

        let dialog = Window(1, attributes: [kAXSubroleAttribute as String: "AXDialog"])
        dialog.minimizeButton = Window(nil, attributes: [kAXEnabledAttribute as String: true])
        let alert = Window(2, attributes: [kAXSubroleAttribute as String: "AXDialog"])
        let dialogs = snapshot([dialog, alert])
        suite.expect(dialogs?.byID[1] != nil && dialogs?.byID[2] == nil
                        && dialog.reads == 1 && dialog.singleReads[kAXMinimizeButtonAttribute as String] == 1
                        && dialog.minimizeButton?.singleReads[kAXEnabledAttribute as String] == 1,
                     "normal-level dialogs still require a working minimize button after their shared attribute read")

        // Premiere Pro 2026 names its project window a layout area that reads as a dialog.
        func layoutArea(_ id: CGWindowID, minimizable: Bool, minimized: Bool = false) -> Window {
            let window = Window(id, attributes: [kAXRoleAttribute as String: "AXLayoutArea",
                                                 kAXSubroleAttribute as String: "AXDialog",
                                                 kAXMinimizedAttribute as String: minimized])
            if minimizable {
                window.minimizeButton = Window(nil, attributes: [kAXEnabledAttribute as String: true])
            }
            return window
        }
        let premiere = "com.adobe.PremierePro.26"
        let project = snapshot([layoutArea(1, minimizable: true), layoutArea(2, minimizable: false)],
                               bundleIdentifier: premiere)
        suite.expect(project?.ordered.map(\.id) == [1] && project?.rejectedWindowIDs == [2],
                     "a media app's minimizable layout area is its project window, and its dialogs stay out")
        let parked = snapshot([layoutArea(1, minimizable: false, minimized: true)], bundleIdentifier: premiere)
        suite.expect(parked?.byID[1]?.isMinimized == true,
                     "a media app's minimized layout area stays listed")
        let foreign = snapshot([layoutArea(1, minimizable: true), Window(2)],
                               bundleIdentifier: "com.example.editor")
        suite.expect(foreign?.ordered.map(\.id) == [2],
                     "a layout area from an unrelated app is not read as a window")

        // The reported case (issue #2231): the project window is the app's
        // only window and the one it names as main and focused. An answer
        // that leaves it out vetoes the app's own surface as a stale ghost.
        let lone = layoutArea(1, minimizable: true)
        Reader.main = lone
        Reader.focused = lone
        let editor = snapshot([lone], bundleIdentifier: premiere)
        suite.expect(editor?.ordered.map(\.id) == [1] && editor?.focusedWindowID == 1 && keeps(1, in: editor)
                        && editor?.byID[1]?.title == "Workspace" && editor?.rejectedWindowIDs.isEmpty == true
                        && lone.reads == 1,
                     "a media app whose only window is a layout area keeps it as its focused switch target")
        for bundle in [nil, "com.example.editor", "com.adobe.Photoshop", feishu] as [String?] {
            let other = layoutArea(1, minimizable: true)
            Reader.main = other
            Reader.focused = other
            let answer = snapshot([other], bundleIdentifier: bundle)
            suite.expect(answer?.ordered.isEmpty == true && !keeps(1, in: answer)
                            && other.singleReads[kAXMinimizeButtonAttribute as String] == nil,
                         "the same lone layout area from an unknown or unrelated app stays out, with no button read")
        }
        Reader.main = nil
        Reader.focused = nil

        // Surfaces of the same app that only resemble the project window.
        func lookalike(_ id: CGWindowID, role: String = "AXLayoutArea", subrole: String = "AXDialog",
                       minimized: Bool = false, buttonEnabled: Bool = true) -> Window {
            let window = Window(id, attributes: [kAXRoleAttribute as String: role,
                                                 kAXSubroleAttribute as String: subrole,
                                                 kAXMinimizedAttribute as String: minimized])
            window.minimizeButton = Window(nil, attributes: [kAXEnabledAttribute as String: buttonEnabled])
            return window
        }
        let floatingLevel = lookalike(2)
        let auxiliary = [layoutArea(1, minimizable: true), floatingLevel,
                         lookalike(3, buttonEnabled: false), lookalike(4),
                         lookalike(5, subrole: "AXSystemDialog"), lookalike(6, subrole: "AXSystemFloatingWindow"),
                         lookalike(7, role: "AXGroup"), lookalike(8, role: "AXGroup", minimized: true),
                         lookalike(9, role: "AXScrollArea", subrole: "AXSystemDialog")]
        Reader.windows = auxiliary
        Reader.SpaceWindowBridge.excludedIDs = [4]
        let crowded = Reader.accessibilityWindows(for: 1, bundleIdentifier: premiere,
                                                  normalLevelWindowIDs: [1, 3, 4, 5, 6, 7, 8, 9],
                                                  screenFrames: [], isCancelled: { false })
        suite.expect(crowded?.ordered.map(\.id) == [1] && crowded?.rejectedWindowIDs == [2, 3, 4, 5, 6],
                     "a media app's layout areas above the normal level, without a working minimize button, "
                        + "kept out of window cycling or described as system surfaces stay out")
        suite.expect(floatingLevel.singleReads[kAXMinimizeButtonAttribute as String] == nil
                        && (2...9).allSatisfy { !keeps(CGWindowID($0), in: crowded, excluded: $0 == 4) },
                     "no look-alike of a media app's project window comes back through the unmatched fallback")
        suite.expect(auxiliary[6...].allSatisfy { $0.windowIDReads == 0 },
                     "a media app's other roles are never read as windows, minimized or not")
        Reader.SpaceWindowBridge.excludedIDs = []

        suite.expect(Reader.accessibilityWindows(for: 1, normalLevelWindowIDs: [], screenFrames: [],
                                                isCancelled: { true }) == nil,
                     "a cancelled snapshot does not publish a partial answer")
        var cancelled = false
        let cancelDuringRead = Window(1)
        let unread = Window(2)
        cancelDuringRead.afterBatchRead = { cancelled = true }
        let cancelledAnswer = snapshot([cancelDuringRead, unread], isCancelled: { cancelled })
        suite.expect(cancelledAnswer == nil && cancelDuringRead.reads == 1 && unread.reads == 0,
                     "cancellation during a batch stops later windows and never publishes a partial snapshot")
        Reader.listResult = .cannotComplete
        suite.expect(snapshot([]) == nil, "an unanswered app keeps its existing no-snapshot path")
    }
}
