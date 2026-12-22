// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DeepLinkTests {
    private final class Effects {
        var calls: [String] = []
    }

    /// A router whose closures record instead of opening anything. `available`
    /// defaults to every feature so a test only names what it withholds.
    private static func router(_ effects: Effects,
                               available: Set<AppFeature> = Set(AppFeature.allCases),
                               screenRecording: Bool = true,
                               camera: Bool = true) -> DeepLinkRouter {
        DeepLinkRouter(
            environment: DeepLinkRouter.Environment(
                isAvailable: { available.contains($0) },
                screenRecordingIsGranted: { screenRecording },
                cameraIsGranted: { camera }),
            actions: DeepLinkRouter.Actions(
                openCommandBar: { effects.calls.append("commandBar:\($0 ?? "nil")") },
                openFeature: { effects.calls.append("feature:\($0.rawValue)") },
                showClipboard: { effects.calls.append("clipboard") },
                captureScreenshot: { effects.calls.append("screenshot") },
                showScratchpad: { effects.calls.append("scratchpad") },
                showCamera: { effects.calls.append("camera") },
                toggleKeepAwake: { effects.calls.append("keepAwake") },
                pickColor: { effects.calls.append("colorPicker") },
                captureText: { effects.calls.append("ocr") },
                dismissKeyHolders: { effects.calls.append("dismissKeyHolders") },
                activate: { effects.calls.append("activate") }))
    }

    static func run(_ suite: TestSuite) {
        func link(_ string: String) -> DeepLink? { DeepLink.parse(string) }

        // MARK: Routes the app promises

        suite.expect(DeepLink.scheme == "vorssaint",
                     "the shipped build parses vorssaint://, tests are not compiled as the Developer build")
        suite.expect(link("vorssaint://command-bar") == .commandBar(query: nil),
                     "the bare command-bar link opens the bar with no query")
        suite.expect(link("vorssaint://command-bar?q=hello%20world") == .commandBar(query: "hello world"),
                     "a percent-encoded query is decoded once")
        suite.expect(link("vorssaint://command-bar?q=%D0%BF%D1%80%D0%B8%D0%B2%D0%B5%D1%82")
                        == .commandBar(query: "привет"),
                     "a Cyrillic query arrives intact")
        suite.expect(link("vorssaint://command-bar?q=a+b") == .commandBar(query: "a+b"),
                     "a plus in a custom-scheme query is a literal plus")
        suite.expect(link("vorssaint://command-bar?q=a%2520b") == .commandBar(query: "a%20b"),
                     "the query is decoded exactly once, so an escaped percent stays text")
        suite.expect(link("vorssaint://command-bar?q=") == .commandBar(query: nil),
                     "an empty q is no query at all")
        suite.expect(link("VORSSAINT://COMMAND-BAR") == .commandBar(query: nil),
                     "scheme and host are matched case-insensitively")
        suite.expect(link("vorssaint:///command-bar") == nil,
                     "a link with no host is refused instead of guessed")
        suite.expect(link("vorssaint://command-bar//") == .commandBar(query: nil),
                     "trailing slashes do not change the route")
        suite.expect(link("vorssaint://command-bar?q=hello#frag") == .commandBar(query: "hello"),
                     "a fragment routes nowhere: the link still asks for the same surface")

        suite.expect(link("vorssaint://feature/clipboardHistory") == .feature(.clipboardHistory),
                     "feature ids are the AppFeature raw values")
        suite.expect(link("vorssaint://feature/clipboard%48istory") == .feature(.clipboardHistory),
                     "a percent-encoded feature id decodes to the same feature")
        suite.expect(link("vorssaint://feature//scratchpad/") == .feature(.scratchpad),
                     "extra slashes around the feature id are ignored")
        suite.expect(link("vorssaint://feature/notAFeature") == nil,
                     "an unknown feature id is not a link")
        suite.expect(link("vorssaint://feature") == nil,
                     "feature without an id is not a link")
        suite.expect(link("vorssaint://feature/../../command-bar") == nil,
                     "dot segments cannot rewrite the route")

        suite.expect(link("vorssaint://clipboard") == .clipboardHistory, "clipboard route")
        suite.expect(link("vorssaint://screenshot") == .screenshot, "screenshot route")
        suite.expect(link("vorssaint://scratchpad") == .scratchpad, "scratchpad route")
        suite.expect(link("vorssaint://camera") == .cameraPreview, "camera route")
        suite.expect(link("vorssaint://keep-awake/toggle") == .keepAwakeToggle, "keep-awake toggle route")
        suite.expect(link("vorssaint://color-picker") == .colorPicker, "color picker route")
        suite.expect(link("vorssaint://ocr") == .screenOCR, "OCR route")
        suite.expect(link("vorssaint://keep-awake") == nil,
                     "keep-awake needs its explicit toggle")

        // MARK: Input the parser refuses

        suite.expect(link("https://example.com") == nil, "another scheme is not this app's")
        suite.expect(link("vorssaint-new-file://anything") == nil,
                     "Finder New File's scheme stays with its own service")
        suite.expect(link("vorssaint://open?url=https://example.com") == nil,
                     "there is no route that opens arbitrary URLs")
        suite.expect(link("vorssaint://user@command-bar") == nil, "userinfo is refused")
        suite.expect(link("vorssaint://:secret@command-bar") == nil, "a password is refused")
        suite.expect(link("vorssaint://command-bar:8080") == nil, "a port is refused")
        suite.expect(link("vorssaint://command%2Dbar") == nil,
                     "a percent-encoded host is refused rather than decoded into a route")
        suite.expect(link("vorssaint://command-bar%2Fclipboard") == nil,
                     "a decoded slash cannot invent a path")
        suite.expect(link("vorssaint://command-bar?q=a%00b") == nil,
                     "a NUL in the query is malformed")
        suite.expect(link("vorssaint://command-bar?q=a&q=b") == nil,
                     "two q values are ambiguous")
        suite.expect(link("vorssaint://command-bar?q=" + String(repeating: "a", count: DeepLink.maximumQueryLength + 1)) == nil,
                     "a query longer than the field can take is refused")
        suite.expect(link("vorssaint://command-bar?q=" + String(repeating: "a", count: DeepLink.maximumQueryLength))
                        == .commandBar(query: String(repeating: "a", count: DeepLink.maximumQueryLength)),
                     "the longest useful query is accepted")
        suite.expect(link("vorssaint://clipboard?x=" + String(repeating: "a", count: DeepLink.maximumURLLength)) == nil,
                     "a link longer than the limit is refused before parsing further")

        // MARK: Router effects

        if let screenshot = link("vorssaint://screenshot") {
            let effects = Effects()
            router(effects, available: []).perform(screenshot)
            suite.expect(effects.calls.isEmpty,
                         "an uninstalled feature does nothing and does not activate the app")

            let denied = Effects()
            router(denied, screenRecording: false).perform(screenshot)
            suite.expect(denied.calls.isEmpty,
                         "without Screen Recording a link asks for nothing, not even the keyboard")

            let allowed = Effects()
            router(allowed).perform(screenshot)
            suite.expect(allowed.calls == ["dismissKeyHolders", "screenshot", "activate"],
                         "a capture closes the key holders first, then opens and comes forward")
        } else {
            suite.expect(false, "screenshot link parses")
        }

        if let ocr = link("vorssaint://ocr") {
            let denied = Effects()
            router(denied, screenRecording: false).perform(ocr)
            suite.expect(denied.calls.isEmpty, "OCR without Screen Recording is a silent no-op")

            let allowed = Effects()
            router(allowed).perform(ocr)
            suite.expect(allowed.calls == ["dismissKeyHolders", "ocr", "activate"], "OCR opens the selection")
        } else {
            suite.expect(false, "OCR link parses")
        }

        if let camera = link("vorssaint://camera") {
            let denied = Effects()
            router(denied, camera: false).perform(camera)
            suite.expect(denied.calls.isEmpty, "camera without its grant never opens a system prompt")

            let allowed = Effects()
            router(allowed).perform(camera)
            suite.expect(allowed.calls == ["dismissKeyHolders", "camera", "activate"], "camera preview opens")
        } else {
            suite.expect(false, "camera link parses")
        }

        if let bar = link("vorssaint://command-bar?q=hello") {
            let effects = Effects()
            router(effects).perform(bar)
            suite.expect(effects.calls == ["commandBar:hello"],
                         "the bar opens with its query and never activates the app")

            let off = Effects()
            router(off, available: [.screenshot]).perform(bar)
            suite.expect(off.calls.isEmpty, "an uninstalled command bar ignores the link")
        } else {
            suite.expect(false, "command-bar link parses")
        }

        if let feature = link("vorssaint://feature/scratchpad") {
            let effects = Effects()
            router(effects).perform(feature)
            suite.expect(effects.calls == ["feature:scratchpad"],
                         "the feature route opens Settings, which brings the app forward itself")

            let off = Effects()
            router(off, available: []).perform(feature)
            suite.expect(off.calls.isEmpty, "an unavailable feature has no page to open")
        } else {
            suite.expect(false, "feature link parses")
        }

        if let clipboard = link("vorssaint://clipboard") {
            let effects = Effects()
            router(effects).perform(clipboard)
            suite.expect(effects.calls == ["clipboard", "activate"], "clipboard history opens")

            let off = Effects()
            router(off, available: []).perform(clipboard)
            suite.expect(off.calls.isEmpty, "an uninstalled clipboard opens nothing")
        } else {
            suite.expect(false, "clipboard link parses")
        }

        if let keepAwake = link("vorssaint://keep-awake/toggle") {
            let effects = Effects()
            router(effects).perform(keepAwake)
            suite.expect(effects.calls == ["keepAwake"], "keep-awake toggles without opening a window")

            let off = Effects()
            router(off, available: []).perform(keepAwake)
            suite.expect(off.calls.isEmpty, "an uninstalled keep-awake is not toggled by a link")
        } else {
            suite.expect(false, "keep-awake/toggle link parses")
        }

        if let scratchpad = link("vorssaint://scratchpad") {
            let off = Effects()
            router(off, available: []).perform(scratchpad)
            suite.expect(off.calls.isEmpty,
                         "an uninstalled scratchpad opens nothing and does not activate the app")
        } else {
            suite.expect(false, "scratchpad link parses")
        }

        if let color = link("vorssaint://color-picker") {
            let effects = Effects()
            router(effects).perform(color)
            suite.expect(effects.calls == ["dismissKeyHolders", "colorPicker", "activate"],
                         "the color picker closes the key holders and opens its loupe")

            let off = Effects()
            router(off, available: []).perform(color)
            suite.expect(off.calls.isEmpty,
                         "an uninstalled color picker opens nothing and does not activate the app")
        } else {
            suite.expect(false, "color-picker link parses")
        }

        // MARK: The bundle contract

        let plist = (try? Data(contentsOf: URL(fileURLWithPath: "Resources/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let urlTypes = plist?["CFBundleURLTypes"] as? [[String: Any]]
        suite.expect(urlTypes?.count == 2, "the bundle declares both the Finder New File and deep-link schemes")
        suite.expect(urlTypes?.first?["CFBundleURLSchemes"] as? [String] == ["vorssaint-new-file"],
                     "Finder New File keeps the plist index build.sh rewrites")
        suite.expect(urlTypes?.dropFirst().first?["CFBundleURLSchemes"] as? [String] == ["vorssaint"],
                     "the deep-linking scheme is vorssaint")
        suite.expect(urlTypes?.dropFirst().first?["CFBundleTypeRole"] as? String == "Viewer",
                     "the app views a deep link instead of editing anything")
        suite.expect(urlTypes?.dropFirst().first?["CFBundleURLName"] as? String == "com.vorssaint.utils.deeplink",
                     "the deep-link type has its own stable identity")

        let buildScript = (try? String(contentsOfFile: "build.sh", encoding: .utf8)) ?? ""
        suite.expect(buildScript.contains("CFBundleURLTypes:1:CFBundleURLSchemes:0 vorssaint-dev"),
                     "the Developer build rewrites the deep-link scheme by index, not the Finder New File one")
        suite.expect(buildScript.contains("Sources/Vorssaint/Core/DeepLink.swift"),
                     "the test build compiles the parser")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.pendingDeepLinks] == nil,
                     "a link waiting for its launch is machine state, not a setting or settings-backup entry")

        // One Apple event handler is enough: AppKit's own application(_:open:)
        // is what Finder New File relies on, and a second kAEGetURL handler
        // would replace it.
        let delegate = (try? String(contentsOfFile: "Sources/Vorssaint/App/AppDelegate.swift",
                                    encoding: .utf8)) ?? ""
        suite.expect(!delegate.contains("kAEGetURL"),
                     "deep links ride application(_:open:) instead of replacing AppKit's URL handler")
        suite.expect(delegate.contains("DeepLink(url: url)") && delegate.contains("FinderNewFileService.handleOpenURLs(otherURLs)"),
                     "unrecognized schemes still reach Finder New File")

        // Both command-bar links take the query-taking entry point, so a repeat
        // with nothing typed focuses the open bar instead of reopening it and
        // clearing the field.
        suite.expect(delegate.contains("CommandBarService.shared.show(query: query)")
                && !delegate.contains("CommandBarService.shared.show()"),
                     "the delegate opens the bar only through show(query:), which does not reset an open bar")

        let service = (try? String(contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarService.swift",
                                   encoding: .utf8)) ?? ""
        let showQuery = service.components(separatedBy: "func show(query: String?) {")
            .dropFirst().first?
            .components(separatedBy: "\n    private func ").first ?? ""
        let leavesOverlay = showQuery.range(of: "leaveOverlayForSearch()")
        let leavesCategory = showQuery.range(of: "setCategory(nil)")
        let fillsField = showQuery.range(of: "self.query = query")
        suite.expect(leavesOverlay != nil && leavesCategory != nil && fillsField != nil
                && leavesOverlay!.lowerBound < leavesCategory!.lowerBound
                && leavesCategory!.lowerBound < fillsField!.lowerBound,
                     "a link's text leaves the card, then the category, before it fills the field")
        let leaveOverlay = service.components(separatedBy: "func leaveOverlayForSearch() {")
            .dropFirst().first?
            .components(separatedBy: "\n    private func ").first ?? ""
        suite.expect(leaveOverlay.contains("while mode != .search")
                && leaveOverlay.contains("stepBack()")
                && !leaveOverlay.contains("mode = .search"),
                     "the deep-link exit walks Esc's own cleanup instead of repeating the mode resets")
    }
}
