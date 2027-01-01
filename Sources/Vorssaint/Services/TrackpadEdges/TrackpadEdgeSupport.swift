// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One finger (or palm) in a contact frame. Positions are fractions of the
/// surface with the origin at its bottom left.
struct TrackpadContact: Equatable {
    var id: Int32
    var x: Double
    var y: Double
    /// Firmly down. A contact the sensor still sees but no longer feels is
    /// kept without being followed, since it often comes straight back.
    var pressed = true
    /// Long axis of the contact ellipse, and how much of the sensor it covers.
    var length: Double = 0
    var weight: Double = 0
}

/// The surface in millimetres, so a gesture takes the same travel on every pad.
struct TrackpadSurface: Equatable {
    var width: Double
    var height: Double

    /// Used when a pad does not report its size.
    static let typical = TrackpadSurface(width: 156, height: 98)
    /// Touch mice report through the same framework. Every trackpad is wider.
    static let narrowestTrackpad = 90.0
}

/// The two sliders. In the top layout, leading is the left half of the edge.
enum TrackpadSlider: String, Codable, CaseIterable, Identifiable {
    case leading, trailing
    var id: String { rawValue }
}

enum TrackpadSliderLayout: String, Codable, CaseIterable, Identifiable {
    case sides, top
    var id: String { rawValue }
}

enum TrackpadLevel: String, Codable, CaseIterable, Identifiable {
    case brightness, volume, keyboardLight, nothing
    var id: String { rawValue }
}

/// Sections that answer a double tap.
enum TrackpadSection: String, Codable, CaseIterable, Identifiable {
    case topLeft, topMiddle, topRight, bottomLeft, bottomMiddle, bottomRight
    var id: String { rawValue }

    var isTop: Bool { self == .topLeft || self == .topMiddle || self == .topRight }
}

enum TrackpadLevelStep: String, Codable, CaseIterable, Identifiable {
    case smooth, quarter, key
    var id: String { rawValue }

    /// Stops between silent and full.
    var count: Int {
        switch self {
        case .smooth: return 100
        case .quarter: return 64
        case .key: return 16
        }
    }
}

enum TrackpadHaptics: String, Codable, CaseIterable, Identifiable {
    case off, light, medium, strong
    var id: String { rawValue }
}

enum TrackpadLevelDisplay: String, Codable, CaseIterable, Identifiable {
    /// The Dynamic Island where it shows the level, the overlay otherwise.
    case standard
    /// A slim bar on the side of the screen that matches the slider.
    case bar
    case off
    var id: String { rawValue }
}

/// What a section runs. `payload` holds the Shortcuts name, the command or
/// the minutes. App, link, key and tool actions are radial menu items kept as
/// their own JSON, so this file needs nothing from the wheel.
struct TrackpadSectionAction: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case none, mute, playPause, missionControl, showDesktop, controlCenter
        case macShortcut, command, timer, item
        var id: String { rawValue }
    }

    var kind = Kind.none
    var payload = ""
    var item: Data?

    static let defaultMinutes = 5
    static let minuteRange = 1...180

    var minutes: Int {
        min(max(Int(payload) ?? Self.defaultMinutes, Self.minuteRange.lowerBound),
            Self.minuteRange.upperBound)
    }

    /// An action still missing its target stays in Settings but claims no taps.
    var isRunnable: Bool {
        switch kind {
        case .none: return false
        case .macShortcut, .command:
            return !payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .item: return item != nil
        default: return true
        }
    }
}

/// Everything the card can change, saved as one JSON value. Each field is read
/// on its own, so one unreadable choice never resets the others.
struct TrackpadEdgeSettings: Codable, Equatable {
    var layout = TrackpadSliderLayout.sides
    var leading = TrackpadLevel.brightness
    var trailing = TrackpadLevel.volume
    /// How much of a side edge, from the bottom, a slide may start on.
    var reach = 1.0
    /// Strip thickness as a share of the surface's width.
    var thickness = 0.08
    var sensitivity = 1.25
    var step = TrackpadLevelStep.smooth
    var fineWithModifiers = true
    var haptics = TrackpadHaptics.medium
    var display = TrackpadLevelDisplay.standard
    var ignoresTyping = true
    var needsModifier = false
    var holdsPointer = true
    var holdsScrolling = true
    /// Off until chosen: ordinary pointing often starts near the bottom.
    var trackSwipe = false
    var trackSwipeReversed = false
    var controlCenterSwipe = false
    var sections: [String: TrackpadSectionAction] = [
        TrackpadSection.topRight.rawValue: TrackpadSectionAction(kind: .mute),
    ]

