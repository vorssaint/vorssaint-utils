// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Which key is ⌘X, ⌘C or ⌘V on the current keyboard (issue #4683).
///
/// Finder's own Edit menu follows the layout: on Dvorak, ⌘V is the key that
/// types V, not the one where V sits on a QWERTY keyboard. The keys are read
/// through the layout's Command table, the one macOS resolves Command
/// shortcuts with, so "Dvorak – QWERTY ⌘" keeps its QWERTY positions under ⌘
/// and Russian or Greek still answer on the Latin letters.
///
/// The labels come from `GlobalShortcut`'s layout cache, which is filled on
/// the main thread and refreshed when the input source changes, so the
/// lookup is safe from the event tap's own thread.
enum FinderCutPasteKeySupport {
    enum Command: Equatable {
        case cut, copy, paste

        var character: String {
            switch self {
            case .cut: return "X"
            case .copy: return "C"
            case .paste: return "V"
            }
        }

        /// The QWERTY position, used when no key of the layout types the
        /// letter under Command, or before its labels are known.
        var ansiKeyCode: Int64 {
            switch self {
            case .cut: return Int64(kVK_ANSI_X)
            case .copy: return Int64(kVK_ANSI_C)
            case .paste: return Int64(kVK_ANSI_V)
            }
        }
    }

    typealias CommandLabel = (Int64) -> String?

    static func commandLabel(_ keyCode: Int64) -> String? {
        GlobalShortcut.layoutKeyLabel(for: keyCode, usesCommand: true)
    }

    /// The command a ⌘-key press means, or nil for any other key.
    static func command(forKeyCode keyCode: Int64,
                        flags: CGEventFlags = .maskCommand,
                        label: CommandLabel = commandLabel) -> Command? {
        guard flags.contains(.maskCommand), !flags.contains(.maskShift),
              !flags.contains(.maskControl), !flags.contains(.maskAlternate) else { return nil }
        let commands: [Command] = [.cut, .copy, .paste]
        if let typed = label(keyCode),
           let command = commands.first(where: { $0.character == typed }) {
            return command
        }
        // The QWERTY position stands in only on a layout with no key for the
        // letter, the same case the synthetic paste falls back on. Where
        // another key types it, this one is some other shortcut, a letter or
        // not: on Dvorak for the right hand the QWERTY V key is ⌘, and on
        // Turkish F the QWERTY X key is ⌘Ö.
        guard let command = commands.first(where: { $0.ansiKeyCode == keyCode }) else { return nil }
        return self.keyCode(for: command, label: label) == keyCode ? command : nil
    }

    /// The key to post for a synthetic ⌘V, so Finder reads it as paste on
    /// this layout rather than as whatever the QWERTY V key types here.
    static func keyCode(for command: Command, label: CommandLabel = commandLabel) -> Int64 {
        GlobalShortcut.commandKeyCode(typing: command.character,
                                      ansiKeyCode: command.ansiKeyCode,
                                      label: label)
    }
}
