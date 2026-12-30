// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum CommandBarFeatureTests {
    enum CatalogBuildHost {
        final class L10n {
            static let shared = L10n()
            var language = AppLanguage.zhHans
            var s: Strings { Strings.localized(language) }
        }
        enum CommandBarLinks {
            static func decode(_ data: Data?) -> [Int] { [] }
        }
        static var builtLanguages: [AppLanguage] = []
        static func builtInEntries(_ s: Strings, language: AppLanguage,
                                   bar: CommandBarFeatureStrings,
                                   automationDenied: Bool) -> [CommandBarEntry] {
            builtLanguages.append(language)
            return [CommandBarEntry(id: "action.ejectDisks",
                                    title: FeatureStrings.quickToggles(language).ejectTitle,
                                    subtitle: bar.sourceActions, icon: .symbol("eject"), run: { _ in })]
        }
        static func includingEnglishNames(_ rows: [CommandBarEntry],
                                          english: [CommandBarEntry]) -> [CommandBarEntry] {
            CommandBarCatalogSearch.includingEnglishNames(rows, english: english)
        }
        static func snippetEntries(_ bar: CommandBarFeatureStrings) -> [CommandBarEntry] { [] }
        static func linkEntries(_ links: [Int], bar: CommandBarFeatureStrings) -> [CommandBarEntry] { [] }
    }

    /// Runs the production answer row and its copy action against a test pasteboard and HUD.
    enum CopyAnswerHost {
        final class Completion {
            enum Mode { case search, actions }
            var mode = Mode.search
            var selectedEntry: CommandBarEntry?
            var panel: NSPanel?
            var query = ""
            var queryBeforeCompletion: String?
            var completedQuery: String?
        }

        final class Pasteboard {
            enum Kind { case string }
            static let general = Pasteboard()
            var accepts = true
            var string: String?
            func clearContents() { string = nil }
            func declareVorssaintSource() {}
            func setString(_ value: String, forType: Kind) -> Bool {
                if accepts { string = value }
                return accepts
            }
        }
        typealias NSPasteboard = Pasteboard
        final class Access {
            static let shared = Access()
            func async<T>(_ work: @escaping () -> T, then completion: @escaping (T) -> Void) { completion(work()) }
        }
        typealias GeneralPasteboardAccess = Access
        enum HUD {
            static var shown: [(icon: String, message: String)] = []
            static func show(icon: String, message: String) { shown.append((icon, message)) }
        }
        typealias QuickToolHUD = HUD
    }

    /// Runs the production `runScript` and script runner against a bar that
    /// keeps only what a script row touches: the field, the mode, the open
    /// category, the saved links, and the part of its refresh that runs
    /// whichever script the field names. Closing it ends the runner's
    /// session, as the bar's own hide does.
    enum ScriptRunHost {
        final class Defaults {
            static let standard = Defaults()
            var links: [CommandBarLink] = []
            func data(forKey key: String) -> Data? {
                key == DefaultsKey.commandBarLinks ? CommandBarLinks.encode(links) : nil
            }
        }
        typealias UserDefaults = Defaults
        enum Mode { case search, actions, naming, argument }
        final class Bar {
            static let shared = Bar()
            let scriptRunner = CommandBarScriptRunner()
            var queryWhenRun = ""
            var query = "" { didSet { if query != oldValue { refresh() } } }
            var mode = Mode.search
            var activeCategory: CommandBarSource?
            var prefilled: [String] = []
            var hidden = 0
            init() { scriptRunner.onResult = { [weak self] in self?.refresh() } }
            func prefill(_ text: String) {
                prefilled.append(text)
                query = text
            }
            func hide() {
                hidden += 1
                scriptRunner.reset()
            }
            /// As the bar's refresh does: a script the field names outside a
            /// category shows its cached answer, or runs once typing pauses.
            func refresh() {
                let text = query.trimmingCharacters(in: .whitespaces)
                guard mode == .search, activeCategory == nil, !text.isEmpty,
                      let match = CommandBarLinks.matchingScriptLink(in: Defaults.standard.links, query: text)
                else {
                    scriptRunner.cancelPending()
                    return
                }
                if scriptRunner.cachedResult(linkID: match.link.id, argument: match.argument) != nil {
                    scriptRunner.cancelPending()
                } else {
                    scriptRunner.schedule(link: match.link, argument: match.argument)
                }
            }
        }
        typealias CommandBarService = Bar
        static var copied: [String] = []
        static func copyAnswer(_ text: String) { copied.append(text) }
    }

    /// Runs the production `applyBrightness` with two screens, one of which
    /// the brightness service cannot drive, and records where it lands.
    enum BrightnessHost {
        struct Display { let id: CGDirectDisplayID }
        final class Service {
            static let shared = Service()
            var displays = [Display(id: 1), Display(id: 2)]
            var set: [CGDirectDisplayID] = []
            var onRefresh: (() -> Void)?
            func setBrightness(_ value: Double, for id: CGDirectDisplayID, showOSD: Bool) { set.append(id) }
            func refresh() { onRefresh?() }
        }
        typealias BrightnessService = Service
        final class Screen {
            static let screens = [Screen(id: 2, x: 0), Screen(id: 3, x: 100)]
            let frame: NSRect
            let deviceDescription: [NSDeviceDescriptionKey: Any]
            init(id: UInt32, x: CGFloat) {
                frame = NSRect(x: x, y: 0, width: 100, height: 100)
                deviceDescription = [NSDeviceDescriptionKey("NSScreenNumber"): NSNumber(value: id)]
            }
        }
        typealias NSScreen = Screen
        enum Event { static var mouseLocation = NSPoint.zero }
        typealias NSEvent = Event
        enum Sound {
            static var beeps = 0
            static func beep() { beeps += 1 }
        }
        typealias NSSound = Sound
        final class Queue {
            static let main = Queue()
            func asyncAfter(deadline: DispatchTime, execute work: @escaping () -> Void) { work() }
        }
        typealias DispatchQueue = Queue
    }

    private static func checkPowerActions(_ suite: TestSuite) {
        typealias PowerAction = CommandBarExtras.PowerAction
        suite.expect(PowerAction.restart.appleScript == #"tell application "System Events" to restart with state saving preference"#,
                     "restart honors the macOS preference for reopening windows")
        suite.expect(PowerAction.shutDown.appleScript == #"tell application "System Events" to shut down with state saving preference"#,
                     "shut down honors the macOS preference for reopening windows")
        suite.expect(PowerAction.logOut.appleScript == #"tell application "System Events" to log out"#,
                     "log out takes no state saving option")
        suite.expect(PowerAction.sleep.appleScript == nil, "sleep does not use AppleScript")
    }

    private static func checkConfirmationKeys(_ suite: TestSuite) {
        // The uninstaller fixture already extracts CommandBarService.Mode.
        typealias Mode = UninstallerFlowTests.Mode
        let ids = ["action.power.restart", "action.power.shutDown", "action.power.logOut",
                   "action.clipboardClearRecent", "action.emptyTrash", "quit.example", "kill.42"]
        let prompts = ids.map { Mode.confirm(entryID: $0) }
            + [.uninstallReview(entryID: "app"), .uninstallHomebrewConfirm(entryID: "app")]
        for mode in prompts {
            for key in [kVK_Return, kVK_ANSI_KeypadEnter] {
                suite.expect(mode.consumesRepeatedReturn(key, isRepeat: true)
                             && !mode.consumesRepeatedReturn(key, isRepeat: false),
                             "\(mode) requires a fresh press of key \(key)")
            }
            for key in [kVK_Escape, kVK_UpArrow, kVK_DownArrow, kVK_Tab, kVK_ANSI_A] {
                suite.expect(!mode.consumesRepeatedReturn(key, isRepeat: true),
                             "\(mode) leaves key \(key) to its normal handler")
            }
        }
        for mode in [Mode.search, .argument(entryID: "volume"), .actions(entryID: "app"),
                     .naming(entryID: "app"), .capturingShortcut(entryID: "app")] {
            suite.expect(!mode.consumesRepeatedReturn(kVK_Return, isRepeat: true)
                         && !mode.consumesRepeatedReturn(kVK_ANSI_KeypadEnter, isRepeat: true),
                         "the confirmation guard does not intercept Return in \(mode)")
        }
    }

    static func run(_ suite: TestSuite) {
        checkPowerActions(suite)
        checkConfirmationKeys(suite)
        CommandBarMicMuteTests.run(suite)
        CommandBarInputSourceContract.run(suite)
        CommandBarTerminationContract.run(suite)
        CommandBarAppSortContract.run(suite)
        CommandBarKillProcessOrderContract.run(suite)
        CommandBarAppScanContract.run(suite)
        CommandBarDropletContract.run(suite)
        let isCodeLine: (String) -> Bool = {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }
        let commandBarCatalogLines = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
        func pageVisible(_ page: SettingsPage, available: Set<AppFeature>) -> Bool {
            FeatureVisibilitySupport.isPageVisible(page) { available.contains($0) }
        }
        // The catalog adds English names to the same localized rows. Use
        // production strings and merging, so a translated title cannot hide
        // an action or turn its English name into another runnable entry.
        for language in AppLanguage.allCases {
            let strings = Strings.localized(language)
            let hub = FeatureStrings.hub(language)
            for (feature, expected) in [
                (AppFeature.mouseButtonShortcuts, FeatureStrings.mouseButtons(language).pageTitle),
                (.textSnippets, FeatureStrings.snippets(language).pageTitle),
                (.windowLayout, FeatureStrings.windowLayout(language).title),
                (.notch, FeatureStrings.notch(language).title),
            ] {
                suite.expect(feature.hubTitle(strings, hub: hub, language: language) == expected,
                             "feature names honor explicit \(language) rather than the global interface language")
            }
        }
        for language in AppLanguage.allCases {
            CatalogBuildHost.L10n.shared.language = language
            CatalogBuildHost.builtLanguages = []
            let rows = CatalogBuildHost.build(automationDenied: false)
            suite.expect(CatalogBuildHost.builtLanguages == (language == .enUS ? [.enUS] : [language, .enUS]),
                         "the catalog indexes English alongside \(language) without rebuilding English twice")
            suite.expect(rows.count == 1 && rows[0].title == FeatureStrings.quickToggles(language).ejectTitle
                         && CommandBarSearch.matches(title: rows[0].title, keywords: rows[0].keywords, query: "eject"),
                         "the production catalog builder retains one localized English-searchable command")
        }
        let englishBar = FeatureStrings.commandBar(.enUS)
        let englishToggles = FeatureStrings.quickToggles(.enUS)
        var ranLocalized = 0
        func searchRow(_ id: String, _ title: String, keywords: String = "") -> CommandBarEntry {
            CommandBarEntry(id: id, stableKey: "stable." + id, title: title,
                            subtitle: "localized area", keywords: keywords,
                            icon: .symbol("bolt"), isActive: true, numericRange: 0...100,
                            confirmationPrompt: "confirm", run: { _ in ranLocalized += 1 })
        }
        for language in AppLanguage.allCases {
            let bar = FeatureStrings.commandBar(language)
            let toggles = FeatureStrings.quickToggles(language)
            let english = [
                searchRow("action.ejectDisks", englishToggles.ejectTitle),
                searchRow("action.brightness", englishBar.brightnessTitle,
                          keywords: englishBar.brightnessKeywords),
                searchRow("action.hiddenFiles", englishToggles.hiddenFilesHide),
            ]
            let localized = [
                searchRow("action.ejectDisks", toggles.ejectTitle),
                searchRow("action.brightness", bar.brightnessTitle, keywords: bar.brightnessKeywords),
                searchRow("action.hiddenFiles", toggles.hiddenFilesHide),
            ]
            let merged = CommandBarCatalogSearch.includingEnglishNames(localized, english: Array(english.reversed()))
            suite.expect(merged.map(\.id) == localized.map(\.id)
                         && Set(merged.map(\.id)).count == merged.count,
                         "English metadata preserves row identity, order and count in \(language)")
            for (row, original) in zip(merged, localized) {
                suite.expect(row.title == original.title && row.subtitle == original.subtitle
                             && row.stableKey == original.stableKey && row.isActive == original.isActive
                             && row.numericRange == original.numericRange
                             && row.confirmationPrompt == original.confirmationPrompt,
                             "English search preserves localized presentation and execution metadata")
                suite.expect(CommandBarSearch.matches(title: row.title, keywords: row.keywords,
                                                      query: original.title),
                             "localized title still finds \(row.id) in \(language)")
            }
            let eject = merged[0]
            for query in ["eject", englishToggles.ejectTitle, "ejct"] {
                suite.expect(CommandBarSearch.matches(title: eject.title, keywords: eject.keywords, query: query),
                             "English name and fuzzy query \(query) find the same eject row in \(language)")
            }
            for query in [bar.brightnessKeywords, englishBar.brightnessKeywords] {
                suite.expect(CommandBarSearch.matches(title: merged[1].title, keywords: merged[1].keywords,
                                                      query: query),
                             "localized and English keywords remain searchable in \(language)")
            }
            suite.expect(merged[2].keywords.contains(englishToggles.hiddenFilesHide)
                         && !merged[2].keywords.contains(englishToggles.hiddenFilesShow),
                         "English metadata names only the current dynamic action")
            let exact = CommandBarCandidate(index: 0, title: eject.title, keywords: eject.keywords)
            let fuzzy = CommandBarCandidate(index: 1, title: "Ejection helper")
            suite.expect(CommandBarSearch.rankedIndexes(candidates: [fuzzy, exact],
                                                        matching: englishToggles.ejectTitle).first == 0,
                         "the exact English command outranks a fuzzy alternative")
            let alias = CommandBarCandidate(index: 2, title: "Other", keywords: "mydisk", priority: 2_400)
            suite.expect(CommandBarSearch.rankedIndexes(candidates: [exact, alias], matching: "mydisk") == [2],
                         "personal aliases still use the existing ranking path")
            let before = ranLocalized
            merged[0].run(nil)
            suite.expect(ranLocalized == before + 1, "English metadata retains the localized action closure")
        }
        for language in [AppLanguage.zhHans, .ja] {
            let bar = FeatureStrings.commandBar(language)
            let quitFormats = [bar.quitFormat, englishBar.quitFormat]
            for query in ["quit safari", String(format: bar.quitFormat, "Safari")] {
                suite.expect(CommandBarSearch.matchesVerb(query, in: quitFormats),
                             "localized and English quit queries pass the pool gate in \(language)")
            }
            suite.expect(!CommandBarSearch.matchesVerb("Safari", in: quitFormats)
                         && !CommandBarSearch.matchesVerb("SafariQuitHelper", in: quitFormats),
                         "an ordinary app search never gains quit commands")
            let pairs = [
                ("answer.battery", bar.answerBatteryLabel, englishBar.answerBatteryLabel, "battery"),
                ("answer.storage", bar.answerStorageLabel, englishBar.answerStorageLabel, "storage"),
                ("answer.date", bar.answerDateLabel, englishBar.answerDateLabel, "today"),
                ("answer.time", bar.answerTimeLabel, englishBar.answerTimeLabel, "time now"),
            ]
            let rows = CommandBarCatalogSearch.includingEnglishNames(
                pairs.map { searchRow($0.0, $0.1, keywords: "free") },
                english: pairs.map { searchRow($0.0, $0.2) })
            let candidates = rows.enumerated().map {
                CommandBarCandidate(index: $0.offset, title: $0.element.title, keywords: $0.element.keywords)
            }
            for (id, _, _, query) in pairs {
                let token = String(CommandBarSearch.normalized(query).split(separator: " ").first ?? "")
                let result = CommandBarSearch.rankedIndexes(candidates: candidates, matching: query)
                    .map { rows[$0] }.filter { $0.matchesAnswerName(token) }
                suite.expect(result.map(\.id).contains(id),
                             "English \(query) survives ranking and the answer-name gate in \(language)")
            }
            suite.expect(rows.allSatisfy { !$0.matchesAnswerName("st") && !$0.matchesAnswerName("free") },
                         "English answer names preserve rejection of short prefixes and unrelated keywords")
            suite.expect(rows[0].withSubtitle("new caption").englishTitle == rows[0].englishTitle,
                         "changing a row caption preserves its English name")
        }

        let unmatched = searchRow("new.action", "Local command", keywords: "local")
        suite.expect(CommandBarCatalogSearch.includingEnglishNames([unmatched], english: []).first?.keywords == "local",
                     "a missing English counterpart cannot remove a localized row")

        // MARK: Command bar calculator

        func calculate(_ input: String, decimal: String = ".", grouping: String = ",",
                       locale: Locale = Locale(identifier: "en_US")) -> CommandBarCalculator.Result? {
            CommandBarCalculator.evaluate(input,
                                          locale: locale,
                                          decimalSeparator: decimal,
                                          groupingSeparator: grouping)
        }
        func math(_ input: String, decimal: String = ".", grouping: String = ",") -> String? {
            calculate(input, decimal: decimal, grouping: grouping)?.formatted
        }
        func mathValue(_ input: String, decimal: String = ".", grouping: String = ",") -> Double? {
            calculate(input, decimal: decimal, grouping: grouping)?.value
        }

        suite.expect(math("2+2") == "4", "the calculator answers a sum")
        suite.expect(math("10 * 4.5") == "45", "spaces and decimals are fine")
        suite.expect(math("(2+3)*4") == "20", "parentheses come first")
        suite.expect(math("2+3*4") == "14", "multiplication binds tighter than addition")
        suite.expect(math("10/4") == "2.5", "division keeps its decimals")
        suite.expect(math("2^3^2") == "512", "powers group to the right")
        suite.expect(math("-5+2") == "-3", "a leading minus is a sign, not an error")
        suite.expect(math("--5+1") == "6", "two minuses cancel")
        suite.expect(math("1920/2") == "960", "the everyday case works")
        suite.expect(mathValue("0.1+0.2") == 0.3 && math("0.1+0.2") == "0.3",
               "floating point noise never reaches the eye")
        suite.expect(math("1,000+1") == "1,001", "grouped thousands parse and print grouped")
        suite.expect(mathValue("1'003+1") == 1004, "an apostrophe before three digits groups thousands")
        suite.expect(math("2 x 3") == "6" && math("10 ÷ 2") == "5" && math("2 × 3") == "6",
               "the written multiplication and division signs work too")
        suite.expect(math("2(3+4)") == "14" && math("(1+2)(3+4)") == "21",
               "a number against a parenthesis multiplies")
        suite.expect(math("-2^2") == "-4", "a sign applies to the whole power, as on paper")
        suite.expect(math("2^0.5")?.hasPrefix("1.41421") == true, "a fractional power is fine")
        suite.expect(math("1/1000000000") == "1e-9", "a billionth reads as a billionth, not as zero")
        suite.expect(math("2^100")?.contains("e") == true, "a huge answer switches notation instead of vanishing")
        suite.expect(math("2026-07-27") == nil && math("27/07/2026") == nil && math("10:30") == nil,
               "a date or a time is never answered as a sum")
        suite.expect(math("100-50") == "50", "two numbers around a minus are still a subtraction")
        suite.expect(math("100 - 20 - 30") == "50" && math("2 - 1 - 1") == "0" && math("8 / 2 / 2") == "2",
               "three numbers spaced apart are a sum, since no date is written that way")
        suite.expect(math("10-5-3") == nil && math("8/2/2") == nil && math("10 : 30") == nil,
               "the unspaced shapes that can be a date, and a spaced time, are still left alone")
        suite.expect(math("SDL_VIDEODRIVER=") == nil && math("x=5") == nil,
               "an assignment shape is not an expression")
        suite.expect(math("7+3=") == "10", "a trailing equals sign is just habit")

        suite.expect(math("480+15%") == "552", "a percentage after plus is relative")
        suite.expect(math("480-15%") == "408", "and after minus too")
        suite.expect(math("20% of 480") == "96", "percent of a number reads as it is said")
        suite.expect(math("20% de 480") == "96", "the same in the other words people type")
        suite.expect(math("50%") == nil, "a lone percentage is not a question")
        suite.expect(math("200*10%") == "20", "a percentage multiplies as a fraction")
        suite.expect(math("10 percent of 50") == "5" && math("20% off 500") == "400",
                     "spoken percentages and discounts are expressions")
        suite.expect(math("4 squared") == "16" && math("3 cubed") == "27"
                     && math("2 to the power of 10") == "1,024",
                     "spoken square, cube and power notation")
        for (query, expected) in [("2 to the power sqrt(9)", 8.0), ("2 to the power of sqrt(9)", 8),
                                  ("2 to the power 3^2", 512), ("2 to the power minus 2", 0.25),
                                  ("2 to the 3", 8)] {
            suite.expect(mathValue(query) == expected, "\(query) evaluates the full exponent")
        }
        for query in ["2 to the power typo(9)", "2 to the power of"] {
            suite.expect(calculate(query) == nil, "\(query) requires a valid exponent")
        }
        suite.expect(math("10 mod 3") == "1" && math("-10 mod 3") == "-1",
                     "modulo keeps the sign of its left operand")
        suite.expect(math("1e5") == "100,000" && math("10k") == "10,000",
                     "scientific notation and thousand suffix")
        suite.expect(mathValue("round(2/3)") == 1 && mathValue("2/3").map { abs($0 - 2.0 / 3) < 1e-9 } == true,
                     "fractions remain numeric and can be rounded")
        suite.expect(mathValue("10kg + 20%").map { abs($0 - 12) < 1e-9 } == true,
                     "a percentage added to a unit quantity is relative")

        suite.expect(math("5") == nil, "a lone number is a search, not an answer")
        suite.expect(math("hello") == nil, "words are not expressions")
        suite.expect(math("1password") == nil, "an app name that starts with a digit stays a search")
        suite.expect(math("volume 20") == nil, "a command with a number is not a sum")
        suite.expect(math("brilho 40") == nil, "neither is the same command in another language")
        suite.expect(math("10/0") == nil, "dividing by zero has no answer to show")
        suite.expect(math("2+") == nil && math("(2+3") == "5" && math("2++") == nil,
               "only missing closing brackets are supplied virtually")
        suite.expect(math("2 * -3") == "-6", "a sign after an operator is read as a sign")
        suite.expect(math(String(repeating: "(", count: 60) + "1" + String(repeating: ")", count: 60)) == nil,
               "a wall of parentheses is refused instead of eating the stack")
        suite.expect(math("e-mail") == nil, "a hyphenated word is not a subtraction")
        suite.expect(math("9999999999999999*99")?.contains("e") == true,
               "a number past plain reading switches notation")
        suite.expect(math("12345678901+1") == "12,345,678,902" && math("987654321098+1") == "987,654,321,099"
                     && math("2^39") == "549,755,813,888" && math("10000000000+0.5") == "10,000,000,000.5"
                     && math("1234567890.25+0") == "1,234,567,890.25",
               "an answer short of that keeps every digit it prints")
        suite.expect(calculate("100000.1-100000")?.reusableExpression == "0.1",
                "a small difference of large numbers still loses its binary noise")
        suite.expect(calculate("1234567890123+1")?.reusableExpression == "1234567890124",
                "reusing an answer shown in scientific notation keeps every whole digit")
        suite.expect(calculate("2^56")?.reusableExpression == "7.20575940379279e+16",
                "reusing a huge answer keeps fifteen digits without binary noise")

        // The same numbers as the owner's Mac writes them.
        suite.expect(calculate("1.234,5 + 1", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))?.formatted == "1.235,5",
                "a comma decimal parses and prints back in the same shape")
        suite.expect(calculate("1,5*2", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))?.value == 3,
                "the comma is the decimal point where that is the custom")
        let usLocale = Locale(identifier: "en_US")
        let ruLocale = Locale(identifier: "ru_RU")
        suite.expect(calculate("1,234.5+1", decimal: ".", grouping: ",", locale: usLocale)?.formatted == "1,235.5",
                     "en_US keeps decimal point and comma grouping")
        suite.expect(calculate("1.234,5+1", decimal: ",",
                               grouping: ruLocale.groupingSeparator ?? "\u{00A0}",
                               locale: ruLocale)?.value == 1235.5
                     && calculate("1.234,5+1", decimal: ",",
                                  grouping: ruLocale.groupingSeparator ?? "\u{00A0}",
                                  locale: ruLocale)?.formatted.contains(",5") == true,
                     "ru_RU parses and formats a decimal comma")
        suite.expect(math("1.500+1", decimal: ",", grouping: ".") == "1,501",
               "three digits after the grouping separator read as thousands")

        // Macs that group thousands with a space or an apostrophe.
        for (name, grouping) in [("pt_PT", "\u{00A0}"), ("fr_FR", "\u{202F}")] {
            suite.expect(mathValue("1.5+1", decimal: ",", grouping: grouping) == 2.5
                    && mathValue("0.1+0.2", decimal: ",", grouping: grouping) == 0.3,
                   "a dot decimal still works where the comma is the decimal point: \(name)")
            suite.expect(mathValue("1.500+1", decimal: ",", grouping: grouping) == 1501
                    && mathValue("1.234,5+1", decimal: ",", grouping: grouping) == 1235.5
                    && mathValue("1,234.5+1", decimal: ",", grouping: grouping) == 1235.5,
                   "the dot reads as thousands only when it looks the part: \(name)")
            suite.expect(mathValue("1\(grouping)234,5+1", decimal: ",", grouping: grouping) == 1235.5,
                   "the Mac's own grouping space still reads as thousands: \(name)")
            suite.expect(mathValue("1\(grouping)5+1", decimal: ",", grouping: grouping) == nil,
                   "a grouping space is never a decimal point: \(name)")
            suite.expect(mathValue("1\(grouping)234,5\(grouping)67+1", decimal: ",", grouping: grouping) == nil
                    && mathValue("1\(grouping)234.5\(grouping)67+1", decimal: ",", grouping: grouping) == nil,
                   "grouping spaces cannot silently join digits after either decimal point: \(name)")
        }
        suite.expect(mathValue("1,5+1", decimal: ".", grouping: "'") == 2.5
                && mathValue("1,234.5+1", decimal: ".", grouping: "'") == 1235.5
                && mathValue("1'234.5+1", decimal: ".", grouping: "'") == 1235.5,
               "a comma decimal works where thousands are grouped with an apostrophe")
        suite.expect(mathValue("1'234.5'67+1", decimal: ".", grouping: "'") == nil
                && mathValue("1'234,5'67+1", decimal: ".", grouping: "'") == nil,
               "an apostrophe in the fractional part is rejected instead of changing the number")
        suite.expect(mathValue("1.2.3+1", decimal: ",", grouping: "\u{00A0}") == nil,
               "a repeated alternate separator that is not thousands has no answer")

        // A grouping space or apostrophe groups only when digits follow it.
        suite.expect(mathValue("1\u{00A0}+ 2", decimal: ",", grouping: "\u{00A0}") == 3,
               "a no-break space after a number before an operator is just a space")
        suite.expect(mathValue("200*15\u{202F}%", decimal: ",", grouping: "\u{202F}") == 30,
               "a narrow no-break space before percent still answers")
        suite.expect(mathValue("2\u{00A0}(3)", decimal: ",", grouping: "\u{00A0}") == 6,
               "a no-break space before a bracket keeps the implicit product")
        suite.expect(mathValue("1,5\u{00A0}+ 2", decimal: ",", grouping: "\u{00A0}") == 3.5,
               "a decimal followed by a no-break space reads as that decimal")
        suite.expect(mathValue("1\u{00A0}234\u{00A0}+ 1", decimal: ",", grouping: "\u{00A0}") == 1235,
               "grouped thousands followed by a no-break space still answer")
        suite.expect(mathValue("1\u{00A0}5+1", decimal: ",", grouping: "\u{00A0}") == nil,
               "a grouping space between digits is never a decimal point")
        // Thousands never start at zero.
        for (decimal, grouping) in [(",", "\u{00A0}"), (",", "\u{202F}"), (".", "'"), (",", "."), (".", ",")] {
            let alternate = decimal == "," ? "." : ","
            suite.expect(mathValue("0\(alternate)125*8", decimal: decimal, grouping: grouping) == 1
                    && mathValue("0\(alternate)500+1", decimal: decimal, grouping: grouping) == 1.5,
                   "a number that starts at zero has decimals, never thousands, with \(decimal) and \(grouping)")
        }
        suite.expect(mathValue("0\u{00A0}125+1", decimal: ",", grouping: "\u{00A0}") == nil,
               "a grouping space after a lone zero is not thousands")

        suite.expect(CommandBarCalculator.evaluate("([2+3")?.closingBrackets == "])"
                && CommandBarCalculator.evaluate("2+3")?.closingBrackets == "",
                "virtual closers preserve bracket kind and nesting")
        suite.expect(mathValue("sqrt(81") == 9 && mathValue("2*(3+[4") == 14,
               "functions and nested brackets evaluate before closers are typed")
        for expression in ["(2+3]", "2+3)", "2*(3+", "sqrt(", "sin2", "log100(2)", "2pix2", "2πxx2",
                           "sqrt(-1)", "log(0)", "acos(2)", "1e309+0", "7=+3", "7+3=="] {
            suite.expect(mathValue(expression) == nil
                    && CommandBarCalculator.evaluate(expression)?.closingBrackets == nil,
                   "invalid calculator input has neither an answer nor ghost brackets: \(expression)")
        }
        for (expression, expected) in [
            ("sqrt(9)+abs(-3)", 6.0), ("sin(pi/2)+cos(0)+tan(0)", 2.0),
            ("asin(1)+acos(1)+atan(1)", Double.pi * 0.75),
            ("ln(exp(1))+log(100)+log10(100)", 5.0),
            ("floor(1.9)+ceil(1.1)+round(1.5)", 5.0),
            ("2pi", 2 * Double.pi), ("π+e", Double.pi + Foundation.exp(1)),
            ("2πx2", 4 * Double.pi), ("πsin(pi/2)", Double.pi),
            ("2x3+2 x 4", 14.0), ("2(3)+(2)(3)+2[3]", 18.0), ("1e-9*1e9", 1.0),
        ] {
            suite.expect(mathValue(expression).map { abs($0 - expected) < 1e-7 } ?? false,
                   "scientific calculator evaluates \(expression)")
        }
        suite.expect(mathValue("1,5e-3*2", decimal: ",", grouping: ".") == 0.003,
               "scientific mantissas respect decimal-comma locales")
        for (expression, expected) in [("sin(1e-13)*1e13", 1.0),
                                       ("tan(1e-13)*1e13", 1.0),
                                       ("sin(-1e-13)*1e13", -1.0),
                                       ("1/sin(1e-13)", 1e13),
                                       ("cos(pi/2+1e-13)/cos(pi/2+1e-13)", 1.0)] {
            suite.expect(mathValue(expression) == expected,
                   "small trigonometric values remain available to the rest of the calculation: \(expression)")
        }
        for expression in ["0.1+0.2", "1/3", "-2^2", "1e-9+0", "2^100"] {
            if let result = calculate(expression), let reusable = result.reusableExpression {
                suite.expect(mathValue(reusable + "+0") == result.value,
                       "reusing \(expression) preserves its stored value")
                if result.value == 0.3 {
                    suite.expect(reusable == "0.3", "reuse hides binary noise")
                }
                if result.value == -4 {
                    suite.expect(mathValue(reusable + "^2") == 16,
                           "negative reuse preserves power precedence")
                }
                let comma = calculate(expression, decimal: ",", grouping: ".")?.reusableExpression ?? ""
                suite.expect(!comma.isEmpty && mathValue(comma + "+0", decimal: ",", grouping: ".") == result.value,
                       "reused answers also round-trip in decimal-comma locales")
            } else {
                suite.expect(false, "calculator produces an answer to reuse for \(expression)")
            }
        }

        for (input, expected) in [
            ("18/3^2", 2.0), ("2^4/2", 8), ("1/2.5", 0.4), ("1/2e2", 0.005),
            ("-7", -7), ("100+(10%)", 100.1), ("max(2,3)", 3), ("min(2;3)", 2),
        ] {
            suite.expect(mathValue(input) == expected, "\(input) retains scalar arithmetic")
        }
        for word in ["of", "de", "da", "do", "von", "di", "del", "dal"] {
            suite.expect(mathValue("20% \(word) 480") == 96, "percent of accepts \(word)")
        }
        suite.expect(mathValue("max(2,3;1)", decimal: ",", grouping: ".") == 2.3
                     && mathValue("1/2,5", decimal: ",", grouping: ".") == 0.4,
                     "a decimal comma survives function arguments and division")
        for input in ["2026-07-27=", "27/07/2026 =", "２０２６－０７－２７＝", "10:30="] {
            suite.expect(calculate(input) == nil, "a trailing equals sign leaves dates and times as searches")
        }
        suite.expect(mathValue("3 root of -8") == -2 && mathValue("2.5 root of 32") == 4
                     && mathValue("2.5 root of 16m2") == nil && mathValue("0 root of 16") == nil,
                     "scalar roots retain their domains and dimensional root degrees must be integral")
        if let area = CommandBarUnitCatalog.unit(byID: "m2") {
            let measured = CommandBarExpressions.Value(si: 1, dims: area.dimensions, unit: area,
                                                       percentRaw: nil, hasNumber: true)
            let negative = CommandBarExpressions.Value(si: -1, dims: .none, unit: nil,
                                                       percentRaw: nil, hasNumber: true)
            for degree in [Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
                suite.expect(CommandBarExpressions.root(measured, degree: degree) == nil
                             && CommandBarExpressions.root(negative, degree: degree) == nil,
                             "a root that needs an integer degree rejects an unrepresentable degree")
            }
        }

        // MARK: Command bar, what the person controls

        suite.expect(CommandBarSource.allCases.map(\.rawValue) == [
            "actions", "apps", "menus", "windows", "quitApps", "uninstallApps", "settingsPages",
            "macSettings", "snippets", "clipboard", "emoji", "folders", "answers", "calculator",
            "selection", "links", "files", "killProcess",
        ], "source ids are stable (they persist inside the disabled list)")
        // The four rows that open another category are built as the app's
        // own actions, but they carry that category's prefix, so a filter on
        // the prefix alone drops them: the same rows turn up in the empty bar
        // and in typed search, which never ask for a source, and nothing in
        // the bar says the Actions list is narrower.
        let actionEntriesCode = commandBarCatalogLines.firstIndex {
            isCodeLine($0) && $0.contains("private static func actionEntries(")
        }.map {
            commandBarCatalogLines[$0...]
                .prefix { !$0.contains("private static func settingsEntries(") }
                .filter(isCodeLine)
                .joined(separator: "\n")
        } ?? ""
        let actionBrowseIDs: Set<String> = [
            CommandBarPreferences.emojiBrowserRowID,
            CommandBarPreferences.killProcessBrowserRowID,
            "uninstall.browse", "uninstall.finder",
        ]
        suite.expect(CommandBarPreferences.actionBrowseRowIDs == actionBrowseIDs
                && actionEntriesCode.contains("id: \"uninstall.browse\"")
                && actionEntriesCode.contains("id: \"uninstall.finder\"")
                && actionEntriesCode.contains("id: CommandBarPreferences.emojiBrowserRowID")
                && actionEntriesCode.contains("id: CommandBarPreferences.killProcessBrowserRowID"),
               "the app's own actions build all four rows that open another category, and the actions list names every one of them")
        suite.expect(Set(actionBrowseIDs.map(CommandBarPreferences.source(ofRowID:)))
                    == [.uninstallApps, .emoji, .killProcess]
                && actionBrowseIDs.allSatisfy(CommandBarPreferences.isActionRow),
               "a row is filed under the category it opens, so the actions list has to admit a navigation row by name and not by prefix")
        suite.expect(CommandBarPreferences.isActionRow("action.cleaner")
                && !CommandBarPreferences.isActionRow("app.Safari")
                && !CommandBarPreferences.isActionRow("settings.appearance")
                && !CommandBarPreferences.isActionRow("emoji.grin"),
               "naming the navigation rows widens the actions list to them alone and leaves every other category exactly where it was")
        // A navigation row is the app's own action, but what it opens is a
        // category the person may have switched off. The empty bar and the
        // search pool both drop a row whose source is off, so the Actions
        // list has to drop it with them, or the one surface that still offers
        // it is the one that can run it.
        let emojiSwitchedOff = CommandBarPreferences.disabledSources(from: "emoji")
        suite.expect(!CommandBarPreferences.isActionRow(
                    CommandBarPreferences.emojiBrowserRowID, disabled: emojiSwitchedOff)
                && CommandBarPreferences.isActionRow(
                    CommandBarPreferences.emojiBrowserRowID, disabled: []),
               "the row that opens the emoji browser leaves the actions list while emoji is switched off, and returns when it is switched back on")
        let killSwitchedOff = CommandBarPreferences.disabledSources(from: "killProcess")
        suite.expect(!CommandBarPreferences.isActionRow(
                    CommandBarPreferences.killProcessBrowserRowID, disabled: killSwitchedOff)
                && CommandBarPreferences.isActionRow("action.cleaner", disabled: killSwitchedOff),
               "the row that opens the kill process browser leaves the actions list while that source is switched off, and an action of the app's own cannot be switched off")
        suite.expect(actionBrowseIDs.allSatisfy {
            CommandBarPreferences.isActionRow($0, disabled: emojiSwitchedOff)
                || CommandBarPreferences.isActionRow($0, disabled: killSwitchedOff)
        } && !actionBrowseIDs.contains {
            CommandBarPreferences.isActionRow(
                $0, disabled: CommandBarPreferences.disabledSources(
                    from: "uninstallApps,emoji,killProcess"))
        },
               "a navigation row whose destination is still on stays in the actions list, and a category whose navigation rows are all switched off is left with nothing to show")
        // The rule above only reaches the bar if the Actions list and its chip
        // both ask it with the sources the person switched off. Each body ends
        // at the next declaration, so a renamed or moved site fails here
        // instead of passing on some other part of the file.
        let actionsServiceCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter(isCodeLine)
            .joined(separator: "\n")
        for function in ["categoryHasContent", "categoryContent"] {
            let parts = (actionsServiceCode
                .components(separatedBy: "private func \(function)(").last ?? "")
                .components(separatedBy: "\n    private func ")
            suite.expect(parts.count > 1
                    && (parts.first ?? "").contains(
                        "CommandBarPreferences.isActionRow($0.id, disabled: disabledCache)"),
                   "\(function) answers the actions list with the sources the person switched off, the same ones the empty bar and search drop")
        }
        suite.expect(CommandBarSource.actions.isAlwaysOn
                && CommandBarSource.allCases.filter(\.isAlwaysOn).count == 1,
               "only the app's own actions cannot be switched off")
        suite.expect(CommandBarClipboardAccess.canUseHistory(captureEnabled: true,
                                                       hasSavedItems: false),
               "clipboard capture makes the command bar history available")
        suite.expect(CommandBarClipboardAccess.canUseHistory(captureEnabled: false,
                                                       hasSavedItems: true),
               "saved clipboard items stay available when capture is off")
        suite.expect(!CommandBarClipboardAccess.canUseHistory(captureEnabled: false,
                                                        hasSavedItems: false),
               "an empty disabled clipboard still points to setup")
        let japaneseClipboard = FeatureStrings.clipboard(.ja)
        let clipboardClearKeywords = [japaneseClipboard.title,
                                      ClipboardFeatureStrings.enUS.title,
                                      ClipboardFeatureStrings.enUS.clearRecent]
            .joined(separator: " ")
        suite.expect(CommandBarSearch.matches(title: japaneseClipboard.clearRecent,
                                        keywords: clipboardClearKeywords,
                                        query: "clear clipboard"),
               "the clipboard clear action stays findable by its English name in a non-Latin locale")
        for language in AppLanguage.allCases {
            let clipboard = FeatureStrings.clipboard(language)
            let keywords = [clipboard.title, ClipboardFeatureStrings.enUS.title,
                            ClipboardFeatureStrings.enUS.clearRecent,
                            clipboard.recent, ClipboardFeatureStrings.enUS.recent,
                            clipboard.clearRecentKeywords,
                            ClipboardFeatureStrings.enUS.clearRecentKeywords].joined(separator: " ")
            suite.expect(CommandBarSearch.matches(title: clipboard.clearRecent, keywords: keywords,
                                                  query: clipboard.clearRecentKeywords),
                   "the clipboard clear action keeps its former \(language) name as a search term")
        }
        for (language, query) in [(AppLanguage.enUS, "screen 40"), (.zhHans, "屏幕 40")] {
            let bar = FeatureStrings.commandBar(language)
            let split = CommandBarSearch.splitTrailingNumber(query)
            suite.expect(split.number == 40
                         && CommandBarSearch.matches(
                            title: bar.brightnessTitle,
                            keywords: FeatureStrings.brightness(language).pageTitle + " " + bar.brightnessKeywords,
                            query: split.text),
                         "\(query) still finds the display brightness row with its value")
        }
        let clipboardActionsCode = commandBarCatalogLines.firstIndex {
            isCodeLine($0) && $0.contains("if AppFeature.clipboardHistory.isAvailable {")
        }.map {
            commandBarCatalogLines[$0...]
                .prefix { !$0.contains("if AppFeature.textSnippets.isAvailable {") }
                .filter(isCodeLine)
                .joined(separator: "\n")
        } ?? ""
        suite.expect(clipboardActionsCode.contains("id: \"action.clipboardClearRecent\"")
                && clipboardActionsCode.contains("title: clipboard.clearRecent")
                && clipboardActionsCode.contains(
                    "confirmationPrompt: String(format: clipboard.clearRecentConfirmFormat, recentIDs.count)")
                && clipboardActionsCode.contains("ClipboardHistoryService.shared.clearRecent(recentIDs)"),
               "the Command Bar clears only the unpinned clipboard items it counted, after confirmation")
        for accepts in [true, false] {
            CopyAnswerHost.Pasteboard.general.accepts = accepts
            CopyAnswerHost.HUD.shown = []
            CopyAnswerHost.copyAnswer("42")
            let shown = CopyAnswerHost.HUD.shown
            suite.expect(accepts
                    ? shown.map(\.icon) == ["doc.on.doc"] && shown.map(\.message) == ["42"]
                    : shown.map(\.icon) == ["exclamationmark.circle"]
                        && shown.map(\.message) == [FeatureStrings.commandBar(L10n.shared.language).copyFailed],
                   "a copied answer shows the value only when the pasteboard took it, found \(shown)")
        }
        do {
            // Scripts that note each run in a file of their own, for the
            // production runner to run the way the bar does (issue #3094).
            let folder = FileManager.default.temporaryDirectory
                .appending(path: "vorss-script-runs-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A slow one waits before it prints, so a run started after it
            // answers first.
            func script(_ name: String, printing output: String, failing: Bool = false,
                        slow: Bool = false) -> CommandBarLink {
                let file = folder.appending(path: UUID().uuidString)
                let lines: [String] = ["#!/bin/sh", "echo run >> \"$0.runs\"", slow ? "sleep 0.5" : "",
                                       output.isEmpty ? "" : "echo '\(output)'", failing ? "exit 3" : ""]
                let body = lines.joined(separator: "\n") + "\n"
                FileManager.default.createFile(atPath: file.path, contents: Data(body.utf8),
                                               attributes: [.posixPermissions: 0o755])
                return CommandBarLink(name: name, kind: .script, destination: file.path, runsWithoutArgument: true)
            }
            func runs(_ link: CommandBarLink) -> Int {
                ((try? String(contentsOfFile: link.destination + ".runs", encoding: .utf8)) ?? "")
                    .split(separator: "\n").count
            }
            let bar = ScriptRunHost.Bar.shared
            func settle() {
                let deadline = Date().addingTimeInterval(5)
                while bar.scriptRunner.isAwaiting && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.005))
                }
            }
            // Return on a script row, then one more refresh once its run is
            // over, as a background load landing brings. `meanwhile` is what
            // the person does while the script runs; `before` runs first, for
            // a run that is already going when Return is pressed.
            func returnOnScript(_ link: CommandBarLink, typed: String, saved: [CommandBarLink],
                                category: CommandBarSource? = nil, sameOpening: Bool = false,
                                before: () -> Void = {}, meanwhile: () -> Void = {}) {
                if !sameOpening { bar.scriptRunner.reset() }
                ScriptRunHost.Defaults.standard.links = saved
                bar.mode = .search
                bar.activeCategory = category
                bar.query = typed
                bar.queryWhenRun = typed
                bar.prefilled = []
                bar.hidden = 0
                ScriptRunHost.copied = []
                before()
                ScriptRunHost.runScript(link)
                meanwhile()
                settle()
                bar.refresh()
                settle()
            }
            for typed in ["co", ""] {
                let place = typed.isEmpty ? "its shortcut" : "part of its name"
                let copyPath = script("Copy Path", printing: "/tmp/notes")
                returnOnScript(copyPath, typed: typed, saved: [copyPath])
                suite.expect(runs(copyPath) == 1 && ScriptRunHost.copied == ["/tmp/notes"]
                             && bar.hidden == 1 && bar.prefilled.isEmpty,
                       "a script run from \(place) runs once, copies its output and closes the bar, found \(runs(copyPath)) runs, \(ScriptRunHost.copied) and \(bar.hidden)")
                let toggle = script("Toggle Dark Mode", printing: "")
                returnOnScript(toggle, typed: typed, saved: [toggle])
                suite.expect(runs(toggle) == 1 && ScriptRunHost.copied.isEmpty && bar.hidden == 0
                             && bar.query == typed,
                       "a script run from \(place) that succeeds without printing runs once and leaves the bar open as it was, found \(runs(toggle)) runs, \(ScriptRunHost.copied) and \(bar.hidden)")
            }
            let failing = script("Copy Path", printing: "", failing: true)
            returnOnScript(failing, typed: "co", saved: [failing])
            suite.expect(runs(failing) == 1 && bar.hidden == 1
                         && ScriptRunHost.copied == [FeatureStrings.commandBar(L10n.shared.language).scriptRunFailed],
                   "a script that fails without printing answers with the failure, as its answer row would, found \(ScriptRunHost.copied)")
            let meanwhiles: [(what: String, typed: String, action: () -> Void)] = [
                ("the field is edited", "co", { bar.query = "cop" }),
                ("the bar lists a row's actions", "co", { bar.mode = .actions }),
                ("the bar asks for a name", "", { bar.mode = .naming }),
                ("the bar asks for a value", "", { bar.mode = .argument }),
                ("the bar opens a category", "", { bar.activeCategory = .apps }),
                ("the bar closes", "co", { bar.hide() }),
            ]
            for meanwhile in meanwhiles {
                let copyPath = script("Copy Path", printing: "/tmp/notes")
                returnOnScript(copyPath, typed: meanwhile.typed, saved: [copyPath], meanwhile: meanwhile.action)
                // Closing ends the session, so nothing is awaited any more;
                // the process itself still finishes on its own.
                let deadline = Date().addingTimeInterval(5)
                while runs(copyPath) == 0 && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.005))
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                let hides = meanwhile.what == "the bar closes" ? 1 : 0
                suite.expect(runs(copyPath) == 1 && ScriptRunHost.copied.isEmpty && bar.hidden == hides,
                       "if \(meanwhile.what) while a script runs, its output is not copied over it, found \(ScriptRunHost.copied) and \(bar.hidden)")
            }
            // The field's own run is still going when Return is pressed, as
            // once it named the script and was then cut back to part of it.
            let going = script("Copy Path", printing: "/tmp/notes")
            returnOnScript(going, typed: "co", saved: [going],
                           before: { bar.scriptRunner.runNow(link: going, argument: "") })
            suite.expect(runs(going) == 1 && ScriptRunHost.copied == ["/tmp/notes"] && bar.hidden == 1,
                   "Return while that same run is already going waits for it instead of losing its output, found \(runs(going)) runs and \(ScriptRunHost.copied)")
            let twice = script("Copy Path", printing: "/tmp/notes")
            returnOnScript(twice, typed: "co", saved: [twice], before: { ScriptRunHost.runScript(twice) })
            suite.expect(runs(twice) == 1 && ScriptRunHost.copied == ["/tmp/notes"] && bar.hidden == 1,
                   "Return pressed again while its run is going runs and copies once, found \(runs(twice)) runs, \(ScriptRunHost.copied) and \(bar.hidden)")
            // Return on one script, then on another before the first has
            // answered: what lands first must not stand in for the last pick.
            let earlier = script("Copy Path", printing: "/tmp/notes")
            let later = script("Commit", printing: "abc123", slow: true)
            returnOnScript(later, typed: "co", saved: [earlier, later],
                           before: { ScriptRunHost.runScript(earlier) })
            suite.expect(runs(earlier) == 1 && runs(later) == 1 && ScriptRunHost.copied == ["abc123"]
                         && bar.hidden == 1,
                   "Return on another script while one runs copies the last one picked, found \(ScriptRunHost.copied) and \(bar.hidden)")
            // Then Return on a row the field names, which waits for its own
            // answer row: the script still running must not close the bar.
            let named = script("co", printing: "co-out")
            let running = script("Copy Path", printing: "/tmp/notes", slow: true)
            returnOnScript(named, typed: "co", saved: [named, running],
                           before: { ScriptRunHost.runScript(running) })
            suite.expect(runs(named) == 1 && runs(running) == 1 && ScriptRunHost.copied.isEmpty
                         && bar.hidden == 0
                         && bar.scriptRunner.cachedResult(linkID: named.id, argument: "")?.text == "co-out",
                   "Return on a row that shows its own answer takes over from a script still running, found \(ScriptRunHost.copied) and \(bar.hidden)")
            let first = script("Deploy", printing: "staging")
            let second = script("deploy", printing: "production")
            returnOnScript(second, typed: "dep", saved: [first, second])
            suite.expect(runs(first) == 0 && runs(second) == 1 && ScriptRunHost.copied == ["production"],
                   "of two scripts saved under the same name, only the one picked runs and copies, found \(runs(first)) and \(runs(second)) runs")
            let inCategory = script("Copy Path", printing: "/tmp/notes")
            returnOnScript(inCategory, typed: "copy path", saved: [inCategory], category: .links)
            suite.expect(runs(inCategory) == 1 && ScriptRunHost.copied == ["/tmp/notes"] && bar.hidden == 1,
                   "inside a category, which never shows an answer row, the full name copies and closes too, found \(runs(inCategory)) runs, \(ScriptRunHost.copied) and \(bar.hidden)")
            let copyPath = script("Copy Path", printing: "/tmp/notes")
            returnOnScript(copyPath, typed: "copy path", saved: [copyPath])
            suite.expect(runs(copyPath) == 1 && ScriptRunHost.copied.isEmpty && bar.hidden == 0
                         && bar.scriptRunner.cachedResult(linkID: copyPath.id, argument: "")?.text == "/tmp/notes",
                   "a script named in the field runs once and leaves its answer row for Return, found \(runs(copyPath)) runs, \(ScriptRunHost.copied) and \(bar.hidden)")
            returnOnScript(copyPath, typed: "co", saved: [copyPath], sameOpening: true)
            suite.expect(ScriptRunHost.copied == ["/tmp/notes"] && bar.hidden == 1 && runs(copyPath) == 1,
                   "a script that already answered copies the answer and closes the bar")
            var needsInput = script("Copy Path", printing: "/tmp/notes")
            needsInput.runsWithoutArgument = false
            returnOnScript(needsInput, typed: "co", saved: [needsInput])
            suite.expect(bar.prefilled == ["Copy Path "] && runs(needsInput) == 0,
                   "a script that needs input still asks for it instead of running")
        }
        for (x, expected, beeps) in [(50.0, [CGDirectDisplayID(2)], 0), (150.0, [], 1)] {
            BrightnessHost.Event.mouseLocation = NSPoint(x: x, y: 50)
            BrightnessHost.Service.shared.set = []
            BrightnessHost.Sound.beeps = 0
            BrightnessHost.applyBrightness(percent: 40)
            let set = BrightnessHost.Service.shared.set
            suite.expect(set == expected && BrightnessHost.Sound.beeps == beeps,
                   "brightness from the bar only reaches the display under the pointer, found \(set) and \(BrightnessHost.Sound.beeps) beeps")
        }
        // The refresh either finds the display the pointer was on, or the
        // pointer has moved onto a listed display that must stay untouched.
        for (refreshed, expected, beeps) in [
            ({ BrightnessHost.Service.shared.displays.append(.init(id: 3)) }, [CGDirectDisplayID(3)], 0),
            ({ BrightnessHost.Event.mouseLocation = NSPoint(x: 50, y: 50) }, [], 1),
        ] as [(() -> Void, [CGDirectDisplayID], Int)] {
            BrightnessHost.Event.mouseLocation = NSPoint(x: 150, y: 50)
            BrightnessHost.Service.shared.displays = [.init(id: 1), .init(id: 2)]
            BrightnessHost.Service.shared.set = []
            BrightnessHost.Service.shared.onRefresh = refreshed
            BrightnessHost.Sound.beeps = 0
            BrightnessHost.applyBrightness(percent: 40)
            let set = BrightnessHost.Service.shared.set
            suite.expect(set == expected && BrightnessHost.Sound.beeps == beeps,
                   "the retry after a refresh looks for the display the command started on, found \(set) and \(BrightnessHost.Sound.beeps) beeps")
        }
        BrightnessHost.Service.shared.onRefresh = nil
        let volumeActionCode = commandBarCatalogLines.firstIndex {
            isCodeLine($0) && $0.contains("id: \"action.volume\"")
        }.map {
            commandBarCatalogLines[$0...]
                .prefix { !$0.contains("id: \"action.soundMute\"") }
                .filter(isCodeLine)
                .joined(separator: "\n")
        } ?? ""
        suite.expect(volumeActionCode.contains("QuickToolHUD.show(")
                && volumeActionCode.components(separatedBy: "QuickToolHUD.show(")[0]
                    .contains("NotchSupport.routes(.volume), NotchService.shared.showVolume(level) { return }"),
               "volume from the bar reports in Dynamic Island when it can, and floats its confirmation only otherwise")

        // MARK: Compact mode, what an empty field shows
        suite.expect(CommandBarHome.showsBrowseList(compact: false, hasCategory: false, isPeeking: false),
               "the browse list is what an ordinary empty bar shows")
        suite.expect(!CommandBarHome.showsBrowseList(compact: true, hasCategory: false, isPeeking: false),
               "a compact bar draws no list until something is typed")
        suite.expect(CommandBarHome.showsBrowseList(compact: true, hasCategory: true, isPeeking: false),
               "a category is an explicit drill-in and always shows its rows")
        suite.expect(CommandBarHome.showsBrowseList(compact: true, hasCategory: false, isPeeking: true),
               "a peek is the person asking for the list anyway")
        suite.expect(CommandBarHome.isCollapsed(compact: true, query: "",
                                          hasCategory: false, isPeeking: false),
               "an empty compact field is the whole panel")
        suite.expect(CommandBarHome.isCollapsed(compact: true, query: "   ",
                                          hasCategory: false, isPeeking: false),
               "whitespace is not something typed")
        suite.expect(!CommandBarHome.isCollapsed(compact: true, query: "fire",
                                           hasCategory: false, isPeeking: false),
               "one letter brings the list and the footer back")
        suite.expect(!CommandBarHome.isCollapsed(compact: true, query: "",
                                           hasCategory: true, isPeeking: false),
               "a category keeps the panel open")
        suite.expect(!CommandBarHome.isCollapsed(compact: true, query: "",
                                           hasCategory: false, isPeeking: true),
               "a peeked bar is not collapsed either")
        suite.expect(!CommandBarHome.isCollapsed(compact: false, query: "",
                                           hasCategory: false, isPeeking: false),
               "the ordinary bar is never collapsed")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarCompactMode] as? Bool == false,
               "compact mode ships off: the browse list is how the bar introduces itself")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarCompactMode),
               "compact mode is configuration, so it travels with an exported setup")
        suite.expect(SettingsBackupSupport.valueLooksRight(DefaultsKey.commandBarCompactMode, true)
                && !SettingsBackupSupport.valueLooksRight(DefaultsKey.commandBarCompactMode, "yes"),
               "a restored compact mode has to be a switch, not text that looks like one")

        // MARK: What the bar noticed about this session
        suite.expect(CommandBarQueryMemory.prefixes(of: "wha") == ["w", "wh", "wha"],
               "choosing a row for what was typed also answers every shorter piece of it")
        suite.expect(CommandBarQueryMemory.prefixes(of: "  Résumé ")
                == ["r", "re", "res", "resu", "resum", "resume"],
               "what is remembered is folded the way the ranking folds, accents and all")
        suite.expect(CommandBarQueryMemory.prefixes(of: "   ").isEmpty,
               "an empty field teaches nothing")
        suite.expect(CommandBarQueryMemory.prefixes(of: String(repeating: "a", count: 40)).count
                == CommandBarQueryMemory.longestPrefix,
               "past a word's worth of letters the ranking already knows what to do")

        var barMemory = CommandBarQueryMemory()
        suite.expect(barMemory.isEmpty && barMemory.boost(query: "pri", id: "app.primary") == 0,
               "a row never chosen for these letters is worth nothing extra")
        barMemory.record(query: "primary", id: "app.primary", step: 1)
        suite.expect(barMemory.boost(query: "pri", id: "app.primary") > 0
                && barMemory.boost(query: "pri", id: "app.other") == 0
                && barMemory.boost(query: "prim", id: "app.primary") > 0,
               "the row chosen for a word answers to the letters on the way to it")
        suite.expect(barMemory.boost(query: "primary extra", id: "app.primary") == 0,
               "letters that were never typed on their own teach nothing")
        barMemory.record(query: "primary", id: "app.primary", step: 2)
        barMemory.record(query: "primary", id: "app.primary", step: 3)
        barMemory.record(query: "primary", id: "app.primary", step: 4)
        suite.expect(barMemory.boost(query: "pri", id: "app.primary")
                == CommandBarQueryMemory.maximumBoost,
               "choosing the same row again stops adding up once it is certain")
        let keywordPrefixScore = CommandBarSearch.score(title: "Other",
                                                        keywords: "primary",
                                                        query: "pri") ?? 0
        let keywordExactScore = CommandBarSearch.score(title: "Other",
                                                       keywords: "pri",
                                                       query: "pri") ?? 0
        suite.expect(keywordPrefixScore + CommandBarQueryMemory.maximumBoost < keywordExactScore,
               "what the bar noticed reorders ties and never beats a better keyword match")
        barMemory.forget(id: "app.primary")
        suite.expect(barMemory.isEmpty, "forgetting one row takes it out of every prefix")
        barMemory.record(query: "a", id: "one", step: 1)
        barMemory.clear()
        suite.expect(barMemory.isEmpty, "and the whole session can be forgotten at once")
        // Five rows compete for one prefix; the least chosen is the one that
        // stops being remembered.
        var crowdedPrefix = CommandBarQueryMemory()
        for index in 0..<(CommandBarQueryMemory.idsPerQuery + 1) {
            for repeatCount in 0...(index == 0 ? 0 : 3) {
                crowdedPrefix.record(query: "x", id: "row.\(index)", step: index * 10 + repeatCount)
            }
        }
        suite.expect(crowdedPrefix.boost(query: "x", id: "row.0") == 0
                && crowdedPrefix.boost(query: "x", id: "row.4") > 0,
               "one prefix remembers a few rows, and the one picked least drops out")

        // MARK: Finding a file from the bar
        suite.expect(CommandBarFileSearchSupport.expression(for: "annual report")
                == "kMDItemFSName == \"*annual*\"cd && kMDItemFSName == \"*report*\"cd",
               "every word has to be in the name, in any order")
        suite.expect(CommandBarFileSearchSupport.expression(for: "a") == nil
                && CommandBarFileSearchSupport.expression(for: "   ") == nil,
               "one letter is not a search, so Spotlight is never asked")
        suite.expect(CommandBarFileSearchSupport.escaped("re*port") == "re\\*port"
                && CommandBarFileSearchSupport.escaped("say \"hi\"") == "say \\\"hi\\\"",
               "a wildcard somebody typed is the character, not a wider search")
        let searchableDirectories: Set<String> = [
            "/Users/x/Notes", "/Users/x/Documents", "/tmp",
        ]
        suite.expect(CommandBarFileSearchSupport.resolvedScopes(
                ["~/Notes", "~/Notes/", "~/single.txt", "/tmp"],
                homeDirectory: "/Users/x",
                homeChildren: [],
                isSearchableDirectory: searchableDirectories.contains)
                == ["/Users/x/Notes", "/tmp"],
               "saved scopes are live directories, deduplicated after tilde expansion")
        suite.expect(CommandBarFileSearchSupport.resolvedScopes(
                ["~"],
                homeDirectory: "/Users/x",
                homeChildren: ["Documents", "Library", ".ssh", "single.txt", "Archive.pkg"],
                isSearchableDirectory: searchableDirectories.contains)
                == ["/Users/x/Documents"],
               "home expands only to visible ordinary directories, never files or packages")
        suite.expect(CommandBarFileSearchSupport.resolvedScopes(
                [], homeDirectory: "/Users/x", homeChildren: ["Documents"],
                isSearchableDirectory: searchableDirectories.contains).isEmpty,
               "a list the person cleared searches nothing, instead of searching everything")
        let packagePaths: Set<String> = [
            "/Applications/Utility.app", "/Users/x/Notes/Archive.unknownpackage",
        ]
        suite.expect(CommandBarFileSearchSupport.isOfferable(
                    path: "/Users/x/Notes/plan.md", isPackage: packagePaths.contains)
                && !CommandBarFileSearchSupport.isOfferable(
                    path: "/Users/x/.ssh/config", isPackage: packagePaths.contains)
                && !CommandBarFileSearchSupport.isOfferable(
                    path: "/Users/x/Notes/.draft.md", isPackage: packagePaths.contains),
               "a hidden file, and anything under a hidden folder, is never offered")
        suite.expect(CommandBarFileSearchSupport.isOfferable(
                    path: "/Applications/Utility.app", isPackage: packagePaths.contains)
                && !CommandBarFileSearchSupport.isOfferable(
                    path: "/Applications/Utility.app/Contents/Info.plist",
                    isPackage: packagePaths.contains)
                && !CommandBarFileSearchSupport.isOfferable(
                    path: "/Users/x/Notes/Archive.unknownpackage/data/item",
                    isPackage: packagePaths.contains),
               "filesystem package metadata seals known and future package types")
        suite.expect(CommandBarFileSearchSupport.isIgnored(path: "/x/node_modules/a/index.js",
                                                     patterns: ["node_modules"])
                && !CommandBarFileSearchSupport.isIgnored(path: "/x/rebuild-notes.md",
                                                          patterns: ["build"]),
               "a name never worth showing matches a whole name, never half of one")
        suite.expect(CommandBarFileSearchSupport.isIgnored(path: "/x/run.log", patterns: ["*.log"])
                && CommandBarFileSearchSupport.isIgnored(path: "/x/run.log", patterns: [".log"])
                && !CommandBarFileSearchSupport.isIgnored(path: "/x/log", patterns: [".log"]),
               "an extension written either way takes out the kind of file, not a folder called log")
        suite.expect(CommandBarFileSearchSupport.offerable(
            paths: ["/x/a.md", "/x/a.md", "/x/.hidden", "/x/node_modules/b.js", "/x/c.md"],
            patterns: ["node_modules"],
            isPackage: { _ in false }) == ["/x/a.md", "/x/c.md"],
               "one path is one row, and what is filtered stays filtered")
        suite.expect(CommandBarFileSearchSupport.shouldPublishResult(for: "new", currentQuery: "new")
                && !CommandBarFileSearchSupport.shouldPublishResult(
                    for: "old", currentQuery: "new")
                && !CommandBarFileSearchSupport.shouldPublishResult(
                    for: "old", currentQuery: nil),
               "a cancelled or superseded asynchronous search never refreshes the visible bar")
        suite.expect(CommandBarFileSearchSupport.decodeList(" a \n\n b \na") == ["a", "b"]
                && CommandBarFileSearchSupport.encodeList(["a", "", "a", "b"]) == "a\nb",
               "the saved lists never repeat themselves and survive a round trip")
        suite.expect(CommandBarFileSearchSupport.abbreviating("/Users/x/Notes", homeDirectory: "/Users/x")
                == "~/Notes"
                && CommandBarFileSearchSupport.abbreviating("/tmp/a", homeDirectory: "/Users/x")
                == "/tmp/a",
               "a path is written the short way only where it really is inside home")
        suite.expect(CommandBarFileSearchSupport.candidateLimit >= CommandBarFileSearchSupport.resultLimit,
               "more names are asked for than are shown, since most are filtered away")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarAppFolders] as? String == ""
                && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarAppFolders),
               "added app folders start empty and stay on this Mac, like file search folders")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarFileScopes] as? String == ""
                && Defaults.registeredDefaults[DefaultsKey.commandBarFileIgnores] as? String == "",
               "out of the box the bar has been given no folder, so it looks for no files")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarFileScopes)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarFileIgnores),
               "folder authority stays on one Mac while ignored names remain portable")
        let fileSearchBackup = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.commandBarFileScopes: "~/Documents",
                DefaultsKey.commandBarFileIgnores: "*.log",
            ],
        ])
        suite.expect(fileSearchBackup?[DefaultsKey.commandBarFileScopes] == nil
                && fileSearchBackup?[DefaultsKey.commandBarFileIgnores] as? String == "*.log",
               "a backup restores ignored names but never grants a folder on another Mac")
        let invalidFileSearchBackup = SettingsBackupSupport.sanitizedSettings(from: [
            SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
            SettingsBackupSupport.settingsKey: [
                DefaultsKey.commandBarFileScopes: 42,
                DefaultsKey.commandBarFileIgnores: false,
            ],
        ])
        suite.expect(invalidFileSearchBackup?.isEmpty == true,
               "a backup cannot restore non-text file search preferences")
        suite.expect(CommandBarPreferences.rankBias(for: .files)
                    < CommandBarPreferences.rankBias(for: .actions)
                && CommandBarPreferences.rankBias(for: .apps)
                    > CommandBarPreferences.rankBias(for: .actions),
               "apps lead commands, while a file needs a plainly better match")
        suite.expect(CommandBarPreferences.rankBias(for: .uninstallApps) == 0,
               "uninstall browse entries have no source ranking boost")

        // MARK: Command Bar ASCII layout switch

        let latinSourceID = "com.apple.keylayout.ABC"
        let russianSourceID = "com.apple.keylayout.RussianWin"
        let pinyinSourceID = "com.apple.inputmethod.SCIM.Shuangpin"
        let latinSource = InputSourceSelection.Snapshot(id: latinSourceID, isLayout: true, isASCIICapable: true)
        let russianSource = InputSourceSelection.Snapshot(id: russianSourceID, isLayout: true, isASCIICapable: false)
        let pinyinSource = InputSourceSelection.Snapshot(id: pinyinSourceID, isLayout: false, isASCIICapable: false)
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: russianSourceID, snapshots: [russianSource, latinSource])
                == latinSourceID,
               "a non-Latin layout borrows the first enabled ASCII layout")
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: pinyinSourceID, snapshots: [latinSource, pinyinSource])
                == latinSourceID,
               "an input method borrows the enabled ASCII layout")
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: latinSourceID, snapshots: [latinSource, russianSource]) == nil,
               "a bar opened on an ASCII layout switches nothing and restores nothing")
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: russianSourceID, snapshots: [russianSource]) == nil,
               "with no ASCII layout enabled there is nothing to borrow")
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: nil, snapshots: [russianSource, latinSource]) == latinSourceID,
               "an unreadable current source still borrows the ASCII layout")
        let asciiCapableMethod = InputSourceSelection.Snapshot(
            id: "com.apple.inputmethod.Kotoeri.RomajiTyping.Roman", isLayout: false, isASCIICapable: true)
        suite.expect(InputSourceSelection.asciiLayoutID(currentID: asciiCapableMethod.id,
                                                  snapshots: [asciiCapableMethod, latinSource]) == latinSourceID,
               "an ASCII-capable input method still moves to a plain layout")
        suite.expect(InputSourceSelection.shortCode(languages: ["ru"]) == "RU",
               "the island's layout notice reads the source's language as a short code")
        suite.expect(InputSourceSelection.shortCode(languages: ["zh-Hans", "zh"]) == "ZH",
               "a script-qualified language still reads as its two letters")
        suite.expect(InputSourceSelection.shortCode(languages: []).isEmpty,
               "a source with no language leaves the notice its mark alone")

        let commandBarServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(commandBarServiceSource.contains("InputSourceSelection.asciiLayoutID"),
               "the bar borrows the ASCII layout through the shared TIS selection")
        suite.expect(commandBarServiceSource.contains("restoreSuspendedInputSource"),
               "closing the bar gives the suspended input source back")
        suite.expect(commandBarServiceSource.range(
                of: #"AppFeature\.uninstaller\.isAvailable,\s*UninstallerSupport\.selection\(for:\s*app\.url\) != nil"#,
                options: .regularExpression) != nil,
               "the uninstall row is offered only for an app the uninstaller will take")
        let appDelegateSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/App/AppDelegate.swift", encoding: .utf8)) ?? ""
        suite.expect(commandBarServiceSource.contains("appDelegate()?.openUninstaller(for: url)")
                && appDelegateSource.contains("uninstaller.select(appURL: appURL, trashMove: trashMove) || (trashMove == nil && uninstaller.isRemoving)"),
               "the uninstall row still opens the page on a removal already running")
        suite.expect(commandBarServiceSource.contains("UninstallerSupport.acceptedApplicationIDs(apps)")
                && commandBarServiceSource.contains("uninstallable: uninstallableAppIDs"),
               "the uninstall browse lists only the apps the background scan saw the uninstaller accept")
        suite.expect(commandBarServiceSource.range(
                of: #"installedApplications\(\s*includeSystemApplications: true,\s*includeBundledApplications: true,"#,
                options: .regularExpression) != nil,
               "the bar's app scan lists the apps other apps ship, such as Xcode's tools")
        let uninstallCatalogSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift",
            encoding: .utf8)) ?? ""
        suite.expect(uninstallCatalogSource.contains("uninstallable.contains($0.id)")
                && uninstallCatalogSource.contains("UninstallerSupport.selection(for: url) != nil"),
               "the uninstall browse and the Finder selection row offer only apps the uninstaller will take")
        let asciiSettingsSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/CommandBarSettings.swift",
            encoding: .utf8)) ?? ""
        suite.expect(asciiSettingsSource.contains("DefaultsKey.commandBarASCIILayoutEnabled"),
               "the ASCII layout switch has its own settings row")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarASCIILayoutEnabled] as? Bool == false,
               "the ASCII layout switch ships off: the bar starts on whatever layout is already up")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarASCIILayoutEnabled),
               "the ASCII layout switch is configuration, so it travels with an exported setup")
        suite.expect(SettingsBackupSupport.valueLooksRight(DefaultsKey.commandBarASCIILayoutEnabled, true)
                && !SettingsBackupSupport.valueLooksRight(DefaultsKey.commandBarASCIILayoutEnabled, "yes"),
               "a restored ASCII layout switch has to be a switch, not text that looks like one")
        let superKeySource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/SuperKey/SuperKeyService.swift",
            encoding: .utf8)) ?? ""
        suite.expect(superKeySource.contains("InputSourceSelection.selectableInputSources()"),
               "the Super key cycle shares the TIS plumbing instead of its own copy")

        // MARK: The Mac's own Settings panes
        let openablePane: [String: Any] = [
            "EXAppExtensionAttributes": [
                "SettingsExtensionAttributes": [
                    "allowsXAppleSystemPreferencesURLScheme": true,
                    "legacyPrefPaneBundleName": "Legacy.prefPane",
                ],
            ],
        ]
        suite.expect(CommandBarSystemSettingsSupport.isOpenablePane(info: openablePane),
               "a pane that answers to the system settings address is one the bar can open")
        suite.expect(!CommandBarSystemSettingsSupport.isOpenablePane(info: [
            "EXAppExtensionAttributes": [
                "SettingsExtensionAttributes": ["allowsXAppleSystemPreferencesURLScheme": false],
            ],
        ]) && !CommandBarSystemSettingsSupport.isOpenablePane(info: ["CFBundleName": "Thumbnails"]),
               "a thumbnailer, and a pane with no address, are not rows")
        suite.expect(CommandBarSystemSettingsSupport.legacyPaneName(info: openablePane)
                == "Legacy.prefPane"
                && CommandBarSystemSettingsSupport.legacyPaneName(info: ["a": 1]) == nil,
               "the older pane is followed only where the newer one names it")
        suite.expect(CommandBarSystemSettingsSupport.paneName(localizedDisplayName: "Coverage & Support",
                                                        displayName: "CoveragePane_Internal",
                                                        bundleName: "Coverage",
                                                        fileName: "CoverageSettings.appex")
                == "Coverage & Support",
               "a pane is called what System Settings calls it")
        suite.expect(CommandBarSystemSettingsSupport.paneName(localizedDisplayName: nil,
                                                        displayName: "  ",
                                                        bundleName: nil,
                                                        fileName: "VPN.appex") == "VPN",
               "a pane that declares no name at all still gets one")
        // Every pane names its own groups, so all of them are read, in a fixed
        // order: one Mac and the next must produce the same words.
        suite.expect(CommandBarSystemSettingsSupport.keywords(fromSearchTerms: [
            "bSection": ["localizableStrings": [["title": "Brillo", "index": "aclarar, atenuar"]]],
            "aSection": ["localizableStrings": [["title": "Alinear", "index": "espejo,  , Alinear"]]],
        ]) == "Alinear espejo Brillo aclarar atenuar",
               "the words a pane answers to are read from every group and never repeat")
        suite.expect(CommandBarSystemSettingsSupport.keywords(fromSearchTerms: ["Main": "not a group"])
                .isEmpty,
               "a search index in a shape nobody recognizes is no words, not a crash")
        suite.expect(CommandBarSystemSettingsSupport.keywords(fromSearchTerms: [
            "a": ["localizableStrings": [["title": "one", "index": "two, three"]]],
        ], limit: 2) == "one two",
               "one pane never contributes more words than the ranking can use")
        let longPaneTerms = (1...45).map { ["title": "term\($0)", "index": ""] }
        suite.expect(CommandBarSystemSettingsSupport.keywords(fromSearchTerms: [
            "Main": ["localizableStrings": longPaneTerms],
        ]).contains("term45"),
               "important terms beyond the old forty-word cutoff remain searchable")
        suite.expect(Set(AppLanguage.allCases.map(CommandBarSystemSettingsSupport.resourceFolder)).count
                == AppLanguage.allCases.count,
               "each language reads its own words, so no two share a folder")

        suite.expect(CommandBarPreferences.source(ofRowID: "app.x") == .apps
                && CommandBarPreferences.source(ofRowID: "menu.1.Bold") == .menus
                && CommandBarPreferences.source(ofRowID: "folder./tmp") == .folders
                && CommandBarPreferences.source(ofRowID: "macsettings.com.apple.Sound-Settings.extension")
                    == .macSettings
                && CommandBarPreferences.source(ofRowID: "settings.general") == .settingsPages
                && CommandBarPreferences.source(ofRowID: "action.screenshot") == .actions
                && CommandBarPreferences.source(ofRowID: "action.recentCaptures") == .actions
                && CommandBarPreferences.emojiBrowserRowID == "emoji.browse"
                && CommandBarPreferences.source(ofRowID: CommandBarPreferences.emojiBrowserRowID)
                    == .emoji,
               "every row knows which source it came from")
        suite.expect(CommandBarPreferences.isEnabled(.folders, disabledRaw: "folders,emoji") == false
                && CommandBarPreferences.isEnabled(.apps, disabledRaw: "folders,emoji") == true
                && CommandBarPreferences.isEnabled(.actions, disabledRaw: "actions") == true,
               "a switched off source stays off, and actions never can be")
        suite.expect(CommandBarPreferences.storageValue(for: [.emoji, .folders, .actions])
                == "emoji,folders",
               "the disabled list writes the same way every time")
        suite.expect(CommandBarPreferences.disabledSources(from: "folders, nonsense ,emoji")
                == Set([.folders, .emoji]),
               "an unknown source id is dropped instead of corrupting the set")

        var barAliases = CommandBarPreferences.settingAlias("codex", for: "app./Applications/Chat.app",
                                                            in: [:])
        suite.expect(barAliases["app./Applications/Chat.app"] == "codex", "a row takes the name it was given")
        suite.expect(CommandBarPreferences.aliasMatches("codex", query: "codex")
                && CommandBarPreferences.aliasMatches("codex", query: "cod")
                && !CommandBarPreferences.aliasMatches("codex", query: "codexx"),
               "the name matches whole or as it is being typed, never beyond it")
        suite.expect(CommandBarPreferences.aliasMatches("meu chat codex", query: "codex"),
               "several words all find the same row")
        suite.expect(CommandBarPreferences.aliasMatches("Códex", query: "codex"),
               "accents in a name never break it")
        barAliases = CommandBarPreferences.settingAlias("  ", for: "app./Applications/Chat.app",
                                                        in: barAliases)
        suite.expect(barAliases.isEmpty, "clearing the field removes the name")
        suite.expect(CommandBarPreferences.decodeAliases(
                CommandBarPreferences.encodeAliases(["a": "one", "b": "two"])) == ["a": "one", "b": "two"],
               "names survive the round trip")
        suite.expect(CommandBarPreferences.decodeAliases("not json").isEmpty,
               "a corrupt name list decodes as none")
        suite.expect(CommandBarPreferences.acceptsAlias(rowID: "app.x")
                && !CommandBarPreferences.acceptsAlias(rowID: "menu.1.Bold")
                && !CommandBarPreferences.acceptsAlias(rowID: "window.4")
                && !CommandBarPreferences.acceptsAlias(rowID: "clipboard.abc")
                && !CommandBarPreferences.acceptsAlias(rowID: "uninstall.x"),
               "only rows that are the same thing tomorrow can be named")
        suite.expect(!CommandBarPreferences.acceptsPin(rowID: "uninstall.x")
                && !CommandBarPreferences.acceptsPin(rowID: "menu.1.Bold")
                && CommandBarPreferences.acceptsPin(rowID: "app.x"),
               "an uninstall row is offered fresh each time, so it cannot be pinned")

        var barPins = CommandBarPreferences.togglingPin("action.screenshot", in: [])
        barPins = CommandBarPreferences.togglingPin("app.chat", in: barPins)
        suite.expect(barPins == ["action.screenshot", "app.chat"], "pins keep the order they were made in")
        suite.expect(CommandBarPreferences.togglingPin("action.screenshot", in: barPins) == ["app.chat"],
               "the same gesture unpins")
        suite.expect(CommandBarPreferences.leadingPins(["app.chat", "app.gone"],
                                                 available: ["app.chat", "action.a"])
                == ["app.chat"],
               "the empty bar leads with the pins that still exist")
        suite.expect(CommandBarPreferences.listedPins(
                    ["action.cleaningMode", "app.chat", "settings.cleaningMode"],
                    present: ["app.chat"])
                == ["app.chat"],
               "an uninstalled feature is not listed as a pin")
        suite.expect(CommandBarPreferences.listedPins(
                    ["action.cleaningMode", "app.gone"],
                    present: ["action.cleaningMode"])
                == ["action.cleaningMode", "app.gone"],
               "an app that left this Mac still appears so its pin can be removed")
        suite.expect(CommandBarPreferences.pinTieBreak < 700,
               "a pin breaks a tie and never jumps over a better match")
        suite.expect(CommandBarPreferences.aliasHit("codex", query: "codex") == .exact
                && CommandBarPreferences.aliasHit("codex", query: "cod") == .prefix
                && CommandBarPreferences.aliasHit("codex", query: "zzz") == nil,
               "a finished name outranks one still being typed")
        suite.expect(CommandBarPreferences.AliasHit.exact.rawValue > 1200
                && CommandBarPreferences.AliasHit.prefix.rawValue > 900,
               "the name the person gave beats the app's own title")
        suite.expect(CommandBarPreferences.rowUsingAlias("codex", in: ["app.a": "codex"], excluding: "app.b")
                == "app.a",
               "a name already taken is reported instead of being stolen")
        suite.expect(CommandBarPreferences.rowUsingAlias("codex", in: ["app.a": "codex"], excluding: "app.a")
                == nil,
               "renaming a row never conflicts with itself")
        var barHidden = CommandBarPreferences.togglingHidden("app.x", in: [])
        suite.expect(barHidden == ["app.x"], "a row can be told never to show")
        barHidden = CommandBarPreferences.togglingHidden("app.x", in: barHidden)
        suite.expect(barHidden.isEmpty, "and told to come back")
        suite.expect(CommandBarPreferences.decodeHidden(
                CommandBarPreferences.encodeHidden(["b", "a"])) == ["a", "b"],
               "hidden rows survive the round trip")
        suite.expect(CommandBarPreferences.decodePins(CommandBarPreferences.encodePins(["a", "b"])) == ["a", "b"]
                && CommandBarPreferences.decodePins("a\na\n\nb") == ["a", "b"],
               "pins survive the round trip and never repeat")
        let positionOffset = CGSize(width: -24.4, height: 80.6)
        suite.expect(CommandBarPreferences.decodePositionOffset(
            CommandBarPreferences.encodePositionOffset(positionOffset))
            == CGSize(width: -24, height: 81),
               "the command bar position offset survives a rounded round trip")
        for invalidOffset in ["", "12", "12,", "12,nope", "12,nope,20", "nan,1", "inf,1"] {
            suite.expect(CommandBarPreferences.decodePositionOffset(invalidOffset) == .zero,
                   "an invalid command bar position offset is ignored (\(invalidOffset))")
        }
        suite.expect(CommandBarPreferences.encodePositionOffset(.zero).isEmpty
                && CommandBarPreferences.encodePositionOffset(
                    CGSize(width: CGFloat.infinity, height: 1)).isEmpty,
               "an empty or non-finite command bar position offset is not stored")
        let commandBarScreen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let commandBarSize = CGSize(width: 560, height: 380)
        let upperRight = CommandBarPreferences.clampedPanelOrigin(
            size: commandBarSize, in: commandBarScreen,
            offset: CGSize(width: 10_000, height: 10_000))
        let lowerLeft = CommandBarPreferences.clampedPanelOrigin(
            size: commandBarSize, in: commandBarScreen,
            offset: CGSize(width: -10_000, height: -10_000))
        suite.expect(upperRight == CGPoint(x: -576, y: 504)
                && lowerLeft == CGPoint(x: -1424, y: 16),
               "the command bar stays fully inside a screen on both axes")

        // MARK: Command bar color conversion

        for (input, expected) in [
            ("#a2b3b4 to rgb", "rgb(162, 179, 180)"),
            ("#A2B3B4 in HSL", "hsl(183, 11%, 67%)"),
            ("rgb(0, 188, 125) to hex", "#00BC7D"),
            ("rgb(255 0 0) as hsl", "hsl(0, 100%, 50%)"),
            ("hsl(120, 100%, 25%) to rgb", "rgb(0, 128, 0)"),
            ("#fff to rgba", "rgba(255, 255, 255, 1)"),
            ("#fff to hsla", "hsla(0, 0%, 100%, 1)"),
            ("rgba(255, 0, 0, 0.5) to hex", "#FF000080"),
            ("#00000080 to rgb", "rgba(0, 0, 0, 0.502)"),
            ("hsla(0, 100%, 50%, 25%) to hsl", "hsla(0, 100%, 50%, 0.25)"),
            ("#f80 nach rgb", "rgb(255, 136, 0)"),
            ("#336699 to swift", "Color(red: 0.200, green: 0.400, blue: 0.600)"),
            ("rgba(255, 0, 0, 0.5) to SwiftUI", "Color(red: 1.000, green: 0.000, blue: 0.000, opacity: 0.500)"),
            ("Color(red: 0.200, green: 0.400, blue: 0.600) to hex", "#336699"),
            ("Color(red: 1.000, green: 0.000, blue: 0.000, opacity: 0.500) to rgb", "rgba(255, 0, 0, 0.5)"),
            ("Color(red:0.2,green:0.4,blue:0.6) to hex", "#336699"),
            ("#00000001 to rgba", "rgba(0, 0, 0, 0.004)"),
            ("#000000fe to rgba", "rgba(0, 0, 0, 0.996)"),
        ] {
            suite.expect(CommandBarColors.convert(input)?.formatted == expected,
                         "\(input) converts to \(expected), got \(String(describing: CommandBarColors.convert(input)?.formatted))")
        }
        for input in ["#a2b3b4", "#a2b3b4 to", "#a2b3b4 rgb", "#a2b3b4 to cmyk", "a2b3b4 to rgb",
                      "brand #a2b3b4 to rgb", "rgb(300, 0, 0) to hex", "5 km to mi",
                      String(repeating: " ", count: 110) + "#fff to rgb"] {
            suite.expect(CommandBarColors.convert(input) == nil,
                         "\(input.debugDescription) is not a color conversion")
        }
        let alphaLosses = (0...255).flatMap { byte in
            let hex = String(format: "#336699%02X", byte)
            return ["rgba", "hsla", "swift"].compactMap { target -> String? in
                let there = CommandBarColors.convert(hex + " to " + target)?.formatted
                let back = there.flatMap { CommandBarColors.convert($0 + " to hex")?.formatted }
                // An opaque color comes back without the alpha pair.
                let expected = byte == 255 ? "#336699" : hex
                return back == expected ? nil : "\(hex) → \(there ?? "nil") → \(back ?? "nil")"
            }
        }
        suite.expect(alphaLosses.isEmpty,
                     "every 8-bit alpha survives a trip through rgba, hsla and SwiftUI back to hex: \(alphaLosses.prefix(4))")
        suite.expect(ColorValue.string(red: 1, green: 0, blue: 0, format: .hex) == "#FF0000"
                     && ColorValue.string(red: 1, green: 0, blue: 0, alpha: 0.5, format: .swiftui)
                        == "Color(red: 1.000, green: 0.000, blue: 0.000, opacity: 0.500)",
                     "alpha is written only when asked for")
        suite.expect(CommandBarSearch.colorPreviewIndex(rowTitles: [], query: "#2139") == 0
                     && CommandBarSearch.colorPreviewIndex(rowTitles: ["Safari", "Notes"], query: "#cafe") == 0,
                     "a color typed on its own leads when nothing on the list spells it")
        suite.expect(CommandBarSearch.colorPreviewIndex(rowTitles: ["Fix #2139 crash"], query: "#2139") == 1
                     && CommandBarSearch.colorPreviewIndex(rowTitles: ["#CAFE"], query: "#cafe") == 1,
                     "a row that spells the typed color keeps Return, the swatch sits under it")

        // MARK: Command bar unit conversion

        func units(_ input: String, decimal: String = ".", grouping: String = ",",
                   locale: Locale = Locale(identifier: "en_US")) -> String? {
            calculate(input, decimal: decimal, grouping: grouping, locale: locale)?.formatted
        }
        func unitValue(_ input: String, decimal: String = ".", grouping: String = ",",
                       locale: Locale = Locale(identifier: "en_US")) -> Double? {
            calculate(input, decimal: decimal, grouping: grouping, locale: locale)?.value
        }
        func calculatorNumbers(_ text: String?) -> [Double] {
            (text ?? "").split(whereSeparator: { !"0123456789.,-".contains($0) })
                .compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        }
        func expectSplit(_ input: String, _ numbers: [Double], units expectedUnits: [String]) {
            let result = calculate(input)
            let actualNumbers = calculatorNumbers(result?.formatted)
            let matchesNumbers = actualNumbers.count == numbers.count
                && zip(actualNumbers, numbers).allSatisfy { abs($0 - $1) < 1e-7 }
            let matchesUnits = expectedUnits.allSatisfy {
                result?.formatted.localizedCaseInsensitiveContains($0) == true
            }
            suite.expect(matchesNumbers && matchesUnits,
                         "\(input) shows \(numbers) and \(expectedUnits), got \(result?.formatted ?? "nil")")
        }

        // The calculator owns arithmetic, unit conversion and rates in one
        // parse, so these assert displayed-unit values rather than a second
        // conversion API's independent result.
        let conversions: [(String, Double)] = [
            ("5feet + 1m", 2.524),
            ("10kg + 500g", 10_500),
            ("1kg + 500g + 2lb", 5.306_933_932),
            ("10kg + 500g to lb", 23.148_537_52),
            ("5 feet 3 inches to ft", 5.25),
            ("5 feet 3 inches to cm", 160.02),
            ("5ft3in to cm", 160.02), ("5ft 3in to cm", 160.02),
            ("5ft3 to cm", 160.02), ("5ft3 in cm", 160.02),
            ("5ft3 inches to cm", 160.02), ("5ft3″ to cm", 160.02),
            ("5ft3.5in to cm", 161.29), ("-5ft3in to cm", -160.02),
            ("5ft2in to cm", 157.48), ("5ft4in to cm", 162.56),
            ("5ft3 to liters", 141.584_232_96), ("5ft3 in in3", 8640),
            ("5ft³ to liters", 141.584_232_96), ("5 cubic feet to liters", 141.584_232_96),
            ("5ft² to m2", 0.464_515_2), ("5 square feet to m²", 0.464_515_2),
            ("5ft3/h to L/min", 2.359_737_216),
            ("1ft3 / 5ft3in to ft²", 1 / 5.25),
            ("5ft3in * 1 sqft to ft3", 5.25),
            ("1ft + 5ft3 to cm", 190.5), ("1ft + 5ft 3 to cm", 190.5),
            ("1ft3 / 2 in * 5ft3in to ft3", 31.5), ("1ft3 / 2in * 5ft3in to ft3", 31.5),
            ("5ft3in / 1ft3 to ft/ft3", 5.25), ("5ft3 / 4 in to cm", 154.305),
            ("1hr 30min", 90),
            (#"5/16" in mm"#, 7.9375),
            (#"5 / 16 " in mm"#, 7.9375),
            ("1/2 kg", 0.5),
            ("1 1/2 cups to ml", 360),
            (#"5'10" in cm"#, 177.8),
            ("56/7 fl oz in ml", 236.588_236_5),
            ("56 / 7 fl oz in ml", 236.588_236_5),
            ("(56/7) fl oz in ml", 236.588_236_5),
            ("5m * 4m", 20),
            ("2m * 3m * 4m to l", 24_000),
            ("sqrt(25m2)", 5),
            ("100km / 2h to km/h", 50),
            ("90km/h * 20min to km", 30),
            ("60 mph * 2.5 hours", 150),
            ("1GB / 100mbps to s", 80),
            ("1500w * 2h to kwh", 3),
            ("1 / 20ms to hz", 50),
            ("1/20ms to hz", 50),
            ("1 / 20 ms to Hz", 50), ("1/(20 ms) to Hz", 50),
            ("2 / 20 ms in Hz", 100), ("2 / 20 ms to s", 0.0001),
            ("0 / 20 ms to Hz", 0), ("8 / 2 / 4 ms to Hz", 1000),
            ("2^4 / 2 s to Hz", 8), ("1 / 20 ms + 1 / 40 ms to Hz", 75),
            ("1/2 L/100km to km/L", 200),
            ("2kg / 4m3", 0.5),
            ("1kg/m3 to g/cm3", 0.001),
            ("how many feet in a mile", 5_280),
            ("cm in 5 inches", 12.7),
            ("5 m to in in cm", 500),
            ("convert 5 km into miles", 3.106_855_961),
            ("10l / 2min to l/min", 5),
            ("10 km/h to min/km", 6),
            ("10 km/h in min/km", 6),
            ("5 ft - 1 in to in", 59),
            ("(2 m + 3 m) * 2 to cm", 1000),
            ("round(1.6 cm)", 2), ("floor(1.6 cm)", 1), ("ceil(1.6 cm)", 2),
            ("floor(29 cm)", 29), ("min(1 m; 90 cm) to cm", 90), ("sqrt(1 ha) to m", 100),
            ("abs(-20 °C) to °C", 20),
            ("2 m / 100 cm", 2), ("1 kPa * 1 m3 to kJ", 1),
            ("0°C to °F", 32), ("-40 °f to °c", -40), ("100 °F to °C", 37.77777778),
            ("273.15 K to °C", 0), ("273.15K to c", 0), ("180° to rad", Double.pi),
            ("1 A to A", 1), ("３ ｋｇ ｔｏ ｇ", 3000), ("2 k\u{200B}g to g", 2000),
            ("1 mL to µL", 1000), ("1000 µL to mL", 1),
            ("1 mWh to Wh", 0.001), ("1 MWh to Wh", 1_000_000),
            ("1 mJ to J", 0.001), ("1 MJ to J", 1_000_000),
            ("1 mPa to Pa", 0.001), ("1 MPa to Pa", 1_000_000),
            ("1 mHz to Hz", 0.001), ("1 MHz to Hz", 1_000_000),
            ("1 mΩ to ohm", 0.001), ("1 MΩ to ohm", 1_000_000),
            ("1 MB to bits", 8_000_000), ("1 Mb to bits", 1_000_000),
            ("1 gb to mb", 1000), ("1 MBps to Mbps", 8),
            ("1 kg / 1 m / 1 s / 1 s to Pa", 1),
            ("1 cup to mL", 240), ("1 xícara para mL", 240),
            ("1 metric cup to mL", 250), ("1 US cup to mL", 236.5882365),
        ]
        for (query, expected) in conversions {
            let result = calculate(query)
            let tolerance = max(1.0, abs(expected)) * 1e-8
            suite.expect(result?.value.map { abs($0 - expected) <= tolerance } == true,
                         "\(query) should be \(expected), got \(result?.formatted ?? "nil")")
        }

        for connector in ["to", "in", "into", "as", "em", "para", "pra", "en", "a",
                          "nach", "zu", "à", "su", "->", ">", "→"] {
            suite.expect(unitValue("2 kg \(connector) g") == 2000, "conversion through \(connector)")
            suite.expect(unitValue("2 KG \(connector.uppercased()) G") == 2000,
                         "uppercase conversion through \(connector.uppercased())")
        }
        suite.expect(unitValue("2 A A mA") == 2000 && unitValue("2 mA A A") == 0.002,
                     "A is an ampere at either end and a connector between units")
        suite.expect(unitValue("2A in mA") == 2000, "A attached to the source number means amperes")
        for query in ["5 ft 11 in A cm", "5 ft 11 A cm"] {
            suite.expect(unitValue(query) == 180.34, "\(query) converts feet and inches to centimeters")
        }
        suite.expect(unitValue("1 kg 2 A g") == 1002, "a spaced A converts kilograms and grams")
        for query in ["2 kg ampere g", "2 KG A m", "5 ft 12 A cm", "5 ft 11A cm", "1 kg 2A g"] {
            suite.expect(calculate(query) == nil, "\(query) stays a search")
        }
        for query in ["1 cm + 1", "1 kg + 1 m", "1 kg / 1 m * 1 s * 1 s to Pa",
                      "20 °C * 2", "1 kg in 2 kg", "20 ms to Hz", "1 / 0 ms to Hz"] {
            suite.expect(calculate(query) == nil, "an incompatible or ambiguous operation stays a search: \(query)")
        }
        suite.expect(units("1 mL to µL")?.hasSuffix("µL") == true,
                     "microliters carry the requested unit on screen and when copied")
        for name in ["fathom", "furlong", "au", "acre", "c", "f", "ul", "sqft",
                     "kbit", "mbit", "gbit", "tbit", "farad", "tesla", "henry", "siemens"] {
            let result = calculate("2 \(name) to \(name)")
            let reused = result?.reusableExpression.flatMap { unitValue("\($0) to \(name)") }
            suite.expect(reused == 2, "Tab preserves the identity of \(name)")
        }
        for (input, continuation, expected) in [
            ("3 / (2 kg)", " * 4 kg", 6.0),
            ("2 tesla * 3 m", " / (3 m) to tesla", 2),
            ("-1 in to in", " to cm", -2.54),
            ("10 km/h to min/km", " * 2 km to min", 12),
        ] {
            let reused = calculate(input)?.reusableExpression
            suite.expect(reused.flatMap { unitValue($0 + continuation) } == expected,
                         "Tab keeps the sign and dimensions to continue \(input)")
        }
        let halvedConsumption = calculate("20 km/L to L/100km")?.reusableExpression.flatMap {
            calculate($0 + " / 2")
        }
        suite.expect(halvedConsumption?.value == 2.5 && halvedConsumption?.formatted == "2.5 L/100km",
                     "dividing a Tab-reused fuel consumption keeps liters per 100 kilometers")
        suite.expect(units("5feet + 1m") == units("2.524 m to m") && unitValue("5feet + 1m") == 2.524,
                     "a mixed-unit sum displays in the right operand's unit")
        if let split = calculate("145 mins to timespan") {
            suite.expect(split.value == nil && split.reusableExpression == nil,
                         "a split answer offers neither a partial numeric value nor a Tab action")
        }
        expectSplit("145 mins to timespan", [2, 25], units: ["hr", "min"])
        expectSplit("1.75 m to feet and inches", [5, 8.897_637_795], units: ["ft", "in"])
        expectSplit("2.5 kg to lb oz", [5, 8.184_904_874], units: ["lb", "oz"])
        expectSplit("100 days to weeks and days", [14, 2], units: ["wk", "d"])
        expectSplit("1m", [3, 3.370_078_74], units: ["ft", "in"])
        expectSplit("1hr", [60], units: ["min"])

        for (input, whole) in [
            ("7 ft to feet and inches", "7 ft to ft"),
            ("-7 ft to feet and inches", "-7 ft to ft"),
            ("53 ft to feet and inches", "53 ft to ft"),
            ("-53 ft to feet and inches", "-53 ft to ft"),
            ("6.9999999999 ft to feet and inches", "7 ft to ft"),
            ("-0.99999999999 h to hours and minutes", "-1 h to h"),
        ] {
            let shown = units(input)
            suite.expect(shown != nil && shown == units(whole),
                         "\(input) should match \(whole), got \(shown ?? "nil")")
        }
        expectSplit("6.99999998 ft to feet and inches", [6, 11.99999976], units: ["ft", "in"])
        expectSplit("7 1/32 ft to feet and inches", [7, 0.375], units: ["ft", "in"])
        let tinyRemainder = calculatorNumbers(units("53.000000000000014 ft to feet and inches"))
        suite.expect(tinyRemainder.count == 2 && tinyRemainder[0] == 53
                     && (1e-13...2e-13).contains(tinyRemainder[1]),
                     "one representable SI step above 53 feet keeps its fractional inches")

        suite.expect(unitValue("100 km to mi").map { abs($0 - 62.1371) < 0.001 } == true,
               "a distance converts")
        suite.expect(unitValue("20 c to f").map { abs($0 - 68) < 0.001 } == true,
               "a temperature converts as an absolute reading, not as a step")
        suite.expect(unitValue("0 c to f").map { abs($0 - 32) < 0.001 } == true,
               "freezing reads as freezing")
        suite.expect(unitValue("5 gb to mb").map { abs($0 - 5000) < 0.001 } == true,
               "storage uses the decimal units it is written with")
        suite.expect(unitValue("1 gib to mib").map { abs($0 - 1024) < 0.001 } == true,
               "and the binary ones when those are written instead")
        suite.expect(unitValue("100km to mi").map { abs($0 - 62.1371) < 0.001 } == true,
               "the number and the unit do not need a space between them")
        suite.expect(unitValue("5 in to cm").map { abs($0 - 12.7) < 0.001 } == true,
               "the word that also means inches is read correctly on both sides")
        for query in ["5ft 11 in cm", "5ft 11in in cm", "5 ft 11 in in cm", "5ft11in to cm",
                      "5 ft 11 in to cm", "5 ft 11 in a cm", "5 feet 11 inches to cm",
                      #"5'11" in cm"#, "5′ 11″ in cm", "5’11” in cm"] {
            suite.expect(unitValue(query).map { abs($0 - 180.34) < 0.001 } == true,
                         "\(query) converts five feet and eleven inches")
        }
        for (query, expected) in [("5' in cm", 152.4), ("5′ in cm", 152.4), ("11in in cm", 27.94),
                                  ("11″ in cm", 27.94), ("-5ft 11in to in", -71), ("-0′6″ to in", -6),
                                  ("5.5ft to in", 66), ("0ft 0in to cm", 0),
                                  ("5 ft 11 in in", 71), ("5 ft 11 in in in", 71),
                                  ("5 ft 11 in in to cm", 180.34)] {
            suite.expect(unitValue(query).map { abs($0 - expected) < 0.001 } == true,
                         "\(query) converts to \(expected)")
        }
        suite.expect(unitValue("5ft3,5in para cm", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR")) == 161.29,
                     "compact feet and fractional inches use the localized decimal separator")
        suite.expect(unitValue("5 pés 11,5 polegadas em cm", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 181.61) < 0.001 } == true,
                     "mixed lengths use the same localized names and decimal parser as single units")
        for query in ["5ft 11in", "5ft 11in cm", "5ft 11in in kg", "5in 11ft in cm", "5m 11 in cm",
                      "5ft 11cm in cm", "5ft 11in 1in in cm", "5ft 11in in cm today",
                      "5.5ft 1in to cm", "5ft -1in to cm", "5ft 12in to cm", "1'003 in cm",
                      "5 ft 12 in in cm", "5 ft 11 in in kg", "5ft3in cm", "5ft3cm to cm",
                      "5.5ft3in to cm", "5ft³ to cm", "5ft3in to liters"] {
            suite.expect(units(query) == nil, "\(query) stays a search")
        }

        // The answer row is written in this Mac's own number format, so the
        // comparison uses the same defaults rather than an explicit test locale.
        let heightTitle = CommandBarCalculator.evaluate("71in in cm")?.formatted
        for query in ["5ft 11 in cm", "5ft 11in in cm", #"5'11" in cm"#] {
            let row = CopyAnswerHost.answerEntry(for: query, bar: englishBar)
            suite.expect(heightTitle != nil && row?.id == "math.result"
                         && row?.isAnswer == true && row?.title == heightTitle,
                         "the Command Bar presents \(query) as the same answer as 71 inches; expected \(heightTitle ?? "nil"), row \(row?.id ?? "nil"): \(row?.title ?? "nil")")
            CopyAnswerHost.Pasteboard.general.accepts = true
            CopyAnswerHost.Pasteboard.general.clearContents()
            row?.run(nil)
            suite.expect(heightTitle != nil && CopyAnswerHost.Pasteboard.general.string == heightTitle,
                          "Return copies the displayed conversion for \(query); expected \(heightTitle ?? "nil"), got \(CopyAnswerHost.Pasteboard.general.string ?? "nil")")
        }
        suite.expect(CopyAnswerHost.answerEntry(for: "5ft 11in cm", bar: englishBar) == nil
                      && CopyAnswerHost.answerEntry(for: "5 in to cm", bar: englishBar)?.id == "math.result",
                     "an attached inch mark cannot replace the connector and standalone inches still convert")
        suite.expect(unitValue("2 h to min").map { abs($0 - 120) < 0.001 } == true,
               "hours become minutes")
        suite.expect(unitValue("1d to hr").map { abs($0 - 24) < 0.001 } == true,
               "days become hours")
        suite.expect(unitValue("2 weeks to days").map { abs($0 - 14) < 0.001 } == true,
               "weeks become days")
        suite.expect(unitValue("1 year to min").map { abs($0 - 525_600) < 0.001 } == true,
               "years become minutes (365 days)")
        suite.expect(unitValue("1 yr to d").map { abs($0 - 365) < 0.001 } == true,
               "abbreviated year becomes days")
        suite.expect(unitValue("3 wk to d").map { abs($0 - 21) < 0.001 } == true,
               "abbreviated week becomes days")
        suite.expect(unitValue("24 h to d").map { abs($0 - 1) < 0.001 } == true,
               "hours become days")
        suite.expect(unitValue("14 d to wk").map { abs($0 - 2) < 0.001 } == true,
               "days become weeks")
        suite.expect(unitValue("365 d to yr").map { abs($0 - 1) < 0.001 } == true,
               "days become years")
        suite.expect(unitValue("2 semanas para dias", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 14) < 0.001 } == true,
               "Portuguese week becomes days")
        suite.expect(unitValue("1 ano para dias", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 365) < 0.001 } == true,
               "Portuguese year becomes days")
        suite.expect(unitValue("365 dias para anos", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 1) < 0.001 } == true,
               "Portuguese days become years")
        suite.expect(unitValue("3 dias para horas", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 72) < 0.001 } == true,
               "Portuguese days become hours")
        suite.expect(units("1d to hr") == units("24 hr to hr") && units("24 hr to d") == "1 d"
                && units("14 d to wk") == "2 wk" && units("1 yr to d") == "365 d"
                && units("365 d to yr") == "1 yr",
               "custom duration units format successfully")
        suite.expect(unitValue("2 wks to days").map { abs($0 - 14) < 0.001 } == true
                && unitValue("14 d to wks").map { abs($0 - 2) < 0.001 } == true
                && unitValue("2 yrs to d").map { abs($0 - 730) < 0.001 } == true
                && unitValue("730 d to yrs").map { abs($0 - 2) < 0.001 } == true,
               "plural abbreviated units wks and yrs convert")
        suite.expect(unitValue("2 weeks in days").map { abs($0 - 14) < 0.001 } == true
                && unitValue("1d → hr").map { abs($0 - 24) < 0.001 } == true,
               "conversion keywords in and arrow work with duration units")
        suite.expect(unitValue("0.5 day to h").map { abs($0 - 12) < 0.001 } == true,
               "fractional day converts")
        suite.expect(unitValue("-1 d to h").map { abs($0 - -24) < 0.001 } == true,
               "negative duration converts")
        suite.expect(unitValue("1 dia to h").map { abs($0 - 24) < 0.001 } == true
                && unitValue("1 week to d").map { abs($0 - 7) < 0.001 } == true
                && unitValue("1 semana to d").map { abs($0 - 7) < 0.001 } == true
                && unitValue("2 years to d").map { abs($0 - 730) < 0.001 } == true
                && unitValue("2 anos to d").map { abs($0 - 730) < 0.001 } == true,
               "singular and plural duration forms convert across languages")
        suite.expect(unitValue("1 kg to lb").map { abs($0 - 2.20462) < 0.001 } == true,
               "mass converts")
        suite.expect(unitValue("1.5 l to ml").map { abs($0 - 1500) < 0.001 } == true,
               "a decimal amount converts")
        suite.expect(units("100 km to kg") == nil, "two different families never meet")
        suite.expect(units("1 day to kg") == nil && units("1 year to m") == nil,
               "duration never converts to mass or length")
        suite.expect(units("100 kilometres to miles") != nil
                && units("100 kilometres to miles") == units("100 kilometers to miles")
                && units("5 centimetres to inches") == units("5 cm to in")
                && units("3 millimetres to inches") == units("3 mm to in")
                && units("500 millilitres to cups") == units("500 ml to cups")
                && units("1 kilometre to miles") == units("1 kilometer to miles")
                && units("1 centimetre to inches") == units("1 cm to in")
                && units("1 millimetre to inches") == units("1 mm to in")
                && units("1 millilitre to cups") == units("1 ml to cups"),
               "British spellings convert like the American ones, as metres and litres already do")
        suite.expect(units("8 fl oz to ml") != nil
                && unitValue("5fl oz in ml").map { abs($0 - 147.8675) < 0.001 } == true
                && units("8 fl oz to ml") == units("8 floz to ml")
                && units("8 fluid ounces to ml") == units("8 floz to ml")
                && units("1 fluid ounce to ml") == units("1 floz to ml")
                && units("236 ml to fl oz") == units("236 ml to floz"),
               "fluid ounces written as two words, the way a bottle prints them, convert")
        suite.expect(units("100 km") == nil, "without the word there is no conversion")
        suite.expect(units("to") == nil && units("in") == nil,
               "the little words alone convert nothing")
        suite.expect(units("safari to dock") == nil, "plain words are not units")
        suite.expect(units("day to night") == nil && units("year to date") == nil
                && units("day to day") == nil && units("week to week") == nil,
               "idiomatic phrases containing duration words are not conversions")
        suite.expect(unitValue("1 wk to hr").map { abs($0 - 168) < 0.001 } == true
                && unitValue("168 hr to wk").map { abs($0 - 1) < 0.001 } == true
                && unitValue("1 d to min").map { abs($0 - 1440) < 0.001 } == true
                && unitValue("1 d to s").map { abs($0 - 86400) < 0.001 } == true
                && unitValue("1 yr to s").map { abs($0 - 31_536_000) < 0.001 } == true,
               "full duration span conversions between seconds, minutes, hours, days, weeks, years")
        suite.expect(unitValue("1,5 dia para horas", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 36) < 0.001 } == true,
               "Portuguese fractional duration converts")
        suite.expect(units("5 xyz to cm") == nil, "an unknown unit is refused, never guessed")
        suite.expect(units("minutes to read the article") == nil,
               "a sentence that happens to contain a unit word stays a search")
        suite.expect(unitValue("1,5 m to cm", decimal: ",", grouping: ".",
                               locale: Locale(identifier: "pt_BR"))
                .map { abs($0 - 150) < 0.001 } == true,
               "a comma decimal converts where that is the custom")

        // A first group of 0 is never thousands, so "0,250" is a quarter where
        // the dot is decimal, while "1,050" still groups.
        let dotDecimalInputs: [(String, Double)] = [
            ("1.5", 150.0), ("1,5", 150.0), ("-1,5", -150.0),
            ("1,500", 150_000.0), ("-123,456", -12_345_600.0),
            ("1,234.5", 123_450.0), ("1.234,5", 123_450.0),
            ("1,234,567", 123_456_700.0),
            ("0,250", 25.0), ("-0,500", -50.0), ("1,050", 105_000.0),
        ]
        let commaDecimalInputs: [(String, Double)] = [
            ("1,5", 150.0), ("1.5", 150.0), ("-1.5", -150.0),
            ("1.500", 150_000.0), ("-123.456", -12_345_600.0),
            ("1.234,5", 123_450.0), ("1,234.5", 123_450.0),
            ("1.234.567", 123_456_700.0),
            ("0.250", 25.0), ("-0.500", -50.0), ("1.050", 105_000.0),
        ]
        // de_CH groups thousands with an apostrophe, pt_PT with a no-break
        // space and fr_FR with a narrow one. There the alternate is whichever
        // of "." and "," is not the decimal, the same as in the calculator.
        for (region, decimal, grouping, inputs) in [
            ("en_US", ".", ",", dotDecimalInputs),
            ("de_CH", ".", "'", dotDecimalInputs),
            ("de_DE", ",", ".", commaDecimalInputs),
            ("pt_PT", ",", "\u{00A0}", commaDecimalInputs),
            ("fr_FR", ",", "\u{202F}", commaDecimalInputs),
        ] {
            for (number, expected) in inputs {
                let converted = unitValue("\(number) m to cm", decimal: decimal, grouping: grouping,
                                          locale: Locale(identifier: "en_US"))
                suite.expect(converted.map { abs($0 - expected) < 0.001 } == true,
                             "unit conversion in \(region) reads \(number) as \(expected) cm")
            }
            for number in ["1,,5", "1..5", "--1", "1-5"] {
                suite.expect(unitValue("\(number) m to cm", decimal: decimal, grouping: grouping) == nil,
                             "unit conversion in \(region) refuses malformed number \(number)")
            }
        }

        // MeasurementFormatter words the unit from the localization data of the
        // macOS it runs on, not from the locale it is handed, so pinning
        // "5 ft 10.87 in" here failed on macOS 15.x with nothing changed
        // (issue #1344). What this file decides is the split into whole feet
        // and leftover inches, and the number format; the words are the
        // system's to choose.
        let unitNumbers: (String?) -> [String] = { text in
            (text ?? "").split(whereSeparator: { !"0123456789.,-".contains($0) })
                .filter { $0.rangeOfCharacter(from: .decimalDigits) != nil }
                .map(String.init)
        }
        suite.expect(unitNumbers(units("180 cm to ft")) == ["5", "10.87"],
               "a length converting to feet keeps precise feet and inches")
        suite.expect(unitNumbers(units("1.75 m to ft")) == ["5", "8.9"],
               "a decimal length keeps its fractional inches")
        suite.expect(unitNumbers(units("6 ft to ft")) == ["6"],
               "a whole number of feet has no leftover inches shown")
        suite.expect(unitNumbers(units("5.9999 ft to ft")) == ["6"],
               "inches that round up to twelve carry into the next whole foot")
        suite.expect(unitNumbers(units("2 cm to ft")) == ["0.0656"],
               "a length below one foot stays precise instead of rounding to inches")
        suite.expect(unitNumbers(units("-180 cm to ft")) == ["-5.91"],
               "a negative length keeps the existing decimal format")
        suite.expect(unitNumbers(units("180 cm to in")) == ["70.87"],
               "converting to inches specifically stays a plain decimal, unaffected by the feet formatting")
        suite.expect(unitNumbers(units("180 cm para pes", decimal: ",", grouping: ".",
                                       locale: Locale(identifier: "pt_BR")))
                == ["5", "10,87"],
               "feet and inches follow the person's number format")

        // The number shown must read back as the answer; a tiny one is not 0.
        let unitShown: (String) -> Double? = { input in
            units(input)?.split(separator: " ").first.flatMap { Double($0) }
        }
        for (input, expected) in [("1 mm to km", 1e-6), ("1 mg to t", 1e-9), ("3 ms to h", 3 / 3_600_000.0)] {
            suite.expect(unitShown(input).map { abs($0 - expected) <= expected * 0.01 } == true,
                         "\(input) shows \(expected), not \(units(input) ?? "nil")")
        }
        suite.expect(unitNumbers(units("0 mm to km")) == ["0"], "zero still reads as plain 0")
        for input in ["32 f to c", "-459.67 f to k", "273.15 k to c"] {
            let numbers = unitNumbers(units(input))
            suite.expect(numbers.count == 1 && numbers.first.flatMap(Double.init) == 0,
                         "\(input) rounds temperature offset noise back to zero, found \(units(input) ?? "nil")")
        }
        suite.expect(unitNumbers(units("0.0001 c to c")) == ["0.0001"],
                     "small temperatures retain their existing four-decimal precision")

        do {
            let completion = CopyAnswerHost.Completion()
            let input = "50 cm + 50 cm to m"
            let row = CopyAnswerHost.answerEntry(for: input, bar: englishBar)
            let reusable = row?.reusableExpression
            suite.expect(reusable.flatMap { CommandBarCalculator.evaluate($0 + " to cm")?.value } == 100,
                         "the answer row supplies a reusable measurement with its unit")
            suite.expect(CopyAnswerHost.answerEntry(for: input, bar: englishBar, enabled: false) == nil
                         && CopyAnswerHost.answerEntry(for: "1password", bar: englishBar) == nil,
                         "a disabled calculator and an app search leave the result list to search")

            _ = NSApplication.shared
            let frame = NSRect(x: 0, y: 0, width: 300, height: 40)
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            let editor = NSTextView(frame: frame)
            editor.allowsUndo = true
            panel.contentView = editor
            panel.makeFirstResponder(editor)
            editor.string = input
            completion.panel = panel
            completion.selectedEntry = row
            completion.query = input
            completion.completeSelection()
            suite.expect(reusable != nil && completion.query == reusable && editor.string == reusable
                         && editor.selectedRange().location == (editor.string as NSString).length,
                         "Tab replaces the field with this row's expression and leaves the caret at the end")
            editor.undoManager?.undo()
            suite.expect(editor.string == input, "one native undo restores the calculation after Tab")

            for query in [input, "145 mins to timespan", "#fff to rgb"] {
                let answer = CopyAnswerHost.answerEntry(for: query, bar: englishBar)
                CopyAnswerHost.Pasteboard.general.accepts = true
                CopyAnswerHost.Pasteboard.general.clearContents()
                answer?.run(nil)
                suite.expect(answer != nil && CopyAnswerHost.Pasteboard.general.string == answer?.title,
                             "Return copies the whole displayed answer for \(query)")
                if query != input {
                    completion.selectedEntry = answer
                    completion.query = query
                    completion.completeSelection()
                    suite.expect(answer?.reusableExpression == nil && completion.query == query,
                                 "Tab leaves the field alone when \(query) has no reusable expression")
                }
            }
            completion.selectedEntry = searchRow("app.safari", "Safari")
            completion.query = "saf"
            completion.completeSelection()
            suite.expect(completion.query == "Safari" && completion.queryBeforeCompletion == "saf",
                         "Tab still completes a selected search result and remembers what was typed")
            completion.mode = .actions
            completion.selectedEntry = row
            completion.query = input
            completion.completeSelection()
            suite.expect(completion.query == input, "Tab cannot replace the field from the actions list")
        }

        // MARK: Command bar emoji

        suite.expect(CommandBarEmoji.emoji.count > 1_000, "the searchable Unicode emoji set is there")
        suite.expect(CommandBarEmoji.emoji.allSatisfy { !$0.name.isEmpty && !$0.character.isEmpty },
               "every emoji carries the words that find it")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "😂" && $0.name == "face with tears of joy"
                && $0.keywords.contains("haha") && $0.keywords.contains("roflmao")
        }, "chat vocabulary finds laughter the way mainstream pickers do")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "🤷" && $0.keywords.contains("idk")
                && $0.keywords.contains("whatever")
        }, "conversational aliases find common reactions")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "🙏" && $0.keywords.contains("appreciate")
                && $0.keywords.contains("thx")
        }, "chat shorthand and intent find emoji, not only literal gestures")
        suite.expect(CommandBarEmoji.emoji.contains { $0.name.contains("heart") },
               "the ones people look for by feeling are findable")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "💀" && $0.name == "skull" && $0.keywords.contains("dead")
        }, "common emoji answer to both Unicode names and human aliases")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "🖥️" && $0.identity == "🖥"
        }, "emoji presentation does not change a popular row's stored identity")
        suite.expect(CommandBarEmoji.emoji.contains {
            $0.character == "❤️" && $0.identity == "❤️"
        }, "an existing selector remains part of its original row identity")
        let emojiCharacters = Set(CommandBarEmoji.emoji.map(\.character))
        suite.expect(["©️", "™️", "✂️"].allSatisfy(emojiCharacters.contains),
               "text-default emoji get the selector that displays them as emoji")
        suite.expect(["🌤️", "🌧️", "⛈️", "🗺️", "🖥️", "🖱️", "🖨️", "🛠️"].allSatisfy {
            emojiCharacters.contains($0) && $0.unicodeScalars.last?.value == 0xFE0F
        }, "popular text-default emoji keep their emoji presentation selector")
        suite.expect(["#️", "*️", "0️", "9️", "🏻", "🇦", "🦰", "🦱", "🦲", "🦳"].allSatisfy {
            !emojiCharacters.contains($0)
        }, "incomplete emoji sequence components are not offered alone")
        suite.expect(CommandBarEmoji.emoji.first?.character == "😀",
               "popular emoji keep a predictable lead over the Unicode long tail")
        suite.expect(emojiCharacters.count == CommandBarEmoji.emoji.count,
               "no emoji is offered twice")

        // MARK: Skin tones

        suite.expect(CommandBarEmoji.SkinTone.allCases.count == 6
                && CommandBarEmoji.SkinTone.none.modifier == nil
                && CommandBarEmoji.SkinTone.allCases.dropFirst().allSatisfy {
                    $0.modifier?.properties.isEmojiModifier == true
                },
               "the yellow default and the five tones Unicode defines, and nothing else")
        suite.expect(CommandBarEmoji.acceptsSkinTone("👍") && CommandBarEmoji.acceptsSkinTone("☝️"),
               "a hand takes a tone whether or not it carries a presentation selector")
        suite.expect(!CommandBarEmoji.acceptsSkinTone("😀") && !CommandBarEmoji.acceptsSkinTone("🍕")
                && !CommandBarEmoji.acceptsSkinTone("🤷\u{200D}♀️"),
               "a face, an object and a sequence are all left alone")
        suite.expect(CommandBarEmoji.applying(.medium, to: "👍") == "👍\u{1F3FD}",
               "a tone is the modifier appended to the emoji")
        suite.expect(CommandBarEmoji.applying(.medium, to: "☝️") == "\u{261D}\u{1F3FD}",
               "the presentation selector goes with the tone, which already implies it")
        suite.expect(CommandBarEmoji.SkinTone.allCases.allSatisfy {
            CommandBarEmoji.applying($0, to: "☝️").count == 1
        }, "every tone of an emoji is still one character to type and to delete")
        suite.expect(CommandBarEmoji.applying(.none, to: "👍") == "👍"
                && CommandBarEmoji.applying(.dark, to: "🍕") == "🍕",
               "the default and an emoji with no tone to give are returned untouched")
        suite.expect(Set(CommandBarEmoji.SkinTone.allCases.map(\.swatch)).count
                == CommandBarEmoji.SkinTone.allCases.count,
               "the picker shows a different hand for every tone it offers")
        suite.expect(CommandBarEmoji.emoji.contains { CommandBarEmoji.acceptsSkinTone($0.character) }
                && CommandBarEmoji.emoji.contains { !CommandBarEmoji.acceptsSkinTone($0.character) },
               "the offered set has emoji that take a tone and emoji that do not")
        suite.expect(CommandBarPreferences.skinTone(from: "") == CommandBarEmoji.SkinTone.none
                && CommandBarPreferences.skinTone(from: "dark") == CommandBarEmoji.SkinTone.dark
                && CommandBarPreferences.skinTone(from: "mauve") == CommandBarEmoji.SkinTone.none,
               "a tone survives storage, and one this version does not know reads as the default")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarEmojiSkinTone] as? String == "",
               "emoji ship in the tone Unicode gives them until the person says otherwise")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarEmojiSkinTone),
               "the chosen tone is configuration, so it travels with an exported setup")
        suite.expect(CommandBarPreferences.emojiIdentity(
            fromRowID: CommandBarPreferences.emojiRowID(identity: "👍")) == "👍",
               "the emoji comes back out of the id its row is stored under")
        suite.expect(CommandBarEmoji.SkinTone.allCases.filter { $0 != .none }.allSatisfy {
            CommandBarEmoji.applying($0, to: "👍") != "👍"
        }, "every tone changes the character, so an id carrying one would move with it")
        suite.expect(CommandBarPreferences.emojiIdentity(fromRowID: "app.finder") == nil
                && CommandBarPreferences.emojiIdentity(fromRowID: "emoji.") == nil,
               "a row of another kind, and an id with no emoji left in it, answer with nothing")
        let catalogSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarCatalog.swift",
            encoding: .utf8)) ?? ""
        suite.expect(catalogSource.contains(
            "CommandBarPreferences.emojiRowID(identity: emoji.identity)"),
               "the emoji rows take their id from the seam above, not from the toned character")
        suite.expect(CommandBarSearch.emojiQuery(from: "fire") == nil,
               "an ordinary search never opens the emoji index")
        suite.expect(CommandBarSearch.emojiQuery(from: ":fire") == "fire"
                && CommandBarSearch.emojiQuery(from: "  : heart  ") == "heart",
               "a leading colon scopes the search and stays out of the emoji query")
        suite.expect(CommandBarSearch.emojiQuery(from: ":") == "",
               "a colon by itself opens the emoji index for browsing")

        // MARK: Command bar highlighting

        suite.expect(CommandBarSearch.highlightOffsets(title: "Screen brightness", query: "bright")
                == Set(7..<13),
               "the matched word is marked where it really is")
        suite.expect(CommandBarSearch.highlightOffsets(title: "Brilho da tela", query: "brilho tela")
                == Set(0..<6).union(Set(10..<14)),
               "every token gets its own mark")
        suite.expect(CommandBarSearch.highlightOffsets(title: "Reunião com João", query: "reuniao")
                == Set(0..<7),
               "accents do not shift the marks")
        suite.expect(CommandBarSearch.highlightOffsets(title: "Settings", query: "brlho").isEmpty,
               "a typo rescue marks nothing rather than guessing")
        suite.expect(CommandBarSearch.highlightOffsets(title: "Empty the Trash", query: "trash")
                == Set(10..<15),
               "the mark lands on the word, not on the first letters that repeat")
        suite.expect(CommandBarSearch.highlightOffsets(title: "Anything", query: "").isEmpty,
               "nothing typed, nothing marked")

        // MARK: Command bar wiring

        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarShortcutEnabled] as? Bool == false,
               "the command bar shortcut ships off like every new feature")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarShortcut] as? String
                == "option:49",
               "the default command bar shortcut is option space, the launcher convention")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.commandBarPositionOffset] as? String == "",
               "the command bar position starts at its default spot")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelUtilityCommandBar] as? Bool == true,
               "the command bar panel row ships visible like its siblings")
        suite.expect(GlobalShortcutRole.commandBar.requiredEnableKeys == [DefaultsKey.commandBarShortcutEnabled]
                && GlobalShortcutRole.commandBar.feature == .commandBar,
               "the command bar shortcut role gates on its toggle and feature")
        suite.expect(AppFeature.commandBar.group == .tools && AppFeature.commandBar.enabledKeys.isEmpty
                && AppFeature.commandBar.permissions == [.accessibility],
               "the command bar is an on-demand tool that reads and types through accessibility")
        suite.expect(AppFeature.commandBar.energyProfile == .idle,
               "the command bar costs nothing while closed")
        suite.expect(pageVisible(.commandBar, available: [.commandBar])
                && !pageVisible(.commandBar, available: []),
               "the command bar page follows its hub switch")
        suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarUsage)
                && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarQueryHabits)
                && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarQueryHabitKey),
               "what the person runs most never travels in a backup")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarShortcutEnabled)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarShortcut)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarLinks)
                && SettingsBackupSupport.exportKeys().contains(DefaultsKey.commandBarPositionOffset),
               "the command bar settings travel in backups")
        // MARK: Command bar search and ranking

        let firstBarPresentation = UUID()
        let secondBarPresentation = UUID()
        var barLifecycle = CommandBarPresentationLifecycle()
        barLifecycle.beginHome(firstBarPresentation)
        suite.expect(barLifecycle.isLoadingHome,
               "home presents with no stale runnable rows while its catalog hydrates")
        barLifecycle.hide()
        suite.expect(!barLifecycle.completeHomeHydration(firstBarPresentation, isVisible: false),
               "closing the panel cancels deferred hydration")

        barLifecycle.beginHome(firstBarPresentation)
        barLifecycle.beginHome(secondBarPresentation)
        suite.expect(!barLifecycle.completeHomeHydration(firstBarPresentation, isVisible: true)
                && barLifecycle.completeHomeHydration(secondBarPresentation, isVisible: true),
               "only the latest visible home presentation may receive deferred work")
        suite.expect(barLifecycle.acceptsHomeUpdates(secondBarPresentation, isVisible: true)
                && !barLifecycle.acceptsHomeUpdates(firstBarPresentation, isVisible: true)
                && !barLifecycle.acceptsHomeUpdates(secondBarPresentation, isVisible: false),
               "background rows update only their still-visible home presentation")
        suite.expect(barLifecycle.acceptsSharedCacheCompletion(
                    startedBy: firstBarPresentation,
                    currentID: secondBarPresentation,
                    isVisible: true),
               "a shared cache completion refreshes the newer visible Home")
        barLifecycle.hide()
        suite.expect(!barLifecycle.acceptsSharedCacheCompletion(
                    startedBy: firstBarPresentation,
                    currentID: secondBarPresentation,
                    isVisible: true),
               "a shared cache completion never mutates a hidden panel")

        // A slow external folder can still be scanning when the list of
        // added folders changes; that scan's answer is then already stale.
        var appScan = CommandBarAppScan()
        let savedFolders = "~/Apps\n/Volumes/Disk/Apps"
        let first: Int? = appScan.start(folders: "~/Apps")
        let repeated: Int? = appScan.start(folders: "~/Apps")
        suite.expect(first != nil && repeated == nil,
               "an opening during a scan of the same folders waits for that scan")
        let second: Int? = appScan.start(folders: savedFolders)
        suite.expect(second != nil && second != first,
               "a change to the folders starts a new scan at once, without waiting for the old one")
        let older: CommandBarAppScan.Outcome = appScan.finish(first ?? 0, currentFolders: savedFolders)
        suite.expect(older == .superseded,
               "the older scan's answer is dropped when it lands after the newer one started")
        let shown: CommandBarAppScan.Outcome = appScan.finish(second ?? 0, currentFolders: savedFolders)
        let shownAgain: CommandBarAppScan.Outcome = appScan.finish(second ?? 0, currentFolders: savedFolders)
        suite.expect(shown == .current && shownAgain == .superseded,
               "the scan of the saved folders is the one shown, once")
        let unasked: Int? = appScan.start(folders: "")
        let unaskedOutcome: CommandBarAppScan.Outcome = appScan.finish(unasked ?? 0, currentFolders: "~/Apps")
        suite.expect(unaskedOutcome == .foldersChanged,
               "folders saved without a new scan being asked for send the latest scan round again")
        var idleScan = CommandBarAppScan()
        let idleOutcome: CommandBarAppScan.Outcome = idleScan.finish(1, currentFolders: "~/Apps")
        suite.expect(idleOutcome == .superseded,
               "an answer nobody is waiting for is dropped")
        // The same app installed and kept as a backup in an added folder.
        func app(_ path: String, _ bundleID: String?, added: String? = nil) -> InstalledApps.InstalledApp {
            var app = InstalledApps.InstalledApp(id: path, name: "Tool", bundleID: bundleID,
                                                 url: URL(fileURLWithPath: path), isSystem: false)
            app.addedFolder = added
            return app
        }
        let installed = app("/Applications/Tool.app", "com.example.Tool")
        let backup = app("/Volumes/Disk/Apps/Tool.app", "com.example.Tool", added: "/Volumes/Disk/Apps")
        let secondBackup = app("/Volumes/Other/Apps/Tool.app", "com.example.Tool", added: "/Volumes/Other/Apps")
        let unsigned = app("/Volumes/Disk/Apps/Plain.app", nil, added: "/Volumes/Disk/Apps")
        let appKeys: [String] = [installed, backup, secondBackup, unsigned].map(CommandBarRowShortcuts.appKey(for:))
        suite.expect(appKeys == ["app.bundle.com.example.Tool", "app./Volumes/Disk/Apps/Tool.app",
                                 "app./Volumes/Other/Apps/Tool.app", "app./Volumes/Disk/Apps/Plain.app"],
               "an app from an added folder is keyed by where it lives, so a backup never takes the installed copy's shortcut")
        let uninstallKeys: [String] = [installed, backup].map(CommandBarRowShortcuts.uninstallKey(for:))
        suite.expect(uninstallKeys == ["uninstall.bundle.com.example.Tool", "uninstall./Volumes/Disk/Apps/Tool.app"],
               "its uninstall row follows the same rule")
        let freedByBackup: Set<String> = CommandBarRowShortcuts.applicationStableKeys(bundleIDs: [], paths: [backup.id])
        let freedByInstalled: Set<String> = CommandBarRowShortcuts.applicationStableKeys(
            bundleIDs: ["com.example.Tool"], paths: [])
        let backupRows: Set<String> = [appKeys[1], uninstallKeys[1]]
        let installedRows: Set<String> = [appKeys[0], uninstallKeys[0]]
        suite.expect(freedByBackup == backupRows && freedByInstalled == installedRows,
               "uninstalling either copy frees exactly its own rows' shortcuts, aliases and pins")
        var deferredShortcut = CommandBarDeferredRowShortcut()
        deferredShortcut.schedule("action.trash", for: firstBarPresentation)
        suite.expect(deferredShortcut.key(for: secondBarPresentation) == nil
                && deferredShortcut.key(for: firstBarPresentation) == "action.trash"
                && deferredShortcut.take(for: secondBarPresentation) == nil
                && deferredShortcut.take(for: firstBarPresentation) == "action.trash"
                && deferredShortcut.take(for: firstBarPresentation) == nil,
               "an async row shortcut waits without being consumed, then runs once on its presentation")
        deferredShortcut.schedule("action.trash", for: firstBarPresentation)
        deferredShortcut.cancel()
        suite.expect(deferredShortcut.take(for: firstBarPresentation) == nil,
               "closing or superseding a presentation cancels its prompt shortcut")

        suite.expect(CommandBarSearch.normalized("  Brilho   da\tTela ") == "brilho da tela",
               "command bar folds case and collapses whitespace")
        suite.expect(CommandBarSearch.matches(title: "Reunião com João", query: "reuniao joao"),
               "command bar search ignores accents and case")
        suite.expect(CommandBarSearch.matches(title: "Brilho da tela", query: "brilho"),
               "a plain word finds its command")
        suite.expect(CommandBarSearch.matches(title: "Brilho da tela", query: "Brilho"),
               "capitalized queries land in the same place")
        suite.expect(CommandBarSearch.matches(title: "Brilho da tela", query: "brlho"),
               "a dropped letter still finds the command")
        suite.expect(CommandBarSearch.matches(title: "Brilho da tela", query: "birlho"),
               "two swapped letters still find the command")
        suite.expect(CommandBarSearch.matches(title: "Zen", query: "zne"),
               "a swapped pair still finds a three-letter name")
        suite.expect(!CommandBarSearch.matches(title: "Brilho da tela", query: "volume"),
               "an unrelated word stays out")
        suite.expect(!CommandBarSearch.matches(title: "Zen", query: "zip"),
               "short substitutions do not make unrelated names match")
        suite.expect(CommandBarSearch.matches(title: "Capturar tela", keywords: "screenshot print", query: "print"),
               "keywords match like the title does")
        suite.expect(CommandBarSearch.matches(title: "Capturas recentes",
                                        keywords: "Recent captures screenshot recording",
                                        query: "recent captures"),
               "recent captures stays searchable by its familiar English name")
        suite.expect(CommandBarSearch.pinyinKeywords("云笔记") == "yunbiji ybj",
               "pinyin keywords run the syllables together and add the initials")
        suite.expect(CommandBarSearch.pinyinKeywords("Reader").isEmpty,
               "a name without Han characters gets no pinyin keywords")
        let pinyinKeywords = CommandBarSearch.pinyinKeywords("云笔记")
        suite.expect(CommandBarSearch.matches(title: "云笔记", keywords: pinyinKeywords,
                                        query: "yunbiji"),
               "a Chinese title is found by its pinyin")
        suite.expect(CommandBarSearch.matches(title: "云笔记", keywords: pinyinKeywords, query: "ybj"),
               "a Chinese title is found by its pinyin initials")
        let applicationKeywords = CommandBarSearch.applicationKeywords(
            title: "云笔记", diskName: "CloudNotes", alternateNames: ["Former Notes"])
        suite.expect(CommandBarSearch.matches(title: "云笔记", keywords: applicationKeywords,
                                        query: "cloudnotes")
                && CommandBarSearch.matches(title: "云笔记", keywords: applicationKeywords,
                                            query: "former")
                && CommandBarSearch.matches(title: "云笔记", keywords: applicationKeywords,
                                            query: "yunbiji"),
               "an app keeps its disk, alternate and phonetic names searchable")
        suite.expect(CommandBarSearch.matches(title: "Silenciar microfone", query: "silenciar micro"),
               "tokens match in any order as prefixes")
        suite.expect(!CommandBarSearch.matches(title: "Silenciar microfone", query: "silenciar tela"),
               "every token must land somewhere")
        suite.expect(CommandBarSearch.isSubsequence("brlho", of: "brilho")
                && !CommandBarSearch.isSubsequence("brilhoo", of: "brilho"),
               "subsequence needs every letter in order")
        suite.expect(CommandBarSearch.withinOneEdit("birlho", "brilho")
                && CommandBarSearch.withinOneEdit("brilo", "brilho")
                && CommandBarSearch.withinOneEdit("brilyo", "brilho")
                && !CommandBarSearch.withinOneEdit("brolyo", "brilho"),
               "one edit means one swap, one gap or one wrong letter")
        suite.expect(CommandBarSearch.isAdjacentTransposition("zne", "zen")
                && !CommandBarSearch.isAdjacentTransposition("zne", "zone")
                && !CommandBarSearch.isAdjacentTransposition("zip", "zen"),
               "short typo tolerance accepts one neighboring swap only")

        let barCandidates = [
            CommandBarCandidate(index: 0, title: "Capturar tela"),
            CommandBarCandidate(index: 1, title: "Copiar texto da tela"),
            CommandBarCandidate(index: 2, title: "Bloquear a tela"),
            CommandBarCandidate(index: 3, title: "Manter acordado"),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: barCandidates, matching: "tela")
                == [0, 1, 2],
               "matching rows keep catalog order on equal scores")
        suite.expect(CommandBarSearch.rankedIndexes(candidates: barCandidates, matching: "capturar tela")
                .first == 0,
               "the full title wins the top row")
        let boosted = [
            CommandBarCandidate(index: 0, title: "Capturar tela"),
            CommandBarCandidate(index: 1, title: "Copiar texto da tela", boost: 300),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: boosted, matching: "tela") == [1, 0],
               "usage boost reorders equally good matches")
        suite.expect(CommandBarSearch.rankedIndexes(candidates: boosted, matching: "capturar") == [0],
               "a boost never resurrects a non-match")
        let awakeRows = [
            ("settings.feature.keepAwake", "Keep Awake"),
            ("action.keepAwake.15", "Keep awake for 15 minutes"),
            ("action.keepAwake.30", "Keep awake for 30 minutes"),
            ("action.keepAwake", "Enable keep awake"),
        ]
        let awakeCandidates = awakeRows.enumerated().map { CommandBarCandidate(index: $0.offset, title: $0.element.1) }
        let awakeIDs = awakeRows.map(\.0)
        suite.expect(CommandBarSearch.rankedIndexes(candidates: awakeCandidates, matching: "keep awake") == [0, 1, 2, 3],
               "by title alone the Settings page named like the feature leads and the switch comes last")
        suite.expect(CommandBarSearch.featureOrdered(
                CommandBarSearch.rankedIndexes(candidates: awakeCandidates, matching: "keep awake"),
                id: { awakeIDs[$0] }, priority: { _ in 0 }) == [3, 1, 2, 0],
               "a feature's switch leads its presets, and its Settings page follows them")
        let mixedIDs = ["settings.feature.micMute", "app.safari", "action.micMute", "action.keepAwake"]
        suite.expect(CommandBarSearch.featureOrdered([0, 1, 2, 3], id: { mixedIDs[$0] }, priority: { _ in 0 })
                == [2, 1, 0, 3],
               "a feature's rows trade places among their own slots and nothing else moves")
        suite.expect(CommandBarSearch.featureOrdered([0, 1, 2, 3], id: { mixedIDs[$0] }, priority: { $0 == 0 ? 400 : 0 })
                == [0, 1, 2, 3],
               "a row chosen by name or habit keeps the place it ranked")
        let habitIDs = ["action.keepAwake", "settings.feature.keepAwake", "action.keepAwake.15", "action.keepAwake.30"]
        suite.expect(CommandBarSearch.featureOrdered([0, 1, 2, 3], id: { habitIDs[$0] }, priority: { $0 == 0 ? 300 : 0 })
                == [0, 2, 3, 1],
               "a switch run often keeps its place, and its presets still come before its Settings page")
        let switchIDs = ["settings.notchMascot", "app.companion", "toggle.notchMascot", "settings.setting.panelConfiguration"]
        suite.expect(CommandBarSearch.featureOrdered([0, 1, 2, 3], id: { switchIDs[$0] }, priority: { _ in 0 })
                == [2, 1, 0, 3],
               "a feature's switch leads the page of its own named like it, and nothing else moves")
        let pairIDs = ["toggle.scrollInverter.horizontal", "settings.mouse", "toggle.scrollInverter.vertical"]
        suite.expect(CommandBarSearch.featureOrdered([0, 1, 2], id: { pairIDs[$0] }, priority: { _ in 0 })
                == [0, 1, 2],
               "two switches of one feature keep the order they ranked in, beside a page that is not theirs")
        suite.expect(CommandBarSearch.rankedIndexes(candidates: barCandidates, matching: " ").isEmpty,
               "a blank query ranks nothing; suggestions handle it")
        let typoCandidates = [
            CommandBarCandidate(index: 0, title: "Zebra"),
            CommandBarCandidate(index: 1, title: "Zen"),
            CommandBarCandidate(index: 2, title: "Zne Tools"),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: typoCandidates, matching: "zne")
                == [2, 1],
               "literal short matches rank above a transposition and unrelated names stay out")

        // One widely installed app carries a left-to-right mark in front of
        // its name, which made it stop being an exact match for the name it
        // shows and sink under every menu row that merely started with it.
        suite.expect(CommandBarSearch.normalized("\u{200E}WhatsApp") == "whatsapp"
                && CommandBarSearch.normalized("Soft\u{00AD}hyphen") == "softhyphen",
               "characters that take up no space never reach the matching")
        let invisible = [
            CommandBarCandidate(index: 0, title: "WhatsApp Business (and 1 more tab)",
                                keywords: "Menu Safari History Recently Closed"),
            CommandBarCandidate(index: 1, title: "\u{200E}WhatsApp"),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: invisible, matching: "whatsapp")
                == [1, 0],
               "the app named exactly what was typed leads, invisible mark and all")
        suite.expect(CommandBarPreferences.rankBias(for: .menus) < 0
                && CommandBarPreferences.rankBias(for: .apps)
                    > CommandBarPreferences.rankBias(for: .actions)
                && CommandBarPreferences.rankBias(for: .actions) == 0,
               "apps lead owned actions, and borrowed menu rows sit below both")
        let borrowed = [
            CommandBarCandidate(index: 0, title: "Tela cheia",
                                boost: CommandBarPreferences.rankBias(for: .menus)),
            CommandBarCandidate(index: 1, title: "Tela cheia"),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: borrowed, matching: "tela cheia")
                == [1, 0],
               "at equal quality the app's own row wins over the menu of the app in front")
        let sharper = [
            CommandBarCandidate(index: 0, title: "Fechar aba",
                                boost: CommandBarPreferences.rankBias(for: .menus)),
            CommandBarCandidate(index: 1, title: "Fechar todas as abas do navegador"),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: sharper, matching: "fechar aba")
                .first == 0,
               "the step down never buries a menu command that is what was typed")
        let appBeforeDiscovery = [
            CommandBarCandidate(index: 0, title: "What's New",
                                boost: CommandBarPreferences.rankBias(for: .settingsPages)),
            CommandBarCandidate(index: 1, title: "Whatever",
                                boost: CommandBarPreferences.rankBias(for: .apps)),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: appBeforeDiscovery, matching: "what")
                .first == 1,
               "an equally good app match leads a low-priority discovery page")
        let learnedBeforeExact = [
            CommandBarCandidate(index: 0, title: "Passwords"),
            CommandBarCandidate(index: 1, title: "Secure Pass", priority: 1),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: learnedBeforeExact, matching: "pass")
                .first == 1,
               "a learned query choice outranks an unselected stronger text match")
        let namedApp = [
            CommandBarCandidate(index: 0, title: "Editor"),
            CommandBarCandidate(index: 1, title: "Source Studio",
                                keywords: "editor", priority: 2_400),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: namedApp, matching: "editor")
                .first == 1,
               "a name deliberately given to an app still leads its ordinary title match")
        let aliasBeforeLearning = [
            CommandBarCandidate(index: 0, title: "Passwords", priority: 1_100),
            CommandBarCandidate(index: 1, title: "Secure Pass", priority: 720),
        ]
        suite.expect(CommandBarSearch.rankedIndexes(candidates: aliasBeforeLearning, matching: "pass")
                .first == 0,
               "an explicit alias remains stronger than learned query behavior")

        // Two rows with one id is undefined behaviour in a SwiftUI list, and
        // the list is stitched from six providers plus whatever was saved.
        suite.expect(CommandBarSearch.firstOccurrences(of: ["a", "b", "a", "c", "b"]) == [0, 1, 3],
               "a repeated id keeps the better ranked row and drops the other")
        suite.expect(CommandBarSearch.firstOccurrences(of: []).isEmpty, "an empty list stays empty")
        suite.expect(CommandBarSearch.firstOccurrences(of: ["a", "b"]) == [0, 1],
               "a list with nothing repeated is left alone")

        // A combination tied to one row of the bar.
        let optionB = GlobalShortcut(keyCode: 11, modifiers: [.option, .command])
        let optionN = GlobalShortcut(keyCode: 45, modifiers: [.option, .command])
        let commandPeriod = GlobalShortcut(keyCode: 47, modifiers: [.command])
        var bound = CommandBarRowShortcuts.setting(optionB, for: "app.bundle.a", in: [:])
        suite.expect(bound["app.bundle.a"] == optionB, "a row answers to the keys it was given")
        suite.expect(CommandBarRowShortcuts.assignmentIssue(optionB, for: "app.bundle.a", in: bound) == nil,
               "recording an app's existing shortcut is allowed")
        suite.expect(CommandBarRowShortcuts.assignmentIssue(optionB, for: "app.bundle.b", in: bound)
                == .occupied("app.bundle.a"),
               "the app editor names an occupied shortcut before replacing another app's binding")
        suite.expect(CommandBarRowShortcuts.assignmentIssue(
                    GlobalShortcut(keyCode: 11, modifiers: []), for: "app.bundle.a", in: bound) == .invalid,
               "an app shortcut cannot take an ordinary typing key even when editing an existing binding")
        bound = CommandBarRowShortcuts.setting(optionB, for: "app.bundle.b", in: bound)
        suite.expect(bound["app.bundle.b"] == optionB && bound["app.bundle.a"] == nil,
               "the same keys move to the last row that asked; two rows never share one")
        suite.expect(CommandBarRowShortcuts.setting(nil, for: "app.bundle.b", in: bound).isEmpty,
               "taking the keys off leaves nothing behind")
        suite.expect(CommandBarRowShortcuts.key(for: optionB, in: bound) == "app.bundle.b"
                && CommandBarRowShortcuts.key(for: optionN, in: bound) == nil,
               "a press is routed to the row that owns it")
        suite.expect(CommandBarRowShortcuts.isUsable(optionB)
                && !CommandBarRowShortcuts.isUsable(GlobalShortcut(keyCode: 11, modifiers: [])),
               "a bare letter is never taken from every app on the Mac")
        suite.expect(CommandBarRowShortcuts.decode(CommandBarRowShortcuts.encode(bound)) == bound,
               "the bindings survive a round trip through storage")
        suite.expect(CommandBarRowShortcuts.hidesAppInFront(isFrontmost: true, isHidden: false,
                                                            ownsFrontWindow: true),
               "an app in front with its window in front hides on its own shortcut")
        suite.expect(!CommandBarRowShortcuts.hidesAppInFront(isFrontmost: true, isHidden: false,
                                                             ownsFrontWindow: false),
               "an app in front without the front window comes forward instead of hiding")
        suite.expect(!CommandBarRowShortcuts.hidesAppInFront(isFrontmost: false, isHidden: false,
                                                             ownsFrontWindow: true),
               "an app behind another one comes forward")
        suite.expect(!CommandBarRowShortcuts.hidesAppInFront(isFrontmost: true, isHidden: true,
                                                             ownsFrontWindow: true),
               "a hidden app comes back")
        var windowListRead = false
        suite.expect(!CommandBarRowShortcuts.hidesAppInFront(isFrontmost: false, isHidden: false,
                                                             ownsFrontWindow: {
                                                                 windowListRead = true
                                                                 return true
                                                             }()) && !windowListRead,
               "bringing an app forward never reads the window list")
        // The window server lists windows front to back. The menu bar, the
        // Dock and floating panels sit above every app's windows on higher
        // layers, so only the first normal window says whose window is in
        // front.
        func listedWindow(pid: Int32, layer: Int, alpha: Double = 1) -> [String: Any] {
            [kCGWindowLayer as String: NSNumber(value: layer),
             kCGWindowAlpha as String: NSNumber(value: alpha),
             kCGWindowOwnerPID as String: NSNumber(value: pid)]
        }
        let finderPID: Int32 = 1001
        let menuBarAndDock = [listedWindow(pid: 90, layer: 25), listedWindow(pid: 91, layer: 20)]
        suite.expect(WindowServerSupport.frontWindowOwner(
                    in: menuBarAndDock + [listedWindow(pid: finderPID, layer: 0),
                                          listedWindow(pid: 1002, layer: 0)]) == finderPID,
               "the window in front is the first normal one, past the menu bar and the Dock")
        let buriedOwner = WindowServerSupport.frontWindowOwner(
            in: menuBarAndDock + [listedWindow(pid: 1002, layer: 0), listedWindow(pid: finderPID, layer: 0)])
        suite.expect(buriedOwner == 1002
                && !CommandBarRowShortcuts.hidesAppInFront(isFrontmost: true, isHidden: false,
                                                            ownsFrontWindow: buriedOwner == finderPID),
               "an app made active under another app's windows comes forward instead of hiding them")
        suite.expect(WindowServerSupport.frontWindowOwner(in: menuBarAndDock) == nil,
               "an app showing only the desktop owns no front window")
        suite.expect(WindowServerSupport.frontWindowOwner(
                    in: [listedWindow(pid: 1002, layer: 0, alpha: 0),
                         listedWindow(pid: finderPID, layer: 0)]) == finderPID,
               "a fully transparent window is in front of nothing")
        let runRowCode = commandBarServiceSource
            .components(separatedBy: "private func runRow(withStableKey").dropFirst().first?
            .components(separatedBy: "private var storedHiddenKeys").first ?? ""
        suite.expect(runRowCode.contains("!isVisible, let app = installedApp(for: entry)")
                && runRowCode.contains("CommandBarRowShortcuts.hidesAppInFront(")
                && runRowCode.contains("running.hide()\n            return")
                && !runRowCode.contains("running.hide() {"),
               "only a closed bar hides an app row, through the shared rule, whatever hide() returns")
        suite.expect(runRowCode.contains(
                    "NSWorkspace.shared.frontmostApplication?.processIdentifier == running.processIdentifier")
                && runRowCode.contains("ownsFrontWindow: WindowServerSupport.frontWindowOwner(")
                && runRowCode.contains("in: WindowServerSupport.onScreenWindowInfo()) == running.processIdentifier"),
               "an app shortcut hides only the app in front whose window is the one in front")

        suite.expect(CommandBarRowShortcuts.appKey(bundleID: "com.apple.mail", path: "/Applications/Mail.app")
                == "app.bundle.com.apple.mail",
               "an app with a bundle ID is listed by it, not by where it lives")
        suite.expect(commandBarCatalogLines.contains {
                    $0.contains("stableKey: CommandBarRowShortcuts.appKey(for: app)")
                },
               "an app row is keyed by the same seam the uninstaller frees it under")
        suite.expect(commandBarCatalogLines.contains {
                    $0.contains("stableKey: CommandBarRowShortcuts.uninstallKey(for: app)")
                },
               "an uninstall row is keyed through the same rule as its app row")

        // ⌃⌘D is Look Up (symbolic hotkey 70), which System Settings does not
        // list: an app row must offer to take it over, as a window layout row
        // does, instead of refusing it outright.
        let lookUp = GlobalShortcut(keyCode: 2, modifiers: [.control, .command])
        let lookUpLive = [LiveSystemShortcut(id: 70, shortcut: lookUp, enabled: true)]
        let lookUpIsMacOS = SystemShortcutTakeoverSupport.conflictsWithMacOS(
            lookUp, liveEntries: lookUpLive, symbolicHotKeys: nil, held: [])
        let rowTakeOverKey = CommandBarRowShortcuts.takeOverKey(for: "app.bundle.a")
        suite.expect(lookUpIsMacOS
                && CommandBarRowShortcuts.takeOverDecision(lookUp, for: "app.bundle.a", in: [:],
                                                           conflictsWithMacOS: lookUpIsMacOS,
                                                           isTakenOver: { _ in false }) == .offer,
               "an app shortcut macOS still answers is offered for take-over, not refused")
        suite.expect(CommandBarRowShortcuts.takeOverDecision(lookUp, for: "app.bundle.a",
                                                             in: ["app.bundle.a": lookUp],
                                                             conflictsWithMacOS: true,
                                                             isTakenOver: { $0 == rowTakeOverKey })
                == .save(clearTakeOver: false)
                && CommandBarRowShortcuts.takeOverDecision(lookUp, for: "app.bundle.b",
                                                           in: ["app.bundle.a": lookUp],
                                                           conflictsWithMacOS: true,
                                                           isTakenOver: { $0 == rowTakeOverKey }) == .offer,
               "an app row keeps the key it took over, and another row's take-over is not its own")
        let lookUpOff = [LiveSystemShortcut(id: 70, shortcut: lookUp, enabled: false)]
        suite.expect(CommandBarRowShortcuts.takeOverDecision(
                    lookUp, for: "app.bundle.a", in: [:],
                    conflictsWithMacOS: SystemShortcutTakeoverSupport.conflictsWithMacOS(
                        lookUp, liveEntries: lookUpOff, symbolicHotKeys: nil, held: []),
                    isTakenOver: { $0 == rowTakeOverKey }) == .save(clearTakeOver: true),
               "a key macOS has switched off saves at once and drops a stale take-over")
        suite.expect(rowTakeOverKey == "\(DefaultsKey.commandBarRowShortcuts).app.bundle.a",
               "an app row's take-over is kept under the name its hotkey is claimed with")
        let emojiBinding = CommandBarRowShortcuts.setting(
            commandPeriod, for: CommandBarPreferences.emojiBrowserRowID, in: [:])
        suite.expect(CommandBarRowShortcuts.key(for: commandPeriod, in: emojiBinding)
                == CommandBarPreferences.emojiBrowserRowID,
               "the Emoji browser row can own a global shortcut like any other row")
        var alphabetBindings: [String: GlobalShortcut] = [:]
        for index in 0..<26 {
            alphabetBindings = CommandBarRowShortcuts.setting(
                GlobalShortcut(keyCode: Int64(index), modifiers: [.control]),
                for: "app.bundle.\(index)", in: alphabetBindings)
        }
        suite.expect(alphabetBindings.count == 26
                && CommandBarRowShortcuts.hasRoom(for: "row.extra", in: alphabetBindings)
                && CommandBarRowShortcuts.decode(CommandBarRowShortcuts.encode(alphabetBindings))
                    == alphabetBindings,
               "26 app shortcuts fit with room left for other commands")
        var full: [String: GlobalShortcut] = [:]
        for index in 0..<CommandBarRowShortcuts.limit {
            full["row.\(index)"] = GlobalShortcut(keyCode: Int64(index), modifiers: [.control])
        }
        suite.expect(!CommandBarRowShortcuts.hasRoom(for: "row.new", in: full)
                && CommandBarRowShortcuts.hasRoom(for: "row.0", in: full)
                && CommandBarRowShortcuts.hasRoom(for: "row.new", in: [:]),
               "a full list says so before the keys are taken, and rebinding is always allowed")
        suite.expect(CommandBarRowShortcuts.assignmentIssue(optionN, for: "row.new", in: full) == .full
                && CommandBarRowShortcuts.assignmentIssue(optionN, for: "row.0", in: full) == nil,
               "the app editor reports a full list while still allowing existing shortcuts to change")
        let appBindings = ["app.bundle.a": optionB, "app.bundle.b": optionN]
        var pendingApp = CommandBarRowShortcuts.PendingAppLaunch()
        pendingApp.schedule("app.bundle.a", in: appBindings)
        suite.expect(pendingApp.take(in: appBindings, isAvailable: true) == "app.bundle.a"
                && pendingApp.take(in: appBindings, isAvailable: true) == nil,
               "an app shortcut waiting for its first catalog runs exactly once")
        pendingApp.schedule("app.bundle.a", in: appBindings)
        pendingApp.schedule("app.bundle.b", in: appBindings)
        suite.expect(pendingApp.take(in: appBindings, isAvailable: true) == "app.bundle.b",
               "the latest app shortcut replaces an earlier request while the catalog loads")
        pendingApp.schedule("app.bundle.a", in: appBindings)
        suite.expect(pendingApp.take(in: [:], isAvailable: true) == nil,
               "removing a shortcut while apps load cancels its pending launch")
        pendingApp.schedule("app.bundle.a", in: appBindings)
        suite.expect(pendingApp.take(in: ["app.bundle.a": optionN], isAvailable: true) == nil,
               "changing a shortcut while apps load cannot run its previous binding")
        pendingApp.schedule("app.bundle.a", in: appBindings)
        suite.expect(pendingApp.take(in: appBindings, isAvailable: false) == nil
                && pendingApp.take(in: appBindings, isAvailable: true) == nil,
               "disabling the feature discards the deferred launch rather than postponing it")
        pendingApp.schedule("app.bundle.a", in: appBindings)
        pendingApp.cancel()
        suite.expect(pendingApp.take(in: appBindings, isAvailable: true) == nil,
               "suspending shortcuts or running another command cancels a queued app launch")
        // Cleanup of application shortcuts when an app is removed (issue #2727)
        let rowsKey = "app.bundle.com.rows.Rows"
        let ghosttyKey = "app.bundle.com.ghostty.Ghostty"
        let rowsShortcut = optionB
        var multiAppBindings = CommandBarRowShortcuts.setting(rowsShortcut, for: rowsKey, in: [:])
        multiAppBindings = CommandBarRowShortcuts.setting(optionN, for: "app.bundle.other", in: multiAppBindings)
        suite.expect(CommandBarRowShortcuts.assignmentIssue(rowsShortcut, for: ghosttyKey, in: multiAppBindings)
                == .occupied(rowsKey),
               "before cleanup, a new app assigning an occupied shortcut encounters a conflict")
        let uninstalledKeys = CommandBarRowShortcuts.applicationStableKeys(
            bundleIDs: ["com.rows.Rows"], paths: ["/Applications/Rows.app"])
        suite.expect(uninstalledKeys.contains(rowsKey) && uninstalledKeys.contains("app./Applications/Rows.app"),
               "applicationStableKeys identifies both bundle ID and file path keys")
        let cleanedBindings = CommandBarRowShortcuts.removing(keys: uninstalledKeys, in: multiAppBindings)
        suite.expect(cleanedBindings[rowsKey] == nil && cleanedBindings["app.bundle.other"] == optionN,
               "removing uninstalled app keys clears its shortcut while preserving other apps")
        suite.expect(CommandBarRowShortcuts.assignmentIssue(rowsShortcut, for: ghosttyKey, in: cleanedBindings) == nil,
               "after cleanup, the freed shortcut is immediately available for other applications")
        let testAliases = ["app.bundle.com.rows.Rows": "Rows Spreadsheets", "app.bundle.other": "Other App"]
        suite.expect(CommandBarPreferences.removingAliases(for: uninstalledKeys, in: testAliases) == ["app.bundle.other": "Other App"],
               "removing uninstalled app keys cleans up associated aliases")
        let testPins = ["app.bundle.com.rows.Rows", "app.bundle.other"]
        suite.expect(CommandBarPreferences.removingPins(for: uninstalledKeys, in: testPins) == ["app.bundle.other"],
               "removing uninstalled app keys cleans up associated pins")
        let testHidden: Set<String> = ["app.bundle.com.rows.Rows", "app.bundle.other"]
        suite.expect(CommandBarPreferences.removingHidden(for: uninstalledKeys, in: testHidden) == ["app.bundle.other"],
               "removing uninstalled app keys cleans up associated hidden entries")

        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [DefaultsKey.commandBarRowShortcuts,
                    DefaultsKey.commandBarAliases, DefaultsKey.commandBarPins]),
               "the app center reuses shortcut, alias and favorite preferences carried by settings backups")
        suite.expect(CommandBarRowShortcuts.isUsable(
                    GlobalShortcut(keyCode: Int64(kVK_ANSI_Q), modifiers: [.command])),
               "Command Q is a real combination; the card has to be able to store it")
        let commandBarSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/CommandBar/CommandBarService.swift",
            encoding: .utf8)) ?? ""
        let commandBarCode = commandBarSource
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let monitorParts = (commandBarCode
            .components(separatedBy: "private func installMonitors(for panel: NSPanel)")
            .last ?? "").components(separatedBy: "\n    private func ")
        let monitor = monitorParts.first ?? ""
        suite.expect(monitorParts.count > 1
                && monitor.contains("? event.charactersIgnoringModifiers")
                && monitor.contains(": event.characters)?.lowercased()")
                && monitor.contains("let key = event.charactersIgnoringModifiers?.lowercased()")
                && !monitor.contains("case kVK_ANSI_Q")
                && monitor.contains("digitIndex(for: event.keyCode)"),
               "the Command Bar uses macOS Command letters while Control follows typed letters and digits stay positional")
        suite.expect(monitor.contains("#selector(NSText.selectAll(_:))")
                && monitor.contains("#selector(NSText.copy(_:))")
                && monitor.contains("#selector(NSText.cut(_:))")
                && monitor.contains("#selector(NSText.paste(_:))")
                && monitor.contains("NSApp.sendAction"),
               "the Command Bar sends standard editing commands through its responder chain")
        // Ends on the next declaration rather than naming a neighbour: a
        // rename would find no separator, leave the slice running to end of
        // file, and quietly restore the whole-file search.
        let captureBeginParts = (commandBarCode
            .components(separatedBy: "private func beginCapturingShortcut(")
            .last ?? "").components(separatedBy: "\n    private func ")
        let captureBegin = captureBeginParts.first ?? ""
        suite.expect(captureBeginParts.count > 1,
               "the Command Bar capture start finds the end of beginCapturingShortcut")
        suite.expect(captureBegin.contains("ShortcutCapture.begin()")
                && captureBegin.contains("ShortcutRecordingTap.begin"),
               "the capture card starts the same pair Settings uses, so Command Q reaches it")
        let captureEndParts = (commandBarCode
            .components(separatedBy: "private func endCapturingShortcut()")
            .last ?? "").components(separatedBy: "\n    private func ")
        let captureEnd = captureEndParts.first ?? ""
        suite.expect(captureEndParts.count > 1,
               "the Command Bar capture stop finds the end of endCapturingShortcut")
        suite.expect(captureEnd.contains("ShortcutRecordingTap.end()")
                && captureEnd.contains("ShortcutCapture.end()"),
               "leaving the card gives the keyboard back")

        // Dates and places, answered by the calendar this Mac carries.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: "UTC")!
        let english = Locale(identifier: "en_US")
        let tuesday = Date(timeIntervalSince1970: 1_785_240_000)   // 2026-07-28
        func dated(_ input: String, _ locale: Locale = english) -> String? {
            CommandBarDates.evaluate(input, now: tuesday, calendar: gregorian, locale: locale)?.formatted
        }
        suite.expect(dated("in 3 weeks") == "August 18, 2026",
               "three weeks from now is a date, not a search")
        suite.expect(dated("daqui 10 dias", Locale(identifier: "pt_BR")) == "7 de agosto de 2026",
               "the same question in the person's own words, written their way")
        suite.expect(dated("3 days ago") == "July 25, 2026" && dated("ha 3 dias") == "July 25, 2026",
               "backwards counts backwards, before or after the number")
        suite.expect(dated("today + 10 days") == "August 7, 2026"
                && dated("today - 10 days") == "July 18, 2026",
               "a plain sign decides the direction")
        suite.expect(dated("in -9223372036854775808 days") == nil
                && dated("-9223372036854775808 days ago") == nil,
               "the smallest whole number is out of range, not a crash")
        suite.expect(dated("3 days") == nil && dated("2+2") == nil && dated("100 km to mi") == nil,
               "without a direction it is not a question, and a sum is not a date")
        suite.expect(CommandBarDates.evaluate("in 3 weeks", now: tuesday, calendar: gregorian,
                                        locale: english)?.detail == "Tuesday",
               "the answer says which weekday it lands on")
        suite.expect(dated("days until 12/25")?.contains("150") == true,
               "how far away a written date is, counted in whole days")
        // 581 days from 28 July 2026 is 29 February 2028; 216 would be 1 March 2027.
        suite.expect(dated("days until 2/29") == "581 days",
               "a leap day counts to the next 29 February, not to the 1 March after it")
        suite.expect(CommandBarDates.evaluate("time in tokyo", now: tuesday, calendar: gregorian,
                                        locale: english)?.detail.hasPrefix("Tokyo") == true,
               "the clock somewhere else, from the time zones the Mac already knows")
        suite.expect(CommandBarDates.evaluate("hora em londres", now: tuesday, calendar: gregorian,
                                        locale: english)?.detail.hasPrefix("London") == true,
               "a city named the way the person's language names it")
        suite.expect(CommandBarDates.evaluate("time", now: tuesday, calendar: gregorian,
                                        locale: english) == nil,
               "a time word with nowhere to look is not an answer")
        // The gate is the whole safety of this: anything a person might be
        // searching for that happens to carry a number must fall through.
        for innocent in ["1password", "2 monitors", "3 tags", "notes", "day one",
                         "5 minutes", "2026-07-28", "the 3 body problem"] {
            suite.expect(CommandBarDates.evaluate(innocent, now: tuesday, calendar: gregorian,
                                            locale: english) == nil,
                   "\"\(innocent)\" is a search, not a date")
        }

        // The places the person saves themselves.
        suite.expect(CommandBarLinks.expand("https://x.com/search?q={query}", kind: .link,
                                      query: "café com leite")
                == "https://x.com/search?q=caf%C3%A9%20com%20leite",
               "what goes into a web address is escaped")
        suite.expect(CommandBarLinks.expand("~/Projects/{query}", kind: .place, query: "my folder")
                == "~/Projects/my folder",
               "a path is not a URL and is never escaped")
        suite.expect(CommandBarLinks.expand("https://x.com/{clipboard}", kind: .link,
                                      clipboard: "a+b") == "https://x.com/a%2Bb",
               "a plus sign inside a search is escaped, not read as a space")
        suite.expect(CommandBarLinks.trailingArgument(query: "gh vorssaint utils", name: "gh")
                == "vorssaint utils",
               "what comes after the name is what the saved search opens with")
        suite.expect(CommandBarLinks.trailingArgument(query: "GH Vorssaint", name: "gh") == "Vorssaint",
               "the name is matched without case; the argument keeps its own")
        suite.expect(CommandBarLinks.trailingArgument(query: "ghost writer", name: "gh") == nil
                && CommandBarLinks.trailingArgument(query: "gh", name: "gh") == nil,
               "a longer word is not the name, and the name alone is not an argument")
        suite.expect(CommandBarLinks.trailingArgument(query: "bd\u{3000}123", name: "bd") == "123",
               "a full-width space separates the name from its argument")
        suite.expect(CommandBarLink(name: "gh", kind: .link, destination: "https://x/{query}").takesQuery
                && !CommandBarLink(name: "a", kind: .link, destination: "https://x").takesQuery,
               "a destination that waits for a query is a search")
        suite.expect(CommandBarLinks.url(for: CommandBarLink(name: "a", kind: .link, destination: "x.com"),
                                   expanded: "x.com")?.scheme == "https",
               "a destination pasted without a scheme is still a site")
        suite.expect(CommandBarLinks.decode(CommandBarLinks.encode([
            CommandBarLink(name: "", kind: .link, destination: "x"),
            CommandBarLink(name: "ok", kind: .link, destination: "x"),
        ])).count == 1, "a half-written shortcut never survives a round trip")
        // MARK: The other names macOS knows an app by
        suite.expect(SpotlightNamesSupport.usableAlternateNames(["Legacy Planner", "Planner.app"],
                                                          displayName: "Planner",
                                                          fileName: "Planner.app")
                == ["Legacy Planner"],
               "a real alias is kept and the bundle's own file name is not")
        suite.expect(SpotlightNamesSupport.usableAlternateNames(
                ["Preferences", "Settings", "Configuration.app", "Previous Settings",
                 "Configuration"],
                displayName: "Configuration",
                fileName: "Configuration.app")
                == ["Preferences", "Settings", "Previous Settings"],
               "an alias repeating the name under the icon teaches the search nothing")
        suite.expect(SpotlightNamesSupport.usableAlternateNames(["ALTERNATE_NAME_1", "  ", "browser"],
                                                          displayName: "Navigator",
                                                          fileName: "Navigator.app") == ["browser"],
               "an untranslated placeholder is not a name anybody types")
        suite.expect(SpotlightNamesSupport.usableAlternateNames(["Café", "cafe"],
                                                          displayName: "Reader",
                                                          fileName: "Reader.app") == ["Café"],
               "two aliases that differ only by accent or case are one alias")

        suite.expect(CommandBarLinks.revealPath(for: CommandBarLink(name: "notes", kind: .place,
                                                              destination: "~/Notes"))
                == NSHomeDirectory() + "/Notes",
               "a saved folder can be shown where it lives")
        suite.expect(CommandBarLinks.revealPath(for: CommandBarLink(name: "site", kind: .link,
                                                              destination: "https://example.invalid")) == nil,
               "a site has no place on the disk to show")
        suite.expect(CommandBarLinks.revealPath(for: CommandBarLink(name: "day", kind: .place,
                                                              destination: "~/Notes/{date}.md")) == nil,
               "a place still holding a placeholder is a different file every time it runs")
        suite.expect(CommandBarLinks.rankingTitle(name: "gh", query: "gh vorssaint utils")
                == "gh vorssaint utils",
               "once an argument follows the name, the row is scored against the whole query")
        suite.expect(CommandBarLinks.rankingTitle(name: "gh", query: "gh") == "gh",
               "the name alone still scores against its own name")
        suite.expect(CommandBarLinks.rankingTitle(name: "gh", query: "ghost writer") == "gh",
               "a word that only starts with the name is not an argument, so scoring is untouched")
        // The defect itself: scored against its own name, a saved search left
        // the list on the first word of the argument, which is the moment it
        // was about to run.
        suite.expect(CommandBarSearch.score(title: "gh", keywords: "Link",
                                      query: "gh vorssaint utils") == nil
                && CommandBarSearch.score(
                    title: CommandBarLinks.rankingTitle(name: "gh", query: "gh vorssaint utils"),
                    keywords: "Link", query: "gh vorssaint utils") != nil,
               "a saved search stays in the list while what to look for is typed")

        suite.expect(CommandBarLink.Kind.script.symbolName == "terminal",
               "a script link gets its own icon")
        suite.expect(CommandBarLink(name: "cur", kind: .script, destination: "/tmp/x").takesArgument
                && !CommandBarLink(name: "a", kind: .place, destination: "/tmp").takesArgument,
               "a script always takes its argument; a plain place or link does not")
        suite.expect(CommandBarLink(name: "gh", kind: .link, destination: "https://x/{query}").takesArgument,
               "a query link still takes its argument through the existing placeholder check")
        suite.expect(CommandBarLinks.url(for: CommandBarLink(name: "cur", kind: .script,
                                                        destination: "/tmp/x"),
                                   expanded: "/tmp/x") == nil,
               "a script has nothing to open")
        let scriptLinks = [
            CommandBarLink(name: "a", kind: .link, destination: "https://x"),
            CommandBarLink(name: "cur", kind: .script, destination: "/tmp/currency-convert.sh"),
        ]
        suite.expect(CommandBarLinks.matchingScriptLink(in: scriptLinks, query: "cur 100 usd eur")?.argument
                == "100 usd eur",
               "a script link matches once something follows its name")
        suite.expect(CommandBarLinks.matchingScriptLink(in: scriptLinks, query: "cur") == nil,
               "the bare name alone has nothing to run yet")
        let bareRunnable = [
            CommandBarLink(name: "clean", kind: .script, destination: "/tmp/clean",
                           runsWithoutArgument: true),
        ]
        suite.expect(CommandBarLinks.matchingScriptLink(in: bareRunnable, query: "clean")?.argument == "",
               "a script marked as needing nothing runs on its bare name")
        suite.expect(CommandBarLinks.matchingScriptLink(in: bareRunnable, query: "  Clean  ")?.argument
                == "",
               "the bare name is matched the same way every other name is")
        suite.expect(CommandBarLinks.matchingScriptLink(in: bareRunnable, query: "clean code")?.argument
                == "code",
               "that same script still receives an argument when one is typed")
        suite.expect(CommandBarLinks.matchingScriptLink(in: bareRunnable, query: "cle") == nil
                && CommandBarLinks.matchingScriptLink(in: bareRunnable, query: "cleaner") == nil,
               "a script never runs off a prefix of its name, or a longer word starting with it")
        // The list drops a script's own row once the answer row stands in for
        // it. That has to use the same rule that decided the script would run,
        // or a bare name shows the script twice: once as an answer and once as
        // the plain row nothing removed.
        suite.expect(CommandBarLinks.matchingScriptLinks(in: bareRunnable, query: "clean")
                .map(\.name) == ["clean"],
               "a bare-name match is dropped from the list, like any other script match")
        suite.expect(CommandBarLinks.matchingScriptLinks(in: scriptLinks, query: "cur 100 usd eur")
                .map(\.name) == ["cur"],
               "a script named with an argument is dropped from the list")
        suite.expect(CommandBarLinks.matchingScriptLinks(in: scriptLinks, query: "cur").isEmpty
                && CommandBarLinks.matchingScriptLinks(in: scriptLinks, query: "a 1").isEmpty,
               "nothing is dropped for a script that did not match, or for a non-script link")
        suite.expect(CommandBarLinks.matchingScriptLink(in: scriptLinks, query: "a 100 usd eur") == nil,
               "a non-script link never matches, even with an argument")
        // Return on a script row waits for its answer row only when the field
        // will show one; a row reached by part of its name has to finish the
        // run itself, or the output is dropped (issue #3094).
        let clean = bareRunnable[0]
        suite.expect(CommandBarLinks.queryShowsAnswer(for: clean, argument: "",
                                                      query: "clean", in: bareRunnable)
                && CommandBarLinks.queryShowsAnswer(for: clean, argument: "code",
                                                    query: "clean code", in: bareRunnable),
               "the bare name, or the name and an argument, grow the answer row for that run")
        suite.expect(!CommandBarLinks.queryShowsAnswer(for: clean, argument: "",
                                                       query: "cle", in: bareRunnable),
               "a script row reached by part of its name never grows an answer row")
        let nested = [
            CommandBarLink(name: "copy", kind: .script, destination: "/tmp/copy"),
            CommandBarLink(name: "copy path", kind: .script, destination: "/tmp/copy-path",
                           runsWithoutArgument: true),
        ]
        suite.expect(!CommandBarLinks.queryShowsAnswer(for: nested[0], argument: "path",
                                                       query: "copy path", in: nested)
                && CommandBarLinks.queryShowsAnswer(for: nested[1], argument: "",
                                                    query: "copy path", in: nested),
               "only the script the answer row stands for counts as showing its answer")

        // A script marked to run directly answers to its own global shortcut
        // with nothing on screen; everything else falls back to opening the
        // bar the way it always has.
        suite.expect(!CommandBarLink(name: "h", kind: .script, destination: "/tmp/h").runsDirectly,
               "a script stays a bar row unless the person marks it to run directly")
        let directScript = CommandBarLink(name: "h", kind: .script, destination: "/tmp/h",
                                          runsDirectly: true)
        suite.expect(CommandBarLinks.directRunScript(
                forStableKey: "link.\(directScript.id.uuidString)", in: [directScript]) != nil,
               "a marked script is found by its own row's key")
        suite.expect(CommandBarLinks.directRunScript(
                forStableKey: "link.\(scriptLinks[1].id.uuidString)", in: scriptLinks) == nil,
               "an unmarked script still opens the bar")
        suite.expect(CommandBarLinks.directRunScript(forStableKey: "kill.browse",
                                                     in: [directScript]) == nil
                && CommandBarLinks.directRunScript(
                    forStableKey: "link.00000000-0000-0000-0000-000000000000",
                    in: [directScript]) == nil,
               "a key that is not a saved link's row answers nil, whichever shape it has")
        let saved = try? JSONDecoder().decode([CommandBarLink].self,
                                              from: JSONEncoder().encode([directScript]))
        suite.expect(saved?.first?.runsDirectly == true,
               "the direct-run mark survives a save")
        let legacy = try? JSONDecoder().decode(CommandBarLink.self, from: Data("{}".utf8))
        suite.expect(legacy?.runsDirectly == false,
               "a shortcut saved before the mark existed still loads, unmarked")
        let overlappingScripts = [
            CommandBarLink(name: "run", kind: .script, destination: "/tmp/short"),
            CommandBarLink(name: "run report", kind: .script, destination: "/tmp/specific"),
        ]
        suite.expect(CommandBarLinks.matchingScriptLink(in: overlappingScripts,
                                                   query: "run report today")?.link.name
                == "run report",
               "the most specific script name wins over a shorter prefix")
        suite.expect(CommandBarLinks.matchingScriptLinks(in: overlappingScripts, query: "run report x")
                .map(\.name).sorted() == ["run", "run report"],
               "both overlapping names are dropped, so only the answer row is left")
        suite.expect(CommandBarLinks.resultText("  100 USD = 86.70 EUR\n") == "100 USD = 86.70 EUR",
               "a script's output loses its wrapping whitespace")
        suite.expect(CommandBarLinks.resultText("   \n") == nil,
               "empty output means nothing is ready yet")

        let savedBeforeTheField = #"[{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","name":"gh","#
            + #""kind":"link","destination":"https://x"}]"#
        let loadedOldShortcuts = CommandBarLinks.decode(Data(savedBeforeTheField.utf8))
        suite.expect(loadedOldShortcuts.count == 1 && loadedOldShortcuts.first?.name == "gh"
                && loadedOldShortcuts.first?.runsWithoutArgument == false,
               "a shortcut saved before runsWithoutArgument existed still loads, defaulting to off")
        let roundTripped = CommandBarLinks.decode(
            CommandBarLinks.encode([CommandBarLink(name: "clean", kind: .script,
                                                   destination: "/tmp/clean",
                                                   runsWithoutArgument: true)]))
        suite.expect(roundTripped.first?.runsWithoutArgument == true,
               "the flag survives being saved and loaded again")

        // MARK: Open what was typed as a URL
        for address in ["example.com", "example.com/x", "https://example.com",
                        "example.com:8080/path", "http://example.com/path?q=1",
                        "sub.domain.co.uk", "https://example.museum", "https://例子.中国"] {
            suite.expect(CommandBarLinks.typedURL(address) != nil,
                   "\"\(address)\" reads like a URL")
        }
        for plain in ["hello", "file.txt", "3.14", "version 2.0", "notes",
                      "a b c", "", "  ", "v1.2", "localhost",
                      "user@example.com", "something/else", "https://", "http:notes",
                      "https://exa mple.com", "ftp://files.example.org"] {
            suite.expect(CommandBarLinks.typedURL(plain) == nil,
                   "\"\(plain)\" is a search, not a URL")
        }
        suite.expect(CommandBarLinks.typedURL("example.com")?.absoluteString == "https://example.com",
               "a typed bare domain is opened with an https scheme")
        suite.expect(CommandBarLinks.typedURL("example.com:8080/path")?.absoluteString
                == "https://example.com:8080/path",
               "a port on a bare domain does not become a fake scheme")
        suite.expect(CommandBarLinks.typedURL("https://example.com/x")?.absoluteString
                == "https://example.com/x",
               "a typed address with a scheme keeps its scheme")

        suite.expect(CommandBarText.wordCount("uma frase com cinco palavras") == 5
                && CommandBarText.wordCount("  espaços   demais  ") == 2
                && CommandBarText.wordCount("") == 0,
               "words are counted the way a person counts them")
        suite.expect(CommandBarText.characterCount("café") == 4,
               "an accented letter is one character, not two")
        suite.expect(CommandBarText.preview("uma linha\ncom quebra") == "uma linha com quebra",
               "a preview of a paragraph stays on one line")
        suite.expect(CommandBarText.preview(String(repeating: "a", count: 60), limit: 10)
                == String(repeating: "a", count: 10) + "…",
               "a long selection is cut with an ellipsis")
        suite.expect(CommandBarText.changesCase("abc", to: { $0.localizedUppercase })
                && !CommandBarText.changesCase("ABC", to: { $0.localizedUppercase }),
               "a case row is only offered when the case would change")

        suite.expect(CommandBarSearch.splitTrailingNumber("brilho 40")
                == CommandBarNumberSplit(text: "brilho", number: 40),
               "a trailing number splits off the verb")
        suite.expect(CommandBarSearch.splitTrailingNumber("volume 20%")
                == CommandBarNumberSplit(text: "volume", number: 20),
               "a percent sign on the number is fine")
        suite.expect(CommandBarSearch.splitTrailingNumber("brilho")
                == CommandBarNumberSplit(text: "brilho", number: nil),
               "a bare verb carries no number")
        suite.expect(CommandBarSearch.splitTrailingNumber("40")
                == CommandBarNumberSplit(text: "40", number: nil),
               "a number alone is a search, not a command")
        suite.expect(CommandBarSearch.splitTrailingNumber("manter acordado 30")
                == CommandBarNumberSplit(text: "manter acordado", number: 30),
               "multi-word verbs keep their words")
        suite.expect(CommandBarSearch.argumentValue("40", in: 0...100) == 40
                && CommandBarSearch.argumentValue("140", in: 0...100) == 100
                && CommandBarSearch.argumentValue("35%", in: 0...100) == 35
                && CommandBarSearch.argumentValue("abc", in: 0...100) == nil
                && CommandBarSearch.argumentValue("", in: 0...100) == nil,
               "inline arguments accept digits, clamp and reject the rest")

        let barNow: Double = 1_800_000_000
        var barUsage: [String: CommandBarUse] = [:]
        barUsage = CommandBarUsage.recording(barUsage, id: "action.screenshot", now: barNow)
        barUsage = CommandBarUsage.recording(barUsage, id: "action.screenshot", now: barNow + 10)
        barUsage = CommandBarUsage.recording(barUsage, id: "action.darkMode", now: barNow + 20)
        suite.expect(barUsage["action.screenshot"]?.count == 2
                && barUsage["action.screenshot"]?.lastUsed == barNow + 10,
               "recording a run counts it and stamps the time")
        let barEncoded = CommandBarUsage.encode(barUsage)
        suite.expect(CommandBarUsage.decode(barEncoded) == barUsage,
               "usage survives the round trip")
        suite.expect(CommandBarUsage.decode("not json").isEmpty && CommandBarUsage.decode(nil).isEmpty,
               "corrupt usage decodes as a clean slate")
        var crowded: [String: CommandBarUse] = [:]
        for index in 0..<(CommandBarUsage.storedIDLimit + 5) {
            crowded = CommandBarUsage.recording(crowded, id: "app.\(index)", now: barNow + Double(index))
        }
        suite.expect(crowded.count == CommandBarUsage.storedIDLimit && crowded["app.0"] == nil
                && crowded["app.\(CommandBarUsage.storedIDLimit + 4)"] != nil,
               "the usage store caps by dropping the oldest ids")
        suite.expect(CommandBarUsage.boost(for: CommandBarUse(count: 3, lastUsed: barNow), now: barNow + 60)
                > CommandBarUsage.boost(for: CommandBarUse(count: 3, lastUsed: barNow), now: barNow + 30 * 86400),
               "a habit fades as it ages")
        suite.expect(CommandBarUsage.boost(for: CommandBarUse(count: 999, lastUsed: barNow), now: barNow) < 700,
               "no habit outruns a literal text hit")
        suite.expect(CommandBarUsage.boost(for: nil, now: barNow) == 0,
               "no usage, no boost")
        let categoryOrder = CommandBarUsage.categoryIDs(
            usage: [
                "emoji.fire": CommandBarUse(count: 3, lastUsed: barNow),
                "emoji.heart": CommandBarUse(count: 3, lastUsed: barNow + 10),
                "emoji.wave": CommandBarUse(count: 1, lastUsed: barNow + 20),
            ],
            available: ["emoji.grin", "emoji.fire", "emoji.wave", "emoji.heart", "emoji.star"])
        suite.expect(categoryOrder == [
            "emoji.heart", "emoji.fire", "emoji.wave", "emoji.grin", "emoji.star",
        ], "empty categories lead with frequent and recent choices, then keep catalog order")
        suite.expect(CommandBarUsage.categoryIDs(usage: [:],
                                           available: ["emoji.grin", "emoji.fire", "emoji.wave"])
                == ["emoji.grin", "emoji.fire", "emoji.wave"],
               "an unlearned category preserves its useful catalog order")

        let habitKey = Data(repeating: 0x31, count: 32)
        let otherHabitKey = Data(repeating: 0x72, count: 32)
        for shortQuery in ["w", "wa"] {
            let prepared = CommandBarQueryHabits.prepare(shortQuery, key: habitKey)
            let recorded = CommandBarQueryHabits.recording(
                [:], preparedQuery: prepared, resultID: "app.whatever", now: barNow)
            let restored = CommandBarQueryHabits.decode(CommandBarQueryHabits.encode(recorded))
            suite.expect(CommandBarQueryHabits.boost(
                for: "app.whatever", preparedQuery: prepared, store: restored, now: barNow) > 0,
                "one- and two-character choices survive a storage round trip")
        }
        let preparedWhat = CommandBarQueryHabits.prepare("what", key: habitKey)
        let preparedWhatever = CommandBarQueryHabits.prepare("whatever", key: habitKey)
        var queryHabits: CommandBarQueryHabits.Store = [:]
        queryHabits = CommandBarQueryHabits.recording(
            queryHabits, preparedQuery: preparedWhat,
            resultID: "app./Applications/Whatever.app", now: barNow)
        queryHabits = CommandBarQueryHabits.recording(
            queryHabits, preparedQuery: preparedWhat,
            resultID: "app./Applications/Whatever.app", now: barNow + 10)
        let learnedExact = CommandBarQueryHabits.boost(
            for: "app./Applications/Whatever.app", preparedQuery: preparedWhat,
            store: queryHabits, now: barNow + 20)
        let learnedRelated = CommandBarQueryHabits.boost(
            for: "app./Applications/Whatever.app", preparedQuery: preparedWhatever,
            store: queryHabits, now: barNow + 20)
        suite.expect(learnedExact > 0 && learnedRelated > 0,
               "repeated choices teach the exact query and a longer related query")
        suite.expect(CommandBarQueryHabits.boost(
                    for: "app./Applications/Whatever Beta.app", preparedQuery: preparedWhat,
                    store: queryHabits,
                    now: barNow + 20) == 0,
               "a learned query lifts only the selected result")
        let encodedQueryHabits = CommandBarQueryHabits.encode(queryHabits)
        let hexadecimal = CharacterSet(charactersIn: "0123456789abcdef")
        let otherPreparedWhat = CommandBarQueryHabits.prepare("what", key: otherHabitKey)
        let otherKeyHabits = CommandBarQueryHabits.recording(
            [:], preparedQuery: otherPreparedWhat, resultID: "app.test", now: barNow)
        let encodedKeysAreDigests = queryHabits.keys.allSatisfy { key in
            key.count == 24 && key.unicodeScalars.allSatisfy(hexadecimal.contains)
        }
        let keysAreInstallationSpecific = Set(queryHabits.keys)
            .isDisjoint(with: Set(otherKeyHabits.keys))
        let habitsRoundTrip = CommandBarQueryHabits.decode(encodedQueryHabits) == queryHabits
        suite.expect(encodedKeysAreDigests && preparedWhat.keyCount == 4
                && keysAreInstallationSpecific && habitsRoundTrip,
               "query habits round-trip as per-install keyed digests, prepared once per query")
        suite.expect(CommandBarQueryHabits.removing(
                    resultID: "app./Applications/Whatever.app", from: queryHabits).isEmpty,
               "forgetting a result removes its learned query choices")

        var maximumHabitStore: CommandBarQueryHabits.Store = [:]
        for queryIndex in 0..<CommandBarQueryHabits.storedQueryLimit {
            let queryKey = String(format: "%024x", queryIndex)
            var choices: [String: CommandBarUse] = [:]
            for resultIndex in 0..<4 {
                choices["app.\(resultIndex)"] = CommandBarUse(
                    count: resultIndex + 1,
                    lastUsed: barNow + Double(queryIndex * 4 + resultIndex))
            }
            maximumHabitStore[queryKey] = choices
        }
        let maximumHabitPayload = CommandBarQueryHabits.encode(maximumHabitStore)
        var habitDecodeCount = 0
        var habitStoreCache = CommandBarQueryHabitStoreCache()
        habitStoreCache.reload(maximumHabitPayload) { raw in
            habitDecodeCount += 1
            return CommandBarQueryHabits.decode(raw)
        }
        for length in 3...24 {
            let prepared = CommandBarQueryHabits.prepare(
                String("abcdefghijklmnopqrstuvwx".prefix(length)), key: habitKey)
            _ = CommandBarQueryHabits.boost(
                for: "app.0", preparedQuery: prepared,
                store: habitStoreCache.store, now: barNow)
        }
        suite.expect(habitDecodeCount == 1 && habitStoreCache.store.count == 320,
               "a maximum learned-query store is decoded once, not once per keystroke")

        var digestCount = 0
        var preparationCache = CommandBarQueryHabits.PreparationCache()
        var lastPrepared = CommandBarQueryHabits.prepare("", key: habitKey)
        for length in 3...24 {
            lastPrepared = CommandBarQueryHabits.prepare(
                String("abcdefghijklmnopqrstuvwx".prefix(length)),
                key: habitKey,
                cache: &preparationCache) { prefix, _ in
                    digestCount += 1
                    return String(repeating: "0", count: 24 - String(prefix.count).count)
                        + String(prefix.count)
                }
        }
        suite.expect(digestCount == 24 && lastPrepared.keyCount == 24,
               "extending a query hashes only each newly-added prefix")
        _ = CommandBarQueryHabits.prepare(
            "abcdefghijkl", key: habitKey, cache: &preparationCache) { _, _ in
                digestCount += 1
                return "unused"
            }
        suite.expect(digestCount == 24,
               "deleting from a prepared query reuses its matching prefix slice")

        habitStoreCache.forgetAll()
        suite.expect(habitStoreCache.store.isEmpty,
               "forgetting all learned choices clears the decoded store immediately")
        habitStoreCache.record(preparedQuery: preparedWhat,
                               resultID: "action.screenshot", now: barNow)
        suite.expect(!habitStoreCache.store.isEmpty,
               "recording any durable result updates the decoded store immediately")
        habitStoreCache.remove(resultID: "action.screenshot")
        suite.expect(habitStoreCache.store.isEmpty,
               "forgetting one result updates the decoded store immediately")
        habitStoreCache.reload(encodedQueryHabits)
        suite.expect(habitStoreCache.store == queryHabits,
               "reloading preferences replaces the decoded store with persisted learning")

        let completedEmoji = CommandBarCompletion.completedQuery(
            current: ":fire", title: "🔥  fire", matchTitle: "fire")
        suite.expect(completedEmoji == ":fire"
                && CommandBarSearch.emojiQuery(from: completedEmoji) == "fire",
               "Tab completion retains emoji scope and the searchable name")
        for categoryQuery in ["fir", ""] {
            let completedCategoryEmoji = CommandBarCompletion.completedQuery(
                current: categoryQuery, title: "🔥  fire", matchTitle: "fire")
            suite.expect(completedCategoryEmoji == "fire"
                    && CommandBarSearch.emojiQuery(from: completedCategoryEmoji) == nil
                    && CommandBarSearch.rankedIndexes(
                        candidates: [CommandBarCandidate(index: 0, title: "fire")],
                        matching: completedCategoryEmoji) == [0],
                   "Tab keeps a selected Emoji category result searchable from a query or browse")
        }
        suite.expect(CommandBarCompletion.completedQuery(
            current: "whts", title: "Whatever", matchTitle: nil) == "Whatever",
               "ordinary Tab completion still uses the selected title")
        let learnedCompletion = CommandBarCompletion.queryForLearning(
            current: "Whatever", beforeCompletion: "whts")
        let retainedCompletion = CommandBarCompletion.retainedOriginal(
            "whts", completedValue: "Whatever", afterChangingTo: "Whatever")
        let editedCompletion = CommandBarCompletion.retainedOriginal(
            "whts", completedValue: "Whatever", afterChangingTo: "Whatever b")
        suite.expect(learnedCompletion == "whts" && retainedCompletion == "whts"
                && editedCompletion == nil,
               "Tab remembers the fuzzy search unless the completed field is edited")

        let learningDefaultsName = "com.vorssaint.tests.command-bar-learning"
        let learningDefaults = UserDefaults(suiteName: learningDefaultsName)!
        learningDefaults.removePersistentDomain(forName: learningDefaultsName)
        let firstInstallationKey = CommandBarLearning.installationKey(in: learningDefaults)
        let savedChoice = CommandBarQueryHabits.recording(
            [:], preparedQuery: CommandBarQueryHabits.prepare("wa", key: firstInstallationKey),
            resultID: "app.whatsapp", now: barNow)
        learningDefaults.set(CommandBarQueryHabits.encode(savedChoice),
                             forKey: DefaultsKey.commandBarQueryHabits)
        let reloadedKey = CommandBarLearning.installationKey(in: learningDefaults)
        let reloadedChoice = CommandBarQueryHabits.decode(
            learningDefaults.string(forKey: DefaultsKey.commandBarQueryHabits))
        suite.expect(reloadedKey == firstInstallationKey
                && CommandBarQueryHabits.boost(
                    for: "app.whatsapp",
                    preparedQuery: CommandBarQueryHabits.prepare("wa", key: reloadedKey),
                    store: reloadedChoice, now: barNow) > 0,
               "a chosen app keeps its search priority after loading preferences again")
        let savedEmoji = CommandBarQueryHabits.recording(
            reloadedChoice,
            preparedQuery: CommandBarQueryHabits.prepare("thumb", key: reloadedKey),
            resultID: "emoji.👍", now: barNow)
        learningDefaults.set(CommandBarQueryHabits.encode(savedEmoji),
                             forKey: DefaultsKey.commandBarQueryHabits)
        suite.expect(CommandBarQueryHabits.boost(
                    for: "emoji.👍",
                    preparedQuery: CommandBarQueryHabits.prepare(
                        "thumb", key: CommandBarLearning.installationKey(in: learningDefaults)),
                    store: CommandBarQueryHabits.decode(
                        learningDefaults.string(forKey: DefaultsKey.commandBarQueryHabits)),
                    now: barNow) > 0,
               "a chosen emoji keeps its search priority after loading preferences again")
        learningDefaults.set("usage", forKey: DefaultsKey.commandBarUsage)
        CommandBarLearning.forgetAll(in: learningDefaults)
        suite.expect(learningDefaults.object(forKey: DefaultsKey.commandBarUsage) == nil
                && learningDefaults.object(forKey: DefaultsKey.commandBarQueryHabits) == nil
                && learningDefaults.object(forKey: DefaultsKey.commandBarQueryHabitKey) != nil,
               "forgetting all learned use clears usage and query choices together")
        learningDefaults.set("invalid", forKey: DefaultsKey.commandBarQueryHabitKey)
        learningDefaults.set(CommandBarQueryHabits.encode(savedChoice),
                             forKey: DefaultsKey.commandBarQueryHabits)
        let replacementKey = CommandBarLearning.installationKey(in: learningDefaults)
        suite.expect(replacementKey.count == 32 && replacementKey != firstInstallationKey
                && learningDefaults.object(forKey: DefaultsKey.commandBarQueryHabits) == nil,
               "an invalid local key discards digests that can no longer be matched")
        learningDefaults.removePersistentDomain(forName: learningDefaultsName)

        let barSuggestions = CommandBarUsage.suggestionIDs(
            usage: barUsage,
            available: ["action.screenshot", "action.darkMode", "action.colorPicker", "action.ocr"],
            curated: ["action.colorPicker", "action.gone", "action.ocr"],
            limit: 3)
        suite.expect(barSuggestions == ["action.screenshot", "action.darkMode", "action.colorPicker"],
               "suggestions lead with the most used and fill with curated ones")
        suite.expect(CommandBarUsage.suggestionIDs(usage: [:],
                                             available: ["a", "b"],
                                             curated: ["c", "b", "a"],
                                             limit: 5) == ["b", "a"],
               "curated suggestions skip whatever is unavailable")

        // The ranking folds what was typed once and hands the folded letters to
        // every row in the pool. Both readings have to agree, or a name the
        // person gave would rank differently depending on which one asked.
        var foldedMemory = CommandBarQueryMemory()
        suite.expect(foldedMemory.boost(normalizedQuery: "pri", id: "app.primary") == 0,
               "a memory holding nothing is worth nothing for folded letters either")
        foldedMemory.record(query: "Primary", id: "app.primary", step: 1)
        suite.expect(foldedMemory.boost(normalizedQuery: CommandBarSearch.normalized("PRÍ"),
                                  id: "app.primary") > 0
                && foldedMemory.boost(normalizedQuery: CommandBarSearch.normalized("PRÍ"),
                                      id: "app.primary")
                    == foldedMemory.boost(query: "PRÍ", id: "app.primary"),
               "folded letters ask the query memory the same question the raw ones do")
        suite.expect(CommandBarPreferences.aliasHit(
                    "Códex", normalizedQuery: CommandBarSearch.normalized("CÓD")) == .prefix
                && CommandBarPreferences.aliasHit(
                    "Códex", normalizedQuery: CommandBarSearch.normalized("CÓD"))
                    == CommandBarPreferences.aliasHit("Códex", query: "CÓD"),
               "folded letters ask an alias the same question the raw ones do")

        // Both background passes guard on a few fields of a tuple they store
        // whole. Returning before the store would leave every field the guard
        // does not name at the reading it had when the named ones last moved.
        for (pass, marker) in [("refreshStorageAnswer", "cachedBootVolumeSpace = space"),
                               ("refreshSystemAnswers", "cachedMemory = memory")] {
            let parts = (commandBarCode
                .components(separatedBy: "private func \(pass)(").last ?? "")
                .components(separatedBy: "\n    private func ")
            let body = parts.first ?? ""
            suite.expect(parts.count > 1, "\(pass) finds the end of its own body")
            func offset(_ needle: String) -> Int {
                body.range(of: needle)
                    .map { body.distance(from: body.startIndex, to: $0.lowerBound) } ?? -1
            }
            let stored = offset(marker)
            let guarded = offset("guard changed else { return }")
            suite.expect(stored >= 0 && guarded > stored,
                   "\(pass) stores the whole sample before it decides whether the rows changed")
        }

    }
}

