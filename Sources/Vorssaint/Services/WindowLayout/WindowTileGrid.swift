// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum WindowTileGrid {
    static let limit = 10

    /// Accessibility coordinates, starting at the upper left. Transpose the
    /// cells before applying gaps so portrait displays keep the same spacing.
    static func frames(count: Int, in visible: CGRect, windowGap: CGFloat = 0,
                       screenGap: CGFloat = 0) -> [WindowLayoutFrame] {
        guard count > 0 else { return [] }
        let n = min(count, limit)
        let bounds = WindowLayoutGeometry.screenGapFrame(visible, screenGap: screenGap)
        let portrait = visible.height > visible.width
        let columns = [0, 1, 2, 2, 2, 4, 3, 4, 4, 3, 5][n]
        let rows = n <= 2 ? 1 : (n == 9 ? 3 : 2)
        let width = portrait ? bounds.height : bounds.width
        let height = portrait ? bounds.width : bounds.height

        func span(_ index: Int, _ length: Int, _ total: Int, _ extent: CGFloat) -> (CGFloat, CGFloat) {
            let gap = min(max(0, windowGap), max(0, extent / CGFloat(total) - 80))
            let step = (extent + gap) / CGFloat(total)
            let start = (CGFloat(index) * step).rounded()
            let end = (CGFloat(index + length) * step - gap).rounded()
            return (start, end - start)
        }

        return (0..<n).map { i in
            let featured = n == 3 || n == 5
            let regularColumns = featured ? columns / 2 : columns
            let large = featured && i == n - 1
            let x = large ? regularColumns : i % regularColumns
            let y = large ? 0 : i / regularColumns
            let (left, w) = span(x, large ? regularColumns : (n == 7 && i == 6 ? 2 : 1), columns, width)
            let (top, h) = span(y, large ? rows : 1, rows, height)
            return WindowLayoutFrame(
                origin: CGPoint(x: bounds.minX + (portrait ? top : left),
                                y: bounds.minY + (portrait ? left : top)),
                size: CGSize(width: portrait ? h : w, height: portrait ? w : h))
        }
    }
}

struct WindowTileSnapshot {
    let action: WindowLayoutAction
    let display: CGDirectDisplayID
    let keys: [WindowLayoutWindowKey]
    let original: [WindowLayoutFrame]
    let requested: [WindowLayoutFrame]
    let actual: [WindowLayoutFrame]

    func shouldRestore(current: [WindowLayoutFrame], grid: [WindowLayoutFrame]) -> Bool {
        grid == requested && current.count == actual.count && zip(current, actual).allSatisfy {
            $0.isClose(to: $1, tolerance: WindowLayoutGeometry.frameTolerance)
        }
    }
}
