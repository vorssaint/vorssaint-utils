// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Darwin
import Foundation

/// Pure sizing, tree, and treemap helpers for Disk Analyzer. Views and the
/// ObservableObject service call into here so layout and scan rules stay
/// testable without AppKit windows.
enum DiskAnalyzerSupport {
    final class ScanCancellation {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }
    }

    struct Progress: Equatable {
        var bytes: Int64
        var files: Int
        var currentPath: String
    }

    /// Soft caps keep Home / startup-disk scans responsive: only the largest
    /// children stay expandable; the rest roll into an aggregate leaf.
    static let maxChildrenPerDirectory = 48
    /// Files below this size roll into one “Smaller files” leaf so the map
    /// stays dominated by real space hogs (WizTree / WinDirStat behavior).
    static let smallFileByteThreshold: Int64 = 512 * 1024
    /// Default nest depth when Settings hasn’t overridden it.
    static let defaultTreemapNestingDepth = 3
    /// MenuPanelView reserves this much of the island content for the
    /// Utilities section chrome above and below its scroll view (nav + footer).
    static let islandUtilitiesChromeHeight: CGFloat = 96
    /// PanelSection Utilities title + spacing above the tool.
    static let islandSectionHeaderHeight: CGFloat = 40
    /// Disk Analyzer title row inside the tool.
    static let islandToolHeaderHeight: CGFloat = 28
    /// Breadcrumb / rescan bar.
    static let islandNavBarHeight: CGFloat = 36
    /// Treemap height when results are showing in the island.
    static let islandResultsTreemapHeight: CGFloat = 420
    /// Fixed file-list viewport; rows scroll inside it.
    static let islandResultsListHeight: CGFloat = 180
    /// Compact start / scanning map placeholder in the island.
    static let islandIdleTreemapHeight: CGFloat = 200
    static let panelTreemapHeight: CGFloat = 220
    static let panelListHeight: CGFloat = 180

    /// Intrinsic height of PanelDiskAnalyzerView with results (header + map + list).
    static var islandResultsBodyHeight: CGFloat {
        // header + spacing + nav + spacing + map + spacing + list
        islandToolHeaderHeight + 10 + islandNavBarHeight + 8
            + islandResultsTreemapHeight + 8 + islandResultsListHeight
    }

    /// Island content height for results: open as tall as the display allows
    /// so the map can use the extra room. OverlayScrollView still scrolls when
    /// the minimum body is taller than that budget (very short displays).
    static func islandResultsContentHeight(geometry: NotchGeometry) -> CGFloat {
        let maxIsland = geometry.screen.height - 48 - geometry.quickAccessBottomInset
        let available = max(0, maxIsland - geometry.headerTopInset - geometry.headerChromeHeight)
        return max(NotchLayout.pageContentHeight, available)
    }

    /// Body height for results inside a Utilities viewport of `viewportHeight`
    /// (nil outside the island). Grows with the viewport but never below the
    /// intrinsic map + list layout.
    static func islandResultsBodyHeight(forViewport viewportHeight: CGFloat?) -> CGFloat {
        let section = islandSectionHeaderHeight
        guard let viewportHeight, viewportHeight > section else {
            return islandResultsBodyHeight
        }
        return max(islandResultsBodyHeight, viewportHeight - section)
    }

    /// Treemap height inside a results body of `bodyHeight`.
    static func islandResultsTreemapHeight(forBody bodyHeight: CGFloat) -> CGFloat {
        let fixed = islandToolHeaderHeight + 10 + islandNavBarHeight + 8
            + 8 + islandResultsListHeight
        return max(islandResultsTreemapHeight, bodyHeight - fixed)
    }

    /// Device + inode so hard links and trash revalidation share one identity.
    struct FileIdentity: Hashable, Equatable {
        let device: UInt64
        let inode: UInt64
    }

    struct Node: Identifiable, Equatable {
        var id: String { path }
        let path: String
        let name: String
        var size: Int64
        let isDirectory: Bool
        /// Synthetic rolled-up buckets (smaller files / other items) are not
        /// real paths and cannot be trashed or revealed.
        let isAggregate: Bool
        /// Directory listing failed (permission); not the same as empty.
        let isInaccessible: Bool
        /// Snapshot identity at scan time; trash refuses if the path now points
        /// at a different file or folder.
        let fileIdentity: FileIdentity?
        /// Containing directory identity at scan time; trash refuses when the
        /// parent was replaced even if a hard link keeps the same file inode.
        let parentIdentity: FileIdentity?
        var children: [Node]

        var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }

        init(path: String, name: String, size: Int64, isDirectory: Bool,
             isAggregate: Bool = false, isInaccessible: Bool = false,
             fileIdentity: FileIdentity? = nil, parentIdentity: FileIdentity? = nil,
             children: [Node]) {
            self.path = path
            self.name = name
            self.size = size
            self.isDirectory = isDirectory
            self.isAggregate = isAggregate
            self.isInaccessible = isInaccessible
            self.fileIdentity = fileIdentity
            self.parentIdentity = parentIdentity
            self.children = children
        }
    }

    struct TreemapCell: Equatable, Identifiable {
        var id: String { path }
        let path: String
        let name: String
        let size: Int64
        let parentSize: Int64
        let isDirectory: Bool
        let isAggregate: Bool
        let rect: CGRect
        /// Index among the zoom root's immediate children; descendants inherit
        /// the ancestor's index so a folder keeps one hue through nesting.
        let colorIndex: Int
        let depth: Int
    }

    // MARK: - File rules

    static func allocatedSize(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }

    static func isSymbolicLink(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFLNK
    }

    static func deviceID(of url: URL) -> dev_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_dev
    }

    static func fileIdentity(of url: URL) -> FileIdentity? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return FileIdentity(device: UInt64(info.st_dev), inode: UInt64(info.st_ino))
    }

    static func linkCount(of url: URL) -> Int {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return 0 }
        return Int(info.st_nlink)
    }

    /// System + Data members of the startup APFS volume group. Firmlinks such
    /// as `/Users` live on Data; a scan of `/` must accept both device ids
    /// once without also walking external mounts.
    static func startupVolumeGroupDevices() -> Set<dev_t> {
        var devices = Set<dev_t>()
        if let root = deviceID(of: URL(fileURLWithPath: "/", isDirectory: true)) {
            devices.insert(root)
        }
        let data = URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: data.path, isDirectory: &isDir),
           isDir.boolValue,
           let dataDevice = deviceID(of: data) {
            devices.insert(dataDevice)
        }
        return devices
    }

    static func isHiddenName(_ name: String) -> Bool {
        name.hasPrefix(".")
    }

    static func canTrash(_ url: URL) -> Bool {
        FileManager.default.isDeletableFile(atPath: url.path)
    }

    /// True when the path still names the same file/folder scanned earlier,
    /// and its containing directory is the same directory object.
    static func matchesScannedIdentity(_ node: Node) -> Bool {
        guard let expected = node.fileIdentity else { return false }
        guard let current = fileIdentity(of: node.url), current == expected else { return false }
        let parent = node.url.deletingLastPathComponent().standardizedFileURL
        let standardized = node.url.standardizedFileURL
        // Only the filesystem root has no containing directory to record. An
        // ordinary child with a missing parent identity must not trash on
        // “parent exists” alone — that would accept a replacement folder.
        guard let expectedParent = node.parentIdentity else {
            return parent.path == standardized.path
        }
        guard let currentParent = fileIdentity(of: parent),
              currentParent == expectedParent else { return false }
        return true
    }

    static func parentIdentity(of url: URL) -> FileIdentity? {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let standardized = url.standardizedFileURL
        guard parent.path != standardized.path else { return nil }
        return fileIdentity(of: parent)
    }

    // MARK: - Scan

    /// Builds a size tree under `root`. Symlinks are skipped. Children outside
    /// `allowedDevices` (another volume) are skipped so a folder scan does not
    /// walk every mount; pass the startup volume group for `/`. Top-level
    /// entries are scanned with a bounded worker pool. Returns nil when
    /// cancelled. Hard-linked files share one allocated size in the totals.
    static func scan(root: URL,
                     includeHidden: Bool,
                     allowedDevices: Set<dev_t>? = nil,
                     cancellation: ScanCancellation,
                     progress: @escaping (Progress) -> Void,
                     smallerFilesName: String = "Smaller files",
                     otherItemsName: String = "Other items") -> (node: Node, hadInaccessible: Bool)? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else { return nil }
        let devices: Set<dev_t> = {
            if let allowedDevices { return allowedDevices }
            if let rootDevice = deviceID(of: root) { return [rootDevice] }
            return []
        }()
        var seen = Progress(bytes: 0, files: 0, currentPath: root.path)
        progress(seen)

        if !isDir.boolValue {
            if isSymbolicLink(root) { return nil }
            let identity = fileIdentity(of: root)
            let size = allocatedSize(of: root)
            seen.bytes = size
            seen.files = 1
            progress(seen)
            return (Node(path: root.path, name: root.lastPathComponent, size: size,
                         isDirectory: false, fileIdentity: identity,
                         parentIdentity: parentIdentity(of: root), children: []), false)
        }

        let labels = AggregateLabels(smallerFiles: smallerFilesName, otherItems: otherItemsName)
        let state = ScanState(report: progress)
        guard let node = scanDirectory(root, includeHidden: includeHidden, allowedDevices: devices,
                                       parallelChildren: true, labels: labels,
                                       cancellation: cancellation, state: state)
        else { return nil }
        progress(state.snapshot(currentPath: root.path))
        return (node, state.hadInaccessible)
    }

    private struct AggregateLabels {
        let smallerFiles: String
        let otherItems: String
    }

    private final class ScanState: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes: Int64 = 0
        private var files = 0
        private var lastReport = Date.distantPast
        private var seenInodes = Set<FileIdentity>()
        private var inaccessible = false
        private let report: (Progress) -> Void
        /// One serial owner for progress delivery so parallel workers cannot
        /// publish an older total after a newer one.
        private let delivery = DispatchQueue(label: "com.vorssaint.utils.disk-analyzer.progress")

        init(report: @escaping (Progress) -> Void) {
            self.report = report
        }

        var hadInaccessible: Bool {
            lock.lock()
            defer { lock.unlock() }
            return inaccessible
        }

        func markInaccessible() {
            lock.lock()
            inaccessible = true
            lock.unlock()
        }

        /// Counts allocated bytes once per inode. Later hard links still appear
        /// in the tree with size 0 so the map does not claim space twice.
        func addFile(allocatedBytes: Int64, identity: FileIdentity?, path: String) -> Int64 {
            lock.lock()
            let counted: Int64
            if let identity {
                if seenInodes.contains(identity) {
                    counted = 0
                } else {
                    seenInodes.insert(identity)
                    counted = allocatedBytes
                }
            } else {
                counted = allocatedBytes
            }
            bytes += counted
            files += 1
            let shouldReport = files % 256 == 0 || Date().timeIntervalSince(lastReport) >= 0.2
            let snapshot = Progress(bytes: bytes, files: files, currentPath: path)
            if shouldReport { lastReport = Date() }
            lock.unlock()
            if shouldReport {
                delivery.async { [report] in report(snapshot) }
            }
            return counted
        }

        func snapshot(currentPath: String) -> Progress {
            lock.lock()
            defer { lock.unlock() }
            return Progress(bytes: bytes, files: files, currentPath: currentPath)
        }
    }

    /// How many top-level scan blocks may sit on the concurrent queue at once.
    /// A flat folder with tens of thousands of entries must not enqueue one
    /// block per file before any run.
    static let maxConcurrentScanEntries = 32

    private static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey
    ]

    private static func scanDirectory(_ url: URL,
                                      includeHidden: Bool,
                                      allowedDevices: Set<dev_t>,
                                      parallelChildren: Bool,
                                      labels: AggregateLabels,
                                      cancellation: ScanCancellation,
                                      state: ScanState) -> Node? {
        if cancellation.isCancelled { return nil }

        let fm = FileManager.default
        var options: FileManager.DirectoryEnumerationOptions = []
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        let identity = fileIdentity(of: url)
        let parentID = parentIdentity(of: url)
        let childrenURLs: [URL]
        do {
            childrenURLs = try fm.contentsOfDirectory(at: url,
                                                      includingPropertiesForKeys: resourceKeys,
                                                      options: options)
        } catch {
            state.markInaccessible()
            return Node(path: url.path, name: url.lastPathComponent, size: 0,
                        isDirectory: true, isInaccessible: true,
                        fileIdentity: identity, parentIdentity: parentID, children: [])
        }
        if childrenURLs.isEmpty {
            return Node(path: url.path, name: url.lastPathComponent, size: 0,
                        isDirectory: true, fileIdentity: identity, parentIdentity: parentID,
                        children: [])
        }

        var collected: [Node] = []
        collected.reserveCapacity(min(childrenURLs.count, maxChildrenPerDirectory * 2))

        if parallelChildren, childrenURLs.count > 1 {
            let lock = NSLock()
            let group = DispatchGroup()
            let queue = DispatchQueue(label: "com.vorssaint.utils.disk-analyzer.scan",
                                      qos: .userInitiated, attributes: .concurrent)
            // Bound how many blocks sit queued/running so a flat folder with
            // 100k entries does not schedule 100k blocks up front.
            let slots = DispatchSemaphore(value: maxConcurrentScanEntries)
            for childURL in childrenURLs {
                if cancellation.isCancelled { break }
                slots.wait()
                if cancellation.isCancelled {
                    slots.signal()
                    break
                }
                group.enter()
                queue.async {
                    defer {
                        slots.signal()
                        group.leave()
                    }
                    guard !cancellation.isCancelled,
                          let node = scanEntry(childURL, parent: url, includeHidden: includeHidden,
                                               allowedDevices: allowedDevices, labels: labels,
                                               cancellation: cancellation, state: state)
                    else { return }
                    lock.lock()
                    collected.append(node)
                    lock.unlock()
                }
            }
            // Poll so Cancel / feature close can return without waiting for
            // every top-level folder on a startup-disk scan to finish.
            while group.wait(timeout: .now() + 0.05) == .timedOut {
                if cancellation.isCancelled { return nil }
            }
            if cancellation.isCancelled { return nil }
        } else {
            for childURL in childrenURLs {
                if cancellation.isCancelled { return nil }
                if let node = scanEntry(childURL, parent: url, includeHidden: includeHidden,
                                        allowedDevices: allowedDevices, labels: labels,
                                        cancellation: cancellation, state: state) {
                    collected.append(node)
                }
            }
        }

        let capped = capChildren(collected, parentPath: url.path, labels: labels)
        let total = capped.reduce(Int64(0)) { $0 + $1.size }
        return Node(path: url.path, name: url.lastPathComponent, size: total,
                    isDirectory: true, fileIdentity: identity, parentIdentity: parentID,
                    children: capped)
    }

    private static func scanEntry(_ childURL: URL,
                                  parent: URL,
                                  includeHidden: Bool,
                                  allowedDevices: Set<dev_t>,
                                  labels: AggregateLabels,
                                  cancellation: ScanCancellation,
                                  state: ScanState) -> Node? {
        if cancellation.isCancelled { return nil }
        let name = childURL.lastPathComponent
        if !includeHidden && isHiddenName(name) { return nil }

        let values = try? childURL.resourceValues(forKeys: Set(resourceKeys))
        if values?.isSymbolicLink == true { return nil }
        if !allowedDevices.isEmpty {
            if let childDevice = deviceID(of: childURL), !allowedDevices.contains(childDevice) {
                return nil
            }
        }
        // Skip other mount points (external disks, disk images). The Data
        // member of the startup group is reached through firmlinks under `/`,
        // not by descending into `/System/Volumes/Data` as a volume root.
        if values?.isVolume == true, childURL.standardizedFileURL != parent.standardizedFileURL {
            return nil
        }

        if values?.isDirectory == true {
            return scanDirectory(childURL, includeHidden: includeHidden, allowedDevices: allowedDevices,
                                 parallelChildren: false, labels: labels,
                                 cancellation: cancellation, state: state)
        }

        let allocated = Int64(values?.totalFileAllocatedSize
                              ?? values?.fileAllocatedSize
                              ?? Int(allocatedSize(of: childURL)))
        let identity = fileIdentity(of: childURL)
        let parentID = fileIdentity(of: parent)
        let counted = state.addFile(allocatedBytes: allocated, identity: identity, path: childURL.path)
        // Keep hard-link paths visible with size 0; omit empty regular files.
        if counted == 0, allocated == 0 { return nil }
        if counted == 0, allocated > 0 {
            return Node(path: childURL.path, name: name, size: 0,
                        isDirectory: false, fileIdentity: identity, parentIdentity: parentID,
                        children: [])
        }
        guard counted > 0 else { return nil }
        return Node(path: childURL.path, name: name, size: counted,
                    isDirectory: false, fileIdentity: identity, parentIdentity: parentID,
                    children: [])
    }

    /// Keeps the largest children expandable; folds small files and overflow
    /// into aggregate leaves so the treemap stays interactive.
    static func capChildren(_ children: [Node],
                            parentPath: String,
                            smallerFilesName: String = "Smaller files",
                            otherItemsName: String = "Other items") -> [Node] {
        capChildren(children, parentPath: parentPath,
                    labels: AggregateLabels(smallerFiles: smallerFilesName,
                                            otherItems: otherItemsName))
    }

    private static func capChildren(_ children: [Node],
                                    parentPath: String,
                                    labels: AggregateLabels) -> [Node] {
        var large: [Node] = []
        var hardLinkPlaceholders: [Node] = []
        var smallFilesSize: Int64 = 0
        var smallFilesCount = 0
        for child in children {
            // Extra hard-link paths keep size 0 so totals stay honest; still
            // surface them so trash can revalidate and reassign bytes.
            if !child.isDirectory, !child.isAggregate, child.size == 0, child.fileIdentity != nil {
                hardLinkPlaceholders.append(child)
            } else if !child.isDirectory, !child.isAggregate, child.size < smallFileByteThreshold {
                smallFilesSize += child.size
                smallFilesCount += 1
            } else {
                large.append(child)
            }
        }
        large.sort { $0.size > $1.size }

        var result: [Node] = []
        if large.count > maxChildrenPerDirectory {
            let kept = Array(large.prefix(maxChildrenPerDirectory - 1))
            let overflow = Array(large.dropFirst(maxChildrenPerDirectory - 1))
            let overflowSize = overflow.reduce(Int64(0)) { $0 + $1.size }
            result = kept
            if overflowSize > 0 {
                result.append(Node(path: parentPath + "/.__vorssaint_other__",
                                   name: labels.otherItems,
                                   size: overflowSize,
                                   isDirectory: false,
                                   isAggregate: true,
                                   children: []))
            }
        } else {
            result = large
        }

        if smallFilesCount > 0, smallFilesSize > 0 {
            // Always fold small files into one leaf unless they *are* the folder
            // (nothing large to compare against) and there are only a few.
            if large.isEmpty, smallFilesCount <= 12 {
                let small = children.filter {
                    !$0.isDirectory && !$0.isAggregate && $0.size < smallFileByteThreshold && $0.size > 0
                }
                result.append(contentsOf: small)
            } else {
                result.append(Node(path: parentPath + "/.__vorssaint_small__",
                                   name: labels.smallerFiles,
                                   size: smallFilesSize,
                                   isDirectory: false,
                                   isAggregate: true,
                                   children: []))
            }
        }
        result.append(contentsOf: hardLinkPlaceholders)
        return result.sorted { $0.size > $1.size }
    }

    // MARK: - Tree edits

    /// Moves `size` onto another node that shares `identity` (a remaining hard
    /// link) so trashing one link does not pretend the bytes left the disk.
    /// `excludingPathPrefix` skips the removed entry and anything under a
    /// removed folder so size is not parked on a path that is about to go.
    static func assigningSize(_ size: Int64,
                              toIdentity identity: FileIdentity,
                              excludingPathPrefix prefix: String,
                              in root: Node) -> Node {
        guard size > 0 else { return root }
        return assignSize(size, identity: identity, excludingPathPrefix: prefix, to: root).node
    }

    private static func isUnderExcludedPath(_ path: String, prefix: String) -> Bool {
        path == prefix || path.hasPrefix(prefix + "/")
    }

    private static func assignSize(_ size: Int64,
                                   identity: FileIdentity,
                                   excludingPathPrefix prefix: String,
                                   to node: Node) -> (node: Node, assigned: Bool) {
        if !isUnderExcludedPath(node.path, prefix: prefix),
           !node.isDirectory,
           !node.isAggregate,
           node.fileIdentity == identity {
            var copy = node
            copy.size += size
            return (copy, true)
        }
        var children = node.children
        for index in children.indices {
            let result = assignSize(size, identity: identity, excludingPathPrefix: prefix,
                                    to: children[index])
            if result.assigned {
                children[index] = result.node
                var copy = node
                copy.children = children
                copy.size = children.reduce(Int64(0)) { $0 + $1.size }
                return (copy, true)
            }
        }
        return (node, false)
    }

    /// Counted hard-link leaves under `node` whose allocated size should move
    /// onto a surviving link when `node` is trashed.
    static func sizedHardLinks(in node: Node) -> [(identity: FileIdentity, size: Int64)] {
        var result: [(FileIdentity, Int64)] = []
        collectSizedHardLinks(node, into: &result)
        return result
    }

    private static func collectSizedHardLinks(_ node: Node,
                                              into result: inout [(FileIdentity, Int64)]) {
        if !node.isDirectory, !node.isAggregate, node.size > 0,
           let identity = node.fileIdentity,
           linkCount(of: node.url) > 1 {
            result.append((identity, node.size))
        }
        for child in node.children {
            collectSizedHardLinks(child, into: &result)
        }
    }

    /// Removes the node at `path` and subtracts its size from ancestors.
    /// Returns nil when the removed node was the root itself.
    static func removing(path: String, from root: Node) -> Node? {
        if root.path == path { return nil }
        return removeChild(path: path, from: root)
    }

    private static func removeChild(path: String, from node: Node) -> Node {
        var copy = node
        if let index = copy.children.firstIndex(where: { $0.path == path }) {
            copy.children.remove(at: index)
            copy.size = copy.children.reduce(Int64(0)) { $0 + $1.size }
            return copy
        }
        var newChildren: [Node] = []
        newChildren.reserveCapacity(copy.children.count)
        var changed = false
        for child in copy.children {
            if path.hasPrefix(child.path + "/") {
                newChildren.append(removeChild(path: path, from: child))
                changed = true
            } else {
                newChildren.append(child)
            }
        }
        if changed {
            copy.children = newChildren
            copy.size = copy.children.reduce(Int64(0)) { $0 + $1.size }
        }
        return copy
    }

    static func node(at path: String, in root: Node) -> Node? {
        if root.path == path { return root }
        for child in root.children {
            if child.path == path { return child }
            if path.hasPrefix(child.path + "/"), let found = node(at: path, in: child) {
                return found
            }
        }
        return nil
    }

    static func breadcrumb(to path: String, in root: Node) -> [Node] {
        var chain: [Node] = [root]
        guard path != root.path else { return chain }
        var current = root
        let parts = path.dropFirst(root.path == "/" ? 0 : root.path.count)
            .split(separator: "/")
            .map(String.init)
        var built = root.path == "/" ? "" : root.path
        for part in parts {
            built += "/" + part
            if built.hasPrefix("//") { built = String(built.dropFirst()) }
            guard let next = current.children.first(where: { $0.path == built || $0.name == part })
                    ?? node(at: built, in: current)
            else { break }
            chain.append(next)
            current = next
        }
        return chain
    }

    // MARK: - Treemap (squarified)

    /// WizTree-style nested layout of the zoom folder: children fill the map
    /// by size, and directories nest their own children inside (up to
    /// `maxDepth`). Files appear as leaf boxes. Cells are ordered
    /// parents-then-children so hit-testing can take the deepest match.
    static func layoutTreemap(root: Node,
                              in bounds: CGRect,
                              minArea: CGFloat = 24,
                              maxDepth: Int = defaultTreemapNestingDepth) -> [TreemapCell] {
        guard bounds.width > 1, bounds.height > 1 else { return [] }
        var cells: [TreemapCell] = []
        layoutChildren(root.children,
                       in: bounds,
                       parentSize: max(root.size, 1),
                       colorBase: nil,
                       depth: 0,
                       maxDepth: max(1, maxDepth),
                       minArea: minArea,
                       into: &cells)
        return cells
    }

    private static func layoutChildren(_ children: [Node],
                                       in bounds: CGRect,
                                       parentSize: Int64,
                                       colorBase: Int?,
                                       depth: Int,
                                       maxDepth: Int,
                                       minArea: CGFloat,
                                       into cells: inout [TreemapCell]) {
        let positive = children.filter { $0.size > 0 }
        guard !positive.isEmpty, bounds.width > 1, bounds.height > 1 else { return }
        let placed = squarify(positive, in: bounds)
        for (index, pair) in placed.enumerated() {
            let node = pair.node
            let colorIndex = colorBase ?? index
            cells.append(TreemapCell(
                path: node.path,
                name: node.name,
                size: node.size,
                parentSize: parentSize,
                isDirectory: node.isDirectory,
                isAggregate: node.isAggregate,
                rect: pair.rect,
                colorIndex: colorIndex,
                depth: depth
            ))
            let area = pair.rect.width * pair.rect.height
            if node.isDirectory,
               !node.isAggregate,
               !node.children.isEmpty,
               depth + 1 < maxDepth,
               area >= minArea * 6 {
                // Leave a header strip so the folder name stays readable, like
                // WizTree / WinDirStat nested maps.
                let header: CGFloat = min(16, max(10, pair.rect.height * 0.18))
                let inset = CGRect(
                    x: pair.rect.minX + 1.5,
                    y: pair.rect.minY + header,
                    width: max(0, pair.rect.width - 3),
                    height: max(0, pair.rect.height - header - 1.5)
                )
                if inset.width > 4, inset.height > 4 {
                    layoutChildren(node.children,
                                   in: inset,
                                   parentSize: max(node.size, 1),
                                   colorBase: colorIndex,
                                   depth: depth + 1,
                                   maxDepth: maxDepth,
                                   minArea: minArea,
                                   into: &cells)
                }
            }
        }
    }

    struct Placed {
        let node: Node
        let rect: CGRect
    }

    /// Squarified treemap (Bruls, Huizing, van Wijk). Children must be sorted
    /// largest-first for stable packing; callers already sort by size.
    ///
    /// Area uses the **remaining** free rect and **remaining** size sum.
    /// Using the original total against a shrunk free rect under-sized middle
    /// rows and dumped leftover pixels onto the last (often tiny) files.
    static func squarify(_ children: [Node], in bounds: CGRect) -> [Placed] {
        let total = children.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return [] }

        var remaining = children
        var remainingSize = total
        var free = bounds
        var result: [Placed] = []

        while !remaining.isEmpty {
            let vertical = free.width >= free.height
            let side = vertical ? free.height : free.width
            guard side > 0, remainingSize > 0 else { break }

            var row: [Node] = []
            var rowSize: Int64 = 0
            var bestWorst = CGFloat.greatestFiniteMagnitude

            while !remaining.isEmpty {
                let candidate = remaining[0]
                let nextSize = rowSize + candidate.size
                let nextRow = row + [candidate]
                let worst = worstAspect(sizes: nextRow.map(\.size),
                                        rowSize: nextSize,
                                        side: side,
                                        remainingSize: remainingSize,
                                        freeArea: free.width * free.height)
                if row.isEmpty || worst <= bestWorst {
                    row = nextRow
                    rowSize = nextSize
                    bestWorst = worst
                    remaining.removeFirst()
                } else {
                    break
                }
            }

            let isLast = remaining.isEmpty
            // Strip thickness ∝ rowSize / remainingSize of the current free rect.
            let fraction = CGFloat(rowSize) / CGFloat(remainingSize)
            if vertical {
                let rowWidth = isLast ? free.width : fraction * free.width
                var y = free.minY
                for (index, node) in row.enumerated() {
                    let isLastItem = index == row.count - 1
                    let h = isLastItem
                        ? free.maxY - y
                        : CGFloat(node.size) / CGFloat(rowSize) * free.height
                    result.append(Placed(node: node,
                                         rect: CGRect(x: free.minX, y: y,
                                                      width: rowWidth, height: max(0, h))))
                    y += h
                }
                free.origin.x += rowWidth
                free.size.width = max(0, free.width - rowWidth)
            } else {
                let rowHeight = isLast ? free.height : fraction * free.height
                var x = free.minX
                for (index, node) in row.enumerated() {
                    let isLastItem = index == row.count - 1
                    let w = isLastItem
                        ? free.maxX - x
                        : CGFloat(node.size) / CGFloat(rowSize) * free.width
                    result.append(Placed(node: node,
                                         rect: CGRect(x: x, y: free.minY,
                                                      width: max(0, w), height: rowHeight)))
                    x += w
                }
                free.origin.y += rowHeight
                free.size.height = max(0, free.height - rowHeight)
            }
            remainingSize -= rowSize
        }
        return result
    }

    private static func worstAspect(sizes: [Int64],
                                    rowSize: Int64,
                                    side: CGFloat,
                                    remainingSize: Int64,
                                    freeArea: CGFloat) -> CGFloat {
        guard rowSize > 0, remainingSize > 0, side > 0, freeArea > 0 else {
            return CGFloat.greatestFiniteMagnitude
        }
        let rowArea = CGFloat(rowSize) / CGFloat(remainingSize) * freeArea
        let rowOther = rowArea / side
        guard rowOther > 0 else { return CGFloat.greatestFiniteMagnitude }
        var worst: CGFloat = 1
        for size in sizes {
            let itemSide = CGFloat(size) / CGFloat(rowSize) * side
            guard itemSide > 0 else { continue }
            let ratio = max(rowOther / itemSide, itemSide / rowOther)
            worst = max(worst, ratio)
        }
        return worst
    }

    static func color(for index: Int, depth: Int) -> NSColor {
        let hue = CGFloat((index * 47) % 360) / 360.0
        let saturation = max(0.35, 0.72 - CGFloat(depth) * 0.08)
        let brightness = max(0.45, 0.88 - CGFloat(depth) * 0.06)
        return NSColor(calibratedHue: hue, saturation: saturation,
                       brightness: brightness, alpha: 1)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
