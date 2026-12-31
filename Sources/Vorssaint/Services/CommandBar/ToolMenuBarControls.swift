// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// The app's tools as menu bar items. A click does what the tool's Command
/// Bar row does, so what it checks or asks first stays in one place. A tool
/// that lives on a Settings page of its own opens that page, and the camera
/// hangs from its button. A second click closes what the first one opened.
struct ToolMenuBarControls: MenuBarControlProvider {
    private enum Target {
        case commandBarRow
        case page(SettingsPage)
        case commandBar
        case cameraMirror
    }

    private struct Tool {
        let id: String
        let feature: AppFeature
        let symbolName: String
        var target = Target.commandBarRow
        /// Nil for a tool that goes by its feature's name.
        var title: (() -> String)?
        /// For a tool with a window of its own, which the row only opens.
        var toggle: (() -> Void)?
    }

    private static let tools: [Tool] = [
        Tool(id: "action.screenshot", feature: .screenshot, symbolName: "camera.viewfinder"),
        Tool(id: "action.scrollingScreenshot", feature: .screenshot, symbolName: "rectangle.stack",
             title: { FeatureStrings.screenshot(L10n.shared.language).scrollingCaptureTitle }),
        Tool(id: "action.screenRecorder", feature: .screenRecorder, symbolName: "record.circle"),
        Tool(id: "action.screenOCR", feature: .screenOCR, symbolName: "text.viewfinder"),
        Tool(id: "action.screenQR", feature: .screenOCR, symbolName: "qrcode",
             title: { L10n.shared.s.qrScanName }),
        Tool(id: "action.colorPicker", feature: .colorPicker, symbolName: "eyedropper"),
        Tool(id: "action.clipboardWindow", feature: .clipboardHistory, symbolName: "doc.on.clipboard",
             toggle: { ClipboardHistoryService.shared.toggleHistoryWindow() }),
        Tool(id: "action.snippetLibrary", feature: .textSnippets, symbolName: "text.append",
             title: { FeatureStrings.snippets(L10n.shared.language).libraryTitle },
             toggle: { SnippetLibraryService.shared.toggle() }),
        Tool(id: "action.scratchpad", feature: .scratchpad, symbolName: "note.text",
             toggle: { ScratchpadService.shared.toggle(focusesFirst: false) }),
        Tool(id: "action.cameraPreview", feature: .cameraPreview, symbolName: "web.camera", target: .cameraMirror),
        Tool(id: "action.shelf", feature: .shelf, symbolName: "tray.full",
             toggle: { ShelfService.shared.toggle() }),
        Tool(id: "action.pastePlain", feature: .pastePlain, symbolName: "doc.plaintext"),
        Tool(id: "action.cleanURL", feature: .urlCleaner, symbolName: "link",
             title: { FeatureStrings.commandBar(L10n.shared.language).actionCleanURL }),
        Tool(id: "action.cleaningMode", feature: .cleaningMode, symbolName: "bubbles.and.sparkles"),
        Tool(id: "action.quickLauncher", feature: .quickLauncher, symbolName: "square.grid.3x3",
             toggle: { QuickLauncherService.shared.toggle() }),
        Tool(id: "open.commandBar", feature: .commandBar, symbolName: "command", target: .commandBar),
        Tool(id: "action.cleaner", feature: .cleaner, symbolName: "sparkle"),
        Tool(id: "action.uninstaller", feature: .uninstaller, symbolName: "trash"),
        Tool(id: "action.appUpdates", feature: .appUpdates, symbolName: "arrow.down.app"),
        Tool(id: "open.homebrew", feature: .homebrew, symbolName: "shippingbox", target: .page(.homebrew)),
        Tool(id: "open.media", feature: .mediaTools, symbolName: "photo.on.rectangle.angled", target: .page(.media)),
        Tool(id: "open.portManager", feature: .portManager, symbolName: "point.3.connected.trianglepath.dotted",
             target: .page(.portManager)),
        Tool(id: "open.windowLayout", feature: .windowLayout, symbolName: "rectangle.split.2x1",
             target: .page(.windowLayout)),
    ]

    /// The tool a feature is known for; nil when it has none.
    static func id(for feature: AppFeature) -> String? {
        tools.first { $0.feature == feature }?.id
    }

    var controls: [MenuBarControl] {
        Self.tools.map {
            MenuBarControl(id: $0.id, feature: $0.feature, kind: .action, symbolName: $0.symbolName, group: .tool)
        }
    }

    private func tool(for control: MenuBarControl) -> Tool? {
        Self.tools.first { $0.id == control.id }
    }

    func title(of control: MenuBarControl) -> String {
        if let title = tool(for: control)?.title { return title() }
        let language = L10n.shared.language
        return control.feature.hubTitle(L10n.shared.s, hub: FeatureStrings.hub(language), language: language)
    }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
        let tool = tool(for: control)
        return MenuBarControlBinding(
            changes: Empty().eraseToAnyPublisher(),
            state: { MenuBarControlState(value: .none, symbolName: control.symbolName) },
            perform: {
                let app = NSApp.delegate as? AppDelegate
                // An open panel would cover what the tool works on. Settings
                // is meant to be used beside it.
                switch tool?.target {
                case .commandBarRow:
                    // A window may be open in the Dynamic Island, which has to
                    // be there still for the second click to close it.
                    app?.closePopover(preservingNotch: tool?.toggle != nil)
                    CommandBarCatalog.perform(actionID: control.id, toggle: tool?.toggle)
                case .page(let page):
                    SettingsRouter.shared.page = page
                    app?.openSettingsWindow()
                case .commandBar:
                    // It may be open in the Dynamic Island, which toggles it.
                    app?.closePopover(preservingNotch: true)
                    CommandBarService.shared.toggle()
                case .cameraMirror:
                    app?.toggleCameraMirror(from: control.id)
                case nil: break
                }
            })
    }
}
