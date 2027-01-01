// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Edge slides, section taps and the scrolls they hold back, fed frame by frame.
enum TrackpadEdgeRecognizerTests {
    private typealias Event = TrackpadEdgeRecognizer.Event
    private static let surface = TrackpadSurface(width: 150, height: 100)

    /// Plays frames at the pad's own rate and keeps what the recognizer said.
    private struct Pad {
        var recognizer: TrackpadEdgeRecognizer
        var events: [Event] = []
        var time = 10.0
        var sinceKey = Double.infinity
        var allowed = true
        private(set) var down: [Int32: TrackpadContact] = [:]

        init(_ change: (inout TrackpadEdgeSettings) -> Void = { _ in }) {
            var settings = TrackpadEdgeSettings()
            settings.trackSwipe = true
            settings.controlCenterSwipe = true
            change(&settings)
            recognizer = TrackpadEdgeRecognizer(map: TrackpadEdgeMap(settings: settings, surface: surface))
        }

        mutating func frame(after gap: Double = 0.008) {
            time += gap
            let contacts = down.values.sorted { $0.id < $1.id }
            let lands = recognizer.lands(contacts)
            events += recognizer.read(contacts, at: time,
                                      sinceKey: lands || recognizer.isUndecided ? sinceKey : .infinity,
                                      allowed: lands ? allowed : true)
        }

        /// The sensor sees a finger a moment before it feels it.
        mutating func hover(_ id: Int32, _ x: Double, _ y: Double) {
            down[id] = TrackpadContact(id: id, x: x, y: y, pressed: false, length: 9, weight: 1)
            frame()
        }

        mutating func land(_ contacts: (Int32, Double, Double)..., length: Double = 9, weight: Double = 1,
                           gap: Double = 0.008) {
            for (id, x, y) in contacts { down[id] = TrackpadContact(id: id, x: x, y: y, length: length, weight: weight) }
            frame(after: gap)
        }

        mutating func spread(_ id: Int32, length: Double, weight: Double) {
            down[id]!.length = length
            down[id]!.weight = weight
            frame()
        }

        /// Moves by millimetres over several frames.
        mutating func move(_ ids: Int32..., dx: Double = 0, dy: Double = 0, frames: Int = 10) {
            for _ in 0..<frames {
                for id in ids {
                    down[id]!.x += dx / Double(frames) / surface.width
                    down[id]!.y += dy / Double(frames) / surface.height
                }
                frame()
            }
        }

        mutating func lift(_ ids: Int32..., gap: Double = 0.008) {
            for id in ids { down[id] = nil }
            frame(after: gap)
        }

        mutating func hold(_ seconds: Double) {
            for _ in 0..<Int((seconds / 0.008).rounded(.up)) { frame() }
        }

        mutating func tap(_ id: Int32, _ x: Double, _ y: Double, for seconds: Double = 0.05) {
            land((id, x, y)); hold(seconds); lift(id)
        }

        func travel(_ slider: TrackpadSlider) -> Double {
            events.reduce(0) { if case .slideMoved(slider, let mm) = $1 { return $0 + mm } else { return $0 } }
        }
        var slid: Bool { events.contains { if case .slideBegan = $0 { return true } else { return false } } }
    }

    private static func near(_ a: Double, _ b: Double, _ slack: Double = 0.01) -> Bool { abs(a - b) <= slack }

    static func run(_ suite: TestSuite) {
        slides(suite)
        ordinaryUse(suite)
        taps(suite)
        otherGestures(suite)
        dial(suite)
        scrollHold(suite)
        settings(suite)
    }

    private static func slides(_ suite: TestSuite) {
        var pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20); pad.lift(1); pad.hold(0.2)
        suite.expect(pad.events.first == .slideBegan(.leading) && pad.events.last == .slideEnded(.leading)
                     && near(pad.travel(.leading), 20),
                     "a slide up the left edge reports all of its travel and then ends")

