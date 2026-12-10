// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

struct ClaudeDesktopQuestionPage: Equatable {
    let number: Int
    let total: Int
    var hasNextPage: Bool { number < total }
}

struct ClaudeDesktopChoiceForm: Equatable {
    var id = UUID()
    let question: String
    let options: [String]
    let multiSelect: Bool
    var selected: [String] = []
    var page: ClaudeDesktopQuestionPage?
    var canSkip = false
    var allowsCustomAnswer = false
    var customText = ""

    func canReconcile(_ displayed: Self, with response: ClaudeDesktopFormResponse) -> Bool {
        guard id == displayed.id, question == displayed.question, options == displayed.options,
              page == displayed.page, multiSelect == displayed.multiSelect else { return false }
        let desired: Set<String>
        let text: String
        switch response {
        case .choices(let labels): desired = Set(labels); text = ""
        case .custom(let labels, let other): desired = Set(labels); text = other
        case .skip: return selected == displayed.selected && customText == displayed.customText
        }
        // A late renderer update may already have applied some or all of the
        // desired draft. Preserve independent edits made directly in Claude.
        let native = Set(selected)
        let changes = native.symmetricDifference(Set(displayed.selected))
        return changes.isDisjoint(with: native.symmetricDifference(desired))
            && (customText == displayed.customText || customText == text)
    }

    func accepts(_ response: ClaudeDesktopFormResponse) -> Bool {
        let labels: [String]
        switch response {
        case .skip: return canSkip
        case .choices(let choices):
            guard !choices.isEmpty, multiSelect || choices.count == 1 else { return false }
            labels = choices
        case .custom(let choices, let text):
            guard allowsCustomAnswer, multiSelect || choices.isEmpty,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.utf8.count <= AgentInteractionProtocol.maximumAnswerBytes, !text.utf8.contains(0) else { return false }
            labels = choices
        }
        return Set(labels).count == labels.count && Set(labels).isSubset(of: Set(options))
    }
}

enum ClaudeDesktopFormResponse: Equatable {
    case choices([String])
    case custom(choices: [String], text: String)
    case skip
}

enum ClaudeDesktopAnswerResult: Equatable {
    case accepted, awaitingNextPage, retryable, unavailable, unconfirmed
}

/// The native choice list belongs to one question, alongside separate navigation
/// and footer controls. Keep the native identities as well as their visible labels.
struct ClaudeDesktopFormControls {
    private typealias AX = ClaudeDesktopSessions

    struct Choice {
        let element: AXUIElement
        let label: String
        let selected: Bool
    }

    let group: AXUIElement
    let list: AXUIElement
    let context: String
    let heading: String?
    let page: ClaudeDesktopQuestionPage?
    var question: String { heading ?? context }
    let multiSelect: Bool
    let choices: [Choice]
    let footer: Footer

    func descriptor(id: UUID) -> ClaudeDesktopChoiceForm {
        .init(id: id, question: question, options: choices.map(\.label), multiSelect: multiSelect,
              selected: choices.filter(\.selected).map(\.label), page: page, canSkip: footer.skip != nil,
              allowsCustomAnswer: footer.customField != nil, customText: footer.text ?? "")
    }

    func samePage(as other: Self) -> Bool {
        CFEqual(group, other.group) && sameContents(as: other)
    }

    func sameContents(as other: Self) -> Bool {
        question == other.question && page == other.page && multiSelect == other.multiSelect
            && choices.map(\.label) == other.choices.map(\.label)
    }

    func hasAdvanced(to next: Self) -> Bool {
        if let page {
            return next.page?.total == page.total && next.page?.number == page.number + 1
        }
        if let heading, let nextHeading = next.heading { return heading != nextHeading }
        return false
    }

    /// Prefer the visible question to the group's accessible name, which can
    /// also describe progress, choice counts or the current selection.
    static func heading(in items: [AXUIElement], context: String) -> String? {
        guard let first = items.first else { return nil }
        var stack = [(first, 0)]
        for _ in 0..<12 {
            guard let (element, depth) = stack.popLast() else { break }
            let role = AX.attribute(element, "AXRole") as? String ?? ""
            if role == "AXStaticText" || role == "AXHeading" {
                let label = AX.name(element)
                if !label.isEmpty && (context.hasPrefix(label) || label.contains("?") || label.contains("？")) {
                    return label
                }
            }
            if depth < 2 && (role == "AXGroup" || role == "AXHeading") {
                stack += AX.children(element).reversed().map { ($0, depth + 1) }
            }
        }
        return nil
    }

