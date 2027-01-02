// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LocalizationTests {
    static let languages: [(AppLanguage, Strings)] = [
        (.enUS, .enUS), (.nl, .nl), (.ptBR, .ptBR), (.tr, .tr), (.ru, .ru), (.es, .es),
        (.sk, .sk), (.cs, .cs), (.de, .de), (.fr, .fr), (.it, .it), (.ja, .ja), (.ko, .ko), (.uk, .uk),
        (.zhHans, .zhHans), (.zhTW, .zhTW), (.zhHK, .zhHK), (.ca, .ca),
    ]

    static let notchBehaviorLabels: [(AppLanguage, String, String, String, String)] = [
        (.enUS, "Reopen to", "Always reopen to the last page", "After this time, reopen to",
         "If no activity is showing, the island opens to this page after the last page is no longer remembered."),
        (.nl, "Bij opnieuw openen", "Open altijd de laatste pagina", "Open na deze tijd",
         "Als er geen activiteit zichtbaar is, opent het eiland deze pagina zodra de laatste pagina niet meer wordt onthouden."),
        (.ca, "En tornar a obrir", "Torna a obrir sempre l’última pàgina", "Després d’aquest temps, obre",
         "Si no es mostra cap activitat, la Dynamic Island s’obre en aquesta pàgina quan deixa de recordar l’última."),
        (.cs, "Při opětovném otevření", "Vždy otevřít poslední stránku", "Po této době otevřít",
         "Když se nezobrazuje žádná aktivita, ostrov se po uplynutí této doby otevře na této stránce."),
        (.ptBR, "Reabrir em", "Sempre reabrir na última página", "Após esse tempo, reabrir em",
         "Se não houver atividade visível, a ilha abrirá nesta página quando a última página deixar de ser lembrada."),
        (.tr, "Yeniden açılacak yer", "Her zaman son sayfayı aç", "Bu süreden sonra açılacak sayfa",
         "Görünür bir etkinlik yoksa, son sayfayı hatırlama süresi dolduğunda ada bu sayfada açılır."),
        (.ru, "Открывать повторно на", "Всегда открывать последнюю страницу", "После этого срока открывать на",
         "Если активность не отображается, по истечении срока запоминания островок откроется на этой странице."),
        (.es, "Reabrir en", "Reabrir siempre en la última página", "Después de este tiempo, reabrir en",
         "Si no hay ninguna actividad visible, la isla se abre en esta página cuando deja de recordar la última."),
        (.sk, "Znovu otvoriť na stránke", "Vždy znovu otvoriť poslednú stránku", "Po uplynutí tohto času otvoriť na",
         "Ak sa nezobrazuje žiadna aktivita, po uplynutí času zapamätania poslednej stránky sa ostrovček otvorí na tejto stránke."),
        (.de, "Erneut öffnen in", "Immer die letzte Seite öffnen", "Nach diesem Zeitraum öffnen in",
         "Wenn keine Aktivität angezeigt wird, öffnet sich die Insel nach Ablauf der Merkdauer auf dieser Seite."),
        (.fr, "Rouvrir sur", "Toujours rouvrir sur la dernière page", "Après ce délai, rouvrir sur",
         "Si aucune activité n’est affichée, l’île s’ouvre sur cette page après l’expiration du délai de mémorisation."),
        (.it, "Riapri in", "Riapri sempre sull’ultima pagina", "Dopo questo intervallo, riapri in",
         "Se non è visibile un’attività, dopo la scadenza del tempo di memorizzazione l’isola si apre su questa pagina."),
        (.ja, "再度開いたときのページ", "常に前回のページを開く", "この時間が過ぎた後に開くページ",
         "アクティビティが表示されていない場合、前回のページを記憶する時間が過ぎると、このページが開きます。"),
        (.ko, "다시 열 때 표시할 페이지", "항상 마지막 페이지로 열기", "이 시간이 지난 후 열 페이지",
         "표시 중인 활동이 없으면 마지막 페이지 기억 시간이 지난 후 이 페이지가 열립니다."),
        (.uk, "Відкривати повторно на", "Завжди відкривати останню сторінку", "Після цього часу відкривати на",
         "Якщо активність не відображається, після завершення часу запам’ятовування островець відкриється на цій сторінці."),
        (.zhHans, "重新打开时显示", "始终打开上次页面", "超过此时间后打开",
         "如果当前没有显示活动，记忆上次页面的时间结束后，岛会打开此页面。"),
        (.zhTW, "重新開啟時顯示", "一律開啟上次頁面", "超過此時間後開啟",
         "如果目前沒有顯示活動，記憶上次頁面的時間結束後，小島會開啟此頁面。"),
        (.zhHK, "重新開啟時顯示", "一律開啟上次頁面", "超過此時間後開啟",
         "如果目前沒有顯示活動，記憶上次頁面的時間結束後，小島會開啟此頁面。"),
    ]

    static func fields(_ value: Any) -> [String: String] {
        if let remapping = value as? KeyboardRemappingStrings {
            return remapping.localizedFields
        }
        return Dictionary(uniqueKeysWithValues: Mirror(reflecting: value).children.compactMap {
            guard let name = $0.label, let text = $0.value as? String else { return nil }
            return (name, text)
        })
    }

    static func check(_ value: Any, against english: Any, name: String, suite: TestSuite) {
        let values = fields(value)
        let base = fields(english)
        suite.expect(!values.isEmpty && Set(values.keys) == Set(base.keys),
                     "\(name): translated fields match the English schema")
        let empty = values.filter { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys.sorted()
        suite.expect(empty.isEmpty, "\(name): missing text in \(empty.joined(separator: ", "))")
        let dashes = values.filter { $0.value.contains("\u{2014}") }.keys.sorted()
        suite.expect(dashes.isEmpty, "\(name): em-dash in \(dashes.joined(separator: ", "))")
        if name.hasSuffix("/nl") {
            suite.expect(values != base, "\(name): Dutch has its own translated catalog")
            for (field, text) in values {
                suite.expect(!text.contains("\"") && !text.contains("'")
                             && !text.contains("«") && !text.contains("»") && !text.contains("„"),
                             "\(name).\(field): Dutch uses curved quotation marks and apostrophes")
                // -tz(...) is literal snippet syntax, not an ellipsis.
                suite.expect(!text.replacingOccurrences(of: "-tz(...)", with: "").contains("..."),
                             "\(name).\(field): Dutch uses the ellipsis character")
            }
        }
        for (field, original) in base {
            let expected = TestFormat.parse(original)
            guard field.lowercased().contains("format") || expected?.arguments.isEmpty == false else { continue }
            let actual = values[field].flatMap(TestFormat.parse)
            suite.expect(expected != nil && actual?.arguments == expected?.arguments,
                         "\(name).\(field): format arguments retain their positions and types")
            if name.hasSuffix("/nl") || name.hasSuffix("/cs") || name.hasSuffix("/ca") {
                suite.expect(expected != nil && actual?.tokens == expected?.tokens,
                             "\(name).\(field): preserves exact format tokens in source order")
            }
        }
    }

    static func formattingChecks(_ suite: TestSuite) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let late = utc.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 23, minute: 5))!
        func clock(_ language: AppLanguage, _ system: String) -> String {
            var style = Date.FormatStyle.dateTime.hour().minute().locale(language.formattingLocale(system: Locale(identifier: system)))
            style.timeZone = utc.timeZone
            return late.formatted(style)
        }
        suite.expect(clock(.enUS, "en_BR") == "23:05" && clock(.enUS, "en_US@hours=h23") == "23:05",
                     "English follows a 24-hour region or clock setting instead of its own 12-hour default")
        suite.expect(clock(.ptBR, "en_US").hasPrefix("11:05"), "a 12-hour system clock is kept in any app language")
        let month = late.formatted(Date.FormatStyle.dateTime.month(.wide)
            .locale(AppLanguage.ptBR.formattingLocale(system: Locale(identifier: "en_US"))))
        suite.expect(month == "setembro", "month and weekday names stay in the app's language")
        suite.expect(AppLanguage.enUS.formattingLocale(system: Locale(identifier: "de_DE")).firstDayOfWeek == .monday,
                     "the first day of the week follows the region")
    }

    static func dutchOutputChecks(_ suite: TestSuite) {
        let strings = Strings.localized(.nl)
        suite.expect(strings.menuZoom == "Vergroot/verklein",
                     "Dutch Window > Zoom should say Vergroot/verklein, got \(strings.menuZoom)")
        let uptime = "\(strings.systemUptime) \(MetricFormat.uptime(93_600))"
        suite.expect(uptime == "Bedrijfstijd 1d 2h" && strings.systemUptime == strings.monitorItemUptime,
                     "Dutch uptime labels an elapsed duration, got \(uptime)")
        suite.expect(strings.musicBlockTitle.contains("mediatoetsen") && strings.musicBlockTitle.contains("Muziek")
                     && strings.musicBlockCaption.contains("Toegankelijkheid")
                     && strings.musicBlockCaption.contains("draadloze")
                     && strings.musicBlockCaption.contains("knop") && strings.musicBlockCaption.contains("opzet"),
                     "Dutch Music blocking describes the key, permission and wireless headphone exceptions")
        let image = MediaImageConverterStrings.localized(.nl)
        suite.expect(image.saveInSubfolder.contains("Converted"),
                     "Dutch names the actual Converted folder, got \(image.saveInSubfolder)")
        let saved = String(format: image.savedBytesFormat, "2 MB")
        suite.expect(saved == "2 MB bespaard" && String(format: image.grewBytesFormat, "2 MB") == "2 MB groter",
                     "Dutch distinguishes space saved from an increase, got \(saved)")
        let devices = FeatureStrings.connectedDevices(.nl)
        suite.expect([0, 1, 2, 21].map(devices.formattedCount) == [
            "0 apparaten verbonden", "1 apparaat verbonden", "2 apparaten verbonden", "21 apparaten verbonden"
        ], "Dutch uses a singular device name only for one")
        let downloads = FeatureStrings.whatsAppDownloads(.nl)
        let organizer = WhatsAppOrganizerStrings.localized(.nl)
        suite.expect(String(format: downloads.daysFormat, 1) == "Dagen: 1"
                     && String(format: organizer.minutesFormat, 1) == "1 min",
                     "Dutch retention and delay pickers accept a single day or minute")
        suite.expect(String(format: downloads.resultsFormat, 1, "3 MB") == "Bevestigde bestanden: 1 · 3 MB",
                     "Dutch download counts keep the size alongside a single file")
        let agents = FeatureStrings.notchAgents(.nl)
        suite.expect(agents.tokens("1") == "Tokens: 1" && agents.tokens("21") == "Tokens: 21",
                     "Dutch token counts work for single and multiple tokens")
        suite.expect(String(format: strings.homebrewPopularityFormat, "1", "30") == "Installaties: 1 in 30 dagen",
                     "Dutch Homebrew popularity can show a single install in the reporting period")
        let finder = FeatureStrings.finderNewFile(.nl)
        suite.expect(finder.title == "Nieuw bestand" && finder.text == "Tekstdocument"
                     && FinderNewFileStrings.localized("nl").title == finder.title
                     && FinderNewFileStrings.localized("unknown").title == FeatureStrings.finderNewFile(.enUS).title,
                     "Finder accepts the host language and falls back to English for an unknown code")
    }

    static func systemLanguageChecks(_ suite: TestSuite) {
        let examples: [(String, AppLanguage)] = [
            ("ca", .ca), ("ca-ES", .ca), ("ca-AD", .ca), ("CA_fr", .ca), ("ca_IT", .ca),
            ("cad", .enUS), ("cad-US", .enUS), ("cad_US", .enUS), ("en-CA", .enUS), ("zz_CA", .enUS),
            ("cs", .cs), ("cs-CZ", .cs), ("cs-SK", .cs), ("CS_us", .cs),
            ("csb-PL", .enUS), ("csb_PL", .enUS), ("cz", .enUS), ("en-CZ", .enUS),
            ("nl", .nl), ("nl-NL", .nl), ("nl-BE", .nl), ("NL_be", .nl),
            ("nla", .enUS), ("nla-NL", .enUS), ("en-NL", .enUS), ("", .enUS),
            ("pt-BR", .ptBR), ("PT_pt", .ptBR), ("de-AT", .de), ("sk", .sk),
            ("zh", .zhHans), ("zh-Hans-CN", .zhHans), ("zh-HK", .zhHK),
            ("zh-Hant-HK", .zhHK), ("zh_Hant_HK", .zhHK), ("zh-TW", .zhTW), ("zh-Hant", .zhTW)
        ]
        for (tag, expected) in examples {
            let actual = AppLanguage.systemLanguage(for: tag)
            suite.expect(actual == expected, "\(tag) resolved to \(actual.rawValue), expected \(expected.rawValue)")
        }
        for language in AppLanguage.allCases {
            suite.expect(AppLanguage.systemLanguage(for: language.rawValue) == language,
                         "the system tag for \(language.rawValue) still selects that language")
        }
    }

    static func catalanChecks(_ suite: TestSuite) {
        let language = AppLanguage.systemLanguage(for: "ca-AD")
        let strings = Strings.localized(language)
        let navigation = SettingsNavigationStrings.localized(language)
        suite.expect(navigation.go == "Ves‑hi", "Catalan Go menu should say Ves‑hi, got \(navigation.go)")
        suite.expect(language.rawValue == "ca" && language.displayName == "Català"
                     && CommandBarSystemSettingsSupport.resourceFolder(for: language) == "ca",
                     "Catalan in Andorra selects Catalan labels and System Settings resources, got \(language.rawValue)")
        let region = Locale(identifier: "en_US")
        let locale = language.formattingLocale(system: region)
        var month = Date.FormatStyle.dateTime.month(.wide).locale(locale)
        month.timeZone = TimeZone(identifier: "UTC")!
        suite.expect(Date(timeIntervalSince1970: 0).formatted(month) == "gener"
                     && locale.hourCycle == region.hourCycle && locale.firstDayOfWeek == region.firstDayOfWeek,
                     "Catalan dates retain the system region's clock and start of week")
        suite.expect(SettingsSearchSupport.matches(query: "TECLES MULTIMEDIA", title: strings.musicBlockTitle)
                     && SettingsSearchSupport.matches(query: "metrica", title: strings.monitorMenuBarReadingClicks)
                     && !SettingsSearchSupport.matches(query: "metrica", title: strings.musicBlockTitle),
                     "Catalan search finds media keys and menu bar readings without accents")
        suite.expect(strings.musicBlockCaption.contains("Accessibilitat")
                     && strings.musicBlockCaption.contains("botó") && strings.musicBlockCaption.contains("poses"),
                     "Catalan explains access and both wireless headphone exceptions")
        let brightness = FeatureStrings.brightness(language)
        suite.expect(brightness.mutedVolumeDescription(percent: 35) == "Silenciat, 35%",
                     "Catalan describes both the monitor mute state and its volume")
        let alerts = FeatureStrings.monitorAlerts(language)
        suite.expect(String(format: alerts.diskBodyFormat, "SSD", "5") == "SSD té menys del 5\u{00A0}% d’espai lliure.",
                     "Catalan disk notices keep the volume name, value and a single percent sign")
        suite.expect(strings.pastePlainName == "Enganxa text pla"
                     && FeatureStrings.clipboard(language).title == "Porta-retalls",
                     "Clipboard History uses the existing Catalan plain text action")
        let finder = FeatureStrings.finderNewFile(language)
        suite.expect(finder.restoreInstructions.contains("Mostra > Personalitza la barra d’eines")
                     && finder.restoreInstructions.contains(finder.title) && strings.menuEdit == "Edita",
                     "Catalan toolbar recovery names the Finder menu and the button to restore")
        suite.expect(finder.title == "Nou arxiu" && FinderNewFileKind.text.title(finder) == "Document de text (.txt)"
                     && FinderNewFileStrings.localized("ca").title == finder.title
                     && FinderNewFileStrings.localized("cad-US").title == FeatureStrings.finderNewFile(.enUS).title,
                     "Finder uses the host's Catalan code and defaults to English for unknown codes")
        let recorder = FeatureStrings.recorder(language)
        let fast = RecorderSupport.sanitizedQuality("fast")
        let fps = RecorderSupport.exportFrameRate(captured: 60, quality: fast)
        suite.expect(fast == .fast && fps == RecorderSupport.fastFrameRate
                     && recorder.qualityChoice(fast) == "Ràpida (fins a \(fps) fps)",
                     "Catalan Fast shows the export rate, got \(recorder.qualityChoice(fast))")
        suite.expect(recorder.qualityChoice(.small) == "Arxiu petit (dimensions a la meitat, mín. 32 px)"
                     && recorder.qualityChoice(RecorderSupport.sanitizedQuality(nil)) == "Equilibrada (qualitat i velocitat)"
                     && recorder.qualityChoice(.high) == "Alta (prioritza els detalls)",
                     "Catalan recording presets describe their tradeoffs and default to Balanced")
        let devices = FeatureStrings.connectedDevices(language)
        suite.expect([0, 1, 2, 21].map(devices.formattedCount) == [
            "0 dispositius connectats", "1 dispositiu connectat", "2 dispositius connectats", "21 dispositius connectats"
        ], "Catalan device accessibility values use the singular only for one")
        let downloads = FeatureStrings.whatsAppDownloads(language)
        let operations = WhatsAppDownloadStrings.operational(language)
        check(operations, against: WhatsAppDownloadStrings.operational(.enUS), name: "downloadActions/ca", suite: suite)
        let catalog = fields(downloads)
        let actions = fields(operations)
        suite.expect(actions.count == 13 && actions.allSatisfy { catalog[$0.key] == $0.value },
                     "All Catalan WhatsApp actions use the same text as the downloads catalog")
        suite.expect(String(format: downloads.daysFormat, 1) == "Dies: 1"
                     && String(format: WhatsAppOrganizerStrings.localized(language).minutesFormat, 1) == "1 min",
                     "Catalan retention and delay choices allow one day or minute")
        suite.expect(String(format: operations.notificationFormat, 1, "8 MB", 3)
                     == "Arxius traslladats a la paperera: 1 (8 MB). Errors: 3.",
                     "Catalan WhatsApp notifications distinguish one moved file from failed files")
        suite.expect(String(format: operations.resultsFormat, 1, "3 MB") == "Arxius confirmats: 1 · 3 MB"
                     && String(format: WhatsAppOrganizerStrings.localized(language).resultFormat, 1, 2, 0)
                        == "Moguts: 1 · Duplicats: 2 · Errors: 0",
                     "Catalan download summaries keep counts and sizes in the right order")
        let agents = FeatureStrings.notchAgents(language)
        suite.expect(agents.tokens("1") == "Segments: 1" && agents.tokens("21") == "Segments: 21"
                     && String(format: strings.homebrewPopularityFormat, "1", "30") == "Instal·lacions: 1 en 30 dies",
                     "Catalan handles one token and one install")
        suite.expect(FeatureStrings.radialMenu(language).urlPlaceholder == "example.com"
                     && FeatureStrings.snippets(language).replacementPlaceholder.hasSuffix("@example.com"),
                     "Catalan link and email examples use reserved domains")
    }

    static func czechChecks(_ suite: TestSuite) {
        let language = AppLanguage.systemLanguage(for: "cs-CZ")
        let strings = Strings.localized(language)
        let editMenuTitle = Strings.editMenuTitle(language)
        suite.expect(editMenuTitle == "Úpravy", "Czech Edit menu should say Úpravy, got \(editMenuTitle)")
        suite.expect(strings.menuEdit == "Upravit", "Czech edit controls should say Upravit, got \(strings.menuEdit)")
        suite.expect(strings.menuZoom == "Přepnout velikost",
                     "Czech Window > Zoom should say Přepnout velikost, got \(strings.menuZoom)")
        suite.expect(language.rawValue == "cs" && language.displayName == "Čeština"
                     && CommandBarSystemSettingsSupport.resourceFolder(for: language) == "cs",
                     "Czech selects its native name and System Settings resources")
        var month = Date.FormatStyle.dateTime.month(.wide)
            .locale(language.formattingLocale(system: Locale(identifier: "en_US")))
        month.timeZone = TimeZone(identifier: "UTC")!
        suite.expect(Date(timeIntervalSince1970: 0).formatted(month) == "leden",
                     "Czech month names survive a different system region")
        suite.expect(SettingsSearchSupport.matches(query: "MULTIMEDIALNI KLAVESY", title: strings.musicBlockTitle)
                     && SettingsSearchSupport.matches(query: "metriku", title: strings.monitorMenuBarReadingClicks)
                     && !SettingsSearchSupport.matches(query: "metriku", title: strings.musicBlockTitle),
                     "Czech search distinguishes media keys from menu bar metrics without diacritics")
        suite.expect(strings.musicBlockCaption.contains("Zpřístupnění")
                     && strings.musicBlockCaption.contains("tlačítka") && strings.musicBlockCaption.contains("nasazení"),
                     "Music can still open on pressing or putting on wireless headphones")
        suite.expect("\(strings.keepAwakeEndsIn) 12:00" == "Skončí za 12:00",
                     "Keep Awake introduces the remaining duration")
        suite.expect(String(format: strings.homebrewPopularityFormat, "1", "30") == "Počet instalací: 1 za 30 dní",
                     "Homebrew can show a single install in Czech")
        let clipboard = FeatureStrings.clipboard(language)
        let alerts = FeatureStrings.monitorAlerts(language)
        suite.expect(clipboard.caption.contains("zkopírovaný text") && !clipboard.caption.contains("CPU")
                     && strings.pastePlainName == "Vložit jako čistý text",
                     "Clipboard History describes saved text and offers plain text paste")
        suite.expect(alerts.caption.contains("12 sekund") && alerts.caption.contains("6 hodinách")
                     && alerts.caption.contains("polovinu"),
                     "Monitor explains short spikes, the disk cooldown and the early warning")
        let snippets = FeatureStrings.snippets(language)
        suite.expect(snippets.dateTimeTimezoneDeviceDefault == "Výchozí podle zařízení"
                     && snippets.replacementPlaceholder.hasSuffix("@example.com")
                     && FeatureStrings.radialMenu(language).urlPlaceholder == "example.com",
                     "Snippets uses the device time zone and both editors use reserved example addresses")
        let finder = FeatureStrings.finderNewFile(language)
        suite.expect(finder.restoreInstructions.contains("Zobrazení > Upravit panel nástrojů")
                     && finder.restoreInstructions.contains(finder.title) && finder.restoreInstructions.contains("Hotovo"),
                     "Czech toolbar recovery should name the Finder menu, item and Done button, got \(finder.restoreInstructions)")
        suite.expect(finder.title == "Nový soubor" && FinderNewFileKind.text.title(finder) == "Textový dokument (.txt)"
                     && FinderNewFileStrings.localized("cs").title == finder.title
                     && FinderNewFileStrings.localized("csb-PL").title == FeatureStrings.finderNewFile(.enUS).title,
                     "Finder uses the host's exact Czech code and falls back to English for unknown codes")
        let recorder = FeatureStrings.recorder(language)
        let fast = RecorderSupport.sanitizedQuality("fast")
        suite.expect(fast == .fast && RecorderSupport.exportFrameRate(captured: 60, quality: fast) == RecorderSupport.fastFrameRate
                     && recorder.qualityChoice(fast) == "Rychlá (až \(RecorderSupport.fastFrameRate) fps)",
                     "Czech Fast interpolates the configured frame rate")
        suite.expect(recorder.qualityChoice(.small) == "Malý soubor (poloviční rozměry, min. 32 px)"
                     && recorder.qualityChoice(RecorderSupport.sanitizedQuality(nil)) == "Vyvážená (kvalita a rychlost)"
                     && recorder.qualityChoice(.high) == "Vysoká (upřednostní detaily)",
                     "Czech recording presets retain their own hints and default to Balanced")
        let downloads = FeatureStrings.whatsAppDownloads(language)
        let operations = WhatsAppDownloadStrings.operational(language)
        let catalog = fields(downloads)
        let mismatches = fields(operations).filter { catalog[$0.key] != $0.value }.keys.sorted()
        suite.expect(mismatches.isEmpty, "WhatsApp actions must match Czech downloads: \(mismatches)")
        let notification = String(format: operations.notificationFormat, 3, "8 MB", 1)
        suite.expect(notification == "Soubory přesunuté do Koše: 3 (8 MB). Selhalo: 1.",
                     "Czech WhatsApp cleanup distinguishes moved and failed files, got \(notification)")
        suite.expect(String(format: downloads.resultsFormat, 1, "3 MB") == "Potvrzené soubory: 1 · 3 MB"
                     && String(format: WhatsAppDownloadStrings.operational(.sk).resultsFormat, 1, "3 MB")
                        == "Potvrdené súbory: 1 · 3 MB",
                     "Czech and Slovak download summaries keep their own wording")
    }

    static func dutchChecks(_ suite: TestSuite) {
        dutchOutputChecks(suite)
        suite.expect(AppLanguage.nl.rawValue == "nl" && AppLanguage.nl.displayName == "Nederlands",
                     "Dutch is selectable by its native name and language tag")
        suite.expect(AppLanguage.nl.countAgreement == .oneAndMany,
                     "Dutch uses singular only for one")
        var dutchMonthStyle = Date.FormatStyle.dateTime.month(.wide)
            .locale(AppLanguage.nl.formattingLocale(system: Locale(identifier: "en_US")))
        dutchMonthStyle.timeZone = TimeZone(identifier: "UTC")!
        let dutchMonth = Date(timeIntervalSince1970: 0).formatted(dutchMonthStyle)
        suite.expect(dutchMonth == "januari", "Dutch date names stay Dutch with a different system region")
        let recorder = FeatureStrings.recorder(.nl)
        let fast = RecorderSupport.sanitizedQuality("fast")
        suite.expect(fast == .fast && recorder.qualityChoice(fast) == "Snel (tot \(RecorderSupport.fastFrameRate) fps)",
                     "Dutch Fast shows the configured frame rate in the preset menu")
        suite.expect(recorder.qualityChoice(.small) == "Klein bestand (halve afmetingen, min. 32 px)"
                     && recorder.qualityChoice(RecorderSupport.sanitizedQuality(nil)) == "Evenwichtig (kwaliteit en snelheid)"
                     && recorder.qualityChoice(.high) == "Hoog (nadruk op details)",
                     "Dutch quality choices pair each preset with its own tradeoff and default to Balanced")
        let strings = Strings.localized(.nl)
        suite.expect(CommandBarSystemSettingsSupport.resourceFolder(for: .nl) == "nl"
                     && SettingsSearchSupport.matches(query: "MEDIATOETSEN", title: strings.musicBlockTitle)
                     && SettingsSearchSupport.matches(query: "meetwaarde", title: strings.monitorMenuBarReadingClicks)
                     && !SettingsSearchSupport.matches(query: "meetwaarde", title: strings.musicBlockTitle),
                     "Dutch search uses localized settings terms and distinguishes music from menu bar metrics")
    }

    static func recorderQualityChecks(_ suite: TestSuite) {
        let narrow = RecorderSupport.outputSize(source: CGSize(width: 48, height: 256), quality: .small)
        let short = RecorderSupport.outputSize(source: CGSize(width: 256, height: 48), quality: .small)
        let minimum = Int(narrow.width)
        suite.expect(narrow == CGSize(width: 32, height: 128) && short == CGSize(width: 128, height: 32),
                     "Small file halves each dimension down to the minimum on either axis")
        let hints: [AppLanguage: (limit: String, dimensions: String, editor: String)] = [
            .enUS: ("up to ", "half the width and height, min. \(minimum) px", "from the editor"),
            .nl: ("tot ", "halve afmetingen, min. \(minimum) px", "vanuit de editor"),
            .ptBR: ("até ", "largura e altura ÷ 2, mín. \(minimum) px", "pelo editor"),
            .tr: ("en fazla ", "en ve boy yarıya iner, en az \(minimum) px", "düzenleyiciden"),
            .ru: ("до ", "½ ширины и высоты, от \(minimum) пикс.", "из редактора"),
            .es: ("hasta ", "ancho y alto ÷ 2, mín. \(minimum) px", "desde el editor"),
            .ca: ("fins a ", "dimensions a la meitat, mín. \(minimum) px", "des de l’editor"),
            .sk: ("najviac ", "polovičné rozmery, min. \(minimum) px", "z editora"),
            .cs: ("až ", "poloviční rozměry, min. \(minimum) px", "z editoru"),
            .de: ("bis zu ", "halbe Breite und Höhe, mind. \(minimum) px", "aus dem Editor"),
            .fr: ("jusqu’à ", "dimensions ÷ 2, min. \(minimum) px", "depuis l’éditeur"),
            .it: ("fino a ", "dimensioni dimezzate, min. \(minimum) px", "dall’editor"),
            .ja: ("最大", "幅と高さを半分に、最小\(minimum) px", "エディタから"),
            .ko: ("최대 ", "가로와 세로를 절반으로, 최소 \(minimum)px", "편집기에서"),
            .zhHans: ("最高 ", "宽高减半，最小 \(minimum) 像素", "从编辑器导出"),
            .zhTW: ("最高 ", "寬高減半，最小 \(minimum) 像素", "從編輯器匯出"),
            .zhHK: ("最高 ", "闊度和高度減半，最小 \(minimum) 像素", "從編輯器匯出"),
            .uk: ("до ", "½ ширини й висоти, від \(minimum) пікс.", "з редактора"),
        ]
        let cap = RecorderSupport.exportFrameRate(captured: 60, quality: .fast)
        suite.expect(Set(hints.keys) == Set(AppLanguage.allCases), "check every recorder translation")
        for (language, expected) in hints {
            let recorder = FeatureStrings.recorder(language)
            let rate = String(format: recorder.frameRateFormat, cap)
            suite.expect(recorder.qualityChoice(.fast) == "\(recorder.qualityFast) (\(expected.limit)\(rate))",
                         "Fast describes the frame rate cap in \(language.rawValue)")
            suite.expect(recorder.qualityChoice(.small) == "\(recorder.qualitySmall) (\(expected.dimensions))",
                         "Small file describes the scale and minimum side in \(language.rawValue)")
            suite.expect(recorder.qualityCaption.contains(expected.editor),
                         "The quality setting refers to editor exports in \(language.rawValue)")
        }
    }

    static func run(_ suite: TestSuite) {
        recorderQualityChecks(suite)
        formattingChecks(suite)
        for (language, reopening, alwaysLastPage, afterLastPage, hint) in notchBehaviorLabels {
            let strings = FeatureStrings.notchEditor(language)
            suite.expect(strings.reopening == reopening,
                         "the reopening picker names its destination in \(language.rawValue)")
            suite.expect(strings.alwaysReopenLastPage == alwaysLastPage,
                         "the last-page toggle states its outcome in \(language.rawValue)")
            suite.expect(strings.afterLastPageExpires == afterLastPage,
                         "the expired-page picker names its outcome in \(language.rawValue)")
            suite.expect(strings.rememberLastPageHint == hint,
                         "the remembered-page hint clarifies the activity exception in \(language.rawValue): "
                         + "\(strings.rememberLastPageHint.debugDescription) != \(hint.debugDescription)")
        }
        systemLanguageChecks(suite)
        catalanChecks(suite)
        czechChecks(suite)
        dutchChecks(suite)
        suite.expect(Set(languages.map { $0.0 }) == Set(AppLanguage.allCases)
                     && languages.count == AppLanguage.allCases.count,
                     "the base strings cover each app language exactly once")
        suite.expect(!factories.isEmpty, "feature localization factories were discovered")
        func diskPickerText(_ strings: Strings) -> [String] {
            [strings.diskMenuBarStyleLabel, strings.diskMenuBarUsedPercentage,
             strings.diskMenuBarAvailableSpace, strings.diskMenuBarUsedSpace]
        }
        let diskEnglish = diskPickerText(.enUS)
        suite.expect(diskEnglish == ["Disk display", "Used percentage", "Available space", "Used space"],
                     "disk picker uses a dedicated label and complete option names")
        for (language, strings) in languages {
            let activities = FeatureStrings.notchActivities(language)
            let englishActivities = FeatureStrings.notchActivities(.enUS)
            let focusStatus = [
                activities.focusStatusPermissionName,
                activities.focusStatusPermissionExplanation,
                activities.focusStatusOn,
                activities.focusStatusOff,
            ]
            suite.expect(focusStatus.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                         "Focus Status permission and state labels are present in \(language.rawValue)")
            if language != .enUS {
                let englishFocusStatus = [
                    englishActivities.focusStatusPermissionName,
                    englishActivities.focusStatusPermissionExplanation,
                    englishActivities.focusStatusOn,
                    englishActivities.focusStatusOff,
                ]
                suite.expect(zip(focusStatus, englishFocusStatus).allSatisfy { $0 != $1 },
                             "Focus Status permission and state labels are translated in \(language.rawValue)")
            }
            if language != .cs {
                suite.expect(Strings.editMenuTitle(language) == strings.menuEdit,
                             "The Edit menu keeps its existing label in \(language.rawValue)")
            }
            suite.expect(!strings.zoomControlNote.isEmpty,
                         "Pinch Zoom explains screen-zoom overlap in \(language.rawValue)")
            if language != .enUS {
                suite.expect(strings.zoomControlNote != Strings.enUS.zoomControlNote,
                             "the Zoom warning is translated in \(language.rawValue)")
            }
            suite.expect(strings.diskMenuBarStyleLabel != FeatureStrings.menuBarAppearance(language).label,
                         "disk picker label is distinct from usage display in \(language.rawValue)")
            suite.expect(Set(diskPickerText(strings).dropFirst()).count == 3,
                         "disk picker options are distinct in \(language.rawValue)")
            if language != .enUS {
                suite.expect(zip(diskPickerText(strings), diskEnglish).allSatisfy { $0 != $1 },
                             "disk picker translates every field in \(language.rawValue)")
            }
            check(strings, against: Strings.enUS, name: "strings/\(language.rawValue)", suite: suite)
            let remapping = FeatureStrings.keyboardRemapping(language)
            let remappingEnglish = FeatureStrings.keyboardRemapping(.enUS)
            suite.expect(remapping.hasCompleteCatalog,
                         "keyboard remapping provides every UI string in \(language.rawValue)")
            check(remapping, against: remappingEnglish,
                  name: "keyboardRemapping/\(language.rawValue)", suite: suite)
            if language != .enUS {
                for key in [KeyboardRemappingString.pageTitle, .enabled, .addRule, .allApps] {
                    suite.expect(remapping[key] != remappingEnglish[key],
                                 "keyboard remapping translates \(key.localizedName) in \(language.rawValue)")
                }
            }
            let additional: [(String, (AppLanguage) -> Any)] = [
                ("settingsNavigation", { SettingsNavigationStrings.localized($0) }),
                ("mixerScreenSharing", { MixerScreenSharingStrings.localized($0) }),
                ("imageConverter", { MediaImageConverterStrings.localized($0) }),
                ("notchEditor", { FeatureStrings.notchEditor($0) }),
                ("directionalLayout", { WindowDirectionalStrings.localized($0) }),
                ("stageManager", { WindowStageManagerStrings.localized($0) }),
                ("edgeSnapRestore", { WindowEdgeSnapRestoreStrings.localized($0) }),
                ("pointerDisplay", { PointerDisplayStrings.localized($0) }),
                ("graphScale", { GraphScaleStrings.localized($0) }),
                ("notchLowBattery", { NotchLowBatteryStrings.localized($0) }),
                ("downloadOrganizer", { WhatsAppOrganizerStrings.localized($0) }),
                ("shelfDelivery", { ShelfPromiseDeliveryStrings.localized($0) }),
            ]
            for (name, factory) in factories + additional {
                check(factory(language), against: factory(.enUS),
                      name: "\(name)/\(language.rawValue)", suite: suite)
            }
        }
    }
}

