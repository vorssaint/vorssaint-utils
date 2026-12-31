// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The one-line description under a redesigned Settings page's title, for
/// pages whose own string catalog has no room for it.
struct SettingsPageStrings {
    let energyDescription: String
    let monitorDescription: String
    let mouseDescription: String
    let switcherDescription: String
    let dockTitle: String
    let dockDescription: String
    let switcherLayoutWindows: String
    let switcherLayoutWindowsCaption: String
    let switcherLayoutIcons: String
    let switcherLayoutSimple: String
}

extension FeatureStrings {
    static func settingsPages(_ language: AppLanguage) -> SettingsPageStrings {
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
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .ar: return .ar
        case .fa: return .fa
        }
    }
}

extension SettingsPageStrings {
    static let uk = SettingsPageStrings(
        energyDescription: "Не давайте Mac заснути, керуйте екранами та заощаджуйте заряд акумулятора.",
        monitorDescription: "Що смуга меню й панель показують про Mac та коли попереджати вас.",
        mouseDescription: "Дайте колесу, боковим кнопкам і трекпеду нові функції.",
        switcherDescription: "Перемикайте програми й вікна на свій лад.",
        dockTitle: "Dock",
        dockDescription: "Переглядайте вікна програми з її значка в Dock і вибирайте, що робить клацання по ньому.",
        switcherLayoutWindows: "Мініатюри вікон",
        switcherLayoutWindowsCaption: "По одній мініатюрі для кожного вікна, включно зі згорнутими.",
        switcherLayoutIcons: "Великі значки",
        switcherLayoutSimple: "Простий список"
    )

    static let enUS = SettingsPageStrings(
        energyDescription: "Keep the Mac awake, control your displays and save battery.",
        monitorDescription: "What the menu bar and the panel show about your Mac, and when to warn you.",
        mouseDescription: "Give the wheel, the side buttons and the trackpad new jobs.",
        switcherDescription: "Switch between apps and windows your way.",
        dockTitle: "Dock",
        dockDescription: "See an app’s windows from its Dock icon, and choose what a click on it does.",
        switcherLayoutWindows: "Window previews",
        switcherLayoutWindowsCaption: "One preview per window, minimized ones included.",
        switcherLayoutIcons: "Large icons",
        switcherLayoutSimple: "Simple list"
    )

    static let nl = SettingsPageStrings(
        energyDescription: "Houd de Mac wakker, bedien je beeldschermen en bespaar batterij.",
        monitorDescription: "Wat de menubalk en het paneel over je Mac tonen en wanneer je wordt gewaarschuwd.",
        mouseDescription: "Geef het wiel, de zijknoppen en het trackpad nieuwe taken.",
        switcherDescription: "Wissel op jouw manier tussen apps en vensters.",
        dockTitle: "Dock",
        dockDescription: "Bekijk appvensters via het Dock-symbool en kies wat een klik erop doet.",
        switcherLayoutWindows: "Venstervoorvertoningen",
        switcherLayoutWindowsCaption: "Eén voorvertoning per venster, inclusief geminimaliseerde vensters.",
        switcherLayoutIcons: "Grote symbolen",
        switcherLayoutSimple: "Eenvoudige lijst"
    )

    static let ptBR = SettingsPageStrings(
        energyDescription: "Mantenha o Mac acordado, controle suas telas e economize bateria.",
        monitorDescription: "O que a barra de menus e o painel mostram sobre o Mac, e quando avisar você.",
        mouseDescription: "Dê novas funções à rodinha, aos botões laterais e ao trackpad.",
        switcherDescription: "Troque de app e de janela do seu jeito.",
        dockTitle: "Dock",
        dockDescription: "Veja as janelas de um app pelo ícone no Dock e escolha o que um clique nele faz.",
        switcherLayoutWindows: "Previews das janelas",
        switcherLayoutWindowsCaption: "Um preview por janela, incluindo as minimizadas.",
        switcherLayoutIcons: "Ícones grandes",
        switcherLayoutSimple: "Lista simples"
    )

    static let tr = SettingsPageStrings(
        energyDescription: "Mac’i uyanık tutun, ekranlarınızı yönetin ve pil tasarrufu yapın.",
        monitorDescription: "Menü çubuğu ve panelin Mac hakkında neler gösterdiği ve sizi ne zaman uyaracağı.",
        mouseDescription: "Tekerleğe, yan tuşlara ve izleme dörtgenine yeni görevler verin.",
        switcherDescription: "Uygulamalar ve pencereler arasında kendi tarzınızda geçin.",
        dockTitle: "Dock",
        dockDescription: "Bir uygulamanın pencerelerini Dock simgesinden görün ve simgeye tıklamanın ne yapacağını seçin.",
        switcherLayoutWindows: "Pencere önizlemeleri",
        switcherLayoutWindowsCaption: "Her pencere için bir önizleme, simge durumundakiler dahil.",
        switcherLayoutIcons: "Büyük simgeler",
        switcherLayoutSimple: "Basit liste"
    )

