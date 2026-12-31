// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ClaudeAllTimeStrings {
    let toggle: String
    let caption: String
    let allTime: String
    let cacheReads: String
    let input: String
    let output: String
    let cacheWrites: String
    private let sinceFormat: String

    func since(_ date: String) -> String { String(format: sinceFormat, date) }

    static let supportedCodes = Set(table.keys)

    static func localized(_ language: AppLanguage) -> Self {
        table[language.rawValue] ?? english
    }

    private static let english = ClaudeAllTimeStrings(
        toggle: "Show all-time Claude Code usage",
        caption: "Reads stats-cache.json from the selected profile. The total includes cache reads and appears separately from the 13-week chart.",
        allTime: "All time", cacheReads: "Cache reads", input: "Input", output: "Output",
        cacheWrites: "Cache writes", sinceFormat: "Since %@")

    private static let traditionalChinese = ClaudeAllTimeStrings(
        toggle: "顯示 Claude Code 累計用量",
        caption: "從所選個人檔案的 stats-cache.json 讀取用量。總計包含快取讀取量，與 13 週圖表分開顯示。",
        allTime: "全部期間", cacheReads: "快取讀取", input: "輸入", output: "輸出",
        cacheWrites: "快取寫入", sinceFormat: "自 %@ 起")

    private static let table: [String: ClaudeAllTimeStrings] = [
        "en-US": english,
        "nl": .init(
            toggle: "Totaal verbruik van Claude Code tonen",
            caption: "Leest stats-cache.json uit het gekozen profiel. Het totaal omvat ook tokens uit de cache en staat los van de grafiek over 13 weken.",
            allTime: "Hele periode", cacheReads: "Uit cache", input: "Invoer", output: "Uitvoer",
            cacheWrites: "Naar cache", sinceFormat: "Sinds %@"),
        "be": .init(
            toggle: "Паказваць выкарыстанне Claude Code за ўвесь час",
            caption: "Даныя бяруцца з файла stats-cache.json выбранага профілю. Агульная колькасць уключае токены з кэша і паказваецца асобна ад графіка за 13 тыдняў.",
            allTime: "За ўвесь час", cacheReads: "З кэша", input: "Увод", output: "Вывад",
            cacheWrites: "Запіс у кэш", sinceFormat: "З %@"),
        "uk": .init(
            toggle: "Показувати використання Claude Code за весь час",
            caption: "Дані беруться з файлу stats-cache.json вибраного профілю. Загальна кількість включає токени з кешу й відображається окремо від графіка за 13 тижнів.",
            allTime: "За весь час", cacheReads: "З кешу", input: "Вхід", output: "Вихід",
            cacheWrites: "Запис у кеш", sinceFormat: "З %@"),
        "pt-BR": .init(
            toggle: "Mostrar o uso total do Claude Code",
            caption: "Lê o arquivo stats-cache.json do perfil selecionado. O total inclui as leituras do cache e aparece separado do gráfico de 13 semanas.",
            allTime: "Todo o período", cacheReads: "Leituras do cache", input: "Entrada", output: "Saída",
            cacheWrites: "Gravações no cache", sinceFormat: "Desde %@"),
        "es": .init(
            toggle: "Mostrar el uso total de Claude Code",
            caption: "Lee el archivo stats-cache.json del perfil seleccionado. El total incluye las lecturas de la caché y se muestra aparte del gráfico de 13 semanas.",
            allTime: "Todo el período", cacheReads: "Lecturas de caché", input: "Entrada", output: "Salida",
            cacheWrites: "Escrituras en caché", sinceFormat: "Desde %@"),
        "ca": .init(
            toggle: "Mostra l’ús total del Claude Code",
            caption: "Llegeix el fitxer stats-cache.json del perfil seleccionat. El total inclou les lectures de la memòria cau i es mostra a part del gràfic de 13 setmanes.",
            allTime: "Tot el període", cacheReads: "Lectures de la memòria cau", input: "Entrada", output: "Sortida",
            cacheWrites: "Escriptures a la memòria cau", sinceFormat: "Des de %@"),
        "sk": .init(
            toggle: "Zobraziť celkové využitie Claude Code",
            caption: "Údaje sa načítajú zo súboru stats-cache.json vybraného profilu. Súčet zahŕňa aj čítania z vyrovnávacej pamäte a zobrazuje sa oddelene od grafu za 13 týždňov.",
            allTime: "Celé obdobie", cacheReads: "Čítanie z vyrovnávacej pamäte", input: "Vstup", output: "Výstup",
            cacheWrites: "Zápis do vyrovnávacej pamäte", sinceFormat: "Od %@"),
        "cs": .init(
            toggle: "Zobrazit celkové využití Claude Code",
            caption: "Údaje se načtou ze souboru stats-cache.json vybraného profilu. Součet zahrnuje i čtení z mezipaměti a zobrazuje se odděleně od grafu za 13 týdnů.",
            allTime: "Celé období", cacheReads: "Čtení z mezipaměti", input: "Vstup", output: "Výstup",
            cacheWrites: "Zápis do mezipaměti", sinceFormat: "Od %@"),
        "de": .init(
            toggle: "Gesamtnutzung von Claude Code anzeigen",
            caption: "Liest stats-cache.json aus dem ausgewählten Profil. Die Summe enthält auch aus dem Cache gelesene Tokens und wird getrennt vom 13-Wochen-Diagramm angezeigt.",
            allTime: "Gesamtzeitraum", cacheReads: "Aus dem Cache", input: "Eingabe", output: "Ausgabe",
            cacheWrites: "In den Cache", sinceFormat: "Seit %@"),
        "fr": .init(
            toggle: "Afficher l’utilisation totale de Claude Code",
            caption: "Lit le fichier stats-cache.json du profil sélectionné. Le total inclut les lectures du cache et s’affiche séparément du graphique sur 13 semaines.",
            allTime: "Depuis le début", cacheReads: "Lectures du cache", input: "Entrée", output: "Sortie",
            cacheWrites: "Écritures en cache", sinceFormat: "Depuis le %@"),
        "it": .init(
            toggle: "Mostra l’utilizzo totale di Claude Code",
            caption: "Legge il file stats-cache.json del profilo selezionato. Il totale include le letture dalla cache ed è mostrato separatamente dal grafico delle 13 settimane.",
            allTime: "Dall’inizio", cacheReads: "Letture dalla cache", input: "Input", output: "Output",
            cacheWrites: "Scritture nella cache", sinceFormat: "Dal %@"),
        "ru": .init(
            toggle: "Показывать расход токенов Claude Code за всё время",
            caption: "Данные берутся из файла stats-cache.json выбранного профиля. Итог включает токены, прочитанные из кэша, и показывается отдельно от графика за 13 недель.",
            allTime: "За всё время", cacheReads: "Чтение из кэша", input: "Ввод", output: "Вывод",
            cacheWrites: "Запись в кэш", sinceFormat: "С %@"),
        "tr": .init(
            toggle: "Toplam Claude Code kullanımını göster",
            caption: "Seçili profilin stats-cache.json dosyasını okur. Önbellekten okunan tokenlar toplama dahildir. Toplam, 13 haftalık grafikten ayrı gösterilir.",
            allTime: "Tüm zamanlar", cacheReads: "Önbellekten okuma", input: "Girdi", output: "Çıktı",
            cacheWrites: "Önbelleğe yazma", sinceFormat: "%@ tarihinden beri"),
        "ja": .init(
            toggle: "Claude Code の累計使用量を表示",
            caption: "選択したプロファイルの stats-cache.json を読み込みます。キャッシュからの読み取りを含む合計を、13 週間のグラフとは別に表示します。",
            allTime: "全期間", cacheReads: "キャッシュ読み取り", input: "入力", output: "出力",
            cacheWrites: "キャッシュ書き込み", sinceFormat: "%@ から"),
        "ko": .init(
            toggle: "Claude Code 누적 사용량 표시",
            caption: "선택한 프로필의 stats-cache.json 파일을 읽습니다. 캐시 읽기를 포함한 총사용량을 13주 그래프와 별도로 표시합니다.",
            allTime: "전체 기간", cacheReads: "캐시 읽기", input: "입력", output: "출력",
            cacheWrites: "캐시 쓰기", sinceFormat: "%@부터"),
        "zh-Hans": .init(
            toggle: "显示 Claude Code 累计用量",
            caption: "从所选配置文件的 stats-cache.json 读取用量。总计包含缓存读取量，与 13 周图表分开显示。",
            allTime: "全部时间", cacheReads: "缓存读取", input: "输入", output: "输出",
            cacheWrites: "缓存写入", sinceFormat: "自 %@ 起"),
        "zh-TW": traditionalChinese,
        "zh-HK": traditionalChinese,
    ]
}
