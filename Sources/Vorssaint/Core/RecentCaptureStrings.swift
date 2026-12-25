// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct RecentCaptureStrings {
    let title: String
    let empty: String
    let screenshot: String
    let recording: String
    let restore: String
    let open: String
    let remove: String
    let clear: String
    let dragFailed: String
}

extension FeatureStrings {
    static func recentCaptures(_ language: AppLanguage) -> RecentCaptureStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
        case .sk: return .sk
        case .cs: return .cs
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

extension RecentCaptureStrings {
    static let enUS = RecentCaptureStrings(
        title: "Recent captures",
        empty: "Take a screenshot or save a recording to find it here.",
        screenshot: "Screenshot",
        recording: "Recording",
        restore: "Restore",
        open: "Open",
        remove: "Remove from history",
        clear: "Clear history",
        dragFailed: "A file is unavailable. Drag canceled."
    )

    static let nl = RecentCaptureStrings(
        title: "Recente opnamen",
        empty: "Maak een schermafbeelding of bewaar een opname om deze hier te vinden.",
        screenshot: "Schermafbeelding",
        recording: "Opname",
        restore: "Herstel",
        open: "Open",
        remove: "Verwijder uit geschiedenis",
        clear: "Wis geschiedenis",
        dragFailed: "Een bestand is niet beschikbaar. Slepen geannuleerd."
    )

    static let ptBR = RecentCaptureStrings(
        title: "Capturas recentes",
        empty: "Faça uma captura de tela ou salve uma gravação para encontrá-la aqui.",
        screenshot: "Captura de tela",
        recording: "Gravação",
        restore: "Restaurar",
        open: "Abrir",
        remove: "Remover do histórico",
        clear: "Limpar histórico",
        dragFailed: "Um arquivo está indisponível. Arraste cancelado."
    )

    static let tr = RecentCaptureStrings(
        title: "Son yakalamalar",
        empty: "Burada görmek için ekran görüntüsü alın veya bir kayıt kaydedin.",
        screenshot: "Ekran görüntüsü",
        recording: "Kayıt",
        restore: "Geri getir",
        open: "Aç",
        remove: "Geçmişten kaldır",
        clear: "Geçmişi temizle",
        dragFailed: "Bir dosya kullanılamıyor. Sürükleme iptal edildi."
    )

    static let ru = RecentCaptureStrings(
        title: "Недавние снимки",
        empty: "Сделайте снимок экрана или сохраните запись, чтобы увидеть её здесь.",
        screenshot: "Снимок экрана",
        recording: "Запись",
        restore: "Вернуть",
        open: "Открыть",
        remove: "Удалить из истории",
        clear: "Очистить историю",
        dragFailed: "Файл недоступен. Перетаскивание отменено."
    )

    static let es = RecentCaptureStrings(
        title: "Capturas recientes",
        empty: "Haz una captura o guarda una grabación para verla aquí.",
        screenshot: "Captura de pantalla",
        recording: "Grabación",
        restore: "Restaurar",
        open: "Abrir",
        remove: "Quitar del historial",
        clear: "Borrar historial",
        dragFailed: "Hay un archivo no disponible. Se canceló el arrastre."
    )

    static let ca = RecentCaptureStrings(
        title: "Captures recents",
        empty: "Fes una captura de pantalla o desa una gravació per trobar-la aquí.",
        screenshot: "Captura de pantalla",
        recording: "Gravació",
        restore: "Restaura",
        open: "Obre",
        remove: "Elimina de l’historial",
        clear: "Esborra l’historial",
        dragFailed: "Un arxiu no està disponible. S’ha cancel·lat l’arrossegament."
    )

    static let sk = RecentCaptureStrings(
        title: "Nedávne zábery",
        empty: "Vytvorte snímku obrazovky alebo uložte nahrávku a nájdete ju tu.",
        screenshot: "Snímka obrazovky",
        recording: "Nahrávka",
        restore: "Obnoviť",
        open: "Otvoriť",
        remove: "Odstrániť z histórie",
        clear: "Vymazať históriu",
        dragFailed: "Súbor nie je dostupný. Presúvanie bolo zrušené."
    )

