// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct KeepAwakeAutomationStrings {
    let automationSection: String
    let automationCaption: String
    let automationOff: String
    let externalDisplayToggle: String
    let externalDisplayActive: String
    let powerToggle: String
    let powerActive: String
    let powerDisconnectDelay: String
    let waitingForPower: String
    let runningAppsToggle: String
    let runningAppsActive: String
    let runningAppsListTitle: String
    let runningAppsAddButton: String
    let runningAppsRemoveButton: String
    let runningAppsListCaption: String
    let automationActive: String
    let pauseWhenLockedToggle: String
    let pauseWhenLockedCaption: String
    let matchAny: String
    let matchAll: String
    let automationCaptionAll: String

    /// The caption under the condition tiles. The Any wording predates the
    /// match mode and would lie about an All setup, so it is chosen here
    /// rather than read straight out of the struct (issue #1587).
    func caption(requireAll: Bool) -> String {
        requireAll ? automationCaptionAll : automationCaption
    }

    func activeStatus(for conditions: Set<KeepAwakeAutomationCondition>, waitingForPower: Bool) -> String {
        if waitingForPower { return self.waitingForPower }
        if conditions == [.externalDisplay] { return externalDisplayActive }
        if conditions == [.power] { return powerActive }
        if conditions == [.runningApps] { return runningAppsActive }
        return automationActive
    }
}

struct KeepAwakeDisplaySleepStrings {
    let allowDisplaySleep: String
    let allowDisplaySleepCaption: String
}

struct KeepAwakeCommandLineStrings {
    let allowCommand: String
    let allowCommandCaption: String
}

extension FeatureStrings {
    static func keepAwakeAutomation(_ language: AppLanguage) -> KeepAwakeAutomationStrings {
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

    static func keepAwakeCommandLine(_ language: AppLanguage) -> KeepAwakeCommandLineStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        }
    }

    static func keepAwakeDisplaySleep(_ language: AppLanguage) -> KeepAwakeDisplaySleepStrings {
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

extension KeepAwakeDisplaySleepStrings {
    static let enUS = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Allow the display to sleep",
        allowDisplaySleepCaption: "Keeps the Mac awake while the display follows its normal sleep timer."
    )

    static let nl = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Sta sluimerstand van beeldscherm toe",
        allowDisplaySleepCaption: "Houdt de Mac wakker terwijl het beeldscherm de normale sluimertimer volgt."
    )

    static let ptBR = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Permitir que a tela apague",
        allowDisplaySleepCaption: "Mantém o Mac acordado enquanto a tela segue o tempo de repouso normal."
    )

    static let tr = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Ekranın uyumasına izin ver",
        allowDisplaySleepCaption: "Mac uyanık kalırken ekran normal uyku süresini izler."
    )

    static let ru = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Разрешить дисплею выключаться",
        allowDisplaySleepCaption: "Mac остаётся активным, а дисплей выключается по обычному таймеру."
    )

    static let es = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Permitir que la pantalla se apague",
        allowDisplaySleepCaption: "Mantiene el Mac activo mientras la pantalla sigue su temporizador de reposo habitual."
    )

    static let ca = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Permet que la pantalla entri en repòs",
        allowDisplaySleepCaption: "Manté el Mac actiu mentre la pantalla segueix el temporitzador de repòs habitual."
    )

    static let sk = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Povoliť uspatie displeja",
        allowDisplaySleepCaption: "Udržiava Mac v bdelom stave, zatiaľ čo displej sa riadi bežným časovačom uspávania."
    )

    static let cs = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Povolit uspání displeje",
        allowDisplaySleepCaption: "Udržuje Mac v bdělém stavu, zatímco displej se řídí běžným časovačem uspání."
    )

    static let de = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Display-Ruhezustand erlauben",
        allowDisplaySleepCaption: "Hält den Mac wach, während sich das Display nach der üblichen Zeit ausschaltet."
    )

    static let fr = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Autoriser l’écran à s’éteindre",
        allowDisplaySleepCaption: "Garde le Mac éveillé pendant que l’écran suit son délai d’extinction habituel."
    )

    static let it = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Consenti lo spegnimento dello schermo",
        allowDisplaySleepCaption: "Mantiene attivo il Mac mentre lo schermo segue il normale timer di stop."
    )

    static let ja = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "ディスプレイのスリープを許可",
        allowDisplaySleepCaption: "Macをスリープさせず、ディスプレイは通常の時間で消灯します。"
    )

    static let ko = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "디스플레이 잠자기 허용",
        allowDisplaySleepCaption: "Mac은 깨어 있는 상태를 유지하고 디스플레이는 평소 시간에 꺼집니다."
    )

    static let zhHans = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允许显示器休眠",
        allowDisplaySleepCaption: "Mac 保持唤醒，显示器仍按正常时间关闭。"
    )

    static let zhTW = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允許顯示器進入睡眠",
        allowDisplaySleepCaption: "Mac 保持喚醒，顯示器仍會依正常時間關閉。"
    )

    static let zhHK = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允許顯示器進入睡眠",
        allowDisplaySleepCaption: "Mac 保持喚醒，顯示器仍會按正常時間關閉。"
    )
    static let uk = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Дозволити дисплею засинати",
        allowDisplaySleepCaption: "Не дає Mac заснути, поки дисплей слідує своєму звичайному таймеру сну."
    )
}

