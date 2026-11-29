// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Renders the production tab and band views with an in-memory document.
enum ScratchpadTabInteractionTests {
    typealias Service = NotchCompactTests.ScratchpadService
    typealias MenuItem = NotchCompactTests.NotchMenuItem

    private static let text = FeatureStrings.scratchpad(.enUS)
    private static let first = ScratchpadPad(id: UUID(), name: "First", text: "", modifiedAt: nil)
    private static let second = ScratchpadPad(id: UUID(), name: "Second", text: "", modifiedAt: nil)

    struct Floating: View {
        @ObservedObject var service: Service
        @State var hoveredPadID: UUID?
        let text = ScratchpadTabInteractionTests.text

        var body: some View { tabButton(ScratchpadTabInteractionTests.first) }
        func presentRename(_ entry: ScratchpadPad) { service.renamePad(entry.id, to: entry.name) }
        func requestClose(_ entry: ScratchpadPad) { _ = service.closePad(entry.id) }
    }

    private struct Island: View {
        let service: NotchCompactTests.NotchService
        let band: NotchBand

        var body: some View {
            NotchCompactTests.NotchScratchpadView(service: service)
                .padding(.top, band.height + 6)
                .overlayPreferenceValue(NotchBandKey.self, alignment: .top) { items in
                    NotchBandRow(band: band) {
                        if band.sectionsButton {
                            Color.clear.frame(width: 28, height: 28)
                        }
                        items.leading
                    } trailing: {
                        items.trailing
                    }
                }
                .environment(\.notchBand, band)
        }
    }

    private final class Window: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    static func run(_ suite: TestSuite) {
        let app = NSApplication.shared
        let previousPolicy = app.activationPolicy()
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let attribute = "AXEnhancedUserInterface"
        let getter = NSSelectorFromString("accessibilityAttributeValue:")
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        let previousAX = app.perform(getter, with: attribute)?.takeUnretainedValue() as? NSNumber ?? false
        app.perform(setter, with: true, with: attribute)
        defer {
            app.perform(setter, with: previousAX, with: attribute)
            app.setActivationPolicy(previousPolicy)
        }

        let pad = Service.shared
        let oldLanguage = NotchCompactTests.L10n.shared.language
        let oldPads = pad.pads, oldSelected = pad.selectedPadID, oldText = pad.text
        let oldMarks = pad.marksExpanded, oldPreview = pad.isPreviewing
        defer {
            pad.pads = oldPads
            pad.selectedPadID = oldSelected
            pad.text = oldText
            pad.marksExpanded = oldMarks
            pad.isPreviewing = oldPreview
            pad.renamed = []
            pad.closed = []
            pad.exports = []
            NotchCompactTests.L10n.shared.language = oldLanguage
            NotchCompactTests.NotchMenuAnchor.didOpen = nil
        }
        NotchCompactTests.L10n.shared.language = .enUS
        pad.pads = [first, second]
        pad.selectedPadID = second.id
        pad.text = "A note to export"
        pad.isPreviewing = false
        pad.marksExpanded = false

        floating(suite, pad: pad)
        islandTabs(suite, pad: pad)
        islandLayouts(suite, pad: pad)
    }

    private static func floating(_ suite: TestSuite, pad: Service) {
        let window = mount(Floating(service: pad), width: 170, height: 60)
        defer { window.close() }
        let title = NSPoint(x: 80, y: 30)
        click(title, in: window)
        suite.expect(pad.selectedPadID == first.id && pad.renamed.isEmpty,
                     "floating: the first title click selects before the double-click timeout")
        click(title, count: 2, in: window)
        suite.expect(pad.renamed == [first.id], "floating: double-click renames the clicked tab once")
        settle(NSEvent.doubleClickInterval + 0.1)
        // The floating tab exposes one accessibility element for both buttons.
        click(NSPoint(x: 100, y: 30), in: window)
        suite.expect(pad.closed == [first.id] && pad.renamed == [first.id],
                     "floating: the selected tab's close button closes independently")
        pad.renamed = []
        pad.closed = []
    }

