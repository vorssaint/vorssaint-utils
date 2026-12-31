// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct WindowPreviewExclusionStrings {
    let dockAppScopeCaption: String
    let sectionTitle: String
    let listTitle: String
    let addButton: String
    let removeButton: String
    let caption: String
    let hideDockPreviewHint: String

    /// The pause list never hides a preview. The picker that does sits further
    /// up the Dock page, so the caption there says where to find it.
    func pauseCaption(for key: String, dockPreviewEnabled: Bool) -> String {
        guard key == DefaultsKey.windowPreviewExcludedApps, dockPreviewEnabled else { return caption }
        return "\(caption)\n\(hideDockPreviewHint)"
    }
}

extension FeatureStrings {
    static func windowPreviewExclusions(_ language: AppLanguage) -> WindowPreviewExclusionStrings {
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

extension WindowPreviewExclusionStrings {
    static let enUS = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "This list controls which Dock icons show window previews on hover.",
        sectionTitle: "Window thumbnails",
        listTitle: "Pause in these apps",
        addButton: "Add an app…",
        removeButton: "Remove",
        caption: "Window thumbnails stop while one of these apps is in front.",
        hideDockPreviewHint: "To hide an app’s Dock preview, use “Applications” above."
    )

    static let nl = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Deze lijst bepaalt bij welke Dock-symbolen je een venstervoorvertoning ziet als je de aanwijzer erop plaatst.",
        sectionTitle: "Vensterminiaturen",
        listTitle: "Pauzeer in deze apps",
        addButton: "Voeg een app toe…",
        removeButton: "Verwijder",
        caption: "Vensterminiaturen stoppen zolang een van deze apps vooraan staat.",
        hideDockPreviewHint: "Gebruik ‘Apps’ hierboven om de voorvertoning van een app in het Dock te verbergen."
    )