extension KeepAwakeAutomationStrings {
    static let enUS = KeepAwakeAutomationStrings(
        automationSection: "Automation",
        automationCaption: "Starts when any selected condition is active.",
        automationOff: "Off",
        externalDisplayToggle: "External display",
        externalDisplayActive: "Active while an external display is connected",
        powerToggle: "Power",
        powerActive: "Active while connected to power",
        powerDisconnectDelay: "Delay after unplugging power",
        waitingForPower: "Waiting for power to return…",
        runningAppsToggle: "Applications",
        runningAppsActive: "Active while a selected app is running",
        runningAppsListTitle: "Selected apps",
        runningAppsAddButton: "Add an app…",
        runningAppsRemoveButton: "Remove",
        runningAppsListCaption: "Keep Awake starts while any of these apps is open, even in the background.",
        automationActive: "Active because an automatic condition is met",
        pauseWhenLockedToggle: "Pause while the Mac is locked",
        pauseWhenLockedCaption: "Follows normal sleep rules while locked and resumes the remaining session after you unlock.",
        matchAny: "Any",
        matchAll: "All",
        automationCaptionAll: "Starts only when every selected condition is active."
    )

    static let nl = KeepAwakeAutomationStrings(
        automationSection: "Automatisering",
        automationCaption: "Start zodra een geselecteerde voorwaarde actief is.",
        automationOff: "Uit",
        externalDisplayToggle: "Extern beeldscherm",
        externalDisplayActive: "Actief zolang een extern beeldscherm is aangesloten",
        powerToggle: "Voeding",
        powerActive: "Actief zolang de netvoeding is aangesloten",
        powerDisconnectDelay: "Vertraging na loskoppelen van de netvoeding",
        waitingForPower: "Wachten tot de netvoeding weer is aangesloten…",
        runningAppsToggle: "Apps",
        runningAppsActive: "Actief zolang een geselecteerde app actief is",
        runningAppsListTitle: "Geselecteerde apps",
        runningAppsAddButton: "Voeg een app toe…",
        runningAppsRemoveButton: "Verwijder",
        runningAppsListCaption: "Wakker houden start zolang een van deze apps geopend is, ook op de achtergrond.",
        automationActive: "Actief omdat aan een automatische voorwaarde is voldaan",
        pauseWhenLockedToggle: "Pauzeer zolang de Mac is vergrendeld",
        pauseWhenLockedCaption: "Volgt de normale sluimerregels tijdens vergrendeling en hervat de resterende sessie na ontgrendeling.",
        matchAny: "Een van de voorwaarden",
        matchAll: "Alles",
        automationCaptionAll: "Start alleen wanneer alle geselecteerde voorwaarden actief zijn."
    )

