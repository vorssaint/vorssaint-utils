// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct SwitcherShortcutStrings {
    let allWindows: String
    let allWindowsCaption: String
    let appLayout: String
    let windowLayout: String
    let windowLayoutCaption: String
    let layoutScreenCaptureCaption: String
    let sameAsAppLayout: String
}

extension FeatureStrings {
    static func switcherShortcuts(_ language: AppLanguage) -> SwitcherShortcutStrings {
        switch language {
        case .enUS:
            return .init(allWindows: "All windows",
                         allWindowsCaption: "Use a separate shortcut to cycle through windows from all apps in any layout. Your window filters still apply.",
                         appLayout: "App switching layout",
                         windowLayout: "Window switching layout",
                         windowLayoutCaption: "Used by the shortcuts for the current app’s windows and all windows.",
                         layoutScreenCaptureCaption: "The switcher uses screen capture when app or window switching is set to a layout with previews.",
                         sameAsAppLayout: "Same as app switching")
        case .nl:
            return .init(allWindows: "Alle vensters",
                         allWindowsCaption: "Gebruik een aparte sneltoets om vensters van alle apps in elke indeling te doorlopen. Je vensterfilters blijven gelden.",
                         appLayout: "Indeling voor het wisselen tussen apps",
                         windowLayout: "Indeling voor het wisselen tussen vensters",
                         windowLayoutCaption: "Geldt voor de sneltoetsen voor de vensters van de huidige app en voor alle vensters.",
                         layoutScreenCaptureCaption: "De wisselaar gebruikt schermopname als je voor het wisselen tussen apps of vensters een indeling met voorvertoningen kiest.",
                         sameAsAppLayout: "Zelfde als bij het wisselen tussen apps")
        case .ptBR:
            return .init(allWindows: "Todas as janelas",
                         allWindowsCaption: "Use um atalho separado para percorrer janelas de todos os apps em qualquer layout. Os filtros de janelas continuam valendo.",
                         appLayout: "Layout da alternância de apps",
                         windowLayout: "Layout da alternância de janelas",
                         windowLayoutCaption: "Usado pelos atalhos de janelas do app atual e de todas as janelas.",
                         layoutScreenCaptureCaption: "O alternador usa captura de tela se a alternância de apps ou de janelas estiver configurada com um layout que exibe prévias.",
                         sameAsAppLayout: "Mesmo da alternância de apps")
        case .tr:
            return .init(allWindows: "Tüm pencereler",
                         allWindowsCaption: "Her düzende tüm uygulamaların pencereleri arasında geçiş yapmak için ayrı bir kısayol kullanın. Pencere filtreleriniz geçerli kalır.",
                         appLayout: "Uygulama değiştirme düzeni",
                         windowLayout: "Pencere değiştirme düzeni",
                         windowLayoutCaption: "Geçerli uygulamanın pencereleri ve tüm pencereler için kullanılan kısayollarda geçerlidir.",
                         layoutScreenCaptureCaption: "Uygulama veya pencere değiştirme için önizlemeli bir düzen seçildiğinde değiştirici ekranı yakalar.",
                         sameAsAppLayout: "Uygulama değiştirmeyle aynı")
        case .ru:
            return .init(allWindows: "Все окна",
                         allWindowsCaption: "Используйте отдельное сочетание клавиш для переключения между окнами всех приложений при любом виде переключателя. Фильтры окон продолжают действовать.",
                         appLayout: "Вид переключателя приложений",
                         windowLayout: "Вид переключателя окон",
                         windowLayoutCaption: "Используется для переключения между окнами текущего приложения и между всеми окнами.",
                         layoutScreenCaptureCaption: "Переключатель использует захват экрана, если для переключения приложений или окон выбран вид с миниатюрами.",
                         sameAsAppLayout: "Как при переключении приложений")
        case .es:
            return .init(allWindows: "Todas las ventanas",
                         allWindowsCaption: "Usa un atajo independiente para recorrer las ventanas de todas las apps con cualquier diseño. Los filtros de ventanas siguen aplicándose.",
                         appLayout: "Diseño del selector de apps",
                         windowLayout: "Diseño del selector de ventanas",
                         windowLayoutCaption: "Se usa en los atajos de las ventanas de la app actual y de todas las ventanas.",
                         layoutScreenCaptureCaption: "El selector usa la captura de pantalla cuando el diseño para cambiar de app o de ventana incluye vistas previas.",
                         sameAsAppLayout: "Igual que al cambiar de app")
        case .ca:
            return .init(allWindows: "Totes les finestres",
                         allWindowsCaption: "Utilitza una drecera a part per recórrer les finestres de totes les apps amb qualsevol disposició. Els filtres de finestres continuen actius.",
                         appLayout: "Disposició del selector d’apps",
                         windowLayout: "Disposició del selector de finestres",
                         windowLayoutCaption: "S’aplica a les dreceres per a les finestres de l’app actual i per a totes les finestres.",
                         layoutScreenCaptureCaption: "El selector utilitza la captura de pantalla si tries una disposició amb previsualitzacions per canviar d’app o de finestra.",
                         sameAsAppLayout: "Igual que al selector d’apps")
        case .sk:
            return .init(allWindows: "Všetky okná",
                         allWindowsCaption: "Samostatnou skratkou prepínajte medzi oknami všetkých aplikácií v ľubovoľnom rozložení. Filtre okien platia naďalej.",
                         appLayout: "Rozloženie prepínača aplikácií",
                         windowLayout: "Rozloženie prepínača okien",
                         windowLayoutCaption: "Používa sa pri prepínaní okien aktuálnej aplikácie aj všetkých okien.",
                         layoutScreenCaptureCaption: "Prepínač používa snímanie obrazovky, ak je pre prepínanie aplikácií alebo okien vybrané rozloženie s náhľadmi.",
                         sameAsAppLayout: "Rovnaké ako pri prepínaní aplikácií")
        case .cs:
            return .init(allWindows: "Všechna okna",
                         allWindowsCaption: "Samostatnou zkratkou přepínejte mezi okny všech aplikací v libovolném rozložení. Filtry oken platí nadále.",
                         appLayout: "Rozložení přepínače aplikací",
                         windowLayout: "Rozložení přepínače oken",
                         windowLayoutCaption: "Platí pro zkratky k přepínání mezi okny aktuální aplikace i mezi všemi okny.",
                         layoutScreenCaptureCaption: "Přepínač využívá snímání obrazovky, pokud pro přepínání aplikací nebo oken vyberete rozložení s náhledy.",
                         sameAsAppLayout: "Stejné jako při přepínání aplikací")
        case .de:
            return .init(allWindows: "Alle Fenster",
                         allWindowsCaption: "Mit einem eigenen Tastenkürzel durch die Fenster aller Apps wechseln, in jedem Layout. Deine Fensterfilter gelten weiterhin.",
                         appLayout: "Layout für den App-Wechsel",
                         windowLayout: "Layout für den Fensterwechsel",
                         windowLayoutCaption: "Gilt für die Tastenkürzel für Fenster der aktuellen App und für alle Fenster.",
                         layoutScreenCaptureCaption: "Der Umschalter verwendet Bildschirmaufnahmen, wenn für den App- oder Fensterwechsel ein Layout mit Vorschauen ausgewählt ist.",
                         sameAsAppLayout: "Wie beim App-Wechsel")
        case .fr:
            return .init(allWindows: "Toutes les fenêtres",
                         allWindowsCaption: "Utilisez un raccourci distinct pour parcourir les fenêtres de toutes les apps, quelle que soit la disposition. Vos filtres de fenêtres restent actifs.",
                         appLayout: "Disposition du sélecteur d’apps",
                         windowLayout: "Disposition du sélecteur de fenêtres",
                         windowLayoutCaption: "S’applique aux raccourcis pour les fenêtres de l’app active et pour toutes les fenêtres.",
                         layoutScreenCaptureCaption: "Le sélecteur utilise la capture d’écran si le changement d’app ou de fenêtre est configuré avec une disposition comportant des aperçus.",
                         sameAsAppLayout: "Identique au sélecteur d’apps")
        case .it:
            return .init(allWindows: "Tutte le finestre",
                         allWindowsCaption: "Usa una scorciatoia separata per scorrere le finestre di tutte le app in qualsiasi layout. I filtri delle finestre restano attivi.",
                         appLayout: "Layout per cambiare app",
                         windowLayout: "Layout per cambiare finestra",
                         windowLayoutCaption: "Usato dalle scorciatoie per le finestre dell’app attuale e per tutte le finestre.",
                         layoutScreenCaptureCaption: "Il selettore usa l’acquisizione dello schermo se per il cambio di app o di finestra è selezionato un layout con anteprime.",
                         sameAsAppLayout: "Come per il cambio di app")
        case .ja:
            return .init(allWindows: "すべてのウインドウ",
                         allWindowsCaption: "専用のショートカットで、どのレイアウトでもすべてのアプリのウインドウを順に切り替えます。ウインドウのフィルタは引き続き適用されます。",
                         appLayout: "アプリ切り替えのレイアウト",
                         windowLayout: "ウインドウ切り替えのレイアウト",
                         windowLayoutCaption: "現在のアプリのウインドウと、すべてのウインドウを切り替えるショートカットに適用されます。",
                         layoutScreenCaptureCaption: "アプリまたはウインドウの切り替えにプレビュー付きのレイアウトを選ぶと、スイッチャーは画面収録を使用します。",
                         sameAsAppLayout: "アプリ切り替えと同じ")
        case .ko:
            return .init(allWindows: "모든 윈도우",
                         allWindowsCaption: "별도의 단축키로 모든 레이아웃에서 모든 앱의 윈도우를 차례로 전환합니다. 윈도우 필터는 계속 적용됩니다.",
                         appLayout: "앱 전환 레이아웃",
                         windowLayout: "윈도우 전환 레이아웃",
                         windowLayoutCaption: "현재 앱의 윈도우와 모든 윈도우를 전환하는 단축키에 적용됩니다.",
                         layoutScreenCaptureCaption: "앱 또는 윈도우 전환에 미리보기가 있는 레이아웃을 선택하면 전환기가 화면을 캡처합니다.",
                         sameAsAppLayout: "앱 전환과 동일")
        case .zhHans:
            return .init(allWindows: "所有窗口",
                         allWindowsCaption: "使用独立快捷键，在任意布局中依次切换所有应用的窗口。窗口筛选条件仍然适用。",
                         appLayout: "应用切换布局",
                         windowLayout: "窗口切换布局",
                         windowLayoutCaption: "适用于切换当前应用的窗口和切换所有窗口的快捷键。",
                         layoutScreenCaptureCaption: "应用切换或窗口切换只要选用带预览的布局，切换器就会使用屏幕捕捉。",
                         sameAsAppLayout: "跟随应用切换布局")
        case .zhTW:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依序切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         appLayout: "App 切換版面配置",
                         windowLayout: "視窗切換版面配置",
                         windowLayoutCaption: "適用於切換目前 App 的視窗及切換所有視窗的快速鍵。",
                         layoutScreenCaptureCaption: "App 切換或視窗切換只要選用有預覽的版面配置，切換器就會擷取螢幕。",
                         sameAsAppLayout: "與 App 切換相同")
        case .zhHK:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依次切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         appLayout: "App 切換版面配置",
                         windowLayout: "視窗切換版面配置",
                         windowLayoutCaption: "適用於切換目前 App 的視窗及切換所有視窗的快捷鍵。",
                         layoutScreenCaptureCaption: "App 切換或視窗切換只要選用有預覽的版面配置，切換器就會擷取螢幕。",
                         sameAsAppLayout: "與 App 切換相同")
        case .uk:
            return .init(allWindows: "Усі вікна",
                         allWindowsCaption: "Використовуйте окреме сполучення клавіш для перемикання між вікнами всіх програм у будь-якому вигляді перемикача. Фільтри вікон діють і надалі.",
                         appLayout: "Вигляд перемикача програм",
                         windowLayout: "Вигляд перемикача вікон",
                         windowLayoutCaption: "Застосовується до скорочень для вікон поточної програми й для всіх вікон.",
                         layoutScreenCaptureCaption: "Перемикач використовує захоплення екрана, якщо для програм або вікон вибрано вигляд із мініатюрами.",
                         sameAsAppLayout: "Як у перемикачі програм")
        }
    }
}
