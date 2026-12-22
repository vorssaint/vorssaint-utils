// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The parts of the dictionary row that do not need a dictionary: the word
/// typed after the command, what a definition looks like once it arrives, the
/// address Dictionary.app answers to, and the ranking that keeps the row alive
/// while the word is typed. Dictionary Services itself is injected, so a
/// machine without a given dictionary is not a test result.
enum CommandBarDefinitionTests {
    static func run(_ suite: TestSuite) {
        suite.run("dictionary word") {
            let names = CommandBarDefinition.argumentNames(for: ["Define Word"])
            suite.expect(names == ["Define Word", "Define"],
                         "the row answers to its whole name and to its verb")
            suite.expect(CommandBarDefinition.word(fromQuery: "define serenity", names: names) == "serenity",
                         "the shorter command alone finds the word after it")
            suite.expect(CommandBarDefinition.word(fromQuery: "Define  SERENITY ", names: names) == "SERENITY",
                         "case is kept for the card and Dictionary.app, extra spaces do not matter")
            suite.expect(CommandBarDefinition.word(fromQuery: "define word serenity", names: names) == "serenity",
                         "the full row name also names the word")
            suite.expect(CommandBarDefinition.word(fromQuery: "define word", names: names) == nil,
                         "a bare full command asks for a word instead of looking \"word\" up")
            suite.expect(CommandBarDefinition.word(fromQuery: "define", names: names) == nil
                         && CommandBarDefinition.word(fromQuery: "", names: names) == nil
                         && CommandBarDefinition.word(fromQuery: "definitely serenity", names: names) == nil,
                         "a bare command or a word that merely begins like it opens nothing")
            suite.expect(CommandBarDefinition.word(fromQuery: "define New York", names: names) == "New York",
                         "a multi-word term keeps its own spelling")
            let refused = "define one two three four five six seven"
            suite.expect(CommandBarDefinition.word(fromQuery: refused, names: names) == nil
                         && CommandBarLinks.argumentPrompt(query: refused, names: names,
                                                           alias: nil, title: "Define Word") == nil,
                         "a refused argument is not \"nothing typed\": the row must not replace it")
            suite.expect(CommandBarLinks.argumentPrompt(query: "define", names: names,
                                                        alias: nil, title: "Define Word")
                         == "Define Word "
                         && CommandBarLinks.argumentPrompt(query: "define word", names: names,
                                                           alias: nil, title: "Define Word")
                         == "Define Word ",
                         "a bare command or its full name leaves the field ready for the word")

            // The name the person gave this row is a third way to name it, and
            // has to carry the word exactly like the built-in names do.
            let aliased = CommandBarDefinition.argumentNames(for: ["Define Word"], alias: "dw")
            suite.expect(aliased == ["Define Word", "Define", "dw"],
                         "the row also answers to its alias")
            suite.expect(CommandBarDefinition.word(fromQuery: "dw serenity", names: aliased) == "serenity",
                         "the alias finds the word after it")
            suite.expect(CommandBarDefinition.word(fromQuery: "DW   serenity", names: aliased) == "serenity",
                         "the alias is matched without case and extra spaces do not matter")
            suite.expect(CommandBarDefinition.word(fromQuery: "dw", names: aliased) == nil
                         && CommandBarLinks.argumentPrompt(query: "dw", names: aliased,
                                                           alias: "dw", title: "Define Word") == "dw ",
                         "the bare alias asks for the word under the name that was typed")
            suite.expect(CommandBarLinks.argumentPrompt(query: "dw   ", names: aliased,
                                                        alias: "dw", title: "Define Word") == "dw ",
                         "wrapping spaces around the bare alias do not change the prompt")
            suite.expect(CommandBarDefinition.word(fromQuery: "dword serenity", names: aliased) == nil,
                         "a longer word starting with the alias is not the alias")
            let renamed = CommandBarDefinition.argumentNames(for: ["Define Word"], alias: "dx")
            suite.expect(CommandBarDefinition.word(fromQuery: "dw serenity", names: renamed) == nil
                         && CommandBarDefinition.word(fromQuery: "dx serenity", names: renamed) == "serenity",
                         "the alias is read when the row runs, so a renamed one replaces the old name")
            let unnamed = CommandBarDefinition.argumentNames(for: ["Define Word"], alias: "  ")
            suite.expect(unnamed == ["Define Word", "Define"]
                         && CommandBarDefinition.word(fromQuery: "define serenity", names: unnamed)
                         == "serenity",
                         "an empty alias leaves the row exactly as it was")
        }

        suite.run("dictionary text") {
            suite.expect(CommandBarDefinition.normalizedWord("  Serenity  ") == "Serenity"
                         && CommandBarDefinition.normalizedWord("New\tYork") == "New York",
                         "a word keeps its case and loses only wrapping and doubled space")
            suite.expect(CommandBarDefinition.normalizedWord("") == nil
                         && CommandBarDefinition.normalizedWord(" \n\t ") == nil,
                         "no word means nothing to look up")
            suite.expect(CommandBarDefinition.normalizedWord(String(repeating: "a", count: 64)) != nil
                         && CommandBarDefinition.normalizedWord(String(repeating: "a", count: 65)) == nil,
                         "a word is at most a word, not a paragraph")
            suite.expect(CommandBarDefinition.normalizedWord("one two three four five six") != nil
                         && CommandBarDefinition.normalizedWord("one two three four five six seven") == nil,
                         "at most six words can be asked about")
            suite.expect(CommandBarDefinition.cleanedDefinition("\n  First line\nsecond line  \n")
                         == "First line\nsecond line",
                         "a multi-line definition keeps every line and loses only the wrapping space")
            suite.expect(CommandBarDefinition.cleanedDefinition(nil) == nil
                         && CommandBarDefinition.cleanedDefinition("") == nil
                         && CommandBarDefinition.cleanedDefinition(" \n ") == nil,
                         "an empty answer is no definition, not an empty card")
            let huge = String(repeating: "x", count: 20_001)
            let kept = CommandBarDefinition.cleanedDefinition(huge)
            suite.expect(kept?.hasSuffix("…") == true && kept?.count == 20_001,
                         "a definition is bounded before it reaches the card or the clipboard")
            suite.expect(CommandBarDefinition.lookup(" Serenity ", using: { word in
                word == "Serenity" ? "the state of being calm" : nil
            }) == CommandBarDefinition.Lookup(word: "Serenity", text: "the state of being calm"),
                         "a look-up pairs the word with the answer the provider gave")
            suite.expect(CommandBarDefinition.lookup("  ", using: { _ in "unreachable" }) == nil,
                         "an empty look-up is refused before any provider is asked")
            suite.expect(CommandBarDefinition.lookup("Serenity", using: { _ in "  \n " })?.text == nil,
                         "a provider's empty answer is no definition, not an empty card")
        }

        suite.run("dictionary address") {
            suite.expect(CommandBarDefinition.dictionaryURL(for: "Serenity")?.absoluteString
                         == "dict://Serenity",
                         "Dictionary.app is asked for the word by its own address, case kept")
            suite.expect(CommandBarDefinition.dictionaryURL(for: "New York")?.absoluteString
                         == "dict://New%20York",
                         "a multi-word term stays one address")
            suite.expect(CommandBarDefinition.dictionaryURL(for: "Привет")?.absoluteString
                         == "dict://%D0%9F%D1%80%D0%B8%D0%B2%D0%B5%D1%82",
                         "a word in another script is escaped, not dropped")
            suite.expect(CommandBarDefinition.dictionaryURL(for: "a&b")?.absoluteString
                         == "dict://a%26b",
                         "characters that mean something in an address stay part of the word")
            suite.expect(CommandBarDefinition.dictionaryURL(for: "  ") == nil,
                         "no word, nothing to open")
        }

        suite.run("dictionary ranking") {
            // The ranking asks the row against what follows its verb, so the
            // row stays while the word is typed. Scoring the whole title
            // instead drops it on the first letter of the argument.
            let names = CommandBarDefinition.argumentNames(for: ["Define Word"])
            let matchTitle = names.dropFirst().first ?? names[0]
            func keepsRow(_ query: String) -> Bool {
                let candidate = CommandBarCandidate(
                    index: 0,
                    normalizedTitle: CommandBarSearch.normalized(
                        CommandBarLinks.rankingTitle(name: matchTitle, query: query)),
                    normalizedKeywords: CommandBarSearch.normalized(
                        "define dictionary word meaning definition look up"),
                    priority: 0)
                return CommandBarSearch.rankedIndexes(candidates: [candidate], matching: query) == [0]
            }
            suite.expect(keepsRow("define serenity") && keepsRow("define s"),
                         "the dictionary row survives the whole word and its first letter")
            suite.expect(!keepsRow("serenity"),
                         "the argument alone does not conjure the command")

            // On a non-English bar the row also answers to its English name;
            // the ranking has to follow that name, or the row would drop on
            // the first letter of an English word.
            func keepsEnglishRow(_ query: String) -> Bool {
                let name = CommandBarLinks.argumentName(name: "Определить",
                                                        englishTitle: "Define Word",
                                                        alias: nil,
                                                        query: query)
                let candidate = CommandBarCandidate(
                    index: 0,
                    normalizedTitle: CommandBarSearch.normalized(
                        CommandBarLinks.rankingTitle(name: name, query: query)),
                    normalizedKeywords: CommandBarSearch.normalized(
                        "define dictionary word meaning definition look up"),
                    priority: 0)
                return CommandBarSearch.rankedIndexes(candidates: [candidate], matching: query) == [0]
            }
            suite.expect(keepsEnglishRow("define serenity") && keepsEnglishRow("define s"),
                         "a localized row keeps matching an English command as its word is typed")

            // The alias the person gave the row is a name like any other for
            // the ranking, including a different case than the stored one.
            func keepsAliasRow(_ query: String) -> Bool {
                let name = CommandBarLinks.argumentName(name: "Define",
                                                        englishTitle: nil,
                                                        alias: "dw",
                                                        query: query)
                let candidate = CommandBarCandidate(
                    index: 0,
                    normalizedTitle: CommandBarSearch.normalized(
                        CommandBarLinks.rankingTitle(name: name, query: query)),
                    normalizedKeywords: CommandBarSearch.normalized(
                        "define dictionary word meaning definition look up dw"),
                    priority: 0)
                return CommandBarSearch.rankedIndexes(candidates: [candidate], matching: query) == [0]
            }
            suite.expect(keepsAliasRow("dw serenity") && keepsAliasRow("DW s"),
                         "the row survives the word typed after its alias, in any case")

            let service = (try? String(
                contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarService.swift",
                encoding: .utf8)) ?? ""
            let ranking = (service.components(separatedBy: "private func rankingTitle(").last ?? "")
                .components(separatedBy: "\n    private ").first ?? ""
            suite.expect(ranking.contains("entry.matchTitle ?? entry.title"),
                         "the service ranks an argument row against the name the argument follows")
            suite.expect(ranking.contains("CommandBarLinks.argumentName("),
                         "the service asks for the argument name in either language")
            suite.expect(ranking.contains("alias(forStableKey:"),
                         "the ranking reads the alias when it runs, not from the catalog build")
            let catalog = (try? String(
                contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift",
                encoding: .utf8)) ?? ""
            let row = (catalog.components(separatedBy: "id: \"action.defineWord\"").last ?? "")
                .components(separatedBy: "run: { _ in").first ?? ""
            suite.expect(row.contains("matchTitle:"),
                         "the dictionary row carries the verb it takes its argument after")
            let run = (catalog.components(separatedBy: "id: \"action.defineWord\"").last ?? "")
                .components(separatedBy: "if AppFeature.killProcess").first ?? ""
            suite.expect(run.contains("alias(forStableKey: \"action.defineWord\")"),
                         "the dictionary row reads its current alias at the moment it runs")
        }
    }
}
