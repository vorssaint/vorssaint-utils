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
        enableCaption: "Click the item to see every paired device. It only lists them; connecting stays in the Bluetooth menu.",
        disconnected: "Not connected",
        noDevices: "No paired Bluetooth devices"
    )

    static let ptBR = BluetoothMenuStrings(
        pageTitle: "Dispositivos Bluetooth na barra de menus",
        hubDescription: "Lista na barra de menus os dispositivos Bluetooth emparelhados com este Mac, com a carga da bateria e se estão conectados.",
        enable: "Mostrar dispositivos Bluetooth na barra de menus",
        enableCaption: "Clique no item para ver todos os dispositivos emparelhados. Ele apenas os lista; a conexão continua no menu Bluetooth.",
        disconnected: "Não conectado",
        noDevices: "Nenhum dispositivo Bluetooth emparelhado"
    )

    static let tr = BluetoothMenuStrings(
        pageTitle: "Menü çubuğunda Bluetooth aygıtları",
        hubDescription: "Bu Mac ile eşleştirilmiş Bluetooth aygıtlarını pil düzeyleri ve bağlantı durumlarıyla menü çubuğunda listeler.",
        enable: "Bluetooth aygıtlarını menü çubuğunda göster",
        enableCaption: "Tüm eşleştirilmiş aygıtları görmek için öğeye tıklayın. Yalnızca listeler; bağlanma işlemi Bluetooth menüsünde kalır.",
        disconnected: "Bağlı değil",
        noDevices: "Eşleştirilmiş Bluetooth aygıtı yok"
    )

    static let ru = BluetoothMenuStrings(
        pageTitle: "Устройства Bluetooth в строке меню",
        hubDescription: "Показывает в строке меню устройства Bluetooth, сопряжённые с этим Mac, с уровнем заряда и состоянием подключения.",
        enable: "Показывать устройства Bluetooth в строке меню",
        enableCaption: "Нажмите на элемент, чтобы увидеть все сопряжённые устройства. Он только перечисляет их; подключение остаётся в меню Bluetooth.",
        disconnected: "Не подключено",
        noDevices: "Нет сопряжённых устройств Bluetooth"
    )

    static let es = BluetoothMenuStrings(
        pageTitle: "Dispositivos Bluetooth en la barra de menús",
        hubDescription: "Muestra en la barra de menús los dispositivos Bluetooth vinculados a este Mac, con su nivel de batería y si están conectados.",
        enable: "Mostrar los dispositivos Bluetooth en la barra de menús",
        enableCaption: "Haz clic en el elemento para ver todos los dispositivos vinculados. Solo los enumera; la conexión sigue en el menú Bluetooth.",
        disconnected: "Sin conexión",
        noDevices: "No hay dispositivos Bluetooth vinculados"
    )

    static let sk = BluetoothMenuStrings(
        pageTitle: "Bluetooth zariadenia v lište s ponukami",
        hubDescription: "Zobrazuje v lište s ponukami zariadenia Bluetooth spárované s týmto Macom, s úrovňou batérie a stavom pripojenia.",
        enable: "Zobrazovať Bluetooth zariadenia v lište s ponukami",
        enableCaption: "Kliknutím na položku zobrazíte všetky spárované zariadenia. Iba ich vypisuje; pripájanie zostáva v ponuke Bluetooth.",
        disconnected: "Nepripojené",
        noDevices: "Žiadne spárované Bluetooth zariadenia"
    )

    static let de = BluetoothMenuStrings(
        pageTitle: "Bluetooth-Geräte in der Menüleiste",
        hubDescription: "Listet die mit diesem Mac gekoppelten Bluetooth-Geräte in der Menüleiste auf, mit Batteriestand und Verbindungsstatus.",
        enable: "Bluetooth-Geräte in der Menüleiste anzeigen",
        enableCaption: "Ein Klick auf das Element zeigt alle gekoppelten Geräte. Es listet sie nur auf; das Verbinden bleibt im Bluetooth-Menü.",
        disconnected: "Nicht verbunden",
        noDevices: "Keine gekoppelten Bluetooth-Geräte"
    )

    static let fr = BluetoothMenuStrings(
        pageTitle: "Appareils Bluetooth dans la barre des menus",
        hubDescription: "Affiche dans la barre des menus les appareils Bluetooth jumelés avec ce Mac, avec leur niveau de batterie et leur état de connexion.",
        enable: "Afficher les appareils Bluetooth dans la barre des menus",
        enableCaption: "Cliquez sur l’élément pour voir tous les appareils jumelés. Il ne fait que les lister. La connexion reste dans le menu Bluetooth.",
        disconnected: "Non connecté",
        noDevices: "Aucun appareil Bluetooth jumelé"
    )

    static let it = BluetoothMenuStrings(
        pageTitle: "Dispositivi Bluetooth nella barra dei menu",
        hubDescription: "Elenca nella barra dei menu i dispositivi Bluetooth associati a questo Mac, con il livello della batteria e lo stato di connessione.",
        enable: "Mostra i dispositivi Bluetooth nella barra dei menu",
        enableCaption: "Fai clic sull’elemento per vedere tutti i dispositivi associati. Li elenca soltanto; la connessione resta nel menu Bluetooth.",
        disconnected: "Non connesso",
        noDevices: "Nessun dispositivo Bluetooth associato"
    )

    static let ja = BluetoothMenuStrings(
        pageTitle: "メニューバーのBluetoothデバイス",
        hubDescription: "このMacとペアリング済みのBluetoothデバイスを、バッテリー残量と接続状態とともにメニューバーに表示します。",
        enable: "Bluetoothデバイスをメニューバーに表示",
        enableCaption: "項目をクリックすると、ペアリング済みのデバイスがすべて表示されます。一覧のみで、接続はBluetoothメニューで行います。",
        disconnected: "未接続",
        noDevices: "ペアリング済みのBluetoothデバイスはありません"
    )

    static let ko = BluetoothMenuStrings(
        pageTitle: "메뉴 막대의 Bluetooth 기기",
        hubDescription: "이 Mac과 페어링된 Bluetooth 기기를 배터리 잔량 및 연결 상태와 함께 메뉴 막대에 표시합니다.",
        enable: "Bluetooth 기기를 메뉴 막대에 표시",
        enableCaption: "항목을 클릭하면 페어링된 기기가 모두 표시됩니다. 목록만 보여 주며 연결은 Bluetooth 메뉴에서 합니다.",
        disconnected: "연결 안 됨",
        noDevices: "페어링된 Bluetooth 기기가 없습니다"
    )

    static let zhHans = BluetoothMenuStrings(
        pageTitle: "菜单栏中的蓝牙设备",
        hubDescription: "在菜单栏中列出与此 Mac 配对的蓝牙设备，显示电量与连接状态。",
        enable: "在菜单栏中显示蓝牙设备",
        enableCaption: "点击项目可查看所有已配对的设备。此项目仅列出设备，连接操作仍在蓝牙菜单中。",
        disconnected: "未连接",
        noDevices: "没有已配对的蓝牙设备"
    )

    static let zhTW = BluetoothMenuStrings(
        pageTitle: "選單列中的藍牙裝置",
        hubDescription: "在選單列中列出與此 Mac 配對的藍牙裝置，並顯示電量與連線狀態。",
        enable: "在選單列中顯示藍牙裝置",
        enableCaption: "按一下項目即可查看所有已配對的裝置。此項目僅列出裝置，連線操作仍在藍牙選單中。",
        disconnected: "未連線",
        noDevices: "沒有已配對的藍牙裝置"
    )

    static let zhHK = BluetoothMenuStrings(
        pageTitle: "選單列中的藍牙裝置",
        hubDescription: "在選單列中列出與此 Mac 配對的藍牙裝置，並顯示電量與連線狀態。",
        enable: "在選單列中顯示藍牙裝置",
        enableCaption: "按一下項目即可查看所有已配對的裝置。此項目僅列出裝置，連線操作仍在藍牙選單中。",
        disconnected: "未連線",
        noDevices: "沒有已配對的藍牙裝置"
    )

    static let uk = BluetoothMenuStrings(
        pageTitle: "Пристрої Bluetooth у смузі меню",
        hubDescription: "Показує в смузі меню пристрої Bluetooth, зіставлені з цим Mac, із рівнем заряду та станом підключення.",
        enable: "Показувати пристрої Bluetooth у смузі меню",
        enableCaption: "Натисніть на елемент, щоб побачити всі зіставлені пристрої. Він лише перелічує їх; підключення залишається в меню Bluetooth.",
        disconnected: "Не підключено",
        noDevices: "Немає зіставлених пристроїв Bluetooth"
    )

    static let nl = BluetoothMenuStrings(
        pageTitle: "Bluetooth-apparaten in de menubalk",
        hubDescription: "Maakt de Bluetooth-apparaten die met deze Mac zijn gekoppeld zichtbaar in de menubalk, met batterijniveau en verbindingsstatus.",
        enable: "Bluetooth-apparaten in de menubalk tonen",
        enableCaption: "Klik op het item om alle gekoppelde apparaten te zien. Het toont ze alleen; verbinden blijft in het Bluetooth-menu.",
        disconnected: "Niet verbonden",
        noDevices: "Geen gekoppelde Bluetooth-apparaten"
    )

    static let cs = BluetoothMenuStrings(
        pageTitle: "Zařízení Bluetooth v panelu nabídek",
        hubDescription: "Zobrazuje v panelu nabídek zařízení Bluetooth spárovaná s tímto Macem, s úrovní baterie a stavem připojení.",
        enable: "Zobrazit zařízení Bluetooth v panelu nabídek",
        enableCaption: "Kliknutím na položku zobrazíte všechna spárovaná zařízení. Pouze je vypisuje; připojování zůstává v nabídce Bluetooth.",
        disconnected: "Nepřipojeno",
        noDevices: "Žádná spárovaná zařízení Bluetooth"
    )

    static let ca = BluetoothMenuStrings(
        pageTitle: "Dispositius Bluetooth a la barra de menús",
        hubDescription: "Mostra a la barra de menús els dispositius Bluetooth emparellats amb aquest Mac, amb el nivell de bateria i si estan connectats.",
        enable: "Mostra els dispositius Bluetooth a la barra de menús",
        enableCaption: "Fes clic a l’element per veure tots els dispositius emparellats. Només els llista; la connexió continua al menú Bluetooth.",
        disconnected: "No connectat",
        noDevices: "No hi ha dispositius Bluetooth emparellats"
    )
}
