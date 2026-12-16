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
            showAllSourcesCaption: "Lists every app and Safari tab playing sound under the player.",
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
            tabVolumeFormat: "Volume of %@")
        case .nl: return .init(
            splitSafariTabs: "Safari-tabbladen apart regelen",
            splitSafariTabsCaption: "Geeft elk Safari-tabblad dat geluid afspeelt een eigen volume.",
            showAllSources: "Alle geluidsbronnen tonen",
            showAllSourcesCaption: "Toont onder de speler elke app en elk Safari-tabblad dat geluid afspeelt.",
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
            tabVolumeFormat: "Volume van %@")
        case .ptBR: return .init(
            splitSafariTabs: "Separar abas do Safari",
            splitSafariTabsCaption: "Dá a cada aba do Safari que toca som o seu próprio volume.",
            showAllSources: "Mostrar todas as fontes de som",
            showAllSourcesCaption: "Lista abaixo do player todos os apps e abas do Safari que tocam som.",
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
            tabVolumeFormat: "Volume de %@")
        case .tr: return .init(
            splitSafariTabs: "Safari sekmelerini ayır",
            splitSafariTabsCaption: "Ses çalan her Safari sekmesine kendi ses düzeyini verir.",
            showAllSources: "Tüm ses kaynaklarını göster",
            showAllSourcesCaption: "Ses çalan tüm uygulamaları ve Safari sekmelerini oynatıcının altında listeler.",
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
            tabVolumeFormat: "%@ ses düzeyi")
        case .ru: return .init(
            splitSafariTabs: "Раздельный звук вкладок Safari",
            splitSafariTabsCaption: "Даёт каждой вкладке Safari со звуком собственную громкость.",
            showAllSources: "Показывать все источники звука",
            showAllSourcesCaption: "Показывает под плеером все приложения и вкладки Safari, которые воспроизводят звук.",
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
            tabVolumeFormat: "Громкость: %@")
        case .es: return .init(
            splitSafariTabs: "Separar pestañas de Safari",
            splitSafariTabsCaption: "Da a cada pestaña de Safari que reproduce sonido su propio volumen.",
            showAllSources: "Mostrar todas las fuentes de sonido",
            showAllSourcesCaption: "Muestra bajo el reproductor todas las apps y pestañas de Safari que reproducen sonido.",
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
            tabVolumeFormat: "Volumen de %@")
        case .ca: return .init(
            splitSafariTabs: "Separa les pestanyes del Safari",
            splitSafariTabsCaption: "Dona a cada pestanya del Safari que reprodueix so el seu propi volum.",
            showAllSources: "Mostra totes les fonts de so",
            showAllSourcesCaption: "Mostra sota el reproductor totes les apps i pestanyes del Safari que reprodueixen so.",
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
            tabVolumeFormat: "Volum de %@")
        case .sk: return .init(
            splitSafariTabs: "Oddeliť karty Safari",
            splitSafariTabsCaption: "Dá každej karte Safari, ktorá prehráva zvuk, vlastnú hlasitosť.",
            showAllSources: "Zobraziť všetky zdroje zvuku",
            showAllSourcesCaption: "Pod prehrávačom zobrazí všetky aplikácie a karty Safari, ktoré prehrávajú zvuk.",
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
            tabVolumeFormat: "Hlasitosť: %@")
        case .cs: return .init(
            splitSafariTabs: "Oddělit panely Safari",
            splitSafariTabsCaption: "Dá každému panelu Safari, který přehrává zvuk, vlastní hlasitost.",
            showAllSources: "Zobrazit všechny zdroje zvuku",
            showAllSourcesCaption: "Pod přehrávačem zobrazí všechny aplikace a panely Safari, které přehrávají zvuk.",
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
            tabVolumeFormat: "Hlasitost: %@")
        case .de: return .init(
            splitSafariTabs: "Safari-Tabs getrennt regeln",
            splitSafariTabsCaption: "Gibt jedem Safari-Tab mit Ton eine eigene Lautstärke.",
            showAllSources: "Alle Tonquellen anzeigen",
            showAllSourcesCaption: "Zeigt unter dem Player jede App und jeden Safari-Tab an, die Ton wiedergeben.",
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
            tabVolumeFormat: "Lautstärke von %@")
        case .fr: return .init(
            splitSafariTabs: "Onglets Safari séparés",
            splitSafariTabsCaption: "Donne à chaque onglet Safari qui émet du son son propre volume.",
            showAllSources: "Afficher toutes les sources de son",
            showAllSourcesCaption: "Liste sous le lecteur chaque app et chaque onglet Safari qui émet du son.",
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
            tabVolumeFormat: "Volume de %@")
        case .it: return .init(
            splitSafariTabs: "Separa le schede di Safari",
            splitSafariTabsCaption: "Dà a ogni scheda di Safari che riproduce audio il proprio volume.",
            showAllSources: "Mostra tutte le sorgenti audio",
            showAllSourcesCaption: "Elenca sotto il player ogni app e scheda di Safari che riproduce audio.",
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
            tabVolumeFormat: "Volume di %@")
        case .ja: return .init(
            splitSafariTabs: "Safariのタブを個別に調整",
            splitSafariTabsCaption: "音を出しているSafariのタブごとに音量を設定できます。",
            showAllSources: "すべての音源を表示",
            showAllSourcesCaption: "音を出しているすべてのAppとSafariのタブをプレーヤーの下に表示します。",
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
            tabVolumeFormat: "%@の音量")
        case .ko: return .init(
            splitSafariTabs: "Safari 탭 분리",
            splitSafariTabsCaption: "소리가 나는 Safari 탭마다 별도의 음량을 지정합니다.",
            showAllSources: "모든 소리 소스 보기",
            showAllSourcesCaption: "소리가 나는 모든 앱과 Safari 탭을 플레이어 아래에 표시합니다.",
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
            tabVolumeFormat: "%@ 음량")
        case .uk: return .init(
            splitSafariTabs: "Окремий звук вкладок Safari",
            splitSafariTabsCaption: "Дає кожній вкладці Safari зі звуком власну гучність.",
            showAllSources: "Показувати всі джерела звуку",
            showAllSourcesCaption: "Показує під програвачем усі програми та вкладки Safari, які відтворюють звук.",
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
            tabVolumeFormat: "Гучність: %@")
        case .zhHans: return .init(
            splitSafariTabs: "单独调节 Safari 标签页",
            splitSafariTabsCaption: "为每个正在播放声音的 Safari 标签页提供独立音量。",
            showAllSources: "显示所有声音来源",
            showAllSourcesCaption: "在播放器下方列出所有正在播放声音的 App 和 Safari 标签页。",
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
            tabVolumeFormat: "%@的音量")
        case .zhTW: return .init(
            splitSafariTabs: "分開調整 Safari 標籤頁",
            splitSafariTabsCaption: "讓每個正在播放聲音的 Safari 標籤頁有自己的音量。",
            showAllSources: "顯示所有聲音來源",
            showAllSourcesCaption: "在播放器下方列出所有正在播放聲音的 App 和 Safari 標籤頁。",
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
            tabVolumeFormat: "%@的音量")
        case .zhHK: return .init(
            splitSafariTabs: "分開調整 Safari 標籤頁",
            splitSafariTabsCaption: "讓每個正在播放聲音的 Safari 標籤頁有自己的音量。",
            showAllSources: "顯示所有聲音來源",
            showAllSourcesCaption: "在播放器下方列出所有正在播放聲音的 App 和 Safari 標籤頁。",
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
            tabVolumeFormat: "%@的音量")
        }
    }
}
