// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// What the conversion queue is doing, in the few numbers the closed island
/// needs: that work is under way, how far along the whole batch is, and what
/// is being worked on. The island widens around the camera for it, so a long
/// conversion can be watched without opening the Files page.
@MainActor
final class ConvertProgress: ObservableObject {
    static let shared = ConvertProgress()

    /// Some job has not finished.
    @Published private(set) var active = false
    /// The whole batch, finished jobs counting as done. Nil before any job has started.
    @Published private(set) var fraction: Double?
    /// The file being worked on, or the first one waiting.
    @Published private(set) var name = ""
    /// Jobs not yet finished.
    @Published private(set) var remaining = 0

    private var subscription: AnyCancellable?

    private init() {
        // `objectWillChange` fires before the values change, so read on the next turn.
        subscription = JobRunner.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func refresh() {
        let jobs = JobRunner.shared.jobs
        let unfinished = jobs.filter { !$0.status.isFinished }
        let isActive = !unfinished.isEmpty
        let next = isActive ? NotchConvertSupport.overall(jobs.map { ($0.status.isFinished, $0.progress) }) : nil
        let current = unfinished.first { $0.status == .running } ?? unfinished.first
        let label = current?.detail ?? ""
        if active != isActive { active = isActive }
        if fraction != next { fraction = next }
        if name != label { name = label }
        if remaining != unfinished.count { remaining = unfinished.count }
    }
}
