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
            title: "Displays",
            hubDescription: "Arrange external displays and control their brightness.",
            quietListAdd: "Don’t open the island for this display",
            quietListRemove: "Open the island when this display connects",
            tileAccessibilityFormat: "%@, drag to reposition")
        case .nl: return NotchDisplayArrangementStrings(
            title: "Schermen",
            hubDescription: "Rangschik externe schermen en beheer hun helderheid.",
            quietListAdd: "Open het eiland niet voor dit scherm",
            quietListRemove: "Open het eiland als dit scherm wordt aangesloten",
            tileAccessibilityFormat: "%@, sleep om te verplaatsen")
        case .ptBR: return NotchDisplayArrangementStrings(
            title: "Monitores",
            hubDescription: "Organize os monitores externos e controle o brilho deles.",
            quietListAdd: "Não abrir a ilha para este monitor",
            quietListRemove: "Abrir a ilha quando este monitor for conectado",
            tileAccessibilityFormat: "%@, arraste para reposicionar")
        case .es: return NotchDisplayArrangementStrings(
            title: "Pantallas",
            hubDescription: "Organiza las pantallas externas y controla su brillo.",
            quietListAdd: "No abrir la isla para esta pantalla",
            quietListRemove: "Abrir la isla cuando se conecte esta pantalla",
            tileAccessibilityFormat: "%@, arrastra para reposicionar")
        case .ca: return NotchDisplayArrangementStrings(
            title: "Pantalles",
            hubDescription: "Organitza les pantalles externes i controla la brillantor.",
            quietListAdd: "No obris la Dynamic Island per a aquesta pantalla",
            quietListRemove: "Obre la Dynamic Island quan es connecti aquesta pantalla",
            tileAccessibilityFormat: "%@, arrossega per reposicionar")
        case .sk: return NotchDisplayArrangementStrings(
            title: "Displeje",
            hubDescription: "Usporiadajte externé displeje a ovládajte ich jas.",
            quietListAdd: "Neotvárať ostrov pre tento displej",
            quietListRemove: "Otvoriť ostrov pri pripojení tohto displeja",
            tileAccessibilityFormat: "%@, presuňte myšou na zmenu polohy")
        case .cs: return NotchDisplayArrangementStrings(
            title: "Displeje",
            hubDescription: "Uspořádejte externí displeje a ovládejte jejich jas.",
            quietListAdd: "Neotevírat ostrov pro tento displej",
            quietListRemove: "Otevřít ostrov při připojení tohoto displeje",
            tileAccessibilityFormat: "%@, přetažením změníte polohu")
        case .de: return NotchDisplayArrangementStrings(
            title: "Bildschirme",
            hubDescription: "Ordne externe Bildschirme an und steuere ihre Helligkeit.",
            quietListAdd: "Insel für diesen Bildschirm nicht öffnen",
            quietListRemove: "Insel öffnen, wenn dieser Bildschirm verbunden wird",
            tileAccessibilityFormat: "%@, zum Verschieben ziehen")
        case .fr: return NotchDisplayArrangementStrings(
            title: "Écrans",
            hubDescription: "Disposez les écrans externes et réglez leur luminosité.",
            quietListAdd: "Ne pas ouvrir l’île pour cet écran",
            quietListRemove: "Ouvrir l’île quand cet écran se connecte",
            tileAccessibilityFormat: "%@, faites glisser pour repositionner")
        case .it: return NotchDisplayArrangementStrings(
            title: "Schermi",
            hubDescription: "Disponi gli schermi esterni e controlla la loro luminosità.",
            quietListAdd: "Non aprire l’isola per questo schermo",
            quietListRemove: "Apri l’isola quando questo schermo si collega",
            tileAccessibilityFormat: "%@, trascina per riposizionare")
        case .ru: return NotchDisplayArrangementStrings(
            title: "Дисплеи",
            hubDescription: "Располагайте внешние дисплеи и управляйте их яркостью.",
            quietListAdd: "Не открывать остров для этого дисплея",
            quietListRemove: "Открывать остров при подключении этого дисплея",
            tileAccessibilityFormat: "%@, перетащите, чтобы изменить положение")
        case .tr: return NotchDisplayArrangementStrings(
            title: "Ekranlar",
            hubDescription: "Harici ekranları düzenleyin ve parlaklıklarını ayarlayın.",
            quietListAdd: "Bu ekran için adayı açma",
            quietListRemove: "Bu ekran bağlandığında adayı aç",
            tileAccessibilityFormat: "%@, yeniden konumlandırmak için sürükleyin")
        case .ja: return NotchDisplayArrangementStrings(
            title: "ディスプレイ",
            hubDescription: "外部ディスプレイの配置と明るさの調整。",
            quietListAdd: "このディスプレイではアイランドを開かない",
            quietListRemove: "このディスプレイの接続時にアイランドを開く",
            tileAccessibilityFormat: "%@、ドラッグして位置を変更")
        case .ko: return NotchDisplayArrangementStrings(
            title: "디스플레이",
            hubDescription: "외장 디스플레이 배치와 밝기 조절.",
            quietListAdd: "이 디스플레이에서는 아일랜드를 열지 않기",
            quietListRemove: "이 디스플레이가 연결되면 아일랜드 열기",
            tileAccessibilityFormat: "%@, 드래그하여 위치 변경")
        case .uk: return NotchDisplayArrangementStrings(
            title: "Дисплеї",
            hubDescription: "Розташуйте зовнішні дисплеї та керуйте їхньою яскравістю.",
            quietListAdd: "Не відкривати острівець для цього дисплея",
            quietListRemove: "Відкривати острівець, коли підключається цей дисплей",
            tileAccessibilityFormat: "%@, перетягніть, щоб змінити положення")
        case .zhHans: return NotchDisplayArrangementStrings(
            title: "显示器",
            hubDescription: "排列外接显示器并调节亮度。",
            quietListAdd: "此显示器不要打开岛",
            quietListRemove: "此显示器连接时打开岛",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhTW: return NotchDisplayArrangementStrings(
            title: "顯示器",
            hubDescription: "排列外接螢幕並調整亮度。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhHK: return NotchDisplayArrangementStrings(
            title: "顯示器",
            hubDescription: "排列外置螢幕並調整亮度。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        }
    }
}
