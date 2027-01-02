// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Features page's filters, empty state and survey invitation, and the
/// feature actions at the foot of each settings page.
struct FeatureCatalogStrings {
    let category: String
    let allCategories: String
    let status: String
    let allFeatures: String
    let installed: String
    let notInstalled: String
    let enabled: String
    let sort: String
    let recommendedOrder: String
    let name: String
    let installedFirst: String
    let layout: String
    let cards: String
    let list: String
    let noMatchesTitle: String
    let noMatchesDescription: String
    let clearFilters: String
    let surveyTitle: String
    let surveyDescription: String
    let surveyButton: String
    let showInFeatures: String

    func title(_ filter: FeatureCatalogStatusFilter) -> String {
        switch filter {
        case .all: allFeatures
        case .installed: installed
        case .notInstalled: notInstalled
        case .enabled: enabled
        }
    }

    func title(_ order: FeatureCatalogSortOrder) -> String {
        switch order {
        case .defaultOrder: recommendedOrder
        case .name: name
        case .installedFirst: installedFirst
        }
    }

    func title(_ option: FeatureCatalogLayout) -> String {
        option == .cards ? cards : list
    }
}

extension FeatureStrings {
    static func featureCatalog(_ language: AppLanguage) -> FeatureCatalogStrings {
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
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension FeatureCatalogStrings {
    static let enUS = FeatureCatalogStrings(
        category: "Category", allCategories: "All categories",
        status: "Status", allFeatures: "All features", installed: "Installed",
        notInstalled: "Not installed", enabled: "Turned on",
        sort: "Sort by", recommendedOrder: "Recommended", name: "Name", installedFirst: "Installed first",
        layout: "Layout", cards: "Cards", list: "List",
        noMatchesTitle: "No matching features",
        noMatchesDescription: "Try another search, or clear the filters to see every feature.",
        clearFilters: "Clear filters",
        surveyTitle: "Find features for your routine",
        surveyDescription: "Answer a few everyday questions and get a short list you can edit.",
        surveyButton: "Get started…", showInFeatures: "Show in Features")

    static let nl = FeatureCatalogStrings(
        category: "Categorie", allCategories: "Alle categorieën",
        status: "Status", allFeatures: "Alle functies", installed: "Geïnstalleerd",
        notInstalled: "Niet geïnstalleerd", enabled: "Ingeschakeld",
        sort: "Sorteer op", recommendedOrder: "Aanbevolen", name: "Naam", installedFirst: "Geïnstalleerde eerst",
        layout: "Weergave", cards: "Kaarten", list: "Lijst",
        noMatchesTitle: "Geen overeenkomende functies",
        noMatchesDescription: "Probeer een andere zoekopdracht of wis de filters om alle functies te zien.",
        clearFilters: "Wis filters",
        surveyTitle: "Vind functies die bij je dag passen",
        surveyDescription: "Beantwoord een paar alledaagse vragen en krijg een korte lijst die je kunt aanpassen.",
        surveyButton: "Begin…", showInFeatures: "Toon in Functies")

    static let ptBR = FeatureCatalogStrings(
        category: "Categoria", allCategories: "Todas as categorias",
        status: "Status", allFeatures: "Todos os recursos", installed: "Instalados",
        notInstalled: "Não instalados", enabled: "Ativados",
        sort: "Ordenar por", recommendedOrder: "Recomendada", name: "Nome", installedFirst: "Instalados primeiro",
        layout: "Visualização", cards: "Cartões", list: "Lista",
        noMatchesTitle: "Nenhum recurso encontrado",
        noMatchesDescription: "Tente outra busca ou limpe os filtros para ver todos os recursos.",
        clearFilters: "Limpar filtros",
        surveyTitle: "Encontre recursos para a sua rotina",
        surveyDescription: "Responda a algumas perguntas do dia a dia e receba uma lista curta que você pode editar.",
        surveyButton: "Começar…", showInFeatures: "Mostrar em Recursos")

    static let tr = FeatureCatalogStrings(
        category: "Kategori", allCategories: "Tüm kategoriler",
        status: "Durum", allFeatures: "Tüm özellikler", installed: "Yüklü",
        notInstalled: "Yüklü değil", enabled: "Açık",
        sort: "Sıralama", recommendedOrder: "Önerilen sıra", name: "Ad", installedFirst: "Önce yüklüler",
        layout: "Görünüm", cards: "Kartlar", list: "Liste",
        noMatchesTitle: "Eşleşen özellik yok",
        noMatchesDescription: "Başka bir arama deneyin veya tüm özellikleri görmek için filtreleri temizleyin.",
        clearFilters: "Filtreleri temizle",
        surveyTitle: "Rutininize uygun özellikleri bulun",
        surveyDescription: "Birkaç gündelik soruyu yanıtlayın ve düzenleyebileceğiniz kısa bir liste alın.",
        surveyButton: "Başla…", showInFeatures: "Özellikler’de göster")

    static let ru = FeatureCatalogStrings(
        category: "Категория", allCategories: "Все категории",
        status: "Состояние", allFeatures: "Все функции", installed: "Установленные",
        notInstalled: "Не установленные", enabled: "Включённые",
        sort: "Сортировка", recommendedOrder: "Рекомендуемая", name: "Название", installedFirst: "Сначала установленные",
        layout: "Вид", cards: "Карточки", list: "Список",
        noMatchesTitle: "Подходящих функций нет",
        noMatchesDescription: "Измените запрос или сбросьте фильтры, чтобы увидеть все функции.",
        clearFilters: "Сбросить фильтры",
        surveyTitle: "Подберите функции под свой день",
        surveyDescription: "Ответьте на несколько простых вопросов и получите короткий список, который можно изменить.",
        surveyButton: "Начать…", showInFeatures: "Показать в разделе «Функции»")

    static let es = FeatureCatalogStrings(
        category: "Categoría", allCategories: "Todas las categorías",
        status: "Estado", allFeatures: "Todas las funciones", installed: "Instaladas",
        notInstalled: "No instaladas", enabled: "Activadas",
        sort: "Ordenar por", recommendedOrder: "Recomendado", name: "Nombre", installedFirst: "Instaladas primero",
        layout: "Vista", cards: "Tarjetas", list: "Lista",
        noMatchesTitle: "No hay funciones que coincidan",
        noMatchesDescription: "Prueba otra búsqueda o borra los filtros para ver todas las funciones.",
        clearFilters: "Borrar filtros",
        surveyTitle: "Encuentra funciones para tu rutina",
        surveyDescription: "Responde a unas preguntas cotidianas y obtén una lista breve que puedes editar.",
        surveyButton: "Empezar…", showInFeatures: "Mostrar en Funciones")

    static let ca = FeatureCatalogStrings(
        category: "Categoria", allCategories: "Totes les categories",
        status: "Estat", allFeatures: "Totes les funcions", installed: "Instal·lades",
        notInstalled: "No instal·lades", enabled: "Activades",
        sort: "Ordena per", recommendedOrder: "Recomanat", name: "Nom", installedFirst: "Primer les instal·lades",
        layout: "Visualització", cards: "Targetes", list: "Llista",
        noMatchesTitle: "No hi ha cap funció que coincideixi",
        noMatchesDescription: "Prova una altra cerca o esborra els filtres per veure totes les funcions.",
        clearFilters: "Esborra els filtres",
        surveyTitle: "Troba funcions per a la teva rutina",
        surveyDescription: "Respon unes quantes preguntes quotidianes i obtén una llista curta que pots editar.",
        surveyButton: "Comença…", showInFeatures: "Mostra a Funcions")

    static let sk = FeatureCatalogStrings(
        category: "Kategória", allCategories: "Všetky kategórie",
        status: "Stav", allFeatures: "Všetky funkcie", installed: "Nainštalované",
        notInstalled: "Nenainštalované", enabled: "Zapnuté",
        sort: "Zoradiť podľa", recommendedOrder: "Odporúčané", name: "Názov", installedFirst: "Najprv nainštalované",
        layout: "Zobrazenie", cards: "Karty", list: "Zoznam",
        noMatchesTitle: "Žiadne zodpovedajúce funkcie",
        noMatchesDescription: "Skúste iné hľadanie alebo vymažte filtre a zobrazte všetky funkcie.",
        clearFilters: "Vymazať filtre",
        surveyTitle: "Nájdite funkcie pre svoj deň",
        surveyDescription: "Odpovedzte na niekoľko bežných otázok a získajte krátky zoznam, ktorý môžete upraviť.",
        surveyButton: "Začať…", showInFeatures: "Zobraziť vo Funkciách")

    static let cs = FeatureCatalogStrings(
        category: "Kategorie", allCategories: "Všechny kategorie",
        status: "Stav", allFeatures: "Všechny funkce", installed: "Nainstalované",
        notInstalled: "Nenainstalované", enabled: "Zapnuté",
        sort: "Seřadit podle", recommendedOrder: "Doporučené", name: "Název", installedFirst: "Nejprve nainstalované",
        layout: "Zobrazení", cards: "Karty", list: "Seznam",
        noMatchesTitle: "Žádné odpovídající funkce",
        noMatchesDescription: "Zkuste jiné hledání nebo vymažte filtry a zobrazte všechny funkce.",
        clearFilters: "Vymazat filtry",
        surveyTitle: "Najděte funkce pro svůj den",
        surveyDescription: "Odpovězte na několik běžných otázek a získejte krátký seznam, který můžete upravit.",
        surveyButton: "Začít…", showInFeatures: "Zobrazit ve Funkcích")

    static let de = FeatureCatalogStrings(
        category: "Kategorie", allCategories: "Alle Kategorien",
        status: "Status", allFeatures: "Alle Funktionen", installed: "Installiert",
        notInstalled: "Nicht installiert", enabled: "Eingeschaltet",
        sort: "Sortieren nach", recommendedOrder: "Empfohlen", name: "Name", installedFirst: "Installierte zuerst",
        layout: "Darstellung", cards: "Karten", list: "Liste",
        noMatchesTitle: "Keine passenden Funktionen",
        noMatchesDescription: "Versuche eine andere Suche oder lösche die Filter, um alle Funktionen zu sehen.",
        clearFilters: "Filter löschen",
        surveyTitle: "Finde Funktionen für deinen Alltag",
        surveyDescription: "Beantworte ein paar alltägliche Fragen und erhalte eine kurze Liste, die du anpassen kannst.",
        surveyButton: "Los geht’s…", showInFeatures: "In Funktionen anzeigen")

    static let fr = FeatureCatalogStrings(
        category: "Catégorie", allCategories: "Toutes les catégories",
        status: "État", allFeatures: "Toutes les fonctions", installed: "Installées",
        notInstalled: "Non installées", enabled: "Activées",
        sort: "Trier par", recommendedOrder: "Recommandé", name: "Nom", installedFirst: "Installées en premier",
        layout: "Présentation", cards: "Cartes", list: "Liste",
        noMatchesTitle: "Aucune fonction correspondante",
        noMatchesDescription: "Essayez une autre recherche ou effacez les filtres pour voir toutes les fonctions.",
        clearFilters: "Effacer les filtres",
        surveyTitle: "Trouvez les fonctions adaptées à vos habitudes",
        surveyDescription: "Répondez à quelques questions du quotidien et obtenez une courte liste modifiable.",
        surveyButton: "Commencer…", showInFeatures: "Afficher dans Fonctions")

    static let it = FeatureCatalogStrings(
        category: "Categoria", allCategories: "Tutte le categorie",
        status: "Stato", allFeatures: "Tutte le funzioni", installed: "Installate",
        notInstalled: "Non installate", enabled: "Attivate",
        sort: "Ordina per", recommendedOrder: "Consigliato", name: "Nome", installedFirst: "Prima le installate",
        layout: "Vista", cards: "Schede", list: "Elenco",
        noMatchesTitle: "Nessuna funzione corrispondente",
        noMatchesDescription: "Prova un’altra ricerca o cancella i filtri per vedere tutte le funzioni.",
        clearFilters: "Cancella filtri",
        surveyTitle: "Trova le funzioni per la tua giornata",
        surveyDescription: "Rispondi a qualche domanda quotidiana e ottieni un breve elenco che puoi modificare.",
        surveyButton: "Inizia…", showInFeatures: "Mostra in Funzioni")

    static let ja = FeatureCatalogStrings(
        category: "カテゴリ", allCategories: "すべてのカテゴリ",
        status: "状態", allFeatures: "すべての機能", installed: "インストール済み",
        notInstalled: "未インストール", enabled: "オン",
        sort: "並べ替え", recommendedOrder: "おすすめ順", name: "名前", installedFirst: "インストール済みを先頭に",
        layout: "表示形式", cards: "カード", list: "リスト",
        noMatchesTitle: "一致する機能がありません",
        noMatchesDescription: "別の言葉で検索するか、フィルタを消去してすべての機能を表示してください。",
        clearFilters: "フィルタを消去",
        surveyTitle: "あなたに合う機能を見つける",
        surveyDescription: "普段の使い方についていくつか答えると、編集できる短いリストが表示されます。",
        surveyButton: "始める…", showInFeatures: "「機能」に表示")

    static let ko = FeatureCatalogStrings(
        category: "카테고리", allCategories: "모든 카테고리",
        status: "상태", allFeatures: "모든 기능", installed: "설치됨",
        notInstalled: "설치 안 됨", enabled: "켜짐",
        sort: "정렬 기준", recommendedOrder: "추천 순서", name: "이름", installedFirst: "설치된 기능 먼저",
        layout: "보기 방식", cards: "카드", list: "목록",
        noMatchesTitle: "일치하는 기능 없음",
        noMatchesDescription: "다른 검색어를 사용하거나 필터를 지워 모든 기능을 확인하세요.",
        clearFilters: "필터 지우기",
        surveyTitle: "내 일상에 맞는 기능 찾기",
        surveyDescription: "일상적인 질문 몇 가지에 답하면 편집할 수 있는 짧은 목록을 받을 수 있습니다.",
        surveyButton: "시작하기…", showInFeatures: "기능에서 보기")

    static let uk = FeatureCatalogStrings(
        category: "Категорія", allCategories: "Усі категорії",
        status: "Стан", allFeatures: "Усі функції", installed: "Встановлені",
        notInstalled: "Не встановлені", enabled: "Увімкнені",
        sort: "Сортування", recommendedOrder: "Рекомендоване", name: "Назва", installedFirst: "Спочатку встановлені",
        layout: "Вигляд", cards: "Картки", list: "Список",
        noMatchesTitle: "Немає відповідних функцій",
        noMatchesDescription: "Змініть запит або очистьте фільтри, щоб побачити всі функції.",
        clearFilters: "Очистити фільтри",
        surveyTitle: "Знайдіть функції для свого дня",
        surveyDescription: "Дайте відповідь на кілька простих запитань і отримайте короткий список, який можна змінити.",
        surveyButton: "Почати…", showInFeatures: "Показати у «Функціях»")

    static let zhHans = FeatureCatalogStrings(
        category: "类别", allCategories: "所有类别",
        status: "状态", allFeatures: "所有功能", installed: "已安装",
        notInstalled: "未安装", enabled: "已开启",
        sort: "排序方式", recommendedOrder: "推荐顺序", name: "名称", installedFirst: "已安装的优先",
        layout: "布局", cards: "卡片", list: "列表",
        noMatchesTitle: "没有匹配的功能",
        noMatchesDescription: "请尝试其他搜索词，或清除筛选条件以查看所有功能。",
        clearFilters: "清除筛选条件",
        surveyTitle: "找到适合你日常使用的功能",
        surveyDescription: "回答几个日常问题，获得一份可以编辑的简短列表。",
        surveyButton: "开始…", showInFeatures: "在“功能”中显示")

    static let zhTW = FeatureCatalogStrings(
        category: "類別", allCategories: "所有類別",
        status: "狀態", allFeatures: "所有功能", installed: "已安裝",
        notInstalled: "未安裝", enabled: "已開啟",
        sort: "排序方式", recommendedOrder: "建議順序", name: "名稱", installedFirst: "已安裝的優先",
        layout: "版面", cards: "卡片", list: "列表",
        noMatchesTitle: "沒有符合的功能",
        noMatchesDescription: "請嘗試其他搜尋字詞，或清除篩選條件以查看所有功能。",
        clearFilters: "清除篩選條件",
        surveyTitle: "尋找適合你日常使用的功能",
        surveyDescription: "回答幾個日常問題，取得一份可以編輯的簡短列表。",
        surveyButton: "開始…", showInFeatures: "在「功能」中顯示")

    static let zhHK = FeatureCatalogStrings(
        category: "類別", allCategories: "所有類別",
        status: "狀態", allFeatures: "所有功能", installed: "已安裝",
        notInstalled: "未安裝", enabled: "已開啟",
        sort: "排序方式", recommendedOrder: "建議次序", name: "名稱", installedFirst: "已安裝的優先",
        layout: "版面", cards: "卡片", list: "列表",
        noMatchesTitle: "沒有符合的功能",
        noMatchesDescription: "請嘗試其他搜尋字詞，或清除篩選條件以查看所有功能。",
        clearFilters: "清除篩選條件",
        surveyTitle: "尋找適合你日常使用的功能",
        surveyDescription: "回答幾條日常問題，取得一份可以編輯的簡短列表。",
        surveyButton: "開始…", showInFeatures: "在「功能」中顯示")
}
