// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// One active display as the arrangement editor draws and moves it. Frames are
/// in the global display space Core Graphics uses: points, with the main
/// display's top-left corner at the origin and y growing downward.
struct ArrangedDisplay: Equatable, Identifiable {
    let id: CGDirectDisplayID
    let name: String
    var frame: CGRect
    let isMain: Bool
    /// A Mac's own screen, drawn as a laptop rather than a monitor.
    var isBuiltIn = false
}

/// A side of the main display a secondary display can sit against.
enum DisplaySide: CaseIterable {
    case left, right, above, below
}

/// Why the editor cannot arrange the displays it sees, if it cannot.
enum DisplayArrangementAvailability: Equatable {
    case available
    /// Fewer than two extended displays leave nothing to arrange.
    case singleDisplay
    /// A mirror set has no positions of its own to change.
    case mirrored
}

/// The displays and where they sit, either as macOS reports them or as a
/// draft the person is editing. Only secondary displays move: the main
/// display anchors the global space, so moving it would move every other one.
struct DisplayArrangement: Equatable {
    var displays: [ArrangedDisplay]
    var mirrored = false

    var availability: DisplayArrangementAvailability {
        if mirrored { return .mirrored }
        return displays.count < 2 ? .singleDisplay : .available
    }

    var bounds: CGRect {
        displays.dropFirst().reduce(displays.first?.frame ?? .zero) { $0.union($1.frame) }
    }

