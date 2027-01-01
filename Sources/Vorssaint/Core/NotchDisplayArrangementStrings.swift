// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchDisplayArrangementStrings {
    let title: String
    let hubDescription: String
    let quietListAdd: String
    let quietListRemove: String
    let mainScreenMake: String
    let mainScreenIsMain: String
    let nicknameFieldPlaceholder: String
    let setupsTitle: String
    let setupsSaveCurrent: String
    let setupsNamePlaceholder: String
    let setupsDelete: String
    let setupApplied: String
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
            mainScreenMake: "Make this the main screen",
            mainScreenIsMain: "Main screen",
            nicknameFieldPlaceholder: "Nickname",
            setupsTitle: "Display Setups",
            setupsSaveCurrent: "Save Current Arrangement As…",
            setupsNamePlaceholder: "Setup name",
            setupsDelete: "Delete setup",
            setupApplied: "Setup Applied",
            tileAccessibilityFormat: "%@, drag to reposition")
        case .nl: return NotchDisplayArrangementStrings(
            title: "Schermindeling",
            hubDescription: "Opent een kaart om een nieuw aangesloten scherm te rangschikken en sluit daarna vanzelf.",
            quietListAdd: "Open het eiland niet voor dit scherm",
            quietListRemove: "Open het eiland als dit scherm wordt aangesloten",
            mainScreenMake: "Maak dit het hoofdscherm",
            mainScreenIsMain: "Hoofdscherm",
            nicknameFieldPlaceholder: "Bijnaam",
            setupsTitle: "Schermopstellingen",
            setupsSaveCurrent: "Huidige indeling opslaan als…",
            setupsNamePlaceholder: "Naam van opstelling",
            setupsDelete: "Opstelling verwijderen",
            setupApplied: "Opstelling toegepast",
            tileAccessibilityFormat: "%@, sleep om te verplaatsen")
        case .ptBR: return NotchDisplayArrangementStrings(
            title: "Organização dos monitores",
            hubDescription: "Abre um mapa para organizar um monitor recém-conectado e se fecha sozinho em seguida.",
            quietListAdd: "Não abrir a ilha para este monitor",
            quietListRemove: "Abrir a ilha quando este monitor for conectado",
            mainScreenMake: "Tornar este o monitor principal",
            mainScreenIsMain: "Monitor principal",
            nicknameFieldPlaceholder: "Apelido",
            setupsTitle: "Configurações de monitores",
            setupsSaveCurrent: "Salvar organização atual como…",
            setupsNamePlaceholder: "Nome da configuração",
            setupsDelete: "Excluir configuração",
            setupApplied: "Configuração aplicada",
            tileAccessibilityFormat: "%@, arraste para reposicionar")
        case .es: return NotchDisplayArrangementStrings(
            title: "Organización de pantallas",
            hubDescription: "Abre un mapa para organizar una pantalla recién conectada y se cierra solo después.",
            quietListAdd: "No abrir la isla para esta pantalla",
            quietListRemove: "Abrir la isla cuando se conecte esta pantalla",
            mainScreenMake: "Hacer que esta sea la pantalla principal",
            mainScreenIsMain: "Pantalla principal",
            nicknameFieldPlaceholder: "Apodo",
            setupsTitle: "Configuraciones de pantallas",
            setupsSaveCurrent: "Guardar organización actual como…",
            setupsNamePlaceholder: "Nombre de la configuración",
            setupsDelete: "Eliminar configuración",
            setupApplied: "Configuración aplicada",
            tileAccessibilityFormat: "%@, arrastra para reposicionar")
        case .ca: return NotchDisplayArrangementStrings(
            title: "Organització de pantalles",
            hubDescription: "Obre un mapa per organitzar una pantalla acabada de connectar i es tanca tot sol després.",
            quietListAdd: "No obris la Dynamic Island per a aquesta pantalla",
            quietListRemove: "Obre la Dynamic Island quan es connecti aquesta pantalla",
            mainScreenMake: "Fes que aquesta sigui la pantalla principal",
            mainScreenIsMain: "Pantalla principal",
            nicknameFieldPlaceholder: "Àlies",
            setupsTitle: "Configuracions de pantalles",
            setupsSaveCurrent: "Desa l’organització actual com a…",
            setupsNamePlaceholder: "Nom de la configuració",
            setupsDelete: "Elimina la configuració",
            setupApplied: "Configuració aplicada",
            tileAccessibilityFormat: "%@, arrossega per reposicionar")
        case .sk: return NotchDisplayArrangementStrings(
            title: "Usporiadanie displejov",
            hubDescription: "Otvorí mapu na usporiadanie novo pripojeného displeja a potom sa sám zatvorí.",
            quietListAdd: "Neotvárať ostrov pre tento displej",
            quietListRemove: "Otvoriť ostrov pri pripojení tohto displeja",
            mainScreenMake: "Nastaviť ako hlavný displej",
            mainScreenIsMain: "Hlavný displej",
            nicknameFieldPlaceholder: "Prezývka",
            setupsTitle: "Nastavenia displejov",
            setupsSaveCurrent: "Uložiť aktuálne usporiadanie ako…",
            setupsNamePlaceholder: "Názov nastavenia",
            setupsDelete: "Odstrániť nastavenie",
            setupApplied: "Nastavenie použité",
            tileAccessibilityFormat: "%@, presuňte myšou na zmenu polohy")
        case .cs: return NotchDisplayArrangementStrings(
            title: "Uspořádání displejů",
            hubDescription: "Otevře mapu k uspořádání nově připojeného displeje a poté se sám zavře.",
            quietListAdd: "Neotevírat ostrov pro tento displej",
            quietListRemove: "Otevřít ostrov při připojení tohoto displeje",
            mainScreenMake: "Nastavit jako hlavní displej",
            mainScreenIsMain: "Hlavní displej",
            nicknameFieldPlaceholder: "Přezdívka",
            setupsTitle: "Nastavení displejů",
            setupsSaveCurrent: "Uložit aktuální uspořádání jako…",
            setupsNamePlaceholder: "Název nastavení",
            setupsDelete: "Odstranit nastavení",
            setupApplied: "Nastavení použito",
            tileAccessibilityFormat: "%@, přetažením změníte polohu")
        case .de: return NotchDisplayArrangementStrings(
            title: "Bildschirmanordnung",
            hubDescription: "Öffnet eine Karte, um einen neu verbundenen Bildschirm anzuordnen, und schließt sich danach von selbst.",
            quietListAdd: "Insel für diesen Bildschirm nicht öffnen",
            quietListRemove: "Insel öffnen, wenn dieser Bildschirm verbunden wird",
            mainScreenMake: "Als Hauptbildschirm festlegen",
            mainScreenIsMain: "Hauptbildschirm",
            nicknameFieldPlaceholder: "Spitzname",
            setupsTitle: "Bildschirm-Setups",
            setupsSaveCurrent: "Aktuelle Anordnung speichern als…",
            setupsNamePlaceholder: "Name des Setups",
            setupsDelete: "Setup löschen",
            setupApplied: "Setup angewendet",
            tileAccessibilityFormat: "%@, zum Verschieben ziehen")
        case .fr: return NotchDisplayArrangementStrings(
            title: "Disposition des écrans",
            hubDescription: "Ouvre une carte pour disposer un écran nouvellement connecté, puis se referme tout seul.",
            quietListAdd: "Ne pas ouvrir l’île pour cet écran",
            quietListRemove: "Ouvrir l’île quand cet écran se connecte",
            mainScreenMake: "Définir comme écran principal",
            mainScreenIsMain: "Écran principal",
            nicknameFieldPlaceholder: "Surnom",
            setupsTitle: "Configurations d’écrans",
            setupsSaveCurrent: "Enregistrer la disposition actuelle sous…",
            setupsNamePlaceholder: "Nom de la configuration",
            setupsDelete: "Supprimer la configuration",
            setupApplied: "Configuration appliquée",
            tileAccessibilityFormat: "%@, faites glisser pour repositionner")
        case .it: return NotchDisplayArrangementStrings(
            title: "Disposizione degli schermi",
            hubDescription: "Apre una mappa per disporre uno schermo appena collegato, poi si chiude da solo.",
            quietListAdd: "Non aprire l’isola per questo schermo",
            quietListRemove: "Apri l’isola quando questo schermo si collega",
            mainScreenMake: "Imposta come schermo principale",
            mainScreenIsMain: "Schermo principale",
            nicknameFieldPlaceholder: "Soprannome",
            setupsTitle: "Configurazioni degli schermi",
            setupsSaveCurrent: "Salva disposizione attuale come…",
            setupsNamePlaceholder: "Nome della configurazione",
            setupsDelete: "Elimina configurazione",
            setupApplied: "Configurazione applicata",
            tileAccessibilityFormat: "%@, trascina per riposizionare")
        case .ru: return NotchDisplayArrangementStrings(
            title: "Расположение дисплеев",
            hubDescription: "Открывает карту для расположения недавно подключённого дисплея, а затем закрывается сама.",
            quietListAdd: "Не открывать остров для этого дисплея",
            quietListRemove: "Открывать остров при подключении этого дисплея",
            mainScreenMake: "Сделать основным дисплеем",
            mainScreenIsMain: "Основной дисплей",
            nicknameFieldPlaceholder: "Прозвище",
            setupsTitle: "Настройки дисплеев",
            setupsSaveCurrent: "Сохранить текущее расположение как…",
            setupsNamePlaceholder: "Название настройки",
            setupsDelete: "Удалить настройку",
            setupApplied: "Настройка применена",
            tileAccessibilityFormat: "%@, перетащите, чтобы изменить положение")
        case .tr: return NotchDisplayArrangementStrings(
            title: "Ekran düzeni",
            hubDescription: "Yeni bağlanan bir ekranı düzenlemek için bir harita açar, ardından kendiliğinden kapanır.",
            quietListAdd: "Bu ekran için adayı açma",
            quietListRemove: "Bu ekran bağlandığında adayı aç",
            mainScreenMake: "Bunu ana ekran yap",
            mainScreenIsMain: "Ana ekran",
            nicknameFieldPlaceholder: "Takma ad",
            setupsTitle: "Ekran Düzenleri",
            setupsSaveCurrent: "Geçerli düzeni farklı kaydet…",
            setupsNamePlaceholder: "Düzen adı",
            setupsDelete: "Düzeni sil",
            setupApplied: "Düzen uygulandı",
            tileAccessibilityFormat: "%@, yeniden konumlandırmak için sürükleyin")
        case .ja: return NotchDisplayArrangementStrings(
            title: "ディスプレイの配置",
            hubDescription: "新しく接続されたディスプレイを配置するためのマップを開き、その後自動的に閉じます。",
            quietListAdd: "このディスプレイではアイランドを開かない",
            quietListRemove: "このディスプレイの接続時にアイランドを開く",
            mainScreenMake: "これをメインディスプレイにする",
            mainScreenIsMain: "メインディスプレイ",
            nicknameFieldPlaceholder: "ニックネーム",
            setupsTitle: "ディスプレイ設定",
            setupsSaveCurrent: "現在の配置を名前を付けて保存…",
            setupsNamePlaceholder: "設定名",
            setupsDelete: "設定を削除",
            setupApplied: "設定を適用しました",
            tileAccessibilityFormat: "%@、ドラッグして位置を変更")
        case .ko: return NotchDisplayArrangementStrings(
            title: "디스플레이 배치",
            hubDescription: "새로 연결된 디스플레이를 배치할 수 있는 지도를 열고, 이후 자동으로 닫힙니다.",
            quietListAdd: "이 디스플레이에서는 아일랜드를 열지 않기",
            quietListRemove: "이 디스플레이가 연결되면 아일랜드 열기",
            mainScreenMake: "이 디스플레이를 메인 디스플레이로 설정",
            mainScreenIsMain: "메인 디스플레이",
            nicknameFieldPlaceholder: "별명",
            setupsTitle: "디스플레이 설정",
            setupsSaveCurrent: "현재 배치를 다른 이름으로 저장…",
            setupsNamePlaceholder: "설정 이름",
            setupsDelete: "설정 삭제",
            setupApplied: "설정 적용됨",
            tileAccessibilityFormat: "%@, 드래그하여 위치 변경")
        case .uk: return NotchDisplayArrangementStrings(
            title: "Розташування дисплеїв",
            hubDescription: "Відкриває карту для розташування щойно підключеного дисплея, а потім закривається сама.",
            quietListAdd: "Не відкривати острівець для цього дисплея",
            quietListRemove: "Відкривати острівець, коли підключається цей дисплей",
            mainScreenMake: "Зробити основним дисплеєм",
            mainScreenIsMain: "Основний дисплей",
            nicknameFieldPlaceholder: "Прізвисько",
            setupsTitle: "Налаштування дисплеїв",
            setupsSaveCurrent: "Зберегти поточне розташування як…",
            setupsNamePlaceholder: "Назва налаштування",
            setupsDelete: "Видалити налаштування",
            setupApplied: "Налаштування застосовано",
            tileAccessibilityFormat: "%@, перетягніть, щоб змінити положення")
        case .zhHans: return NotchDisplayArrangementStrings(
            title: "显示器排列",
            hubDescription: "打开一张地图来排列新连接的显示器，随后自动关闭。",
            quietListAdd: "此显示器不要打开岛",
            quietListRemove: "此显示器连接时打开岛",
            mainScreenMake: "设为主显示器",
            mainScreenIsMain: "主显示器",
            nicknameFieldPlaceholder: "昵称",
            setupsTitle: "显示器设置",
            setupsSaveCurrent: "将当前排列另存为…",
            setupsNamePlaceholder: "设置名称",
            setupsDelete: "删除设置",
            setupApplied: "已应用设置",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhTW: return NotchDisplayArrangementStrings(
            title: "顯示器排列",
            hubDescription: "開啟一張地圖來排列新連接的螢幕，隨後自動關閉。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            mainScreenMake: "設為主螢幕",
            mainScreenIsMain: "主螢幕",
            nicknameFieldPlaceholder: "暱稱",
            setupsTitle: "顯示器設定",
            setupsSaveCurrent: "將目前排列另存為…",
            setupsNamePlaceholder: "設定名稱",
            setupsDelete: "刪除設定",
            setupApplied: "已套用設定",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        case .zhHK: return NotchDisplayArrangementStrings(
            title: "顯示器排列",
            hubDescription: "開啟一張地圖來排列新連接的螢幕，隨後自動關閉。",
            quietListAdd: "此螢幕不要開啟島",
            quietListRemove: "此螢幕連接時開啟島",
            mainScreenMake: "設為主螢幕",
            mainScreenIsMain: "主螢幕",
            nicknameFieldPlaceholder: "暱稱",
            setupsTitle: "顯示器設定",
            setupsSaveCurrent: "將目前排列另存為…",
            setupsNamePlaceholder: "設定名稱",
            setupsDelete: "刪除設定",
            setupApplied: "已套用設定",
            tileAccessibilityFormat: "%@，拖移以重新定位")
        }
    }
}
