// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import UniformTypeIdentifiers

enum ClipboardImportOutcome: Equatable {
    case imported
    case failed(ClipboardImportFailure)
}

enum ClipboardImportFailure: Equatable {
    case empty
    case incompatible
    /// The destination went away while the pasteboard was being read, so the
    /// caller should neither import nor report a modal error.
    case unavailable
}

enum ClipboardSnapshot {
    case compatible(NSPasteboard)
    case empty
    case incompatible
}

final class ClipboardImportService {
    static let shared = ClipboardImportService()

    private init() {}

    func fetchSnapshot(completion: @escaping (ClipboardSnapshot) -> Void) {
        GeneralPasteboardAccess.shared.async({ Self.snapshotGeneralPasteboard() }, then: completion)
    }

    func pasteIntoCurrentShelf(completion: @escaping (ClipboardImportOutcome) -> Void = { _ in }) {
        let shelf = ShelfService.shared
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else {
            completion(.failed(.incompatible))
            return
        }
        fetchSnapshot { result in
            // Release the snapshot's private board on every exit — including
            // the availability guard below — so a shelf that closes during a
            // large paste does not leave the named board registered.
            let board: NSPasteboard?
            if case let .compatible(b) = result { board = b } else { board = nil }
            defer { board?.releaseGlobally() }

            // The shelf can be switched off or uninstalled while the
            // pasteboard provider prepares its data. Recheck the destination
            // before importing or surfacing an error for a shelf that closed.
            guard AppFeature.shelf.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else {
                completion(.failed(.unavailable))
                return
            }
            switch result {
            case let .compatible(b):
                let accepted = shelf.accept(pasteboard: b)
                completion(accepted ? .imported : .failed(.incompatible))
            case .empty:
                completion(.failed(.empty))
            case .incompatible:
                completion(.failed(.incompatible))
            }
        }
    }

    /// Ordered URLs for each pasteboard item, for media paste. A file keeps
    /// its file representation, a raw image materializes to a PNG, and any
    /// other item drops out, so a mixed batch of files and screenshots
    /// preserves copy order instead of collapsing to one representation.
    /// `stagedURLs` are the PNGs this call just wrote; the caller owns them
    /// and must remove them once the input leaves the workspace.
    static func pasteInput(from pasteboard: NSPasteboard) -> (urls: [URL], stagedURLs: Set<URL>) {
        var urls: [URL] = []
        var stagedURLs = Set<URL>()
        for item in pasteboard.pasteboardItems ?? [] {
            let fileURLs = fileURLs(from: item)
            if !fileURLs.isEmpty {
                urls.append(contentsOf: fileURLs)
            } else if let imageURL = materializedImageURL(from: item) {
                urls.append(imageURL)
                stagedURLs.insert(imageURL)
            }
        }
        return (urls, stagedURLs)
    }

    /// Resolves the providers delivered with the system Paste command into
    /// ordered URLs, in copy order. A file provider keeps its file URL, an
    /// image provider materializes to a PNG. The keyboard path uses this so
    /// the gesture's own items are imported instead of re-reading the general
    /// clipboard after it may have changed.
    static func pasteInput(from providers: [NSItemProvider],
                           completion: @escaping (urls: [URL], stagedURLs: Set<URL>) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var indexed: [(offset: Int, url: URL)] = []
        var stagedURLs = Set<URL>()
        for (offset, provider) in providers.enumerated() {
            group.enter()
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let itemURL = item as? URL {
                        url = itemURL
                    } else if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else {
                        url = nil
                    }
                    if let url {
                        lock.lock()
                        indexed.append((offset, url))
                        lock.unlock()
                    }
                    group.leave()
                }
            } else if let imageType = provider.registeredTypeIdentifiers.first(where: { id in
                UTType(id)?.conforms(to: .image) == true
            }) {
                provider.loadDataRepresentation(forTypeIdentifier: imageType) { data, _ in
                    if let data, let url = materializedImageURL(from: data) {
                        lock.lock()
                        indexed.append((offset, url))
                        stagedURLs.insert(url)
                        lock.unlock()
                    }
                    group.leave()
                }
            } else {
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(urls: indexed.sorted { $0.offset < $1.offset }.map(\.url),
                       stagedURLs: stagedURLs)
        }
    }

    static func materializedImageURL(from pasteboard: NSPasteboard) -> URL? {
        guard let image = NSImage(pasteboard: pasteboard),
              let tiff = image.tiffRepresentation else { return nil }
        return materializedImageURL(from: tiff)
    }

    /// Writes image data into a temporary PNG, used both for a clipboard
    /// snapshot and for the data supplied by a paste gesture provider.
    static func materializedImageURL(from data: Data) -> URL? {
        guard let rep = NSBitmapImageRep(data: data),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("VorssaintClipboard-\(UUID().uuidString).png", isDirectory: false)
        do {
            try png.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    static func materializedImageURL(from item: NSPasteboardItem) -> URL? {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        guard writeCopy(of: item, to: board) else { return nil }
        return materializedImageURL(from: board)
    }

    /// File URLs a single pasteboard item carries. Reading through a fresh
    /// board keeps this independent from the shelf's whole-board read, so a
    /// mixed batch resolves each item on its own.
    private static func fileURLs(from item: NSPasteboardItem) -> [URL] {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        guard writeCopy(of: item, to: board) else { return [] }
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = board.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [NSURL],
           !urls.isEmpty {
            return unique(urls.map { $0 as URL }.filter(\.isFileURL))
        }
        if let paths = board.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !paths.isEmpty {
            return unique(paths.map { URL(fileURLWithPath: $0) })
        }
        return []
    }

    private static func writeCopy(of item: NSPasteboardItem, to board: NSPasteboard) -> Bool {
        let copy = NSPasteboardItem()
        for type in item.types {
            if let data = item.data(forType: type) { copy.setData(data, forType: type) }
        }
        return !copy.types.isEmpty && board.writeObjects([copy])
    }

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func snapshotGeneralPasteboard() -> ClipboardSnapshot {
        let source = NSPasteboard.general
        guard let entries = source.pasteboardItems, !entries.isEmpty else { return .empty }

        var copies: [NSPasteboardItem] = []
        for entry in entries {
            let copy = NSPasteboardItem()
            for type in entry.types where ShelfPasteboardSupport.isDroppablePasteboardType(type.rawValue)
                && !ShelfPasteboardSupport.isFilePromiseType(type.rawValue) {
                guard let data = entry.data(forType: type), !data.isEmpty else { continue }
                copy.setData(data, forType: type)
            }
            if !copy.types.isEmpty { copies.append(copy) }
        }
        guard !copies.isEmpty else { return .incompatible }

        let board = NSPasteboard.withUniqueName()
        guard board.writeObjects(copies) else {
            board.releaseGlobally()
            return .incompatible
        }
        return .compatible(board)
    }
}