    static let ru = SettingsPageStrings(
        energyDescription: "Не давайте Mac уснуть, управляйте экранами и берегите батарею.",
        monitorDescription: "Что строка меню и панель показывают о Mac и когда вас предупреждать.",
        mouseDescription: "Дайте колёсику, боковым кнопкам и трекпаду новые задачи.",
        switcherDescription: "Переключайтесь между приложениями и окнами по-своему.",
        dockTitle: "Dock",
        dockDescription: "Смотрите окна приложения по его значку в Dock и выбирайте, что делает щелчок по нему.",
        switcherLayoutWindows: "Миниатюры окон",
        switcherLayoutWindowsCaption: "По миниатюре на каждое окно, включая свёрнутые.",
        switcherLayoutIcons: "Крупные значки",
        switcherLayoutSimple: "Простой список"
    )

    static let es = SettingsPageStrings(
        energyDescription: "Mantén el Mac despierto, controla tus pantallas y ahorra batería.",
        monitorDescription: "Qué muestran la barra de menús y el panel sobre el Mac, y cuándo avisarte.",
        mouseDescription: "Dale nuevas funciones a la rueda, a los botones laterales y al trackpad.",
        switcherDescription: "Cambia de app y de ventana a tu manera.",
        dockTitle: "Dock",
        dockDescription: "Mira las ventanas de una app desde su icono en el Dock y elige qué hace un clic en él.",
        switcherLayoutWindows: "Vistas previas de ventanas",
        switcherLayoutWindowsCaption: "Una vista previa por ventana, incluidas las minimizadas.",
        switcherLayoutIcons: "Iconos grandes",
        switcherLayoutSimple: "Lista simple"
    )

    static let ca = SettingsPageStrings(
        energyDescription: "Mantén el Mac actiu, controla les pantalles i estalvia bateria.",
        monitorDescription: "Què mostren la barra de menús i el tauler sobre el Mac, i quan t’han d’avisar.",
        mouseDescription: "Dona noves funcions a la roda, als botons laterals i al trackpad.",
        switcherDescription: "Canvia entre apps i finestres al teu gust.",
        dockTitle: "Dock",
        dockDescription: "Mira les finestres d’una app des de la icona del Dock i tria què passa quan hi fas clic.",
        switcherLayoutWindows: "Previsualitzacions de finestres",
        switcherLayoutWindowsCaption: "Una previsualització per finestra, incloses les minimitzades.",
        switcherLayoutIcons: "Icones grans",
        switcherLayoutSimple: "Llista simple"
    )

    static let sk = SettingsPageStrings(
        energyDescription: "Udržujte Mac v bdelom stave, ovládajte svoje displeje a šetrite batériu.",
        monitorDescription: "Čo lišta a panel zobrazujú o vašom Macu a kedy vás upozorniť.",
        mouseDescription: "Priraďte koliesku, bočným tlačidlám a trackpadu nové úlohy.",
        switcherDescription: "Prepínajte medzi aplikáciami a oknami po svojom.",
        dockTitle: "Dock",
        dockDescription: "Zobrazte okná aplikácie z jej ikony v Docku a vyberte, čo urobí kliknutie na ňu.",
        switcherLayoutWindows: "Náhľady okien",
        switcherLayoutWindowsCaption: "Jeden náhľad na okno, vrátane minimalizovaných.",
        switcherLayoutIcons: "Veľké ikony",
        switcherLayoutSimple: "Jednoduchý zoznam"
    )

    static let cs = SettingsPageStrings(
        energyDescription: "Udržujte Mac v bdělém stavu, ovládejte své displeje a šetřete baterii.",
        monitorDescription: "Co lišta a panel zobrazují o vašem Macu a kdy vás upozornit.",
        mouseDescription: "Přiřaďte kolečku, bočním tlačítkům a trackpadu nové úlohy.",
        switcherDescription: "Přepínejte mezi aplikacemi a okny po svém.",
        dockTitle: "Dock",
        dockDescription: "Zobrazte okna aplikace z její ikony v Docku a vyberte, co udělá kliknutí na ni.",
        switcherLayoutWindows: "Náhledy oken",
        switcherLayoutWindowsCaption: "Jeden náhled na okno, včetně minimalizovaných.",
        switcherLayoutIcons: "Velké ikony",
        switcherLayoutSimple: "Jednoduchý seznam"
    )

