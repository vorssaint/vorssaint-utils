// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension FeatureStrings {
    static func loadAverage(_ language: AppLanguage) -> (title: String, menuBarLabel: String) {
        switch language {
        case .enUS: return ("Load Average", "Load")
        case .nl: return ("Gemiddelde systeembelasting", "Belasting")
        case .ptBR: return ("Carga média", "Carga")
        case .tr: return ("Ortalama yük", "Yük")
        case .ru: return ("Средняя нагрузка", "Нагрузка")
        case .es: return ("Carga media", "Carga")
        case .ca: return ("Càrrega mitjana", "Càrrega")
        case .sk: return ("Priemerná záťaž", "Záťaž")
        case .cs: return ("Průměrná zátěž", "Zátěž")
        case .de: return ("Mittlere Systemlast", "Last")
        case .fr: return ("Charge moyenne", "Charge")
        case .it: return ("Carico medio", "Carico")
        case .ja: return ("ロードアベレージ", "負荷")
        case .ko: return ("평균 부하", "부하")
        case .uk: return ("Середнє навантаження", "Навантаж.")
        case .zhHans: return ("平均负载", "负载")
        case .zhTW, .zhHK: return ("平均負載", "負載")
        }
    }
}
