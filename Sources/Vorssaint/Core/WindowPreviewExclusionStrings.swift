// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FaviconHelp {
    let favicon, touchIcon, noPage, missing, unavailable, timeout, unreadable, previous: String

    private init(_ favicon: String, _ touchIcon: String, _ noPage: String, _ missing: String,
                 _ unavailable: String, _ timeout: String, _ unreadable: String, _ previous: String) {
        self.favicon = favicon
        self.touchIcon = touchIcon
        self.noPage = noPage
        self.missing = missing
        self.unavailable = unavailable
        self.timeout = timeout
        self.unreadable = unreadable
        self.previous = previous
    }

    static func strings(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return Self("Local browser favicon", "Safari Touch Icon", "Page address unavailable", "No cached icon for this site",
                        "Browser cache unavailable", "Icon lookup timed out", "Icon could not be read", "Showing previous icon")
        case .nl:
            return Self("Lokaal browserpictogram", "Safari-touchpictogram", "Pagina-adres niet beschikbaar", "Geen pictogram in de cache voor deze site",
                        "Browsercache niet beschikbaar", "Zoeken naar pictogram duurde te lang", "Pictogram onleesbaar", "Vorig pictogram weergegeven")
        case .ptBR:
            return Self("Ícone local do navegador", "Ícone de toque do Safari", "Endereço da página indisponível", "Nenhum ícone em cache para este site",
                        "Cache do navegador indisponível", "Tempo de busca do ícone esgotado", "Não foi possível ler o ícone", "Exibindo o ícone anterior")
        case .tr:
            return Self("Yerel tarayıcı simgesi", "Safari dokunma simgesi", "Sayfa adresi alınamadı", "Bu site için önbellekte simge yok",
                        "Tarayıcı önbelleği kullanılamıyor", "Simge arama zaman aşımına uğradı", "Simge okunamadı", "Önceki simge gösteriliyor")
        case .ru:
            return Self("Локальный значок сайта", "Значок Safari Touch", "Адрес страницы недоступен", "В кэше нет значка для этого сайта",
                        "Кэш браузера недоступен", "Время поиска значка истекло", "Не удалось прочитать значок", "Показан предыдущий значок")
        case .es:
            return Self("Icono local del navegador", "Icono táctil de Safari", "Dirección de página no disponible", "No hay icono en caché para este sitio",
                        "Caché del navegador no disponible", "Se agotó el tiempo de búsqueda del icono", "No se pudo leer el icono", "Se muestra el icono anterior")
        case .ca:
            return Self("Icona local del navegador", "Icona tàctil del Safari", "Adreça de pàgina no disponible", "No hi ha cap icona a la memòria cau per a aquest lloc",
                        "Memòria cau del navegador no disponible", "S’ha esgotat el temps de cerca de la icona", "No s’ha pogut llegir la icona", "Es mostra la icona anterior")
        case .sk:
            return Self("Miestna ikona prehliadača", "Dotyková ikona Safari", "Adresa stránky nie je dostupná", "V pamäti nie je ikona tejto stránky",
                        "Vyrovnávacia pamäť prehliadača nie je dostupná", "Čas na vyhľadanie ikony vypršal", "Ikonu sa nepodarilo prečítať", "Zobrazuje sa predošlá ikona")
        case .cs:
            return Self("Místní ikona prohlížeče", "Dotyková ikona Safari", "Adresa stránky není dostupná", "V mezipaměti není ikona tohoto webu",
                        "Mezipaměť prohlížeče není dostupná", "Čas na vyhledání ikony vypršel", "Ikonu nelze přečíst", "Zobrazuje se předchozí ikona")
        case .de:
            return Self("Lokales Browsersymbol", "Safari-Touch-Symbol", "Seitenadresse nicht verfügbar", "Kein Symbol für diese Website im Cache",
                        "Browser-Cache nicht verfügbar", "Zeitüberschreitung bei der Symbolsuche", "Symbol nicht lesbar", "Vorheriges Symbol wird angezeigt")
        case .fr:
            return Self("Icône locale du navigateur", "Icône tactile Safari", "Adresse de la page indisponible", "Aucune icône en cache pour ce site",
                        "Cache du navigateur indisponible", "Délai de recherche de l’icône dépassé", "Impossible de lire l’icône", "Icône précédente affichée")
        case .it:
            return Self("Icona locale del browser", "Icona touch di Safari", "Indirizzo della pagina non disponibile", "Nessuna icona in cache per questo sito",
                        "Cache del browser non disponibile", "Tempo di ricerca dell’icona scaduto", "Impossibile leggere l’icona", "È mostrata l’icona precedente")
        case .ja:
            return Self("ブラウザのローカルアイコン", "Safariのタッチアイコン", "ページのアドレスを取得できません", "このサイトのアイコンはキャッシュにありません",
                        "ブラウザのキャッシュを利用できません", "アイコンの検索がタイムアウトしました", "アイコンを読み取れません", "前のアイコンを表示中")
        case .ko:
            return Self("브라우저의 로컬 아이콘", "Safari 터치 아이콘", "페이지 주소를 가져올 수 없음", "이 사이트의 캐시된 아이콘 없음",
                        "브라우저 캐시를 사용할 수 없음", "아이콘 검색 시간 초과", "아이콘을 읽을 수 없음", "이전 아이콘 표시 중")
        case .zhHans:
            return Self("浏览器本地图标", "Safari 触控图标", "无法获取页面地址", "此网站没有缓存的图标",
                        "浏览器缓存不可用", "查找图标超时", "无法读取图标", "正在显示上一个图标")
        case .zhTW, .zhHK:
            return Self("瀏覽器本機圖示", "Safari 觸控圖示", "無法取得網頁位址", "此網站沒有快取的圖示",
                        "瀏覽器快取無法使用", "搜尋圖示逾時", "無法讀取圖示", "正在顯示上一個圖示")
        case .uk:
            return Self("Локальна іконка браузера", "Сенсорна іконка Safari", "Адреса сторінки недоступна", "У кеші немає іконки цього сайту",
                        "Кеш браузера недоступний", "Час пошуку іконки вичерпано", "Не вдалося прочитати іконку", "Показано попередню іконку")
        }
    }
}