    static let cs = RecentCaptureStrings(
        title: "Nedávné záběry",
        empty: "Pořiďte snímek obrazovky nebo uložte nahrávku a najdete ji zde.",
        screenshot: "Snímek obrazovky",
        recording: "Nahrávka",
        restore: "Obnovit",
        open: "Otevřít",
        remove: "Odstranit z historie",
        clear: "Smazat historii",
        dragFailed: "Soubor není dostupný. Přetažení bylo zrušeno."
    )

    static let de = RecentCaptureStrings(
        title: "Letzte Aufnahmen",
        empty: "Erstelle ein Bildschirmfoto oder speichere eine Aufnahme, um sie hier zu sehen.",
        screenshot: "Bildschirmfoto",
        recording: "Aufnahme",
        restore: "Wiederherstellen",
        open: "Öffnen",
        remove: "Aus Verlauf entfernen",
        clear: "Verlauf löschen",
        dragFailed: "Eine Datei ist nicht verfügbar. Ziehen abgebrochen."
    )

    static let fr = RecentCaptureStrings(
        title: "Captures récentes",
        empty: "Prenez une capture ou enregistrez une vidéo pour la retrouver ici.",
        screenshot: "Capture d’écran",
        recording: "Enregistrement",
        restore: "Restaurer",
        open: "Ouvrir",
        remove: "Retirer de l’historique",
        clear: "Effacer l’historique",
        dragFailed: "Un fichier est indisponible. Glissement annulé."
    )

    static let it = RecentCaptureStrings(
        title: "Catture recenti",
        empty: "Cattura una schermata o salva una registrazione per trovarla qui.",
        screenshot: "Schermata",
        recording: "Registrazione",
        restore: "Ripristina",
        open: "Apri",
        remove: "Rimuovi dalla cronologia",
        clear: "Cancella cronologia",
        dragFailed: "Un file non è disponibile. Trascinamento annullato."
    )

    static let ja = RecentCaptureStrings(
        title: "最近のキャプチャ",
        empty: "スクリーンショットを撮るか録画を保存すると、ここに表示されます。",
        screenshot: "スクリーンショット",
        recording: "録画",
        restore: "復元",
        open: "開く",
        remove: "履歴から削除",
        clear: "履歴を消去",
        dragFailed: "利用できないファイルがあるため、ドラッグを中止しました。"
    )

    static let ko = RecentCaptureStrings(
        title: "최근 캡처",
        empty: "스크린샷을 찍거나 녹화를 저장하면 여기에 표시됩니다.",
        screenshot: "스크린샷",
        recording: "녹화",
        restore: "복원",
        open: "열기",
        remove: "기록에서 제거",
        clear: "기록 지우기",
        dragFailed: "사용할 수 없는 파일이 있어 드래그를 취소했습니다."
    )

    static let zhHans = RecentCaptureStrings(
        title: "最近捕捉",
        empty: "截取屏幕或存储录屏后，就会显示在这里。",
        screenshot: "截图",
        recording: "录屏",
        restore: "恢复",
        open: "打开",
        remove: "从历史记录中移除",
        clear: "清除历史记录",
        dragFailed: "部分文件不可用，已取消拖拽"
    )

    static let zhTW = RecentCaptureStrings(
        title: "最近擷取",
        empty: "截取畫面或儲存螢幕錄影後，就會顯示在這裡。",
        screenshot: "截圖",
        recording: "螢幕錄影",
        restore: "回復",
        open: "開啟",
        remove: "從記錄中移除",
        clear: "清除記錄",
        dragFailed: "有檔案無法使用，已取消拖移"
    )

    static let zhHK = RecentCaptureStrings(
        title: "最近擷取",
        empty: "截取畫面或儲存螢幕錄影後，就會顯示喺呢度。",
        screenshot: "截圖",
        recording: "螢幕錄影",
        restore: "還原",
        open: "開啟",
        remove: "從記錄移除",
        clear: "清除記錄",
        dragFailed: "有檔案無法使用，已取消拖移"
    )
    static let uk = RecentCaptureStrings(
        title: "Недавні знімки",
        empty: "Зробіть знімок екрана або збережіть запис, щоб знайти його тут.",
        screenshot: "Знімок екрана",
        recording: "Запис",
        restore: "Відновити",
        open: "Відкрити",
        remove: "Видалити з історії",
        clear: "Очистити історію",
        dragFailed: "Файл недоступний. Перетягування скасовано."
    )
}