/// Compare argument identities, not sorted conversion letters: swapping %1$d
/// and %2$@ is unsafe even though the old sorted list looked unchanged.
struct TestFormat {
    let arguments: [Int: String]
    let conversions: [String]
    let tokens: [String]
    private static let token = try! NSRegularExpression(
        pattern: #"%(?:([1-9][0-9]*)\$)?[-+ #0']*[0-9]*(?:\.[0-9]+)?(hh|ll|[hljztLq])?([@diuoxXfFeEgGaAcCsSp])"#)

    static func parse(_ text: String) -> TestFormat? {
        let string = text as NSString
        var cursor = 0
        var nextArgument = 1
        var arguments: [Int: String] = [:]
        var conversions: [String] = []
        var tokens: [String] = []
        var usesPositions: Bool?
        while cursor < string.length {
            guard string.character(at: cursor) == 37 else { cursor += 1; continue }
            if cursor + 1 < string.length, string.character(at: cursor + 1) == 37 {
                tokens.append("%%")
                cursor += 2
                continue
            }
            guard let match = token.firstMatch(in: text, options: .anchored,
                range: NSRange(location: cursor, length: string.length - cursor)) else { return nil }
            func capture(_ index: Int) -> String {
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : string.substring(with: range)
            }
            let position = Int(capture(1))
            if !capture(1).isEmpty && position == nil { return nil }
            if let usesPositions, usesPositions != (position != nil) { return nil }
            usesPositions = position != nil
            let index = position ?? nextArgument
            let conversion = capture(2) + capture(3)
            if let previous = arguments[index], previous != conversion { return nil }
            arguments[index] = conversion
            conversions.append(conversion)
            tokens.append(string.substring(with: match.range))
            nextArgument += 1
            cursor = NSMaxRange(match.range)
        }
        return TestFormat(arguments: arguments, conversions: conversions, tokens: tokens)
    }
}