    /// Everywhere a secondary display may be dragged: up to its own size
    /// past the other displays on every side, so it can reach any place
    /// beside any of them, however many there are.
    func reach(of id: CGDirectDisplayID) -> CGRect {
        guard let size = display(id)?.frame.size else { return bounds }
        let others = displays.filter { $0.id != id }.map(\.frame)
        guard let first = others.first else { return bounds }
        return others.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -size.width, dy: -size.height)
    }

    func display(_ id: CGDirectDisplayID) -> ArrangedDisplay? { displays.first { $0.id == id } }

    /// Whether `other` has the same displays at the same sizes, so a draft
    /// made from one can be applied to the other.
    func hasSameDisplays(as other: Self) -> Bool {
        guard mirrored == other.mirrored, displays.count == other.displays.count else { return false }
        return displays.allSatisfy { display in
            other.display(display.id).map { $0.frame.size == display.frame.size && $0.isMain == display.isMain } ?? false
        }
    }

    /// The same displays at the same positions.
    func matches(_ other: Self) -> Bool {
        hasSameDisplays(as: other) && displays.allSatisfy { other.display($0.id)?.frame.origin == $0.frame.origin }
    }

    /// A secondary display and the origin a draft gives it.
    struct Move: Equatable {
        let id: CGDirectDisplayID
        let origin: CGPoint
    }

    /// The secondary displays this draft puts somewhere other than `current`
    /// has them.
    func moves(from current: Self) -> [Move] {
        displays.filter { display in
            !display.isMain && current.display(display.id)?.frame.origin != display.frame.origin
        }.map { Move(id: $0.id, origin: $0.frame.origin) }
    }

    /// Which side of the main display a secondary display sits against,
    /// touching it, or nil when it touches only other secondary displays.
    func side(of id: CGDirectDisplayID) -> DisplaySide? {
        guard let main = displays.first(where: \.isMain)?.frame, let display = display(id), !display.isMain,
              Self.touches(display.frame, main) else { return nil }
        return Self.side(of: display.frame, from: main)
    }

    /// The side of `main` a frame lies beyond, the horizontal sides first,
    /// or nil when it overlaps the main display's span both ways.
    static func side(of frame: CGRect, from main: CGRect) -> DisplaySide? {
        if frame.maxX <= main.minX { return .left }
        if frame.minX >= main.maxX { return .right }
        if frame.maxY <= main.minY { return .above }
        if frame.minY >= main.maxY { return .below }
        return nil
    }

    /// Puts a secondary display against `side` of the main display, centered
    /// along it, and moves the others the way a row of displays would: the
    /// ones beyond it on the side it leaves close the gap, and the ones on
    /// the new side make room. A display already against that side stays.
    /// Where that cannot give a valid arrangement, the displays in the way
    /// move to the nearest place they can, and failing that the display goes
    /// as near to that side as it can.
    mutating func place(_ id: CGDirectDisplayID, _ side: DisplaySide) {
        guard self.side(of: id) != side, let main = displays.first(where: \.isMain)?.frame,
              let index = displays.firstIndex(where: { $0.id == id }), !displays[index].isMain else { return }
        let selected = displays[index].frame
        func extent(_ side: DisplaySide) -> CGFloat {
            side == .left || side == .right ? selected.width : selected.height
        }
        func shift(_ frame: inout CGRect, _ side: DisplaySide, outward: Bool) {
            let distance = outward ? extent(side) : -extent(side)
            switch side {
            case .left: frame.origin.x -= distance
            case .right: frame.origin.x += distance
            case .above: frame.origin.y -= distance
            case .below: frame.origin.y += distance
            }
        }
        func beyond(_ frame: CGRect, _ side: DisplaySide) -> Bool {
            switch side {
            case .left: return frame.minX < selected.minX
            case .right: return frame.maxX > selected.maxX
            case .above: return frame.minY < selected.minY
            case .below: return frame.maxY > selected.maxY
            }
        }
        let size = selected.size
        let target: CGPoint
        switch side {
        case .left: target = CGPoint(x: main.minX - size.width, y: main.midY - size.height / 2)
        case .right: target = CGPoint(x: main.maxX, y: main.midY - size.height / 2)
        case .above: target = CGPoint(x: main.midX - size.width / 2, y: main.minY - size.height)
        case .below: target = CGPoint(x: main.midX - size.width / 2, y: main.maxY)
        }
        var next = self
        let others = displays.indices.filter { $0 != index && !displays[$0].isMain }
        if let source = Self.side(of: selected, from: main) {
            for other in others where Self.side(of: displays[other].frame, from: main) == source
                && beyond(displays[other].frame, source) {
                shift(&next.displays[other].frame, source, outward: false)
            }
        }
        for other in others where Self.side(of: next.displays[other].frame, from: main) == side {
            shift(&next.displays[other].frame, side, outward: true)
        }
        next.displays[index].frame.origin = CGPoint(x: target.x.rounded(), y: target.y.rounded())
        if !next.isValid {
            // The others settle, nearest the main display first, where they
            // can sit beside the displays already placed.
            let order = others.sorted {
                hypot(next.displays[$0].frame.midX - main.midX, next.displays[$0].frame.midY - main.midY)
                    < hypot(next.displays[$1].frame.midX - main.midX, next.displays[$1].frame.midY - main.midY)
            }
            for other in order {
                next.move(next.displays[other].id, toward: next.displays[other].frame.origin)
            }
        }
        if next.isValid && next.side(of: id) == side {
            self = next
        } else {
            move(id, toward: CGPoint(x: target.x.rounded(), y: target.y.rounded()))
        }
    }

    /// No display overlaps another, and every one is joined to the rest.
    var isValid: Bool {
        let frames = displays.map(\.frame)
        for (offset, frame) in frames.enumerated()
        where frames.dropFirst(offset + 1).contains(where: { Self.overlaps($0, frame) }) { return false }
        return Self.joined(frames)
    }

    /// Moves a secondary display as close to `origin` as it can sit: touching
    /// at least one other display along a shared edge and overlapping none,
    /// as macOS requires, with every display still joined to the rest. A
    /// display that joins two others to the arrangement stays where it can
    /// keep joining them. Within `snapDistance` its edges or center align
    /// with the display it touches. The main display does not move.
    mutating func move(_ id: CGDirectDisplayID, toward origin: CGPoint, snapDistance: CGFloat = 0) {
        guard let index = displays.firstIndex(where: { $0.id == id }), !displays[index].isMain else { return }
        let size = displays[index].frame.size
        let others = displays.filter { $0.id != id }.map(\.frame)
        guard !others.isEmpty else { return }
        let requested = CGRect(origin: origin, size: size)
        var best: (frame: CGRect, distance: CGFloat)?
        for anchor in others {
            for frame in Self.placements(of: requested, beside: anchor, snapDistance: snapDistance)
            where !others.contains(where: { Self.overlaps($0, frame) }) && Self.joined(others + [frame]) {
                let distance = hypot(frame.minX - origin.x, frame.minY - origin.y)
                if best == nil || distance < best!.distance { best = (frame, distance) }
            }
        }
        if let best { displays[index].frame = best.frame }
    }

    /// The four places `frame` can sit against `anchor`, each sharing at least
    /// a point of edge, with the cross axis kept as requested unless an
    /// alignment is within reach.
    static func placements(of frame: CGRect, beside anchor: CGRect, snapDistance: CGFloat) -> [CGRect] {
        let size = frame.size
        func cross(_ requested: CGFloat, length: CGFloat, anchorMin: CGFloat, anchorMax: CGFloat) -> CGFloat {
            let aligned = [anchorMin, anchorMax - length, (anchorMin + anchorMax - length) / 2]
            let snapped = aligned.min { abs($0 - requested) < abs($1 - requested) }
                .flatMap { abs($0 - requested) <= snapDistance ? $0 : nil } ?? requested
            // Leave at least one point of shared edge.
            return min(max(snapped, anchorMin - length + 1), anchorMax - 1).rounded()
        }
        let y = cross(frame.minY, length: size.height, anchorMin: anchor.minY, anchorMax: anchor.maxY)
        let x = cross(frame.minX, length: size.width, anchorMin: anchor.minX, anchorMax: anchor.maxX)
        return [
            CGRect(origin: CGPoint(x: anchor.minX - size.width, y: y), size: size),
            CGRect(origin: CGPoint(x: anchor.maxX, y: y), size: size),
            CGRect(origin: CGPoint(x: x, y: anchor.minY - size.height), size: size),
            CGRect(origin: CGPoint(x: x, y: anchor.maxY), size: size),
        ]
    }

    /// Whether two displays share a stretch of edge, as macOS needs them to;
    /// meeting at a corner alone does not count.
    static func touches(_ a: CGRect, _ b: CGRect) -> Bool {
        let sideBySide = (a.maxX == b.minX || b.maxX == a.minX) && a.minY < b.maxY && b.minY < a.maxY
        let stacked = (a.maxY == b.minY || b.maxY == a.minY) && a.minX < b.maxX && b.minX < a.maxX
        return sideBySide || stacked
    }

    /// Whether every display reaches every other through displays that touch.
    static func joined(_ frames: [CGRect]) -> Bool {
        guard !frames.isEmpty else { return true }
        var reached: Set<Int> = [0], pending = [0]
        while let index = pending.popLast() {
            for other in frames.indices where !reached.contains(other) && touches(frames[index], frames[other]) {
                reached.insert(other)
                pending.append(other)
            }
        }
        return reached.count == frames.count
    }

    /// Displays that only share an edge do not overlap.
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }
}

