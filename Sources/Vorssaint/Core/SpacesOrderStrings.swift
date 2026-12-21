// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// The fixed Space order's shortcut: what it does, and what it reports when
/// pressed.
struct SpacesOrderStrings {
    let shortcutCaption: String
    let fixedHUD: String
    let rearrangingHUD: String

    static func localized(_ language: AppLanguage) -> SpacesOrderStrings {
        switch language {
        case .enUS: return .init(shortcutCaption: "Turns the fixed order on or off, for example before making a window full screen.",
                                 fixedHUD: "Spaces stay in a fixed order",
                                 rearrangingHUD: "Spaces rearrange by recent use")
        case .nl: return .init(shortcutCaption: "Zet de vaste volgorde aan of uit, bijvoorbeeld voordat je een venster schermvullend maakt.",
                               fixedHUD: "Spaces blijven in een vaste volgorde",
                               rearrangingHUD: "Spaces worden geordend op recent gebruik")
        case .ptBR: return .init(shortcutCaption: "Liga ou desliga a ordem fixa, por exemplo antes de colocar uma janela em tela cheia.",
                                 fixedHUD: "Os Espaços ficam em ordem fixa",
                                 rearrangingHUD: "Os Espaços se reorganizam pelo uso recente")
        case .tr: return .init(shortcutCaption: "Sabit sırayı açar veya kapatır; örneğin bir pencereyi tam ekran yapmadan önce.",
                               fixedHUD: "Space sırası sabit kalıyor",
                               rearrangingHUD: "Space’ler son kullanıma göre yeniden sıralanıyor")
        case .ru: return .init(shortcutCaption: "Включает или выключает фиксированный порядок, например перед тем как развернуть окно на весь экран.",
                               fixedHUD: "Spaces остаются в фиксированном порядке",
                               rearrangingHUD: "Spaces упорядочиваются по недавнему использованию")
        case .es: return .init(shortcutCaption: "Activa o desactiva el orden fijo, por ejemplo antes de poner una ventana a pantalla completa.",
                               fixedHUD: "Los Espacios se mantienen en un orden fijo",
                               rearrangingHUD: "Los Espacios se reordenan según el uso reciente")
        case .ca: return .init(shortcutCaption: "Activa o desactiva l’ordre fix, per exemple abans de posar una finestra a pantalla completa.",
                               fixedHUD: "Els Spaces es mantenen en un ordre fix",
                               rearrangingHUD: "Els Spaces es reordenen segons l’ús recent")
        case .sk: return .init(shortcutCaption: "Zapne alebo vypne pevné poradie, napríklad pred zobrazením okna na celú obrazovku.",
                               fixedHUD: "Plochy zostávajú v pevnom poradí",
                               rearrangingHUD: "Plochy sa usporadúvajú podľa nedávneho použitia")
        case .cs: return .init(shortcutCaption: "Zapne nebo vypne pevné pořadí, například před zobrazením okna na celou obrazovku.",
                               fixedHUD: "Plochy zůstávají v pevném pořadí",
                               rearrangingHUD: "Plochy se řadí podle nedávného použití")
        case .de: return .init(shortcutCaption: "Schaltet die feste Reihenfolge ein oder aus, etwa bevor du ein Fenster im Vollbild öffnest.",
                               fixedHUD: "Spaces bleiben in fester Reihenfolge",
                               rearrangingHUD: "Spaces werden nach letzter Verwendung angeordnet")
        case .fr: return .init(shortcutCaption: "Active ou désactive l’ordre fixe, par exemple avant de passer une fenêtre en plein écran.",
                               fixedHUD: "Les Espaces restent dans un ordre fixe",
                               rearrangingHUD: "Les Espaces se réorganisent selon l’utilisation récente")
        case .it: return .init(shortcutCaption: "Attiva o disattiva l’ordine fisso, ad esempio prima di portare una finestra a tutto schermo.",
                               fixedHUD: "Gli Spazi restano in un ordine fisso",
                               rearrangingHUD: "Gli Spazi si riordinano in base all’uso recente")
        case .ja: return .init(shortcutCaption: "固定順序のオン/オフを切り替えます。ウインドウをフルスクリーンにする前などに使えます。",
                               fixedHUD: "スペースの順序を固定しています",
                               rearrangingHUD: "スペースを最近の使用状況で並べ替えます")
        case .ko: return .init(shortcutCaption: "고정 순서를 켜거나 끕니다. 윈도우를 전체 화면으로 만들기 전에 사용할 수 있습니다.",
                               fixedHUD: "공간 순서를 고정합니다",
                               rearrangingHUD: "공간을 최근 사용 순으로 재배열합니다")
        case .uk: return .init(shortcutCaption: "Вмикає або вимикає фіксований порядок, наприклад перед тим як розгорнути вікно на весь екран.",
                               fixedHUD: "Spaces залишаються у фіксованому порядку",
                               rearrangingHUD: "Spaces впорядковуються за нещодавнім використанням")
        case .zhHans: return .init(shortcutCaption: "打开或关闭固定顺序，例如在将窗口设为全屏之前。",
                                   fixedHUD: "空间保持固定顺序",
                                   rearrangingHUD: "空间按最近使用情况重新排列")
        case .zhTW: return .init(shortcutCaption: "開啟或關閉固定順序，例如在將視窗設為全螢幕之前。",
                                 fixedHUD: "桌面空間保持固定順序",
                                 rearrangingHUD: "桌面空間依最近使用情況重新排列")
        case .zhHK: return .init(shortcutCaption: "開啟或關閉固定次序，例如在將視窗設為全螢幕之前。",
                                 fixedHUD: "桌面空間保持固定次序",
                                 rearrangingHUD: "桌面空間按最近使用情況重新排列")
        }
    }
}
