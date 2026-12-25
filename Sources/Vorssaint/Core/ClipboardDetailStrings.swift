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
        selectRecent: "Newest unpinned entry")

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
        selectRecent: "Nieuwste niet-vastgezette item")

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
        selectRecent: "Item não fixado mais recente")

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
        selectRecent: "En yeni sabitlenmemiş öğe")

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
        selectRecent: "Свежая незакреплённая запись")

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
        selectRecent: "Elemento no fijado más reciente")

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
        selectRecent: "Element no fixat més recent")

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
        selectRecent: "Najnovšia nepripnutá položka")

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
        selectRecent: "Nejnovější nepřipnutá položka")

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
        selectRecent: "Neuester nicht angehefteter Eintrag")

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
        selectRecent: "Élément non épinglé le plus récent")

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
        selectRecent: "Elemento non fissato più recente")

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
        selectRecent: "ピン留めしていない最新の項目")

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
        selectRecent: "고정하지 않은 최신 항목")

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
        selectRecent: "最新的未固定条目")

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
        selectRecent: "最新的未釘選項目")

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
        selectRecent: "最新的未釘選項目")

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
        selectRecent: "Найновіший незакріплений запис")
}
