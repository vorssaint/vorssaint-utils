// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The history window's information panel, type filter and opening choice.
struct ClipboardDetailStrings {
    let information: String
    let source: String
    let type: String
    let characters: String
    let words: String
    let dimensions: String
    let files: String
    let timesCopied: String
    let lastCopied: String
    let allTypes: String
    let text: String
    let images: String
    let image: String
    let links: String
    let link: String
    let emails: String
    let email: String
    let openingSelection: String
    let selectTop: String
    let selectRecent: String
    let paste: String
    let actionsShortcut: String
    let actionsShortcutCaption: String
    let actionsListCaption: String
    let deleteAll: String
    let deleteAllConfirmFormat: String
    let deleteAllMessage: String
    let pasteToFormat: String
    let pastePlainToFormat: String
    let copyKeepingWindow: String
    let share: String
    let searchActions: String

    func title(_ filter: ClipboardTypeFilter) -> String {
        switch filter {
        case .all: return allTypes
        case .text: return text
        case .images: return images
        case .files: return files
        case .links: return links
        case .emails: return emails
        }
    }

    /// What one entry is.
    func kind(_ filter: ClipboardTypeFilter) -> String {
        switch filter {
        case .all, .text: return text
        case .images: return image
        case .files: return files
        case .links: return link
        case .emails: return email
        }
    }
}