typealias ProductionInputSourceSelection = InputSourceSelection

/// Production borrow/restore methods with an inert input source and controlled
/// next-turn delivery; the machine's keyboard layout is never changed.
enum CommandBarInputSourceContract {
    typealias InputSourceSelection = Sources
    enum Preferences {
        static var standard: Preferences.Type { Self.self }
        static var enabled = true
        static func bool(forKey: String) -> Bool { enabled }
    }
    enum Sources {
        static var current = "original"
        static var canReadID = true
        static var acceptsSelection = true
        static var selected: [String] = []
        static func currentSourceID() -> String? { canReadID ? current : nil }
        static func currentReading() -> ProductionInputSourceSelection.Reading? {
            .init(id: current, code: current.uppercased(), name: current)
        }
        static func snapshots() -> [ProductionInputSourceSelection.Snapshot] {
            [.init(id: "original", isLayout: true, isASCIICapable: false),
             .init(id: "ascii", isLayout: true, isASCIICapable: true)]
        }
        static func asciiLayoutID(currentID: String?,
                                  snapshots: [ProductionInputSourceSelection.Snapshot]) -> String? {
            ProductionInputSourceSelection.asciiLayoutID(currentID: currentID, snapshots: snapshots)
        }
        static func select(sourceID: String) -> Bool {
            guard acceptsSelection else { return false }
            current = sourceID
            selected.append(sourceID)
            return true
        }
    }
    enum Queue {
        static var main: Queue.Type { Self.self }
        static var jobs: [() -> Void] = []
        static func async(execute action: @escaping () -> Void) { jobs.append(action) }
        static func sync(execute action: () -> Void) { action() }
        static func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
    }
    typealias NotchService = Island
    enum NotchSupport {
        static var notices = false
        static func routes(_ event: NotchEvent) -> Bool { notices && event == .inputSource }
    }
    final class Island {
        typealias InputSourceSelection = Sources
        static var instance: Island?
        static var shared: Island {
            if let instance { return instance }
            let island = Island()
            instance = island
            return island
        }
        var inputSourceID: String? = Sources.current
        var ownInputSourceID: String?
        var presented: [NotchNotice] = []
        func show(_ notice: NotchNotice) { presented.append(notice) }
    }
    class Fixture {
        typealias UserDefaults = Preferences
        typealias DispatchQueue = Queue
        var presentationID = UUID()
    }
    static func reset(notices: Bool) {
        Queue.jobs = []
        Sources.acceptsSelection = true
        Sources.canReadID = true
        Preferences.enabled = true
        NotchSupport.notices = notices
        InputSourceBorrow.restore()
        Sources.current = "original"
        Sources.selected = []
        Island.instance = notices ? Island() : nil
    }
    static func run(_ suite: TestSuite) {
        defer { CommandBarInputSourceContract.reset(notices: false) }
        func reset() -> Service {
            CommandBarInputSourceContract.reset(notices: true)
            return Service()
        }
        let normal = reset()
        normal.adoptASCIIInputSource()
        Island.shared.inputSourceChanged()
        normal.restoreSuspendedInputSource()
        suite.expect(Sources.current == "ascii", "closing inside a key event defers keyboard restoration")
        Queue.drain()
        suite.expect(Sources.selected == ["ascii", "original"] && InputSourceBorrow.restoreTo == nil,
                     "ordinary close restores the original layout exactly once")
        Island.shared.inputSourceChanged()
        suite.expect(Island.shared.presented.isEmpty,
                     "the borrowed layout and its return both leave the island's layout notice quiet")

        CommandBarInputSourceContract.reset(notices: false)
        let standalone = Service()
        standalone.adoptASCIIInputSource()
        Preferences.enabled = false
        standalone.restoreSuspendedInputSource()
        Queue.drain()
        suite.expect(Sources.selected == ["ascii", "original"] && Island.instance == nil,
                     "turning borrowing off while open still restores without loading the island")
        let unknown = reset()
        Sources.canReadID = false
        unknown.adoptASCIIInputSource()
        suite.expect(Sources.selected.isEmpty && InputSourceBorrow.restoreTo == nil,
                     "the bar cannot borrow a layout without knowing the source to return to")

        for coalesced in [false, true] {
            let manual = reset()
            manual.adoptASCIIInputSource()
            if !coalesced { Island.shared.inputSourceChanged() }
            Sources.current = "de"
            Island.shared.inputSourceChanged()
            Island.shared.inputSourceChanged()
            suite.expect(Island.shared.presented.map(\.title) == ["DE"],
                         "a manual switch immediately after borrowing appears once, even with coalesced notifications")
            Sources.current = "ascii"
            Island.shared.inputSourceChanged()
            suite.expect(Island.shared.presented.map(\.title) == ["DE", "ASCII"],
                         "returning manually to the borrowed source is no longer an app-owned switch")
            InputSourceBorrow.restore()
            Island.shared.inputSourceChanged()
            Sources.current = "fr"
            Island.shared.inputSourceChanged()
            suite.expect(Island.shared.presented.map(\.title) == ["DE", "ASCII", "FR"],
                         "restoration stays quiet without hiding the following manual switch")
        }
        let delayed = reset()
        delayed.adoptASCIIInputSource()
        Sources.current = "original"
        Island.shared.inputSourceChanged()
        Sources.current = "ascii"
        Island.shared.inputSourceChanged()
        suite.expect(Island.shared.presented.isEmpty,
                     "an unchanged reading before a delayed selection lands does not lose its quiet marker")
        let merged = reset()
        merged.adoptASCIIInputSource()
        InputSourceBorrow.restore()
        Island.shared.inputSourceChanged()
        Sources.current = "ascii"
        Island.shared.inputSourceChanged()
        suite.expect(Island.shared.presented.map(\.title) == ["ASCII"],
                     "coalesced borrowing and restoration cannot suppress a later manual change")
        let reopened = reset()
        reopened.adoptASCIIInputSource()
        reopened.restoreSuspendedInputSource()
        reopened.presentationID = UUID()
        reopened.adoptASCIIInputSource()
        Queue.drain()
        suite.expect(Sources.current == "ascii", "a stale close cannot switch the layout under the reopened bar")
        reopened.restoreSuspendedInputSource()
        reopened.restoreSuspendedInputSource()
        Queue.drain()
        suite.expect(Sources.selected == ["ascii", "original"] && InputSourceBorrow.restoreTo == nil,
                     "closing after a fast reopen restores the original layout without duplicate switches")
        for alreadyASCII in [false, true] {
            let untouched = reset()
            if alreadyASCII { Sources.current = "ascii" } else { Preferences.enabled = false }
            untouched.adoptASCIIInputSource()
            untouched.restoreSuspendedInputSource()
            Queue.drain()
            suite.expect(Sources.selected.isEmpty, "an ASCII or opted-out opening leaves the keyboard alone")
        }
        let disabledOnReopen = reset()
        disabledOnReopen.adoptASCIIInputSource()
        disabledOnReopen.restoreSuspendedInputSource()
        Preferences.enabled = false
        disabledOnReopen.presentationID = UUID()
        disabledOnReopen.adoptASCIIInputSource()
        Queue.drain()
        suite.expect(Sources.current == "original" && InputSourceBorrow.restoreTo == nil,
                     "reopening with borrowing disabled completes the previous restoration")
        let refusedRestore = reset()
        refusedRestore.adoptASCIIInputSource()
        Sources.acceptsSelection = false
        refusedRestore.restoreSuspendedInputSource()
        Queue.drain()
        suite.expect(Sources.current == "ascii" && InputSourceBorrow.restoreTo == "original",
                     "a rejected restoration keeps its original source available for retry")
        Sources.acceptsSelection = true
        refusedRestore.restoreSuspendedInputSource()
        Queue.drain()
        suite.expect(Sources.current == "original" && InputSourceBorrow.restoreTo == nil,
                     "a later accepted restoration releases the borrowing obligation")
        let terminating = reset()
        terminating.adoptASCIIInputSource()
        terminating.restoreSuspendedInputSource()
        InputSourceBorrow.restore()
        suite.expect(Sources.current == "original" && InputSourceBorrow.restoreTo == nil,
                     "termination restores the borrowed source without waiting for the run loop")
        Queue.drain()
        suite.expect(Sources.selected == ["ascii", "original"],
                     "a pending normal close cannot repeat a completed termination restoration")
        let refused = reset()
        Sources.acceptsSelection = false
        refused.adoptASCIIInputSource()
        refused.restoreSuspendedInputSource()
        Queue.drain()
        suite.expect(Sources.current == "original" && InputSourceBorrow.restoreTo == nil,
                     "a refused source switch never creates a restoration obligation")
    }
}

