// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine

/// The generated service uses the production key handler, search and row
/// actions. The event monitor, clipboard provider and workspace are doubled;
/// temporary files still go through the real asynchronous path lookup.
enum CommandBarPathActivationTests {
    typealias Bar = CommandBarFeatureStrings

    final class NSPanel {
        var firstResponder: Any? { nil }
    }

    struct NSEvent {
        let window: NSPanel
        let keyCode: UInt16
        let modifierFlags: AppKit.NSEvent.ModifierFlags
        let characters: String
        var charactersIgnoringModifiers: String? { characters }
        var isARepeat: Bool { false }
        enum Kind { case keyDown }

        static func addLocalMonitorForEvents(matching: Kind,
                                             handler: @escaping (Self) -> Self?) -> (Self) -> Self? {
            handler
        }
    }

    enum CommandBarDroplet {
        static var shared: Self.Type { Self.self }
        static func hurry() {}
    }
    enum SettingsPage { case commandBar }
    final class SettingsRouter {
        static let shared = SettingsRouter()
        var page = SettingsPage.commandBar
    }
    enum AppDelegate {
        func openSettingsWindow() {}
    }
    static func appDelegate() -> AppDelegate? { nil }
    enum AppFeature {
        case clipboardHistory, uninstaller
        var isAvailable: Bool { self == .clipboardHistory }
    }
    enum UninstallerSupport {
        static func selection(for url: URL) -> URL? { nil }
    }
    struct Process {
        let isProtected: Bool
        let name: String
    }
    enum KillProcessService {
        static var shared: Self.Type { Self.self }
        static func canRestart(_ process: Process) -> Bool { false }
        static func restart(_ process: Process) {}
    }
    enum QuickToolHUD {
        static func show(icon: String, message: String) {}
    }
    final class NSWorkspace {
        static let shared = NSWorkspace()
        var opened: [String] = []
        var revealed: [String] = []
        func open(_ url: URL) { opened.append(url.path) }
        func activateFileViewerSelecting(_ urls: [URL]) { revealed += urls.map(\.path) }
    }

    final class ClipboardHistoryService {
        static let shared = ClipboardHistoryService()
        @Published var entries: [CommandBarEntry] = []
        enum Surface { case commandBar }
        func cancelSearch(on surface: Surface) { Catalog.deferredCallback = nil }
    }
    enum L10n {
        static var shared: Self.Type { Self.self }
        static var language: AppLanguage { .enUS }
    }
    enum AppUninstaller {
        static var shared: Self.Type { Self.self }
        static func reset() {}
        static var phase: Phase { .empty }
        enum Phase { case results, done, empty, scanning, removing }
    }
    enum Preferences {
        static var standard: Self.Type { Self.self }
        static func string(forKey: String) -> String? { nil }
        static func data(forKey: String) -> Data? { nil }
    }
    final class ScriptRunner {
        var isAwaiting: Bool { false }
        func cancelPending() {}
        func cachedResult(linkID: UUID, argument: String) -> String? { nil }
        func schedule(link: CommandBarLink, argument: String) {}
    }
    enum Catalog {
        typealias CommandBarEntry = CommandBarPathActivationTests.CommandBarEntry
        typealias NSWorkspace = CommandBarPathActivationTests.NSWorkspace
        typealias QuickToolHUD = CommandBarPathActivationTests.QuickToolHUD

        static var clipboard: [String] = []
        static var clipboardQueries: [String] = []
        static var calculatorEnabled: Bool?
        static var defersClipboardResults = false
        static var deferredCallback: (() -> Void)?
        static func answerEntry(for query: String, bar: Bar, enabled: Bool) -> CommandBarEntry? {
            calculatorEnabled = enabled
            return nil
        }
        static func openURLEntry(for query: String, bar: Bar) -> CommandBarEntry? { nil }
        static func scriptAnswerEntry(link: CommandBarLink, result: String,
                                      bar: Bar) -> CommandBarEntry? { nil }
        static func clipboardEntries(matching query: String, bar: Bar, limit: Int = 4,
                                     onDeferredResults: @escaping () -> Void,
                                     paste: @escaping (String) -> Void) -> [CommandBarEntry] {
            clipboardQueries.append(query)
            if defersClipboardResults {
                deferredCallback = onDeferredResults
                return []
            }
            return clipboard.enumerated().map { index, title in
                let id = "clipboard.\(index)"
                return CommandBarEntry(id: id, title: title, subtitle: "", keywords: query,
                                       icon: .symbol("doc.on.clipboard"), countsUsage: false,
                                       run: { _ in paste(id) })
            }
        }
    }

