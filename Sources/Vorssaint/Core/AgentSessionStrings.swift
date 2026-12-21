// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentSessionStrings {
    let sessions: String
    let usage: String
    let hideFinishedAfter: String
    let never: String
    let working: String
    let waiting: String
    let idle: String
    let completed: String
    let needsAttention: String
    let unknown: String
    let empty: String
    let setupHint: String
    let open: String
    let automationDenied: String
    let unavailable: String

    func status(_ status: AgentSessionStatus) -> String {
        switch status {
        case .working: return working
        case .waiting: return waiting
        case .idle: return idle
        case .completed: return completed
        case .unknown: return unknown
        }
    }
}

extension FeatureStrings {
    static func agentSessions(_ language: AppLanguage) -> AgentSessionStrings {
        switch language {
        case .enUS: return .init(
            sessions: "Sessions",
            usage: "Usage",
            hideFinishedAfter: "Hide finished tasks after",
            never: "Never",
            working: "Working",
            waiting: "Needs input",
            idle: "Idle",
            completed: "Turn completed",
            needsAttention: "Needs attention",
            unknown: "Status unverified",
            empty: "No sessions observed",
            setupHint: "Install integrations in AI Agents settings, then restart your agents.",
            open: "Open session",
            automationDenied: "Allow Vorssaint to control %@ in Automation settings to open this session.",
            unavailable: "Vorssaint couldn’t confirm that this session opened.")
        case .nl: return .init(
            sessions: "Sessies",
            usage: "Gebruik",
            hideFinishedAfter: "Voltooide taken verbergen na",
            never: "Nooit",
            working: "Bezig",
            waiting: "Invoer nodig",
            idle: "Inactief",
            completed: "Taak voltooid",
            needsAttention: "Vraagt aandacht",
            unknown: "Status niet geverifieerd",
            empty: "Geen sessies gevonden",
            setupHint: "Installeer de integraties in de instellingen voor AI-agenten en herstart je agenten.",
            open: "Open sessie",
            automationDenied: "Geef Vorssaint bij Automatisering toestemming om %@ te bedienen om deze sessie te openen.",
            unavailable: "Vorssaint kon niet bevestigen dat de sessie is geopend.")
        case .cs: return .init(
            sessions: "Relace",
            usage: "Využití",
            hideFinishedAfter: "Skrýt dokončené úlohy po",
            never: "Nikdy",
            working: "Probíhá",
            waiting: "Čeká na vstup",
            idle: "Nečinná",
            completed: "Úloha dokončena",
            needsAttention: "Vyžaduje pozornost",
            unknown: "Stav neověřen",
            empty: "Nebyly nalezeny žádné relace",
            setupHint: "Nainstalujte integrace v nastavení AI agentů a poté agenty restartujte.",
            open: "Otevřít relaci",
            automationDenied: "Chcete-li otevřít tuto relaci, povolte v nastavení Automatizace aplikaci Vorssaint ovládat %@.",
            unavailable: "Vorssaint nemohl ověřit, že se relace otevřela.")
        case .ca: return .init(
            sessions: "Sessions",
            usage: "Ús",
            hideFinishedAfter: "Amaga les tasques completades després de",
            never: "Mai",
            working: "En curs",
            waiting: "Espera una resposta",
            idle: "Inactiva",
            completed: "Tasca completada",
            needsAttention: "Requereix atenció",
            unknown: "Estat sense verificar",
            empty: "No s’ha detectat cap sessió",
            setupHint: "Instal·la les integracions als ajustos dels agents d’IA i reinicia els agents.",
            open: "Obre la sessió",
            automationDenied: "Per obrir aquesta sessió, permet que el Vorssaint controli %@ als ajustos d’automatització.",
            unavailable: "El Vorssaint no ha pogut confirmar que s’hagi obert la sessió.")
        case .fr: return .init(
            sessions: "Sessions",
            usage: "Utilisation",
            hideFinishedAfter: "Masquer les tâches terminées après",
            never: "Jamais",
            working: "En cours",
            waiting: "Réponse attendue",
            idle: "Inactive",
            completed: "Tâche terminée",
            needsAttention: "À consulter",
            unknown: "État non vérifié",
            empty: "Aucune session détectée",
            setupHint: "Installez les intégrations dans les réglages Agents IA, puis redémarrez vos agents.",
            open: "Ouvrir la session",
            automationDenied: "Pour ouvrir cette session, autorisez Vorssaint à contrôler %@ dans les réglages Automatisation.",
            unavailable: "Vorssaint n’a pas pu confirmer l’ouverture de cette session.")
        case .ptBR: return .init(
            sessions: "Sessões",
            usage: "Uso",
            hideFinishedAfter: "Ocultar tarefas concluídas após",
            never: "Nunca",
            working: "Em andamento",
            waiting: "Aguardando resposta",
            idle: "Inativa",
            completed: "Turno concluído",
            needsAttention: "Precisa de atenção",
            unknown: "Estado não verificado",
            empty: "Nenhuma sessão detectada",
            setupHint: "Instale as integrações nos ajustes de agentes de IA e reinicie os agentes.",
            open: "Abrir sessão",
            automationDenied: "Para abrir esta sessão, permita que o Vorssaint controle %@ nos ajustes de Automação.",
            unavailable: "O Vorssaint não conseguiu confirmar a abertura desta sessão.")
        case .es: return .init(
            sessions: "Sesiones",
            usage: "Uso",
            hideFinishedAfter: "Ocultar tareas terminadas después de",
            never: "Nunca",
            working: "En curso",
            waiting: "Espera respuesta",
            idle: "Inactiva",
            completed: "Turno completado",
            needsAttention: "Requiere atención",
            unknown: "Estado sin verificar",
            empty: "No se detectaron sesiones",
            setupHint: "Instala las integraciones en los ajustes de agentes de IA y reinicia los agentes.",
            open: "Abrir sesión",
            automationDenied: "Para abrir esta sesión, permite que Vorssaint controle %@ en los ajustes de Automatización.",
            unavailable: "Vorssaint no pudo confirmar que se abriera esta sesión.")
        case .de: return .init(
            sessions: "Sitzungen",
            usage: "Nutzung",
            hideFinishedAfter: "Abgeschlossene Aufgaben ausblenden nach",
            never: "Nie",
            working: "In Arbeit",
            waiting: "Eingabe erforderlich",
            idle: "Inaktiv",
            completed: "Durchgang abgeschlossen",
            needsAttention: "Benötigt Aufmerksamkeit",
            unknown: "Status ungeprüft",
            empty: "Keine Sitzungen erkannt",
            setupHint: "Installiere die Integrationen in den KI-Agenten-Einstellungen und starte die Agenten neu.",
            open: "Sitzung öffnen",
            automationDenied: "Erlaube Vorssaint in den Einstellungen für Automation, %@ zu steuern, um diese Sitzung zu öffnen.",
            unavailable: "Vorssaint konnte das Öffnen dieser Sitzung nicht bestätigen.")
        case .it: return .init(
            sessions: "Sessioni",
            usage: "Utilizzo",
            hideFinishedAfter: "Nascondi le attività completate dopo",
            never: "Mai",
            working: "In corso",
            waiting: "Risposta richiesta",
            idle: "Inattiva",
            completed: "Turno completato",
            needsAttention: "Richiede attenzione",
            unknown: "Stato non verificato",
            empty: "Nessuna sessione rilevata",
            setupHint: "Installa le integrazioni nelle impostazioni degli agenti IA e riavvia gli agenti.",
            open: "Apri sessione",
            automationDenied: "Per aprire questa sessione, consenti a Vorssaint di controllare %@ nelle impostazioni di Automazione.",
            unavailable: "Vorssaint non ha potuto confermare l’apertura della sessione.")
        case .ja: return .init(
            sessions: "セッション",
            usage: "使用状況",
            hideFinishedAfter: "完了したタスクを非表示にするまで",
            never: "非表示にしない",
            working: "実行中",
            waiting: "入力待ち",
            idle: "待機中",
            completed: "ターン完了",
            needsAttention: "要確認",
            unknown: "状態未確認",
            empty: "セッションが見つかりません",
            setupHint: "AI エージェント設定で連携をインストールし、エージェントを再起動してください。",
            open: "セッションを開く",
            automationDenied: "このセッションを開くには、「オートメーション」設定で Vorssaint に %@ の制御を許可してください。",
            unavailable: "このセッションが開いたことを確認できませんでした。")
        case .ko: return .init(
            sessions: "세션",
            usage: "사용량",
            hideFinishedAfter: "완료된 작업 숨김 시간",
            never: "숨기지 않음",
            working: "진행 중",
            waiting: "응답 대기",
            idle: "대기 중",
            completed: "턴 완료",
            needsAttention: "확인 필요",
            unknown: "상태 미확인",
            empty: "감지된 세션 없음",
            setupHint: "AI 에이전트 설정에서 연동을 설치한 후 에이전트를 다시 시작하세요.",
            open: "세션 열기",
            automationDenied: "이 세션을 열려면 자동화 설정에서 Vorssaint가 %@ 앱을 제어하도록 허용하세요.",
            unavailable: "세션이 열렸는지 확인할 수 없습니다.")
        case .zhHans: return .init(
            sessions: "会话",
            usage: "用量",
            hideFinishedAfter: "已完成任务保留时间",
            never: "永不",
            working: "运行中",
            waiting: "等待输入",
            idle: "空闲",
            completed: "本轮已完成",
            needsAttention: "需要关注",
            unknown: "状态未验证",
            empty: "未检测到会话",
            setupHint: "在 AI 代理设置中安装集成，然后重启代理。",
            open: "打开会话",
            automationDenied: "要打开此会话，请在“自动化”设置中允许 Vorssaint 控制 %@。",
            unavailable: "无法确认此会话是否已打开。")
        case .zhTW: return .init(
            sessions: "工作階段",
            usage: "用量",
            hideFinishedAfter: "已完成任務保留時間",
            never: "永不",
            working: "執行中",
            waiting: "等待輸入",
            idle: "閒置",
            completed: "本輪已完成",
            needsAttention: "需要留意",
            unknown: "狀態未驗證",
            empty: "未偵測到工作階段",
            setupHint: "在 AI 代理程式設定中安裝整合，然後重新啟動代理程式。",
            open: "開啟工作階段",
            automationDenied: "若要開啟此工作階段，請在「自動化」設定中允許 Vorssaint 控制 %@。",
            unavailable: "無法確認此工作階段是否已開啟。")
        case .zhHK: return .init(
            sessions: "工作階段",
            usage: "用量",
            hideFinishedAfter: "已完成工作保留時間",
            never: "永不",
            working: "運行中",
            waiting: "等待輸入",
            idle: "閒置",
            completed: "本輪已完成",
            needsAttention: "需要留意",
            unknown: "狀態未驗證",
            empty: "未偵測到工作階段",
            setupHint: "在 AI 代理設定中安裝整合，然後重新啟動代理。",
            open: "開啟工作階段",
            automationDenied: "如要開啟此工作階段，請在「自動化」設定中允許 Vorssaint 控制 %@。",
            unavailable: "無法確認此工作階段是否已開啟。")
        case .tr: return .init(
            sessions: "Oturumlar",
            usage: "Kullanım",
            hideFinishedAfter: "Tamamlanan görevleri gizleme süresi",
            never: "Asla",
            working: "Çalışıyor",
            waiting: "Yanıt bekliyor",
            idle: "Boşta",
            completed: "Tur tamamlandı",
            needsAttention: "İlgi gerekiyor",
            unknown: "Durum doğrulanmadı",
            empty: "Oturum algılanmadı",
            setupHint: "Yapay zekâ aracı ayarlarında entegrasyonları kurun, ardından araçları yeniden başlatın.",
            open: "Oturumu aç",
            automationDenied: "Bu oturumu açmak için Otomasyon ayarlarında Vorssaint uygulamasının %@ uygulamasını denetlemesine izin verin.",
            unavailable: "Oturumun açıldığı doğrulanamadı.")
        case .ru: return .init(
            sessions: "Сеансы",
            usage: "Использование",
            hideFinishedAfter: "Скрывать завершённые задачи через",
            never: "Никогда",
            working: "В работе",
            waiting: "Ожидает ответа",
            idle: "Бездействует",
            completed: "Ход завершён",
            needsAttention: "Требует внимания",
            unknown: "Статус не проверен",
            empty: "Сеансы не обнаружены",
            setupHint: "Установите интеграции в настройках ИИ-агентов и перезапустите агентов.",
            open: "Открыть сеанс",
            automationDenied: "Чтобы открыть этот сеанс, разрешите Vorssaint управлять %@ в настройках автоматизации.",
            unavailable: "Не удалось подтвердить, что сеанс открыт.")
        case .uk: return .init(
            sessions: "Сеанси",
            usage: "Використання",
            hideFinishedAfter: "Приховувати завершені завдання через",
            never: "Ніколи",
            working: "У роботі",
            waiting: "Очікує відповіді",
            idle: "Неактивний",
            completed: "Хід завершено",
            needsAttention: "Потребує уваги",
            unknown: "Стан не перевірено",
            empty: "Сеансів не виявлено",
            setupHint: "Встановіть інтеграції в налаштуваннях ШІ-агентів і перезапустіть агентів.",
            open: "Відкрити сеанс",
            automationDenied: "Щоб відкрити цей сеанс, дозвольте Vorssaint керувати %@ в параметрах автоматизації.",
            unavailable: "Не вдалося підтвердити відкриття сеансу.")
        case .sk: return .init(
            sessions: "Relácie",
            usage: "Využitie",
            hideFinishedAfter: "Skryť dokončené úlohy po",
            never: "Nikdy",
            working: "Pracuje",
            waiting: "Čaká na odpoveď",
            idle: "Nečinná",
            completed: "Ťah dokončený",
            needsAttention: "Vyžaduje pozornosť",
            unknown: "Stav neoverený",
            empty: "Nenašli sa žiadne relácie",
            setupHint: "Nainštalujte integrácie v nastaveniach AI agentov a potom agentov reštartujte.",
            open: "Otvoriť reláciu",
            automationDenied: "Ak chcete otvoriť túto reláciu, v nastaveniach automatizácie povoľte aplikácii Vorssaint ovládať %@.",
            unavailable: "Otvorenie relácie sa nepodarilo potvrdiť.")
        }
    }
}
