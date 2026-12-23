// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct SafariTabAudioStrings {
    let splitSafariTabs: String
    let splitSafariTabsCaption: String
    let showAllSources: String
    let showAllSourcesCaption: String
    let alsoPlaying: String
    let goToTab: String
    let muteTab: String
    let unmuteTab: String
    let mute: String
    let unmute: String
    let play: String
    let pause: String
    let javaScriptHint: String
    let accessibilityHint: String
    let automationHint: String
    let automationPermission: String
    let automationExplanation: String
    private let tabVolumeFormat: String

    /// Accessibility label for a tab's volume slider.
    func tabVolume(_ title: String) -> String {
        String(format: tabVolumeFormat, title)
    }

    /// Not localized: a tab that exposes no title is named after the browser.
    static func tabFallbackName(pid: Int32?) -> String {
        guard let pid else { return "Safari Tab" }
        return "Safari Tab (\(pid))"
    }

    static func localized(_ language: AppLanguage) -> SafariTabAudioStrings {
        switch language {
        case .enUS: return .init(
            splitSafariTabs: "Separate Safari tabs",
            splitSafariTabsCaption: "Gives each Safari tab that plays sound its own volume.",
            showAllSources: "Show all sound sources",
            showAllSourcesCaption: "With two or more apps or Safari tabs playing sound, lists them all in place of the player.",
            alsoPlaying: "Also playing",
            goToTab: "Go to Tab",
            muteTab: "Mute Tab",
            unmuteTab: "Unmute Tab",
            mute: "Mute",
            unmute: "Unmute",
            play: "Play",
            pause: "Pause",
            javaScriptHint: "To set each tab’s volume, turn on Allow JavaScript from Apple Events in Safari’s Develop menu.",
            accessibilityHint: "Allow Accessibility access to list Safari tabs.",
            automationHint: "Allow control of Safari in System Settings › Privacy & Security › Automation.",
            automationPermission: "Safari automation",
            automationExplanation: "Sets the volume of each Safari tab, and mutes or pauses it. macOS asks the first time you mute a tab.",
            tabVolumeFormat: "Volume of %@")
        case .nl: return .init(
            splitSafariTabs: "Safari-tabbladen apart regelen",
            splitSafariTabsCaption: "Geeft elk Safari-tabblad dat geluid afspeelt een eigen volume.",
            showAllSources: "Alle geluidsbronnen tonen",
            showAllSourcesCaption: "Als twee of meer apps of Safari-tabbladen geluid afspelen, worden ze allemaal getoond in plaats van de speler.",
            alsoPlaying: "Speelt ook",
            goToTab: "Ga naar tabblad",
            muteTab: "Tabblad dempen",
            unmuteTab: "Demping van tabblad opheffen",
            mute: "Dempen",
            unmute: "Demping opheffen",
            play: "Afspelen",
            pause: "Onderbreken",
            javaScriptHint: "Schakel Sta JavaScript van Apple Events toe in het Ontwikkel-menu van Safari in om het volume per tabblad in te stellen.",
            accessibilityHint: "Geef toegang via Toegankelijkheid om Safari-tabbladen te tonen.",
            automationHint: "Sta de bediening van Safari toe in Systeeminstellingen › Privacy en beveiliging › Automatisering.",
            automationPermission: "Safari-automatisering",
            automationExplanation: "Stelt het volume van elk Safari-tabblad in en dempt of onderbreekt het. macOS vraagt toestemming wanneer je voor het eerst een tabblad dempt.",
            tabVolumeFormat: "Volume van %@")
        case .ptBR: return .init(
            splitSafariTabs: "Separar abas do Safari",
            splitSafariTabsCaption: "Dá a cada aba do Safari que toca som o seu próprio volume.",
            showAllSources: "Mostrar todas as fontes de som",
            showAllSourcesCaption: "Com dois ou mais apps ou abas do Safari tocando som, lista todos no lugar do player.",
            alsoPlaying: "Também tocando",
            goToTab: "Ir para a aba",
            muteTab: "Silenciar aba",
            unmuteTab: "Reativar som da aba",
            mute: "Silenciar",
            unmute: "Reativar som",
            play: "Reproduzir",
            pause: "Pausar",
            javaScriptHint: "Para ajustar o volume de cada aba, ative Permitir JavaScript de Apple Events no menu Desenvolvedor do Safari.",
            accessibilityHint: "Permita o acesso de Acessibilidade para listar as abas do Safari.",
            automationHint: "Permita o controle do Safari em Ajustes do Sistema › Privacidade e Segurança › Automação.",
            automationPermission: "Automação do Safari",
            automationExplanation: "Ajusta o volume de cada aba do Safari e a silencia ou pausa. O macOS pede permissão na primeira vez que você silencia uma aba.",
            tabVolumeFormat: "Volume de %@")
        case .tr: return .init(
            splitSafariTabs: "Safari sekmelerini ayır",
            splitSafariTabsCaption: "Ses çalan her Safari sekmesine kendi ses düzeyini verir.",
            showAllSources: "Tüm ses kaynaklarını göster",
            showAllSourcesCaption: "İki veya daha fazla uygulama ya da Safari sekmesi ses çaldığında hepsini oynatıcının yerine listeler.",
            alsoPlaying: "Ayrıca çalıyor",
            goToTab: "Sekmeye git",
            muteTab: "Sekmeyi sessize al",
            unmuteTab: "Sekmenin sesini aç",
            mute: "Sessize al",
            unmute: "Sesi aç",
            play: "Oynat",
            pause: "Duraklat",
            javaScriptHint: "Her sekmenin ses düzeyini ayarlamak için Safari’nin Geliştir menüsünde Apple Events’ten JavaScript’e İzin Ver seçeneğini açın.",
            accessibilityHint: "Safari sekmelerini listelemek için Erişilebilirlik erişimine izin verin.",
            automationHint: "Safari’nin denetimine Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon bölümünden izin verin.",
            automationPermission: "Safari otomasyonu",
            automationExplanation: "Her Safari sekmesinin ses düzeyini ayarlar, sekmeyi sessize alır veya duraklatır. macOS bir sekmeyi ilk kez sessize aldığınızda izin ister.",
            tabVolumeFormat: "%@ ses düzeyi")
        case .ru: return .init(
            splitSafariTabs: "Раздельный звук вкладок Safari",
            splitSafariTabsCaption: "Даёт каждой вкладке Safari со звуком собственную громкость.",
            showAllSources: "Показывать все источники звука",
            showAllSourcesCaption: "Когда звук воспроизводят два или более приложения или вкладки Safari, показывает их все вместо плеера.",
            alsoPlaying: "Также играет",
            goToTab: "Перейти к вкладке",
            muteTab: "Отключить звук вкладки",
            unmuteTab: "Включить звук вкладки",
            mute: "Отключить звук",
            unmute: "Включить звук",
            play: "Воспроизвести",
            pause: "Пауза",
            javaScriptHint: "Чтобы настроить громкость каждой вкладки, включите «Разрешить JavaScript из Apple Events» в меню «Разработка» в Safari.",
            accessibilityHint: "Разрешите доступ к универсальному доступу, чтобы получать список вкладок Safari.",
            automationHint: "Разрешите управление Safari в разделе «Системные настройки › Конфиденциальность и безопасность › Автоматизация».",
            automationPermission: "Автоматизация Safari",
            automationExplanation: "Настраивает громкость каждой вкладки Safari, отключает её звук или ставит на паузу. macOS запрашивает разрешение, когда вы впервые отключаете звук вкладки.",
            tabVolumeFormat: "Громкость: %@")
        case .es: return .init(
            splitSafariTabs: "Separar pestañas de Safari",
            splitSafariTabsCaption: "Da a cada pestaña de Safari que reproduce sonido su propio volumen.",
            showAllSources: "Mostrar todas las fuentes de sonido",
            showAllSourcesCaption: "Cuando dos o más apps o pestañas de Safari reproducen sonido, las muestra todas en lugar del reproductor.",
            alsoPlaying: "También suena",
            goToTab: "Ir a la pestaña",
            muteTab: "Silenciar pestaña",
            unmuteTab: "Activar sonido de la pestaña",
            mute: "Silenciar",
            unmute: "Activar sonido",
            play: "Reproducir",
            pause: "Pausar",
            javaScriptHint: "Para ajustar el volumen de cada pestaña, activa Permitir JavaScript desde Apple Events en el menú Desarrollo de Safari.",
            accessibilityHint: "Permite el acceso de Accesibilidad para listar las pestañas de Safari.",
            automationHint: "Permite el control de Safari en Ajustes del Sistema › Privacidad y seguridad › Automatización.",
            automationPermission: "Automatización de Safari",
            automationExplanation: "Ajusta el volumen de cada pestaña de Safari y la silencia o pausa. macOS pide permiso la primera vez que silencias una pestaña.",
            tabVolumeFormat: "Volumen de %@")
        case .ca: return .init(
            splitSafariTabs: "Separa les pestanyes del Safari",
            splitSafariTabsCaption: "Dona a cada pestanya del Safari que reprodueix so el seu propi volum.",
            showAllSources: "Mostra totes les fonts de so",
            showAllSourcesCaption: "Quan dues o més apps o pestanyes del Safari reprodueixen so, les mostra totes en lloc del reproductor.",
            alsoPlaying: "També sona",
            goToTab: "Ves a la pestanya",
            muteTab: "Silencia la pestanya",
            unmuteTab: "Activa el so de la pestanya",
            mute: "Silencia",
            unmute: "Activa el so",
            play: "Reprodueix",
            pause: "Pausa",
            javaScriptHint: "Per ajustar el volum de cada pestanya, activa Permet JavaScript des d’Apple Events al menú Desenvolupament del Safari.",
            accessibilityHint: "Permet l’accés d’Accessibilitat per llistar les pestanyes del Safari.",
            automationHint: "Permet el control del Safari a Configuració del Sistema › Privadesa i seguretat › Automatització.",
            automationPermission: "Automatització del Safari",
            automationExplanation: "Ajusta el volum de cada pestanya del Safari i la silencia o la posa en pausa. macOS demana permís la primera vegada que silencies una pestanya.",
            tabVolumeFormat: "Volum de %@")
        case .sk: return .init(
            splitSafariTabs: "Oddeliť karty Safari",
            splitSafariTabsCaption: "Dá každej karte Safari, ktorá prehráva zvuk, vlastnú hlasitosť.",
            showAllSources: "Zobraziť všetky zdroje zvuku",
            showAllSourcesCaption: "Keď zvuk prehrávajú aspoň dve aplikácie alebo karty Safari, zobrazí ich všetky namiesto prehrávača.",
            alsoPlaying: "Hrá aj",
            goToTab: "Prejsť na kartu",
            muteTab: "Stlmiť kartu",
            unmuteTab: "Zrušiť stlmenie karty",
            mute: "Stlmiť",
            unmute: "Zrušiť stlmenie",
            play: "Prehrať",
            pause: "Pozastaviť",
            javaScriptHint: "Ak chcete nastaviť hlasitosť jednotlivých kariet, zapnite v ponuke Vývojár v Safari možnosť Povoliť JavaScript z Apple Events.",
            accessibilityHint: "Povoľte prístup k Zjednodušeniu ovládania, aby sa dali zobraziť karty Safari.",
            automationHint: "Povoľte ovládanie Safari v časti Systémové nastavenia › Súkromie a zabezpečenie › Automatizácia.",
            automationPermission: "Automatizácia Safari",
            automationExplanation: "Nastavuje hlasitosť každej karty Safari a dokáže ju stlmiť alebo pozastaviť. macOS sa spýta, keď prvýkrát stlmíte kartu.",
            tabVolumeFormat: "Hlasitosť: %@")
        case .cs: return .init(
            splitSafariTabs: "Oddělit panely Safari",
            splitSafariTabsCaption: "Dá každému panelu Safari, který přehrává zvuk, vlastní hlasitost.",
            showAllSources: "Zobrazit všechny zdroje zvuku",
            showAllSourcesCaption: "Když zvuk přehrávají alespoň dvě aplikace nebo panely Safari, zobrazí je všechny místo přehrávače.",
            alsoPlaying: "Hraje také",
            goToTab: "Přejít na panel",
            muteTab: "Ztlumit panel",
            unmuteTab: "Zrušit ztlumení panelu",
            mute: "Ztlumit",
            unmute: "Zrušit ztlumení",
            play: "Přehrát",
            pause: "Pozastavit",
            javaScriptHint: "Chcete-li nastavit hlasitost jednotlivých panelů, zapněte v nabídce Vývojář v Safari možnost Povolit JavaScript z Apple Events.",
            accessibilityHint: "Povolte přístup k Zpřístupnění, aby bylo možné zobrazit panely Safari.",
            automationHint: "Povolte ovládání Safari v části Nastavení systému › Soukromí a zabezpečení › Automatizace.",
            automationPermission: "Automatizace Safari",
            automationExplanation: "Nastavuje hlasitost každého panelu Safari a dokáže ho ztlumit nebo pozastavit. macOS se zeptá, když poprvé ztlumíte panel.",
            tabVolumeFormat: "Hlasitost: %@")
        case .de: return .init(
            splitSafariTabs: "Safari-Tabs getrennt regeln",
            splitSafariTabsCaption: "Gibt jedem Safari-Tab mit Ton eine eigene Lautstärke.",
            showAllSources: "Alle Tonquellen anzeigen",
            showAllSourcesCaption: "Wenn zwei oder mehr Apps oder Safari-Tabs Ton wiedergeben, werden alle anstelle des Players angezeigt.",
            alsoPlaying: "Spielt auch",
            goToTab: "Zum Tab wechseln",
            muteTab: "Tab stummschalten",
            unmuteTab: "Stummschaltung des Tabs aufheben",
            mute: "Stummschalten",
            unmute: "Stummschaltung aufheben",
            play: "Wiedergeben",
            pause: "Pausieren",
            javaScriptHint: "Um die Lautstärke jedes Tabs einzustellen, aktiviere im Entwickler-Menü von Safari JavaScript von Apple Events erlauben.",
            accessibilityHint: "Erlaube den Zugriff über Bedienungshilfen, um Safari-Tabs aufzulisten.",
            automationHint: "Erlaube die Steuerung von Safari in Systemeinstellungen › Datenschutz & Sicherheit › Automation.",
            automationPermission: "Safari-Automation",
            automationExplanation: "Stellt die Lautstärke jedes Safari-Tabs ein und schaltet ihn stumm oder pausiert ihn. macOS fragt, wenn du zum ersten Mal einen Tab stummschaltest.",
            tabVolumeFormat: "Lautstärke von %@")
        case .fr: return .init(
            splitSafariTabs: "Onglets Safari séparés",
            splitSafariTabsCaption: "Donne à chaque onglet Safari qui émet du son son propre volume.",
            showAllSources: "Afficher toutes les sources de son",
            showAllSourcesCaption: "Quand au moins deux apps ou onglets Safari émettent du son, les liste tous à la place du lecteur.",
            alsoPlaying: "Aussi en lecture",
            goToTab: "Aller à l’onglet",
            muteTab: "Couper le son de l’onglet",
            unmuteTab: "Réactiver le son de l’onglet",
            mute: "Couper le son",
            unmute: "Réactiver le son",
            play: "Lecture",
            pause: "Pause",
            javaScriptHint: "Pour régler le volume de chaque onglet, activez « Autoriser JavaScript depuis les Apple Events » dans le menu Développement de Safari.",
            accessibilityHint: "Autorisez l’accès à l’accessibilité pour lister les onglets Safari.",
            automationHint: "Autorisez le contrôle de Safari dans Réglages Système › Confidentialité et sécurité › Automatisation.",
            automationPermission: "Automatisation de Safari",
            automationExplanation: "Règle le volume de chaque onglet Safari, coupe son son ou le met en pause. macOS demande l’autorisation la première fois que vous coupez le son d’un onglet.",
            tabVolumeFormat: "Volume de %@")
        case .it: return .init(
            splitSafariTabs: "Separa le schede di Safari",
            splitSafariTabsCaption: "Dà a ogni scheda di Safari che riproduce audio il proprio volume.",
            showAllSources: "Mostra tutte le sorgenti audio",
            showAllSourcesCaption: "Quando due o più app o schede di Safari riproducono audio, le elenca tutte al posto del player.",
            alsoPlaying: "In riproduzione anche",
            goToTab: "Vai alla scheda",
            muteTab: "Disattiva l’audio della scheda",
            unmuteTab: "Riattiva l’audio della scheda",
            mute: "Disattiva audio",
            unmute: "Riattiva audio",
            play: "Riproduci",
            pause: "Pausa",
            javaScriptHint: "Per impostare il volume di ogni scheda, attiva Consenti JavaScript da eventi Apple nel menu Sviluppo di Safari.",
            accessibilityHint: "Consenti l’accesso a Accessibilità per elencare le schede di Safari.",
            automationHint: "Consenti il controllo di Safari in Impostazioni di Sistema › Privacy e sicurezza › Automazione.",
            automationPermission: "Automazione di Safari",
            automationExplanation: "Regola il volume di ogni scheda di Safari e ne disattiva l’audio o la mette in pausa. macOS lo chiede la prima volta che disattivi l’audio di una scheda.",
            tabVolumeFormat: "Volume di %@")
        case .ja: return .init(
            splitSafariTabs: "Safariのタブを個別に調整",
            splitSafariTabsCaption: "音を出しているSafariのタブごとに音量を設定できます。",
            showAllSources: "すべての音源を表示",
            showAllSourcesCaption: "2つ以上のAppやSafariのタブが音を出しているときは、プレーヤーの代わりにすべてを一覧表示します。",
            alsoPlaying: "ほかに再生中",
            goToTab: "タブへ移動",
            muteTab: "タブをミュート",
            unmuteTab: "タブのミュートを解除",
            mute: "ミュート",
            unmute: "ミュート解除",
            play: "再生",
            pause: "一時停止",
            javaScriptHint: "タブごとの音量を設定するには、Safariの「開発」メニューで「Apple EventからのJavaScriptを許可」をオンにしてください。",
            accessibilityHint: "Safariのタブを一覧表示するには、アクセシビリティへのアクセスを許可してください。",
            automationHint: "システム設定 › プライバシーとセキュリティ › オートメーションでSafariの操作を許可してください。",
            automationPermission: "Safariの自動化",
            automationExplanation: "Safariの各タブの音量を設定し、ミュートや一時停止を行います。初めてタブをミュートするときにmacOSが許可を求めます。",
            tabVolumeFormat: "%@の音量")
        case .ko: return .init(
            splitSafariTabs: "Safari 탭 분리",
            splitSafariTabsCaption: "소리가 나는 Safari 탭마다 별도의 음량을 지정합니다.",
            showAllSources: "모든 소리 소스 보기",
            showAllSourcesCaption: "두 개 이상의 앱이나 Safari 탭에서 소리가 나면 플레이어 대신 모두 목록으로 표시합니다.",
            alsoPlaying: "함께 재생 중",
            goToTab: "탭으로 이동",
            muteTab: "탭 음소거",
            unmuteTab: "탭 음소거 해제",
            mute: "음소거",
            unmute: "음소거 해제",
            play: "재생",
            pause: "일시 정지",
            javaScriptHint: "탭별 음량을 설정하려면 Safari의 개발 메뉴에서 Apple 이벤트에서 JavaScript 허용을 켜십시오.",
            accessibilityHint: "Safari 탭 목록을 보려면 손쉬운 사용 접근을 허용하십시오.",
            automationHint: "시스템 설정 › 개인정보 보호 및 보안 › 자동화에서 Safari 제어를 허용하십시오.",
            automationPermission: "Safari 자동화",
            automationExplanation: "각 Safari 탭의 음량을 설정하고 음소거하거나 일시 정지합니다. 탭을 처음 음소거할 때 macOS가 권한을 요청합니다.",
            tabVolumeFormat: "%@ 음량")
        case .uk: return .init(
            splitSafariTabs: "Окремий звук вкладок Safari",
            splitSafariTabsCaption: "Дає кожній вкладці Safari зі звуком власну гучність.",
            showAllSources: "Показувати всі джерела звуку",
            showAllSourcesCaption: "Коли звук відтворюють дві чи більше програм або вкладок Safari, показує їх усі замість програвача.",
            alsoPlaying: "Також грає",
            goToTab: "Перейти до вкладки",
            muteTab: "Вимкнути звук вкладки",
            unmuteTab: "Увімкнути звук вкладки",
            mute: "Вимкнути звук",
            unmute: "Увімкнути звук",
            play: "Відтворити",
            pause: "Пауза",
            javaScriptHint: "Щоб налаштувати гучність кожної вкладки, увімкніть «Дозволити JavaScript з Apple Events» у меню «Розробка» в Safari.",
            accessibilityHint: "Дозвольте доступ до універсального доступу, щоб переглядати список вкладок Safari.",
            automationHint: "Дозвольте керування Safari в розділі «Системні параметри › Конфіденційність і безпека › Автоматизація».",
            automationPermission: "Автоматизація Safari",
            automationExplanation: "Налаштовує гучність кожної вкладки Safari, вимикає її звук або призупиняє. macOS запитує дозвіл, коли ви вперше вимикаєте звук вкладки.",
            tabVolumeFormat: "Гучність: %@")
        case .zhHans: return .init(
            splitSafariTabs: "单独调节 Safari 标签页",
            splitSafariTabsCaption: "为每个正在播放声音的 Safari 标签页提供独立音量。",
            showAllSources: "显示所有声音来源",
            showAllSourcesCaption: "当两个或更多 App 或 Safari 标签页播放声音时，列出全部来源以替代播放器。",
            alsoPlaying: "同时播放",
            goToTab: "前往标签页",
            muteTab: "将标签页静音",
            unmuteTab: "取消标签页静音",
            mute: "静音",
            unmute: "取消静音",
            play: "播放",
            pause: "暂停",
            javaScriptHint: "要设置每个标签页的音量，请在 Safari 的“开发”菜单中打开“允许来自 Apple 事件的 JavaScript”。",
            accessibilityHint: "请允许辅助功能访问，以列出 Safari 标签页。",
            automationHint: "请在“系统设置 › 隐私与安全性 › 自动化”中允许控制 Safari。",
            automationPermission: "Safari 自动化",
            automationExplanation: "调节每个 Safari 标签页的音量，并可静音或暂停。首次将标签页静音时，macOS 会请求授权。",
            tabVolumeFormat: "%@的音量")
        case .zhTW: return .init(
            splitSafariTabs: "分開調整 Safari 標籤頁",
            splitSafariTabsCaption: "讓每個正在播放聲音的 Safari 標籤頁有自己的音量。",
            showAllSources: "顯示所有聲音來源",
            showAllSourcesCaption: "當兩個以上的 App 或 Safari 標籤頁播放聲音時，會以列表取代播放器並列出全部。",
            alsoPlaying: "同時播放",
            goToTab: "前往標籤頁",
            muteTab: "將標籤頁靜音",
            unmuteTab: "取消標籤頁靜音",
            mute: "靜音",
            unmute: "取消靜音",
            play: "播放",
            pause: "暫停",
            javaScriptHint: "若要設定每個標籤頁的音量，請在 Safari 的「開發」選單中開啟「允許來自 Apple 事件的 JavaScript」。",
            accessibilityHint: "請允許輔助使用存取權限，以列出 Safari 標籤頁。",
            automationHint: "請在「系統設定 › 隱私權與安全性 › 自動化」中允許控制 Safari。",
            automationPermission: "Safari 自動化",
            automationExplanation: "調整每個 Safari 標籤頁的音量，並可靜音或暫停。首次將標籤頁靜音時，macOS 會要求授權。",
            tabVolumeFormat: "%@的音量")
        case .zhHK: return .init(
            splitSafariTabs: "分開調整 Safari 標籤頁",
            splitSafariTabsCaption: "讓每個正在播放聲音的 Safari 標籤頁有自己的音量。",
            showAllSources: "顯示所有聲音來源",
            showAllSourcesCaption: "當兩個或以上 App 或 Safari 標籤頁播放聲音時，會以列表取代播放器並列出全部。",
            alsoPlaying: "同時播放",
            goToTab: "前往標籤頁",
            muteTab: "將標籤頁靜音",
            unmuteTab: "取消標籤頁靜音",
            mute: "靜音",
            unmute: "取消靜音",
            play: "播放",
            pause: "暫停",
            javaScriptHint: "如要設定每個標籤頁的音量，請在 Safari 的「開發」選單中開啟「允許來自 Apple 事件的 JavaScript」。",
            accessibilityHint: "請允許輔助使用權限，以列出 Safari 標籤頁。",
            automationHint: "請在「系統設定 › 隱私與安全性 › 自動操作」中允許控制 Safari。",
            automationPermission: "Safari 自動化",
            automationExplanation: "調整每個 Safari 標籤頁的音量，並可靜音或暫停。首次將標籤頁靜音時，macOS 會要求授權。",
            tabVolumeFormat: "%@的音量")
        }
    }
}
