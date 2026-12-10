// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct WindowReservedEdgesStrings {
    let title: String
    let caption: String
    let top: String
    let left: String
    let bottom: String
    let right: String
    let builtInOnly: String

    static func localized(_ language: AppLanguage) -> WindowReservedEdgesStrings {
        switch language {
        case .enUS: return .init(title: "Reserved screen edges", caption: "Keep windows out of a strip along each edge, for example a damaged part of the display. Maximizing, snapping and the green button all stop at it.", top: "Top", left: "Left", bottom: "Bottom", right: "Right", builtInOnly: "Only on the built-in display")
        case .ptBR: return .init(title: "Bordas reservadas da tela", caption: "Mantém as janelas fora de uma faixa em cada borda, por exemplo uma parte danificada da tela. Maximizar, ajustar e o botão verde param nela.", top: "Superior", left: "Esquerda", bottom: "Inferior", right: "Direita", builtInOnly: "Apenas na tela integrada")
        case .tr: return .init(title: "Ayrılmış ekran kenarları", caption: "Pencereleri her kenar boyunca bir şeridin dışında tutar, örneğin ekranın hasarlı bir bölümü. Büyütme, yaslama ve yeşil düğme orada durur.", top: "Üst", left: "Sol", bottom: "Alt", right: "Sağ", builtInOnly: "Yalnızca yerleşik ekranda")
        case .ru: return .init(title: "Зарезервированные края экрана", caption: "Окна не заходят в полосу у каждого края, например на повреждённую часть дисплея. Разворачивание, прилипание и зелёная кнопка останавливаются перед ней.", top: "Сверху", left: "Слева", bottom: "Снизу", right: "Справа", builtInOnly: "Только на встроенном дисплее")
        case .es: return .init(title: "Bordes de pantalla reservados", caption: "Mantiene las ventanas fuera de una franja en cada borde, por ejemplo una parte dañada de la pantalla. Maximizar, ajustar y el botón verde se detienen ahí.", top: "Arriba", left: "Izquierda", bottom: "Abajo", right: "Derecha", builtInOnly: "Solo en la pantalla integrada")
        case .sk: return .init(title: "Vyhradené okraje obrazovky", caption: "Okná sa nedostanú do pásu pri každom okraji, napríklad na poškodenú časť displeja. Maximalizovanie, prichytávanie aj zelené tlačidlo sa pri ňom zastavia.", top: "Hore", left: "Vľavo", bottom: "Dole", right: "Vpravo", builtInOnly: "Len na vstavanom displeji")
        case .de: return .init(title: "Reservierte Bildschirmränder", caption: "Hält Fenster aus einem Streifen an jedem Rand heraus, etwa einem beschädigten Teil des Displays. Maximieren, Einrasten und der grüne Knopf enden davor.", top: "Oben", left: "Links", bottom: "Unten", right: "Rechts", builtInOnly: "Nur auf dem integrierten Display")
        case .fr: return .init(title: "Bords d’écran réservés", caption: "Garde les fenêtres hors d’une bande le long de chaque bord, par exemple une partie endommagée de l’écran. L’agrandissement, l’aimantation et le bouton vert s’y arrêtent.", top: "Haut", left: "Gauche", bottom: "Bas", right: "Droite", builtInOnly: "Uniquement sur l’écran intégré")
        case .it: return .init(title: "Bordi dello schermo riservati", caption: "Tiene le finestre fuori da una fascia lungo ogni bordo, ad esempio una parte danneggiata del display. Ingrandimento, aggancio e pulsante verde si fermano lì.", top: "In alto", left: "A sinistra", bottom: "In basso", right: "A destra", builtInOnly: "Solo sul display integrato")
        case .ja: return .init(title: "画面端の予約領域", caption: "画面の損傷した部分など、各辺に沿った帯にウインドウを配置しません。最大化、スナップ、緑のボタンはその手前で止まります。", top: "上", left: "左", bottom: "下", right: "右", builtInOnly: "内蔵ディスプレイのみ")
        case .ko: return .init(title: "예약된 화면 가장자리", caption: "디스플레이의 손상된 부분처럼 각 가장자리를 따라 있는 영역에 윈도우를 두지 않습니다. 최대화, 스냅, 초록색 버튼 모두 그 앞에서 멈춥니다.", top: "위", left: "왼쪽", bottom: "아래", right: "오른쪽", builtInOnly: "내장 디스플레이에서만")
        case .zhHans: return .init(title: "保留的屏幕边缘", caption: "让窗口避开各边缘的一条区域，例如显示屏的损坏部分。最大化、贴靠和绿色按钮都会在此停止。", top: "上", left: "左", bottom: "下", right: "右", builtInOnly: "仅限内建显示器")
        case .zhTW: return .init(title: "保留的螢幕邊緣", caption: "讓視窗避開各邊緣的一條區域，例如螢幕的損壞部分。最大化、貼齊和綠色按鈕都會在此停止。", top: "上", left: "左", bottom: "下", right: "右", builtInOnly: "僅限內建顯示器")
        case .zhHK: return .init(title: "保留的螢幕邊緣", caption: "讓視窗避開各邊緣的一條區域，例如螢幕的損壞部分。最大化、貼齊和綠色按鈕都會在此停止。", top: "上", left: "左", bottom: "下", right: "右", builtInOnly: "只限內置顯示器")
        case .uk: return .init(title: "Зарезервовані краї екрана", caption: "Вікна не заходять у смугу біля кожного краю, наприклад на пошкоджену частину дисплея. Розгортання, прилипання й зелена кнопка зупиняються перед нею.", top: "Згори", left: "Ліворуч", bottom: "Знизу", right: "Праворуч", builtInOnly: "Лише на вбудованому дисплеї")
        }
    }
}
