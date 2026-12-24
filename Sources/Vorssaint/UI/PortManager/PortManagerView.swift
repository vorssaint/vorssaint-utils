// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct PortManagerView: View {
    @ObservedObject private var service = PortManagerService.shared
    @State private var pending: PortManagerConfirmation?
    @ObservedObject private var l10n = L10n.shared

    private var strings: PortManagerFeatureStrings { FeatureStrings.portManager(l10n.language) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "network")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(strings.title).font(.headline)
                Spacer()
                PortManagerViewMenu(service: service, strings: strings)
                Button {
                    service.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain).help(strings.refresh)
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(strings.filter, text: $service.query).textFieldStyle(.plain)
                if service.isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(9).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 14).padding(.bottom, 8)
            Divider()
            if service.refreshFailed {
                Label(strings.loadFailed, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
            }
            if service.filteredEntries.isEmpty {
                if service.refreshFailed {
                    Spacer()
                } else if service.hasLoadedOnce {
                    emptyState
                } else {
                    loadingState
                }
            } else {
                List {
                    if service.groupBySource {
                        ForEach(service.groups) { group in
                            PortManagerGroupHeader(group: group, service: service,
                                                   strings: strings, fontSize: 12) {
                                if $0.scrollingList.isEmpty { pending = $0 } else { $0.ask(cancel: l10n.s.uninstallerCancel) }
                            }
                                .listRowSeparator(.hidden)
                            ForEach(group.entries) { entry in
                                portRow(entry)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    } else {
                        ForEach(service.filteredEntries) { entry in
                            portRow(entry)
                                .listRowSeparator(.hidden)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { service.refresh() }
        .alert(pending?.title ?? "",
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button(l10n.s.uninstallerCancel, role: .cancel) { pending = nil }
            Button(pending?.action ?? strings.kill, role: .destructive) {
                pending?.perform()
                pending = nil
            }
        } message: {
            Text(pending?.message ?? "")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "network.slash").font(.system(size: 25)).foregroundStyle(.tertiary)
            Text(strings.empty).font(.callout).foregroundStyle(.secondary)
            Text(strings.emptyHint).font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var loadingState: some View {
        VStack {
            Spacer()
            ProgressView().controlSize(.small)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func portRow(_ entry: PortManagerEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "network")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(String(entry.port))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text(entry.protocolName)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4).padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    if PortManagerSupport.listensOnAllInterfaces(entry.address) {
                        PortManagerAllInterfacesBadge(strings: strings, fontSize: 9)
                    }
                }
                Text(entry.processName)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Text("PID \(String(entry.pid))  •  \(entry.address)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if AppFeature.killProcess.isAvailable {
                HStack(spacing: 4) {
                    Button(strings.kill) { pending = .entry(entry, force: false, strings: strings, service: service) }
                        .buttonStyle(.bordered).controlSize(.mini)
                        .disabled(entry.startedAt == nil
                                  || KillProcessService.isProtected(pid: entry.pid, name: entry.processName))
                    Button {
                        pending = .entry(entry, force: true, strings: strings, service: service)
                    } label: { Image(systemName: "bolt.fill") }
                        .buttonStyle(.bordered).controlSize(.mini)
                        .accessibilityLabel(strings.forceKill)
                        .disabled(entry.startedAt == nil
                                  || KillProcessService.isProtected(pid: entry.pid, name: entry.processName))
                }
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .contextMenu {
            PortManagerRowActions(entry: entry, language: l10n.language)
        }
    }
}

struct PortManagerRowActions: View {
    let entry: PortManagerEntry
    let language: AppLanguage

    var body: some View {
        let strings = FeatureStrings.portManager(language)
        Button(strings.copyPort) { copy(String(entry.port)) }
        Button(FeatureStrings.killProcess(language).copyPID) { copy(String(entry.pid)) }
        Button(strings.copyAddress) { copy(entry.address) }
        if let url = PortManagerSupport.browserURL(for: entry) {
            Divider()
            Button(FeatureStrings.commandBar(language).openInBrowser) {
                if !NSWorkspace.shared.open(url) { NSSound.beep() }
            }
        }
    }

    private func copy(_ value: String) {
        GeneralPasteboardAccess.shared.async({
            NSPasteboard.general.clearContents()
            NSPasteboard.general.declareVorssaintSource()
            return NSPasteboard.general.setString(value, forType: .string)
        }, then: { copied in
            if !copied { NSSound.beep() }
        })
    }
}

/// A termination waiting for the user's answer, for one row or a whole group.
struct PortManagerConfirmation {
    let title: String
    let message: String
    let action: String
    /// A group too long for an alert's text, which would push its buttons off
    /// the screen. It is shown in a box that scrolls instead.
    var scrollingList: [String] = []
    let perform: () -> Void

    /// Asks in an alert of its own, for the Dynamic Island and for long lists.
    func ask(cancel: String) {
        DispatchQueue.main.async {
            guard NSAlert.confirmAboveIsland(title, message: message, action: action, destructive: true,
                                             cancel: cancel,
                                             accessory: scrollingList.isEmpty ? nil : Self.box(scrollingList))
            else { return }
            perform()
        }
    }

    static func box(_ lines: [String]) -> NSView {
        let list = NSHostingView(rootView: ScrollView {
            Text(lines.joined(separator: "\n"))
                .font(.system(size: NSFont.smallSystemFontSize))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6)))
        list.frame = NSRect(x: 0, y: 0, width: 280, height: 260)
        return list
    }

    static func entry(_ entry: PortManagerEntry, force: Bool, strings: PortManagerFeatureStrings,
                      service: PortManagerService) -> PortManagerConfirmation {
        .init(title: String(format: strings.terminateFormat, entry.processName),
              message: String(format: strings.terminateMessageFormat, entry.port, entry.pid),
              action: force ? strings.forceKill : strings.kill,
              perform: { service.terminate(entry, force: force) })
    }

    /// Names every program before anything is stopped.
    static func group(_ name: String, targets: [PortManagerStopTarget], strings: PortManagerFeatureStrings,
                      service: PortManagerService) -> PortManagerConfirmation {
        let list = targets.map { target in
            "\(target.name) (PID \(String(target.pid))): \(target.ports.map(String.init).joined(separator: ", "))"
        }
        let scrolls = list.count > 20
        return .init(title: String(format: strings.killGroupTitleFormat, name),
                     message: ([strings.killGroupMessage] + (scrolls ? [] : [""] + list)).joined(separator: "\n"),
                     action: strings.killAll,
                     scrollingList: scrolls ? list : [],
                     perform: { service.terminate(targets) })
    }
}

/// Grouping, order and which kind of source to show.
struct PortManagerViewMenu: View {
    @ObservedObject var service: PortManagerService
    let strings: PortManagerFeatureStrings

    var body: some View {
        Menu {
            Toggle(strings.groupBySource, isOn: $service.groupBySource)
            Picker(strings.sortBy, selection: $service.sortOrder) {
                Text(strings.sortPort).tag(PortManagerSortOrder.port)
                Text(FeatureStrings.killProcess(L10n.shared.language).columnProcess).tag(PortManagerSortOrder.name)
                Text(strings.sortNewest).tag(PortManagerSortOrder.newest)
            }
            Picker(strings.show, selection: $service.kindFilter) {
                Text(strings.showAll).tag(PortManagerSource.Kind?.none)
                ForEach(PortManagerSource.Kind.allCases, id: \.self) { kind in
                    Text(strings.sourceName(kind)).tag(PortManagerSource.Kind?.some(kind))
                }
            }
        } label: {
            Image(systemName: service.kindFilter == nil
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(strings.viewOptions)
        .accessibilityLabel(strings.viewOptions)
    }
}

/// Names what started the rows under it, with one button for a project's programs.
struct PortManagerGroupHeader: View {
    let group: PortManagerGroup
    let service: PortManagerService
    let strings: PortManagerFeatureStrings
    let fontSize: CGFloat
    let confirm: (PortManagerConfirmation) -> Void

    var body: some View {
        let source = group.source
        let title = source.kind == .other ? strings.sourceName(.other) : source.name
        let detail = source.kind == .project
            ? (source.path as NSString).abbreviatingWithTildeInPath
            : source.kind == .other ? nil : strings.sourceName(source.kind)
        let targets = service.stopTargets(for: group)
        HStack(spacing: 8) {
            Image(systemName: symbol(source.kind))
                .font(.system(size: fontSize - 1, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: fontSize, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    Text(detail)
                        .font(.system(size: fontSize - 2.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .help(source.kind == .project ? source.path : title)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if targets.count > 1 {
                Button(strings.killAll) {
                    confirm(.group(title, targets: targets, strings: strings, service: service))
                }
                .buttonStyle(.bordered).controlSize(.mini)
            }
        }
        .padding(.top, 4)
    }

    private func symbol(_ kind: PortManagerSource.Kind) -> String {
        switch kind {
        case .project: return "folder"
        case .service: return "gearshape.2"
        case .app: return "app"
        case .other: return "questionmark.circle"
        }
    }
}

/// Marks a listener bound to every interface, so the rows other machines on the
/// network may reach stand out from the local-only ones. Local rows stay unmarked.
/// The menu panel is too narrow for the label in most languages, so it shows the
/// globe alone and leaves the label to the tooltip and VoiceOver.
struct PortManagerAllInterfacesBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let strings: PortManagerFeatureStrings
    let fontSize: CGFloat
    var showsLabel = true

    var body: some View {
        let tint = PanelMetricColor.orange(for: colorScheme)
        HStack(spacing: 2.5) {
            Image(systemName: "globe")
            if showsLabel {
                Text(strings.allInterfaces).lineLimit(1)
            }
        }
        .font(.system(size: fontSize, weight: .bold, design: .rounded))
        .foregroundStyle(tint)
        .padding(.horizontal, 4).padding(.vertical, 1.5)
        .background(tint.opacity(0.14), in: Capsule())
        .help(strings.allInterfacesHelp)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(strings.allInterfaces)
        .accessibilityHint(strings.allInterfacesHelp)
    }
}