/// The delegate's real termination callback runs in real default and modal
/// run-loop modes, with inert replies and input sources. No app quits or layout changes.
enum CommandBarTerminationContract {
    final class Application {
        enum TerminateReply { case terminateNow, terminateLater, terminateCancel }
        var replies: [Bool] = []
        var sourceAtReply: [String] = []
        func reply(toApplicationShouldTerminate accepted: Bool) {
            sourceAtReply.append(CommandBarInputSourceContract.Sources.current)
            replies.append(accepted)
        }
    }
    enum Bar {
        static var instance: CommandBarInputSourceContract.Service?
        static var shared: CommandBarInputSourceContract.Service {
            if let instance { return instance }
            let bar = CommandBarInputSourceContract.Service()
            instance = bar
            return bar
        }
    }
    enum Finder {
        static var io = FinderNewFileIO()
        static var closing = false
        static func beginTermination() -> Bool {
            closing = true
            return !io.isIdle
        }
        static func finishPendingIOBeforeTermination(_ completion: @escaping () -> Void) {
            io.whenIdle(completion)
        }
        static func cancelTermination() { closing = false }
    }
    final class Recorder {
        static var shared = Recorder()
        enum Phase { case idle, recording, finishing, finishingVideo }
        var phase: Phase = .idle
        var now = SuspendingClock.now
        var videoQuitDeadline: SuspendingClock.Instant?
        var closing = false
        var stopRequests = 0
        var onFinish: (() -> Void)?

