// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The shortcuts in the Shortcuts app, read through its command line tool.
/// Slices store a shortcut's identifier; this is where the name the wheel and
/// the editor show comes from. The list is read in the background and kept
/// until the next good read, so a failed or slow read never blanks the names.
final class RadialAppleShortcutCatalog: ObservableObject {
    static let shared = RadialAppleShortcutCatalog()

    @Published private(set) var library = RadialAppleShortcutLibrary()
    /// True while a read is running, so the editor can show that a retry
    /// is under way.
    @Published private(set) var isLoading = false

    var shortcuts: [RadialAppleShortcut] { library.shortcuts }
    var hasLoaded: Bool { library.hasLoaded }
    var lastReadFailed: Bool { library.lastReadFailed }

    private init() {}

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let (status, output) = Shell.run(RadialMenuSupport.shortcutsToolPath,
                                             ["list", "--show-identifiers"])
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isLoading = false
                var next = self.library
                next.record(status: status, output: output)
                if next != self.library { self.library = next }
            }
        }
    }

    func name(for identifier: String) -> String? {
        shortcuts.first { $0.id == identifier }?.name
    }
}
