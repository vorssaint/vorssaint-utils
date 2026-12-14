// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import SwiftUI

/// Only visible browsers enumerate the library. The island, settings and
/// editor share loading, refresh, preview and recovery behavior.
struct RecorderProjectList: View {
    let open: (RecorderProject.Selection) -> Void
    @Environment(\.notchPresentation) private var island
    @ObservedObject private var l10n = L10n.shared
    @State private var result: Result<[RecorderProject.Entry], Error>?
    @State private var refresh = 0

    var body: some View {
        Group {
            switch result {
            case nil:
                ProgressView().controlSize(.small)
            case .failure:
                placeholder(RecorderProjectStrings.current.openFailed, symbol: "exclamationmark.triangle")
            case .success(let entries) where entries.isEmpty:
                placeholder(RecorderProjectStrings.current.empty, symbol: "folder")
            case .success(let entries):
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }
                    .padding(2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: RecorderProject.libraryDidChange)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)) { _ in refresh += 1 }
        .task(id: refresh) {
            do {
                let entries = try await RecorderProject.browserEntries()
                if !Task.isCancelled { result = .success(entries) }
            } catch {
                if !Task.isCancelled { result = .failure(error) }
            }
        }
    }

    private func placeholder(_ message: String, symbol: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(message).font(.callout).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button { refresh += 1 } label: {
                Label(RecorderProjectStrings.current.refresh, systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
    }

    private func row(_ entry: RecorderProject.Entry) -> some View {
        let title: String = {
            if case .draft = entry.selection { return RecorderProjectStrings.current.recovered }
            return entry.folder.lastPathComponent
        }()
        return HStack(spacing: 6) {
            Button { open(entry.selection) } label: {
                HStack(spacing: 10) {
                    RecorderProjectPreview(entry: entry)
                        .frame(width: island ? 76 : 104, height: island ? 46 : 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
                        if entry.canOpen {
                            Text(entry.modified, format: .dateTime.year().month().day().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(RecorderProjectStrings.current.openFailed)
                                .font(.caption).foregroundStyle(.orange).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(title)
            .disabled(!entry.canOpen)
            .accessibilityHint(entry.canOpen ? RecorderProjectStrings.current.open : RecorderProjectStrings.current.openFailed)
            if entry.canOpen && !entry.versions.isEmpty {
                Menu {
                    ForEach(Array(entry.versions.enumerated()), id: \.element.id) { index, version in
                        Button {
                            open(.project(entry.folder, version: version.id))
                        } label: {
                            Text("\(index + 1) · \(version.date.formatted(date: .abbreviated, time: .standard))")
                        }
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(RecorderProjectStrings.current.versions)
                .accessibilityLabel(RecorderProjectStrings.current.versions)
            }
            RecorderLibraryFolderButton(project: entry.folder)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .padding(.trailing, 6)
        }
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct RecorderLibraryFolderButton: View {
    @Environment(\.notchPresentation) private var island
    @ObservedObject private var l10n = L10n.shared

    var project: URL?

    var body: some View {
        Button {
            if island { NotchService.shared.perform(reveal) } else { reveal() }
        } label: {
            Label {
                Text("Vorssaint Projects")
            } icon: {
                Image(systemName: "folder")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
        }
        .help(l10n.s.mediaOpenInFinder)
        .accessibilityLabel(l10n.s.mediaOpenInFinder + " " + (project ?? RecorderProject.library).lastPathComponent)
    }

    private func reveal() {
        if let project {
            NSWorkspace.shared.activateFileViewerSelecting([project])
            return
        }
        let library = RecorderProject.library
        NSWorkspace.shared.open(FileManager.default.fileExists(atPath: library.path)
            ? library : library.deletingLastPathComponent())
    }
}

private struct RecorderProjectPreview: View {
    let entry: RecorderProject.Entry
    @State private var preview: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let preview {
                Image(decorative: preview, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: failed ? "exclamationmark.triangle" : "film").foregroundStyle(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: entry.modified) {
            let image = await RecorderProject.preview(entry)
            guard !Task.isCancelled else { return }
            preview = image
            failed = image == nil
        }
    }
}
