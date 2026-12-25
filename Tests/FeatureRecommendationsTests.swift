// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FeatureRecommendationsTests {
    static func run(_ suite: TestSuite) {
        copy(suite)
        flow(suite)
        suggestions(suite)
        catalog(suite)
    }

    private static func copy(_ suite: TestSuite) {
        let choices = FeatureSurveyActivity.allCases.flatMap(\.detailChoices)
        suite.expect(Set(choices.map(\.id)).count == choices.count,
                     "every detail choice has its own id, so one pick never selects another")
        for (language, _) in LocalizationTests.languages {
            let strings = FeatureRecommendationStrings.localized(language)
            let formats = [String(format: strings.text(.stepFormat), 3, 9),
                           String(format: strings.text(.reviewCountFormat), 3, 9),
                           String(format: strings.text(.suggestionCountFormat), 3, 9)]
            suite.expect(strings.allUserVisibleCopy.allSatisfy {
                             !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         }
                         && formats.allSatisfy { !$0.contains("%") && $0.contains("3") && $0.contains("9") }
                         && choices.allSatisfy { !strings.detailTitle($0).isEmpty },
                         "the survey is complete in \(language.rawValue)")
            // The copy is stored by position, so a dropped field shows up as
            // a sentence where a button label belongs.
            suite.expect(!strings.text(.continue).contains("%") && strings.text(.continue).count < 30
                         && strings.text(.stepFormat).contains("%1$d")
                         && strings.text(.suggestionCountFormat).contains("%2$d")
                         && strings.text(.back).count < 20,
                         "the survey's copy lines up with its keys in \(language.rawValue)")
        }
        let english = FeatureRecommendationStrings.localized(.enUS)
        suite.expect(english.activityTitle(.softwareDevelopment) == "Software development"
                     && english.activitySubtitle(.softwareDevelopment) == "Code, terminals, tools, and debugging"
                     && english.detailTitle(FeatureSurveyActivity.softwareDevelopment.detailChoices[3])
                        == "Read text from screenshots or references",
                     "titles, subtitles and details each read their own part of the catalog")
    }

    private static func flow(_ suite: TestSuite) {
        let everything = FeatureRecommendationAnswers(activities: FeatureSurveyActivity.allCases)
        suite.expect(FeatureSurveyFlow.steps(for: everything) == [.activities, .details, .flashcards, .review]
                     && FeatureSurveyFlow.steps(for: FeatureRecommendationAnswers()).count == 4,
                     "picking every activity still takes four steps, the number shown before the first pick")
        let mix = FeatureRecommendationAnswers(activities: [.everydayMix])
        suite.expect(FeatureSurveyFlow.steps(for: mix) == [.activities, .flashcards, .review]
                     && FeatureSurveyFlow.step(after: .activities, answers: mix) == .flashcards
                     && FeatureSurveyFlow.step(before: .flashcards, answers: mix) == .activities,
                     "a bit of everything skips the details in both directions")
        suite.expect(FeatureSurveyFlow.step(before: .activities, answers: everything) == nil
                     && FeatureSurveyFlow.step(after: .review, answers: everything) == nil,
                     "the survey stops at its first and last pages")
    }

    private static func suggestions(_ suite: TestSuite) {
        let all = Set(AppFeature.allCases)
        func recommend(_ activities: [FeatureSurveyActivity], tasks: Set<String> = [],
                       installed: Set<AppFeature> = [], eligible: Set<AppFeature>? = nil) -> [AppFeature] {
            FeatureRecommendationEngine.recommend(
                FeatureRecommendationAnswers(activities: activities, tasks: tasks),
                context: FeatureRecommendationContext(installed: installed, eligible: eligible ?? all))
        }

        suite.expect(FeatureRecommendationEngine.isBroadEnough
                     && FeatureSurveyActivity.allCases.allSatisfy { !recommend([$0]).isEmpty },
                     "every activity leads to suggestions")
        suite.expect(Set(recommend([.everydayMix])) == FeaturePreset.essential.features,
                     "a bit of everything suggests the Essentials bundle")
        suite.expect(recommend(FeatureSurveyActivity.allCases).count
                        == FeatureRecommendationEngine.maximumSuggestions,
                     "a long list of answers still gives a short list of suggestions")

        let development = recommend([.softwareDevelopment], tasks: ["dev-inspect"])
        suite.expect(development.first == .screenOCR,
                     "a specific task outranks what its activity suggests in general")
        suite.expect(recommend([.softwareDevelopment, .photosAndCreative]).first != .screenshot
                     && recommend([.photosAndCreative, .softwareDevelopment]).first != .commandBar,
                     "the activity picked first counts for more")
        suite.expect(!recommend([.photosAndCreative], tasks: ["dev-repeat"]).contains(.commandBar),
                     "details of an activity that was deselected stop counting")
        suite.expect(!recommend([.movingBetweenApps], installed: [.switcher]).contains(.switcher)
                     && !recommend([.movingBetweenApps], eligible: all.subtracting([.dockPreview]))
                        .contains(.dockPreview),
                     "installed features and ones this Mac cannot run are not suggested")

        // The island's additions show nothing until the island is installed.
        let timer = recommend([.personalPlanning, .musicVideoAndGames], tasks: ["media-timing"])
        let island = timer.firstIndex(of: .notch), addition = timer.firstIndex(of: .notchTimer)
        suite.expect(island != nil && addition != nil && island! < addition!,
                     "an island addition is suggested right after the island it needs")
        suite.expect(Set(recommend([.musicVideoAndGames], tasks: ["media-timing"],
                                   eligible: all.subtracting([.notch])))
                        .isDisjoint(with: AppFeature.dynamicIslandExtensions),
                     "island additions are left out where the island cannot run")
        suite.expect(!recommend([.musicVideoAndGames], tasks: ["media-timing"], installed: [.notch])
                        .contains(.notch),
                     "an installed island is not suggested again")
        suite.expect(FeatureRecommendationEngine.featuresToInstall(for: [.notchTimer]) == [.notchTimer, .notch]
                     && FeatureRecommendationEngine.featuresToInstall(for: [.mixer]) == [.mixer],
                     "installing an island addition brings the island, and nothing else is added")

        let answers = FeatureRecommendationAnswers(activities: [.softwareDevelopment, .workOrStudy],
                                                   tasks: ["dev-copy", "work-research"])
        func reasonIDs(_ feature: AppFeature) -> [String] {
            FeatureRecommendationEngine.reasons(for: feature, answers: answers).map {
                switch $0 {
                case .task(let choice): choice.id
                case .activity(let activity): activity.rawValue
                }
            }
        }
        suite.expect(reasonIDs(.clipboardHistory) == ["dev-copy", "work-research"]
                     && reasonIDs(.commandBar) == ["softwareDevelopment", "workOrStudy"]
                     && reasonIDs(.mixer).isEmpty,
                     "a suggestion is explained by the answers behind it, the specific ones first")
        for activity in FeatureSurveyActivity.allCases {
            let tasks = Set(activity.detailChoices.map(\.id))
            let answers = FeatureRecommendationAnswers(activities: [activity], tasks: tasks)
            suite.expect(recommend([activity], tasks: tasks).allSatisfy {
                !FeatureRecommendationEngine.reasons(for: $0, answers: answers).isEmpty
            }, "every suggestion for \(activity.rawValue) can say why it is there")
        }
    }

    private static func catalog(_ suite: TestSuite) {
        let queryFeatures: [AppFeature] = [.switcher, .dockPreview, .brightness]
        let installed: Set<AppFeature> = [.dockPreview]
        let search = FeatureCatalogQuery.filter(
            queryFeatures,
            text: "PREVIEW",
            category: .windowsDock,
            status: .installed,
            searchTerms: { "\($0.rawValue) dock previews" },
            isInstalled: { installed.contains($0) },
            isEnabled: { $0 == .dockPreview })
        suite.expect(search == [.dockPreview],
                     "catalog search composes case-insensitively with category and install-status filters")
        let enabled = FeatureCatalogQuery.filter(
            queryFeatures,
            text: "",
            category: nil,
            status: .enabled,
            searchTerms: { $0.rawValue },
            isInstalled: { installed.contains($0) },
            isEnabled: { $0 == .dockPreview })
        suite.expect(enabled == [.dockPreview],
                     "the enabled filter returns active features only")
        let alphabetical = FeatureCatalogQuery.sort(
            queryFeatures,
            by: .name,
            isInstalled: { installed.contains($0) },
            title: { $0 == .brightness ? "A" : ($0 == .switcher ? "B" : "C") })
        suite.expect(alphabetical == [.brightness, .switcher, .dockPreview],
                     "name sort uses localized display-title ordering")
        let installedFirst = FeatureCatalogQuery.sort(
            queryFeatures,
            by: .installedFirst,
            isInstalled: { installed.contains($0) },
            title: { $0.rawValue })
        suite.expect(installedFirst.first == .dockPreview,
                     "installed-first sort preserves a useful install-state grouping")
    }
}