    static let ptBR = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Esta lista define quais ícones do Dock mostram prévias das janelas ao passar o mouse.",
        sectionTitle: "Miniaturas das janelas",
        listTitle: "Pausar nestes apps",
        addButton: "Adicionar app…",
        removeButton: "Remover",
        caption: "As miniaturas das janelas param enquanto um destes apps está na frente.",
        hideDockPreviewHint: "Para ocultar a prévia de um app no Dock, use “Aplicativos” acima."
    )

    static let tr = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Bu liste, imleci üzerine getirdiğinizde hangi Dock simgelerinin pencere önizlemelerini göstereceğini belirler.",
        sectionTitle: "Pencere küçük resimleri",
        listTitle: "Bu uygulamalarda duraklat",
        addButton: "Uygulama ekle…",
        removeButton: "Kaldır",
        caption: "Bu uygulamalardan biri öndeyken pencere küçük resimleri duraklar.",
        hideDockPreviewHint: "Bir uygulamanın Dock’taki önizlemesini gizlemek için yukarıdaki “Uygulamalar” ayarını kullanın."
    )

    static let ru = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Этот список определяет, при наведении на какие значки в Dock показывается предпросмотр окон.",
        sectionTitle: "Миниатюры окон",
        listTitle: "Приостанавливать в этих приложениях",
        addButton: "Добавить приложение…",
        removeButton: "Удалить",
        caption: "Миниатюры окон не обновляются, пока одно из этих приложений на переднем плане.",
        hideDockPreviewHint: "Чтобы скрыть предпросмотр приложения в Dock, используйте настройку «Приложения» выше."
    )

    static let es = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Esta lista determina qué iconos del Dock muestran vistas previas de las ventanas al pasar el puntero.",
        sectionTitle: "Miniaturas de ventanas",
        listTitle: "Pausar en estas apps",
        addButton: "Añadir app…",
        removeButton: "Quitar",
        caption: "Las miniaturas de las ventanas se detienen mientras una de estas apps está en primer plano.",
        hideDockPreviewHint: "Para ocultar la vista previa de una app en el Dock, usa “Aplicaciones” más arriba."
    )

    static let ca = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Aquesta llista determina quines icones del Dock mostren una previsualització de les finestres quan hi passes el punter.",
        sectionTitle: "Miniatures de finestres",
        listTitle: "Pausa en aquestes apps",
        addButton: "Afegeix una app…",
        removeButton: "Elimina",
        caption: "Les miniatures de finestres s’aturen mentre una d’aquestes apps està en primer pla.",
        hideDockPreviewHint: "Per ocultar la previsualització d’una app al Dock, fes servir “Apps” més amunt."
    )

    static let sk = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Tento zoznam určuje, pri ktorých ikonách v Docku sa po prejdení kurzorom zobrazia náhľady okien.",
        sectionTitle: "Miniatúry okien",
        listTitle: "Pozastaviť v týchto aplikáciách",
        addButton: "Pridať aplikáciu…",
        removeButton: "Odstrániť",
        caption: "Miniatúry okien sa zastavia, kým je jedna z týchto aplikácií v popredí.",
        hideDockPreviewHint: "Ak chcete skryť náhľad aplikácie v Docku, použite nastavenie „Aplikácie“ vyššie."
    )

    static let cs = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Tento seznam určuje, u kterých ikon v Docku se po najetí ukazatelem zobrazí náhledy oken.",
        sectionTitle: "Miniatury oken",
        listTitle: "Pozastavit v těchto aplikacích",
        addButton: "Přidat aplikaci…",
        removeButton: "Odstranit",
        caption: "Miniatury oken se zastaví, dokud je jedna z těchto aplikací v popředí.",
        hideDockPreviewHint: "Chcete-li skrýt náhled aplikace v Docku, použijte nastavení „Aplikace“ výše."
    )

    static let de = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Diese Liste legt fest, bei welchen Dock-Symbolen die Fenstervorschau erscheint, wenn der Zeiger darüber liegt.",
        sectionTitle: "Fenstervorschauen",
        listTitle: "In diesen Apps pausieren",
        addButton: "App hinzufügen…",
        removeButton: "Entfernen",
        caption: "Fenstervorschauen pausieren, solange eine dieser Apps im Vordergrund ist.",
        hideDockPreviewHint: "Um die Vorschau einer App im Dock auszublenden, verwende oben „Programme“."
    )

    static let fr = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Cette liste détermine les icônes du Dock qui affichent un aperçu des fenêtres au survol.",
        sectionTitle: "Aperçus des fenêtres",
        listTitle: "Mettre en pause dans ces apps",
        addButton: "Ajouter une app…",
        removeButton: "Retirer",
        caption: "Les aperçus des fenêtres s’arrêtent tant que l’une de ces apps est au premier plan.",
        hideDockPreviewHint: "Pour masquer l’aperçu d’une app dans le Dock, utilisez «\u{00A0}Applications\u{00A0}» ci-dessus."
    )

    static let it = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Questo elenco determina quali icone del Dock mostrano le anteprime delle finestre al passaggio del puntatore.",
        sectionTitle: "Anteprime delle finestre",
        listTitle: "Metti in pausa in queste app",
        addButton: "Aggiungi app…",
        removeButton: "Rimuovi",
        caption: "Le anteprime delle finestre si fermano quando una di queste app è in primo piano.",
        hideDockPreviewHint: "Per nascondere l’anteprima di un’app nel Dock, usa “Applicazioni” qui sopra."
    )

    static let ja = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Dockでポインタを合わせたときにウインドウのプレビューを表示するアイコンを、このリストで指定します。",
        sectionTitle: "ウインドウのサムネイル",
        listTitle: "これらのAppで一時停止",
        addButton: "Appを追加…",
        removeButton: "削除",
        caption: "これらのAppが前面にある間は、ウインドウのサムネイルを更新しません。",
        hideDockPreviewHint: "DockでAppのプレビューを非表示にするには、上の「対象アプリケーション」を使用してください。"
    )

    static let ko = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "이 목록에서 포인터를 올리면 윈도우 미리보기를 표시할 Dock 아이콘을 지정합니다.",
        sectionTitle: "창 미리보기",
        listTitle: "이 앱에서 일시 정지",
        addButton: "앱 추가…",
        removeButton: "제거",
        caption: "이 앱 중 하나가 앞에 있는 동안에는 창 미리보기가 멈춥니다.",
        hideDockPreviewHint: "Dock에서 앱의 미리보기를 숨기려면 위의 “응용 프로그램”을 사용하세요."
    )

    static let zhHans = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表仅影响指针悬停在程序坞图标上时显示的窗口预览。",
        sectionTitle: "窗口缩略图",
        listTitle: "在这些 App 中暂停",
        addButton: "添加 App…",
        removeButton: "移除",
        caption: "当这些 App 之一位于前台时，窗口缩略图会暂停更新。",
        hideDockPreviewHint: "若要隐藏某个 App 的程序坞预览，请使用上方的“App”设置。"
    )

    static let zhTW = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表只會影響指標停留在 Dock 圖像上時顯示的視窗預覽。",
        sectionTitle: "視窗縮圖",
        listTitle: "在這些 App 中暫停",
        addButton: "加入 App…",
        removeButton: "移除",
        caption: "當這些 App 之一位於前景時，視窗縮圖會暫停更新。",
        hideDockPreviewHint: "若要隱藏某個 App 的 Dock 預覽，請使用上方的「應用程式」設定。"
    )

    static let zhHK = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "此列表只會影響指標停留在 Dock 圖像上時顯示的視窗預覽。",
        sectionTitle: "視窗縮圖",
        listTitle: "在這些 App 中暫停",
        addButton: "加入 App…",
        removeButton: "移除",
        caption: "當其中一個 App 位於前景時，視窗縮圖會暫停更新。",
        hideDockPreviewHint: "若要隱藏某個 App 的 Dock 預覽，請使用上方的「應用程式」設定。"
    )
    static let uk = WindowPreviewExclusionStrings(
        dockAppScopeCaption: "Цей список визначає, під час наведення на які іконки в Dock з’являється попередній перегляд вікон.",
        sectionTitle: "Мініатюри вікон",
        listTitle: "Пауза в цих програмах",
        addButton: "Додати програму…",
        removeButton: "Видалити",
        caption: "Мініатюри вікон зупиняються, поки одна з цих програм на передньому плані.",
        hideDockPreviewHint: "Щоб приховати попередній перегляд програми в Dock, скористайтеся налаштуванням «Програми» вище."
    )
}
