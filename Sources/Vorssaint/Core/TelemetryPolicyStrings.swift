// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct TelemetryPolicyStrings {
    let refuseButton: String
    let refusedBadge: String
    let onboardingCaption: String
    let onboardingRefusedCaption: String
    let settingsSection: String
    let settingsToggle: String
    let settingsCaption: String
    let blockedNote: String

    static func localized(_ language: AppLanguage) -> TelemetryPolicyStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .es: return .es
        case .sk: return .sk
        case .tr: return .tr
        case .ru: return .ru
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

extension TelemetryPolicyStrings {
    static let enUS = TelemetryPolicyStrings(
        refuseButton: "I refuse all telemetry",
        refusedBadge: "All telemetry refused",
        onboardingCaption: "Pauses automatic update checks, diagnostics, tool analytics and background pricing downloads without changing your independent feature settings or local history.",
        onboardingRefusedCaption: "Telemetry, diagnostics and automatic background checks are paused. Your feature settings and local history stay intact, and you can change this anytime in Settings.",
        settingsSection: "Privacy & telemetry",
        settingsToggle: "Refuse all telemetry",
        settingsCaption: "Pauses diagnostics, tool telemetry, automatic update checks and background pricing downloads while preserving your independent preferences, requested lookups and local history.",
        blockedNote: "Paused while telemetry is refused. Your setting is preserved."
    )

    static let ptBR = TelemetryPolicyStrings(
        refuseButton: "Recuso toda telemetria",
        refusedBadge: "Toda telemetria recusada",
        onboardingCaption: "Pausa verificações automáticas de atualização, diagnósticos, telemetria de ferramentas e downloads de preços em segundo plano sem alterar suas preferências independentes nem o histórico local.",
        onboardingRefusedCaption: "Telemetria, diagnósticos e verificações automáticas estão pausados. Suas preferências e histórico local permanecem intactos, e você pode mudar isso nos Ajustes.",
        settingsSection: "Privacidade e telemetria",
        settingsToggle: "Recusar toda telemetria",
        settingsCaption: "Pausa diagnósticos, telemetria de ferramentas, verificações automáticas de atualização e downloads de preços em segundo plano, preservando preferências independentes, buscas solicitadas e histórico local.",
        blockedNote: "Pausado enquanto a telemetria está recusada. Sua configuração foi preservada."
    )

    static let es = TelemetryPolicyStrings(
        refuseButton: "Rechazo toda la telemetría",
        refusedBadge: "Toda la telemetría rechazada",
        onboardingCaption: "Pausa las comprobaciones automáticas de actualizaciones, los diagnósticos, la telemetría de herramientas y las descargas de precios en segundo plano sin cambiar tus preferencias independientes ni el historial local.",
        onboardingRefusedCaption: "La telemetría, los diagnósticos y las comprobaciones automáticas están pausados. Tus preferencias e historial local siguen intactos y puedes cambiarlo en Ajustes.",
        settingsSection: "Privacidad y telemetría",
        settingsToggle: "Rechazar toda la telemetría",
        settingsCaption: "Pausa diagnósticos, telemetría de herramientas, comprobaciones automáticas de actualizaciones y descargas de precios en segundo plano, preservando tus preferencias independientes, búsquedas solicitadas e historial local.",
        blockedNote: "Pausado mientras la telemetría está rechazada. Tu ajuste se conserva."
    )