/// How the editor fits the global display space into its canvas. The editor
/// holds one fit for the length of a drag, so the displays do not rescale
/// under the pointer as the arrangement's bounds change.
struct DisplayArrangementFit: Equatable {
    let scale: CGFloat
    /// The global point drawn at the canvas's top-left corner.
    let origin: CGPoint

    init(bounds: CGRect, in size: CGSize, inset: CGFloat) {
        let width = max(size.width - inset * 2, 1), height = max(size.height - inset * 2, 1)
        let scale = bounds.width > 0 && bounds.height > 0 ? min(width / bounds.width, height / bounds.height) : 1
        self.scale = scale
        origin = CGPoint(x: bounds.midX - size.width / 2 / scale, y: bounds.midY - size.height / 2 / scale)
    }

    func rect(_ frame: CGRect) -> CGRect {
        CGRect(x: (frame.minX - origin.x) * scale, y: (frame.minY - origin.y) * scale,
               width: frame.width * scale, height: frame.height * scale)
    }

    /// The global distance a pointer movement in the canvas covers.
    func distance(_ translation: CGSize) -> CGSize {
        CGSize(width: translation.width / scale, height: translation.height / scale)
    }
}

/// How far the canvas zooms out while a drag carries a display past its
/// edge, and where the zoomed content shifts so the display stays in view.
/// The canvas otherwise draws the displays as large as they fit.
struct DisplayArrangementZoom: Equatable {
    var scale: CGFloat = 1
    var shift: CGSize = .zero

    /// The scale that fits `region`, in canvas points, inside the canvas.
    static func scale(fitting region: CGRect, in canvas: CGSize, inset: CGFloat) -> CGFloat {
        guard region.width > 0, region.height > 0 else { return 1 }
        return min(1, (canvas.width - inset * 2) / region.width, (canvas.height - inset * 2) / region.height)
    }

    /// Zooms about the canvas's center by `scale`, then moves `region` only as
    /// far as it takes to bring it inside the canvas's inset edges.
    init(scale: CGFloat, region: CGRect, canvas: CGSize, inset: CGFloat) {
        self.scale = scale
        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        func axis(_ low: CGFloat, _ high: CGFloat, _ center: CGFloat, _ length: CGFloat) -> CGFloat {
            let low = center + (low - center) * scale, high = center + (high - center) * scale
            let start = inset, end = length - inset
            if high - low > end - start { return (start + end) / 2 - (low + high) / 2 }
            if low < start { return start - low }
            if high > end { return end - high }
            return 0
        }
        shift = CGSize(width: axis(region.minX, region.maxX, center.x, canvas.width),
                       height: axis(region.minY, region.maxY, center.y, canvas.height))
    }

    init() {}
}
