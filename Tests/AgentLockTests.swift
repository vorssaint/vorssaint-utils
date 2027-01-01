// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum AgentLockTests {
    static func run(_ suite: TestSuite) {
        let answers = ["Rex", "São Paulo", "Escola 12", "Bubba", "Ana"]
        guard let credentials = AgentLockCredentials(pin: "4826", answers: answers, salt: "fixed") else {
            suite.expect(false, "a four-digit PIN and five answers make Agent Lock credentials")
            return
        }
        let numberRow: [Character: Int] = [
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        ]
        @discardableResult
        func typePIN(_ pin: String, _ entry: inout AgentLockEntry,
                     at time: TimeInterval = 100) -> AgentLockEntry.Outcome {
            var outcome = AgentLockEntry.Outcome.stay
            for digit in pin {
                outcome = entry.press(keyCode: numberRow[digit] ?? kVK_ANSI_A, characters: String(digit),
                                      at: time, credentials: credentials)
            }
            return outcome
        }
        func typeText(_ text: String, _ entry: inout AgentLockEntry, at time: TimeInterval = 100) {
            for character in text {
                _ = entry.press(keyCode: kVK_ANSI_A, characters: String(character), at: time, credentials: credentials)
            }
        }
        @discardableResult
        func press(_ keyCode: Int, _ entry: inout AgentLockEntry,
                   at time: TimeInterval = 100) -> AgentLockEntry.Outcome {
            entry.press(keyCode: keyCode, characters: "", at: time, credentials: credentials)
        }

        // MARK: Credentials

        suite.expect(["123", "12345", "12a4", "١٢٣٤", "４８２６"].allSatisfy {
                    AgentLockCredentials(pin: $0, answers: answers) == nil
                },
               "Agent Lock only accepts a PIN of four ASCII digits")
        suite.expect(AgentLockCredentials(pin: "4826", answers: Array(answers.prefix(4))) == nil
                && AgentLockCredentials(pin: "4826", answers: ["", " !? ", "", " ", ""]) == nil,
               "recovery needs at least one answer with a letter or digit in it")
        let oneAnswer = AgentLockCredentials(pin: "4826", answers: ["", "", "Lisbon", " ", ""])
        suite.expect(oneAnswer?.answeredQuestions == [2]
                && oneAnswer?.matchesAnswer("lisbon", question: 2) == true
                && oneAnswer?.matchesAnswer("lisbon", question: 0) == false
                && credentials.answeredQuestions == [0, 1, 2, 3, 4],
               "one answer is enough to save, and a blank question never matches")
        suite.expect(credentials.matchesPIN("4826") && !credentials.matchesPIN("4827")
                && !credentials.matchesPIN(""),
               "only the saved PIN matches")
        suite.expect(credentials.matchesAnswer(" sao paulo!", question: 1)
                && credentials.matchesAnswer("SÃO-PAULO", question: 1)
                && credentials.matchesAnswer("ｒｅｘ", question: 0),
               "case, accents, width, spaces and punctuation never decide an answer")
        suite.expect(!credentials.matchesAnswer("Rio", question: 1)
                && !credentials.matchesAnswer("Rex", question: 1)
                && !credentials.matchesAnswer("Rex", question: AgentLockCredentials.questionCount)
                && !credentials.matchesAnswer(" ", question: 0),
               "an answer only matches its own question")
        let stored = String(decoding: (try? JSONEncoder().encode(credentials)) ?? Data(), as: UTF8.self)
        suite.expect(credentials.pinDigest.count == 64 && stored.contains(credentials.pinDigest)
                && !stored.contains("\"4826\"") && !stored.lowercased().contains("paulo"),
               "neither the PIN nor an answer is stored as text")
        suite.expect(AgentLockCredentials(pin: "4826", answers: answers)
                    .map { $0.pinDigest != credentials.pinDigest && $0.matchesPIN("4826") } == true,
               "each setup gets its own salt")
        let reset = credentials.replacingPIN("1590")
        suite.expect(reset?.matchesPIN("1590") == true && reset?.matchesPIN("4826") == false
                && reset?.matchesAnswer("rex", question: 0) == true && credentials.replacingPIN("15") == nil,
               "a PIN reset keeps the recovery answers")

        let suiteName = "vorss.tests.agent-lock"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        suite.expect(AgentLockCredentials.load(from: defaults) == nil,
               "Agent Lock has no PIN until one is saved")
        credentials.save(to: defaults)
        suite.expect(AgentLockCredentials.load(from: defaults) == credentials,
               "saved credentials load back unchanged")
        defaults.removePersistentDomain(forName: suiteName)
        suite.expect(SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.agentLockCredentials)
                && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.agentLockCredentials),
               "a settings backup never carries the PIN or the answers")

        // MARK: PIN screen

        var entry = AgentLockEntry()
        suite.expect(typePIN("482", &entry) == .stay && entry.typed == "482",
               "three digits do not unlock")
        suite.expect(typePIN("6", &entry) == .unlock, "the fourth matching digit unlocks")

        entry = AgentLockEntry()
        var keypad = AgentLockEntry.Outcome.stay
        for key in [kVK_ANSI_Keypad4, kVK_ANSI_Keypad8, kVK_ANSI_Keypad2, kVK_ANSI_Keypad6] {
            keypad = press(key, &entry)
        }
        suite.expect(keypad == .unlock, "the keypad enters digits too")

        // An AZERTY number row types these unshifted, and still means 4826.
        entry = AgentLockEntry()
        var azerty = AgentLockEntry.Outcome.stay
        for (key, typed) in [(kVK_ANSI_4, "'"), (kVK_ANSI_8, "!"), (kVK_ANSI_2, "é"), (kVK_ANSI_6, "§")] {
            azerty = entry.press(keyCode: key, characters: typed, at: 100, credentials: credentials)
        }
        suite.expect(azerty == .unlock, "the number row enters digits whatever the layout types")

        entry = AgentLockEntry()
        var escapes = AgentLockEntry.Outcome.stay
        for _ in 0..<5 { escapes = press(kVK_Escape, &entry) }
        typeText("abc", &entry)
        suite.expect(escapes == .stay && entry.typed.isEmpty && entry.step == .pin,
               "Cleaning Mode's five Escapes and letters never unlock or reach the PIN")

        entry = AgentLockEntry()
        typePIN("12", &entry)
        press(kVK_Delete, &entry)
        suite.expect(entry.typed == "1", "Delete removes the last digit")
        press(kVK_Escape, &entry)
        suite.expect(entry.typed.isEmpty, "Escape clears the PIN")

        entry = AgentLockEntry()
        suite.expect(typePIN("0000", &entry) == .stay && entry.notice == .wrongPIN && entry.typed.isEmpty,
               "a wrong PIN is cleared and reported")

        entry = AgentLockEntry()
        for _ in 0..<5 { typePIN("0000", &entry, at: 100) }
        suite.expect(entry.pausedUntil == 130, "five wrong PINs in a row pause the lock for 30 s")
        suite.expect(typePIN("4826", &entry, at: 129) == .stay && entry.typed.isEmpty,
               "every key is ignored during the pause, the right PIN included")
        suite.expect(typePIN("4826", &entry, at: 130) == .unlock, "the right PIN unlocks once the pause ends")

        entry = AgentLockEntry()
        var now: TimeInterval = 1000
        var pauses: [TimeInterval] = []
        for _ in 0..<8 {
            for _ in 0..<5 { typePIN("0000", &entry, at: now) }
            pauses.append(entry.pausedUntil - now)
            now = entry.pausedUntil
        }
        suite.expect(pauses == [30, 60, 120, 240, 480, 960, 1920, 3600],
               "each later pause doubles, up to an hour")

        // MARK: Recovery

        entry = AgentLockEntry()
        entry.forgotPIN()
        suite.expect(entry.step == .answer(question: 0) && !entry.wantsDigits,
               "Forgot PIN asks the first recovery question")
        typeText("Rio", &entry)
        suite.expect(press(kVK_Return, &entry) == .stay && entry.notice == .wrongAnswer
                && entry.step == .answer(question: 0) && entry.typed.isEmpty,
               "a wrong answer is reported and the question stays")
        entry.nextQuestion()
        suite.expect(entry.step == .answer(question: 1) && entry.notice == .none,
               "Another question moves to the next one")
        typeText("são paulo", &entry)
        suite.expect(press(kVK_Return, &entry) == .stay && entry.step == .newPIN,
               "one matching answer leads to choosing a new PIN")
        suite.expect(typePIN("1590", &entry) == .stay && entry.step == .confirmPIN("1590"),
               "the new PIN is asked for twice")
        press(kVK_Escape, &entry)
        suite.expect(entry.step == .newPIN, "Escape starts the new PIN over without losing the recovery")
        typePIN("1590", &entry)
        suite.expect(typePIN("1591", &entry) == .stay && entry.step == .newPIN && entry.notice == .mismatch,
               "two different new PINs start over")
        typePIN("1590", &entry)
        suite.expect(typePIN("1590", &entry) == .unlockWithNewPIN("1590"),
               "the confirmed new PIN unlocks and is handed back to be saved")

        var partial = AgentLockEntry(questions: [2, 4])
        partial.forgotPIN()
        let firstAsked = partial.step
        partial.nextQuestion()
        let secondAsked = partial.step
        partial.nextQuestion()
        suite.expect(firstAsked == .answer(question: 2) && secondAsked == .answer(question: 4)
                && partial.step == .answer(question: 2),
               "only questions with a saved answer are asked")
        var unanswered = AgentLockEntry(questions: [])
        unanswered.forgotPIN()
        suite.expect(unanswered.step == .pin, "with no saved answer there is nothing to ask")

        entry = AgentLockEntry()
        entry.forgotPIN()
        for _ in 0..<AgentLockCredentials.questionCount { entry.nextQuestion() }
        suite.expect(entry.step == .answer(question: 0), "Another question cycles through all five")
        for _ in 0..<10 { press(kVK_Return, &entry) }
        suite.expect(entry.pausedUntil == 0 && entry.notice == .none, "Return on an empty answer is not a guess")
        _ = entry.press(keyCode: kVK_UpArrow, characters: "\u{F700}", at: 100, credentials: credentials)
        _ = entry.press(keyCode: kVK_Tab, characters: "\t", at: 100, credentials: credentials)
        typeText(String(repeating: "x", count: AgentLockEntry.longestAnswer + 6), &entry)
        suite.expect(entry.typed == String(repeating: "x", count: AgentLockEntry.longestAnswer),
               "arrows and control keys never enter an answer, and answers stop at 64 characters")
        press(kVK_Escape, &entry)
        suite.expect(entry.step == .pin && entry.typed.isEmpty, "Escape leaves the questions for the PIN")

        entry = AgentLockEntry()
        for _ in 0..<3 { typePIN("0000", &entry, at: 500) }
        entry.forgotPIN()
        for _ in 0..<2 {
            typeText("nope", &entry, at: 500)
            press(kVK_Return, &entry, at: 500)
        }
        suite.expect(entry.pausedUntil == 530, "wrong answers and wrong PINs count toward the same pause")

        // MARK: Catalog and strings

        let feature = AppFeature.agentLock
        suite.expect(feature.group == .tools && feature.permissions == [.accessibility]
                && !feature.installedByDefault
                && feature.settingsDestination == FeatureSettingsDestination(.quickTools, sectionAnchor: .agentLock),
               "Agent Lock is an opt-in Quick Tool that needs Accessibility")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.agentLock(language)
            LocalizationTests.check(strings, against: AgentLockStrings.enUS,
                                    name: "agentLock/\(language.rawValue)", suite: suite)
            suite.expect(Set(strings.questions).count == AgentLockCredentials.questionCount,
                   "Agent Lock asks five different questions (\(language.rawValue))")
        }
    }
}
