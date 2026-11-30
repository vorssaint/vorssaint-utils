// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchNotificationStyleStrings {
    let title: String
    let island: String
    let card: String
    let corner: String
    let hint: String
    let close: String

    func name(_ style: NotchNotificationStyle) -> String {
        switch style {
        case .island: return island
        case .card: return card
        case .corner: return corner
        }
    }
}

extension FeatureStrings {
    static func notchNotificationStyle(_ language: AppLanguage) -> NotchNotificationStyleStrings {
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

extension NotchNotificationStyleStrings {
    static let enUS = NotchNotificationStyleStrings(
        title: "Notification style",
        island: "In the Dynamic Island",
        card: "Below the Dynamic Island",
        corner: "In the corner",
        hint: "A card below the Dynamic Island or in the corner shows the whole message and stays while the pointer is over it. Click it to open the message.",
        close: "Close")

    static let ptBR = NotchNotificationStyleStrings(
        title: "Estilo dos avisos",
        island: "No Dynamic Island",
        card: "Abaixo do Dynamic Island",
        corner: "No canto",
        hint: "Um cartão abaixo do Dynamic Island ou no canto mostra a mensagem inteira e fica enquanto o ponteiro estiver sobre ele. Clique para abrir a mensagem.",
        close: "Fechar")

    static let tr = NotchNotificationStyleStrings(
        title: "Bildirim stili",
        island: "Dynamic Island’da",
        card: "Dynamic Island’ın altında",
        corner: "Köşede",
        hint: "Dynamic Island’ın altındaki veya köşedeki kart mesajın tamamını gösterir ve imleç üzerindeyken kalır. Mesajı açmak için tıklayın.",
        close: "Kapat")

    static let ru = NotchNotificationStyleStrings(
        title: "Вид уведомлений",
        island: "В Dynamic Island",
        card: "Под Dynamic Island",
        corner: "В углу",
        hint: "Карточка под Dynamic Island или в углу показывает сообщение целиком и не исчезает, пока на неё наведён указатель. Нажмите, чтобы открыть сообщение.",
        close: "Закрыть")

    static let es = NotchNotificationStyleStrings(
        title: "Estilo de los avisos",
        island: "En el Dynamic Island",
        card: "Debajo del Dynamic Island",
        corner: "En la esquina",
        hint: "Una tarjeta debajo del Dynamic Island o en la esquina muestra el mensaje completo y se queda mientras el puntero está encima. Haz clic para abrir el mensaje.",
        close: "Cerrar")

    static let sk = NotchNotificationStyleStrings(
        title: "Štýl hlásení",
        island: "V Dynamic Island",
        card: "Pod Dynamic Island",
        corner: "V rohu",
        hint: "Karta pod Dynamic Island alebo v rohu ukáže celú správu a zostane, kým je nad ňou ukazovateľ. Kliknutím správu otvoríte.",
        close: "Zavrieť")

    static let de = NotchNotificationStyleStrings(
        title: "Mitteilungsstil",
        island: "In der Dynamic Island",
        card: "Unter der Dynamic Island",
        corner: "In der Ecke",
        hint: "Eine Karte unter der Dynamic Island oder in der Ecke zeigt die ganze Nachricht und bleibt, solange der Zeiger darauf ist. Klicke darauf, um die Nachricht zu öffnen.",
        close: "Schließen")

    static let fr = NotchNotificationStyleStrings(
        title: "Style des notifications",
        island: "Dans la Dynamic Island",
        card: "Sous la Dynamic Island",
        corner: "Dans le coin",
        hint: "Une carte sous la Dynamic Island ou dans le coin montre tout le message et reste tant que le pointeur est dessus. Cliquez pour ouvrir le message.",
        close: "Fermer")

    static let it = NotchNotificationStyleStrings(
        title: "Stile delle notifiche",
        island: "Nel Dynamic Island",
        card: "Sotto il Dynamic Island",
        corner: "Nell’angolo",
        hint: "Una scheda sotto il Dynamic Island o nell’angolo mostra tutto il messaggio e resta finché il puntatore è sopra. Fai clic per aprire il messaggio.",
        close: "Chiudi")

    static let ja = NotchNotificationStyleStrings(
        title: "通知のスタイル",
        island: "Dynamic Island内",
        card: "Dynamic Islandの下",
        corner: "画面の隅",
        hint: "Dynamic Islandの下または隅のカードはメッセージ全体を表示し、ポインタを重ねている間は消えません。クリックするとメッセージを開きます。",
        close: "閉じる")

    static let ko = NotchNotificationStyleStrings(
        title: "알림 스타일",
        island: "Dynamic Island 안",
        card: "Dynamic Island 아래",
        corner: "모서리",
        hint: "Dynamic Island 아래 또는 모서리의 카드는 메시지 전체를 보여 주며 포인터를 올려 두는 동안 사라지지 않습니다. 클릭하면 메시지를 엽니다.",
        close: "닫기")

    static let uk = NotchNotificationStyleStrings(
        title: "Вигляд сповіщень",
        island: "У Dynamic Island",
        card: "Під Dynamic Island",
        corner: "У куті",
        hint: "Картка під Dynamic Island або в куті показує повідомлення повністю і не зникає, поки на неї наведено вказівник. Натисніть, щоб відкрити повідомлення.",
        close: "Закрити")

    static let zhHans = NotchNotificationStyleStrings(
        title: "通知样式",
        island: "在Dynamic Island中",
        card: "在Dynamic Island下方",
        corner: "在角落",
        hint: "Dynamic Island下方或角落的卡片会显示完整消息，指针悬停时不会消失。点按即可打开消息。",
        close: "关闭")

    static let zhTW = NotchNotificationStyleStrings(
        title: "通知樣式",
        island: "在Dynamic Island中",
        card: "在Dynamic Island下方",
        corner: "在角落",
        hint: "Dynamic Island下方或角落的卡片會顯示完整訊息，指標停留時不會消失。按一下即可打開訊息。",
        close: "關閉")

    static let zhHK = NotchNotificationStyleStrings(
        title: "通知樣式",
        island: "在Dynamic Island中",
        card: "在Dynamic Island下方",
        corner: "在角落",
        hint: "Dynamic Island下方或角落的卡片會顯示完整訊息，指標停留時不會消失。按一下即可開啟訊息。",
        close: "關閉")
}
