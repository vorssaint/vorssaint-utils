// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// The rules `ShelfFileResolution` owns: what counts as alive, when a dead
/// path heals through its bookmark, which directories are package content,
/// which dead files may be retired, and what a cancelled resolution returns.
enum ShelfFileResolutionTests {
    /// A flag two threads can share without a data race.
    private final class Flag {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    /// Most editors save by putting a new file at the same path. The tile must
    /// follow the document, and still refuse a different file once the
    /// original has only been moved.
    private static func savedOverFiles(_ suite: TestSuite, in root: URL) {
        typealias Resolution = ShelfFileResolution
        let fm = FileManager.default
        func identifier(_ url: URL) throws -> UInt64? {
            try URL(filePath: url.path).resourceValues(forKeys: [.fileIdentifierKey]).fileIdentifier
        }
        func safeSave(_ text: String, to url: URL) throws {
            let draft = root.appendingPathComponent("draft-\(UUID())")
            try Data(text.utf8).write(to: draft)
            _ = try fm.replaceItemAt(url, withItemAt: draft)
        }
        func atomicSave(_ text: String, to url: URL) throws {
            try Data(text.utf8).write(to: url, options: .atomic)
        }
        // The old version stays beside the document under a backup name.
        func backupSave(_ text: String, to url: URL, suffix: String) throws {
            let backup = URL(filePath: url.path + suffix)
            if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
            try fm.moveItem(at: url, to: backup)
            try Data(text.utf8).write(to: url)
        }
        let saves: [(name: String, save: (String, URL) throws -> Void, legacy: Bool)] = [
            ("ordinary safe save", safeSave, false), ("atomic save", atomicSave, false),
            ("save that keeps a backup", { try backupSave($0, to: $1, suffix: "~") }, false),
            ("save with a .bak backup", { try backupSave($0, to: $1, suffix: ".bak") }, false),
            ("old bookmark's safe save", safeSave, true), ("old bookmark's atomic save", atomicSave, true),
            ("old bookmark's save that keeps a backup", { try backupSave($0, to: $1, suffix: "~") }, true),
            ("old bookmark's .bak save", { try backupSave($0, to: $1, suffix: ".bak") }, true)
        ]
        for (name, save, legacy) in saves {
            do {
                let document = root.appendingPathComponent("\(UUID()).txt")
                try Data("first".utf8).write(to: document)
                let shelved = Resolution.Candidate(id: UUID(), url: document,
                                                   bookmark: legacy ? try document.bookmarkData()
                                                       : Resolution.bookmark(for: document))
                let before = try identifier(document)
                try save("second", document)
                suite.expect(try identifier(document) != before, "the \(name) fixture replaces the file")
                let initial = Resolution.resolve([shelved])
                let proposed = initial.living.isEmpty ? shelved.replacementForConfirmation() : nil
                if initial.living.isEmpty {
                    suite.expect(proposed?.reference?.isFileReferenceURL() == true && proposed?.bookmark != nil
                                 && initial.missingIDs.isEmpty && shelved.openingURL(in: initial) == nil
                                 && Resolution.resolve([shelved], bindMenuFiles: true).living.isEmpty,
                                 "an ambiguous \(name) requires explicit consent before any action can use it")
                }
                let accepted = proposed.map { Resolution.Candidate(id: shelved.id, url: document, bookmark: $0.bookmark) }
                    ?? shelved
                let drag = Resolution.resolve([accepted])
                let menu = Resolution.resolve([accepted], bindMenuFiles: true)
                suite.expect(drag.livingURLs == [document] && menu.livingURLs == [document]
                             && menu.living.first?.reference?.isFileReferenceURL() == true
                             && accepted.openingURL(in: drag)?.isFileReferenceURL() == true
                             && drag.missingIDs.isEmpty,
                             "a document stays usable on the Shelf after an \(name)")

                // The renewed bookmark follows the new save, not only its path.
                let updated = proposed ?? drag.living.first
                let renewed = Resolution.Candidate(id: shelved.id, url: document, bookmark: updated?.bookmark)
                suite.expect(updated?.healed == true
                             && Resolution.resolve([renewed]).living.first?.healed == false,
                             "an \(name) renews the tile once")
                let moved = root.appendingPathComponent("\(UUID()).txt")
                try fm.moveItem(at: document, to: moved)
                suite.expect(Resolution.resolve([renewed]).livingURLs.map(\.standardizedFileURL)
                             == [moved.standardizedFileURL],
                             "a document renamed after an \(name) is still found")
                try Data("another document".utf8).write(to: document)
                let reused = Resolution.resolve([renewed], bindMenuFiles: true)
                suite.expect(reused.living.isEmpty && reused.missingIDs.isEmpty
                             && Resolution.resolve([renewed]).living.isEmpty,
                             "another file at the old path is refused after an \(name)")
            } catch {
                suite.expect(false, "the \(name) fixture failed: \(error)")
            }
        }
        do {
            for kind in ["new file", "atomic replacement", "folder", "link"] {
                let file = root.appendingPathComponent("\(UUID()).txt")
                try Data("original".utf8).write(to: file)
                let candidate = Resolution.Candidate(shelving: file)
                try fm.removeItem(at: file)
                switch kind {
                case "folder": try fm.createDirectory(at: file, withIntermediateDirectories: false)
                case "link":
                    let other = root.appendingPathComponent("\(UUID()).txt")
                    try Data("unrelated".utf8).write(to: other)
                    try fm.createSymbolicLink(at: file, withDestinationURL: other)
                default: try Data("new".utf8).write(to: file, options: kind == "new file" ? [] : .atomic)
                }
                let result = Resolution.resolve([candidate])
                let canConfirm = kind == "new file" || kind == "atomic replacement"
                suite.expect(result.living.isEmpty && result.missingIDs.isEmpty && candidate.openingURL(in: result) == nil
                             && Resolution.resolve([candidate], bindMenuFiles: true).living.isEmpty
                             && (candidate.replacementForConfirmation() != nil) == canConfirm,
                             "after deletion a \(kind) cannot silently replace a shelved document")
            }

            // Setting an older modification date also moves the creation date.
            let dated = root.appendingPathComponent("\(UUID()).txt")
            try Data("dated".utf8).write(to: dated)
            let shelved = Resolution.Candidate(shelving: dated)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: dated.path)
            let result = Resolution.resolve([shelved], bindMenuFiles: true)
            suite.expect(result.livingURLs == [dated] && shelved.openingURL(in: result) != nil,
                         "a file given an older date stays usable on the Shelf")

            for legacy in [false, true] {
                for suffix in [" 2025", ".pdf", ".2025", ".bak.old", "~final", "-same-date"] {
                    let report = root.appendingPathComponent("report-\(UUID())")
                    let renamed = URL(filePath: report.path + suffix)
                    try Data("report".utf8).write(to: report)
                    let date = Date(timeIntervalSince1970: 1_600_000_000)
                    try fm.setAttributes([.creationDate: date], ofItemAtPath: report.path)
                    let tile = Resolution.Candidate(id: UUID(), url: report,
                        bookmark: legacy ? try report.bookmarkData() : Resolution.bookmark(for: report))
                    try fm.moveItem(at: report, to: renamed)
                    try Data("another report".utf8).write(to: report)
                    if suffix == "-same-date" {
                        try fm.setAttributes([.creationDate: date], ofItemAtPath: report.path)
                    }
                    let drag = Resolution.resolve([tile])
                    let menu = Resolution.resolve([tile], bindMenuFiles: true)
                    suite.expect(drag.living.isEmpty && drag.missingIDs.isEmpty && tile.openingURL(in: drag) == nil
                                 && menu.living.isEmpty && menu.missingIDs.isEmpty,
                                 "a rename to \(suffix) refuses the new occupant without retiring the tile (legacy \(legacy))")
                    try fm.removeItem(at: report)
                    suite.expect(Resolution.resolve([tile]).livingURLs.map(\.standardizedFileURL)
                                 == [renamed.standardizedFileURL],
                                 "the tile still follows the original after a rename to \(suffix) (legacy \(legacy))")
                }
            }

            // Like some shared drives, the device volume has no ID and its
            // files have no creation date, so the bookmark has no identity.
            let device = URL(filePath: "/dev/null")
            let shared = Resolution.Candidate(id: UUID(), url: device, bookmark: try device.bookmarkData())
            let menu = Resolution.resolve([shared], bindMenuFiles: true)
            let drag = Resolution.resolve([shared])
            suite.expect(menu.living.first?.reference?.isFileReferenceURL() == true && menu.living.first?.healed == false
                         && drag.livingURLs == [device] && shared.openingURL(in: drag)?.isFileReferenceURL() == true,
                         "a file without a saved identity keeps its menu, drag and double click at the saved path")
        } catch {
            suite.expect(false, "the Shelf identity fixture failed: \(error)")
        }
        let path = root.appendingPathComponent("stored.gif")
        let file = Resolution.File(id: UUID(), url: path, healed: true, bookmark: nil)
        suite.expect(file.title(replacing: "GIF", at: path) == "GIF"
                     && file.title(replacing: "GIF", at: root.appendingPathComponent("old.gif")) == "stored.gif",
                     "a document saved in place keeps its title and a renamed one takes the new name")
    }

