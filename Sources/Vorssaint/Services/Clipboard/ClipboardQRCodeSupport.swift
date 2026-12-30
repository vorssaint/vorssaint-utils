// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pure, local QR code validation and rendering for clipboard text.
/// Keeps encoding decisions and image rendering outside SwiftUI views so
/// capacity limits, quiet-zone framing and round-trip scanning stay testable.
enum ClipboardQRCodeSupport {
    /// QR Version 40 byte-mode capacity at error correction level L (7%).
    static let maxUTF8Bytes = 2_953
    /// QR Version 40 byte-mode capacity at error correction level M (15%).
    /// Preferred when the payload fits so phone cameras tolerate glare better.
    static let mediumCorrectionMaxUTF8Bytes = 2_331
    /// ISO/IEC 18004 recommends a 4-module white border around the symbol.
    static let defaultQuietZoneModules = 4
    static let defaultTargetSize = 512

    enum ValidationFailure: Equatable {
        case empty
        case tooLong(byteCount: Int, maxBytes: Int)
    }

    enum ValidationResult: Equatable {
        case valid(byteCount: Int)
        case invalid(ValidationFailure)
    }

    /// Reusable CoreImage context so repeated previews do not allocate a new
    /// GPU/software pipeline every time.
    private static let ciContext = CIContext(options: nil)

    static func validate(_ text: String) -> ValidationResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .invalid(.empty)
        }
        let byteCount = text.utf8.count
        guard byteCount <= maxUTF8Bytes else {
            return .invalid(.tooLong(byteCount: byteCount, maxBytes: maxUTF8Bytes))
        }
        return .valid(byteCount: byteCount)
    }

    static func canEncode(_ text: String) -> Bool {
        if case .valid = validate(text) { return true }
        return false
    }

    static func canEncode(_ entry: ClipboardHistoryEntry) -> Bool {
        entry.kind == .text && canEncode(entry.text)
    }

    /// Picks medium error correction while the payload fits comfortably, then
    /// drops to low correction near the Version 40 ceiling so longer texts
    /// still produce a code.
    static func correctionLevel(forUTF8ByteCount byteCount: Int) -> String {
        byteCount <= mediumCorrectionMaxUTF8Bytes ? "M" : "L"
    }

    /// Generates a sharp, high-contrast QR code with an explicit white quiet
    /// zone so phone cameras scan reliably in both Light and Dark Mode.
    static func generateImage(for text: String,
                              targetSize: Int = defaultTargetSize,
                              quietZoneModules: Int = defaultQuietZoneModules) -> CGImage? {
        guard case .valid(let byteCount) = validate(text),
              let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }

        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(correctionLevel(forUTF8ByteCount: byteCount), forKey: "inputCorrectionLevel")

        guard let output = filter.outputImage else { return nil }
        let integralExtent = output.extent.integral
        let matrixWidth = Int(integralExtent.width)
        let matrixHeight = Int(integralExtent.height)
        guard matrixWidth > 0, matrixHeight > 0,
              let rawMatrix = ciContext.createCGImage(output, from: integralExtent) else {
            return nil
        }

        let quiet = max(0, quietZoneModules)
        let totalModulesWidth = matrixWidth + quiet * 2
        let totalModulesHeight = matrixHeight + quiet * 2
        let longestSide = max(totalModulesWidth, totalModulesHeight)
        let clampedTarget = max(longestSide, targetSize)
        let moduleScale = max(1, clampedTarget / longestSide)

        let pixelWidth = totalModulesWidth * moduleScale
        let pixelHeight = totalModulesHeight * moduleScale

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.interpolationQuality = .none
        let drawRect = CGRect(
            x: quiet * moduleScale,
            y: quiet * moduleScale,
            width: matrixWidth * moduleScale,
            height: matrixHeight * moduleScale
        )
        context.draw(rawMatrix, in: drawRect)
        return context.makeImage()
    }

    static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
