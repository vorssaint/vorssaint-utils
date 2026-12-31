// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct QuitProtectionStrings {
    let name: String
    let description: String
    let intro: String
    let enabled: String
    let enabledCaption: String
    let mode: String
    let hold: String
    let doublePress: String
    let extraModifier: String
    let holdDuration: String
    let doublePressInterval: String
    let modifier: String
    let appScope: String
    let allApps: String
    let selectedOnly: String
    let allExceptSelected: String
    let exceptions: String
    let noExceptions: String
    let addApp: String
    let feedback: String
    let accessibilityCaption: String
    let holdQuitHUDFormat: String
    let holdCloseHUDFormat: String
    let doubleQuitHUDFormat: String
    let doubleCloseHUDFormat: String
    let extraQuitHUDFormat: String
    let extraCloseHUDFormat: String
    let cancelHint: String
    let releaseHint: String
    let shiftKey: String
    let optionKey: String
    let controlKey: String

    func holdHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        shortcut == .quit ? holdQuitHUDFormat : holdCloseHUDFormat
    }

    func doubleHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        shortcut == .quit ? doubleQuitHUDFormat : doubleCloseHUDFormat
    }

    func extraHUDFormat(for shortcut: QuitProtectionShortcut) -> String {
        shortcut == .quit ? extraQuitHUDFormat : extraCloseHUDFormat
    }

    static func make(_ language: AppLanguage) -> QuitProtectionStrings {
        FeatureStrings.quitProtection(language)
    }
}

extension FeatureStrings {
    static func quitProtection(_ language: AppLanguage) -> QuitProtectionStrings {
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
        case .ar: return .ar
        case .fa: return .fa
        }
    }
}

