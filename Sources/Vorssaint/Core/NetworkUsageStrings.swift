// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Text for the Network card's daily usage block.
struct NetworkUsageStrings {
    let title: String
    let today: String
    let last7Days: String
    let last30Days: String
    let footnote: String
    let reset: String
    let resetQuestion: String
    let downloadIncomplete: String

    static func current(_ language: AppLanguage) -> NetworkUsageStrings {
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
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }

    static let enUS = NetworkUsageStrings(
        title: "Data usage",
        today: "Today",
        last7Days: "Last 7 days",
        last30Days: "Last 30 days",
        footnote: "Counted while the app runs",
        reset: "Reset",
        resetQuestion: "Clear all recorded data usage?",
        downloadIncomplete: "≥ Download could not be fully measured on some days.")

    static let ptBR = NetworkUsageStrings(
        title: "Uso de dados",
        today: "Hoje",
        last7Days: "Últimos 7 dias",
        last30Days: "Últimos 30 dias",
        footnote: "Contado enquanto o app está aberto",
        reset: "Redefinir",
        resetQuestion: "Apagar todo o uso de dados registrado?",
        downloadIncomplete: "≥ Não foi possível medir todo o download em alguns dias.")

    static let tr = NetworkUsageStrings(
        title: "Veri kullanımı",
        today: "Bugün",
        last7Days: "Son 7 gün",
        last30Days: "Son 30 gün",
        footnote: "Uygulama çalışırken sayılır",
        reset: "Sıfırla",
        resetQuestion: "Kaydedilen tüm veri kullanımı silinsin mi?",
        downloadIncomplete: "≥ Bazı günlerde indirme tam olarak ölçülemedi.")

    static let ru = NetworkUsageStrings(
        title: "Использование данных",
        today: "Сегодня",
        last7Days: "Последние 7 дней",
        last30Days: "Последние 30 дней",
        footnote: "Учитывается, пока приложение запущено",
        reset: "Сбросить",
        resetQuestion: "Удалить всю записанную статистику трафика?",
        downloadIncomplete: "≥ В некоторые дни загрузку не удалось измерить полностью.")

    static let es = NetworkUsageStrings(
        title: "Uso de datos",
        today: "Hoy",
        last7Days: "Últimos 7 días",
        last30Days: "Últimos 30 días",
        footnote: "Se cuenta mientras la app está abierta",
        reset: "Restablecer",
        resetQuestion: "¿Borrar todo el uso de datos registrado?",
        downloadIncomplete: "≥ Algunos días no se pudo medir toda la descarga.")

    static let sk = NetworkUsageStrings(
        title: "Spotreba dát",
        today: "Dnes",
        last7Days: "Posledných 7 dní",
        last30Days: "Posledných 30 dní",
        footnote: "Počíta sa, kým je aplikácia spustená",
        reset: "Vynulovať",
        resetQuestion: "Vymazať celú zaznamenanú spotrebu dát?",
        downloadIncomplete: "≥ V niektoré dni sa sťahovanie nepodarilo úplne zmerať.")

    static let de = NetworkUsageStrings(
        title: "Datennutzung",
        today: "Heute",
        last7Days: "Letzte 7 Tage",
        last30Days: "Letzte 30 Tage",
        footnote: "Gezählt, solange die App läuft",
        reset: "Zurücksetzen",
        resetQuestion: "Gesamte aufgezeichnete Datennutzung löschen?",
        downloadIncomplete: "≥ An manchen Tagen konnte der Download nicht vollständig gemessen werden.")

    static let fr = NetworkUsageStrings(
        title: "Consommation de données",
        today: "Aujourd’hui",
        last7Days: "7 derniers jours",
        last30Days: "30 derniers jours",
        footnote: "Comptée pendant que l’app est ouverte",
        reset: "Réinitialiser",
        resetQuestion: "Effacer toute la consommation de données enregistrée\u{202F}?",
        downloadIncomplete: "≥ Certains jours, le téléchargement n’a pas pu être entièrement mesuré.")

    static let it = NetworkUsageStrings(
        title: "Utilizzo dati",
        today: "Oggi",
        last7Days: "Ultimi 7 giorni",
        last30Days: "Ultimi 30 giorni",
        footnote: "Conteggiato mentre l’app è in esecuzione",
        reset: "Azzera",
        resetQuestion: "Cancellare tutto l’utilizzo dati registrato?",
        downloadIncomplete: "≥ In alcuni giorni non è stato possibile misurare completamente il download.")

    static let ja = NetworkUsageStrings(
        title: "データ使用量",
        today: "今日",
        last7Days: "過去7日間",
        last30Days: "過去30日間",
        footnote: "アプリの実行中に計測",
        reset: "リセット",
        resetQuestion: "記録されたデータ使用量をすべて消去しますか？",
        downloadIncomplete: "≥ 一部の日はダウンロード量を完全には計測できませんでした。")

    static let ko = NetworkUsageStrings(
        title: "데이터 사용량",
        today: "오늘",
        last7Days: "최근 7일",
        last30Days: "최근 30일",
        footnote: "앱이 실행 중일 때 집계",
        reset: "재설정",
        resetQuestion: "기록된 데이터 사용량을 모두 지우시겠습니까?",
        downloadIncomplete: "≥ 일부 날짜는 다운로드를 완전히 측정하지 못했습니다.")

    static let uk = NetworkUsageStrings(
        title: "Використання даних",
        today: "Сьогодні",
        last7Days: "Останні 7 днів",
        last30Days: "Останні 30 днів",
        footnote: "Враховується, поки програма запущена",
        reset: "Скинути",
        resetQuestion: "Видалити всю записану статистику трафіку?",
        downloadIncomplete: "≥ У деякі дні завантаження не вдалося виміряти повністю.")

    static let zhHans = NetworkUsageStrings(
        title: "数据用量",
        today: "今天",
        last7Days: "最近 7 天",
        last30Days: "最近 30 天",
        footnote: "仅在 App 运行时统计",
        reset: "重置",
        resetQuestion: "清除所有已记录的数据用量？",
        downloadIncomplete: "≥ 部分日期的下载量未能完整测量。")

    static let zhTW = NetworkUsageStrings(
        title: "資料用量",
        today: "今天",
        last7Days: "過去 7 天",
        last30Days: "過去 30 天",
        footnote: "僅在 App 執行時統計",
        reset: "重設",
        resetQuestion: "要清除所有已記錄的資料用量嗎？",
        downloadIncomplete: "≥ 部分日期的下載量無法完整測量。")

    static let zhHK = NetworkUsageStrings(
        title: "數據用量",
        today: "今日",
        last7Days: "過去 7 日",
        last30Days: "過去 30 日",
        footnote: "只在 App 運行時統計",
        reset: "重設",
        resetQuestion: "要清除所有已記錄的數據用量嗎？",
        downloadIncomplete: "≥ 部分日子的下載量未能完整量度。")
}
