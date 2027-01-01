// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreGraphics

enum FinderFolderDropTests {
    static func run(_ suite: TestSuite) {
        suite.expect(FinderFolderDropSupport.operation(mask: .move, copyRequested: false).isEmpty, "move-only sources cannot delete files before an asynchronous transfer succeeds")
        suite.expect(FinderFolderDropSupport.operation(mask: [.generic, .copy], copyRequested: false) == .generic, "destination-owned transfers use generic drag semantics")
        suite.expect(FinderFolderDropSupport.operation(mask: [.generic, .copy], copyRequested: true) == .copy, "Option copies when the source permits copying")
        suite.expect(FinderFolderDropSupport.operation(mask: .generic, copyRequested: true).isEmpty, "copy modifiers cannot bypass the source operation mask")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let source = root.appendingPathComponent("Source")
            try fm.createDirectory(at: source, withIntermediateDirectories: true)
            let nested = source.appendingPathComponent("Nested")
            try fm.createDirectory(at: nested, withIntermediateDirectories: true)
            let other = root.appendingPathComponent("Source sibling")
            try fm.createDirectory(at: other, withIntermediateDirectories: true)
            let link = root.appendingPathComponent("Link")
            try fm.createSymbolicLink(at: link, withDestinationURL: nested)
            suite.expect(!FinderFolderDropSupport.canNavigate(source, sources: [source]), "the dragged folder cannot be opened as its own destination")
            suite.expect(!FinderFolderDropSupport.canNavigate(nested, sources: [source]), "descendants of the dragged folder cannot become navigation roots")
            suite.expect(FinderFolderDropSupport.canNavigate(root, sources: [source]), "the existing parent can still be browsed to reach another child")
            suite.expect(!FinderFolderDropSupport.canNavigate(root, sources: []), "navigation requires an active file drag")
            suite.expect(!FinderFolderDropSupport.canNavigate(root, sources: [URL(string: "https://example.com/file")!]), "nonfile drags cannot start folder navigation")
            suite.expect(!FinderFolderDropSupport.accepts(source, sources: [source]), "a folder cannot move into itself")
            suite.expect(!FinderFolderDropSupport.accepts(nested, sources: [source]), "a folder cannot move into its descendant")
            suite.expect(!FinderFolderDropSupport.accepts(link, sources: [source]), "symlink destinations cannot bypass the descendant guard")
            suite.expect(!FinderFolderDropSupport.accepts(root, sources: [source]), "moving to the existing parent is a no-op")
            suite.expect(FinderFolderDropSupport.accepts(other, sources: [source]), "a common name prefix is not an ancestor")
            suite.expect(!FinderFolderDropSupport.accepts(other, sources: []), "an empty drag cannot be dropped")
            let package = root.appendingPathComponent("Hidden.app")
            try fm.createDirectory(at: package, withIntermediateDirectories: true)
            try Data().write(to: root.appendingPathComponent("File.txt"))
            let folders = try FinderFolderDropSupport.folders(in: root, excluding: [source])
            suite.expect(folders.map { $0.resolvingSymlinksInPath().path } == [other.resolvingSymlinksInPath().path], "only real visible folders outside the dragged tree are offered")

            var path = [other]
            for index in 1...100 {
                let child = path.last!.appendingPathComponent("d\(index)")
                try fm.createDirectory(at: child, withIntermediateDirectories: false)
                let immediate = try FinderFolderDropSupport.folders(in: path.last!, excluding: [source])
                suite.expect(immediate.map { $0.resolvingSymlinksInPath().path } == [child.resolvingSymlinksInPath().path], "depth \(index) loads only its immediate child")
                path.append(child)
                let visible = FinderFolderDropSupport.visibleRange(count: path.count, screenWidth: 800)
                suite.expect(visible.count <= 3 && visible.upperBound == path.count, "deep navigation retains the newest columns within the display")
            }
            while path.count > 1 {
                path.removeSubrange(FinderFolderDropSupport.parentCount(of: path.count - 1)...)
            }
            suite.expect(path == [other], "backtracking from level 100 returns to the original folder")
            for index in 1...100 {
                try fm.createDirectory(at: other.appendingPathComponent("Sibling \(index)"), withIntermediateDirectories: false)
            }
            let siblings = try FinderFolderDropSupport.folders(in: other, excluding: [source])
            suite.expect(siblings.count == 101,
                         "large folders retain all siblings instead of truncating navigation")
            for screen in [CGRect(x: 0, y: 0, width: 800, height: 600), CGRect(x: -1000, y: -400, width: 1000, height: 700), CGRect(x: 0, y: 0, width: 180, height: 200)] {
                for anchor in [CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.maxX, y: screen.maxY)] {
                    let frames = FinderFolderDropSupport.frames(count: 101, anchor: anchor, screen: screen)
                    suite.expect(frames.allSatisfy { screen.contains($0) }, "deep cascade stays inside each display including negative origins")
                }
            }
            let compact = FinderFolderDropSupport.frames(count: 1, anchor: CGPoint(x: 100, y: 200), screen: CGRect(x: 0, y: 0, width: 800, height: 600), rowCounts: [1])
            suite.expect(compact.first?.height == 66, "one-child folders use a compact menu")
            let tall = FinderFolderDropSupport.frames(count: 1, anchor: .zero, screen: CGRect(x: 0, y: 0, width: 800, height: 600), rowCounts: [100])
            suite.expect(tall.first?.height == 360, "100 siblings use a bounded scrolling menu")
            let edgeScreen = CGRect(x: 0, y: 0, width: 800, height: 600)
            let rootAnchor = CGPoint(x: 780, y: 550)
            let lowerRowPointer = CGPoint(x: 680, y: 230)
            let cascade = FinderFolderDropSupport.frames(count: 2, anchor: rootAnchor,
                screen: edgeScreen, rowCounts: [100, 1], anchorYs: [rootAnchor.y, lowerRowPointer.y])
            suite.expect(cascade.last?.contains(lowerRowPointer) == true,
                         "a compact child at the right screen edge retains the pointer from a low parent row")
            let deepCascade = FinderFolderDropSupport.frames(count: 101, anchor: rootAnchor,
                screen: edgeScreen, rowCounts: Array(repeating: 1, count: 101),
                anchorYs: Array(repeating: rootAnchor.y, count: 100) + [lowerRowPointer.y])
            suite.expect(deepCascade.last?.contains(lowerRowPointer) == true,
                         "the newest child retains its own vertical anchor after 100 nested folders")
            suite.expect(deepCascade.allSatisfy { edgeScreen.contains($0) },
                         "per-column vertical anchors keep deep menus inside the display")
            let ancestor = root.appendingPathComponent("A")
            let parent = ancestor.appendingPathComponent("B")
            let destination = parent.appendingPathComponent("C")
            let file = parent.appendingPathComponent("file.txt")
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            try Data().write(to: file)
            let ancestorFolders = try FinderFolderDropSupport.folders(in: ancestor, excluding: [file])
            suite.expect(ancestorFolders.map { $0.resolvingSymlinksInPath().path } == [parent.path],
                         "the dragged file's parent remains visible for navigation from an ancestor")
            suite.expect(!FinderFolderDropSupport.accepts(parent, sources: [file]),
                         "a navigable source parent still rejects a no-op drop")
            let parentFolders = try FinderFolderDropSupport.folders(in: parent, excluding: [file])
            suite.expect(parentFolders.map { $0.resolvingSymlinksInPath().path } == [destination.path],
                         "navigation through the source parent reaches its child destination")
            suite.expect(FinderFolderDropSupport.accepts(destination, sources: [file]),
                         "a child of the source parent accepts the dragged file")
            try fm.removeItem(at: other)
            do {
                _ = try FinderFolderDropSupport.folders(in: other, excluding: [source])
                suite.expect(false, "vanished directories fail instead of displaying stale children")
            } catch { suite.expect(true, "vanished directories fail instead of displaying stale children") }
        } catch { suite.expect(false, "folder-drop fixture failed: \(error)") }
    }
}