    static let de = SettingsPageStrings(
        energyDescription: "Halte den Mac wach, steuere deine Bildschirme und spare Batterie.",
        monitorDescription: "Was Menüleiste und Panel über den Mac zeigen und wann du gewarnt wirst.",
        mouseDescription: "Gib dem Scrollrad, den Seitentasten und dem Trackpad neue Aufgaben.",
        switcherDescription: "Wechsle auf deine Art zwischen Apps und Fenstern.",
        dockTitle: "Dock",
        dockDescription: "Sieh die Fenster einer App über ihr Dock-Symbol und lege fest, was ein Klick darauf bewirkt.",
        switcherLayoutWindows: "Fenstervorschauen",
        switcherLayoutWindowsCaption: "Eine Vorschau pro Fenster, auch für minimierte.",
        switcherLayoutIcons: "Große Symbole",
        switcherLayoutSimple: "Einfache Liste"
    )

    static let fr = SettingsPageStrings(
        energyDescription: "Gardez le Mac éveillé, réglez vos écrans et économisez la batterie.",
        monitorDescription: "Ce que la barre des menus et le panneau montrent du Mac, et quand vous prévenir.",
        mouseDescription: "Donnez de nouveaux rôles à la molette, aux boutons latéraux et au trackpad.",
        switcherDescription: "Passez d’une app ou d’une fenêtre à l’autre à votre façon.",
        dockTitle: "Dock",
        dockDescription: "Voyez les fenêtres d’une app depuis son icône dans le Dock et choisissez l’effet d’un clic dessus.",
        switcherLayoutWindows: "Aperçus des fenêtres",
        switcherLayoutWindowsCaption: "Un aperçu par fenêtre, fenêtres réduites comprises.",
        switcherLayoutIcons: "Grandes icônes",
        switcherLayoutSimple: "Liste simple"
    )

    static let it = SettingsPageStrings(
        energyDescription: "Tieni il Mac sveglio, controlla i tuoi schermi e risparmia batteria.",
        monitorDescription: "Cosa mostrano la barra dei menu e il pannello sul Mac, e quando avvisarti.",
        mouseDescription: "Assegna nuovi compiti alla rotellina, ai tasti laterali e al trackpad.",
        switcherDescription: "Passa da un’app o una finestra all’altra a modo tuo.",
        dockTitle: "Dock",
        dockDescription: "Guarda le finestre di un’app dalla sua icona nel Dock e scegli cosa fa un clic su di essa.",
        switcherLayoutWindows: "Anteprime delle finestre",
        switcherLayoutWindowsCaption: "Un’anteprima per finestra, comprese quelle contratte.",
        switcherLayoutIcons: "Icone grandi",
        switcherLayoutSimple: "Elenco semplice"
    )

    static let ja = SettingsPageStrings(
        energyDescription: "Mac をスリープさせず、ディスプレイを調整し、バッテリーを節約します。",
        monitorDescription: "メニューバーとパネルに Mac の何を表示するか、いつ知らせるか。",
        mouseDescription: "ホイール、サイドボタン、トラックパッドに新しい役割を。",
        switcherDescription: "アプリやウインドウを自分のやり方で切り替え。",
        dockTitle: "Dock",
        dockDescription: "Dock のアイコンからアプリのウインドウを確認し、クリックしたときの動作を選べます。",
        switcherLayoutWindows: "ウインドウのプレビュー",
        switcherLayoutWindowsCaption: "ウインドウごとにプレビューを表示。しまったウインドウも含みます。",
        switcherLayoutIcons: "大きなアイコン",
        switcherLayoutSimple: "シンプルなリスト"
    )

    static let ko = SettingsPageStrings(
        energyDescription: "Mac을 깨어 있게 하고, 화면을 조절하고, 배터리를 아끼세요.",
        monitorDescription: "메뉴 막대와 패널에 Mac의 무엇을 표시할지, 언제 알릴지.",
        mouseDescription: "휠, 사이드 버튼, 트랙패드에 새 역할을 맡기세요.",
        switcherDescription: "나만의 방식으로 앱과 윈도우를 전환하세요.",
        dockTitle: "Dock",
        dockDescription: "Dock 아이콘에서 앱의 윈도우를 확인하고, 아이콘을 클릭했을 때의 동작을 고르세요.",
        switcherLayoutWindows: "윈도우 미리보기",
        switcherLayoutWindowsCaption: "윈도우마다 미리보기 하나, 축소된 윈도우도 포함합니다.",
        switcherLayoutIcons: "큰 아이콘",
        switcherLayoutSimple: "간단한 목록"
    )

