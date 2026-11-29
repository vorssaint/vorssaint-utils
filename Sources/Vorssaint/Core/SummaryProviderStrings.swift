// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for hold-to-talk dictation, bilingual per-segment
/// detection, Meeting Recorder summary shortcuts, broader mic-app recording,
/// and summary inference providers across all 15 supported languages.
struct SummaryProviderStrings {
    let languageMixed: String
    let dictationModeLabel: String
    let dictationModeToggle: String
    let dictationModeHold: String
    let dictationHoldListeningHUD: String
    let dictationFocusChangedHUD: String
    let openSummaryTooltip: String
    let anyMicAppToggle: String
    let anyMicAppCaption: String
    let summaryProviderLabel: String
    let summaryModelLabel: String
    let summaryProviderAuto: String
    let summaryProviderClaude: String
    let summaryProviderCodex: String
    let summaryProviderGemini: String
    let summaryProviderOllama: String
    let summaryProviderApple: String
    let summaryProviderCaption: String
    let checkUpdatesToggle: String
    let refreshProvidersButton: String
    let checkUpdatesButton: String
    let updateButton: String
    let updatingStatus: String
    let providerReadyFormat: String
    let providerReadyNoVersion: String
    let providerNotInstalled: String
    let providerNotRunning: String
    let providerUpdateAvailableFormat: String
    let summaryGeneratedWithFormat: String

