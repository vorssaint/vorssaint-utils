// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchDisplayArrangementStrings {
    let title: String
    let hubDescription: String
    let quietListAdd: String
    let quietListRemove: String
    let tileAccessibilityFormat: String

    func tileAccessibilityLabel(_ name: String) -> String { String(format: tileAccessibilityFormat, name) }
}

extension FeatureStrings {
    static func notchDisplayArrangement(_ language: AppLanguage) -> NotchDisplayArrangementStrings {
        switch language {
        case .enUS: return NotchDisplayArrangementStrings(
            title: "Display Arrangement",
            hubDescription: "Opens a map to arrange a newly connected display, then closes itself automatically.",
            quietListAdd: "Don’t open the island for this display",
            quietListRemove: "Open the island when this display connects",
            tileAccessibilityFormat: "%@, drag to reposition")
        case .nl: return NotchDisplayArrangementStrings(
            title: "Schermindeling",
            hubDescription: "Opent een kaart om een nieuw aangesloten scherm te rangschikken en sluit daarna vanzelf.",
            quietListAdd: "Open het eiland niet voor dit scherm",
            quietListRemove: "Open het eiland als dit scherm wordt aangesloten",
            tileAccessibilityFormat: "%@, sleep om te verplaatsen")
        case .ptBR: return NotchDisplayArrangementStrings(
            title: "Organização dos monitores",
            hubDescription: "Abre um mapa para organizar um monitor recém-conectado e se fecha sozinho em seguida.",
            quietListAdd: "Não abrir a ilha para este monitor",
            quietListRemove: "Abrir a ilha quando este monitor for conectado",
            tileAccessibilityFormat: "%@, arraste para reposicionar")
        case .es: return NotchDisplayArrangementStrings(
            title: "Organización de pantallas",
            hubDescription: "Abre un mapa para organizar una pantalla recién conectada y se cierra solo después.",
            quietListAdd: "No abrir la isla para esta pantalla",
            quietListRemove: "Abrir la isla cuando se conecte esta pantalla",
            tileAccessibilityFormat: "%@, arrastra para reposicionar")
        case .ca: return NotchDisplayArrangementStrings(
            title: "Organització de pantalles",
            hubDescription: "Obre un mapa per organitzar una pantalla acabada de connectar i es tanca tot sol després.",
            quietListAdd: "No obris la Dynamic Island per a aquesta pantalla",
            quietListRemove: "Obre la Dynamic Island quan es connecti aquesta pantalla",
            tileAccessibilityFormat: "%@, arrossega per reposicionar")
        case .sk: return NotchDisplayArrangementStrings(
            title: "Usporiadanie displejov",
            hubDescription: "Otvorí mapu na usporiadanie novo pripojeného displeja a potom sa sám zatvorí.",
            quietListAdd: "Neotvárať ostrov pre tento displej",
            quietListRemove: "Otvoriť ostrov pri pripojení tohto displeja",
            tileAccessibilityFormat: "%@, presuňte myšou na zmenu polohy")
        case .cs: return NotchDisplayArrangementStrings(
            title: "Uspořádání displejů",
            hubDescription: "Otevře mapu k uspořádání nově připojeného displeje a poté se sám zavře.",
            quietListAdd: "Neotevírat ostrov pro tento displej",
            quietListRemove: "Otevřít ostrov při připojení tohoto displeje",
            tileAccessibilityFormat: "%@, přetažením změníte polohu")
        case .de: return NotchDisplayArrangementStrings(
            title: "Bildschirmanordnung",
            hubDescription: "Öffnet eine Karte, um einen neu verbundenen Bildschirm anzuordnen, und schließt sich danach von selbst.",
            quietListAdd: "Insel für diesen Bildschirm nicht öffnen",
            quietListRemove: "Insel öffnen, wenn dieser Bildschirm verbunden wird",
            tileAccessibilityFormat: "%@, zum Verschieben ziehen")
        case .fr: return NotchDisplayArrangementStrings(
            title: "Disposition des écrans",
            hubDescription: "Ouvre une carte pour disposer un écran nouvellement connecté, puis se referme tout seul.",
            quietListAdd: "Ne pas ouvrir l’île pour cet écran",
            quietListRemove: "Ouvrir l’île quand cet écran se connecte",
            tileAccessibilityFormat: "%@, faites glisser pour repositionner")
        case .it: return NotchDisplayArrangementStrings(
            title: "Disposizione degli schermi",
            hubDescription: "Apre una mappa per disporre uno schermo appena collegato, poi si chiude da solo.",
            quietListAdd: "Non aprire l’isola per questo schermo",
            quietListRemove: "Apri l’isola quando questo schermo si collega",
            tileAccessibilityFormat: "%@, trascina per riposizionare")
        case .ru: return NotchDisplayArrangementStrings(
            title: "Расположение дисплеев",
            hubDescription: "Открывает карту для расположения недавно подключённого дисплея, а затем закрывается сама.",
            quietListAdd: "Не открывать остров для этого дисплея",
            quietListRemove: "Открывать остров при подключении этого дисплея",
            tileAccessibilityFormat: "%@, перетащите, чтобы изменить положение")
        case .tr: return NotchDisplayArrangementStrings(
            title: "Ekran düzeni",
            hubDescription: "Yeni bağlanan bir ekranı düzenlemek için bir harita açar, ardından kendiliğinden kapanır.",
            quietListAdd: "Bu ekran için adayı açma",
            quietListRemove: "Bu ekran bağlandığında adayı aç",
            tileAccessibilityFormat: "%@, yeniden konumlandırmak için sürükleyin")
        case .ja: return NotchDisplayArrangementStrings(
            title: "ディスプレイの配置",
            hubDescription: "新しく接続されたディスプレイを配置するためのマップを開き、その後自動的に閉じます。",
            quietListAdd: "このディスプレイではアイランドを開かない",
            quietListRemove: "このディスプレイの接続時にアイランドを開く",
            tileAccessibilityFormat: "%@、ドラッグして位置を変更")
        case .ko: return NotchDisplayArrangementStrings(
            title: "디스플레이 배치",
            hubDescription: "새로 연결된 디스플레이를 배치할 수 있는 지도를 열고, 이후 자동으로 닫힙니다.",
            quietListAdd: "이 디스플레이에서는 아일랜드를 열지 않기",
            quietListRemove: "이 디스플레이가 연결되면 아일랜드 열기",
            tileAccessibilityFormat: "%@, 드래그하여 위치 변경")
        case .uk: return NotchDisplayArrangementStrings(
            title: "Розташування дисплеїв",
            hubDescription: "Відкриває карту для розташування щойно підключеного дисплея, а потім закривається сама.",
            quietListAdd: "Не відкривати острівець для цього дисплея",
            quietListRemove: "Відкривати острівець, коли підключається цей дисплей",
            tileAccessibilityFormat: "%@, перетягніть, щоб змінити положення")
        case .zhHans: return NotchDisplayArrangementStrings(
            title: "显示器排列",
            hubDescription: "打开一张地图来排列新连接的显示器，随后自动关闭。",
            quietListAdd: "此显示器不要打开岛",
            quietListRemove: "此显示器连接时打开岛",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhTW: return NotchDisplayArrangementStrings(
            title: "顯示器排列",
            hubDescription: "開啟一張地圖來排列新連接的螢幕，隨後自動關閉。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhHK: return NotchDisplayArrangementStrings(
            title: "顯示器排列",
            hubDescription: "開啟一張地圖來排列新連接的螢幕，隨後自動關閉。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        }
    }
}