        func shouldCancelTerminationForVideo() -> Bool {
            RecorderSupport.shouldCancelVideoQuit(isFinishing: phase == .finishingVideo || phase == .finishing,
                                                  isAudioOnly: phase != .finishingVideo,
                                                  deadline: &videoQuitDeadline, now: now)
        }

        func beginTermination() -> Bool {
            closing = true
            if phase == .recording {
                stopRequests += 1
                phase = .finishing
            }
            return phase == .finishing
        }
        func finishAudioBeforeTermination(_ completion: @escaping () -> Void) {
            if phase == .finishing { onFinish = completion }
            else { completion() }
        }
        func cancelTermination() { closing = false }
        func finish() {
            phase = .idle
            let completion = onFinish
            onFinish = nil
            completion?()
        }
    }
    final class Runtime {
        static var shared = Runtime()
        var relaunchAllowed = true
        var relaunchRequested = false
        var preparationCount = 0
        var idleAtPreparation = false
        func cancelRelaunch() { relaunchRequested = false }
        func prepareRelaunchIfRequested() -> Bool {
            preparationCount += 1
            idleAtPreparation = Finder.io.isIdle
            return relaunchAllowed
        }
    }
    class Fixture {
        typealias ScreenRecorderService = Recorder
        typealias ScreenCaptureService = ScreenshotCountdownTests.ScreenCaptureService
        typealias NSApplication = Application
        typealias CommandBarService = Bar
        typealias NotchService = CommandBarInputSourceContract.Island
        typealias InputSourceBorrow = CommandBarInputSourceContract.InputSourceBorrow
        typealias FinderNewFileService = Finder
        typealias FeatureRuntime = Runtime
        var terminationPreparationPending = false
        var quittingForBundleChange = false
    }
    // The actual FeatureRuntime relaunch methods are extracted alongside
    // the delegate. Replace only the process launch and termination edges.
    class RelaunchFixture {
        struct SpawnFailure: Error {}
        final class App {
            var quitRequests = 0
            func terminate(_ sender: Any?) { quitRequests += 1 }
        }
        enum DetachedProcess {
            static var attempts = 0
            static var allowed = true
            static var arguments: [String] = []
            static func spawn(_ path: String, _ args: [String]) throws -> Int {
                attempts += 1
                arguments = [path] + args
                guard allowed else { throw SpawnFailure() }
                return 1
            }
        }
        let NSApp = App()
        var relaunchRequested = false
    }
    static func run(_ suite: TestSuite) {
        func reset(borrowed: Bool) -> (Host, Application) {
            Recorder.shared = Recorder()
            Finder.io = FinderNewFileIO()
            Finder.closing = false
            Runtime.shared = Runtime()
            Bar.instance = nil
            CommandBarInputSourceContract.reset(notices: false)
            if borrowed {
                CommandBarInputSourceContract.Service().adoptASCIIInputSource()
                CommandBarInputSourceContract.Sources.selected = []
            }
            return (Host(), Application())
        }
        func awaitReply(_ app: Application, mode: RunLoop.Mode = .default) {
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            while app.replies.isEmpty && ProcessInfo.processInfo.systemUptime < deadline {
                _ = RunLoop.current.run(mode: mode, before: Date(timeIntervalSinceNow: 0.005))
            }
        }
        defer {
            Bar.instance = nil
            CommandBarInputSourceContract.reset(notices: false)
        }
        let (idle, idleApp) = reset(borrowed: false)
        suite.expect(idle.applicationShouldTerminate(idleApp) == .terminateNow
                     && idleApp.replies.isEmpty,
                     "termination without a borrowed layout does not create an asynchronous reply")
        suite.expect(Bar.instance == nil && CommandBarInputSourceContract.Island.instance == nil,
                     "idle quit leaves an unavailable bar and island unloaded")
        let (host, app) = reset(borrowed: true)
        let capture = ScreenshotCountdownTests.ScreenCaptureService.shared
        var captured = false
        capture.performAfterDelay(3) { captured = true }
        suite.expect(host.applicationShouldTerminate(app) == .terminateLater
                     && CommandBarInputSourceContract.Sources.selected.isEmpty && app.replies.isEmpty,
                     "a quit request returns before restoring its input source or replying")
        for _ in 0..<3 { ScreenshotCountdownTests.Clock.main.advance() }
        suite.expect(!captured && capture.countdown == nil, "quitting cancels a screenshot before an asynchronous reply")
        suite.expect(host.applicationShouldTerminate(app) == .terminateLater,
                     "a repeated quit waits for the same pending restoration")
        awaitReply(app)
        suite.expect(app.replies == [true] && app.sourceAtReply == ["original"]
                     && CommandBarInputSourceContract.Sources.selected == ["original"],
                     "the next run-loop turn restores once before sending the single quit reply")
        suite.expect(!host.terminationPreparationPending
                     && CommandBarInputSourceContract.InputSourceBorrow.restoreTo == nil,
                     "completed termination preparation releases its pending state")
        suite.expect(Bar.instance == nil && CommandBarInputSourceContract.Island.instance == nil,
                     "quit restores a borrowed layout without loading the bar or the island")
        let (restoredHost, restoredApp) = reset(borrowed: true)
        _ = restoredHost.applicationShouldTerminate(restoredApp)
        CommandBarInputSourceContract.InputSourceBorrow.restore()
        suite.expect(restoredHost.applicationShouldTerminate(restoredApp) == .terminateLater,
                     "a repeated quit cannot bypass an already queued reply after another path restored")
        awaitReply(restoredApp)
        suite.expect(restoredApp.replies == [true]
                     && CommandBarInputSourceContract.Sources.selected == ["original"],
                     "an earlier successful restoration is not selected again before the pending reply")
        let (refusedHost, refusedApp) = reset(borrowed: true)
        CommandBarInputSourceContract.Sources.acceptsSelection = false
        _ = refusedHost.applicationShouldTerminate(refusedApp)
        awaitReply(refusedApp)
        suite.expect(refusedApp.replies == [true]
                     && CommandBarInputSourceContract.InputSourceBorrow.restoreTo == "original"
                     && !refusedHost.terminationPreparationPending,
                     "an unavailable original layout cannot strand termination waiting for a reply")

        // AppKit's terminate-later loop can be nested inside a main-queue
        // callback. That queue cannot drain another block until the modal
        // loop returns, so the restoration must be serviced by the loop itself.
        let (modalHost, modalApp) = reset(borrowed: true)
        var modalLoopFinished = false
        var repliedInsideModalLoop = false
        DispatchQueue.main.async {
            let decision = modalHost.applicationShouldTerminate(modalApp)
            suite.expect(decision == .terminateLater && modalApp.replies.isEmpty,
                         "a main-queue quit defers its reply before entering the modal loop")
            awaitReply(modalApp, mode: .modalPanel)
            repliedInsideModalLoop = modalApp.replies == [true]
                && modalApp.sourceAtReply == ["original"]
                && !modalHost.terminationPreparationPending
            modalLoopFinished = true
        }
        let modalDeadline = ProcessInfo.processInfo.systemUptime + 3
        while !modalLoopFinished && ProcessInfo.processInfo.systemUptime < modalDeadline {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
        }
        suite.expect(modalLoopFinished && repliedInsideModalLoop,
                     "restoration and reply finish inside a modal loop nested in the main queue")
        // A regression may only deliver after leaving the modal mode; drain
        // that reply before fixture cleanup while retaining the failed verdict.
        awaitReply(modalApp)

        // A Finder request can need main-thread preflight inside the same
        // nested modal loop. The restart helper must not start until I/O and
        // its main-thread completion (including follow-on cleanup) finish.
        let (finderHost, finderApp) = reset(borrowed: true)
        let io = Finder.io
        let release = DispatchSemaphore(value: 0)
        let started = DispatchSemaphore(value: 0)
        let wrote = DispatchSemaphore(value: 0)
        let cleaned = DispatchSemaphore(value: 0)
        var committed = false
        io.enqueue({
            started.signal()
            _ = release.wait(timeout: .now() + 5)
            if io.checkOnMain({ Thread.isMainThread && Finder.closing }) {
                wrote.signal()
                return true
            }
            return false
        }, completion: { result in
            committed = result && Thread.isMainThread
            io.enqueue { cleaned.signal() }
        })
        suite.expect(started.wait(timeout: .now() + 2) == .success,
                     "Finder termination fixture has an accepted operation")
        var finderLoopFinished = false
        DispatchQueue.main.async {
            suite.expect(finderHost.applicationShouldTerminate(finderApp) == .terminateLater
                         && Finder.closing && finderApp.replies.isEmpty
                         && Runtime.shared.preparationCount == 0,
                         "quit closes admission but does not reply or start the relaunch helper before I/O")
            suite.expect(finderHost.applicationShouldTerminate(finderApp) == .terminateLater,
                         "repeated termination shares the pending Finder barrier")
            release.signal()
            awaitReply(finderApp, mode: .modalPanel)
            finderLoopFinished = true
        }
        let finderDeadline = ProcessInfo.processInfo.systemUptime + 4
        while !finderLoopFinished && ProcessInfo.processInfo.systemUptime < finderDeadline {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
        }
        suite.expect(finderLoopFinished && finderApp.replies == [true]
                     && wrote.wait(timeout: .now()) == .success && committed
                     && cleaned.wait(timeout: .now()) == .success,
                     "Finder preflight, I/O, main completion and cleanup drain in the nested modal loop")
        suite.expect(Runtime.shared.preparationCount == 1 && Runtime.shared.idleAtPreparation
                     && finderApp.sourceAtReply == ["original"],
                     "the relaunch helper is prepared once after Finder I/O and input source restoration")
        awaitReply(finderApp)

        for phase in [Recorder.Phase.recording, .finishing] {
            let (audioHost, audioApp) = reset(borrowed: false)
            Recorder.shared.phase = phase
            suite.expect(audioHost.applicationShouldTerminate(audioApp) == .terminateLater
                         && audioHost.applicationShouldTerminate(audioApp) == .terminateLater,
                         "ordinary quit waits for active and already-finishing audio")
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            suite.expect(audioApp.replies.isEmpty && Runtime.shared.preparationCount == 0 && Recorder.shared.closing
                         && Recorder.shared.stopRequests == (phase == .recording ? 1 : 0),
                         "the relaunch and quit reply wait for finalization without a second Stop")
            Recorder.shared.finish()
            awaitReply(audioApp, mode: .modalPanel)
            suite.expect(audioApp.replies == [true] && Runtime.shared.preparationCount == 1
                         && !audioHost.terminationPreparationPending
                         && Bar.instance == nil && CommandBarInputSourceContract.Island.instance == nil,
                         "finalized audio releases exactly one deferred AppKit reply")
        }

        let (both, bothApp) = reset(borrowed: true)
        let releaseFinder = DispatchSemaphore(value: 0)
        Finder.io.enqueue { _ = releaseFinder.wait(timeout: .now() + 4) }
        Recorder.shared.phase = .finishing
        Runtime.shared.relaunchAllowed = false
        suite.expect(both.applicationShouldTerminate(bothApp) == .terminateLater, "quit waits for both active services")
        Recorder.shared.finish()
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        suite.expect(bothApp.replies.isEmpty && Runtime.shared.preparationCount == 0,
                     "finished audio cannot release a quit while Finder still has pending I/O")
        releaseFinder.signal()
        awaitReply(bothApp, mode: .modalPanel)
        suite.expect(bothApp.replies == [false] && bothApp.sourceAtReply == ["original"]
                     && !Finder.closing && !Recorder.shared.closing && !both.terminationPreparationPending
                     && Bar.instance == nil && CommandBarInputSourceContract.Island.instance == nil,
                     "refusing relaunch after both barriers restores input and reopens both services")

        let (failedHost, failedApp) = reset(borrowed: false)
        Runtime.shared.relaunchAllowed = false
        suite.expect(failedHost.applicationShouldTerminate(failedApp) == .terminateCancel
                     && !Finder.closing && !Recorder.shared.closing && failedApp.replies.isEmpty,
                     "a failed restart helper cancels an idle quit and reopens Finder admission")
        let (failedAsyncHost, failedAsyncApp) = reset(borrowed: true)
        Runtime.shared.relaunchAllowed = false
        _ = failedAsyncHost.applicationShouldTerminate(failedAsyncApp)
        awaitReply(failedAsyncApp)
        suite.expect(failedAsyncApp.replies == [false] && !Finder.closing && !Recorder.shared.closing
                     && !failedAsyncHost.terminationPreparationPending,
                     "a failed restart helper also cancels deferred quit and reopens admission")

        typealias Spawn = RelaunchFixture.DetachedProcess
        Spawn.attempts = 0
        Spawn.allowed = true
        Spawn.arguments = []
        defer {
            Spawn.attempts = 0
            Spawn.allowed = true
            Spawn.arguments = []
        }
        let relaunch = RelaunchHost()
        suite.expect(relaunch.prepareRelaunchIfRequested() && Spawn.attempts == 0,
                     "normal quit needs no restart helper")
        relaunch.relaunchApp()
        suite.expect(relaunch.relaunchRequested && relaunch.NSApp.quitRequests == 1 && Spawn.attempts == 0,
                     "relaunch requests termination without starting its timeout")
        suite.expect(relaunch.prepareRelaunchIfRequested() && Spawn.attempts == 1
                     && !relaunch.relaunchRequested
                     && Spawn.arguments.contains("vorssaint-relaunch"),
                     "the real relaunch preparation starts the helper only at quit approval")
        suite.expect(relaunch.prepareRelaunchIfRequested() && Spawn.attempts == 1,
                     "repeated preparation does not spawn another helper")
        Spawn.allowed = false
        relaunch.relaunchApp()
        suite.expect(!relaunch.prepareRelaunchIfRequested() && Spawn.attempts == 2
                     && !relaunch.relaunchRequested,
                     "a failed helper launch refuses termination without retaining the restart request")
    }
}

