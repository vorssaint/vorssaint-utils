// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// On-device lyrics translation backed by Apple's Translation framework (macOS 15+).
/// Keeps translations only in memory for the currently loaded song and target language.
final class NotchLyricsTranslationService: ObservableObject {
    static let shared = NotchLyricsTranslationService()

    enum State: Equatable {
        case idle
        case translating
        case ready
        case downloadNeeded
        case unsupported
        case failed
    }

    struct CacheKey: Equatable {
        let lines: [String]
        let target: String
    }

    struct Job: Equatable {
        let id: UUID
        let key: CacheKey
        let lines: [String]
        let sourceIdentifier: String?
        let targetIdentifier: String
        let allowDownloadPrompt: Bool
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var translations: [String: String] = [:]
    @Published private(set) var pendingJob: Job?

    private var completedKey: CacheKey?
    private var lyricsSubscription: AnyCancellable?
    private var directTask: Task<Void, Never>?

    private init() {
        lyricsSubscription = NotchLyricsService.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sync(lyrics: NotchLyricsService.shared.lyrics, allowDownloadPrompt: false)
            }
    }

    /// Returns the cleaned translated text for a raw lyric line, or nil when
    /// translation is disabled, still loading, or identical to the original.
    func translation(for rawLine: String) -> String? {
        guard NotchLyricsSupport.isTranslationEnabled(),
              let key = NotchLyricsSupport.realLyricText(rawLine) else { return nil }
        return translations[key]
    }

    func syncWithPreferences(allowDownloadPrompt: Bool = false) {
        sync(lyrics: NotchLyricsService.shared.lyrics, allowDownloadPrompt: allowDownloadPrompt)
    }

    func requestLanguagePackDownload() {
        NSApp.activate(ignoringOtherApps: true)
        sync(lyrics: NotchLyricsService.shared.lyrics, allowDownloadPrompt: true)
    }

    func sync(lyrics: NotchLyrics?, allowDownloadPrompt: Bool) {
        guard NotchLyricsSupport.isTranslationEnabled(), let lyrics else {
            clear()
            return
        }
        let uniqueLines = NotchLyricsSupport.uniqueTranslatableLines(in: lyrics)
        guard !uniqueLines.isEmpty else {
            clear()
            return
        }
        let target = NotchLyricsSupport.targetTranslationLanguage()
        let source = NotchLyricsSupport.detectSourceLanguage(for: uniqueLines)
        if let source, NotchLyricsTranslationLanguage.sameLanguage(source, target) {
            clear()
            return
        }
        let key = CacheKey(lines: uniqueLines, target: target)
        if !allowDownloadPrompt {
            if completedKey == key { return }
            if let existing = pendingJob, existing.key == key { return }
        }
        directTask?.cancel()
        directTask = nil
        if completedKey != key {
            translations = [:]
            completedKey = nil
        }
        state = .translating
        let job = Job(id: UUID(), key: key, lines: uniqueLines, sourceIdentifier: source,
                      targetIdentifier: target, allowDownloadPrompt: allowDownloadPrompt)
        pendingJob = job
        startDirectTranslationIfAvailable(job)
    }

    func finish(job: Job, state nextState: State, map: [String: String]) {
        guard pendingJob?.id == job.id else { return }
        pendingJob = nil
        directTask = nil
        state = nextState
        if nextState == .ready {
            completedKey = job.key
            translations = map
        } else {
            completedKey = nil
            translations = [:]
        }
        NotchService.shared.syncLyricsTranslationUpdate()
    }

    private func clear() {
        let hadContent = !translations.isEmpty || state != .idle || pendingJob != nil
        directTask?.cancel()
        directTask = nil
        pendingJob = nil
        completedKey = nil
        translations = [:]
        state = .idle
        if hadContent {
            NotchService.shared.syncLyricsTranslationUpdate()
        }
    }

