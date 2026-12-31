// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Owns the Media picker while its host is open.
@Observable
final class MenuPanelFilePicker {
    private let hostWindow: () -> NSWindow?
    private(set) var panel: NSSavePanel?
    var isPresenting: Bool { panel != nil }
    private(set) static weak var active: MenuPanelFilePicker?

    init(hostWindow: @escaping () -> NSWindow?) {
        self.hostWindow = hostWindow
    }

    func present(_ picker: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard Self.active == nil, let host = hostWindow() else { return }
        Self.active = self
        panel = picker
        picker.level = NSWindow.Level(rawValue: max(picker.level.rawValue, host.level.rawValue + 1))
        picker.begin { [weak self, weak picker] response in
            guard let self, let picker, self.panel === picker else { return }
            self.panel = nil
            Self.active = nil
            completion(response)
        }
        NSApp.activate(ignoringOtherApps: true)
        picker.makeKeyAndOrderFront(nil)
    }

    func cancel() {
        guard let panel else { return }
        self.panel = nil
        Self.active = nil
        panel.cancel(nil)
    }
}

private struct MenuPanelFilePickerKey: EnvironmentKey {
    static let defaultValue: MenuPanelFilePicker? = nil
}

extension EnvironmentValues {
    var menuPanelFilePicker: MenuPanelFilePicker? {
        get { self[MenuPanelFilePickerKey.self] }
        set { self[MenuPanelFilePickerKey.self] = newValue }
    }
}
