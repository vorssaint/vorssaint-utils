// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// When an app on Keyboard Layers' exception list pauses layers.
///
/// Two real cases need different rules:
/// - **While in front** (the default): apps that take the keyboard over while
///   focused, such as remote desktop and virtual machine apps and games. The
///   remote machine or guest should get real keys.
/// - **While open**: keyboard-sharing apps such as Deskflow, Barrier, Input
///   Leap and Synergy. They forward keys to another computer while the Mac's
///   front app is something else entirely (upstream #741 and #1399), so only
///   "is it running" catches them.
enum KeyLayerAppPause {
    enum Reason: Equatable {
        case inFront
        case open
    }

    /// Nil when layers should run. An open-mode app wins over a front one:
    /// it pauses for as long as it runs.
    static func reason(exceptions: [String], whileOpen: Set<String>,
                       frontmost: [String], running: [[String]]) -> Reason? {
        let openEntries = Set(exceptions).intersection(whileOpen)
        let frontEntries = Set(exceptions).subtracting(whileOpen)
        if !openEntries.isEmpty, running.contains(where: { $0.contains(where: openEntries.contains) }) {
            return .open
        }
        if frontmost.contains(where: frontEntries.contains) { return .inFront }
        return nil
    }

    /// The "While open" list after one app's choice changes, kept sorted and
    /// free of apps no longer on the exception list.
    static func updatingWhileOpen(_ whileOpen: [String], exceptions: [String],
                                  app: String, open: Bool) -> [String] {
        var result = Set(whileOpen).intersection(exceptions)
        if open, exceptions.contains(app) { result.insert(app) } else { result.remove(app) }
        return result.sorted()
    }
}
