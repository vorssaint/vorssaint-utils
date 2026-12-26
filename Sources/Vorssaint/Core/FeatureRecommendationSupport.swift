// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FeatureSurveyActivity: String, CaseIterable, Identifiable {
    case browsingAndPeople
    case photosAndCreative
    case musicVideoAndGames
    case personalPlanning
    case movingBetweenApps
    case makingOrSharingCaptures
    case workOrStudy
    case softwareDevelopment
    case everydayMix

    var id: Self { self }

    var symbolName: String {
        switch self {
        case .browsingAndPeople: "bubble.left.and.bubble.right"
        case .photosAndCreative: "scribble.variable"
        case .musicVideoAndGames: "play.rectangle"
        case .personalPlanning: "note.text"
        case .movingBetweenApps: "rectangle.on.rectangle"
        case .makingOrSharingCaptures: "camera.viewfinder"
        case .workOrStudy: "book.closed"
        case .softwareDevelopment: "chevron.left.forwardslash.chevron.right"
        case .everydayMix: "sparkles"
        }
    }

    var features: Set<AppFeature> {
        switch self {
        case .browsingAndPeople:
            [.clipboardHistory, .urlCleaner, .quickLauncher, .notchNotifications]
        case .photosAndCreative:
            [.screenshot, .screenRecorder, .screenOCR, .colorPicker, .mediaTools]
        case .musicVideoAndGames:
            [.mixer, .soundOutputSwitcher, .notch, .notchLyrics]
        case .personalPlanning:
            [.scratchpad, .clipboardHistory, .shelf, .notchCalendar]
        case .movingBetweenApps:
            [.switcher, .dockPreview, .windowLayout, .quickLauncher]
        case .makingOrSharingCaptures:
            [.screenshot, .screenRecorder, .screenOCR, .shelf]
        case .workOrStudy:
            [.clipboardHistory, .textSnippets, .shelf, .commandBar]
        case .softwareDevelopment:
            [.commandBar, .clipboardHistory, .textSnippets, .windowLayout, .switcher]
        case .everydayMix:
            FeaturePreset.essential.features
        }
    }

    var detailChoices: [FeatureSurveyDetailChoice] {
        switch self {
        case .browsingAndPeople:
            [
                .init(id: "web-links", symbol: "link",
                      features: [.clipboardHistory, .urlCleaner, .shelf]),
                .init(id: "messages", symbol: "rectangle.on.rectangle",
                      features: [.switcher, .dockPreview]),
                .init(id: "notifications", symbol: "bell",
                      features: [.notchNotifications, .notch])
            ]
        case .photosAndCreative:
            [
                .init(id: "photo-capture", symbol: "camera.viewfinder",
                      features: [.screenshot, .screenRecorder]),
                .init(id: "photo-text", symbol: "text.viewfinder",
                      features: [.screenOCR]),
                .init(id: "creative-tools", symbol: "eyedropper",
                      features: [.colorPicker, .radialMenu])
            ]
        case .musicVideoAndGames:
            [
                .init(id: "media-controls", symbol: "waveform",
                      features: [.mixer, .soundOutputSwitcher, .audioPriority]),
                .init(id: "media-window", symbol: "macwindow",
                      features: [.windowLayout, .windowMaximizer]),
                .init(id: "media-timing", symbol: "timer",
                      features: [.notchTimer])
            ]
        case .personalPlanning:
            [
                .init(id: "quick-notes", symbol: "note.text",
                      features: [.scratchpad]),
                .init(id: "saved-items", symbol: "tray.full",
                      features: [.shelf, .clipboardHistory]),
                .init(id: "file-tidy", symbol: "folder",
                      features: [.finderRename, .finderCutPaste])
            ]
        case .movingBetweenApps:
            [
                .init(id: "switch-apps", symbol: "rectangle.on.rectangle",
                      features: [.switcher, .quickLauncher]),
                .init(id: "arrange-windows", symbol: "macwindow",
                      features: [.windowLayout, .windowMaximizer]),
                .init(id: "dock-apps", symbol: "dock.rectangle",
                      features: [.dockPreview, .dockClick])
            ]
        case .makingOrSharingCaptures:
            [
                .init(id: "capture-edit", symbol: "pencil.tip.crop.circle",
                      features: [.screenshot, .mediaTools]),
                .init(id: "capture-share", symbol: "square.and.arrow.up",
                      features: [.screenshot, .screenRecorder, .shelf]),
                .init(id: "capture-text", symbol: "text.viewfinder",
                      features: [.screenOCR]),
                .init(id: "capture-organize", symbol: "folder",
                      features: [.shelf, .finderRename])
            ]
        case .workOrStudy:
            [
                .init(id: "work-research", symbol: "books.vertical",
                      features: [.shelf, .clipboardHistory]),
                .init(id: "work-documents", symbol: "doc.text",
                      features: [.textSnippets, .pastePlain]),
                .init(id: "work-meetings", symbol: "rectangle.on.rectangle",
                      features: [.switcher, .micMute, .scratchpad])
            ]
        case .softwareDevelopment:
            [
                .init(id: "dev-copy", symbol: "doc.on.clipboard",
                      features: [.clipboardHistory, .pastePlain]),
                .init(id: "dev-tools", symbol: "rectangle.on.rectangle",
                      features: [.switcher, .windowLayout]),
                .init(id: "dev-repeat", symbol: "command",
                      features: [.commandBar, .textSnippets, .radialMenu]),
                .init(id: "dev-inspect", symbol: "text.viewfinder",
                      features: [.screenOCR])
            ]
        case .everydayMix:
            []
        }
    }
}

