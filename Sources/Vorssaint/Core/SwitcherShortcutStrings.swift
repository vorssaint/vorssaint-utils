// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct SwitcherShortcutStrings {
    let allWindows: String
    let allWindowsCaption: String
    let reverseShortcut: String
    let reverseShortcutCaption: String
    let reverseShortcutLabel: String
}

extension FeatureStrings {
    static func switcherShortcuts(_ language: AppLanguage) -> SwitcherShortcutStrings {
        switch language {
        case .enUS:
            return .init(allWindows: "All windows",
                         allWindowsCaption: "Use a separate shortcut to cycle through windows from all apps in any layout. Your window filters still apply.",
                         reverseShortcut: "Go back shortcut",
                         reverseShortcutCaption: "Use a dedicated shortcut to step backward while the app or all-windows switcher is open. When it matches Switch windows, it steps backward there without changing standalone window switching.",
                         reverseShortcutLabel: "Go back")
        case .nl:
            return .init(allWindows: "Alle vensters",
                         allWindowsCaption: "Gebruik een aparte sneltoets om vensters van alle apps in elke indeling te doorlopen. Je vensterfilters blijven gelden.",
                         reverseShortcut: "Sneltoets voor teruggaan",
                         reverseShortcutCaption: "Gebruik een eigen sneltoets om één stap terug te gaan terwijl de app- of alle-vensters-wisselaar open is. Als deze overeenkomt met Vensters wisselen, gaat hij daar terug zonder het losse vensterwisselen te wijzigen.",
                         reverseShortcutLabel: "Terug")
        case .ptBR:
            return .init(allWindows: "Todas as janelas",
                         allWindowsCaption: "Use um atalho separado para percorrer janelas de todos os apps em qualquer layout. Os filtros de janelas continuam valendo.",
                         reverseShortcut: "Atalho para voltar",
                         reverseShortcutCaption: "Use um atalho dedicado para voltar uma posição enquanto o alternador de apps ou de todas as janelas estiver aberto. Quando coincidir com Alternar janelas, ele volta ali sem alterar o atalho individual.",
                         reverseShortcutLabel: "Voltar")
        case .tr:
            return .init(allWindows: "Tüm pencereler",
                         allWindowsCaption: "Her düzende tüm uygulamaların pencereleri arasında geçiş yapmak için ayrı bir kısayol kullanın. Pencere filtreleriniz geçerli kalır.",
                         reverseShortcut: "Geri gitme kısayolu",
                         reverseShortcutCaption: "Uygulama veya tüm pencereler değiştiricisi açıkken geri gitmek için özel bir kısayol kullanın. Pencereleri değiştir kısayoluyla aynıysa orada geri gider, tek başına pencere değiştirmeyi bozmaz.",
                         reverseShortcutLabel: "Geri git")
        case .ru:
            return .init(allWindows: "Все окна",
                         allWindowsCaption: "Используйте отдельное сочетание клавиш для переключения между окнами всех приложений при любом виде переключателя. Фильтры окон продолжают действовать.",
                         reverseShortcut: "Сочетание для шага назад",
                         reverseShortcutCaption: "Используйте отдельное сочетание клавиш для перехода назад при открытом переключателе приложений или всех окон. Если оно совпадает с переключением окон, оно возвращает назад там, не меняя обычный вызов.",
                         reverseShortcutLabel: "Назад")
        case .es:
            return .init(allWindows: "Todas las ventanas",
                         allWindowsCaption: "Usa un atajo independiente para recorrer las ventanas de todas las apps con cualquier diseño. Los filtros de ventanas siguen aplicándose.",
                         reverseShortcut: "Atajo para retroceder",
                         reverseShortcutCaption: "Usa un atajo específico para retroceder mientras el selector de apps o de todas las ventanas esté abierto. Si coincide con Cambiar ventanas, retrocede ahí sin cambiar el atajo independiente.",
                         reverseShortcutLabel: "Retroceder")
        case .ca:
            return .init(allWindows: "Totes les finestres",
                         allWindowsCaption: "Utilitza una drecera a part per recórrer les finestres de totes les apps amb qualsevol disposició. Els filtres de finestres continuen actius.",
                         reverseShortcut: "Drecera per anar enrere",
                         reverseShortcutCaption: "Utilitza una drecera dedicada per retrocedir mentre el selector d’apps o de totes les finestres està obert. Si coincideix amb Canvia de finestra, hi retrocedeix sense alterar el canvi de finestres directe.",
                         reverseShortcutLabel: "Enrere")
        case .sk:
            return .init(allWindows: "Všetky okná",
                         allWindowsCaption: "Samostatnou skratkou prepínajte medzi oknami všetkých aplikácií v ľubovoľnom rozložení. Filtre okien platia naďalej.",
                         reverseShortcut: "Skratka pre krok späť",
                         reverseShortcutCaption: "Použite vlastnú skratku na posun späť, kým je otvorený prepínač aplikácií alebo všetkých okien. Ak sa zhoduje s Prepínať okná, posúva späť tam bez zmeny samostatného prepínania okien.",
                         reverseShortcutLabel: "Späť")
        case .cs:
            return .init(allWindows: "Všechna okna",
                         allWindowsCaption: "Samostatnou zkratkou přepínejte mezi okny všech aplikací v libovolném rozložení. Filtry oken platí nadále.",
                         reverseShortcut: "Zkratka pro krok zpět",
                         reverseShortcutCaption: "Použijte vlastní zkratku pro krok zpět, když je otevřený přepínač aplikací nebo všech oken. Pokud se shoduje s Přepnout okna, posune se zpět tam beze změny samostatného přepínání oken.",
                         reverseShortcutLabel: "Zpět")
        case .de:
            return .init(allWindows: "Alle Fenster",
                         allWindowsCaption: "Mit einem eigenen Tastenkürzel durch die Fenster aller Apps wechseln, in jedem Layout. Deine Fensterfilter gelten weiterhin.",
                         reverseShortcut: "Kurzbefehl für Zurück",
                         reverseShortcutCaption: "Verwende einen eigenen Kurzbefehl, um bei geöffnetem App- oder Alle-Fenster-Umschalter rückwärts zu gehen. Stimmt er mit Fenster wechseln überein, geht er dort zurück, ohne den Einzelaufruf zu ändern.",
                         reverseShortcutLabel: "Zurück")
        case .fr:
            return .init(allWindows: "Toutes les fenêtres",
                         allWindowsCaption: "Utilisez un raccourci distinct pour parcourir les fenêtres de toutes les apps, quelle que soit la disposition. Vos filtres de fenêtres restent actifs.",
                         reverseShortcut: "Raccourci pour revenir",
                         reverseShortcutCaption: "Utilisez un raccourci dédié pour reculer lorsque le sélecteur d’apps ou de toutes les fenêtres est ouvert. S’il correspond à Changer de fenêtre, il y recule sans modifier l’ouverture directe.",
                         reverseShortcutLabel: "Revenir")
        case .it:
            return .init(allWindows: "Tutte le finestre",
                         allWindowsCaption: "Usa una scorciatoia separata per scorrere le finestre di tutte le app in qualsiasi layout. I filtri delle finestre restano attivi.",
                         reverseShortcut: "Scorciatoia per tornare indietro",
                         reverseShortcutCaption: "Usa una scorciatoia dedicata per tornare indietro mentre il selettore di app o di tutte le finestre è aperto. Se coincide con Cambia finestre, torna indietro lì senza cambiare l’apertura diretta.",
                         reverseShortcutLabel: "Indietro")
        case .ja:
            return .init(allWindows: "すべてのウインドウ",
                         allWindowsCaption: "専用のショートカットで、どのレイアウトでもすべてのアプリのウインドウを順に切り替えます。ウインドウのフィルタは引き続き適用されます。",
                         reverseShortcut: "戻るショートカット",
                         reverseShortcutCaption: "アプリまたはすべてのウインドウのスイッチャーが開いているときに前の項目へ戻る専用ショートカットを使います。ウインドウ切り替えと同じ場合はその場で戻り、単体起動には影響しません。",
                         reverseShortcutLabel: "戻る")
        case .ko:
            return .init(allWindows: "모든 윈도우",
                         allWindowsCaption: "별도의 단축키로 모든 레이아웃에서 모든 앱의 윈도우를 차례로 전환합니다. 윈도우 필터는 계속 적용됩니다.",
                         reverseShortcut: "뒤로 이동 단축키",
                         reverseShortcutCaption: "앱 전환기나 모든 윈도우 전환기가 열려 있을 때 뒤로 이동할 전용 단축키를 사용합니다. 윈도우 전환 단축키와 같더라도 단독 윈도우 전환 동작은 그대로 유지됩니다.",
                         reverseShortcutLabel: "뒤로")
        case .zhHans:
            return .init(allWindows: "所有窗口",
                         allWindowsCaption: "使用独立快捷键，在任意布局中依次切换所有应用的窗口。窗口筛选条件仍然适用。",
                         reverseShortcut: "后退快捷键",
                         reverseShortcutCaption: "打开应用或所有窗口切换器时，使用专用快捷键向后退一步。如果与切换窗口快捷键相同，仅在切换器打开时生效，不影响单独切换当前应用窗口。",
                         reverseShortcutLabel: "后退")
        case .zhTW:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依序切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         reverseShortcut: "返回快捷鍵",
                         reverseShortcutCaption: "開啟 App 或所有視窗切換器時，使用專用快捷鍵向後退一步。若與切換視窗快捷鍵相同，只會在切換器開啟時退回，不影響單獨切換目前 App 視窗。",
                         reverseShortcutLabel: "返回")
        case .zhHK:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依次切換所有 App 的視窗。視窗篩選條件仍然適用。",
                         reverseShortcut: "返回快捷鍵",
                         reverseShortcutCaption: "開啟 App 或所有視窗切換器時，使用專用快捷鍵向後退一步。若與切換視窗快速鍵相同，只會在切換器開啟時退回，不影響單獨切換目前 App 視窗。",
                         reverseShortcutLabel: "返回")
        case .uk:
            return .init(allWindows: "Усі вікна",
                         allWindowsCaption: "Використовуйте окреме сполучення клавіш для перемикання між вікнами всіх програм у будь-якому вигляді перемикача. Фільтри вікон діють і надалі.",
                         reverseShortcut: "Сполучення для кроку назад",
                         reverseShortcutCaption: "Використовуйте окреме сполучення клавіш для кроку назад, коли відкрито перемикач програм або всіх вікон. Якщо воно збігається з Перемикати вікна, крок назад працює там, не змінюючи окремий виклик.",
                         reverseShortcutLabel: "Назад")
        }
    }
}
