// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics

/// Reads where macOS places the active displays and moves secondary ones,
/// through the public Quartz Display Services configuration calls.
final class DisplayArrangementService: ObservableObject {
    static let shared = DisplayArrangementService()

    enum ApplyResult: Equatable {
        case applied
        /// The displays or their positions changed since the draft began.
        case changed
        case failed
    }

    @Published private(set) var current = DisplayArrangement(displays: [])
    private var observer: NSObjectProtocol?

    private init() {
        refresh()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        let read = Self.read()
        if read != current { current = read }
    }

    /// Applies `draft` in one configuration, only if macOS still has the
    /// displays and positions `base` recorded. macOS keeps it for this set of
    /// displays, as it keeps one made in System Settings. Only the displays
    /// that move are configured: setting one to where it already is can hold
    /// the configuration up for seconds. macOS may still adjust what it is
    /// given, so `current` is read again before `completion`.
    ///
    /// Completing a configuration waits on WindowServer while it rearranges
    /// every display, so it runs off the main thread, which keeps drawing
    /// meanwhile. It reports failure if WindowServer has not answered within
    /// `timeout`.
    func apply(_ draft: DisplayArrangement, basedOn base: DisplayArrangement, timeout: TimeInterval = 10,
               completion: @escaping (ApplyResult) -> Void) {
        refresh()
        guard current.matches(base), draft.hasSameDisplays(as: base), draft.availability == .available else {
            completion(.changed)
            return
        }
        let moves = draft.moves(from: current)
        guard !moves.isEmpty else { completion(.applied); return }
        var finished = false
        let finish: (ApplyResult) -> Void = { [weak self] result in
            guard !finished else { return }
            finished = true
            self?.refresh()
            completion(result)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(.failed) }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.configure(moves)
            DispatchQueue.main.async { finish(result) }
        }
    }

    private static func configure(_ moves: [DisplayArrangement.Move]) -> ApplyResult {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return .failed }
        for move in moves {
            let result = CGConfigureDisplayOrigin(configuration, move.id, Int32(move.origin.x), Int32(move.origin.y))
            guard result == .success else {
                CGCancelDisplayConfiguration(configuration)
                return .failed
            }
        }
        // Kept like an arrangement made in System Settings; a session-only
        // one would not outlast the login.
        guard CGCompleteDisplayConfiguration(configuration, .permanently) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return .failed
        }
        return .applied
    }

    private static func read() -> DisplayArrangement {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return DisplayArrangement(displays: []) }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return DisplayArrangement(displays: []) }
        let names = Dictionary(NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, String)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (number.uint32Value, screen.localizedName)
        }, uniquingKeysWith: { first, _ in first })
        let active = ids.prefix(Int(count))
        let mirrored = active.contains { CGDisplayIsInMirrorSet($0) != 0 }
        // A display that mirrors another has no position of its own.
        let displays = active.filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }.map { id in
            ArrangedDisplay(id: id, name: names[id] ?? "", frame: CGDisplayBounds(id), isMain: CGDisplayIsMain(id) != 0,
                           isBuiltIn: CGDisplayIsBuiltin(id) != 0)
        }
        return DisplayArrangement(displays: displays.sorted {
            $0.isMain != $1.isMain ? $0.isMain : ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY)
        }, mirrored: mirrored)
    }
}