struct WindowPreviewExclusionStrings {
    let dockAppScopeCaption: String
    let sectionTitle: String
    let browserFavicons: String
    let browserFaviconsCaption: String
    let listTitle: String
    let addButton: String
    let removeButton: String
    let caption: String
}

extension FeatureStrings {
    static func windowPreviewExclusions(_ language: AppLanguage) -> WindowPreviewExclusionStrings {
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

extension WindowPreviewExclusionStrings {
    static let enUS = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "This list controls which Dock icons show window previews on hover.",
        sectionTitle: "Window thumbnails",
        browserFavicons: "Browser favicons",
        browserFaviconsCaption: "Use Accessibility to match the active page to a local Safari or Firefox icon. Safari may need Full Disk Access.",
        listTitle: "Pause in these apps",
        addButton: "Add an app…",
        removeButton: "Remove",
        caption: "Window thumbnails stop while one of these apps is in front."
    )

    static let nl = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Deze lijst bepaalt bij welke Dock-symbolen je een venstervoorvertoning ziet als je de aanwijzer erop plaatst.",
        sectionTitle: "Vensterminiaturen",
        browserFavicons: "Browserpictogrammen",
        browserFaviconsCaption: "Gebruik Toegankelijkheid om het lokale pictogram van de actieve pagina in Safari of Firefox te vinden. Safari vereist mogelijk volledige schijftoegang.",
        listTitle: "Pauzeer in deze apps",
        addButton: "Voeg een app toe…",
        removeButton: "Verwijder",
        caption: "Vensterminiaturen stoppen zolang een van deze apps vooraan staat."
    )

