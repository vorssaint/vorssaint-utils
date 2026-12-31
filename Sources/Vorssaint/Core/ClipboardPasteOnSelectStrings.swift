// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ClipboardPasteOnSelectStrings {
    let title: String
    let caption: String
    /// Replaces the history shortcut caption while picking only copies.
    let copyingShortcutCaption: String
}

extension FeatureStrings {
    static func clipboardPasteOnSelect(_ language: AppLanguage) -> ClipboardPasteOnSelectStrings {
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

extension ClipboardPasteOnSelectStrings {
    static let enUS = ClipboardPasteOnSelectStrings(
        title: "Paste into the previous app on selection",
        caption: "When off, selecting an item only copies it, and you paste it yourself with ⌘V. The Paste commands still paste.",
        copyingShortcutCaption: "Opens a quick window with search, pinned items and ⌘1 to ⌘9 shortcuts for copying."
    )

    static let nl = ClipboardPasteOnSelectStrings(
        title: "Bij selectie in de vorige app plakken",
        caption: "Als dit uit staat, wordt een gekozen onderdeel alleen gekopieerd en plak je het zelf met ⌘V. De plakopdrachten blijven plakken.",
        copyingShortcutCaption: "Opent een snel venster met zoeken, vastgemaakte onderdelen en de toetscombinaties ⌘1 t/m ⌘9 om te kopiëren."
    )

    static let ptBR = ClipboardPasteOnSelectStrings(
        title: "Colar no app anterior ao selecionar",
        caption: "Desativado, selecionar um item apenas o copia, e você cola com ⌘V. Os comandos Colar continuam colando.",
        copyingShortcutCaption: "Abre uma janela rápida com busca, itens fixados e os atalhos ⌘1 a ⌘9 para copiar."
    )

    static let tr = ClipboardPasteOnSelectStrings(
        title: "Seçince önceki uygulamaya yapıştır",
        caption: "Kapalıyken bir öğeyi seçmek yalnızca kopyalar; ⌘V ile kendiniz yapıştırırsınız. Yapıştır komutları yine yapıştırır.",
        copyingShortcutCaption: "Arama, sabitlenen öğeler ve kopyalama için ⌘1 ile ⌘9 kısayolları olan hızlı bir pencere açar."
    )

    static let ru = ClipboardPasteOnSelectStrings(
        title: "Сразу вставлять выбранное в предыдущее приложение",
        caption: "Если выключено, выбранный элемент только копируется в буфер обмена, а вставляете вы сами через ⌘V. Команды «Вставить» по-прежнему вставляют.",
        copyingShortcutCaption: "Открывает быстрое окно с поиском, закреплёнными элементами и сочетаниями ⌘1–⌘9 для копирования."
    )

    static let es = ClipboardPasteOnSelectStrings(
        title: "Pegar en la app anterior al seleccionar",
        caption: "Si está desactivado, al seleccionar un elemento solo se copia y lo pegas tú con ⌘V. Las órdenes de pegar siguen pegando.",
        copyingShortcutCaption: "Abre una ventana rápida con búsqueda, elementos fijados y los atajos ⌘1 a ⌘9 para copiar."
    )

    static let ca = ClipboardPasteOnSelectStrings(
        title: "Enganxa a l’app anterior en seleccionar",
        caption: "Si està desactivat, seleccionar un element només el copia i l’enganxes tu amb ⌘V. Les ordres d’enganxar continuen enganxant.",
        copyingShortcutCaption: "Obre una finestra ràpida amb cerca, elements fixats i les dreceres ⌘1 a ⌘9 per copiar."
    )

    static let sk = ClipboardPasteOnSelectStrings(
        title: "Po výbere vložiť do predchádzajúcej aplikácie",
        caption: "Keď je vypnuté, výber položky ju iba skopíruje a vložíte ju sami cez ⌘V. Príkazy na vloženie naďalej vkladajú.",
        copyingShortcutCaption: "Otvorí rýchle okno s vyhľadávaním, pripnutými položkami a skratkami ⌘1 až ⌘9 na kopírovanie."
    )

    static let cs = ClipboardPasteOnSelectStrings(
        title: "Po výběru vložit do předchozí aplikace",
        caption: "Když je vypnuto, výběr položky ji pouze zkopíruje a vložíte ji sami přes ⌘V. Příkazy pro vložení dál vkládají.",
        copyingShortcutCaption: "Otevře rychlé okno s vyhledáváním, připnutými položkami a zkratkami ⌘1 až ⌘9 pro kopírování."
    )

    static let de = ClipboardPasteOnSelectStrings(
        title: "Bei Auswahl in die vorherige App einsetzen",
        caption: "Wenn deaktiviert, wird ein ausgewähltes Objekt nur kopiert und du setzt es selbst mit ⌘V ein. Die Befehle zum Einsetzen setzen weiterhin ein.",
        copyingShortcutCaption: "Öffnet ein Schnellfenster mit Suche, angehefteten Objekten und den Kurzbefehlen ⌘1 bis ⌘9 zum Kopieren."
    )

    static let fr = ClipboardPasteOnSelectStrings(
        title: "Coller dans l’app précédente à la sélection",
        caption: "Si cette option est désactivée, la sélection d’un élément le copie seulement et vous le collez avec ⌘V. Les commandes Coller collent toujours.",
        copyingShortcutCaption: "Ouvre une fenêtre rapide avec recherche, éléments épinglés et raccourcis ⌘1 à ⌘9 pour copier."
    )

    static let it = ClipboardPasteOnSelectStrings(
        title: "Incolla nell’app precedente alla selezione",
        caption: "Se disattivato, selezionando un elemento viene solo copiato e lo incolli tu con ⌘V. I comandi Incolla continuano a incollare.",
        copyingShortcutCaption: "Apre una finestra rapida con ricerca, elementi fissati e le scorciatoie da ⌘1 a ⌘9 per copiare."
    )

    static let ja = ClipboardPasteOnSelectStrings(
        title: "選択したら直前のアプリにペースト",
        caption: "オフの場合、項目を選択するとコピーだけを行い、⌘V で自分でペーストします。「ペースト」コマンドは引き続きペーストします。",
        copyingShortcutCaption: "検索、ピン留めした項目、コピー用の⌘1〜⌘9ショートカットがあるクイックウインドウを開きます。"
    )

    static let ko = ClipboardPasteOnSelectStrings(
        title: "선택하면 이전 앱에 바로 붙여넣기",
        caption: "끄면 항목을 선택할 때 복사만 하며, ⌘V로 직접 붙여넣습니다. 붙여넣기 명령은 계속 붙여넣습니다.",
        copyingShortcutCaption: "검색, 고정된 항목, 복사용 ⌘1–⌘9 단축키가 있는 빠른 윈도우를 엽니다."
    )

    static let zhHans = ClipboardPasteOnSelectStrings(
        title: "选择后粘贴到上一个 App",
        caption: "关闭后，选择项目只会将其拷贝，由你用 ⌘V 自行粘贴。“粘贴”命令仍会粘贴。",
        copyingShortcutCaption: "打开快速窗口，包含搜索、固定项目，以及用于拷贝的 ⌘1 至 ⌘9 快捷键。"
    )

    static let zhTW = ClipboardPasteOnSelectStrings(
        title: "選取後貼到上一個 App",
        caption: "關閉時，選取項目只會拷貝，由你用 ⌘V 自行貼上。「貼上」指令仍會貼上。",
        copyingShortcutCaption: "打開快速視窗，包含搜尋、釘選項目，以及用於拷貝的 ⌘1 至 ⌘9 快速鍵。"
    )

    static let zhHK = ClipboardPasteOnSelectStrings(
        title: "選取後貼到上一個 App",
        caption: "關閉時，選取項目只會拷貝，由你用 ⌘V 自行貼上。「貼上」指令仍會貼上。",
        copyingShortcutCaption: "開啟快速視窗，包含搜尋、釘選項目，以及用作拷貝的 ⌘1 至 ⌘9 快速鍵。"
    )

    static let uk = ClipboardPasteOnSelectStrings(
        title: "Одразу вставляти вибране в попередню програму",
        caption: "Якщо вимкнено, вибраний елемент лише копіюється в буфер обміну, а вставляєте ви самі через ⌘V. Команди «Вставити» вставляють, як і раніше.",
        copyingShortcutCaption: "Відкриває швидке вікно з пошуком, закріпленими елементами та сполученнями ⌘1–⌘9 для копіювання."
    )
}
