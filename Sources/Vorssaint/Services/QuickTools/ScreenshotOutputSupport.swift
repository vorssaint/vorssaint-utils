// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The decisions behind changing what a capture becomes: resizing it, for
/// now. Pure geometry, so each rule is testable without a window.
enum ScreenshotOutputSupport {
    // MARK: - Resize

    /// Neither side may end up below this or above the largest bitmap the
    /// renderer is asked to draw.
    static let resizeSideLimits: ClosedRange<CGFloat> = 8...16_384

    /// The new pixel size for a typed width or height, keeping the capture's
    /// proportions. The typed side is kept exactly and the other follows as
    /// its field shows it. Nil when nothing usable was typed, when the size
    /// would not change, or when either side would leave the limits.
    static func resizedSize(original: CGSize, width: Int? = nil, height: Int? = nil) -> CGSize? {
        guard original.width > 0, original.height > 0 else { return nil }
        let size: CGSize
        if let width, width > 0 {
            size = CGSize(width: CGFloat(width),
                          height: CGFloat(proportionalSide(width, of: original.width, other: original.height)))
        } else if let height, height > 0 {
            size = CGSize(width: CGFloat(proportionalSide(height, of: original.height, other: original.width)),
                          height: CGFloat(height))
        } else {
            return nil
        }
        return checked(size, original: original)
    }

    static func resizedSize(original: CGSize, percent: Int) -> CGSize? {
        guard percent > 0 else { return nil }
        return resizedSize(original: original, factor: CGFloat(percent) / 100)
    }

    private static func resizedSize(original: CGSize, factor: CGFloat) -> CGSize? {
        guard factor.isFinite, factor > 0 else { return nil }
        let size = CGSize(width: max(1, (original.width * factor).rounded()),
                          height: max(1, (original.height * factor).rounded()))
        return checked(size, original: original)
    }

    private static func checked(_ size: CGSize, original: CGSize) -> CGSize? {
        guard size != original,
              resizeSideLimits.contains(size.width), resizeSideLimits.contains(size.height)
        else { return nil }
        return size
    }

    /// The other side of a typed one, for the field that follows along.
    static func proportionalSide(_ typed: Int, of original: CGFloat, other: CGFloat) -> Int {
        guard original > 0 else { return 0 }
        return max(1, Int((CGFloat(typed) * other / original).rounded()))
    }

    /// The resize fields as typed. The side typed last, or the percentage
    /// picked last, decides the size; the other field only follows it, so
    /// what is applied is what the fields show, and an emptied field
    /// leaves nothing to apply.
    struct ResizeFields: Equatable {
        enum Source: Equatable {
            case width, height, percent(Int)
        }

        let original: CGSize
        private(set) var width: String
        private(set) var height: String
        private(set) var source = Source.width

        init(original: CGSize) {
            self.original = original
            width = String(Int(original.width))
            height = String(Int(original.height))
        }

        mutating func typeWidth(_ text: String) {
            width = Self.digits(text)
            source = .width
            if let typed = Int(width), typed > 0 {
                height = String(proportionalSide(typed, of: original.width, other: original.height))
            }
        }

        mutating func typeHeight(_ text: String) {
            height = Self.digits(text)
            source = .height
            if let typed = Int(height), typed > 0 {
                width = String(proportionalSide(typed, of: original.height, other: original.width))
            }
        }

        mutating func choosePercent(_ percent: Int) {
            guard let size = resizedSize(original: original, percent: percent) else { return }
            width = String(Int(size.width))
            height = String(Int(size.height))
            source = .percent(percent)
        }

        /// The size to apply, or nil while the deciding field holds nothing
        /// usable.
        var target: CGSize? {
            switch source {
            case .width:
                guard let typed = Int(width) else { return nil }
                return resizedSize(original: original, width: typed)
            case .height:
                guard let typed = Int(height) else { return nil }
                return resizedSize(original: original, height: typed)
            case .percent(let percent):
                return resizedSize(original: original, percent: percent)
            }
        }

        private static func digits(_ text: String) -> String {
            String(text.filter(\.isNumber).prefix(5))
        }
    }
}
