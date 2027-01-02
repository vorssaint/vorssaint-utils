// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Text for what the island takes over from floating panels.
struct NotchIndicatorStrings {
    let toolMessages: String
    let recordingHint: String
    let raisePriority: String
    let lowerPriority: String
    let quitPrompt: String
    let cutPaste: String
    let appInstall: String
    let popupHint: String
    let cutOne: String
    let cutManyFormat: String // + count
}

extension FeatureStrings {
    static func notchIndicators(_ language: AppLanguage) -> NotchIndicatorStrings {
        switch language {
        case .enUS: return NotchIndicatorStrings(
            toolMessages: "Tool messages",
            recordingHint: "During a recording, the closed island shows the time with Pause and Stop, and stays out of the video. The floating controls return whenever the island has no room for them.",
            raisePriority: "Raise priority", lowerPriority: "Lower priority",
            quitPrompt: "Quit confirmation", cutPaste: "Cut and paste", appInstall: "App installs",
            popupHint: "These replace their floating panels when the closed island has room for the words. File moves in progress keep their panel. To cancel a cut from the island, copy something else.",
            cutOne: "1 item cut, ⌘V to move", cutManyFormat: "%d items cut, ⌘V to move")
        case .nl: return NotchIndicatorStrings(
            toolMessages: "Hulpmiddelmeldingen",
            recordingHint: "Tijdens een opname toont het gesloten eiland de tijd met knoppen om te pauzeren en te stoppen. Het eiland komt niet in de video. Als er geen ruimte is, komt de zwevende bediening terug.",
            raisePriority: "Verhoog prioriteit", lowerPriority: "Verlaag prioriteit",
            quitPrompt: "Stopbevestiging", cutPaste: "Knippen en plakken", appInstall: "App-installaties",
            popupHint: "Deze vervangen hun zwevende panelen als het gesloten eiland ruimte heeft voor de tekst. Lopende bestandsverplaatsingen houden hun paneel. Kopieer iets anders om knippen te annuleren.",
            cutOne: "1 onderdeel geknipt, ⌘V", cutManyFormat: "%d onderdelen geknipt, ⌘V")
        case .ptBR: return NotchIndicatorStrings(
            toolMessages: "Mensagens das ferramentas",
            recordingHint: "Durante uma gravação, a ilha fechada mostra o tempo com Pausar e Parar e fica fora do vídeo. Os controles flutuantes voltam quando não há espaço na ilha.",
            raisePriority: "Aumentar prioridade", lowerPriority: "Diminuir prioridade",
            quitPrompt: "Confirmação de encerramento", cutPaste: "Recortar e colar", appInstall: "Instalações de apps",
            popupHint: "Substituem os painéis flutuantes quando a ilha fechada tem espaço para o texto. Movimentações em andamento mantêm o painel. Para cancelar o recorte, copie outra coisa.",
            cutOne: "1 item recortado, ⌘V", cutManyFormat: "%d itens recortados, ⌘V")
        case .tr: return NotchIndicatorStrings(
            toolMessages: "Araç mesajları",
            recordingHint: "Kayıt sırasında kapalı ada, süreyi Duraklat ve Durdur düğmeleriyle gösterir ve videoda yer almaz. Adada yer olmadığında kayan denetimler geri gelir.",
            raisePriority: "Önceliği artır", lowerPriority: "Önceliği azalt",
            quitPrompt: "Çıkış onayı", cutPaste: "Kes ve yapıştır", appInstall: "Uygulama yüklemeleri",
            popupHint: "Kapalı adada metne yer olduğunda kayan panellerin yerini alır. Süren dosya taşımaları panelinde kalır. Kesmeyi iptal etmek için başka bir şey kopyalayın.",
            cutOne: "1 öğe kesildi, ⌘V ile taşı", cutManyFormat: "%d öğe kesildi, ⌘V ile taşı")
        case .ru: return NotchIndicatorStrings(
            toolMessages: "Сообщения инструментов",
            recordingHint: "Во время записи закрытый остров показывает время и кнопки паузы и остановки и не попадает в видео. Если места на острове нет, возвращается плавающая панель.",
            raisePriority: "Повысить приоритет", lowerPriority: "Понизить приоритет",
            quitPrompt: "Подтверждение выхода", cutPaste: "Вырезать и вставить", appInstall: "Установка программ",
            popupHint: "Заменяют плавающие панели, когда в закрытом острове хватает места для текста. Перемещение файлов остаётся на своей панели. Чтобы отменить вырезание, скопируйте что-нибудь другое.",
            cutOne: "Вырезан 1 объект, ⌘V", cutManyFormat: "Вырезано объектов: %d, ⌘V")
        case .es: return NotchIndicatorStrings(
            toolMessages: "Mensajes de herramientas",
            recordingHint: "Durante una grabación, la isla cerrada muestra el tiempo con Pausar y Detener, y no aparece en el vídeo. Los controles flotantes vuelven cuando no caben en la isla.",
            raisePriority: "Subir prioridad", lowerPriority: "Bajar prioridad",
            quitPrompt: "Confirmación de salida", cutPaste: "Cortar y pegar", appInstall: "Instalación de apps",
            popupHint: "Sustituyen a sus paneles flotantes cuando la isla cerrada tiene sitio para el texto. Los archivos que se están moviendo conservan su panel. Para cancelar el corte, copia otra cosa.",
            cutOne: "1 ítem cortado, ⌘V", cutManyFormat: "%d ítems cortados, ⌘V")
        case .ca: return NotchIndicatorStrings(
            toolMessages: "Missatges de les eines",
            recordingHint: "Durant un enregistrament, la Dynamic Island tancada mostra el temps amb els botons de pausa i aturada, i no surt al vídeo. Els controls flotants tornen quan no hi ha espai.",
            raisePriority: "Augmenta la prioritat", lowerPriority: "Redueix la prioritat",
            quitPrompt: "Confirmació de sortida", cutPaste: "Retallar i enganxar", appInstall: "Instal·lacions d’apps",
            popupHint: "Substitueixen els panells flotants quan l’illa tancada té lloc per al text. Els moviments en curs mantenen el panell. Per cancel·lar el retall, copia una altra cosa.",
            cutOne: "1 element retallat, ⌘V", cutManyFormat: "%d elements retallats, ⌘V")
        case .sk: return NotchIndicatorStrings(
            toolMessages: "Správy nástrojov",
            recordingHint: "Počas nahrávania zatvorený ostrov ukazuje čas s tlačidlami na pozastavenie a zastavenie a vo videu sa nezobrazí. Ak na ostrove nie je miesto, vrátia sa plávajúce ovládače.",
            raisePriority: "Zvýšiť prioritu", lowerPriority: "Znížiť prioritu",
            quitPrompt: "Potvrdenie ukončenia", cutPaste: "Vystrihnúť a vložiť", appInstall: "Inštalácie aplikácií",
            popupHint: "Nahradia plávajúce panely, keď je na zatvorenom ostrove miesto na text. Prebiehajúci presun súborov si panel ponechá. Vystrihnutie zrušíte skopírovaním niečoho iného.",
            cutOne: "1 položka vystrihnutá, ⌘V", cutManyFormat: "Vystrihnuté položky: %d, ⌘V")
        case .cs: return NotchIndicatorStrings(
            toolMessages: "Zprávy nástrojů",
            recordingHint: "Během nahrávání zavřený ostrov ukazuje čas s tlačítky pro pozastavení a zastavení a ve videu se nezobrazí. Když na ostrově není místo, vrátí se plovoucí ovládání.",
            raisePriority: "Zvýšit prioritu", lowerPriority: "Snížit prioritu",
            quitPrompt: "Potvrzení ukončení", cutPaste: "Vyjmout a vložit", appInstall: "Instalace aplikací",
            popupHint: "Nahradí plovoucí panely, když je na zavřeném ostrově místo na text. Probíhající přesun souborů si panel ponechá. Vyjmutí zrušíte zkopírováním něčeho jiného.",
            cutOne: "1 položka vyjmuta, ⌘V", cutManyFormat: "Vyjmuté položky: %d, ⌘V")
        case .de: return NotchIndicatorStrings(
            toolMessages: "Werkzeugmeldungen",
            recordingHint: "Während einer Aufnahme zeigt die geschlossene Insel die Zeit mit Pause und Stopp und bleibt außerhalb des Videos. Ist kein Platz, erscheinen wieder die schwebenden Steuerelemente.",
            raisePriority: "Priorität erhöhen", lowerPriority: "Priorität verringern",
            quitPrompt: "Beenden-Bestätigung", cutPaste: "Ausschneiden und Einsetzen", appInstall: "App-Installationen",
            popupHint: "Ersetzt die schwebenden Fenster, wenn die geschlossene Insel Platz für den Text hat. Laufende Verschiebungen behalten ihr Fenster. Zum Abbrechen des Ausschneidens etwas anderes kopieren.",
            cutOne: "1 Objekt ausgeschnitten, ⌘V", cutManyFormat: "%d Objekte ausgeschnitten, ⌘V")
        case .fr: return NotchIndicatorStrings(
            toolMessages: "Messages des outils",
            recordingHint: "Pendant un enregistrement, l’île fermée affiche la durée avec Pause et Arrêt, sans apparaître dans la vidéo. Les commandes flottantes reviennent quand la place manque.",
            raisePriority: "Augmenter la priorité", lowerPriority: "Réduire la priorité",
            quitPrompt: "Confirmation avant de quitter", cutPaste: "Couper et coller", appInstall: "Installations d’apps",
            popupHint: "Remplacent les panneaux flottants quand l’île fermée a la place pour le texte. Les déplacements en cours gardent leur panneau. Pour annuler la coupe, copiez autre chose.",
            cutOne: "1 élément coupé, ⌘V", cutManyFormat: "%d éléments coupés, ⌘V")
        case .it: return NotchIndicatorStrings(
            toolMessages: "Messaggi degli strumenti",
            recordingHint: "Durante una registrazione, l’isola chiusa mostra il tempo con Pausa e Interrompi e resta fuori dal video. Se non c’è spazio, tornano i controlli mobili.",
            raisePriority: "Aumenta priorità", lowerPriority: "Riduci priorità",
            quitPrompt: "Conferma di uscita", cutPaste: "Taglia e incolla", appInstall: "Installazioni di app",
            popupHint: "Sostituiscono i pannelli mobili quando l’isola chiusa ha spazio per il testo. Gli spostamenti in corso mantengono il pannello. Per annullare il taglio, copia qualcos’altro.",
            cutOne: "1 elemento tagliato, ⌘V", cutManyFormat: "%d elementi tagliati, ⌘V")
        case .ja: return NotchIndicatorStrings(
            toolMessages: "ツールのメッセージ",
            recordingHint: "収録中は、閉じたアイランドに経過時間と一時停止・停止ボタンが表示され、ビデオには映りません。表示する場所がないときはフローティングコントロールに戻ります。",
            raisePriority: "優先順位を上げる", lowerPriority: "優先順位を下げる",
            quitPrompt: "終了の確認", cutPaste: "カットとペースト", appInstall: "アプリのインストール",
            popupHint: "閉じたアイランドに文字が収まる場合、フローティングパネルの代わりに表示します。移動中のファイルは引き続きパネルに表示します。カットを取り消すには、ほかのものをコピーします。",
            cutOne: "1項目をカット、⌘Vで移動", cutManyFormat: "%d項目をカット、⌘Vで移動")
        case .ko: return NotchIndicatorStrings(
            toolMessages: "도구 메시지",
            recordingHint: "녹화 중에는 닫힌 아일랜드에 시간과 일시 정지, 중지 버튼이 표시되며 비디오에는 나타나지 않습니다. 공간이 부족하면 떠 있는 제어기가 다시 표시됩니다.",
            raisePriority: "우선순위 높이기", lowerPriority: "우선순위 낮추기",
            quitPrompt: "종료 확인", cutPaste: "잘라내기와 붙여넣기", appInstall: "앱 설치",
            popupHint: "닫힌 아일랜드에 글이 들어갈 공간이 있으면 떠 있는 패널을 대신합니다. 진행 중인 파일 이동은 패널에 남습니다. 잘라내기를 취소하려면 다른 것을 복사하세요.",
            cutOne: "1개 잘라냄, ⌘V로 이동", cutManyFormat: "%d개 잘라냄, ⌘V로 이동")
        case .uk: return NotchIndicatorStrings(
            toolMessages: "Повідомлення інструментів",
            recordingHint: "Під час запису закритий острівець показує час і кнопки паузи та зупинки й не потрапляє у відео. Якщо місця немає, повертається плаваюча панель.",
            raisePriority: "Підвищити пріоритет", lowerPriority: "Знизити пріоритет",
            quitPrompt: "Підтвердження виходу", cutPaste: "Вирізати й вставити", appInstall: "Встановлення програм",
            popupHint: "Замінюють плаваючі панелі, коли в закритому острівці є місце для тексту. Переміщення файлів, що триває, лишається на панелі. Щоб скасувати вирізання, скопіюйте щось інше.",
            cutOne: "Вирізано 1 об’єкт, ⌘V", cutManyFormat: "Вирізано об’єктів: %d, ⌘V")
        case .zhHans: return NotchIndicatorStrings(
            toolMessages: "工具消息",
            recordingHint: "录制期间，收起的灵动岛会显示时间以及暂停和停止按钮，且不会出现在视频中。空间不足时会恢复悬浮控件。",
            raisePriority: "提高优先级", lowerPriority: "降低优先级",
            quitPrompt: "退出确认", cutPaste: "剪切与粘贴", appInstall: "App 安装",
            popupHint: "当收起的灵动岛放得下文字时，代替各自的浮动面板。正在进行的文件移动仍显示面板。要取消剪切，请复制其他内容。",
            cutOne: "已剪切 1 项，按 ⌘V 移动", cutManyFormat: "已剪切 %d 项，按 ⌘V 移动")
        case .zhTW: return NotchIndicatorStrings(
            toolMessages: "工具訊息",
            recordingHint: "錄製期間，收合的動態島會顯示時間以及暫停和停止按鈕，且不會出現在影片中。空間不足時會恢復浮動控制項。",
            raisePriority: "提高優先順序", lowerPriority: "降低優先順序",
            quitPrompt: "結束確認", cutPaste: "剪下與貼上", appInstall: "App 安裝",
            popupHint: "當收合的動態島放得下文字時，取代各自的浮動面板。進行中的檔案搬移仍顯示面板。若要取消剪下，請拷貝其他內容。",
            cutOne: "已剪下 1 個項目，按 ⌘V 搬移", cutManyFormat: "已剪下 %d 個項目，按 ⌘V 搬移")
        case .zhHK: return NotchIndicatorStrings(
            toolMessages: "工具訊息",
            recordingHint: "錄製期間，收起的動態島會顯示時間以及暫停和停止按鈕，而且不會出現在影片中。空間不足時會恢復浮動控制項。",
            raisePriority: "提高優先次序", lowerPriority: "降低優先次序",
            quitPrompt: "結束確認", cutPaste: "剪下與貼上", appInstall: "App 安裝",
            popupHint: "當收起的動態島放得下文字時，取代各自的浮動面板。進行中的檔案搬移仍顯示面板。如要取消剪下，請複製其他內容。",
            cutOne: "已剪下 1 個項目，按 ⌘V 移動", cutManyFormat: "已剪下 %d 個項目，按 ⌘V 移動")
        }
    }
}
