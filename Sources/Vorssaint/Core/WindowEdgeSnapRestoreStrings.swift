// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct WindowEdgeSnapRestoreStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowEdgeSnapRestoreStrings {
        switch language {
        case .enUS: return .init(title: "Restore size when dragging a snapped window away", caption: "Drag a snapped window away to restore its pre-snap size. The pointer stays at the same relative spot on the window. Apps listed under Ignore apps are skipped.")
        case .nl: return .init(title: "Herstel grootte bij wegslepen van een uitgelijnd venster", caption: "Sleep een uitgelijnd venster weg om de grootte van vóór het uitlijnen te herstellen. De aanwijzer blijft op dezelfde relatieve plek in het venster. Apps in de lijst ‘Negeer apps’ worden overgeslagen.")
        case .ptBR: return .init(title: "Restaurar o tamanho ao arrastar uma janela encaixada", caption: "Arraste uma janela encaixada para fora do lugar para restaurar o tamanho anterior ao encaixe. O ponteiro mantém a mesma posição relativa na janela. Apps listados em Ignorar apps são ignorados.")
        case .tr: return .init(title: "Yerleştirilmiş pencere sürüklenince boyutu geri yükle", caption: "Yerleştirilmiş bir pencereyi yerinden sürüklediğinizde pencere önceki boyutuna döner. İmlecin pencereye göre konumu değişmez. Yoksayılacak uygulamalar bölümündeki uygulamalar atlanır.")
        case .ru: return .init(title: "Возвращать размер при вытягивании привязанного окна", caption: "Вытяните привязанное окно с его места, чтобы вернуть размер до привязки. Положение указателя относительно окна не меняется. Приложения из раздела «Игнорируемые приложения» пропускаются.")
        case .es: return .init(title: "Restaurar el tamaño al arrastrar una ventana ajustada", caption: "Arrastra una ventana ajustada fuera de su sitio para recuperar el tamaño anterior al ajuste. El puntero mantiene la misma posición relativa en la ventana. Se omiten las apps de la lista Ignorar apps.")
        case .sk: return .init(title: "Obnoviť veľkosť pri odtiahnutí pritiahnutého okna", caption: "Odtiahnutím pritiahnutého okna obnovíte jeho veľkosť spred pritiahnutia. Ukazovateľ zostane na rovnakom mieste vzhľadom na okno. Aplikácie v sekcii Ignorované aplikácie sa preskakujú.")
        case .cs: return .init(title: "Obnovit velikost při odtažení přichyceného okna", caption: "Odtažením přichyceného okna obnovíte jeho velikost před přichycením. Ukazatel zůstane na stejném místě vzhledem k oknu. Aplikace v sekci Ignorované aplikace se přeskakují.")
        case .de: return .init(title: "Größe beim Wegziehen eines eingerasteten Fensters wiederherstellen", caption: "Zieh ein eingerastetes Fenster weg, um seine Größe von vor dem Einrasten wiederherzustellen. Die Position des Zeigers relativ zum Fenster bleibt gleich. Apps unter „Apps ignorieren“ bleiben außen vor.")
        case .fr: return .init(title: "Restaurer la taille en éloignant une fenêtre ancrée", caption: "Faites glisser une fenêtre ancrée hors de sa place pour retrouver sa taille d’avant l’ancrage. Le pointeur garde la même position relative dans la fenêtre. Les apps de la liste « Apps à ignorer » sont exclues.")
        case .it: return .init(title: "Ripristina la dimensione trascinando via una finestra allineata", caption: "Trascina via una finestra allineata per ripristinare la dimensione che aveva prima dell’allineamento. Il puntatore mantiene la stessa posizione relativa nella finestra. Le app nell’elenco «Ignora app» vengono saltate.")
        case .ja: return .init(title: "スナップしたウインドウを引き離すと元のサイズに戻す", caption: "スナップしたウインドウをドラッグして引き離すと、スナップ前のサイズに戻ります。ウインドウに対するポインタの位置は変わりません。「無視するApp」に入っているAppは対象外です。")
        case .ko: return .init(title: "맞춘 윈도우를 끌어내면 원래 크기로 복원", caption: "맞춰진 윈도우를 끌어내면 맞추기 전의 크기로 돌아갑니다. 윈도우를 기준으로 포인터의 위치는 그대로 유지됩니다. 무시할 앱에 있는 앱은 건너뜁니다.")
        case .zhHans: return .init(title: "拖离贴靠的窗口时恢复原来大小", caption: "拖离贴靠的窗口即可恢复贴靠前的大小。指针相对于窗口的位置保持不变。“忽略的 App”中的 App 不受影响。")
        case .zhTW: return .init(title: "拖離貼齊的視窗時還原原本大小", caption: "拖離貼齊的視窗即可還原貼齊前的大小。指標相對於視窗的位置保持不變。「忽略的 App」中的 App 不受影響。")
        case .zhHK: return .init(title: "拖離貼齊的視窗時還原原本大小", caption: "拖離貼齊的視窗即可還原貼齊前的大小。指標相對於視窗的位置保持不變。「忽略的 App」中的 App 不受影響。")
        case .uk: return .init(title: "Повертати розмір, коли витягуєте прикріплене вікно", caption: "Витягніть прикріплене вікно з його місця, щоб повернути розмір до прикріплення. Положення вказівника відносно вікна не змінюється. Програми з розділу «Ігноровані програми» пропускаються.")
        case .ca: return .init(title: "Restaura la mida en arrossegar una finestra ancorada", caption: "Arrossega una finestra ancorada fora del seu lloc per recuperar la mida anterior a l’ancoratge. El punter manté la mateixa posició relativa dins de la finestra. No s’aplica a les apps de la llista “Apps ignorades”.")
        }
    }
}
