// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// A pinned control is one id in a preference, one binding and one menu bar
/// item. These checks register a control the app has never heard of and take it
/// through its whole life, which is what keeps the menu bar code free of any
/// knowledge about individual utilities.
enum MenuBarPinTests {
    /// Stands in for a feature's service.
    private final class Service {
        let changed = PassthroughSubject<Void, Never>()
        var isOn = false
        var refuses = false
        var problem: String?
        var performed = 0
        var bindings = 0
        weak var lastBinding: MenuBarControlBinding?

        func toggle() {
            performed += 1
            if refuses { problem = "refused" } else { isOn.toggle(); problem = nil }
            changed.send()
        }
    }

    private struct Provider: MenuBarControlProvider {
        let controls: [MenuBarControl]
        let service: Service
        var name: () -> String = { "Synthetic" }

        func title(of control: MenuBarControl) -> String { name() }

        func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
            let service = service
            service.bindings += 1
            let binding = MenuBarControlBinding(
                changes: service.changed.eraseToAnyPublisher(),
                state: {
                    MenuBarControlState(value: service.isOn ? .on : .off, symbolName: "star",
                                        problem: service.problem)
                },
                perform: { service.toggle() },
                commands: { [MenuBarControlCommand(title: "Extra", run: nil)] })
            service.lastBinding = binding
            return binding
        }
    }

    private final class Item: PinnedControlPresenter {
        var onPrimaryClick: (() -> Void)?
        var commands: (() -> [MenuBarControlCommand])?
        var onUnpin: (() -> Void)?
        var shown: [(title: String, state: MenuBarControlState)] = []
        var removals = 0

        func show(title: String, state: MenuBarControlState) { shown.append((title, state)) }
        func remove() { removals += 1 }
    }

    /// One controller over a throwaway preference domain.
    private final class Fixture {
        let store: MenuBarPinStore
        let service = Service()
        let availability = PassthroughSubject<Void, Never>()
        let titles = PassthroughSubject<Void, Never>()
        var available = Set(AppFeature.allCases)
        var items: [Item] = []
        var name = "Synthetic"
        var liveChanges: [Set<String>] = []
        private(set) var controller: PinnedControlsController?

        init(defaults: UserDefaults, controls: [MenuBarControl]) {
            store = MenuBarPinStore(defaults: defaults)
            let catalog = MenuBarControlCatalog(providers: [
                Provider(controls: controls, service: service, name: { [unowned self] in self.name }),
            ])
            controller = PinnedControlsController(
                catalog: catalog, store: store,
                isAvailable: { [unowned self] in self.available.contains($0) },
                availabilityChanges: availability.eraseToAnyPublisher(),
                titleChanges: titles.eraseToAnyPublisher(),
                liveChanged: { [unowned self] in self.liveChanges.append($0) },
                makePresenter: { [unowned self] _ in
                    let item = Item()
                    self.items.append(item)
                    return item
                })
        }

        func stop() { controller = nil }
    }

    private static let synthetic = MenuBarControl(id: "test.synthetic", feature: .urlCleaner,
                                                  kind: .toggle, symbolName: "star")

    private static func settle() {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { done.signal() }
        _ = RealMainThread.spin(until: done)
    }

    private static func withDefaults(_ body: (UserDefaults) -> Void) {
        let domain = "com.vorssaint.tests.menu-bar-pins"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        body(defaults)
    }

    static func run(_ suite: TestSuite) {
        savedList(suite)
        backup(suite)
        lifecycle(suite)
        failuresAndUpdates(suite)
        availability(suite)
        scale(suite)
        wording(suite)
        editor(suite)
        hiddenIcon(suite)
        PinnedPanelTests.run(suite)
        genericItemCode(suite)
        alternatives(suite)
        tools(suite)
        compactMemory(suite)
    }

    private static func savedList(_ suite: TestSuite) {
        withDefaults { defaults in
            let key = DefaultsKey.menuBarPinnedControls
            let store = MenuBarPinStore(defaults: defaults)
            suite.expect(store.ids.isEmpty && defaults.object(forKey: key) == nil,
                         "nothing is pinned by default and reading writes no preference")
            store.setPinned(true, id: "a")
            store.setPinned(true, id: "a")
            store.setPinned(true, id: "b")
            suite.expect(MenuBarPinStore(defaults: defaults).ids == ["a", "b"],
                         "pins survive a restart in order, each once")
            store.setPinned(false, id: "a")
            store.setPinned(false, id: "b")
            suite.expect(defaults.object(forKey: key) == nil, "the last unpin leaves no preference behind")

            defaults.set(["version": 7, "pins": [["id": "a", "color": "red"], ["id": "a"], ["id": ""],
                                                  "damaged", ["id": "from.the.future"]]] as [String: Any],
                         forKey: key)
            let newer = MenuBarPinStore(defaults: defaults)
            suite.expect(newer.ids == ["a", "from.the.future"],
                         "duplicates and damaged entries are dropped, unknown ids are kept")
            newer.setPinned(true, id: "b")
            let saved = defaults.dictionary(forKey: key)
            let first = (saved?["pins"] as? [[String: Any]])?.first
            suite.expect(saved?["version"] as? Int == 7 && first?["color"] as? String == "red",
                         "a change keeps the version and fields a newer app wrote")

            for damaged in ["text", 3, ["a", "b"], ["pins": "x"]] as [Any] {
                suite.expect(MenuBarPinList(stored: damaged).ids.isEmpty, "a damaged list reads as no pins")
            }
        }
    }

    private static func backup(_ suite: TestSuite) {
        let key = DefaultsKey.menuBarPinnedControls
        var list = MenuBarPinList()
        list.setPinned(true, id: "action.keepAwake")
        let payload = SettingsBackupSupport.payload(appVersion: "test") { $0 == key ? list.stored : nil }
        let data = try? PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        let read = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let restored = read.flatMap { SettingsBackupSupport.sanitizedSettings(from: $0) }
        suite.expect(MenuBarPinList(stored: restored?[key]).ids == ["action.keepAwake"],
                     "a settings backup carries the pins")
        let forged: [String: Any] = [SettingsBackupSupport.formatVersionKey: 1,
                                     SettingsBackupSupport.settingsKey: [key: "action.keepAwake"]]
        suite.expect(SettingsBackupSupport.sanitizedSettings(from: forged)?[key] == nil,
                     "a backup with a malformed pin list does not restore it")
    }

    private static func lifecycle(_ suite: TestSuite) {
        withDefaults { defaults in
            let fixture = Fixture(defaults: defaults, controls: [synthetic])
            suite.expect(fixture.items.isEmpty && fixture.service.bindings == 0,
                         "a control nobody pinned gets no item and never reaches its service")

            fixture.store.setPinned(true, id: synthetic.id)
            suite.expect(fixture.items.count == 1 && fixture.items.first?.shown.first?.state.value == .off,
                         "a pin shows the confirmed state at once")
            guard let item = fixture.items.first else { return }

            item.onPrimaryClick?()
            suite.expect(fixture.service.performed == 1 && item.shown.last?.state.value == .on,
                         "one click acts once and shows the result")
            settle()
            suite.expect(item.shown.count == 2, "the service's own announcement of that click redraws nothing")
            suite.expect(item.commands?().map(\.title) == ["Extra"], "the secondary menu asks the control for its rows")

            weak var binding = fixture.service.lastBinding
            suite.expect(binding != nil, "a pinned control has a live binding")
            item.onUnpin?()
            suite.expect(fixture.store.ids.isEmpty && item.removals == 1, "unpinning removes the item")
            suite.expect(fixture.service.isOn && fixture.service.performed == 1,
                         "unpinning leaves the feature running as it was")
            fixture.service.toggle()
            settle()
            suite.expect(binding == nil && item.shown.count == 2 && item.onPrimaryClick == nil,
                         "after unpinning nothing observes the service")

            fixture.store.setPinned(true, id: synthetic.id)
            fixture.stop()
            suite.expect(fixture.items.last?.removals == 1, "tearing the controller down removes its items")
        }
    }

    private static func failuresAndUpdates(_ suite: TestSuite) {
        withDefaults { defaults in
            let fixture = Fixture(defaults: defaults, controls: [synthetic])
            fixture.store.setPinned(true, id: synthetic.id)
            guard let item = fixture.items.first else { return suite.expect(false, "the pin has an item") }

            fixture.service.refuses = true
            item.onPrimaryClick?()
            suite.expect(item.shown.last?.state.value == .off && item.shown.last?.state.problem == "refused",
                         "a refused action keeps the real state and says why")

            fixture.service.refuses = false
            fixture.service.toggle()
            settle()
            suite.expect(item.shown.last?.state.value == .on && item.shown.last?.state.problem == nil,
                         "a change made elsewhere reaches the item")
            let before = item.shown.count
            for _ in 0..<20 { fixture.service.changed.send() }
            settle()
            suite.expect(item.shown.count == before && fixture.items.count == 1,
                         "repeated announcements of the same state neither redraw nor rebuild the item")

            fixture.name = "Renamed"
            fixture.titles.send()
            settle()
            suite.expect(item.shown.last?.title == "Renamed", "a language change renames the item in place")
        }
    }

    private static func availability(_ suite: TestSuite) {
        withDefaults { defaults in
            let fixture = Fixture(defaults: defaults, controls: [synthetic])
            fixture.available = []
            fixture.store.setPinned(true, id: synthetic.id)
            fixture.store.setPinned(true, id: "no.such.control")
            suite.expect(fixture.items.isEmpty && fixture.service.bindings == 0,
                         "a pin never brings an uninstalled feature or an unknown control to life")

            fixture.available = [synthetic.feature]
            fixture.availability.send()
            suite.expect(fixture.controller?.liveIDs == [synthetic.id], "installing the feature wakes its pin")
            fixture.available = []
            fixture.availability.send()
            suite.expect(fixture.items.last?.removals == 1 && fixture.controller?.liveIDs.isEmpty == true
                         && fixture.store.isPinned(synthetic.id),
                         "uninstalling removes the item at once and keeps the pin")
            fixture.available = [synthetic.feature]
            fixture.availability.send()
            fixture.availability.send()
            suite.expect(fixture.items.count == 2 && fixture.controller?.liveIDs == [synthetic.id],
                         "reinstalling brings one item back")
        }
    }

    private static func scale(_ suite: TestSuite) {
        withDefaults { defaults in
            let inert = (0..<100).map {
                MenuBarControl(id: "test.inert.\($0)", feature: .urlCleaner, kind: .action, symbolName: "star")
            }
            let fixture = Fixture(defaults: defaults, controls: inert + [synthetic])
            fixture.store.setPinned(true, id: synthetic.id)
            suite.expect(fixture.service.bindings == 1 && fixture.items.count == 1,
                         "a hundred controls nobody pinned cost no binding and no item")
            fixture.store.setPinned(false, id: synthetic.id)

            for _ in 0..<100 {
                fixture.store.setPinned(true, id: synthetic.id)
                fixture.store.setPinned(false, id: synthetic.id)
            }
            settle()
            suite.expect(fixture.items.allSatisfy { $0.removals == 1 } && fixture.controller?.liveIDs.isEmpty == true
                         && fixture.service.lastBinding == nil,
                         "a hundred pins and unpins leave nothing alive")
        }

        let twice = MenuBarControlCatalog(providers: [
            Provider(controls: [synthetic], service: Service(), name: { "First" }),
            Provider(controls: [synthetic], service: Service(), name: { "Second" }),
        ])
        suite.expect(twice.controls.count == 1 && twice.title(of: synthetic) == "First",
                     "an id registered twice is one control")
    }

    private static func wording(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.menuBarPins(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 16 && values.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") },
                         "the pin wording is complete (\(language.rawValue))")
            suite.expect(strings.pin != strings.unpin && strings.stateOn != strings.stateOff,
                         "opposite pin wording differs (\(language.rawValue))")
            suite.expect(language == .enUS || strings.pin != MenuBarPinStrings.enUS.pin,
                         "the pin command is translated (\(language.rawValue))")
        }
    }

    private static func editor(_ suite: TestSuite) {
        let items: [MenuBarEditorItem] = [.appIcon, .control("action.keepAwake"), .control("a:b"), .metric("cpu")]
        suite.expect(items.allSatisfy { MenuBarEditorItem(payload: $0.payload) == $0 },
                     "every item survives the drag that carries it")
        suite.expect(["", "cpu", "icon", "vorssaint-menu-bar:", "vorssaint-menu-bar:metric", "https://example.com"]
                        .allSatisfy { MenuBarEditorItem(payload: $0) == nil },
                     "text from anywhere else is no menu bar item")

        var layout = MenuBarEditorLayout()
        suite.expect(layout.items == [.appIcon] && !layout.iconIsNeeded, "a new install shows the app icon alone")
        layout.hidesIcon = true
        suite.expect(layout.items == [.appIcon] && layout.iconIsNeeded,
                     "the icon stays while nothing else would lead back to the app")
        layout.controls = ["first", "second"]
        suite.expect(layout.items == [.control("second"), .control("first")] && !layout.iconIsNeeded,
                     "one button is enough for the icon to go, and a new one sits to the left")
        layout.controls = []
        layout.metrics = ["cpu", "memory"]
        suite.expect(layout.items == [.metric("cpu"), .metric("memory")], "so is one reading")
        layout.hidesIcon = false
        suite.expect(layout.items.first == .appIcon, "combined readings follow the icon in its own item")
        layout.separateMetrics = true
        suite.expect(layout.items.last == .appIcon, "separate readings sit to its left")
        layout = MenuBarEditorLayout(hidesIcon: true, islandHidesIcon: true)
        suite.expect(layout.items.isEmpty && !layout.iconIsNeeded, "Dynamic Island stands in for the icon by itself")

        let order = ["cpu", "gpu", "memory"]
        suite.expect(MenuBarEditorLayout.moving("memory", before: "cpu", in: order) == ["memory", "cpu", "gpu"]
                     && MenuBarEditorLayout.moving("cpu", before: "memory", in: order) == ["gpu", "cpu", "memory"],
                     "a reading lands in front of the one it was dropped on")
        suite.expect(MenuBarEditorLayout.moving("cpu", before: "cpu", in: order) == order
                     && MenuBarEditorLayout.moving("unknown", before: "cpu", in: order) == order,
                     "dropping a reading on itself, or one that is not listed, changes nothing")

        let screen = CGRect(x: -1000, y: 200, width: 1000, height: 800)
        let below = CGRect(x: -1000, y: 200, width: 1000, height: 763)
        suite.expect(MenuBarEditorLayout.menuBarFrame(screen: screen, visible: below, thickness: 24)
                        == CGRect(x: -1000, y: 963, width: 1000, height: 37),
                     "a drop is taken over the whole height of the bar, beside a notch too")
        suite.expect(MenuBarEditorLayout.menuBarFrame(screen: screen, visible: screen, thickness: 24)
                        == CGRect(x: -1000, y: 976, width: 1000, height: 24),
                     "a bar that hides itself still takes a drop")
    }

    /// A row that is renamed or removed would leave a button that does nothing.
    private static func tools(_ suite: TestSuite) {
        func source(_ file: String) -> String {
            (try? String(contentsOfFile: "Sources/Vorssaint/\(file)", encoding: .utf8)) ?? ""
        }
        let ids = source("Services/CommandBar/ToolMenuBarControls.swift")
            .components(separatedBy: "Tool(id: \"").dropFirst()
            .compactMap { $0.components(separatedBy: "\"").first }
        let rows = source("Services/CommandBar/CommandBarCatalog.swift")
        let dead = ids.filter { $0.hasPrefix("action.") && !rows.contains("id: \"\($0)\"") }
        suite.expect(ids.count > 15 && dead.isEmpty, "every tool button has its Command Bar row, missing \(dead)")
        suite.expect(Set(ids).count == ids.count, "no two tools share a pin")

        // A tool that closes on a click outside must not count its own button
        // as outside, or the click that should close it opens it again.
        let toggled = ["action.quickLauncher": "Services/QuickTools/QuickLauncherService.swift",
                       "action.scratchpad": "Services/QuickTools/ScratchpadService.swift",
                       "action.snippetLibrary": "Services/Snippets/SnippetLibraryService.swift",
                       "action.clipboardWindow": "Services/Clipboard/ClipboardHistoryService.swift",
                       "action.cameraPreview": "Services/QuickTools/CameraPreviewService.swift",
                       "action.quitAllApps": "Services/QuickTools/QuitAppsPanelController.swift",
                       "open.commandBar": "Services/CommandBar/CommandBarService.swift"]
        for (id, file) in toggled {
            suite.expect(source(file).components(separatedBy: "!PinnedStatusItem.takesPress(event, for: \"\(id)\")").count == 3,
                         "\(id) leaves a press on its own button alone, in this app and in others")
        }
        suite.expect(source("Services/CommandBar/ToolMenuBarControls.swift").contains("ScratchpadService.shared.toggle(focusesFirst: false)")
                     && source("Services/QuickTools/ScratchpadService.swift").contains("if isVisible, !focusesFirst || panel?.isKeyWindow == true {"),
                     "a click on the Scratchpad's button closes it with the keyboard elsewhere, while its shortcut focuses it first")

        let symbols = source("Services/CommandBar/ToolMenuBarControls.swift")
            .components(separatedBy: "symbolName: \"").dropFirst()
            .compactMap { $0.components(separatedBy: "\"").first }
        let switches = AppFeature.allCases.filter { $0.soleSwitchKey != nil && !source("Services/CommandBar/ToolMenuBarControls.swift").contains("feature: .\($0.rawValue),") }
        suite.expect(symbols.count == ids.count && Set(symbols).count == symbols.count
                     && Set(symbols).isDisjoint(with: switches.map(\.symbolName)),
                     "two buttons side by side never look the same")
    }

    /// The app icon may only go while something else leads back to the app.
    private static func hiddenIcon(_ suite: TestSuite) {
        func hides(option: Bool = true, separate: Bool = false, metrics: Int = 0, pins: Int,
                   title: Int = 0, signal: Bool = false) -> Bool {
            MenuBarSpacingSupport.shouldHideMainStatusItem(
                optionEnabled: option, separateMetrics: separate, metricItemsShown: metrics,
                pinnedItemsShown: pins, renderedTitleLength: title, mustShowForSignal: signal)
        }
        suite.expect(hides(pins: 1) && hides(separate: true, pins: 1), "a pinned button lets the app icon go")
        suite.expect(!hides(pins: 0) && !hides(separate: true, pins: 0), "with the last button gone the icon returns")
        suite.expect(!hides(option: false, pins: 3), "a pin alone never hides the icon")
        suite.expect(!hides(pins: 1, title: 4) && !hides(pins: 1, signal: true),
                     "a countdown or something to signal keeps the item")
        suite.expect(MenuBarSpacingSupport.shouldHideStatusIcon(
                        optionEnabled: true, separateMetrics: false, metricsEnabled: false, pinnedItemsShown: 1,
                        renderedTitleLength: 4, mustShowForSignal: false),
                     "beside a pinned button a countdown does without the glyph")

        withDefaults { defaults in
            let fixture = Fixture(defaults: defaults, controls: [synthetic])
            defer { fixture.stop() }
            suite.expect(fixture.liveChanges.isEmpty, "nothing pinned reports nothing")
            fixture.store.setPinned(true, id: synthetic.id)
            suite.expect(fixture.liveChanges == [[synthetic.id]], "a new item is reported once it is there")
            fixture.items.last?.onUnpin?()
            suite.expect(fixture.liveChanges == [[synthetic.id], []], "and its removal brings the icon back")
        }
        let panel = (try? String(contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/MenuPanelView.swift",
                                 encoding: .utf8)) ?? ""
        let pinned = panel.components(separatedBy: "func pinnedPanel(").last?
            .components(separatedBy: "\n    }").first ?? ""
        suite.expect(pinned.contains("section(for: id") && !pinned.contains("sectionNavigation")
                     && !pinned.contains("footer") && !pinned.contains("header"),
                     "a pinned tab's icon opens that section alone, with no way to another one")
        let glyph = (try? String(contentsOfFile: "Sources/Vorssaint/App/StatusItemController.swift",
                                 encoding: .utf8)) ?? ""
        suite.expect(glyph.components(separatedBy: "!pinnedControlIDs.contains(KeepAwakeMenuBarControl.id)").count == 3,
                     "with the cup pinned, a session neither swaps the logo for a second cup nor brings it back")
        let source = (try? String(contentsOfFile: "Sources/Vorssaint/App/AppDelegate.swift", encoding: .utf8)) ?? ""
        let commands = source.components(separatedBy: "func pinnedItemAppCommands(").last?
            .components(separatedBy: "\n    }").first ?? ""
        suite.expect(commands.contains("openPanel(from: controlID)") && commands.contains("menuSettings") && commands.contains("openSettingsWindow()")
                     && commands.contains("menuQuit") && commands.contains("quitApp()"),
                     "every pinned button's menu leads to the panel, Settings and Quit")
        suite.expect(commands.contains("request(feature.settingsDestination)"),
                     "and Settings opens at what was clicked")
    }

    private static func alternatives(_ suite: TestSuite) {
        let control = MenuBarControl(id: "test.tab", feature: .urlCleaner, kind: .action, symbolName: "star",
                                     group: .panelTab, alternatives: [.colorPicker])
        withDefaults { defaults in
            let fixture = Fixture(defaults: defaults, controls: [control])
            defer { fixture.stop() }
            fixture.store.setPinned(true, id: control.id)
            fixture.available = [.colorPicker]
            fixture.availability.send()
            suite.expect(fixture.items.count == 1 && fixture.items[0].removals == 0,
                         "a tab shared by two features stays while one of them is installed")
            fixture.available = []
            fixture.availability.send()
            suite.expect(fixture.items[0].removals == 1, "and goes with the last one")
        }
    }

    /// The point of the catalog: the menu bar side never names a utility.
    private static func genericItemCode(_ suite: TestSuite) {
        for file in ["App/PinnedControlsController.swift", "App/PinnedStatusItem.swift",
                     "Core/MenuBarControls.swift", "Core/MenuBarEditorLayout.swift",
                     "UI/MenuBarPinMenu.swift", "UI/Settings/MenuBarEditor.swift"] {
            let source = (try? String(contentsOfFile: "Sources/Vorssaint/\(file)", encoding: .utf8)) ?? ""
            let named = AppFeature.allCases.filter {
                source.range(of: "\\.\($0.rawValue)\\b", options: .regularExpression) != nil
            }
            suite.expect(!source.isEmpty && named.isEmpty,
                         "\(file) names no utility, found \(named.map(\.rawValue))")
        }
    }

    /// A menu bar app is mostly idle, so it trades a little allocator speed for
    /// memory. The setting is read before any code runs, hence Info.plist.
    private static func compactMemory(_ suite: TestSuite) {
        let environment = NSDictionary(contentsOfFile: "Resources/Info.plist")?["LSEnvironment"] as? [String: String]
        suite.expect(environment == ["MallocSpaceEfficient": "1"], "the app starts with the compact allocator")
        let main = (try? String(contentsOfFile: "Sources/Vorssaint/main.swift", encoding: .utf8)) ?? ""
        let cleared = main.range(of: "unsetenv(\"MallocSpaceEfficient\")")
        let firstUse = main.range(of: "SettingsBackupSupport.command")
        suite.expect(cleared != nil && firstUse != nil && cleared!.lowerBound < firstUse!.lowerBound,
                     "nothing the app starts inherits that setting")
    }
}
