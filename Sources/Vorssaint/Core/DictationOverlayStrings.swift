// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for Smart (tap-or-hold) dictation trigger mode,
/// shortcut conflict feedback, and the cursor-following dictation pill
/// across all 15 supported languages.
struct DictationOverlayStrings {
    let dictationModeAuto: String
    let dictationAutoListeningHUD: String
    let cursorIndicatorToggle: String
    let cursorIndicatorCaption: String
    let shortcutConflictWarning: String
    let pillTranscribing: String
    let pillInserted: String
    let pillCopied: String
    let pillCancelled: String
    let pillNoSpeech: String
    let pillKeptInPanel: String
    let pillError: String

    static func localized(_ language: AppLanguage) -> DictationOverlayStrings {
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

extension DictationOverlayStrings {
    static let enUS = DictationOverlayStrings(
        dictationModeAuto: "Smart (tap or hold)",
        dictationAutoListeningHUD: "Listening… release or press again to insert",
        cursorIndicatorToggle: "Cursor-following indicator",
        cursorIndicatorCaption: "Show a compact floating waveform pill beside your cursor while dictating and transcribing.",
        shortcutConflictWarning: "Shortcut unavailable (used by macOS or another app). Pick another combination.",
        pillTranscribing: "Transcribing…",
        pillInserted: "Inserted",
        pillCopied: "Copied",
        pillCancelled: "Cancelled",
        pillNoSpeech: "No speech",
        pillKeptInPanel: "Kept in panel",
        pillError: "Error"
    )

    static let ptBR = DictationOverlayStrings(
        dictationModeAuto: "Inteligente (tocar ou segurar)",
        dictationAutoListeningHUD: "Ouvindo… solte ou pressione novamente para inserir",
        cursorIndicatorToggle: "Indicador junto ao cursor",
        cursorIndicatorCaption: "Mostra uma cápsula flutuante compacta com forma de onda ao lado do cursor ao ditar e transcrever.",
        shortcutConflictWarning: "Atalho indisponível (usado pelo macOS ou outro app). Escolha outra combinação.",
        pillTranscribing: "Transcrevendo…",
        pillInserted: "Inserido",
        pillCopied: "Copiado",
        pillCancelled: "Cancelado",
        pillNoSpeech: "Sem fala",
        pillKeptInPanel: "Salvo no painel",
        pillError: "Erro"
    )

    static let es = DictationOverlayStrings(
        dictationModeAuto: "Inteligente (tocar o mantener)",
        dictationAutoListeningHUD: "Escuchando… suelta o pulsa de nuevo para insertar",
        cursorIndicatorToggle: "Indicador junto al cursor",
        cursorIndicatorCaption: "Muestra una cápsula flotante compacta con onda de voz junto al cursor al dictar y transcribir.",
        shortcutConflictWarning: "Atajo no disponible (en uso por macOS u otra app). Elige otra combinación.",
        pillTranscribing: "Transcribiendo…",
        pillInserted: "Insertado",
        pillCopied: "Copiado",
        pillCancelled: "Cancelado",
        pillNoSpeech: "Sin voz",
        pillKeptInPanel: "Guardado",
        pillError: "Error"
    )

    static let sk = DictationOverlayStrings(
        dictationModeAuto: "Inteligentné (klepnúť alebo podržať)",
        dictationAutoListeningHUD: "Počúva sa… uvoľnite alebo znova stlačte pre vloženie",
        cursorIndicatorToggle: "Indikátor pri kurzore",
        cursorIndicatorCaption: "Zobrazuje kompaktnú plávajúcu pilulku s vlnou pri kurzore počas diktovania a prepisu.",
        shortcutConflictWarning: "Skratka nie je dostupná (používa ju macOS alebo iná aplikácia). Zvoľte inú kombináciu.",
        pillTranscribing: "Prepisuje sa…",
        pillInserted: "Vložené",
        pillCopied: "Skopírované",
        pillCancelled: "Zrušené",
        pillNoSpeech: "Žiadna reč",
        pillKeptInPanel: "V paneli",
        pillError: "Chyba"
    )

    static let tr = DictationOverlayStrings(
        dictationModeAuto: "Akıllı (bas veya basılı tut)",
        dictationAutoListeningHUD: "Dinleniyor… eklemek için bırakın veya tekrar basın",
        cursorIndicatorToggle: "İmleci takip eden gösterge",
        cursorIndicatorCaption: "Dikte ve döküm sırasında imlecin yanında küçük bir dalga formu göstergesi gösterir.",
        shortcutConflictWarning: "Kısayol kullanılamıyor (macOS veya başka bir uygulama kullanıyor). Farklı bir kombinasyon seçin.",
        pillTranscribing: "Yazıya dökülüyor…",
        pillInserted: "Eklendi",
        pillCopied: "Kopyalandı",
        pillCancelled: "İptal edildi",
        pillNoSpeech: "Ses yok",
        pillKeptInPanel: "Panelde saklandı",
        pillError: "Hata"
    )

    static let ru = DictationOverlayStrings(
        dictationModeAuto: "Умный (нажать или удерживать)",
        dictationAutoListeningHUD: "Слушаю… отпустите или нажмите ещё раз для вставки",
        cursorIndicatorToggle: "Индикатор рядом с курсором",
        cursorIndicatorCaption: "Показывает компактную плавающую капсулу с волной рядом с курсором во время диктовки и расшифровки.",
        shortcutConflictWarning: "Сочетание недоступно (занято macOS или другим приложением). Выберите другое.",
        pillTranscribing: "Расшифровка…",
        pillInserted: "Вставлено",
        pillCopied: "Скопировано",
        pillCancelled: "Отменено",
        pillNoSpeech: "Нет речи",
        pillKeptInPanel: "В панели",
        pillError: "Ошибка"
    )

    static let de = DictationOverlayStrings(
        dictationModeAuto: "Smart (Tippen oder Halten)",
        dictationAutoListeningHUD: "Hört zu… loslassen oder erneut drücken zum Einfügen",
        cursorIndicatorToggle: "Indikator am Mauszeiger",
        cursorIndicatorCaption: "Zeigt beim Diktieren und Transkribieren eine kompakte schwebende Wellenform neben dem Zeiger.",
        shortcutConflictWarning: "Kurzbefehl nicht verfügbar (von macOS oder einer anderen App belegt). Andere Kombination wählen.",
        pillTranscribing: "Transkribiert…",
        pillInserted: "Eingefügt",
        pillCopied: "Kopiert",
        pillCancelled: "Abgebrochen",
        pillNoSpeech: "Keine Sprache",
        pillKeptInPanel: "Im Panel",
        pillError: "Fehler"
    )

    static let fr = DictationOverlayStrings(
        dictationModeAuto: "Intelligent (appuyer ou maintenir)",
        dictationAutoListeningHUD: "Écoute… relâchez ou réappuyez pour insérer",
        cursorIndicatorToggle: "Indicateur suivant le curseur",
        cursorIndicatorCaption: "Affiche une capsule flottante compacte avec onde sonore près du curseur pendant la dictée.",
        shortcutConflictWarning: "Raccourci indisponible (utilisé par macOS ou une autre app). Choisissez une autre combinaison.",
        pillTranscribing: "Transcription…",
        pillInserted: "Inséré",
        pillCopied: "Copié",
        pillCancelled: "Annulé",
        pillNoSpeech: "Aucune voix",
        pillKeptInPanel: "Dans le panneau",
        pillError: "Erreur"
    )

    static let it = DictationOverlayStrings(
        dictationModeAuto: "Smart (premi o tieni premuto)",
        dictationAutoListeningHUD: "In ascolto… rilascia o premi di nuovo per inserire",
        cursorIndicatorToggle: "Indicatore vicino al cursore",
        cursorIndicatorCaption: "Mostra una pillola compatta con onda sonora accanto al cursore durante dettatura e trascrizione.",
        shortcutConflictWarning: "Scorciatoia non disponibile (usata da macOS o un'altra app). Scegli un'altra combinazione.",
        pillTranscribing: "Trascrizione…",
        pillInserted: "Inserito",
        pillCopied: "Copiato",
        pillCancelled: "Annullato",
        pillNoSpeech: "Nessuna voce",
        pillKeptInPanel: "Nel pannello",
        pillError: "Errore"
    )

    static let ja = DictationOverlayStrings(
        dictationModeAuto: "スマート（短押し／長押し）",
        dictationAutoListeningHUD: "聞き取り中… 離すかもう一度押して挿入",
        cursorIndicatorToggle: "カーソル追従インジケータ",
        cursorIndicatorCaption: "音声入力と文字起こし中にカーソル横に波形ピルを表示します。",
        shortcutConflictWarning: "このショートカットは使用できません（macOSまたは他アプリが使用中）。別の組み合わせを選んでください。",
        pillTranscribing: "文字起こし中…",
        pillInserted: "挿入しました",
        pillCopied: "コピーしました",
        pillCancelled: "キャンセル",
        pillNoSpeech: "音声なし",
        pillKeptInPanel: "パネルに保持",
        pillError: "エラー"
    )

    static let ko = DictationOverlayStrings(
        dictationModeAuto: "스마트 (짧게 또는 길게 누르기)",
        dictationAutoListeningHUD: "듣는 중… 놓거나 다시 눌러 삽입",
        cursorIndicatorToggle: "커서 추적 표시기",
        cursorIndicatorCaption: "받아쓰기 및 전사 중 커서 옆에 파형 캡슐을 표시합니다.",
        shortcutConflictWarning: "단축키를 사용할 수 없습니다 (macOS 또는 다른 앱이 사용 중). 다른 조합을 선택하세요.",
        pillTranscribing: "전사 중…",
        pillInserted: "삽입됨",
        pillCopied: "복사됨",
        pillCancelled: "취소됨",
        pillNoSpeech: "음성 없음",
        pillKeptInPanel: "패널에 보관",
        pillError: "오류"
    )

    static let uk = DictationOverlayStrings(
        dictationModeAuto: "Розумний (натиснути або утримувати)",
        dictationAutoListeningHUD: "Слухаю… відпустіть або натисніть ще раз для вставлення",
        cursorIndicatorToggle: "Індикатор біля курсора",
        cursorIndicatorCaption: "Показує компактну плаваючу капсулу з хвилею поруч із курсором під час диктування й розшифрування.",
        shortcutConflictWarning: "Комбінація недоступна (зайнята macOS або іншою програмою). Оберіть іншу.",
        pillTranscribing: "Розшифрування…",
        pillInserted: "Вставлено",
        pillCopied: "Скопійовано",
        pillCancelled: "Скасовано",
        pillNoSpeech: "Немає мовлення",
        pillKeptInPanel: "У панелі",
        pillError: "Помилка"
    )

    static let zhHans = DictationOverlayStrings(
        dictationModeAuto: "智能（点按或按住）",
        dictationAutoListeningHUD: "正在聆听… 松开或再按一次插入文本",
        cursorIndicatorToggle: "光标跟随指示器",
        cursorIndicatorCaption: "听写和转录时在光标旁显示小巧的浮动波形胶囊。",
        shortcutConflictWarning: "快捷键不可用（已被 macOS 或其他应用占用）。请选择其他组合。",
        pillTranscribing: "正在转录…",
        pillInserted: "已插入",
        pillCopied: "已复制",
        pillCancelled: "已取消",
        pillNoSpeech: "未检测到语音",
        pillKeptInPanel: "已保留在面板",
        pillError: "出错"
    )

    static let zhTW = DictationOverlayStrings(
        dictationModeAuto: "智慧（點按或按住）",
        dictationAutoListeningHUD: "正在聆聽… 放開或再按一次以插入",
        cursorIndicatorToggle: "游標跟隨指示器",
        cursorIndicatorCaption: "聽寫與轉錄時在游標旁顯示小巧的浮動波形膠囊。",
        shortcutConflictWarning: "快速鍵無法使用（已被 macOS 或其他 App 佔用）。請選擇其他組合。",
        pillTranscribing: "正在轉錄…",
        pillInserted: "已插入",
        pillCopied: "已複製",
        pillCancelled: "已取消",
        pillNoSpeech: "未偵測到語音",
        pillKeptInPanel: "已保留在面板",
        pillError: "錯誤"
    )

    static let zhHK = DictationOverlayStrings(
        dictationModeAuto: "智能（點按或按住）",
        dictationAutoListeningHUD: "正在聆聽… 放開或再按一次插入",
        cursorIndicatorToggle: "游標跟隨指示器",
        cursorIndicatorCaption: "聽寫同轉錄時喺游標隔籬顯示細巧嘅浮動波形膠囊。",
        shortcutConflictWarning: "快速鍵唔可用（已被 macOS 或其他 App 佔用）。請揀另一個組合。",
        pillTranscribing: "正在轉錄…",
        pillInserted: "已插入",
        pillCopied: "已複製",
        pillCancelled: "已取消",
        pillNoSpeech: "偵測唔到語音",
        pillKeptInPanel: "已保留喺面板",
        pillError: "出錯"
    )
}
