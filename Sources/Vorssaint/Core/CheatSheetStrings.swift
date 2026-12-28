// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct CheatSheetStrings {
    let name: String
    let description: String
    let caption: String
    let trigger: String
    let delay: String
    let empty: String
}

extension FeatureStrings {
    static func cheatSheet(_ language: AppLanguage) -> CheatSheetStrings {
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

extension CheatSheetStrings {
    static let enUS = CheatSheetStrings(
        name: "Shortcut cheat sheet",
        description: "Hold a modifier key to see the current app’s keyboard shortcuts",
        caption: "Hold the keys to list every shortcut in the menus of the app in front. Release them to close the list, or click a command to run it. Shortcuts an app does not show in its menus cannot be listed.",
        trigger: "Hold to show",
        delay: "Delay",
        empty: "No keyboard shortcuts found in this app’s menus."
    )

    static let nl = CheatSheetStrings(
        name: "Spiekbriefje voor sneltoetsen",
        description: "Houd een speciale toets ingedrukt om de sneltoetsen van de huidige app te zien",
        caption: "Houd de toetsen ingedrukt om alle sneltoetsen uit de menu’s van de voorste app te tonen. Laat ze los om de lijst te sluiten, of klik op een opdracht om die uit te voeren. Sneltoetsen die een app niet in de menu’s toont, kunnen niet worden vermeld.",
        trigger: "Ingedrukt houden om te tonen",
        delay: "Vertraging",
        empty: "Geen sneltoetsen gevonden in de menu’s van deze app."
    )

    static let ptBR = CheatSheetStrings(
        name: "Guia de atalhos",
        description: "Segure uma tecla modificadora para ver os atalhos de teclado do app atual",
        caption: "Segure as teclas para listar todos os atalhos dos menus do app em primeiro plano. Solte para fechar a lista ou clique em um comando para executá-lo. Atalhos que o app não mostra nos menus não podem ser listados.",
        trigger: "Segurar para mostrar",
        delay: "Atraso",
        empty: "Nenhum atalho de teclado encontrado nos menus deste app."
    )

    static let tr = CheatSheetStrings(
        name: "Kısayol rehberi",
        description: "Geçerli uygulamanın klavye kısayollarını görmek için bir niteleme tuşunu basılı tut",
        caption: "Öndeki uygulamanın menülerindeki tüm kısayolları listelemek için tuşları basılı tut. Listeyi kapatmak için bırak veya çalıştırmak için bir komuta tıkla. Uygulamanın menülerinde göstermediği kısayollar listelenemez.",
        trigger: "Göstermek için basılı tut",
        delay: "Gecikme",
        empty: "Bu uygulamanın menülerinde klavye kısayolu bulunamadı."
    )

    static let ru = CheatSheetStrings(
        name: "Шпаргалка по сочетаниям клавиш",
        description: "Удерживайте клавишу-модификатор, чтобы увидеть сочетания клавиш текущего приложения",
        caption: "Удерживайте клавиши, чтобы показать все сочетания из меню активного приложения. Отпустите их, чтобы закрыть список, или нажмите команду, чтобы выполнить её. Сочетания, которых нет в меню приложения, показать нельзя.",
        trigger: "Удерживать для показа",
        delay: "Задержка",
        empty: "В меню этого приложения не найдено сочетаний клавиш."
    )

    static let es = CheatSheetStrings(
        name: "Guía de atajos",
        description: "Mantén pulsada una tecla modificadora para ver los atajos de teclado de la app actual",
        caption: "Mantén pulsadas las teclas para ver todos los atajos de los menús de la app en primer plano. Suéltalas para cerrar la lista o haz clic en un comando para ejecutarlo. Los atajos que una app no muestra en sus menús no pueden aparecer.",
        trigger: "Mantener pulsado para mostrar",
        delay: "Retardo",
        empty: "No se encontraron atajos de teclado en los menús de esta app."
    )

    static let ca = CheatSheetStrings(
        name: "Guia de dreceres",
        description: "Mantén premuda una tecla modificadora per veure les dreceres de teclat de l’app actual",
        caption: "Mantén premudes les tecles per veure totes les dreceres dels menús de l’app en primer pla. Deixa-les anar per tancar la llista o fes clic en una ordre per executar-la. Les dreceres que una app no mostra als menús no hi poden aparèixer.",
        trigger: "Mantén premut per mostrar",
        delay: "Retard",
        empty: "No s’ha trobat cap drecera de teclat als menús d’aquesta app."
    )

    static let sk = CheatSheetStrings(
        name: "Prehľad klávesových skratiek",
        description: "Podržaním modifikačného klávesu zobrazíte klávesové skratky aktuálnej aplikácie",
        caption: "Podržaním klávesov zobrazíte všetky skratky z ponúk aplikácie v popredí. Uvoľnením zoznam zatvoríte, kliknutím na príkaz ho spustíte. Skratky, ktoré aplikácia neukazuje v ponukách, nie je možné zobraziť.",
        trigger: "Podržať na zobrazenie",
        delay: "Oneskorenie",
        empty: "V ponukách tejto aplikácie sa nenašli žiadne klávesové skratky."
    )

    static let cs = CheatSheetStrings(
        name: "Přehled klávesových zkratek",
        description: "Podržením modifikační klávesy zobrazíte klávesové zkratky aktuální aplikace",
        caption: "Podržením kláves zobrazíte všechny zkratky z nabídek aplikace v popředí. Uvolněním seznam zavřete, kliknutím na příkaz ho spustíte. Zkratky, které aplikace v nabídkách neukazuje, nelze zobrazit.",
        trigger: "Podržet pro zobrazení",
        delay: "Zpoždění",
        empty: "V nabídkách této aplikace nebyly nalezeny žádné klávesové zkratky."
    )

    static let de = CheatSheetStrings(
        name: "Kurzbefehl-Übersicht",
        description: "Halte eine Sondertaste gedrückt, um die Tastaturkurzbefehle der aktuellen App zu sehen",
        caption: "Halte die Tasten gedrückt, um alle Kurzbefehle aus den Menüs der vordersten App anzuzeigen. Lass sie los, um die Liste zu schließen, oder klicke auf einen Befehl, um ihn auszuführen. Kurzbefehle, die eine App nicht in ihren Menüs zeigt, können nicht aufgeführt werden.",
        trigger: "Zum Anzeigen gedrückt halten",
        delay: "Verzögerung",
        empty: "In den Menüs dieser App wurden keine Tastaturkurzbefehle gefunden."
    )

    static let fr = CheatSheetStrings(
        name: "Aide-mémoire des raccourcis",
        description: "Maintenez une touche de modification pour voir les raccourcis clavier de l’app active",
        caption: "Maintenez les touches pour afficher tous les raccourcis des menus de l’app au premier plan. Relâchez-les pour fermer la liste, ou cliquez sur une commande pour l’exécuter. Les raccourcis qu’une app n’affiche pas dans ses menus ne peuvent pas être listés.",
        trigger: "Maintenir pour afficher",
        delay: "Délai",
        empty: "Aucun raccourci clavier trouvé dans les menus de cette app."
    )

    static let it = CheatSheetStrings(
        name: "Guida alle abbreviazioni",
        description: "Tieni premuto un tasto modificatore per vedere le abbreviazioni da tastiera dell’app attuale",
        caption: "Tieni premuti i tasti per elencare tutte le abbreviazioni nei menu dell’app in primo piano. Rilasciali per chiudere l’elenco o fai clic su un comando per eseguirlo. Le abbreviazioni che un’app non mostra nei menu non possono essere elencate.",
        trigger: "Tieni premuto per mostrare",
        delay: "Ritardo",
        empty: "Nessuna abbreviazione da tastiera trovata nei menu di questa app."
    )

    static let ja = CheatSheetStrings(
        name: "ショートカット一覧",
        description: "修飾キーを押し続けると、現在のアプリのキーボードショートカットを表示します",
        caption: "キーを押し続けると、最前面のアプリのメニューにあるすべてのショートカットを表示します。離すと一覧が閉じ、コマンドをクリックすると実行します。アプリがメニューに表示しないショートカットは一覧に含まれません。",
        trigger: "押し続けて表示",
        delay: "待ち時間",
        empty: "このアプリのメニューにキーボードショートカットは見つかりませんでした。"
    )

    static let ko = CheatSheetStrings(
        name: "단축키 모아보기",
        description: "보조 키를 길게 눌러 현재 앱의 키보드 단축키를 확인합니다",
        caption: "키를 누르고 있으면 맨 앞에 있는 앱의 메뉴에 있는 모든 단축키가 표시됩니다. 키를 놓으면 목록이 닫히고, 명령을 클릭하면 실행됩니다. 앱이 메뉴에 표시하지 않는 단축키는 나열할 수 없습니다.",
        trigger: "길게 눌러 표시",
        delay: "지연 시간",
        empty: "이 앱의 메뉴에서 키보드 단축키를 찾을 수 없습니다."
    )

    static let zhHans = CheatSheetStrings(
        name: "快捷键速查表",
        description: "按住修饰键即可查看当前 App 的键盘快捷键",
        caption: "按住按键即可列出最前方 App 菜单中的所有快捷键。松开后列表关闭，点按命令即可执行。App 未在菜单中显示的快捷键无法列出。",
        trigger: "按住以显示",
        delay: "延迟",
        empty: "在此 App 的菜单中未找到键盘快捷键。"
    )

    static let zhTW = CheatSheetStrings(
        name: "快速鍵速查表",
        description: "按住修飾鍵即可查看目前 App 的鍵盤快速鍵",
        caption: "按住按鍵即可列出最前方 App 選單中的所有快速鍵。放開後列表會關閉，按一下指令即可執行。App 未在選單中顯示的快速鍵無法列出。",
        trigger: "按住以顯示",
        delay: "延遲",
        empty: "在此 App 的選單中找不到鍵盤快速鍵。"
    )

    static let zhHK = CheatSheetStrings(
        name: "快捷鍵速查表",
        description: "按住修飾鍵即可查看目前 App 的鍵盤快捷鍵",
        caption: "按住按鍵即可列出最前方 App 選單中的所有快捷鍵。放開後列表會關閉，按一下指令即可執行。App 未在選單中顯示的快捷鍵無法列出。",
        trigger: "按住以顯示",
        delay: "延遲",
        empty: "在此 App 的選單中找不到鍵盤快捷鍵。"
    )

    static let uk = CheatSheetStrings(
        name: "Шпаргалка зі сполучень клавіш",
        description: "Утримуйте клавішу-модифікатор, щоб побачити сполучення клавіш поточної програми",
        caption: "Утримуйте клавіші, щоб показати всі сполучення з меню активної програми. Відпустіть їх, щоб закрити список, або клацніть команду, щоб виконати її. Сполучення, яких немає в меню програми, показати неможливо.",
        trigger: "Утримувати для показу",
        delay: "Затримка",
        empty: "У меню цієї програми не знайдено сполучень клавіш."
    )
}
