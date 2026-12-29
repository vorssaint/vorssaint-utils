// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the app's own click handling for pinned tabs against stand-ins for
/// the popover and the island.
enum PinnedPanelTests {
    enum MetricDetailKind { case cpu }
    enum PanelSectionID: String {
        case mixer, network, brightness
        var menuBarControlID: String { "panel.\(rawValue)" }
        var featureGate: [Feature] { [Feature()] }
    }
    struct Feature { let settingsDestination = "displays" }
    enum PanelLayout {
        static var closed: PanelSectionID?
        static func canOpen(_ id: PanelSectionID) -> Bool { id != closed }
    }
    final class SettingsRouter {
        static var shared = SettingsRouter()
        var requested: String?
        func request(_ destination: String) { requested = destination }
    }
    enum NotchSupport {
        static var routes = false
        static func routesAppPanel() -> Bool { routes }
    }
    final class NotchService {
        static var shared = NotchService()
        let acceptsSystemFeedback = true
        var expanded = false
        var showingAppPanel = false
        var showingSections = false
        let showingCommandBar = false
        func collapse() { expanded = false; showingAppPanel = false; showingSections = false }
        func openAppPanel(toggle: Bool = false) {
            if toggle, expanded, showingAppPanel, !showingSections { collapse(); return }
            MenuPanelFocus.shared.showNormalPanel()
            showingSections = false
            expanded = true
            showingAppPanel = true
        }
    }
    final class Button { let bounds = CGRect.zero }
    final class Item { let button: Button? = Button() }
    final class Items {
        var known: [String: Item] = [:]
        func object(forKey key: NSString) -> Item? { known[key as String] }
    }
    final class Popover { var isShown = false }
    final class StatusController { func mainItemAnchorRect() -> CGRect? { nil } }
    enum CloseReason { case action, statusItem }
    /// Runs what the app does a moment later right away.
    enum DispatchQueue {
        static let main = Queue()
        struct Queue { func asyncAfter(deadline: DispatchTime, execute work: () -> Void) { work() } }
    }

    class Fixture {
        let popover = Popover()
        let pinnedItems = Items()
        let statusController: StatusController? = StatusController()
        var popoverIsOpen: Bool { popover.isShown }
        var activeMetricReading: String?
        /// What the popover hangs from; nil for the app icon.
        var anchor: Button?
        var settingsOpened = 0
        func captureStatusClick() {}
        func openSettingsWindow() { settingsOpened += 1 }
        func showPopover(anchor button: Button? = nil, anchorRect: CGRect? = nil) {
            popover.isShown = true
            anchor = button
        }
        func togglePopover(anchorRect: CGRect?) {
            if popover.isShown { closePopover(reason: .statusItem) } else { showPopover() }
        }
        func reanchorPopover(to button: Button, anchorRect: CGRect) { anchor = button }
        func reanchorMainPopover() { anchor = nil }
        func closePopover(animated: Bool = true, reason: CloseReason = .action, completion: (() -> Void)? = nil) {
            popover.isShown = false
            // The app forgets the section when the popover has closed.
            MenuPanelFocus.shared.pinnedSection = nil
            completion?()
        }
    }

    private static func host() -> Host {
        MenuPanelFocus.shared = MenuPanelFocus()
        NotchService.shared = NotchService()
        SettingsRouter.shared = SettingsRouter()
        PanelLayout.closed = nil
        NotchSupport.routes = false
        let host = Host()
        for id in ["panel.mixer", "panel.network", "panel.brightness"] { host.pinnedItems.known[id] = Item() }
        return host
    }

    static func run(_ suite: TestSuite) {
        var host = host()
        func button(_ id: String) -> Button? { host.pinnedItems.known[id]?.button }
        func pinned() -> PanelSectionID? { MenuPanelFocus.shared.pinnedSection }

        host.togglePanel(at: .mixer, from: "panel.mixer")
        suite.expect(host.popover.isShown && pinned() == .mixer && host.anchor === button("panel.mixer"),
                     "a pinned tab opens alone under its own button")
        host.togglePanel(at: .network, from: "panel.network")
        suite.expect(host.popover.isShown && pinned() == .network && host.anchor === button("panel.network"),
                     "another pinned tab takes the open panel over")
        host.togglePanel(at: .network, from: "panel.network")
        suite.expect(!host.popover.isShown && pinned() == nil, "a second click closes it")

        host.togglePanel(at: .mixer, from: "panel.mixer")
        host.toggleMainPopover()
        suite.expect(host.popover.isShown && pinned() == nil && host.anchor == nil,
                     "the app icon turns it into the whole panel under itself")
        host.toggleMainPopover()
        suite.expect(!host.popover.isShown, "and closes it on the next click")

        host.togglePanel(at: .mixer, from: "panel.mixer")
        host.closePinnedPanel(unlessIn: ["panel.mixer"])
        suite.expect(host.popover.isShown, "another button leaving does not touch it")
        host.closePinnedPanel(unlessIn: ["panel.network"])
        suite.expect(!host.popover.isShown && pinned() == nil,
                     "an unpinned or uninstalled tab closes instead of becoming the whole panel")

        host.openPanel(from: "panel.mixer")
        suite.expect(host.popover.isShown && pinned() == nil && host.anchor === button("panel.mixer"),
                     "Open Panel shows the whole panel under the button it came from")
        var menuOpened = false
        host.afterClosingPanel { menuOpened = !host.popover.isShown }
        suite.expect(menuOpened, "a button's menu waits for the panel to leave")

        PanelLayout.closed = .brightness
        host.togglePanel(at: .brightness, from: "panel.brightness")
        suite.expect(!host.popover.isShown && host.settingsOpened == 1 && SettingsRouter.shared.requested == "displays",
                     "a tab that is switched off leads to its own settings")

        host = self.host()
        NotchSupport.routes = true
        host.togglePanel(at: .mixer, from: "panel.mixer")
        suite.expect(NotchService.shared.expanded && pinned() == .mixer, "the island opens the same tab alone")
        host.togglePanel(at: .network, from: "panel.network")
        suite.expect(NotchService.shared.expanded && pinned() == .network, "and switches between pinned tabs")
        host.toggleMainPopover()
        suite.expect(NotchService.shared.expanded && pinned() == nil, "the app icon brings the whole panel back")
        host.toggleMainPopover()
        suite.expect(!NotchService.shared.expanded, "and closes the island after that")
        host.togglePanel(at: .mixer, from: "panel.mixer")
        host.togglePanel(at: .mixer, from: "panel.mixer")
        suite.expect(!NotchService.shared.expanded && pinned() == nil, "a second click closes the island")
        host.togglePanel(at: .mixer, from: "panel.mixer")
        NotchService.shared.collapse()
        host.togglePanel(at: .mixer, from: "panel.mixer")
        suite.expect(NotchService.shared.expanded && pinned() == .mixer,
                     "a click after the island closed by itself opens it again")
        NotchService.shared.showingSections = true
        host.togglePanel(at: .mixer, from: "panel.mixer")
        suite.expect(NotchService.shared.expanded && !NotchService.shared.showingSections && pinned() == .mixer,
                     "the island's list of sections gives way to the tab")
    }
}