    static let ptBR = KeepAwakeAutomationStrings(
        automationSection: "Automação",
        automationCaption: "Inicia quando qualquer condição selecionada estiver ativa.",
        automationOff: "Desligado",
        externalDisplayToggle: "Monitor externo",
        externalDisplayActive: "Ativo enquanto há um monitor externo conectado",
        powerToggle: "Energia",
        powerActive: "Ativo enquanto está conectado à energia",
        powerDisconnectDelay: "Atraso ao desconectar da energia",
        waitingForPower: "Aguardando a energia voltar…",
        runningAppsToggle: "Aplicativos",
        runningAppsActive: "Ativo enquanto um app selecionado estiver aberto",
        runningAppsListTitle: "Apps selecionados",
        runningAppsAddButton: "Adicionar app…",
        runningAppsRemoveButton: "Remover",
        runningAppsListCaption: "O Keep Awake inicia enquanto qualquer um destes apps estiver aberto, mesmo em segundo plano.",
        automationActive: "Ativo porque uma condição automática foi atendida",
        pauseWhenLockedToggle: "Pausar enquanto o Mac estiver bloqueado",
        pauseWhenLockedCaption: "Segue as regras normais de repouso enquanto estiver bloqueado e retoma o tempo restante após o desbloqueio.",
        matchAny: "Qualquer",
        matchAll: "Todas",
        automationCaptionAll: "Inicia somente quando todas as condições selecionadas estiverem ativas."
    )

    static let tr = KeepAwakeAutomationStrings(
        automationSection: "Otomasyon",
        automationCaption: "Seçilen koşullardan biri etkinken başlar.",
        automationOff: "Kapalı",
        externalDisplayToggle: "Harici ekran",
        externalDisplayActive: "Harici ekran bağlı olduğu sürece etkin",
        powerToggle: "Güç",
        powerActive: "Güce bağlı olduğu sürece etkin",
        powerDisconnectDelay: "Güç kesildikten sonra bekleme süresi",
        waitingForPower: "Güç bağlantısı bekleniyor…",
        runningAppsToggle: "Uygulamalar",
        runningAppsActive: "Seçili bir uygulama çalışırken etkin",
        runningAppsListTitle: "Seçili uygulamalar",
        runningAppsAddButton: "Uygulama ekle…",
        runningAppsRemoveButton: "Kaldır",
        runningAppsListCaption: "Bu uygulamalardan herhangi biri açıkken (arka planda bile) Uyanık Tut başlar.",
        automationActive: "Otomatik bir koşul sağlandığı için etkin",
        pauseWhenLockedToggle: "Mac kilitliyken duraklat",
        pauseWhenLockedCaption: "Kilitliyken normal uyku kurallarını izler ve kilidi açtığınızda kalan oturumu sürdürür.",
        matchAny: "Herhangi",
        matchAll: "Tümü",
        automationCaptionAll: "Yalnızca seçili tüm koşullar etkinken başlar."
    )

    static let ru = KeepAwakeAutomationStrings(
        automationSection: "Автоматизация",
        automationCaption: "Запускается при выполнении любого выбранного условия.",
        automationOff: "Выкл.",
        externalDisplayToggle: "Внешний дисплей",
        externalDisplayActive: "Активно, пока подключён внешний дисплей",
        powerToggle: "Питание",
        powerActive: "Активно, пока подключено питание",
        powerDisconnectDelay: "Задержка после отключения питания",
        waitingForPower: "Ожидание восстановления питания…",
        runningAppsToggle: "Приложения",
        runningAppsActive: "Активно, пока запущено выбранное приложение",
        runningAppsListTitle: "Выбранные приложения",
        runningAppsAddButton: "Добавить приложение…",
        runningAppsRemoveButton: "Удалить",
        runningAppsListCaption: "Не давать Mac уснуть, пока открыто любое из этих приложений, даже в фоне.",
        automationActive: "Активно по автоматическому условию",
        pauseWhenLockedToggle: "Приостанавливать, пока Mac заблокирован",
        pauseWhenLockedCaption: "Пока Mac заблокирован, действуют обычные правила сна, а после разблокировки продолжается оставшееся время сеанса.",
        matchAny: "Любое",
        matchAll: "Все",
        automationCaptionAll: "Запускается только когда активны все выбранные условия."
    )

