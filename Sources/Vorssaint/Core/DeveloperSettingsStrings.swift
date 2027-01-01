// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the Developer section of the Advanced page (Developer builds
/// only). Same contract as the other FeatureStrings structs: memberwise init
/// in declaration order, one static per language, all in this file.
struct DeveloperSettingsFeatureStrings {
    let title: String
    let commit: String
    let bundle: String
    let preferences: String
    let betaToggle: String
    let betaFootnote: String
}

extension FeatureStrings {
    static func developerSettings(_ language: AppLanguage) -> DeveloperSettingsFeatureStrings {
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
        }
    }
}

extension DeveloperSettingsFeatureStrings {
    static let enUS = DeveloperSettingsFeatureStrings(
        title: "Developer",
        commit: "Commit",
        bundle: "Bundle identifier",
        preferences: "Preferences domain",
        betaToggle: "Show beta badge",
        betaFootnote: "Only affects this Developer build."
    )

    static let nl = DeveloperSettingsFeatureStrings(
        title: "Ontwikkelaar",
        commit: "Commit",
        bundle: "Bundel-ID",
        preferences: "Voorkeurendomein",
        betaToggle: "Toon bètabadge",
        betaFootnote: "Heeft alleen effect op deze ontwikkelaarsversie."
    )

    static let ptBR = DeveloperSettingsFeatureStrings(
        title: "Desenvolvedor",
        commit: "Commit",
        bundle: "Identificador do pacote",
        preferences: "Domínio das preferências",
        betaToggle: "Mostrar selo beta",
        betaFootnote: "Afeta apenas esta versão de desenvolvedor."
    )

    static let tr = DeveloperSettingsFeatureStrings(
        title: "Geliştirici",
        commit: "Commit",
        bundle: "Paket kimliği",
        preferences: "Tercih alanı",
        betaToggle: "Beta rozetini göster",
        betaFootnote: "Yalnızca bu geliştirici sürümünü etkiler."
    )

    static let ru = DeveloperSettingsFeatureStrings(
        title: "Разработчик",
        commit: "Коммит",
        bundle: "Идентификатор пакета",
        preferences: "Домен настроек",
        betaToggle: "Показывать значок бета-версии",
        betaFootnote: "Влияет только на эту сборку для разработчиков."
    )

    static let es = DeveloperSettingsFeatureStrings(
        title: "Desarrollador",
        commit: "Commit",
        bundle: "Identificador del paquete",
        preferences: "Dominio de preferencias",
        betaToggle: "Mostrar insignia beta",
        betaFootnote: "Solo afecta a esta versión para desarrolladores."
    )

    static let ca = DeveloperSettingsFeatureStrings(
        title: "Desenvolupador",
        commit: "Commit",
        bundle: "Identificador del paquet",
        preferences: "Domini de preferències",
        betaToggle: "Mostra la insígnia beta",
        betaFootnote: "Només afecta aquesta versió per a desenvolupadors."
    )

    static let sk = DeveloperSettingsFeatureStrings(
        title: "Vývojár",
        commit: "Commit",
        bundle: "Identifikátor balíka",
        preferences: "Doména predvolieb",
        betaToggle: "Zobraziť odznak beta",
        betaFootnote: "Ovplyvňuje iba túto vývojársku verziu."
    )

    static let cs = DeveloperSettingsFeatureStrings(
        title: "Vývojář",
        commit: "Commit",
        bundle: "Identifikátor balíčku",
        preferences: "Doména předvoleb",
        betaToggle: "Zobrazit odznak beta",
        betaFootnote: "Ovlivňuje pouze tuto vývojářskou verzi."
    )

    static let de = DeveloperSettingsFeatureStrings(
        title: "Entwickler",
        commit: "Commit",
        bundle: "Bundle-ID",
        preferences: "Einstellungsdomain",
        betaToggle: "Beta-Kennzeichnung anzeigen",
        betaFootnote: "Wirkt sich nur auf diese Entwicklerversion aus."
    )

    static let fr = DeveloperSettingsFeatureStrings(
        title: "Développeur",
        commit: "Commit",
        bundle: "Identifiant du bundle",
        preferences: "Domaine des préférences",
        betaToggle: "Afficher le badge bêta",
        betaFootnote: "Ne concerne que cette version développeur."
    )

    static let it = DeveloperSettingsFeatureStrings(
        title: "Sviluppatore",
        commit: "Commit",
        bundle: "Identificatore del bundle",
        preferences: "Dominio delle preferenze",
        betaToggle: "Mostra badge beta",
        betaFootnote: "Ha effetto solo su questa versione per sviluppatori."
    )

    static let ja = DeveloperSettingsFeatureStrings(
        title: "デベロッパ",
        commit: "コミット",
        bundle: "バンドルID",
        preferences: "環境設定ドメイン",
        betaToggle: "ベータバッジを表示",
        betaFootnote: "このデベロッパビルドにのみ影響します。"
    )

    static let ko = DeveloperSettingsFeatureStrings(
        title: "개발자",
        commit: "커밋",
        bundle: "번들 식별자",
        preferences: "환경설정 도메인",
        betaToggle: "베타 배지 표시",
        betaFootnote: "이 개발자 빌드에만 적용됩니다."
    )

    static let zhHans = DeveloperSettingsFeatureStrings(
        title: "开发者",
        commit: "提交",
        bundle: "包标识符",
        preferences: "偏好设置域",
        betaToggle: "显示 Beta 标记",
        betaFootnote: "仅影响此开发者版本。"
    )

    static let zhTW = DeveloperSettingsFeatureStrings(
        title: "開發者",
        commit: "提交",
        bundle: "套件識別碼",
        preferences: "偏好設定網域",
        betaToggle: "顯示 Beta 標記",
        betaFootnote: "僅影響此開發者版本。"
    )

    static let zhHK = DeveloperSettingsFeatureStrings(
        title: "開發者",
        commit: "提交",
        bundle: "套件識別碼",
        preferences: "偏好設定網域",
        betaToggle: "顯示 Beta 標記",
        betaFootnote: "只影響此開發者版本。"
    )

    static let uk = DeveloperSettingsFeatureStrings(
        title: "Розробник",
        commit: "Коміт",
        bundle: "Ідентифікатор пакета",
        preferences: "Домен налаштувань",
        betaToggle: "Показувати значок бета-версії",
        betaFootnote: "Впливає лише на цю збірку для розробників."
    )
}
