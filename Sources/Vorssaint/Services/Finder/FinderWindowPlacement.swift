// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FinderWindowPlacement {
    private static let minimumWidth: CGFloat = 500

    static func layout(source: CGRect, work: CGRect, split: Bool) -> (original: CGRect, new: CGRect)? {
        guard work.contains(source), source.width > 0, source.height > 0 else { return nil }
        let right = work.maxX - source.maxX
        let left = source.minX - work.minX
        if right >= minimumWidth || left >= minimumWidth {
            let useRight = right >= minimumWidth
            let width = min(max(source.width, minimumWidth), useRight ? right : left)
            let x = useRight ? source.maxX : source.minX - width
            return (source, CGRect(x: x, y: source.minY, width: width, height: source.height))
        }
        guard split, work.width >= minimumWidth * 2 else { return nil }
        // A single seam avoids a gap on displays with an odd usable width.
        let seam = floor(work.midX)
        return (CGRect(x: work.minX, y: source.minY, width: seam - work.minX, height: source.height),
                CGRect(x: seam, y: source.minY, width: work.maxX - seam, height: source.height))
    }

    static func workArea(for source: CGRect, screens: [CGRect]) -> CGRect? {
        // Keep Finder's placement for windows spanning screens or outside usable bounds.
        screens.first { $0.width >= minimumWidth * 2 && $0.contains(source) }
    }

    static func matchesSource(_ source: URL, destination: URL) -> Bool {
        let path = source.standardizedFileURL.path
        let folder = destination.standardizedFileURL
        return path == folder.path || path == folder.deletingLastPathComponent().path
            || path.hasPrefix(folder.path + "/")
    }
}