    static let reaches = [1.0, 0.75, 0.5, 0.25]
    static let thicknessRange = 0.04...0.16
    static let sensitivityRange = 0.5...3.0

    init() {}

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let saved = try? box.decode(T.self, forKey: key) { value = saved }
        }
        read(.layout, &layout)
        read(.leading, &leading)
        read(.trailing, &trailing)
        read(.reach, &reach)
        read(.thickness, &thickness)
        read(.sensitivity, &sensitivity)
        read(.step, &step)
        read(.fineWithModifiers, &fineWithModifiers)
        read(.haptics, &haptics)
        read(.display, &display)
        read(.ignoresTyping, &ignoresTyping)
        read(.needsModifier, &needsModifier)
        read(.holdsPointer, &holdsPointer)
        read(.holdsScrolling, &holdsScrolling)
        read(.trackSwipe, &trackSwipe)
        read(.trackSwipeReversed, &trackSwipeReversed)
        read(.controlCenterSwipe, &controlCenterSwipe)
        // One action written by a newer version must not drop its neighbours.
        if let saved = try? box.decode([String: Lenient<TrackpadSectionAction>].self, forKey: .sections) {
            sections = saved.compactMapValues(\.value)
        }
        reach = Self.reaches.min { abs($0 - reach) < abs($1 - reach) } ?? 1
        thickness = Self.clamp(thickness, to: Self.thicknessRange, fallback: 0.08)
        sensitivity = Self.clamp(sensitivity, to: Self.sensitivityRange, fallback: 1.25)
    }

    static func decode(_ data: Data?) -> TrackpadEdgeSettings {
        guard let data else { return TrackpadEdgeSettings() }
        return (try? JSONDecoder().decode(TrackpadEdgeSettings.self, from: data)) ?? TrackpadEdgeSettings()
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// The form a settings file carries. A command runs with the user's
    /// rights, so its text stays on this Mac and its section waits for one.
    static func withoutCommands(_ data: Data) -> Data {
        var settings = decode(data)
        guard settings.sections.values.contains(where: { $0.kind == .command && !$0.payload.isEmpty })
        else { return data }
        settings.sections = settings.sections.mapValues {
            $0.kind == .command ? TrackpadSectionAction(kind: .command) : $0
        }
        return settings.encoded() ?? Data()
    }

    /// Puts this Mac's own commands back where a restored file left them out.
    static func keepingCommands(restored: Data, local: Data?) -> Data {
        var settings = decode(restored)
        let mine = decode(local).sections.filter { $0.value.kind == .command }
        let waiting = settings.sections.filter { $0.value.kind == .command && mine[$0.key] != nil }
        guard !waiting.isEmpty else { return restored }
        settings.sections.merge(mine.filter { waiting[$0.key] != nil }) { _, own in own }
        return settings.encoded() ?? restored
    }

    func level(for slider: TrackpadSlider) -> TrackpadLevel {
        slider == .leading ? leading : trailing
    }

    func action(for section: TrackpadSection) -> TrackpadSectionAction {
        sections[section.rawValue] ?? TrackpadSectionAction()
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
}

/// Where the sliders and sections sit. The recognizer and the drawing in
/// Settings both ask here, so what is drawn is what answers.
struct TrackpadEdgeMap: Equatable {
    struct Area: Equatable {
        var minX, minY, maxX, maxY: Double
        func contains(_ x: Double, _ y: Double) -> Bool {
            x >= minX && x <= maxX && y >= minY && y <= maxY
        }
    }

    var settings: TrackpadEdgeSettings
    var surface: TrackpadSurface

    static let cornerSide = 16.0
    static let middleWidth = 42.0
    static let middleDepth = 13.0
    /// Kept clear between the two halves of the top edge.
    static let topGap = 22.0
    static let trackStripDepth = 9.0
    static let pullStripDepth = 9.0

    func area(of slider: TrackpadSlider) -> Area {
        switch settings.layout {
        case .sides:
            return slider == .leading
                ? Area(minX: 0, minY: 0, maxX: settings.thickness, maxY: settings.reach)
                : Area(minX: 1 - settings.thickness, minY: 0, maxX: 1, maxY: settings.reach)
        case .top:
            let depth = min(settings.thickness * surface.width / surface.height, 0.3)
            let gap = Self.topGap / surface.width / 2
            return slider == .leading
                ? Area(minX: 0, minY: 1 - depth, maxX: 0.5 - gap, maxY: 1)
                : Area(minX: 0.5 + gap, minY: 1 - depth, maxX: 1, maxY: 1)
        }
    }

    func area(of section: TrackpadSection) -> Area {
        let cornerX = Self.cornerSide / surface.width
        let cornerY = Self.cornerSide / surface.height
        let depth = Self.middleDepth / surface.height
        let half = Self.middleWidth / surface.width / 2
        let low = section.isTop ? 1 - cornerY : 0
        let high = section.isTop ? 1 : cornerY
        switch section {
        case .topLeft, .bottomLeft: return Area(minX: 0, minY: low, maxX: cornerX, maxY: high)
        case .topRight, .bottomRight: return Area(minX: 1 - cornerX, minY: low, maxX: 1, maxY: high)
        case .topMiddle: return Area(minX: 0.5 - half, minY: 1 - depth, maxX: 0.5 + half, maxY: 1)
        case .bottomMiddle: return Area(minX: 0.5 - half, minY: 0, maxX: 0.5 + half, maxY: depth)
        }
    }

    func slider(at x: Double, _ y: Double) -> TrackpadSlider? {
        TrackpadSlider.allCases.first {
            settings.level(for: $0) != .nothing && area(of: $0).contains(x, y)
        }
    }

    func section(at x: Double, _ y: Double) -> TrackpadSection? {
        TrackpadSection.allCases.first {
            settings.action(for: $0).isRunnable && area(of: $0).contains(x, y)
        }
    }

    func inTrackStrip(_ y: Double) -> Bool {
        settings.trackSwipe && y * surface.height <= Self.trackStripDepth
    }

    func inPullStrip(_ y: Double) -> Bool {
        settings.controlCenterSwipe && (1 - y) * surface.height <= Self.pullStripDepth
    }
}

/// Reads contact frames from one trackpad and names the edge gestures in them.
///
/// Fingers that land together form a hand, and the hand moves as the average
/// of its fingers. A hand starts out undecided, holding every meaning its
/// landing spot allows, and movement or a lift settles on one of them. Nothing
/// the hand could still mean leaves it spent: it is ordinary pointing or
/// scrolling, and is ignored until it leaves the pad.
struct TrackpadEdgeRecognizer {
    enum Event: Equatable {
        case slideBegan(TrackpadSlider)
        /// Travel in millimetres since the last one: up, or right on the top edge.
        case slideMoved(TrackpadSlider, Double)
        case slideEnded(TrackpadSlider)
        /// A swipe along the bottom edge.
        case trackSwipe(right: Bool)
        case pulledDown
        case doubleTap(TrackpadSection)
    }

    enum Timing {
        /// Fingers landing this close together are one hand.
        static let together = 0.07
        static let tapLongest = 0.22
        static let betweenTaps = 0.38
        /// A finger still for this long is resting, not starting something.
        static let resting = 0.3
        /// How long a slide waits for a finger the sensor lost.
        static let regrip = 0.11
        /// Touches this soon after a key belong to a typing hand.
        static let afterKey = 0.6
        /// Tap to click reports its click shortly after the finger lifts.
        static let clickAfterTap = 0.3
    }

    enum Travel {
        static let slide = 1.3
        static let tap = 1.8
        static let undecided = 4.0
        static let track = 14.0
        static let pull = 11.0
        static let regrip = 14.0
    }

    /// Measured on one MacBook: fingertips reach 11 and a thumb 12. A resting
    /// palm passes 20, and the edge of a typing one is usually 14 or more.
    enum Palm {
        static let length = 14.0
        static let weight = 2.4
    }

    private struct Finger {
        var startX, startY, x, y: Double
        let landed: Double
        var lastPressed: Double
        var palm = false
    }

    private struct Meanings {
        var slider: TrackpadSlider?
        var track = false
        var pull = false
        /// One finger at the top, whose partner may still be landing.
        var awaitsPartner = false
        var section: TrackpadSection?
        var isEmpty: Bool { slider == nil && !track && !pull && !awaitsPartner && section == nil }
    }

    private struct Hand {
        var fingers: Set<Int32>
        let landed: Double
        var meanings: Meanings
    }

    private struct Slide {
        let slider: TrackpadSlider
        var fingers: Set<Int32>
        /// Where the hand last was, by finger, so one leaving never jumps the level.
        var last: [Int32: (x: Double, y: Double)]
        var lostAt: Double?
        var lostX = 0.0
        var lostY = 0.0
    }

    private enum State {
        case idle
        case undecided(Hand)
        case sliding(Slide)
        /// A one-shot gesture already ran; the hand has to leave first.
        case finished(Set<Int32>)
    }

    var map: TrackpadEdgeMap
    private var state = State.idle
    private var fingers: [Int32: Finger] = [:]
    private var firstTap: (section: TrackpadSection, at: Double)?
    private var clicksHeldUntil = -Double.infinity

    init(map: TrackpadEdgeMap) { self.map = map }

    var isUndecided: Bool { if case .undecided = state { return true } else { return false } }

    var isSliding: Bool { if case .sliding = state { return true } else { return false } }

    /// A page must not scroll under a slide, nor in the instant before one.
    var holdsScrolling: Bool {
        switch state {
        case .sliding: return true
        case .undecided(let hand): return hand.meanings.slider != nil || hand.meanings.pull
        case .idle, .finished: return false
        }
    }

    /// A slide whose finger vanished ends on the clock, not on a frame.
    var awaitsRegrip: Bool {
        if case .sliding(let slide) = state { return slide.lostAt != nil }
        return false
    }

    var palms: Set<Int32> { Set(fingers.filter(\.value.palm).keys) }

    /// Whether a click arriving now is tap to click answering a section tap.
    /// The second finger of a double tap may already be down by then.
    func swallowsClick(at time: Double) -> Bool { time <= clicksHeldUntil }

    /// Whether one of these touches down for the first time. A finger the
    /// sensor only sees coming has not landed yet.
    func lands(_ contacts: [TrackpadContact]) -> Bool {
        contacts.contains { $0.pressed && fingers[$0.id] == nil }
    }

    /// A click nobody swallowed landed while the hand was undecided, so the
    /// hand is clicking or dragging, neither tapping nor sliding.
    mutating func buttonPressed() {
        if case .undecided = state { state = .idle }
    }

    /// The slide has nothing to change, so its fingers go back to the page.
    mutating func dropSlide() {
        if case .sliding = state { state = .idle }
    }

    /// Drops everything in progress, closing an open slide.
    mutating func reset() -> [Event] {
        var events: [Event] = []
        if case .sliding(let slide) = state { events = [.slideEnded(slide.slider)] }
        state = .idle
        fingers = [:]
        firstTap = nil
        clicksHeldUntil = -.infinity
        return events
    }

    /// Ends a slide nobody took back up.
    mutating func expire(at time: Double) -> [Event] {
        guard case .sliding(let slide) = state, let lostAt = slide.lostAt,
              time - lostAt > Timing.regrip else { return [] }
        state = .idle
        return [.slideEnded(slide.slider)]
    }

    /// `sinceKey` is the time since the last key press; `allowed` says whether
    /// a required modifier is held.
    mutating func read(_ contacts: [TrackpadContact], at time: Double,
                       sinceKey: Double = .infinity, allowed: Bool = true) -> [Event] {
        var events = expire(at: time)
        let typing = map.settings.ignoresTyping && sinceKey < Timing.afterKey

        var landed: [Int32] = []
        for contact in contacts {
            if var finger = fingers[contact.id] {
                guard contact.pressed else { continue }
                finger.x = contact.x
                finger.y = contact.y
                finger.lastPressed = time
                if Self.isPalm(contact) { finger.palm = true }
                fingers[contact.id] = finger
            } else if contact.pressed {
                fingers[contact.id] = Finger(startX: contact.x, startY: contact.y,
                                             x: contact.x, y: contact.y,
                                             landed: time, lastPressed: time,
                                             palm: Self.isPalm(contact))
                landed.append(contact.id)
            }
        }
        let present = Set(contacts.map(\.id))
        let lifted = fingers.filter { !present.contains($0.key) }
        fingers = fingers.filter { present.contains($0.key) }
        landed.removeAll { fingers[$0]?.palm == true }

        switch state {
        case .idle: break
        case .undecided(let hand): events += settle(hand, lifted: lifted, at: time, typing: typing)
        case .sliding(let slide): events += follow(slide, landed: &landed, at: time)
        case .finished(let hand):
            if hand.isDisjoint(with: present) { state = .idle }
        }
        if !landed.isEmpty { welcome(landed, at: time, permitted: allowed && !typing) }
        return events
    }

    // MARK: - Landing

    private mutating func welcome(_ landed: [Int32], at time: Double, permitted: Bool) {
        switch state {
        case .sliding, .finished: break
        case .undecided(let hand):
            if time - hand.landed <= Timing.together {
                take(up: hand.fingers.union(landed), since: hand.landed, permitted: permitted)
            } else if hand.fingers.allSatisfy({ isResting($0, at: time) }) {
                take(up: Set(landed), since: time, permitted: permitted)
            } else {
                state = .idle
            }
        case .idle:
            // The first finger of a scroll can land a moment before the
            // second; everything else on the pad has to be at rest.
            let others = fingers.filter { !landed.contains($0.key) && !$0.value.palm }.keys
            if others.allSatisfy({ isResting($0, at: time) }) {
                take(up: Set(landed), since: time, permitted: permitted)
            }
        }
    }

    private mutating func take(up ids: Set<Int32>, since time: Double, permitted: Bool) {
        let meanings = permitted ? self.meanings(of: ids) : Meanings()
        if meanings.isEmpty { state = .idle } else {
            state = .undecided(Hand(fingers: ids, landed: time, meanings: meanings))
        }
    }

    private func meanings(of ids: Set<Int32>) -> Meanings {
        let hand = ids.compactMap { fingers[$0] }
        var result = Meanings()
        guard let first = hand.first, hand.count <= 2 else { return result }
        let slider = map.slider(at: first.startX, first.startY)
        if hand.count == 1 {
            result.slider = slider
            result.track = map.inTrackStrip(first.startY)
            result.awaitsPartner = map.inPullStrip(first.startY)
            result.section = map.section(at: first.startX, first.startY)
        } else {
            // Two fingers side by side on the top edge are scrolling sideways.
            if map.settings.layout == .sides, slider != nil,
               hand.allSatisfy({ map.slider(at: $0.startX, $0.startY) == slider }) {
                result.slider = slider
            }
            if result.slider == nil { result.pull = hand.allSatisfy { map.inPullStrip($0.startY) } }
        }
        return result
    }

    // MARK: - Deciding

    private mutating func settle(_ hand: Hand, lifted: [Int32: Finger], at time: Double,
                                 typing: Bool) -> [Event] {
        let ids = hand.fingers
        if typing || ids.contains(where: { fingers[$0]?.palm == true || lifted[$0]?.palm == true }) {
            state = .idle
            return []
        }
        if ids.contains(where: { fingers[$0] == nil }) {
            state = .idle
            guard ids.count == 1, let section = hand.meanings.section,
                  let finger = ids.first.flatMap({ lifted[$0] }) else { return [] }
            return tapped(section, by: finger, at: time)
        }

        let members = ids.compactMap { fingers[$0] }
        let share = 1 / Double(members.count)
        let dx = members.reduce(0) { $0 + ($1.x - $1.startX) } * share * map.surface.width
        let dy = members.reduce(0) { $0 + ($1.y - $1.startY) } * share * map.surface.height
        let distance = (dx * dx + dy * dy).squareRoot()

        if let slider = hand.meanings.slider {
            let along = map.settings.layout == .sides ? dy : dx
            let across = map.settings.layout == .sides ? dx : dy
            if abs(along) >= Travel.slide, abs(along) > abs(across) {
                state = .sliding(Slide(slider: slider, fingers: ids, last: positions(of: ids)))
                return [.slideBegan(slider), .slideMoved(slider, along)]
            }
        }
        if hand.meanings.track, abs(dx) >= Travel.track, abs(dx) > 2 * abs(dy) {
            state = .finished(ids)
            return [.trackSwipe(right: dx > 0)]
        }
        if hand.meanings.pull, -dy >= Travel.pull, -dy > abs(dx) {
            state = .finished(ids)
            return [.pulledDown]
        }

        var next = hand
        if time - hand.landed > Timing.together { next.meanings.awaitsPartner = false }
        if distance > Travel.tap || time - hand.landed > Timing.tapLongest { next.meanings.section = nil }
        if distance > Travel.undecided {
            // Past this a slider would have caught it, and the other two only
            // go on while the hand keeps to their direction.
            next.meanings.slider = nil
            if abs(dx) <= 2 * abs(dy) { next.meanings.track = false }
            if dy >= 0 || abs(dx) > -dy { next.meanings.pull = false }
        }
        if next.meanings.isEmpty { state = .idle } else { state = .undecided(next) }
        return []
    }

    private mutating func tapped(_ section: TrackpadSection, by finger: Finger, at time: Double) -> [Event] {
        let dx = (finger.x - finger.startX) * map.surface.width
        let dy = (finger.y - finger.startY) * map.surface.height
        guard finger.lastPressed - finger.landed <= Timing.tapLongest,
              (dx * dx + dy * dy).squareRoot() <= Travel.tap else { return [] }
        clicksHeldUntil = time + Timing.clickAfterTap
        if let earlier = firstTap, earlier.section == section,
           finger.landed - earlier.at <= Timing.betweenTaps {
            firstTap = nil
            return [.doubleTap(section)]
        }
        firstTap = (section, time)
        return []
    }

    // MARK: - Sliding

    private mutating func follow(_ current: Slide, landed: inout [Int32], at time: Double) -> [Event] {
        var slide = current
        if slide.lostAt != nil {
            guard let id = landed.first(where: { regrips(slide, with: $0) }) else { return [] }
            landed.removeAll { $0 == id }
            slide.fingers = [id]
            slide.last = positions(of: [id])
            slide.lostAt = nil
            state = .sliding(slide)
            return []
        }

        let held = slide.fingers.filter { fingers[$0] != nil }
        guard !held.isEmpty else {
            let ends = Array(slide.last.values)
            slide.lostX = ends.reduce(0) { $0 + $1.x } / Double(max(ends.count, 1))
            slide.lostY = ends.reduce(0) { $0 + $1.y } / Double(max(ends.count, 1))
            slide.lostAt = time
            state = .sliding(slide)
            return []
        }
        // A palm can land as small as a fingertip and only then spread.
        if held.contains(where: { fingers[$0]?.palm == true }) {
            state = .idle
            return [.slideEnded(slide.slider)]
        }
        var travel = 0.0
        for id in held {
            guard let finger = fingers[id], let last = slide.last[id] else { continue }
            travel += map.settings.layout == .sides
                ? (finger.y - last.y) * map.surface.height
                : (finger.x - last.x) * map.surface.width
        }
        travel /= Double(held.count)
        slide.fingers = held
        slide.last = positions(of: held)
        state = .sliding(slide)
        return travel == 0 ? [] : [.slideMoved(slide.slider, travel)]
    }

    private func regrips(_ slide: Slide, with id: Int32) -> Bool {
        guard let finger = fingers[id] else { return false }
        let dx = (finger.x - slide.lostX) * map.surface.width
        let dy = (finger.y - slide.lostY) * map.surface.height
        return (dx * dx + dy * dy).squareRoot() <= Travel.regrip
    }

    // MARK: - Helpers

    private func positions(of ids: Set<Int32>) -> [Int32: (x: Double, y: Double)] {
        var result: [Int32: (x: Double, y: Double)] = [:]
        for id in ids { if let finger = fingers[id] { result[id] = (finger.x, finger.y) } }
        return result
    }

    private func isResting(_ id: Int32, at time: Double) -> Bool {
        guard let finger = fingers[id] else { return true }
        let dx = (finger.x - finger.startX) * map.surface.width
        let dy = (finger.y - finger.startY) * map.surface.height
        return time - finger.landed >= Timing.resting && (dx * dx + dy * dy).squareRoot() <= Travel.tap
    }

    private static func isPalm(_ contact: TrackpadContact) -> Bool {
        contact.length >= Palm.length || contact.weight >= Palm.weight
    }
}

/// Turns millimetres of travel into the level's own stops.
struct TrackpadLevelDial: Equatable {
    /// Travel that crosses the whole range at a sensitivity of one.
    static let fullTravel = 84.0
    static let fineFactor = 0.25

    struct Change: Equatable {
        let level: Double
        /// The level crossed one of the sixteen marks the keys stop at.
        let crossedMark: Bool
        let hitEnd: Bool
    }

    private(set) var level: Double
    private var exact: Double

    init(level: Double) {
        let start = level.isFinite ? min(max(level, 0), 1) : 0
        self.level = start
        exact = start
    }

    mutating func turn(by travel: Double, step: TrackpadLevelStep, sensitivity: Double,
                       fine: Bool) -> Change? {
        guard travel.isFinite, travel != 0 else { return nil }
        let amount = travel / Self.fullTravel * sensitivity * (fine ? Self.fineFactor : 1)
        exact = min(max(exact + amount, 0), 1)
        let stops = Double(fine ? max(step.count, 64) : step.count)
        // Rounded toward where the finger came from, so a level between two
        // stops never first moves backwards.
        let next = travel > 0 ? (exact * stops + 1e-9).rounded(.down) / stops
                              : (exact * stops - 1e-9).rounded(.up) / stops
        guard travel > 0 ? next > level : next < level else { return nil }
        let crossed = Int((level * 16 + 1e-9).rounded(.down)) != Int((next * 16 + 1e-9).rounded(.down))
        level = next
        return Change(level: next, crossedMark: crossed, hitEnd: next <= 0 || next >= 1)
    }
}

/// Decides which scroll events a slide keeps from the page below it. Swallowing
/// a scroll means swallowing the momentum it leaves behind as well.
struct TrackpadScrollHold {
    /// A flick at the end of a slide still belongs to the slide.
    static let afterSlide = 0.25

    private static let began: Int64 = 1
    private static let changed: Int64 = 2
    private static let mayBegin: Int64 = 128

    /// The event just let through is the first the page sees of its scroll,
    /// so it has to be handed on as the beginning.
    private(set) var beginsLate = false
    private var heldGesture = false
    private var heldUntil = -Double.infinity

    mutating func released(at time: Double) { heldUntil = time + Self.afterSlide }

    /// `phase` and `momentum` are the event's own fields; zero means none.
    mutating func swallows(phase: Int64, momentum: Int64, holding: Bool, at time: Double) -> Bool {
        beginsLate = false
        // A wheel has neither phase, and no slide ever claims it.
        guard phase != 0 || momentum != 0 else { return false }
        if holding || time <= heldUntil {
            heldGesture = true
            return true
        }
        if momentum != 0 { return heldGesture }
        if heldGesture, phase != Self.began, phase != Self.mayBegin {
            // An end without a beginning would only confuse the page.
            guard phase == Self.changed else { return true }
            beginsLate = true
        }
        heldGesture = false
        return false
    }
}