    static let es = KeepAwakeAutomationStrings(
        automationSection: "Automatización",
        automationCaption: "Se inicia cuando se cumple cualquier condición seleccionada.",
        automationOff: "Desactivado",
        externalDisplayToggle: "Pantalla externa",
        externalDisplayActive: "Activo mientras haya una pantalla externa conectada",
        powerToggle: "Corriente",
        powerActive: "Activo mientras está conectado a la corriente",
        powerDisconnectDelay: "Espera tras desconectar la corriente",
        waitingForPower: "Esperando a que vuelva la corriente…",
        runningAppsToggle: "Aplicaciones",
        runningAppsActive: "Activo mientras se ejecuta una app seleccionada",
        runningAppsListTitle: "Apps seleccionadas",
        runningAppsAddButton: "Añadir app…",
        runningAppsRemoveButton: "Quitar",
        runningAppsListCaption: "Keep Awake se activa mientras cualquiera de estas apps esté abierta, incluso en segundo plano.",
        automationActive: "Activo porque se cumple una condición automática",
        pauseWhenLockedToggle: "Pausar mientras el Mac esté bloqueado",
        pauseWhenLockedCaption: "Sigue las reglas de reposo habituales mientras está bloqueado y reanuda el tiempo restante al desbloquearlo.",
        matchAny: "Cualquiera",
        matchAll: "Todas",
        automationCaptionAll: "Se activa solo cuando todas las condiciones seleccionadas están activas."
    )

    static let ca = KeepAwakeAutomationStrings(
        automationSection: "Automatització",
        automationCaption: "S’inicia quan es compleix alguna de les condicions seleccionades.",
        automationOff: "Desactivat",
        externalDisplayToggle: "Pantalla externa",
        externalDisplayActive: "Actiu mentre hi hagi una pantalla externa connectada",
        powerToggle: "Corrent",
        powerActive: "Actiu mentre estigui connectat al corrent",
        powerDisconnectDelay: "Espera després de desconnectar el corrent",
        waitingForPower: "S’està esperant que torni el corrent…",
        runningAppsToggle: "Apps",
        runningAppsActive: "Actiu mentre s’executi una app seleccionada",
        runningAppsListTitle: "Apps seleccionades",
        runningAppsAddButton: "Afegeix una app…",
        runningAppsRemoveButton: "Elimina",
        runningAppsListCaption: "“Mantenir actiu” s’inicia mentre alguna d’aquestes apps estigui oberta, fins i tot en segon pla.",
        automationActive: "Actiu perquè es compleix una condició automàtica",
        pauseWhenLockedToggle: "Posa en pausa mentre el Mac estigui bloquejat",
        pauseWhenLockedCaption: "Segueix les regles de repòs habituals mentre està bloquejat i reprèn el que queda de sessió quan el desbloqueges.",
        matchAny: "Qualsevol",
        matchAll: "Totes",
        automationCaptionAll: "S’inicia només quan es compleixen totes les condicions seleccionades."
    )

    static let sk = KeepAwakeAutomationStrings(
        automationSection: "Automatizácia",
        automationCaption: "Spustí sa, keď je aktívna ktorákoľvek vybraná podmienka.",
        automationOff: "Vypnuté",
        externalDisplayToggle: "Externý displej",
        externalDisplayActive: "Aktívne, kým je pripojený externý displej",
        powerToggle: "Napájanie",
        powerActive: "Aktívne, kým je pripojené napájanie",
        powerDisconnectDelay: "Oneskorenie po odpojení napájania",
        waitingForPower: "Čaká sa na obnovenie napájania…",
        runningAppsToggle: "Aplikácie",
        runningAppsActive: "Aktívne, kým beží vybraná aplikácia",
        runningAppsListTitle: "Vybrané aplikácie",
        runningAppsAddButton: "Pridať aplikáciu…",
        runningAppsRemoveButton: "Odstrániť",
        runningAppsListCaption: "Bdelý režim je aktívny, kým je otvorená ktorákoľvek z týchto aplikácií, aj na pozadí.",
        automationActive: "Aktívne, pretože je splnená automatická podmienka",
        pauseWhenLockedToggle: "Pozastaviť, keď je Mac uzamknutý",
        pauseWhenLockedCaption: "Počas uzamknutia sa riadi bežnými pravidlami uspávania a po odomknutí pokračuje zvyšná časť relácie.",
        matchAny: "Ktorákoľvek",
        matchAll: "Všetky",
        automationCaptionAll: "Spustí sa iba vtedy, keď sú aktívne všetky vybrané podmienky."
    )

