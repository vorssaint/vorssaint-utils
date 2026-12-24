// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the Bluetooth on sleep feature. Same contract as the other
/// FeatureStrings structs: memberwise init with labeled arguments in
/// declaration order, one static per language, all in this file.
struct BluetoothSleepStrings {
    let pageTitle: String
    let hubDescription: String
    let permissionName: String
    let permissionExplanation: String
    let installNeedsPermission: String
    let enable: String
    let enableCaption: String
    let restoreToggle: String
    let restoreCaption: String
    let unsupported: String
    let delay: String
    let delayCaption: String
    let immediately: String
    let custom: String
    let customMinutes: String
    let lid: String
    let lidCaption: String
    let reconnect: String
    let reconnectCaption: String
    let reconnectRequiresRestore: String
    let pausedForKeepAwake: String
}

extension FeatureStrings {
    static func bluetoothSleep(_ language: AppLanguage) -> BluetoothSleepStrings {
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

extension BluetoothSleepStrings {
    static let enUS = BluetoothSleepStrings(
        pageTitle: "Bluetooth on sleep",
        hubDescription: "Turn Bluetooth off when you close your MacBook and automatically back on when you open it. Also manage Bluetooth during sleep.",
        permissionName: "Bluetooth",
        permissionExplanation: "Lets Vorssaint turn Bluetooth off and on for sleep and lid changes, and reconnect previously connected devices.",
        installNeedsPermission: "Allow Bluetooth access in System Settings, then select Install again.",
        enable: "Turn Bluetooth off when the Mac sleeps",
        enableCaption: "Bluetooth already off before sleep is left alone and stays off on wake.",
        restoreToggle: "Turn Bluetooth back on when the Mac wakes",
        restoreCaption: "Only when Vorssaint was the one that switched it off.",
        unsupported: "This Mac has no Bluetooth controller.",
        delay: "Switch-off delay",
        delayCaption: "Immediately uses system sleep. A delay starts when the displays go to sleep and is canceled if they wake or the Mac goes to sleep first.",
        immediately: "Immediately",
        custom: "Custom",
        customMinutes: "Minutes (1–1440)",
        lid: "Turn Bluetooth off when the lid closes",
        lidCaption: "Bluetooth turns back on when you open the lid if this option switched it off.",
        reconnect: "Reconnect Bluetooth devices automatically",
        reconnectCaption: "Remembers connected, paired devices when Bluetooth turns off and tries to reconnect them when it turns on.",
        reconnectRequiresRestore: "Turn on Bluetooth restoration at wake to use automatic reconnection.",
        pausedForKeepAwake: "Bluetooth automation is paused while “%@” is on."
    )

    static let nl = BluetoothSleepStrings(
        pageTitle: "Bluetooth bij sluimerstand",
        hubDescription: "Schakelt Bluetooth uit als je je MacBook dichtklapt en weer in als je hem opent. Beheert Bluetooth ook tijdens de sluimerstand.",
        permissionName: "Bluetooth",
        permissionExplanation: "Hiermee kan Vorssaint Bluetooth in- en uitschakelen bij sluimerstand en dekselwijzigingen en apparaten opnieuw verbinden.",
        installNeedsPermission: "Sta Bluetooth-toegang toe in Systeeminstellingen en kies daarna opnieuw ‘Installeer’.",
        enable: "Schakel Bluetooth uit wanneer de Mac sluimert",
        enableCaption: "Als Bluetooth al vóór de sluimerstand uitstaat, blijft het ook daarna uit.",
        restoreToggle: "Schakel Bluetooth weer in wanneer de Mac uit de sluimerstand komt",
        restoreCaption: "Alleen als Vorssaint het had uitgeschakeld.",
        unsupported: "Deze Mac heeft geen Bluetooth-controller.",
        delay: "Wachttijd voor uitschakelen",
        delayCaption: "Direct schakelt Bluetooth uit bij systeemsluimer. Een wachttijd begint zodra de schermen sluimeren en vervalt als ze weer aangaan of de Mac eerder in sluimerstand gaat.",
        immediately: "Direct",
        custom: "Aangepast",
        customMinutes: "Minuten (1–1440)",
        lid: "Schakel Bluetooth uit als het deksel sluit",
        lidCaption: "Bluetooth gaat weer aan als je het deksel opent en deze optie het had uitgeschakeld.",
        reconnect: "Verbind Bluetooth-apparaten automatisch opnieuw",
        reconnectCaption: "Onthoudt verbonden, gekoppelde apparaten bij het uitschakelen van Bluetooth en probeert ze opnieuw te verbinden zodra Bluetooth weer aanstaat.",
        reconnectRequiresRestore: "Schakel Bluetooth-herstel bij ontwaken in om apparaten automatisch opnieuw te verbinden.",
        pausedForKeepAwake: "Bluetooth-automatisering is gepauzeerd zolang ‘%@’ aanstaat."
    )

    static let ptBR = BluetoothSleepStrings(
        pageTitle: "Bluetooth ao dormir",
        hubDescription: "Desliga o Bluetooth ao fechar o MacBook e o liga automaticamente ao abrir. Também controla o Bluetooth durante o repouso.",
        permissionName: "Bluetooth",
        permissionExplanation: "Permite ao Vorssaint ligar e desligar o Bluetooth no repouso e ao mover a tampa, além de reconectar dispositivos.",
        installNeedsPermission: "Permita o acesso ao Bluetooth nos Ajustes do Sistema e selecione Instalar novamente.",
        enable: "Desligar o Bluetooth quando o Mac dormir",
        enableCaption: "O Bluetooth que já estava desligado antes do repouso não é tocado e continua desligado ao acordar.",
        restoreToggle: "Ligar o Bluetooth de volta quando o Mac acordar",
        restoreCaption: "Apenas quando foi o Vorssaint que o desligou.",
        unsupported: "Este Mac não tem controlador Bluetooth.",
        delay: "Tempo para desligar",
        delayCaption: "Imediatamente usa o repouso do Mac. A espera começa quando as telas entram em repouso e é cancelada se elas despertarem ou se o Mac entrar em repouso primeiro.",
        immediately: "Imediatamente",
        custom: "Personalizado",
        customMinutes: "Minutos (1–1440)",
        lid: "Desligar o Bluetooth ao fechar a tampa",
        lidCaption: "O Bluetooth volta a ligar ao abrir a tampa se esta opção o desligou.",
        reconnect: "Reconectar dispositivos Bluetooth automaticamente",
        reconnectCaption: "Lembra os dispositivos emparelhados que estavam conectados e tenta reconectá-los quando o Bluetooth é ligado.",
        reconnectRequiresRestore: "Ative a opção de ligar o Bluetooth ao despertar para usar a reconexão automática.",
        pausedForKeepAwake: "A automação do Bluetooth fica pausada enquanto “%@” estiver ativado."
    )

    static let tr = BluetoothSleepStrings(
        pageTitle: "Uykuda Bluetooth",
        hubDescription: "MacBook kapağını kapatınca Bluetooth’u kapatır ve açınca otomatik olarak yeniden açar. Uyku sırasında da Bluetooth’u yönetir.",
        permissionName: "Bluetooth",
        permissionExplanation: "Vorssaint’in uyku ve kapak durumuna göre Bluetooth’u açıp kapatmasını ve aygıtları yeniden bağlamasını sağlar.",
        installNeedsPermission: "Sistem Ayarları’nda Bluetooth erişimine izin verin ve yeniden Yükle’yi seçin.",
        enable: "Mac uyuduğunda Bluetooth’u kapat",
        enableCaption: "Uykudan önce zaten kapalı olan Bluetooth’a dokunulmaz ve uyanışta kapalı kalır.",
        restoreToggle: "Mac uyandığında Bluetooth’u yeniden aç",
        restoreCaption: "Yalnızca kapatan Vorssaint olduğunda.",
        unsupported: "Bu Mac’te Bluetooth denetleyicisi yok.",
        delay: "Kapatma gecikmesi",
        delayCaption: "Hemen seçeneği sistem uykusunu kullanır. Gecikme, ekranlar uyuduğunda başlar ve ekranlar uyanırsa veya Mac önce uyursa iptal edilir.",
        immediately: "Hemen",
        custom: "Özel",
        customMinutes: "Dakika (1–1440)",
        lid: "Kapak kapandığında Bluetooth’u kapat",
        lidCaption: "Bu seçenek Bluetooth’u kapattıysa kapağı açtığınızda yeniden açar.",
        reconnect: "Bluetooth aygıtlarını otomatik olarak yeniden bağla",
        reconnectCaption: "Bluetooth kapanırken bağlı olan eşlenmiş aygıtları hatırlar ve Bluetooth açılınca yeniden bağlanmayı dener.",
        reconnectRequiresRestore: "Otomatik yeniden bağlanma için uyanışta Bluetooth’u açma seçeneğini etkinleştirin.",
        pausedForKeepAwake: "“%@” açıkken Bluetooth otomasyonu duraklatılır."
    )

    static let ru = BluetoothSleepStrings(
        pageTitle: "Bluetooth при сне",
        hubDescription: "Выключает Bluetooth при закрытии крышки MacBook и автоматически включает его при открытии. Также управляет Bluetooth в режиме сна.",
        permissionName: "Bluetooth",
        permissionExplanation: "Позволяет Vorssaint включать и выключать Bluetooth при переходе в сон и движении крышки и переподключать устройства.",
        installNeedsPermission: "Разрешите доступ к Bluetooth в Системных настройках и снова нажмите «Установить».",
        enable: "Выключать Bluetooth, когда Mac засыпает",
        enableCaption: "Bluetooth, уже выключенный до сна, не трогается и остаётся выключенным после пробуждения.",
        restoreToggle: "Включать Bluetooth обратно при пробуждении Mac",
        restoreCaption: "Только если его выключил сам Vorssaint.",
        unsupported: "На этом Mac нет контроллера Bluetooth.",
        delay: "Задержка выключения",
        delayCaption: "Режим «Сразу» срабатывает при переходе Mac в сон. Отсчёт начинается, когда дисплеи засыпают, и отменяется, если они проснутся или Mac уснёт раньше.",
        immediately: "Сразу",
        custom: "Другая задержка",
        customMinutes: "Минуты (1–1440)",
        lid: "Выключать Bluetooth при закрытии крышки",
        lidCaption: "Bluetooth включается при открытии крышки, если его выключила эта настройка.",
        reconnect: "Автоматически переподключать устройства Bluetooth",
        reconnectCaption: "Запоминает сопряжённые устройства, подключённые при выключении Bluetooth, и пытается подключить их снова, когда Bluetooth включится.",
        reconnectRequiresRestore: "Чтобы устройства подключались автоматически, включите восстановление Bluetooth при пробуждении.",
        pausedForKeepAwake: "Автоматизация Bluetooth приостановлена, пока включена функция «%@»."
    )

    static let es = BluetoothSleepStrings(
        pageTitle: "Bluetooth al reposo",
        hubDescription: "Apaga el Bluetooth al cerrar el MacBook y lo vuelve a encender automáticamente al abrirlo. También gestiona el Bluetooth en reposo.",
        permissionName: "Bluetooth",
        permissionExplanation: "Permite a Vorssaint encender y apagar el Bluetooth según el reposo o la posición de la tapa, y reconectar dispositivos.",
        installNeedsPermission: "Permite el acceso a Bluetooth en Ajustes del Sistema y vuelve a seleccionar Instalar.",
        enable: "Apagar el Bluetooth cuando el Mac entre en reposo",
        enableCaption: "El Bluetooth que ya estaba apagado antes del reposo no se toca y sigue apagado al despertar.",
        restoreToggle: "Volver a encender el Bluetooth cuando el Mac despierte",
        restoreCaption: "Solo cuando fue Vorssaint quien lo apagó.",
        unsupported: "Este Mac no tiene controlador Bluetooth.",
        delay: "Retardo de apagado",
        delayCaption: "La opción Inmediatamente usa el reposo del sistema. El retardo empieza cuando las pantallas entran en reposo y se cancela si se activan o si el Mac entra en reposo antes.",
        immediately: "Inmediatamente",
        custom: "Personalizado",
        customMinutes: "Minutos (1–1440)",
        lid: "Apagar Bluetooth al cerrar la tapa",
        lidCaption: "El Bluetooth vuelve a activarse al abrir la tapa si esta opción lo apagó.",
        reconnect: "Reconectar dispositivos Bluetooth automáticamente",
        reconnectCaption: "Recuerda los dispositivos enlazados que estaban conectados e intenta reconectarlos cuando se vuelve a activar el Bluetooth.",
        reconnectRequiresRestore: "Activa la opción de volver a encender el Bluetooth al despertar para usar la reconexión automática.",
        pausedForKeepAwake: "La automatización de Bluetooth se pausa mientras «%@» está activado."
    )

    static let ca = BluetoothSleepStrings(
        pageTitle: "Bluetooth en repòs",
        hubDescription: "Desactiva el Bluetooth quan tanques la tapa del MacBook i el torna a activar quan l’obres. També gestiona el Bluetooth durant el repòs.",
        permissionName: "Bluetooth",
        permissionExplanation: "Permet que el Vorssaint activi i desactivi el Bluetooth durant el repòs i quan mous la tapa, i que torni a connectar els dispositius.",
        installNeedsPermission: "Permet l’accés al Bluetooth a la Configuració del Sistema i torna a seleccionar «Instal·la».",
        enable: "Desactiva el Bluetooth quan el Mac entri en repòs",
        enableCaption: "Si el Bluetooth ja estava desactivat abans del repòs, no es toca i continua desactivat en sortir-ne.",
        restoreToggle: "Torna a activar el Bluetooth quan el Mac surti del repòs",
        restoreCaption: "Només si l’ha desactivat el Vorssaint.",
        unsupported: "Aquest Mac no té cap controlador de Bluetooth.",
        delay: "Retard abans de desactivar-lo",
        delayCaption: "Immediatament actua quan el Mac entra en repòs. El retard comença quan les pantalles entren en repòs i es cancel·la si es reactiven o si el Mac entra en repòs abans.",
        immediately: "Immediatament",
        custom: "Personalitzat",
        customMinutes: "Minuts (1–1440)",
        lid: "Desactiva el Bluetooth en tancar la tapa",
        lidCaption: "El Bluetooth es torna a activar quan obres la tapa si aquesta opció l’havia desactivat.",
        reconnect: "Torna a connectar automàticament els dispositius Bluetooth",
        reconnectCaption: "Recorda els dispositius aparellats que estaven connectats i intenta tornar-los a connectar quan s’activa el Bluetooth.",
        reconnectRequiresRestore: "Activa la reactivació del Bluetooth en sortir del repòs per tornar a connectar els dispositius automàticament.",
        pausedForKeepAwake: "L’automatització del Bluetooth està en pausa mentre «%@» està activat."
    )

    static let sk = BluetoothSleepStrings(
        pageTitle: "Bluetooth v spánku",
        hubDescription: "Vypne Bluetooth pri zatvorení MacBooku a automaticky ho zapne pri otvorení. Spravuje tiež Bluetooth počas spánku.",
        permissionName: "Bluetooth",
        permissionExplanation: "Umožní aplikácii Vorssaint vypínať a zapínať Bluetooth pri spánku a pohybe veka a znova pripájať zariadenia.",
        installNeedsPermission: "Povoľte prístup k Bluetooth v Systémových nastaveniach a znova vyberte Inštalovať.",
        enable: "Vypnúť Bluetooth, keď Mac zaspí",
        enableCaption: "Bluetooth, ktorý bol vypnutý už pred spánkom, sa nemení a po prebudení ostane vypnutý.",
        restoreToggle: "Znova zapnúť Bluetooth pri prebudení Macu",
        restoreCaption: "Iba ak ho vypol Vorssaint.",
        unsupported: "Tento Mac nemá Bluetooth radič.",
        delay: "Oneskorenie vypnutia",
        delayCaption: "Možnosť Ihneď sa riadi spánkom Macu. Odpočet sa začne pri uspatí obrazoviek a zruší sa, ak sa obrazovky prebudia alebo Mac zaspí skôr.",
        immediately: "Ihneď",
        custom: "Vlastné",
        customMinutes: "Minúty (1–1440)",
        lid: "Vypnúť Bluetooth pri zatvorení veka",
        lidCaption: "Po otvorení veka sa Bluetooth znova zapne, ak ho vypla táto možnosť.",
        reconnect: "Automaticky znova pripojiť zariadenia Bluetooth",
        reconnectCaption: "Zapamätá si pripojené spárované zariadenia a pri zapnutí Bluetooth sa ich pokúsi znova pripojiť.",
        reconnectRequiresRestore: "Pre automatické opätovné pripojenie zapnite obnovu Bluetooth pri prebudení.",
        pausedForKeepAwake: "Automatizácia Bluetooth je pozastavená, kým je zapnuté „%@“."
    )

    static let cs = BluetoothSleepStrings(
        pageTitle: "Bluetooth ve spánku",
        hubDescription: "Vypne Bluetooth při zavření víka MacBooku a znovu ho zapne při otevření. Spravuje také Bluetooth během spánku.",
        permissionName: "Bluetooth",
        permissionExplanation: "Umožní aplikaci Vorssaint zapínat a vypínat Bluetooth při uspání a pohybu víka a znovu připojovat zařízení.",
        installNeedsPermission: "Povolte přístup k Bluetooth v Nastavení systému a znovu zvolte Instalovat.",
        enable: "Vypnout Bluetooth, když Mac usne",
        enableCaption: "Bluetooth, které bylo vypnuté už před spánkem, se nemění a po probuzení zůstane vypnuté.",
        restoreToggle: "Znovu zapnout Bluetooth při probuzení Macu",
        restoreCaption: "Jen pokud ho vypnul Vorssaint.",
        unsupported: "Tento Mac nemá Bluetooth řadič.",
        delay: "Prodleva před vypnutím",
        delayCaption: "Volba Ihned vypne Bluetooth při uspání Macu. Prodleva začne při uspání obrazovek a zruší se, pokud se obrazovky probudí nebo Mac usne dříve.",
        immediately: "Ihned",
        custom: "Vlastní",
        customMinutes: "Minuty (1–1440)",
        lid: "Vypnout Bluetooth při zavření víka",
        lidCaption: "Bluetooth se při otevření víka znovu zapne, pokud ho tato volba vypnula.",
        reconnect: "Automaticky znovu připojit zařízení Bluetooth",
        reconnectCaption: "Zapamatuje si připojená spárovaná zařízení a po zapnutí Bluetooth se je pokusí znovu připojit.",
        reconnectRequiresRestore: "Zapněte obnovení Bluetooth po probuzení, aby se zařízení mohla automaticky znovu připojit.",
        pausedForKeepAwake: "Automatizace Bluetooth je pozastavena, dokud je zapnutá volba „%@“."
    )

    static let de = BluetoothSleepStrings(
        pageTitle: "Bluetooth im Ruhezustand",
        hubDescription: "Schaltet Bluetooth beim Zuklappen des MacBook aus und beim Öffnen automatisch wieder ein. Steuert Bluetooth auch im Ruhezustand.",
        permissionName: "Bluetooth",
        permissionExplanation: "Erlaubt Vorssaint, Bluetooth bei Ruhezustand und Deckelbewegungen ein- und auszuschalten und Geräte erneut zu verbinden.",
        installNeedsPermission: "Erlaube den Bluetooth-Zugriff in den Systemeinstellungen und wähle anschließend erneut „Installieren“.",
        enable: "Bluetooth ausschalten, wenn der Mac in den Ruhezustand geht",
        enableCaption: "Bereits vor dem Ruhezustand ausgeschaltetes Bluetooth bleibt unberührt und beim Aufwachen aus.",
        restoreToggle: "Bluetooth wieder einschalten, wenn der Mac aufwacht",
        restoreCaption: "Nur wenn Vorssaint es ausgeschaltet hat.",
        unsupported: "Dieser Mac hat keinen Bluetooth-Controller.",
        delay: "Ausschaltverzögerung",
        delayCaption: "Sofort richtet sich nach dem Ruhezustand des Mac. Die Verzögerung beginnt im Bildschirmruhezustand und endet vorzeitig, wenn die Bildschirme aufwachen oder der Mac in den Ruhezustand geht.",
        immediately: "Sofort",
        custom: "Benutzerdefiniert",
        customMinutes: "Minuten (1–1440)",
        lid: "Bluetooth beim Schließen des Deckels ausschalten",
        lidCaption: "Wenn diese Option Bluetooth ausgeschaltet hat, schaltet sie es beim Öffnen des Deckels wieder ein.",
        reconnect: "Bluetooth-Geräte automatisch wieder verbinden",
        reconnectCaption: "Merkt sich beim Ausschalten verbundene, gekoppelte Geräte und versucht, sie beim Einschalten erneut zu verbinden.",
        reconnectRequiresRestore: "Aktiviere das Wiedereinschalten von Bluetooth beim Aufwachen, um Geräte automatisch neu zu verbinden.",
        pausedForKeepAwake: "Die Bluetooth-Automatisierung pausiert, solange „%@“ aktiv ist."
    )

    static let fr = BluetoothSleepStrings(
        pageTitle: "Bluetooth en veille",
        hubDescription: "Coupe le Bluetooth quand vous fermez le MacBook et le réactive automatiquement à l’ouverture. Gère aussi le Bluetooth pendant la veille.",
        permissionName: "Bluetooth",
        permissionExplanation: "Permet à Vorssaint de gérer l’activation du Bluetooth lors de la veille ou du mouvement du capot, et de reconnecter des appareils.",
        installNeedsPermission: "Autorisez l’accès au Bluetooth dans Réglages Système, puis sélectionnez à nouveau Installer.",
        enable: "Couper le Bluetooth quand le Mac se met en veille",
        enableCaption: "Un Bluetooth déjà coupé avant la veille n’est pas touché et reste coupé au réveil.",
        restoreToggle: "Rallumer le Bluetooth au réveil du Mac",
        restoreCaption: "Uniquement si c’est Vorssaint qui l’a coupé.",
        unsupported: "Ce Mac n’a pas de contrôleur Bluetooth.",
        delay: "Délai avant coupure",
        delayCaption: "Immédiatement utilise la veille du Mac. Le délai démarre quand les écrans se mettent en veille et s’annule si les écrans se rallument ou si le Mac se met en veille avant la fin.",
        immediately: "Immédiatement",
        custom: "Personnalisé",
        customMinutes: "Minutes (1–1440)",
        lid: "Couper le Bluetooth à la fermeture du capot",
        lidCaption: "Le Bluetooth se réactive à l’ouverture du capot si cette option l’a coupé.",
        reconnect: "Reconnecter automatiquement les appareils Bluetooth",
        reconnectCaption: "Mémorise les appareils jumelés qui étaient connectés et tente de les reconnecter lorsque le Bluetooth est réactivé.",
        reconnectRequiresRestore: "Activez la réactivation du Bluetooth au réveil pour utiliser la reconnexion automatique.",
        pausedForKeepAwake: "L’automatisation du Bluetooth est en pause tant que « %@ » est activé."
    )

    static let it = BluetoothSleepStrings(
        pageTitle: "Bluetooth in stop",
        hubDescription: "Spegne il Bluetooth quando chiudi il MacBook e lo riaccende automaticamente quando lo apri. Gestisce anche il Bluetooth durante lo stop.",
        permissionName: "Bluetooth",
        permissionExplanation: "Consente a Vorssaint di accendere e spegnere il Bluetooth durante lo stop e quando muovi il coperchio, e di riconnettere i dispositivi.",
        installNeedsPermission: "Consenti l’accesso al Bluetooth in Impostazioni di Sistema, poi seleziona di nuovo Installa.",
        enable: "Spegni il Bluetooth quando il Mac va in stop",
        enableCaption: "Il Bluetooth già spento prima dello stop resta intoccato e spento alla riattivazione.",
        restoreToggle: "Riaccendi il Bluetooth quando il Mac si riattiva",
        restoreCaption: "Solo quando è stato Vorssaint a spegnerlo.",
        unsupported: "Questo Mac non ha un controller Bluetooth.",
        delay: "Ritardo di spegnimento",
        delayCaption: "Subito usa lo stop del Mac. Il ritardo parte quando gli schermi vanno in stop e si annulla se gli schermi si riattivano o il Mac va in stop prima.",
        immediately: "Subito",
        custom: "Personalizzato",
        customMinutes: "Minuti (1–1440)",
        lid: "Spegni il Bluetooth alla chiusura del coperchio",
        lidCaption: "Il Bluetooth si riattiva all’apertura del coperchio se questa opzione lo ha spento.",
        reconnect: "Riconnetti automaticamente i dispositivi Bluetooth",
        reconnectCaption: "Memorizza i dispositivi abbinati che erano connessi e prova a riconnetterli quando il Bluetooth viene riattivato.",
        reconnectRequiresRestore: "Attiva la riaccensione del Bluetooth al risveglio per usare la riconnessione automatica.",
        pausedForKeepAwake: "L’automazione del Bluetooth è in pausa quando “%@” è attivo."
    )

    static let ja = BluetoothSleepStrings(
        pageTitle: "スリープ時のBluetooth",
        hubDescription: "MacBook の蓋を閉じると Bluetooth をオフにし、蓋を開くと自動的にオンに戻します。スリープ中の Bluetooth も管理できます。",
        permissionName: "Bluetooth",
        permissionExplanation: "Vorssaint がスリープや蓋の開閉に合わせて Bluetooth を切り替え、接続済みのデバイスを再接続できるようにします。",
        installNeedsPermission: "システム設定で Bluetooth へのアクセスを許可し、もう一度「インストール」を選択してください。",
        enable: "Macがスリープしたら Bluetooth を切る",
        enableCaption: "スリープ前からオフだったBluetoothはそのままで、復帰後もオフのままです。",
        restoreToggle: "Macの復帰時に Bluetooth を戻す",
        restoreCaption: "Vorssaintが切った場合のみ戻します。",
        unsupported: "このMacにはBluetoothコントローラがありません。",
        delay: "オフにするまでの時間",
        delayCaption: "「すぐに」は Mac のスリープ時に実行します。待ち時間はディスプレイのスリープ時に始まり、先に画面が復帰するか Mac がスリープすると取り消されます。",
        immediately: "すぐに",
        custom: "カスタム",
        customMinutes: "分（1〜1440）",
        lid: "蓋を閉じたときに Bluetooth をオフにする",
        lidCaption: "この設定で Bluetooth をオフにした場合、蓋を開くとオンに戻ります。",
        reconnect: "Bluetooth デバイスを自動的に再接続",
        reconnectCaption: "Bluetooth をオフにする前に接続されていたペアリング済みデバイスを記憶し、オンにしたときに再接続を試みます。",
        reconnectRequiresRestore: "自動再接続を使うには、スリープからの復帰時に Bluetooth をオンにする設定を有効にしてください。",
        pausedForKeepAwake: "「%@」がオンの間は、Bluetooth の自動操作が一時停止します。"
    )

    static let ko = BluetoothSleepStrings(
        pageTitle: "잠자기 시 Bluetooth",
        hubDescription: "MacBook 덮개를 닫으면 Bluetooth를 끄고 열면 자동으로 다시 켭니다. 잠자기 중에도 Bluetooth를 관리할 수 있습니다.",
        permissionName: "Bluetooth",
        permissionExplanation: "Vorssaint가 잠자기와 덮개 상태에 따라 Bluetooth를 켜거나 끄고 기기를 다시 연결하도록 허용합니다.",
        installNeedsPermission: "시스템 설정에서 Bluetooth 접근을 허용한 다음 설치를 다시 선택하세요.",
        enable: "Mac이 잠자기에 들어가면 Bluetooth 끄기",
        enableCaption: "잠자기 전에 이미 꺼져 있던 Bluetooth는 건드리지 않고 깨어난 뒤에도 꺼진 채로 둡니다.",
        restoreToggle: "Mac이 깨어나면 Bluetooth 다시 켜기",
        restoreCaption: "Vorssaint가 껐을 때만 다시 켭니다.",
        unsupported: "이 Mac에는 Bluetooth 컨트롤러가 없습니다.",
        delay: "끄기까지 대기 시간",
        delayCaption: "‘즉시’는 Mac이 잠자기에 들어갈 때 실행됩니다. 대기 시간은 디스플레이가 잠들 때 시작되며, 디스플레이가 다시 켜지거나 Mac이 먼저 잠들면 취소됩니다.",
        immediately: "즉시",
        custom: "사용자 설정",
        customMinutes: "분(1~1440)",
        lid: "덮개를 닫을 때 Bluetooth 끄기",
        lidCaption: "이 옵션으로 Bluetooth를 껐다면 덮개를 열 때 다시 켜집니다.",
        reconnect: "Bluetooth 기기 자동 재연결",
        reconnectCaption: "Bluetooth가 꺼질 때 연결된 페어링 기기를 기억하고 다시 켜지면 재연결을 시도합니다.",
        reconnectRequiresRestore: "자동 재연결을 사용하려면 깨울 때 Bluetooth를 다시 켜는 옵션을 켜세요.",
        pausedForKeepAwake: "‘%@’이 켜져 있는 동안 Bluetooth 자동화가 일시 정지됩니다."
    )

    static let zhHans = BluetoothSleepStrings(
        pageTitle: "睡眠时的蓝牙",
        hubDescription: "合上 MacBook 时关闭蓝牙，打开上盖时自动重新打开蓝牙。也可在睡眠期间管理蓝牙。",
        permissionName: "蓝牙",
        permissionExplanation: "允许 Vorssaint 在睡眠或开合上盖时打开或关闭蓝牙，并重新连接之前连接的设备。",
        installNeedsPermission: "请在“系统设置”中允许蓝牙访问，然后再次点按“安装”。",
        enable: "Mac 进入睡眠时关闭蓝牙",
        enableCaption: "睡眠前就已关闭的蓝牙不会被改动，唤醒后仍保持关闭。",
        restoreToggle: "Mac 唤醒时重新打开蓝牙",
        restoreCaption: "仅在蓝牙是由 Vorssaint 关闭时。",
        unsupported: "这台 Mac 没有蓝牙控制器。",
        delay: "关闭延迟",
        delayCaption: "“立即”在 Mac 进入系统睡眠时执行。延迟从显示器进入睡眠时开始，若显示器先唤醒或 Mac 先进入系统睡眠则取消。",
        immediately: "立即",
        custom: "自定义",
        customMinutes: "分钟（1–1440）",
        lid: "合上上盖时关闭蓝牙",
        lidCaption: "如果蓝牙是由此选项关闭的，打开上盖时会重新打开蓝牙。",
        reconnect: "自动重新连接蓝牙设备",
        reconnectCaption: "记住关闭蓝牙时已连接的配对设备，并在蓝牙重新打开时尝试重连。",
        reconnectRequiresRestore: "开启唤醒时重新打开蓝牙的选项，即可使用自动重连。",
        pausedForKeepAwake: "“%@”开启时，蓝牙自动化会暂停。"
    )

    static let zhTW = BluetoothSleepStrings(
        pageTitle: "睡眠時的藍牙",
        hubDescription: "闔上 MacBook 時關閉藍牙，打開上蓋時自動重新開啟藍牙。也可在睡眠期間管理藍牙。",
        permissionName: "藍牙",
        permissionExplanation: "允許 Vorssaint 在睡眠或開闔上蓋時開啟或關閉藍牙，並重新連接先前連接的裝置。",
        installNeedsPermission: "請在「系統設定」中允許藍牙取用權限，再次選取「安裝」。",
        enable: "Mac 進入睡眠時關閉藍牙",
        enableCaption: "睡眠前就已關閉的藍牙不會被更動，喚醒後仍保持關閉。",
        restoreToggle: "Mac 喚醒時重新開啟藍牙",
        restoreCaption: "僅在藍牙是由 Vorssaint 關閉時。",
        unsupported: "這台 Mac 沒有藍牙控制器。",
        delay: "關閉延遲",
        delayCaption: "「立即」會在 Mac 進入系統睡眠時執行。延遲從顯示器進入睡眠時開始，若顯示器先喚醒或 Mac 先進入系統睡眠便會取消。",
        immediately: "立即",
        custom: "自訂",
        customMinutes: "分鐘（1–1440）",
        lid: "闔上上蓋時關閉藍牙",
        lidCaption: "若藍牙是由此選項關閉的，打開上蓋時會重新開啟藍牙。",
        reconnect: "自動重新連接藍牙裝置",
        reconnectCaption: "記住關閉藍牙時已連接的配對裝置，並在重新開啟藍牙時嘗試重新連接。",
        reconnectRequiresRestore: "開啟喚醒時重新開啟藍牙的選項，即可使用自動重新連接。",
        pausedForKeepAwake: "「%@」開啟時，藍牙自動化會暫停。"
    )

    static let zhHK = BluetoothSleepStrings(
        pageTitle: "睡眠時的藍牙",
        hubDescription: "合上 MacBook 時關閉藍牙，打開上蓋時自動重新開啟藍牙。亦可在睡眠期間管理藍牙。",
        permissionName: "藍牙",
        permissionExplanation: "允許 Vorssaint 在睡眠或開合上蓋時開啟或關閉藍牙，並重新連接之前連接的裝置。",
        installNeedsPermission: "請在「系統設定」中允許取用藍牙，然後再次選擇「安裝」。",
        enable: "Mac 進入睡眠時關閉藍牙",
        enableCaption: "睡眠前已經關閉的藍牙不會被更動，喚醒後仍然保持關閉。",
        restoreToggle: "Mac 喚醒時重新開啟藍牙",
        restoreCaption: "只在藍牙是由 Vorssaint 關閉時。",
        unsupported: "這部 Mac 沒有藍牙控制器。",
        delay: "關閉延遲",
        delayCaption: "「即時」會在 Mac 進入系統睡眠時執行。延遲從顯示器進入睡眠時開始，若顯示器先喚醒或 Mac 先進入系統睡眠便會取消。",
        immediately: "即時",
        custom: "自訂",
        customMinutes: "分鐘（1–1440）",
        lid: "合上上蓋時關閉藍牙",
        lidCaption: "如果藍牙是由此選項關閉的，打開上蓋時會重新開啟藍牙。",
        reconnect: "自動重新連接藍牙裝置",
        reconnectCaption: "記住關閉藍牙時已連接的配對裝置，並在重新開啟藍牙時嘗試重新連接。",
        reconnectRequiresRestore: "開啟喚醒時重新開啟藍牙的選項，即可使用自動重新連接。",
        pausedForKeepAwake: "「%@」開啟時，藍牙自動化會暫停。"
    )
    static let uk = BluetoothSleepStrings(
        pageTitle: "Bluetooth під час сну",
        hubDescription: "Вимикає Bluetooth після закривання MacBook й автоматично вмикає його після відкривання. Також керує Bluetooth у режимі сну.",
        permissionName: "Bluetooth",
        permissionExplanation: "Дозволяє Vorssaint вмикати й вимикати Bluetooth під час сну і руху кришки та повторно підключати пристрої.",
        installNeedsPermission: "Дозвольте доступ до Bluetooth у Системних параметрах і знову натисніть «Установити».",
        enable: "Вимикати Bluetooth, коли Mac засинає",
        enableCaption: "Bluetooth, який уже був вимкнений до сну, залишається таким і не вмикається при пробудженні.",
        restoreToggle: "Ввімкнути Bluetooth назад, коли Mac прокидається",
        restoreCaption: "Лише коли Vorssaint сам його вимкнув.",
        unsupported: "На цьому Mac немає Bluetooth-контролера.",
        delay: "Затримка вимкнення",
        delayCaption: "Режим «Одразу» спрацьовує, коли Mac переходить у режим сну. Відлік починається після засинання дисплеїв і скасовується, якщо вони прокинуться або Mac засне раніше.",
        immediately: "Одразу",
        custom: "Власна",
        customMinutes: "Хвилини (1–1440)",
        lid: "Вимикати Bluetooth під час закривання кришки",
        lidCaption: "Bluetooth знову ввімкнеться під час відкривання кришки, якщо його вимкнула ця опція.",
        reconnect: "Автоматично перепідключати пристрої Bluetooth",
        reconnectCaption: "Запам’ятовує спарені пристрої, підключені перед вимкненням Bluetooth, і намагається знову підключити їх після ввімкнення.",
        reconnectRequiresRestore: "Увімкніть відновлення Bluetooth після пробудження, щоб користуватися автоматичним перепідключенням.",
        pausedForKeepAwake: "Автоматизацію Bluetooth призупинено, доки ввімкнено «%@»."
    )
}
