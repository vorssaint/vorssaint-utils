// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// Voice Typing's recent transcripts, saved owner-only in Vorssaint's own folder so a message
/// can be copied or pasted again. Speech from a password field never reaches it.
@MainActor
final class VoiceHistoryStore: ObservableObject {
    static let shared = VoiceHistoryStore()
    static let limit = 50

    @Published private(set) var history: VoiceHistory

    private static var fileURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("VoiceTypingHistory.json")
    }

    private init() {
        history = Self.fileURL.flatMap { try? Data(contentsOf: $0) }.map(VoiceHistory.init(stored:)) ?? VoiceHistory()
    }

    var latest: String? { history.entries.first?.text }

    func add(_ text: String) {
        history.add(text, at: Date(), limit: Self.limit)
        guard let url = Self.fileURL, let container = PrivateFileStore.containerURL,
              PrivateFileStore.createDirectory(at: container) else { return }
        PrivateFileStore.write(history.encoded(), to: url)
    }

    func clear() {
        history.removeAll()
        if let url = Self.fileURL { try? FileManager.default.removeItem(at: url) }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