extension FeatureStrings {
    static func clipboardDetail(_ language: AppLanguage) -> ClipboardDetailStrings {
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

extension ClipboardDetailStrings {
    static let enUS = ClipboardDetailStrings(
        information: "Information",
        source: "Source",
        type: "Type",
        characters: "Characters",
        words: "Words",
        dimensions: "Dimensions",
        files: "Files",
        timesCopied: "Times copied",
        lastCopied: "Last copied",
        allTypes: "All types",
        text: "Text",
        images: "Images",
        image: "Image",
        links: "Links",
        link: "Link",
        emails: "Emails",
        email: "Email",
        openingSelection: "Selected when opened",
        selectTop: "Top of the list",
        selectRecent: "Newest unpinned entry",
        paste: "Paste",
        actionsShortcut: "Actions menu",
        actionsShortcutCaption: "Opens the actions for the chosen entry in the history window.",
        actionsListCaption: "Tick what the menu shows and move it up or down. Actions you hide keep their shortcuts.",
        deleteAll: "Delete all history",
        deleteAllConfirmFormat: "Delete all %d entries?",
        deleteAllMessage: "Pinned entries are deleted too. This cannot be undone.",
        pasteToFormat: "Paste to %@",
        pastePlainToFormat: "Paste as plain text to %@",
        copyKeepingWindow: "Copy and keep window open",
        share: "Share…",
        searchActions: "Search for actions…")

    static let nl = ClipboardDetailStrings(
        information: "Informatie",
        source: "Bron",
        type: "Type",
        characters: "Tekens",
        words: "Woorden",
        dimensions: "Afmetingen",
        files: "Bestanden",
        timesCopied: "Keer gekopieerd",
        lastCopied: "Laatst gekopieerd",
        allTypes: "Alle typen",
        text: "Tekst",
        images: "Afbeeldingen",
        image: "Afbeelding",
        links: "Links",
        link: "Link",
        emails: "E-mailadressen",
        email: "E-mailadres",
        openingSelection: "Geselecteerd bij openen",
        selectTop: "Bovenaan de lijst",
        selectRecent: "Nieuwste niet-vastgezette item",
        paste: "Plakken",
        actionsShortcut: "Actiemenu",
        actionsShortcutCaption: "Opent de acties voor het gekozen item in het geschiedenisvenster.",
        actionsListCaption: "Vink aan wat het menu toont en verplaats het omhoog of omlaag. Verborgen acties houden hun toetscombinatie.",
        deleteAll: "Hele geschiedenis wissen",
        deleteAllConfirmFormat: "Alle %d items verwijderen?",
        deleteAllMessage: "Vastgezette items worden ook verwijderd. Dit kan niet ongedaan worden gemaakt.",
        pasteToFormat: "Plakken in %@",
        pastePlainToFormat: "Als platte tekst plakken in %@",
        copyKeepingWindow: "Kopiëren en venster openhouden",
        share: "Deel…",
        searchActions: "Zoek acties…")

    static let ptBR = ClipboardDetailStrings(
        information: "Informações",
        source: "Origem",
        type: "Tipo",
        characters: "Caracteres",
        words: "Palavras",
        dimensions: "Dimensões",
        files: "Arquivos",
        timesCopied: "Vezes copiado",
        lastCopied: "Última cópia",
        allTypes: "Todos os tipos",
        text: "Texto",
        images: "Imagens",
        image: "Imagem",
        links: "Links",
        link: "Link",
        emails: "E-mails",
        email: "E-mail",
        openingSelection: "Selecionado ao abrir",
        selectTop: "Topo da lista",
        selectRecent: "Item não fixado mais recente",
        paste: "Colar",
        actionsShortcut: "Menu de ações",
        actionsShortcutCaption: "Abre as ações do item escolhido na janela do histórico.",
        actionsListCaption: "Marque o que o menu mostra e mova para cima ou para baixo. As ações ocultas mantêm seus atalhos.",
        deleteAll: "Apagar todo o histórico",
        deleteAllConfirmFormat: "Apagar todos os %d itens?",
        deleteAllMessage: "Os itens fixados também são apagados. Não é possível desfazer.",
        pasteToFormat: "Colar em %@",
        pastePlainToFormat: "Colar como texto simples em %@",
        copyKeepingWindow: "Copiar e manter a janela aberta",
        share: "Compartilhar…",
        searchActions: "Buscar ações…")

    static let tr = ClipboardDetailStrings(
        information: "Bilgi",
        source: "Kaynak",
        type: "Tür",
        characters: "Karakter",
        words: "Sözcük",
        dimensions: "Boyutlar",
        files: "Dosyalar",
        timesCopied: "Kopyalanma sayısı",
        lastCopied: "Son kopyalama",
        allTypes: "Tüm türler",
        text: "Metin",
        images: "Görseller",
        image: "Görsel",
        links: "Bağlantılar",
        link: "Bağlantı",
        emails: "E-postalar",
        email: "E-posta",
        openingSelection: "Açılışta seçili",
        selectTop: "Listenin başı",
        selectRecent: "En yeni sabitlenmemiş öğe",
        paste: "Yapıştır",
        actionsShortcut: "Eylem menüsü",
        actionsShortcutCaption: "Geçmiş penceresinde seçili öğenin eylemlerini açar.",
        actionsListCaption: "Menünün göstereceklerini işaretleyin, yukarı veya aşağı taşıyın. Gizlenen eylemlerin kısayolları çalışmaya devam eder.",
        deleteAll: "Tüm geçmişi sil",
        deleteAllConfirmFormat: "%d öğenin tümü silinsin mi?",
        deleteAllMessage: "Sabitlenen öğeler de silinir. Bu işlem geri alınamaz.",
        pasteToFormat: "%@ uygulamasına yapıştır",
        pastePlainToFormat: "%@ uygulamasına düz metin olarak yapıştır",
        copyKeepingWindow: "Kopyala ve pencereyi açık tut",
        share: "Paylaş…",
        searchActions: "Eylem ara…")

    static let ru = ClipboardDetailStrings(
        information: "Информация",
        source: "Источник",
        type: "Тип",
        characters: "Символы",
        words: "Слова",
        dimensions: "Размеры",
        files: "Файлы",
        timesCopied: "Сколько раз скопировано",
        lastCopied: "Последнее копирование",
        allTypes: "Все типы",
        text: "Текст",
        images: "Изображения",
        image: "Изображение",
        links: "Ссылки",
        link: "Ссылка",
        emails: "Адреса почты",
        email: "Адрес почты",
        openingSelection: "Что выбрано при открытии",
        selectTop: "Верх списка",
        selectRecent: "Свежая незакреплённая запись",
        paste: "Вставить",
        actionsShortcut: "Меню действий",
        actionsShortcutCaption: "Открывает действия для выбранного элемента в окне истории.",
        actionsListCaption: "Отметьте, что показывать в меню, и расположите пункты выше или ниже. Сочетания клавиш скрытых действий продолжают работать.",
        deleteAll: "Удалить всю историю",
        deleteAllConfirmFormat: "Удалить все элементы (%d)?",
        deleteAllMessage: "Закреплённые тоже будут удалены. Отменить это нельзя.",
        pasteToFormat: "Вставить в %@",
        pastePlainToFormat: "Вставить в %@ без форматирования",
        copyKeepingWindow: "Скопировать, не закрывая окно",
        share: "Поделиться…",
        searchActions: "Поиск действий…")

    static let es = ClipboardDetailStrings(
        information: "Información",
        source: "Origen",
        type: "Tipo",
        characters: "Caracteres",
        words: "Palabras",
        dimensions: "Dimensiones",
        files: "Archivos",
        timesCopied: "Veces copiado",
        lastCopied: "Última copia",
        allTypes: "Todos los tipos",
        text: "Texto",
        images: "Imágenes",
        image: "Imagen",
        links: "Enlaces",
        link: "Enlace",
        emails: "Correos",
        email: "Correo",
        openingSelection: "Seleccionado al abrir",
        selectTop: "Inicio de la lista",
        selectRecent: "Elemento no fijado más reciente",
        paste: "Pegar",
        actionsShortcut: "Menú de acciones",
        actionsShortcutCaption: "Abre las acciones del elemento elegido en la ventana del historial.",
        actionsListCaption: "Marca lo que muestra el menú y muévelo hacia arriba o hacia abajo. Las acciones ocultas conservan sus atajos.",
        deleteAll: "Borrar todo el historial",
        deleteAllConfirmFormat: "¿Borrar los %d elementos?",
        deleteAllMessage: "Los elementos fijados también se borran. No se puede deshacer.",
        pasteToFormat: "Pegar en %@",
        pastePlainToFormat: "Pegar como texto sin formato en %@",
        copyKeepingWindow: "Copiar y dejar la ventana abierta",
        share: "Compartir…",
        searchActions: "Buscar acciones…")

    static let ca = ClipboardDetailStrings(
        information: "Informació",
        source: "Origen",
        type: "Tipus",
        characters: "Caràcters",
        words: "Paraules",
        dimensions: "Dimensions",
        files: "Fitxers",
        timesCopied: "Vegades copiat",
        lastCopied: "Darrera còpia",
        allTypes: "Tots els tipus",
        text: "Text",
        images: "Imatges",
        image: "Imatge",
        links: "Enllaços",
        link: "Enllaç",
        emails: "Correus",
        email: "Correu",
        openingSelection: "Seleccionat en obrir",
        selectTop: "Inici de la llista",
        selectRecent: "Element no fixat més recent",
        paste: "Enganxa",
        actionsShortcut: "Menú d’accions",
        actionsShortcutCaption: "Obre les accions de l’element triat a la finestra de l’historial.",
        actionsListCaption: "Marca el que mostra el menú i mou-ho amunt o avall. Les accions amagades conserven les seves dreceres.",
        deleteAll: "Suprimeix tot l’historial",
        deleteAllConfirmFormat: "Voleu suprimir els %d elements?",
        deleteAllMessage: "Els elements fixats també se suprimeixen. No es pot desfer.",
        pasteToFormat: "Enganxa a %@",
        pastePlainToFormat: "Enganxa com a text sense format a %@",
        copyKeepingWindow: "Copia i mantén la finestra oberta",
        share: "Comparteix…",
        searchActions: "Cerca accions…")

    static let sk = ClipboardDetailStrings(
        information: "Informácie",
        source: "Zdroj",
        type: "Typ",
        characters: "Znaky",
        words: "Slová",
        dimensions: "Rozmery",
        files: "Súbory",
        timesCopied: "Počet skopírovaní",
        lastCopied: "Naposledy skopírované",
        allTypes: "Všetky typy",
        text: "Text",
        images: "Obrázky",
        image: "Obrázok",
        links: "Odkazy",
        link: "Odkaz",
        emails: "E-maily",
        email: "E-mail",
        openingSelection: "Vybrané po otvorení",
        selectTop: "Začiatok zoznamu",
        selectRecent: "Najnovšia nepripnutá položka",
        paste: "Vložiť",
        actionsShortcut: "Ponuka akcií",
        actionsShortcutCaption: "Otvorí akcie pre vybranú položku v okne histórie.",
        actionsListCaption: "Označte, čo má ponuka zobrazovať, a posuňte to vyššie alebo nižšie. Skratky skrytých akcií fungujú ďalej.",
        deleteAll: "Vymazať celú históriu",
        deleteAllConfirmFormat: "Vymazať všetky položky (%d)?",
        deleteAllMessage: "Vymažú sa aj pripnuté položky. Túto akciu nemožno vrátiť.",
        pasteToFormat: "Vložiť do %@",
        pastePlainToFormat: "Vložiť ako čistý text do %@",
        copyKeepingWindow: "Kopírovať a ponechať okno otvorené",
        share: "Zdieľať…",
        searchActions: "Hľadať akcie…")

    static let cs = ClipboardDetailStrings(
        information: "Informace",
        source: "Zdroj",
        type: "Typ",
        characters: "Znaky",
        words: "Slova",
        dimensions: "Rozměry",
        files: "Soubory",
        timesCopied: "Počet zkopírování",
        lastCopied: "Naposledy zkopírováno",
        allTypes: "Všechny typy",
        text: "Text",
        images: "Obrázky",
        image: "Obrázek",
        links: "Odkazy",
        link: "Odkaz",
        emails: "E-maily",
        email: "E-mail",
        openingSelection: "Vybráno po otevření",
        selectTop: "Začátek seznamu",
        selectRecent: "Nejnovější nepřipnutá položka",
        paste: "Vložit",
        actionsShortcut: "Nabídka akcí",
        actionsShortcutCaption: "Otevře akce pro vybranou položku v okně historie.",
        actionsListCaption: "Zaškrtněte, co má nabídka zobrazovat, a posuňte to výš nebo níž. Zkratky skrytých akcí fungují dál.",
        deleteAll: "Smazat celou historii",
        deleteAllConfirmFormat: "Smazat všechny položky (%d)?",
        deleteAllMessage: "Smažou se i připnuté položky. Tuto akci nelze vrátit.",
        pasteToFormat: "Vložit do %@",
        pastePlainToFormat: "Vložit jako prostý text do %@",
        copyKeepingWindow: "Zkopírovat a nechat okno otevřené",
        share: "Sdílet…",
        searchActions: "Hledat akce…")

    static let de = ClipboardDetailStrings(
        information: "Informationen",
        source: "Quelle",
        type: "Typ",
        characters: "Zeichen",
        words: "Wörter",
        dimensions: "Abmessungen",
        files: "Dateien",
        timesCopied: "Wie oft kopiert",
        lastCopied: "Zuletzt kopiert",
        allTypes: "Alle Typen",
        text: "Text",
        images: "Bilder",
        image: "Bild",
        links: "Links",
        link: "Link",
        emails: "E-Mail-Adressen",
        email: "E-Mail-Adresse",
        openingSelection: "Beim Öffnen ausgewählt",
        selectTop: "Anfang der Liste",
        selectRecent: "Neuester nicht angehefteter Eintrag",
        paste: "Einsetzen",
        actionsShortcut: "Aktionsmenü",
        actionsShortcutCaption: "Öffnet im Verlaufsfenster die Aktionen für den ausgewählten Eintrag.",
        actionsListCaption: "Wähle aus, was das Menü zeigt, und verschiebe es nach oben oder unten. Ausgeblendete Aktionen behalten ihre Kurzbefehle.",
        deleteAll: "Gesamten Verlauf löschen",
        deleteAllConfirmFormat: "Alle %d Einträge löschen?",
        deleteAllMessage: "Angeheftete Einträge werden auch gelöscht. Dies lässt sich nicht rückgängig machen.",
        pasteToFormat: "In %@ einsetzen",
        pastePlainToFormat: "Als reinen Text in %@ einsetzen",
        copyKeepingWindow: "Kopieren und Fenster offen lassen",
        share: "Teilen …",
        searchActions: "Aktionen suchen …")

    static let fr = ClipboardDetailStrings(
        information: "Informations",
        source: "Source",
        type: "Type",
        characters: "Caractères",
        words: "Mots",
        dimensions: "Dimensions",
        files: "Fichiers",
        timesCopied: "Nombre de copies",
        lastCopied: "Dernière copie",
        allTypes: "Tous les types",
        text: "Texte",
        images: "Images",
        image: "Image",
        links: "Liens",
        link: "Lien",
        emails: "Adresses e-mail",
        email: "Adresse e-mail",
        openingSelection: "Sélection à l’ouverture",
        selectTop: "Haut de la liste",
        selectRecent: "Élément non épinglé le plus récent",
        paste: "Coller",
        actionsShortcut: "Menu d’actions",
        actionsShortcutCaption: "Ouvre les actions de l’élément choisi dans la fenêtre de l’historique.",
        actionsListCaption: "Cochez ce que le menu affiche et déplacez-le vers le haut ou vers le bas. Les actions masquées gardent leurs raccourcis.",
        deleteAll: "Effacer tout l’historique",
        deleteAllConfirmFormat: "Effacer les %d éléments\u{00A0}?",
        deleteAllMessage: "Les éléments épinglés sont aussi effacés. Cette action est irréversible.",
        pasteToFormat: "Coller dans %@",
        pastePlainToFormat: "Coller en texte brut dans %@",
        copyKeepingWindow: "Copier et garder la fenêtre ouverte",
        share: "Partager…",
        searchActions: "Rechercher des actions…")

    static let it = ClipboardDetailStrings(
        information: "Informazioni",
        source: "Origine",
        type: "Tipo",
        characters: "Caratteri",
        words: "Parole",
        dimensions: "Dimensioni",
        files: "File",
        timesCopied: "Volte copiato",
        lastCopied: "Ultima copia",
        allTypes: "Tutti i tipi",
        text: "Testo",
        images: "Immagini",
        image: "Immagine",
        links: "Link",
        link: "Link",
        emails: "Email",
        email: "Email",
        openingSelection: "Selezionato all’apertura",
        selectTop: "Inizio dell’elenco",
        selectRecent: "Elemento non fissato più recente",
        paste: "Incolla",
        actionsShortcut: "Menu azioni",
        actionsShortcutCaption: "Apre le azioni per l’elemento scelto nella finestra della cronologia.",
        actionsListCaption: "Seleziona cosa mostra il menu e spostalo in alto o in basso. Le azioni nascoste mantengono le loro scorciatoie.",
        deleteAll: "Cancella tutta la cronologia",
        deleteAllConfirmFormat: "Cancellare tutti i %d elementi?",
        deleteAllMessage: "Vengono cancellati anche gli elementi fissati. L’azione è irreversibile.",
        pasteToFormat: "Incolla in %@",
        pastePlainToFormat: "Incolla come testo semplice in %@",
        copyKeepingWindow: "Copia e tieni aperta la finestra",
        share: "Condividi…",
        searchActions: "Cerca azioni…")

    static let ja = ClipboardDetailStrings(
        information: "情報",
        source: "コピー元",
        type: "種類",
        characters: "文字数",
        words: "単語数",
        dimensions: "サイズ",
        files: "ファイル",
        timesCopied: "コピー回数",
        lastCopied: "最後のコピー",
        allTypes: "すべての種類",
        text: "テキスト",
        images: "画像",
        image: "画像",
        links: "リンク",
        link: "リンク",
        emails: "メールアドレス",
        email: "メールアドレス",
        openingSelection: "開いたときの選択",
        selectTop: "リストの先頭",
        selectRecent: "ピン留めしていない最新の項目",
        paste: "ペースト",
        actionsShortcut: "操作メニュー",
        actionsShortcutCaption: "履歴ウインドウで選択中の項目の操作を開きます。",
        actionsListCaption: "メニューに表示する操作を選び、上下に並べ替えます。非表示にした操作のショートカットは引き続き使えます。",
        deleteAll: "すべての履歴を削除",
        deleteAllConfirmFormat: "%d件すべてを削除しますか？",
        deleteAllMessage: "固定した項目も削除されます。この操作は取り消せません。",
        pasteToFormat: "%@にペースト",
        pastePlainToFormat: "%@にプレーンテキストでペースト",
        copyKeepingWindow: "コピーしてウインドウを開いたままにする",
        share: "共有…",
        searchActions: "操作を検索…")

    static let ko = ClipboardDetailStrings(
        information: "정보",
        source: "출처",
        type: "유형",
        characters: "글자 수",
        words: "단어 수",
        dimensions: "크기",
        files: "파일",
        timesCopied: "복사한 횟수",
        lastCopied: "마지막 복사",
        allTypes: "모든 유형",
        text: "텍스트",
        images: "이미지",
        image: "이미지",
        links: "링크",
        link: "링크",
        emails: "이메일 주소",
        email: "이메일 주소",
        openingSelection: "열 때 선택되는 항목",
        selectTop: "목록 맨 위",
        selectRecent: "고정하지 않은 최신 항목",
        paste: "붙여넣기",
        actionsShortcut: "동작 메뉴",
        actionsShortcutCaption: "기록 창에서 선택한 항목의 동작을 엽니다.",
        actionsListCaption: "메뉴에 표시할 동작을 선택하고 위아래로 옮기세요. 숨긴 동작의 단축키는 계속 작동합니다.",
        deleteAll: "전체 기록 삭제",
        deleteAllConfirmFormat: "항목 %d개를 모두 삭제할까요?",
        deleteAllMessage: "고정한 항목도 삭제됩니다. 이 작업은 되돌릴 수 없습니다.",
        pasteToFormat: "%@에 붙여넣기",
        pastePlainToFormat: "%@에 일반 텍스트로 붙여넣기",
        copyKeepingWindow: "복사하고 창 열어 두기",
        share: "공유…",
        searchActions: "동작 검색…")

    static let zhHans = ClipboardDetailStrings(
        information: "信息",
        source: "来源",
        type: "类型",
        characters: "字符数",
        words: "单词数",
        dimensions: "尺寸",
        files: "文件",
        timesCopied: "复制次数",
        lastCopied: "上次复制",
        allTypes: "所有类型",
        text: "文本",
        images: "图片",
        image: "图片",
        links: "链接",
        link: "链接",
        emails: "邮箱地址",
        email: "邮箱地址",
        openingSelection: "打开时选中",
        selectTop: "列表顶部",
        selectRecent: "最新的未固定条目",
        paste: "粘贴",
        actionsShortcut: "操作菜单",
        actionsShortcutCaption: "在历史记录窗口中打开所选项目的操作。",
        actionsListCaption: "勾选菜单要显示的操作，并上移或下移。隐藏的操作仍可使用快捷键。",
        deleteAll: "删除全部历史记录",
        deleteAllConfirmFormat: "删除全部 %d 个项目？",
        deleteAllMessage: "固定的项目也会删除。此操作无法撤销。",
        pasteToFormat: "粘贴到 %@",
        pastePlainToFormat: "以纯文本粘贴到 %@",
        copyKeepingWindow: "拷贝并保持窗口打开",
        share: "共享…",
        searchActions: "搜索操作…")

    static let zhTW = ClipboardDetailStrings(
        information: "資訊",
        source: "來源",
        type: "類型",
        characters: "字元數",
        words: "字數",
        dimensions: "尺寸",
        files: "檔案",
        timesCopied: "拷貝次數",
        lastCopied: "上次拷貝",
        allTypes: "所有類型",
        text: "文字",
        images: "影像",
        image: "影像",
        links: "連結",
        link: "連結",
        emails: "電子郵件地址",
        email: "電子郵件地址",
        openingSelection: "開啟時選取",
        selectTop: "列表頂端",
        selectRecent: "最新的未釘選項目",
        paste: "貼上",
        actionsShortcut: "動作選單",
        actionsShortcutCaption: "在歷史紀錄視窗中開啟所選項目的動作。",
        actionsListCaption: "勾選選單要顯示的動作，並上移或下移。隱藏的動作仍可使用快速鍵。",
        deleteAll: "刪除所有歷史紀錄",
        deleteAllConfirmFormat: "要刪除全部 %d 個項目嗎？",
        deleteAllMessage: "固定的項目也會刪除。此動作無法復原。",
        pasteToFormat: "貼到 %@",
        pastePlainToFormat: "以純文字貼到 %@",
        copyKeepingWindow: "拷貝並保持視窗開啟",
        share: "分享…",
        searchActions: "搜尋動作…")

    static let zhHK = ClipboardDetailStrings(
        information: "資訊",
        source: "來源",
        type: "類型",
        characters: "字元數",
        words: "字數",
        dimensions: "尺寸",
        files: "檔案",
        timesCopied: "複製次數",
        lastCopied: "上次複製",
        allTypes: "所有類型",
        text: "文字",
        images: "圖像",
        image: "圖像",
        links: "連結",
        link: "連結",
        emails: "電郵地址",
        email: "電郵地址",
        openingSelection: "開啟時選取",
        selectTop: "列表頂部",
        selectRecent: "最新的未釘選項目",
        paste: "貼上",
        actionsShortcut: "動作選單",
        actionsShortcutCaption: "在記錄視窗中開啟所選項目的動作。",
        actionsListCaption: "剔選選單要顯示的動作，並上移或下移。隱藏的動作仍可使用快速鍵。",
        deleteAll: "刪除所有記錄",
        deleteAllConfirmFormat: "要刪除全部 %d 個項目嗎？",
        deleteAllMessage: "固定的項目亦會刪除。此動作無法還原。",
        pasteToFormat: "貼到 %@",
        pastePlainToFormat: "以純文字貼到 %@",
        copyKeepingWindow: "拷貝並保持視窗開啟",
        share: "分享…",
        searchActions: "搜尋動作…")

    static let uk = ClipboardDetailStrings(
        information: "Інформація",
        source: "Джерело",
        type: "Тип",
        characters: "Символи",
        words: "Слова",
        dimensions: "Розміри",
        files: "Файли",
        timesCopied: "Скільки разів скопійовано",
        lastCopied: "Останнє копіювання",
        allTypes: "Усі типи",
        text: "Текст",
        images: "Зображення",
        image: "Зображення",
        links: "Посилання",
        link: "Посилання",
        emails: "Адреси пошти",
        email: "Адреса пошти",
        openingSelection: "Що вибрано при відкритті",
        selectTop: "Верх списку",
        selectRecent: "Найновіший незакріплений запис",
        paste: "Вставити",
        actionsShortcut: "Меню дій",
        actionsShortcutCaption: "Відкриває дії для вибраного елемента у вікні історії.",
        actionsListCaption: "Позначте, що показувати в меню, і розташуйте пункти вище або нижче. Сполучення клавіш прихованих дій працюють і далі.",
        deleteAll: "Видалити всю історію",
        deleteAllConfirmFormat: "Видалити всі елементи (%d)?",
        deleteAllMessage: "Закріплені теж буде видалено. Скасувати це не можна.",
        pasteToFormat: "Вставити в %@",
        pastePlainToFormat: "Вставити в %@ без форматування",
        copyKeepingWindow: "Скопіювати, не закриваючи вікно",
        share: "Поділитися…",
        searchActions: "Пошук дій…")
}
