// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The dialog host is extracted from production. Panels, windows and the
/// application are doubles: no dialog opens and nothing activates.
enum MediaDialogHostContract {
    enum AppFeature {
        struct Feature { var isAvailable = true }
        static var mediaTools = Feature()
    }
    final class MediaWorkspaceSelection {
        var modalPanel: NSSavePanel?
        var pendingDrop: UUID?
        var running = false
        var tool = MediaTool.imageCompressor
        var inputs: [URL] = []
    }
    class NSWindow {
        typealias Level = AppKit.NSWindow.Level
        var level = Level(rawValue: 0)
        weak var parent: NSWindow?
    }
    final class Island: NSWindow {
        var isVisible = true
        override init() {
            super.init()
            level = Level(rawValue: 26)
        }
        var attachedSheet: NSSavePanel?
        var keyRequests = 0
        func makeKey() { keyRequests += 1 }
    }
    final class NSSavePanel: NSWindow {
        static weak var current: NSSavePanel?
        var canChooseFiles = true
        var canChooseDirectories = false
        var allowsMultipleSelection = false
        var directoryURL: URL?
        var nameFieldStringValue = ""
        var allowedContentTypes: [String] = []
        var url: URL?
        var cancelRequests = 0
        func cancel(_ sender: Any?) { cancelRequests += 1 }
        var hidesOnDeactivate = true
        var focused = false
        var modalRuns = 0
        private var completed: ((NSApplication.ModalResponse) -> Void)?
        func beginSheetModal(for parent: Island, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
            self.parent = parent
            parent.attachedSheet = self
            completed = completionHandler
        }
        func begin(completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
            Self.current = self
            completed = completionHandler
        }
        func makeKeyAndOrderFront(_ sender: Any?) { focused = true }
        func runModal() -> NSApplication.ModalResponse {
            modalRuns += 1
            return .OK
        }
        func finish(_ response: NSApplication.ModalResponse) {
            if Self.current === self { Self.current = nil }
            (parent as? Island)?.attachedSheet = nil
            completed?(response)
        }
    }
    typealias NSOpenPanel = NSSavePanel

    class OutputFixture {
        enum Tool { case imageCompressor, videoCompressor }
        var selectedTool = Tool.imageCompressor
        var isRunning = false
        var outputType = "png"
        var inputURLs: [URL] = []
        var inputURL: URL? { inputURLs.first }
        var outputURL: URL?
        var outputWasChosenManually = false
        var onPresent: (NSSavePanel) -> Void = { _ in }

        func defaultOutputURL(for inputs: [URL], tool: Tool) -> URL? { nil }
        let workspace = MediaWorkspaceSelection()
        static var panelModalActive: Bool { false }
        func presentFilePanel(_ panel: NSSavePanel, request: UUID?, completion: (NSApplication.ModalResponse) -> Void) {
            workspace.pendingDrop = request
            onPresent(panel)
            completion(.OK)
        }
    }
    final class Application {
        /// Whether the island's own dialog was already up at each activation.
        var activations: [Bool] = []
        func activate(ignoringOtherApps: Bool) {
            activations.append(NSSavePanel.current != nil)
        }
    }
    static var NSApp = Application()
    enum DispatchQueue {
        static var main = Queue()
        final class Queue {
            var jobs: [() -> Void] = []
            func async(execute action: @escaping () -> Void) { jobs.append(action) }
            func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
        }
    }
    final class QuickLauncherService {
        static var shared = QuickLauncherService()
        var refocuses = 0
        func refocusAfterModal() { refocuses += 1 }
    }

    static func reset() {
        AppFeature.mediaTools.isAvailable = true
        NSApp = Application()
        DispatchQueue.main = DispatchQueue.Queue()
        NSSavePanel.current = nil
        NotchService.shared = NotchService()
        QuickLauncherService.shared = QuickLauncherService()
        Dialogs.modalPending = false
    }
}

enum MediaDialogHostTests {
    private typealias Context = MediaDialogHostContract

