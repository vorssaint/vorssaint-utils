// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import UniformTypeIdentifiers

enum FinderPasteImageSupport {
    private static let fileURLType = "public.file-url"
    private static let pngType = "public.png"

    enum Content: Equatable {
        case normalPaste
        case image(String, Data?)
    }

    /// Only the deferred shortcut expires. Image bytes already read from
    /// the original copy can still be saved.
    final class PasteDelivery {
        private let changeCount: Int
        private let context: ClipboardHistoryPasteRequest
        private let deadline = ContinuousClock.now + .seconds(1)
        private var layoutObserver: (NotificationCenter, NSObjectProtocol)?

        init(changeCount: Int, context: ClipboardHistoryPasteRequest? = nil) {
            self.changeCount = changeCount
            // Share the cancellation rules for app switches, screen locks and sleep.
            self.context = context ?? ClipboardHistoryPasteRequest()
        }

        var isPending: Bool { context.isValid && ContinuousClock.now < deadline }

        // Before preparation we can use the new layout. Afterward the
        // prepared key may have a different meaning, even in the same app.
        func watchLayout(in center: NotificationCenter = .default) {
            guard layoutObserver == nil else { return }
            let observer = center.addObserver(
                forName: GlobalShortcut.keyboardLayoutDidChange, object: nil, queue: .main
            ) { [weak context] _ in context?.cancel() }
            layoutObserver = (center, observer)
        }

        deinit {
            if let (center, observer) = layoutObserver { center.removeObserver(observer) }
        }

        func accepts(changeCount: Int) -> Bool {
            changeCount == self.changeCount && isPending
        }
    }

    /// A different copy cancels the request, even when both copies offer PNG.
    /// A missing representation on the original copy is still an image error.
    static func read(expectedChangeCount: Int, changeCount: () -> Int,
                     types: () -> [String], data: (String) -> Data?) -> Content? {
        guard changeCount() == expectedChangeCount else { return nil }
        let type = preferredImageType(in: types())
        guard changeCount() == expectedChangeCount else { return nil }
        guard let type else { return .normalPaste }
        let bytes = data(type)
        guard changeCount() == expectedChangeCount else { return nil }
        return .image(type, bytes)
    }

    /// A copied image file can also advertise image data. File URLs win so a
    /// normal Finder paste is never turned into a newly rendered PNG.
    static func preferredImageType(in typeIdentifiers: [String]) -> String? {
        guard !typeIdentifiers.contains(fileURLType) else { return nil }
        if typeIdentifiers.contains(pngType) { return pngType }
        return typeIdentifiers.first {
            UTType($0)?.conforms(to: .image) == true
        }
    }

    static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "'Pasted_Image_'yyyyMMdd_HHmmss'.png'"
        return formatter.string(from: date)
    }
}
