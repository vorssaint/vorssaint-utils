// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Decides what a press of the special keys on the top row of an Apple
/// keyboard does. Pure, so the choice can be tested without a tap or a
/// keyboard: the service only feeds it what the event says and acts on the
/// answer.
///
/// On a Mac keyboard the Spotlight key (F4), the dictation key (F5) and the Do
/// Not Disturb key (F6) arrive as ordinary key events with their own key codes,
/// not as media keys.
/// F8 (Play/Pause) is a media key, and the music-app block already covers what
/// it does when nothing is playing, so it is not handled here.
enum FunctionKeysSupport {
    /// The key code the Spotlight key sends (F4).
    static let spotlightKeyCode: Int64 = 177
    /// The key code the dictation key sends (F5).
    static let dictationKeyCode: Int64 = 176
    /// The key code the Do Not Disturb key sends (F6).
    static let doNotDisturbKeyCode: Int64 = 178

    enum Key: Equatable {
        case spotlight
        case dictation
        case doNotDisturb

        init?(keyCode: Int64) {
            switch keyCode {
            case FunctionKeysSupport.spotlightKeyCode: self = .spotlight
            case FunctionKeysSupport.dictationKeyCode: self = .dictation
            case FunctionKeysSupport.doNotDisturbKeyCode: self = .doNotDisturb
            default: return nil
            }
        }
    }

    enum Action: Equatable {
        case findInFrontApp
        case toggleMicrophone
        case sleepSystem
    }

    /// What the person has switched on, and whether the microphone control
    /// the first action drives is itself installed.
    struct Configuration: Equatable {
        var micMuteEnabled: Bool
        var sleepEnabled: Bool
        var microphoneMuteAvailable: Bool
        var findEnabled = false

        static let off = Configuration(micMuteEnabled: false, sleepEnabled: false,
                                       microphoneMuteAvailable: false)

        /// Whether any key is taken, which is what decides if a tap runs at all.
        var wantsTap: Bool {
            action(for: .spotlight) != nil || action(for: .dictation) != nil || action(for: .doNotDisturb) != nil
        }

        func action(for key: Key) -> Action? {
            switch key {
            case .spotlight: return findEnabled ? .findInFrontApp : nil
            case .dictation: return micMuteEnabled && microphoneMuteAvailable ? .toggleMicrophone : nil
            case .doNotDisturb: return sleepEnabled ? .sleepSystem : nil
            }
        }
    }

    enum Decision: Equatable {
        /// Not ours: the event goes on to the system untouched.
        case passThrough
        /// Ours, but nothing to do now (a key held down, or its release): the
        /// system must still not see it, or the dictation prompt would open
        /// on the repeat.
        case swallow
        /// Ours, and this is the press that does the work.
        case perform(Action)
    }

    /// What a key does as it goes down. `hasModifiers` is whether Command,
    /// Control, Option or Shift is held. Those combinations belong to the
    /// system (Command-F5 is VoiceOver) and to other shortcuts, so they are
    /// never taken.
    static func pressDecision(keyCode: Int64, hasModifiers: Bool, configuration: Configuration) -> Decision {
        guard let key = Key(keyCode: keyCode), !hasModifiers,
              let action = configuration.action(for: key) else { return .passThrough }
        return .perform(action)
    }

    /// Which presses were taken. A key goes down once, then repeats and is
    /// released after the modifiers around it may have changed (Command can be
    /// let go before F5 in Command-F5, or arrive before the release of a plain
    /// F5), so the repeats and the release follow what was decided when the key
    /// went down. The system never sees a release for a press it did not get,
    /// and never one for a press that was taken.
    struct Presses {
        private var taken: Set<Int64> = []

        mutating func decision(keyCode: Int64, isKeyDown: Bool, isAutoRepeat: Bool, hasModifiers: Bool,
                               configuration: Configuration) -> Decision {
            guard Key(keyCode: keyCode) != nil else { return .passThrough }
            if isKeyDown, !isAutoRepeat {
                let decision = FunctionKeysSupport.pressDecision(keyCode: keyCode, hasModifiers: hasModifiers,
                                                                 configuration: configuration)
                if decision == .passThrough { taken.remove(keyCode) } else { taken.insert(keyCode) }
                return decision
            }
            // A repeat or a release with no press seen, as when the tap starts
            // while the key is held, belongs to a press the system did get.
            let ours = isKeyDown ? taken.contains(keyCode) : taken.remove(keyCode) != nil
            return ours ? .swallow : .passThrough
        }

        /// Forgets every press, when the tap goes away.
        mutating func reset() { taken.removeAll() }
    }

    /// The modifiers that make a press somebody else's shortcut. Fn alone is
    /// how these keys are sent on a keyboard with the function row reversed,
    /// so it does not count.
    static let shortcutModifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    /// The shortcut the Spotlight key presses: Command-F, the Find of whatever
    /// app is in front.
    static let findCharacter = "f"
    static let findShortcutFlags: CGEventFlags = .maskCommand

    /// The key that types Command-F on a keyboard layout, read from the table
    /// the Command key uses, as the mouse navigation keys do. It is not key 3
    /// everywhere: on Dvorak that key types U, and Command-U belongs to some
    /// other command, and Colemak puts F where QWERTY has E. `layout` is the
    /// layout's raw data; without it the layout in use is read, on the main
    /// thread. Nil when no key types it, and then nothing should be pressed.
    static func findKeyCode(layout: Data? = nil) -> CGKeyCode? {
        let stroke: (keyCode: CGKeyCode, needsShift: Bool)?
        if let layout {
            stroke = MouseNavigationKeys.keyStroke(for: findCharacter, layout: layout, command: true)
        } else {
            stroke = MouseNavigationKeys.keyStroke(for: findCharacter, command: true)
        }
        // Only Command is held, so a key that needs Shift is another shortcut.
        guard let stroke, !stroke.needsShift else { return nil }
        return stroke.keyCode
    }
}