    static func run(expect: (Bool, String) -> Void) {
        testMenuPanelPicker(expect: expect)
        testOutputChoice(expect: expect)
        do {
            Context.reset()
            Context.NotchService.shared.expanded = true
            let island = Context.NotchService.shared.presentationWindow!
            let panel = Context.NSSavePanel()
            var responses: [NSApplication.ModalResponse] = []
            Context.Dialogs.runPanelModal(panel, workspace: Context.MediaWorkspaceSelection(), fromIsland: true) { responses.append($0) }
            expect(panel.parent == nil && island.attachedSheet == nil && panel.focused && panel.modalRuns == 0
                   && panel.level.rawValue > island.level.rawValue && Context.NSApp.activations == [true]
                   && !panel.hidesOnDeactivate,
                   "a dialog begun from the island opens above it on its own before activation, never as a sheet "
                   + "that moves the island or an application-modal window that opens behind it")
            let second = Context.NSSavePanel()
            Context.Dialogs.runPanelModal(second, workspace: Context.MediaWorkspaceSelection(), fromIsland: true) { _ in }
            expect(second.parent == nil && !second.focused && second.modalRuns == 0 && Context.Dialogs.panelModalActive,
                   "a second request while the dialog is up is ignored")
            panel.finish(.OK)
            expect(responses == [.OK] && !Context.Dialogs.panelModalActive && island.keyRequests == 0,
                   "the completion runs before focus returns, while native dismissal is still restoring key windows")
            Context.DispatchQueue.main.drain()
            expect(island.keyRequests == 1 && Context.QuickLauncherService.shared.refocuses == 0,
                   "focus returns to the still-open island on the next turn")
        }

        Context.reset()
        let collapsing = Context.NotchService.shared.presentationWindow!
        Context.NotchService.shared.expanded = true
        let cancelled = Context.NSSavePanel()
        var appliedAfterCollapse = false
        Context.Dialogs.runPanelModal(cancelled, workspace: Context.MediaWorkspaceSelection(), fromIsland: true) { _ in appliedAfterCollapse = true }
        Context.NotchService.shared.expanded = false
        expect(cancelled.cancelRequests == 1 && !Context.Dialogs.panelModalActive,
               "collapsing the island immediately cancels its picker and releases the presentation guard")
        cancelled.finish(.OK)
        Context.DispatchQueue.main.drain()
        expect(!appliedAfterCollapse && collapsing.keyRequests == 0 && !Context.Dialogs.panelModalActive,
               "an island that collapsed meanwhile is not made key again")

        Context.reset()
        let selection = Context.MediaWorkspaceSelection()
        let picker = Context.Dialogs(workspace: selection)
        var applied = 0
        func startPicker() -> Context.NSSavePanel {
            let panel = Context.NSSavePanel()
            picker.pickFile(panel) { applied += 1 }
            return panel
        }
        startPicker().finish(.OK)
        expect(applied == 1 && selection.pendingDrop == nil, "a current modeless choice applies once")
        let beforeJob = startPicker()
        selection.running = true
        beforeJob.finish(.OK)
        expect(applied == 1, "a picker returning during a conversion leaves the selection alone")
        selection.running = false
        let beforeDisable = startPicker()
        Context.AppFeature.mediaTools.isAvailable = false
        beforeDisable.finish(.OK)
        expect(applied == 1, "disabling Media revokes a pending picker")
        Context.AppFeature.mediaTools.isAvailable = true
        let beforeDrop = startPicker()
        let newer = UUID()
        selection.pendingDrop = newer
        beforeDrop.finish(.OK)
        expect(applied == 1 && selection.pendingDrop == newer,
               "a stale panel neither replaces the selection nor invalidates a newer drop")
        let beforeChange = startPicker()
        selection.inputs = [URL(fileURLWithPath: "/changed.jpg")]
        beforeChange.finish(.OK)
        expect(applied == 1, "a changed selection rejects the old destination")
        startPicker().finish(.cancel)
        expect(applied == 1 && selection.pendingDrop == nil, "cancelling the current choice releases it")

        for hidden in [false, true] {
            Context.reset()
            let island = Context.NotchService.shared.presentationWindow!
            island.isVisible = !hidden
            let panel = Context.NSSavePanel()
            var responses: [NSApplication.ModalResponse] = []
            let owner = Context.MediaWorkspaceSelection()
            let other = Context.MediaWorkspaceSelection()
            owner.pendingDrop = UUID()
            other.pendingDrop = UUID()
            Context.Dialogs.runPanelModal(panel, workspace: owner, fromIsland: hidden) { responses.append($0) }
            expect(panel.parent == nil && panel.modalRuns == 0 && Context.NSApp.activations == [false]
                   && Context.Dialogs.panelModalActive,
                   "a dialog begun from the launcher or an ordered-out island activates first and "
                   + "runs modal on the next turn")
            expect(owner.modalPanel === panel && other.modalPanel == nil && owner.pendingDrop == nil && other.pendingDrop != nil,
                   "opening a modal chooser retires earlier drops only in its own workspace")
            Context.DispatchQueue.main.drain()
            expect(owner.modalPanel == nil && panel.modalRuns == 1 && responses == [.OK] && !Context.Dialogs.panelModalActive
                   && Context.QuickLauncherService.shared.refocuses == 1 && island.keyRequests == 0,
                   "the modal path still hands focus back through the launcher")
        }
    }

