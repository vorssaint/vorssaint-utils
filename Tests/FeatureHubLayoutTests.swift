// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Exercises the production hub's scroll layout with inert cards: installing
/// a feature must not start services just to check where its row is drawn.
enum FeatureHubLayoutTests {
    final class FeatureRuntime: ObservableObject {
        static let shared = FeatureRuntime()
        @Published var needsRestartToUnload = false
        @Published var offersNeverUsed = false
        func apply(_ preset: FeaturePreset) {}
        func relaunchApp() {}
    }

    struct Page: View {
        typealias FeatureRuntime = FeatureHubLayoutTests.FeatureRuntime
        typealias SettingsCard<Content: View> = FeatureHubLayoutTests.SettingsCard<Content>
        typealias PermissionsPortalSections = FeatureHubLayoutTests.PermissionsPortalSections
        enum Tab { case features, permissions }
        @ObservedObject var features = FeatureRuntime.shared
        let l10n = L10n.shared
        @State var tab = Tab.features
        @State var searchQuery = ""
        @State var confirmingPreset: FeaturePreset?
        @State var confirmingUninstallAll = false
        @State var confirmingNeverUsedUninstall = false
        var neverUsed: [AppFeature] { features.offersNeverUsed ? [.notch] : [] }
        let recentlyUninstalled: [AppFeature] = []
        let hub = FeatureStrings.hub(.enUS)
        let catalog = FeatureStrings.featureCatalog(.enUS)
        var categoryFilter = "all"
        var statusFilter = "all"
        func featureIsEnabled(_ feature: AppFeature) -> Bool { false }
        func clearFilters() {}
        var body: some View { content }
        func presetName(_ preset: FeaturePreset) -> String { "Preset" }
        func presetDescription(_ preset: FeaturePreset) -> String { "Description" }
        func uninstallNeverUsed() {}
        var catalogControls: some View { EmptyView() }
        var installedMenu: some View { Text("Installed features") }
        @ViewBuilder var neverUsedCard: some View {
            if features.offersNeverUsed { Text("Never used").frame(height: 120) }
        }
        var dynamicIslandCard: some View {
            Text("Dynamic Island").frame(height: 900).id(FeatureGroup.dynamicIsland)
        }
        var startingPointsCard: some View { Text("Starting points").frame(height: 120) }
        func groupCard(_ group: FeatureGroup) -> some View {
            SettingsCard {
                Text(group.rawValue)
                ForEach(AppFeature.features(in: group).filter(matchingFeatures.contains), id: \.self) { feature in
                    if isSearching || [.clipboardHistory, .mixer, .screenRecorder, .fanControl].contains(feature) {
                        FeatureRow(feature: feature).frame(height: 44)
                    } else {
                        Text(feature.rawValue).frame(height: 44)
                    }
                }
            }
            .id(group)
        }
    }

    struct PermissionsPortalSections: View {
        let hub: FeatureHubStrings
        var body: some View { Text("Permissions") }
    }

    final class FeatureRowView: NSView {
        var feature: AppFeature?
    }
    struct FeatureRow: NSViewRepresentable {
        let feature: AppFeature
        func makeNSView(context: Context) -> FeatureRowView {
            let view = FeatureRowView()
            view.feature = feature
            return view
        }
        func updateNSView(_ view: FeatureRowView, context: Context) { view.feature = feature }
    }

