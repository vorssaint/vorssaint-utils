// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct AgentActivitySourceStrings {
    let localLogs: String
    let profile: String
    let unavailable: String

    // Language identifiers let this feature ship before or after a new app language.
    static let supportedCodes = Set(table.keys)

    static func localized(_ language: AppLanguage) -> Self {
        table[language.rawValue] ?? english
    }

    private static let english = AgentActivitySourceStrings(localLogs: "Local logs", profile: "ChatGPT Profile",
        unavailable: "Could not load profile activity.")

    private static let table: [String: AgentActivitySourceStrings] = [
        "en-US": english,
        "nl": .init(localLogs: "Lokale logboeken", profile: "ChatGPT-profiel",
            unavailable: "De profielactiviteit is niet beschikbaar."),
        "be": .init(localLogs: "Лакальныя журналы", profile: "Профіль ChatGPT",
            unavailable: "Не ўдалося загрузіць актыўнасць профілю."),
        "uk": .init(localLogs: "Локальні журнали", profile: "Профіль ChatGPT",
            unavailable: "Не вдалося завантажити активність профілю."),
        "pt-BR": .init(localLogs: "Registros locais", profile: "Perfil do ChatGPT",
            unavailable: "Não foi possível carregar a atividade do perfil."),
        "es": .init(localLogs: "Registros locales", profile: "Perfil de ChatGPT",
            unavailable: "No se pudo cargar la actividad del perfil."),
        "ca": .init(localLogs: "Registres locals", profile: "Perfil del ChatGPT",
            unavailable: "No s’ha pogut carregar l’activitat del perfil."),
        "sk": .init(localLogs: "Miestne denníky", profile: "Profil ChatGPT",
            unavailable: "Aktivitu profilu sa nepodarilo načítať."),
        "cs": .init(localLogs: "Místní protokoly", profile: "Profil ChatGPT",
            unavailable: "Aktivitu profilu se nepodařilo načíst."),
        "de": .init(localLogs: "Lokale Protokolle", profile: "ChatGPT-Profil",
            unavailable: "Die Profilaktivität konnte nicht geladen werden."),
        "fr": .init(localLogs: "Journaux locaux", profile: "Profil ChatGPT",
            unavailable: "Impossible de charger l’activité du profil."),
        "it": .init(localLogs: "Registri locali", profile: "Profilo ChatGPT",
            unavailable: "Impossibile caricare l’attività del profilo."),
        "ru": .init(localLogs: "Локальные журналы", profile: "Профиль ChatGPT",
            unavailable: "Не удалось загрузить активность профиля."),
        "tr": .init(localLogs: "Yerel günlükler", profile: "ChatGPT profili",
            unavailable: "Profil etkinliği yüklenemedi."),
        "ja": .init(localLogs: "ローカルログ", profile: "ChatGPT プロフィール",
            unavailable: "プロフィールのアクティビティを読み込めませんでした。"),
        "ko": .init(localLogs: "로컬 로그", profile: "ChatGPT 프로필",
            unavailable: "프로필 활동을 불러올 수 없습니다."),
        "zh-Hans": .init(localLogs: "本地日志", profile: "ChatGPT 个人资料",
            unavailable: "无法加载个人资料活动。"),
        "zh-TW": .init(localLogs: "本機記錄", profile: "ChatGPT 個人資料",
            unavailable: "無法載入個人資料活動。"),
        "zh-HK": .init(localLogs: "本機記錄", profile: "ChatGPT 個人資料",
            unavailable: "無法載入個人資料活動。"),
    ]
}