enum CommandBarAppSortContract {
    static func run(_ suite: TestSuite) {
        typealias Row = (key: String, title: String)
        let rows: [Row] = [("mail", "Mail"), ("app10", "App 10"), ("app2", "App 2"),
                           ("safari", "Safari"), ("notes", "Notes")]
        let aliases = ["safari": "web", "mail": "inbox", "notes": ""]
        let shortcuts = ["notes": GlobalShortcut(keyCode: 45, modifiers: [.option, .command]),
                         "mail": GlobalShortcut(keyCode: 11, modifiers: [.option, .command])]
        let pins: Set<String> = ["safari", "app2"]
        func order(_ column: CommandBarAppSort.Column, ascending: Bool = true) -> [String] {
            CommandBarAppSort.sorted(rows, by: column, ascending: ascending,
                                     title: \.title, key: \.key, aliases: aliases,
                                     shortcuts: shortcuts, pins: pins).map(\.key)
        }

        suite.expect(order(.name) == ["app2", "app10", "mail", "notes", "safari"],
                     "the name column keeps the numeric-aware order the table always had")
        suite.expect(order(.name, ascending: false) == ["safari", "notes", "mail", "app10", "app2"],
                     "the name column can be reversed")
        let byShortcut = order(.shortcut)
        suite.expect(Set(byShortcut.prefix(2)) == ["mail", "notes"]
                        && Array(byShortcut.suffix(3)) == ["app2", "app10", "safari"],
                     "assigned shortcuts come first and unassigned rows follow by name")
        let reversedShortcut = order(.shortcut, ascending: false)
        suite.expect(Array(reversedShortcut.prefix(2).reversed()) == Array(byShortcut.prefix(2))
                        && Array(reversedShortcut.suffix(3)) == ["app2", "app10", "safari"],
                     "reversing the shortcut column keeps unassigned rows at the bottom")
        suite.expect(order(.alias) == ["mail", "safari", "app2", "app10", "notes"],
                     "aliases sort by text, and an empty alias counts as none")
        suite.expect(order(.alias, ascending: false) == ["safari", "mail", "app2", "app10", "notes"],
                     "reversing the alias column keeps rows without one at the bottom")
        suite.expect(order(.pinned) == ["app2", "safari", "app10", "mail", "notes"],
                     "pinned rows come first, each group ordered by name")
        suite.expect(order(.pinned, ascending: false) == ["app10", "mail", "notes", "app2", "safari"],
                     "reversing the pinned column puts unpinned rows first")
        let same = GlobalShortcut(keyCode: 11, modifiers: [.command])
        let tied = CommandBarAppSort.sorted(rows, by: .shortcut, ascending: false,
                                            title: \.title, key: \.key, aliases: [:],
                                            shortcuts: ["safari": same, "mail": same], pins: [])
        suite.expect(tied.prefix(2).map(\.key) == ["mail", "safari"],
                     "equal shortcuts fall back to the name in either direction")
    }
}

