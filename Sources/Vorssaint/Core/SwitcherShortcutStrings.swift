// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct SwitcherShortcutStrings {
    let allWindows: String
    let allWindowsCaption: String
    let vimKeys: String
    let vimKeysCaption: String
}

extension FeatureStrings {
    static func switcherShortcuts(_ language: AppLanguage) -> SwitcherShortcutStrings {
        switch language {
        case .enUS:
            return .init(allWindows: "All windows",
                         allWindowsCaption: "Use a separate shortcut to cycle through windows from all apps in any layout. Your window filters still apply.",
                         vimKeys: "Vim keys",
                         vimKeysCaption: "H, J, K and L move the selection left, down, up and right, like the arrow keys, and F opens the search. Other letters no longer start a search.")
        case .ptBR:
            return .init(allWindows: "Todas as janelas",
                         allWindowsCaption: "Use um atalho separado para percorrer janelas de todos os apps em qualquer layout. Os filtros de janelas continuam valendo.",
                         vimKeys: "Teclas do Vim",
                         vimKeysCaption: "H, J, K e L movem a seleção para a esquerda, para baixo, para cima e para a direita, como as setas, e F abre a busca. As outras letras não iniciam mais uma busca.")
        case .tr:
            return .init(allWindows: "Tüm pencereler",
                         allWindowsCaption: "Her düzende tüm uygulamaların pencereleri arasında geçiş yapmak için ayrı bir kısayol kullanın. Pencere filtreleriniz geçerli kalır.",
                         vimKeys: "Vim tuşları",
                         vimKeysCaption: "H, J, K ve L, seçimi ok tuşları gibi sola, aşağı, yukarı ve sağa taşır; F aramayı açar. Diğer harfler artık arama başlatmaz.")
        case .ru:
            return .init(allWindows: "Все окна",
                         allWindowsCaption: "Используйте отдельное сочетание клавиш для переключения между окнами всех приложений при любом виде переключателя. Фильтры окон продолжают действовать.",
                         vimKeys: "Клавиши Vim",
                         vimKeysCaption: "H, J, K и L перемещают выделение влево, вниз, вверх и вправо, как клавиши со стрелками, а F открывает поиск. Другие буквы больше не начинают поиск.")
        case .es:
            return .init(allWindows: "Todas las ventanas",
                         allWindowsCaption: "Usa un atajo independiente para recorrer las ventanas de todas las apps con cualquier diseño. Los filtros de ventanas siguen aplicándose.",
                         vimKeys: "Teclas de Vim",
                         vimKeysCaption: "H, J, K y L mueven la selección a la izquierda, abajo, arriba y a la derecha, como las flechas, y F abre la búsqueda. Las demás letras ya no inician una búsqueda.")
        case .sk:
            return .init(allWindows: "Všetky okná",
                         allWindowsCaption: "Samostatnou skratkou prepínajte medzi oknami všetkých aplikácií v ľubovoľnom rozložení. Filtre okien platia naďalej.",
                         vimKeys: "Klávesy Vim",
                         vimKeysCaption: "H, J, K a L posúvajú výber doľava, nadol, nahor a doprava ako klávesy so šípkami a F otvorí hľadanie. Ostatné písmená už hľadanie nespúšťajú.")
        case .de:
            return .init(allWindows: "Alle Fenster",
                         allWindowsCaption: "Mit einem eigenen Tastenkürzel durch die Fenster aller Apps wechseln, in jedem Layout. Deine Fensterfilter gelten weiterhin.",
                         vimKeys: "Vim-Tasten",
                         vimKeysCaption: "H, J, K und L bewegen die Auswahl nach links, unten, oben und rechts, wie die Pfeiltasten, und F öffnet die Suche. Andere Buchstaben starten keine Suche mehr.")
        case .fr:
            return .init(allWindows: "Toutes les fenêtres",
                         allWindowsCaption: "Utilisez un raccourci distinct pour parcourir les fenêtres de toutes les apps, quelle que soit la disposition. Vos filtres de fenêtres restent actifs.",
                         vimKeys: "Touches Vim",
                         vimKeysCaption: "H, J, K et L déplacent la sélection vers la gauche, le bas, le haut et la droite, comme les touches fléchées, et F ouvre la recherche. Les autres lettres ne lancent plus de recherche.")
        case .it:
            return .init(allWindows: "Tutte le finestre",
                         allWindowsCaption: "Usa una scorciatoia separata per scorrere le finestre di tutte le app in qualsiasi layout. I filtri delle finestre restano attivi.",
                         vimKeys: "Tasti Vim",
                         vimKeysCaption: "H, J, K e L spostano la selezione a sinistra, in basso, in alto e a destra, come i tasti freccia, e F apre la ricerca. Le altre lettere non avviano più una ricerca.")
        case .ja:
            return .init(allWindows: "すべてのウインドウ",
                         allWindowsCaption: "専用のショートカットで、どのレイアウトでもすべてのアプリのウインドウを順に切り替えます。ウインドウのフィルタは引き続き適用されます。",
                         vimKeys: "Vim キー",
                         vimKeysCaption: "H、J、K、L で、矢印キーと同じように選択を左、下、上、右に動かし、F で検索を開きます。ほかの文字では検索が始まらなくなります。")
        case .ko:
            return .init(allWindows: "모든 윈도우",
                         allWindowsCaption: "별도의 단축키로 모든 레이아웃에서 모든 앱의 윈도우를 차례로 전환합니다. 윈도우 필터는 계속 적용됩니다.",
                         vimKeys: "Vim 키",
                         vimKeysCaption: "H, J, K, L로 화살표 키처럼 선택 항목을 왼쪽, 아래, 위, 오른쪽으로 이동하고 F로 검색을 엽니다. 다른 글자로는 더 이상 검색이 시작되지 않습니다.")
        case .zhHans:
            return .init(allWindows: "所有窗口",
                         allWindowsCaption: "使用独立快捷键，在任意布局中依次切换所有应用的窗口。窗口筛选条件仍然适用。",
                         vimKeys: "Vim 按键",
                         vimKeysCaption: "H、J、K、L 像方向键一样将选择项向左、下、上、右移动，F 打开搜索。其他字母不再开始搜索。")
        case .zhTW:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依序切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         vimKeys: "Vim 按鍵",
                         vimKeysCaption: "H、J、K、L 會像方向鍵一樣將選取項目向左、下、上、右移動，F 會開啟搜尋。其他字母不再開始搜尋。")
        case .zhHK:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依次切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         vimKeys: "Vim 按鍵",
                         vimKeysCaption: "H、J、K、L 會像方向鍵一樣把選取項目向左、下、上、右移動，F 會開啟搜尋。其他字母不會再開始搜尋。")
        case .uk:
            return .init(allWindows: "Усі вікна",
                         allWindowsCaption: "Використовуйте окреме сполучення клавіш для перемикання між вікнами всіх програм у будь-якому вигляді перемикача. Фільтри вікон діють і надалі.",
                         vimKeys: "Клавіші Vim",
                         vimKeysCaption: "H, J, K і L переміщують виділення вліво, вниз, угору та вправо, як клавіші зі стрілками, а F відкриває пошук. Інші літери більше не починають пошук.")
        }
    }
}
