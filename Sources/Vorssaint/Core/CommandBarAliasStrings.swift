// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The words for naming a kind of result and for switching single commands
/// and apps on and off.
struct CommandBarAliasStrings {
    let aliasCaption: String
    let searchOnlyHere: String
    let manageTitle: String
    let manageCaption: String
    let offCountFormat: String
    let offFilter: String
    let showInBar: String
}

extension FeatureStrings {
    static func commandBarAliases(_ language: AppLanguage) -> CommandBarAliasStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
        case .sk: return .sk
        case .cs: return .cs
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        }
    }
}

private extension CommandBarAliasStrings {
    static let enUS = CommandBarAliasStrings(
        aliasCaption: "An alias searches one kind only: type it, then a space and what you want.",
        searchOnlyHere: "Search only here",
        manageTitle: "Commands and apps",
        manageCaption: "Turn any of them on or off, and give it an alias, a shortcut or a pin.",
        offCountFormat: "Turned off: %d",
        offFilter: "Turned off",
        showInBar: "Show in the bar"
    )

    static let nl = CommandBarAliasStrings(
        aliasCaption: "Met een alias zoek je in één soort: typ de alias, een spatie en wat je zoekt.",
        searchOnlyHere: "Alleen hier zoeken",
        manageTitle: "Opdrachten en apps",
        manageCaption: "Zet ze afzonderlijk aan of uit en geef ze een alias, een sneltoets of een vaste plek.",
        offCountFormat: "Uitgeschakeld: %d",
        offFilter: "Uitgeschakeld",
        showInBar: "Toon in de balk"
    )

    static let ptBR = CommandBarAliasStrings(
        aliasCaption: "Um apelido busca em um só tipo: digite-o, um espaço e o que você quer.",
        searchOnlyHere: "Buscar só aqui",
        manageTitle: "Comandos e apps",
        manageCaption: "Ative ou desative cada um e dê a ele um apelido, um atalho ou fixe-o.",
        offCountFormat: "Desativados: %d",
        offFilter: "Desativados",
        showInBar: "Mostrar na barra"
    )

    static let tr = CommandBarAliasStrings(
        aliasCaption: "Takma ad yalnızca tek bir türde arar: takma adı, bir boşluk ve aradığını yaz.",
        searchOnlyHere: "Yalnızca burada ara",
        manageTitle: "Komutlar ve uygulamalar",
        manageCaption: "Her birini ayrı ayrı aç veya kapat; takma ad, kısayol ver ya da sabitle.",
        offCountFormat: "Kapalı: %d",
        offFilter: "Kapalı",
        showInBar: "Çubukta göster"
    )

    static let ru = CommandBarAliasStrings(
        aliasCaption: "Псевдоним ищет только в одном разделе: введите его, затем пробел и то, что нужно.",
        searchOnlyHere: "Искать только здесь",
        manageTitle: "Команды и приложения",
        manageCaption: "Включайте и выключайте каждую строку, задавайте ей псевдоним, сочетание клавиш или закрепляйте.",
        offCountFormat: "Выключено: %d",
        offFilter: "Выключенные",
        showInBar: "Показывать в панели"
    )

    static let es = CommandBarAliasStrings(
        aliasCaption: "Un alias busca en un solo tipo: escríbelo, luego un espacio y lo que quieres.",
        searchOnlyHere: "Buscar solo aquí",
        manageTitle: "Comandos y apps",
        manageCaption: "Activa o desactiva cada uno y dale un alias, un atajo o fíjalo.",
        offCountFormat: "Desactivados: %d",
        offFilter: "Desactivados",
        showInBar: "Mostrar en la barra"
    )

    static let ca = CommandBarAliasStrings(
        aliasCaption: "Un àlies cerca en un sol tipus: escriu-lo, després un espai i el que vols.",
        searchOnlyHere: "Cerca només aquí",
        manageTitle: "Ordres i apps",
        manageCaption: "Activa o desactiva cada element i dona-li un àlies, una drecera o fixa’l.",
        offCountFormat: "Desactivats: %d",
        offFilter: "Desactivats",
        showInBar: "Mostra a la barra"
    )

    static let sk = CommandBarAliasStrings(
        aliasCaption: "Alias hľadá len v jednom druhu: napíšte ho, potom medzeru a to, čo chcete.",
        searchOnlyHere: "Hľadať len tu",
        manageTitle: "Príkazy a aplikácie",
        manageCaption: "Každú položku môžete zapnúť alebo vypnúť, dať jej alias, skratku alebo ju pripnúť.",
        offCountFormat: "Vypnuté: %d",
        offFilter: "Vypnuté",
        showInBar: "Zobraziť v paneli"
    )

