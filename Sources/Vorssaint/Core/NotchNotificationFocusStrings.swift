// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchNotificationFocusStrings {
    let step1: String
    let step2: String
    let step3: String
    let step4: String
    let step5: String
    let noApps: String
    let note: String
    let soundSteps: String
    let muteInMacOS: String
    let peopleNote: String

    var steps: [String] { [step1, step2, step3, step4, step5] }
}

extension FeatureStrings {
    static func notchNotificationFocus(_ language: AppLanguage) -> NotchNotificationFocusStrings {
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

extension NotchNotificationFocusStrings {
    static let enUS = NotchNotificationFocusStrings(
        step1: "Click Focus Settings below.",
        step2: "Choose Do Not Disturb, or the Focus you use.",
        step3: "Under allowed notifications, open Apps and click Add.",
        step4: "Add these apps:",
        step5: "Done. During the Focus their notifications reach the island, filtered by the sender lists.",
        noApps: "the apps you need",
        note: "Apple does not let apps change a Focus themselves, so this step is yours.",
        soundSteps: "To hear only the island’s sound, open the app in macOS notification settings and turn its sound off. Each app in the list above has this in its sound menu.",
        muteInMacOS: "Turn Off Its Sound in macOS…",
        peopleNote: "People in a Focus only count for apps Apple treats as communication, such as Messages and FaceTime. Telegram and AyuGram are not among them: allow the app itself, pick its chats in the list above, and make sure its notifications are on in macOS.")

    static let ptBR = NotchNotificationFocusStrings(
        step1: "Clique em Ajustes de Foco abaixo.",
        step2: "Escolha Não Perturbe ou o Foco que você usa.",
        step3: "Nas notificações permitidas, abra Apps e clique em Adicionar.",
        step4: "Adicione estes apps:",
        step5: "Pronto. Durante o Foco os avisos deles chegam à ilha, filtrados pelas listas de remetentes.",
        noApps: "os apps de que precisa",
        note: "A Apple não deixa os apps mudarem um Foco sozinhos, então este passo é seu.",
        soundSteps: "Para ouvir só o som da ilha, abra o app nos ajustes de notificações do macOS e desligue o som dele. Cada app da lista acima tem isso no menu de som.",
        muteInMacOS: "Desligar o som no macOS…",
        peopleNote: "Pessoas num Foco só valem para apps que a Apple trata como comunicação, como Mensagens e FaceTime. Telegram e AyuGram não estão entre eles: permita o próprio app, escolha as conversas na lista acima e confira se os avisos dele estão ligados no macOS.")

    static let tr = NotchNotificationFocusStrings(
        step1: "Aşağıdaki Odak Ayarları’nı tıklayın.",
        step2: "Rahatsız Etme’yi veya kullandığınız Odak’ı seçin.",
        step3: "İzin verilen bildirimlerde Uygulamalar’ı açıp Ekle’yi tıklayın.",
        step4: "Şu uygulamaları ekleyin:",
        step5: "Tamam. Odak sırasında bildirimleri, gönderen listelerine göre süzülerek adaya ulaşır.",
        noApps: "gereken uygulamaları",
        note: "Apple uygulamaların Odak’ı kendilerinin değiştirmesine izin vermez, bu adım sizde.",
        soundSteps: "Yalnızca ada sesini duymak için uygulamayı macOS bildirim ayarlarında açıp sesini kapatın. Yukarıdaki listede her uygulamanın ses menüsünde bu vardır.",
        muteInMacOS: "macOS’te sesini kapat…",
        peopleNote: "Odak’taki kişiler yalnızca Apple’ın iletişim saydığı Mesajlar ve FaceTime gibi uygulamalarda geçerlidir. Telegram ve AyuGram bunlardan değildir: uygulamanın kendisine izin verin, sohbetlerini yukarıdaki listeden seçin ve macOS’te bildirimlerinin açık olduğunu kontrol edin.")

    static let ru = NotchNotificationFocusStrings(
        step1: "Нажмите «Настройки фокусирования…» ниже.",
        step2: "Выберите «Не беспокоить» или своё фокусирование.",
        step3: "В разрешённых уведомлениях откройте приложения и нажмите добавить.",
        step4: "Добавьте эти приложения:",
        step5: "Готово. Во время фокусирования их уведомления приходят в остров с учётом списков отправителей.",
        noApps: "нужные приложения",
        note: "Apple не разрешает приложениям самим менять фокусирование, поэтому этот шаг за вами.",
        soundSteps: "Чтобы слышать только звук острова, откройте приложение в настройках уведомлений macOS и выключите его звук. У каждого приложения в списке выше это есть в меню звука.",
        muteInMacOS: "Выключить его звук в macOS…",
        peopleNote: "Люди в фокусировании работают только для приложений, которые Apple считает общением, например Сообщения и FaceTime. Telegram и AyuGram к ним не относятся: разрешите само приложение, выберите чаты в списке выше и проверьте, что его уведомления включены в macOS.")

    static let es = NotchNotificationFocusStrings(
        step1: "Haz clic en Ajustes de concentración abajo.",
        step2: "Elige No molestar o el modo que uses.",
        step3: "En las notificaciones permitidas, abre Apps y haz clic en Añadir.",
        step4: "Añade estas apps:",
        step5: "Listo. Durante el modo sus avisos llegan a la isla, filtrados por las listas de remitentes.",
        noApps: "las apps que necesites",
        note: "Apple no deja que las apps cambien un modo de concentración por sí mismas, así que este paso es tuyo.",
        soundSteps: "Para oír solo el sonido de la isla, abre la app en los ajustes de notificaciones de macOS y desactiva su sonido. Cada app de la lista de arriba lo tiene en su menú de sonido.",
        muteInMacOS: "Desactivar su sonido en macOS…",
        peopleNote: "Las personas de un modo solo cuentan para apps que Apple trata como comunicación, como Mensajes y FaceTime. Telegram y AyuGram no están entre ellas: permite la propia app, elige sus chats en la lista de arriba y comprueba que sus avisos estén activados en macOS.")

    static let sk = NotchNotificationFocusStrings(
        step1: "Kliknite nižšie na Nastavenia sústredenia.",
        step2: "Vyberte Nerušiť alebo sústredenie, ktoré používate.",
        step3: "V povolených hláseniach otvorte Aplikácie a kliknite na Pridať.",
        step4: "Pridajte tieto aplikácie:",
        step5: "Hotovo. Počas sústredenia ich hlásenia prídu do ostrova podľa zoznamov odosielateľov.",
        noApps: "potrebné aplikácie",
        note: "Apple nedovoľuje aplikáciám meniť sústredenie samým, tento krok je na vás.",
        soundSteps: "Ak chcete počuť len zvuk ostrova, otvorte aplikáciu v nastaveniach hlásení macOS a vypnite jej zvuk. Každá aplikácia v zozname vyššie to má v ponuke zvuku.",
        muteInMacOS: "Vypnúť jej zvuk v macOS…",
        peopleNote: "Ľudia v sústredení platia len pre aplikácie, ktoré Apple považuje za komunikáciu, ako Správy a FaceTime. Telegram a AyuGram medzi ne nepatria: povoľte samotnú aplikáciu, vyberte jej chaty v zozname vyššie a overte, že má v macOS zapnuté hlásenia.")

    static let de = NotchNotificationFocusStrings(
        step1: "Klicke unten auf Fokus-Einstellungen.",
        step2: "Wähle Nicht stören oder deinen Fokus.",
        step3: "Öffne bei den erlaubten Mitteilungen die Apps und klicke auf Hinzufügen.",
        step4: "Füge diese Apps hinzu:",
        step5: "Fertig. Während des Fokus erreichen ihre Mitteilungen die Insel, gefiltert nach den Absenderlisten.",
        noApps: "die nötigen Apps",
        note: "Apple lässt Apps einen Fokus nicht selbst ändern, dieser Schritt liegt bei dir.",
        soundSteps: "Damit nur der Inselton klingt, öffne die App in den Mitteilungseinstellungen von macOS und schalte ihren Ton aus. Jede App in der Liste oben hat das in ihrem Tonmenü.",
        muteInMacOS: "Ihren Ton in macOS ausschalten…",
        peopleNote: "Personen in einem Fokus gelten nur für Apps, die Apple als Kommunikation behandelt, etwa Nachrichten und FaceTime. Telegram und AyuGram gehören nicht dazu: Erlaube die App selbst, wähle ihre Chats in der Liste oben und prüfe, dass ihre Mitteilungen in macOS an sind.")

    static let fr = NotchNotificationFocusStrings(
        step1: "Cliquez sur Réglages de concentration ci-dessous.",
        step2: "Choisissez Ne pas déranger ou votre concentration.",
        step3: "Dans les notifications autorisées, ouvrez Apps et cliquez sur Ajouter.",
        step4: "Ajoutez ces apps\u{00A0}:",
        step5: "C’est fait. Pendant la concentration, leurs notifications arrivent dans l’île, filtrées par les listes d’expéditeurs.",
        noApps: "les apps utiles",
        note: "Apple ne laisse pas les apps modifier une concentration elles-mêmes, cette étape vous revient.",
        soundSteps: "Pour n’entendre que le son de l’île, ouvrez l’app dans les réglages de notifications de macOS et coupez son son. Chaque app de la liste ci-dessus le propose dans son menu de son.",
        muteInMacOS: "Couper son son dans macOS…",
        peopleNote: "Les personnes d’une concentration ne comptent que pour les apps qu’Apple traite comme de la communication, comme Messages et FaceTime. Telegram et AyuGram n’en font pas partie\u{00A0}: autorisez l’app elle-même, choisissez ses discussions dans la liste ci-dessus et vérifiez que ses notifications sont activées dans macOS.")

    static let it = NotchNotificationFocusStrings(
        step1: "Fai clic su Impostazioni Full immersion qui sotto.",
        step2: "Scegli Non disturbare o la modalità che usi.",
        step3: "Nelle notifiche consentite apri App e fai clic su Aggiungi.",
        step4: "Aggiungi queste app:",
        step5: "Fatto. Durante la modalità le loro notifiche arrivano nell’isola, filtrate dagli elenchi dei mittenti.",
        noApps: "le app che ti servono",
        note: "Apple non permette alle app di cambiare da sole una modalità, quindi questo passo è tuo.",
        soundSteps: "Per sentire solo il suono dell’isola, apri l’app nelle impostazioni notifiche di macOS e disattiva il suo suono. Ogni app dell’elenco qui sopra lo offre nel suo menu del suono.",
        muteInMacOS: "Disattiva il suono in macOS…",
        peopleNote: "Le persone di una modalità valgono solo per le app che Apple considera comunicazione, come Messaggi e FaceTime. Telegram e AyuGram non ne fanno parte: consenti l’app stessa, scegli le sue chat nell’elenco qui sopra e verifica che le sue notifiche siano attive in macOS.")

    static let ja = NotchNotificationFocusStrings(
        step1: "下の集中モードの設定をクリックします。",
        step2: "おやすみモード、または使っている集中モードを選びます。",
        step3: "許可された通知でアプリを開き、追加をクリックします。",
        step4: "次のアプリを追加します:",
        step5: "完了です。集中モード中も、送信者リストに沿って通知がアイランドに届きます。",
        noApps: "必要なアプリ",
        note: "Appleはアプリが集中モードを変更することを許可していないため、この手順はご自身で行います。",
        soundSteps: "アイランドのサウンドだけを聞くには、macOSの通知設定でアプリを開き、サウンドをオフにします。上のリストの各アプリのサウンドメニューから開けます。",
        muteInMacOS: "macOSでサウンドをオフにする…",
        peopleNote: "集中モードの人物は、メッセージやFaceTimeなどAppleが連絡用とみなすアプリにだけ有効です。TelegramやAyuGramは対象外のため、アプリ自体を許可し、上のリストでチャットを選び、macOSで通知がオンになっているか確認してください。")

    static let ko = NotchNotificationFocusStrings(
        step1: "아래의 집중 모드 설정을 클릭하세요.",
        step2: "방해금지 모드 또는 사용하는 집중 모드를 선택하세요.",
        step3: "허용된 알림에서 앱을 열고 추가를 클릭하세요.",
        step4: "다음 앱을 추가하세요:",
        step5: "완료. 집중 모드 중에도 발신자 목록에 따라 알림이 아일랜드에 도착합니다.",
        noApps: "필요한 앱",
        note: "Apple은 앱이 집중 모드를 직접 바꾸지 못하게 하므로 이 단계는 직접 하셔야 합니다.",
        soundSteps: "아일랜드 사운드만 들으려면 macOS 알림 설정에서 앱을 열고 사운드를 끄세요. 위 목록의 각 앱 사운드 메뉴에서 열 수 있습니다.",
        muteInMacOS: "macOS에서 사운드 끄기…",
        peopleNote: "집중 모드의 사람은 메시지와 FaceTime처럼 Apple이 통신 앱으로 보는 앱에만 적용됩니다. Telegram과 AyuGram은 해당하지 않으므로 앱 자체를 허용하고, 위 목록에서 채팅을 고르고, macOS에서 알림이 켜져 있는지 확인하세요.")

    static let uk = NotchNotificationFocusStrings(
        step1: "Натисніть «Налаштування зосередження…» нижче.",
        step2: "Оберіть «Не турбувати» або своє зосередження.",
        step3: "У дозволених сповіщеннях відкрийте програми й натисніть додати.",
        step4: "Додайте ці програми:",
        step5: "Готово. Під час зосередження їхні сповіщення приходять в острів з урахуванням списків відправників.",
        noApps: "потрібні програми",
        note: "Apple не дозволяє програмам самим змінювати Зосередження, тому цей крок за вами.",
        soundSteps: "Щоб чути лише звук острова, відкрийте програму в налаштуваннях сповіщень macOS і вимкніть «Звуковий сигнал для сповіщень». У кожної програми зі списку вище це є в меню звуку.",
        muteInMacOS: "Вимкнути її звук у macOS…",
        peopleNote: "Люди в Зосередженні діють лише для програм, які Apple вважає спілкуванням, як Повідомлення і FaceTime. Telegram і AyuGram до них не належать: дозвольте саму програму, оберіть її чати у списку вище й перевірте, що в macOS для неї увімкнено «Дозволити сповіщення».")

    static let zhHans = NotchNotificationFocusStrings(
        step1: "点按下方的专注模式设置。",
        step2: "选择勿扰模式或你使用的专注模式。",
        step3: "在允许的通知中打开应用并点按添加。",
        step4: "添加这些应用：",
        step5: "完成。专注模式期间，它们的通知会按发送者列表到达岛屿。",
        noApps: "需要的应用",
        note: "Apple不允许应用自行更改专注模式，所以这一步需要你来完成。",
        soundSteps: "若只想听到岛屿的声音，请在macOS通知设置中打开该应用并关闭其声音。上方列表中每个应用的声音菜单里都有此选项。",
        muteInMacOS: "在macOS中关闭其声音…",
        peopleNote: "专注模式中的联系人只对Apple视为通讯的应用生效，例如信息和FaceTime。Telegram和AyuGram不在其列：请允许应用本身，在上方列表中选择聊天，并确认macOS中已开启其通知。")

    static let zhTW = NotchNotificationFocusStrings(
        step1: "按一下下方的專注模式設定。",
        step2: "選擇勿擾模式或你使用的專注模式。",
        step3: "在允許的通知中打開App並按一下加入。",
        step4: "加入這些App：",
        step5: "完成。專注模式期間，它們的通知會依傳送者列表到達島嶼。",
        noApps: "需要的App",
        note: "Apple不允許App自行更改專注模式，所以這一步需要你來完成。",
        soundSteps: "若只想聽到島嶼的聲音，請在macOS通知設定中打開該App並關閉其聲音。上方列表中每個App的聲音選單裡都有此選項。",
        muteInMacOS: "在macOS中關閉其聲音…",
        peopleNote: "專注模式中的聯絡人只對Apple視為通訊的App生效，例如訊息和FaceTime。Telegram和AyuGram不在其中：請允許App本身，在上方列表中選擇聊天，並確認macOS中已開啟其通知。")

    static let zhHK = NotchNotificationFocusStrings(
        step1: "按一下下方的專注模式設定。",
        step2: "選擇勿擾模式或你使用的專注模式。",
        step3: "在允許的通知中打開App並按一下加入。",
        step4: "加入這些App：",
        step5: "完成。專注模式期間，它們的通知會按傳送者列表到達島嶼。",
        noApps: "需要的App",
        note: "Apple不允許App自行更改專注模式，所以這一步要由你完成。",
        soundSteps: "如只想聽到島嶼的聲音，請在macOS通知設定中打開該App並關閉其聲音。上方列表中每個App的聲音選單都有此選項。",
        muteInMacOS: "在macOS中關閉其聲音…",
        peopleNote: "專注模式中的聯絡人只對Apple視為通訊的App生效，例如訊息和FaceTime。Telegram和AyuGram不在其中：請允許App本身，在上方列表中選擇聊天，並確認macOS中已開啟其通知。")
}
