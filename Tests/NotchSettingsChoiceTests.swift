// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The Dynamic Island page's option rows, drawn in their card at the narrowest
/// options column. A row wider than its column centers the page and cuts it on
/// both sides, and a choice that crowds its title breaks the title letter by
/// letter. SwiftUI can measure a row of segments narrower than Settings draws
/// it, so the checks read the AppKit controls the row draws.
enum NotchSettingsChoiceTests {
    static func run(_ suite: TestSuite) {
        // The Content tab's options column at the Settings window's minimum
        // width: less the sidebar at its widest, the page's margins, and the
        // list of sections with the space after it.
        let narrowest = CGFloat(SettingsWindowSupport.minContentWidth) - 240 - 22 * 2 - 196 - 16
        // Where a row's title text starts in its card, and in a row indented
        // under a switch as the AI agents card indents its menus.
        let column = 16 + settingsRowTextInset
        let indentedColumn = column + settingsRowTextInset
        suite.expect(AgentProvider.allCases.filter(\.supportsSessionSetup) == [.claude, .codex, .opencode],
                     "session settings offer installation for Claude, Codex and OpenCode")
        for selected in [true, false] {
            let row = AgentSessionIntegrationRow(provider: .claude, selected: selected, subtitle: "Claude Code",
                                                 settingsLabel: "Settings", showsDetails: .constant(true)) {
                Toggle("Setup", isOn: .constant(false)).toggleStyle(.switch)
            } details: {
                Toggle("Details", isOn: .constant(true)).toggleStyle(.switch)
            }
            let size = NSHostingController(rootView: row).sizeThatFits(in: CGSize(width: narrowest, height: 1000))
            let options = switches(in: host(AnyView(row), width: narrowest))
            suite.expect(size.height >= 36 && options.count == (selected ? 2 : 0),
                         "the session card remains visible, and only a selected agent exposes setup and detail controls")
        }
        for (language, _) in LocalizationTests.languages {
            checkIntegrationRow(suite, language: language, width: narrowest)
            let destinations = [FeatureStrings.notch(language).files, FeatureStrings.clipboard(language).title,
                                FeatureStrings.scratchpad(language).pageTitle]
            let choices = destinations.map { ($0, AnyView(Destination(language: language, title: $0))) }
                + [(FeatureStrings.notchAgents(language).limitsAs, AnyView(Limits(language: language))),
                   (FeatureStrings.notchClipboardSize(language).entrySize, AnyView(ClipboardEntrySize(language: language)))]
            for (title, row) in choices {
                let overflow = problems(row, width: narrowest, textColumn: column)
                suite.expect(overflow.isEmpty, "\(language.rawValue): \(title) fits the narrowest Dynamic Island "
                             + "options column (\(Int(narrowest)) points): \(overflow.joined(separator: "; "))")
                suite.expect(drawsChoiceBesideTitle(row, width: 1000, segments: true),
                             "\(language.rawValue): \(title) keeps its segments beside the title where they fit")
            }
            let agents = FeatureStrings.notchAgents(language)
            let menus: [(String, AnyView, CGFloat)] = [
                (agents.readout, AnyView(Readout(language: language)), indentedColumn),
                (agents.finishAfter, AnyView(FinishAfter(language: language)), indentedColumn),
                (agents.limitAt, AnyView(LimitAt(language: language)), indentedColumn),
                (agents.budget, AnyView(Budget(language: language)), column),
                (agents.limitFocus, AnyView(LimitFocus(language: language)), column),
            ]
            for (title, row, textColumn) in menus {
                let overflow = problems(row, width: narrowest, textColumn: textColumn)
                suite.expect(overflow.isEmpty, "\(language.rawValue): \(title) fits the narrowest Dynamic Island "
                             + "options column (\(Int(narrowest)) points): \(overflow.joined(separator: "; "))")
                suite.expect(drawsChoiceBesideTitle(row, width: 1000, segments: false),
                             "\(language.rawValue): \(title) keeps its menu beside the title where it fits")
            }
        }
        // The entry size reads a stored value as the island's page does:
        // anything it does not know, nothing stored included, is comfortable.
        for (stored, segment) in [("compact", 0), ("comfortable", 1), ("", 1), ("huge", 1)] {
            let row = AnyView(ClipboardEntrySize(language: .enUS, clipboardCardSize: stored))
            let segments = controls(in: host(row, width: 1000)).compactMap { $0 as? NSSegmentedControl }.first
            suite.expect(segments?.selectedSegment == segment,
                         "the clipboard entry size shows \"\(stored)\" as \(segment == 0 ? "compact" : "comfortable")")
        }
        // An option that cannot be used reads off and cannot be switched,
        // whatever was saved: its feature is uninstalled, or something else
        // rules it out.
        for (installed, enabled) in [(true, true), (false, true), (true, false)] {
            FeatureRuntime.shared.installed = installed
            let row = AnyView(SettingsFeatureSwitchRow(symbol: "text.quote", title: "Lyrics", isOn: .constant(true),
                                                       feature: .notchLyrics, enabled: enabled))
            let toggle = switches(in: host(row, width: 500)).first
            let usable = installed && enabled
            suite.expect(toggle?.state == (usable ? NSControl.StateValue.on : .off) && toggle?.isEnabled == usable,
                         "a saved option switched on reads \(usable ? "on" : "off and disabled") while its feature is "
                         + (installed ? "installed" : "uninstalled") + (enabled ? "" : " and something else rules it out"))
        }
        FeatureRuntime.shared.installed = true
    }