    static let cs = CommandBarAliasStrings(
        aliasCaption: "Alias hledá jen v jednom druhu: napište ho, pak mezeru a to, co chcete.",
        searchOnlyHere: "Hledat jen tady",
        manageTitle: "Příkazy a aplikace",
        manageCaption: "Každou položku můžete zapnout nebo vypnout, dát jí alias, zkratku nebo ji připnout.",
        offCountFormat: "Vypnuto: %d",
        offFilter: "Vypnuté",
        showInBar: "Zobrazit na panelu"
    )

    static let de = CommandBarAliasStrings(
        aliasCaption: "Ein Alias sucht nur in einer Art: Tippe ihn, dann ein Leerzeichen und was du suchst.",
        searchOnlyHere: "Nur hier suchen",
        manageTitle: "Befehle und Apps",
        manageCaption: "Schalte jeden Eintrag ein oder aus und gib ihm einen Alias, ein Tastenkürzel oder pinne ihn an.",
        offCountFormat: "Ausgeschaltet: %d",
        offFilter: "Ausgeschaltet",
        showInBar: "In der Leiste zeigen"
    )

    static let fr = CommandBarAliasStrings(
        aliasCaption: "Un alias cherche dans un seul type\u{00A0}: saisissez-le, puis une espace et ce que vous voulez.",
        searchOnlyHere: "Chercher seulement ici",
        manageTitle: "Commandes et apps",
        manageCaption: "Activez ou désactivez chaque élément et donnez-lui un alias, un raccourci ou une épingle.",
        offCountFormat: "Désactivés\u{00A0}: %d",
        offFilter: "Désactivés",
        showInBar: "Afficher dans la barre"
    )

    static let it = CommandBarAliasStrings(
        aliasCaption: "Un alias cerca in un solo tipo: scrivilo, poi uno spazio e quello che vuoi.",
        searchOnlyHere: "Cerca solo qui",
        manageTitle: "Comandi e app",
        manageCaption: "Attiva o disattiva ogni voce e assegnale un alias, una scorciatoia o fissala.",
        offCountFormat: "Disattivati: %d",
        offFilter: "Disattivati",
        showInBar: "Mostra nella barra"
    )

    static let ja = CommandBarAliasStrings(
        aliasCaption: "別名を使うと 1 つの種類だけを検索します。別名、スペース、探したいものの順に入力します。",
        searchOnlyHere: "ここだけを検索",
        manageTitle: "コマンドとアプリ",
        manageCaption: "1 つずつオン／オフを切り替え、別名やショートカットを付けたり固定したりできます。",
        offCountFormat: "オフ: %d",
        offFilter: "オフ",
        showInBar: "バーに表示"
    )

    static let ko = CommandBarAliasStrings(
        aliasCaption: "별칭은 한 종류에서만 검색합니다. 별칭을 입력하고 한 칸 띄운 뒤 찾을 내용을 입력하세요.",
        searchOnlyHere: "여기에서만 검색",
        manageTitle: "명령 및 앱",
        manageCaption: "항목마다 켜거나 끄고 별칭과 단축키를 지정하거나 고정할 수 있습니다.",
        offCountFormat: "꺼짐: %d",
        offFilter: "꺼짐",
        showInBar: "바에 표시"
    )

    static let zhHans = CommandBarAliasStrings(
        aliasCaption: "别名只搜索一个类别：输入别名、空格，再输入要找的内容。",
        searchOnlyHere: "仅在此搜索",
        manageTitle: "命令和应用",
        manageCaption: "可逐个开启或关闭，并设置别名、快捷键或固定。",
        offCountFormat: "已关闭：%d",
        offFilter: "已关闭",
        showInBar: "在命令栏中显示"
    )

    static let zhTW = CommandBarAliasStrings(
        aliasCaption: "別名只搜尋一個類別：輸入別名、空格，再輸入要找的內容。",
        searchOnlyHere: "僅在此搜尋",
        manageTitle: "指令與 App",
        manageCaption: "可逐一開啟或關閉，並設定別名、快速鍵或釘選。",
        offCountFormat: "已關閉：%d",
        offFilter: "已關閉",
        showInBar: "在指令列中顯示"
    )

    static let zhHK = CommandBarAliasStrings(
        aliasCaption: "別名只搜尋一個類別：輸入別名、空格，再輸入要找的內容。",
        searchOnlyHere: "僅在此搜尋",
        manageTitle: "指令與 App",
        manageCaption: "可逐一開啟或關閉，並設定別名、快捷鍵或釘選。",
        offCountFormat: "已關閉：%d",
        offFilter: "已關閉",
        showInBar: "在指令列中顯示"
    )

    static let uk = CommandBarAliasStrings(
        aliasCaption: "Псевдонім шукає лише в одному розділі: введіть його, потім пробіл і те, що потрібно.",
        searchOnlyHere: "Шукати лише тут",
        manageTitle: "Команди та програми",
        manageCaption: "Вмикайте й вимикайте кожен рядок, задавайте йому псевдонім, комбінацію клавіш або закріплюйте.",
        offCountFormat: "Вимкнено: %d",
        offFilter: "Вимкнені",
        showInBar: "Показувати на панелі"
    )
}
