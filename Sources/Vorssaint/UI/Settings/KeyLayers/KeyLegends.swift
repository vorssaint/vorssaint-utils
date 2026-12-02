// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Combine
import Foundation

/// What each key types in the current input source, for the keyboard drawing.
///
/// Layers are tied to physical keys, so a French or Dvorak user's layer stays
/// put when they switch input sources; only the printed legends change, so
/// the drawing shows the letters actually on their keys.
final class KeyLegends: ObservableObject {
    static let shared = KeyLegends()

    @Published private(set) var legends: [UInt16: String] = [:]
    private var observer: NSObjectProtocol?

    private init() {
        refresh()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    /// The legend for a printable key in the current input source, or nil to
    /// fall back to the US name.
    func legend(for keyCode: UInt16) -> String? { legends[keyCode] }

    private func refresh() {
        legends = KeyLayerKeys.legendTable(typed: Self.typed)
    }

    /// UCKeyTranslate for the key with no modifiers, as the key cap would show
    /// it. Dead keys show their accent rather than waiting for a second key.
    private static func typed(_ keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var characters = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState,
                                        characters.count, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }
}
