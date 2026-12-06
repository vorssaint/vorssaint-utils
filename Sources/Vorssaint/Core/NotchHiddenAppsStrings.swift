// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchHiddenAppsStrings {
    let listTitle: String
    let addButton: String
    let removeButton: String
    let ruleLabel: String
    let inFullScreen: String
    let always: String
    let caption: String
}

extension FeatureStrings {
    static func notchHiddenApps(_ language: AppLanguage) -> NotchHiddenAppsStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension NotchHiddenAppsStrings {
    static let enUS = NotchHiddenAppsStrings(listTitle: "Hide in these apps", addButton: "Add an app…", removeButton: "Remove", ruleLabel: "When to hide", inFullScreen: "In full screen", always: "Always", caption: "While one of these apps is in front in full screen, Dynamic Island stays out of the way, with no cutout or hover area. Choose Always to hide it whenever the app is in front.")
    static let ptBR = NotchHiddenAppsStrings(listTitle: "Ocultar nestes apps", addButton: "Adicionar app…", removeButton: "Remover", ruleLabel: "Quando ocultar", inFullScreen: "Em tela cheia", always: "Sempre", caption: "Enquanto um destes apps estiver à frente em tela cheia, a Dynamic Island sai do caminho, sem recorte nem área de aproximação. Escolha Sempre para ocultá-la sempre que o app estiver à frente.")
    static let tr = NotchHiddenAppsStrings(listTitle: "Bu uygulamalarda gizle", addButton: "Uygulama ekle…", removeButton: "Kaldır", ruleLabel: "Ne zaman gizlensin", inFullScreen: "Tam ekranda", always: "Her zaman", caption: "Bu uygulamalardan biri tam ekranda öndeyken Dynamic Island, kesik veya üzerine gelme alanı bırakmadan yoldan çekilir. Uygulama her öndeyken gizlemek için Her zaman’ı seçin.")
    static let ru = NotchHiddenAppsStrings(listTitle: "Скрывать в этих приложениях", addButton: "Добавить приложение…", removeButton: "Удалить", ruleLabel: "Когда скрывать", inFullScreen: "В полноэкранном режиме", always: "Всегда", caption: "Пока одно из этих приложений на переднем плане в полноэкранном режиме, Dynamic Island не мешает: без выреза и без области наведения. Выберите «Всегда», чтобы скрывать её всякий раз, когда приложение на переднем плане.")
    static let es = NotchHiddenAppsStrings(listTitle: "Ocultar en estas apps", addButton: "Añadir app…", removeButton: "Quitar", ruleLabel: "Cuándo ocultar", inFullScreen: "En pantalla completa", always: "Siempre", caption: "Mientras una de estas apps esté al frente en pantalla completa, la Dynamic Island se aparta, sin recorte ni zona para acercarse. Elige Siempre para ocultarla siempre que la app esté al frente.")
    static let sk = NotchHiddenAppsStrings(listTitle: "Skryť v týchto aplikáciách", addButton: "Pridať aplikáciu…", removeButton: "Odstrániť", ruleLabel: "Kedy skryť", inFullScreen: "V režime celej obrazovky", always: "Vždy", caption: "Kým je jedna z týchto aplikácií v popredí v režime celej obrazovky, Dynamic Island neprekáža, bez výrezu a bez oblasti na prejdenie myšou. Vyberte Vždy, ak ho chcete skryť vždy, keď je aplikácia v popredí.")
    static let de = NotchHiddenAppsStrings(listTitle: "In diesen Apps ausblenden", addButton: "App hinzufügen…", removeButton: "Entfernen", ruleLabel: "Wann ausblenden", inFullScreen: "Im Vollbild", always: "Immer", caption: "Solange eine dieser Apps im Vollbild vorne ist, hält sich Dynamic Island heraus, ohne Aussparung und ohne Bereich zum Annähern. Wähle Immer, um sie auszublenden, wann immer die App vorne ist.")
    static let fr = NotchHiddenAppsStrings(listTitle: "Masquer dans ces apps", addButton: "Ajouter une app…", removeButton: "Retirer", ruleLabel: "Quand masquer", inFullScreen: "En plein écran", always: "Toujours", caption: "Tant que l’une de ces apps est au premier plan en plein écran, Dynamic Island s’efface, sans découpe ni zone de survol. Choisissez Toujours pour la masquer dès que l’app est au premier plan.")
    static let it = NotchHiddenAppsStrings(listTitle: "Nascondi in queste app", addButton: "Aggiungi app…", removeButton: "Rimuovi", ruleLabel: "Quando nascondere", inFullScreen: "A schermo intero", always: "Sempre", caption: "Finché una di queste app è in primo piano a schermo intero, la Dynamic Island si toglie di mezzo, senza ritaglio né area di passaggio. Scegli Sempre per nasconderla ogni volta che l’app è in primo piano.")
    static let ja = NotchHiddenAppsStrings(listTitle: "これらのAppで非表示", addButton: "Appを追加…", removeButton: "削除", ruleLabel: "非表示にするとき", inFullScreen: "フルスクリーン時", always: "常に", caption: "これらのAppのいずれかがフルスクリーンで前面にある間、Dynamic Islandは切り欠きやポイント領域を残さずに退きます。「常に」を選ぶと、Appが前面にあるときはいつでも非表示になります。")
    static let ko = NotchHiddenAppsStrings(listTitle: "이 앱에서 숨기기", addButton: "앱 추가…", removeButton: "제거", ruleLabel: "숨길 때", inFullScreen: "전체 화면에서", always: "항상", caption: "이 앱 중 하나가 전체 화면으로 앞에 있는 동안 Dynamic Island는 노치 영역이나 포인터 영역 없이 비켜 있습니다. 앱이 앞에 있을 때마다 숨기려면 항상을 선택하세요.")
    static let uk = NotchHiddenAppsStrings(listTitle: "Приховувати в цих програмах", addButton: "Додати програму…", removeButton: "Видалити", ruleLabel: "Коли приховувати", inFullScreen: "У повноекранному режимі", always: "Завжди", caption: "Поки одна з цих програм на передньому плані в повноекранному режимі, Dynamic Island не заважає: без вирізу й без області наведення. Виберіть «Завжди», щоб приховувати її щоразу, коли програма на передньому плані.")
    static let zhHans = NotchHiddenAppsStrings(listTitle: "在这些 App 中隐藏", addButton: "添加 App…", removeButton: "移除", ruleLabel: "何时隐藏", inFullScreen: "全屏时", always: "始终", caption: "当这些 App 之一以全屏位于前台时，Dynamic Island会完全让开，不留刘海区域或悬停区域。选择“始终”可在该 App 位于前台时一律隐藏。")
    static let zhTW = NotchHiddenAppsStrings(listTitle: "在這些 App 中隱藏", addButton: "加入 App…", removeButton: "移除", ruleLabel: "何時隱藏", inFullScreen: "全螢幕時", always: "永遠", caption: "當這些 App 之一以全螢幕位於前景時，Dynamic Island會完全讓開，不留瀏海區域或停留區域。選擇「永遠」可在該 App 位於前景時一律隱藏。")
    static let zhHK = NotchHiddenAppsStrings(listTitle: "在這些 App 中隱藏", addButton: "加入 App…", removeButton: "移除", ruleLabel: "何時隱藏", inFullScreen: "全螢幕時", always: "永遠", caption: "當這些 App 之一以全螢幕位於前景時，Dynamic Island會完全讓開，不留瀏海區域或停留區域。選擇「永遠」可在該 App 位於前景時一律隱藏。")
}