    class Fixture {
        typealias CommandBarService = Service
        typealias CommandBarCatalog = Catalog
        typealias UserDefaults = Preferences
        static let chipOrder: [CommandBarSource] = []
        static let kindLimits: [(prefix: String, limit: Int)] = []
        let fileSearch = CommandBarFileSearch()
        let scriptRunner = ScriptRunner()
        var uninstallWarning: String?
        var uninstallFinderRequestID: UUID?
        var queryBeforeCompletion: String?
        var completedQuery: String?
        var mode = Mode.search
        var rows: [CommandBarEntry] = []
        var selectedIndex = 0
        var selectedID: String?
        var lastRankedQuery: String?
        var selectionWasMoved = false
        var pendingPathActivation: (query: String, reveal: Bool)?
        var entriesByID: [String: CommandBarEntry] = [:]
        weak var searchedClipboardHistory: ClipboardHistoryService?
        var clipboardHistoryChanges: AnyCancellable?
        var isVisible = true
        let panel = NSPanel()
        var keyMonitor: ((NSEvent) -> NSEvent?)?
        var presentation = CommandBarPresentation.window
        var pendingKeys: [NSEvent] = []
        let recordingTapAvailable = false
        var fallbackRouter = CommandBarRowShortcuts.FallbackKeyRouter()
        let isEmojiGridNavigable = false
        let emojiGridColumns = 0
        var aliasWarning: String?
        var savedQuery = ""
        var actionIndex = 0
        var pasted: [String] = []
        var typedNumber: Int? { nil }
        var sectionTitles: [Int: String] = [:]
        var categoryChips: [CommandBarSource] = []
        var activeCategory: CommandBarSource?
        var isTearingDown = false
        var presentationLifecycle = CommandBarPresentationLifecycle()
        var builtLanguage: AppLanguage?
        var compactMode = false
        var isPeekingHome = false
        var isCompactHome = false
        var isShowingSuggestions = false
        var awaitsAnswers = false
        var disabledCache: Set<CommandBarSource> = []
        var hiddenCache: Set<String> = []
        var fileScopeCache: [String] = []
        var fileIgnoreCache: [String] = []
        var aliasCache: [String: String] = [:]
        var pinCache: Set<String> = []
        var usageCache: [String: CommandBarUse] = [:]
        let habitKey = Data(repeating: 11, count: 32)
        var preparedHabitQuery = CommandBarQueryHabits.PreparationCache()
        var queryHabitStore = CommandBarQueryHabitStoreCache()
        var queryMemory = CommandBarQueryMemory()
        var normalizedByID: [String: (title: String, keywords: String)] = [:]
        var selectionEntries: [CommandBarEntry] = []
        var uninstallSelectionEntries: [CommandBarEntry] = []
        var catalog: [CommandBarEntry] = []
        var appEntries: [CommandBarEntry] = []
        var macSettingsEntries: [CommandBarEntry] = []
        var windowEntries: [CommandBarEntry] = []
        var quitEntries: [CommandBarEntry] = []
        var menuEntries: [CommandBarEntry] = []
        func rebuildCatalog(index: Bool) {}
        func rebuildRunningEntries() {}
        func refreshPanelLayout() {}
        func pasteClipboardEntry(_ id: String) { pasted.append(id) }
        func finish(_ entry: CommandBarEntry, value: Int?) {
            hide()
            entry.run(value)
        }
        func hide() {
            guard let service = self as? Service else { return }
            isVisible = false
            service.stopClipboardSearch()
            fileSearch.reset()
            isTearingDown = true
            service.query = ""
            rows = []
            isTearingDown = false
        }
        func fieldIsComposing(in panel: NSPanel) -> Bool { false }
        func handleCaptureKey(keyCode: Int64, modifiers: GlobalShortcutModifiers) {}
        func handleUninstallKey(_ keyCode: Int, searchFieldFocused: Bool) -> Bool { false }
        func focusField(in panel: NSPanel) -> Bool { false }
        func moveActionSelection(_ delta: Int) {}
        func stepBack() {}
        func completeSelection() {}
        func peekHome() -> Bool { false }
        func moveCategory(_ delta: Int) -> Bool { false }
        func deliverPendingKeys() {}
        func installedApp(for entry: CommandBarEntry) -> (name: String, url: URL)? { nil }
        func runningApplication(for app: (name: String, url: URL)) -> NSRunningApplication? { nil }
        func quit(_ app: NSRunningApplication) {}
        func restart(_ app: NSRunningApplication, at url: URL) {}
        func confirmForceQuit(_ app: NSRunningApplication, name: String) {}
        func openUninstaller(for url: URL) {}
        func killProcessEntry(for entry: CommandBarEntry) -> Process? { nil }
        func confirmForceKillProcess(_ process: Process) {}
        func confirmKillAllProcesses(_ process: Process) {}
        func confirmKillProcessTree(_ process: Process) {}
        func skinToneActions(for entry: CommandBarEntry) -> [RowAction] { [] }
        func isPinned(_ entry: CommandBarEntry) -> Bool { false }
        func togglePin(_ entry: CommandBarEntry) {}
        func leaveActions() {}
        func alias(for entry: CommandBarEntry) -> String? { nil }
        func beginNaming(_ entry: CommandBarEntry) {}
        // File action tests do not install or register app shortcuts.
        func rowShortcutIsAvailable(for key: String) -> Bool { false }
        func rowShortcut(for entry: CommandBarEntry) -> GlobalShortcut? { nil }
        func beginCapturingShortcut(_ entry: CommandBarEntry) {}
        func setRowShortcut(_ shortcut: GlobalShortcut?, for entry: CommandBarEntry) {}
        func toggleHidden(_ entry: CommandBarEntry) {}
        func resetRanking(_ entry: CommandBarEntry) {}
        func commitName() {}
        func confirmUninstallReview(entryID: String) {}
        func finishUninstallReview() {}
        func confirmUninstallHomebrewRemoval(entryID: String) {}
        func beginUninstallReview(appURL: URL, entryID: String) {}

