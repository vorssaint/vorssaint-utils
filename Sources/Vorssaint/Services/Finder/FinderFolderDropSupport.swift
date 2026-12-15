// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import CoreGraphics

enum FinderFolderDropSupport {
    static func operation(mask: NSDragOperation, copyRequested: Bool) -> NSDragOperation {
        if copyRequested { return mask.contains(.copy) ? .copy : [] }
        // A source may delete its files after a successful .move callback.
        // Finder owns the asynchronous transfer, so advertise .generic instead.
        if mask.contains(.generic) { return .generic }
        return mask.contains(.copy) ? .copy : []
    }

    static func selectedDirectory(_ selection: [URL]) -> URL? {
        guard selection.count == 1, let url = selection.first, url.isFileURL,
              let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
              info.isDirectory == true, info.isPackage != true, info.isSymbolicLink != true else { return nil }
        return url.standardizedFileURL
    }

    static func canonical(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    static func accepts(_ destination: URL, sources: [URL]) -> Bool {
        guard destination.isFileURL, !sources.isEmpty else { return false }
        let target = canonical(destination).pathComponents
        return sources.allSatisfy { source in
            guard source.isFileURL else { return false }
            let path = canonical(source).pathComponents
            return target != Array(path.dropLast()) && !target.starts(with: path)
        }
    }

    static func folders(in directory: URL, excluding sources: [URL]) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        return try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ).filter { url in
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isPackage != true,
                  values.isSymbolicLink != true else { return false }
            return sources.isEmpty || accepts(url, sources: sources)
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func visibleRange(count: Int, screenWidth: CGFloat) -> Range<Int> {
        let capacity = max(1, Int(screenWidth / 228))
        return max(0, count - capacity)..<count
    }

    static func parentCount(of index: Int) -> Int { max(1, index) }

    static func frames(count: Int, anchor: CGPoint, screen: CGRect, rowCounts: [Int] = [], anchorYs: [CGFloat] = []) -> [CGRect] {
        guard count > 0, screen.width > 0, screen.height > 0 else { return [] }
        let width = min(228, screen.width)
        let visible = visibleRange(count: count, screenWidth: screen.width).count
        let x = min(max(screen.minX, anchor.x - 20), screen.maxX - CGFloat(visible) * width)
        return (0..<visible).map { slot in
            let index = count - visible + slot
            let rows = rowCounts.indices.contains(index) ? max(1, rowCounts[index]) : 12
            let height = min(CGFloat(rows) * 28 + 38, 360, screen.height)
            let anchorY = anchorYs.indices.contains(index) ? anchorYs[index] : anchor.y
            let y = min(max(screen.minY, anchorY - height + 18), screen.maxY - height)
            return CGRect(x: x + CGFloat(slot) * width, y: y, width: width, height: height)
        }
    }
}
