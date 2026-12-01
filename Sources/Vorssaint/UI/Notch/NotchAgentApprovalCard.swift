// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A Claude Code or Codex request, in place of the page until it is answered
/// here, answered in the terminal, or handed back to the terminal: a tool to
/// allow, AskUserQuestion questions to answer, or an ExitPlanMode plan.
struct NotchAgentApprovalCard: View {
    let request: ClaudeApprovalRequest
    @ObservedObject private var l10n = L10n.shared
    /// Per question: the chosen option indices, whether "Other" is open, and its text.
    @State private var chosen: [Set<Int>] = []
    @State private var otherOpen: [Bool] = []
    @State private var other: [String] = []
    /// The question on screen; questions are answered one at a time.
    @State private var step = 0
    @State private var advanceWork: DispatchWorkItem?

    private var text: ClaudeApprovalStrings { FeatureStrings.claudeApprovals(l10n.language) }
    private var product: String { ClaudeApprovalSupport.productName(request.agent) }

    /// The card reads at a glance from arm's length, a step above the page's own cards.
    private enum Size {
        static let body: CGFloat = 12.5
        static let detail: CGFloat = 11
        static let title: CGFloat = 13.5
        static let pill: CGFloat = 12.5
        static let pillHeight: CGFloat = 28
    }

