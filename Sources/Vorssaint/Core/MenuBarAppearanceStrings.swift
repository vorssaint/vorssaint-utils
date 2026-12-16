// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MenuBarAppearanceStrings {
    let label: String
    let values: String
    let bars: String
    let caption: String
    let fontWeight: String
    let fontWeightAutomatic: String
    let fontWeightRegular: String
    let fontWeightMedium: String
    let fontWeightSemibold: String
    let fontWeightBold: String
    let customize: String
    let normalColor: String
    let mediumColor: String
    let highColor: String
    let mediumFrom: String
    let highFrom: String
}

extension FeatureStrings {
    static func menuBarAppearance(_ language: AppLanguage) -> MenuBarAppearanceStrings {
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

extension MenuBarAppearanceStrings {
    static let enUS = MenuBarAppearanceStrings(
        label: "Usage display",
        values: "Values",
        bars: "Bars",
        caption: "Bars apply to CPU, GPU, memory and disk usage. Other readings stay numeric.",
        fontWeight: "Font weight",
        fontWeightAutomatic: "Default",
        fontWeightRegular: "Regular",
        fontWeightMedium: "Medium",
        fontWeightSemibold: "Semibold",
        fontWeightBold: "Bold",
        customize: "Bar colors and limits",
        normalColor: "Normal color",
        mediumColor: "Medium color",
        highColor: "High color",
        mediumFrom: "Medium from",
        highFrom: "High from"
    )

    static let nl = MenuBarAppearanceStrings(
        label: "Gebruiksweergave",
        values: "Waarden",
        bars: "Balken",
        caption: "Balken gelden voor CPU-, GPU-, geheugen- en schijfgebruik. Andere metingen blijven numeriek.",
        customize: "Balkkleuren en limieten",
        normalColor: "Normale kleur",
        mediumColor: "Kleur gemiddeld",
        highColor: "Kleur hoog",
        mediumFrom: "Gemiddeld vanaf",
        highFrom: "Hoog vanaf"
    )

    static let ptBR = MenuBarAppearanceStrings(
        label: "Exibição de uso",
        values: "Valores",
        bars: "Barras",
        caption: "As barras mostram o uso de CPU, GPU, memória e disco. As outras leituras continuam numéricas.",
        fontWeight: "Espessura da fonte",
        fontWeightAutomatic: "Padrão",
        fontWeightRegular: "Normal",
        fontWeightMedium: "Média",
        fontWeightSemibold: "Seminegrito",
        fontWeightBold: "Negrito",
        customize: "Cores e limites das barras",
        normalColor: "Cor normal",
        mediumColor: "Cor média",
        highColor: "Cor alta",
        mediumFrom: "Médio a partir de",
        highFrom: "Alto a partir de"
    )

    static let tr = MenuBarAppearanceStrings(
        label: "Kullanım görünümü",
        values: "Değerler",
        bars: "Çubuklar",
        caption: "Çubuklar CPU, GPU, bellek ve disk kullanımını gösterir. Diğer ölçümler sayısal kalır.",
        fontWeight: "Yazı tipi kalınlığı",
        fontWeightAutomatic: "Varsayılan",
        fontWeightRegular: "Normal",
        fontWeightMedium: "Orta",
        fontWeightSemibold: "Yarı kalın",
        fontWeightBold: "Kalın",
        customize: "Çubuk renkleri ve sınırları",
        normalColor: "Normal renk",
        mediumColor: "Orta renk",
        highColor: "Yüksek renk",
        mediumFrom: "Orta başlangıcı",
        highFrom: "Yüksek başlangıcı"
    )

    static let ru = MenuBarAppearanceStrings(
        label: "Отображение нагрузки",
        values: "Значения",
        bars: "Шкалы",
        caption: "Шкалы показывают загрузку CPU, GPU, памяти и диска. Остальные показатели остаются числовыми.",
        fontWeight: "Насыщенность шрифта",
        fontWeightAutomatic: "По умолчанию",
        fontWeightRegular: "Обычный",
        fontWeightMedium: "Средний",
        fontWeightSemibold: "Полужирный",
        fontWeightBold: "Жирный",
        customize: "Цвета и пороги шкал",
        normalColor: "Обычный цвет",
        mediumColor: "Средний цвет",
        highColor: "Высокий цвет",
        mediumFrom: "Средний от",
        highFrom: "Высокий от"
    )

    static let es = MenuBarAppearanceStrings(
        label: "Vista de uso",
        values: "Valores",
        bars: "Barras",
        caption: "Las barras muestran el uso de CPU, GPU, memoria y disco. Las demás lecturas siguen siendo numéricas.",
        fontWeight: "Grosor de fuente",
        fontWeightAutomatic: "Predeterminado",
        fontWeightRegular: "Normal",
        fontWeightMedium: "Medio",
        fontWeightSemibold: "Seminegrita",
        fontWeightBold: "Negrita",
        customize: "Colores y límites de las barras",
        normalColor: "Color normal",
        mediumColor: "Color medio",
        highColor: "Color alto",
        mediumFrom: "Medio desde",
        highFrom: "Alto desde"
    )

    static let ca = MenuBarAppearanceStrings(
        label: "Visualització de l’ús",
        values: "Valors",
        bars: "Barres",
        caption: "Les barres s’apliquen a l’ús de la CPU, la GPU, la memòria i el disc. Les altres lectures continuen sent numèriques.",
        customize: "Colors i límits de les barres",
        normalColor: "Color normal",
        mediumColor: "Color mitjà",
        highColor: "Color alt",
        mediumFrom: "Mitjà a partir de",
        highFrom: "Alt a partir de"
    )

    static let sk = MenuBarAppearanceStrings(
        label: "Zobrazenie vyťaženia",
        values: "Hodnoty",
        bars: "Pruhy",
        caption: "Pruhy platia pre vyťaženie CPU, GPU, pamäte a disku. Ostatné hodnoty zostávajú číselné.",
        fontWeight: "Hrúbka písma",
        fontWeightAutomatic: "Predvolené",
        fontWeightRegular: "Normálne",
        fontWeightMedium: "Stredné",
        fontWeightSemibold: "Polotučné",
        fontWeightBold: "Tučné",
        customize: "Farby a limity pruhov",
        normalColor: "Bežná farba",
        mediumColor: "Stredná farba",
        highColor: "Vysoká farba",
        mediumFrom: "Stredná od",
        highFrom: "Vysoká od"
    )

    static let cs = MenuBarAppearanceStrings(
        label: "Zobrazení vytížení",
        values: "Hodnoty",
        bars: "Pruhy",
        caption: "Pruhy platí pro vytížení CPU, GPU, paměti a disku. Ostatní hodnoty zůstávají číselné.",
        customize: "Barvy a limity pruhů",
        normalColor: "Běžná barva",
        mediumColor: "Střední barva",
        highColor: "Vysoká barva",
        mediumFrom: "Střední od",
        highFrom: "Vysoká od"
    )

    static let de = MenuBarAppearanceStrings(
        label: "Auslastungsanzeige",
        values: "Werte",
        bars: "Balken",
        caption: "Balken zeigen die Auslastung von CPU, GPU, Speicher und Festplatte. Andere Messwerte bleiben numerisch.",
        fontWeight: "Schriftstärke",
        fontWeightAutomatic: "Standard",
        fontWeightRegular: "Normal",
        fontWeightMedium: "Mittel",
        fontWeightSemibold: "Halbfett",
        fontWeightBold: "Fett",
        customize: "Balkenfarben und Grenzwerte",
        normalColor: "Normale Farbe",
        mediumColor: "Mittlere Farbe",
        highColor: "Hohe Farbe",
        mediumFrom: "Mittel ab",
        highFrom: "Hoch ab"
    )

    static let fr = MenuBarAppearanceStrings(
        label: "Affichage de l’utilisation",
        values: "Valeurs",
        bars: "Barres",
        caption: "Les barres indiquent l’utilisation du CPU, du GPU, de la mémoire et du disque. Les autres mesures restent numériques.",
        fontWeight: "Graisse de la police",
        fontWeightAutomatic: "Par défaut",
        fontWeightRegular: "Normal",
        fontWeightMedium: "Moyen",
        fontWeightSemibold: "Demi-gras",
        fontWeightBold: "Gras",
        customize: "Couleurs et seuils des barres",
        normalColor: "Couleur normale",
        mediumColor: "Couleur moyenne",
        highColor: "Couleur élevée",
        mediumFrom: "Moyen à partir de",
        highFrom: "Élevé à partir de"
    )

    static let it = MenuBarAppearanceStrings(
        label: "Visualizzazione utilizzo",
        values: "Valori",
        bars: "Barre",
        caption: "Le barre mostrano l’utilizzo di CPU, GPU, memoria e disco. Le altre letture restano numeriche.",
        fontWeight: "Spessore del carattere",
        fontWeightAutomatic: "Predefinito",
        fontWeightRegular: "Normale",
        fontWeightMedium: "Medio",
        fontWeightSemibold: "Semigrassetto",
        fontWeightBold: "Grassetto",
        customize: "Colori e soglie delle barre",
        normalColor: "Colore normale",
        mediumColor: "Colore medio",
        highColor: "Colore alto",
        mediumFrom: "Medio da",
        highFrom: "Alto da"
    )

    static let ja = MenuBarAppearanceStrings(
        label: "使用率の表示",
        values: "数値",
        bars: "バー",
        caption: "CPU、GPU、メモリ、ディスクの使用率をバーで表示します。その他の測定値は数値のままです。",
        fontWeight: "文字の太さ",
        fontWeightAutomatic: "デフォルト",
        fontWeightRegular: "標準",
        fontWeightMedium: "ミディアム",
        fontWeightSemibold: "セミボールド",
        fontWeightBold: "太字",
        customize: "バーの色としきい値",
        normalColor: "通常の色",
        mediumColor: "中程度の色",
        highColor: "高負荷の色",
        mediumFrom: "中程度の開始",
        highFrom: "高負荷の開始"
    )

    static let ko = MenuBarAppearanceStrings(
        label: "사용량 표시",
        values: "값",
        bars: "막대",
        caption: "CPU, GPU, 메모리 및 디스크 사용량을 막대로 표시합니다. 다른 측정값은 숫자로 유지됩니다.",
        fontWeight: "글꼴 두께",
        fontWeightAutomatic: "기본값",
        fontWeightRegular: "보통",
        fontWeightMedium: "중간",
        fontWeightSemibold: "약간 굵게",
        fontWeightBold: "굵게",
        customize: "막대 색상 및 기준",
        normalColor: "보통 색상",
        mediumColor: "중간 색상",
        highColor: "높음 색상",
        mediumFrom: "중간 시작",
        highFrom: "높음 시작"
    )

    static let zhHans = MenuBarAppearanceStrings(
        label: "使用率显示",
        values: "数值",
        bars: "条形",
        caption: "CPU、GPU、内存和磁盘使用率以条形显示。其他读数保持数字显示。",
        fontWeight: "字体粗细",
        fontWeightAutomatic: "默认",
        fontWeightRegular: "常规",
        fontWeightMedium: "中等",
        fontWeightSemibold: "半粗体",
        fontWeightBold: "粗体",
        customize: "条形颜色和阈值",
        normalColor: "正常颜色",
        mediumColor: "中等颜色",
        highColor: "高负载颜色",
        mediumFrom: "中等起点",
        highFrom: "高负载起点"
    )

    static let zhTW = MenuBarAppearanceStrings(
        label: "使用率顯示",
        values: "數值",
        bars: "長條",
        caption: "CPU、GPU、記憶體和磁碟使用率以長條顯示。其他讀數維持數字顯示。",
        fontWeight: "字體粗細",
        fontWeightAutomatic: "預設",
        fontWeightRegular: "標準",
        fontWeightMedium: "中等",
        fontWeightSemibold: "半粗體",
        fontWeightBold: "粗體",
        customize: "長條顏色和門檻",
        normalColor: "正常顏色",
        mediumColor: "中等顏色",
        highColor: "高負載顏色",
        mediumFrom: "中等起點",
        highFrom: "高負載起點"
    )

    static let zhHK = MenuBarAppearanceStrings(
        label: "使用率顯示",
        values: "數值",
        bars: "長條",
        caption: "CPU、GPU、記憶體及磁碟使用率以長條顯示。其他讀數維持數字顯示。",
        fontWeight: "字體粗幼",
        fontWeightAutomatic: "預設",
        fontWeightRegular: "標準",
        fontWeightMedium: "中等",
        fontWeightSemibold: "半粗體",
        fontWeightBold: "粗體",
        customize: "長條顏色及門檻",
        normalColor: "正常顏色",
        mediumColor: "中等顏色",
        highColor: "高負載顏色",
        mediumFrom: "中等起點",
        highFrom: "高負載起點"
    )
    static let uk = MenuBarAppearanceStrings(
        label: "Відображення використання",
        values: "Значення",
        bars: "Смуги",
        caption: "Смуги застосовуються до використання CPU, GPU, пам’яті та диска. Інші показники залишаються числовими.",
        fontWeight: "Насиченість шрифту",
        fontWeightAutomatic: "За замовчуванням",
        fontWeightRegular: "Звичайний",
        fontWeightMedium: "Середній",
        fontWeightSemibold: "Напівжирний",
        fontWeightBold: "Жирний",
        customize: "Кольори та ліміти смуг",
        normalColor: "Звичайний колір",
        mediumColor: "Середній колір",
        highColor: "Високий колір",
        mediumFrom: "Середній від",
        highFrom: "Високий від"
    )
}