    static let sk = TelemetryPolicyStrings(
        refuseButton: "Odmietam všetku telemetriu",
        refusedBadge: "Všetka telemetria odmietnutá",
        onboardingCaption: "Pozastaví automatické kontroly aktualizácií, diagnostiku, telemetriu nástrojov a sťahovanie cenníkov na pozadí bez zmeny nezávislých nastavení alebo lokálnej histórie.",
        onboardingRefusedCaption: "Telemetria, diagnostika a automatické kontroly na pozadí sú pozastavené. Vaše nastavenia a lokálna história zostávajú zachované a môžete to kedykoľvek zmeniť v Nastaveniach.",
        settingsSection: "Súkromie a telemetria",
        settingsToggle: "Odmietnuť všetku telemetriu",
        settingsCaption: "Pozastaví diagnostiku, telemetriu nástrojov, automatické kontroly aktualizácií a sťahovanie cenníkov na pozadí pri zachovaní nezávislých predvolieb, vyžiadaných vyhľadávaní a lokálnej histórie.",
        blockedNote: "Pozastavené, kým je telemetria odmietnutá. Vaše nastavenie zostáva zachované."
    )

    static let tr = TelemetryPolicyStrings(
        refuseButton: "Tüm telemetriyi reddediyorum",
        refusedBadge: "Tüm telemetri reddedildi",
        onboardingCaption: "Bağımsız özellik ayarlarınızı veya yerel geçmişinizi değiştirmeden otomatik güncelleme denetimlerini, tanılamayı, araç telemetrisini ve arka plan fiyat indirmelerini duraklatır.",
        onboardingRefusedCaption: "Telemetri, tanılama ve otomatik arka plan denetimleri duraklatıldı. Özellik ayarlarınız ve yerel geçmişiniz korunur; bunu istediğiniz zaman Ayarlar’dan değiştirebilirsiniz.",
        settingsSection: "Gizlilik ve telemetri",
        settingsToggle: "Tüm telemetriyi reddet",
        settingsCaption: "Bağımsız tercihlerinizi, isteğe bağlı aramaları ve yerel geçmişi koruyarak tanılamayı, araç telemetrisini, otomatik güncelleme denetimlerini ve arka plan fiyat indirmelerini duraklatır.",
        blockedNote: "Telemetri reddedildiği için duraklatıldı. Ayarınız korunur."
    )

    static let ru = TelemetryPolicyStrings(
        refuseButton: "Я отказываюсь от всей телеметрии",
        refusedBadge: "Вся телеметрия отключена",
        onboardingCaption: "Приостанавливает автоматическую проверку обновлений, диагностику, телеметрию инструментов и фоновую загрузку цен, не меняя независимые настройки и локальную историю.",
        onboardingRefusedCaption: "Телеметрия, диагностика и фоновые проверки приостановлены. Ваши настройки и локальная история сохранены, и вы можете изменить это в Настройках.",
        settingsSection: "Конфиденциальность и телеметрия",
        settingsToggle: "Отказаться от всей телеметрии",
        settingsCaption: "Приостанавливает диагностику, телеметрию инструментов, автоматическую проверку обновлений и фоновую загрузку цен, сохраняя независимые настройки, запрошенные поиски и локальную историю.",
        blockedNote: "Приостановлено, пока телеметрия запрещена. Ваша настройка сохранена."
    )

    static let de = TelemetryPolicyStrings(
        refuseButton: "Ich lehne jede Telemetrie ab",
        refusedBadge: "Alle Telemetrie abgelehnt",
        onboardingCaption: "Pausiert automatische Update-Prüfungen, Diagnosedaten, Tool-Telemetrie und Preis-Downloads im Hintergrund, ohne unabhängige Einstellungen oder den lokalen Verlauf zu verändern.",
        onboardingRefusedCaption: "Telemetrie, Diagnosedaten und automatische Hintergrundprüfungen sind pausiert. Deine Einstellungen und dein lokaler Verlauf bleiben erhalten und lassen sich jederzeit in den Einstellungen ändern.",
        settingsSection: "Datenschutz und Telemetrie",
        settingsToggle: "Alle Telemetrie ablehnen",
        settingsCaption: "Pausiert Diagnosedaten, Tool-Telemetrie, automatische Update-Prüfungen und Preis-Downloads im Hintergrund und bewahrt unabhängige Einstellungen, angeforderte Abfragen und den lokalen Verlauf.",
        blockedNote: "Pausiert, solange Telemetrie abgelehnt ist. Deine Einstellung bleibt erhalten."
    )

