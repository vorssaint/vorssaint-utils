// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

extension FeatureRecommendationContext {
    static func current() -> FeatureRecommendationContext {
        FeatureRecommendationContext(
            installed: Set(AppFeature.allCases.filter(\.isAvailable)),
            eligible: Set(AppFeature.allCases.filter { $0.installBlockedReason == nil }))
    }
}

/// A short sheet that turns a few answers into a list of features to install.
struct FeatureRecommendationSurvey: View {
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: FeatureSurveyStep = .activities
    @State private var answers = FeatureRecommendationAnswers()
    @State private var suggestions: [AppFeature] = []
    @State private var picks = Set<AppFeature>()
    @State private var cardIndex = 0
    @State private var cardOffset: CGFloat = 0
    @State private var isAnimatingDecision = false

    let onExit: () -> Void
    let onApply: (Set<AppFeature>) -> Void

    private var hub: FeatureHubStrings { FeatureStrings.hub(l10n.language) }
    private var survey: FeatureRecommendationStrings {
        FeatureRecommendationStrings.localized(l10n.language)
    }
    private var stepAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }
    private var steps: [FeatureSurveyStep] { FeatureSurveyFlow.steps(for: answers) }
    private var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }
    private var currentCard: AppFeature? {
        suggestions.indices.contains(cardIndex) ? suggestions[cardIndex] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                Group {
                    switch step {
                    case .activities: activitiesPage
                    case .details: detailsPage
                    case .flashcards: flashcardPage
                    case .review: reviewPage
                    }
                }
                .id(step)
                .transition(.opacity)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            .frame(maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header and footer

    private var headerTitle: String {
        switch step {
        case .activities: survey.text(.activitiesQuestion)
        case .details: survey.text(.detailQuestion)
        case .flashcards: survey.text(.headerFlashcards)
        case .review: survey.text(.headerReview)
        }
    }

    private var headerSubtitle: String {
        switch step {
        case .activities: survey.text(.activitiesSubtitle)
        case .details: survey.text(.detailSubtitle)
        case .flashcards: survey.text(.headerFlashcardSubtitle)
        case .review: survey.text(.reviewExplanation)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(headerTitle)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Text(String(format: survey.text(.stepFormat), stepIndex + 1, steps.count))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text(headerSubtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
    }

    /// The privacy note and the sheet's buttons, on one row that stays put
    /// while the answers scroll.
    private var footer: some View {
        HStack(spacing: 12) {
            Label(survey.text(.privacyNote), systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Group {
                Button(survey.text(.close), action: onExit)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(survey.text(.closeAccessibility))
                if stepIndex > 0 {
                    Button(survey.text(.back), action: goBack)
                }
                switch step {
                case .activities, .details:
                    Button(survey.text(.continue), action: goForward)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(answers.activities.isEmpty)
                case .flashcards:
                    Button(survey.text(.finishMatching), action: finishCards)
                case .review:
                    Button(survey.text(.applySelection)) {
                        onApply(FeatureRecommendationEngine.featuresToInstall(for: picks))
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(picks.isEmpty)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    // MARK: - Questions

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)]

    private var activitiesPage: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(FeatureSurveyActivity.allCases) { activity in
                choiceCard(title: survey.activityTitle(activity), subtitle: survey.activitySubtitle(activity),
                           symbol: activity.symbolName, isSelected: answers.activities.contains(activity)) {
                    if answers.activities.contains(activity) {
                        answers.activities.removeAll { $0 == activity }
                    } else {
                        answers.activities.append(activity)
                    }
                }
            }
        }
    }

    /// Every follow-up on one page, under the activity it belongs to.
    private var detailsPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(answers.activities.filter { !$0.detailChoices.isEmpty }) { activity in
                VStack(alignment: .leading, spacing: 8) {
                    Text(survey.activityTitle(activity))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(activity.detailChoices) { choice in
                            choiceCard(title: survey.detailTitle(choice), subtitle: nil, symbol: choice.symbol,
                                       isSelected: answers.tasks.contains(choice.id)) {
                                if !answers.tasks.insert(choice.id).inserted { answers.tasks.remove(choice.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func choiceCard(title: String, subtitle: String?, symbol: String, isSelected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fontWeight(.medium)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            // Room for two lines of each text, so neighbors match in height.
            .frame(maxWidth: .infinity, minHeight: subtitle == nil ? 52 : 82, alignment: .leading)
            .modifier(SurveyCardSurface(isSelected: isSelected))
            .contentShape([.interaction, .focusEffect], RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Suggestions

    @ViewBuilder
    private var flashcardPage: some View {
        if let feature = currentCard {
            VStack(spacing: 16) {
                HStack {
                    Text(String(format: survey.text(.suggestionCountFormat), cardIndex + 1, suggestions.count))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button(action: undoDecision) {
                        Label(l10n.s.menuUndo, systemImage: "arrow.uturn.backward")
                    }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(cardIndex == 0 || isAnimatingDecision)
                }
                suggestionCard(feature)
                    .offset(x: cardOffset)
                    .rotationEffect(.degrees(Double(cardOffset / 42)))
                    .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                        guard abs(value.translation.width) > 90,
                              abs(value.translation.width) > abs(value.translation.height) else { return }
                        decide(interested: value.translation.width > 0)
                    })
                HStack(spacing: 12) {
                    Button { decide(interested: false) } label: {
                        Text(survey.text(.notForMe)).frame(minWidth: 120)
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    // The accent color, not green: white on system green is
                    // too faint to read.
                    Button { decide(interested: true) } label: {
                        Text(survey.text(.interested)).frame(minWidth: 120)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                }
                .controlSize(.large)
            }
        }
    }

    private func suggestionCard(_ feature: AppFeature) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                SettingsIconTile(symbol: feature.symbolName, size: 44, accentGroup: feature.group)
                VStack(alignment: .leading, spacing: 4) {
                    Text(feature.hubTitle(l10n.s, hub: hub))
                        .font(.title3.weight(.semibold))
                    Text(feature.hubDescription(hub))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            let reasons = reasonTitles(for: feature)
            if !reasons.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(survey.text(.workflowTitle))
                        .font(.callout.weight(.semibold))
                    ForEach(reasons, id: \.self) { reason in
                        Label(reason, systemImage: "checkmark")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SurveyCardSurface(isSelected: false))
        .accessibilityElement(children: .combine)
    }

    /// The person's own answers that led here, never the feature's
    /// description again.
    private func reasonTitles(for feature: AppFeature) -> [String] {
        FeatureRecommendationEngine.reasons(for: feature, answers: answers).prefix(2).map {
            switch $0 {
            case .task(let choice): survey.detailTitle(choice)
            case .activity(let activity): survey.activityTitle(activity)
            }
        }
    }

    @ViewBuilder
    private var reviewPage: some View {
        if suggestions.isEmpty {
            ContentUnavailableView(survey.text(.noSuggestionsTitle), systemImage: "checkmark.circle",
                                   description: Text(survey.text(.existingSetupDescription)))
                .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(format: survey.text(.reviewCountFormat), picks.count, suggestions.count))
                    .font(.headline)
                    .padding(.bottom, 4)
                ForEach(suggestions, id: \.self) { feature in
                    reviewRow(feature)
                    if feature != suggestions.last { Divider() }
                }
            }
        }
    }

    private func reviewRow(_ feature: AppFeature) -> some View {
        Toggle(isOn: Binding(
            get: { picks.contains(feature) },
            set: { if $0 { picks.insert(feature) } else { picks.remove(feature) } }
        )) {
            HStack(spacing: 12) {
                SettingsIconTile(symbol: feature.symbolName, size: 28, accentGroup: feature.group)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.hubTitle(l10n.s, hub: hub))
                        .fontWeight(.medium)
                    Text(feature.hubDescription(hub))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 2)
    }

    // MARK: - Moving through the survey

    private func goForward() {
        guard let next = FeatureSurveyFlow.step(after: step, answers: answers) else { return }
        if next == .flashcards {
            suggestions = FeatureRecommendationEngine.recommend(answers, context: .current())
            picks = []
            cardIndex = 0
        }
        // Nothing left to suggest: the last page says so.
        show(next == .flashcards && suggestions.isEmpty ? .review : next)
    }

    private func goBack() {
        guard var previous = FeatureSurveyFlow.step(before: step, answers: answers) else { return }
        if previous == .flashcards {
            if suggestions.isEmpty {
                previous = FeatureSurveyFlow.step(before: .flashcards, answers: answers) ?? .activities
            } else {
                // The last card reached, so its answer can still be undone.
                cardIndex = min(cardIndex, suggestions.count - 1)
            }
        }
        show(previous)
    }

    private func show(_ next: FeatureSurveyStep) {
        withAnimation(stepAnimation) { step = next }
    }

    private func decide(interested: Bool) {
        guard !isAnimatingDecision, let feature = currentCard else { return }
        isAnimatingDecision = true
        if interested { picks.insert(feature) } else { picks.remove(feature) }
        if !reduceMotion {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                cardOffset = interested ? 700 : -700
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.24)) {
            // Finishing or going back in the meantime already settled this.
            guard step == .flashcards, isAnimatingDecision else { return }
            cardIndex += 1
            cardOffset = 0
            isAnimatingDecision = false
            if currentCard == nil { finishCards() }
        }
    }

    /// Brings the previous card back and forgets the answer given to it.
    private func undoDecision() {
        guard !isAnimatingDecision, suggestions.indices.contains(cardIndex - 1) else { return }
        withAnimation(stepAnimation) {
            cardIndex -= 1
            picks.remove(suggestions[cardIndex])
        }
    }

    private func finishCards() {
        isAnimatingDecision = false
        // Finishing mid-swipe would leave the card off screen for Back.
        cardOffset = 0
        show(.review)
    }
}

private struct SurveyCardSurface: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .background(isSelected ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.03),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.1))
            }
    }
}
