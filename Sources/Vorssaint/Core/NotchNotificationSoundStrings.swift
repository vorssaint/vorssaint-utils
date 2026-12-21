// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchNotificationSoundStrings {
    let soundTitle: String
    let soundNone: String
    let soundDefault: String
    let soundHint: String
    let appSoundsButton: String
    let focusTitle: String
    let focusHint: String
    let focusButton: String
    let preview: String
}

extension FeatureStrings {
    static func notchNotificationSound(_ language: AppLanguage) -> NotchNotificationSoundStrings {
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

extension NotchNotificationSoundStrings {
    static let enUS = NotchNotificationSoundStrings(
        soundTitle: "Island sound",
        soundNone: "None",
        soundDefault: "Same as above",
        soundHint: "Plays when a notification appears in the island. Turn the app’s own sound off in System Settings so it is not heard twice.",
        appSoundsButton: "App sounds in macOS…",
        focusTitle: "Do Not Disturb",
        focusHint: "During a Focus, macOS shows no banners, so the island has nothing to show. Allow the apps you need in the Focus and their notifications reach the island, sender lists included.",
        focusButton: "Focus Settings…",
        preview: "Play")

    static let ptBR = NotchNotificationSoundStrings(
        soundTitle: "Som da ilha",
        soundNone: "Nenhum",
        soundDefault: "Igual ao de cima",
        soundHint: "Toca quando um aviso aparece na ilha. Desligue o som do próprio app nos Ajustes do Sistema para não ouvir duas vezes.",
        appSoundsButton: "Sons dos apps no macOS…",
        focusTitle: "Não Perturbe",
        focusHint: "Durante um Foco, o macOS não mostra avisos, então a ilha não tem o que mostrar. Permita os apps de que precisa no Foco e os avisos deles chegam à ilha, com as listas de remetentes.",
        focusButton: "Ajustes de Foco…",
        preview: "Tocar")

    static let tr = NotchNotificationSoundStrings(
        soundTitle: "Ada sesi",
        soundNone: "Yok",
        soundDefault: "Yukarıdakiyle aynı",
        soundHint: "Bir bildirim adada göründüğünde çalar. İki kez duyulmaması için uygulamanın kendi sesini Sistem Ayarları’nda kapatın.",
        appSoundsButton: "macOS’te uygulama sesleri…",
        focusTitle: "Rahatsız Etme",
        focusHint: "Odak sırasında macOS bildirim göstermez, bu yüzden adanın gösterecek bir şeyi olmaz. Gereken uygulamalara Odak’ta izin verin, bildirimleri gönderen listeleriyle birlikte adaya ulaşır.",
        focusButton: "Odak Ayarları…",
        preview: "Çal")

    static let ru = NotchNotificationSoundStrings(
        soundTitle: "Звук острова",
        soundNone: "Без звука",
        soundDefault: "Как выше",
        soundHint: "Звучит, когда уведомление появляется в острове. Выключите звук самого приложения в Системных настройках, чтобы не было двух звуков.",
        appSoundsButton: "Звуки приложений в macOS…",
        focusTitle: "Не беспокоить",
        focusHint: "Во время фокусирования macOS не показывает баннеры, поэтому острову нечего показать. Разрешите нужные приложения в фокусировании, и их уведомления придут в остров с учётом списков отправителей.",
        focusButton: "Настройки фокусирования…",
        preview: "Прослушать")

    static let es = NotchNotificationSoundStrings(
        soundTitle: "Sonido de la isla",
        soundNone: "Ninguno",
        soundDefault: "Igual que arriba",
        soundHint: "Suena cuando aparece un aviso en la isla. Desactiva el sonido de la propia app en Ajustes del Sistema para no oírlo dos veces.",
        appSoundsButton: "Sonidos de apps en macOS…",
        focusTitle: "No molestar",
        focusHint: "Durante un modo de concentración, macOS no muestra avisos, así que la isla no tiene nada que mostrar. Permite las apps que necesites y sus avisos llegarán a la isla, con las listas de remitentes.",
        focusButton: "Ajustes de concentración…",
        preview: "Reproducir")

    static let sk = NotchNotificationSoundStrings(
        soundTitle: "Zvuk ostrova",
        soundNone: "Žiadny",
        soundDefault: "Ako vyššie",
        soundHint: "Zaznie, keď sa v ostrove objaví hlásenie. Vypnite zvuk samotnej aplikácie v Systémových nastaveniach, aby ste ho nepočuli dvakrát.",
        appSoundsButton: "Zvuky aplikácií v macOS…",
        focusTitle: "Nerušiť",
        focusHint: "Počas sústredenia macOS nezobrazuje hlásenia, takže ostrov nemá čo ukázať. Povoľte potrebné aplikácie v sústredení a ich hlásenia prídu do ostrova aj so zoznamami odosielateľov.",
        focusButton: "Nastavenia sústredenia…",
        preview: "Prehrať")

    static let de = NotchNotificationSoundStrings(
        soundTitle: "Inselton",
        soundNone: "Keiner",
        soundDefault: "Wie oben",
        soundHint: "Ertönt, wenn eine Mitteilung in der Insel erscheint. Schalte den Ton der App selbst in den Systemeinstellungen aus, damit er nicht doppelt klingt.",
        appSoundsButton: "App-Töne in macOS…",
        focusTitle: "Nicht stören",
        focusHint: "Während eines Fokus zeigt macOS keine Hinweise, daher hat die Insel nichts zu zeigen. Erlaube die nötigen Apps im Fokus, dann erreichen ihre Mitteilungen die Insel, samt Absenderlisten.",
        focusButton: "Fokus-Einstellungen…",
        preview: "Abspielen")

    static let fr = NotchNotificationSoundStrings(
        soundTitle: "Son de l’île",
        soundNone: "Aucun",
        soundDefault: "Comme ci-dessus",
        soundHint: "Retentit quand une notification apparaît dans l’île. Coupez le son de l’app elle-même dans les Réglages Système pour ne pas l’entendre deux fois.",
        appSoundsButton: "Sons des apps dans macOS…",
        focusTitle: "Ne pas déranger",
        focusHint: "Pendant une concentration, macOS n’affiche aucune bannière, l’île n’a donc rien à montrer. Autorisez les apps utiles dans la concentration et leurs notifications arrivent dans l’île, listes d’expéditeurs comprises.",
        focusButton: "Réglages de concentration…",
        preview: "Écouter")

    static let it = NotchNotificationSoundStrings(
        soundTitle: "Suono dell’isola",
        soundNone: "Nessuno",
        soundDefault: "Come sopra",
        soundHint: "Suona quando una notifica appare nell’isola. Disattiva il suono dell’app nelle Impostazioni di Sistema per non sentirlo due volte.",
        appSoundsButton: "Suoni delle app in macOS…",
        focusTitle: "Non disturbare",
        focusHint: "Durante una modalità Full immersion macOS non mostra avvisi, quindi l’isola non ha nulla da mostrare. Consenti le app che ti servono e le loro notifiche arrivano nell’isola, con gli elenchi dei mittenti.",
        focusButton: "Impostazioni Full immersion…",
        preview: "Riproduci")

    static let ja = NotchNotificationSoundStrings(
        soundTitle: "アイランドのサウンド",
        soundNone: "なし",
        soundDefault: "上と同じ",
        soundHint: "通知がアイランドに表示されたときに鳴ります。二重に鳴らないよう、システム設定でアプリ自体のサウンドをオフにしてください。",
        appSoundsButton: "macOSのアプリのサウンド…",
        focusTitle: "おやすみモード",
        focusHint: "集中モード中はmacOSがバナーを表示しないため、アイランドに表示するものがありません。必要なアプリを集中モードで許可すると、送信者リストに沿って通知がアイランドに届きます。",
        focusButton: "集中モードの設定…",
        preview: "再生")

    static let ko = NotchNotificationSoundStrings(
        soundTitle: "아일랜드 사운드",
        soundNone: "없음",
        soundDefault: "위와 동일",
        soundHint: "알림이 아일랜드에 나타날 때 재생됩니다. 두 번 들리지 않도록 시스템 설정에서 앱 자체의 사운드를 끄세요.",
        appSoundsButton: "macOS의 앱 사운드…",
        focusTitle: "방해금지 모드",
        focusHint: "집중 모드 중에는 macOS가 배너를 표시하지 않아 아일랜드에 표시할 것이 없습니다. 필요한 앱을 집중 모드에서 허용하면 발신자 목록에 따라 알림이 아일랜드에 도착합니다.",
        focusButton: "집중 모드 설정…",
        preview: "재생")

    static let uk = NotchNotificationSoundStrings(
        soundTitle: "Звук острова",
        soundNone: "Без звуку",
        soundDefault: "Як вище",
        soundHint: "Звучить, коли сповіщення з’являється в острові. Вимкніть звук самої програми в Системних параметрах, щоб не було двох звуків.",
        appSoundsButton: "Звуки програм у macOS…",
        focusTitle: "Не турбувати",
        focusHint: "Під час зосередження macOS не показує банерів, тому острову нічого показати. Дозвольте потрібні програми у Зосередженні, і їхні сповіщення прийдуть в острів з урахуванням списків відправників.",
        focusButton: "Налаштування зосередження…",
        preview: "Прослухати")

    static let zhHans = NotchNotificationSoundStrings(
        soundTitle: "岛屿声音",
        soundNone: "无",
        soundDefault: "同上",
        soundHint: "通知出现在岛屿中时播放。在系统设置中关闭应用自身的声音，以免听到两次。",
        appSoundsButton: "macOS中的应用声音…",
        focusTitle: "勿扰模式",
        focusHint: "专注模式期间macOS不显示横幅，因此岛屿没有内容可显示。在专注模式中允许需要的应用，它们的通知会按发送者列表到达岛屿。",
        focusButton: "专注模式设置…",
        preview: "播放")

    static let zhTW = NotchNotificationSoundStrings(
        soundTitle: "島嶼聲音",
        soundNone: "無",
        soundDefault: "同上",
        soundHint: "通知出現在島嶼中時播放。在系統設定中關閉App本身的聲音，以免聽到兩次。",
        appSoundsButton: "macOS中的App聲音…",
        focusTitle: "勿擾模式",
        focusHint: "專注模式期間macOS不顯示橫幅，因此島嶼沒有內容可顯示。在專注模式中允許需要的App，它們的通知會依傳送者列表到達島嶼。",
        focusButton: "專注模式設定…",
        preview: "播放")

    static let zhHK = NotchNotificationSoundStrings(
        soundTitle: "島嶼聲音",
        soundNone: "無",
        soundDefault: "同上",
        soundHint: "通知出現在島嶼中時播放。在系統設定中關閉App本身的聲音，以免聽到兩次。",
        appSoundsButton: "macOS中的App聲音…",
        focusTitle: "勿擾模式",
        focusHint: "專注模式期間macOS不顯示橫額，因此島嶼沒有內容可顯示。在專注模式中允許需要的App，它們的通知會按傳送者列表到達島嶼。",
        focusButton: "專注模式設定…",
        preview: "播放")
}
