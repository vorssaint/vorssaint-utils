// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// The "Use as" display mode picker shown for an external display beside the
/// built-in panel.
struct DisplayModeStrings {
    let useAs: String
    let extendedDisplay: String
    let mirrorBuiltInDisplay: String
    let failure: String

    static func localized(_ language: AppLanguage) -> DisplayModeStrings {
        switch language {
        case .enUS: return .init(useAs: "Use as", extendedDisplay: "Extended display", mirrorBuiltInDisplay: "Mirror for Built-in Display", failure: "Could not change the display mode.")
        case .nl: return .init(useAs: "Gebruiken als", extendedDisplay: "Uitgebreid beeldscherm", mirrorBuiltInDisplay: "Spiegeling voor ingebouwd beeldscherm", failure: "De beeldschermmodus kon niet worden gewijzigd.")
        case .ptBR: return .init(useAs: "Usar como", extendedDisplay: "Monitor estendido", mirrorBuiltInDisplay: "Espelhar para tela integrada", failure: "Não foi possível alterar o modo de exibição.")
        case .tr: return .init(useAs: "Şu şekilde kullan", extendedDisplay: "Genişletilmiş ekran", mirrorBuiltInDisplay: "Yerleşik ekran için yansıt", failure: "Ekran modu değiştirilemedi.")
        case .ru: return .init(useAs: "Использовать как", extendedDisplay: "Расширенный дисплей", mirrorBuiltInDisplay: "Зеркалировать встроенный дисплей", failure: "Не удалось изменить режим дисплея.")
        case .es: return .init(useAs: "Usar como", extendedDisplay: "Pantalla extendida", mirrorBuiltInDisplay: "Duplicar pantalla integrada", failure: "No se pudo cambiar el modo de pantalla.")
        case .ca: return .init(useAs: "Utilitzar com", extendedDisplay: "Pantalla ampliada", mirrorBuiltInDisplay: "Duplicar la pantalla integrada", failure: "No s’ha pogut canviar el mode de pantalla.")
        case .sk: return .init(useAs: "Použiť ako", extendedDisplay: "Rozšírený displej", mirrorBuiltInDisplay: "Zrkadliť vstavaný displej", failure: "Nepodarilo sa zmeniť režim displeja.")
        case .cs: return .init(useAs: "Použít jako", extendedDisplay: "Rozšířený displej", mirrorBuiltInDisplay: "Zrcadlit vestavěný displej", failure: "Režim displeje se nepodařilo změnit.")
        case .de: return .init(useAs: "Verwenden als", extendedDisplay: "Erweiterte Anzeige", mirrorBuiltInDisplay: "Integriertes Display spiegeln", failure: "Der Anzeigemodus konnte nicht geändert werden.")
        case .fr: return .init(useAs: "Utiliser comme", extendedDisplay: "Écran étendu", mirrorBuiltInDisplay: "Dupliquer l’écran intégré", failure: "Impossible de modifier le mode d’écran.")
        case .it: return .init(useAs: "Usa come", extendedDisplay: "Schermo esteso", mirrorBuiltInDisplay: "Duplica schermo integrato", failure: "Impossibile cambiare la modalità schermo.")
        case .ja: return .init(useAs: "用途", extendedDisplay: "拡張ディスプレイ", mirrorBuiltInDisplay: "内蔵ディスプレイをミラーリング", failure: "ディスプレイモードを変更できませんでした。")
        case .ko: return .init(useAs: "사용 용도", extendedDisplay: "확장 디스플레이", mirrorBuiltInDisplay: "내장 디스플레이 미러링", failure: "디스플레이 모드를 변경할 수 없습니다.")
        case .uk: return .init(useAs: "Використовувати як", extendedDisplay: "Розширений дисплей", mirrorBuiltInDisplay: "Дзеркалити вбудований дисплей", failure: "Не вдалося змінити режим дисплея.")
        case .zhHans: return .init(useAs: "用作", extendedDisplay: "扩展显示器", mirrorBuiltInDisplay: "镜像内置显示器", failure: "无法更改显示器模式。")
        case .zhTW: return .init(useAs: "用作", extendedDisplay: "延伸顯示器", mirrorBuiltInDisplay: "鏡像內建顯示器", failure: "無法更改顯示器模式。")
        case .zhHK: return .init(useAs: "用作", extendedDisplay: "延伸顯示器", mirrorBuiltInDisplay: "鏡像內建顯示器", failure: "無法更改顯示器模式。")
        }
    }
}