    static let ptBR = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Esta lista define quais ícones do Dock mostram prévias das janelas ao passar o mouse.",
        sectionTitle: "Miniaturas das janelas",
        browserFavicons: "Ícones dos sites",
        browserFaviconsCaption: "Use Acessibilidade para encontrar o ícone local da página ativa no Safari ou Firefox. O Safari pode exigir Acesso Total ao Disco.",
        listTitle: "Pausar nestes apps",
        addButton: "Adicionar app…",
        removeButton: "Remover",
        caption: "As miniaturas das janelas param enquanto um destes apps está na frente."
    )

    static let tr = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Bu liste, imleci üzerine getirdiğinizde hangi Dock simgelerinin pencere önizlemelerini göstereceğini belirler.",
        sectionTitle: "Pencere küçük resimleri",
        browserFavicons: "Site simgeleri",
        browserFaviconsCaption: "Safari veya Firefox’ta etkin sayfanın yerel simgesini bulmak için Erişilebilirlik kullanılır. Safari için Tam Disk Erişimi gerekebilir.",
        listTitle: "Bu uygulamalarda duraklat",
        addButton: "Uygulama ekle…",
        removeButton: "Kaldır",
        caption: "Bu uygulamalardan biri öndeyken pencere küçük resimleri duraklar."
    )

    static let ru = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Этот список определяет, при наведении на какие значки в Dock показывается предпросмотр окон.",
        sectionTitle: "Миниатюры окон",
        browserFavicons: "Значки сайтов",
        browserFaviconsCaption: "Универсальный доступ позволяет найти локальный значок активной страницы Safari или Firefox. Для Safari может понадобиться полный доступ к диску.",
        listTitle: "Приостанавливать в этих приложениях",
        addButton: "Добавить приложение…",
        removeButton: "Удалить",
        caption: "Миниатюры окон не обновляются, пока одно из этих приложений на переднем плане."
    )

    static let es = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Esta lista determina qué iconos del Dock muestran vistas previas de las ventanas al pasar el puntero.",
        sectionTitle: "Miniaturas de ventanas",
        browserFavicons: "Iconos de sitios web",
        browserFaviconsCaption: "Usa Accesibilidad para buscar el icono local de la página activa en Safari o Firefox. Safari puede necesitar acceso total al disco.",
        listTitle: "Pausar en estas apps",
        addButton: "Añadir app…",
        removeButton: "Quitar",
        caption: "Las miniaturas de las ventanas se detienen mientras una de estas apps está en primer plano."
    )

    static let ca = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Aquesta llista determina quines icones del Dock mostren una previsualització de les finestres quan hi passes el punter.",
        sectionTitle: "Miniatures de finestres",
        browserFavicons: "Icones dels llocs web",
        browserFaviconsCaption: "Utilitza Accessibilitat per trobar la icona local de la pàgina activa al Safari o al Firefox. El Safari pot necessitar accés total al disc.",
        listTitle: "Pausa en aquestes apps",
        addButton: "Afegeix una app…",
        removeButton: "Elimina",
        caption: "Les miniatures de finestres s’aturen mentre una d’aquestes apps està en primer pla."
    )

    static let sk = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Tento zoznam určuje, pri ktorých ikonách v Docku sa po prejdení kurzorom zobrazia náhľady okien.",
        sectionTitle: "Miniatúry okien",
        browserFavicons: "Ikony webových stránok",
        browserFaviconsCaption: "Pomocou Prístupnosti nájde miestnu ikonu aktívnej stránky v Safari alebo Firefoxe. Safari môže vyžadovať úplný prístup k disku.",
        listTitle: "Pozastaviť v týchto aplikáciách",
        addButton: "Pridať aplikáciu…",
        removeButton: "Odstrániť",
        caption: "Miniatúry okien sa zastavia, kým je jedna z týchto aplikácií v popredí."
    )

    static let cs = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Tento seznam určuje, u kterých ikon v Docku se po najetí ukazatelem zobrazí náhledy oken.",
        sectionTitle: "Miniatury oken",
        browserFavicons: "Ikony webových stránek",
        browserFaviconsCaption: "Pomocí Zpřístupnění najde místní ikonu aktivní stránky v Safari nebo Firefoxu. Safari může vyžadovat úplný přístup k disku.",
        listTitle: "Pozastavit v těchto aplikacích",
        addButton: "Přidat aplikaci…",
        removeButton: "Odstranit",
        caption: "Miniatury oken se zastaví, dokud je jedna z těchto aplikací v popředí."
    )

    static let de = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Diese Liste legt fest, bei welchen Dock-Symbolen die Fenstervorschau erscheint, wenn der Zeiger darüber liegt.",
        sectionTitle: "Fenstervorschauen",
        browserFavicons: "Website-Symbole",
        browserFaviconsCaption: "Über die Bedienungshilfen wird das lokale Symbol der aktiven Seite in Safari oder Firefox gesucht. Safari benötigt eventuell Festplattenvollzugriff.",
        listTitle: "In diesen Apps pausieren",
        addButton: "App hinzufügen…",
        removeButton: "Entfernen",
        caption: "Fenstervorschauen pausieren, solange eine dieser Apps im Vordergrund ist."
    )

    static let fr = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Cette liste détermine les icônes du Dock qui affichent un aperçu des fenêtres au survol.",
        sectionTitle: "Aperçus des fenêtres",
        browserFavicons: "Icônes des sites",
        browserFaviconsCaption: "Utilise l’accessibilité pour retrouver l’icône locale de la page active dans Safari ou Firefox. Safari peut nécessiter un accès complet au disque.",
        listTitle: "Mettre en pause dans ces apps",
        addButton: "Ajouter une app…",
        removeButton: "Retirer",
        caption: "Les aperçus des fenêtres s’arrêtent tant que l’une de ces apps est au premier plan."
    )

    static let it = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Questo elenco determina quali icone del Dock mostrano le anteprime delle finestre al passaggio del puntatore.",
        sectionTitle: "Anteprime delle finestre",
        browserFavicons: "Icone dei siti",
        browserFaviconsCaption: "Usa Accessibilità per trovare l’icona locale della pagina attiva in Safari o Firefox. Safari potrebbe richiedere l’accesso completo al disco.",
        listTitle: "Metti in pausa in queste app",
        addButton: "Aggiungi app…",
        removeButton: "Rimuovi",
        caption: "Le anteprime delle finestre si fermano quando una di queste app è in primo piano."
    )

    static let ja = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Dockでポインタを合わせたときにウインドウのプレビューを表示するアイコンを、このリストで指定します。",
        sectionTitle: "ウインドウのサムネイル",
        browserFavicons: "サイトアイコン",
        browserFaviconsCaption: "アクセシビリティを使用して、Safari または Firefox のアクティブなページのアイコンをローカルで検索します。Safari にはフルディスクアクセスが必要な場合があります。",
        listTitle: "これらのAppで一時停止",
        addButton: "Appを追加…",
        removeButton: "削除",
        caption: "これらのAppが前面にある間は、ウインドウのサムネイルを更新しません。"
    )

    static let ko = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "이 목록에서 포인터를 올리면 윈도우 미리보기를 표시할 Dock 아이콘을 지정합니다.",
        sectionTitle: "창 미리보기",
        browserFavicons: "사이트 아이콘",
        browserFaviconsCaption: "손쉬운 사용으로 Safari 또는 Firefox의 활성 페이지에 해당하는 로컬 아이콘을 찾습니다. Safari는 전체 디스크 접근이 필요할 수 있습니다.",
        listTitle: "이 앱에서 일시 정지",
        addButton: "앱 추가…",
        removeButton: "제거",
        caption: "이 앱 중 하나가 앞에 있는 동안에는 창 미리보기가 멈춥니다."
    )

    static let zhHans = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表仅影响指针悬停在程序坞图标上时显示的窗口预览。",
        sectionTitle: "窗口缩略图",
        browserFavicons: "网站图标",
        browserFaviconsCaption: "使用辅助功能查找 Safari 或 Firefox 当前页面的本地图标。Safari 可能需要完全磁盘访问权限。",
        listTitle: "在这些 App 中暂停",
        addButton: "添加 App…",
        removeButton: "移除",
        caption: "当这些 App 之一位于前台时，窗口缩略图会暂停更新。"
    )

    static let zhTW = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表只會影響指標停留在 Dock 圖像上時顯示的視窗預覽。",
        sectionTitle: "視窗縮圖",
        browserFavicons: "網站圖像",
        browserFaviconsCaption: "使用輔助使用功能尋找 Safari 或 Firefox 目前網頁的本機圖像。Safari 可能需要完整磁碟取用權。",
        listTitle: "在這些 App 中暫停",
        addButton: "加入 App…",
        removeButton: "移除",
        caption: "當這些 App 之一位於前景時，視窗縮圖會暫停更新。"
    )

    static let zhHK = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表只會影響指標停留在 Dock 圖像上時顯示的視窗預覽。",
        sectionTitle: "視窗縮圖",
        browserFavicons: "網站圖像",
        browserFaviconsCaption: "使用輔助使用功能尋找 Safari 或 Firefox 目前網頁的本機圖像。Safari 可能需要完整磁碟存取權。",
        listTitle: "在這些 App 中暫停",
        addButton: "加入 App…",
        removeButton: "移除",
        caption: "當其中一個 App 位於前景時，視窗縮圖會暫停更新。"
    )
    static let uk = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Цей список визначає, під час наведення на які іконки в Dock з’являється попередній перегляд вікон.",
        sectionTitle: "Мініатюри вікон",
        browserFavicons: "Значки сайтів",
        browserFaviconsCaption: "Доступність дає змогу знайти локальний значок активної сторінки Safari або Firefox. Для Safari може знадобитися повний доступ до диска.",
        listTitle: "Пауза в цих програмах",
        addButton: "Додати програму…",
        removeButton: "Видалити",
        caption: "Мініатюри вікон зупиняються, поки одна з цих програм на передньому плані."
    )
}