/// Runs the production Command Bar process load against a process list whose
/// raw order matches none of the Kill Process page's sorts.
enum CommandBarKillProcessOrderContract {
    enum Preferences {
        static var standard: Preferences.Type { Self.self }
        static func bool(forKey: String) -> Bool { true }
    }
    enum Feature {
        case killProcess
        var isAvailable: Bool { true }
    }
    struct Lifecycle {
        func acceptsHomeUpdates(_ id: UUID, isVisible: Bool) -> Bool { true }
    }
    struct Entry {
        let pid: pid_t
        let name: String
        let cpuPercent: Double
        let memoryBytes: Double
    }
    enum Catalog {
        static func killProcessEntries(_ processes: [Entry], killStrings: KillProcessFeatureStrings) -> [String] {
            processes.map(\.name)
        }
    }
    final class Processes {
        typealias KillProcessEntry = Entry
        enum SortBy { case cpu, memory, name, pid }
        static let shared = Processes()
        var entries: [Entry] = []
        var sortBy = SortBy.cpu
        var sortAscending = false
        func refresh(_ completion: @escaping () -> Void) { completion() }
    }
    class Fixture {
        typealias UserDefaults = Preferences
        typealias AppFeature = Feature
        typealias KillProcessService = Processes
        typealias CommandBarCatalog = Catalog
        var killProcessEntries: [String] = []
        var killProcessEntriesLoading = false
        var presentationLifecycle = Lifecycle()
        var presentationID = UUID()
        var isVisible = true
        func indexEntries() {}
        func refreshResults() {}
    }
    static func run(_ suite: TestSuite) {
        let processes = Processes.shared
        processes.entries = [Entry(pid: 30, name: "Mail", cpuPercent: 5, memoryBytes: 900),
                             Entry(pid: 10, name: "Xcode", cpuPercent: 1, memoryBytes: 100),
                             Entry(pid: 20, name: "Browser", cpuPercent: 40, memoryBytes: 500)]
        for (sort, ascending, expected) in [(Processes.SortBy.cpu, false, ["Browser", "Mail", "Xcode"]),
                                            (.memory, false, ["Mail", "Browser", "Xcode"]),
                                            (.name, true, ["Browser", "Mail", "Xcode"])] {
            processes.sortBy = sort
            processes.sortAscending = ascending
            let service = Service()
            service.loadKillProcessEntries(for: service.presentationID)
            suite.expect(service.killProcessEntries == expected,
                         "the Command Bar lists processes in the Kill Process page's \(sort) order, found \(service.killProcessEntries)")
        }
    }
}

