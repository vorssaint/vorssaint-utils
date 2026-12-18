// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ThermalFeatureStrings {
    /// Shown beside the temperatures while macOS is reducing performance to cool down.
    let throttling: String
}

extension FeatureStrings {
    static func thermal(_ language: AppLanguage) -> ThermalFeatureStrings {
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
        case .zhTW, .zhHK: return .zhTW
        }
    }
}

extension ThermalFeatureStrings {
    static let enUS = ThermalFeatureStrings(throttling: "Thermal throttling")
    static let nl = ThermalFeatureStrings(throttling: "Thermische vertraging")
    static let ptBR = ThermalFeatureStrings(throttling: "Limitação térmica")
    static let tr = ThermalFeatureStrings(throttling: "Isıl kısıtlama")
    static let ru = ThermalFeatureStrings(throttling: "Термическое ограничение")
    static let es = ThermalFeatureStrings(throttling: "Limitación térmica")
    static let ca = ThermalFeatureStrings(throttling: "Limitació tèrmica")
    static let sk = ThermalFeatureStrings(throttling: "Tepelné obmedzenie")
    static let cs = ThermalFeatureStrings(throttling: "Tepelné omezení")
    static let de = ThermalFeatureStrings(throttling: "Thermische Drosselung")
    static let fr = ThermalFeatureStrings(throttling: "Limitation thermique")
    static let it = ThermalFeatureStrings(throttling: "Limitazione termica")
    static let ja = ThermalFeatureStrings(throttling: "熱による性能制限")
    static let ko = ThermalFeatureStrings(throttling: "열로 인한 성능 제한")
    static let uk = ThermalFeatureStrings(throttling: "Термічне обмеження")
    static let zhHans = ThermalFeatureStrings(throttling: "温度限制")
    static let zhTW = ThermalFeatureStrings(throttling: "溫度限制")
}