    static let cs = KeepAwakeAutomationStrings(
        automationSection: "Automatizace",
        automationCaption: "Spustí se, když je aktivní kterákoli vybraná podmínka.",
        automationOff: "Vypnuto",
        externalDisplayToggle: "Externí displej",
        externalDisplayActive: "Aktivní, dokud je připojen externí displej",
        powerToggle: "Napájení",
        powerActive: "Aktivní, dokud je připojeno napájení",
        powerDisconnectDelay: "Zpoždění po odpojení napájení",
        waitingForPower: "Čeká se na obnovení napájení…",
        runningAppsToggle: "Aplikace",
        runningAppsActive: "Aktivní, dokud běží vybraná aplikace",
        runningAppsListTitle: "Vybrané aplikace",
        runningAppsAddButton: "Přidat aplikaci…",
        runningAppsRemoveButton: "Odstranit",
        runningAppsListCaption: "Bdělý režim je aktivní, dokud je otevřená kterákoli z těchto aplikací, i na pozadí.",
        automationActive: "Aktivní, protože je splněna automatická podmínka",
        pauseWhenLockedToggle: "Pozastavit, když je Mac zamčený",
        pauseWhenLockedCaption: "Během zamčení se řídí běžnými pravidly uspání a po odemčení pokračuje zbývající část relace.",
        matchAny: "Kterákoli",
        matchAll: "Všechny",
        automationCaptionAll: "Spustí se pouze tehdy, když jsou aktivní všechny vybrané podmínky."
    )

    static let de = KeepAwakeAutomationStrings(
        automationSection: "Automatik",
        automationCaption: "Startet, wenn eine ausgewählte Bedingung erfüllt ist.",
        automationOff: "Aus",
        externalDisplayToggle: "Externes Display",
        externalDisplayActive: "Aktiv, solange ein externes Display verbunden ist",
        powerToggle: "Strom",
        powerActive: "Aktiv, solange Strom verbunden ist",
        powerDisconnectDelay: "Verzögerung nach Trennen vom Strom",
        waitingForPower: "Warten auf die Stromversorgung …",
        runningAppsToggle: "Apps",
        runningAppsActive: "Aktiv, solange eine ausgewählte App läuft",
        runningAppsListTitle: "Ausgewählte Apps",
        runningAppsAddButton: "App hinzufügen…",
        runningAppsRemoveButton: "Entfernen",
        runningAppsListCaption: "Wachhalten startet, solange eine dieser Apps geöffnet ist, auch im Hintergrund.",
        automationActive: "Aktiv, weil eine automatische Bedingung erfüllt ist",
        pauseWhenLockedToggle: "Pausieren, solange der Mac gesperrt ist",
        pauseWhenLockedCaption: "Im Sperrzustand gelten die normalen Ruhezustandsregeln. Nach dem Entsperren läuft die verbleibende Sitzung weiter.",
        matchAny: "Eine",
        matchAll: "Alle",
        automationCaptionAll: "Startet nur, wenn alle ausgewählten Bedingungen erfüllt sind."
    )

    static let fr = KeepAwakeAutomationStrings(
        automationSection: "Automatisation",
        automationCaption: "Démarre lorsqu’une condition sélectionnée est remplie.",
        automationOff: "Désactivé",
        externalDisplayToggle: "Écran externe",
        externalDisplayActive: "Actif tant qu’un écran externe est connecté",
        powerToggle: "Secteur",
        powerActive: "Actif tant que le Mac est branché sur secteur",
        powerDisconnectDelay: "Délai après débranchement du secteur",
        waitingForPower: "En attente du retour de l’alimentation…",
        runningAppsToggle: "Applications",
        runningAppsActive: "Actif tant qu’une app sélectionnée est ouverte",
        runningAppsListTitle: "Apps sélectionnées",
        runningAppsAddButton: "Ajouter une app…",
        runningAppsRemoveButton: "Retirer",
        runningAppsListCaption: "Garder éveillé démarre tant que l’une de ces apps est ouverte, même en arrière-plan.",
        automationActive: "Actif car une condition automatique est remplie",
        pauseWhenLockedToggle: "Suspendre lorsque le Mac est verrouillé",
        pauseWhenLockedCaption: "Suit les règles de veille habituelles pendant le verrouillage et reprend le temps restant après le déverrouillage.",
        matchAny: "L’une",
        matchAll: "Toutes",
        automationCaptionAll: "Démarre uniquement lorsque toutes les conditions sélectionnées sont actives."
    )

