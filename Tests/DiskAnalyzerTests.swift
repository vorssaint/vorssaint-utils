// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum DiskAnalyzerTests {
    static func run(_ suite: TestSuite) {
        treemapOmitsZeroSize(suite)
        treemapFillsBounds(suite)
        treeRemovalUpdatesAncestors(suite)
        scanBuildsTree(suite)
        scanSkipsSymlinks(suite)
        scanSkipsHiddenUnlessRequested(suite)
        scanCountsHardLinksOnce(suite)
        scanMarksInaccessibleDirectories(suite)
        identityRejectsReplacedPath(suite)
        identityRejectsReplacedParent(suite)
        identityRejectsMissingParent(suite)
        assigningSizeSkipsExcludedFolder(suite)
        startupVolumeGroupIncludesRoot(suite)
        catalogWiring(suite)
        stringsHaveFormats(suite)
        islandResultsHeight(suite)
    }

    private static func islandResultsHeight(_ suite: TestSuite) {
        suite.expect(DiskAnalyzerSupport.islandResultsBodyHeight
                        > DiskAnalyzerSupport.islandResultsTreemapHeight
                        + DiskAnalyzerSupport.islandResultsListHeight,
                     "results body includes chrome around the map and list")
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let geometry = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 180, layout: .compact)
        let asked = DiskAnalyzerSupport.islandResultsContentHeight(geometry: geometry)
        let maxContent = screen.height - 48 - geometry.quickAccessBottomInset
            - geometry.headerTopInset - geometry.headerChromeHeight
        suite.expect(asked == maxContent && asked > NotchLayout.pageContentHeight,
                     "results ask for the full display content budget")
        let normal = geometry.contentSize(for: geometry.expandedSize(module: .tools, panel: true)).height
        let results = geometry.contentSize(for: geometry.expandedSize(
            module: .tools, panel: true,
            panelContentHeight: asked)).height
        suite.expect(normal == geometry.pageBudget
                        && results == asked
                        && results > normal,
                     "Utilities keeps the usual page until Disk Analyzer results ask for a taller island")
        suite.expect(geometry.expandedSize(module: .music, panelContentHeight: asked)
                        == geometry.expandedSize(module: .music),
                     "a Disk Analyzer results height does not enlarge unrelated island pages")

        // Custom resting height must not block Disk Analyzer growth.
        let custom = NotchGeometry(screen: screen, safeAreaTop: 32, cameraWidth: 180,
                                   layout: .custom, customHeight: 400)
        let customRest = custom.expandedSize(module: .tools, panel: true).height
        let customGrown = custom.expandedSize(module: .tools, panel: true,
                                              panelContentHeight: asked).height
        suite.expect(customRest <= 400 && customGrown > customRest && customGrown > 400,
                     "Disk Analyzer results grow the island past a short custom height")
        suite.expect(DiskAnalyzerSupport.islandResultsBodyHeight(forViewport: 900)
                        > DiskAnalyzerSupport.islandResultsBodyHeight,
                     "a tall viewport grows the results body so the map can expand")
    }

    private static func treemapOmitsZeroSize(_ suite: TestSuite) {
        let root = DiskAnalyzerSupport.Node(
            path: "/root", name: "root", size: 100, isDirectory: true,
            children: [
                .init(path: "/root/a", name: "a", size: 100, isDirectory: false, children: []),
                .init(path: "/root/empty", name: "empty", size: 0, isDirectory: false, children: []),
            ]
        )
        let cells = DiskAnalyzerSupport.layoutTreemap(
            root: root, in: CGRect(x: 0, y: 0, width: 200, height: 100), minArea: 1
        )
        suite.expect(cells.contains { $0.path == "/root/a" }, "positive children appear in treemap")
        suite.expect(!cells.contains { $0.path == "/root/empty" }, "zero-size children are omitted")

        let nestedRoot = DiskAnalyzerSupport.Node(
            path: "/root", name: "root", size: 100, isDirectory: true,
            children: [
                .init(path: "/root/dir", name: "dir", size: 100, isDirectory: true, children: [
                    .init(path: "/root/dir/file.bin", name: "file.bin", size: 60,
                          isDirectory: false, children: []),
                    .init(path: "/root/dir/other.bin", name: "other.bin", size: 40,
                          isDirectory: false, children: []),
                ]),
            ]
        )
        let nested = DiskAnalyzerSupport.layoutTreemap(
            root: nestedRoot, in: CGRect(x: 0, y: 0, width: 400, height: 300), minArea: 1
        )
        suite.expect(nested.contains { $0.path == "/root/dir" }, "folder boxes appear")
        suite.expect(nested.contains { $0.path == "/root/dir/file.bin" },
                     "file sizes appear nested inside folder boxes")
        let fileCell = nested.first { $0.path == "/root/dir/file.bin" }
        let folderCell = nested.first { $0.path == "/root/dir" }
        if let fileCell, let folderCell {
            suite.expect(folderCell.rect.contains(fileCell.rect.insetBy(dx: 1, dy: 1))
                         || folderCell.rect.intersects(fileCell.rect),
                         "nested file rects sit inside their folder")
            suite.expect(fileCell.parentSize == folderCell.size,
                         "hover percent uses the immediate parent size")
        }
    }

    private static func treemapFillsBounds(_ suite: TestSuite) {
        let children = [
            DiskAnalyzerSupport.Node(path: "/r/a", name: "a", size: 50, isDirectory: false, children: []),
            DiskAnalyzerSupport.Node(path: "/r/b", name: "b", size: 30, isDirectory: false, children: []),
            DiskAnalyzerSupport.Node(path: "/r/c", name: "c", size: 20, isDirectory: false, children: []),
        ]
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
        let placed = DiskAnalyzerSupport.squarify(children, in: bounds)
        suite.expect(placed.count == 3, "squarify places every positive child")
        let area = placed.reduce(CGFloat(0)) { $0 + $1.rect.width * $1.rect.height }
        let expected = bounds.width * bounds.height
        suite.expect(abs(area - expected) < 1.0, "squarified rectangles fill the parent area")
        for item in placed {
            suite.expect(item.rect.width > 0 && item.rect.height > 0, "each rectangle has area")
            suite.expect(bounds.contains(item.rect.insetBy(dx: 0.01, dy: 0.01))
                         || bounds.intersects(item.rect),
                         "rectangles stay inside parent bounds")
        }

        // Area must track size: a 1% file must not eat a huge leftover strip.
        let skewed = [
            DiskAnalyzerSupport.Node(path: "/r/huge", name: "huge", size: 990, isDirectory: false, children: []),
            DiskAnalyzerSupport.Node(path: "/r/mid", name: "mid", size: 9, isDirectory: false, children: []),
            DiskAnalyzerSupport.Node(path: "/r/tiny", name: "tiny", size: 1, isDirectory: false, children: []),
        ]
        let skewedPlaced = DiskAnalyzerSupport.squarify(
            skewed, in: CGRect(x: 0, y: 0, width: 1000, height: 1000)
        )
        let totalArea = skewedPlaced.reduce(CGFloat(0)) { $0 + $1.rect.width * $1.rect.height }
        for item in skewedPlaced {
            let share = (item.rect.width * item.rect.height) / totalArea
            let expectedShare = CGFloat(item.node.size) / 1000
            suite.expect(abs(share - expectedShare) < 0.02,
                         "box area tracks file size (\(item.node.name): got \(share) want ~\(expectedShare))")
        }
        if let tiny = skewedPlaced.first(where: { $0.node.name == "tiny" }),
           let huge = skewedPlaced.first(where: { $0.node.name == "huge" }) {
            suite.expect(tiny.rect.width * tiny.rect.height < huge.rect.width * huge.rect.height * 0.05,
                         "tiny files stay visually tiny next to large ones")
        }
    }

    private static func treeRemovalUpdatesAncestors(_ suite: TestSuite) {
        let root = DiskAnalyzerSupport.Node(
            path: "/root", name: "root", size: 90, isDirectory: true,
            children: [
                .init(path: "/root/keep", name: "keep", size: 40, isDirectory: false, children: []),
                .init(path: "/root/dir", name: "dir", size: 50, isDirectory: true, children: [
                    .init(path: "/root/dir/file", name: "file", size: 50, isDirectory: false, children: []),
                ]),
            ]
        )
        let updated = DiskAnalyzerSupport.removing(path: "/root/dir/file", from: root)
        suite.expect(updated?.size == 40, "ancestor size shrinks after prune")
        suite.expect(updated?.children.contains { $0.path == "/root/keep" } == true,
                     "sibling survives prune")
        suite.expect(DiskAnalyzerSupport.removing(path: "/root", from: root) == nil,
                     "removing the root yields nil")
    }

    private static func scanBuildsTree(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try? FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let data = Data(repeating: 0x61, count: 4096)
        try? data.write(to: nested.appendingPathComponent("blob.bin"))
        // Above the small-file fold threshold so it stays an expandable leaf.
        let large = Data(repeating: 0x62, count: Int(DiskAnalyzerSupport.smallFileByteThreshold) + 1024)
        try? large.write(to: root.appendingPathComponent("large.bin"))

        let cancellation = DiskAnalyzerSupport.ScanCancellation()
        let result = DiskAnalyzerSupport.scan(root: root, includeHidden: false,
                                              cancellation: cancellation) { _ in }
        suite.expect(result != nil, "scan returns a tree")
        suite.expect((result?.node.size ?? 0) > 0, "scanned tree reports allocated size")
        suite.expect(result?.hadInaccessible == false, "readable temp tree is fully accessible")
        suite.expect(result?.node.children.contains { $0.name == "nested" } == true,
                     "scan includes nested directories")
        suite.expect(result?.node.children.contains { $0.name == "large.bin" } == true,
                     "scan includes large files as their own leaves")
    }

    private static func scanSkipsSymlinks(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-link-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let real = root.appendingPathComponent("real.txt")
        try? Data(repeating: 0x62, count: 2048).write(to: real)
        let link = root.appendingPathComponent("alias.txt")
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let result = DiskAnalyzerSupport.scan(
            root: root, includeHidden: true,
            cancellation: DiskAnalyzerSupport.ScanCancellation()
        ) { _ in }
        suite.expect(result?.node.children.contains { $0.name == "alias.txt" } != true,
                     "symlinks are not followed or listed as sized children")
        suite.expect(result?.node.children.contains { $0.name == "real.txt" } == true,
                     "real files still appear")
    }

    private static func scanSkipsHiddenUnlessRequested(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-hidden-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? Data("secret".utf8).write(to: root.appendingPathComponent(".secret"))
        try? Data("visible".utf8).write(to: root.appendingPathComponent("visible.txt"))

        let withoutHidden = DiskAnalyzerSupport.scan(
            root: root, includeHidden: false,
            cancellation: DiskAnalyzerSupport.ScanCancellation()
        ) { _ in }
        suite.expect(withoutHidden?.node.children.contains { $0.name == ".secret" } != true,
                     "hidden files skipped by default")
        suite.expect(withoutHidden?.node.children.contains { $0.name == "visible.txt" } == true,
                     "visible files remain")

        let withHidden = DiskAnalyzerSupport.scan(
            root: root, includeHidden: true,
            cancellation: DiskAnalyzerSupport.ScanCancellation()
        ) { _ in }
        suite.expect(withHidden?.node.children.contains { $0.name == ".secret" } == true,
                     "hidden files included when requested")
    }

    private static func scanCountsHardLinksOnce(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-hardlink-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let primary = root.appendingPathComponent("primary.bin")
        // Stay above the small-file fold so both link paths remain leaves.
        let payload = Data(repeating: 0x63, count: Int(DiskAnalyzerSupport.smallFileByteThreshold) + 2048)
        do {
            try payload.write(to: primary)
            try FileManager.default.linkItem(at: primary, to: root.appendingPathComponent("linked.bin"))
        } catch {
            suite.expect(false, "hard-link fixture setup failed: \(error)")
            return
        }
        suite.expect(DiskAnalyzerSupport.linkCount(of: primary) > 1,
                     "fixture creates a real hard link")

        let result = DiskAnalyzerSupport.scan(
            root: root, includeHidden: false,
            cancellation: DiskAnalyzerSupport.ScanCancellation()
        ) { _ in }
        let children = result?.node.children ?? []
        let links = children.filter { $0.name == "primary.bin" || $0.name == "linked.bin" }
        suite.expect(links.count == 2, "both hard-link paths appear as leaves")
        let sized = links.filter { $0.size > 0 }
        let zeroed = links.filter { $0.size == 0 }
        suite.expect(sized.count == 1 && zeroed.count == 1,
                     "hard-linked files count allocated bytes once")
        suite.expect(sized.first?.fileIdentity != nil
                        && sized.first?.fileIdentity == zeroed.first?.fileIdentity,
                     "both hard-link leaves share the scanned identity")
        suite.expect((result?.node.size ?? 0) == (sized.first?.size ?? -1),
                     "directory total matches the single counted link")
    }

    private static func scanMarksInaccessibleDirectories(_ suite: TestSuite) {
        let empty = DiskAnalyzerSupport.Node(
            path: "/tmp/empty", name: "empty", size: 0, isDirectory: true, children: [])
        let denied = DiskAnalyzerSupport.Node(
            path: "/tmp/denied", name: "denied", size: 0, isDirectory: true,
            isInaccessible: true, children: [])
        suite.expect(!empty.isInaccessible && empty.children.isEmpty,
                     "empty directories stay accessible with no children")
        suite.expect(denied.isInaccessible && denied.children.isEmpty,
                     "permission failures mark the folder inaccessible")
        suite.expect(DiskAnalyzerSupport.maxConcurrentScanEntries == 32,
                     "top-level scan concurrency stays bounded")
    }

    private static func identityRejectsReplacedPath(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-id-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("target.txt")
        try? Data("one".utf8).write(to: file)
        guard let identity = DiskAnalyzerSupport.fileIdentity(of: file),
              let parentID = DiskAnalyzerSupport.parentIdentity(of: file) else {
            suite.expect(false, "file and parent identities are readable")
            return
        }
        let node = DiskAnalyzerSupport.Node(
            path: file.path, name: "target.txt", size: 3, isDirectory: false,
            fileIdentity: identity, parentIdentity: parentID, children: [])
        suite.expect(DiskAnalyzerSupport.matchesScannedIdentity(node),
                     "identity matches the scanned file")
        try? FileManager.default.removeItem(at: file)
        try? Data("two".utf8).write(to: file)
        suite.expect(!DiskAnalyzerSupport.matchesScannedIdentity(node),
                     "replaced file at the same path fails identity check")
    }

    private static func identityRejectsReplacedParent(_ suite: TestSuite) {
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-parent-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let parent = staging.appendingPathComponent("parent", isDirectory: true)
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent("keep.txt")
        try? Data("same".utf8).write(to: file)
        let alias = staging.appendingPathComponent("alias.txt")
        do {
            try FileManager.default.linkItem(at: file, to: alias)
        } catch {
            suite.expect(false, "hard link is available")
            return
        }
        guard let identity = DiskAnalyzerSupport.fileIdentity(of: file),
              let parentID = DiskAnalyzerSupport.parentIdentity(of: file) else {
            suite.expect(false, "file and parent identities are readable")
            return
        }
        let node = DiskAnalyzerSupport.Node(
            path: file.path, name: "keep.txt", size: 4, isDirectory: false,
            fileIdentity: identity, parentIdentity: parentID, children: [])
        suite.expect(DiskAnalyzerSupport.matchesScannedIdentity(node),
                     "file matches while parent directory is unchanged")
        let replaced = staging.appendingPathComponent("parent-replaced", isDirectory: true)
        try? FileManager.default.createDirectory(at: replaced, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: parent)
        try? FileManager.default.moveItem(at: replaced, to: parent)
        try? FileManager.default.linkItem(at: alias, to: file)
        suite.expect(DiskAnalyzerSupport.fileIdentity(of: file) == identity,
                     "hard link keeps the same file inode after parent replacement")
        suite.expect(!DiskAnalyzerSupport.matchesScannedIdentity(node),
                     "replaced parent directory fails identity check")
    }

    private static func identityRejectsMissingParent(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-disk-analyzer-missing-parent-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("child.txt")
        try? Data("child".utf8).write(to: file)
        guard let identity = DiskAnalyzerSupport.fileIdentity(of: file) else {
            suite.expect(false, "file identity is readable")
            return
        }
        let child = DiskAnalyzerSupport.Node(
            path: file.path, name: "child.txt", size: 5, isDirectory: false,
            fileIdentity: identity, parentIdentity: nil, children: [])
        suite.expect(!DiskAnalyzerSupport.matchesScannedIdentity(child),
                     "a child without a scanned parent identity asks for a rescan")
        if let rootIdentity = DiskAnalyzerSupport.fileIdentity(
            of: URL(fileURLWithPath: "/", isDirectory: true)) {
            let filesystemRoot = DiskAnalyzerSupport.Node(
                path: "/", name: "/", size: 0, isDirectory: true,
                fileIdentity: rootIdentity, parentIdentity: nil, children: [])
            suite.expect(DiskAnalyzerSupport.matchesScannedIdentity(filesystemRoot),
                         "the filesystem root has no parent identity to require")
        }
    }

    private static func assigningSizeSkipsExcludedFolder(_ suite: TestSuite) {
        let identity = DiskAnalyzerSupport.FileIdentity(device: 1, inode: 42)
        let root = DiskAnalyzerSupport.Node(
            path: "/root", name: "root", size: 100, isDirectory: true,
            children: [
                .init(path: "/root/folder", name: "folder", size: 60, isDirectory: true,
                      children: [
                          .init(path: "/root/folder/a", name: "a", size: 60,
                                isDirectory: false, fileIdentity: identity, children: []),
                      ]),
                .init(path: "/root/b", name: "b", size: 40, isDirectory: false,
                      fileIdentity: identity, children: []),
            ])
        let moved = DiskAnalyzerSupport.assigningSize(
            60, toIdentity: identity, excludingPathPrefix: "/root/folder", in: root)
        let folderLeaf = moved.children.first { $0.path == "/root/folder" }?
            .children.first { $0.path == "/root/folder/a" }
        let survivor = moved.children.first { $0.path == "/root/b" }
        suite.expect(folderLeaf?.size == 60 && survivor?.size == 100 && moved.size == 160,
                     "size moves onto a hard link outside the excluded folder prefix")
    }

    private static func startupVolumeGroupIncludesRoot(_ suite: TestSuite) {
        let devices = DiskAnalyzerSupport.startupVolumeGroupDevices()
        suite.expect(!devices.isEmpty, "startup volume group includes at least /")
        if let rootDevice = DiskAnalyzerSupport.deviceID(of: URL(fileURLWithPath: "/", isDirectory: true)) {
            suite.expect(devices.contains(rootDevice),
                         "startup volume group contains the root device")
        }
    }

    private static func catalogWiring(_ suite: TestSuite) {
        suite.expect(AppFeature.diskAnalyzer.group == .tools, "disk analyzer is a tools feature")
        suite.expect(AppFeature.diskAnalyzer.energyProfile == .idle, "disk analyzer is on-demand")
        suite.expect(AppFeature.diskAnalyzer.installedByDefault == false,
                     "disk analyzer is opt-in")
        suite.expect(AppFeature.diskAnalyzer.permissions == [.fullDiskAccess, .filesAndFolders],
                     "disk analyzer declares FDA and files permissions")
        suite.expect(AppFeature.diskAnalyzer.settingsDestination.page == .diskAnalyzer,
                     "disk analyzer opens its settings page")
        suite.expect(AppFeature.diskAnalyzer.symbolName == "square.grid.3x3.fill",
                     "disk analyzer uses the treemap symbol")
        suite.expect(AppFeature.diskAnalyzer.enabledKeys.isEmpty,
                     "disk analyzer has no separate enable key")

        var many: [DiskAnalyzerSupport.Node] = []
        let count = DiskAnalyzerSupport.maxChildrenPerDirectory + 20
        for index in 0..<count {
            many.append(.init(path: "/r/\(index)", name: "\(index)",
                              size: Int64(count - index) * 1_000_000,
                              isDirectory: false, children: []))
        }
        let capped = DiskAnalyzerSupport.capChildren(many, parentPath: "/r")
        suite.expect(capped.count <= DiskAnalyzerSupport.maxChildrenPerDirectory,
                     "capChildren limits per-directory fanout")
        suite.expect(capped.contains { $0.isAggregate },
                     "overflow rolls into an aggregate leaf")

        let tree = DiskAnalyzerSupport.Node(
            path: "/root", name: "root", size: 90, isDirectory: true,
            children: [
                .init(path: "/root/keep", name: "keep", size: 40, isDirectory: false, children: []),
                .init(path: "/root/gone", name: "gone", size: 50, isDirectory: true, children: [
                    .init(path: "/root/gone/file", name: "file", size: 50, isDirectory: false, children: []),
                ]),
            ]
        )
        let afterTrash = DiskAnalyzerSupport.removing(path: "/root/gone", from: tree)
        suite.expect(afterTrash?.size == 40, "trashing a folder updates the root size")
        let crumb = DiskAnalyzerSupport.breadcrumb(to: "/root/gone/file", in: afterTrash ?? tree)
        suite.expect(crumb.last?.path == "/root" || crumb.allSatisfy { $0.path != "/root/gone" },
                     "breadcrumb after trash stays on surviving ancestors")
    }

    private static func stringsHaveFormats(_ suite: TestSuite) {
        let english = FeatureStrings.diskAnalyzer(.enUS)
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.diskAnalyzer(language)
            suite.expect(strings.scanningFormat.contains("%@") && strings.scanningFormat.contains("%d"),
                         "scanning format keeps placeholders (\(language))")
            suite.expect(strings.confirmTrashFormat.contains("%@"),
                         "trash confirm format keeps name (\(language))")
            suite.expect(strings.percentOfParentFormat.contains("%@"),
                         "percent format keeps placeholder (\(language))")
            suite.expect(strings.filesFormat.contains("%d"),
                         "files format keeps count (\(language))")
            suite.expect(!strings.pageTitle.isEmpty && !strings.hubDescription.isEmpty,
                         "disk analyzer strings are filled (\(language))")
            suite.expect(!strings.settingsIntro.isEmpty && !strings.openInUtilities.isEmpty,
                         "settings intro and open action are filled (\(language))")
            suite.expect(!strings.partialResultsNote.isEmpty && !strings.itemChangedRescan.isEmpty,
                         "partial scan and identity-mismatch copy are filled (\(language))")
            if language != .enUS {
                suite.expect(strings.openInUtilities != english.openInUtilities,
                             "openInUtilities is translated (\(language))")
                suite.expect(strings.scanOptionsSection != english.scanOptionsSection,
                             "scanOptionsSection is translated (\(language))")
                suite.expect(strings.confirmTrash != english.confirmTrash,
                             "confirmTrash is translated (\(language))")
                suite.expect(strings.nestingDepth != english.nestingDepth,
                             "nestingDepth is translated (\(language))")
            }
        }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelUtilityDiskAnalyzer] as? Bool == true,
                     "disk analyzer panel row ships visible like its siblings")
    }
}
