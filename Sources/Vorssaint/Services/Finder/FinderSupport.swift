// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Consolidated feature-local declarations. Bodies moved verbatim from the
// former one-topic files (Phase B file-count reduction; imports collected at
// the top). The TEST_SOURCES list in build.sh tracks one path per file.

import Foundation
import UniformTypeIdentifiers

// MARK: - Rename

enum FinderRenameSupport {
    private static let editableRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSecureTextField",
    ]

    static func acceptsFocusedRole(_ role: String?) -> Bool {
        guard let role else { return false }
        return !editableRoles.contains(role)
    }
}



// MARK: - Paste image

enum FinderPasteImageSupport {
    private static let fileURLType = "public.file-url"
    private static let pngType = "public.png"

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


/// Pure decisions behind the move-progress HUD (issue #168). Progress only
/// appears for moves that actually take time: same-volume moves are renames
/// and finish instantly, so they stay silent.

// MARK: - Cut/paste progress

enum CutPasteProgressSupport {
    /// How often the destination file size is sampled during a cross-volume
    /// move. Sampling is a single stat call, so this can stay snappy.
    static let pollInterval: TimeInterval = 0.3

    /// A move leaves its volume only when both volume identities are known
    /// and differ. Unknown identities fall back to "same volume": the worst
    /// case is a silent move, which was the behavior before progress existed.
    static func isCrossVolume(source: NSObject?, destination: NSObject?) -> Bool {
        guard let source, let destination else { return false }
        return !source.isEqual(destination)
    }

    /// Fraction of the whole batch already on the destination, from the bytes
    /// of finished files plus the growing size of the file being copied.
    /// Returns nil when the total is unknown, which the HUD shows as an
    /// indeterminate bar. Clamped: a destination briefly reporting more bytes
    /// than expected must never push the bar past full.
    static func fraction(finishedBytes: Int64, currentBytes: Int64, totalBytes: Int64) -> Double? {
        guard totalBytes > 0 else { return nil }
        let done = min(max(finishedBytes, 0) + max(currentBytes, 0), totalBytes)
        return Double(done) / Double(totalBytes)
    }

    /// The "2 of 5" counter position for the file currently moving, clamped
    /// so a straggling publish can never show "6 of 5".
    static func displayPosition(completed: Int, total: Int) -> Int {
        min(max(completed, 0) + 1, max(total, 1))
    }
}



// MARK: - Cut/paste privilege

enum CutPastePrivilegeSupport {
    /// Cancellation can follow a partial move. Only retain items that have not
    /// landed; lack of permission to inspect a source is not proof it moved.
    static func reconcile(_ urls: [URL], into directory: URL, canceled: Bool,
                          fm: FileManager) -> (moved: Int, failed: Int, stillCut: [URL]) {
        let remaining = urls.filter { source in
            do {
                _ = try fm.attributesOfItem(atPath: source.path)
                return true
            } catch {
                let error = error as NSError
                let missing = (error.domain == NSCocoaErrorDomain
                    && error.code == NSFileReadNoSuchFileError)
                    || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
                let destination = directory.appendingPathComponent(source.lastPathComponent)
                return !missing || !fm.fileExists(atPath: destination.path)
            }
        }
        return (urls.count - remaining.count, canceled ? 0 : remaining.count,
                canceled ? remaining : [])
    }

    static func needsPrivileges(_ error: Error) -> Bool {
        let error = error as NSError
        var candidates = [error]
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            candidates.append(underlying)
        }
        return candidates.contains(where: isPermissionDenied)
    }

    private static func isPermissionDenied(_ error: NSError) -> Bool {
        switch error.domain {
        case NSCocoaErrorDomain:
            return error.code == NSFileWriteNoPermissionError
                || error.code == NSFileReadNoPermissionError
        case NSPOSIXErrorDomain:
            return error.code == Int(EACCES) || error.code == Int(EPERM)
        default:
            return false
        }
    }
}

