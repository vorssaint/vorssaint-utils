// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct WindowStageManagerStrings {
    let title: String
    let caption: String
    let offsetTitle: String
    let offsetCaption: String

    static func localized(_ language: AppLanguage) -> WindowStageManagerStrings {
        switch language {
        case .enUS: return .init(title: "Reserve space for Stage Manager", caption: "Keep recent apps visible when maximizing or arranging windows, while Stage Manager and Show recent apps are on.",
                                 offsetTitle: "Adjust reserved width",
                                 offsetCaption: "Negative values let windows overlap the recent apps. Positive values leave more room beside them.")
        case .nl: return .init(title: "Reserveer ruimte voor Stage Manager", caption: "Houd recente apps zichtbaar bij maximaliseren of ordenen van vensters zolang Stage Manager en ‘Toon recente apps’ aanstaan.",
                                 offsetTitle: "Pas gereserveerde breedte aan",
                                 offsetCaption: "Met negatieve waarden overlappen vensters de recente apps. Positieve waarden laten er meer ruimte naast.")
        case .ptBR: return .init(title: "Reservar espaço para o Organizador Visual", caption: "Mantenha os apps recentes visíveis ao maximizar ou organizar janelas, quando o Organizador Visual e Mostrar apps recentes estiverem ativados.",
                                 offsetTitle: "Ajustar largura reservada",
                                 offsetCaption: "Valores negativos deixam as janelas cobrirem parte dos apps recentes. Valores positivos deixam mais espaço ao lado deles.")
        case .tr: return .init(title: "Sahne Yöneticisi için yer ayır", caption: "Sahne Yöneticisi ve Son uygulamaları göster açıkken pencereleri büyütürken veya düzenlerken son uygulamaları görünür tutar.",
                                 offsetTitle: "Ayrılan genişliği ayarla",
                                 offsetCaption: "Negatif değerler pencerelerin son uygulamaların üzerine taşmasına izin verir. Pozitif değerler yanlarında daha fazla boşluk bırakır.")
        case .ru: return .init(title: "Оставлять место для Постановщика", caption: "Сохраняет недавние приложения видимыми при разворачивании и размещении окон, если Постановщик и показ недавних приложений включены.",
                                 offsetTitle: "Настроить ширину отступа",
                                 offsetCaption: "Отрицательные значения позволяют окнам перекрывать недавние приложения. Положительные оставляют рядом с ними больше места.")
        case .es: return .init(title: "Reservar espacio para el Organizador Visual", caption: "Mantiene las apps recientes visibles al maximizar u organizar ventanas, cuando el Organizador Visual y Mostrar apps recientes están activados.",
                                 offsetTitle: "Ajustar el ancho reservado",
                                 offsetCaption: "Los valores negativos permiten que las ventanas cubran parte de las apps recientes. Los valores positivos dejan más espacio junto a ellas.")
        case .ca: return .init(title: "Reserva espai per a l’organitzador visual", caption: "Manté visibles les apps recents en maximitzar o organitzar finestres, mentre l’organitzador visual i “Mostra les apps recents” estan activats.",
                                 offsetTitle: "Ajusta l’amplada reservada",
                                 offsetCaption: "Els valors negatius permeten que les finestres cobreixin part de les apps recents. Els valors positius deixen més espai al seu costat.")
        case .sk: return .init(title: "Vyhradiť miesto pre Stage Manager", caption: "Pri maximalizovaní alebo usporiadaní okien ponechá nedávne apky viditeľné, keď je zapnutý Stage Manager a zobrazovanie nedávnych apiek.",
                                 offsetTitle: "Upraviť vyhradenú šírku",
                                 offsetCaption: "Záporné hodnoty umožnia oknám prekryť nedávne apky. Kladné hodnoty nechajú vedľa nich viac miesta.")
        case .cs: return .init(title: "Vyhradit místo pro Stage Manager", caption: "Při maximalizaci nebo uspořádání oken ponechá nedávné aplikace viditelné, když je zapnutý Stage Manager a zobrazování nedávných aplikací.",
                                 offsetTitle: "Upravit vyhrazenou šířku",
                                 offsetCaption: "Záporné hodnoty umožní oknům překrýt nedávné aplikace. Kladné hodnoty nechají vedle nich více místa.")
        case .de: return .init(title: "Platz für Stage Manager reservieren", caption: "Hält zuletzt verwendete Apps beim Maximieren oder Anordnen von Fenstern sichtbar, wenn Stage Manager und die Anzeige letzter Apps aktiviert sind.",
                                 offsetTitle: "Reservierte Breite anpassen",
                                 offsetCaption: "Negative Werte lassen Fenster die zuletzt verwendeten Apps überlappen. Positive Werte lassen daneben mehr Platz.")
        case .fr: return .init(title: "Réserver de l’espace pour Stage Manager", caption: "Garde les apps récentes visibles lors de l’agrandissement ou de l’organisation des fenêtres, si Stage Manager et l’affichage des apps récentes sont activés.",
                                 offsetTitle: "Ajuster la largeur réservée",
                                 offsetCaption: "Les valeurs négatives laissent les fenêtres recouvrir les apps récentes. Les valeurs positives laissent plus d’espace à côté.")
        case .it: return .init(title: "Riserva spazio per Stage Manager", caption: "Mantiene visibili le app recenti quando ingrandisci o disponi le finestre, se Stage Manager e Mostra app recenti sono attivi.",
                                 offsetTitle: "Regola larghezza riservata",
                                 offsetCaption: "I valori negativi lasciano che le finestre si sovrappongano alle app recenti. I valori positivi lasciano più spazio accanto.")
        case .ja: return .init(title: "ステージマネージャの領域を確保", caption: "ステージマネージャと最近使ったアプリケーションの表示が有効な場合、ウインドウを最大化・配置しても最近使ったアプリを表示したままにします。",
                                 offsetTitle: "確保する幅を調整",
                                 offsetCaption: "負の値ではウインドウが最近使ったアプリに重なります。正の値ではその横の余白が広がります。")
        case .ko: return .init(title: "스테이지 매니저 공간 확보", caption: "스테이지 매니저와 최근 사용한 앱 표시가 켜져 있으면 윈도우를 최대화하거나 배치할 때 최근 앱을 계속 표시합니다.",
                                 offsetTitle: "확보할 너비 조정",
                                 offsetCaption: "음수 값은 윈도우가 최근 앱과 겹치도록 하고, 양수 값은 옆에 더 많은 공간을 남깁니다.")
        case .zhHans: return .init(title: "为台前调度预留空间", caption: "开启台前调度和显示最近使用的 App 时，最大化或排列窗口仍保留最近使用的 App 列表。",
                                 offsetTitle: "调整预留宽度",
                                 offsetCaption: "负值让窗口盖住部分最近使用的 App，正值在其旁边留出更多空间。")
        case .zhTW: return .init(title: "為幕前調度保留空間", caption: "開啟幕前調度和顯示最近使用的 App 時，最大化或排列視窗仍保留最近使用的 App 列表。",
                                 offsetTitle: "調整保留寬度",
                                 offsetCaption: "負值讓視窗蓋住部分最近使用的 App，正值在其旁邊留出更多空間。")
        case .zhHK: return .init(title: "為幕前調度預留空間", caption: "開啟幕前調度和顯示最近使用的 App 時，最大化或排列視窗仍保留最近使用的 App 列表。",
                                 offsetTitle: "調整預留闊度",
                                 offsetCaption: "負值讓視窗蓋住部分最近使用的 App，正值在其旁邊留出更多空間。")
        case .uk: return .init(title: "Залишати місце для Постановника", caption: "Зберігає недавні програми видимими під час розгортання й упорядкування вікон, якщо Постановник і показ недавніх програм увімкнені.",
                                 offsetTitle: "Налаштувати ширину відступу",
                                 offsetCaption: "Від’ємні значення дозволяють вікнам перекривати недавні програми. Додатні залишають поруч із ними більше місця.")
        }
    }
}
