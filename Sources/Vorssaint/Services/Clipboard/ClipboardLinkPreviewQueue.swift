// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CryptoKit
import Foundation

/// Which link previews fetch now and which wait: at most `capacity` at a
/// time, the rest in the order they were asked for. A card asks once, when it
/// comes on screen, so a link turned away instead would never be fetched.
struct ClipboardLinkPreviewQueue {
    let capacity: Int
    private(set) var running: Set<URL> = []
    private(set) var waiting: [URL] = []
    /// Moves on with every `reset()`: an answer to a fetch started before
    /// it arrives late and counts for nothing.
    private(set) var generation = 0

    init(capacity: Int) {
        self.capacity = capacity
    }

    func contains(_ url: URL) -> Bool {
        running.contains(url) || waiting.contains(url)
    }

    /// True when the link may start now; otherwise it waits its turn, once.
    mutating func admit(_ url: URL) -> Bool {
        guard !contains(url) else { return false }
        guard running.count < capacity else {
            waiting.append(url)
            return false
        }
        running.insert(url)
        return true
    }

    /// Frees the link's place and returns the waiting links that start now.
    mutating func finish(_ url: URL) -> [URL] {
        running.remove(url)
        var started: [URL] = []
        while running.count < capacity, !waiting.isEmpty {
            let next = waiting.removeFirst()
            running.insert(next)
            started.append(next)
        }
        return started
    }

    /// Whether an answer for a link fetched in `generation` still counts:
    /// only one for a running fetch started since the last reset.
    func accepts(_ url: URL, from generation: Int) -> Bool {
        generation == self.generation && running.contains(url)
    }

    /// Forgets every link, running or waiting. The running fetches are
    /// cancelled by the caller, and any answer they still give is late.
    mutating func reset() {
        running = []
        waiting = []
        generation += 1
    }
}

/// The files a link preview leaves on disk, `<key>.txt` and `<key>.png`,
/// named by a hash so the address itself is never written.
enum ClipboardLinkPreviewFiles {
    static func key(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The files no kept link points at any more.
    static func stale(_ files: [URL], keeping links: Set<URL>) -> [URL] {
        let keys = Set(links.map(key(for:)))
        return files.filter { !keys.contains($0.deletingPathExtension().lastPathComponent) }
    }
}
