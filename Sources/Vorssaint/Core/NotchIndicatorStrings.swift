// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Text for what the island takes over from floating panels.
struct NotchIndicatorStrings {
    let toolMessages: String
    let recordingHint: String
    let raisePriority: String
    let lowerPriority: String
}

extension FeatureStrings {
    static func notchIndicators(_ language: AppLanguage) -> NotchIndicatorStrings {
        switch language {
        case .enUS: return NotchIndicatorStrings(
            toolMessages: "Tool messages",
            recordingHint: "During a recording, the closed island shows the time with Pause and Stop, and stays out of the video. The floating controls return whenever the island has no room for them.",
            raisePriority: "Raise priority", lowerPriority: "Lower priority")
        case .nl: return NotchIndicatorStrings(
            toolMessages: "Hulpmiddelmeldingen",
            recordingHint: "Tijdens een opname toont het gesloten eiland de tijd met knoppen om te pauzeren en te stoppen. Het eiland komt niet in de video. Als er geen ruimte is, komt de zwevende bediening terug.",
            raisePriority: "Verhoog prioriteit", lowerPriority: "Verlaag prioriteit")
        case .ptBR: return NotchIndicatorStrings(
            toolMessages: "Mensagens das ferramentas",
            recordingHint: "Durante uma gravação, a ilha fechada mostra o tempo com Pausar e Parar e fica fora do vídeo. Os controles flutuantes voltam quando não há espaço na ilha.",
            raisePriority: "Aumentar prioridade", lowerPriority: "Diminuir prioridade")
        case .tr: return NotchIndicatorStrings(
            toolMessages: "Araç mesajları",
            recordingHint: "Kayıt sırasında kapalı ada, süreyi Duraklat ve Durdur düğmeleriyle gösterir ve videoda yer almaz. Adada yer olmadığında kayan denetimler geri gelir.",
            raisePriority: "Önceliği artır", lowerPriority: "Önceliği azalt")
        case .ru: return NotchIndicatorStrings(
            toolMessages: "Сообщения инструментов",
            recordingHint: "Во время записи закрытый остров показывает время и кнопки паузы и остановки и не попадает в видео. Если места на острове нет, возвращается плавающая панель.",
            raisePriority: "Повысить приоритет", lowerPriority: "Понизить приоритет")
        case .es: return NotchIndicatorStrings(
            toolMessages: "Mensajes de herramientas",
            recordingHint: "Durante una grabación, la isla cerrada muestra el tiempo con Pausar y Detener, y no aparece en el vídeo. Los controles flotantes vuelven cuando no caben en la isla.",
            raisePriority: "Subir prioridad", lowerPriority: "Bajar prioridad")
        case .ca: return NotchIndicatorStrings(
            toolMessages: "Missatges de les eines",
            recordingHint: "Durant un enregistrament, la Dynamic Island tancada mostra el temps amb els botons de pausa i aturada, i no surt al vídeo. Els controls flotants tornen quan no hi ha espai.",
            raisePriority: "Augmenta la prioritat", lowerPriority: "Redueix la prioritat")
        case .sk: return NotchIndicatorStrings(
            toolMessages: "Správy nástrojov",
            recordingHint: "Počas nahrávania zatvorený ostrov ukazuje čas s tlačidlami na pozastavenie a zastavenie a vo videu sa nezobrazí. Ak na ostrove nie je miesto, vrátia sa plávajúce ovládače.",
            raisePriority: "Zvýšiť prioritu", lowerPriority: "Znížiť prioritu")
        case .cs: return NotchIndicatorStrings(
            toolMessages: "Zprávy nástrojů",
            recordingHint: "Během nahrávání zavřený ostrov ukazuje čas s tlačítky pro pozastavení a zastavení a ve videu se nezobrazí. Když na ostrově není místo, vrátí se plovoucí ovládání.",
            raisePriority: "Zvýšit prioritu", lowerPriority: "Snížit prioritu")
        case .de: return NotchIndicatorStrings(
            toolMessages: "Werkzeugmeldungen",
            recordingHint: "Während einer Aufnahme zeigt die geschlossene Insel die Zeit mit Pause und Stopp und bleibt außerhalb des Videos. Ist kein Platz, erscheinen wieder die schwebenden Steuerelemente.",
            raisePriority: "Priorität erhöhen", lowerPriority: "Priorität verringern")
        case .fr: return NotchIndicatorStrings(
            toolMessages: "Messages des outils",
            recordingHint: "Pendant un enregistrement, l’île fermée affiche la durée avec Pause et Arrêt, sans apparaître dans la vidéo. Les commandes flottantes reviennent quand la place manque.",
            raisePriority: "Augmenter la priorité", lowerPriority: "Réduire la priorité")
        case .it: return NotchIndicatorStrings(
            toolMessages: "Messaggi degli strumenti",
            recordingHint: "Durante una registrazione, l’isola chiusa mostra il tempo con Pausa e Interrompi e resta fuori dal video. Se non c’è spazio, tornano i controlli mobili.",
            raisePriority: "Aumenta priorità", lowerPriority: "Riduci priorità")
        case .ja: return NotchIndicatorStrings(
            toolMessages: "ツールのメッセージ",
            recordingHint: "収録中は、閉じたアイランドに経過時間と一時停止・停止ボタンが表示され、ビデオには映りません。表示する場所がないときはフローティングコントロールに戻ります。",
            raisePriority: "優先順位を上げる", lowerPriority: "優先順位を下げる")
        case .ko: return NotchIndicatorStrings(
            toolMessages: "도구 메시지",
            recordingHint: "녹화 중에는 닫힌 아일랜드에 시간과 일시 정지, 중지 버튼이 표시되며 비디오에는 나타나지 않습니다. 공간이 부족하면 떠 있는 제어기가 다시 표시됩니다.",
            raisePriority: "우선순위 높이기", lowerPriority: "우선순위 낮추기")
        case .uk: return NotchIndicatorStrings(
            toolMessages: "Повідомлення інструментів",
            recordingHint: "Під час запису закритий острівець показує час і кнопки паузи та зупинки й не потрапляє у відео. Якщо місця немає, повертається плаваюча панель.",
            raisePriority: "Підвищити пріоритет", lowerPriority: "Знизити пріоритет")
        case .zhHans: return NotchIndicatorStrings(
            toolMessages: "工具消息",
            recordingHint: "录制期间，收起的灵动岛会显示时间以及暂停和停止按钮，且不会出现在视频中。空间不足时会恢复悬浮控件。",
            raisePriority: "提高优先级", lowerPriority: "降低优先级")
        case .zhTW: return NotchIndicatorStrings(
            toolMessages: "工具訊息",
            recordingHint: "錄製期間，收合的動態島會顯示時間以及暫停和停止按鈕，且不會出現在影片中。空間不足時會恢復浮動控制項。",
            raisePriority: "提高優先順序", lowerPriority: "降低優先順序")
        case .zhHK: return NotchIndicatorStrings(
            toolMessages: "工具訊息",
            recordingHint: "錄製期間，收起的動態島會顯示時間以及暫停和停止按鈕，而且不會出現在影片中。空間不足時會恢復浮動控制項。",
            raisePriority: "提高優先次序", lowerPriority: "降低優先次序")
        }
    }
}