        @discardableResult
        func press(_ code: Int, characters: String = "", command: Bool = false) -> Bool {
            guard let keyMonitor else { return false }
            return keyMonitor(NSEvent(window: panel, keyCode: UInt16(code),
                                      modifierFlags: command ? [.command] : [],
                                      characters: characters)) == nil
        }
        func categoryHasContent(_ category: CommandBarSource) -> Bool { false }
        func categoryContent(_ category: CommandBarSource, bar: Bar) -> [CommandBarEntry] { [] }
        func categoryHeading(_ category: CommandBarSource, count: Int) -> String { "" }
        func suggestionRows() -> (rows: [CommandBarEntry], titles: [Int: String]) { ([], [:]) }
        func isEnabled(_ source: CommandBarSource) -> Bool { !disabledCache.contains(source) }
    }

    private static func service(clipboardQuery: String) -> Service {
        Catalog.clipboard = [clipboardQuery, clipboardQuery]
        Catalog.clipboardQueries = []
        Catalog.calculatorEnabled = nil
        Catalog.defersClipboardResults = false
        Catalog.deferredCallback = nil
        NSWorkspace.shared.opened = []
        NSWorkspace.shared.revealed = []
        let service = Service()
        service.installKeyMonitor(for: service.panel)
        service.fileSearch.onResult = { [weak service] in service?.refreshResults() }
        return service
    }

    static func run(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-path-activation-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for name in ["report", "report ", "report\t"] {
                try Data(name.utf8).write(to: root.appendingPathComponent(name))
            }
        } catch {
            suite.expect(false, "create command bar path fixtures: \(error)")
            try? FileManager.default.removeItem(at: root)
            return
        }
        defer {
            Catalog.clipboard = []
            Catalog.clipboardQueries = []
            Catalog.deferredCallback = nil
            try? FileManager.default.removeItem(at: root)
        }

