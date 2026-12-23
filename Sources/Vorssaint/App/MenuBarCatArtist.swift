// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Draws the menu bar cat: any pose, any cat type, any color. The eyes are
/// cut through to whatever is behind, so they read on every menu bar.
struct MenuBarCatArtist: Hashable {
    /// How far along the curve a pose describes the tail reaches. The pose
    /// says where the tail goes, this how long it is.
    private static let tailLength: CGFloat = 0.78
    /// The room it takes behind the cat.
    static let tailRoom: CGFloat = 3
    private static let bodyWidth: CGFloat = 30
    /// The space the cat has in the menu bar, as tall as the other readings.
    static let canvas = CGSize(width: tailRoom + bodyWidth, height: 20)

    let type: MenuBarCatType
    private let build: Build
    private let coat: Coat

    /// - Parameter ink: The color the menu bar writes with, used while the
    ///   look has no color of its own.
    init(look: MenuBarCatLook, ink: ColorValue) {
        type = look.type
        build = Build(look.type)
        coat = look.color.map(Coat.init(tint:)) ?? Coat(ink: ink)
    }

    /// Equal artists draw equal cats. The build comes with the type.
    static func == (left: MenuBarCatArtist, right: MenuBarCatArtist) -> Bool {
        left.type == right.type && left.coat == right.coat
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(type)
        hasher.combine(coat)
    }