    private static func islandTabs(_ suite: TestSuite, pad: Service) {
        var menus: [[MenuItem]] = []
        NotchCompactTests.NotchMenuAnchor.didOpen = { menus.append($0) }
        NotchCompactTests.hoveredScratchpadTab = second.name
        let service = NotchCompactTests.NotchService()
        let window = mount(Island(service: service, band: band(width: 464, camera: false)), width: 464)
        defer {
            window.close()
            NotchCompactTests.NotchMenuAnchor.didOpen = nil
            NotchCompactTests.hoveredScratchpadTab = nil
        }

        guard let selected = button(text.padActions, in: window),
              let other = button(second.name, in: window) else {
            suite.expect(false, "full-width island renders a selected tab and a separate unselected tab")
            return
        }
        let selectedCenter = center(of: selected, in: window)
        let unselectedCenter = center(of: other, in: window)
        let selectedTitle = NSPoint(x: selectedCenter.x - 5, y: selectedCenter.y)
        let unselectedTitle = NSPoint(x: unselectedCenter.x - 3, y: unselectedCenter.y)

        click(selectedTitle, in: window)
        settle(NSEvent.doubleClickInterval + 0.1)
        suite.expect(menus.count == 1 && menus[0].contains { $0.title == text.clearAction } && pad.renamed.isEmpty,
                     "island: one selected-title click opens the pad actions menu once")

        click(selectedTitle, in: window)
        click(selectedTitle, count: 2, in: window)
        settle(NSEvent.doubleClickInterval + 0.1)
        suite.expect(pad.renamed == [first.id] && menus.count == 1,
                     "island: a double click renames the selected tab instead of opening its menu")

        if let close = button(text.closePad, in: window) {
            click(center(of: close, in: window), in: window)
        }
        suite.expect(pad.closed == [second.id] && pad.selectedPadID == first.id && menus.count == 1,
                     "island: the hovered unselected tab closes without selecting it or opening the menu")

        click(unselectedTitle, in: window)
        suite.expect(pad.selectedPadID == second.id && pad.renamed == [first.id] && menus.count == 1,
                     "island: the first title click selects before the double-click timeout")
        settle(NSEvent.doubleClickInterval + 0.1)
        suite.expect(menus.count == 1, "island: selecting an unselected tab does not open its menu")

        pad.selectedPadID = first.id
        settle(0.25)
        click(unselectedTitle, in: window)
        // The selected appearance can widen the first tab before the second
        // click, so use the new title bounds without moving to another tab.
        if let newSelected = button(text.padActions, in: window) {
            let point = center(of: newSelected, in: window)
            click(NSPoint(x: point.x - 5, y: point.y), count: 2, in: window)
        }
        settle(NSEvent.doubleClickInterval + 0.1)
        suite.expect(pad.renamed == [first.id, second.id] && menus.count == 1,
                     "island: the second click still renames the tab just selected")
    }