    static let it = KeepAwakeAutomationStrings(
        automationSection: "Automazione",
        automationCaption: "Si avvia quando una condizione selezionata è soddisfatta.",
        automationOff: "Disattivato",
        externalDisplayToggle: "Schermo esterno",
        externalDisplayActive: "Attivo mentre è collegato uno schermo esterno",
        powerToggle: "Alimentazione",
        powerActive: "Attivo mentre è collegato all’alimentazione",
        powerDisconnectDelay: "Ritardo dopo lo scollegamento dall’alimentazione",
        waitingForPower: "In attesa del ripristino dell’alimentazione…",
        runningAppsToggle: "App",
        runningAppsActive: "Attivo mentre un’app selezionata è in esecuzione",
        runningAppsListTitle: "App selezionate",
        runningAppsAddButton: "Aggiungi app…",
        runningAppsRemoveButton: "Rimuovi",
        runningAppsListCaption: "Mantieni attivo si avvia mentre una di queste app è aperta, anche in background.",
        automationActive: "Attivo perché una condizione automatica è soddisfatta",
        pauseWhenLockedToggle: "Metti in pausa quando il Mac è bloccato",
        pauseWhenLockedCaption: "Segue le normali regole di stop quando è bloccato e riprende il tempo rimanente dopo lo sblocco.",
        matchAny: "Qualsiasi",
        matchAll: "Tutte",
        automationCaptionAll: "Si avvia solo quando tutte le condizioni selezionate sono attive."
    )

