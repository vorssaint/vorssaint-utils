// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Hiding by app, against an in-memory copy of the system's list.
enum MenuBarAppTests {
    /// Stands in for the preferences file and the recovery journal.
    final class Store {
        var file: Data
        var owned = Set<String>()
        var writes = 0
        var beforeWrite: () -> Void = {}

        init(_ entries: [Any]) throws {
            file = try Self.encode(["trackedApplications": try Self.encode(entries), "untouched": "yes"] as [String: Any])
        }

        static func encode(_ value: Any) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        }

        var domain: [String: Any] {
            (try? PropertyListSerialization.propertyList(from: file, format: nil)) as? [String: Any] ?? [:]
        }
        var entries: NSArray? {
            (domain["trackedApplications"] as? Data)
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? NSArray
        }
        var switches: [String: Bool] { (try? MenuBarAppList(file).switches) ?? [:] }

        func replace(_ applications: Data) throws {
            var outer = domain
            outer["trackedApplications"] = applications
            file = try Self.encode(outer)
        }

        /// The user, or the system, changing a switch behind our back.
        func set(_ id: String, _ value: Bool) throws { try replace(MenuBarAppList(file).changing([id: value])) }

        @discardableResult
        func apply(_ hidden: Set<String>) throws -> MenuBarAppTransaction.Outcome {
            try MenuBarAppTransaction(read: { self.file }, write: {
                self.beforeWrite()
                try self.replace($0)
                self.writes += 1
            }, journal: { self.owned = $0 }).apply(hidden: hidden, owned: owned)
        }
    }

    static func key(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }
    static func program(_ url: String) -> [String: Any] { ["adhocBinary": ["_0": ["relative": url]]] }

    static func run(_ suite: TestSuite) {
        selection(suite)
        do {
            try format(suite)
            try owners(suite)
            try recovery(suite)
            try failures(suite)
        } catch {
            suite.expect(false, "hiding by app fixture failed: \(error)")
        }
        preferences(suite)
    }

    private static func selection(_ suite: TestSuite) {
        let choices = ["one": "hidden", "two": "always", "three": "unknown"]
        func hidden(_ state: MenuBarHiderSupport.DisplayState, always: Bool = true) -> Set<String> {
            MenuBarAppSelection.hidden(choices, state: state, alwaysEnabled: always)
        }
        suite.expect(hidden(.collapsed) == ["one", "two"], "collapsing hides both groups and nothing else")
        suite.expect(hidden(.expanded) == ["two"], "a click leaves the always-hidden apps hidden")
        suite.expect(hidden(.showAll).isEmpty, "a double click shows both groups")
        suite.expect(hidden(.collapsed, always: false) == ["one"],
                     "turning off the always-hidden section releases its apps")
    }

    private static func format(_ suite: TestSuite) throws {
        let visible = key("org.example.visible")
        let original: [Any] = [
            visible, ["isAllowed": true, "location": visible, "menuItemLocations": [visible], "other": 42] as [String: Any],
            key("org.example.manual"), ["isAllowed": false],
            key("com.vorssaint.utils"), ["isAllowed": true],
            key("com.vorssaint.utils.dev"), ["isAllowed": true],
            key("com.apple.system"), ["isAllowed": true],
            key("org.example.invalid"), ["isAllowed": 1],
            key("org.example.duplicate"), ["isAllowed": true],
            key("org.example.duplicate"), ["isAllowed": true],
            ["adhocBinary": ["_0": "tool"]], ["isAllowed": true],
            key("org.example.moved"), ["isAllowed": true, "location": visible] as [String: Any]
        ]
        let store = try Store(original)
        suite.expect(store.switches == ["org.example.visible": true, "org.example.manual": false],
                     "system items, Vorssaint itself, duplicates and unknown records are never offered")
        try store.apply(["org.example.visible"])
        suite.expect(store.switches["org.example.visible"] == false, "collapsing turns the switch off")
        try store.apply([])
        suite.expect(store.entries?.isEqual(to: original) == true && store.domain["untouched"] as? String == "yes",
                     "unknown fields, other records and their order survive a round trip")
        for broken in [["unpaired"], [["surprise": 1], ["isAllowed": true]]] as [[Any]] {
            let unknown = try Store(broken)
            suite.expect((try? unknown.apply(["org.example.visible"])) == nil && unknown.writes == 0,
                         "an unrecognized format is never written to")
        }
    }

    private static func owners(_ suite: TestSuite) throws {
        let tool = "file:///usr/local/bin/tool"
        // An editor whose switch last carried a tool run from its terminal, an
        // app that shares its switch, and a tool with a switch of its own.
        func record(_ items: [[String: Any]]) -> [String: Any] { ["isAllowed": true, "menuItemLocations": items] }
        let store = try Store([key("org.editor"), record([program("file:///usr/bin/swift")]),
                               key("org.host"), record([key("org.host"), key("org.helper")]),
                               program(tool), record([program(tool)]), key("org.odd"), record([[:]])])
        suite.expect(Set(store.switches.keys) == ["org.editor", "org.host", tool, "org.odd"],
                     "every switch is offered by its owner, whatever it last carried")
        let hidden = try store.apply(["org.editor", "org.host", tool])
        suite.expect(store.switches == ["org.editor": false, "org.host": false, tool: false, "org.odd": true],
                     "only the chosen switches change")
        suite.expect(hidden.list.members(of: "org.host") == ["org.host", "org.helper"]
                     && hidden.list.members(of: "org.editor") == ["org.editor"],
                     "a row names the other apps its switch covers, not passing tools")

        // Hidden switches still come back when what they carry changes.
        try store.replace(Store.encode([key("org.editor"), ["isAllowed": false],
                                        key("org.host"), ["isAllowed": false, "menuItemLocations": [key("org.new")]] as [String: Any],
                                        program(tool), ["isAllowed": false]] as [Any]))
        try store.apply([])
        suite.expect(store.switches.values.allSatisfy { $0 }, "a switch is restored after an update changes its items")

        let ours = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/Vorssaint").absoluteString
        for member in [key("com.vorssaint.utils.dev"), program(ours)] {
            let unsafe = try Store([key("org.editor"), record([member])])
            suite.expect(unsafe.switches.isEmpty, "a switch that carries our own toggle is never offered")
        }
    }

    private static func recovery(_ suite: TestSuite) throws {
        let mine = "org.example.mine", manual = "org.example.manual"
        let store = try Store([key(mine), ["isAllowed": true], key(manual), ["isAllowed": false]])
        store.beforeWrite = { suite.expect(store.owned == [mine], "the journal is written before the switch") }
        try store.apply([mine, manual])
        suite.expect(store.switches == [mine: false, manual: false] && store.owned == [mine],
                     "an app the user had already turned off is never claimed")
        try store.apply([mine, manual])
        suite.expect(store.writes == 1, "a repeated collapse writes nothing")

        // A crash keeps the journal; the next launch starts from it.
        suite.expect(try store.apply([]).changed, "a restore asks to be checked again")
        suite.expect(store.switches == [mine: true, manual: false] && store.owned == [mine],
                     "only our app comes back, and it stays journaled until confirmed")
        try store.set(mine, false)
        try store.apply([])
        suite.expect(store.switches[mine] == true, "a stale value written back by the system is undone")
        suite.expect(try !store.apply([]).changed && store.owned.isEmpty, "a confirmed restore clears the journal")
        try store.set(mine, false)
        try store.apply([])
        suite.expect(store.switches[mine] == false, "a later change by the user is respected")

        store.owned = [mine]
        try store.apply([])
        suite.expect(store.switches[mine] == true, "asking to show it again takes the switch over")
        try store.apply([])
        store.owned = ["org.example.updating"]
        try store.apply([])
        suite.expect(store.owned == ["org.example.updating"], "an app missing from the list is still owed a restore")
    }

    private static func failures(_ suite: TestSuite) throws {
        let id = "org.example.app"
        let store = try Store([key(id), ["isAllowed": true]])
        var reads = 0
        var owned = Set<String>()
        var writes = 0
        let raced = MenuBarAppTransaction(read: { reads += 1; return reads == 1 ? store.file : Data() },
                                          write: { _ in writes += 1 }, journal: { owned = $0 })
        do {
            _ = try raced.apply(hidden: [id], owned: [])
            suite.expect(false, "a concurrent change must stop the write")
        } catch MenuBarAppList.Failure.changed {
            suite.expect(writes == 0 && owned.isEmpty, "a concurrent change stops the write and the claim")
        }
        let ignored = MenuBarAppTransaction(read: { store.file }, write: { _ in }, journal: { owned = $0 })
        do {
            _ = try ignored.apply(hidden: [id], owned: [])
            suite.expect(false, "an ignored write must be reported")
        } catch MenuBarAppList.Failure.verification {
            suite.expect(owned == [id], "an unverified write keeps the app journaled")
        }
    }

    private static func preferences(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.menuBarHiderByApp] as? Bool == true,
                     "granting the folder is the only step needed to hide by app")
        let keys = SettingsBackupSupport.exportKeys()
        suite.expect(keys.contains(DefaultsKey.menuBarHiderByApp), "the mode travels in a backup")
        suite.expect(keys.isDisjoint(with: [DefaultsKey.menuBarHiderApps, DefaultsKey.menuBarHiderOwned,
                                            DefaultsKey.menuBarHiderVisibilityBookmark]),
                     "folder access, chosen apps and pending restores stay on this Mac")
        suite.expect(AppFeature.menuBarHider.permissions == [.filesAndFolders]
                     && AppFeature.menuBarHider.onboardingPermissions.isEmpty
                     && !AppFeature.menuBarHider.monitorsPermissionChanges(boolFor: { _ in true }),
                     "one folder is the only access, never requested at onboarding or polled")
        func reportsFolder(byApp: Bool, granted: Bool) -> Bool {
            AppFeature.activeFeatures(using: .filesAndFolders, isAvailable: { $0 == .menuBarHider },
                boolFor: { $0 == DefaultsKey.menuBarHiderEnabled || (byApp && $0 == DefaultsKey.menuBarHiderByApp) },
                stringFor: { _ in nil },
                dataFor: { granted && $0 == DefaultsKey.menuBarHiderVisibilityBookmark ? Data([1]) : nil })
                .contains(.menuBarHider)
        }
        suite.expect(reportsFolder(byApp: true, granted: true) && !reportsFolder(byApp: false, granted: true)
                     && !reportsFolder(byApp: true, granted: false),
                     "folder access is listed only while hiding by app uses it")
        let english = Mirror(reflecting: MenuBarByAppStrings.enUS).children.map { $0.value as? String ?? "" }
        for language in AppLanguage.allCases {
            let texts = Mirror(reflecting: FeatureStrings.menuBarByApp(language)).children.map { $0.value as? String ?? "" }
            suite.expect(texts.allSatisfy { !$0.isEmpty }
                         && (language == .enUS || zip(texts, english).allSatisfy { $0 != $1 }),
                         "hiding by app is translated for \(language)")
        }
    }
}
