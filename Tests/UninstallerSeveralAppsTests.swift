// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Several apps reviewed and removed together by the production model, in a
/// disposable home. Installed apps, signatures, Homebrew, Finder and the Trash
/// are the local doubles `UninstallerTrashTests` already uses.
enum UninstallerSeveralAppsTests {
    private typealias Fixture = UninstallerTrashTests
    private typealias Model = UninstallerTrashTests.AppUninstaller
    private typealias Package = UninstallerFlowTests.Package

    /// Three apps to choose from and one that stays, each with its own
    /// preferences and support folder. Editor and Player are signed for one
    /// group and embed the same helper.
    private final class Home {
        let url: URL
        let editor, player, notes, neighbor: URL
        let group, helperPreferences: URL
        static let groupID = "group.org.fixture.suite"
        static let helperID = "org.fixture.suite.helper"

        init() throws {
            url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("uninstaller-several-\(UUID())", isDirectory: true)
            let apps = url.appendingPathComponent("Applications", isDirectory: true)
            editor = apps.appendingPathComponent("Editor.app", isDirectory: true)
            player = apps.appendingPathComponent("Player.app", isDirectory: true)
            notes = apps.appendingPathComponent("Notes.app", isDirectory: true)
            neighbor = apps.appendingPathComponent("Neighbor.app", isDirectory: true)
            group = url.appendingPathComponent("Library/Group Containers/\(Self.groupID)", isDirectory: true)
            helperPreferences = url.appendingPathComponent("Library/Preferences/\(Self.helperID).plist")
            let fm = FileManager.default
            for folder in [UninstallerSupport.trashURL(home: url), group,
                           url.appendingPathComponent("Library/Preferences"),
                           url.appendingPathComponent("Library/Application Support")] {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            for app in [editor, player, notes, neighbor] {
                try Fixture.writeBundle(at: app, id: id(of: app))
                try Data(repeating: 1, count: 4096).write(to: preferences(of: app))
                try fm.createDirectory(at: support(of: app), withIntermediateDirectories: true)
            }
            for app in [editor, player] {
                try Fixture.writeBundle(at: app.appendingPathComponent("Contents/PlugIns/Helper.appex"), id: Self.helperID)
            }
            try Data("fixture".utf8).write(to: helperPreferences)
            Fixture.fixtureHome = url
            Fixture.fixtureGroups = [editor: [Self.groupID], player: [Self.groupID], notes: [], neighbor: []]
        }

        func id(of app: URL) -> String { "org.fixture." + app.deletingPathExtension().lastPathComponent.lowercased() }
        func preferences(of app: URL) -> URL {
            url.appendingPathComponent("Library/Preferences/\(id(of: app)).plist")
        }
        func support(of app: URL) -> URL {
            url.appendingPathComponent("Library/Application Support/\(id(of: app))", isDirectory: true)
        }
        func trashed(_ item: URL) -> URL {
            UninstallerSupport.trashURL(home: url).appendingPathComponent(item.lastPathComponent)
        }
    }

    static func run(_ suite: TestSuite) {
        rules(suite)
        for (name, scenario) in [
            ("one pass", onePass), ("kept app", keptApp), ("shared files", sharedFiles),
            ("two copies", twoCopies), ("unusual folder", unusualFolder),
            ("administrator prompt", administratorPrompt), ("late changes", lateChanges),
            ("left out", leftOut), ("Homebrew", homebrew), ("own moves", ownMoves),
        ] as [(String, (TestSuite, Model, Home) throws -> Void)] {
            let model = Model.shared
            defer { cleanUp(model) }
            do {
                try scenario(suite, model, Home())
            } catch {
                suite.expect(false, "the \(name) fixture failed: \(error)")
            }
        }
    }

