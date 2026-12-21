// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchNotificationSenderStrings {
    let listTitle: String
    let caption: String
    let addButton: String
    let removeButton: String
    let editorTitle: String
    let editorHint: String
    let noSenders: String
    let hideOthers: String
    let hideOthersHint: String
}

extension FeatureStrings {
    static func notchNotificationSenders(_ language: AppLanguage) -> NotchNotificationSenderStrings {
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

extension NotchNotificationSenderStrings {
    static let enUS = NotchNotificationSenderStrings(
        listTitle: "Only from these senders",
        caption: "A listed app reaches the Dynamic Island only from the chats and people you name. An app with no names stays out. Other apps are not affected.",
        addButton: "Add an app…",
        removeButton: "Remove",
        editorTitle: "Senders",
        editorHint: "One name per line, as the banner shows the chat or person.",
        noSenders: "No one",
        hideOthers: "Hide the banners left out",
        hideOthersHint: "Their system banners leave the screen too. Works while the system banner is hidden.")

    static let ptBR = NotchNotificationSenderStrings(
        listTitle: "Só destes remetentes",
        caption: "Um app da lista só chega ao Dynamic Island pelas conversas e pessoas que você indicar. Um app sem nomes fica de fora. Os outros apps não mudam.",
        addButton: "Adicionar app…",
        removeButton: "Remover",
        editorTitle: "Remetentes",
        editorHint: "Um nome por linha, como o aviso mostra a conversa ou a pessoa.",
        noSenders: "Ninguém",
        hideOthers: "Esconder os avisos deixados de fora",
        hideOthersHint: "Os avisos do sistema deles também saem da tela. Funciona enquanto o aviso do sistema estiver escondido.")

    static let tr = NotchNotificationSenderStrings(
        listTitle: "Yalnızca bu gönderenlerden",
        caption: "Listedeki bir uygulama Dynamic Island’a yalnızca adını verdiğiniz sohbet ve kişilerden ulaşır. Adı olmayan uygulama dışarıda kalır. Diğer uygulamalar etkilenmez.",
        addButton: "Uygulama ekle…",
        removeButton: "Kaldır",
        editorTitle: "Gönderenler",
        editorHint: "Her satıra bir ad, bildirimin sohbeti veya kişiyi gösterdiği gibi.",
        noSenders: "Hiç kimse",
        hideOthers: "Dışarıda kalan bildirimleri gizle",
        hideOthersHint: "Sistem bildirimleri de ekrandan kalkar. Sistem bildirimi gizlenirken çalışır.")

    static let ru = NotchNotificationSenderStrings(
        listTitle: "Только от этих отправителей",
        caption: "Приложение из списка попадает в Dynamic Island только от названных чатов и людей. Приложение без имён остаётся снаружи. Другие приложения это не затрагивает.",
        addButton: "Добавить приложение…",
        removeButton: "Удалить",
        editorTitle: "Отправители",
        editorHint: "Одно имя в строке, как уведомление показывает чат или человека.",
        noSenders: "Никто",
        hideOthers: "Скрывать остальные уведомления",
        hideOthersHint: "Их системные уведомления тоже уходят с экрана. Работает, пока системное уведомление скрыто.")

    static let es = NotchNotificationSenderStrings(
        listTitle: "Solo de estos remitentes",
        caption: "Una app de la lista solo llega al Dynamic Island desde los chats y las personas que indiques. Una app sin nombres queda fuera. Las demás apps no cambian.",
        addButton: "Añadir app…",
        removeButton: "Quitar",
        editorTitle: "Remitentes",
        editorHint: "Un nombre por línea, como el aviso muestra el chat o la persona.",
        noSenders: "Nadie",
        hideOthers: "Ocultar los avisos excluidos",
        hideOthersHint: "Sus avisos del sistema también salen de la pantalla. Funciona mientras se oculta el aviso del sistema.")

    static let sk = NotchNotificationSenderStrings(
        listTitle: "Len od týchto odosielateľov",
        caption: "Aplikácia v zozname sa do Dynamic Island dostane len z chatov a od ľudí, ktorých uvediete. Aplikácia bez mien zostane mimo. Ostatných aplikácií sa to netýka.",
        addButton: "Pridať aplikáciu…",
        removeButton: "Odstrániť",
        editorTitle: "Odosielatelia",
        editorHint: "Jedno meno na riadok, tak ako hlásenie ukazuje chat alebo osobu.",
        noSenders: "Nikto",
        hideOthers: "Skryť vynechané hlásenia",
        hideOthersHint: "Ich systémové hlásenia zmiznú aj z obrazovky. Funguje, kým sa systémové hlásenie skrýva.")

    static let de = NotchNotificationSenderStrings(
        listTitle: "Nur von diesen Absendern",
        caption: "Eine App aus der Liste erreicht die Dynamic Island nur von den Chats und Personen, die du nennst. Eine App ohne Namen bleibt draußen. Andere Apps sind nicht betroffen.",
        addButton: "App hinzufügen…",
        removeButton: "Entfernen",
        editorTitle: "Absender",
        editorHint: "Ein Name pro Zeile, so wie der Hinweis den Chat oder die Person zeigt.",
        noSenders: "Niemand",
        hideOthers: "Ausgelassene Hinweise ausblenden",
        hideOthersHint: "Ihre Systemhinweise verschwinden ebenfalls vom Bildschirm. Funktioniert, solange der Systemhinweis ausgeblendet wird.")

    static let fr = NotchNotificationSenderStrings(
        listTitle: "Uniquement de ces expéditeurs",
        caption: "Une app de la liste n’atteint la Dynamic Island que depuis les discussions et les personnes indiquées. Une app sans nom reste à l’écart. Les autres apps ne changent pas.",
        addButton: "Ajouter une app…",
        removeButton: "Retirer",
        editorTitle: "Expéditeurs",
        editorHint: "Un nom par ligne, tel que la bannière affiche la discussion ou la personne.",
        noSenders: "Personne",
        hideOthers: "Masquer les bannières écartées",
        hideOthersHint: "Leurs bannières système quittent aussi l’écran. Fonctionne tant que la bannière système est masquée.")

    static let it = NotchNotificationSenderStrings(
        listTitle: "Solo da questi mittenti",
        caption: "Un’app nell’elenco arriva al Dynamic Island solo dalle chat e dalle persone che indichi. Un’app senza nomi resta fuori. Le altre app non cambiano.",
        addButton: "Aggiungi app…",
        removeButton: "Rimuovi",
        editorTitle: "Mittenti",
        editorHint: "Un nome per riga, come l’avviso mostra la chat o la persona.",
        noSenders: "Nessuno",
        hideOthers: "Nascondi gli avvisi esclusi",
        hideOthersHint: "Anche i loro avvisi di sistema lasciano lo schermo. Funziona mentre l’avviso di sistema è nascosto.")

    static let ja = NotchNotificationSenderStrings(
        listTitle: "これらの送信者のみ",
        caption: "リストのアプリは、指定したチャットや人からの通知だけがDynamic Islandに表示されます。名前のないアプリは表示されません。ほかのアプリには影響しません。",
        addButton: "Appを追加…",
        removeButton: "削除",
        editorTitle: "送信者",
        editorHint: "1行に1つの名前を、通知に表示されるチャット名や人名のとおりに入力します。",
        noSenders: "なし",
        hideOthers: "対象外の通知を隠す",
        hideOthersHint: "対象外のシステム通知も画面から隠します。システムの通知を隠しているときに機能します。")

    static let ko = NotchNotificationSenderStrings(
        listTitle: "이 발신자만",
        caption: "목록에 있는 앱은 지정한 채팅과 사람의 알림만 Dynamic Island에 표시됩니다. 이름이 없는 앱은 표시되지 않습니다. 다른 앱에는 영향이 없습니다.",
        addButton: "앱 추가…",
        removeButton: "제거",
        editorTitle: "발신자",
        editorHint: "한 줄에 하나씩, 알림에 표시되는 채팅이나 사람 이름 그대로 입력하세요.",
        noSenders: "없음",
        hideOthers: "제외된 알림 숨기기",
        hideOthersHint: "제외된 시스템 알림도 화면에서 숨깁니다. 시스템 알림을 숨기는 동안 작동합니다.")

    static let uk = NotchNotificationSenderStrings(
        listTitle: "Лише від цих відправників",
        caption: "Програма зі списку потрапляє в Dynamic Island лише від названих чатів і людей. Програма без імен лишається поза ним. Інших програм це не стосується.",
        addButton: "Додати програму…",
        removeButton: "Видалити",
        editorTitle: "Відправники",
        editorHint: "Одне ім’я в рядку, як банер показує чат або людину.",
        noSenders: "Ніхто",
        hideOthers: "Приховувати решту банерів",
        hideOthersHint: "Їхні системні банери теж зникають з екрана. Працює, поки системний банер приховано.")

    static let zhHans = NotchNotificationSenderStrings(
        listTitle: "仅限这些发送者",
        caption: "列表中的应用只有来自你指定的聊天和联系人的通知才会显示在Dynamic Island中。没有名称的应用不会显示。其他应用不受影响。",
        addButton: "添加 App…",
        removeButton: "移除",
        editorTitle: "发送者",
        editorHint: "每行一个名称，与通知中显示的聊天或联系人一致。",
        noSenders: "无",
        hideOthers: "隐藏被排除的通知",
        hideOthersHint: "被排除的系统通知也会从屏幕上隐藏。仅在隐藏系统通知时有效。")

    static let zhTW = NotchNotificationSenderStrings(
        listTitle: "僅限這些傳送者",
        caption: "列表中的 App 只有來自你指定的聊天和聯絡人的通知才會顯示在Dynamic Island中。沒有名稱的 App 不會顯示。其他 App 不受影響。",
        addButton: "加入 App…",
        removeButton: "移除",
        editorTitle: "傳送者",
        editorHint: "每行一個名稱，與通知中顯示的聊天或聯絡人一致。",
        noSenders: "無",
        hideOthers: "隱藏被排除的通知",
        hideOthersHint: "被排除的系統通知也會從螢幕上隱藏。僅在隱藏系統通知時有效。")

    static let zhHK = NotchNotificationSenderStrings(
        listTitle: "只限這些傳送者",
        caption: "列表中的 App 只有來自你指定的聊天和聯絡人的通知才會在Dynamic Island顯示。沒有名稱的 App 不會顯示。其他 App 不受影響。",
        addButton: "加入 App…",
        removeButton: "移除",
        editorTitle: "傳送者",
        editorHint: "每行一個名稱，與通知中顯示的聊天或聯絡人一致。",
        noSenders: "無",
        hideOthers: "隱藏被排除的通知",
        hideOthersHint: "被排除的系統通知亦會從螢幕上隱藏。只在隱藏系統通知時有效。")
}