    private static func testOutputChoice(expect: (Bool, String) -> Void) {
        let one = [URL(fileURLWithPath: "/first.png")]
        let batch = one + [URL(fileURLWithPath: "/second.png")]
        let destination = URL(fileURLWithPath: "/chosen")
        let updatedDestination = URL(fileURLWithPath: "/new-default")
        for inputs in [one, batch] {
            let workspace = Context.OutputWorkspace()
            workspace.inputURLs = inputs
            workspace.onPresent = { panel in
                panel.url = destination
                workspace.inputURLs = inputs == one ? batch : one
                workspace.outputURL = updatedDestination
            }
            workspace.chooseOutput()
            expect(workspace.outputURL == updatedDestination && !workspace.outputWasChosenManually,
                   "a destination for the previous inputs cannot replace the current file or folder")
            workspace.onPresent = { panel in
                panel.url = destination
                workspace.isRunning = true
            }
            workspace.chooseOutput()
            expect(workspace.outputURL == updatedDestination && !workspace.outputWasChosenManually,
                   "a pending output choice cannot redirect a job that has already started")
            workspace.isRunning = false
            workspace.onPresent = { $0.url = destination }
            workspace.chooseOutput()
            expect(workspace.outputURL == destination && workspace.outputWasChosenManually,
                   "confirming a destination for the current inputs still applies it")
        }
        let workspace = Context.OutputWorkspace()
        workspace.inputURLs = one
        workspace.onPresent = { panel in
            panel.url = destination
            workspace.outputType = "jpeg"
        }
        workspace.chooseOutput()
        expect(!workspace.outputWasChosenManually, "a format change invalidates the old destination")
        workspace.onPresent = { panel in
            panel.url = destination
            workspace.selectedTool = .videoCompressor
        }
        workspace.chooseOutput()
        expect(!workspace.outputWasChosenManually, "a tool change invalidates the old destination")
        workspace.onPresent = { _ in }
    }

    private static func testMenuPanelPicker(expect: (Bool, String) -> Void) {
        Context.reset()
        let host = Context.Island()
        let presenter = Context.MenuPanelFilePicker { host }
        let first = Context.NSSavePanel()
        var responses: [NSApplication.ModalResponse] = []
        presenter.present(first) { responses.append($0) }
        expect(first.focused && first.level.rawValue > host.level.rawValue && first.modalRuns == 0,
               "Media presents its picker above the menu panel without blocking the app")
        presenter.cancel()
        expect(first.cancelRequests == 1, "closing the menu panel cancels its file picker")
        let second = Context.NSSavePanel()
        presenter.present(second) { responses.append($0) }
        first.finish(.OK)
        expect(responses.isEmpty && Context.MenuPanelFilePicker.active === presenter,
               "a late result cannot change Media or retire its replacement")
        second.finish(.OK)
        expect(responses == [.OK] && Context.MenuPanelFilePicker.active == nil,
               "confirming the current picker applies its selection and releases the guard")
    }
}
