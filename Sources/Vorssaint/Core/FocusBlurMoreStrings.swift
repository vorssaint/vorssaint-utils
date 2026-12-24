// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Words for Focus Blur's recent-windows mode and its list of ignored apps.
struct FocusBlurMoreStrings {
    let modeRecentWindows: String
    let recentCountLabel: String
    let ignoredTitle: String
    let ignoredCaption: String
    let addAppButton: String
    let removeButton: String
    let behaviorLabel: String
    let keepInPlace: String
    let hideBlur: String

    static func localized(_ language: AppLanguage) -> FocusBlurMoreStrings {
        switch language {
        case .enUS:
            return .init(
                modeRecentWindows: "Recent windows",
                recentCountLabel: "Windows kept sharp",
                ignoredTitle: "Ignored apps",
                ignoredCaption: "While one of these is in front, Focus Blur stays where it was or hides, as chosen for each app.",
                addAppButton: "Add an app…",
                removeButton: "Remove",
                behaviorLabel: "Behavior",
                keepInPlace: "Keep blur in place",
                hideBlur: "Hide blur")
        case .nl:
            return .init(
                modeRecentWindows: "Recente vensters",
                recentCountLabel: "Aantal vensters dat scherp blijft",
                ignoredTitle: "Genegeerde apps",
                ignoredCaption: "Zolang een van deze apps vooraan staat, blijft Focusvervaging waar die was of wordt die verborgen, zoals per app gekozen.",
                addAppButton: "Voeg een app toe…",
                removeButton: "Verwijder",
                behaviorLabel: "Gedrag",
                keepInPlace: "Laat vervaging staan",
                hideBlur: "Verberg vervaging")
        case .ptBR:
            return .init(
                modeRecentWindows: "Janelas recentes",
                recentCountLabel: "Janelas mantidas nítidas",
                ignoredTitle: "Apps ignorados",
                ignoredCaption: "Enquanto um deles estiver na frente, o Foco com desfoque fica onde estava ou se oculta, conforme escolhido para cada app.",
                addAppButton: "Adicionar app…",
                removeButton: "Remover",
                behaviorLabel: "Comportamento",
                keepInPlace: "Manter o desfoque no lugar",
                hideBlur: "Ocultar desfoque")
        case .tr:
            return .init(
                modeRecentWindows: "Son pencereler",
                recentCountLabel: "Net kalan pencere sayısı",
                ignoredTitle: "Yok sayılan uygulamalar",
                ignoredCaption: "Bunlardan biri öndeyken Odak Bulanıklığı, her uygulama için seçildiği gibi yerinde kalır ya da gizlenir.",
                addAppButton: "Uygulama ekle…",
                removeButton: "Kaldır",
                behaviorLabel: "Davranış",
                keepInPlace: "Bulanıklığı yerinde tut",
                hideBlur: "Bulanıklığı gizle")
        case .ru:
            return .init(
                modeRecentWindows: "Недавние окна",
                recentCountLabel: "Чётких окон",
                ignoredTitle: "Игнорируемые приложения",
                ignoredCaption: "Пока одно из них на переднем плане, размытие остаётся на месте или скрывается, как выбрано для каждого приложения.",
                addAppButton: "Добавить приложение…",
                removeButton: "Удалить",
                behaviorLabel: "Поведение",
                keepInPlace: "Оставить размытие на месте",
                hideBlur: "Скрыть размытие")
        case .es:
            return .init(
                modeRecentWindows: "Ventanas recientes",
                recentCountLabel: "Ventanas que se mantienen nítidas",
                ignoredTitle: "Apps ignoradas",
                ignoredCaption: "Mientras una de ellas esté al frente, el Foco con desenfoque se queda donde estaba o se oculta, según lo elegido para cada app.",
                addAppButton: "Añadir app…",
                removeButton: "Quitar",
                behaviorLabel: "Comportamiento",
                keepInPlace: "Mantener el desenfoque en su sitio",
                hideBlur: "Ocultar desenfoque")
        case .sk:
            return .init(
                modeRecentWindows: "Nedávne okná",
                recentCountLabel: "Počet okien, ktoré ostanú ostré",
                ignoredTitle: "Ignorované aplikácie",
                ignoredCaption: "Kým je jedna z nich vpredu, rozmazanie ostane na mieste alebo sa skryje podľa voľby pre každú aplikáciu.",
                addAppButton: "Pridať aplikáciu…",
                removeButton: "Odstrániť",
                behaviorLabel: "Správanie",
                keepInPlace: "Ponechať rozmazanie na mieste",
                hideBlur: "Skryť rozmazanie")
        case .cs:
            return .init(
                modeRecentWindows: "Nedávná okna",
                recentCountLabel: "Počet oken, která zůstanou ostrá",
                ignoredTitle: "Ignorované aplikace",
                ignoredCaption: "Když je jedna z nich v popředí, rozmazání zůstane na místě, nebo se skryje podle volby u každé aplikace.",
                addAppButton: "Přidat aplikaci…",
                removeButton: "Odstranit",
                behaviorLabel: "Chování",
                keepInPlace: "Ponechat rozmazání na místě",
                hideBlur: "Skrýt rozmazání")
        case .de:
            return .init(
                modeRecentWindows: "Letzte Fenster",
                recentCountLabel: "Scharf bleibende Fenster",
                ignoredTitle: "Ignorierte Apps",
                ignoredCaption: "Solange eine davon vorne ist, bleibt die Fokus-Unschärfe, wo sie war, oder wird ausgeblendet, je nach Wahl für jede App.",
                addAppButton: "App hinzufügen…",
                removeButton: "Entfernen",
                behaviorLabel: "Verhalten",
                keepInPlace: "Unschärfe an Ort und Stelle lassen",
                hideBlur: "Unschärfe ausblenden")
        case .fr:
            return .init(
                modeRecentWindows: "Fenêtres récentes",
                recentCountLabel: "Fenêtres gardées nettes",
                ignoredTitle: "Apps ignorées",
                ignoredCaption: "Tant que l’une d’elles est au premier plan, le flou reste en place ou se masque, selon le choix fait pour chaque app.",
                addAppButton: "Ajouter une app…",
                removeButton: "Retirer",
                behaviorLabel: "Comportement",
                keepInPlace: "Garder le flou en place",
                hideBlur: "Masquer le flou")
        case .it:
            return .init(
                modeRecentWindows: "Finestre recenti",
                recentCountLabel: "Finestre mantenute nitide",
                ignoredTitle: "App ignorate",
                ignoredCaption: "Finché una di queste è in primo piano, la sfocatura resta dov’era o si nasconde, come scelto per ogni app.",
                addAppButton: "Aggiungi app…",
                removeButton: "Rimuovi",
                behaviorLabel: "Comportamento",
                keepInPlace: "Mantieni la sfocatura al suo posto",
                hideBlur: "Nascondi la sfocatura")
        case .ja:
            return .init(
                modeRecentWindows: "最近のウインドウ",
                recentCountLabel: "くっきり残すウインドウ数",
                ignoredTitle: "無視するApp",
                ignoredCaption: "これらのいずれかが最前面にある間、フォーカスぼかしはAppごとの設定に従い、そのまま残るか、非表示になります。",
                addAppButton: "Appを追加…",
                removeButton: "削除",
                behaviorLabel: "動作",
                keepInPlace: "ぼかしをそのままにする",
                hideBlur: "ぼかしを非表示")
        case .ko:
            return .init(
                modeRecentWindows: "최근 윈도우",
                recentCountLabel: "선명하게 유지할 윈도우 수",
                ignoredTitle: "무시할 앱",
                ignoredCaption: "이 앱 중 하나가 맨 앞에 있는 동안 포커스 블러는 앱별 설정에 따라 그대로 유지되거나 숨겨집니다.",
                addAppButton: "앱 추가…",
                removeButton: "제거",
                behaviorLabel: "동작",
                keepInPlace: "흐림 효과 그대로 두기",
                hideBlur: "흐림 효과 숨기기")
        case .uk:
            return .init(
                modeRecentWindows: "Нещодавні вікна",
                recentCountLabel: "Чітких вікон",
                ignoredTitle: "Ігноровані програми",
                ignoredCaption: "Поки одна з них попереду, розмиття лишається на місці або ховається, як вибрано для кожної програми.",
                addAppButton: "Додати програму…",
                removeButton: "Видалити",
                behaviorLabel: "Поведінка",
                keepInPlace: "Залишити розмиття на місці",
                hideBlur: "Сховати розмиття")
        case .zhHans:
            return .init(
                modeRecentWindows: "最近的窗口",
                recentCountLabel: "保持清晰的窗口数",
                ignoredTitle: "忽略的 App",
                ignoredCaption: "当其中一个 App 位于最前时，专注模糊会按每个 App 的设置保持原位或隐藏。",
                addAppButton: "添加 App…",
                removeButton: "移除",
                behaviorLabel: "行为",
                keepInPlace: "保持模糊不变",
                hideBlur: "隐藏模糊")
        case .zhTW:
            return .init(
                modeRecentWindows: "最近的視窗",
                recentCountLabel: "保持清晰的視窗數",
                ignoredTitle: "忽略的 App",
                ignoredCaption: "當其中一個 App 位於最前方時，專注模糊會依各 App 的設定保持原位或隱藏。",
                addAppButton: "加入 App…",
                removeButton: "移除",
                behaviorLabel: "行為",
                keepInPlace: "保持模糊不變",
                hideBlur: "隱藏模糊")
        case .zhHK:
            return .init(
                modeRecentWindows: "最近的視窗",
                recentCountLabel: "保持清晰的視窗數",
                ignoredTitle: "忽略的 App",
                ignoredCaption: "當其中一個 App 位於最前面時，專注模糊會按各 App 的設定保持原位或隱藏。",
                addAppButton: "加入 App…",
                removeButton: "移除",
                behaviorLabel: "行為",
                keepInPlace: "保持模糊不變",
                hideBlur: "隱藏模糊")
        case .ca:
            return .init(
                modeRecentWindows: "Finestres recents",
                recentCountLabel: "Finestres que es mantenen nítides",
                ignoredTitle: "Apps ignorades",
                ignoredCaption: "Mentre una d’aquestes apps està en primer pla, el difuminat es queda on era o s’amaga, segons el que hagis triat per a cada app.",
                addAppButton: "Afegeix una app…",
                removeButton: "Elimina",
                behaviorLabel: "Comportament",
                keepInPlace: "Mantén el difuminat al seu lloc",
                hideBlur: "Amaga el difuminat")
        }
    }
}
