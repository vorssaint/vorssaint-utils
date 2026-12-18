// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// One display, or mirror set, as the window server places it.
struct ArrangedDisplay: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
    var frame: CGRect
    let isMain: Bool
}

/// Reads and writes the display arrangement through the public Quartz Display
/// Services calls, which need no permission.
enum DisplayArrangementService {
    static func current() -> [ArrangedDisplay] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { continue }
            names[number.uint32Value] = screen.localizedName
        }
        return ids.prefix(Int(count))
            // A mirrored copy follows its source and has no place of its own.
            .filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
            .map {
                ArrangedDisplay(id: $0, name: names[$0] ?? "", frame: CGDisplayBounds($0),
                                isMain: CGDisplayIsMain($0) != 0)
            }
    }

    /// Saved for good, as the arrangement in System Settings is.
    @discardableResult
    static func apply(_ origins: [CGDirectDisplayID: CGPoint]) -> Bool {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        for (id, origin) in origins {
            guard CGConfigureDisplayOrigin(configuration, id, Int32(origin.x), Int32(origin.y)) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
}
