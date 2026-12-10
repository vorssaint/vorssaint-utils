// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentInteractionProviderStrings {
    let hookPermissionsHint: String
    let terminalAutomationTitle: String
    let terminalAutomationHint: String
    let desktopHint: String
    let reinstall: String
    let codexSupport: String
    let sharedCodexSessions: String
    let sharedCodexSessionsHint: String
    let openCodeSupport: String
    let copilotSupport: String

    func installationHint(for provider: AgentProvider) -> String? {
        switch provider {
        case .claude, .cursor: return nil
        case .codex: return codexSupport
        case .opencode: return openCodeSupport
        case .copilot: return copilotSupport
        }
    }
}

extension FeatureStrings {
    static func agentInteractionProviders(_ language: AppLanguage) -> AgentInteractionProviderStrings {
        switch language {
        case .enUS: return .init(
            hookPermissionsHint: "Installed hooks report session activity without Accessibility or Automation permission.",
            terminalAutomationTitle: "Automation",
            terminalAutomationHint: "To return to a tab in Terminal or a pane in iTerm2, click its session card. When macOS asks, allow Vorssaint to control that app. You can change this under Vorssaint in Automation.",
            desktopHint: "Allow Accessibility to follow conversations displayed in Claude Desktop.",
            reinstall: "Reinstall",
            codexSupport: "Open /hooks in Codex and trust this integration after installation.",
            sharedCodexSessions: "Monitor sessions on the shared Codex server",
            sharedCodexSessionsHint: "Connect to an already-running local Codex shared server. Only sessions using that server are included.",
            openCodeSupport: "Requires an OpenCode version with compatible plugin support.",
            copilotSupport: "Requires compatible Copilot CLI extensions, which are experimental.")
        case .ptBR: return .init(
            hookPermissionsHint: "Os hooks instalados informam a atividade das sessões sem precisar de acesso à Acessibilidade ou à Automação.",
            terminalAutomationTitle: "Automação",
            terminalAutomationHint: "Para voltar a uma aba do Terminal ou a um painel do iTerm2, clique no cartão da sessão. Quando o macOS solicitar, permita que o Vorssaint controle esse app. Em Automação, você pode alterar essa permissão na entrada do Vorssaint.",
            desktopHint: "Permita o acesso à Acessibilidade para acompanhar as conversas exibidas no Claude Desktop.",
            reinstall: "Reinstalar",
            codexSupport: "Abra /hooks no Codex e confie nesta integração após a instalação.",
            sharedCodexSessions: "Monitorar sessões no servidor compartilhado do Codex",
            sharedCodexSessionsHint: "Conecta a um servidor local compartilhado do Codex já em execução. Inclui apenas as sessões que usam esse servidor.",
            openCodeSupport: "Requer uma versão do OpenCode com suporte a plugins compatíveis.",
            copilotSupport: "Requer extensões compatíveis do Copilot CLI, que são experimentais.")
        case .es: return .init(
            hookPermissionsHint: "Los hooks instalados informan de la actividad de las sesiones sin necesitar permisos de Accesibilidad ni de Automatización.",
            terminalAutomationTitle: "Automatización",
            terminalAutomationHint: "Para volver a una pestaña de Terminal o a un panel de iTerm2, haz clic en la tarjeta de la sesión. Cuando macOS te lo pida, permite que Vorssaint controle esa app. Puedes cambiar este permiso en Automatización, dentro de Vorssaint.",
            desktopHint: "Concede acceso a Accesibilidad para seguir las conversaciones que se muestran en Claude Desktop.",
            reinstall: "Reinstalar",
            codexSupport: "Abre /hooks en Codex y confía en esta integración tras instalarla.",
            sharedCodexSessions: "Seguir sesiones del servidor compartido de Codex",
            sharedCodexSessionsHint: "Conecta con un servidor local compartido de Codex que ya esté en ejecución. Solo incluye las sesiones que usan ese servidor.",
            openCodeSupport: "Requiere una versión de OpenCode con soporte para plugins compatibles.",
            copilotSupport: "Requiere extensiones compatibles de Copilot CLI, que son experimentales.")
        case .sk: return .init(
            hookPermissionsHint: "Nainštalované hooky hlásia aktivitu relácií aj bez povolení Prístupnosť a Automatizácia.",
            terminalAutomationTitle: "Automatizácia",
            terminalAutomationHint: "Ak sa chcete vrátiť na tab v Termináli alebo na panel v iTerm2, kliknite na kartu relácie. Keď vás o to macOS požiada, povoľte aplikácii Vorssaint ovládať danú aplikáciu. Povolenie môžete zmeniť v nastaveniach Automatizácia pod položkou Vorssaint.",
            desktopHint: "Povoľte prístup k funkciám prístupnosti na sledovanie konverzácií zobrazených v Claude Desktop.",
            reinstall: "Preinštalovať",
            codexSupport: "Po inštalácii otvorte /hooks v Codexe a označte integráciu ako dôveryhodnú.",
            sharedCodexSessions: "Sledovať relácie na zdieľanom serveri Codex",
            sharedCodexSessionsHint: "Pripojí sa k už spustenému lokálnemu zdieľanému serveru Codex. Zahŕňa len relácie používajúce tento server.",
            openCodeSupport: "Vyžaduje verziu OpenCode s podporou kompatibilných doplnkov.",
            copilotSupport: "Vyžaduje kompatibilné rozšírenia Copilot CLI, ktoré sú experimentálne.")
        case .de: return .init(
            hookPermissionsHint: "Installierte Hooks melden Sitzungsaktivitäten auch ohne Zugriff auf Bedienungshilfen oder Automation.",
            terminalAutomationTitle: "Automation",
            terminalAutomationHint: "Klicke auf die Sitzungskarte, um zum Tab in Terminal oder zum Bereich in iTerm2 zurückzukehren. Erlaube Vorssaint auf Nachfrage von macOS, die jeweilige App zu steuern. Unter „Automation“ kannst du die Erlaubnis im Eintrag für Vorssaint ändern.",
            desktopHint: "Erlaube den Zugriff auf die Bedienungshilfen, um die in Claude Desktop angezeigten Unterhaltungen zu verfolgen.",
            reinstall: "Neu installieren",
            codexSupport: "Öffne nach der Installation /hooks in Codex und vertraue dieser Integration.",
            sharedCodexSessions: "Sitzungen auf dem gemeinsamen Codex-Server verfolgen",
            sharedCodexSessionsHint: "Verbindet sich mit einem bereits laufenden lokalen gemeinsamen Codex-Server. Nur Sitzungen auf diesem Server werden einbezogen.",
            openCodeSupport: "Erfordert eine OpenCode-Version mit Unterstützung für kompatible Plugins.",
            copilotSupport: "Erfordert kompatible Copilot-CLI-Erweiterungen, die experimentell sind.")
        case .fr: return .init(
            hookPermissionsHint: "Les hooks installés signalent l’activité des sessions sans autorisation d’accessibilité ni d’automatisation.",
            terminalAutomationTitle: "Automatisation",
            terminalAutomationHint: "Pour revenir à un onglet de Terminal ou à un volet d’iTerm2, cliquez sur la carte de la session. Lorsque macOS le demande, autorisez Vorssaint à contrôler cette app. Vous pouvez modifier cet accès dans Automatisation, sous Vorssaint.",
            desktopHint: "Autorisez l’accès aux fonctions d’accessibilité pour suivre les conversations affichées dans Claude Desktop.",
            reinstall: "Réinstaller",
            codexSupport: "Après l’installation, ouvrez /hooks dans Codex et autorisez cette intégration.",
            sharedCodexSessions: "Suivre les sessions du serveur partagé Codex",
            sharedCodexSessionsHint: "Se connecte à un serveur partagé Codex local déjà démarré. Seules les sessions utilisant ce serveur sont incluses.",
            openCodeSupport: "Nécessite une version d’OpenCode prenant en charge les plugins compatibles.",
            copilotSupport: "Nécessite les extensions compatibles de Copilot CLI, qui sont expérimentales.")
        case .it: return .init(
            hookPermissionsHint: "Gli hook installati segnalano l’attività delle sessioni senza richiedere i permessi di Accessibilità o Automazione.",
            terminalAutomationTitle: "Automazione",
            terminalAutomationHint: "Per tornare a un pannello di Terminale o a un riquadro di iTerm2, fai clic sulla scheda della sessione. Quando macOS lo chiede, consenti a Vorssaint di controllare l’app. Puoi cambiare il permesso in Automazione, sotto Vorssaint.",
            desktopHint: "Consenti l’accesso ad Accessibilità per seguire le conversazioni visualizzate in Claude Desktop.",
            reinstall: "Reinstalla",
            codexSupport: "Dopo l’installazione, apri /hooks in Codex e autorizza questa integrazione.",
            sharedCodexSessions: "Monitora le sessioni sul server condiviso di Codex",
            sharedCodexSessionsHint: "Si connette a un server condiviso Codex locale già in esecuzione. Include solo le sessioni che usano quel server.",
            openCodeSupport: "Richiede una versione di OpenCode con supporto per plugin compatibili.",
            copilotSupport: "Richiede estensioni compatibili di Copilot CLI, che sono sperimentali.")
        case .ja: return .init(
            hookPermissionsHint: "インストール済みのフックは、アクセシビリティやオートメーションの許可がなくてもセッションのアクティビティを通知します。",
            terminalAutomationTitle: "オートメーション",
            terminalAutomationHint: "セッションカードをクリックすると、ターミナルのタブや iTerm2 のペインに戻れます。macOS に確認を求められたら、Vorssaint がそのアプリを制御することを許可してください。「オートメーション」の Vorssaint の項目で後から変更できます。",
            desktopHint: "Claude Desktopに表示されている会話を追跡するには、アクセシビリティへのアクセスを許可してください。",
            reinstall: "再インストール",
            codexSupport: "インストール後、Codex で /hooks を開き、この連携を信頼してください。",
            sharedCodexSessions: "Codex共有サーバーのセッションを監視",
            sharedCodexSessionsHint: "起動済みのローカル Codex 共有サーバーに接続します。そのサーバーを使用するセッションのみが対象です。",
            openCodeSupport: "互換プラグインに対応した OpenCode のバージョンが必要です。",
            copilotSupport: "互換性のある Copilot CLI 拡張機能が必要です。拡張機能は実験段階です。")
        case .ko: return .init(
            hookPermissionsHint: "설치된 훅은 손쉬운 사용 또는 자동화 권한 없이도 세션 활동을 보고합니다.",
            terminalAutomationTitle: "자동화",
            terminalAutomationHint: "터미널의 탭이나 iTerm2의 패널로 돌아가려면 세션 카드를 클릭하세요. macOS에서 권한을 요청하면 Vorssaint가 해당 앱을 제어하도록 허용하세요. 자동화 설정의 Vorssaint 항목에서 이 권한을 변경할 수 있습니다.",
            desktopHint: "Claude Desktop에 표시된 대화를 모니터링하려면 손쉬운 사용 접근을 허용하세요.",
            reinstall: "다시 설치",
            codexSupport: "설치 후 Codex에서 /hooks를 열고 이 연동을 신뢰하도록 설정하세요.",
            sharedCodexSessions: "Codex 공유 서버의 세션 모니터링",
            sharedCodexSessionsHint: "이미 실행 중인 로컬 Codex 공유 서버에 연결합니다. 해당 서버를 사용하는 세션만 포함됩니다.",
            openCodeSupport: "호환 플러그인을 지원하는 OpenCode 버전이 필요합니다.",
            copilotSupport: "호환되는 Copilot CLI 확장이 필요하며, 확장은 실험적 기능입니다.")
        case .zhHans: return .init(
            hookPermissionsHint: "已安装的钩子无需辅助功能或自动化权限即可报告会话活动。",
            terminalAutomationTitle: "自动化",
            terminalAutomationHint: "点按会话卡片可返回“终端”的标签页或 iTerm2 的窗格。macOS 提示时，请允许 Vorssaint 控制相应的 App。你可以在“自动化”的 Vorssaint 条目下更改此权限。",
            desktopHint: "允许使用辅助功能以跟踪 Claude Desktop 中显示的对话。",
            reinstall: "重新安装",
            codexSupport: "安装后，在 Codex 中打开 /hooks 并信任此集成。",
            sharedCodexSessions: "监控 Codex 共享服务器上的会话",
            sharedCodexSessionsHint: "连接已运行的本地 Codex 共享服务器。仅包含使用该服务器的会话。",
            openCodeSupport: "需要支持兼容插件的 OpenCode 版本。",
            copilotSupport: "需要兼容的 Copilot CLI 扩展，扩展目前为实验性功能。")
        case .tr: return .init(
            hookPermissionsHint: "Kurulu kancalar, Erişilebilirlik veya Otomasyon izni gerekmeden oturum etkinliğini bildirir.",
            terminalAutomationTitle: "Otomasyon",
            terminalAutomationHint: "Terminal’deki sekmeye veya iTerm2’deki bölmeye dönmek için oturum kartına tıklayın. macOS izin istediğinde Vorssaint’in ilgili uygulamayı denetlemesine izin verin. Bu izni Otomasyon ayarlarında Vorssaint’in altında değiştirebilirsiniz.",
            desktopHint: "Claude Desktop’ta görüntülenen konuşmaları izlemek için Erişilebilirlik erişimine izin verin.",
            reinstall: "Yeniden kur",
            codexSupport: "Kurulumdan sonra Codex’te /hooks’u açın ve bu entegrasyona güvenin.",
            sharedCodexSessions: "Paylaşılan Codex sunucusundaki oturumları izleyin",
            sharedCodexSessionsHint: "Çalışmakta olan yerel bir Codex paylaşılan sunucusuna bağlanır. Yalnızca o sunucuyu kullanan oturumlar dahil edilir.",
            openCodeSupport: "Uyumlu eklentileri destekleyen bir OpenCode sürümü gerektirir.",
            copilotSupport: "Deneysel olan uyumlu Copilot CLI uzantılarını gerektirir.")
        case .ru: return .init(
            hookPermissionsHint: "Установленные хуки сообщают об активности сеансов без разрешений на универсальный доступ и автоматизацию.",
            terminalAutomationTitle: "Автоматизация",
            terminalAutomationHint: "Чтобы вернуться на вкладку Терминала или на панель iTerm2, нажмите на карточку сеанса. Когда macOS запросит разрешение, позвольте Vorssaint управлять этим приложением. Разрешение можно изменить в разделе «Автоматизация», в списке Vorssaint.",
            desktopHint: "Разрешите доступ к функциям универсального доступа, чтобы отслеживать открытые в Claude Desktop беседы.",
            reinstall: "Переустановить",
            codexSupport: "После установки откройте /hooks в Codex и отметьте интеграцию как доверенную.",
            sharedCodexSessions: "Отслеживать сеансы на общем сервере Codex",
            sharedCodexSessionsHint: "Подключается к уже работающему локальному общему серверу Codex. Включает только сеансы, использующие этот сервер.",
            openCodeSupport: "Требуется версия OpenCode с поддержкой совместимых плагинов.",
            copilotSupport: "Требуются совместимые расширения Copilot CLI. Это экспериментальная функция.")
        case .uk: return .init(
            hookPermissionsHint: "Установлені хуки повідомляють про активність сеансів без дозволів на доступність чи автоматизацію.",
            terminalAutomationTitle: "Автоматизація",
            terminalAutomationHint: "Щоб повернутися до вкладки Термінала або панелі iTerm2, натисніть картку сеансу. Коли macOS запитає дозволу, дозвольте Vorssaint керувати цією програмою. Дозвіл можна змінити в розділі «Автоматизація» під назвою Vorssaint.",
            desktopHint: "Дозвольте доступ до функцій доступності, щоб відстежувати розмови, відкриті в Claude Desktop.",
            reinstall: "Перевстановити",
            codexSupport: "Після встановлення відкрийте /hooks у Codex і позначте інтеграцію як довірену.",
            sharedCodexSessions: "Відстежувати сеанси на спільному сервері Codex",
            sharedCodexSessionsHint: "Підключається до вже запущеного локального спільного сервера Codex. Включає лише сеанси, що використовують цей сервер.",
            openCodeSupport: "Потрібна версія OpenCode з підтримкою сумісних плагінів.",
            copilotSupport: "Потрібні сумісні розширення Copilot CLI. Це експериментальна функція.")
        case .zhTW: return .init(
            hookPermissionsHint: "已安裝的掛勾無須取得「輔助使用」或「自動化」權限，即可回報工作階段的活動。",
            terminalAutomationTitle: "自動化",
            terminalAutomationHint: "按一下工作階段卡片，即可返回「終端機」的標籤頁或 iTerm2 的窗格。macOS 詢問時，請允許 Vorssaint 控制該 App。你可以在「自動化」的 Vorssaint 項目下更改這項權限。",
            desktopHint: "允許使用輔助使用功能，以追蹤 Claude Desktop 中顯示的對話。",
            reinstall: "重新安裝",
            codexSupport: "安裝後，請在 Codex 中開啟 /hooks 並信任此整合。",
            sharedCodexSessions: "監看 Codex 共用伺服器上的工作階段",
            sharedCodexSessionsHint: "連線至已啟動的本機 Codex 共用伺服器。僅包含使用該伺服器的工作階段。",
            openCodeSupport: "需要支援相容外掛程式的 OpenCode 版本。",
            copilotSupport: "需要相容的 Copilot CLI 擴充功能，目前為實驗性功能。")
        case .zhHK: return .init(
            hookPermissionsHint: "已安裝的掛鈎無須取得「輔助使用」或「自動化」權限，即可回報工作階段的活動。",
            terminalAutomationTitle: "自動化",
            terminalAutomationHint: "按一下工作階段卡片，即可返回「終端機」的分頁或 iTerm2 的窗格。macOS 詢問時，請允許 Vorssaint 控制該 App。你可以在「自動化」的 Vorssaint 項目下更改這項權限。",
            desktopHint: "允許使用輔助使用功能，以追蹤 Claude Desktop 中顯示的對話。",
            reinstall: "重新安裝",
            codexSupport: "安裝後，請在 Codex 中開啟 /hooks 並信任此整合。",
            sharedCodexSessions: "監察 Codex 共用伺服器上的工作階段",
            sharedCodexSessionsHint: "連線至已啟動的本機 Codex 共用伺服器。只包含使用該伺服器的工作階段。",
            openCodeSupport: "需要支援相容外掛程式的 OpenCode 版本。",
            copilotSupport: "需要相容的 Copilot CLI 擴充功能，目前為實驗性功能。")
        }
    }
}