    private static func islandLayouts(_ suite: TestSuite, pad: Service) {
        for (width, camera) in [(CGFloat(304), false), (CGFloat(384), true)] {
            let band = band(width: width, camera: camera)
            let service = NotchCompactTests.NotchService()
            let window = mount(Island(service: service, band: band), width: width)
            service.presentationWindow = window
            defer { window.close() }
            let layout = camera ? "camera-side" : "full-width"
            suite.expect(band.besideCamera == camera, "\(layout): fixture uses the intended band geometry")

            guard let picker = button(text.padActions, in: window), let rename = button(text.renamePad, in: window),
                  let export = button(text.exportAction, in: window), let format = button(text.formatMarks, in: window) else {
                suite.expect(false, "\(layout): picker, Rename, Export and Format are all reachable")
                continue
            }
            let pickerPoint = center(of: picker, in: window)
            let renamePoint = center(of: rename, in: window)
            let exportPoint = center(of: export, in: window)
            let formatPoint = center(of: format, in: window)
            suite.expect(inBounds([pickerPoint, renamePoint, exportPoint, formatPoint], in: window)
                         && abs(pickerPoint.y - formatPoint.y) < 1
                         && exportPoint.y < formatPoint.y && abs(renamePoint.y - exportPoint.y) < 1,
                         "\(layout): direct actions are visible without displacing the picker")

            let renameCount = pad.renamed.count
            click(renamePoint, in: window)
            suite.expect(pad.renamed.count == renameCount + 1 && pad.renamed.last == pad.selectedPadID,
                         "\(layout): direct Rename targets the selected note")
            click(exportPoint, in: window)
            suite.expect(pad.exports.last?.window === window
                         && pad.exports.last?.name == ScratchpadSupport.exportFileName(title: pad.selectedPadName, date: Date()),
                         "\(layout): direct Export uses the selected note and presentation window")
            let exportCount = pad.exports.count
            pad.text = ""
            settle(0.1)
            click(exportPoint, in: window)
            suite.expect(pad.exports.count == exportCount, "\(layout): an empty note cannot be exported")
            pad.text = "A note to export"
            settle(0.1)

            if camera {
                var items: [MenuItem] = []
                NotchCompactTests.NotchMenuAnchor.didOpen = { items = $0 }
                click(pickerPoint, in: window)
                suite.expect(items.contains { $0.title == pad.selectedPadName && $0.checked }
                             && items.contains { $0.title == text.clearAction },
                             "camera-side: the picker still opens pad choices and actions")
                items.first { $0.title == first.name }?.action()
                suite.expect(pad.selectedPadID == first.id, "camera-side: the picker can switch pads")
                NotchCompactTests.NotchMenuAnchor.didOpen = nil
            }

            click(formatPoint, in: window)
            settle(0.2)
            let marks = ScratchpadMark.allCases.compactMap { button(text.label(for: $0), in: window) }
            let markPoints = marks.map { center(of: $0, in: window) }
            suite.expect(pad.marksExpanded && marks.count == ScratchpadMark.allCases.count && inBounds(markPoints, in: window)
                         && markPoints.allSatisfy { $0.y < formatPoint.y - 10 && $0.y > exportPoint.y }
                         && button(text.padActions, in: window) != nil && button(text.exportAction, in: window) != nil,
                         "\(layout): all formatting marks fit on their own row alongside the picker and direct actions")
            pad.marksExpanded = false
        }
    }

    private static func band(width: CGFloat, camera: Bool) -> NotchBand {
        let geometry = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    safeAreaTop: camera ? 32 : 0, cameraWidth: camera ? 168 : 0,
                                    layout: .compact, menuBarHeight: 32)
            .page(.scratchpad, controls: [], sectionsButton: true)
        return NotchBand(geometry: geometry, contentWidth: width)
    }

    private static func mount<Content: View>(_ view: Content, width: CGFloat, height: CGFloat = 180) -> NSWindow {
        let window = Window(contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: width, height: height))
        window.makeKeyAndOrderFront(nil)
        settle(0.3)
        return window
    }

    private static func button(_ label: String, in window: NSWindow) -> AnyObject? {
        guard let host = window.contentView else { return nil }
        return ScreenshotOCRControlTests.buttons(host, label: label).first
    }

    private static func center(of element: AnyObject, in window: NSWindow) -> NSPoint {
        let frame = element.accessibilityFrame?() ?? .zero
        return window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
    }

    private static func inBounds(_ points: [NSPoint], in window: NSWindow) -> Bool {
        guard let bounds = window.contentView?.bounds else { return false }
        return points.allSatisfy { bounds.contains($0) }
    }

    private static func click(_ point: NSPoint, count: Int = 1, in window: NSWindow) {
        // Queue both events because an AppKit control may track mouse-up during mouse-down.
        post(.leftMouseDown, at: point, count: count, in: window)
        post(.leftMouseUp, at: point, count: count, in: window)
        settle(min(0.06, NSEvent.doubleClickInterval / 5))
    }

    private static func post(_ type: NSEvent.EventType, at point: NSPoint, count: Int, in window: NSWindow) {
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: count,
                                             clickCount: count, pressure: type == .leftMouseDown ? 1 : 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private static func settle(_ duration: TimeInterval) {
        let deadline = Date().addingTimeInterval(duration)
        repeat {
            while let event = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        } while Date() < deadline
    }
}