    func image(of pose: MenuBarCatPose, scale: CGFloat) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: Int((Self.canvas.width * scale).rounded(.up)),
                                      height: Int((Self.canvas.height * scale).rounded(.up)),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        draw(pose, in: context)
        return context.makeImage()
    }

    func draw(_ pose: MenuBarCatPose, in context: CGContext) {
        context.translateBy(x: Self.tailRoom, y: 0)
        defer { context.translateBy(x: -Self.tailRoom, y: 0) }
        context.saveGState()
        // Seen from the front or behind a cat is about a third as wide as it
        // is long.
        let width = max(0.35, abs(pose.facing)) * (pose.facing < 0 ? -1 : 1)
        context.translateBy(x: Self.bodyWidth / 2, y: 0)
        context.scaleBy(x: width, y: 1)
        context.translateBy(x: -Self.bodyWidth / 2, y: 0)
        // The legs on the far side stand a shade back.
        let farShade: CGFloat = 0.6
        drawLeg(Limb(root: pose.hip + MenuBarCatPose.Root.farHind, leg: pose.farHind), opacity: farShade, in: context)
        drawLeg(Limb(root: pose.chest + MenuBarCatPose.Root.farFront, leg: pose.farFront), opacity: farShade, in: context)
        drawTail(of: pose, in: context)
        drawBody(of: pose, in: context)
        drawLeg(Limb(root: pose.hip + MenuBarCatPose.Root.nearHind, leg: pose.nearHind), in: context)
        let nearFront = Limb(root: pose.chest + MenuBarCatPose.Root.nearFront, leg: pose.nearFront)
        if !pose.pawAtFace { drawLeg(nearFront, in: context) }
        drawHead(of: pose, in: context)
        if pose.pawAtFace {
            let around = nearFront.shapes(width: build.legWidth + Self.gap)
            for shape in [around.leg, around.thigh, around.paw] { erase(shape, in: context) }
            drawLeg(nearFront, in: context)
            // The shoulder closes the cut the erased edge left in the chest.
            fill(.disc(pose.chest, 2.4), fur, in: context)
        }
        context.restoreGState()
        for prop in pose.props { draw(prop, in: context) }
    }

    // MARK: - Looks

    /// What sets one cat type's shape apart from another's.
    private struct Build {
        enum Tail { case whip(CGFloat), plume, stub }

        var girth: CGFloat = 1
        var legWidth: CGFloat = 2.2
        var skull = CGSize(width: 8.4, height: 7.4)
        var ear = CGSize(width: 3.2, height: 3)
        var tail = Tail.whip(1)
        /// A ruff, cheeks and ear tufts.
        var isShaggy = false

        init(_ type: MenuBarCatType) {
            switch type {
            case .shorthair, .tabby, .tuxedo: break
            case .siamese:
                girth = 0.86
                legWidth = 1.9
                skull = CGSize(width: 7.8, height: 7)
                ear = CGSize(width: 3.8, height: 3.7)
                tail = .whip(0.8)
            case .longhair:
                girth = 1.12
                skull.width = 9
                ear.height = 2.5
                tail = .plume
                isShaggy = true
            case .bobtail: tail = .stub
            }
        }
    }

    private struct Coat: Hashable {
        let main, dark, light: ColorValue

        /// Shades of a chosen color.
        init(tint: ColorValue) {
            main = tint
            dark = tint.mixed(with: ColorValue(red: 0, green: 0, blue: 0), 0.5)
            light = tint.mixed(with: ColorValue(red: 1, green: 1, blue: 1), 0.8)
        }

        /// The menu bar has one color, black or white, so the markings are
        /// that color let through by half.
        init(ink: ColorValue) {
            main = ink
            dark = ink.faded(0.5)
            light = ink.faded(0.5)
        }
    }

    /// A Siamese is pale with its color at the points: face, ears, paws, tail.
    private var fur: ColorValue { type == .siamese ? coat.light : coat.main }
    private var points: ColorValue { coat.main }
    private var socks: ColorValue? {
        switch type {
        case .siamese: return points
        case .tuxedo: return coat.light
        default: return nil
        }
    }

    /// The hairline left open between the head and what is behind it. Without
    /// it a cat of one color has no face at this size.
    private static let gap: CGFloat = 1.1

    // MARK: - Body

    private struct Limb {
        let root: CGPoint
        let paw: CGPoint
        private let bend: CGFloat

        init(root: CGPoint, leg: MenuBarCatPose.Leg) {
            self.root = root
            paw = leg.paw
            bend = leg.bend
        }

        /// Thick where the muscles are, thin below the joint, and a paw that
        /// points forward.
        /// Separate shapes on top of each other: joining them into one outline
        /// takes ten times as long as filling them.
        func shapes(width: CGFloat) -> (leg: CGPath, thigh: CGPath, paw: CGPath) {
            let across = CGPoint(x: paw.x - root.x, y: paw.y - root.y)
            let length = max(0.1, hypot(across.x, across.y))
            let joint = CGPoint.mix(root, paw, 0.5) + CGPoint(x: across.y / length * bend, y: -across.x / length * bend)
            let upper = CGMutablePath(), whole = CGMutablePath()
            upper.move(to: root)
            upper.addLine(to: .mix(root, joint, 0.8))
            whole.move(to: root)
            whole.addArc(tangent1End: joint, tangent2End: paw, radius: 1.4)
            whole.addLine(to: paw)
            return (whole.stroked(width * 0.92), upper.stroked(width * 1.2),
                    .oval(CGPoint(x: paw.x + 0.3, y: paw.y), width * 0.62, width * 0.48))
        }
    }

    private func drawLeg(_ limb: Limb, opacity: CGFloat = 1, in context: CGContext) {
        let shapes = limb.shapes(width: build.legWidth)
        fill(shapes.leg, fur.faded(opacity), in: context)
        fill(shapes.thigh, fur.faded(opacity), in: context)
        if let socks {
            clip(to: shapes.leg, in: context) { fill(.disc(limb.paw, 1.7), socks.faded(opacity), in: context) }
        }
        fill(shapes.paw, (socks ?? fur).faded(opacity), in: context)
    }

    private func drawTail(of pose: MenuBarCatPose, in context: CGContext) {
        let root = CGPoint(x: pose.hip.x - pose.haunch * 0.72, y: pose.hip.y + 0.9)
        let color = type == .siamese ? points : fur
        if case .stub = build.tail {
            fill(.disc(CGPoint(x: root.x - 0.9, y: root.y + 1), 1.65), color, in: context)
            return
        }
        // Out of the body in the direction the back has there.
        let length = max(0.1, hypot(pose.hip.x - pose.chest.x, pose.hip.y - pose.chest.y))
        let out = CGPoint(x: root.x + (pose.hip.x - pose.chest.x) / length * 3,
                          y: root.y + (pose.hip.y - pose.chest.y) / length * 3)
        let steps = 32
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps), along = t * Self.tailLength
            let place = CGPoint.mix(.curve(root, out, pose.tailMiddle, along),
                                    .curve(out, pose.tailMiddle, pose.tailTip, along), along)
            let radius: CGFloat
            switch build.tail {
            case .plume: radius = 0.9 + 1.35 * sin(.pi * min(1, t * 0.9 + 0.08))
            case let .whip(width): radius = width - 0.12 * t
            case .stub: radius = 0
            }
            let ringed = type == .tabby && step % 9 > 5
            // The poses are made for a slim tail. A bushy one stays inside too.
            let inside = CGPoint(x: max(place.x, radius - Self.tailRoom), y: place.y)
            fill(.disc(inside, radius), ringed ? coat.dark : color, in: context)
        }
    }

    private func drawBody(of pose: MenuBarCatPose, in context: CGContext) {
        let back = CGPoint(x: (pose.hip.x + pose.chest.x) / 2, y: (pose.hip.y + pose.chest.y) / 2 + pose.arch * 2)
        let spine = CGMutablePath()
        spine.move(to: pose.hip)
        spine.addQuadCurve(to: pose.chest, control: back)
        let neck = CGMutablePath()
        neck.move(to: pose.chest)
        neck.addLine(to: .mix(pose.chest, pose.head, 0.7))
        // The chest is deeper than the back, not higher.
        var body = spine.stroked(5.9 * build.girth)
            .union(.disc(pose.hip, pose.haunch * build.girth))
            .union(.disc(CGPoint(x: pose.chest.x + 0.2, y: pose.chest.y - 0.5), 3 * build.girth))
            .union(neck.stroked(4.6 * build.girth))
        if build.isShaggy { body = body.union(ruff(of: pose)) }
        fill(body, fur, in: context)
        clip(to: body, in: context) {
            switch type {
            case .tabby: drawStripes(from: pose.hip, over: back, to: pose.chest, in: context)
            case .tuxedo:
                fill(.oval(CGPoint(x: pose.chest.x + 2.4, y: pose.chest.y - 1.4), 2.7, 3), coat.light, in: context)
            case .bobtail:
                fill(.oval(CGPoint(x: pose.hip.x + 0.2, y: pose.hip.y + 2), 3, 2.4), coat.dark, in: context)
                fill(.oval(CGPoint(x: pose.chest.x - 0.8, y: pose.chest.y + 2.4), 1.9, 1.5), coat.light, in: context)
            case .shorthair, .siamese, .longhair: break
            }
        }
    }

    /// Stripes across the back, as many as its present length has room for.
    private func drawStripes(from hip: CGPoint, over back: CGPoint, to chest: CGPoint, in context: CGContext) {
        let length = max(0.1, hypot(chest.x - hip.x, chest.y - hip.y))
        let up = CGPoint(x: -(chest.y - hip.y) / length, y: (chest.x - hip.x) / length)
        let count = max(2, Int(length / 2.1))
        for index in 0..<count {
            let middle = CGPoint.curve(hip, back, chest, (CGFloat(index) + 0.35) / CGFloat(count))
            let stripe = CGMutablePath()
            stripe.move(to: CGPoint(x: middle.x + up.x * 4, y: middle.y + up.y * 4))
            stripe.addQuadCurve(to: CGPoint(x: middle.x - up.x * 0.6 - 0.4, y: middle.y - up.y * 0.6),
                                control: CGPoint(x: middle.x + up.x * 1.6 - 0.9, y: middle.y + up.y * 1.6))
            fill(stripe.stroked(0.95), coat.dark, in: context)
        }
    }

    private func ruff(of pose: MenuBarCatPose) -> CGPath {
        let center = CGPoint(x: .mix(pose.chest.x, pose.head.x, 0.35), y: .mix(pose.chest.y, pose.head.y, 0.2))
        func edge(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
        return stride(from: CGFloat(-1.9), through: -0.1, by: 0.45).reduce(CGPath.disc(center, 3.2)) { ruff, angle in
            ruff.union(.polygon([edge(angle, 4.4), edge(angle - 0.45, 2.9), edge(angle + 0.45, 2.9)]))
        }
    }

    // MARK: - Head

    private func drawHead(of pose: MenuBarCatPose, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: pose.head.x, y: pose.head.y)
        context.rotate(by: pose.tilt)
        let halfWidth = build.skull.width / 2, halfHeight = build.skull.height / 2
        let sides: [CGFloat] = [-1, 1]
        var skull = CGPath.oval(.zero, halfWidth, halfHeight)
        if build.isShaggy {
            for side in sides {
                skull = skull.union(.polygon([CGPoint(x: side * 3.6, y: 0.8), CGPoint(x: side * 5.4, y: -1.9),
                                              CGPoint(x: side * 2.2, y: -3)]))
            }
        }
        erase(skull.stroked(Self.gap), in: context)
        for side in sides {
            let middle = side * halfWidth * 0.58
            let tip = CGPoint(x: middle + side * 0.75 - pose.ears * 1.2,
                              y: halfHeight * 0.62 + build.ear.height - pose.ears * 0.6)
            let ear = CGPath.polygon([CGPoint(x: middle - build.ear.width / 2, y: halfHeight * 0.55), tip,
                                      CGPoint(x: middle + build.ear.width / 2, y: halfHeight * 0.4)])
            let patched = type == .bobtail && side < 0
            let color = type == .siamese ? points : patched ? coat.dark : fur
            fill(ear.union(ear.stroked(0.7)), color, in: context)
            if build.isShaggy {
                let tuft = CGMutablePath()
                tuft.move(to: tip)
                tuft.addLine(to: CGPoint(x: tip.x + side * 0.45, y: tip.y + 1))
                fill(tuft.stroked(0.55), color, in: context)
            }
        }
        fill(skull, fur, in: context)
        clip(to: skull, in: context) { drawFaceMarkings(top: halfHeight, in: context) }
        drawFace(of: pose, in: context)
    }

    private func drawFaceMarkings(top: CGFloat, in context: CGContext) {
        switch type {
        case .tabby:
            for x in [-1.25, 0, 1.25] as [CGFloat] {
                let stripe = CGMutablePath()
                stripe.move(to: CGPoint(x: x, y: top))
                stripe.addLine(to: CGPoint(x: x * 0.8, y: top * 0.52))
                fill(stripe.stroked(0.7), coat.dark, in: context)
            }
        case .tuxedo: fill(.oval(CGPoint(x: 0.6, y: -3), 2.5, 2.2), coat.light, in: context)
        case .siamese: fill(.oval(CGPoint(x: 0.7, y: -1), 2.9, 2.4), points, in: context)
        case .bobtail:
            fill(.oval(CGPoint(x: -2.8, y: 2.6), 2.8, 2.6), coat.dark, in: context)
            fill(.disc(CGPoint(x: 3.1, y: 3), 1.7), coat.light, in: context)
        case .shorthair, .longhair: break
        }
    }

    private func drawFace(of pose: MenuBarCatPose, in context: CGContext) {
        // The face sits a little to the side the cat is going.
        let middle: CGFloat = 0.7
        for side in [-1, 1] as [CGFloat] {
            let eye = CGPoint(x: middle + side * 1.65 + pose.gaze.x * 0.8, y: 0.1 + pose.gaze.y * 0.7)
            if pose.eyes > 0.25 {
                erase(.oval(eye, 0.85, 1.2 * pose.eyes), in: context)
            } else {
                let lid = CGMutablePath()
                lid.move(to: CGPoint(x: eye.x - 0.95, y: eye.y + 0.15))
                lid.addQuadCurve(to: CGPoint(x: eye.x + 0.95, y: eye.y + 0.15), control: CGPoint(x: eye.x, y: eye.y - 1))
                erase(lid.stroked(0.6), in: context)
            }
        }
        if pose.mouth > 0.05 {
            erase(.oval(CGPoint(x: middle, y: -1.75 - 0.35 * pose.mouth), 0.95, 0.85 * pose.mouth), in: context)
        }
    }

    // MARK: - Props

    private func draw(_ prop: MenuBarCatPose.Prop, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: prop.at.x, y: prop.at.y)
        context.rotate(by: prop.turn)
        // Faded as a whole, so the cat shows through and not a hole in it.
        context.setAlpha(prop.opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        let color = coat.main, size = prop.size
        switch prop.kind {
        case .snore:
            let letter = CGMutablePath()
            letter.addLines(between: [CGPoint(x: 0, y: size), CGPoint(x: size, y: size), .zero, CGPoint(x: size, y: 0)])
            fill(letter.stroked(max(0.7, size * 0.28)), color, in: context)
        case .fly:
            for side in [-1, 1] as [CGFloat] {
                fill(.oval(CGPoint(x: side * 0.95 * size, y: 0.8 * size), 0.75 * size, 0.45 * size),
                     color.faded(0.55), in: context)
            }
            fill(.oval(.zero, 0.8 * size, 0.65 * size), color, in: context)
        case let .bird(wings):
            fill(.polygon([CGPoint(x: -1, y: 0.7), CGPoint(x: -3.2, y: 0.9), CGPoint(x: -1, y: -0.5)]), color, in: context)
            fill(.oval(.zero, 1.6, 1.15), color, in: context)
            fill(.disc(CGPoint(x: 1.3, y: 1.1), 0.95), color, in: context)
            fill(.polygon([CGPoint(x: 2, y: 1.5), CGPoint(x: 3.1, y: 1), CGPoint(x: 2, y: 0.7)]), color, in: context)
            if wings != 0 {
                fill(.polygon([CGPoint(x: -0.9, y: 0.3), CGPoint(x: -1.5, y: 0.3 + 3 * wings), CGPoint(x: 0.9, y: 0.3)]),
                     color.faded(0.7), in: context)
            }
        case .cup:
            fill(CGPath.oval(CGPoint(x: 1.75, y: 1.75), 0.85, 0.85).stroked(0.6), color, in: context)
            fill(.polygon([CGPoint(x: -1.5, y: 3.4), CGPoint(x: 1.5, y: 3.4), CGPoint(x: 1.1, y: 0),
                           CGPoint(x: -1.1, y: 0)]), color, in: context)
        }
    }

    // MARK: - Ink

    /// Replaces what is there, so a see-through marking does not add up with
    /// the fur under it.
    private func fill(_ path: CGPath, _ color: ColorValue, in context: CGContext) {
        context.setBlendMode(.copy)
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
    }

    private func erase(_ path: CGPath, in context: CGContext) {
        context.setBlendMode(.clear)
        context.addPath(path)
        context.fillPath()
    }

    private func clip(to path: CGPath, in context: CGContext, _ draw: () -> Void) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        draw()
        context.restoreGState()
    }
}

private extension CGPath {
    static func oval(_ center: CGPoint, _ halfWidth: CGFloat, _ halfHeight: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - halfWidth, y: center.y - halfHeight,
                                 width: 2 * halfWidth, height: 2 * halfHeight), transform: nil)
    }

    static func disc(_ center: CGPoint, _ radius: CGFloat) -> CGPath { oval(center, radius, radius) }

    static func polygon(_ corners: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        return path.normalized()
    }

    func stroked(_ width: CGFloat) -> CGPath {
        copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}

private extension CGPoint {
    /// A point on the quadratic curve from `start` to `end`.
    static func curve(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint, _ t: CGFloat) -> CGPoint {
        .mix(.mix(start, control, t), .mix(control, end, t), t)
    }
}

private extension ColorValue {
    func mixed(with other: ColorValue, _ share: Double) -> ColorValue {
        ColorValue(red: red + (other.red - red) * share, green: green + (other.green - green) * share,
                   blue: blue + (other.blue - blue) * share, alpha: alpha)
    }

    func faded(_ opacity: CGFloat) -> ColorValue {
        ColorValue(red: red, green: green, blue: blue, alpha: alpha * Double(opacity))
    }
}