    static func run(_ suite: TestSuite) {
        _ = NSApplication.shared
        let runtime = FeatureRuntime.shared
        runtime.needsRestartToUnload = false
        runtime.offersNeverUsed = true
        let host = NSHostingView(rootView: Page())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 848),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.close()
            runtime.needsRestartToUnload = false
            runtime.offersNeverUsed = false
        }
        func settle(_ target: NSView? = nil, animated: Bool = false) {
            TestLayout.settle(target ?? host, animated: animated)
        }
        settle()
        guard let scroll = descendant(NSScrollView.self, in: host) else {
            suite.expect(false, "the Features page draws a scroll view")
            return
        }
        guard let document = scroll.documentView else {
            suite.expect(false, "the Features page has a scroll document")
            return
        }
        func scrollToOffset(_ y: CGFloat) {
            let bottom = max(0, document.frame.height - scroll.contentView.bounds.height)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: min(bottom, max(0, y))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        // A fixed catalog must not change height as more cards enter view.
        // Reverse direction and jump past cards, including at a wider width.
        for width: CGFloat in [560, 820] {
            window.setContentSize(NSSize(width: width, height: 848))
            settle()
            let height = document.frame.height
            suite.expect(height.isFinite && height > scroll.contentView.bounds.height,
                         "the Features catalog has a finite scrollable height at \(width)pt")
            let bottom = max(0, height - scroll.contentView.bounds.height)
            for fraction: CGFloat in [0, 0.25, 0.5, 0.75, 1, 0.9, 0.7, 0.4, 0.1, 0, 1, 0.35, 0.85, 0] {
                let target = bottom * fraction
                scrollToOffset(target)
                settle()
                suite.expect(abs(document.frame.height - height) < 2,
                             "scrolling to \(fraction) at \(width)pt does not re-estimate the catalog height")
                suite.expect(abs(scroll.contentView.bounds.minY - target) < 2,
                             "scrolling to \(fraction) at \(width)pt reaches the requested offset")
            }
        }
        window.setContentSize(NSSize(width: 560, height: 848))
        settle()
        // A notice the user can still see grows normally, without scrolling
        // the page away from its title or tab picker.
        for offset: CGFloat in [0, 40] {
            runtime.needsRestartToUnload = false
            runtime.offersNeverUsed = false
            settle()
            scrollToOffset(offset)
            settle()
            for (offers, restart) in [(true, false), (true, true), (false, true), (false, false)] {
                withAnimation(.easeOut(duration: 0.22)) {
                    runtime.offersNeverUsed = offers
                    runtime.needsRestartToUnload = restart
                }
                settle(animated: true)
                suite.expect(abs(scroll.contentView.bounds.minY - offset) < 2,
                             "a visible notice leaves the viewport at \(offset)pt")
            }
        }
        // Lay out a notice without draining the main queue, leaving the
        // asynchronous compensation pending when another action intervenes.
        for resize in [false, true] {
            runtime.needsRestartToUnload = false
            runtime.offersNeverUsed = true
            settle()
            scrollToOffset(document.frame.height / 2)
            settle()
            let previousHeight = document.frame.height
            runtime.needsRestartToUnload = true
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
            suite.expect(abs(document.frame.height - previousHeight) > 2,
                         "the notice changes layout before its pending scroll adjustment")
            if resize {
                window.setContentSize(NSSize(width: 560, height: 720))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            } else {
                scrollToOffset(scroll.contentView.bounds.minY - 240)
            }
            let requestedOffset = scroll.contentView.bounds.minY
            settle()
            suite.expect(abs(scroll.contentView.bounds.minY - requestedOffset) < 2,
                         "a pending notice adjustment does not override \(resize ? "a resized viewport" : "a new scroll or navigation")")
            window.setContentSize(NSSize(width: 560, height: 848))
            settle()
            if resize {
                // No scroll between the completed resize and the next change.
                let height = document.frame.height
                let offset = scroll.contentView.bounds.minY
                runtime.needsRestartToUnload = false
                settle()
                let movement = scroll.contentView.bounds.minY - offset
                suite.expect(abs(movement - (document.frame.height - height)) < 2,
                             "the next notice adjustment uses the resized viewport")
            }
        }
        func rowFrame(_ feature: AppFeature) -> NSRect? {
            guard let row = row(feature, in: host) else { return nil }
            return row.convert(row.bounds, to: host)
        }
        // AppKit clamps the viewport as soon as the document shrinks. If
        // the notice comes back before the queued adjustment, the new
        // bottom no longer reveals that intermediate clamp.
        for restart in [false, true] {
            runtime.needsRestartToUnload = true
            runtime.offersNeverUsed = true
            settle()
            let bottom = document.frame.height - scroll.contentView.bounds.height
            scrollToOffset(bottom - (restart ? 24 : 0))
            settle()
            guard let initial = rowFrame(.fanControl), host.bounds.contains(initial) else {
                suite.expect(false, "the last row is visible before both notice changes")
                continue
            }
            let offset = scroll.contentView.bounds.minY
            for visible in [false, true] {
                withAnimation(.easeOut(duration: 0.22)) {
                    if restart { runtime.needsRestartToUnload = visible }
                    else { runtime.offersNeverUsed = visible }
                }
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
                if !visible {
                    suite.expect(scroll.contentView.bounds.minY < offset,
                                 "removing the notice clamps the viewport before the next layout")
                }
            }
            settle(animated: true)
            let current = rowFrame(.fanControl)
            suite.expect(abs(scroll.contentView.bounds.minY - offset) < 2,
                         "two pending notice changes preserve the distance from the bottom")
            suite.expect(current.map { abs($0.midY - initial.midY) < 2 && host.bounds.contains($0) } == true,
                         "the last row stays in place across two layouts: \(String(describing: current)) vs \(initial)")
        }
        // Check the middle of the page as well as the last row: staying at
        // the document's bottom alone can hide a lost offscreen anchor.
        for feature: AppFeature in [.clipboardHistory, .mixer, .screenRecorder, .fanControl] {
            runtime.needsRestartToUnload = false
            runtime.offersNeverUsed = true
            settle()
            guard let marker = row(feature, in: host) else {
                suite.expect(false, "\(feature.rawValue) has a laid-out row before scrolling")
                continue
            }
            scrollToOffset(marker.convert(marker.bounds, to: document).midY - scroll.contentView.bounds.height / 2)
            settle()
            guard let initial = rowFrame(feature), host.bounds.contains(initial) else {
                suite.expect(false, "\(feature.rawValue) is visible before changing availability")
                continue
            }
            // Uninstall adds the restart notice above the viewport; reinstall
            // removes it. Repeat without scrolling, as in the reported failure.
            for restart in [true, false, true, false] {
                withAnimation(.easeOut(duration: 0.22)) {
                    runtime.needsRestartToUnload = restart
                }
                settle(animated: true)
                let current = rowFrame(feature)
                suite.expect(current.map { host.bounds.contains($0) } == true,
                             "\(feature.rawValue) stays visible when the offscreen restart notice is \(restart ? "added" : "removed")")
                suite.expect(current.map { abs($0.midY - initial.midY) < 2 } == true,
                             "changing the restart notice preserves \(feature.rawValue)'s position: \(String(describing: current)) vs \(initial)")
                suite.expect(abs(scroll.contentView.bounds.minY
                    - scroll.contentView.constrainBoundsRect(scroll.contentView.bounds).minY) < 2,
                             "changing the restart notice keeps the viewport inside the document")
            }
            // Uninstalling the last of three never-used features takes that
            // offer away above the viewport too, with or without a notice.
            for (offers, restart) in [(false, true), (true, false), (false, true), (true, true), (false, true)] {
                withAnimation(.easeOut(duration: 0.22)) {
                    runtime.offersNeverUsed = offers
                    runtime.needsRestartToUnload = restart
                }
                settle(animated: true)
                let current = rowFrame(feature)
                suite.expect(current.map { host.bounds.contains($0) } == true,
                             "\(feature.rawValue) stays visible when the offscreen never-used offer is \(offers ? "added" : "removed")")
                suite.expect(current.map { abs($0.midY - initial.midY) < 2 } == true,
                             "changing the never-used offer preserves \(feature.rawValue)'s position: \(String(describing: current)) vs \(initial)")
                suite.expect(abs(scroll.contentView.bounds.minY
                    - scroll.contentView.constrainBoundsRect(scroll.contentView.bounds).minY) < 2,
                             "changing the never-used offer keeps the viewport inside the document")
            }
        }
        let hub = FeatureStrings.hub(.enUS)
        func rows(matching query: String) -> Set<AppFeature> {
            let results = NSHostingView(rootView: Page(searchQuery: query))
            window.contentView = results
            settle(results)
            return Set(AppFeature.allCases.filter { row($0, in: results) != nil })
        }
        let finderTitle = AppFeature.finderNewFile.hubTitle(L10n.shared.s, hub: hub)
        suite.expect(rows(matching: finderTitle).contains(.finderNewFile),
                     "the feature catalog finds a utility by its localized name")
        suite.expect(rows(matching: hub.descSwitcher).contains(.switcher),
                     "the feature catalog finds a utility by its description")
        suite.expect(Set(AppFeature.features(in: .sound)).isSubset(of: rows(matching: hub.groupSound)),
                     "searching for a category shows its member features")
        suite.expect(rows(matching: "xqz-unmatched-feature").isEmpty,
                     "a feature query with no matches displays no catalog rows")
    }

    private static func row(_ feature: AppFeature, in view: NSView) -> FeatureRowView? {
        if let match = view as? FeatureRowView, match.feature == feature { return match }
        return view.subviews.lazy.compactMap { row(feature, in: $0) }.first
    }

    private static func descendant<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { descendant(type, in: $0) }.first
    }
}
