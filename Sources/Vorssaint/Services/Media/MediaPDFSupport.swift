// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MediaPDFCompressionPreset: String, CaseIterable, Identifiable {
    case best, high, balanced, small

    var id: String { rawValue }

    var quality: Int {
        switch self {
        case .best: return 100
        case .high: return 80
        case .balanced: return 60
        case .small: return 35
        }
    }
}

struct MediaPDFCompressionOptions: Equatable, Hashable {
    let quality: Int
    let maxImagePPI: Int
    let jpegQuality: Int
}

struct MediaPDFInputIdentity: Equatable, Hashable {
    let standardizedPath: String
    let bytes: Int64
    let modifiedAt: TimeInterval
}

struct MediaPDFPreviewKey: Equatable, Hashable {
    let inputs: [MediaPDFInputIdentity]
    let options: MediaPDFCompressionOptions
}

enum MediaPDFSupport {
    private struct Anchor {
        let quality: Int
        let ppi: Int
        let jpeg: Int
    }

    private static let anchors = [
        Anchor(quality: 10, ppi: 96, jpeg: 58),
        Anchor(quality: 35, ppi: 120, jpeg: 70),
        Anchor(quality: 60, ppi: 180, jpeg: 82),
        Anchor(quality: 80, ppi: 240, jpeg: 88),
        Anchor(quality: 100, ppi: 300, jpeg: 92),
    ]

    static func options(for quality: Int) -> MediaPDFCompressionOptions {
        let clean = min(100, max(10, quality))
        let upperIndex = anchors.firstIndex { $0.quality >= clean } ?? anchors.count - 1
        let upper = anchors[upperIndex]
        guard upper.quality != clean, upperIndex > 0 else {
            return MediaPDFCompressionOptions(quality: clean,
                                              maxImagePPI: upper.ppi,
                                              jpegQuality: upper.jpeg)
        }
        let lower = anchors[upperIndex - 1]
        let fraction = Double(clean - lower.quality) / Double(upper.quality - lower.quality)
        func interpolate(_ first: Int, _ second: Int) -> Int {
            Int((Double(first) + Double(second - first) * fraction).rounded())
        }
        return MediaPDFCompressionOptions(quality: clean,
                                          maxImagePPI: interpolate(lower.ppi, upper.ppi),
                                          jpegQuality: interpolate(lower.jpeg, upper.jpeg))
    }

    static func preset(for quality: Int) -> MediaPDFCompressionPreset? {
        MediaPDFCompressionPreset.allCases.first { $0.quality == quality }
    }

    /// pdfwrite ignores -dJPEGQ, which belongs to Ghostscript's JPEG output
    /// devices, so the quality reaches the DCT encoder as a QFactor: Adobe's
    /// scale on the standard tables, where 1.0 matches IJG quality 50.
    static func jpegQFactor(for quality: Int) -> Double {
        let clean = min(99, max(1, quality))
        return clean < 50 ? 50 / Double(clean) : Double(100 - clean) / 50
    }

    static func ghostscriptArguments(inputURL: URL,
                                     outputURL: URL,
                                     options: MediaPDFCompressionOptions) -> [String] {
        let qFactor = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"),
                             jpegQFactor(for: options.jpegQuality))
        // Full chroma at the top of the range, pdfwrite's 4:2:0 default below it.
        let samples = options.jpegQuality >= 90 ? "[1 1 1 1]" : "[2 1 1 2]"
        let imageDict = "<< /QFactor \(qFactor) /Blend 1 /HSamples \(samples) /VSamples \(samples) >>"
        return [
            "-sDEVICE=pdfwrite",
            "-dCompatibilityLevel=1.6",
            "-dNOPAUSE",
            "-dBATCH",
            "-dSAFER",
            "-dDetectDuplicateImages=true",
            "-dCompressFonts=true",
            "-dSubsetFonts=true",
            "-dAutoRotatePages=/None",
            "-dAutoFilterColorImages=false",
            "-dColorImageFilter=/DCTEncode",
            "-dAutoFilterGrayImages=false",
            "-dGrayImageFilter=/DCTEncode",
            "-dDownsampleColorImages=true",
            "-dColorImageDownsampleType=/Bicubic",
            "-dColorImageDownsampleThreshold=1.5",
            "-dDownsampleGrayImages=true",
            "-dGrayImageDownsampleType=/Bicubic",
            "-dGrayImageDownsampleThreshold=1.5",
            "-dMonoImageFilter=/CCITTFaxEncode",
            "-dColorImageResolution=\(options.maxImagePPI)",
            "-dGrayImageResolution=\(options.maxImagePPI)",
            "-sOutputFile=\(outputURL.path)",
            "-c", "<< /ColorImageDict \(imageDict) /GrayImageDict \(imageDict) >> setdistillerparams",
            "-f", inputURL.path,
        ]
    }

    static func progressPage(in line: String) -> Int? {
        let fields = line.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        guard fields.count == 2, fields[0] == "Page" else { return nil }
        return Int(fields[1])
    }

    static func ghostscriptURL(
        knownCandidates: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin/gs"),
            URL(fileURLWithPath: "/usr/local/bin/gs"),
            URL(fileURLWithPath: "/opt/local/bin/gs"),
        ],
        pathCandidates: [URL] = ProcessInfo.processInfo.environment["PATH", default: ""]
            .split(separator: ":")
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent("gs") },
        isExecutable: (URL) -> Bool = {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    ) -> URL? {
        (knownCandidates + pathCandidates).first(where: isExecutable)
    }

    static func validatedPageCount(input: Int, output: Int) -> Bool {
        input > 0 && input == output
    }

    static func inputIdentity(for url: URL) throws -> MediaPDFInputIdentity {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return MediaPDFInputIdentity(
            standardizedPath: url.standardizedFileURL.path,
            bytes: Int64(values.fileSize ?? 0),
            modifiedAt: values.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }

    static func outputURL(for inputURL: URL,
                          outputDirectory: URL?,
                          fileExists: (URL) -> Bool = {
                              FileManager.default.fileExists(atPath: $0.path)
                          }) -> URL {
        let directory = outputDirectory ?? inputURL.deletingLastPathComponent()
        let baseName = inputURL.deletingPathExtension().lastPathComponent + "_compressed"
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension("pdf")
        var index = 2
        while fileExists(candidate) {
            candidate = directory.appendingPathComponent("\(baseName)-\(index)")
                .appendingPathExtension("pdf")
            index += 1
        }
        return candidate
    }
}
