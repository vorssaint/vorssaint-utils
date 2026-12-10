// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Cleaner's duplicates tab: scan the home folder for identical files and
/// move extra copies to the Trash. One copy of each file always stays.
struct DuplicatesView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var finder = DuplicateFileFinder.shared
    @State private var minimumSize = DuplicateFileSupport.minimumSizes[1]

    var body: some View {
        Group {
            switch finder.phase {
            case .idle: setup
            case .scanning: busy(l10n.s.uninstallerScanning, cancellable: true)
            case .results: results
            case .removing: busy(l10n.s.uninstallerRemoving, cancellable: false)
            case let .done(freed, skipped): done(freed: freed, skipped: skipped)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l10n.s.duplicatesIntro)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(l10n.s.largeFilesMinSize)
                Picker("", selection: $minimumSize) {
                    ForEach(DuplicateFileSupport.minimumSizes, id: \.self) { size in
                        Text(Self.byteString(size)).tag(size)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
            }
            Button(l10n.s.duplicatesScan) { finder.scan(minimumSize: minimumSize) }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: 520, alignment: .leading)
    }

    private func busy(_ message: String, cancellable: Bool) -> some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(message).foregroundStyle(.secondary)
            if cancellable {
                Button(l10n.s.uninstallerCancel) { finder.reset() }
            }
        }
        .padding(40)
    }

    private var results: some View {
        VStack(spacing: 0) {
            if finder.groups.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(l10n.s.duplicatesNone).foregroundStyle(.secondary)
                    Button(l10n.s.uninstallerCancel) { finder.reset() }
                }
                .padding(40)
            } else {
                List {
                    ForEach(finder.groups) { group in
                        Section {
                            let best = bestID(in: group)
                            ForEach(group.items) { item in row(item, isBest: item.id == best) }
                        } header: {
                            HStack {
                                Text("\(Self.byteString(group.size))  ·  "
                                     + String(format: l10n.s.duplicatesCopiesFormat, group.items.count)
                                     + "  ·  "
                                     + String(format: l10n.s.duplicatesFreesFormat,
                                              Self.byteString(group.size * Int64(group.items.count - 1))))
                                    .lineLimit(1).truncationMode(.tail)
                                Spacer()
                                Button(l10n.s.duplicatesSelectOthers) {
                                    finder.smartSelect(.keepBest, in: group.id)
                                }
                                .controlSize(.small)
                                .fixedSize()
                            }
                        }
                    }
                }
                .listStyle(.inset)
                Divider()
                footer
            }
        }
    }

    private func row(_ item: DuplicateFileFinder.Item, isBest: Bool) -> some View {
        let place = DuplicateFileSupport.placement(of: item.url, home: Self.home)
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { currentlyIncluded(item) },
                set: { finder.setInclude($0, for: item.id) }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
                Text(prettyFolder(item.url))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.head)
                if let risk = place.risk {
                    Label(riskText(risk), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                } else if isBest {
                    Label(l10n.s.duplicatesBestCopy, systemImage: "star.fill")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                finder.keepOnly(item.id)
            } label: {
                Image(systemName: "checkmark.shield")
            }
            .buttonStyle(.plain)
            .help(l10n.s.duplicatesKeepThis)
            .accessibilityLabel(l10n.s.duplicatesKeepThis)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.plain)
            .help(l10n.s.cleanerRevealInFinder)
            .accessibilityLabel(l10n.s.cleanerRevealInFinder)
        }
        .padding(.vertical, 2)
        .listRowBackground(place.risk == nil ? Color.clear : Color.red.opacity(0.08))
        .help(detailsHelp(item, place: place))
        .contextMenu {
            Button(l10n.s.duplicatesKeepThis) { finder.keepOnly(item.id) }
        }
    }

    private static var home: URL { URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true) }

    private func bestID(in group: DuplicateFileFinder.Group) -> UUID? {
        let copies = group.items.map { DuplicateFileSupport.Copy(url: $0.url, modified: $0.modified) }
        guard copies.count > 1 else { return nil }
        return group.items[DuplicateFileSupport.bestIndex(of: copies, home: Self.home)].id
    }

    private func riskText(_ risk: DuplicateFileSupport.Risk) -> String {
        switch risk {
        case .synced: return l10n.s.duplicatesRiskSynced
        case .project: return l10n.s.duplicatesRiskProject
        case .virtualMachine: return l10n.s.duplicatesRiskVM
        }
    }

    /// The app or folder a copy is tied to, worked out from where it sits.
    /// System folders use their localised Finder names.
    private func tiedToName(_ place: DuplicateFileSupport.Placement) -> String? {
        guard !place.tiedTo.isEmpty else { return nil }
        if place.isTemporary || place.isOrganized {
            return FileManager.default.displayName(atPath: Self.home.appendingPathComponent(place.tiedTo).path)
        }
        return place.tiedTo
    }

    private func detailsHelp(_ item: DuplicateFileFinder.Item, place: DuplicateFileSupport.Placement) -> String {
        var lines = [item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")]
        if let name = tiedToName(place) { lines.append(String(format: l10n.s.duplicatesTiedToFormat, name)) }
        if let risk = place.risk { lines.append(riskText(risk)) }
        return lines.joined(separator: "\n")
    }

    private var footer: some View {
        let info = VStack(alignment: .leading, spacing: 1) {
            Text(String(format: l10n.s.uninstallerSelectedFormat,
                        finder.selectedCount, finder.groups.reduce(0) { $0 + $1.items.count }))
                .font(.system(size: 12, weight: .medium))
            Text(Self.byteString(finder.selectedSize) + "  ·  " + l10n.s.duplicatesKeepNote)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        let selecting = HStack {
            Menu(l10n.s.duplicatesSmartSelect) {
                Button(l10n.s.duplicatesKeepBest) { finder.smartSelect(.keepBest) }
                Button(l10n.s.duplicatesKeepNewest) { finder.smartSelect(.keepNewest) }
                Button(l10n.s.duplicatesKeepOldest) { finder.smartSelect(.keepOldest) }
                Button(l10n.s.duplicatesTemporaryOnly) { finder.smartSelect(.temporaryOnly) }
            }
            .fixedSize()
            .help(l10n.s.duplicatesSkipNote)
            Button(l10n.s.uninstallerSelectNone) { finder.clearSelection() }
                .disabled(finder.selectedCount == 0)
        }
        let acting = HStack {
            Button(l10n.s.uninstallerCancel) { finder.reset() }
            Button(l10n.s.largeFilesMoveToTrash) { finder.trashSelected() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(finder.selectedCount == 0)
        }
        // In a narrow panel the buttons drop under the counts, then onto two rows.
        return ViewThatFits(in: .horizontal) {
            HStack { info; Spacer(); selecting; acting }
            VStack(alignment: .leading, spacing: 8) { info; HStack { selecting; Spacer(); acting } }
            VStack(alignment: .leading, spacing: 8) { info; selecting; HStack { Spacer(); acting } }
        }
        .padding(12)
    }

    private func done(freed: Int64, skipped: [DuplicateFileFinder.Skipped]) -> some View {
        VStack(spacing: 10) {
            Image(systemName: skipped.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 34))
                .foregroundStyle(skipped.isEmpty ? .green : .orange)
            Text(l10n.s.uninstallerDoneTitle).font(.title3.bold())
            Text(String(format: l10n.s.uninstallerFreedFormat, Self.byteString(freed)))
                .foregroundStyle(.secondary)
            if !skipped.isEmpty {
                // Every copy that stayed is listed, so nothing left behind
                // goes unnoticed.
                Text(l10n.s.uninstallerSomeFailed)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                List(skipped) { skippedRow($0) }
                    .listStyle(.inset)
                    .frame(maxWidth: 560, minHeight: 80, maxHeight: 260)
            }
            Button(l10n.s.uninstallerAnother) { finder.reset() }
                .buttonStyle(.borderedProminent)
        }
        .padding(skipped.isEmpty ? 40 : 20)
    }

    private func skippedRow(_ skipped: DuplicateFileFinder.Skipped) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: skipped.item.url.path))
                .resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(skipped.item.name).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
                Text(prettyFolder(skipped.item.url))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.head)
                if let reason = skipReasonText(skipped.reason) {
                    Text(reason)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([skipped.item.url])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.plain)
            .help(l10n.s.cleanerRevealInFinder)
            .accessibilityLabel(l10n.s.cleanerRevealInFinder)
        }
        .padding(.vertical, 2)
    }

    /// Why a copy stayed. A copy the Trash refused needs no line of its own:
    /// the heading above the list already says so.
    private func skipReasonText(_ reason: DuplicateFileSupport.SkipReason) -> String? {
        switch reason {
        case .noCopyLeft: return l10n.s.duplicatesSkippedNoCopy
        case .changed: return l10n.s.duplicatesSkippedChanged
        case .trashFailed: return nil
        }
    }

    private func currentlyIncluded(_ item: DuplicateFileFinder.Item) -> Bool {
        for group in finder.groups {
            if let found = group.items.first(where: { $0.id == item.id }) { return found.include }
        }
        return false
    }

    private func prettyFolder(_ url: URL) -> String {
        url.deletingLastPathComponent().path
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private static func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