    var body: some View {
        NotchAgentCardChrome {
            VStack(alignment: .leading, spacing: 8) {
                NotchAgentCardHeader(title: [request.project, request.toolName].filter { !$0.isEmpty }.joined(separator: " · "),
                                     symbol: "checkmark.shield", tint: .orange, provider: request.agent) { EmptyView() }
                switch request.kind {
                case .tool: tool
                case .questions(let questions): ask(questions)
                case .plan(let plan): review(plan)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(format: label, product))
    }

    private var label: String {
        switch request.kind {
        case .tool: return text.requestLabelFormat
        case .questions: return text.questionLabelFormat
        case .plan: return text.planLabelFormat
        }
    }

    @ViewBuilder private var tool: some View {
        Text(request.summary)
            .font(.system(size: Size.body, design: .monospaced))
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(2)
            .truncationMode(.middle)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .help(request.summary)
        // "Always" saves a rule; the card names it and where it goes before
        // anyone presses the button.
        if let grant = alwaysGrant {
            Text(grant)
                .font(.system(size: Size.detail))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(grant)
        }
        Spacer(minLength: 0)
        buttons {
            pill(text.deny, prominent: false) { answer(.deny) }
            if request.canAlways {
                pill(text.always, prominent: false) { answer(.always) }
                    .help(text.alwaysHelp)
            }
            pill(text.allow) { answer(.allow) }
        }
    }

    // MARK: Questions

    /// One question at a time, like a short form: a single choice moves on by
    /// itself, a multiple choice or typed answer moves on with Next, and the
    /// last one sends every answer. No Deny: the terminal stays the way out.
    @ViewBuilder private func ask(_ questions: [ClaudeApprovalQuestion]) -> some View {
        let answers = ClaudeApprovalSupport.answers(for: questions, chosen: chosen, other: typedOther)
        let index = min(step, max(questions.count - 1, 0))
        let isLast = index == questions.count - 1
        if questions.indices.contains(index) {
            let question = questions[index]
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let header = question.header, !header.isEmpty {
                        Text(header)
                            .font(.system(size: Size.detail, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 7)
                            .frame(height: 18)
                            .background(.white.opacity(0.1), in: Capsule(style: .continuous))
                    }
                    Spacer(minLength: 0)
                    if questions.count > 1 { progress(index, of: questions.count) }
                }
                Text(question.text)
                    .font(.system(size: Size.title, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(question.options.enumerated()), id: \.offset) { option, item in
                            optionRow(item.title, description: item.description, recommended: item.isRecommended,
                                      chosen: isChosen(index, option), multiSelect: question.multiSelect) {
                                toggle(index, option, in: question, questions: questions)
                            }
                        }
                        optionRow(text.other, description: nil, recommended: false,
                                  chosen: isOtherOpen(index), multiSelect: question.multiSelect) {
                            toggleOther(index, in: question)
                        }
                        if isOtherOpen(index) {
                            TextField(text.otherPlaceholder, text: otherBinding(index))
                                .textFieldStyle(.plain)
                                .font(.system(size: Size.body))
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(.white.opacity(0.08), in: Capsule(style: .continuous))
                                .onSubmit { forward(questions, answers: answers) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
            }
            .id(index)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .onAppear { reset(questions) }
            buttons {
                if index > 0 {
                    pill(text.back, prominent: false) { go(to: index - 1) }
                }
                if isLast {
                    pill(text.answer) { forward(questions, answers: answers) }
                        .disabled(answers == nil)
                        .opacity(answers == nil ? 0.45 : 1)
                } else {
                    pill(text.next) { forward(questions, answers: answers) }
                        .disabled(!isAnswered(index, questions[index]))
                        .opacity(isAnswered(index, questions[index]) ? 1 : 0.45)
                }
            }
        }
    }

    /// "2 of 3" beside a dot per question, the answered ones filled.
    private func progress(_ index: Int, of count: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { position in
                Capsule(style: .continuous)
                    .fill(position == index ? AnyShapeStyle(.orange)
                          : position < index ? AnyShapeStyle(.orange.opacity(0.45)) : AnyShapeStyle(.white.opacity(0.2)))
                    .frame(width: position == index ? 14 : 6, height: 6)
            }
            Text(String(format: text.stepFormat, index + 1, count))
                .font(.system(size: Size.detail, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .padding(.leading, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: text.stepFormat, index + 1, count))
    }

    /// A full-width choice like Claude Code's picker: radio or checkbox, the
    /// title, and its description underneath.
    private func optionRow(_ title: String, description: String?, recommended: Bool, chosen: Bool,
                           multiSelect: Bool, action: @escaping () -> Void) -> some View {
        let indicator = multiSelect ? (chosen ? "checkmark.square.fill" : "square")
                                    : (chosen ? "largecircle.fill.circle" : "circle")
        return Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: indicator)
                    .font(.system(size: Size.body))
                    .foregroundStyle(chosen ? AnyShapeStyle(.orange) : AnyShapeStyle(.white.opacity(0.45)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: Size.body, weight: .semibold))
                            .foregroundStyle(chosen ? AnyShapeStyle(.orange) : AnyShapeStyle(.white.opacity(0.95)))
                        if recommended {
                            Image(systemName: "star.fill").font(.system(size: 9.5)).foregroundStyle(.orange)
                        }
                    }
                    if let description, !description.isEmpty {
                        Text(description)
                            .font(.system(size: Size.detail))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(chosen ? AnyShapeStyle(.orange.opacity(0.16)) : AnyShapeStyle(.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 10))
    }

    private var typedOther: [String] {
        other.indices.map { otherOpen.indices.contains($0) && otherOpen[$0] ? other[$0] : "" }
    }

    private func reset(_ questions: [ClaudeApprovalQuestion]) {
        let count = questions.count
        guard chosen.count != count else { return }
        chosen = Array(repeating: [], count: count)
        otherOpen = Array(repeating: false, count: count)
        other = Array(repeating: "", count: count)
        step = 0
    }

    private func isChosen(_ index: Int, _ option: Int) -> Bool {
        chosen.indices.contains(index) && chosen[index].contains(option)
    }

    private func isOtherOpen(_ index: Int) -> Bool {
        otherOpen.indices.contains(index) && otherOpen[index]
    }

    /// A question counts as answered with a choice or non-blank typed text.
    private func isAnswered(_ index: Int, _ question: ClaudeApprovalQuestion) -> Bool {
        let typed = isOtherOpen(index) && other.indices.contains(index)
            && !other[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return typed || (chosen.indices.contains(index) && !chosen[index].isEmpty)
    }

    /// Multi-select toggles membership; single select replaces, closes
    /// "Other", and moves on to the next question once the pick shows.
    private func toggle(_ index: Int, _ option: Int, in question: ClaudeApprovalQuestion,
                        questions: [ClaudeApprovalQuestion]) {
        guard chosen.indices.contains(index) else { return }
        if question.multiSelect {
            if chosen[index].contains(option) { chosen[index].remove(option) } else { chosen[index].insert(option) }
            return
        }
        let picked = chosen[index] != [option]
        chosen[index] = picked ? [option] : []
        otherOpen[index] = false
        guard picked, index < questions.count - 1 else { return }
        advanceWork?.cancel()
        let work = DispatchWorkItem { if step == index { go(to: index + 1) } }
        advanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func toggleOther(_ index: Int, in question: ClaudeApprovalQuestion) {
        guard otherOpen.indices.contains(index) else { return }
        advanceWork?.cancel()
        otherOpen[index].toggle()
        if otherOpen[index], !question.multiSelect { chosen[index] = [] }
    }

    /// Next on every question but the last, which sends the answers.
    private func forward(_ questions: [ClaudeApprovalQuestion], answers: [String: String]?) {
        let index = min(step, questions.count - 1)
        guard index >= 0 else { return }
        if index < questions.count - 1 {
            if isAnswered(index, questions[index]) { go(to: index + 1) }
        } else if let answers {
            answer(.answers(answers))
        }
    }

    private func go(to index: Int) {
        advanceWork?.cancel(); advanceWork = nil
        withAnimation(.snappy(duration: 0.25)) { step = index }
    }

    private func otherBinding(_ index: Int) -> Binding<String> {
        Binding(get: { other.indices.contains(index) ? other[index] : "" },
                set: { if other.indices.contains(index) { other[index] = $0 } })
    }

    // MARK: Plan

    @ViewBuilder private func review(_ plan: String) -> some View {
        Text(ClaudeApprovalSupport.planTitle(plan) ?? text.planFallbackTitle)
            .font(.system(size: Size.title, weight: .semibold))
            .foregroundStyle(.white.opacity(0.95))
            .lineLimit(1)
        // Plain text: the island has no room for rendered headings and lists.
        ScrollView {
            Text(plan)
                .font(.system(size: Size.body))
                .foregroundStyle(.white.opacity(0.85))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        buttons {
            pill(text.keepPlanning, prominent: false) { answer(.deny) }
            pill(text.approveAcceptEdits, prominent: false) { answer(.allowAcceptingEdits) }
                .help(text.approveAcceptEditsHelp)
            pill(text.approve) { answer(.allow) }
        }
    }

    private func pill(_ title: String, prominent: Bool = true, action: @escaping () -> Void) -> some View {
        notchAgentPill(title, prominent: prominent, tint: .orange,
                       fontSize: Size.pill, height: Size.pillHeight, action: action)
    }

    /// Every action row leads with the way back to the agent's own prompt.
    private func buttons<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Button { ClaudeApprovalService.shared.handBack(request) } label: {
                Image(systemName: "terminal")
                    .font(.system(size: Size.body, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 36, height: Size.pillHeight)
                    .background(.white.opacity(0.1), in: Capsule(style: .continuous))
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(NotchButtonStyle(cornerRadius: 14))
            .help(text.answerInTerminal)
            .accessibilityLabel(text.answerInTerminal)
            Spacer(minLength: 0)
            content()
        }
    }

    /// "Always adds Bash(npm test) · this project, only you", or nil without "Always".
    private var alwaysGrant: String? {
        let rules = ClaudeApprovalSupport.alwaysRules(request.alwaysRules)
        guard request.canAlways, !rules.isEmpty else { return nil }
        var scopes: [String] = []
        for scope in rules.map(\.scope) {
            let name = scopeName(scope)
            if !name.isEmpty, !scopes.contains(name) { scopes.append(name) }
        }
        return String(format: text.alwaysGrantsFormat, rules.map(\.rule).joined(separator: ", "),
                      scopes.joined(separator: ", "))
    }

    private func scopeName(_ scope: ClaudeApprovalSupport.RuleScope) -> String {
        switch scope {
        case .localProject: return text.scopeLocalProject
        case .sharedProject: return text.scopeSharedProject
        case .allProjects: return text.scopeAllProjects
        case .session: return text.scopeSession
        case .other: return ""
        }
    }

    private func answer(_ decision: ClaudeApprovalDecision) {
        ClaudeApprovalService.shared.answer(decision, to: request)
    }
}