    static func run(_ suite: TestSuite) {
        suite.expect(AppLanguage.allCases.allSatisfy { !ShelfReplacementStrings.question($0).isEmpty },
                     "each app language has a confirmation for an unverified replacement")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vorss-shelf-resolution-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let resources = root.appendingPathComponent("Library.app/Contents/Resources", isDirectory: true)
        let inside = resources.appendingPathComponent("photo.jpeg")
        let plain = root.appendingPathComponent("plain.jpeg")
        let doomed = root.appendingPathComponent("doomed.txt")
        do {
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
            try Data("package content".utf8).write(to: inside)
            try Data("ordinary file".utf8).write(to: plain)
            try Data("doomed".utf8).write(to: doomed)
        } catch {
            suite.expect(false, "shelf resolution fixture could not be created: \(error)")
            return
        }

        // MARK: Existing file

        let plainID = UUID()
        let alive = ShelfFileResolution.resolve(
            [.init(id: plainID, url: plain)])
        suite.expect(alive.livingURLs == [plain] && alive.living.first?.healed == false
                && alive.missingIDs.isEmpty && !alive.cancelled,
               "an existing file resolves alive in place and is never retired")

        // MARK: Missing, unreadable and unreadable parents

        suite.expect(ShelfFileResolution.presence(ofPath: plain.path) == .present,
               "an existing file is present")
        suite.expect(ShelfFileResolution.presence(ofPath: root.appendingPathComponent("not-there.txt").path)
                == .absent,
               "a path that is gone is absent")
        // A file whose parent cannot be searched is not a missing file:
        // `fileExists` answers false for it, which used to retire the tile.
        let sealed = root.appendingPathComponent("sealed", isDirectory: true)
        let sealedChild = sealed.appendingPathComponent("inside.txt")
        do {
            try fm.createDirectory(at: sealed, withIntermediateDirectories: true)
            try Data("unreadable".utf8).write(to: sealedChild)
            try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: sealed.path)
        } catch {
            suite.expect(false, "shelf resolution permission fixture could not be created: \(error)")
            return
        }
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sealed.path) }
        suite.expect(ShelfFileResolution.presence(ofPath: sealedChild.path) == .unknown,
               "a file under a parent the process cannot read is unknown, not missing")
        let unreadable = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: sealedChild, bookmark: Data([9, 9]))],
            resolveBookmark: { _ in root.appendingPathComponent("also-not-there.txt").path })
        suite.expect(unreadable.living.isEmpty && unreadable.missingIDs.isEmpty,
               "an unreadable parent keeps the tile instead of retiring it")

        // MARK: Dead bookmark

        let doomedID = UUID()
        try? fm.removeItem(at: doomed)
        let dead = ShelfFileResolution.resolve(
            [.init(id: doomedID, url: doomed, bookmark: Data([1, 2, 3]))],
            resolveBookmark: { _ in doomed.path })
        suite.expect(dead.living.isEmpty && dead.livingURLs.isEmpty
                && dead.missingIDs == [doomedID],
               "a dead path whose bookmark names another dead path is retired")

        // MARK: Healed bookmark

        do {
            let original = root.appendingPathComponent("original.txt")
            let moved = root.appendingPathComponent("renamed.txt")
            try Data("original".utf8).write(to: original)
            let saved = ShelfFileResolution.Candidate(shelving: original)
            try fm.moveItem(at: original, to: moved)
            let healed = ShelfFileResolution.resolve([saved])
            suite.expect(healed.livingURLs.map(\.standardizedFileURL) == [moved.standardizedFileURL]
                         && healed.living.first?.healed == true && healed.missingIDs.isEmpty,
                         "a bookmark that finds the file again resolves it under its new path")
            let renewed = ShelfFileResolution.Candidate(id: saved.id, url: moved, bookmark: healed.living.first?.bookmark)
            suite.expect(renewed.openingURL(in: ShelfFileResolution.resolve([renewed]))?.isFileReferenceURL() == true,
                         "a verified move supplies a usable bookmark for the next double click")
            let legacy = ShelfFileResolution.Candidate(id: UUID(), url: moved, bookmark: try moved.bookmarkData())
            let pathOnly = ShelfFileResolution.Candidate(id: UUID(), url: moved)
            try fm.moveItem(at: moved, to: original)
            try Data("replacement".utf8).write(to: moved)
            for candidate in [renewed, legacy] {
                let menu = ShelfFileResolution.resolve([candidate])
                let drag = ShelfFileResolution.resolve([candidate, pathOnly], wantsPackageContent: true)
                suite.expect(menu.living.isEmpty && menu.missingIDs.isEmpty
                             && drag.living.map(\.id) == [pathOnly.id] && drag.missingIDs.isEmpty,
                             "a reused path cannot supply a replacement to a verified tile or retire it")
            }
            try fm.removeItem(at: moved)
            let retried = ShelfFileResolution.resolve([renewed, legacy])
            suite.expect(retried.living.map(\.id) == [renewed.id, legacy.id]
                         && retried.livingURLs.map(\.standardizedFileURL) == Array(repeating: original.standardizedFileURL, count: 2),
                         "a later gesture can still follow the original after the replacement leaves")
        } catch {
            suite.expect(false, "shelf rename fixture failed: \(error)")
        }

        savedOverFiles(suite, in: root)

        // MARK: Package directory

        let insideResult = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: inside)], wantsPackageContent: true)
        let wholePackage = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: root.appendingPathComponent("Library.app"))],
            wantsPackageContent: true)
        let ordinaryResult = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: plain)], wantsPackageContent: true)
        suite.expect(insideResult.containsPackageContent,
               "a file inside a package is package content")
        suite.expect(!wholePackage.containsPackageContent && !ordinaryResult.containsPackageContent,
               "a whole package and an ordinary file are both safe to move")

        // MARK: Removable volume

        let volumeRoot = "/Volumes/VorssaintMissingVolume-\(UUID().uuidString)"
        let volumePath = volumeRoot + "/photo.jpeg"
        let volumeCandidate = ShelfFileResolution.Candidate(
            id: UUID(), url: URL(fileURLWithPath: volumePath))
        let absentVolume = ShelfFileResolution.resolve(
            [volumeCandidate], presence: { _ in .absent })
        let mountedVolume = ShelfFileResolution.resolve(
            [volumeCandidate], presence: { $0 == volumeRoot ? .present : .absent })
        let unreadableVolume = ShelfFileResolution.resolve(
            [volumeCandidate], presence: { $0 == volumePath ? .absent : .unknown })
        suite.expect(absentVolume.living.isEmpty && absentVolume.missingIDs.isEmpty,
               "a file on an absent volume is kept until its drive comes back")
        suite.expect(mountedVolume.missingIDs == [volumeCandidate.id],
               "the same file is retired once its volume is mounted and the file is gone")
        suite.expect(unreadableVolume.living.isEmpty && unreadableVolume.missingIDs.isEmpty,
               "a volume root that cannot be checked keeps the file instead of retiring it")

        // MARK: Cancellation

        let cancelled = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: plain)], isCancelled: { true })
        suite.expect(cancelled.cancelled && cancelled.living.isEmpty && cancelled.missingIDs.isEmpty,
               "a cancelled resolution returns nothing any action may use")

        // A resolution that is already walking a slow provider still finishes
        // cancelled once the gesture is dropped: the late completion carries no
        // files, so no action can run.
        let entered = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let dropped = Flag()
        var lateResult: ShelfFileResolution.Result?
        let work = ShelfFileResolution.resolve(
            [.init(id: UUID(), url: URL(fileURLWithPath: "/slow/only.txt"))],
            on: DispatchQueue(label: "shelf-resolution-cancellation-test"),
            presence: { _ in
                entered.signal()
                _ = gate.wait(timeout: .now() + 3)
                return .present
            }, isCancelled: { dropped.isSet },
            completion: { result in
                lateResult = result
                finished.signal()
            })
        _ = entered.wait(timeout: .now() + 3)
        dropped.set()
        work.cancel()
        gate.signal()
        _ = finished.wait(timeout: .now() + 3)
        suite.expect(lateResult?.cancelled == true && lateResult?.livingURLs.isEmpty == true,
               "a resolution finishing after cancellation delivers no files to act on")

        // MARK: A normal batch still completes

        var normal: [ShelfFileResolution.Candidate] = []
        for index in 0..<50 {
            let url = root.appendingPathComponent("normal-\(index).txt")
            try? Data("normal".utf8).write(to: url)
            normal.append(.init(id: UUID(), url: url))
        }
        let normalFinished = DispatchSemaphore(value: 0)
        var normalURLs: [URL] = []
        ShelfFileResolution.resolve(normal, on: DispatchQueue(label: "shelf-resolution-normal-test")) {
            normalURLs = $0.livingURLs
            normalFinished.signal()
        }
        _ = normalFinished.wait(timeout: .now() + 3)
        suite.expect(normalURLs == normal.map(\.url),
               "a normal batch of 50 files resolves every action target")

        // MARK: Menu latency — 20 local files

        var local: [ShelfFileResolution.Candidate] = []
        for index in 0..<20 {
            let url = root.appendingPathComponent("menu-\(index).txt")
            try? Data("local".utf8).write(to: url)
            local.append(.init(id: UUID(), url: url))
        }
        let menuFinished = DispatchSemaphore(value: 0)
        var menuURLs: [URL] = []
        let menuStarted = Date()
        ShelfFileResolution.resolve(local, on: DispatchQueue(label: "shelf-resolution-menu-latency")) {
            menuURLs = $0.livingURLs
            menuFinished.signal()
        }
        _ = menuFinished.wait(timeout: .now() + 3)
        let menuLatency = Date().timeIntervalSince(menuStarted)
        print(String(format: "shelf context menu: 20 local files resolved in %.2f ms before the menu is built",
                     menuLatency * 1000))
        suite.expect(menuURLs.count == 20,
               "a local 20-file menu resolves every action target")

        // MARK: Performance — 50 files on a simulated slow provider

        let count = 50
        let candidates = (0..<count).map {
            ShelfFileResolution.Candidate(id: UUID(),
                                          url: URL(fileURLWithPath: "/slow-volume/file-\($0).txt"))
        }
        let providerOnMain = Flag()
        let parked = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let perfFinished = DispatchSemaphore(value: 0)
        var perfResult: ShelfFileResolution.Result?
        let started = Date()
        ShelfFileResolution.resolve(
            candidates,
            on: DispatchQueue(label: "shelf-resolution-performance-test"),
            presence: { _ in
                if Thread.isMainThread { providerOnMain.set() }
                parked.signal()
                // The first call parks until the main thread has answered, so
                // a walk that ran on main would deadlock here and fail below.
                _ = release.wait(timeout: .now() + 5)
                usleep(2_000)
                return .present
            },
            completion: { result in
                perfResult = result
                perfFinished.signal()
            })
        // Main must keep answering while the provider is busy, which is what a
        // button click during a network-volume check would feel like.
        _ = parked.wait(timeout: .now() + 3)
        var mainAnswered = false
        let pinged = Date()
        DispatchQueue.main.async { mainAnswered = true }
        let deadline = Date().addingTimeInterval(1)
        while !mainAnswered && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        let mainLatency = Date().timeIntervalSince(pinged)
        for _ in 0..<count { release.signal() }
        let drained = perfFinished.wait(timeout: .now() + 5)
        let elapsed = Date().timeIntervalSince(started)
        print(String(format: "shelf resolution: %d files on a 2 ms provider took %.1f ms "
                     + "(%.2f ms each); main queue answered in %.2f ms",
                     count, elapsed * 1000, elapsed * 1000 / Double(count), mainLatency * 1000))
        suite.expect(!providerOnMain.isSet,
               "a slow provider never runs on the main thread")
        suite.expect(mainAnswered,
               "the main thread answers while a slow provider is parked")
        suite.expect(drained == .success && perfResult?.living.count == count,
               "50 files resolve once the slow provider answers")

        // MARK: Menu applications — Launch Services, names and icons off main

        // Resolving the files is only the first half of a right click: the
        // Open With rows then ask Launch Services about every file, check each
        // application path, read its display name and load its file icon.
        // Those reads must not park the main thread either, so a slow provider
        // covers all of them.
        let alpha = URL(fileURLWithPath: "/Applications/Alpha.app")
        let beta = URL(fileURLWithPath: "/Applications/Beta.app")
        let stale = URL(fileURLWithPath: "/Applications/Stale.app")
        let applicationsOnMain = Flag()
        let pathsOnMain = Flag()
        let namesOnMain = Flag()
        let iconsOnMain = Flag()
        let iconParked = DispatchSemaphore(value: 0)
        let iconGate = DispatchSemaphore(value: 0)
        let applicationsFinished = DispatchSemaphore(value: 0)
        var menuApplications: [ShelfMenuApplication] = []
        ShelfMenuSupport.prepare(
            for: [plain, inside],
            on: DispatchQueue(label: "shelf-menu-applications-test"),
            applicationsFor: { url in
                if Thread.isMainThread { applicationsOnMain.set() }
                usleep(2_000)
                // Only Beta is offered for both files; Alpha is offered for
                // one, Stale is a leftover Launch Services registration.
                return url == plain ? [alpha, beta, stale] : [beta, stale]
            },
            fileExists: { path in
                if Thread.isMainThread { pathsOnMain.set() }
                return path != stale.path
            },
            displayName: { path in
                if Thread.isMainThread { namesOnMain.set() }
                return (path as NSString).lastPathComponent
            },
            icon: { _ in
                if Thread.isMainThread { iconsOnMain.set() }
                // Hold the icon lookup so the main-thread check below runs
                // while the submenu's last read is still in flight.
                iconParked.signal()
                _ = iconGate.wait(timeout: .now() + 3)
                return NSImage(size: NSSize(width: 64, height: 64))
            },
            completion: { applications in
                menuApplications = applications
                applicationsFinished.signal()
            })
        let iconPhaseStarted = iconParked.wait(timeout: .now() + 3) == .success
        var mainAnsweredDuringApplications = false
        DispatchQueue.main.async { mainAnsweredDuringApplications = true }
        let applicationsDeadline = Date().addingTimeInterval(1)
        while !mainAnsweredDuringApplications && Date() < applicationsDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        iconGate.signal()
        let applicationsDrained = applicationsFinished.wait(timeout: .now() + 3)
        suite.expect(iconPhaseStarted && mainAnsweredDuringApplications,
               "the main thread answers while the menu's icon lookup is parked")
        suite.expect(!applicationsOnMain.isSet && !pathsOnMain.isSet && !namesOnMain.isSet
                && !iconsOnMain.isSet,
               "Launch Services, the path checks, the display names and the file icons all stay off the main thread")
        suite.expect(applicationsDrained == .success
                && menuApplications.map(\.url) == [beta]
                && menuApplications.map(\.name) == ["Beta.app"],
               "the submenu keeps applications offered for every file and still on disk, named once")
        suite.expect(menuApplications.first?.icon?.size == ShelfMenuSupport.menuIconSize,
               "each application row carries its own icon, already sized for the menu")

        var iconLookups = 0
        let manyApplications = ShelfMenuSupport.commonApplications(
            for: [plain],
            applicationsFor: { _ in
                (0..<50).map { URL(fileURLWithPath: "/Applications/App\($0).app") }
            },
            fileExists: { _ in true },
            displayName: { ($0 as NSString).lastPathComponent },
            icon: { _ in
                iconLookups += 1
                return NSImage(size: NSSize(width: 64, height: 64))
            })
        suite.expect(manyApplications.count == 40 && iconLookups == 40,
               "only the rows the submenu shows pay for an icon")

        var lookedUpForEmptyMenu = false
        let emptyMenu = ShelfMenuSupport.commonApplications(for: [], applicationsFor: { _ in
            lookedUpForEmptyMenu = true
            return [alpha]
        })
        suite.expect(emptyMenu.isEmpty && !lookedUpForEmptyMenu,
               "a menu with no files asks Launch Services nothing")
    }
}
