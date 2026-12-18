// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct IconColorStrings {
    let label: String
    let followAccent: String
    let monochrome: String
    let caption: String

    func title(_ style: IconColorStyle) -> String {
        switch style {
        case .followAccent: return followAccent
        case .monochrome: return monochrome
        }
    }
}

extension FeatureStrings {
    static func iconColors(_ language: AppLanguage) -> IconColorStrings {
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

extension IconColorStrings {
    static let enUS = IconColorStrings(
        label: "Icon colors",
        followAccent: "Accent color",
        monochrome: "Monochrome",
        caption: "With the macOS accent color set to Multicolor, each tool gets its own color."
    )

    static let nl = IconColorStrings(
        label: "Pictogramkleuren",
        followAccent: "Accentkleur",
        monochrome: "Monochroom",
        caption: "Als de accentkleur van macOS op Veelkleurig staat, krijgt elk onderdeel een eigen kleur."
    )

    static let ptBR = IconColorStrings(
        label: "Cores dos ícones",
        followAccent: "Cor de destaque",
        monochrome: "Monocromático",
        caption: "Com a cor de destaque do macOS em Multicolorido, cada ferramenta ganha sua própria cor."
    )

    static let tr = IconColorStrings(
        label: "Simge renkleri",
        followAccent: "Vurgu rengi",
        monochrome: "Tek renk",
        caption: "macOS vurgu rengi Çok Renkli olduğunda her aracın kendi rengi olur."
    )

    static let ru = IconColorStrings(
        label: "Цвета значков",
        followAccent: "Цвет акцента",
        monochrome: "Монохромные",
        caption: "Если в macOS выбран разноцветный акцент, у каждого инструмента свой цвет."
    )

    static let es = IconColorStrings(
        label: "Colores de los iconos",
        followAccent: "Color de énfasis",
        monochrome: "Monocromo",
        caption: "Con el color de énfasis de macOS en Multicolor, cada herramienta tiene su propio color."
    )

    static let ca = IconColorStrings(
        label: "Colors de les icones",
        followAccent: "Color d’èmfasi",
        monochrome: "Monocrom",
        caption: "Amb el color d’èmfasi de macOS en Multicolor, cada eina té el seu propi color."
    )

    static let sk = IconColorStrings(
        label: "Farby ikon",
        followAccent: "Farba zvýraznenia",
        monochrome: "Jednofarebné",
        caption: "Keď je farba zvýraznenia v macOS viacfarebná, každý nástroj má vlastnú farbu."
    )

    static let cs = IconColorStrings(
        label: "Barvy ikon",
        followAccent: "Barva zvýraznění",
        monochrome: "Jednobarevné",
        caption: "Když je barva zvýraznění v macOS vícebarevná, má každý nástroj vlastní barvu."
    )

    static let de = IconColorStrings(
        label: "Symbolfarben",
        followAccent: "Akzentfarbe",
        monochrome: "Einfarbig",
        caption: "Steht die macOS-Akzentfarbe auf Mehrfarbig, erhält jedes Werkzeug eine eigene Farbe."
    )

    static let fr = IconColorStrings(
        label: "Couleurs des icônes",
        followAccent: "Couleur d’accentuation",
        monochrome: "Monochrome",
        caption: "Avec la couleur d’accentuation de macOS sur Multicolore, chaque outil a sa propre couleur."
    )

    static let it = IconColorStrings(
        label: "Colori delle icone",
        followAccent: "Colore di contrasto",
        monochrome: "Monocromatico",
        caption: "Con il colore di contrasto di macOS su Multicolore, ogni strumento ha il proprio colore."
    )

    static let ja = IconColorStrings(
        label: "アイコンの色",
        followAccent: "アクセントカラー",
        monochrome: "モノクロ",
        caption: "macOSのアクセントカラーが「マルチカラー」のときは、ツールごとに色が付きます。"
    )

    static let ko = IconColorStrings(
        label: "아이콘 색상",
        followAccent: "강조 색상",
        monochrome: "단색",
        caption: "macOS 강조 색상이 ‘여러 색상’이면 도구마다 고유한 색이 적용됩니다."
    )

    static let zhHans = IconColorStrings(
        label: "图标颜色",
        followAccent: "强调色",
        monochrome: "单色",
        caption: "当 macOS 强调色为“多色”时，每个工具使用各自的颜色。"
    )

    static let zhTW = IconColorStrings(
        label: "圖像顏色",
        followAccent: "強調色",
        monochrome: "單色",
        caption: "當 macOS 強調色設為「多色」時，每個工具會使用各自的顏色。"
    )

    static let zhHK = IconColorStrings(
        label: "圖像顏色",
        followAccent: "強調色",
        monochrome: "單色",
        caption: "當 macOS 強調色設為「多種顏色」時，每個工具會使用各自的顏色。"
    )

    static let uk = IconColorStrings(
        label: "Кольори значків",
        followAccent: "Колір акценту",
        monochrome: "Монохромні",
        caption: "Якщо в macOS вибрано різнокольоровий акцент, кожен інструмент має власний колір."
    )
}
