// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

final class RecorderGIFWorkspace {
    static let root = PrivateTemporaryWorkspace.root("GIF Exports")
    private let workspace: PrivateTemporaryWorkspace
    var folder: URL { workspace.folder }
    var fileURL: URL { folder.appendingPathComponent("animation.gif") }

    init(root: URL = RecorderGIFWorkspace.root) throws {
        workspace = try PrivateTemporaryWorkspace(root: root)
    }

    func discard() { workspace.discard() }

    static func sweep(root: URL = RecorderGIFWorkspace.root) {
        PrivateTemporaryWorkspace.sweep(root: root)
    }
}