struct FeatureSurveyDetailChoice: Identifiable, Hashable {
    let id: String
    let symbol: String
    let features: Set<AppFeature>
}

/// The survey asks what someone does, then once for the details, so it is
/// never longer than four steps however many activities are picked.
enum FeatureSurveyStep: CaseIterable {
    case activities
    case details
    case flashcards
    case review
}

struct FeatureRecommendationAnswers: Equatable {
    /// In the order they were picked: earlier ones count for more.
    var activities: [FeatureSurveyActivity] = []
    /// The ids of the detail choices picked, unique across activities.
    var tasks: Set<String> = []

    /// Picks whose activity is still selected. Deselecting an activity
    /// silences its details without forgetting them.
    var activeChoices: [FeatureSurveyDetailChoice] {
        activities.flatMap(\.detailChoices).filter { tasks.contains($0.id) }
    }
}

enum FeatureSurveyFlow {
    static func steps(for answers: FeatureRecommendationAnswers) -> [FeatureSurveyStep] {
        // Counted before the first pick too, so the total only ever shrinks.
        let hasDetails = answers.activities.isEmpty
            || answers.activities.contains { !$0.detailChoices.isEmpty }
        return FeatureSurveyStep.allCases.filter { $0 != .details || hasDetails }
    }

    static func step(after step: FeatureSurveyStep, answers: FeatureRecommendationAnswers) -> FeatureSurveyStep? {
        neighbor(of: step, offset: 1, answers: answers)
    }

    static func step(before step: FeatureSurveyStep, answers: FeatureRecommendationAnswers) -> FeatureSurveyStep? {
        neighbor(of: step, offset: -1, answers: answers)
    }

    private static func neighbor(of step: FeatureSurveyStep, offset: Int,
                                 answers: FeatureRecommendationAnswers) -> FeatureSurveyStep? {
        let steps = steps(for: answers)
        guard let index = steps.firstIndex(of: step), steps.indices.contains(index + offset) else { return nil }
        return steps[index + offset]
    }
}

struct FeatureRecommendationContext {
    let installed: Set<AppFeature>
    let eligible: Set<AppFeature>
}

/// Why a feature was suggested: one of the person's own answers.
enum FeatureRecommendationReason: Equatable {
    case task(FeatureSurveyDetailChoice)
    case activity(FeatureSurveyActivity)
}

enum FeatureRecommendationEngine {
    static let minimumFeaturesPerActivity = 2
    static let maximumSuggestions = 8

    static var isBroadEnough: Bool {
        FeatureSurveyActivity.allCases.allSatisfy { $0.features.count >= minimumFeaturesPerActivity }
    }

    static func recommend(_ answers: FeatureRecommendationAnswers,
                          context: FeatureRecommendationContext) -> [AppFeature] {
        var scores: [AppFeature: Int] = [:]
        for (index, activity) in answers.activities.enumerated() {
            for feature in activity.features { scores[feature, default: 0] += max(2, 6 - index) }
        }
        // A task is a specific answer, so it outweighs any one activity.
        for choice in answers.activeChoices {
            for feature in choice.features { scores[feature, default: 0] += 10 }
        }

        let ranked = scores.keys
            .filter { context.eligible.contains($0) && !context.installed.contains($0) }
            .sorted {
                let left = scores[$0, default: 0], right = scores[$1, default: 0]
                return left == right ? $0.rawValue < $1.rawValue : left > right
            }
        return Array(placingIsland(in: ranked, context: context).prefix(maximumSuggestions))
    }

    /// The island's additions do nothing without it, so it is suggested just
    /// before the first of them, and they are left out where it cannot run.
    private static func placingIsland(in ranked: [AppFeature],
                                      context: FeatureRecommendationContext) -> [AppFeature] {
        let additions = Set(AppFeature.dynamicIslandExtensions)
        guard !context.installed.contains(.notch),
              let first = ranked.firstIndex(where: additions.contains) else { return ranked }
        guard context.eligible.contains(.notch) else { return ranked.filter { !additions.contains($0) } }
        if let island = ranked.firstIndex(of: .notch), island < first { return ranked }
        var ordered = ranked.filter { $0 != .notch }
        ordered.insert(.notch, at: ordered.firstIndex(where: additions.contains) ?? 0)
        return ordered
    }

    /// The picks as they are installed: an island addition brings the island.
    static func featuresToInstall(for picks: Set<AppFeature>) -> Set<AppFeature> {
        picks.isDisjoint(with: AppFeature.dynamicIslandExtensions) ? picks : picks.union([.notch])
    }

    /// The answers that led to `feature`, most specific first.
    static func reasons(for feature: AppFeature,
                        answers: FeatureRecommendationAnswers) -> [FeatureRecommendationReason] {
        let tasks = answers.activeChoices.filter { $0.features.contains(feature) }
        if !tasks.isEmpty { return tasks.map(FeatureRecommendationReason.task) }
        let activities = answers.activities.filter { $0.features.contains(feature) }
        if feature == .notch, activities.isEmpty {
            // Suggested only because one of its additions was.
            return AppFeature.dynamicIslandExtensions
                .map { reasons(for: $0, answers: answers) }.first { !$0.isEmpty } ?? []
        }
        return activities.map(FeatureRecommendationReason.activity)
    }
}