    private static func checkIntegrationRow(_ suite: TestSuite, language: AppLanguage, width: CGFloat) {
        let strings = FeatureStrings.agentInteractionProviders(language)
        let actions = FeatureStrings.agentInteraction(language)
        suite.expect(strings.selectSupportedAgent.contains("OpenCode")
                     && strings.sessionClients(for: .opencode) == "OpenCode Desktop · OpenCode CLI"
                     && strings.openCodeHint.contains("OpenCode Desktop") && !strings.openCodeHint.contains("Codex"),
                     "\(language.rawValue): OpenCode setup identifies its two clients and has its own instructions")
        for (provider, expanded) in AgentProvider.allCases.filter(\.supportsSessionSetup).flatMap({ [($0, false), ($0, true)] }) {
            let subtitle = strings.sessionClients(for: provider)
            let row = AgentSessionIntegrationRow(provider: provider, selected: true, subtitle: subtitle, settingsLabel: strings.manageIntegration,
                                                 showsDetails: .constant(expanded)) {
                Button(strings.completeSetup) {}.controlSize(.small)
                if provider == .codex {
                    Text(strings.codexSupport).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            } details: {
                if provider == .opencode {
                    Text(strings.openCodeHint).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
                SettingsActionRow {
                    Button(strings.reinstall) {}
                    Button(actions.uninstall) {}
                }
                .controlSize(.small)
            }
            let measured = NSHostingController(rootView: SettingsCard { row })
                .sizeThatFits(in: CGSize(width: width, height: 1000))
            suite.expect(measured.width <= width + 0.5,
                         "\(language.rawValue): \(provider.displayName) integration actions fit a \(Int(width))-point card")
        }

        // At a width that fits either translated action individually, the two
        // installed-state buttons must stack. At desktop width they share a line.
        let reinstall = FeatureStrings.agentInteractionProviders(language).reinstall
        let remove = FeatureStrings.agentInteraction(language).uninstall
        let wide = CGSize(width: 1000, height: 500)
        let first = NSHostingController(rootView: Button(reinstall) {}.controlSize(.small)).sizeThatFits(in: wide)
        let second = NSHostingController(rootView: Button(remove) {}.controlSize(.small)).sizeThatFits(in: wide)
        let actionRow = NSHostingController(rootView: SettingsActionRow {
            Button(reinstall) {}
            Button(remove) {}
        }.controlSize(.small))
        let stacked = actionRow.sizeThatFits(in: CGSize(width: max(first.width, second.width) + 1, height: 500))
        let inline = actionRow.sizeThatFits(in: wide)
        suite.expect(stacked.height > inline.height + 5,
                     "\(language.rawValue): integration actions wrap to two rows at narrow widths")
    }

    /// The switches a row draws: SwiftUI draws its switch style as an AppKit switch.
    private static func switches(in view: NSView) -> [NSSwitch] {
        view.subviews.flatMap { subview -> [NSSwitch] in
            if let control = subview as? NSSwitch { return [control] }
            return switches(in: subview)
        }
    }

    /// How the row, in its card, fails this width: drawn past the card's
    /// content, squeezed, or crowding its title.
    private static func problems(_ row: AnyView, width: CGFloat, textColumn: CGFloat) -> [String] {
        var found = Set<String>()
        let measured = NSHostingController(rootView: SettingsCard { row })
            .sizeThatFits(in: CGSize(width: width, height: 1000)).width
        if measured > width { found.insert("the card measures \(Int(measured)) points") }
        let host = host(row, width: width)
        let fitsOneLine = host.fittingSize.width <= width
        for control in controls(in: host) {
            let frame = alignmentFrame(of: control, in: host)
            if frame.minX < 16 - 0.5 || frame.maxX > width - 16 + 0.5 {
                found.insert("a \(type(of: control)) drawn at \(Int(frame.minX))...\(Int(frame.maxX)), past the card's content")
            }
            if let segments = control as? NSSegmentedControl, control.frame.width < segments.fittingSize.width - 0.5 {
                found.insert("segments squeezed to \(Int(control.frame.width)) of \(Int(segments.fittingSize.width)) points")
            }
            // A choice drawn beside the title, rather than under it where the
            // title's text starts, squeezes the title unless the row fits on
            // one line. A menu too wide for that column may start under the
            // icon instead, but only then.
            guard !fitsOneLine else { continue }
            let underText = abs(frame.minX - textColumn) <= 0.5
            let underIcon = abs(frame.minX - (textColumn - settingsRowTextInset)) <= 0.5
            if !underText, !underIcon {
                found.insert("a \(type(of: control)) at \(Int(frame.minX)) crowds the title")
            } else if underIcon, control is NSSegmentedControl || textColumn + frame.width <= width - 16 + 0.5 {
                found.insert("a \(type(of: control)) under the icon at \(Int(frame.minX)) though it fits under the title")
            }
        }
        return found.sorted()
    }

    /// Whether the row draws its choice at the card's trailing edge, beside
    /// the title, when laid out at this width.
    private static func drawsChoiceBesideTitle(_ row: AnyView, width: CGFloat, segments: Bool) -> Bool {
        let host = host(row, width: width)
        return controls(in: host).contains { control in
            (control is NSSegmentedControl) == segments
                && abs(alignmentFrame(of: control, in: host).maxX - (width - 16)) <= 0.5
        }
    }

    private static func host(_ row: AnyView, width: CGFloat) -> NSHostingView<SettingsCard<AnyView>> {
        let host = NSHostingView(rootView: SettingsCard { row })
        host.frame = NSRect(x: 0, y: 0, width: width, height: 400)
        host.layoutSubtreeIfNeeded()
        return host
    }

    /// The controls a row draws: segmented controls and pop-up buttons, or
    /// the focus ring macOS 26 and later leaves at a menu drawn by SwiftUI.
    /// Older versions also draw the card's background, the icon tile and each
    /// segment as views of their own; none of them is a choice.
    private static func controls(in view: NSView) -> [NSView] {
        view.subviews.flatMap { subview -> [NSView] in
            if subview is NSSegmentedControl || subview is NSPopUpButton
                || String(describing: type(of: subview)).contains("FocusRing") {
                return [subview]
            }
            return controls(in: subview)
        }
    }

    /// A control's frame in the host without the bezel some versions draw
    /// past the rect SwiftUI lines up.
    private static func alignmentFrame(of control: NSView, in host: NSView) -> CGRect {
        guard let superview = control.superview else { return .zero }
        return superview.convert(control.alignmentRect(forFrame: control.frame), to: host)
    }
}