    static let fr = TelemetryPolicyStrings(
        refuseButton: "Je refuse toute télémétrie",
        refusedBadge: "Toute télémétrie refusée",
        onboardingCaption: "Met en pause les vérifications automatiques de mise à jour, les diagnostics, la télémétrie des outils et les téléchargements de tarifs en arrière-plan sans modifier vos préférences indépendantes ni votre historique local.",
        onboardingRefusedCaption: "La télémétrie, les diagnostics et les vérifications automatiques sont en pause. Vos réglages et votre historique local restent intacts et modifiables à tout moment dans les Réglages.",
        settingsSection: "Confidentialité et télémétrie",
        settingsToggle: "Refuser toute télémétrie",
        settingsCaption: "Met en pause les diagnostics, la télémétrie des outils, les vérifications automatiques de mise à jour et les téléchargements de tarifs tout en conservant vos préférences indépendantes, recherches demandées et historique local.",
        blockedNote: "En pause tant que la télémétrie est refusée. Votre réglage est conservé."
    )

    static let it = TelemetryPolicyStrings(
        refuseButton: "Rifiuto tutta la telemetria",
        refusedBadge: "Tutta la telemetria rifiutata",
        onboardingCaption: "Sospende i controlli automatici degli aggiornamenti, la diagnostica, la telemetria degli strumenti e i download dei prezzi in background senza modificare le preferenze indipendenti o la cronologia locale.",
        onboardingRefusedCaption: "Telemetria, diagnostica e controlli automatici in background sono sospesi. Le tue preferenze e la cronologia locale restano intatte e puoi cambiarlo in qualsiasi momento nelle Impostazioni.",
        settingsSection: "Privacy e telemetria",
        settingsToggle: "Rifiuta tutta la telemetria",
        settingsCaption: "Sospende diagnostica, telemetria degli strumenti, controlli automatici degli aggiornamenti e download dei prezzi preservando preferenze indipendenti, ricerche richieste e cronologia locale.",
        blockedNote: "In pausa mentre la telemetria è rifiutata. La tua impostazione è conservata."
    )

    static let ja = TelemetryPolicyStrings(
        refuseButton: "すべてのテレメトリを拒否する",
        refusedBadge: "すべてのテレメトリを拒否済み",
        onboardingCaption: "独立した機能設定やローカル履歴を変更せずに、自動アップデート確認、診断情報、ツールのテレメトリ、バックグラウンド価格取得を一時停止します。",
        onboardingRefusedCaption: "テレメトリ、診断情報、自動バックグラウンド確認は一時停止されています。設定とローカル履歴は保持され、設定からいつでも変更できます。",
        settingsSection: "プライバシーとテレメトリ",
        settingsToggle: "すべてのテレメトリを拒否する",
        settingsCaption: "独立した設定、明示的なオンライン検索、ローカル履歴を保持したまま、診断情報、ツールのテレメトリ、自動アップデート確認、バックグラウンド価格取得を一時停止します。",
        blockedNote: "テレメトリ拒否中は一時停止されます。設定は保持されます。"
    )

    static let ko = TelemetryPolicyStrings(
        refuseButton: "모든 텔레메트리 거부",
        refusedBadge: "모든 텔레메트리 거부됨",
        onboardingCaption: "독립적인 기능 설정이나 로컬 기록을 변경하지 않고 자동 업데이트 확인, 진단 정보, 도구 텔레메트리 및 백그라운드 가격 다운로드를 일시 중지합니다.",
        onboardingRefusedCaption: "텔레메트리, 진단 정보 및 자동 백그라운드 확인이 일시 중지되었습니다. 설정과 로컬 기록은 그대로 유지되며 설정에서 언제든 변경할 수 있습니다.",
        settingsSection: "개인정보 보호 및 텔레메트리",
        settingsToggle: "모든 텔레메트리 거부",
        settingsCaption: "독립적인 환경설정, 사용자가 요청한 조회 및 로컬 기록을 유지하면서 진단 정보, 도구 텔레메트리, 자동 업데이트 확인 및 백그라운드 가격 다운로드를 일시 중지합니다.",
        blockedNote: "텔레메트리가 거부되어 일시 중지되었습니다. 설정은 유지됩니다."
    )