/// The app list read from folders the person added, while those folders
/// change under a slow scan: only the scan of the folders now saved may show
/// its list or run the app shortcut that waits for it.
enum CommandBarAppScanContract {
    enum Preferences {
        static var standard: Preferences.Type { Self.self }
        static var folders = ""
        static func string(forKey key: String) -> String? { key == DefaultsKey.commandBarAppFolders ? folders : nil }
        static func bool(forKey: String) -> Bool { false }
    }
    enum Feature {
        case commandBar, uninstaller
        static var enabled = true
        var isAvailable: Bool { Feature.enabled }
    }
    enum Background {
        static func async(execute work: @escaping () -> Void) { work() }
    }
    /// Scans finish in whatever order a test lands them.
    enum Queue {
        static var main: Queue.Type { Self.self }
        static var landings: [() -> Void] = []
        static func global(qos: DispatchQoS.QoSClass) -> Background.Type { Background.self }
        static func async(execute work: @escaping () -> Void) { landings.append(work) }
    }
    struct Lifecycle {
        func acceptsSharedCacheCompletion(startedBy _: UUID, currentID: UUID, isVisible: Bool) -> Bool { true }
    }
    static let mail = InstalledApps.InstalledApp(id: "/Applications/Mail.app", name: "Mail", bundleID: "com.apple.mail",
                                                 url: URL(fileURLWithPath: "/Applications/Mail.app"), isSystem: false)
    /// Where Tool lives decides its key, as for any app only an added folder holds.
    static let toolKey = "app./Volumes/Disk/Apps/Tool.app"
    class Fixture {
        typealias UserDefaults = Preferences
        typealias AppFeature = Feature
        typealias DispatchQueue = Queue
        var appScan = CommandBarAppScan()
        var appsLoading = false
        var cachedApps: [InstalledApps.InstalledApp] = []
        var uninstallableAppIDs = Set<String>()
        var pendingAppShortcut = CommandBarRowShortcuts.PendingAppLaunch()
        var rowShortcuts = [CommandBarAppScanContract.toolKey: GlobalShortcut(keyCode: 17, modifiers: [.command, .option])]
        var presentationLifecycle = Lifecycle()
        var presentationID = UUID()
        var isVisible = true
        var rebuilds = 0
        /// What each run found: the key, and whether the list then held the tool.
        var runs: [(key: String, listed: Bool)] = []
        /// Each added folder holds one app, Tool.
        static func scanApplications(folders: String, listsUninstallable: Bool)
            -> ([InstalledApps.InstalledApp], Set<String>) {
            ([mail] + addedApplicationFolders(folders).map { folder in
                var tool = InstalledApps.InstalledApp(
                    id: folder.path + "/Tool.app", name: "Tool", bundleID: "com.example.Tool",
                    url: folder.appendingPathComponent("Tool.app"), isSystem: false)
                tool.addedFolder = folder.path
                return tool
            }, [])
        }
        static func addedApplicationFolders() -> [URL] { addedApplicationFolders(Preferences.folders) }
        static func addedApplicationFolders(_ raw: String) -> [URL] {
            raw.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: true) }
        }
        func refreshApplications() { (self as? Service)?.loadAppsIfNeeded(for: presentationID) }
        func rebuildRunningEntries() { rebuilds += 1 }
        func refreshResults() {}
        func runRow(withStableKey key: String, refreshAppsIfMissing: Bool) {
            runs.append((key, cachedApps.contains { CommandBarRowShortcuts.appKey(for: $0) == key }))
        }
    }
    static func run(_ suite: TestSuite) {
        defer { Queue.landings = []; Preferences.folders = ""; Feature.enabled = true }
        func land() { if !Queue.landings.isEmpty { Queue.landings.removeFirst()() } }

        // A shortcut for an app in a folder added while the first scan ran.
        Preferences.folders = ""
        let adding = Service()
        adding.pendingAppShortcut.schedule(toolKey, in: adding.rowShortcuts)
        adding.refreshApplications()
        Preferences.folders = "/Volumes/Disk/Apps"
        adding.appFoldersChanged()
        suite.expect(Queue.landings.count == 2, "a change to the folders starts its scan without waiting")
        land()
        suite.expect(adding.cachedApps.isEmpty && adding.runs.isEmpty && adding.appsLoading,
                     "the scan of the old folders lands unseen and leaves the waiting shortcut alone")
        land()
        suite.expect(adding.runs.map(\.key) == [toolKey] && adding.runs.allSatisfy(\.listed) && !adding.appsLoading,
                     "the scan of the saved folders runs the shortcut with the new folder's app listed")

        // A shortcut for an app in a folder removed while a scan ran.
        Queue.landings = []
        Preferences.folders = "/Volumes/Disk/Apps"
        let removing = Service()
        removing.refreshApplications()
        land()
        suite.expect(removing.cachedApps.count == 2, "an added folder's app is listed")
        removing.refreshApplications()
        removing.pendingAppShortcut.schedule(toolKey, in: removing.rowShortcuts)
        Preferences.folders = ""
        removing.appFoldersChanged()
        suite.expect(removing.cachedApps.map(\.name) == ["Mail"],
                     "taking a folder off drops its apps at once, before any scan lands")
        land()
        suite.expect(removing.runs.isEmpty && removing.cachedApps.map(\.name) == ["Mail"],
                     "the scan that still read the removed folder neither lists its app again nor runs it")
        land()
        suite.expect(removing.runs.map(\.key) == [toolKey] && !removing.runs.contains(where: \.listed),
                     "the waiting shortcut is tried on the current list, where the removed app is gone")

        // Nested folders: an app the outer one brought in is still under the inner one.
        Queue.landings = []
        Preferences.folders = "/Volumes/Ext/Apps"
        let nested = Service()
        var inner = InstalledApps.InstalledApp(id: "/Volumes/Ext/Apps/Tool.app", name: "Tool", bundleID: nil,
                                               url: URL(fileURLWithPath: "/Volumes/Ext/Apps/Tool.app"), isSystem: false)
        inner.addedFolder = "/Volumes/Ext"
        var outer = InstalledApps.InstalledApp(id: "/Volumes/Ext/Old.app", name: "Old", bundleID: nil,
                                               url: URL(fileURLWithPath: "/Volumes/Ext/Old.app"), isSystem: false)
        outer.addedFolder = "/Volumes/Ext"
        nested.cachedApps = [mail, inner, outer]
        nested.appFoldersChanged()
        suite.expect(nested.cachedApps.map(\.name) == ["Mail", "Tool"],
                     "taking off an outer folder keeps an app a remaining folder still holds")

        // The other way round: the outer folder's walk stops two levels down.
        Queue.landings = []
        Preferences.folders = "/Volumes/Ext"
        let deep = Service()
        var vendor = InstalledApps.InstalledApp(id: "/Volumes/Ext/Apps/Vendor/Tool.app", name: "Tool", bundleID: nil,
                                                url: URL(fileURLWithPath: "/Volumes/Ext/Apps/Vendor/Tool.app"),
                                                isSystem: false)
        vendor.addedFolder = "/Volumes/Ext/Apps"
        var near = InstalledApps.InstalledApp(id: "/Volumes/Ext/Apps/Near.app", name: "Near", bundleID: nil,
                                              url: URL(fileURLWithPath: "/Volumes/Ext/Apps/Near.app"), isSystem: false)
        near.addedFolder = "/Volumes/Ext/Apps"
        deep.cachedApps = [mail, vendor, near]
        deep.appFoldersChanged()
        suite.expect(deep.cachedApps.map(\.name) == ["Mail", "Near"],
                     "taking off an inner folder drops an app the outer folder's walk can't reach")

        // Folders saved without a refresh being asked for.
        Queue.landings = []
        Preferences.folders = ""
        let quiet = Service()
        quiet.pendingAppShortcut.schedule(toolKey, in: quiet.rowShortcuts)
        quiet.refreshApplications()
        Preferences.folders = "/Volumes/Disk/Apps"
        land()
        suite.expect(quiet.cachedApps.isEmpty && quiet.runs.isEmpty && Queue.landings.count == 1 && quiet.appsLoading,
                     "a scan whose folders were changed behind it scans again instead of showing its list")
        land()
        suite.expect(quiet.cachedApps.count == 2 && !quiet.appsLoading, "and the scan after it is shown")
        suite.expect(quiet.runs.map(\.key) == [toolKey] && quiet.runs.allSatisfy(\.listed),
                     "a shortcut waiting through that rescan runs once the scan of the saved folders lands")

        // The bar turned off while a scan ran.
        Queue.landings = []
        let off = Service()
        off.pendingAppShortcut.schedule(toolKey, in: off.rowShortcuts)
        off.refreshApplications()
        Feature.enabled = false
        land()
        Feature.enabled = true
        suite.expect(off.cachedApps.isEmpty && off.runs.isEmpty && !off.appsLoading,
                     "a scan landing after the bar was turned off shows nothing, runs nothing and stops loading")
    }
}

