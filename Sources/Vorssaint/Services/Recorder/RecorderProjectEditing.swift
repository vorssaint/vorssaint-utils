// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

extension RecorderEditorModel {
    /// The edit lives next to the master, so reopening a recording finds it
    /// exactly as it was left.
    func persist() {
        do {
            try take.markForRecovery()
            try JSONEncoder().encode(document).write(to: take.editURL, options: .atomic)
        } catch {
            QuickToolHUD.show(icon: "exclamationmark.triangle", message: RecorderProjectStrings.current.saveFailed)
        }
        if case .saved = projectState { saveProject() }
    }

    /// A drag may overtake a save. Commit only its final snapshot before
    /// notifying the library or letting the editor close.
    func saveProject(named name: String? = nil, announce: Bool = false) {
        guard !projectState.isWriting else { return }
        let destination: RecorderProject.Destination
        if let name {
            destination = .new(name)
        } else if case let .saved(project) = projectState {
            destination = .existing(project)
        } else {
            return
        }

        let snapshot = document
        projectState = .writing(project)
        let group = ScreenRecorderService.shared.pendingFileWork
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { [take] in
            let result = Result { try destination.write(snapshot, from: take) }
            // AppKit can be in its modal quit loop. Chain a newer snapshot
            // before releasing the quit barrier, including in that mode.
            RecorderWriter.onMainRunLoop { [self] in
                defer { group.leave() }
                guard case let .success(saved) = result else {
                    projectState = .failed(project)
                    onProjectSaved = nil
                    QuickToolHUD.show(icon: "exclamationmark.triangle", message: RecorderProjectStrings.current.saveFailed)
                    return
                }
                projectState = .saved(saved)
                if snapshot != document {
                    saveProject(announce: announce)
                    return
                }
                take.markSaved()
                if announce { QuickToolHUD.show(icon: "folder", message: saved.folder.lastPathComponent) }
                NotificationCenter.default.post(name: RecorderProject.libraryDidChange, object: saved.folder)
                let completion = onProjectSaved
                onProjectSaved = nil
                completion?()
            }
        }
    }
}

/// Exporting flattens the recording. Only a saved project is safe to close
/// without offering to keep the separate media and edits.
enum RecorderProjectPrompt {
    static func present(in window: NSWindow, closing: Bool, save: @escaping (String) -> Void) {
        let labels = RecorderProjectStrings.current
        let strings = FeatureStrings.recorder(L10n.shared.language)
        let alert = NSAlert()
        alert.messageText = closing ? labels.saveBeforeClosing : labels.save
        alert.informativeText = labels.autosave + "\n" + RecorderProject.library.path
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 330, height: 24))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        field.stringValue = strings.fileNamePrefix + " " + formatter.string(from: Date())
        field.setAccessibilityLabel(labels.projects)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: strings.saveButton)
        alert.addButton(withTitle: strings.cancelButton)
        if closing { alert.addButton(withTitle: labels.closeWithoutSaving).hasDestructiveAction = true }
        alert.beginSheetModal(for: window) { [weak window] response in
            switch response {
            case .alertFirstButtonReturn: save(field.stringValue)
            case .alertThirdButtonReturn where closing: window?.close()
            default: break
            }
        }
    }
}
