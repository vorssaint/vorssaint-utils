// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Words for Focus Blur and the Deep Work group it belongs to. Kept in one
/// small catalog so the hub, Settings and Command Bar always say the same thing.
struct FocusBlurStrings {
    let groupName: String
    let title: String
    let hubDescription: String
    let caption: String
    let modeLabel: String
    let modeActiveWindow: String
    let modeWholeApp: String
    let blurToggle: String
    let tintColor: String
    let tintOpacity: String
    let grainLevel: String
    let fadeToggle: String
    let autoColorToggle: String
    let blurStrength: String
    let fadeHeight: String
    let grainSize: String
    let blurSectionTitle: String
    let textureSectionTitle: String

    static func localized(_ language: AppLanguage) -> FocusBlurStrings {
        switch language {
        case .enUS:
            return .init(
                groupName: "Deep Work",
                title: "Focus Blur",
                hubDescription: "Blur and dim everything behind the window you are working in",
                caption: "Keeps your active window sharp and blurs and dims everything behind it.",
                modeLabel: "Keep sharp",
                modeActiveWindow: "Active window",
                modeWholeApp: "Whole app",
                blurToggle: "Blur",
                tintColor: "Tint color",
                tintOpacity: "Tint opacity",
                grainLevel: "Film grain",
                fadeToggle: "Fade from top",
                autoColorToggle: "Automatic day/night color",
                blurStrength: "Blur strength",
                fadeHeight: "Fade height",
                grainSize: "Grain size",
                blurSectionTitle: "Blur and tint",
                textureSectionTitle: "Texture")
        case .nl:
            return .init(
                groupName: "Diep werk",
                title: "Focusvervaging",
                hubDescription: "Vervaagt en dimt alles achter het venster waarin je werkt",
                caption: "Houdt je actieve venster scherp en vervaagt en dimt alles erachter.",
                modeLabel: "Scherp houden",
                modeActiveWindow: "Actief venster",
                modeWholeApp: "Hele app",
                blurToggle: "Vervaging",
                tintColor: "Tintkleur",
                tintOpacity: "Dekking van tint",
                grainLevel: "Filmkorrel",
                fadeToggle: "Verloop vanaf boven",
                autoColorToggle: "Automatische dag-/nachtkleur",
                blurStrength: "Sterkte van vervaging",
                fadeHeight: "Hoogte van verloop",
                grainSize: "Korrelgrootte",
                blurSectionTitle: "Vervaging en tint",
                textureSectionTitle: "Textuur")
        case .ptBR:
            return .init(
                groupName: "Trabalho profundo",
                title: "Foco com desfoque",
                hubDescription: "Desfoca e escurece tudo o que está atrás da janela em que você trabalha",
                caption: "Mantém a janela ativa nítida e desfoca e escurece tudo o que está atrás dela.",
                modeLabel: "Manter nítido",
                modeActiveWindow: "Janela ativa",
                modeWholeApp: "App inteiro",
                blurToggle: "Desfoque",
                tintColor: "Cor da tonalidade",
                tintOpacity: "Opacidade da tonalidade",
                grainLevel: "Granulação de filme",
                fadeToggle: "Degradê a partir do topo",
                autoColorToggle: "Cor automática dia/noite",
                blurStrength: "Intensidade do desfoque",
                fadeHeight: "Altura do degradê",
                grainSize: "Tamanho da granulação",
                blurSectionTitle: "Desfoque e tonalidade",
                textureSectionTitle: "Textura")
        case .tr:
            return .init(
                groupName: "Derin Çalışma",
                title: "Odak Bulanıklığı",
                hubDescription: "Üzerinde çalıştığın pencerenin arkasındaki her şeyi bulanıklaştırır ve karartır",
                caption: "Etkin pencereyi net tutar, arkasındaki her şeyi bulanıklaştırıp karartır.",
                modeLabel: "Net kalacak olan",
                modeActiveWindow: "Etkin pencere",
                modeWholeApp: "Tüm uygulama",
                blurToggle: "Bulanıklık",
                tintColor: "Renk tonu",
                tintOpacity: "Ton opaklığı",
                grainLevel: "Film greni",
                fadeToggle: "Üstten solma",
                autoColorToggle: "Otomatik gündüz/gece rengi",
                blurStrength: "Bulanıklık gücü",
                fadeHeight: "Solma yüksekliği",
                grainSize: "Gren boyutu",
                blurSectionTitle: "Bulanıklık ve ton",
                textureSectionTitle: "Doku")
        case .ru:
            return .init(
                groupName: "Глубокая работа",
                title: "Размытие фона",
                hubDescription: "Размывает и затемняет всё позади окна, в котором вы работаете",
                caption: "Оставляет активное окно чётким, а всё за ним размывает и затемняет.",
                modeLabel: "Оставлять чётким",
                modeActiveWindow: "Активное окно",
                modeWholeApp: "Всё приложение",
                blurToggle: "Размытие",
                tintColor: "Цвет тонировки",
                tintOpacity: "Непрозрачность тонировки",
                grainLevel: "Зернистость плёнки",
                fadeToggle: "Затухание сверху",
                autoColorToggle: "Автоматический цвет день/ночь",
                blurStrength: "Сила размытия",
                fadeHeight: "Высота затухания",
                grainSize: "Размер зерна",
                blurSectionTitle: "Размытие и тонировка",
                textureSectionTitle: "Текстура")
        case .es:
            return .init(
                groupName: "Trabajo profundo",
                title: "Foco con desenfoque",
                hubDescription: "Desenfoca y atenúa todo lo que hay detrás de la ventana en la que trabajas",
                caption: "Mantiene nítida la ventana activa y desenfoca y atenúa todo lo que hay detrás.",
                modeLabel: "Mantener nítido",
                modeActiveWindow: "Ventana activa",
                modeWholeApp: "App completa",
                blurToggle: "Desenfoque",
                tintColor: "Color del tinte",
                tintOpacity: "Opacidad del tinte",
                grainLevel: "Grano de película",
                fadeToggle: "Degradado desde arriba",
                autoColorToggle: "Color automático día/noche",
                blurStrength: "Intensidad del desenfoque",
                fadeHeight: "Altura del degradado",
                grainSize: "Tamaño del grano",
                blurSectionTitle: "Desenfoque y tinte",
                textureSectionTitle: "Textura")
        case .sk:
            return .init(
                groupName: "Hlboká práca",
                title: "Rozmazanie pozadia",
                hubDescription: "Rozmaže a stmaví všetko za oknom, v ktorom pracujete",
                caption: "Aktívne okno ostane ostré, všetko za ním sa rozmaže a stmaví.",
                modeLabel: "Ponechať ostré",
                modeActiveWindow: "Aktívne okno",
                modeWholeApp: "Celá aplikácia",
                blurToggle: "Rozmazanie",
                tintColor: "Farba odtieňa",
                tintOpacity: "Nepriehľadnosť odtieňa",
                grainLevel: "Filmové zrno",
                fadeToggle: "Zoslabenie od vrchu",
                autoColorToggle: "Automatická farba deň/noc",
                blurStrength: "Sila rozmazania",
                fadeHeight: "Výška zoslabenia",
                grainSize: "Veľkosť zrna",
                blurSectionTitle: "Rozmazanie a odtieň",
                textureSectionTitle: "Textúra")
        case .cs:
            return .init(
                groupName: "Hluboká práce",
                title: "Rozmazání pozadí",
                hubDescription: "Rozmaže a ztmaví vše za oknem, ve kterém pracujete",
                caption: "Aktivní okno zůstane ostré, vše za ním se rozmaže a ztmaví.",
                modeLabel: "Ponechat ostré",
                modeActiveWindow: "Aktivní okno",
                modeWholeApp: "Celá aplikace",
                blurToggle: "Rozmazání",
                tintColor: "Barva tónování",
                tintOpacity: "Neprůhlednost tónování",
                grainLevel: "Filmové zrno",
                fadeToggle: "Přechod shora",
                autoColorToggle: "Automatická barva den/noc",
                blurStrength: "Síla rozmazání",
                fadeHeight: "Výška přechodu",
                grainSize: "Velikost zrna",
                blurSectionTitle: "Rozmazání a tónování",
                textureSectionTitle: "Textura")
        case .de:
            return .init(
                groupName: "Tiefes Arbeiten",
                title: "Fokus-Unschärfe",
                hubDescription: "Macht alles hinter dem Fenster, in dem du arbeitest, unscharf und dunkler",
                caption: "Hält das aktive Fenster scharf und macht alles dahinter unscharf und dunkler.",
                modeLabel: "Scharf halten",
                modeActiveWindow: "Aktives Fenster",
                modeWholeApp: "Ganze App",
                blurToggle: "Unschärfe",
                tintColor: "Tönungsfarbe",
                tintOpacity: "Tönungsdeckkraft",
                grainLevel: "Filmkorn",
                fadeToggle: "Verlauf von oben",
                autoColorToggle: "Automatische Tag-/Nachtfarbe",
                blurStrength: "Unschärfestärke",
                fadeHeight: "Verlaufshöhe",
                grainSize: "Korngröße",
                blurSectionTitle: "Unschärfe und Tönung",
                textureSectionTitle: "Textur")
        case .fr:
            return .init(
                groupName: "Travail en profondeur",
                title: "Flou de concentration",
                hubDescription: "Floute et assombrit tout ce qui se trouve derrière la fenêtre dans laquelle vous travaillez",
                caption: "Garde la fenêtre active nette et floute et assombrit tout ce qui se trouve derrière.",
                modeLabel: "Garder net",
                modeActiveWindow: "Fenêtre active",
                modeWholeApp: "Toute l’app",
                blurToggle: "Flou",
                tintColor: "Couleur de la teinte",
                tintOpacity: "Opacité de la teinte",
                grainLevel: "Grain de film",
                fadeToggle: "Dégradé depuis le haut",
                autoColorToggle: "Couleur automatique jour/nuit",
                blurStrength: "Intensité du flou",
                fadeHeight: "Hauteur du dégradé",
                grainSize: "Taille du grain",
                blurSectionTitle: "Flou et teinte",
                textureSectionTitle: "Texture")
        case .it:
            return .init(
                groupName: "Lavoro profondo",
                title: "Sfocatura focus",
                hubDescription: "Sfoca e oscura tutto ciò che si trova dietro la finestra in cui lavori",
                caption: "Mantiene nitida la finestra attiva e sfoca e oscura tutto ciò che c’è dietro.",
                modeLabel: "Mantieni nitido",
                modeActiveWindow: "Finestra attiva",
                modeWholeApp: "Intera app",
                blurToggle: "Sfocatura",
                tintColor: "Colore della tinta",
                tintOpacity: "Opacità della tinta",
                grainLevel: "Grana pellicola",
                fadeToggle: "Sfumatura dall’alto",
                autoColorToggle: "Colore automatico giorno/notte",
                blurStrength: "Intensità della sfocatura",
                fadeHeight: "Altezza della sfumatura",
                grainSize: "Dimensione della grana",
                blurSectionTitle: "Sfocatura e tinta",
                textureSectionTitle: "Texture")
        case .ja:
            return .init(
                groupName: "ディープワーク",
                title: "フォーカスぼかし",
                hubDescription: "作業中のウインドウの背後をすべてぼかして暗くします",
                caption: "アクティブなウインドウをくっきり保ち、その背後をぼかして暗くします。",
                modeLabel: "くっきり表示する対象",
                modeActiveWindow: "アクティブなウインドウ",
                modeWholeApp: "アプリ全体",
                blurToggle: "ぼかし",
                tintColor: "オーバーレイの色",
                tintOpacity: "オーバーレイの不透明度",
                grainLevel: "フィルムグレイン",
                fadeToggle: "上からフェード",
                autoColorToggle: "昼夜で色を自動調整",
                blurStrength: "ぼかしの強さ",
                fadeHeight: "フェードの高さ",
                grainSize: "グレインのサイズ",
                blurSectionTitle: "ぼかしと色合い",
                textureSectionTitle: "テクスチャ")
        case .ko:
            return .init(
                groupName: "딥 워크",
                title: "포커스 블러",
                hubDescription: "작업 중인 윈도우 뒤의 모든 것을 흐리게 하고 어둡게 합니다",
                caption: "활성 윈도우는 선명하게 유지하고 그 뒤의 모든 것을 흐리게 하고 어둡게 합니다.",
                modeLabel: "선명하게 유지할 범위",
                modeActiveWindow: "활성 윈도우",
                modeWholeApp: "앱 전체",
                blurToggle: "흐림 효과",
                tintColor: "색조 색상",
                tintOpacity: "색조 불투명도",
                grainLevel: "필름 그레인",
                fadeToggle: "위에서 페이드",
                autoColorToggle: "낮/밤 자동 색상",
                blurStrength: "흐림 강도",
                fadeHeight: "페이드 높이",
                grainSize: "그레인 크기",
                blurSectionTitle: "흐림 및 색조",
                textureSectionTitle: "질감")
        case .uk:
            return .init(
                groupName: "Глибока робота",
                title: "Розмиття фону",
                hubDescription: "Розмиває й затемнює все позаду вікна, в якому ви працюєте",
                caption: "Залишає активне вікно чітким, а все за ним розмиває й затемнює.",
                modeLabel: "Залишати чітким",
                modeActiveWindow: "Активне вікно",
                modeWholeApp: "Уся програма",
                blurToggle: "Розмиття",
                tintColor: "Колір тонування",
                tintOpacity: "Непрозорість тонування",
                grainLevel: "Зернистість плівки",
                fadeToggle: "Згасання зверху",
                autoColorToggle: "Автоматичний колір день/ніч",
                blurStrength: "Сила розмиття",
                fadeHeight: "Висота згасання",
                grainSize: "Розмір зерна",
                blurSectionTitle: "Розмиття й тонування",
                textureSectionTitle: "Текстура")
        case .zhHans:
            return .init(
                groupName: "深度工作",
                title: "专注模糊",
                hubDescription: "模糊并压暗你正在使用的窗口后面的所有内容",
                caption: "保持当前窗口清晰，并模糊、压暗其后的所有内容。",
                modeLabel: "保持清晰的范围",
                modeActiveWindow: "当前窗口",
                modeWholeApp: "整个 App",
                blurToggle: "模糊",
                tintColor: "色调颜色",
                tintOpacity: "色调不透明度",
                grainLevel: "胶片颗粒",
                fadeToggle: "从顶部渐隐",
                autoColorToggle: "昼夜自动调色",
                blurStrength: "模糊强度",
                fadeHeight: "渐隐高度",
                grainSize: "颗粒大小",
                blurSectionTitle: "模糊与色调",
                textureSectionTitle: "质感")
        case .zhTW:
            return .init(
                groupName: "深度工作",
                title: "專注模糊",
                hubDescription: "將你正在使用的視窗後方的所有內容模糊並調暗",
                caption: "讓目前視窗保持清晰，並將其後方的所有內容模糊、調暗。",
                modeLabel: "保持清晰的範圍",
                modeActiveWindow: "目前視窗",
                modeWholeApp: "整個 App",
                blurToggle: "模糊",
                tintColor: "色調顏色",
                tintOpacity: "色調不透明度",
                grainLevel: "底片顆粒",
                fadeToggle: "從頂部淡出",
                autoColorToggle: "日夜自動調色",
                blurStrength: "模糊強度",
                fadeHeight: "淡出高度",
                grainSize: "顆粒大小",
                blurSectionTitle: "模糊與色調",
                textureSectionTitle: "質感")
        case .zhHK:
            return .init(
                groupName: "深度工作",
                title: "專注模糊",
                hubDescription: "將你正在使用的視窗後面的所有內容模糊並調暗",
                caption: "令目前視窗保持清晰，並將其後面的所有內容模糊、調暗。",
                modeLabel: "保持清晰的範圍",
                modeActiveWindow: "目前視窗",
                modeWholeApp: "整個 App",
                blurToggle: "模糊",
                tintColor: "色調顏色",
                tintOpacity: "色調不透明度",
                grainLevel: "菲林顆粒",
                fadeToggle: "由頂部淡出",
                autoColorToggle: "日夜自動調色",
                blurStrength: "模糊強度",
                fadeHeight: "淡出高度",
                grainSize: "顆粒大小",
                blurSectionTitle: "模糊與色調",
                textureSectionTitle: "質感")
        case .ca:
            return .init(
                groupName: "Treball profund",
                title: "Difuminat de concentració",
                hubDescription: "Difumina i enfosqueix tot el que hi ha darrere de la finestra on treballes",
                caption: "Manté nítida la finestra activa i difumina i enfosqueix tot el que hi ha al darrere.",
                modeLabel: "Mantén nítid",
                modeActiveWindow: "Finestra activa",
                modeWholeApp: "Tota l’app",
                blurToggle: "Difuminat",
                tintColor: "Color del tint",
                tintOpacity: "Opacitat del tint",
                grainLevel: "Gra de pel·lícula",
                fadeToggle: "Degradat des de dalt",
                autoColorToggle: "Color automàtic dia/nit",
                blurStrength: "Intensitat del difuminat",
                fadeHeight: "Alçada del degradat",
                grainSize: "Mida del gra",
                blurSectionTitle: "Difuminat i tint",
                textureSectionTitle: "Textura")
        }
    }
}
