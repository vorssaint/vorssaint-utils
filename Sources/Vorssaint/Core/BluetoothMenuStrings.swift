// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the Bluetooth device list in the menu bar. Same contract as
/// the other FeatureStrings structs: memberwise init with labeled arguments in
/// declaration order, one static per language, all in this file.
struct BluetoothMenuStrings {
    let pageTitle: String
    let hubDescription: String
    let enable: String
    let enableCaption: String
    let disconnected: String
    let noDevices: String
    let connect: String
    let disconnect: String
}

extension FeatureStrings {
    static func bluetoothMenu(_ language: AppLanguage) -> BluetoothMenuStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .nl: return .nl
        case .cs: return .cs
        case .ca: return .ca
        }
    }
}

extension BluetoothMenuStrings {
    static let enUS = BluetoothMenuStrings(
        pageTitle: "Bluetooth devices in the menu bar",
        hubDescription: "Lists the Bluetooth devices paired with this Mac in the menu bar, with their battery level and whether they are connected.",
        enable: "Show Bluetooth devices in the menu bar",
        enableCaption: "Click the item to connect, disconnect or check every paired device.",
        disconnected: "Not connected",
        noDevices: "No paired Bluetooth devices",
        connect: "Connect",
        disconnect: "Disconnect"
    )

    static let ptBR = BluetoothMenuStrings(
        pageTitle: "Dispositivos Bluetooth na barra de menus",
        hubDescription: "Lista na barra de menus os dispositivos Bluetooth emparelhados com este Mac, com a carga da bateria e se estão conectados.",
        enable: "Mostrar dispositivos Bluetooth na barra de menus",
        enableCaption: "Clique no item para conectar, desconectar ou ver todos os dispositivos emparelhados.",
        disconnected: "Não conectado",
        noDevices: "Nenhum dispositivo Bluetooth emparelhado",
        connect: "Conectar",
        disconnect: "Desconectar"
    )

    static let tr = BluetoothMenuStrings(
        pageTitle: "Menü çubuğunda Bluetooth aygıtları",
        hubDescription: "Bu Mac ile eşleştirilmiş Bluetooth aygıtlarını pil düzeyleri ve bağlantı durumlarıyla menü çubuğunda listeler.",
        enable: "Bluetooth aygıtlarını menü çubuğunda göster",
        enableCaption: "Bağlanmak, bağlantıyı kesmek veya tüm eşleştirilmiş aygıtları görmek için öğeye tıklayın.",
        disconnected: "Bağlı değil",
        noDevices: "Eşleştirilmiş Bluetooth aygıtı yok",
        connect: "Bağlan",
        disconnect: "Bağlantıyı kes"
    )

    static let ru = BluetoothMenuStrings(
        pageTitle: "Устройства Bluetooth в строке меню",
        hubDescription: "Показывает в строке меню устройства Bluetooth, сопряжённые с этим Mac, с уровнем заряда и состоянием подключения.",
        enable: "Показывать устройства Bluetooth в строке меню",
        enableCaption: "Нажмите на элемент, чтобы подключить, отключить или проверить все сопряжённые устройства.",
        disconnected: "Не подключено",
        noDevices: "Нет сопряжённых устройств Bluetooth",
        connect: "Подключить",
        disconnect: "Отключить"
    )

    static let es = BluetoothMenuStrings(
        pageTitle: "Dispositivos Bluetooth en la barra de menús",
        hubDescription: "Muestra en la barra de menús los dispositivos Bluetooth vinculados a este Mac, con su nivel de batería y si están conectados.",
        enable: "Mostrar los dispositivos Bluetooth en la barra de menús",
        enableCaption: "Haz clic en el elemento para conectar, desconectar o comprobar todos los dispositivos vinculados.",
        disconnected: "Sin conexión",
        noDevices: "No hay dispositivos Bluetooth vinculados",
        connect: "Conectar",
        disconnect: "Desconectar"
    )