        pad = Pad()
        pad.land((1, 0.98, 0.7)); pad.move(1, dy: -30)
        suite.expect(near(pad.travel(.trailing), -30) && pad.recognizer.isSliding && pad.recognizer.holdsScrolling,
                     "a slide down the right edge is negative and holds the page still")

        pad = Pad()
        pad.land((1, 0.02, 0.4), (2, 0.06, 0.55)); pad.move(1, 2, dy: 20)
        suite.expect(near(pad.travel(.leading), 20), "two fingers on one edge slide as one, not twice as fast")
        pad.lift(1)
        pad.move(2, dy: 10)
        suite.expect(near(pad.travel(.leading), 30), "one of them lifting neither jumps nor ends the slide")

        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 10); pad.lift(1); pad.hold(0.05)
        pad.land((7, 0.03, 0.52)); pad.move(7, dy: 10)
        suite.expect(near(pad.travel(.leading), 20) && !pad.events.contains(.slideEnded(.leading)),
                     "a finger the sensor lost for a moment picks its slide back up without a jump")

        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 10); pad.lift(1); pad.hold(0.2)
        pad.land((7, 0.5, 0.5)); pad.move(7, dy: 20)
        suite.expect(near(pad.travel(.leading), 10) && !pad.recognizer.isSliding,
                     "a finger landing later elsewhere does not continue an ended slide")

        pad = Pad { $0.layout = .top }
        pad.land((1, 0.2, 0.97)); pad.move(1, dx: 25); pad.lift(1); pad.hold(0.2)
        pad.land((2, 0.8, 0.97)); pad.move(2, dx: -25)
        suite.expect(near(pad.travel(.leading), 25) && near(pad.travel(.trailing), -25),
                     "the top layout slides sideways on each half")
        pad = Pad { $0.layout = .top }
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20)
        suite.expect(!pad.slid, "the top layout leaves the side edges alone")

        pad = Pad { $0.reach = 0.5 }
        pad.land((1, 0.02, 0.8)); pad.move(1, dy: -20); pad.lift(1)
        suite.expect(!pad.slid, "a slide cannot start above the chosen part of the edge")
        pad.land((2, 0.02, 0.4)); pad.move(2, dy: 40)
        suite.expect(near(pad.travel(.leading), 40), "one started inside it may go on past it")

        pad = Pad { $0.leading = .nothing }
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20)
        suite.expect(!pad.slid, "an edge set to nothing does nothing")

        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 10)
        suite.expect(pad.recognizer.reset() == [.slideEnded(.leading)] && !pad.recognizer.isSliding,
                     "stopping the feature closes an open slide")

        pad = Pad()
        pad.land((1, 0.02, 0.4), (2, 0.06, 0.4)); pad.move(1, 2, dy: 5)
        pad.recognizer.dropSlide()
        let before = pad.events.count
        pad.move(1, 2, dy: 20)
        suite.expect(!pad.recognizer.isSliding && !pad.recognizer.holdsScrolling && pad.events.count == before,
                     "a slide with nothing to change gives the page back and does not start again")
        pad.lift(1, 2); pad.land((3, 0.98, 0.4)); pad.move(3, dy: 10)
        suite.expect(near(pad.travel(.trailing), 10), "the next hand can slide")
    }

    private static func ordinaryUse(_ suite: TestSuite) {
        var pad = Pad()
        pad.land((1, 0.5, 0.5)); pad.move(1, dx: -70, dy: 20)
        suite.expect(pad.events.isEmpty, "pointing that ends up on an edge is still pointing")

        pad = Pad()
        pad.land((1, 0.02, 0.5)); pad.move(1, dx: 20)
        suite.expect(pad.events.isEmpty && !pad.recognizer.holdsScrolling, "moving off an edge is pointing")

        pad = Pad()
        pad.land((1, 0.02, 0.5), (2, 0.3, 0.5)); pad.move(1, 2, dy: 25)
        suite.expect(pad.events.isEmpty && !pad.recognizer.holdsScrolling,
                     "a two-finger scroll with one finger on the edge still scrolls")
        pad = Pad()
        pad.land((1, 0.02, 0.5)); pad.land((2, 0.3, 0.5), gap: 0.03); pad.move(1, 2, dy: 25)
        suite.expect(pad.events.isEmpty, "so does one whose second finger lands a moment later")

        pad = Pad()
        pad.land((1, 0.02, 0.5), (2, 0.05, 0.6), (3, 0.06, 0.4)); pad.move(1, 2, 3, dy: 25)
        suite.expect(pad.events.isEmpty, "three fingers belong to the system")

        pad = Pad()
        pad.land((1, 0.02, 0.5), length: 24); pad.move(1, dy: 25)
        suite.expect(pad.events.isEmpty && pad.recognizer.palms == [1], "a palm on the edge changes nothing")
        pad.land((2, 0.98, 0.5)); pad.move(2, dy: 10)
        suite.expect(near(pad.travel(.trailing), 10), "a finger can slide while a palm rests")

        // Sizes measured on a MacBook's trackpad.
        for (name, length, weight) in [("fingertip", 11.1, 1.52), ("thumb", 12.2, 1.86)] {
            pad = Pad()
            pad.land((1, 0.98, 0.4), length: length, weight: weight); pad.move(1, dy: 10)
            suite.expect(near(pad.travel(.trailing), 10), "the largest \(name) measured still slides")
        }
        for (length, weight) in [(15.2, 0.6), (16.3, 3.28), (17.6, 0.95)] {
            pad = Pad()
            pad.land((1, 0.98, 0.4), length: length, weight: weight); pad.move(1, dy: 10)
            suite.expect(pad.events.isEmpty, "the edge of a typing palm changes nothing (\(length))")
        }
        pad = Pad()
        pad.land((1, 0.98, 0.3), length: 10.8, weight: 0.27); pad.move(1, dy: 3)
        pad.spread(1, length: 19.4, weight: 6.56); pad.move(1, dy: 10)
        suite.expect(near(pad.travel(.trailing), 3) && pad.events.last == .slideEnded(.trailing)
                     && !pad.recognizer.isSliding,
                     "a palm that landed like a fingertip ends its slide once it spreads")
        pad.land((2, 0.02, 0.5)); pad.move(2, dy: 10)
        suite.expect(near(pad.travel(.leading), 10), "and a finger can slide while it rests")

        pad = Pad()
        pad.land((1, 0.5, 0.05)); pad.hold(0.5); pad.land((2, 0.98, 0.4)); pad.move(2, dy: 15)
        suite.expect(near(pad.travel(.trailing), 15), "a finger can slide while a thumb rests")
        pad = Pad()
        pad.land((1, 0.02, 0.3)); pad.hold(0.5); pad.land((2, 0.98, 0.4)); pad.move(2, dy: 15)
        suite.expect(near(pad.travel(.trailing), 15) && pad.travel(.leading) == 0,
                     "even when the thumb rests on the other slider")
        pad = Pad()
        pad.land((1, 0.02, 0.3)); pad.hold(0.5); pad.land((2, 0.4, 0.4), (3, 0.5, 0.4))
        suite.expect(!pad.recognizer.holdsScrolling, "a resting thumb never blocks another hand's scroll")

        pad = Pad()
        pad.sinceKey = 0.2
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20)
        suite.expect(pad.events.isEmpty, "touches right after a key press are typing hands")
        pad = Pad { $0.ignoresTyping = false }
        pad.sinceKey = 0.2
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20)
        suite.expect(near(pad.travel(.leading), 20), "unless that protection is off")
        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.sinceKey = 0.01; pad.frame(); pad.sinceKey = 5; pad.move(1, dy: 20)
        suite.expect(pad.events.isEmpty, "a key pressed over a waiting finger lets it go")
        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.move(1, dy: 10); pad.sinceKey = 0; pad.move(1, dy: 10)
        suite.expect(near(pad.travel(.leading), 20), "a key pressed during a slide does not stop it")

        pad = Pad { $0.needsModifier = true }
        pad.allowed = false
        pad.land((1, 0.02, 0.4)); pad.allowed = true; pad.move(1, dy: 20)
        suite.expect(pad.events.isEmpty, "the required key has to be down when the finger lands")
        pad = Pad { $0.needsModifier = true }
        pad.allowed = false
        pad.hover(1, 0.02, 0.4); pad.land((1, 0.02, 0.4)); pad.move(1, dy: 20)
        suite.expect(pad.events.isEmpty, "also when the sensor saw the finger before it touched")

        pad = Pad()
        pad.land((1, 0.02, 0.4)); pad.recognizer.buttonPressed(); pad.move(1, dy: 30)
        suite.expect(pad.events.isEmpty && !pad.recognizer.holdsScrolling,
                     "pressing the pad on an edge and moving is a drag, not a slide")
    }

    private static func taps(_ suite: TestSuite) {
        var pad = Pad()
        pad.tap(1, 0.97, 0.96); pad.hold(0.1); pad.tap(2, 0.96, 0.95)
        suite.expect(pad.events == [.doubleTap(.topRight)] && pad.recognizer.swallowsClick(at: pad.time + 0.1),
                     "two quick taps in a section run it and keep their clicks from the page")
        pad.hold(0.1); pad.tap(3, 0.97, 0.96)
        suite.expect(pad.events.count == 1, "a third tap starts over instead of running it again")

        pad = Pad()
        pad.tap(1, 0.97, 0.96); pad.hold(0.5); pad.tap(2, 0.97, 0.96)
        suite.expect(pad.events.isEmpty && !pad.recognizer.swallowsClick(at: pad.time + 1),
                     "slow taps are two single taps, and later clicks pass")
        pad = Pad()
        pad.tap(1, 0.97, 0.96, for: 0.4); pad.tap(2, 0.97, 0.96, for: 0.4)
        suite.expect(pad.events.isEmpty, "long presses are not taps")
        pad = Pad()
        pad.tap(1, 0.03, 0.96); pad.tap(2, 0.03, 0.96)
        suite.expect(pad.events.isEmpty && !pad.recognizer.swallowsClick(at: pad.time),
                     "a section with no action leaves its taps and clicks to macOS")
        pad = Pad { $0.sections["bottomRight"] = TrackpadSectionAction(kind: .command, payload: "  ") }
        pad.tap(1, 0.97, 0.03); pad.tap(2, 0.97, 0.03)
        suite.expect(pad.events.isEmpty, "so does an action still missing its command")
        pad = Pad { $0.sections["bottomRight"] = TrackpadSectionAction(kind: .playPause) }
        pad.tap(1, 0.97, 0.96); pad.tap(2, 0.97, 0.03)
        suite.expect(pad.events.isEmpty, "one tap in each of two sections is not a double tap")
        pad = Pad()
        for id in Int32(1)...2 {
            pad.land((id, 0.97, 0.96)); pad.recognizer.buttonPressed(); pad.hold(0.05); pad.lift(id)
        }
        suite.expect(pad.events.isEmpty, "a physical double click in a corner stays a double click")
        pad = Pad()
        pad.tap(1, 0.97, 0.96); pad.land((2, 0.98, 0.9)); pad.move(2, dy: -15)
        suite.expect(near(pad.travel(.trailing), -15), "a slide can still start inside a corner section")
        for section in TrackpadSection.allCases {
            var each = Pad { $0.sections = [section.rawValue: TrackpadSectionAction(kind: .playPause)] }
            let area = each.recognizer.map.area(of: section)
            let x = (area.minX + area.maxX) / 2, y = (area.minY + area.maxY) / 2
            each.tap(1, x, y); each.tap(2, x, y)
            suite.expect(each.events == [.doubleTap(section)], "\(section.rawValue) answers a double tap at its center")
        }
    }

    private static func otherGestures(_ suite: TestSuite) {
        var pad = Pad()
        pad.land((1, 0.4, 0.03)); pad.move(1, dx: 30); pad.lift(1); pad.hold(0.1)
        pad.land((2, 0.6, 0.03)); pad.move(2, dx: -30)
        suite.expect(pad.events == [.trackSwipe(right: true), .trackSwipe(right: false)],
                     "each swipe along the bottom edge changes track once")
        pad = Pad()
        pad.land((1, 0.4, 0.03)); pad.move(1, dx: 15, dy: 20)
        suite.expect(pad.events.isEmpty, "moving up from the bottom edge is pointing")
        pad = Pad { $0.trackSwipe = false }
        pad.land((1, 0.4, 0.03)); pad.move(1, dx: 30)
        suite.expect(pad.events.isEmpty, "the bottom swipe can be off")
        suite.expect(!TrackpadEdgeSettings().trackSwipe && !TrackpadEdgeSettings().controlCenterSwipe,
                     "both swipes wait to be chosen")

        pad = Pad()
        pad.land((1, 0.45, 0.97), (2, 0.55, 0.97)); pad.move(1, 2, dy: -20)
        suite.expect(pad.events == [.pulledDown], "two fingers down from the top edge pull once")
        pad = Pad()
        pad.land((1, 0.35, 0.97)); pad.land((2, 0.55, 0.97), gap: 0.04); pad.move(1, 2, dy: -20)
        suite.expect(pad.events == [.pulledDown], "the two fingers may land a moment apart")
        pad = Pad()
        pad.land((1, 0.45, 0.97), (2, 0.55, 0.97)); pad.move(1, 2, dx: 20)
        suite.expect(pad.events.isEmpty && !pad.recognizer.holdsScrolling, "sideways from there scrolls")
        pad = Pad()
        pad.land((1, 0.45, 0.8), (2, 0.55, 0.8)); pad.move(1, 2, dy: -20)
        suite.expect(pad.events.isEmpty, "a scroll that starts below the edge is a scroll")
    }

    private static func dial(_ suite: TestSuite) {
        var dial = TrackpadLevelDial(level: 0.533)
        suite.expect(dial.turn(by: 0.1, step: .smooth, sensitivity: 1, fine: false) == nil,
                     "a hair of travel changes nothing")
        var levels: [Double] = []
        for _ in 0..<200 {
            if let change = dial.turn(by: 1, step: .smooth, sensitivity: 1, fine: false) { levels.append(change.level) }
        }
        suite.expect(levels.first == 0.54 && levels == levels.sorted() && levels.last == 1,
                     "turning up only ever goes up, on whole percents, and stops at full")
        suite.expect(dial.turn(by: 5, step: .smooth, sensitivity: 1, fine: false) == nil,
                     "pushing past the end is quiet")
        let back = dial.turn(by: -2, step: .smooth, sensitivity: 1, fine: false)
        suite.expect(back != nil && back!.level < 1, "coming back from the end answers at once")

        dial = TrackpadLevelDial(level: 0)
        var marks = 0
        for _ in 0..<840 where dial.turn(by: 0.1001, step: .smooth, sensitivity: 1, fine: false)?.crossedMark == true {
            marks += 1
        }
        suite.expect(marks == 16 && dial.level == 1, "a full sweep crosses the sixteen marks of the keys")
        dial = TrackpadLevelDial(level: 0.5)
        suite.expect(dial.turn(by: 5.3, step: .key, sensitivity: 1, fine: false)?.level == 0.5625,
                     "key steps land where the keys do")
        dial = TrackpadLevelDial(level: 0)
        for _ in 0..<84 { _ = dial.turn(by: 1, step: .smooth, sensitivity: 1, fine: true) }
        suite.expect(near(dial.level, 0.25, 0.011), "fine control needs four times the travel")
        dial = TrackpadLevelDial(level: 0.02)
        suite.expect(dial.turn(by: -10, step: .smooth, sensitivity: 1, fine: false)
                     == .init(level: 0, crossedMark: false, hitEnd: true), "the bottom is an end too")
        suite.expect(TrackpadLevelDial(level: .nan).level == 0
                     && dial.turn(by: .nan, step: .smooth, sensitivity: 1, fine: false) == nil,
                     "an unreadable level or travel is never written")
    }

    private static func scrollHold(_ suite: TestSuite) {
        var hold = TrackpadScrollHold()
        suite.expect(!hold.swallows(phase: 0, momentum: 0, holding: true, at: 1), "a mouse wheel is never held")
        suite.expect(hold.swallows(phase: 1, momentum: 0, holding: true, at: 1)
                     && hold.swallows(phase: 0, momentum: 1, holding: false, at: 1.5),
                     "a held scroll keeps its momentum too")
        suite.expect(!hold.swallows(phase: 1, momentum: 0, holding: false, at: 2)
                     && !hold.swallows(phase: 0, momentum: 1, holding: false, at: 2.1),
                     "the next scroll and its momentum pass")
        hold.released(at: 3)
        suite.expect(hold.swallows(phase: 2, momentum: 0, holding: false, at: 3.1)
                     && !hold.swallows(phase: 1, momentum: 0, holding: false, at: 3.5),
                     "a flick at the end of a slide is held, and only that")

        // Phases: 1 began, 2 changed, 4 ended.
        hold = TrackpadScrollHold()
        _ = hold.swallows(phase: 1, momentum: 0, holding: true, at: 5)
        suite.expect(!hold.swallows(phase: 2, momentum: 0, holding: false, at: 5.1) && hold.beginsLate,
                     "a scroll let go after its start was held begins for the page there")
        suite.expect(!hold.swallows(phase: 2, momentum: 0, holding: false, at: 5.2) && !hold.beginsLate
                     && !hold.swallows(phase: 4, momentum: 0, holding: false, at: 5.3) && !hold.beginsLate
                     && !hold.swallows(phase: 0, momentum: 1, holding: false, at: 5.4),
                     "it begins once, and its end and momentum follow")
        _ = hold.swallows(phase: 1, momentum: 0, holding: true, at: 6)
        suite.expect(hold.swallows(phase: 4, momentum: 0, holding: false, at: 6.1)
                     && hold.swallows(phase: 0, momentum: 1, holding: false, at: 6.2),
                     "one that only ends never reaches the page")
    }

    private static func settings(_ suite: TestSuite) {
        var saved = TrackpadEdgeSettings()
        saved.layout = .top
        saved.trailing = .keyboardLight
        saved.sections = ["topLeft": TrackpadSectionAction(kind: .command, payload: "say hi")]
        suite.expect(TrackpadEdgeSettings.decode(saved.encoded()) == saved, "settings survive a save")
        suite.expect(TrackpadEdgeSettings.decode(nil) == TrackpadEdgeSettings()
                     && TrackpadEdgeSettings.decode(Data("no".utf8)) == TrackpadEdgeSettings(),
                     "missing or broken settings fall back to the defaults")
        let mixed = TrackpadEdgeSettings.decode(Data("""
        {"layout":"spiral","trailing":"brightness","thickness":9,"sensitivity":0,"reach":0.6,
         "sections":{"topLeft":{"kind":"teleport","payload":""},"topRight":{"kind":"timer","payload":"900"}}}
        """.utf8))
        suite.expect(mixed.layout == .sides && mixed.trailing == .brightness
                     && mixed.thickness == TrackpadEdgeSettings.thicknessRange.upperBound
                     && mixed.sensitivity == TrackpadEdgeSettings.sensitivityRange.lowerBound
                     && mixed.reach == 0.5,
                     "an unknown choice resets only itself and numbers stay in range")
        suite.expect(mixed.sections.keys.sorted() == ["topRight"] && mixed.action(for: .topRight).minutes == 180,
                     "an action from a newer version drops alone, and minutes stay in range")
    }
}
