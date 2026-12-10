// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentInteractionProviderStrings {
    let sessionSetupHint: String
    let selectSupportedAgent: String
    let completeSetup: String
    let manageIntegration: String
    let claudeDesktopChat = "Claude Desktop (Chat)"
    let codexDesktop = "Codex Desktop"
    let terminalAutomationTitle: String
    let terminalAutomationHint: String
    let desktopHint: String
    let codexDesktopHint: String
    let reinstall: String
    let codexSupport: String
    let sharedCodexSessions: String
    let sharedCodexSessionsHint: String
}

extension FeatureStrings {
    static func agentInteractionProviders(_ language: AppLanguage) -> AgentInteractionProviderStrings {
        switch language {
        case .enUS: return .init(
            sessionSetupHint: "Connects the desktop app and installs the terminal integration for each supported agent selected above.",
            selectSupportedAgent: "To monitor sessions, turn on Claude or Codex under Agents.",
            completeSetup: "Finish setup", manageIntegration: "Integration settings",
            terminalAutomationTitle: "Return to terminal",
            terminalAutomationHint: "Allow Vorssaint to control Terminal or iTerm2 when macOS asks for Automation permission. It can then open the tab or pane where the session is running.",
            desktopHint: "Allow Accessibility to follow conversations displayed in Claude Desktop. Alerts can be delayed while the Claude window is fully hidden.",
            codexDesktopHint: "Local Codex Desktop sessions appear automatically.",
            reinstall: "Reinstall",
            codexSupport: "Open /hooks in Codex and trust this integration after installation.",
            sharedCodexSessions: "Monitor sessions on the shared Codex server",
            sharedCodexSessionsHint: "Connect to an already-running local Codex shared server. Only sessions using that server are included.")
        case .ptBR: return .init(
            sessionSetupHint: "Conecta o app de desktop e instala a integração do terminal para cada agente compatível selecionado acima.",
            selectSupportedAgent: "Para acompanhar sessões, ative Claude ou Codex em Agentes.",
            completeSetup: "Concluir configuração", manageIntegration: "Ajustes da integração",
            terminalAutomationTitle: "Voltar ao terminal",
            terminalAutomationHint: "Quando o macOS solicitar a permissão de Automação, permita que o Vorssaint controle o Terminal ou o iTerm2 para voltar à aba ou ao painel da sessão.",
            desktopHint: "Permita o acesso à Acessibilidade para acompanhar as conversas exibidas no Claude Desktop. Os alertas podem atrasar enquanto a janela do Claude estiver totalmente oculta.",
            codexDesktopHint: "As sessões locais do Codex Desktop aparecem automaticamente.",
            reinstall: "Reinstalar",
            codexSupport: "Abra /hooks no Codex e confie nesta integração após a instalação.",
            sharedCodexSessions: "Monitorar sessões no servidor compartilhado do Codex",
            sharedCodexSessionsHint: "Conecta a um servidor local compartilhado do Codex já em execução. Inclui apenas as sessões que usam esse servidor.")
        case .es: return .init(
            sessionSetupHint: "Conecta la aplicación de escritorio e instala la integración de terminal de cada agente compatible seleccionado arriba.",
            selectSupportedAgent: "Para seguir sesiones, activa Claude o Codex en Agentes.",
            completeSetup: "Completar configuración", manageIntegration: "Ajustes de la integración",
            terminalAutomationTitle: "Volver al terminal",
            terminalAutomationHint: "Cuando macOS solicite permiso de Automatización, permite que Vorssaint controle Terminal o iTerm2 para volver a la pestaña o al panel de la sesión.",
            desktopHint: "Concede acceso a Accesibilidad para seguir las conversaciones que se muestran en Claude Desktop. Las alertas pueden retrasarse mientras la ventana de Claude esté completamente oculta.",
            codexDesktopHint: "Las sesiones locales de Codex Desktop aparecen automáticamente.",
            reinstall: "Reinstalar",
            codexSupport: "Abre /hooks en Codex y confía en esta integración tras instalarla.",
            sharedCodexSessions: "Seguir sesiones del servidor compartido de Codex",
            sharedCodexSessionsHint: "Conecta con un servidor local compartido de Codex que ya esté en ejecución. Solo incluye las sesiones que usan ese servidor.")
        case .sk: return .init(
            sessionSetupHint: "Pre každého podporovaného agenta vybraného vyššie pripojí počítačovú aplikáciu a nainštaluje integráciu terminálu.",
            selectSupportedAgent: "Ak chcete sledovať relácie, v časti Agenti zapnite Claude alebo Codex.",
            completeSetup: "Dokončiť nastavenie", manageIntegration: "Nastavenia integrácie",
            terminalAutomationTitle: "Späť do terminálu",
            terminalAutomationHint: "V nastaveniach Automatizácia povoľte aplikácii Vorssaint ovládať Terminál alebo iTerm2, aby ste sa mohli vrátiť na tab alebo panel relácie.",
            desktopHint: "Povoľte prístup k funkciám prístupnosti na sledovanie konverzácií zobrazených v Claude Desktop. Ak je okno Claude úplne skryté, upozornenia môžu prísť neskôr.",
            codexDesktopHint: "Lokálne relácie aplikácie Codex Desktop sa zobrazia automaticky.",
            reinstall: "Preinštalovať",
            codexSupport: "Po inštalácii otvorte /hooks v Codexe a označte integráciu ako dôveryhodnú.",
            sharedCodexSessions: "Sledovať relácie na zdieľanom serveri Codex",
            sharedCodexSessionsHint: "Pripojí sa k už spustenému lokálnemu zdieľanému serveru Codex. Zahŕňa len relácie používajúce tento server.")
        case .de: return .init(
            sessionSetupHint: "Verbindet für jeden oben ausgewählten unterstützten Agenten die Desktop-App und installiert die Terminal-Integration.",
            selectSupportedAgent: "Aktiviere unter „Agenten“ Claude oder Codex, um Sitzungen zu verfolgen.",
            completeSetup: "Einrichtung abschließen", manageIntegration: "Integrationseinstellungen",
            terminalAutomationTitle: "Zurück zum Terminal",
            terminalAutomationHint: "Wenn macOS nach der Berechtigung für Automation fragt, erlaube Vorssaint, Terminal oder iTerm2 zu steuern. So kann Vorssaint den Tab oder Bereich der Sitzung öffnen.",
            desktopHint: "Erlaube den Zugriff auf die Bedienungshilfen, um die in Claude Desktop angezeigten Unterhaltungen zu verfolgen. Wenn das Claude-Fenster vollständig verdeckt ist, können Meldungen verspätet eintreffen.",
            codexDesktopHint: "Lokale Sitzungen von Codex Desktop erscheinen automatisch.",
            reinstall: "Neu installieren",
            codexSupport: "Öffne nach der Installation /hooks in Codex und vertraue dieser Integration.",
            sharedCodexSessions: "Sitzungen auf dem gemeinsamen Codex-Server verfolgen",
            sharedCodexSessionsHint: "Verbindet sich mit einem bereits laufenden lokalen gemeinsamen Codex-Server. Nur Sitzungen auf diesem Server werden einbezogen.")
        case .fr: return .init(
            sessionSetupHint: "Connecte l’app de bureau et installe l’intégration du terminal pour chaque agent compatible sélectionné ci-dessus.",
            selectSupportedAgent: "Pour suivre des sessions, activez Claude ou Codex dans Agents.",
            completeSetup: "Terminer la configuration", manageIntegration: "Réglages de l’intégration",
            terminalAutomationTitle: "Retour au terminal",
            terminalAutomationHint: "L’autorisation Automatisation permet à Vorssaint de revenir à l’onglet de Terminal ou au volet d’iTerm2 où la session est ouverte.",
            desktopHint: "Autorisez l’accès aux fonctions d’accessibilité pour suivre les conversations affichées dans Claude Desktop. Si la fenêtre de Claude est entièrement masquée, l’alerte peut arriver en retard.",
            codexDesktopHint: "Les sessions locales de Codex Desktop s’affichent automatiquement.",
            reinstall: "Réinstaller",
            codexSupport: "Après l’installation, ouvrez /hooks dans Codex et autorisez cette intégration.",
            sharedCodexSessions: "Suivre les sessions du serveur partagé Codex",
            sharedCodexSessionsHint: "Se connecte à un serveur partagé Codex local déjà démarré. Seules les sessions utilisant ce serveur sont incluses.")
        case .it: return .init(
            sessionSetupHint: "Collega l’app desktop e installa l’integrazione del terminale per ogni agente compatibile selezionato sopra.",
            selectSupportedAgent: "Per monitorare le sessioni, attiva Claude o Codex in Agenti.",
            completeSetup: "Completa configurazione", manageIntegration: "Impostazioni dell’integrazione",
            terminalAutomationTitle: "Torna al terminale",
            terminalAutomationHint: "Quando macOS richiede il permesso di Automazione, consenti a Vorssaint di controllare Terminale o iTerm2 per tornare al pannello o al riquadro della sessione.",
            desktopHint: "Consenti l’accesso ad Accessibilità per seguire le conversazioni visualizzate in Claude Desktop. Quando la finestra di Claude è completamente nascosta, gli avvisi possono arrivare in ritardo.",
            codexDesktopHint: "Le sessioni locali di Codex Desktop vengono mostrate automaticamente.",
            reinstall: "Reinstalla",
            codexSupport: "Dopo l’installazione, apri /hooks in Codex e autorizza questa integrazione.",
            sharedCodexSessions: "Monitora le sessioni sul server condiviso di Codex",
            sharedCodexSessionsHint: "Si connette a un server condiviso Codex locale già in esecuzione. Include solo le sessioni che usano quel server.")
        case .ja: return .init(
            sessionSetupHint: "上で選択した対応エージェントのデスクトップアプリに接続し、ターミナル連携をインストールします。",
            selectSupportedAgent: "セッションを監視するには、「エージェント」で Claude または Codex をオンにしてください。",
            completeSetup: "設定を完了", manageIntegration: "連携設定",
            terminalAutomationTitle: "ターミナルに戻る",
            terminalAutomationHint: "macOS で「オートメーション」の許可を求められたら、Vorssaint がターミナルまたは iTerm2 を制御することを許可してください。セッションのタブやペインに戻れるようになります。",
            desktopHint: "Claude Desktopに表示されている会話を追跡するには、アクセシビリティへのアクセスを許可してください。Claude のウインドウが完全に隠れていると、通知が遅れることがあります。",
            codexDesktopHint: "Codex Desktop のローカルセッションが自動で表示されます。",
            reinstall: "再インストール",
            codexSupport: "インストール後、Codex で /hooks を開き、この連携を信頼してください。",
            sharedCodexSessions: "Codex共有サーバーのセッションを監視",
            sharedCodexSessionsHint: "起動済みのローカル Codex 共有サーバーに接続します。そのサーバーを使用するセッションのみが対象です。")
        case .ko: return .init(
            sessionSetupHint: "위에서 선택한 지원 에이전트의 데스크톱 앱을 연결하고 터미널 연동을 설치합니다.",
            selectSupportedAgent: "세션을 모니터링하려면 에이전트에서 Claude 또는 Codex를 켜세요.",
            completeSetup: "설정 완료", manageIntegration: "연동 설정",
            terminalAutomationTitle: "터미널로 돌아가기",
            terminalAutomationHint: "macOS에서 자동화 권한을 요청하면 Vorssaint가 터미널 또는 iTerm2를 제어하도록 허용하세요. 세션의 탭이나 패널로 돌아갈 수 있습니다.",
            desktopHint: "Claude Desktop에 표시된 대화를 모니터링하려면 손쉬운 사용 접근을 허용하세요. Claude 창이 완전히 가려져 있으면 알림이 늦게 도착할 수 있습니다.",
            codexDesktopHint: "Codex Desktop의 로컬 세션이 자동으로 표시됩니다.",
            reinstall: "다시 설치",
            codexSupport: "설치 후 Codex에서 /hooks를 열고 이 연동을 신뢰하도록 설정하세요.",
            sharedCodexSessions: "Codex 공유 서버의 세션 모니터링",
            sharedCodexSessionsHint: "이미 실행 중인 로컬 Codex 공유 서버에 연결합니다. 해당 서버를 사용하는 세션만 포함됩니다.")
        case .zhHans: return .init(
            sessionSetupHint: "为上方所选且受支持的智能体连接桌面应用，并安装终端集成。",
            selectSupportedAgent: "要监控会话，请在“智能体”中启用 Claude 或 Codex。",
            completeSetup: "完成设置", manageIntegration: "集成设置",
            terminalAutomationTitle: "返回终端",
            terminalAutomationHint: "当 macOS 请求“自动化”权限时，请允许 Vorssaint 控制“终端”或 iTerm2，以便返回会话所在的标签页或窗格。",
            desktopHint: "允许使用辅助功能以跟踪 Claude Desktop 中显示的对话。Claude 窗口完全隐藏时，提醒可能会延迟。",
            codexDesktopHint: "自动显示 Codex Desktop 的本地会话。",
            reinstall: "重新安装",
            codexSupport: "安装后，在 Codex 中打开 /hooks 并信任此集成。",
            sharedCodexSessions: "监控 Codex 共享服务器上的会话",
            sharedCodexSessionsHint: "连接已运行的本地 Codex 共享服务器。仅包含使用该服务器的会话。")
        case .tr: return .init(
            sessionSetupHint: "Yukarıda seçilen ve desteklenen her ajan için masaüstü uygulamasını bağlar ve terminal entegrasyonunu kurar.",
            selectSupportedAgent: "Oturumları izlemek için Ajanlar bölümünde Claude veya Codex’i açın.",
            completeSetup: "Kurulumu tamamla", manageIntegration: "Entegrasyon ayarları",
            terminalAutomationTitle: "Terminale dön",
            terminalAutomationHint: "macOS Otomasyon izni istediğinde Vorssaint’in Terminal’i veya iTerm2’yi denetlemesine izin verin. Böylece oturumun sekmesine ya da bölmesine dönebilirsiniz.",
            desktopHint: "Claude Desktop’ta görüntülenen konuşmaları izlemek için Erişilebilirlik erişimine izin verin. Claude penceresi tamamen gizlendiğinde uyarılar gecikebilir.",
            codexDesktopHint: "Yerel Codex Desktop oturumları otomatik olarak görünür.",
            reinstall: "Yeniden kur",
            codexSupport: "Kurulumdan sonra Codex’te /hooks’u açın ve bu entegrasyona güvenin.",
            sharedCodexSessions: "Paylaşılan Codex sunucusundaki oturumları izleyin",
            sharedCodexSessionsHint: "Çalışmakta olan yerel bir Codex paylaşılan sunucusuna bağlanır. Yalnızca o sunucuyu kullanan oturumlar dahil edilir.")
        case .ru: return .init(
            sessionSetupHint: "Для каждого выбранного выше поддерживаемого агента подключает настольное приложение и устанавливает интеграцию с терминалом.",
            selectSupportedAgent: "Чтобы отслеживать сеансы, включите Claude или Codex в разделе «Агенты».",
            completeSetup: "Завершить настройку", manageIntegration: "Настройки интеграции",
            terminalAutomationTitle: "Вернуться в терминал",
            terminalAutomationHint: "В разделе «Автоматизация» разрешите Vorssaint управлять Терминалом или iTerm2, чтобы открывать вкладку или панель сеанса.",
            desktopHint: "Разрешите доступ к функциям универсального доступа, чтобы отслеживать открытые в Claude Desktop беседы. Если окно Claude полностью скрыто, уведомления могут приходить с задержкой.",
            codexDesktopHint: "Локальные сеансы Codex Desktop отображаются автоматически.",
            reinstall: "Переустановить",
            codexSupport: "После установки откройте /hooks в Codex и отметьте интеграцию как доверенную.",
            sharedCodexSessions: "Отслеживать сеансы на общем сервере Codex",
            sharedCodexSessionsHint: "Подключается к уже работающему локальному общему серверу Codex. Включает только сеансы, использующие этот сервер.")
        case .uk: return .init(
            sessionSetupHint: "Для кожного вибраного вище підтримуваного агента підключає настільну програму й установлює інтеграцію з терміналом.",
            selectSupportedAgent: "Щоб відстежувати сеанси, увімкніть Claude або Codex у розділі «Агенти».",
            completeSetup: "Завершити налаштування", manageIntegration: "Параметри інтеграції",
            terminalAutomationTitle: "Повернутися до термінала",
            terminalAutomationHint: "У розділі «Автоматизація» дозвольте Vorssaint керувати Терміналом або iTerm2, щоб відкривати вкладку чи панель сеансу.",
            desktopHint: "Дозвольте доступ до функцій доступності, щоб відстежувати розмови, відкриті в Claude Desktop. Якщо вікно Claude повністю приховано, сповіщення можуть надходити із затримкою.",
            codexDesktopHint: "Локальні сеанси Codex Desktop з’являються автоматично.",
            reinstall: "Перевстановити",
            codexSupport: "Після встановлення відкрийте /hooks у Codex і позначте інтеграцію як довірену.",
            sharedCodexSessions: "Відстежувати сеанси на спільному сервері Codex",
            sharedCodexSessionsHint: "Підключається до вже запущеного локального спільного сервера Codex. Включає лише сеанси, що використовують цей сервер.")
        case .zhTW: return .init(
            sessionSetupHint: "為上方所選且支援的代理程式連接桌面 App，並安裝終端機整合。",
            selectSupportedAgent: "若要監看工作階段，請在「代理」中啟用 Claude 或 Codex。",
            completeSetup: "完成設定", manageIntegration: "整合設定",
            terminalAutomationTitle: "返回終端機",
            terminalAutomationHint: "當 macOS 要求「自動化」權限時，請允許 Vorssaint 控制「終端機」或 iTerm2，以便返回工作階段所在的標籤頁或窗格。",
            desktopHint: "允許使用輔助使用功能，以追蹤 Claude Desktop 中顯示的對話。Claude 視窗完全隱藏時，提醒可能會延遲。",
            codexDesktopHint: "自動顯示 Codex Desktop 的本機工作階段。",
            reinstall: "重新安裝",
            codexSupport: "安裝後，請在 Codex 中開啟 /hooks 並信任此整合。",
            sharedCodexSessions: "監看 Codex 共用伺服器上的工作階段",
            sharedCodexSessionsHint: "連線至已啟動的本機 Codex 共用伺服器。僅包含使用該伺服器的工作階段。")
        case .zhHK: return .init(
            sessionSetupHint: "為上方所選且支援的代理程式連接桌面 App，並安裝終端機整合。",
            selectSupportedAgent: "如要監察工作階段，請在「代理」中啟用 Claude 或 Codex。",
            completeSetup: "完成設定", manageIntegration: "整合設定",
            terminalAutomationTitle: "返回終端機",
            terminalAutomationHint: "當 macOS 要求「自動化」權限時，請允許 Vorssaint 控制「終端機」或 iTerm2，以便返回工作階段所在的分頁或窗格。",
            desktopHint: "允許使用輔助使用功能，以追蹤 Claude Desktop 中顯示的對話。Claude 視窗完全隱藏時，提示可能會延遲。",
            codexDesktopHint: "自動顯示 Codex Desktop 的本機工作階段。",
            reinstall: "重新安裝",
            codexSupport: "安裝後，請在 Codex 中開啟 /hooks 並信任此整合。",
            sharedCodexSessions: "監察 Codex 共用伺服器上的工作階段",
            sharedCodexSessionsHint: "連線至已啟動的本機 Codex 共用伺服器。只包含使用該伺服器的工作階段。")
        }
    }
}