/// The drop that carries the bar out of the island answers the person while
/// it falls: typing hurries it, and closing it sends it back up the way it
/// came instead of making it vanish. Each body is cut at the next
/// declaration, so a moved or renamed site fails here.
enum CommandBarDropletContract {
    static func run(_ suite: TestSuite) {
        func code(_ path: String) -> String {
            ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
                .components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
        }
        func body(_ source: String, _ signature: String) -> String {
            let parts = source.components(separatedBy: signature)
            guard parts.count > 1 else { return "" }
            return parts[1].components(separatedBy: "\n    func ").first?
                .components(separatedBy: "\n    private func ").first ?? ""
        }
        let droplet = code("Sources/Vorssaint/UI/CommandBar/CommandBarDroplet.swift")
        let view = code("Sources/Vorssaint/UI/CommandBar/CommandBarView.swift")

        let typing = view.components(separatedBy: ".onChange(of: service.query) { _, query in").dropFirst().first ?? ""
        suite.expect((typing.components(separatedBy: "}").first ?? "")
                        .contains("if !query.isEmpty, service.presentation == .droplet { CommandBarDroplet.shared.hurry("),
                     "typing while the drop falls hurries it")

        let service = code("Sources/Vorssaint/Services/CommandBar/CommandBarService.swift")
        let monitor = service.components(separatedBy: "keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown)")
            .dropFirst().first ?? ""
        let early = monitor.range(of: "if self.presentation == .droplet, event.keyCode != 53 { CommandBarDroplet.shared.hurry() }")
        let composing = monitor.range(of: "if self.fieldIsComposing(in: panel) { return event }")
        suite.expect(early != nil && composing != nil && early!.lowerBound < composing!.lowerBound,
                     "a key while the drop falls shows the bar before the field or its search takes the key")
        let shows = service.components(separatedBy: "CommandBarDroplet.shared.drop(from: island").dropFirst().first?
            .components(separatedBy: "\n            return\n").first ?? ""
        suite.expect(shows.contains("panel.alphaValue = 1") && shows.contains("layer.add(appear, forKey: \"appear\")")
                     && !shows.contains("animator()"),
                     "the bar shows at once and fades in through Core Animation, not through main thread alpha steps")
        let revealed = shows.components(separatedBy: "panel.alphaValue = 1").dropFirst().first ?? ""
        suite.expect(revealed.contains("panel.makeKey()") && revealed.contains("self.focusField(in: panel)"),
                     "the bar takes the keyboard again once the drop shows it, as the window bar does")

        let hurry = body(droplet, "func hurry() {")
        suite.expect(hurry.contains("guard falling, let fall, let reveal else { return }")
                     && hurry.contains("generation += 1") && hurry.contains("stage.removeAnimation(forKey: \"reveal\")")
                     && hurry.contains("fall.motion.remainder(from:") && hurry.contains("reveal(length)")
                     && hurry.contains("fadeOut(current, duration: length)") && hurry.contains("CATransaction.flush()")
                     && hurry.contains("mascot.root.opacity = 0"),
                     "typing as the drop falls shows the bar at once and plays the rest of the fall under it")

        let retract = body(droplet, "func retract(from bar: CGRect, look: NotchMascotLook, mood: NotchMascotMood) {")
        let rewindCall = retract.range(of: "if falling, !Self.reducesMotion, rewind(homecoming: mood) { return }")
        let cancelCall = retract.range(of: "cancel()")
        suite.expect(rewindCall != nil && cancelCall != nil && rewindCall!.lowerBound < cancelCall!.lowerBound,
                     "closing a drop that still falls rewinds it before anything cancels it")

        let rewind = body(droplet, "private func rewind(homecoming mood: NotchMascotMood) -> Bool {")
        suite.expect(rewind.contains("generation += 1") && rewind.contains("stage.removeAnimation(forKey: \"reveal\")")
                     && rewind.contains("fall.motion.rewound(from:")
                     && rewind.contains("self.panel?.orderOut(nil)")
                     && rewind.contains("NotchService.shared.setMascotInBar(false, homecoming: mood)"),
                     "a rewound drop never shows the bar, rises as motion of its own and brings the companion home")
        // Played backward through the layer's clock, Core Animation drops the
        // fill before the first frame and the bar's shape flashes. The way
        // back is a motion of its own instead.
        suite.expect(!droplet.contains(".speed") && !droplet.contains("timeOffset"),
                     "no drop plays by changing the layer's clock")

        let reveal = droplet.components(separatedBy: "self.falling = false").dropFirst().first ?? ""
        let shown = reveal.range(of: "revealed(0)")
        let fade = reveal.range(of: "self.fadeOut(current)")
        suite.expect(shown != nil && fade != nil && shown!.lowerBound < fade!.lowerBound,
                     "a landed drop hands over to the bar as is, then fades off it")
    }
}
