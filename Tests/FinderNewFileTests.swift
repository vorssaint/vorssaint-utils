// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreFoundation
import Foundation
import FinderSync
import notify

enum FinderNewFileTests {
    static func run(_ suite: TestSuite) {
        checkIO(suite)
        checkIsolatedMainRunLoop(suite)
        checkQueuedCreation(suite)
        checkMenuDestination(suite)
        checkMenuImages(suite)
        checkVolumeWatcherStartup(suite)
        checkVolumeWatcherThreads(suite)
        checkVolumeWatcher(suite)
        checkAtomicPublication(suite)
        checkClipboardCreation(suite)
        let extensionID = "com.vorssaint.utils.dev.finder-new-file"
        func ignored(_ output: String) -> Bool {
            FinderNewFileExtensionElection.isIgnored(output, identifier: extensionID)
        }
        suite.expect(ignored("-    \(extensionID)(1.0)\tUUID\t/path\n (1 plug-in)"),
                     "the exact extension has an ignore election")
        suite.expect(!ignored("+    \(extensionID)(1.0)\n (1 plug-in)")
                     && !ignored("?    \(extensionID)(1.0)\n (1 plug-in)")
                     && !ignored("     \(extensionID)(1.0)\n (1 plug-in)"),
                     "enabled, unknown and unmarked elections cannot confirm a reset")
        suite.expect(ignored("-    \(extensionID)(1.0)\n=    \(extensionID)(0.9)\n (2 plug-ins)")
                     && !ignored("-    \(extensionID)(1.0)\n+    \(extensionID)(0.9)\n (2 plug-ins)"),
                     "superseded copies are harmless but enabled copies are not")
        suite.expect(ignored(" (0 plug-ins)") && ignored("")
                     && !ignored("unexpected response")
                     && !ignored("-    com.vorssaint.utils.finder-new-file(1.0)\n (1 plug-in)"),
                     "only a successful empty or exact-identifier query confirms no active extension")

        var commands: [[String]] = []
        func reset(_ replies: [(Int32, String)]) -> Bool {
            commands.removeAll()
            return FinderNewFileExtensionElection.ensureIgnored(identifier: extensionID) { arguments in
                let index = commands.count
                commands.append(arguments)
                return index < replies.count ? replies[index] : (1, "")
            }
        }
        let query = ["-m", "-Av", "-i", extensionID]
        let change = ["-e", "ignore", "-i", extensionID]
        suite.expect(reset([(0, "  (no matches)\n")]) && commands == [query],
                     "an absent extension needs no change request")
        suite.expect(!reset([(1, "(no matches)")]) && commands == [query],
                     "a failed query never establishes absence")
        let enabled = "+    " + extensionID + "(1.0)"
        suite.expect(reset([(0, enabled), (0, ""), (0, "(no matches)")])
                     && commands == [query, change, query], "disablement is read back for the exact identifier")
        suite.expect(!reset([(0, enabled), (0, ""), (0, enabled)]), "a still-enabled extension prevents removal")

        suite.expect(FinderNewFileKind.selection(nil) == FinderNewFileKind.defaultKinds,
                     "new file defaults include Office formats")
        suite.expect(FinderNewFileKind.selection("xlsx,unknown,txt,txt") == [.text, .excel],
                     "file choices are sanitized and stable")
        suite.expect(FinderNewFileKind.selection("").isEmpty, "no selected file types stays empty")
        suite.expect(FinderNewFileStrings.supportedCodes == Set(AppLanguage.allCases.map(\.rawValue)),
                     "Finder new file supports every app language")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.finderNewFile(language)
            suite.expect(strings.title == FinderNewFileStrings.localized(language.rawValue).title,
                         "host and extension share the same Finder menu title: \(language)")
            suite.expect(!strings.title.isEmpty && !strings.description.isEmpty
                         && !strings.enable.isEmpty && !strings.page.isEmpty && !strings.text.isEmpty
                         && !strings.toolbarHint.isEmpty && !strings.restoreToolbar.isEmpty && !strings.restoreInstructions.isEmpty
                         && !strings.cancel.isEmpty && !strings.error.isEmpty && !strings.extensionWarning.isEmpty
                         && !strings.customTitle.isEmpty && !strings.addItem.isEmpty
                         && !strings.menuName.isEmpty && !strings.fileName.isEmpty && !strings.suffixLabel.isEmpty
                         && !strings.templateLabel.isEmpty && !strings.emptyTemplate.isEmpty
                         && !strings.templateHelp.isEmpty && !strings.invalidItem.isEmpty && !strings.defaultContent.isEmpty
                         && !strings.pasteAsText.isEmpty && !strings.pasteAsMarkdown.isEmpty
                         && !strings.emptyClipboardError.isEmpty,
                         "localized Finder labels are complete: \(language)")
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-new-file-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let first = try FinderNewFileCreator.create(.text, in: directory, templates: nil)
            try Data("keep".utf8).write(to: first)
            let second = try FinderNewFileCreator.create(.text, in: directory, templates: nil)
            suite.expect(first.lastPathComponent == "Untitled.txt"
                         && second.lastPathComponent == "Untitled 2.txt",
                         "repeated creation gets a unique filename")
            suite.expect(try Data(contentsOf: first) == Data("keep".utf8), "existing content is preserved")
            suite.expect(try Data(contentsOf: second).isEmpty, "new text is empty")
            let json = try FinderNewFileCreator.create(.json, in: directory, templates: nil)
            let value = try JSONSerialization.jsonObject(with: Data(contentsOf: json))
            suite.expect((value as? [String: Any])?.isEmpty == true, "JSON starts as a valid empty object")

            let templates = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/FinderNewFileTemplates", isDirectory: true)
            for kind in FinderNewFileKind.allCases where kind.usesTemplate {
                let file = try FinderNewFileCreator.create(kind, in: directory, templates: templates)
                let source = try Data(contentsOf: templates.appendingPathComponent("Blank.\(kind.rawValue)"))
                let actual = try Data(contentsOf: file)
                suite.expect(!source.isEmpty && actual == source, "template copied without alteration: \(kind)")
            }
            do {
                _ = try FinderNewFileCreator.create(.excel, in: directory, templates: nil)
                suite.expect(false, "missing document template must not create an empty Office file")
            } catch {
                suite.expect(true, "missing document template rejected")
            }
            var custom = FinderNewFileItem(title: "Python", filename: "main", suffix: ".py")
            guard let normalized = custom.normalized else {
                suite.expect(false, "valid custom item"); return
            }
            custom = normalized
            let customFirst = try FinderNewFileCreator.create(custom, in: directory, templateDirectory: nil)
            let customSecond = try FinderNewFileCreator.create(custom, in: directory, templateDirectory: nil)
            suite.expect(customFirst.lastPathComponent == "main.py" && customSecond.lastPathComponent == "main 2.py",
                         "custom filename and suffix use exclusive numbered creation")
            suite.expect(try Data(contentsOf: customFirst).isEmpty, "custom blank file is empty")
            var noSuffix = custom
            noSuffix.filename = ".env"
            noSuffix.suffix = ""
            let hidden = try FinderNewFileCreator.create(noSuffix, in: directory, templateDirectory: nil)
            suite.expect(hidden.lastPathComponent == ".env", "extensionless hidden filename supported")
            var compound = custom
            compound.filename = "config"
            compound.suffix = "local.json"
            let compoundFile = try FinderNewFileCreator.create(compound, in: directory, templateDirectory: nil)
            suite.expect(compoundFile.lastPathComponent == "config.local.json", "compound suffix supported")
            let migrated = FinderNewFileItem.items("", legacySelection: "txt",
                legacyCustom: FinderNewFileItem.encode([custom]))
            suite.expect(migrated.count == FinderNewFileKind.allCases.count + 1
                         && migrated.filter(\.isEnabled).map(\.id) == [FinderNewFileKind.text.itemID, custom.id],
                         "legacy configuration migrates built-ins and custom entries")
            var edited = migrated.first { $0.builtIn == .word }!
            edited.filename = "Report"
            edited.enabled = true
            let ordered = [custom, edited] + migrated.filter { $0.id != custom.id && $0.id != edited.id }
            let movedDown = FinderNewFileItem.reordered(ordered, moving: custom.id, to: edited.id)
            suite.expect(movedDown.map(\.id) == [edited.id, custom.id] + ordered.dropFirst(2).map(\.id),
                         "dragging a custom entry down across a built-in preserves identities")
            let movedUp = FinderNewFileItem.reordered(movedDown, moving: custom.id, to: edited.id)
            suite.expect(movedUp == ordered, "dragging upward restores the original mixed order")
            suite.expect(FinderNewFileItem.reordered(ordered, moving: custom.id, to: custom.id) == ordered,
                         "dropping onto itself does not change order")
            suite.expect(FinderNewFileItem.reordered(ordered, moving: UUID(), to: edited.id) == ordered,
                         "unknown drag source is ignored")
            let restored = FinderNewFileItem.items(FinderNewFileItem.encode(ordered))
            suite.expect(restored.map(\.id) == ordered.map(\.id), "mixed order survives persistence")
            suite.expect(restored[1].filename == "Report" && !restored[1].canDelete,
                         "built-in edits preserve identity")
            suite.expect(FinderNewFileItem.items(FinderNewFileItem.encode([custom])).count == migrated.count,
                         "missing built-in entries restored")
            let strings = FinderNewFileStrings.localized("en-US")
            let snapshot = FinderNewFileSnapshot(enabled: true, language: "en-US",
                entries: restored.filter(\.isEnabled).map { $0.menuItem(strings) })
            let snapshotData = try JSONEncoder().encode(snapshot)
            suite.expect(!String(decoding: snapshotData, as: UTF8.self).contains("filename"),
                         "extension snapshot contains presentation fields only")
            suite.expect(snapshot.entries.first?.id == custom.id, "Finder receives the same mixed order")
            let report = try FinderNewFileCreator.create(edited, in: directory, templateDirectory: nil,
                                                        bundledTemplates: templates)
            let reportContents = try Data(contentsOf: report)
            let originalContents = try Data(contentsOf: templates.appendingPathComponent("Blank.docx"))
            suite.expect(report.lastPathComponent == "Report.docx" && reportContents == originalContents,
                         "renaming a built-in retains its bundled template")
            var disabled = restored[0]
            disabled.enabled = false
            let switched = FinderNewFileItem.items(FinderNewFileItem.encode([disabled] + Array(restored.dropFirst())))
            suite.expect(!switched[0].isEnabled && switched.map(\.id) == restored.map(\.id),
                         "disabling a custom entry preserves its position")
            var emptyBuiltIn = edited
            emptyBuiltIn.useBuiltInContent = false
            emptyBuiltIn.filename = "Empty"
            let empty = try FinderNewFileCreator.create(emptyBuiltIn, in: directory, templateDirectory: nil)
            suite.expect(try Data(contentsOf: empty).isEmpty, "built-in content can be explicitly replaced with empty content")
            var invalid = custom
            invalid.filename = "../outside"
            suite.expect(invalid.normalized == nil, "reject path traversal in custom filename")
            invalid = custom
            invalid.suffix = "/txt"
            suite.expect(invalid.normalized == nil, "reject path separators in custom suffix")
            suite.expect(FinderNewFileItem.items(FinderNewFileItem.encode([custom, custom, invalid])).filter(\.canDelete) == [custom],
                         "custom settings round trip and reject duplicate/invalid entries")
            let customRequest = FinderNewFileRequest(customID: custom.id, directory: directory)
            suite.expect(customRequest.url.flatMap { FinderNewFileRequest.decode($0) } == customRequest,
                         "custom request carries a registered item ID")
            let store = directory.appendingPathComponent("templates")
            let source = directory.appendingPathComponent("source.txt")
            let contents = Data("template contents".utf8)
            try contents.write(to: source)
            custom.template = try FinderNewFileTemplateStore.importFile(source, into: store, container: directory)
            try FileManager.default.removeItem(at: source)
            let copy = try FinderNewFileCreator.create(custom, in: directory, templateDirectory: store)
            suite.expect(copy.lastPathComponent == "main 3.py",
                         "imported template uses configured name and suffix, not source.txt")
            suite.expect(try Data(contentsOf: copy) == contents, "imported template survives source removal")

            var defaultNamed = custom
            defaultNamed.filename = "Untitled"
            defaultNamed.suffix = "log"
            let defaultCopy = try FinderNewFileCreator.create(defaultNamed, in: directory, templateDirectory: store)
            suite.expect(defaultCopy.lastPathComponent == "Untitled.log",
                         "Untitled is a valid explicit filename with imported content")
            var extensionless = custom
            extensionless.filename = "Makefile"
            extensionless.suffix = ""
            let extensionlessCopy = try FinderNewFileCreator.create(extensionless, in: directory, templateDirectory: store)
            suite.expect(extensionlessCopy.lastPathComponent == "Makefile",
                         "template extension is not inherited by extensionless output")
            var builtInWithTemplate = edited
            builtInWithTemplate.filename = "Custom Report"
            builtInWithTemplate.template = custom.template
            let builtInCopy = try FinderNewFileCreator.create(builtInWithTemplate, in: directory,
                                                             templateDirectory: store, bundledTemplates: templates)
            suite.expect(builtInCopy.lastPathComponent == "Custom Report.docx",
                         "built-in entries also use configured names with imported templates")
            suite.expect(try Data(contentsOf: builtInCopy) == contents,
                         "imported content takes precedence over bundled content")
            FinderNewFileTemplateStore.remove(custom.template!, from: store)
            do {
                _ = try FinderNewFileCreator.create(custom, in: directory, templateDirectory: store)
                suite.expect(false, "missing custom template must not silently create an empty file")
            } catch {
                suite.expect(true, "missing custom template rejected")
            }
            let request = FinderNewFileRequest(kind: .excel, directory: directory)
            if let url = request.url {
                suite.expect(FinderNewFileRequest.decode(url) == request, "creation request round trips")
                var oldRoute = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                oldRoute.host = "confirm"
                suite.expect(FinderNewFileRequest.decode(oldRoute.url!) == nil, "old confirmation route rejected")
                oldRoute.host = "queued"
                suite.expect(FinderNewFileRequest.decode(oldRoute.url!) == nil, "old queue route rejected")
                var invalid = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                invalid.queryItems?.append(URLQueryItem(name: "extra", value: "1"))
                suite.expect(FinderNewFileRequest.decode(invalid.url!) == nil, "unexpected URL fields rejected")
            } else {
                suite.expect(false, "creation URL encodes")
            }
            var replay = FinderNewFileReplayGuard()
            let choosing = FinderNewFileRequest(choosingDirectoryFor: custom.id)
            suite.expect(choosing.directory == nil && choosing.url.flatMap { FinderNewFileRequest.decode($0) } == choosing,
                         "a toolbar request can explicitly ask the host to choose a folder")
            let choosingData = try JSONEncoder().encode(choosing)
            var fields = try JSONSerialization.jsonObject(with: choosingData) as! [String: Any]
            fields["directory"] = directory.absoluteString
            let ambiguous = try JSONDecoder().decode(FinderNewFileRequest.self, from: JSONSerialization.data(withJSONObject: fields))
            suite.expect(!ambiguous.isValid(), "a toolbar request cannot both specify and ask for a folder")
            fields.removeValue(forKey: "directory")
            fields.removeValue(forKey: "chooseDirectory")
            let missing = try JSONDecoder().decode(FinderNewFileRequest.self, from: JSONSerialization.data(withJSONObject: fields))
            suite.expect(!missing.isValid(), "a missing destination never implicitly opens a folder picker")
            suite.expect(replay.accept(request), "fresh request accepted")
            suite.expect(!replay.accept(request), "duplicate request rejected")
            suite.expect(!replay.accept(FinderNewFileRequest(kind: .text, directory: directory,
                                                            createdAt: Date(timeIntervalSinceNow: -120))),
                         "expired requests rejected by replay guard")
            suite.expect(!FinderNewFileRequest(kind: .text, directory: directory,
                                                createdAt: Date(timeIntervalSinceNow: -120)).isValid(),
                         "expired request rejected")
            suite.expect(!FinderNewFileRequest.isLocalDirectoryURL(URL(string: "https://example.com")!),
                         "remote URL rejected")
        } catch {
            suite.expect(false, "new file fixture failed: \(error)")
        }
    }

    private static func checkMenuDestination(_ suite: TestSuite) {
        let target = URL(fileURLWithPath: "/sidebar-folder", isDirectory: true)
        let selected = URL(fileURLWithPath: "/different/selected-file.txt", isDirectory: false)
        let entry = FinderNewFileMenuItem(id: UUID(), title: "Text", symbol: "doc")
        var snapshot = FinderNewFileSnapshot(enabled: false, language: "en", entries: [entry])
        var lookups = 0
        func destination(_ kind: FIMenuKind) -> URL? {
            FinderNewFileExtension.destination(for: kind, snapshot: snapshot, target: {
                lookups += 1
                return target
            }, selection: {
                lookups += 1
                return [selected]
            })
        }
        suite.expect(destination(.contextualMenuForItems) == nil && lookups == 0,
                     "a disabled menu never reads Finder's selection or file metadata")
        suite.expect(destination(.toolbarItemMenu) == nil && lookups == 0,
                     "a disabled toolbar skips the destination lookup")
        snapshot = FinderNewFileSnapshot(enabled: true, language: "en", entries: [])
        suite.expect(destination(.contextualMenuForSidebar) == nil && lookups == 0,
                     "a menu with no entries skips destination lookup")
        snapshot = FinderNewFileSnapshot(enabled: true, language: "en", entries: [entry])
        suite.expect(destination(.contextualMenuForSidebar) == target && lookups == 1,
                     "a sidebar click targets its folder even when the window selects another item")
        suite.expect(destination(.contextualMenuForContainer) == target
                     && destination(.contextualMenuForItems) == selected.deletingLastPathComponent(),
                     "window backgrounds and selected files keep their own destinations")
        func toolbar(_ target: URL?) -> URL? {
            FinderNewFileExtension.destination(for: .toolbarItemMenu, snapshot: snapshot, target: { target }, selection: {
                suite.expect(false, "the toolbar must not infer its folder from selected items")
                return [selected]
            })
        }
        let folder = FileManager.default.temporaryDirectory
        suite.expect(toolbar(folder) == folder, "the toolbar can create directly in a known folder")
        suite.expect(toolbar(nil) == nil && toolbar(URL(fileURLWithPath: CommandLine.arguments[0])) == nil,
                     "missing and non-folder toolbar targets require an explicit choice")
    }

    private static func checkMenuImages(_ suite: TestSuite) {
        for name in ["doc.text", "doc.badge.plus"] {
            for dark in [true, false] {
                let tone = "\(name) in \(dark ? "dark" : "light") mode"
                guard let image = FinderNewFileExtension.menuImage(name, dark: dark) else {
                    suite.expect(false, "menu image renders for \(tone)")
                    continue
                }
                suite.expect(!image.isTemplate && image.size.width > 0 && image.size.height > 0,
                             "menu image carries a baked tone and no template flag for \(tone)")
                let roundTripped = image.tiffRepresentation.flatMap { NSImage(data: $0) }
                suite.expect(roundTripped.map { hasInk($0, color: dark ? .white : .black) } == true,
                             "menu image keeps its baked tone through a TIFF transfer for \(tone)")
            }
        }
    }

    private static func hasInk(_ image: NSImage, color: NSColor) -> Bool {
        guard let expected = color.usingColorSpace(.deviceRGB),
              let rep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first
        else { return false }
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let actual = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      actual.alphaComponent > 0.5 else { continue }
                if abs(actual.redComponent - expected.redComponent) < 0.01,
                   abs(actual.greenComponent - expected.greenComponent) < 0.01,
                   abs(actual.blueComponent - expected.blueComponent) < 0.01 {
                    return true
                }
            }
        }
        return false
    }

    private static func checkVolumeWatcherStartup(_ suite: TestSuite) {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        let share = URL(fileURLWithPath: "/Volumes/Share", isDirectory: true)
        let renamed = URL(fileURLWithPath: "/Volumes/Renamed", isDirectory: true)

        func check(_ name: String, before: [URL], after: [URL], workspaceEvent: Notification.Name?,
                   duringRead: Bool) {
            let center = NotificationCenter()
            let event = "self.vorssaint.tests.finder-volumes.\(UUID().uuidString)"
            var mounted = before
            var reads = 0
            var applied: [Set<URL>] = []
            func change() {
                mounted = after
                if let workspaceEvent {
                    center.post(name: workspaceEvent, object: nil)
                } else {
                    suite.expect(notify_post(event) == NOTIFY_STATUS_OK, "post \(name)")
                }
            }
            func waitForDispatch(after count: Int) {
                guard workspaceEvent == nil else { return }
                let deadline = ProcessInfo.processInfo.systemUptime + 2
                while reads == count && ProcessInfo.processInfo.systemUptime < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                }
            }

            var watcher: FinderNewFileVolumeWatcher? = FinderNewFileVolumeWatcher(
                workspace: center, kernelEvents: [event],
                mountedVolumes: {
                    reads += 1
                    let snapshot = mounted
                    if duringRead && reads == 1 { change() }
                    return snapshot
                },
                apply: { urls in
                    if !duringRead && reads == 1 { change() }
                    applied.append(urls)
                })

            // Check the first event before a replay on the same channel could hide a missed update.
            waitForDispatch(after: 1)
            let expected = [Set(before + [root, volumes]), Set(after + [root, volumes])]
            suite.expect(reads == 2 && applied == expected, "\(name) updates the first snapshot in order")
            let beforeReplay = reads
            change()
            waitForDispatch(after: beforeReplay)
            suite.expect(reads == beforeReplay + 1 && applied == expected, "\(name) rereads without reapplying")

            let released = { [weak watcher] in watcher == nil }
            suite.expect(notify_post(event) == NOTIFY_STATUS_OK, "queue a final event for \(name)")
            watcher = nil
            mounted = before
            let finished = reads
            center.post(name: NSWorkspace.didUnmountNotification, object: nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            suite.expect(released() && reads == finished, "\(name) stops receiving events on release")
        }
        check("mount during read", before: [], after: [share],
              workspaceEvent: NSWorkspace.didMountNotification, duringRead: true)
        check("unmount during apply", before: [share], after: [],
              workspaceEvent: NSWorkspace.didUnmountNotification, duringRead: false)
        check("rename during apply", before: [share], after: [renamed],
              workspaceEvent: NSWorkspace.didRenameVolumeNotification, duringRead: false)
        check("kernel mount during read", before: [], after: [share], workspaceEvent: nil, duringRead: true)
        check("kernel mount during apply", before: [], after: [share], workspaceEvent: nil, duringRead: false)

        // Force a synchronous delivery while the other sources are still being registered.
        final class EarlyCenter: NotificationCenter, @unchecked Sendable {
            private(set) var registrations = 0

            override func addObserver(forName name: Notification.Name?, object obj: Any?, queue: OperationQueue?,
                                      using block: @escaping @Sendable (Notification) -> Void) -> NSObjectProtocol {
                let token = super.addObserver(forName: name, object: obj, queue: queue, using: block)
                registrations += 1
                if registrations == 1 { post(name: NSWorkspace.didMountNotification, object: nil) }
                return token
            }
        }
        let center = EarlyCenter()
        var registrationsAtRead: [Int] = []
        let watcher = FinderNewFileVolumeWatcher(workspace: center, kernelEvents: [], mountedVolumes: {
            registrationsAtRead.append(center.registrations)
            return []
        }, apply: { _ in })
        withExtendedLifetime(watcher) {
            suite.expect(registrationsAtRead == [3], "a notification during registration waits for all workspace observers")
        }
    }

    private static func checkVolumeWatcherThreads(_ suite: TestSuite) {
        final class State {
            var watcher: FinderNewFileVolumeWatcher?
            var mounted: [URL] = []
            var applied: [Set<URL>] = []
        }
        let state = State()
        let center = NotificationCenter()
        let event = "self.vorssaint.tests.finder-volumes.\(UUID().uuidString)"
        let share = URL(fileURLWithPath: "/Volumes/Share", isDirectory: true)
        let roots: Set<URL> = [URL(fileURLWithPath: "/", isDirectory: true),
                               URL(fileURLWithPath: "/Volumes", isDirectory: true)]

        func settle(_ count: Int) {
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            while (state.watcher == nil || state.applied.count < count) && ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
        }

        DispatchQueue.global().async { [state] in
            let watcher = FinderNewFileVolumeWatcher(
                workspace: center, kernelEvents: [event],
                mountedVolumes: { [weak state] in
                    suite.expect(Thread.isMainThread, "volume reads run on the main thread")
                    return state?.mounted ?? []
                },
                apply: { [weak state] urls in
                    suite.expect(Thread.isMainThread, "Finder receives directories on the main thread")
                    state?.applied.append(urls)
                })
            DispatchQueue.main.async { state.watcher = watcher }
        }
        settle(1)
        suite.expect(state.applied == [roots], "background startup delivers the initial directories")
        state.mounted = [share]
        DispatchQueue.global().async { center.post(name: NSWorkspace.didMountNotification, object: nil) }
        settle(2)
        suite.expect(state.applied == [roots, roots.union([share])], "a background workspace event adds the share")
        state.mounted = []
        DispatchQueue.global().async { notify_post(event) }
        settle(3)
        suite.expect(state.applied == [roots, roots.union([share]), roots], "a background kernel event removes the share")
    }

    private static func checkVolumeWatcher(_ suite: TestSuite) {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        let share = URL(fileURLWithPath: "/Volumes/SharedDrive", isDirectory: true)
        let renamed = URL(fileURLWithPath: "/Volumes/Team Share", isDirectory: true)
        let disk = URL(fileURLWithPath: "/Volumes/External", isDirectory: true)
        let center = NotificationCenter()
        let kernelEvent = "com.vorssaint.tests.finder-volumes.\(UUID().uuidString)"
        var mounted: [URL] = []
        var reads = 0
        var applied: [Set<URL>] = []
        func settle(_ expected: Int) {
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            while applied.count < expected && ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
        }
        func quiet() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2)) }

        var watcher: FinderNewFileVolumeWatcher? = FinderNewFileVolumeWatcher(
            workspace: center, kernelEvents: [kernelEvent],
            mountedVolumes: { reads += 1; return mounted }, apply: { applied.append($0) })
        suite.expect(reads == 1 && applied == [[root, volumes]],
                     "a quiet startup reads the volume list once and observes the startup disk and /Volumes")

        // A share mounted after Finder started the extension is the reported case.
        mounted = [root, share]
        center.post(name: NSWorkspace.didMountNotification, object: nil)
        settle(2)
        suite.expect(applied.count == 2 && applied.last == [root, volumes, share],
                     "a file share mounted later becomes an observed directory")

        // The same mount is also reported by the kernel; Finder is told once.
        notify_post(kernelEvent)
        quiet()
        suite.expect(applied.count == 2, "a repeated report of the same volumes does not update Finder again")

        // NSWorkspace may stay silent for a network volume. The kernel event alone is enough.
        mounted = [root, share, disk]
        notify_post(kernelEvent)
        settle(3)
        suite.expect(applied.count == 3 && applied.last == [root, volumes, share, disk],
                     "a kernel mount event alone adds the new volume")

        mounted = [root, renamed, disk]
        center.post(name: NSWorkspace.didRenameVolumeNotification, object: nil)
        settle(4)
        suite.expect(applied.count == 4 && applied.last == [root, volumes, renamed, disk],
                     "a renamed volume is observed at its new mount point")

        mounted = [root, disk]
        center.post(name: NSWorkspace.didUnmountNotification, object: nil)
        settle(5)
        suite.expect(applied.count == 5 && applied.last == [root, volumes, disk],
                     "an ejected volume is no longer observed")

        watcher = nil
        mounted = [root]
        center.post(name: NSWorkspace.didUnmountNotification, object: nil)
        notify_post(kernelEvent)
        quiet()
        suite.expect(watcher == nil && applied.count == 5, "a released watcher stops updating Finder")

        suite.expect(FinderNewFileVolumeWatcher.kernelEvents == ["com.apple.system.kernel.mount",
                        "com.apple.system.kernel.unmount", "com.apple.system.kernel.mountupdate"],
                     "the kernel reports mounts, unmounts and mount point renames")

        // The real mount table: the startup disk is visible and the hidden
        // system volumes (always mounted with nobrowse) are skipped.
        let visible = FinderNewFileVolumeWatcher.visibleMountPoints()
        suite.expect(visible.contains(root) && visible.allSatisfy { $0.isFileURL && $0.hasDirectoryPath },
                     "the kernel mount table lists the startup disk as a folder URL")
        suite.expect(!visible.contains { $0.path == "/dev" || $0.path.hasPrefix("/System/Volumes/") },
                     "hidden system volumes are not observed")
    }

    private static func checkQueuedCreation(_ suite: TestSuite) {
        let io = FinderNewFileIO()
        let ticket = io.ticket!
        let directory = FileManager.default.temporaryDirectory
        let admission = Date(timeIntervalSinceNow: -2 * FinderNewFileRequest.maximumAge)
        let first = FinderNewFileRequest(kind: .text, directory: directory, createdAt: admission)
        let second = FinderNewFileRequest(kind: .markdown, directory: directory, createdAt: admission)
        var guardAgainstReplay = FinderNewFileReplayGuard()
        suite.expect(guardAgainstReplay.accept(first, now: admission)
                     && guardAgainstReplay.accept(second, now: admission) && !second.isValid(),
                     "both requests were fresh at admission, and the second is now older than the replay window")

        let releaseFirst = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        io.enqueue { _ = releaseFirst.wait(timeout: .now() + 5) }
        io.enqueueCreation(in: directory, ticket: ticket, isConfigured: { true }) { destination in
            suite.expect(destination == directory && !Thread.isMainThread,
                         "an admitted request keeps its destination after waiting for an earlier write")
            finished.signal()
        }
        io.enqueueCreation(in: directory, ticket: ticket, isConfigured: { false }) { _ in
            suite.expect(false, "an action disabled while queued must not run")
        }
        releaseFirst.signal()
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while !io.isIdle && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        suite.expect(io.isIdle && finished.wait(timeout: .now()) == .success,
                     "the queue completes the accepted action and discards the disabled one")
    }

    // Other suites can install main-loop sources and timers. Exercise the
    // production main loop in a fresh test process so they cannot wake or stop it.
    private static func checkIsolatedMainRunLoop(_ suite: TestSuite) {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--finder-run-loop-test"]
        do {
            try child.run()
            child.waitUntilExit()
            suite.expect(child.terminationStatus == 0, "Finder callbacks wake an isolated default and modal main loop")
        } catch {
            suite.expect(false, "could not start the Finder run-loop test: \(error)")
        }
    }

    /// Run a genuinely sleeping CFRunLoop with an inert source so the test
    /// cannot pass because a polling loop or unrelated timer wakes it.
    static func checkMainRunLoopWakeup(_ suite: TestSuite) {
        guard Thread.isMainThread else {
            suite.expect(false, "Finder run-loop wake-up checks execute on the main thread")
            return
        }

        let mainRunLoop = CFRunLoopGetMain()
        let modes: [(String, CFRunLoopMode)] = [
            ("default", CFRunLoopMode.defaultMode),
            ("modalPanel", CFRunLoopMode(rawValue: RunLoop.Mode.modalPanel.rawValue as CFString))
        ]

        for (name, mode) in modes {
            var context = CFRunLoopSourceContext(
                version: 0,
                info: nil,
                retain: nil,
                release: nil,
                copyDescription: nil,
                equal: nil,
                hash: nil,
                schedule: nil,
                cancel: nil,
                perform: { _ in }
            )
            guard let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context) else {
                suite.expect(false, "create inert source for the \(name) run loop")
                continue
            }

            CFRunLoopAddSource(mainRunLoop, source, mode)
            let delivered = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .userInitiated).async {
                let deadline = ProcessInfo.processInfo.systemUptime + 4
                while !CFRunLoopIsWaiting(CFRunLoopGetMain()) {
                    guard ProcessInfo.processInfo.systemUptime < deadline else { return }
                    Thread.sleep(forTimeInterval: 0.001)
                }
                FinderNewFileIO.onMain {
                    delivered.signal()
                    CFRunLoopStop(CFRunLoopGetMain())
                }
            }

            // This single blocking run has no polling and no timer. It must
            // wake solely because onMain explicitly wakes the main run loop.
            let result = CFRunLoopRunInMode(mode, 5.0, false)
            let callbackDelivered = delivered.wait(timeout: .now()) == .success
            if !callbackDelivered {
                // Drain the queued block after recording the failure so it
                // cannot leak into the next mode or another test.
                CFRunLoopWakeUp(mainRunLoop)
                _ = CFRunLoopRunInMode(mode, 0.25, false)
            }

            CFRunLoopRemoveSource(mainRunLoop, source, mode)
            CFRunLoopSourceInvalidate(source)
            suite.expect(result == .stopped && callbackDelivered,
                         "a Finder callback wakes a sleeping \(name) run loop without unrelated activity")
        }
    }

    private static func checkAtomicPublication(_ suite: TestSuite) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-atomic-file-\(UUID().uuidString)", isDirectory: true)
        let manager = FileManager.default
        let payload = Data(repeating: 0x5a, count: 64 * 1024)
        let competing = Data("other process".utf8)
        let first = directory.appendingPathComponent("Untitled.xlsx")
        func entries() throws -> [String] {
            try manager.contentsOfDirectory(atPath: directory.path).sorted()
        }
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false)
            defer { try? manager.removeItem(at: directory) }

            // Model ENOSPC after some bytes have already been written.
            do {
                _ = try FinderNewFileCreator.create(payload, filename: "Untitled", suffix: "xlsx", in: directory,
                    writeStaged: { bytes, staged in
                        try bytes.prefix(1024).write(to: staged, options: .withoutOverwriting)
                        throw CocoaError(.fileWriteOutOfSpace)
                    })
                suite.expect(false, "partial template write must report failure")
            } catch CocoaError.fileWriteOutOfSpace {
                suite.expect(true, "partial template write propagates the original error")
            }
            suite.expect(try entries().isEmpty, "failed staging leaves neither final nor temporary files")

            // A non-collision publish error must not publish or retry a name.
            var attempts = 0
            do {
                _ = try FinderNewFileCreator.create(payload, filename: "Untitled", suffix: "xlsx", in: directory,
                    publish: { staged, _ in
                        attempts += 1
                        suite.expect(try Data(contentsOf: staged) == payload,
                                     "publication only receives complete staged contents")
                        throw CocoaError(.fileWriteNoPermission)
                    })
                suite.expect(false, "publish failure must be reported")
            } catch CocoaError.fileWriteNoPermission {
                suite.expect(attempts == 1, "non-collision publication failure does not retry")
            }
            suite.expect(try entries().isEmpty, "failed publication cleans staging and leaves no final file")

            let retry = try FinderNewFileCreator.create(payload, filename: "Untitled", suffix: "xlsx", in: directory)
            let retryContents = try Data(contentsOf: retry)
            suite.expect(retry == first && retryContents == payload,
                         "retry after failure uses the original filename with complete contents")
            suite.expect(try entries() == ["Untitled.xlsx"], "successful publication cleans staging")
            try manager.removeItem(at: retry)

            // Another writer wins the final name immediately before publish.
            // Run the real exclusive publisher, not a simulated collision.
            var writes = 0
            attempts = 0
            let numbered = try FinderNewFileCreator.create(payload, filename: "Untitled", suffix: "xlsx", in: directory,
                writeStaged: { bytes, staged in
                    writes += 1
                    try bytes.write(to: staged, options: .withoutOverwriting)
                }, publish: { staged, destination in
                    attempts += 1
                    if attempts == 1 { try competing.write(to: destination, options: .withoutOverwriting) }
                    try FinderNewFileCreator.publishExclusively(staged, to: destination)
                })
            suite.expect(writes == 1 && attempts == 2, "collisions reuse the staged payload")
            suite.expect(numbered.lastPathComponent == "Untitled 2.xlsx", "concurrent name collision gets numbered")
            suite.expect(try Data(contentsOf: first) == competing, "competing file is never overwritten or deleted")
            suite.expect(try Data(contentsOf: numbered) == payload, "numbered publication has complete contents")
            suite.expect(try entries() == ["Untitled 2.xlsx", "Untitled.xlsx"], "collision retry cleans staging")

            attempts = 0
            do {
                _ = try FinderNewFileCreator.create(payload, filename: "Untitled", suffix: "xlsx", in: directory,
                    publish: { _, _ in
                        attempts += 1
                        throw CocoaError(.fileWriteFileExists)
                    })
                suite.expect(false, "exhausted filename candidates must fail")
            } catch CocoaError.fileWriteFileExists {
                suite.expect(attempts == 10_000, "exclusive publication preserves the collision limit")
            }
            suite.expect(try entries() == ["Untitled 2.xlsx", "Untitled.xlsx"], "exhausted names clean staging")
            suite.expect(try Data(contentsOf: first) == competing, "exhaustion preserves pre-existing documents")
        } catch {
            suite.expect(false, "atomic Finder publication fixture failed: \(error)")
        }
    }

    private static func checkIO(_ suite: TestSuite) {
        let io = FinderNewFileIO()
        guard let ticket = io.ticket else {
            suite.expect(false, "Finder I/O accepts work initially")
            return
        }
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let cancelled = DispatchSemaphore(value: 0)
        io.enqueue {
            if !Thread.isMainThread { started.signal() }
            _ = release.wait(timeout: .now() + 5)
            finished.signal()
        }
        let didStart = started.wait(timeout: .now() + 5) == .success
        suite.expect(didStart, "Finder I/O runs outside the main thread")
        io.enqueue {
            if !io.isCurrent(ticket) && finished.wait(timeout: .now()) == .success {
                cancelled.signal()
            }
        }
        io.suspend()
        suite.expect(io.ticket == nil && !io.isCurrent(ticket), "teardown closes I/O admission")
        io.resume()
        suite.expect(io.ticket != nil && !io.isCurrent(ticket), "resuming cannot revive queued work")
        release.signal()
        suite.expect(cancelled.wait(timeout: .now() + 5) == .success,
                     "queued I/O runs serially and sees the invalidated ticket")
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            io.waitUntilIdle()
            drained.signal()
        }
        suite.expect(drained.wait(timeout: .now() + 5) == .success,
                     "teardown can drain the queue on a worker")
        suite.expect(io.isIdle, "drained Finder I/O has no pending work")
    }

    private static func checkClipboardCreation(_ suite: TestSuite) {
        let now = Date()
        let directory = URL(fileURLWithPath: "/tmp", isDirectory: true)
        for format in FinderNewFileClipboardFormat.allCases {
            let direct = FinderNewFileRequest(clipboardFormat: format, directory: directory, createdAt: now)
            suite.expect(direct.isValid(now: now), "direct clipboard request is valid: \(format)")
            if let url = direct.url, let decoded = FinderNewFileRequest.decode(url, now: now) {
                suite.expect(decoded == direct, "clipboard request round-trips: \(format)")
            } else {
                suite.expect(false, "clipboard request URL round-trip failed: \(format)")
            }

            let chooser = FinderNewFileRequest(choosingDirectoryForClipboard: format, createdAt: now)
            suite.expect(chooser.isValid(now: now), "chooser clipboard request is valid: \(format)")
            if let url = chooser.url, let decoded = FinderNewFileRequest.decode(url, now: now) {
                suite.expect(decoded == chooser, "chooser clipboard request round-trips: \(format)")
            } else {
                suite.expect(false, "chooser clipboard request URL round-trip failed: \(format)")
            }
        }

        let multiTargetJSON = """
        {"id":"\(UUID().uuidString)","kind":"txt","clipboardFormat":"txt","directory":"file:///tmp","createdAt":\(now.timeIntervalSinceReferenceDate)}
        """
        if let multiTarget = try? JSONDecoder().decode(FinderNewFileRequest.self, from: Data(multiTargetJSON.utf8)) {
            suite.expect(!multiTarget.isValid(now: now), "multiple targets in request are rejected")
        } else {
            suite.expect(false, "failed to decode multi-target test payload")
        }

        let dirAndChooseJSON = """
        {"id":"\(UUID().uuidString)","clipboardFormat":"md","directory":"file:///tmp","chooseDirectory":true,"createdAt":\(now.timeIntervalSinceReferenceDate)}
        """
        if let dirAndChoose = try? JSONDecoder().decode(FinderNewFileRequest.self, from: Data(dirAndChooseJSON.utf8)) {
            suite.expect(!dirAndChoose.isValid(now: now), "directory + chooseDirectory is rejected")
        } else {
            suite.expect(false, "failed to decode dir+choose test payload")
        }

        var guardState = FinderNewFileReplayGuard()
        let replayReq = FinderNewFileRequest(clipboardFormat: .text, directory: directory, createdAt: now)
        suite.expect(guardState.accept(replayReq, now: now), "replay guard accepts fresh clipboard request")
        suite.expect(!guardState.accept(replayReq, now: now), "replay guard rejects replayed clipboard request")

        if case .failure(let error) = FinderNewFileClipboardFormat.clipboardData(from: nil) {
            suite.expect((error as? CocoaError)?.code == .fileReadNoSuchFile, "nil clipboard rejected")
        } else {
            suite.expect(false, "nil clipboard must fail")
        }
        if case .failure(let error) = FinderNewFileClipboardFormat.clipboardData(from: "") {
            suite.expect((error as? CocoaError)?.code == .fileReadNoSuchFile, "empty clipboard rejected")
        } else {
            suite.expect(false, "empty clipboard must fail")
        }
        if case .success(let data) = FinderNewFileClipboardFormat.clipboardData(from: "hello\n") {
            suite.expect(data == Data("hello\n".utf8), "valid UTF-8 clipboard data accepted")
        } else {
            suite.expect(false, "valid UTF-8 clipboard data must succeed")
        }
        let oversized = String(repeating: "a", count: FinderNewFileItem.maximumTemplateBytes + 1)
        if case .failure(let error) = FinderNewFileClipboardFormat.clipboardData(from: oversized) {
            suite.expect((error as? CocoaError)?.code == .fileReadTooLarge, "oversized clipboard rejected")
        } else {
            suite.expect(false, "oversized clipboard must fail")
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-clipboard-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let txtData = Data("first clip".utf8)
            let mdData = Data("# Heading\n".utf8)
            let first = try FinderNewFileCreator.create(txtData, filename: "Untitled", suffix: FinderNewFileClipboardFormat.text.suffix, in: tempDir)
            let second = try FinderNewFileCreator.create(Data("second clip".utf8), filename: "Untitled", suffix: FinderNewFileClipboardFormat.text.suffix, in: tempDir)
            let md = try FinderNewFileCreator.create(mdData, filename: "Untitled", suffix: FinderNewFileClipboardFormat.markdown.suffix, in: tempDir)
            suite.expect(first.lastPathComponent == "Untitled.txt"
                         && second.lastPathComponent == "Untitled 2.txt"
                         && md.lastPathComponent == "Untitled.md",
                         "clipboard creation writes .txt/.md with collision numbering")
            let firstActual = try Data(contentsOf: first)
            let secondActual = try Data(contentsOf: second)
            let mdActual = try Data(contentsOf: md)
            suite.expect(firstActual == txtData
                         && secondActual == Data("second clip".utf8)
                         && mdActual == mdData,
                         "clipboard creation preserves existing files and writes exact UTF-8 content")
        } catch {
            suite.expect(false, "clipboard file creation threw unexpected error: \(error)")
        }
    }

}
