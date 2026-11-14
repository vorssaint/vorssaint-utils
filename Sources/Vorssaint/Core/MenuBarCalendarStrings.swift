// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MenuBarCalendarStrings {
    let title: String
    let description: String
    let display: String
    let format: String
    let customFormat: String
    let formatHint: String
    let showSeconds: String
    let showNextEvent: String
    let showIcon: String
    let weekNumbers: String
    let preview: String
    let time: String
    let date: String
    let dateAndTime: String
    let weekdayDate: String
    let weekdayDateAndTime: String
    let custom: String
}

extension FeatureStrings {
    static func menuBarCalendar(_ language: AppLanguage) -> MenuBarCalendarStrings {
        switch language {
        case .enUS: return MenuBarCalendarStrings(
            title: "Menu Bar Calendar",
            description: "Show the date, time, or your next appointment in the menu bar. Click it for a full calendar with events.",
            display: "Menu Bar",
            format: "Display",
            customFormat: "Custom format",
            formatHint: "Uses Unicode date patterns, such as EEE d MMM HH:mm.",
            showSeconds: "Show seconds",
            showNextEvent: "Show next event",
            showIcon: "Show calendar icon",
            weekNumbers: "Week numbers",
            preview: "Preview",
            time: "Time",
            date: "Date",
            dateAndTime: "Date and time",
            weekdayDate: "Weekday and date",
            weekdayDateAndTime: "Weekday, date and time",
            custom: "Custom")
        case .ptBR: return MenuBarCalendarStrings(
            title: "Calendário na Barra de Menus",
            description: "Mostre a data, a hora ou o próximo compromisso na barra de menus. Clique para abrir um calendário completo com eventos.",
            display: "Barra de Menus",
            format: "Exibição",
            customFormat: "Formato personalizado",
            formatHint: "Usa padrões de data Unicode, como EEE d MMM HH:mm.",
            showSeconds: "Mostrar segundos",
            showNextEvent: "Mostrar próximo evento",
            showIcon: "Mostrar ícone do calendário",
            weekNumbers: "Números das semanas",
            preview: "Prévia",
            time: "Hora",
            date: "Data",
            dateAndTime: "Data e hora",
            weekdayDate: "Dia da semana e data",
            weekdayDateAndTime: "Dia da semana, data e hora",
            custom: "Personalizado")
        case .tr: return MenuBarCalendarStrings(
            title: "Menü Çubuğu Takvimi",
            description: "Tarihi, saati veya sonraki randevunuzu menü çubuğunda gösterin. Etkinliklerle dolu tam takvimi açmak için tıklayın.",
            display: "Menü Çubuğu",
            format: "Görünüm",
            customFormat: "Özel biçim",
            formatHint: "EEE d MMM HH:mm gibi Unicode tarih kalıplarını kullanır.",
            showSeconds: "Saniyeleri göster",
            showNextEvent: "Sonraki etkinliği göster",
            showIcon: "Takvim simgesini göster",
            weekNumbers: "Hafta numaraları",
            preview: "Önizleme",
            time: "Saat",
            date: "Tarih",
            dateAndTime: "Tarih ve saat",
            weekdayDate: "Haftanın günü ve tarih",
            weekdayDateAndTime: "Haftanın günü, tarih ve saat",
            custom: "Özel")
        case .ru: return MenuBarCalendarStrings(
            title: "Календарь в строке меню",
            description: "Показывайте дату, время или следующую встречу в строке меню. Нажмите, чтобы открыть полный календарь с событиями.",
            display: "Строка меню",
            format: "Отображение",
            customFormat: "Свой формат",
            formatHint: "Использует шаблоны даты Unicode, например EEE d MMM HH:mm.",
            showSeconds: "Показывать секунды",
            showNextEvent: "Показывать следующее событие",
            showIcon: "Показывать значок календаря",
            weekNumbers: "Номера недель",
            preview: "Предпросмотр",
            time: "Время",
            date: "Дата",
            dateAndTime: "Дата и время",
            weekdayDate: "День недели и дата",
            weekdayDateAndTime: "День недели, дата и время",
            custom: "Другой")
        case .es: return MenuBarCalendarStrings(
            title: "Calendario en la barra de menús",
            description: "Muestra la fecha, la hora o tu próxima cita en la barra de menús. Haz clic para abrir un calendario completo con eventos.",
            display: "Barra de menús",
            format: "Visualización",
            customFormat: "Formato personalizado",
            formatHint: "Usa patrones de fecha Unicode, como EEE d MMM HH:mm.",
            showSeconds: "Mostrar segundos",
            showNextEvent: "Mostrar próximo evento",
            showIcon: "Mostrar icono del calendario",
            weekNumbers: "Números de semana",
            preview: "Vista previa",
            time: "Hora",
            date: "Fecha",
            dateAndTime: "Fecha y hora",
            weekdayDate: "Día de la semana y fecha",
            weekdayDateAndTime: "Día de la semana, fecha y hora",
            custom: "Personalizado")
        case .sk: return MenuBarCalendarStrings(
            title: "Kalendár v paneli ponúk",
            description: "Zobrazte dátum, čas alebo najbližšiu udalosť v paneli ponúk. Kliknutím otvoríte celý kalendár s udalosťami.",
            display: "Panel ponúk",
            format: "Zobrazenie",
            customFormat: "Vlastný formát",
            formatHint: "Používa vzory dátumu Unicode, napríklad EEE d MMM HH:mm.",
            showSeconds: "Zobraziť sekundy",
            showNextEvent: "Zobraziť najbližšiu udalosť",
            showIcon: "Zobraziť ikonu kalendára",
            weekNumbers: "Čísla týždňov",
            preview: "Ukážka",
            time: "Čas",
            date: "Dátum",
            dateAndTime: "Dátum a čas",
            weekdayDate: "Deň v týždni a dátum",
            weekdayDateAndTime: "Deň v týždni, dátum a čas",
            custom: "Vlastný")
        case .de: return MenuBarCalendarStrings(
            title: "Kalender in der Menüleiste",
            description: "Zeigen Sie Datum, Uhrzeit oder den nächsten Termin in der Menüleiste. Klicken Sie für einen vollständigen Kalender mit Terminen.",
            display: "Menüleiste",
            format: "Anzeige",
            customFormat: "Benutzerdefiniertes Format",
            formatHint: "Verwendet Unicode-Datumsmuster wie EEE d MMM HH:mm.",
            showSeconds: "Sekunden anzeigen",
            showNextEvent: "Nächsten Termin anzeigen",
            showIcon: "Kalendersymbol anzeigen",
            weekNumbers: "Kalenderwochen",
            preview: "Vorschau",
            time: "Uhrzeit",
            date: "Datum",
            dateAndTime: "Datum und Uhrzeit",
            weekdayDate: "Wochentag und Datum",
            weekdayDateAndTime: "Wochentag, Datum und Uhrzeit",
            custom: "Benutzerdefiniert")
        case .fr: return MenuBarCalendarStrings(
            title: "Calendrier dans la barre des menus",
            description: "Affichez la date, l’heure ou votre prochain rendez-vous dans la barre des menus. Cliquez pour ouvrir un calendrier complet avec les événements.",
            display: "Barre des menus",
            format: "Affichage",
            customFormat: "Format personnalisé",
            formatHint: "Utilise les modèles de date Unicode, par exemple EEE d MMM HH:mm.",
            showSeconds: "Afficher les secondes",
            showNextEvent: "Afficher le prochain événement",
            showIcon: "Afficher l’icône du calendrier",
            weekNumbers: "Numéros de semaine",
            preview: "Aperçu",
            time: "Heure",
            date: "Date",
            dateAndTime: "Date et heure",
            weekdayDate: "Jour et date",
            weekdayDateAndTime: "Jour, date et heure",
            custom: "Personnalisé")
        case .it: return MenuBarCalendarStrings(
            title: "Calendario nella barra dei menu",
            description: "Mostra la data, l’ora o il prossimo appuntamento nella barra dei menu. Fai clic per aprire un calendario completo con gli eventi.",
            display: "Barra dei menu",
            format: "Visualizzazione",
            customFormat: "Formato personalizzato",
            formatHint: "Usa i modelli di data Unicode, ad esempio EEE d MMM HH:mm.",
            showSeconds: "Mostra i secondi",
            showNextEvent: "Mostra il prossimo evento",
            showIcon: "Mostra l’icona del calendario",
            weekNumbers: "Numeri delle settimane",
            preview: "Anteprima",
            time: "Ora",
            date: "Data",
            dateAndTime: "Data e ora",
            weekdayDate: "Giorno e data",
            weekdayDateAndTime: "Giorno, data e ora",
            custom: "Personalizzato")
        case .ja: return MenuBarCalendarStrings(
            title: "メニューバーカレンダー",
            description: "日付、時刻、次の予定をメニューバーに表示します。クリックすると、予定付きのカレンダーが開きます。",
            display: "メニューバー",
            format: "表示",
            customFormat: "カスタム形式",
            formatHint: "EEE d MMM HH:mm などの Unicode 日付パターンを使用します。",
            showSeconds: "秒を表示",
            showNextEvent: "次の予定を表示",
            showIcon: "カレンダーアイコンを表示",
            weekNumbers: "週番号",
            preview: "プレビュー",
            time: "時刻",
            date: "日付",
            dateAndTime: "日付と時刻",
            weekdayDate: "曜日と日付",
            weekdayDateAndTime: "曜日、日付、時刻",
            custom: "カスタム")
        case .ko: return MenuBarCalendarStrings(
            title: "메뉴 막대 캘린더",
            description: "메뉴 막대에 날짜, 시간 또는 다음 일정을 표시합니다. 클릭하면 일정이 있는 전체 캘린더가 열립니다.",
            display: "메뉴 막대",
            format: "표시",
            customFormat: "사용자 설정 형식",
            formatHint: "EEE d MMM HH:mm 같은 Unicode 날짜 패턴을 사용합니다.",
            showSeconds: "초 표시",
            showNextEvent: "다음 일정 표시",
            showIcon: "캘린더 아이콘 표시",
            weekNumbers: "주 번호",
            preview: "미리 보기",
            time: "시간",
            date: "날짜",
            dateAndTime: "날짜 및 시간",
            weekdayDate: "요일 및 날짜",
            weekdayDateAndTime: "요일, 날짜 및 시간",
            custom: "사용자 설정")
        case .zhHans: return MenuBarCalendarStrings(
            title: "菜单栏日历",
            description: "在菜单栏中显示日期、时间或下一个日程。点按可打开包含事件的完整日历。",
            display: "菜单栏",
            format: "显示",
            customFormat: "自定义格式",
            formatHint: "使用 Unicode 日期格式，例如 EEE d MMM HH:mm。",
            showSeconds: "显示秒",
            showNextEvent: "显示下一个日程",
            showIcon: "显示日历图标",
            weekNumbers: "周数",
            preview: "预览",
            time: "时间",
            date: "日期",
            dateAndTime: "日期和时间",
            weekdayDate: "星期和日期",
            weekdayDateAndTime: "星期、日期和时间",
            custom: "自定义")
        case .zhTW: return MenuBarCalendarStrings(
            title: "選單列行事曆",
            description: "在選單列顯示日期、時間或下一個行程。按一下即可打開包含行程的完整行事曆。",
            display: "選單列",
            format: "顯示方式",
            customFormat: "自訂格式",
            formatHint: "使用 Unicode 日期格式，例如 EEE d MMM HH:mm。",
            showSeconds: "顯示秒數",
            showNextEvent: "顯示下一個行程",
            showIcon: "顯示行事曆圖示",
            weekNumbers: "週數",
            preview: "預覽",
            time: "時間",
            date: "日期",
            dateAndTime: "日期和時間",
            weekdayDate: "星期和日期",
            weekdayDateAndTime: "星期、日期和時間",
            custom: "自訂")
        case .zhHK: return MenuBarCalendarStrings(
            title: "選單列日曆",
            description: "在選單列顯示日期、時間或下一個日程。按一下即可打開包含日程的完整日曆。",
            display: "選單列",
            format: "顯示方式",
            customFormat: "自訂格式",
            formatHint: "使用 Unicode 日期格式，例如 EEE d MMM HH:mm。",
            showSeconds: "顯示秒數",
            showNextEvent: "顯示下一個日程",
            showIcon: "顯示日曆圖示",
            weekNumbers: "週數",
            preview: "預覽",
            time: "時間",
            date: "日期",
            dateAndTime: "日期和時間",
            weekdayDate: "星期和日期",
            weekdayDateAndTime: "星期、日期和時間",
            custom: "自訂")
        case .uk: return MenuBarCalendarStrings(
            title: "Календар у рядку меню",
            description: "Показуйте дату, час або наступну подію в рядку меню. Натисніть, щоб відкрити повний календар із подіями.",
            display: "Рядок меню",
            format: "Відображення",
            customFormat: "Власний формат",
            formatHint: "Використовує шаблони дати Unicode, наприклад EEE d MMM HH:mm.",
            showSeconds: "Показувати секунди",
            showNextEvent: "Показувати наступну подію",
            showIcon: "Показувати значок календаря",
            weekNumbers: "Номери тижнів",
            preview: "Попередній перегляд",
            time: "Час",
            date: "Дата",
            dateAndTime: "Дата й час",
            weekdayDate: "День тижня й дата",
            weekdayDateAndTime: "День тижня, дата й час",
            custom: "Власний")
        }
    }
}
