// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MonitorLayoutFeatureStrings {
    /// Heading for the settings shared by the menu bar and the panel.
    let shared: String
    /// Names the bytes or bits choice for live network speeds, as its
    /// settings row and as the panel button that flips it.
    let networkSpeedUnit: String
}

extension FeatureStrings {
    static func monitorLayout(_ language: AppLanguage) -> MonitorLayoutFeatureStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .ar: return .ar
        case .fa: return .fa
        }
    }
}

extension MonitorLayoutFeatureStrings {
    static let enUS = MonitorLayoutFeatureStrings(
        shared: "Readings and alerts",
        networkSpeedUnit: "Network speed unit"
    )

    static let nl = MonitorLayoutFeatureStrings(
        shared: "Metingen en waarschuwingen",
        networkSpeedUnit: "Eenheid netwerksnelheid"
    )

    static let ptBR = MonitorLayoutFeatureStrings(
        shared: "Leituras e alertas",
        networkSpeedUnit: "Unidade de velocidade da rede"
    )

    static let tr = MonitorLayoutFeatureStrings(
        shared: "Ölçümler ve uyarılar",
        networkSpeedUnit: "Ağ hızı birimi"
    )

    static let ru = MonitorLayoutFeatureStrings(
        shared: "Показания и оповещения",
        networkSpeedUnit: "Единица скорости сети"
    )

    static let es = MonitorLayoutFeatureStrings(
        shared: "Lecturas y alertas",
        networkSpeedUnit: "Unidad de velocidad de red"
    )

    static let ca = MonitorLayoutFeatureStrings(
        shared: "Lectures i avisos",
        networkSpeedUnit: "Unitat de velocitat de la xarxa"
    )

    static let sk = MonitorLayoutFeatureStrings(
        shared: "Hodnoty a hlásenia",
        networkSpeedUnit: "Jednotka rýchlosti siete"
    )

    static let cs = MonitorLayoutFeatureStrings(
        shared: "Hodnoty a upozornění",
        networkSpeedUnit: "Jednotka rychlosti sítě"
    )

    static let de = MonitorLayoutFeatureStrings(
        shared: "Messwerte und Warnungen",
        networkSpeedUnit: "Einheit der Netzwerkgeschwindigkeit"
    )

    static let fr = MonitorLayoutFeatureStrings(
        shared: "Mesures et alertes",
        networkSpeedUnit: "Unité de débit réseau"
    )

    static let it = MonitorLayoutFeatureStrings(
        shared: "Letture e avvisi",
        networkSpeedUnit: "Unità di velocità di rete"
    )

    static let ja = MonitorLayoutFeatureStrings(
        shared: "計測と通知",
        networkSpeedUnit: "ネットワーク速度の単位"
    )

    static let ko = MonitorLayoutFeatureStrings(
        shared: "측정값 및 알림",
        networkSpeedUnit: "네트워크 속도 단위"
    )

    static let zhHans = MonitorLayoutFeatureStrings(
        shared: "读数与提醒",
        networkSpeedUnit: "网络速度单位"
    )

    static let zhTW = MonitorLayoutFeatureStrings(
        shared: "讀數與提醒",
        networkSpeedUnit: "網路速度單位"
    )

    static let zhHK = MonitorLayoutFeatureStrings(
        shared: "讀數與提醒",
        networkSpeedUnit: "網絡速度單位"
    )

    static let uk = MonitorLayoutFeatureStrings(
        shared: "Показники та сповіщення",
        networkSpeedUnit: "Одиниця швидкості мережі"
    )

    static let ar = MonitorLayoutFeatureStrings(
        shared: "القراءات والتنبيهات",
        networkSpeedUnit: "وحدة سرعة الشبكة"
    )

    static let fa = MonitorLayoutFeatureStrings(
        shared: "خوانش‌ها و هشدارها",
        networkSpeedUnit: "واحد سرعت شبکه")
}
