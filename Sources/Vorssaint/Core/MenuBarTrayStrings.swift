// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension FeatureStrings {
    static func menuBarTray(_ language: AppLanguage) -> MenuBarTrayStrings {
        MenuBarTrayStrings(language)
    }
}

struct MenuBarTrayStrings {
    let chooseSide: String
    let title, summary, drag, collapse, expand: String

    init(_ language: AppLanguage) {
        switch language {
        case .nl:
            chooseSide = "Links verbergen · Rechts tonen"
            (title, summary, drag, collapse, expand) = (
                "Menubalklade", "Klap een deel van de menubalk in.",
                "Houd ⌘ ingedrukt en sleep symbolen in de menubalk naar links van de lade. Rechts blijven ze zichtbaar.",
                "Inklappen", "Uitklappen")
        case .ptBR:
            chooseSide = "Esquerda para ocultar · Direita para mostrar"
            (title, summary, drag, collapse, expand) = (
                "Bandeja da barra de menus", "Recolha uma parte da barra de menus.",
                "Segure ⌘ e arraste os ícones na barra de menus para a esquerda da bandeja. Os da direita ficam visíveis.",
                "Recolher", "Expandir")
        case .tr:
            chooseSide = "Sol gizler · Sağ gösterir"
            (title, summary, drag, collapse, expand) = (
                "Menü çubuğu tepsisi", "Menü çubuğunun bir bölümünü daraltın.",
                "⌘ tuşunu basılı tutarak menü çubuğundaki simgeleri tepsinin soluna sürükleyin. Sağdakiler görünür kalır.",
                "Daralt", "Genişlet")
        case .ru:
            chooseSide = "Слева скрыть · Справа оставить"
            (title, summary, drag, collapse, expand) = (
                "Лоток строки меню", "Сворачивайте часть строки меню.",
                "Удерживая ⌘, перетащите значки в строке меню влево от лотка. Значки справа останутся видны.",
                "Свернуть", "Развернуть")
        case .es:
            chooseSide = "Izquierda para ocultar · Derecha para mostrar"
            (title, summary, drag, collapse, expand) = (
                "Bandeja de la barra de menús", "Contrae una sección de la barra de menús.",
                "Mantén pulsada ⌘ y arrastra los iconos de la barra de menús a la izquierda de la bandeja. Los de la derecha seguirán visibles.",
                "Contraer", "Expandir")
        case .sk:
            chooseSide = "Vľavo skryť · Vpravo zobraziť"
            (title, summary, drag, collapse, expand) = (
                "Panel ikon v lište", "Zbaľte časť lišty.",
                "Podržte ⌘ a potiahnite ikony v lište naľavo od panela. Ikony napravo zostanú viditeľné.",
                "Zbaliť", "Rozbaliť")
        case .cs:
            chooseSide = "Vlevo skrýt · Vpravo zobrazit"
            (title, summary, drag, collapse, expand) = (
                "Panel ikon v řádku nabídek", "Sbalte část řádku nabídek.",
                "Podržte ⌘ a přetáhněte ikony v řádku nabídek nalevo od panelu. Ikony napravo zůstanou viditelné.",
                "Sbalit", "Rozbalit")
        case .de:
            chooseSide = "Links ausblenden · Rechts anzeigen"
            (title, summary, drag, collapse, expand) = (
                "Menüleistenablage", "Einen Teil der Menüleiste einklappen.",
                "Halte ⌘ gedrückt und ziehe Symbole in der Menüleiste links neben die Ablage. Rechts bleiben sie sichtbar.",
                "Einklappen", "Ausklappen")
        case .fr:
            chooseSide = "Masquer à gauche · Afficher à droite"
            (title, summary, drag, collapse, expand) = (
                "Tiroir de la barre des menus", "Repliez une partie de la barre des menus.",
                "Maintenez ⌘ et faites glisser les icônes de la barre des menus à gauche du tiroir. Celles de droite restent visibles.",
                "Replier", "Déplier")
        case .it:
            chooseSide = "A sinistra nascondi · A destra mostra"
            (title, summary, drag, collapse, expand) = (
                "Vassoio della barra dei menu", "Comprimi una parte della barra dei menu.",
                "Tieni premuto ⌘ e trascina le icone nella barra dei menu a sinistra del vassoio. Quelle a destra restano visibili.",
                "Comprimi", "Espandi")
        case .ja:
            chooseSide = "左に移動して隠す · 右に移動して表示"
            (title, summary, drag, collapse, expand) = (
                "メニューバートレイ", "メニューバーの一部を折りたたみます。",
                "⌘ を押しながら、メニューバーのアイコンをトレイの左側にドラッグします。右側のアイコンは常に表示されます。",
                "折りたたむ", "展開")
        case .ko:
            chooseSide = "왼쪽 숨기기 · 오른쪽 표시"
            (title, summary, drag, collapse, expand) = (
                "메뉴 막대 트레이", "메뉴 막대의 일부를 접습니다.",
                "⌘ 키를 누른 채 메뉴 막대에서 아이콘을 트레이 왼쪽으로 드래그하세요. 오른쪽 아이콘은 계속 표시됩니다.",
                "접기", "펼치기")
        case .uk:
            chooseSide = "Ліворуч сховати · Праворуч показати"
            (title, summary, drag, collapse, expand) = (
                "Лоток смуги меню", "Згортайте частину смуги меню.",
                "Утримуючи ⌘, перетягніть іконки в смузі меню ліворуч від лотка. Іконки праворуч залишаться видимими.",
                "Згорнути", "Розгорнути")
        case .zhHans:
            chooseSide = "左侧隐藏 · 右侧保留"
            (title, summary, drag, collapse, expand) = (
                "菜单栏托盘", "折叠菜单栏中的一组图标。",
                "按住 ⌘，在菜单栏中将图标拖到托盘左侧。右侧图标始终可见。",
                "收起", "展开")
        case .zhTW, .zhHK:
            chooseSide = "左側隱藏 · 右側保留"
            (title, summary, drag, collapse, expand) = (
                "選單列托盤", "收合選單列中的一組圖示。",
                "按住 ⌘，在選單列中將圖示拖到托盤左側。右側圖示會保持顯示。",
                "收合", "展開")
        case .ca:
            chooseSide = "Esquerra per amagar · Dreta per mostrar"
            (title, summary, drag, collapse, expand) = (
                "Safata de la barra de menús", "Replega una part de la barra de menús.",
                "Mantén premuda la tecla ⌘ i arrossega les icones de la barra de menús a l’esquerra de la safata. Les de la dreta continuen visibles.",
                "Replega", "Desplega")
        case .enUS:
            chooseSide = "Hide  ←  │  →  Keep visible"
            (title, summary, drag, collapse, expand) = (
                "Menu Bar Tray", "Hover to show hidden icons. They hide again 2 seconds after you leave the bar.",
                "Open the tray. ⌘-drag an icon to the left of the vertical line │ to hide it, or to the right to keep it visible.",
                "Hide icons", "Show icons")
        }
    }
}
