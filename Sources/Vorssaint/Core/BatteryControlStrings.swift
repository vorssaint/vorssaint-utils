// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct BatteryControlStrings {
    let authorize: String
    let systemCharging: String
    let chargeLimit: String
    let apply: String
    let unavailable: String
    let applyFailed: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(authorize: "Allow battery control", systemCharging: "Use system charging",
                         chargeLimit: "Charge limit", apply: "Apply",
                         unavailable: "Vorssaint battery controls are unavailable.",
                         applyFailed: "Vorssaint could not confirm the change.")
        case .ptBR:
            return .init(authorize: "Permitir controle da bateria", systemCharging: "Usar carregamento do sistema",
                         chargeLimit: "Limite de carga", apply: "Aplicar",
                         unavailable: "Os controles de bateria do Vorssaint estão indisponíveis.",
                         applyFailed: "O Vorssaint não conseguiu confirmar a alteração.")
        case .tr:
            return .init(authorize: "Pil denetimine izin ver", systemCharging: "Sistem şarjını kullan",
                         chargeLimit: "Şarj sınırı", apply: "Uygula",
                         unavailable: "Vorssaint pil denetimleri kullanılamıyor.",
                         applyFailed: "Vorssaint değişikliği doğrulayamadı.")
        case .ru:
            return .init(authorize: "Разрешить управление аккумулятором", systemCharging: "Использовать системную зарядку",
                         chargeLimit: "Лимит зарядки", apply: "Применить",
                         unavailable: "Управление аккумулятором Vorssaint недоступно.",
                         applyFailed: "Vorssaint не удалось подтвердить изменение.")
        case .es:
            return .init(authorize: "Permitir el control de la batería", systemCharging: "Usar la carga del sistema",
                         chargeLimit: "Límite de carga", apply: "Aplicar",
                         unavailable: "Los controles de batería de Vorssaint no están disponibles.",
                         applyFailed: "Vorssaint no pudo confirmar el cambio.")
        case .sk:
            return .init(authorize: "Povoliť ovládanie batérie", systemCharging: "Použiť systémové nabíjanie",
                         chargeLimit: "Limit nabíjania", apply: "Použiť",
                         unavailable: "Ovládanie batérie vo Vorssaint nie je dostupné.",
                         applyFailed: "Vorssaint nedokázal potvrdiť zmenu.")
        case .de:
            return .init(authorize: "Batteriesteuerung erlauben", systemCharging: "System-Ladesteuerung verwenden",
                         chargeLimit: "Ladelimit", apply: "Anwenden",
                         unavailable: "Die Batteriesteuerung von Vorssaint ist nicht verfügbar.",
                         applyFailed: "Vorssaint konnte die Änderung nicht bestätigen.")
        case .fr:
            return .init(authorize: "Autoriser le contrôle de la batterie", systemCharging: "Utiliser la charge du système",
                         chargeLimit: "Limite de charge", apply: "Appliquer",
                         unavailable: "Les commandes de batterie de Vorssaint sont indisponibles.",
                         applyFailed: "Vorssaint n’a pas pu confirmer la modification.")
        case .it:
            return .init(authorize: "Consenti il controllo della batteria", systemCharging: "Usa la ricarica di sistema",
                         chargeLimit: "Limite di carica", apply: "Applica",
                         unavailable: "I controlli della batteria di Vorssaint non sono disponibili.",
                         applyFailed: "Vorssaint non ha potuto confermare la modifica.")
        case .ja:
            return .init(authorize: "バッテリー制御を許可", systemCharging: "システムの充電制御を使用",
                         chargeLimit: "充電上限", apply: "適用",
                         unavailable: "Vorssaintのバッテリー制御は利用できません。",
                         applyFailed: "Vorssaintで変更を確認できませんでした。")
        case .ko:
            return .init(authorize: "배터리 제어 허용", systemCharging: "시스템 충전 사용",
                         chargeLimit: "충전 한도", apply: "적용",
                         unavailable: "Vorssaint 배터리 제어를 사용할 수 없습니다.",
                         applyFailed: "Vorssaint에서 변경 사항을 확인하지 못했습니다.")
        case .zhHans:
            return .init(authorize: "允许电池控制", systemCharging: "使用系统充电",
                         chargeLimit: "充电上限", apply: "应用",
                         unavailable: "Vorssaint 电池控制不可用。",
                         applyFailed: "Vorssaint 无法确认更改。")
        case .zhTW:
            return .init(authorize: "允許電池控制", systemCharging: "使用系統充電",
                         chargeLimit: "充電上限", apply: "套用",
                         unavailable: "Vorssaint 電池控制目前無法使用。",
                         applyFailed: "Vorssaint 無法確認變更。")
        case .zhHK:
            return .init(authorize: "允許電池控制", systemCharging: "使用系統充電",
                         chargeLimit: "充電上限", apply: "套用",
                         unavailable: "Vorssaint 電池控制暫時未能使用。",
                         applyFailed: "Vorssaint 未能確認變更。")
        case .uk:
            return .init(authorize: "Дозволити керування акумулятором", systemCharging: "Використовувати системне заряджання",
                         chargeLimit: "Ліміт заряджання", apply: "Застосувати",
                         unavailable: "Керування акумулятором Vorssaint недоступне.",
                         applyFailed: "Vorssaint не вдалося підтвердити зміну.")
        }
    }
}