    static let zhHans = TelemetryPolicyStrings(
        refuseButton: "我拒绝所有遥测",
        refusedBadge: "已拒绝所有遥测",
        onboardingCaption: "暂停自动更新检查、诊断信息、工具遥测和后台价格下载，同时保留你独立的功能设置和本地历史记录。",
        onboardingRefusedCaption: "遥测、诊断信息和自动后台检查已暂停。你的功能设置与本地历史均保持不变，可随时在设置中更改。",
        settingsSection: "隐私与遥测",
        settingsToggle: "拒绝所有遥测",
        settingsCaption: "在保留独立偏好设置、用户主动查询和本地历史记录的前提下，暂停诊断信息、工具遥测、自动更新检查与后台价格下载。",
        blockedNote: "拒绝遥测期间已暂停。你的设置已保留。"
    )

    static let zhTW = TelemetryPolicyStrings(
        refuseButton: "我拒絕所有遙測",
        refusedBadge: "已拒絕所有遙測",
        onboardingCaption: "暫停自動更新檢查、診斷資訊、工具遙測與背景價格下載，同時保留你獨立的功能設定與本機記錄。",
        onboardingRefusedCaption: "遙測、診斷資訊與自動背景檢查已暫停。你的功能設定與本機記錄保持不變，隨時可在設定中變更。",
        settingsSection: "隱私與遙測",
        settingsToggle: "拒絕所有遙測",
        settingsCaption: "在保留獨立偏好設定、使用者主動查詢與本機記錄的前提下，暫停診斷資訊、工具遙測、自動更新檢查與背景價格下載。",
        blockedNote: "拒絕遙測期間已暫停。你的設定已保留。"
    )

    static let zhHK = TelemetryPolicyStrings(
        refuseButton: "我拒絕所有遙測",
        refusedBadge: "已拒絕所有遙測",
        onboardingCaption: "暫停自動更新檢查、診斷資訊、工具遙測同背景價格下載，同時保留你獨立嘅功能設定同本機紀錄。",
        onboardingRefusedCaption: "遙測、診斷資訊同自動背景檢查已經暫停。你嘅功能設定同本機紀錄會保持不變，隨時可以喺設定更改。",
        settingsSection: "私隱與遙測",
        settingsToggle: "拒絕所有遙測",
        settingsCaption: "喺保留獨立偏好設定、用戶主動查詢同本機紀錄嘅前提下，暫停診斷資訊、工具遙測、自動更新檢查同背景價格下載。",
        blockedNote: "拒絕遙測期間已暫停。你嘅設定已經保留。"
    )

    static let uk = TelemetryPolicyStrings(
        refuseButton: "Я відмовляюся від усієї телеметрії",
        refusedBadge: "Усю телеметрію відхилено",
        onboardingCaption: "Призупиняє автоматичну перевірку оновлень, діагностику, телеметрію інструментів і фонове завантаження цін, не змінюючи незалежні налаштування та локальну історію.",
        onboardingRefusedCaption: "Телеметрію, діагностику та автоматичні фонові перевірки призупинено. Ваші налаштування й локальна історія збережені, і ви можете змінити це будь-коли в Налаштуваннях.",
        settingsSection: "Приватність і телеметрія",
        settingsToggle: "Відмовитися від усієї телеметрії",
        settingsCaption: "Призупиняє діагностику, телеметрію інструментів, автоматичну перевірку оновлень і фонове завантаження цін, зберігаючи незалежні налаштування, запитані пошуки та локальну історію.",
        blockedNote: "Призупинено, доки телеметрію відхилено. Ваше налаштування збережено."
    )
}
