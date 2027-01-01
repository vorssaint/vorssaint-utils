// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ConnectedDevicesFeatureStrings {
    let title: String
    let hubDescription: String
    let noDevices: String
    let unnamedDevice: String
    let menuBarLabel: String
    let oneConnected: String
    let devicesConnectedFormat: String
    /// Beside an Android phone that exposes the ADB interface.
    let usbDebugging: String
    /// Beside a Bluetooth device, where a USB one shows its vendor.
    let bluetooth: String

    func formattedCount(_ count: Int) -> String {
        if count == 1 {
            return oneConnected
        }
        return String(format: devicesConnectedFormat, count)
    }
}

extension FeatureStrings {
    static func connectedDevices(_ language: AppLanguage) -> ConnectedDevicesFeatureStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
        case .sk: return .sk
        case .cs: return .cs
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhHK: return .zhHK
        case .zhTW: return .zhTW
        }
    }
}

private extension ConnectedDevicesFeatureStrings {
    static let enUS = ConnectedDevicesFeatureStrings(
        title: "Connected Devices",
        hubDescription: "Count connected USB and Bluetooth devices",
        noDevices: "No external devices connected",
        unnamedDevice: "USB Device",
        menuBarLabel: "USB",
        oneConnected: "1 device connected",
        devicesConnectedFormat: "%d devices connected",
        usbDebugging: "USB debugging",
        bluetooth: "Bluetooth"
    )

    static let nl = ConnectedDevicesFeatureStrings(
        title: "Verbonden apparaten",
        hubDescription: "Tel verbonden externe USB-randapparaten",
        noDevices: "Geen externe apparaten verbonden",
        unnamedDevice: "USB-apparaat",
        menuBarLabel: "USB",
        oneConnected: "1 apparaat verbonden",
        devicesConnectedFormat: "%d apparaten verbonden"
    )

    static let ptBR = ConnectedDevicesFeatureStrings(
        title: "Dispositivos conectados",
        hubDescription: "Contar dispositivos USB e Bluetooth conectados",
        noDevices: "Nenhum dispositivo externo conectado",
        unnamedDevice: "Dispositivo USB",
        menuBarLabel: "USB",
        oneConnected: "1 dispositivo conectado",
        devicesConnectedFormat: "%d dispositivos conectados",
        usbDebugging: "Depuração USB",
        bluetooth: "Bluetooth"
    )

    static let tr = ConnectedDevicesFeatureStrings(
        title: "Bağlı Aygıtlar",
        hubDescription: "Bağlı USB ve Bluetooth aygıtlarını say",
        noDevices: "Bağlı harici aygıt yok",
        unnamedDevice: "USB Aygıtı",
        menuBarLabel: "USB",
        oneConnected: "1 aygıt bağlı",
        devicesConnectedFormat: "%d aygıt bağlı",
        usbDebugging: "USB hata ayıklama",
        bluetooth: "Bluetooth"
    )

    static let ru = ConnectedDevicesFeatureStrings(
        title: "Подключенные устройства",
        hubDescription: "Считать подключённые USB- и Bluetooth-устройства",
        noDevices: "Нет подключенных внешних устройств",
        unnamedDevice: "USB-устройство",
        menuBarLabel: "USB",
        oneConnected: "Подключено 1 устройство",
        devicesConnectedFormat: "Подключено устройств: %d",
        usbDebugging: "Отладка по USB",
        bluetooth: "Bluetooth"
    )

    static let es = ConnectedDevicesFeatureStrings(
        title: "Dispositivos conectados",
        hubDescription: "Contar dispositivos USB y Bluetooth conectados",
        noDevices: "No hay dispositivos externos conectados",
        unnamedDevice: "Dispositivo USB",
        menuBarLabel: "USB",
        oneConnected: "1 dispositivo conectado",
        devicesConnectedFormat: "%d dispositivos conectados",
        usbDebugging: "Depuración USB",
        bluetooth: "Bluetooth"
    )

    static let ca = ConnectedDevicesFeatureStrings(
        title: "Dispositius connectats",
        hubDescription: "Compta els perifèrics USB externs connectats",
        noDevices: "No hi ha cap dispositiu extern connectat",
        unnamedDevice: "Dispositiu USB",
        menuBarLabel: "USB",
        oneConnected: "1 dispositiu connectat",
        devicesConnectedFormat: "%d dispositius connectats"
    )
    static let sk = ConnectedDevicesFeatureStrings(
        title: "Pripojené zariadenia",
        hubDescription: "Počítať pripojené zariadenia USB a Bluetooth",
        noDevices: "Nie sú pripojené žiadne externé zariadenia",
        unnamedDevice: "Zariadenie USB",
        menuBarLabel: "USB",
        oneConnected: "1 pripojené zariadenie",
        devicesConnectedFormat: "Pripojené zariadenia: %d",
        usbDebugging: "Ladenie cez USB",
        bluetooth: "Bluetooth"
    )

    static let cs = ConnectedDevicesFeatureStrings(
        title: "Připojená zařízení",
        hubDescription: "Počítá připojená externí zařízení USB",
        noDevices: "Nejsou připojena žádná externí zařízení",
        unnamedDevice: "Zařízení USB",
        menuBarLabel: "USB",
        oneConnected: "1 připojené zařízení",
        devicesConnectedFormat: "Připojená zařízení: %d"
    )