    private static func cleanUp(_ model: Model) {
        Fixture.DispatchQueue.pending = []
        let brew = Fixture.HomebrewManager.shared
        brew.callback = nil
        brew.checkedURL = nil
        brew.togetherCallback = nil
        brew.checkedTogether = []
        brew.operation = nil
        model.reset()
        Fixture.NSWorkspace.shared.registered = [:]
        Fixture.NSWorkspace.shared.frontmostApplication = nil
        Fixture.NSWorkspace.shared.runningApplications = []
        Fixture.NSRunningApplication.quit = nil
        Fixture.fixtureGroups = [:]
        Fixture.fixtureSpotlightPaths = []
        Fixture.fixtureProtectedItems = []
        Fixture.afterMovingApp = nil
        Fixture.AppleScriptRunner.finder = nil
        try? FileManager.default.removeItem(at: Fixture.fixtureHome)
        Fixture.fixtureHome = nil
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Chooses the apps, then lets the scan and Homebrew answer.
    private static func review(_ model: Model, _ apps: [URL], packages: [String?]? = nil) {
        model.reset()
        _ = model.select(appURLs: apps)
        Fixture.DispatchQueue.drain()
        let answer = Fixture.HomebrewManager.shared
        if apps.count == 1 {
            answer.callback?(.success(nil))
        } else {
            answer.togetherCallback?((packages ?? apps.map { _ in nil }).map { .success($0.map { Package(id: $0) }) })
            Fixture.DispatchQueue.drain()
        }
    }

    private static func remove(_ model: Model) -> (freed: Int64, failed: Set<String>)? {
        model.removeSelected()
        Fixture.DispatchQueue.drain()
        guard case let .done(freed, failed) = model.phase else { return nil }
        return (freed, Set(failed.map(\.url.path)))
    }

    private static func row(_ model: Model, _ url: URL) -> Model.Leftover? {
        model.items.first { $0.url.path == url.path }
    }

    // MARK: Rules

    private static func rules(_ suite: TestSuite) {
        let editor = URL(fileURLWithPath: "/Applications/Editor.app")
        let player = URL(fileURLWithPath: "/Applications/Player.app")
        let note = URL(fileURLWithPath: "/Users/test/Desktop/note.txt")
        suite.expect(UninstallerSupport.droppedApplications(in: [note, player, editor]) == [editor, player],
                     "a drop keeps every app in it, by name, and ignores the documents around them")
        suite.expect(UninstallerSupport.droppedApplications(in: [note]) == [note]
                     && UninstallerSupport.droppedApplications(in: []).isEmpty,
                     "a drop without an app keeps its first item, so the refusal can explain it")
        let helper = editor.appendingPathComponent("Contents/PlugIns/Helper.appex")
        suite.expect(UninstallerSupport.isBundle(editor, partOf: editor)
                     && UninstallerSupport.isBundle(helper, partOf: editor)
                     && !UninstallerSupport.isBundle(URL(fileURLWithPath: "/Applications/Editor.app copy"), partOf: editor),
                     "an app and what it embeds are one bundle, a path that only starts the same is not")
        let claims = [(url: editor, groupIDs: Set(["one", "two"])), (url: player, groupIDs: Set(["two"]))]
        suite.expect(UninstallerSupport.exclusiveGroupIDs(["one", "two"], selectedURL: editor, claims: claims) == ["one"],
                     "a group another installed app is signed for is never exclusive")
        let known = [(url: editor, bundleID: "org.fixture.Shared"), (url: player, bundleID: "org.fixture.player"),
                     (url: helper, bundleID: "org.fixture.helper")]
        func owners(_ ids: [String], _ group: String? = nil) -> [URL] {
            UninstallerSupport.owners(of: ids, groupID: group, among: [editor, player],
                                      knownApplications: known, groupClaims: claims)
        }
        suite.expect(owners(["org.fixture.shared"]) == [editor] && owners(["org.fixture.helper"]) == [editor]
                     && owners([], "two") == [editor, player] && owners(["org.fixture.unknown"]).isEmpty,
                     "a file belongs to every selected app that carries its identifier or group")
    }

    // MARK: Scenarios

    private static func onePass(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        Fixture.InstalledApps.readings = 0
        review(model, [home.editor, home.notes, home.editor])
        let brew = Fixture.HomebrewManager.shared
        suite.expect(model.phase == .results && model.targets.map(\.url) == [home.editor, home.notes]
                     && model.target == nil && brew.checkedURL == nil,
                     "two apps chosen together open one review, and choosing one twice counts once")
        suite.expect(Fixture.InstalledApps.readings == 1 && brew.checkedTogether == [[home.editor, home.notes]],
                     "one reading of the installed apps and one Homebrew inventory answer for both")
        for app in [home.editor, home.notes] {
            let rows = model.items.filter { $0.appURL == app }
            suite.expect(Set(rows.map(\.url.path)) == Set([app, home.preferences(of: app), home.support(of: app)].map(\.path))
                         && rows.first?.category == .app && rows.allSatisfy { $0.include && $0.sharedBy.isEmpty },
                         "\(app.lastPathComponent) keeps its own rows, with the app first")
        }
        suite.expect(!model.items.contains { $0.url.path.contains("neighbor") || $0.url == home.group
                         || $0.url.path == home.helperPreferences.path },
                     "files of an app that stays are not offered")
        let size = model.selectedSize
        Fixture.InstalledApps.readings = 0
        Fixture.CommandBarService.forgotten = []
        let result = remove(model)
        suite.expect(Fixture.CommandBarService.forgotten == [home.editor, home.notes],
                     "the Command Bar forgets each removed app")
        suite.expect(result?.freed == size && result?.failed.isEmpty == true && Fixture.InstalledApps.readings == 1,
                     "one removal takes both apps and reads the installed apps once")
        suite.expect([home.editor, home.notes].allSatisfy {
                         !exists($0) && !exists(home.preferences(of: $0)) && !exists(home.support(of: $0))
                             && exists(home.trashed($0)) && exists(home.trashed(home.preferences(of: $0)))
                     } && exists(home.group) && exists(home.helperPreferences),
                     "both apps and their files are in the Trash, what Player still needs is not")
        suite.expect([home.player, home.neighbor].allSatisfy { exists($0) && exists(home.preferences(of: $0)) },
                     "the apps that were not chosen keep their files")

        // Reading the installed apps opens every one of them, and only a file
        // that could belong to another app needs it.
        review(model, [home.player, home.neighbor])
        for item in model.items where item.category != .app { model.setInclude(false, for: item.id) }
        Fixture.InstalledApps.readings = 0
        suite.expect(remove(model)?.failed.isEmpty == true && Fixture.InstalledApps.readings == 0
                     && !exists(home.player) && !exists(home.neighbor) && exists(home.preferences(of: home.player)),
                     "removing only the apps leaves their files alone and does not read the installed apps")
    }

    private static func keptApp(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        // Found by name only, so it starts unchecked.
        let named = home.url.appendingPathComponent("Library/Caches/Player", isDirectory: true)
        try FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        let own = [home.preferences(of: home.player), home.support(of: home.player)]
        func isIncluded(_ url: URL) -> Bool? { row(model, url)?.include }

        review(model, [home.player])
        if let app = row(model, home.player) { model.setInclude(false, for: app.id) }
        suite.expect(isIncluded(home.player) == false && own.allSatisfy { isIncluded($0) == true },
                     "for one app, clearing its row still cleans only its files")

        review(model, [home.editor, home.player, home.notes])
        guard let app = row(model, home.player), let preferences = row(model, own[0]) else {
            suite.expect(false, "the review lists Player and its preferences")
            return
        }
        suite.expect(isIncluded(named) == false && own.allSatisfy { isIncluded($0) == true },
                     "a group starts with the same rows checked as one app")
        model.setInclude(false, for: app.id)
        suite.expect(own.allSatisfy { isIncluded($0) == false }
                     && isIncluded(home.preferences(of: home.editor)) == true && isIncluded(home.editor) == true,
                     "keeping one app of a group keeps its files, and nothing changes for the others")
        model.setInclude(true, for: app.id)
        suite.expect(own.allSatisfy { isIncluded($0) == true } && isIncluded(named) == false,
                     "choosing it again offers its files as the scan did")
        model.setInclude(false, for: preferences.id)
        suite.expect(isIncluded(home.player) == true && isIncluded(own[0]) == false && isIncluded(own[1]) == true,
                     "a single file can still be left out")
        model.setInclude(false, for: app.id)
        model.setInclude(true, for: app.id)
        suite.expect(isIncluded(own[0]) == false && isIncluded(own[1]) == true,
                     "a file left out by hand stays out when its app is chosen again")
        model.setAllIncluded(false)
        model.setInclude(true, for: app.id)
        suite.expect(model.items.filter(\.include).map(\.id) == [app.id],
                     "after clearing everything, choosing an app brings back none of the files")
        model.setAllIncluded(true)
        model.setInclude(false, for: app.id)

        let helper = home.editor.appendingPathComponent("Contents/Library/LoginItems/Agent.app", isDirectory: true)
        Fixture.NSWorkspace.shared.runningApplications = [home.editor, helper, home.player, home.neighbor, home.notes].map {
            Fixture.NSRunningApplication("org.fixture.running", url: $0)
        }
        var quit: [URL?] = []
        Fixture.NSRunningApplication.quit = { quit.append($0) }
        model.removeSelected()
        suite.expect(quit == [home.editor, helper, home.notes] && model.busyTargets.map(\.url) == [home.editor, home.notes],
                     "only the apps that leave are asked to quit and named while they go")
        Fixture.NSWorkspace.shared.runningApplications = []
        Fixture.DispatchQueue.drain()
        suite.expect(model.phase != .removing && !exists(home.editor) && exists(home.player) && own.allSatisfy(exists),
                     "the kept app stays with everything it owns")
    }

    private static func sharedFiles(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        review(model, [home.editor])
        suite.expect(row(model, home.group) == nil && row(model, home.helperPreferences) == nil,
                     "one app alone never offers what another installed app also owns")

        let agentID = "org.fixture.suite.agent"
        let agent = "Contents/Library/LoginItems/Agent.app"
        for app in [home.editor, home.player] {
            try Fixture.writeBundle(at: app.appendingPathComponent(agent), id: agentID)
        }
        let agentPreferences = home.url.appendingPathComponent("Library/Preferences/\(agentID).plist")
        try Data("fixture".utf8).write(to: agentPreferences)
        review(model, [home.editor, home.player])
        let shared = [home.group, home.helperPreferences, agentPreferences]
        suite.expect(shared.allSatisfy { file in
                         model.items.filter { $0.url.path == file.path }.count == 1
                             && row(model, file)?.sharedBy == [home.editor, home.player]
                             && row(model, file)?.include == true
                     },
                     "files both chosen apps own are offered once, and say which apps own them")
        guard let editor = row(model, home.editor), let player = row(model, home.player),
              let group = row(model, home.group) else {
            suite.expect(false, "the review lists both apps and the shared group")
            return
        }
        model.setInclude(false, for: group.id)
        for include in [false, true] { [editor, player].forEach { model.setInclude(include, for: $0.id) } }
        suite.expect(row(model, home.group)?.include == false && row(model, home.helperPreferences)?.include == true,
                     "a shared file left out by hand stays out whichever app is chosen again")
        model.setInclude(true, for: group.id)
        model.setInclude(false, for: player.id)
        model.setInclude(true, for: group.id)
        suite.expect(shared.allSatisfy { file in row(model, file).map { !$0.include && model.isHeld($0) } == true }
                     && row(model, home.preferences(of: home.editor))?.include == true,
                     "keeping one of the apps keeps what it shares, which cannot be chosen anymore")
        model.setInclude(true, for: player.id)
        suite.expect(shared.allSatisfy { file in row(model, file).map { $0.include && !model.isHeld($0) } == true },
                     "choosing the app again offers its shared files again")
        model.setAllIncluded(false)
        model.setAllIncluded(true)
        suite.expect(model.items.allSatisfy { $0.include && !model.isHeld($0) },
                     "selecting everything includes the shared files with their apps")
        // macOS can go on listing an app, or one inside it, under its new path in the Trash.
        Fixture.NSWorkspace.shared.registered = [Home.helperID: [home.trashed(home.player)],
                                                 agentID: [home.trashed(home.player).appendingPathComponent(agent)]]
        let result = remove(model)
        suite.expect(result?.failed.isEmpty == true && shared.allSatisfy { !exists($0) && exists(home.trashed($0)) },
                     "shared files go once every app that owns them is in the Trash")

        let nesting = try Home()
        let inner = nesting.support(of: nesting.editor).appendingPathComponent(nesting.id(of: nesting.player))
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        Fixture.NSWorkspace.shared.registered = [:]
        review(model, [nesting.editor, nesting.player])
        suite.expect(row(model, inner) == nil
                     && row(model, nesting.support(of: nesting.editor))?.sharedBy == [nesting.editor, nesting.player],
                     "a folder that holds a file of another chosen app belongs to both")
        try? FileManager.default.removeItem(at: nesting.url)

        let other = try Home()
        defer { try? FileManager.default.removeItem(at: home.url) }
        Fixture.NSWorkspace.shared.registered = [:]
        Fixture.fixtureGroups[other.neighbor] = [Home.groupID]
        try Fixture.writeBundle(at: other.neighbor.appendingPathComponent("Contents/PlugIns/Helper.appex"), id: Home.helperID)
        review(model, [other.editor, other.player])
        suite.expect(model.items.count == 6 && row(model, other.group) == nil && row(model, other.helperPreferences) == nil,
                     "files an app outside the selection also owns are not offered")
    }

    private static func twoCopies(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        let copy = home.url.appendingPathComponent("Applications/Editor Copy.app", isDirectory: true)
        try Fixture.writeBundle(at: copy, id: home.id(of: home.editor))
        let oldGroupID = "group.org.fixture.old"
        Fixture.fixtureGroups[copy] = [oldGroupID]
        try Fixture.writeBundle(at: copy.appendingPathComponent("Contents/PlugIns/Only.appex"), id: "org.fixture.only")
        let copyOnly = [home.url.appendingPathComponent("Library/Preferences/org.fixture.only.plist"),
                        home.url.appendingPathComponent("Library/Group Containers/\(oldGroupID)", isDirectory: true)]
        try Data("fixture".utf8).write(to: copyOnly[0])
        try FileManager.default.createDirectory(at: copyOnly[1], withIntermediateDirectories: true)
        review(model, [copy, home.notes])
        suite.expect(copyOnly.allSatisfy { row(model, $0) == nil },
                     "a copy claims nothing while the app it copies stays, not even what only the copy carries")
        let files = [home.preferences(of: home.editor), home.support(of: home.editor)]
        review(model, [home.editor, home.notes])
        suite.expect(files.allSatisfy { row(model, $0) == nil } && row(model, home.preferences(of: home.notes)) != nil,
                     "a copy that stays keeps the files of the app it copies, and only those")
        review(model, [home.editor, copy])
        suite.expect(files.allSatisfy { row(model, $0)?.sharedBy == [home.editor, copy] },
                     "two chosen copies offer their files once, for both")
        let result = remove(model)
        suite.expect(result?.failed.isEmpty == true && !exists(home.editor) && !exists(copy)
                     && files.allSatisfy { !exists($0) },
                     "the files go with the last copy")

        // Another app that only shares its name with Editor.
        let second = try Home()
        defer { try? FileManager.default.removeItem(at: home.url) }
        let namesake = second.url.appendingPathComponent("Applications/Other/Editor.app", isDirectory: true)
        try Fixture.writeBundle(at: namesake, id: "org.other.writer")
        Fixture.fixtureGroups[namesake] = []
        let named = second.url.appendingPathComponent("Library/Application Support/Editor", isDirectory: true)
        try FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        review(model, [second.editor, namesake])
        suite.expect(row(model, named)?.sharedBy == [second.editor, namesake] && row(model, named)?.include == false,
                     "a folder that only matches the name of two chosen apps is offered once, for both, unchecked")
    }

    private static func unusualFolder(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        // No lookup of installed apps covers this folder.
        let portable = home.url.appendingPathComponent("Portable/Player.app", isDirectory: true)
        try FileManager.default.createDirectory(at: portable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: home.player, to: portable)
        Fixture.fixtureGroups[portable] = [Home.groupID]
        let shared = [home.group, home.helperPreferences]
        // Named after the shared helper, but identified as Editor's own.
        let plugin = home.url.appendingPathComponent("Library/Application Support/\(Home.helperID).bundle", isDirectory: true)
        try Fixture.writeBundle(at: plugin, id: home.id(of: home.editor))
        review(model, [home.editor, portable])
        suite.expect(shared.allSatisfy { row(model, $0)?.sharedBy == [home.editor, portable] },
                     "a chosen app shares its files wherever it is kept")
        suite.expect(row(model, plugin)?.sharedBy == [home.editor, portable],
                     "a file two identifiers name belongs to the owners of both")
        if let app = row(model, portable) { model.setInclude(false, for: app.id) }
        suite.expect(remove(model)?.failed.isEmpty == true && !exists(home.editor) && exists(portable)
                     && shared.allSatisfy(exists) && exists(plugin),
                     "keeping it keeps what it shares")
    }

    private static func administratorPrompt(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        let daemon = home.preferences(of: home.notes)
        Fixture.fixtureProtectedItems = [home.player, daemon]
        var requests: [[String]] = []
        Fixture.AppleScriptRunner.finder = { requests.append($0) }
        review(model, [home.editor, home.player, home.notes])
        let declined = remove(model)
        suite.expect(requests == [[home.player.path, daemon.path]],
                     "everything that needs an administrator goes to Finder in one request")
        suite.expect(declined?.failed == Set([home.player, daemon, home.group, home.helperPreferences].map(\.path))
                     && exists(home.group) && exists(home.helperPreferences),
                     "declining it keeps the app, and what the app shares with one that is gone")
        suite.expect(!exists(home.editor) && !exists(home.notes) && !exists(home.preferences(of: home.editor)),
                     "the rest of the selection is still removed")

        requests = []
        let second = try Home()
        defer { try? FileManager.default.removeItem(at: home.url) }
        Fixture.fixtureProtectedItems = [second.player, second.preferences(of: second.notes), second.helperPreferences]
        Fixture.AppleScriptRunner.finder = { paths in
            requests.append(paths)
            for path in paths {
                let item = URL(fileURLWithPath: path)
                try? FileManager.default.moveItem(at: item, to: second.trashed(item))
            }
        }
        review(model, [second.editor, second.player, second.notes])
        let accepted = remove(model)
        suite.expect(accepted?.failed.isEmpty == true && !exists(second.group) && !exists(second.helperPreferences)
                     && requests == [[second.player.path, second.preferences(of: second.notes).path],
                                     [second.helperPreferences.path]],
                     "accepting it finishes every app, and only a protected file they share asks again")
    }

    private static func lateChanges(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        // Another app starts using what they share once the removal is under way.
        review(model, [home.editor, home.player])
        Fixture.afterMovingApp = {
            Fixture.fixtureGroups[home.neighbor] = [Home.groupID]
            try Fixture.writeBundle(at: home.neighbor.appendingPathComponent("Contents/PlugIns/Helper.appex"), id: Home.helperID)
        }
        suite.expect(remove(model)?.failed == [home.group.path, home.helperPreferences.path]
                     && !exists(home.editor) && !exists(home.player),
                     "a shared file another app claims by the time its owners are gone stays")
        try? FileManager.default.removeItem(at: home.url)

        /// Removes Editor and Player after something changed, and checks that
        /// exactly these files stayed.
        func removal(_ label: String, keeps: (Home) -> [URL], after change: (Home) throws -> Void) throws {
            Fixture.afterMovingApp = nil
            Fixture.NSWorkspace.shared.registered = [:]
            let home = try Home()
            defer { try? FileManager.default.removeItem(at: home.url) }
            review(model, [home.editor, home.player])
            try change(home)
            let result = remove(model)
            let all = [home.editor, home.player].flatMap { [$0, home.preferences(of: $0), home.support(of: $0)] }
                + [home.group, home.helperPreferences]
            let kept = Set(keeps(home).map(\.path))
            suite.expect(all.allSatisfy { exists($0) == kept.contains($0.path) }
                         && result?.failed.filter { !$0.hasSuffix(".app") } == kept.filter { !$0.hasSuffix(".app") }, label)
        }
        for isEditor in [true, false] {
            func app(_ home: Home) -> URL { isEditor ? home.editor : home.player }
            let name = isEditor ? "Editor" : "Player"
            func everything(_ home: Home) -> [URL] {
                [app(home), home.preferences(of: app(home)), home.support(of: app(home)), home.group, home.helperPreferences]
            }
            try removal("\(name) comes back as soon as it leaves and keeps its files and the shared ones", keeps: everything) { home in
                Fixture.afterMovingApp = {
                    guard !exists(app(home)) else { return }
                    Fixture.afterMovingApp = nil
                    try Fixture.writeBundle(at: app(home), id: home.id(of: app(home)))
                }
            }
            try removal("\(name) replaced since the review keeps everything it owns", keeps: everything) { home in
                try Fixture.writeBundle(at: app(home), id: home.id(of: app(home)))
            }
            try removal("a copy of \(name) registered elsewhere keeps its files and the shared ones", keeps: {
                everything($0).filter { $0.pathExtension != "app" }
            }) { home in
                let copy = home.url.appendingPathComponent("Portable/Copy.app", isDirectory: true)
                try Fixture.writeBundle(at: copy, id: home.id(of: app(home)))
                Fixture.NSWorkspace.shared.registered = [home.id(of: app(home)): [copy]]
            }
        }
        try removal("a file replaced since the review stays", keeps: { [$0.support(of: $0.editor)] }) { home in
            let support = home.support(of: home.editor)
            try FileManager.default.removeItem(at: support)
            try FileManager.default.createSymbolicLink(at: support, withDestinationURL: home.neighbor)
        }
        try removal("an app something else takes away keeps its files and the shared ones", keeps: {
            [$0.preferences(of: $0.player), $0.support(of: $0.player), $0.group, $0.helperPreferences]
        }) { home in
            Fixture.afterMovingApp = {
                Fixture.afterMovingApp = nil
                try FileManager.default.removeItem(at: home.player)
            }
        }
        try removal("an app taken out of the Trash meanwhile keeps what it shares", keeps: { [$0.group, $0.helperPreferences] }) { home in
            Fixture.afterMovingApp = {
                guard exists(home.trashed(home.player)) else { return }
                Fixture.afterMovingApp = nil
                let back = home.url.appendingPathComponent("Portable/Player.app", isDirectory: true)
                try FileManager.default.createDirectory(at: back.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: home.trashed(home.player), to: back)
                Fixture.fixtureGroups[back] = [Home.groupID]
                Fixture.NSWorkspace.shared.registered = [Home.helperID: [back]]
            }
        }
        try removal("what the apps no longer carry or are no longer signed for stays", keeps: { [$0.group, $0.helperPreferences] }) { home in
            for app in [home.editor, home.player] {
                try FileManager.default.removeItem(at: app.appendingPathComponent("Contents/PlugIns/Helper.appex"))
                Fixture.fixtureGroups[app] = []
            }
        }

        let third = try Home()
        let link = third.url.appendingPathComponent("Applications/Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: third.neighbor)
        let brew = Fixture.HomebrewManager.shared
        model.reset()
        _ = model.select(appURLs: [link, third.editor, third.player])
        Fixture.DispatchQueue.drain()
        // An update replaces Player while the scan runs.
        try Fixture.writeBundle(at: third.player, id: third.id(of: third.player))
        brew.togetherCallback?([.success(nil), .success(nil)])
        suite.expect(model.phase == .scanning && model.items.isEmpty,
                     "what was read before an app changed is not reviewed")
        Fixture.DispatchQueue.drain()
        brew.togetherCallback?([.success(nil), .success(nil)])
        suite.expect(model.phase == .results && model.targets.map(\.url) == [third.editor, third.player]
                     && model.refusals.map(\.name) == ["Link"],
                     "the group is read again instead of being lost")
        model.reset()
        _ = model.select(appURLs: [third.editor, third.player])
        Fixture.DispatchQueue.drain()
        for app in [third.editor, third.player] { try FileManager.default.removeItem(at: app) }
        brew.togetherCallback?([.success(nil), .success(nil)])
        suite.expect(model.phase == .empty && model.targets.isEmpty && model.refusals.map(\.name) == ["Editor", "Player"],
                     "a group that vanished during its scan goes back to the start page with the reason")
    }

    private static func leftOut(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        let link = home.url.appendingPathComponent("Applications/Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.neighbor)
        let note = home.url.appendingPathComponent("Applications/Broken.app", isDirectory: true)
        try FileManager.default.createDirectory(at: note, withIntermediateDirectories: true)
        suite.expect(!model.select(appURLs: [link, note]) && model.phase == .empty
                     && model.refusals.map(\.refusal) == [.link, .unidentified],
                     "a selection of apps that are all refused stays on the start page with every reason")
        review(model, [link, home.editor, home.notes, note], packages: [nil, nil])
        suite.expect(model.targets.map(\.url) == [home.editor, home.notes]
                     && model.refusals.map(\.name) == ["Link", "Broken"],
                     "apps that cannot be uninstalled are named beside the review of the others")
        model.clearRefusal()
        suite.expect(!model.select(appURLs: [home.url.appendingPathComponent("note.txt")])
                     && model.phase == .results && model.refusals.map(\.name) == ["Link", "Broken"],
                     "an open review keeps naming them, whatever view opens or stray file is dropped")
        model.reset()
        model.clearRefusal()
        suite.expect(model.refusals.isEmpty, "a new start forgets them")
    }

    private static func homebrew(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        let brew = Fixture.HomebrewManager.shared
        let uninstalledBefore = brew.uninstalled
        let panel = UUID()
        model.reset()
        _ = model.select(appURLs: [home.editor, home.player, home.notes], host: panel)
        Fixture.DispatchQueue.drain()
        brew.togetherCallback?([.success(nil), .success(Package(id: "player")), .success(nil)])
        suite.expect(model.phase == .scanning && model.targets.map(\.url) == [home.editor, home.notes]
                     && model.refusals == [UninstallerSupport.RefusedApp(name: "Player", refusal: .homebrewApp)],
                     "an app Homebrew manages leaves the group and says so")
        model.cancelHostedScan(from: UUID())
        suite.expect(model.phase == .scanning, "the scan without it still belongs to the panel that started it")
        Fixture.DispatchQueue.drain()
        suite.expect(model.phase == .results && brew.checkedTogether.count == 1 && row(model, home.player) == nil
                     && row(model, home.group) == nil && row(model, home.helperPreferences) == nil,
                     "one inventory was enough, and what the others share with it is not offered either")
        suite.expect(remove(model)?.failed.isEmpty == true && exists(home.player) && exists(home.group)
                     && exists(home.preferences(of: home.player)) && brew.uninstalled == uninstalledBefore,
                     "the removal leaves the managed app to Homebrew")

        let second = try Home()
        defer { try? FileManager.default.removeItem(at: home.url) }
        model.reset()
        _ = model.select(appURLs: [second.editor, second.player, second.notes], host: panel)
        let late = brew.togetherCallback
        Fixture.DispatchQueue.drain()
        late?([.success(nil), .failure(.unavailable), .success(nil)])
        suite.expect(model.targets.map(\.url) == [second.editor, second.notes]
                     && model.refusals == [UninstallerSupport.RefusedApp(name: "Player", refusal: .homebrewUnverified)],
                     "an app Homebrew could not decide about is left out too, without saying Homebrew manages it")
        model.cancelHostedScan(from: panel)
        suite.expect(model.phase == .empty, "its panel can still cancel the scan of the others")
        _ = model.select(appURLs: [second.editor, second.notes])
        late?([.success(Package(id: "editor")), .success(nil), .success(nil)])
        suite.expect(model.phase == .scanning && model.targets.count == 2 && model.refusals.isEmpty,
                     "a late answer about a cancelled group changes nothing")
        review(model, [second.editor, second.player], packages: ["editor", "player"])
        suite.expect(model.phase == .empty && model.targets.isEmpty && model.refusals.map(\.name) == ["Editor", "Player"],
                     "a group Homebrew manages entirely goes back to the start page with the reason")
        review(model, [second.editor, second.player], packages: [nil, "player"])
        suite.expect(model.phase == .results && model.target?.url == second.editor && model.canRemoveSelected
                     && brew.checkedURL == nil && model.refusals.map(\.name) == ["Player"],
                     "one app left on its own is reviewed on its own")

        let link = second.url.appendingPathComponent("Applications/Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second.neighbor)
        model.reset()
        _ = model.select(appURLs: [link, second.editor, second.notes])
        Fixture.DispatchQueue.drain()
        brew.togetherCallback?([.failure(.unavailable), .failure(.unavailable)])
        suite.expect(model.phase == .results && model.homebrewCheckFailed && !model.canRemoveSelected,
                     "a failed Homebrew check keeps the review and blocks the removal of every app")
        brew.checkedTogether = []
        model.retryHomebrewCheck()
        Fixture.DispatchQueue.drain()
        brew.togetherCallback?([.success(nil), .success(nil)])
        suite.expect(brew.checkedTogether == [[second.editor, second.notes]] && model.canRemoveSelected
                     && model.refusals.map(\.name) == ["Link"],
                     "refreshing checks the same apps again and keeps the names of the ones left out")
    }

    private static func ownMoves(_ suite: TestSuite, _ model: Model, _ home: Home) throws {
        Fixture.NSWorkspace.shared.frontmostApplication = Fixture.NSRunningApplication("com.apple.finder")
        let apps = [home.editor, home.notes]
        let identities = apps.compactMap { UninstallerSupport.fileIdentity(at: $0) }
        review(model, apps)
        guard remove(model)?.failed.isEmpty == true, identities.count == 2 else {
            suite.expect(false, "both apps must reach the Trash")
            return
        }
        let finished = model.phase
        for (app, identity) in zip(apps, identities) {
            guard let move = UninstallerSupport.TrashMove(from: app, to: home.trashed(app), inode: identity.inode,
                                                          home: home.url) else {
                suite.expect(false, "the uninstaller's own move must otherwise qualify for an offer")
                return
            }
            Fixture.Watcher.offer(move)
            suite.expect(model.phase == finished, "removing several apps does not offer to clean up after its own moves")
        }
    }
}
