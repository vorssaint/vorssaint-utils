// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum RecentCaptureSelectionTests {
    static func run(_ suite: TestSuite) {
        let entries = (0..<5).map { index in
            RecentCaptureEntry(id: UUID(), kind: .screenshot, createdAt: Date(timeIntervalSince1970: Double(index)),
                               screenshotName: nil, recordingPath: nil, thumbnailName: nil,
                               scale: nil, anchorX: nil, anchorY: nil, anchorWidth: nil, anchorHeight: nil)
        }
        let ids = entries.map(\.id)
        var selection = RecentCaptureSelection()
        selection.extend(to: ids[4], in: ids)
        suite.expect(selection.ids == [ids[4]], "shift-click without an anchor selects the clicked capture")
        selection.toggle(ids[2])
        selection.extend(to: ids[0], in: ids)
        suite.expect(selection.ids == [ids[0], ids[1], ids[2], ids[4]],
                     "shift-click adds a backwards range and keeps existing disjoint captures")
        selection.toggle(ids[1])
        suite.expect(selection.entriesToDrag(from: ids[4], in: entries).map(\.id) == [ids[0], ids[2], ids[4]],
                     "dragging a selected capture carries the selection in display order")
        suite.expect(selection.entriesToDrag(from: ids[3], in: entries).map(\.id) == [ids[3]],
                     "dragging an unselected capture carries only that capture")

        let remaining = Array(entries.dropFirst(2))
        let remainingIDs = remaining.map(\.id)
        suite.expect(selection.entriesToDrag(from: ids[4], in: remaining).isEmpty,
                     "a history change before the selection refresh cannot silently shrink a drag")
        let selected = selection.entriesToDrag(from: ids[4], in: entries)
        let complete = RecentCaptureDrag.payloads(for: selected) { $0.id }
        suite.expect(complete == [ids[0], ids[2], ids[4]], "all prepared files keep their history order")
        var attempted: [UUID] = []
        let missing = RecentCaptureDrag.payloads(for: selected) { entry -> UUID? in
            attempted.append(entry.id)
            return entry.id == ids[2] ? nil : entry.id
        }
        suite.expect(missing.isEmpty && attempted == [ids[0], ids[2]],
                     "a missing file discards earlier payloads and stops preparing the remaining files")
        selection.retain(remainingIDs)
        suite.expect(selection.ids == [ids[2], ids[4]], "a history update drops evicted selections")
        suite.expect(selection.entriesToDrag(from: ids[0], in: remaining).isEmpty,
                     "a drag cannot start from a capture removed from history")
        selection.extend(to: ids[3], in: remainingIDs)
        suite.expect(selection.ids == Set(remainingIDs), "shift-click still works after the anchor is evicted")
    }
}
