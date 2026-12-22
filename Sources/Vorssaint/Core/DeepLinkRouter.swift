// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What a parsed link does, apart from the services that do it.
///
/// The policy lives here so it can be tested by counting calls: an unavailable
/// feature and a missing permission must reach none of the actions, a link
/// that opens nothing must not activate the app, and a deep link must never be
/// the thing that makes macOS ask for a permission.
struct DeepLinkRouter {
    struct Environment {
        var isAvailable: (AppFeature) -> Bool
        var screenRecordingIsGranted: () -> Bool
        var cameraIsGranted: () -> Bool
    }

    struct Actions {
        var openCommandBar: (String?) -> Void
        var openFeature: (AppFeature) -> Void
        var showClipboard: () -> Void
        var captureScreenshot: () -> Void
        var showScratchpad: () -> Void
        var showCamera: () -> Void
        var toggleKeepAwake: () -> Void
        var pickColor: () -> Void
        var captureText: () -> Void
        /// Closes the surfaces that hold the keyboard (the command bar and the
        /// scratchpad), so a capture selection can take it.
        var dismissKeyHolders: () -> Void
        var activate: () -> Void
    }

    let environment: Environment
    let actions: Actions

    func perform(_ link: DeepLink) {
        var presented = false
        switch link {
        case .commandBar(let query):
            guard environment.isAvailable(.commandBar) else { return }
            actions.openCommandBar(query)
            // The bar promises never to activate the app: its rows type and
            // paste into whatever was in front when it opened.
            return
        case .feature(let feature):
            guard environment.isAvailable(feature) else { return }
            // Settings opens its own window and activates the app on the way.
            actions.openFeature(feature)
            return
        case .clipboardHistory:
            guard environment.isAvailable(.clipboardHistory) else { return }
            actions.showClipboard()
            presented = true
        case .screenshot:
            guard environment.isAvailable(.screenshot),
                  environment.screenRecordingIsGranted() else { return }
            actions.dismissKeyHolders()
            actions.captureScreenshot()
            presented = true
        case .scratchpad:
            guard environment.isAvailable(.scratchpad) else { return }
            actions.showScratchpad()
            presented = true
        case .cameraPreview:
            guard environment.isAvailable(.cameraPreview),
                  environment.cameraIsGranted() else { return }
            actions.dismissKeyHolders()
            actions.showCamera()
            presented = true
        case .keepAwakeToggle:
            guard environment.isAvailable(.keepAwake) else { return }
            actions.toggleKeepAwake()
        case .colorPicker:
            guard environment.isAvailable(.colorPicker) else { return }
            actions.dismissKeyHolders()
            actions.pickColor()
            presented = true
        case .screenOCR:
            guard environment.isAvailable(.screenOCR),
                  environment.screenRecordingIsGranted() else { return }
            actions.dismissKeyHolders()
            actions.captureText()
            presented = true
        }
        // The panels order themselves front regardless, but the app has to be
        // in front for the keyboard to reach them when the link came from
        // another app.
        if presented { actions.activate() }
    }
}