    /// On macOS 26+, an already-installed language pair can translate directly
    /// without depending on SwiftUI window presentation. Missing packs or
    /// macOS 15 still run through the SwiftUI `.translationTask` bridge.
    private func startDirectTranslationIfAvailable(_ job: Job) {
#if canImport(Translation) && compiler(>=6.2)
        guard #available(macOS 26.0, *), let sourceID = job.sourceIdentifier else { return }
        directTask = Task { @MainActor [weak self] in
            let source = Locale.Language(identifier: sourceID)
            let target = Locale.Language(identifier: job.targetIdentifier)
            let availability = LanguageAvailability()
            let status = await availability.status(from: source, to: target)
            guard !Task.isCancelled else { return }
            guard status == .installed else { return }
            let session = TranslationSession(installedSource: source, target: target)
            do {
                let requests = job.lines.enumerated().map { index, line in
                    TranslationSession.Request(sourceText: line, clientIdentifier: String(index))
                }
                let responses = try await session.translations(from: requests)
                guard !Task.isCancelled else { return }
                var map: [String: String] = [:]
                for response in responses {
                    guard let idx = response.clientIdentifier.flatMap(Int.init),
                          job.lines.indices.contains(idx) else { continue }
                    let original = job.lines[idx]
                    if let cleaned = NotchLyricsSupport.cleanedTranslation(response.targetText, original: original) {
                        map[original] = cleaned
                    }
                }
                self?.finish(job: job, state: .ready, map: map)
            } catch is CancellationError {
                return
            } catch {
                // Fall back to the SwiftUI bridge or surface failure if still pending.
                self?.finish(job: job, state: .failed, map: [:])
            }
        }
#endif
    }
}

extension View {
    /// Mounts the on-device Apple Translation session bridge on macOS 15+ so
    /// translations work both while expanded and while pinned compactly.
    @ViewBuilder
    func notchLyricsTranslationBridge() -> some View {
#if canImport(Translation)
        if #available(macOS 15.0, *) {
            modifier(NotchLyricsTranslationBridgeModifier())
        } else {
            self
        }
#else
        self
#endif
    }
}

#if canImport(Translation)
@available(macOS 15.0, *)
private struct NotchLyricsTranslationBridgeModifier: ViewModifier {
    @ObservedObject private var translator = NotchLyricsTranslationService.shared
    @State private var configuration: TranslationSession.Configuration?
    @State private var activeJobID: UUID?

    func body(content: Content) -> some View {
        content
            .task(id: translator.pendingJob?.id) {
                guard let job = translator.pendingJob else {
                    configuration = nil
                    activeJobID = nil
                    return
                }
                let target = Locale.Language(identifier: job.targetIdentifier)
                let source = job.sourceIdentifier.map { Locale.Language(identifier: $0) }
                let availability = LanguageAvailability()
                let status: LanguageAvailability.Status
                if let source {
                    status = await availability.status(from: source, to: target)
                } else {
                    let sample = job.lines.prefix(8).joined(separator: "\n")
                    status = (try? await availability.status(for: sample, to: target)) ?? .unsupported
                }
                guard !Task.isCancelled, translator.pendingJob?.id == job.id else { return }
                switch status {
                case .unsupported:
                    translator.finish(job: job, state: .unsupported, map: [:])
                    configuration = nil
                    return
                case .supported where !job.allowDownloadPrompt:
                    translator.finish(job: job, state: .downloadNeeded, map: [:])
                    configuration = nil
                    return
                case .installed:
#if compiler(>=6.2)
                    if #available(macOS 26.0, *), source != nil {
                        // Direct installed-pair translation handles this job without a view session.
                        return
                    }
#endif
                    break
                case .supported:
                    break
                @unknown default:
                    break
                }
                activeJobID = job.id
                if var existing = configuration, existing.source == source, existing.target == target {
                    existing.invalidate()
                    configuration = existing
                } else {
                    configuration = TranslationSession.Configuration(source: source, target: target)
                }
            }
            .translationTask(configuration) { session in
                guard let job = await MainActor.run(body: { translator.pendingJob }),
                      await MainActor.run(body: { activeJobID == job.id }) else { return }
                do {
                    if job.allowDownloadPrompt {
                        try await session.prepareTranslation()
                    }
                    let requests = job.lines.enumerated().map { index, line in
                        TranslationSession.Request(sourceText: line, clientIdentifier: String(index))
                    }
                    let responses = try await session.translations(from: requests)
                    var map: [String: String] = [:]
                    for response in responses {
                        guard let idx = response.clientIdentifier.flatMap(Int.init),
                              job.lines.indices.contains(idx) else { continue }
                        let original = job.lines[idx]
                        if let cleaned = NotchLyricsSupport.cleanedTranslation(response.targetText, original: original) {
                            map[original] = cleaned
                        }
                    }
                    let resolved = map
                    await MainActor.run {
                        translator.finish(job: job, state: .ready, map: resolved)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    await MainActor.run {
                        translator.finish(job: job, state: job.allowDownloadPrompt ? .downloadNeeded : .failed, map: [:])
                    }
                }
            }
    }
}
#endif
