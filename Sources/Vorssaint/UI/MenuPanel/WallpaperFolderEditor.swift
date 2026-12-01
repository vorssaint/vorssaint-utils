// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct WallpaperFolderEditor: View {
    @ObservedObject var service: WallpaperService
    let text: WallpaperFeatureStrings
    let addRole: WallpaperFolderRole
    let inNotch: Bool
    let editLabel: String
    let done: () -> Void
    @State private var isEditing = false
    @State private var removedFolders: [WallpaperFolderAssignment] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(text.wallpaperFolders)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Button(text.doneRemoving, action: done)
                    .buttonStyle(.bordered)
            }

            Divider()
            if service.folders.isEmpty {
                Text(text.emptyFolders)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                assignmentGrid
            }

            if service.folderAddFailed {
                Label(text.couldNotAddFolders, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    service.addFolder(inNotch: inNotch, for: addRole)
                } label: {
                    Label(text.addAppearanceFolders, systemImage: "plus")
                }
                Spacer(minLength: 0)
                Button(isEditing ? text.doneEditingFolders : editLabel) { isEditing.toggle() }
                    .disabled(service.folders.isEmpty && !isEditing)
            }

            if !removedFolders.isEmpty {
                HStack(spacing: 8) {
                    Text(text.folderRemoved)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(text.undoFolderRemoval) {
                        if let folder = removedFolders.popLast() { service.restoreFolder(folder) }
                    }
                }
                .font(.caption)
            }
        }
        .onExitCommand(perform: done)
    }

    private var assignmentGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Text(text.folderColumn)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(WallpaperFolderRole.allCases, id: \.self) { role in
                    Text(roleTitle(role))
                        .gridColumnAlignment(.center)
                }
                if isEditing { Color.clear.frame(width: 24, height: 1) }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)

            ForEach(service.folders) { folder in
                Divider()
                    .gridCellUnsizedAxes(.horizontal)
                GridRow {
                    let name = folder.url?.lastPathComponent ?? text.sourceUnavailable
                    VStack(alignment: .leading, spacing: 4) {
                        Label(name, systemImage: folder.isReachable ? "folder" : "exclamationmark.triangle")
                            .lineLimit(1)
                            .help(folder.url?.path ?? name)
                            .accessibilityValue(folder.isReachable ? "" : text.sourceUnavailable)
                        if !folder.isAssigned {
                            Text(text.unassignedFolder)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(WallpaperFolderRole.allCases, id: \.self) { role in
                        Toggle(isOn: Binding(
                            get: { folder.includes(role) },
                            set: { service.setFolderAssignment($0, for: folder.id, role: role) }
                        )) {
                            Text("\(name), \(roleTitle(role))")
                        }
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                    }
                    if isEditing {
                        Button(role: .destructive) {
                            if let removed = service.removeFolder(folder.id) { removedFolders.append(removed) }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.red)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("\(text.removeAdded) \(name)"))
                        .help(text.removeSource)
                    }
                }
                .font(.subheadline)
            }
        }
    }

    private func roleTitle(_ role: WallpaperFolderRole) -> String {
        role.appearance.map { text.appearanceTitle($0) } ?? text.filterGallery
    }
}