        for suffix in [" ", "\t"] {
            let path = root.appendingPathComponent("report" + suffix).path
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.query = path
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.fileSearch.cachedPaths(for: path) == [path],
                         "the query observer preserves a path's trailing \(suffix.debugDescription)")
            suite.expect(host.rows.first?.revealPath == path,
                         "the exact path leads over the existing file with a trimmed name")
        }

        let path = root.appendingPathComponent("report").path
        do {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.query = path
            suite.expect(host.selectedEntry?.id == "clipboard.0" && host.fileSearch.isAwaiting,
                         "the clipboard is the default selection while path resolution waits")
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.rows.first?.revealPath == path && host.selectedEntry?.revealPath == path,
                         "a completed exact path becomes the default Return target")
        }

        for key in [kVK_Return, kVK_ANSI_KeypadEnter] {
            for immediate in [true, false] {
                let host = service(clipboardQuery: path)
                defer { host.fileSearch.reset() }
                host.query = path
                if !immediate { wait { !host.fileSearch.isAwaiting } }
                suite.expect(host.fileSearch.isAwaiting == immediate, "test both pending and resolved paths")
                suite.expect(host.press(key, command: true), "Command-Return consumes the key")
                wait { !host.fileSearch.isAwaiting }
                suite.expect(NSWorkspace.shared.revealed == [path] && NSWorkspace.shared.opened.isEmpty
                             && host.pasted.isEmpty, "Command-Return reveals the exact file without opening it")
            }
        }

        for initiallyShowsClipboard in [true, false] {
            let host = service(clipboardQuery: path)
            if !initiallyShowsClipboard { Catalog.defersClipboardResults = true }
            defer { host.fileSearch.reset() }
            host.query = path
            suite.expect(host.fileSearch.isAwaiting
                         && (host.selectedEntry?.id == "clipboard.0") == initiallyShowsClipboard,
                         "the exact path is pending with the expected initial clipboard state")
            suite.expect(host.press(kVK_Return) && host.press(kVK_ANSI_KeypadEnter),
                         "Return and keypad Enter both use the Command Bar key handler")
            suite.expect(host.query == path && host.pasted.isEmpty && NSWorkspace.shared.opened.isEmpty,
                         "immediate Return waits without clearing the path or pasting the default row")
            if !initiallyShowsClipboard {
                let callback = Catalog.deferredCallback
                Catalog.defersClipboardResults = false
                callback?()
            }
            wait { !host.fileSearch.isAwaiting }
            suite.expect(NSWorkspace.shared.opened == [path] && host.pasted.isEmpty,
                         "a pending Return opens the exact file once, even after a deferred clipboard refresh")
        }

        do {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.query = path
            host.press(kVK_Return)
            host.press(kVK_DownArrow)
            wait { !host.fileSearch.isAwaiting }
            suite.expect(NSWorkspace.shared.opened.isEmpty && host.pasted.isEmpty
                         && host.selectedEntry?.id == "clipboard.1",
                         "explicit keyboard selection cancels the queued open and preserves the chosen row")
            host.press(kVK_Return)
            suite.expect(host.pasted == ["clipboard.1"] && NSWorkspace.shared.opened.isEmpty,
                         "Return still runs an explicitly selected clipboard row")
        }

        for replacement in ["", "r"] {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.fileScopeCache = [root.path]
            host.query = path
            suite.expect(host.fileSearch.isAwaiting, "the original path lookup is scheduled")
            host.query = replacement
            suite.expect(!host.fileSearch.isAwaiting && host.fileSearch.cachedPaths(for: path) == nil,
                         "clearing the field or typing one letter cancels the previous path lookup")
        }

        for replacement in ["", "r", path + " "] {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.fileScopeCache = [root.path]
            host.query = path
            host.press(kVK_Return)
            host.query = replacement
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.fileSearch.cachedPaths(for: path) == nil && host.query == replacement
                         && NSWorkspace.shared.opened.isEmpty && host.pasted.isEmpty,
                         "replacing the path with \(replacement.debugDescription) cancels its lookup and open")
            if replacement.isEmpty {
                host.query = path
                wait { !host.fileSearch.isAwaiting }
                suite.expect(host.selectedEntry?.revealPath == path && NSWorkspace.shared.opened.isEmpty,
                             "returning to the same path starts a search without reviving the old Return")
            }
        }

        do {
            let missing = root.appendingPathComponent("missing").path
            let host = service(clipboardQuery: missing)
            defer { host.fileSearch.reset() }
            host.query = missing
            host.press(kVK_Return)
            wait { !host.fileSearch.isAwaiting }
            host.press(kVK_Return)
            suite.expect(host.query == missing && host.pasted.isEmpty && NSWorkspace.shared.opened.isEmpty,
                         "a missing path keeps its query through immediate and subsequent Return")
        }

        for target in [path, root.path] {
            let host = service(clipboardQuery: target)
            defer { host.fileSearch.reset() }
            host.query = target
            host.press(kVK_ANSI_K, characters: "k", command: true)
            suite.expect(host.mode == .search && host.pasted.isEmpty,
                         "Command-K while the clipboard row is selected does not act on it")
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.entriesByID.isEmpty && host.selectedEntry?.revealPath == target,
                         "the exact file or directory is selected from the live rows")
            suite.expect(host.press(kVK_ANSI_K, characters: "k", command: true)
                         && host.mode == .actions(entryID: "file.\(target)")
                         && host.actionRows.contains { $0.id == "reveal" },
                         "Command-K opens the real actions menu for the selected file or directory")
            if case .actions = host.mode { host.press(kVK_Return) }
            suite.expect(NSWorkspace.shared.revealed == [target] && NSWorkspace.shared.opened.isEmpty
                         && host.pasted.isEmpty,
                         "Return in the actions menu reveals the exact target in Finder")
        }

        for useKeyboard in [true, false] {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.query = path
            if useKeyboard { host.moveSelection(1) } else { host.select(1) }
            suite.expect(host.selectedEntry?.id == "clipboard.1",
                         "the user deliberately selects the second clipboard row")
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.rows.first?.revealPath == path && host.selectedEntry?.id == "clipboard.1",
                         "an asynchronous path does not override an explicit \(useKeyboard ? "keyboard" : "row") selection")
        }

        do {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.query = path
            wait { !host.fileSearch.isAwaiting }
            if let index = host.rows.firstIndex(where: { $0.id == "clipboard.1" }) {
                host.select(index)
            }
            suite.expect(host.selectedEntry?.id == "clipboard.1",
                         "an explicit choice is established for the original path")
            host.query = path + " "
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.selectedEntry?.revealPath == path + " ",
                         "adding trailing whitespace starts a new path query and resets the prior explicit choice")
        }

        do {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.disabledCache.insert(.files)
            host.query = path
            suite.expect(!host.fileSearch.isAwaiting && host.rows.allSatisfy { $0.revealPath == nil }
                         && host.selectedEntry?.id == "clipboard.0",
                         "a disabled Files source neither resolves nor selects a pasted path")
        }

        do {
            let host = service(clipboardQuery: path)
            defer { host.fileSearch.reset() }
            host.hiddenCache.insert("file.\(path)")
            host.query = path
            wait { !host.fileSearch.isAwaiting }
            suite.expect(host.fileSearch.cachedPaths(for: path) == [path]
                         && host.rows.allSatisfy { $0.revealPath == nil }
                         && host.selectedEntry?.id == "clipboard.0",
                         "a hidden exact file is excluded from rows and automatic selection")
        }

        do {
            let host = service(clipboardQuery: "report")
            defer { host.fileSearch.reset() }
            host.disabledCache.insert(.calculator)
            host.query = " \treport\t "
            suite.expect(Catalog.calculatorEnabled == false,
                         "the search passes the Calculator preference to its answer provider")
            suite.expect(Catalog.clipboardQueries.last == "report" && host.selectedEntry?.id == "clipboard.0",
                         "ordinary text still reaches search and ranking without surrounding whitespace")
        }
    }

    private static func wait(until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !done(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }
}