    static let zhHans = SettingsPageStrings(
        energyDescription: "让 Mac 保持唤醒、调节显示器并节省电量。",
        monitorDescription: "菜单栏和面板显示 Mac 的哪些信息，以及何时提醒你。",
        mouseDescription: "让滚轮、侧键和触控板承担新的任务。",
        switcherDescription: "按你的方式切换 App 和窗口。",
        dockTitle: "程序坞",
        dockDescription: "从程序坞图标查看 App 的窗口，并选择点按图标时的操作。",
        switcherLayoutWindows: "窗口预览",
        switcherLayoutWindowsCaption: "每个窗口一张预览，包括已最小化的窗口。",
        switcherLayoutIcons: "大图标",
        switcherLayoutSimple: "简单列表"
    )

    static let zhTW = SettingsPageStrings(
        energyDescription: "讓 Mac 保持喚醒、調整顯示器並節省電量。",
        monitorDescription: "選單列和面板顯示 Mac 的哪些資訊，以及何時提醒你。",
        mouseDescription: "讓滾輪、側鍵和觸控板承擔新的任務。",
        switcherDescription: "用你的方式切換 App 和視窗。",
        dockTitle: "Dock",
        dockDescription: "從 Dock 圖示查看 App 的視窗，並選擇點按圖示時的動作。",
        switcherLayoutWindows: "視窗預覽",
        switcherLayoutWindowsCaption: "每個視窗一張預覽，包括已縮到最小的視窗。",
        switcherLayoutIcons: "大圖示",
        switcherLayoutSimple: "簡單列表"
    )

    static let zhHK = SettingsPageStrings(
        energyDescription: "讓 Mac 保持喚醒、調整顯示器並節省電量。",
        monitorDescription: "選單列和面板顯示 Mac 的哪些資訊，以及何時提醒你。",
        mouseDescription: "讓滾輪、側鍵和觸控板承擔新的任務。",
        switcherDescription: "用你的方式切換 App 和視窗。",
        dockTitle: "Dock",
        dockDescription: "從 Dock 圖示查看 App 的視窗，並選擇點按圖示時的動作。",
        switcherLayoutWindows: "視窗預覽",
        switcherLayoutWindowsCaption: "每個視窗一張預覽，包括已縮到最小的視窗。",
        switcherLayoutIcons: "大圖示",
        switcherLayoutSimple: "簡單列表"
    )

    static let ar = SettingsPageStrings(
        energyDescription: "أبقِ الـ Mac مستيقظًا، وتحكّم في شاشاتك، ووفّر البطارية.",
        monitorDescription: "ما يعرضه شريط القوائم واللوحة عن الـ Mac، ومتى ينبّهك.",
        mouseDescription: "امنح العجلة والأزرار الجانبية ولوحة التعقب وظائف جديدة.",
        switcherDescription: "بدّل بين التطبيقات والنوافذ على طريقتك.",
        dockTitle: "شريط الأيقونات",
        dockDescription: "اعرض نوافذ أي تطبيق من أيقونته في شريط الأيقونات، واختر ما تفعله النقرة عليها.",
        switcherLayoutWindows: "معاينات النوافذ",
        switcherLayoutWindowsCaption: "معاينة لكل نافذة، بما فيها المصغّرة.",
        switcherLayoutIcons: "أيقونات كبيرة",
        switcherLayoutSimple: "قائمة بسيطة"
    )

    static let fa = SettingsPageStrings(
        energyDescription: "مک را بیدار نگه دارید، نمایشگرهایتان را کنترل کنید و باتری ذخیره کنید.",
        monitorDescription: "آنچه نوار منو و پنل دربارهٔ مک شما نشان می‌دهند، و زمان هشدار دادن به شما.",
        mouseDescription: "به چرخ، دکمه‌های کناری و ترک‌پد کارهای تازه بدهید.",
        switcherDescription: "بین برنامه‌ها و پنجره‌ها به شیوهٔ خودتان جابه‌جا شوید.",
        dockTitle: "داک",
        dockDescription: "پنجره‌های یک برنامه را از نماد داکش ببینید و انتخاب کنید کلیک روی آن چه بکند.",
        switcherLayoutWindows: "پیش‌نمایش پنجره‌ها",
        switcherLayoutWindowsCaption: "یک پیش‌نمایش برای هر پنجره، از جمله پنجره‌های کوچک‌شده.",
        switcherLayoutIcons: "نمادهای بزرگ",
        switcherLayoutSimple: "فهرست ساده")
}