extension QuitProtectionStrings {
    static let enUS = QuitProtectionStrings(
        name: "Quit & close protection",
        description: "Protects ⌘Q and ⌘W from accidental presses",
        intro: "Configure each shortcut independently. The original action passes only after the selected confirmation.",
        enabled: "Protect this shortcut",
        enabledCaption: "Other Command shortcuts continue to work normally.",
        mode: "Confirmation mode",
        hold: "Hold to confirm",
        doublePress: "Double press",
        extraModifier: "Require extra modifier",
        holdDuration: "Hold duration",
        doublePressInterval: "Double press interval",
        modifier: "Extra modifier",
        appScope: "Applications",
        allApps: "All applications",
        selectedOnly: "Selected applications only",
        allExceptSelected: "All except selected applications",
        exceptions: "Selected applications",
        noExceptions: "No applications selected",
        addApp: "Add application…",
        feedback: "Show visual feedback",
        accessibilityCaption: "Protection uses Accessibility to observe only ⌘Q and ⌘W globally.",
        holdQuitHUDFormat: "Hold %@ to quit",
        holdCloseHUDFormat: "Hold %@ to close",
        doubleQuitHUDFormat: "Press %@ again to quit",
        doubleCloseHUDFormat: "Press %@ again to close",
        extraQuitHUDFormat: "Use %@ to quit",
        extraCloseHUDFormat: "Use %@ to close",
        cancelHint: "Esc cancels",
        releaseHint: "Release to confirm",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let nl = QuitProtectionStrings(
        name: "Bescherming tegen stoppen en sluiten",
        description: "Beschermt ⌘Q en ⌘W tegen onbedoeld indrukken",
        intro: "Configureer elke sneltoets afzonderlijk. De oorspronkelijke actie wordt pas na de gekozen bevestiging doorgegeven.",
        enabled: "Bescherm deze sneltoets",
        enabledCaption: "Andere Command-sneltoetsen blijven normaal werken.",
        mode: "Bevestigingsmodus",
        hold: "Houd ingedrukt om te bevestigen",
        doublePress: "Druk tweemaal",
        extraModifier: "Vereis extra speciale toets",
        holdDuration: "Vasthoudduur",
        doublePressInterval: "Interval voor dubbel drukken",
        modifier: "Extra speciale toets",
        appScope: "Apps",
        allApps: "Alle apps",
        selectedOnly: "Alleen geselecteerde apps",
        allExceptSelected: "Alle behalve geselecteerde apps",
        exceptions: "Geselecteerde apps",
        noExceptions: "Geen apps geselecteerd",
        addApp: "Voeg app toe…",
        feedback: "Toon visuele feedback",
        accessibilityCaption: "De bescherming gebruikt Toegankelijkheid om alleen ⌘Q en ⌘W overal te volgen.",
        holdQuitHUDFormat: "Houd %@ ingedrukt om te stoppen",
        holdCloseHUDFormat: "Houd %@ ingedrukt om te sluiten",
        doubleQuitHUDFormat: "Druk opnieuw op %@ om te stoppen",
        doubleCloseHUDFormat: "Druk opnieuw op %@ om te sluiten",
        extraQuitHUDFormat: "Gebruik %@ om te stoppen",
        extraCloseHUDFormat: "Gebruik %@ om te sluiten",
        cancelHint: "Esc annuleert",
        releaseHint: "Laat los om te bevestigen",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let ptBR = QuitProtectionStrings(
        name: "Proteção de encerramento",
        description: "Protege ⌘Q e ⌘W contra toques acidentais",
        intro: "Configure cada atalho separadamente. A ação original só passa depois da confirmação escolhida.",
        enabled: "Proteger este atalho",
        enabledCaption: "Outros atalhos com Command continuam funcionando normalmente.",
        mode: "Modo de confirmação",
        hold: "Segurar para confirmar",
        doublePress: "Pressionar duas vezes",
        extraModifier: "Exigir modificador extra",
        holdDuration: "Tempo pressionado",
        doublePressInterval: "Intervalo entre pressões",
        modifier: "Modificador extra",
        appScope: "Aplicativos",
        allApps: "Todos os aplicativos",
        selectedOnly: "Somente aplicativos selecionados",
        allExceptSelected: "Todos, exceto os selecionados",
        exceptions: "Aplicativos selecionados",
        noExceptions: "Nenhum aplicativo selecionado",
        addApp: "Adicionar aplicativo…",
        feedback: "Mostrar feedback visual",
        accessibilityCaption: "A proteção usa Acessibilidade para observar apenas ⌘Q e ⌘W globalmente.",
        holdQuitHUDFormat: "Segure %@ para encerrar",
        holdCloseHUDFormat: "Segure %@ para fechar",
        doubleQuitHUDFormat: "Pressione %@ novamente para encerrar",
        doubleCloseHUDFormat: "Pressione %@ novamente para fechar",
        extraQuitHUDFormat: "Use %@ para encerrar",
        extraCloseHUDFormat: "Use %@ para fechar",
        cancelHint: "Esc cancela",
        releaseHint: "Solte para confirmar",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let es = QuitProtectionStrings(
        name: "Protección de cierre",
        description: "Protege ⌘Q y ⌘W contra pulsaciones accidentales",
        intro: "Configura cada atajo de forma independiente. La acción original solo se ejecuta tras la confirmación elegida.",
        enabled: "Proteger este atajo",
        enabledCaption: "Otros atajos con Command siguen funcionando con normalidad.",
        mode: "Modo de confirmación",
        hold: "Mantener para confirmar",
        doublePress: "Pulsar dos veces",
        extraModifier: "Requerir modificador adicional",
        holdDuration: "Tiempo de pulsación",
        doublePressInterval: "Intervalo entre pulsaciones",
        modifier: "Modificador adicional",
        appScope: "Aplicaciones",
        allApps: "Todas las aplicaciones",
        selectedOnly: "Solo aplicaciones seleccionadas",
        allExceptSelected: "Todas excepto las seleccionadas",
        exceptions: "Aplicaciones seleccionadas",
        noExceptions: "Ninguna aplicación seleccionada",
        addApp: "Añadir aplicación…",
        feedback: "Mostrar respuesta visual",
        accessibilityCaption: "La protección utiliza Accesibilidad para supervisar solo ⌘Q y ⌘W de forma global.",
        holdQuitHUDFormat: "Mantén %@ para salir",
        holdCloseHUDFormat: "Mantén %@ para cerrar",
        doubleQuitHUDFormat: "Pulsa %@ de nuevo para salir",
        doubleCloseHUDFormat: "Pulsa %@ de nuevo para cerrar",
        extraQuitHUDFormat: "Usa %@ para salir",
        extraCloseHUDFormat: "Usa %@ para cerrar",
        cancelHint: "Esc cancela",
        releaseHint: "Suelta para confirmar",
        shiftKey: "Mayúsculas",
        optionKey: "Opción",
        controlKey: "Control"
    )

    static let ca = QuitProtectionStrings(
        name: "Protecció de sortida",
        description: "Protegeix ⌘Q i ⌘W de les premudes accidentals",
        intro: "Configura cada drecera per separat. L’acció original només s’executa després de la confirmació seleccionada.",
        enabled: "Protegeix aquesta drecera",
        enabledCaption: "Les altres dreceres amb la tecla Ordre continuen funcionant amb normalitat.",
        mode: "Mode de confirmació",
        hold: "Mantén premut per confirmar",
        doublePress: "Prem dues vegades",
        extraModifier: "Requereix una tecla de modificació addicional",
        holdDuration: "Durada de la premuda",
        doublePressInterval: "Interval entre premudes",
        modifier: "Tecla de modificació addicional",
        appScope: "Apps",
        allApps: "Totes les apps",
        selectedOnly: "Només les apps seleccionades",
        allExceptSelected: "Totes excepte les seleccionades",
        exceptions: "Apps seleccionades",
        noExceptions: "Cap app seleccionada",
        addApp: "Afegeix una app…",
        feedback: "Mostra una resposta visual",
        accessibilityCaption: "La protecció utilitza el permís d’Accessibilitat per observar només ⌘Q i ⌘W a tot el sistema.",
        holdQuitHUDFormat: "Mantén premut %@ per sortir",
        holdCloseHUDFormat: "Mantén premut %@ per tancar",
        doubleQuitHUDFormat: "Prem %@ de nou per sortir",
        doubleCloseHUDFormat: "Prem %@ de nou per tancar",
        extraQuitHUDFormat: "Fes servir %@ per sortir",
        extraCloseHUDFormat: "Fes servir %@ per tancar",
        cancelHint: "Esc per cancel·lar",
        releaseHint: "Deixa anar per confirmar",
        shiftKey: "Majúscules",
        optionKey: "Opció",
        controlKey: "Control"
    )

    static let sk = QuitProtectionStrings(
        name: "Ochrana pred ukončením a zatvorením",
        description: "Chráni ⌘Q a ⌘W pred náhodným stlačením",
        intro: "Nastavte každú skratku samostatne. Pôvodná akcia sa vykoná až po zvolenom potvrdení.",
        enabled: "Chrániť túto skratku",
        enabledCaption: "Ostatné skratky s Command fungujú bez zmeny.",
        mode: "Režim potvrdenia",
        hold: "Podržať na potvrdenie",
        doublePress: "Dvojité stlačenie",
        extraModifier: "Vyžadovať ďalší modifikátor",
        holdDuration: "Doba podržania",
        doublePressInterval: "Interval medzi stlačeniami",
        modifier: "Ďalší modifikátor",
        appScope: "Aplikácie",
        allApps: "Všetky aplikácie",
        selectedOnly: "Iba vybrané aplikácie",
        allExceptSelected: "Všetky okrem vybraných aplikácií",
        exceptions: "Vybrané aplikácie",
        noExceptions: "Nie sú vybrané žiadne aplikácie",
        addApp: "Pridať aplikáciu…",
        feedback: "Zobraziť vizuálnu spätnú väzbu",
        accessibilityCaption: "Ochrana používa Prístupnosť na sledovanie iba ⌘Q a ⌘W globálne.",
        holdQuitHUDFormat: "Podržte %@ na ukončenie",
        holdCloseHUDFormat: "Podržte %@ na zatvorenie",
        doubleQuitHUDFormat: "Stlačte %@ znova na ukončenie",
        doubleCloseHUDFormat: "Stlačte %@ znova na zatvorenie",
        extraQuitHUDFormat: "Použite %@ na ukončenie",
        extraCloseHUDFormat: "Použite %@ na zatvorenie",
        cancelHint: "Esc zruší",
        releaseHint: "Uvoľnením potvrdíte",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let cs = QuitProtectionStrings(
        name: "Ochrana před ukončením a zavřením",
        description: "Chrání ⌘Q a ⌘W před náhodným stisknutím",
        intro: "Nastavte každou zkratku samostatně. Původní akce se provede až po zvoleném potvrzení.",
        enabled: "Chránit tuto zkratku",
        enabledCaption: "Ostatní zkratky s Command fungují beze změny.",
        mode: "Režim potvrzení",
        hold: "Podržet pro potvrzení",
        doublePress: "Dvojité stisknutí",
        extraModifier: "Vyžadovat další modifikátor",
        holdDuration: "Doba podržení",
        doublePressInterval: "Interval mezi stisky",
        modifier: "Další modifikátor",
        appScope: "Aplikace",
        allApps: "Všechny aplikace",
        selectedOnly: "Pouze vybrané aplikace",
        allExceptSelected: "Všechny kromě vybraných aplikací",
        exceptions: "Vybrané aplikace",
        noExceptions: "Nejsou vybrány žádné aplikace",
        addApp: "Přidat aplikaci…",
        feedback: "Zobrazit vizuální zpětnou vazbu",
        accessibilityCaption: "Ochrana používá Zpřístupnění ke sledování pouze ⌘Q a ⌘W globálně.",
        holdQuitHUDFormat: "Podržte %@ pro ukončení",
        holdCloseHUDFormat: "Podržte %@ pro zavření",
        doubleQuitHUDFormat: "Stiskněte %@ znovu pro ukončení",
        doubleCloseHUDFormat: "Stiskněte %@ znovu pro zavření",
        extraQuitHUDFormat: "Použijte %@ pro ukončení",
        extraCloseHUDFormat: "Použijte %@ pro zavření",
        cancelHint: "Esc zruší",
        releaseHint: "Uvolněním potvrdíte",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let de = QuitProtectionStrings(
        name: "Beenden- & Schließen-Schutz",
        description: "Schützt ⌘Q und ⌘W vor versehentlichem Drücken",
        intro: "Konfigurieren Sie jeden Kurzbefehl unabhängig. Die ursprüngliche Aktion wird erst nach der Bestätigung ausgeführt.",
        enabled: "Diesen Kurzbefehl schützen",
        enabledCaption: "Andere Befehle mit der Command-Taste funktionieren weiterhin normal.",
        mode: "Bestätigungsmodus",
        hold: "Halten zum Bestätigen",
        doublePress: "Zweimal drücken",
        extraModifier: "Zusätzliche Sondertaste erfordern",
        holdDuration: "Haltedauer",
        doublePressInterval: "Intervall zwischen Betätigungen",
        modifier: "Zusätzliche Sondertaste",
        appScope: "Programme",
        allApps: "Alle Programme",
        selectedOnly: "Nur ausgewählte Programme",
        allExceptSelected: "Alle außer ausgewählten Programmen",
        exceptions: "Ausgewählte Programme",
        noExceptions: "Keine Programme ausgewählt",
        addApp: "Programm hinzufügen…",
        feedback: "Visuelles Feedback anzeigen",
        accessibilityCaption: "Der Schutz nutzt Bedienungshilfen, um nur ⌘Q und ⌘W global zu überwachen.",
        holdQuitHUDFormat: "%@ halten zum Beenden",
        holdCloseHUDFormat: "%@ halten zum Schließen",
        doubleQuitHUDFormat: "%@ erneut drücken zum Beenden",
        doubleCloseHUDFormat: "%@ erneut drücken zum Schließen",
        extraQuitHUDFormat: "%@ verwenden zum Beenden",
        extraCloseHUDFormat: "%@ verwenden zum Schließen",
        cancelHint: "Esc bricht ab",
        releaseHint: "Loslassen zum Bestätigen",
        shiftKey: "Umschalttaste",
        optionKey: "Wahltaste",
        controlKey: "Control"
    )

    static let fr = QuitProtectionStrings(
        name: "Protection fermeture et quitter",
        description: "Protège ⌘Q et ⌘W contre les frappes accidentelles",
        intro: "Configurez chaque raccourci indépendamment. L’action originale ne passe qu’après la confirmation choisie.",
        enabled: "Protéger ce raccourci",
        enabledCaption: "Les autres raccourcis avec Command continuent de fonctionner normalement.",
        mode: "Mode de confirmation",
        hold: "Maintenir pour confirmer",
        doublePress: "Appuyer deux fois",
        extraModifier: "Exiger une touche de modification",
        holdDuration: "Durée de maintien",
        doublePressInterval: "Intervalle entre les frappes",
        modifier: "Touche de modification",
        appScope: "Applications",
        allApps: "Toutes les applications",
        selectedOnly: "Applications sélectionnées uniquement",
        allExceptSelected: "Toutes sauf les applications sélectionnées",
        exceptions: "Applications sélectionnées",
        noExceptions: "Aucune application sélectionnée",
        addApp: "Ajouter une application…",
        feedback: "Afficher le retour visuel",
        accessibilityCaption: "La protection utilise Accessibilité pour observer uniquement ⌘Q et ⌘W globalement.",
        holdQuitHUDFormat: "Maintenez %@ pour quitter",
        holdCloseHUDFormat: "Maintenez %@ pour fermer",
        doubleQuitHUDFormat: "Appuyez à nouveau sur %@ pour quitter",
        doubleCloseHUDFormat: "Appuyez à nouveau sur %@ pour fermer",
        extraQuitHUDFormat: "Utilisez %@ pour quitter",
        extraCloseHUDFormat: "Utilisez %@ pour fermer",
        cancelHint: "Échap pour annuler",
        releaseHint: "Relâchez pour confirmer",
        shiftKey: "Maj",
        optionKey: "Option",
        controlKey: "Contrôle"
    )

    static let it = QuitProtectionStrings(
        name: "Protezione chiusura e uscita",
        description: "Protegge ⌘Q e ⌘W da pressioni accidentali",
        intro: "Configura ogni abbreviazione in modo indipendente. L’azione originale viene eseguita solo dopo la conferma.",
        enabled: "Proteggi questa abbreviazione",
        enabledCaption: "Le altre abbreviazioni con Command continuano a funzionare normalmente.",
        mode: "Modalità di conferma",
        hold: "Tieni premuto per confermare",
        doublePress: "Premi due volte",
        extraModifier: "Richiedi modificatore aggiuntivo",
        holdDuration: "Durata della pressione",
        doublePressInterval: "Intervallo tra le pressioni",
        modifier: "Modificatore aggiuntivo",
        appScope: "Applicazioni",
        allApps: "Tutte le applicazioni",
        selectedOnly: "Solo applicazioni selezionate",
        allExceptSelected: "Tutte tranne quelle selezionate",
        exceptions: "Applicazioni selezionate",
        noExceptions: "Nessuna applicazione selezionata",
        addApp: "Aggiungi applicazione…",
        feedback: "Mostra feedback visivo",
        accessibilityCaption: "La protezione usa Accessibilità per osservare solo ⌘Q e ⌘W a livello globale.",
        holdQuitHUDFormat: "Tieni premuto %@ per uscire",
        holdCloseHUDFormat: "Tieni premuto %@ per chiudere",
        doubleQuitHUDFormat: "Premi di nuovo %@ per uscire",
        doubleCloseHUDFormat: "Premi di nuovo %@ per chiudere",
        extraQuitHUDFormat: "Usa %@ per uscire",
        extraCloseHUDFormat: "Usa %@ per chiudere",
        cancelHint: "Esc annulla",
        releaseHint: "Rilascia per confermare",
        shiftKey: "Maiuscole",
        optionKey: "Opzione",
        controlKey: "Controllo"
    )

    static let tr = QuitProtectionStrings(
        name: "Kapatma ve çıkış koruması",
        description: "⌘Q ve ⌘W kısayollarını yanlışlıkla basılmaya karşı korur",
        intro: "Her kısayolu bağımsız yapılandırın. Asıl eylem yalnızca seçilen onaydan sonra iletilir.",
        enabled: "Bu kısayolu koru",
        enabledCaption: "Diğer Command kısayolları normal şekilde çalışmaya devam eder.",
        mode: "Onay modu",
        hold: "Onaylamak için basılı tutun",
        doublePress: "İki kez basın",
        extraModifier: "Ek niteleyici tuş iste",
        holdDuration: "Basılı tutma süresi",
        doublePressInterval: "Basma aralığı",
        modifier: "Ek niteleyici",
        appScope: "Uygulamalar",
        allApps: "Tüm uygulamalar",
        selectedOnly: "Yalnızca seçilen uygulamalar",
        allExceptSelected: "Seçilenler dışındaki tümü",
        exceptions: "Seçilen uygulamalar",
        noExceptions: "Hiçbir uygulama seçilmedi",
        addApp: "Uygulama ekle…",
        feedback: "Görsel geri bildirim göster",
        accessibilityCaption: "Koruma, yalnızca ⌘Q ve ⌘W tuşlarını izlemek için Erişilebilirlik kullanır.",
        holdQuitHUDFormat: "Çıkmak için %@ basılı tutun",
        holdCloseHUDFormat: "Kapatmak için %@ basılı tutun",
        doubleQuitHUDFormat: "Çıkmak için tekrar %@ basın",
        doubleCloseHUDFormat: "Kapatmak için tekrar %@ basın",
        extraQuitHUDFormat: "Çıkmak için %@ kullanın",
        extraCloseHUDFormat: "Kapatmak için %@ kullanın",
        cancelHint: "Esc iptal eder",
        releaseHint: "Onaylamak için bırakın",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let ru = QuitProtectionStrings(
        name: "Защита от закрытия",
        description: "Защищает ⌘Q и ⌘W от случайного нажатия",
        intro: "Настройте каждое сочетание отдельно. Исходное действие выполняется только после подтверждения.",
        enabled: "Защитить это сочетание",
        enabledCaption: "Остальные сочетания с Command продолжают работать как обычно.",
        mode: "Режим подтверждения",
        hold: "Удержание для подтверждения",
        doublePress: "Двойное нажатие",
        extraModifier: "Требовать доп. клавишу",
        holdDuration: "Время удержания",
        doublePressInterval: "Интервал между нажатиями",
        modifier: "Дополнительная клавиша",
        appScope: "Приложения",
        allApps: "Все приложения",
        selectedOnly: "Только выбранные приложения",
        allExceptSelected: "Все, кроме выбранных",
        exceptions: "Выбранные приложения",
        noExceptions: "Приложения не выбраны",
        addApp: "Добавить приложение…",
        feedback: "Показывать подсказку",
        accessibilityCaption: "Защита использует Универсальный доступ только для отслеживания ⌘Q и ⌘W.",
        holdQuitHUDFormat: "Удерживайте %@ для выхода",
        holdCloseHUDFormat: "Удерживайте %@ для закрытия",
        doubleQuitHUDFormat: "Нажмите %@ ещё раз для выхода",
        doubleCloseHUDFormat: "Нажмите %@ ещё раз для закрытия",
        extraQuitHUDFormat: "Используйте %@ для выхода",
        extraCloseHUDFormat: "Используйте %@ для закрытия",
        cancelHint: "Esc отменяет",
        releaseHint: "Отпустите для подтверждения",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let ja = QuitProtectionStrings(
        name: "終了・閉じるの誤操作防止",
        description: "⌘Q と ⌘W の誤入力を防止します",
        intro: "ショートカットごとに個別に設定できます。確認操作を行ってから元の操作が実行されます。",
        enabled: "このショートカットを保護",
        enabledCaption: "その他の Command ショートカットは通常どおり動作します。",
        mode: "確認モード",
        hold: "長押しで確認",
        doublePress: "2回押して確認",
        extraModifier: "追加の修飾キーを要求",
        holdDuration: "長押し時間",
        doublePressInterval: "連続入力の間隔",
        modifier: "追加の修飾キー",
        appScope: "対象アプリケーション",
        allApps: "すべてのアプリケーション",
        selectedOnly: "選択したアプリケーションのみ",
        allExceptSelected: "選択したアプリケーション以外すべて",
        exceptions: "選択したアプリケーション",
        noExceptions: "アプリケーションが選択されていません",
        addApp: "アプリケーションを追加…",
        feedback: "視覚的フィードバックを表示",
        accessibilityCaption: "この機能はアクセシビリティを使用して ⌘Q と ⌘W のみをグローバルに監視します。",
        holdQuitHUDFormat: "終了するには %@ を長押し",
        holdCloseHUDFormat: "閉じるには %@ を長押し",
        doubleQuitHUDFormat: "終了するにはもう一度 %@ を入力",
        doubleCloseHUDFormat: "閉じるにはもう一度 %@ を入力",
        extraQuitHUDFormat: "終了するには %@ を使用",
        extraCloseHUDFormat: "閉じるには %@ を使用",
        cancelHint: "Esc でキャンセル",
        releaseHint: "離して確認",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let ko = QuitProtectionStrings(
        name: "종료 및 닫기 보호",
        description: "⌘Q 및 ⌘W의 실수 입력을 방지합니다",
        intro: "각 단축키를 개별적으로 설정합니다. 선택한 확인 동작을 완료해야 원래 동작이 실행됩니다.",
        enabled: "이 단축키 보호",
        enabledCaption: "다른 Command 단축키는 정상적으로 작동합니다.",
        mode: "확인 방식",
        hold: "길게 눌러 확인",
        doublePress: "두 번 눌러 확인",
        extraModifier: "추가 보조 키 필요",
        holdDuration: "길게 누르는 시간",
        doublePressInterval: "입력 간격",
        modifier: "추가 보조 키",
        appScope: "응용 프로그램",
        allApps: "모든 응용 프로그램",
        selectedOnly: "선택한 응용 프로그램만",
        allExceptSelected: "선택한 응용 프로그램 제외 전체",
        exceptions: "선택한 응용 프로그램",
        noExceptions: "선택된 응용 프로그램 없음",
        addApp: "응용 프로그램 추가…",
        feedback: "시각적 피드백 표시",
        accessibilityCaption: "이 기능은 손쉬운 사용을 사용하여 ⌘Q 및 ⌘W만 전역적으로 감지합니다.",
        holdQuitHUDFormat: "종료하려면 %@ 길게 누르기",
        holdCloseHUDFormat: "닫으려면 %@ 길게 누르기",
        doubleQuitHUDFormat: "종료하려면 %@ 다시 누르기",
        doubleCloseHUDFormat: "닫으려면 %@ 다시 누르기",
        extraQuitHUDFormat: "종료하려면 %@ 사용",
        extraCloseHUDFormat: "닫으려면 %@ 사용",
        cancelHint: "Esc 취소",
        releaseHint: "손을 떼어 확인",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let zhHans = QuitProtectionStrings(
        name: "退出与关闭保护",
        description: "防止误按 ⌘Q 和 ⌘W",
        intro: "可单独配置每个快捷键。仅在完成选定的确认操作后才执行原操作。",
        enabled: "保护此快捷键",
        enabledCaption: "其他 Command 快捷键仍可正常使用。",
        mode: "确认模式",
        hold: "按住以确认",
        doublePress: "连按两次",
        extraModifier: "需要额外修饰键",
        holdDuration: "按住时长",
        doublePressInterval: "连按间隔",
        modifier: "额外修饰键",
        appScope: "App",
        allApps: "所有 App",
        selectedOnly: "仅所选 App",
        allExceptSelected: "除所选外的所有 App",
        exceptions: "所选 App",
        noExceptions: "未选择任何 App",
        addApp: "添加 App…",
        feedback: "显示视觉反馈",
        accessibilityCaption: "该保护功能使用辅助功能仅全局监听 ⌘Q 和 ⌘W。",
        holdQuitHUDFormat: "按住 %@ 以退出",
        holdCloseHUDFormat: "按住 %@ 以关闭",
        doubleQuitHUDFormat: "再次按 %@ 以退出",
        doubleCloseHUDFormat: "再次按 %@ 以关闭",
        extraQuitHUDFormat: "使用 %@ 以退出",
        extraCloseHUDFormat: "使用 %@ 以关闭",
        cancelHint: "Esc 取消",
        releaseHint: "松开以确认",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let zhTW = QuitProtectionStrings(
        name: "結束與關閉保護",
        description: "防止誤按 ⌘Q 和 ⌘W",
        intro: "可單獨設定每個快速鍵。僅在完成選定的確認動作後才執行原動作。",
        enabled: "保護此快速鍵",
        enabledCaption: "其他 Command 快速鍵仍可正常使用。",
        mode: "確認模式",
        hold: "按住以確認",
        doublePress: "連按兩次",
        extraModifier: "需要額外變更鍵",
        holdDuration: "按住時間",
        doublePressInterval: "連按間隔",
        modifier: "額外變更鍵",
        appScope: "應用程式",
        allApps: "所有應用程式",
        selectedOnly: "僅所選應用程式",
        allExceptSelected: "除所選外的所有應用程式",
        exceptions: "所選應用程式",
        noExceptions: "未選取任何應用程式",
        addApp: "加入應用程式…",
        feedback: "顯示視覺回饋",
        accessibilityCaption: "該保護功能使用輔助使用僅全域監聽 ⌘Q 和 ⌘W。",
        holdQuitHUDFormat: "按住 %@ 以結束",
        holdCloseHUDFormat: "按住 %@ 以關閉",
        doubleQuitHUDFormat: "再次按 %@ 以結束",
        doubleCloseHUDFormat: "再次按 %@ 以關閉",
        extraQuitHUDFormat: "使用 %@ 以結束",
        extraCloseHUDFormat: "使用 %@ 以關閉",
        cancelHint: "Esc 取消",
        releaseHint: "放開以確認",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let zhHK = QuitProtectionStrings(
        name: "結束與關閉保護",
        description: "防止誤按 ⌘Q 和 ⌘W",
        intro: "可單獨設定每個快捷鍵。僅在完成選定的確認動作後才執行原動作。",
        enabled: "保護此快捷鍵",
        enabledCaption: "其他 Command 快捷鍵仍可正常使用。",
        mode: "確認模式",
        hold: "按住以確認",
        doublePress: "連按兩次",
        extraModifier: "需要額外修飾鍵",
        holdDuration: "按住時間",
        doublePressInterval: "連按間隔",
        modifier: "額外修飾鍵",
        appScope: "應用程式",
        allApps: "所有應用程式",
        selectedOnly: "僅所選應用程式",
        allExceptSelected: "除所選外的所有應用程式",
        exceptions: "所選應用程式",
        noExceptions: "未選取任何應用程式",
        addApp: "加入應用程式…",
        feedback: "顯示視覺回饋",
        accessibilityCaption: "該保護功能使用輔助使用僅全域監聽 ⌘Q 和 ⌘W。",
        holdQuitHUDFormat: "按住 %@ 以結束",
        holdCloseHUDFormat: "按住 %@ 以關閉",
        doubleQuitHUDFormat: "再次按 %@ 以結束",
        doubleCloseHUDFormat: "再次按 %@ 以關閉",
        extraQuitHUDFormat: "使用 %@ 以結束",
        extraCloseHUDFormat: "使用 %@ 以關閉",
        cancelHint: "Esc 取消",
        releaseHint: "放開以確認",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let uk = QuitProtectionStrings(
        name: "Захист від виходу та закриття",
        description: "Захищає ⌘Q та ⌘W від випадкових натискань",
        intro: "Налаштуйте кожне клавіатурне скорочення окремо. Початкова дія виконується лише після вибраного підтвердження.",
        enabled: "Захищати це клавіатурне скорочення",
        enabledCaption: "Інші клавіатурні скорочення з Command продовжують працювати як зазвичай.",
        mode: "Режим підтвердження",
        hold: "Утримувати для підтвердження",
        doublePress: "Натиснути двічі",
        extraModifier: "Вимагати додаткову клавішу-модифікатор",
        holdDuration: "Тривалість утримання",
        doublePressInterval: "Інтервал подвійного натискання",
        modifier: "Додаткова клавіша-модифікатор",
        appScope: "Програми",
        allApps: "Усі програми",
        selectedOnly: "Лише вибрані програми",
        allExceptSelected: "Усі, крім вибраних програм",
        exceptions: "Вибрані програми",
        noExceptions: "Не вибрано жодної програми",
        addApp: "Додати програму…",
        feedback: "Показувати візуальний відгук",
        accessibilityCaption: "Для захисту використовується дозвіл «Доступність», щоб глобально відстежувати лише ⌘Q та ⌘W.",
        holdQuitHUDFormat: "Утримуйте %@, щоб завершити програму",
        holdCloseHUDFormat: "Утримуйте %@, щоб закрити вікно",
        doubleQuitHUDFormat: "Натисніть %@ ще раз, щоб завершити програму",
        doubleCloseHUDFormat: "Натисніть %@ ще раз, щоб закрити вікно",
        extraQuitHUDFormat: "Використайте %@, щоб завершити програму",
        extraCloseHUDFormat: "Використайте %@, щоб закрити вікно",
        cancelHint: "Esc скасовує",
        releaseHint: "Відпустіть для підтвердження",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control"
    )

    static let ar = QuitProtectionStrings(
        name: "الحماية من الإنهاء والإغلاق",
        description: "يحمي ⌘Q و⌘W من الضغطات غير المقصودة",
        intro: "اضبط كل اختصار على حدة. ولا يمر الإجراء الأصلي إلا بعد التأكيد المحدد.",
        enabled: "حماية هذا الاختصار",
        enabledCaption: "تواصل اختصارات Command الأخرى عملها بشكل طبيعي.",
        mode: "وضع التأكيد",
        hold: "الاستمرار بالضغط للتأكيد",
        doublePress: "ضغطة مزدوجة",
        extraModifier: "طلب مفتاح تعديل إضافي",
        holdDuration: "مدة الضغط",
        doublePressInterval: "الفاصل بين الضغطتين",
        modifier: "مفتاح التعديل الإضافي",
        appScope: "التطبيقات",
        allApps: "كل التطبيقات",
        selectedOnly: "التطبيقات المحددة فقط",
        allExceptSelected: "كل التطبيقات عدا المحددة",
        exceptions: "التطبيقات المحددة",
        noExceptions: "لم يتم تحديد أي تطبيق",
        addApp: "إضافة تطبيق…",
        feedback: "إظهار تأكيد مرئي",
        accessibilityCaption: "تستخدم الحماية تسهيلات الاستخدام لمراقبة ⌘Q و⌘W عامةً فقط.",
        holdQuitHUDFormat: "استمر بالضغط على \u{2068}%@\u{2069} للإنهاء",
        holdCloseHUDFormat: "استمر بالضغط على \u{2068}%@\u{2069} للإغلاق",
        doubleQuitHUDFormat: "اضغط \u{2068}%@\u{2069} مجددًا للإنهاء",
        doubleCloseHUDFormat: "اضغط \u{2068}%@\u{2069} مجددًا للإغلاق",
        extraQuitHUDFormat: "استخدم \u{2068}%@\u{2069} للإنهاء",
        extraCloseHUDFormat: "استخدم \u{2068}%@\u{2069} للإغلاق",
        cancelHint: "\u{200F}Esc للإلغاء",
        releaseHint: "أفلِت للتأكيد",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control")

    static let fa = QuitProtectionStrings(
        name: "محافظت از خروج و بستن",
        description: "\u{200F}⌘Q و ⌘W را از فشردن اتفاقی محافظت می‌کند",
        intro: "هر میان‌بر را مستقل پیکربندی کنید. کنش اصلی فقط پس از تأیید انتخاب‌شده عبور می‌کند.",
        enabled: "محافظت از این میان‌بر",
        enabledCaption: "میان‌بُرهای Command دیگر عادی کار می‌کنند.",
        mode: "حالت تأیید",
        hold: "نگه داشتن برای تأیید",
        doublePress: "فشار دوبار",
        extraModifier: "نیاز به کلید تغییردهندهٔ اضافی",
        holdDuration: "مدت نگه داشتن",
        doublePressInterval: "فاصلهٔ فشار دوبار",
        modifier: "کلید تغییردهندهٔ اضافی",
        appScope: "برنامه‌ها",
        allApps: "همهٔ برنامه‌ها",
        selectedOnly: "فقط برنامه‌های انتخاب‌شده",
        allExceptSelected: "همه به‌جز برنامه‌های انتخاب‌شده",
        exceptions: "برنامه‌های انتخاب‌شده",
        noExceptions: "برنامه‌ای انتخاب نشده",
        addApp: "افزودن برنامه…",
        feedback: "نمایش بازخورد دیداری",
        accessibilityCaption: "محافظت از دسترس‌پذیری استفاده می‌کند تا فقط ⌘Q و ⌘W را به‌صورت سراسری زیر نظر بگیرد.",
        holdQuitHUDFormat: "برای خروج \u{2068}%@\u{2069} را نگه دارید",
        holdCloseHUDFormat: "برای بستن \u{2068}%@\u{2069} را نگه دارید",
        doubleQuitHUDFormat: "برای خروج \u{2068}%@\u{2069} را دوباره بزنید",
        doubleCloseHUDFormat: "برای بستن \u{2068}%@\u{2069} را دوباره بزنید",
        extraQuitHUDFormat: "برای خروج از \u{2068}%@\u{2069} استفاده کنید",
        extraCloseHUDFormat: "برای بستن از \u{2068}%@\u{2069} استفاده کنید",
        cancelHint: "\u{200F}Esc لغو می‌کند",
        releaseHint: "برای تأیید رها کنید",
        shiftKey: "Shift",
        optionKey: "Option",
        controlKey: "Control")
}
