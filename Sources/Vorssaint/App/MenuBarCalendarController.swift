// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// Its own status item and panel, independent of the main Vorssaint item. The
/// feature's availability key owns the lifetime, so uninstalling or switching
/// the feature off removes the item and closes the panel.
final class MenuBarCalendarController: NSObject {
    static let shared = MenuBarCalendarController()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var clockTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var serviceSubscription: AnyCancellable?
    private var isObserving = false
    private var renderedIconKey: String?

    private override init() { super.init() }

    func syncWithPreferences() {
        guard MenuBarCalendarSupport.isEnabled else { stop(); return }
        installStatusItemIfNeeded()
        startObserving()
        MenuBarCalendarService.shared.syncWithPreferences()
        refreshTitle()
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "VorssaintMenuBarCalendar"
        item.behavior = []
        item.isVisible = true
        if let button = item.button {
            button.image = nil
            button.imagePosition = .noImage
            button.font = MenuBarRenderer.statusFont(stacked: false)
            button.alignment = .center
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        for name in [UserDefaults.didChangeNotification,
                     NSLocale.currentLocaleDidChangeNotification,
                     .NSSystemClockDidChange, .NSSystemTimeZoneDidChange,
                     .NSCalendarDayChanged, NSApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.syncWithPreferences()
                    self?.refreshTitle()
                })
        }
        serviceSubscription = MenuBarCalendarService.shared.$events
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshTitle() }
    }

    private func stopObserving() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        serviceSubscription = nil
        isObserving = false
    }

    func refreshTitle() {
        guard let statusItem, let button = statusItem.button else { return }
        let language = L10n.shared.language
        let locale = language.formattingLocale()
        let text = FeatureStrings.menuBarCalendar(language)
        let now = Date()
        let style = MenuBarCalendarSupport.style
        let custom = MenuBarCalendarSupport.customFormat
        let seconds = MenuBarCalendarSupport.showsSeconds
        let layout = MenuBarCalendarSupport.layout
        let title = MenuBarCalendarSupport.title(
            now: now, events: MenuBarCalendarService.shared.events,
            style: style, customFormat: custom, showsSeconds: seconds,
            showsNextEvent: MenuBarCalendarSupport.showsNextEvent,
            locale: locale, untitled: FeatureStrings.notchCalendar(language).untitled,
            layout: layout)
        let renderedTitle = title.isEmpty ? text.title : title
        let stacked = renderedTitle.contains("\n")
        let font = MenuBarRenderer.statusFont(stacked: stacked)
        let attributed = NSMutableAttributedString(string: renderedTitle)
        attributed.addAttribute(.font, value: font,
                                range: NSRange(location: 0, length: attributed.length))
        if stacked {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byClipping
            paragraph.minimumLineHeight = MenuBarRenderer.statusLineHeight(stacked: true)
            paragraph.maximumLineHeight = MenuBarRenderer.statusLineHeight(stacked: true)
            attributed.addAttribute(.paragraphStyle, value: paragraph,
                                    range: NSRange(location: 0, length: attributed.length))
            attributed.addAttribute(.baselineOffset, value: -0.4,
                                    range: NSRange(location: 0, length: attributed.length))
        }
        if !attributed.isEqual(to: button.attributedTitle) {
            button.font = font
            button.attributedTitle = attributed
        }
        if statusItem.length != NSStatusItem.variableLength {
            statusItem.length = NSStatusItem.variableLength
        }
        if MenuBarCalendarSupport.showsIcon {
            let iconStyle = MenuBarCalendarSupport.iconStyle
            let iconKey = MenuBarCalendarIcon.cacheKey(
                style: iconStyle, now: now, locale: locale)
            if renderedIconKey != iconKey {
                button.image = MenuBarCalendarIcon.image(
                    style: iconStyle, now: now, locale: locale)
                renderedIconKey = iconKey
            }
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
        } else {
            button.image = nil
            renderedIconKey = nil
            button.imagePosition = .noImage
        }
        button.toolTip = tooltip(now: now, locale: locale, language: language)
        button.setAccessibilityLabel(renderedTitle.replacingOccurrences(of: "\n", with: " "))
        scheduleClock(format: MenuBarCalendarSupport.dateFormat(
            style: style, customFormat: custom, showsSeconds: seconds,
            locale: locale, layout: layout))
    }

    private func tooltip(now: Date, locale: Locale, language: AppLanguage) -> String {
        let style = MenuBarCalendarSupport.style
        let layout = MenuBarCalendarSupport.layout
        let wantsNextEvent = style == .layout
            ? layout.rows.flatMap { $0 }.contains(.nextEvent)
            : MenuBarCalendarSupport.showsNextEvent
        var parts = [now.formatted(
            .dateTime.weekday(.wide).month(.wide).day().year()
                .hour().minute().locale(locale))]
        if let event = MenuBarCalendarSupport.nextEvent(
            MenuBarCalendarService.shared.events, now: now) {
            let strings = FeatureStrings.notchCalendar(language)
            let name = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let start = NotchCalendarSupport.tileStartText(
                event.start, now: now, locale: locale)
            parts.append("\(name.isEmpty ? strings.untitled : name) · \(start)")
            if !event.location.isEmpty { parts.append(event.location) }
        } else if wantsNextEvent {
            parts.append(FeatureStrings.menuBarCalendar(language).description)
        }
        return parts.joined(separator: "\n")
    }

    private func scheduleClock(format: String) {
        clockTimer?.invalidate()
        let seconds = format.contains("s")
        let now = Date()
        let fire: Date
        if seconds {
            fire = now.addingTimeInterval(1)
        } else {
            let nextMinute = Calendar.current.nextDate(
                after: now, matching: DateComponents(second: 0),
                matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
            fire = nextMinute.addingTimeInterval(0.1)
        }
        let timer = Timer(fireAt: fire, interval: seconds ? 1 : 60,
                          target: self, selector: #selector(clockTick),
                          userInfo: nil, repeats: true)
        timer.tolerance = seconds ? 0.1 : 1
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    @objc private func clockTick() { refreshTitle() }

    @objc private func clicked() {
        guard let button = statusItem?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu(button)
        } else {
            togglePopover(button)
        }
    }

    private func togglePopover(_ button: NSStatusBarButton) {
        if let popover, popover.isShown { popover.performClose(nil); return }
        let popover = self.popover ?? makePopover()
        self.popover = popover
        MenuBarCalendarService.shared.refresh()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func makePopover() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hosting = NSHostingController(rootView: MenuBarCalendarView())
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        AppAppearanceController.shared.follow(panel: popover)
        return popover
    }

    private func showContextMenu(_ button: NSStatusBarButton) {
        guard let item = statusItem else { return }
        popover?.performClose(nil)
        let language = L10n.shared.language
        let strings = FeatureStrings.menuBarCalendar(language)
        let calendarStrings = FeatureStrings.notchCalendar(language)
        let menu = NSMenu()
        let open = NSMenuItem(title: calendarStrings.openCalendar,
                              action: #selector(openCalendarApp), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let settings = NSMenuItem(title: strings.title,
                                  action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        item.menu = menu
        button.performClick(nil)
        DispatchQueue.main.async { item.menu = nil }
    }

    @objc private func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openSettings() {
        SettingsRouter.shared.request(FeatureSettingsDestination(
            .general, sectionAnchor: .panelConfiguration))
        (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
    }

    func stop() {
        clockTimer?.invalidate(); clockTimer = nil
        renderedIconKey = nil
        popover?.performClose(nil)
        popover = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        stopObserving()
        MenuBarCalendarService.shared.stop()
    }
}
