// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct WindowMaximizerTitleBarStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowMaximizerTitleBarStrings {
        switch language {
        case .enUS: return .init(
            title: "Double-click title bar to maximize",
            caption: "Double-click empty space on a window’s title bar to fill the screen or restore its previous size."
        )
        case .nl: return .init(
            title: "Dubbelklik op titelbalk om te maximaliseren",
            caption: "Dubbelklik op lege ruimte in de titelbalk van een venster om het scherm te vullen of de vorige grootte te herstellen."
        )
        case .ptBR: return .init(
            title: "Clique duplo na barra de título para maximizar",
            caption: "Dê um clique duplo em um espaço vazio da barra de título de uma janela para preencher a tela ou restaurar o tamanho anterior."
        )
        case .tr: return .init(
            title: "Büyütmek için başlık çubuğuna çift tıkla",
            caption: "Ekranı doldurmak veya önceki boyutuna dönmek için bir pencerenin başlık çubuğundaki boş alana çift tıklayın."
        )
        case .ru: return .init(
            title: "Двойной клик по заголовку для разворачивания",
            caption: "Дважды нажмите на свободное место в заголовке окна, чтобы развернуть его на экран или вернуть прежний размер."
        )
        case .es: return .init(
            title: "Doble clic en la barra de título para maximizar",
            caption: "Haz doble clic en un espacio vacío de la barra de título de una ventana para llenar la pantalla o restaurar su tamaño anterior."
        )
        case .ca: return .init(
            title: "Doble clic a la barra de títol per maximitzar",
            caption: "Fes doble clic en un espai buit de la barra de títol d’una finestra per omplir la pantalla o restaurar-ne la mida anterior."
        )
        case .sk: return .init(
            title: "Dvojitým kliknutím na záhlavie maximalizovať",
            caption: "Dvojitým kliknutím na prázdne miesto v záhlaví okna vyplníte obrazovku alebo obnovíte predchádzajúcu veľkosť."
        )
        case .cs: return .init(
            title: "Dvojitým kliknutím na záhlaví maximalizovat",
            caption: "Dvojitým kliknutím na prázdné místo v záhlaví okna vyplníte obrazovku nebo obnovíte předchozí velikost."
        )
        case .de: return .init(
            title: "Doppelklick auf die Titelleiste zum Maximieren",
            caption: "Doppelklicke auf eine freie Stelle der Titelleiste, um das Fenster auf Bildschirmgröße zu vergrößern oder die vorherige Größe wiederherzustellen."
        )
        case .fr: return .init(
            title: "Double-cliquer sur la barre de titre pour maximiser",
            caption: "Double-cliquez sur un espace libre de la barre de titre d’une fenêtre pour remplir l’écran ou restaurer sa taille précédente."
        )
        case .it: return .init(
            title: "Doppio clic sulla barra del titolo per massimizzare",
            caption: "Fai doppio clic su uno spazio vuoto della barra del titolo di una finestra per riempire lo schermo o ripristinare la dimensione precedente."
        )
        case .ja: return .init(
            title: "タイトルバーをダブルクリックして最大化",
            caption: "ウインドウのタイトルバーの空き領域をダブルクリックして画面いっぱいに広げるか、元のサイズに戻します。"
        )
        case .ko: return .init(
            title: "제목 막대를 이중 클릭하여 최대화",
            caption: "윈도우 제목 막대의 빈 공간을 이중 클릭하여 화면을 채우거나 이전 크기로 복원합니다."
        )
        case .uk: return .init(
            title: "Подвійний клік по заголовку для розгортання",
            caption: "Двічі натисніть на вільне місце в заголовку вікна, щоб заповнити екран або повернути попередній розмір."
        )
        case .zhHans: return .init(
            title: "双击标题栏以最大化",
            caption: "双击窗口标题栏的空白处可充满屏幕或恢复之前的大小。"
        )
        case .zhTW: return .init(
            title: "按兩下標題列以最大化",
            caption: "按兩下視窗標題列的空白處可填滿螢幕或還原原本的大小。"
        )
        case .zhHK: return .init(
            title: "按兩下標題列以最大化",
            caption: "按兩下視窗標題列的空白處可填滿螢幕或還原原本的大小。"
        )
        }
    }
}