    static let ja = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "選択した条件のいずれかが満たされると開始します。",
        automationOff: "オフ",
        externalDisplayToggle: "外部ディスプレイ",
        externalDisplayActive: "外部ディスプレイ接続中は有効",
        powerToggle: "電源",
        powerActive: "電源に接続されている間は有効",
        powerDisconnectDelay: "電源を外してからの待機時間",
        waitingForPower: "電源の復帰を待機中…",
        runningAppsToggle: "アプリケーション",
        runningAppsActive: "選択したアプリの実行中は有効",
        runningAppsListTitle: "選択したアプリ",
        runningAppsAddButton: "アプリを追加…",
        runningAppsRemoveButton: "削除",
        runningAppsListCaption: "これらのアプリのいずれかが開いている間（バックグラウンドでも）スリープを防ぎます。",
        automationActive: "自動条件が満たされているため有効",
        pauseWhenLockedToggle: "Macのロック中は一時停止",
        pauseWhenLockedCaption: "ロック中は通常のスリープ設定に従い、ロック解除後に残りのセッションを再開します。",
        matchAny: "いずれか",
        matchAll: "すべて",
        automationCaptionAll: "選択したすべての条件が満たされているときだけ開始します。"
    )

    static let ko = KeepAwakeAutomationStrings(
        automationSection: "자동화",
        automationCaption: "선택한 조건 중 하나가 충족되면 시작합니다.",
        automationOff: "꺼짐",
        externalDisplayToggle: "외부 디스플레이",
        externalDisplayActive: "외부 디스플레이가 연결된 동안 활성화",
        powerToggle: "전원",
        powerActive: "전원에 연결된 동안 활성화",
        powerDisconnectDelay: "전원 분리 후 대기 시간",
        waitingForPower: "전원이 다시 연결되기를 기다리는 중…",
        runningAppsToggle: "앱",
        runningAppsActive: "선택한 앱이 실행 중일 때 활성화",
        runningAppsListTitle: "선택한 앱",
        runningAppsAddButton: "앱 추가…",
        runningAppsRemoveButton: "제거",
        runningAppsListCaption: "이 앱 중 하나라도 열려 있으면(백그라운드 포함) 절전 방지가 시작됩니다.",
        automationActive: "자동 조건이 충족되어 활성화",
        pauseWhenLockedToggle: "Mac이 잠겨 있는 동안 일시 정지",
        pauseWhenLockedCaption: "잠겨 있는 동안 일반 잠자기 설정을 따르고 잠금 해제 후 남은 세션을 다시 시작합니다.",
        matchAny: "하나",
        matchAll: "모두",
        automationCaptionAll: "선택한 모든 조건이 충족될 때만 시작합니다."
    )

    static let zhHans = KeepAwakeAutomationStrings(
        automationSection: "自动化",
        automationCaption: "任一所选条件满足时自动启动。",
        automationOff: "关闭",
        externalDisplayToggle: "外接显示器",
        externalDisplayActive: "外接显示器连接期间保持唤醒",
        powerToggle: "电源",
        powerActive: "连接电源期间保持唤醒",
        powerDisconnectDelay: "断开电源后的延迟",
        waitingForPower: "正在等待恢复供电…",
        runningAppsToggle: "App",
        runningAppsActive: "所选 App 运行期间保持唤醒",
        runningAppsListTitle: "所选 App",
        runningAppsAddButton: "添加 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要这些 App 中有任一在运行（包括后台），就会保持唤醒。",
        automationActive: "因满足自动条件而保持唤醒",
        pauseWhenLockedToggle: "Mac 锁定时暂停",
        pauseWhenLockedCaption: "锁定期间遵循正常的睡眠设置，解锁后继续剩余时段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "仅当所有选定条件都满足时才启动。"
    )

    static let zhTW = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "任一所選條件符合時自動啟動。",
        automationOff: "關閉",
        externalDisplayToggle: "外接顯示器",
        externalDisplayActive: "外接顯示器連接期間保持喚醒",
        powerToggle: "電源",
        powerActive: "連接電源期間保持喚醒",
        powerDisconnectDelay: "拔除電源後的延遲",
        waitingForPower: "正在等待恢復供電…",
        runningAppsToggle: "應用程式",
        runningAppsActive: "所選 App 執行期間保持喚醒",
        runningAppsListTitle: "所選 App",
        runningAppsAddButton: "新增 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要這些 App 中有任一正在執行（包括背景），就會保持喚醒。",
        automationActive: "因符合自動條件而保持喚醒",
        pauseWhenLockedToggle: "Mac 鎖定時暫停",
        pauseWhenLockedCaption: "鎖定期間會依照正常的睡眠設定，解鎖後繼續剩餘時段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "僅當所有選定條件都符合時才啟動。"
    )

    static let zhHK = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "任何所選條件符合時自動啟動。",
        automationOff: "關閉",
        externalDisplayToggle: "外置顯示器",
        externalDisplayActive: "外置顯示器連接期間保持喚醒",
        powerToggle: "電源",
        powerActive: "連接電源期間保持喚醒",
        powerDisconnectDelay: "拔除電源後的延遲",
        waitingForPower: "正在等候恢復供電…",
        runningAppsToggle: "應用程式",
        runningAppsActive: "所選 App 執行期間保持喚醒",
        runningAppsListTitle: "所選 App",
        runningAppsAddButton: "新增 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要這些 App 中有任何一個正在執行（包括背景），就會保持喚醒。",
        automationActive: "因符合自動條件而保持喚醒",
        pauseWhenLockedToggle: "Mac 鎖定時暫停",
        pauseWhenLockedCaption: "鎖定期間會按正常睡眠設定運作，解鎖後繼續餘下時段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "只有當所有已選條件都符合時才啟動。"
    )
    static let uk = KeepAwakeAutomationStrings(
        automationSection: "Автоматизація",
        automationCaption: "Запускається, коли будь-яка обрана умова активна.",
        automationOff: "Вимкнено",
        externalDisplayToggle: "Зовнішній дисплей",
        externalDisplayActive: "Активно при підключеному зовнішньому дисплеї",
        powerToggle: "Живлення",
        powerActive: "Активно при підключеному живленні",
        powerDisconnectDelay: "Затримка після відʼєднання живлення",
        waitingForPower: "Очікування відновлення живлення…",
        runningAppsToggle: "Програми",
        runningAppsActive: "Активно, поки запущена обрана програма",
        runningAppsListTitle: "Обрані програми",
        runningAppsAddButton: "Додати програму…",
        runningAppsRemoveButton: "Видалити",
        runningAppsListCaption: "Режим без сну вмикається, поки будь-яка з цих програм відкрита, навіть у фоновому режимі.",
        automationActive: "Активно, оскільки виконано автоматичну умову",
        pauseWhenLockedToggle: "Призупиняти, коли Mac заблоковано",
        pauseWhenLockedCaption: "Під час блокування діють звичайні правила сну; після розблокування сеанс продовжується.",
        matchAny: "Будь-яка",
        matchAll: "Усі",
        automationCaptionAll: "Запускається лише коли всі обрані умови активні."
    )
}