    static func pageIndicator(in titles: [String]) -> ClaudeDesktopQuestionPage? {
        func parse(_ text: Substring) -> ClaudeDesktopQuestionPage? {
            let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard numbers.count == 2, numbers[0] >= 1, numbers[0] <= numbers[1] else { return nil }
            return .init(number: numbers[0], total: numbers[1])
        }
        for text in titles.dropFirst() {
            if text.range(of: #"^\s*[0-9]{1,3}\s*(?:of|sur|/)\s*[0-9]{1,3}\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                return parse(text[...])
            }
        }
        if let context = titles.first,
           let range = context.range(of: #"\bquestion\s+[0-9]{1,3}\s*(?:of|sur|/)\s*[0-9]{1,3}\b"#, options: [.regularExpression, .caseInsensitive]) {
            return parse(context[range])
        }
        return nil
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Claude toggle button announces its pressed state in AXValue. A plain
    /// button, link or an unreadable selection is never an answer target.
    private static func choice(_ element: AXUIElement) -> Choice? {
        let role = AX.attribute(element, "AXRole") as? String
        guard role == "AXButton" || role == "AXCheckBox" || role == "AXRadioButton",
              AX.attribute(element, "AXEnabled") as? Bool == true else { return nil }
        let raw = AX.attribute(element, "AXValue")
        let selected: Bool
        if let value = raw as? NSNumber, value == 0 || value == 1 { selected = value.boolValue }
        else if let value = raw as? String, ["0", "1", "true", "false"].contains(value) {
            selected = value == "1" || value == "true"
        } else { return nil }
        let label = AX.name(element)
        guard !label.isEmpty else { return nil }
        return Choice(element: element, label: label, selected: selected)
    }

    /// Electron wraps its AXContentList in an AXApplicationGroup. Ignore the
    /// navigation and footer on either side and descend inside the list only.
    private static func choiceLists(in items: [AXUIElement]) -> [AXUIElement] {
        var stack = items.map { ($0, 0) }
        var lists: [AXUIElement] = []
        for _ in 0..<64 {
            guard let (element, depth) = stack.popLast() else { return lists }
            let role = AX.attribute(element, "AXRole") as? String ?? ""
            if ["AXList", "AXListBox", "AXRadioGroup"].contains(role) {
                lists.append(element)
            } else if role == "AXGroup" && depth < 3 {
                stack += AX.children(element).map { ($0, depth + 1) }
            }
        }
        return []
    }

    private static func listChoices(_ list: AXUIElement) -> [Choice]? {
        var stack = AX.children(list).reversed().map { ($0, 0) }
        var choices: [Choice] = []
        for _ in 0..<80 {
            guard let (element, depth) = stack.popLast() else {
                guard (2...20).contains(choices.count), Set(choices.map(\.label)).count == choices.count else { return nil }
                return choices
            }
            if let item = choice(element) { choices.append(item); continue }
            let role = AX.attribute(element, "AXRole") as? String ?? ""
            if depth < 3 && ["AXGroup", "AXListItem", "AXRow", "AXCell"].contains(role) {
                stack += AX.children(element).reversed().map { ($0, depth + 1) }
            } else if role != "AXStaticText" { return nil }
        }
        return nil
    }

    /// A recognized response mode is important for toggle buttons. Ordering and
    /// ranking widgets may also contain toggles but do not offer this contract.
    static func selectionMode(context: String, radio: Bool, checkboxes: Bool) -> Bool? {
        let text = normalized(context)
        if ["rank ", "ranking", "classez", "classement", "par ordre"].contains(where: text.contains) { return nil }
        if ["one or more", "all that apply", "multiple options", "multiple answers",
                          "plusieurs", "toutes les options"].contains(where: text.contains) { return true }
        if ["choose one", "select one", "choose a single", "select a single", "choose 1",
                     "choisissez l'une", "selectionnez l'une", "choisissez une", "selectionnez une",
                     "une seule"].contains(where: text.contains) { return false }
        if checkboxes { return true }
        if radio { return false }
        return nil
    }

    static func isQuestion(_ titles: [String]) -> Bool {
        titles.contains { title in
            title.contains("?") || title.contains("？") || selectionMode(context: title, radio: false, checkboxes: false) != nil
        }
    }

    static func read(_ group: AXUIElement, items: [AXUIElement], roles: [String], titles: [String]) -> Self? {
        guard isQuestion(titles) else { return nil }
        let context = titles.first ?? ""
        let isRadio = AX.attribute(group, "AXRole") as? String == "AXRadioGroup"
        let lists = choiceLists(in: items)
        let list: AXUIElement
        if lists.count == 1 { list = lists[0] }
        else if lists.isEmpty && isRadio { list = group }
        else { return nil }
        guard let choices = listChoices(list) else { return nil }
        let choiceRoles = choices.map { AX.attribute($0.element, "AXRole") as? String }
        guard let multiple = selectionMode(context: context,
            radio: isRadio || choiceRoles.allSatisfy { $0 == "AXRadioButton" },
            checkboxes: choiceRoles.allSatisfy { $0 == "AXCheckBox" }),
              multiple || choices.filter(\.selected).count <= 1 else { return nil }
        let heading = heading(in: items, context: context) ?? titles.dropFirst().first(where: { isQuestion([$0]) })
        guard !(heading ?? context).isEmpty else { return nil }
        let page = pageIndicator(in: titles)
        return Self(group: group, list: list, context: context, heading: heading,
                    page: page, multiSelect: multiple, choices: choices,
                    footer: footer(in: group, list: list, choices: choices, page: page))
    }

    func refreshed() -> Self? {
        let items = AX.children(group)
        let roles = items.map { AX.attribute($0, "AXRole") as? String ?? "" }
        let titles = [AX.name(group)] + zip(items, roles).compactMap { element, role in
            ["AXHeading", "AXStaticText"].contains(role) ? AX.name(element) : nil
        }
        return Self.read(group, items: items, roles: roles, titles: titles)
    }

    /// Prefer the explicit answer footer. Claude's single-choice pages may
    /// expose only a navigation arrow. The caller verifies selection first.
    struct Footer {
        var submit: AXUIElement?
        var nextArrow: AXUIElement?
        var skip: AXUIElement?
        var customField: AXUIElement?
        var text: String?
    }

    private static func footer(in group: AXUIElement, list: AXUIElement, choices: [Choice], page: ClaudeDesktopQuestionPage?) -> Footer {
        let labels = ["submit", "submit answer", "submit answers", "send", "send answer", "send answers",
                      "confirm", "done", "envoyer", "envoyer la reponse", "envoyer les reponses",
                      "valider", "confirmer", "terminer"]
        let forward = ["continue", "next", "continuer", "suivant"]
        var stack = AX.children(group).map { ($0, 0) }
        var footers: [AXUIElement] = []
        var arrows: [AXUIElement] = []
        var skips: [AXUIElement] = []
        var fields: [AXUIElement] = []
        for _ in 0..<80 {
            guard let (item, depth) = stack.popLast() else {
                let field = fields.count == 1 ? fields[0] : nil
                return .init(submit: footers.count == 1 ? footers[0] : nil,
                             nextArrow: footers.isEmpty && arrows.count == 1 ? arrows[0] : nil,
                             skip: skips.count == 1 ? skips[0] : nil, customField: field,
                             text: field.flatMap { AX.attribute($0, "AXValue") as? String })
            }
            if CFEqual(item, list) || choices.contains(where: { CFEqual(item, $0.element) }) { continue }
            let role = AX.attribute(item, "AXRole") as? String
            if role == "AXButton", AX.attribute(item, "AXEnabled") as? Bool == true {
                let label = Self.normalized(AX.name(item))
                if (page?.hasNextPage != true && labels.contains(label)) || (page?.hasNextPage != false && forward.contains(label)) {
                    footers.append(item)
                } else if page?.hasNextPage == true && ["next question", "question suivante"].contains(label) {
                    arrows.append(item)
                } else if ["skip", "skip question", "skip this question", "passer", "passer cette question"].contains(label) {
                    skips.append(item)
                }
            } else if ["AXTextField", "AXTextArea"].contains(role ?? ""),
                      AX.attribute(item, "AXSubrole") as? String != "AXSecureTextField",
                      AX.attribute(item, "AXEnabled") as? Bool == true {
                let names = ["AXTitle", "AXDescription", "AXPlaceholderValue"].compactMap { AX.attribute(item, $0) as? String }
                let other = ["autre chose", "autre", "other", "something else", "other answer"]
                var settable = DarwinBoolean(false)
                if names.contains(where: { other.contains(normalized($0)) }),
                   AXUIElementIsAttributeSettable(item, kAXValueAttribute as CFString, &settable) == .success,
                   settable.boolValue, AX.attribute(item, "AXValue") is String {
                    fields.append(item)
                }
            } else if depth < 3 && role == "AXGroup" {
                stack += AX.children(item).map { ($0, depth + 1) }
            }
        }
        return Footer()
    }
}
