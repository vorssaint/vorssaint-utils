// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import Vision

enum ClipboardQRCodeTests {
    static func run(_ suite: TestSuite) {
        suite.expect(ClipboardQRCodeSupport.validate("") == .invalid(.empty),
                     "empty text cannot be encoded as a QR code")
        suite.expect(ClipboardQRCodeSupport.validate("   \n\t  ") == .invalid(.empty),
                     "whitespace-only text cannot be encoded as a QR code")
        suite.expect(!ClipboardQRCodeSupport.canEncode(""),
                     "canEncode rejects empty strings")
        suite.expect(ClipboardQRCodeSupport.generateImage(for: "") == nil,
                     "generateImage returns nil for empty strings")

        // Non-text clipboard entries are never eligible even if their text field is populated.
        let imageEntry = ClipboardHistoryEntry(text: "screenshot", kind: .image, imageFile: "sample.png")
        let filesEntry = ClipboardHistoryEntry(text: "/tmp/file.txt", kind: .files, filePaths: ["/tmp/file.txt"])
        let textEntry = ClipboardHistoryEntry(text: "https://example.com/share", kind: .text)
        let emptyTextEntry = ClipboardHistoryEntry(text: "   ", kind: .text)
        suite.expect(!ClipboardQRCodeSupport.canEncode(imageEntry),
                     "image clipboard entries are not eligible for QR code generation")
        suite.expect(!ClipboardQRCodeSupport.canEncode(filesEntry),
                     "file clipboard entries are not eligible for QR code generation")
        suite.expect(ClipboardQRCodeSupport.canEncode(textEntry),
                     "normal text clipboard entries are eligible for QR code generation")
        suite.expect(!ClipboardQRCodeSupport.canEncode(emptyTextEntry),
                     "whitespace-only text entries are not eligible for QR code generation")

        // Error correction tiers and UTF-8 byte boundary enforcement.
        suite.expect(ClipboardQRCodeSupport.correctionLevel(forUTF8ByteCount: 120) == "M",
                     "short payloads use medium error correction")
        suite.expect(ClipboardQRCodeSupport.correctionLevel(
            forUTF8ByteCount: ClipboardQRCodeSupport.mediumCorrectionMaxUTF8Bytes
        ) == "M", "payload at medium threshold still uses medium error correction")
        suite.expect(ClipboardQRCodeSupport.correctionLevel(
            forUTF8ByteCount: ClipboardQRCodeSupport.mediumCorrectionMaxUTF8Bytes + 1
        ) == "L", "payload past medium threshold steps down to low error correction")

        // Multibyte UTF-8 counts bytes, not Swift Characters (😀 is 4 UTF-8 bytes).
        let overLimitEmoji = String(repeating: "😀", count: (ClipboardQRCodeSupport.maxUTF8Bytes / 4) + 1)
        suite.expect(
            ClipboardQRCodeSupport.validate(overLimitEmoji) == .invalid(
                .tooLong(byteCount: overLimitEmoji.utf8.count, maxBytes: ClipboardQRCodeSupport.maxUTF8Bytes)
            ),
            "multibyte UTF-8 payloads over the byte ceiling fail validation with exact byte counts"
        )
        suite.expect(ClipboardQRCodeSupport.generateImage(for: overLimitEmoji) == nil,
                     "oversized payloads return nil instead of failing silently inside CoreImage")

        let atLimitASCII = String(repeating: "a", count: ClipboardQRCodeSupport.maxUTF8Bytes)
        suite.expect(ClipboardQRCodeSupport.validate(atLimitASCII) == .valid(byteCount: ClipboardQRCodeSupport.maxUTF8Bytes),
                     "exact byte-ceiling ASCII payload passes validation")
        suite.expect(ClipboardQRCodeSupport.generateImage(for: atLimitASCII) != nil,
                     "exact byte-ceiling ASCII payload still generates a QR image")

        let overLimitASCII = String(repeating: "a", count: ClipboardQRCodeSupport.maxUTF8Bytes + 1)
        suite.expect(
            ClipboardQRCodeSupport.validate(overLimitASCII) == .invalid(
                .tooLong(byteCount: ClipboardQRCodeSupport.maxUTF8Bytes + 1,
                         maxBytes: ClipboardQRCodeSupport.maxUTF8Bytes)
            ),
            "one byte past the ceiling is rejected"
        )

        // Round-trip encode -> decode via Vision proves the generated QR codes are genuinely scannable.
        let samples = [
            "https://vorssaint.com/download?ref=qr&v=3",
            "Hello from Mac\nLine 2: 123-456",
            "  preserve surrounding spaces  ",
            "Café naïve — 日本語 한국어 🚀"
        ]
        for sample in samples {
            guard let image = ClipboardQRCodeSupport.generateImage(for: sample) else {
                suite.expect(false, "failed to generate QR image for sample: \(sample)")
                continue
            }
            suite.expect(image.width >= 256 && image.width == image.height,
                         "generated QR image is square and large enough to scan cleanly (\(image.width)x\(image.height))")
            suite.expect(cornerPixelIsWhite(image),
                         "generated QR image keeps a pure white quiet-zone corner for Dark Mode scanning")
            let decoded = decodeQRPayloads(from: image)
            suite.expect(decoded == [sample],
                         "Vision decodes generated QR back to exact text (expected \(sample.debugDescription), got \(decoded))")
        }

        // PNG serialization produces valid PNG bytes for copying/exporting.
        if let image = ClipboardQRCodeSupport.generateImage(for: "https://example.com"),
           let png = ClipboardQRCodeSupport.pngData(from: image) {
            let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
            suite.expect(Array(png.prefix(8)) == pngSignature,
                         "pngData outputs valid PNG bytes with standard header")
        } else {
            suite.expect(false, "pngData failed to encode generated QR image")
        }
    }

    private static func decodeQRPayloads(from image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    private static func cornerPixelIsWhite(_ image: CGImage) -> Bool {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return false
        }
        // Sample the top-left corner pixel (0, image.height - 1) of the quiet zone.
        context.draw(image, in: CGRect(x: 0, y: -(image.height - 1), width: image.width, height: image.height))
        guard let data = context.data else { return false }
        let rgba = data.bindMemory(to: UInt8.self, capacity: 4)
        return rgba[0] == 255 && rgba[1] == 255 && rgba[2] == 255 && rgba[3] == 255
    }
}