extension KeepAwakeCommandLineStrings {
    static let enUS = KeepAwakeCommandLineStrings(
        allowCommand: "Allow the vors command",
        allowCommandCaption: "Lets the vors command in Terminal control Keep Awake. Other apps on this Mac can use it too."
    )

    static let ptBR = KeepAwakeCommandLineStrings(
        allowCommand: "Permitir o comando vors",
        allowCommandCaption: "Permite que o comando vors no Terminal controle o Manter acordado. Outros apps deste Mac também podem usá-lo."
    )

    static let tr = KeepAwakeCommandLineStrings(
        allowCommand: "vors komutuna izin ver",
        allowCommandCaption: "Terminal’deki vors komutunun Uyanık tut özelliğini kontrol etmesini sağlar. Bu Mac’teki diğer uygulamalar da kullanabilir."
    )

    static let ru = KeepAwakeCommandLineStrings(
        allowCommand: "Разрешить команду vors",
        allowCommandCaption: "Команда vors в Терминале сможет управлять режимом без сна. Другие приложения на этом Mac тоже смогут её использовать."
    )

    static let es = KeepAwakeCommandLineStrings(
        allowCommand: "Permitir el comando vors",
        allowCommandCaption: "Permite que el comando vors del Terminal controle Mantener activo. Otras apps de este Mac también pueden usarlo."
    )

    static let sk = KeepAwakeCommandLineStrings(
        allowCommand: "Povoliť príkaz vors",
        allowCommandCaption: "Príkaz vors v Termináli môže ovládať funkciu Nespať. Môžu ho použiť aj iné aplikácie v tomto Macu."
    )

    static let de = KeepAwakeCommandLineStrings(
        allowCommand: "vors-Befehl erlauben",
        allowCommandCaption: "Der Befehl vors im Terminal kann „Wach halten“ steuern. Andere Apps auf diesem Mac können ihn ebenfalls nutzen."
    )

    static let fr = KeepAwakeCommandLineStrings(
        allowCommand: "Autoriser la commande vors",
        allowCommandCaption: "La commande vors du Terminal peut contrôler Garder éveillé. Les autres apps de ce Mac peuvent aussi l’utiliser."
    )

    static let it = KeepAwakeCommandLineStrings(
        allowCommand: "Consenti il comando vors",
        allowCommandCaption: "Il comando vors nel Terminale può controllare Mantieni attivo. Anche le altre app di questo Mac possono usarlo."
    )

    static let ja = KeepAwakeCommandLineStrings(
        allowCommand: "vorsコマンドを許可",
        allowCommandCaption: "ターミナルのvorsコマンドでスリープ防止を操作できます。このMacのほかのアプリも使用できます。"
    )

    static let ko = KeepAwakeCommandLineStrings(
        allowCommand: "vors 명령 허용",
        allowCommandCaption: "터미널의 vors 명령으로 깨우기 유지를 제어할 수 있습니다. 이 Mac의 다른 앱도 사용할 수 있습니다."
    )

    static let zhHans = KeepAwakeCommandLineStrings(
        allowCommand: "允许 vors 命令",
        allowCommandCaption: "允许终端中的 vors 命令控制保持唤醒。此 Mac 上的其他应用也可以使用它。"
    )

    static let zhTW = KeepAwakeCommandLineStrings(
        allowCommand: "允許 vors 指令",
        allowCommandCaption: "允許終端機中的 vors 指令控制保持喚醒。這部 Mac 上的其他 App 也可以使用。"
    )

    static let zhHK = KeepAwakeCommandLineStrings(
        allowCommand: "允許 vors 指令",
        allowCommandCaption: "允許終端機中的 vors 指令控制保持喚醒。此 Mac 上的其他 App 亦可以使用。"
    )

    static let uk = KeepAwakeCommandLineStrings(
        allowCommand: "Дозволити команду vors",
        allowCommandCaption: "Команда vors у Терміналі зможе керувати режимом без сну. Інші програми на цьому Mac теж зможуть її використовувати."
    )
}