    static let sk = BluetoothMenuStrings(
        pageTitle: "Bluetooth zariadenia v lište s ponukami",
        hubDescription: "Zobrazuje v lište s ponukami zariadenia Bluetooth spárované s týmto Macom, s úrovňou batérie a stavom pripojenia.",
        enable: "Zobrazovať Bluetooth zariadenia v lište s ponukami",
        enableCaption: "Kliknutím na položku pripojíte, odpojíte alebo skontrolujete všetky spárované zariadenia.",
        disconnected: "Nepripojené",
        noDevices: "Žiadne spárované Bluetooth zariadenia",
        connect: "Pripojiť",
        disconnect: "Odpojiť"
    )

    static let de = BluetoothMenuStrings(
        pageTitle: "Bluetooth-Geräte in der Menüleiste",
        hubDescription: "Listet die mit diesem Mac gekoppelten Bluetooth-Geräte in der Menüleiste auf, mit Batteriestand und Verbindungsstatus.",
        enable: "Bluetooth-Geräte in der Menüleiste anzeigen",
        enableCaption: "Ein Klick auf das Element verbindet oder trennt Geräte und zeigt alle gekoppelten Geräte.",
        disconnected: "Nicht verbunden",
        noDevices: "Keine gekoppelten Bluetooth-Geräte",
        connect: "Verbinden",
        disconnect: "Trennen"
    )

    static let fr = BluetoothMenuStrings(
        pageTitle: "Appareils Bluetooth dans la barre des menus",
        hubDescription: "Affiche dans la barre des menus les appareils Bluetooth jumelés avec ce Mac, avec leur niveau de batterie et leur état de connexion.",
        enable: "Afficher les appareils Bluetooth dans la barre des menus",
        enableCaption: "Cliquez sur l’élément pour connecter, déconnecter ou vérifier tous les appareils jumelés.",
        disconnected: "Non connecté",
        noDevices: "Aucun appareil Bluetooth jumelé",
        connect: "Connecter",
        disconnect: "Déconnecter"
    )

    static let it = BluetoothMenuStrings(
        pageTitle: "Dispositivi Bluetooth nella barra dei menu",
        hubDescription: "Elenca nella barra dei menu i dispositivi Bluetooth associati a questo Mac, con il livello della batteria e lo stato di connessione.",
        enable: "Mostra i dispositivi Bluetooth nella barra dei menu",
        enableCaption: "Fai clic sull’elemento per connettere, disconnettere o controllare tutti i dispositivi associati.",
        disconnected: "Non connesso",
        noDevices: "Nessun dispositivo Bluetooth associato",
        connect: "Connetti",
        disconnect: "Disconnetti"
    )

    static let ja = BluetoothMenuStrings(
        pageTitle: "メニューバーのBluetoothデバイス",
        hubDescription: "このMacとペアリング済みのBluetoothデバイスを、バッテリー残量と接続状態とともにメニューバーに表示します。",
        enable: "Bluetoothデバイスをメニューバーに表示",
        enableCaption: "項目をクリックすると、ペアリング済みのデバイスを接続・切断できます。",
        disconnected: "未接続",
        noDevices: "ペアリング済みのBluetoothデバイスはありません",
        connect: "接続",
        disconnect: "切断"
    )

    static let ko = BluetoothMenuStrings(
        pageTitle: "메뉴 막대의 Bluetooth 기기",
        hubDescription: "이 Mac과 페어링된 Bluetooth 기기를 배터리 잔량 및 연결 상태와 함께 메뉴 막대에 표시합니다.",
        enable: "Bluetooth 기기를 메뉴 막대에 표시",
        enableCaption: "항목을 클릭하면 페어링된 기기를 연결하거나 연결 해제할 수 있습니다.",
        disconnected: "연결 안 됨",
        noDevices: "페어링된 Bluetooth 기기가 없습니다",
        connect: "연결",
        disconnect: "연결 해제"
    )