    static let de = ConnectedDevicesFeatureStrings(
        title: "Verbundene Geräte",
        hubDescription: "Verbundene USB- und Bluetooth-Geräte zählen",
        noDevices: "Keine externen Geräte verbunden",
        unnamedDevice: "USB-Gerät",
        menuBarLabel: "USB",
        oneConnected: "1 Gerät verbunden",
        devicesConnectedFormat: "%d Geräte verbunden",
        usbDebugging: "USB-Debugging",
        bluetooth: "Bluetooth"
    )

    static let fr = ConnectedDevicesFeatureStrings(
        title: "Appareils connectés",
        hubDescription: "Compter les appareils USB et Bluetooth connectés",
        noDevices: "Aucun appareil externe connecté",
        unnamedDevice: "Appareil USB",
        menuBarLabel: "USB",
        oneConnected: "1 appareil connecté",
        devicesConnectedFormat: "%d appareils connectés",
        usbDebugging: "Débogage USB",
        bluetooth: "Bluetooth"
    )

    static let it = ConnectedDevicesFeatureStrings(
        title: "Dispositivi collegati",
        hubDescription: "Conta i dispositivi USB e Bluetooth collegati",
        noDevices: "Nessun dispositivo esterno collegato",
        unnamedDevice: "Dispositivo USB",
        menuBarLabel: "USB",
        oneConnected: "1 dispositivo collegato",
        devicesConnectedFormat: "%d dispositivi collegati",
        usbDebugging: "Debug USB",
        bluetooth: "Bluetooth"
    )

    static let ja = ConnectedDevicesFeatureStrings(
        title: "接続されたデバイス",
        hubDescription: "接続中のUSBおよびBluetoothデバイスを数える",
        noDevices: "接続されている外部デバイスはありません",
        unnamedDevice: "USBデバイス",
        menuBarLabel: "USB",
        oneConnected: "1台のデバイスが接続中",
        devicesConnectedFormat: "%d台のデバイスが接続中",
        usbDebugging: "USBデバッグ",
        bluetooth: "Bluetooth"
    )

    static let ko = ConnectedDevicesFeatureStrings(
        title: "연결된 기기",
        hubDescription: "연결된 USB 및 블루투스 기기 수 세기",
        noDevices: "연결된 외부 기기 없음",
        unnamedDevice: "USB 기기",
        menuBarLabel: "USB",
        oneConnected: "기기 1개 연결됨",
        devicesConnectedFormat: "기기 %d개 연결됨",
        usbDebugging: "USB 디버깅",
        bluetooth: "블루투스"
    )
    static let uk = ConnectedDevicesFeatureStrings(
        title: "Підключені пристрої",
        hubDescription: "Рахувати підключені USB- і Bluetooth-пристрої",
        noDevices: "Немає підключених зовнішніх пристроїв",
        unnamedDevice: "USB-пристрій",
        menuBarLabel: "USB",
        oneConnected: "Підключено 1 пристрій",
        devicesConnectedFormat: "Підключено пристроїв: %d",
        usbDebugging: "Налагодження USB",
        bluetooth: "Bluetooth"
    )

    static let zhHans = ConnectedDevicesFeatureStrings(
        title: "已连接设备",
        hubDescription: "统计已连接的 USB 和蓝牙设备",
        noDevices: "未连接外接设备",
        unnamedDevice: "USB 设备",
        menuBarLabel: "USB",
        oneConnected: "已连接 1 台设备",
        devicesConnectedFormat: "已连接 %d 台设备",
        usbDebugging: "USB 调试",
        bluetooth: "蓝牙"
    )

    static let zhHK = ConnectedDevicesFeatureStrings(
        title: "已連接裝置",
        hubDescription: "統計已連接的 USB 及藍牙裝置",
        noDevices: "未連接外接裝置",
        unnamedDevice: "USB 裝置",
        menuBarLabel: "USB",
        oneConnected: "已連接 1 部裝置",
        devicesConnectedFormat: "已連接 %d 部裝置",
        usbDebugging: "USB 偵錯",
        bluetooth: "藍牙"
    )

    static let zhTW = ConnectedDevicesFeatureStrings(
        title: "已連接裝置",
        hubDescription: "統計已連接的 USB 與藍牙裝置",
        noDevices: "未連接外接裝置",
        unnamedDevice: "USB 裝置",
        menuBarLabel: "USB",
        oneConnected: "已連接 1 部裝置",
        devicesConnectedFormat: "已連接 %d 部裝置",
        usbDebugging: "USB 偵錯",
        bluetooth: "藍牙"
    )
}

extension ConnectedUSBDevice {
    /// What shows beside the name: the debugging mode, the vendor, or the link.
    func detail(_ strings: ConnectedDevicesFeatureStrings) -> String {
        if debugging { return strings.usbDebugging }
        if transport == .bluetooth { return strings.bluetooth }
        return vendorName ?? ""
    }

    var symbolName: String {
        if debugging { return "ladybug" }
        switch kind {
        case .headphones: return "headphones"
        case .speaker: return "hifispeaker"
        case .mouse: return "computermouse"
        case .keyboard: return "keyboard"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .gamepad: return "gamecontroller"
        case .phone: return "iphone"
        case .tablet: return "ipad"
        case .computer: return "laptopcomputer"
        case .watch: return "applewatch"
        case .other: return transport == .bluetooth ? "dot.radiowaves.left.and.right" : "cable.connector"
        }
    }
}
