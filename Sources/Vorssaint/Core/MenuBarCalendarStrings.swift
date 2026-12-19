// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MenuBarCalendarStrings {
    let title: String
    let description: String
    let islandCalendar: String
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
    let twoLine: String
    let custom: String
    let enable: String
    let layout: String
    let row1: String
    let row2: String
    let weekday: String
    let nextEvent: String
    let iconStyle: String
    let iconPlain: String
    let alignment: String
    let alignLeft: String
    let alignCenter: String
    let alignRight: String
}

extension FeatureStrings {
    static func menuBarCalendar(_ language: AppLanguage) -> MenuBarCalendarStrings {
        switch language {
        case .enUS: return MenuBarCalendarStrings(
            title: "Menu Bar Calendar",
            description: "Show the date, time, or your next appointment in the menu bar. Click it for a full calendar with events.",
            islandCalendar: "Dynamic Island calendar",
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
            twoLine: "Two lines",
            custom: "Custom", enable: "Show in Menu Bar", layout: "Custom layout", row1: "Row 1", row2: "Row 2", weekday: "Weekday", nextEvent: "Next event", iconStyle: "Calendar icon", iconPlain: "Plain calendar", alignment: "Alignment", alignLeft: "Left", alignCenter: "Center", alignRight: "Right")
        case .nl: return MenuBarCalendarStrings(
            title: "Menubalkkalender",
            description: "Toon de datum, tijd of uw volgende afspraak in de menubalk. Klik erop voor een volledige kalender met afspraken.",
            islandCalendar: "Dynamic Island-kalender",
            display: "Menubalk",
            format: "Weergave",
            customFormat: "Aangepast formaat",
            formatHint: "Gebruikt Unicode-datumnotaties, zoals EEE d MMM HH:mm.",
            showSeconds: "Seconden tonen",
            showNextEvent: "Volgende afspraak tonen",
            showIcon: "Kalenderpictogram tonen",
            weekNumbers: "Weeknummers",
            preview: "Voorbeeld",
            time: "Tijd",
            date: "Datum",
            dateAndTime: "Datum en tijd",
            weekdayDate: "Weekdag en datum",
            weekdayDateAndTime: "Weekdag, datum en tijd",
            twoLine: "Twee regels",
            custom: "Aangepast", enable: "Toon in menubalk", layout: "Aangepaste indeling", row1: "Rij 1", row2: "Rij 2", weekday: "Weekdag", nextEvent: "Volgende afspraak", iconStyle: "Kalenderpictogram", iconPlain: "Eenvoudige kalender", alignment: "Uitlijning", alignLeft: "Links", alignCenter: "Gecentreerd", alignRight: "Rechts")
        case .ptBR: return MenuBarCalendarStrings(
            title: "Calendário na Barra de Menus",
            description: "Mostre a data, a hora ou o próximo compromisso na barra de menus. Clique para abrir um calendário completo com eventos.",
            islandCalendar: "Calendário da Dynamic Island",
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
            twoLine: "Duas linhas",
            custom: "Personalizado", enable: "Mostrar na Barra de Menus", layout: "Layout personalizado", row1: "Linha 1", row2: "Linha 2", weekday: "Dia da semana", nextEvent: "Próximo evento", iconStyle: "Ícone de calendário", iconPlain: "Calendário simples", alignment: "Alinhamento", alignLeft: "Esquerda", alignCenter: "Centro", alignRight: "Direita")
        case .tr: return MenuBarCalendarStrings(
            title: "Menü Çubuğu Takvimi",
            description: "Tarihi, saati veya sonraki randevunuzu menü çubuğunda gösterin. Etkinliklerle dolu tam takvimi açmak için tıklayın.",
            islandCalendar: "Dynamic Island takvimi",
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
            twoLine: "İki satır",
            custom: "Özel", enable: "Menü Çubuğunda Göster", layout: "Özel yerleşim", row1: "1. satır", row2: "2. satır", weekday: "Haftanın günü", nextEvent: "Sonraki etkinlik", iconStyle: "Takvim simgesi", iconPlain: "Düz takvim", alignment: "Hizalama", alignLeft: "Sol", alignCenter: "Orta", alignRight: "Sağ")
        case .ru: return MenuBarCalendarStrings(
            title: "Календарь в строке меню",
            description: "Показывайте дату, время или следующую встречу в строке меню. Нажмите, чтобы открыть полный календарь с событиями.",
            islandCalendar: "Календарь Dynamic Island",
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
            twoLine: "Две строки",
            custom: "Другой", enable: "Показывать в строке меню", layout: "Своя раскладка", row1: "Строка 1", row2: "Строка 2", weekday: "День недели", nextEvent: "Следующее событие", iconStyle: "Значок календаря", iconPlain: "Обычный календарь", alignment: "Выравнивание", alignLeft: "Слева", alignCenter: "По центру", alignRight: "Справа")
        case .es: return MenuBarCalendarStrings(
            title: "Calendario en la barra de menús",
            description: "Muestra la fecha, la hora o tu próxima cita en la barra de menús. Haz clic para abrir un calendario completo con eventos.",
            islandCalendar: "Calendario de Dynamic Island",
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
            twoLine: "Dos líneas",
            custom: "Personalizado", enable: "Mostrar en la barra de menús", layout: "Diseño personalizado", row1: "Fila 1", row2: "Fila 2", weekday: "Día de la semana", nextEvent: "Próximo evento", iconStyle: "Icono del calendario", iconPlain: "Calendario simple", alignment: "Alineación", alignLeft: "Izquierda", alignCenter: "Centro", alignRight: "Derecha")
        case .sk: return MenuBarCalendarStrings(
            title: "Kalendár v paneli ponúk",
            description: "Zobrazte dátum, čas alebo najbližšiu udalosť v paneli ponúk. Kliknutím otvoríte celý kalendár s udalosťami.",
            islandCalendar: "Kalendár Dynamic Island",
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
            twoLine: "Dva riadky",
            custom: "Vlastný", enable: "Zobraziť v paneli ponúk", layout: "Vlastné rozloženie", row1: "Riadok 1", row2: "Riadok 2", weekday: "Deň v týždni", nextEvent: "Ďalšia udalosť", iconStyle: "Ikona kalendára", iconPlain: "Jednoduchý kalendár", alignment: "Zarovnanie", alignLeft: "Vľavo", alignCenter: "Na stred", alignRight: "Vpravo")
        case .cs: return MenuBarCalendarStrings(
            title: "Kalendář v panelu nabídek",
            description: "Zobrazujte datum, čas nebo další schůzku v panelu nabídek. Kliknutím otevřete celý kalendář s událostmi.",
            islandCalendar: "Kalendář Dynamic Island",
            display: "Panel nabídek",
            format: "Zobrazení",
            customFormat: "Vlastní formát",
            formatHint: "Používá vzory data Unicode, například EEE d MMM HH:mm.",
            showSeconds: "Zobrazit sekundy",
            showNextEvent: "Zobrazit další schůzku",
            showIcon: "Zobrazit ikonu kalendáře",
            weekNumbers: "Čísla týdnů",
            preview: "Náhled",
            time: "Čas",
            date: "Datum",
            dateAndTime: "Datum a čas",
            weekdayDate: "Den v týdnu a datum",
            weekdayDateAndTime: "Den v týdnu, datum a čas",
            twoLine: "Dva řádky",
            custom: "Vlastní", enable: "Zobrazit v panelu nabídek", layout: "Vlastní uspořádání", row1: "Řádek 1", row2: "Řádek 2", weekday: "Den v týdnu", nextEvent: "Další událost", iconStyle: "Ikona kalendáře", iconPlain: "Jednoduchý kalendář", alignment: "Zarovnání", alignLeft: "Vlevo", alignCenter: "Na střed", alignRight: "Vpravo")
        case .de: return MenuBarCalendarStrings(
            title: "Kalender in der Menüleiste",
            description: "Zeigen Sie Datum, Uhrzeit oder den nächsten Termin in der Menüleiste. Klicken Sie für einen vollständigen Kalender mit Terminen.",
            islandCalendar: "Kalender der Dynamic Island",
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
            twoLine: "Zwei Zeilen",
            custom: "Benutzerdefiniert", enable: "In der Menüleiste anzeigen", layout: "Eigenes Layout", row1: "Zeile 1", row2: "Zeile 2", weekday: "Wochentag", nextEvent: "Nächstes Ereignis", iconStyle: "Kalendersymbol", iconPlain: "Einfacher Kalender", alignment: "Ausrichtung", alignLeft: "Links", alignCenter: "Zentriert", alignRight: "Rechts")
        case .fr: return MenuBarCalendarStrings(
            title: "Calendrier dans la barre des menus",
            description: "Affichez la date, l’heure ou votre prochain rendez-vous dans la barre des menus. Cliquez pour ouvrir un calendrier complet avec les événements.",
            islandCalendar: "Calendrier de Dynamic Island",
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
            twoLine: "Deux lignes",
            custom: "Personnalisé", enable: "Afficher dans la barre des menus", layout: "Disposition personnalisée", row1: "Ligne 1", row2: "Ligne 2", weekday: "Jour de la semaine", nextEvent: "Événement suivant", iconStyle: "Icône de calendrier", iconPlain: "Calendrier simple", alignment: "Alignement", alignLeft: "Gauche", alignCenter: "Centré", alignRight: "Droite")
        case .it: return MenuBarCalendarStrings(
            title: "Calendario nella barra dei menu",
            description: "Mostra la data, l’ora o il prossimo appuntamento nella barra dei menu. Fai clic per aprire un calendario completo con gli eventi.",
            islandCalendar: "Calendario di Dynamic Island",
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
            twoLine: "Due righe",
            custom: "Personalizzato", enable: "Mostra nella barra dei menu", layout: "Layout personalizzato", row1: "Riga 1", row2: "Riga 2", weekday: "Giorno della settimana", nextEvent: "Prossimo evento", iconStyle: "Icona del calendario", iconPlain: "Calendario semplice", alignment: "Allineamento", alignLeft: "Sinistra", alignCenter: "Al centro", alignRight: "Destra")
        case .ja: return MenuBarCalendarStrings(
            title: "メニューバーカレンダー",
            description: "日付、時刻、次の予定をメニューバーに表示します。クリックすると、予定付きのカレンダーが開きます。",
            islandCalendar: "Dynamic Islandのカレンダー",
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
            twoLine: "2行",
            custom: "カスタム", enable: "メニューバーに表示", layout: "カスタムレイアウト", row1: "行 1", row2: "行 2", weekday: "曜日", nextEvent: "次の予定", iconStyle: "カレンダーアイコン", iconPlain: "シンプルなカレンダー", alignment: "配置", alignLeft: "左", alignCenter: "中央", alignRight: "右")
        case .ko: return MenuBarCalendarStrings(
            title: "메뉴 막대 캘린더",
            description: "메뉴 막대에 날짜, 시간 또는 다음 일정을 표시합니다. 클릭하면 일정이 있는 전체 캘린더가 열립니다.",
            islandCalendar: "Dynamic Island 캘린더",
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
            twoLine: "2줄",
            custom: "사용자 설정", enable: "메뉴 막대에 표시", layout: "사용자 설정 레이아웃", row1: "행 1", row2: "행 2", weekday: "요일", nextEvent: "다음 일정", iconStyle: "캘린더 아이콘", iconPlain: "간단한 캘린더", alignment: "정렬", alignLeft: "왼쪽", alignCenter: "가운데", alignRight: "오른쪽")
        case .zhHans: return MenuBarCalendarStrings(
            title: "菜单栏日历",
            description: "在菜单栏中显示日期、时间或下一个日程。点按可打开包含事件的完整日历。",
            islandCalendar: "灵动岛日历",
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
            twoLine: "两行",
            custom: "自定义", enable: "在菜单栏中显示", layout: "自定义布局", row1: "第 1 行", row2: "第 2 行", weekday: "星期", nextEvent: "下一个日程", iconStyle: "日历图标", iconPlain: "简洁日历", alignment: "对齐方式", alignLeft: "左对齐", alignCenter: "居中", alignRight: "右对齐")
        case .zhTW: return MenuBarCalendarStrings(
            title: "選單列行事曆",
            description: "在選單列顯示日期、時間或下一個行程。按一下即可打開包含行程的完整行事曆。",
            islandCalendar: "動態島行事曆",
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
            twoLine: "兩行",
            custom: "自訂", enable: "在選單列中顯示", layout: "自訂版面", row1: "第 1 列", row2: "第 2 列", weekday: "星期", nextEvent: "下一個行程", iconStyle: "行事曆圖示", iconPlain: "簡潔行事曆", alignment: "對齊方式", alignLeft: "靠左", alignCenter: "置中", alignRight: "靠右")
        case .zhHK: return MenuBarCalendarStrings(
            title: "選單列日曆",
            description: "在選單列顯示日期、時間或下一個日程。按一下即可打開包含日程的完整日曆。",
            islandCalendar: "動態島日曆",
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
            twoLine: "兩行",
            custom: "自訂", enable: "在選單列中顯示", layout: "自訂版面", row1: "第 1 行", row2: "第 2 行", weekday: "星期", nextEvent: "下一個行程", iconStyle: "日曆圖示", iconPlain: "簡潔日曆", alignment: "對齊方式", alignLeft: "靠左", alignCenter: "置中", alignRight: "靠右")
        case .uk: return MenuBarCalendarStrings(
            title: "Календар у рядку меню",
            description: "Показуйте дату, час або наступну подію в рядку меню. Натисніть, щоб відкрити повний календар із подіями.",
            islandCalendar: "Календар Dynamic Island",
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
            twoLine: "Два рядки",
            custom: "Власний", enable: "Показувати в рядку меню", layout: "Власне компонування", row1: "Рядок 1", row2: "Рядок 2", weekday: "День тижня", nextEvent: "Наступна подія", iconStyle: "Значок календаря", iconPlain: "Звичайний календар", alignment: "Вирівнювання", alignLeft: "Ліворуч", alignCenter: "По центру", alignRight: "Праворуч")
        case .ca: return MenuBarCalendarStrings(
            title: "Calendari a la barra de menús",
            description: "Mostra la data, l’hora o la propera cita a la barra de menús. Fes clic per obrir un calendari complet amb esdeveniments.",
            islandCalendar: "Calendari de Dynamic Island",
            display: "Barra de menús",
            format: "Visualització",
            customFormat: "Format personalitzat",
            formatHint: "Utilitza patrons de data Unicode, com ara EEE d MMM HH:mm.",
            showSeconds: "Mostra els segons",
            showNextEvent: "Mostra la propera cita",
            showIcon: "Mostra la icona del calendari",
            weekNumbers: "Números de setmana",
            preview: "Previsualització",
            time: "Hora",
            date: "Data",
            dateAndTime: "Data i hora",
            weekdayDate: "Dia de la setmana i data",
            weekdayDateAndTime: "Dia de la setmana, data i hora",
            twoLine: "Dues línies",
            custom: "Personalitzat", enable: "Mostra a la barra de menús", layout: "Disposició personalitzada", row1: "Fila 1", row2: "Fila 2", weekday: "Dia de la setmana", nextEvent: "Proper esdeveniment", iconStyle: "Icona del calendari", iconPlain: "Calendari senzill", alignment: "Alineació", alignLeft: "Esquerra", alignCenter: "Centrat", alignRight: "Dreta")
        }
    }
}