    static func localized(_ language: AppLanguage) -> SummaryProviderStrings {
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
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension SummaryProviderStrings {
    static let enUS = SummaryProviderStrings(
        languageMixed: "English & Hebrew",
        dictationModeLabel: "Trigger mode",
        dictationModeToggle: "Press to toggle",
        dictationModeHold: "Hold to talk",
        dictationHoldListeningHUD: "Listening… release shortcut to insert",
        dictationFocusChangedHUD: "Focus changed; transcript kept in Audio Transcription",
        openSummaryTooltip: "Open summary",
        anyMicAppToggle: "Also record other apps using the microphone",
        anyMicAppCaption: "Off by default so voice notes or mic tests do not start recordings. Turn on to record any app that activates the microphone.",
        summaryProviderLabel: "Summary provider",
        summaryModelLabel: "Summary model",
        summaryProviderAuto: "Auto (Local on Mac)",
        summaryProviderClaude: "Claude Code (Cloud CLI)",
        summaryProviderCodex: "Codex (Cloud CLI)",
        summaryProviderGemini: "Gemini CLI (Cloud CLI)",
        summaryProviderOllama: "Ollama (Local)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Auto stays strictly on this Mac (Ollama, Apple Intelligence, or local summary). Selecting Claude Code, Codex, or Gemini CLI explicitly sends transcript text to that provider.",
        checkUpdatesToggle: "Check provider CLI updates",
        refreshProvidersButton: "Refresh",
        checkUpdatesButton: "Check updates",
        updateButton: "Update",
        updatingStatus: "Updating…",
        providerReadyFormat: "Ready · v%@",
        providerReadyNoVersion: "Ready",
        providerNotInstalled: "Not installed",
        providerNotRunning: "Installed · service not running",
        providerUpdateAvailableFormat: "Update available: v%@",
        summaryGeneratedWithFormat: "Generated with %@"
    )

    static let ptBR = SummaryProviderStrings(
        languageMixed: "Inglês e Hebraico",
        dictationModeLabel: "Modo de ativação",
        dictationModeToggle: "Pressionar para alternar",
        dictationModeHold: "Segurar para falar",
        dictationHoldListeningHUD: "Ouvindo… solte o atalho para inserir",
        dictationFocusChangedHUD: "O foco mudou; transcrição mantida em Transcrição de Áudio",
        openSummaryTooltip: "Abrir resumo",
        anyMicAppToggle: "Gravar também outros apps usando o microfone",
        anyMicAppCaption: "Desativado por padrão para que notas de voz ou testes de microfone não iniciem gravações. Ative para gravar qualquer app que usar o microfone.",
        summaryProviderLabel: "Provedor de resumo",
        summaryModelLabel: "Modelo de resumo",
        summaryProviderAuto: "Automático (Local no Mac)",
        summaryProviderClaude: "Claude Code (CLI na nuvem)",
        summaryProviderCodex: "Codex (CLI na nuvem)",
        summaryProviderGemini: "Gemini CLI (CLI na nuvem)",
        summaryProviderOllama: "Ollama (Local)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Automático permanece apenas neste Mac (Ollama, Apple Intelligence ou resumo local). Escolher Claude Code, Codex ou Gemini CLI envia o texto explicitamente a esse provedor.",
        checkUpdatesToggle: "Verificar atualizações das CLIs",
        refreshProvidersButton: "Atualizar",
        checkUpdatesButton: "Verificar atualizações",
        updateButton: "Atualizar CLI",
        updatingStatus: "Atualizando…",
        providerReadyFormat: "Pronto · v%@",
        providerReadyNoVersion: "Pronto",
        providerNotInstalled: "Não instalado",
        providerNotRunning: "Instalado · serviço parado",
        providerUpdateAvailableFormat: "Atualização disponível: v%@",
        summaryGeneratedWithFormat: "Gerado com %@"
    )

    static let es = SummaryProviderStrings(
        languageMixed: "Inglés y Hebreo",
        dictationModeLabel: "Modo de activación",
        dictationModeToggle: "Pulsar para alternar",
        dictationModeHold: "Mantener para hablar",
        dictationHoldListeningHUD: "Escuchando… suelta el atajo para insertar",
        dictationFocusChangedHUD: "Cambió el foco; transcripción guardada en Transcripción de audio",
        openSummaryTooltip: "Abrir resumen",
        anyMicAppToggle: "Grabar también otras apps que usen el micrófono",
        anyMicAppCaption: "Desactivado por defecto para que notas de voz o pruebas de micrófono no inicien grabaciones. Actívalo para grabar cualquier app que use el micrófono.",
        summaryProviderLabel: "Proveedor de resumen",
        summaryModelLabel: "Modelo de resumen",
        summaryProviderAuto: "Automático (Local en Mac)",
        summaryProviderClaude: "Claude Code (CLI en la nube)",
        summaryProviderCodex: "Codex (CLI en la nube)",
        summaryProviderGemini: "Gemini CLI (CLI en la nube)",
        summaryProviderOllama: "Ollama (Local)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Automático se mantiene solo en este Mac (Ollama, Apple Intelligence o resumen local). Elegir Claude Code, Codex o Gemini CLI envía el texto explícitamente a ese proveedor.",
        checkUpdatesToggle: "Comprobar actualizaciones de CLI",
        refreshProvidersButton: "Actualizar",
        checkUpdatesButton: "Buscar actualizaciones",
        updateButton: "Actualizar CLI",
        updatingStatus: "Actualizando…",
        providerReadyFormat: "Listo · v%@",
        providerReadyNoVersion: "Listo",
        providerNotInstalled: "No instalado",
        providerNotRunning: "Instalado · servicio detenido",
        providerUpdateAvailableFormat: "Actualización disponible: v%@",
        summaryGeneratedWithFormat: "Generado con %@"
    )

    static let sk = SummaryProviderStrings(
        languageMixed: "Angličtina a Hebrejčina",
        dictationModeLabel: "Režim spustenia",
        dictationModeToggle: "Stlačiť na prepnutie",
        dictationModeHold: "Podržať pre hovorenie",
        dictationHoldListeningHUD: "Počúva sa… uvoľnite skratku pre vloženie",
        dictationFocusChangedHUD: "Fokus sa zmenil; prepis zostal v Prepise zvuku",
        openSummaryTooltip: "Otvoriť súhrn",
        anyMicAppToggle: "Nahrávať aj iné aplikácie používajúce mikrofón",
        anyMicAppCaption: "Predvolene vypnuté, aby hlasové poznámky alebo testy mikrofónu nespúšťali nahrávanie. Zapnite pre nahrávanie ľubovoľnej aplikácie s mikrofónom.",
        summaryProviderLabel: "Poskytovateľ súhrnu",
        summaryModelLabel: "Model súhrnu",
        summaryProviderAuto: "Automaticky (Lokálne v Macu)",
        summaryProviderClaude: "Claude Code (Cloud CLI)",
        summaryProviderCodex: "Codex (Cloud CLI)",
        summaryProviderGemini: "Gemini CLI (Cloud CLI)",
        summaryProviderOllama: "Ollama (Lokálny)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Automatický režim zostáva výlučne v tomto Macu (Ollama, Apple Intelligence alebo lokálny súhrn). Výber Claude Code, Codex alebo Gemini CLI odošle prepis danému poskytovateľovi.",
        checkUpdatesToggle: "Kontrolovať aktualizácie CLI",
        refreshProvidersButton: "Obnoviť",
        checkUpdatesButton: "Skontrolovať aktualizácie",
        updateButton: "Aktualizovať",
        updatingStatus: "Aktualizuje sa…",
        providerReadyFormat: "Pripravené · v%@",
        providerReadyNoVersion: "Pripravené",
        providerNotInstalled: "Nenainštalované",
        providerNotRunning: "Nainštalované · služba nebeží",
        providerUpdateAvailableFormat: "Dostupná aktualizácia: v%@",
        summaryGeneratedWithFormat: "Vytvorené cez %@"
    )

    static let tr = SummaryProviderStrings(
        languageMixed: "İngilizce ve İbranice",
        dictationModeLabel: "Tetikleme modu",
        dictationModeToggle: "Aç/kapat için bas",
        dictationModeHold: "Konuşmak için basılı tut",
        dictationHoldListeningHUD: "Dinleniyor… eklemek için kısayolu bırakın",
        dictationFocusChangedHUD: "Odak değişti; transkript Ses Transkripsiyonu içinde tutuldu",
        openSummaryTooltip: "Özeti aç",
        anyMicAppToggle: "Mikrofonu kullanan diğer uygulamaları da kaydet",
        anyMicAppCaption: "Sesli notların veya mikrofon testlerinin kayıt başlatmaması için varsayılan olarak kapalıdır. Mikrofonu kullanan herhangi bir uygulamayı kaydetmek için açın.",
        summaryProviderLabel: "Özet sağlayıcısı",
        summaryModelLabel: "Özet modeli",
        summaryProviderAuto: "Otomatik (Mac’te yerel)",
        summaryProviderClaude: "Claude Code (Bulut CLI)",
        summaryProviderCodex: "Codex (Bulut CLI)",
        summaryProviderGemini: "Gemini CLI (Bulut CLI)",
        summaryProviderOllama: "Ollama (Yerel)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Otomatik mod yalnızca bu Mac’te çalışır (Ollama, Apple Intelligence veya yerel özet). Claude Code, Codex veya Gemini CLI seçimi metni açıkça o sağlayıcıya gönderir.",
        checkUpdatesToggle: "CLI güncellemelerini denetle",
        refreshProvidersButton: "Yenile",
        checkUpdatesButton: "Güncellemeleri denetle",
        updateButton: "Güncelle",
        updatingStatus: "Güncelleniyor…",
        providerReadyFormat: "Hazır · v%@",
        providerReadyNoVersion: "Hazır",
        providerNotInstalled: "Yüklü değil",
        providerNotRunning: "Yüklü · servis çalışmıyor",
        providerUpdateAvailableFormat: "Güncelleme mevcut: v%@",
        summaryGeneratedWithFormat: "%@ ile oluşturuldu"
    )

    static let ru = SummaryProviderStrings(
        languageMixed: "Английский и Иврит",
        dictationModeLabel: "Режим запуска",
        dictationModeToggle: "Нажатие для переключения",
        dictationModeHold: "Удерживать для диктовки",
        dictationHoldListeningHUD: "Слушаю… отпустите сочетание для вставки",
        dictationFocusChangedHUD: "Фокус изменился; расшифровка сохранена в Расшифровке аудио",
        openSummaryTooltip: "Открыть резюме",
        anyMicAppToggle: "Также записывать другие приложения с микрофоном",
        anyMicAppCaption: "Выключено по умолчанию, чтобы голосовые заметки и тесты микрофона не запускали запись. Включите для записи любого приложения с микрофоном.",
        summaryProviderLabel: "Провайдер резюме",
        summaryModelLabel: "Модель резюме",
        summaryProviderAuto: "Авто (Локально на Mac)",
        summaryProviderClaude: "Claude Code (Облачный CLI)",
        summaryProviderCodex: "Codex (Облачный CLI)",
        summaryProviderGemini: "Gemini CLI (Облачный CLI)",
        summaryProviderOllama: "Ollama (Локально)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Режим Авто работает только на этом Mac (Ollama, Apple Intelligence или локальное резюме). Выбор Claude Code, Codex или Gemini CLI явно отправляет текст выбранному провайдеру.",
        checkUpdatesToggle: "Проверять обновления CLI",
        refreshProvidersButton: "Обновить",
        checkUpdatesButton: "Проверить обновления",
        updateButton: "Обновить CLI",
        updatingStatus: "Обновление…",
        providerReadyFormat: "Готово · v%@",
        providerReadyNoVersion: "Готово",
        providerNotInstalled: "Не установлено",
        providerNotRunning: "Установлено · сервис не запущен",
        providerUpdateAvailableFormat: "Доступно обновление: v%@",
        summaryGeneratedWithFormat: "Создано с помощью %@"
    )

    static let de = SummaryProviderStrings(
        languageMixed: "Englisch & Hebräisch",
        dictationModeLabel: "Auslösemodus",
        dictationModeToggle: "Zum Umschalten drücken",
        dictationModeHold: "Zum Sprechen halten",
        dictationHoldListeningHUD: "Hört zu… Kurzbefehl loslassen zum Einfügen",
        dictationFocusChangedHUD: "Fokus gewechselt; Transkript in Audiotranskription behalten",
        openSummaryTooltip: "Zusammenfassung öffnen",
        anyMicAppToggle: "Auch andere Apps mit Mikrofonzugriff aufnehmen",
        anyMicAppCaption: "Standardmäßig aus, damit Sprachmemos oder Mikrofontests keine Aufnahme starten. Aktivieren, um jede App aufzunehmen, die das Mikrofon nutzt.",
        summaryProviderLabel: "Zusammenfassungs-Anbieter",
        summaryModelLabel: "Zusammenfassungs-Modell",
        summaryProviderAuto: "Automatisch (Lokal auf Mac)",
        summaryProviderClaude: "Claude Code (Cloud-CLI)",
        summaryProviderCodex: "Codex (Cloud-CLI)",
        summaryProviderGemini: "Gemini CLI (Cloud-CLI)",
        summaryProviderOllama: "Ollama (Lokal)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Automatisch bleibt vollständig auf diesem Mac (Ollama, Apple Intelligence oder lokale Zusammenfassung). Die Wahl von Claude Code, Codex oder Gemini CLI sendet den Text ausdrücklich an diesen Anbieter.",
        checkUpdatesToggle: "CLI-Updates prüfen",
        refreshProvidersButton: "Aktualisieren",
        checkUpdatesButton: "Nach Updates suchen",
        updateButton: "Aktualisieren",
        updatingStatus: "Wird aktualisiert…",
        providerReadyFormat: "Bereit · v%@",
        providerReadyNoVersion: "Bereit",
        providerNotInstalled: "Nicht installiert",
        providerNotRunning: "Installiert · Dienst gestoppt",
        providerUpdateAvailableFormat: "Update verfügbar: v%@",
        summaryGeneratedWithFormat: "Erstellt mit %@"
    )

    static let fr = SummaryProviderStrings(
        languageMixed: "Anglais et Hébreu",
        dictationModeLabel: "Mode de déclenchement",
        dictationModeToggle: "Appuyer pour basculer",
        dictationModeHold: "Maintenir pour parler",
        dictationHoldListeningHUD: "Écoute… relâchez le raccourci pour insérer",
        dictationFocusChangedHUD: "Focus changé; transcription conservée dans Transcription audio",
        openSummaryTooltip: "Ouvrir le résumé",
        anyMicAppToggle: "Enregistrer aussi les autres apps utilisant le micro",
        anyMicAppCaption: "Désactivé par défaut pour éviter que les mémos vocaux ou tests micro ne lancent un enregistrement. Activez pour enregistrer toute app utilisant le micro.",
        summaryProviderLabel: "Fournisseur de résumé",
        summaryModelLabel: "Modèle de résumé",
        summaryProviderAuto: "Auto (Local sur Mac)",
        summaryProviderClaude: "Claude Code (CLI cloud)",
        summaryProviderCodex: "Codex (CLI cloud)",
        summaryProviderGemini: "Gemini CLI (CLI cloud)",
        summaryProviderOllama: "Ollama (Local)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Auto reste strictement sur ce Mac (Ollama, Apple Intelligence ou résumé local). Choisir Claude Code, Codex ou Gemini CLI envoie explicitement la transcription à ce fournisseur.",
        checkUpdatesToggle: "Vérifier les mises à jour CLI",
        refreshProvidersButton: "Actualiser",
        checkUpdatesButton: "Vérifier les mises à jour",
        updateButton: "Mettre à jour",
        updatingStatus: "Mise à jour…",
        providerReadyFormat: "Prêt · v%@",
        providerReadyNoVersion: "Prêt",
        providerNotInstalled: "Non installé",
        providerNotRunning: "Installé · service arrêté",
        providerUpdateAvailableFormat: "Mise à jour disponible\u{00A0}: v%@",
        summaryGeneratedWithFormat: "Généré avec %@"
    )

    static let it = SummaryProviderStrings(
        languageMixed: "Inglese ed Ebraico",
        dictationModeLabel: "Modalità attivazione",
        dictationModeToggle: "Premi per attivare/disattivare",
        dictationModeHold: "Tieni premuto per parlare",
        dictationHoldListeningHUD: "In ascolto… rilascia la scorciatoia per inserire",
        dictationFocusChangedHUD: "Focus cambiato; trascrizione mantenuta in Trascrizione audio",
        openSummaryTooltip: "Apri riepilogo",
        anyMicAppToggle: "Registra anche altre app che usano il microfono",
        anyMicAppCaption: "Disattivato per impostazione predefinita per evitare che note vocali o test del microfono avviino registrazioni. Attivalo per registrare qualsiasi app con il microfono.",
        summaryProviderLabel: "Provider riepilogo",
        summaryModelLabel: "Modello riepilogo",
        summaryProviderAuto: "Automatico (Locale su Mac)",
        summaryProviderClaude: "Claude Code (CLI cloud)",
        summaryProviderCodex: "Codex (CLI cloud)",
        summaryProviderGemini: "Gemini CLI (CLI cloud)",
        summaryProviderOllama: "Ollama (Locale)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Automatico resta solo su questo Mac (Ollama, Apple Intelligence o riepilogo locale). Scegliere Claude Code, Codex o Gemini CLI invia esplicitamente il testo a quel provider.",
        checkUpdatesToggle: "Controlla aggiornamenti CLI",
        refreshProvidersButton: "Aggiorna",
        checkUpdatesButton: "Controlla aggiornamenti",
        updateButton: "Aggiorna CLI",
        updatingStatus: "Aggiornamento…",
        providerReadyFormat: "Pronto · v%@",
        providerReadyNoVersion: "Pronto",
        providerNotInstalled: "Non installato",
        providerNotRunning: "Installato · servizio fermo",
        providerUpdateAvailableFormat: "Aggiornamento disponibile: v%@",
        summaryGeneratedWithFormat: "Generato con %@"
    )

    static let ja = SummaryProviderStrings(
        languageMixed: "英語・ヘブライ語",
        dictationModeLabel: "起動モード",
        dictationModeToggle: "押して切替",
        dictationModeHold: "押し続けて話す",
        dictationHoldListeningHUD: "聞き取り中… キーを離して挿入",
        dictationFocusChangedHUD: "フォーカスが変わったため文字起こしを保持しました",
        openSummaryTooltip: "要約を開く",
        anyMicAppToggle: "マイクを使う他のアプリも録音する",
        anyMicAppCaption: "ボイスメモやマイクテストで誤録音されないよう既定ではオフです。マイクを使う任意のアプリを録音したい場合にオンにします。",
        summaryProviderLabel: "要約プロバイダ",
        summaryModelLabel: "要約モデル",
        summaryProviderAuto: "自動（Mac 内でローカル）",
        summaryProviderClaude: "Claude Code（クラウド CLI）",
        summaryProviderCodex: "Codex（クラウド CLI）",
        summaryProviderGemini: "Gemini CLI（クラウド CLI）",
        summaryProviderOllama: "Ollama（ローカル）",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "自動はこの Mac 内のみで処理します（Ollama、Apple Intelligence、またはローカル要約）。Claude Code、Codex、Gemini CLI を選ぶと明示的にそのプロバイダへ送信されます。",
        checkUpdatesToggle: "CLI のアップデートを確認",
        refreshProvidersButton: "更新",
        checkUpdatesButton: "アップデート確認",
        updateButton: "アップデート",
        updatingStatus: "アップデート中…",
        providerReadyFormat: "利用可能 · v%@",
        providerReadyNoVersion: "利用可能",
        providerNotInstalled: "未インストール",
        providerNotRunning: "インストール済み · サービス停止中",
        providerUpdateAvailableFormat: "アップデートあり: v%@",
        summaryGeneratedWithFormat: "%@ で生成"
    )

    static let ko = SummaryProviderStrings(
        languageMixed: "영어 및 히브리어",
        dictationModeLabel: "동작 방식",
        dictationModeToggle: "눌러서 전환",
        dictationModeHold: "누르고 말하기",
        dictationHoldListeningHUD: "듣는 중… 단축키를 놓아 삽입",
        dictationFocusChangedHUD: "포커스가 변경되어 오디오 전사에 텍스트를 보관했습니다",
        openSummaryTooltip: "요약 열기",
        anyMicAppToggle: "마이크를 사용하는 다른 앱도 녹음",
        anyMicAppCaption: "음성 메모나 마이크 테스트가 녹음을 시작하지 않도록 기본으로 꺼져 있습니다. 마이크를 켜는 모든 앱을 녹음하려면 켜세요.",
        summaryProviderLabel: "요약 제공자",
        summaryModelLabel: "요약 모델",
        summaryProviderAuto: "자동 (Mac 로컬)",
        summaryProviderClaude: "Claude Code (클라우드 CLI)",
        summaryProviderCodex: "Codex (클라우드 CLI)",
        summaryProviderGemini: "Gemini CLI (클라우드 CLI)",
        summaryProviderOllama: "Ollama (로컬)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "자동은 이 Mac 내부에서만 실행됩니다(Ollama, Apple Intelligence 또는 로컬 요약). Claude Code, Codex, Gemini CLI를 선택하면 해당 제공자로 텍스트가 전송됩니다.",
        checkUpdatesToggle: "CLI 업데이트 확인",
        refreshProvidersButton: "새로고침",
        checkUpdatesButton: "업데이트 확인",
        updateButton: "업데이트",
        updatingStatus: "업데이트 중…",
        providerReadyFormat: "준비됨 · v%@",
        providerReadyNoVersion: "준비됨",
        providerNotInstalled: "설치되지 않음",
        providerNotRunning: "설치됨 · 서비스 중지됨",
        providerUpdateAvailableFormat: "업데이트 가능: v%@",
        summaryGeneratedWithFormat: "%@로 생성됨"
    )

    static let uk = SummaryProviderStrings(
        languageMixed: "Англійська та Іврит",
        dictationModeLabel: "Режим запуску",
        dictationModeToggle: "Натиснути для перемикання",
        dictationModeHold: "Утримувати, щоб говорити",
        dictationHoldListeningHUD: "Слухаю… відпустіть комбінацію для вставлення",
        dictationFocusChangedHUD: "Фокус змінився; розшифровку збережено в Розшифровці аудіо",
        openSummaryTooltip: "Відкрити підсумок",
        anyMicAppToggle: "Також записувати інші програми з мікрофоном",
        anyMicAppCaption: "Типово вимкнено, щоб голосові нотатки чи тести мікрофона не запускали запис. Увімкніть, щоб записувати будь-яку програму з мікрофоном.",
        summaryProviderLabel: "Провайдер підсумку",
        summaryModelLabel: "Модель підсумку",
        summaryProviderAuto: "Авто (Локально на Mac)",
        summaryProviderClaude: "Claude Code (Хмарний CLI)",
        summaryProviderCodex: "Codex (Хмарний CLI)",
        summaryProviderGemini: "Gemini CLI (Хмарний CLI)",
        summaryProviderOllama: "Ollama (Локально)",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "Авто працює лише на цьому Mac (Ollama, Apple Intelligence або локальний підсумок). Вибір Claude Code, Codex чи Gemini CLI явно надсилає текст цьому провайдеру.",
        checkUpdatesToggle: "Перевіряти оновлення CLI",
        refreshProvidersButton: "Оновити",
        checkUpdatesButton: "Перевірити оновлення",
        updateButton: "Оновити CLI",
        updatingStatus: "Оновлення…",
        providerReadyFormat: "Готово · v%@",
        providerReadyNoVersion: "Готово",
        providerNotInstalled: "Не встановлено",
        providerNotRunning: "Встановлено · сервіс не запущено",
        providerUpdateAvailableFormat: "Доступне оновлення: v%@",
        summaryGeneratedWithFormat: "Створено за допомогою %@"
    )

    static let zhHans = SummaryProviderStrings(
        languageMixed: "英语和希伯来语",
        dictationModeLabel: "触发方式",
        dictationModeToggle: "按一下切换",
        dictationModeHold: "按住说话",
        dictationHoldListeningHUD: "正在聆听… 松开快捷键插入文本",
        dictationFocusChangedHUD: "焦点已切换；转写内容保留在音频转写中",
        openSummaryTooltip: "打开摘要",
        anyMicAppToggle: "同时录制使用麦克风的其他 App",
        anyMicAppCaption: "默认关闭，避免语音备忘录或麦克风测试误触发录音。开启后会录制任何启用麦克风的 App。",
        summaryProviderLabel: "摘要提供商",
        summaryModelLabel: "摘要模型",
        summaryProviderAuto: "自动（仅限本机）",
        summaryProviderClaude: "Claude Code（云端 CLI）",
        summaryProviderCodex: "Codex（云端 CLI）",
        summaryProviderGemini: "Gemini CLI（云端 CLI）",
        summaryProviderOllama: "Ollama（本地）",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "自动模式仅在此 Mac 本机运行（Ollama、Apple Intelligence 或本地摘要）。选择 Claude Code、Codex 或 Gemini CLI 会将转写文本发送给对应提供商。",
        checkUpdatesToggle: "检查 CLI 提供商更新",
        refreshProvidersButton: "刷新",
        checkUpdatesButton: "检查更新",
        updateButton: "更新",
        updatingStatus: "正在更新…",
        providerReadyFormat: "就绪 · v%@",
        providerReadyNoVersion: "就绪",
        providerNotInstalled: "未安装",
        providerNotRunning: "已安装 · 服务未运行",
        providerUpdateAvailableFormat: "有可用更新：v%@",
        summaryGeneratedWithFormat: "由 %@ 生成"
    )

    static let zhTW = SummaryProviderStrings(
        languageMixed: "英語與希伯來語",
        dictationModeLabel: "觸發方式",
        dictationModeToggle: "按一下切換",
        dictationModeHold: "按住說話",
        dictationHoldListeningHUD: "正在聆聽… 放開快速鍵以插入",
        dictationFocusChangedHUD: "焦點已變更；轉錄內容保留在音訊轉錄中",
        openSummaryTooltip: "開啟摘要",
        anyMicAppToggle: "同時錄製使用麥克風的其他 App",
        anyMicAppCaption: "預設關閉，避免語音備忘錄或麥克風測試誤觸發錄音。開啟後會錄製任何啟用麥克風的 App。",
        summaryProviderLabel: "摘要提供者",
        summaryModelLabel: "摘要模型",
        summaryProviderAuto: "自動（僅限本機）",
        summaryProviderClaude: "Claude Code（雲端 CLI）",
        summaryProviderCodex: "Codex（雲端 CLI）",
        summaryProviderGemini: "Gemini CLI（雲端 CLI）",
        summaryProviderOllama: "Ollama（本機）",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "自動模式僅在此 Mac 本機執行（Ollama、Apple Intelligence 或本機摘要）。選擇 Claude Code、Codex 或 Gemini CLI 會將轉錄文字明確傳送至該提供者。",
        checkUpdatesToggle: "檢查 CLI 提供者更新",
        refreshProvidersButton: "重新整理",
        checkUpdatesButton: "檢查更新",
        updateButton: "更新",
        updatingStatus: "正在更新…",
        providerReadyFormat: "就緒 · v%@",
        providerReadyNoVersion: "就緒",
        providerNotInstalled: "未安裝",
        providerNotRunning: "已安裝 · 服務未執行",
        providerUpdateAvailableFormat: "有可用更新：v%@",
        summaryGeneratedWithFormat: "由 %@ 產生"
    )

    static let zhHK = SummaryProviderStrings(
        languageMixed: "英語同希伯來語",
        dictationModeLabel: "觸發方式",
        dictationModeToggle: "按一下切換",
        dictationModeHold: "按住講嘢",
        dictationHoldListeningHUD: "正在聆聽… 放開快速鍵插入",
        dictationFocusChangedHUD: "焦點已經轉咗；轉錄內容保留喺音訊轉錄度",
        openSummaryTooltip: "打開摘要",
        anyMicAppToggle: "同時錄製用緊咪高峰嘅其他 App",
        anyMicAppCaption: "預設關閉，避免語音備忘錄或者咪高峰測試誤觸發錄音。開啟之後會錄製任何開咗咪高峰嘅 App。",
        summaryProviderLabel: "摘要提供者",
        summaryModelLabel: "摘要模型",
        summaryProviderAuto: "自動（只限本機）",
        summaryProviderClaude: "Claude Code（雲端 CLI）",
        summaryProviderCodex: "Codex（雲端 CLI）",
        summaryProviderGemini: "Gemini CLI（雲端 CLI）",
        summaryProviderOllama: "Ollama（本機）",
        summaryProviderApple: "Apple Intelligence",
        summaryProviderCaption: "自動模式只會喺呢部 Mac 本機運行（Ollama、Apple Intelligence 或者本機摘要）。揀 Claude Code、Codex 或者 Gemini CLI 會將轉錄文字明確傳送去嗰個提供者。",
        checkUpdatesToggle: "檢查 CLI 提供者更新",
        refreshProvidersButton: "重新整理",
        checkUpdatesButton: "檢查更新",
        updateButton: "更新",
        updatingStatus: "更新緊…",
        providerReadyFormat: "就緒 · v%@",
        providerReadyNoVersion: "就緒",
        providerNotInstalled: "未安裝",
        providerNotRunning: "已安裝 · 服務未啟動",
        providerUpdateAvailableFormat: "有新版本：v%@",
        summaryGeneratedWithFormat: "由 %@ 產生"
    )
}