    static let zhHans = BluetoothMenuStrings(
        pageTitle: "菜单栏中的蓝牙设备",
        hubDescription: "在菜单栏中列出与此 Mac 配对的蓝牙设备，显示电量与连接状态。",
        enable: "在菜单栏中显示蓝牙设备",
        enableCaption: "点按项目可连接、断开连接或查看所有已配对的设备。",
        disconnected: "未连接",
        noDevices: "没有已配对的蓝牙设备",
        connect: "连接",
        disconnect: "断开连接"
    )

    static let zhTW = BluetoothMenuStrings(
        pageTitle: "選單列中的藍牙裝置",
        hubDescription: "在選單列中列出與此 Mac 配對的藍牙裝置，並顯示電量與連線狀態。",
        enable: "在選單列中顯示藍牙裝置",
        enableCaption: "按一下項目即可連線、中斷連線或查看所有已配對的裝置。",
        disconnected: "未連線",
        noDevices: "沒有已配對的藍牙裝置",
        connect: "連線",
        disconnect: "中斷連線"
    )

    static let zhHK = BluetoothMenuStrings(
        pageTitle: "選單列中的藍牙裝置",
        hubDescription: "在選單列中列出與此 Mac 配對的藍牙裝置，並顯示電量與連線狀態。",
        enable: "在選單列中顯示藍牙裝置",
        enableCaption: "按一下項目即可連線、中斷連線或查看所有已配對的裝置。",
        disconnected: "未連線",
        noDevices: "沒有已配對的藍牙裝置",
        connect: "連線",
        disconnect: "中斷連線"
    )

    static let uk = BluetoothMenuStrings(
        pageTitle: "Пристрої Bluetooth у смузі меню",
        hubDescription: "Показує в смузі меню пристрої Bluetooth, зіставлені з цим Mac, із рівнем заряду та станом підключення.",
        enable: "Показувати пристрої Bluetooth у смузі меню",
        enableCaption: "Натисніть на елемент, щоб підключити, відключити або переглянути всі зіставлені пристрої.",
        disconnected: "Не підключено",
        noDevices: "Немає зіставлених пристроїв Bluetooth",
        connect: "Підключити",
        disconnect: "Відключити"
    )

    static let nl = BluetoothMenuStrings(
        pageTitle: "Bluetooth-apparaten in de menubalk",
        hubDescription: "Maakt de Bluetooth-apparaten die met deze Mac zijn gekoppeld zichtbaar in de menubalk, met batterijniveau en verbindingsstatus.",
        enable: "Bluetooth-apparaten in de menubalk tonen",
        enableCaption: "Klik op het item om alle gekoppelde apparaten te zien. Het toont ze alleen; verbinden blijft in het Bluetooth-menu.",
        disconnected: "Niet verbonden",
        noDevices: "Geen gekoppelde Bluetooth-apparaten",
        connect: "Verbinden",
        disconnect: "Verbreken"
    )

    static let cs = BluetoothMenuStrings(
        pageTitle: "Zařízení Bluetooth v panelu nabídek",
        hubDescription: "Zobrazuje v panelu nabídek zařízení Bluetooth spárovaná s tímto Macem, s úrovní baterie a stavem připojení.",
        enable: "Zobrazit zařízení Bluetooth v panelu nabídek",
        enableCaption: "Kliknutím na položku zobrazíte všechna spárovaná zařízení. Pouze je vypisuje; připojování zůstává v nabídce Bluetooth.",
        disconnected: "Nepřipojeno",
        noDevices: "Žádná spárovaná zařízení Bluetooth",
        connect: "Připojit",
        disconnect: "Odpojit"
    )

    static let ca = BluetoothMenuStrings(
        pageTitle: "Dispositius Bluetooth a la barra de menús",
        hubDescription: "Mostra a la barra de menús els dispositius Bluetooth emparellats amb aquest Mac, amb el nivell de bateria i si estan connectats.",
        enable: "Mostra els dispositius Bluetooth a la barra de menús",
        enableCaption: "Fes clic a l’element per veure tots els dispositius emparellats. Només els llista; la connexió continua al menú Bluetooth.",
        disconnected: "No connectat",
        noDevices: "No hi ha dispositius Bluetooth emparellats",
        connect: "Connecta",
        disconnect: "Desconnecta"
    )
}
