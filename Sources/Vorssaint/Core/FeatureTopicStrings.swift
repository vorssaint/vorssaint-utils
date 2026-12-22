// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Consolidated feature-local declarations. Bodies moved verbatim from the
// former one-topic files (Phase B file-count reduction; imports collected at
// the top). The TEST_SOURCES list in build.sh tracks one path per file.

import Foundation

// MARK: - Notch gesture

struct NotchGestureStrings {
    let title: String
    let description: String
    let hint: String
}

extension FeatureStrings {
    static func notchGestures(_ language: AppLanguage) -> NotchGestureStrings {
        switch language {
        case .enUS: return NotchGestureStrings(
            title: "Dynamic Island Gestures",
            description: "Open and close the Dynamic Island with scrolling, and swipe to change tracks or pages.",
            hint: "Scroll down to open. Scroll up over the top row to close. Swipe left or right over the music to change tracks. Swipe sideways over the top row or any other page to move between pages. Lists keep their own scrolling.")
        case .nl: return NotchGestureStrings(
            title: "Dynamic Island-gebaren",
            description: "Open en sluit Dynamic Island door te scrollen en veeg om van nummer of pagina te wisselen.",
            hint: "Scrol omlaag om te openen. Scrol omhoog boven de bovenste rij om te sluiten. Veeg links of rechts over de muziek om van nummer te wisselen. Veeg opzij over de bovenste rij of een andere pagina om tussen pagina’s te wisselen. Lijsten behouden hun eigen scrolgedrag.")
        case .ptBR: return NotchGestureStrings(
            title: "Gestos do Dynamic Island",
            description: "Abra e feche o Dynamic Island com a rolagem e deslize para trocar de música ou de página.",
            hint: "Role para baixo para abrir. Role para cima sobre a faixa superior para fechar. Deslize para os lados sobre a música para trocar de faixa. Deslize para os lados sobre a faixa superior ou outra página para mudar de página. As listas mantêm a própria rolagem.")
        case .es: return NotchGestureStrings(
            title: "Gestos del Dynamic Island",
            description: "Abre y cierra el Dynamic Island al desplazarte y desliza para cambiar de canción o de página.",
            hint: "Desplázate hacia abajo para abrir. Hacia arriba sobre la fila superior para cerrar. Desliza a los lados sobre la música para cambiar de pista. Desliza a los lados sobre la fila superior u otra página para cambiar de página. Las listas conservan su desplazamiento.")
        case .ca: return NotchGestureStrings(
            title: "Gestos de la Dynamic Island",
            description: "Obre i tanca la Dynamic Island amb el desplaçament i fes lliscar els dits per canviar de pista o de pàgina.",
            hint: "Desplaça’t cap avall per obrir. Desplaça’t cap amunt sobre la fila superior per tancar. Fes lliscar els dits cap a l’esquerra o cap a la dreta sobre la música per canviar de pista. Fes lliscar els dits cap als costats sobre la fila superior o sobre una altra pàgina per canviar de pàgina. Les llistes conserven el seu desplaçament.")
        case .sk: return NotchGestureStrings(
            title: "Gestá Dynamic Island",
            description: "Otvorte a zatvorte Dynamic Island posúvaním a potiahnutím zmeňte skladbu alebo stránku.",
            hint: "Posunutím nadol otvoríte. Posunutím nahor nad horným riadkom zatvoríte. Potiahnutím doľava alebo doprava nad hudbou zmeníte skladbu. Potiahnutím do strán nad horným riadkom alebo inou stránkou prejdete na susednú stránku. Zoznamy si zachovávajú vlastné posúvanie.")
        case .cs: return NotchGestureStrings(
            title: "Gesta Dynamic Island",
            description: "Otevírejte a zavírejte Dynamic Island posouváním a přejetím změňte skladbu nebo stránku.",
            hint: "Posunutím dolů otevřete. Posunutím nahoru nad horním řádkem zavřete. Přejetím doleva nebo doprava nad hudbou změníte skladbu. Přejetím do stran nad horním řádkem nebo jinou stránkou přejdete na sousední stránku. Seznamy si zachovávají vlastní posouvání.")
        case .de: return NotchGestureStrings(
            title: "Dynamic Island-Gesten",
            description: "Öffne und schließe den Dynamic Island durch Scrollen und wechsle Titel oder Seiten durch Wischen.",
            hint: "Scrolle zum Öffnen nach unten und über der oberen Zeile zum Schließen nach oben. Wische über der Musik seitlich, um den Titel zu wechseln. Wische über der oberen Zeile oder einer anderen Seite seitlich, um die Seite zu wechseln. Listen behalten ihr Scrollverhalten.")
        case .fr: return NotchGestureStrings(
            title: "Gestes du Dynamic Island",
            description: "Ouvrez et fermez le Dynamic Island par défilement et balayez pour changer de morceau ou de page.",
            hint: "Faites défiler vers le bas pour ouvrir, vers le haut sur la rangée supérieure pour fermer. Balayez latéralement sur la musique pour changer de morceau. Balayez latéralement sur la rangée supérieure ou une autre page pour changer de page. Les listes gardent leur défilement.")
        case .it: return NotchGestureStrings(
            title: "Gesti del Dynamic Island",
            description: "Apri e chiudi il Dynamic Island scorrendo e cambia brano o pagina con un gesto laterale.",
            hint: "Scorri verso il basso per aprire e verso l’alto sulla riga superiore per chiudere. Scorri lateralmente sulla musica per cambiare brano. Scorri lateralmente sulla riga superiore o su un’altra pagina per cambiare pagina. Le liste mantengono il loro scorrimento.")
        case .ru: return NotchGestureStrings(
            title: "Жесты для выреза",
            description: "Открывайте и закрывайте панель прокруткой, меняйте треки и страницы смахиванием.",
            hint: "Прокрутите вниз для открытия и вверх над верхней строкой для закрытия. Смахните влево или вправо над музыкой для смены трека. Смахните в сторону над верхней строкой или другой страницей, чтобы перейти на соседнюю страницу. Прокрутка списков работает как обычно.")
        case .tr: return NotchGestureStrings(
            title: "Çentik Hareketleri",
            description: "Kaydırarak çentiği açıp kapatın ve parçaları ya da sayfaları değiştirin.",
            hint: "Açmak için aşağı kaydırın. Kapatmak için üst satırda yukarı kaydırın. Parçayı değiştirmek için müziğin üzerinde yana kaydırın. Sayfalar arasında geçmek için üst satırda veya başka bir sayfada yana kaydırın. Listeler kendi kaydırma davranışını korur.")
        case .ja: return NotchGestureStrings(
            title: "Dynamic Islandのジェスチャ",
            description: "スクロールでDynamic Islandを開閉し、スワイプで曲やページを切り替えます。",
            hint: "下にスクロールすると開き、上部の行で上にスクロールすると閉じます。音楽の上で左右にスワイプすると曲が切り替わります。上部の行やほかのページで左右にスワイプするとページが切り替わります。リストは通常どおりスクロールできます。")
        case .ko: return NotchGestureStrings(
            title: "Dynamic Island 제스처",
            description: "스크롤로 Dynamic Island를 열고 닫고, 옆으로 쓸어 곡이나 페이지를 바꾸세요.",
            hint: "아래로 스크롤하면 열립니다. 상단 줄에서 위로 스크롤하면 닫힙니다. 음악 위에서 좌우로 쓸면 곡이 바뀝니다. 상단 줄이나 다른 페이지에서 좌우로 쓸면 페이지가 바뀝니다. 목록은 기존처럼 스크롤됩니다.")
        case .zhHans: return NotchGestureStrings(
            title: "Dynamic Island手势",
            description: "滚动以打开或关闭Dynamic Island，左右轻扫以切换歌曲或页面。",
            hint: "向下滚动以打开，在顶部栏向上滚动以关闭。在音乐上左右轻扫以切换歌曲。在顶部栏或其他页面上左右轻扫以切换页面。列表保持原有滚动方式。")
        case .zhTW: return NotchGestureStrings(
            title: "Dynamic Island手勢",
            description: "捲動以打開或關閉Dynamic Island，左右滑動以切換歌曲或頁面。",
            hint: "向下捲動以打開，在頂部列向上捲動以關閉。在音樂上左右滑動以切換歌曲。在頂部列或其他頁面上左右滑動以切換頁面。列表保留原有的捲動方式。")
        case .zhHK: return NotchGestureStrings(
            title: "Dynamic Island手勢",
            description: "捲動以開啟或關閉Dynamic Island，左右滑動以切換歌曲或頁面。",
            hint: "向下捲動以開啟，在頂部列向上捲動以關閉。在音樂上左右滑動以切換歌曲。在頂部列或其他頁面上左右滑動以切換頁面。列表保留原有的捲動方式。")
        case .uk: return NotchGestureStrings(
            title: "Жести Dynamic Island",
            description: "Відкривайте та закривайте Dynamic Island прокручуванням і змінюйте треки та сторінки змахуванням.",
            hint: "Прокрутіть униз, щоб відкрити, і вгору над верхнім рядком, щоб закрити. Змахніть ліворуч або праворуч над музикою, щоб змінити трек. Змахніть убік над верхнім рядком або іншою сторінкою, щоб перейти на сусідню сторінку. Списки прокручуються як зазвичай.")
        }
    }
}


// MARK: - Notch low battery

struct NotchLowBatteryStrings {
    let title: String
    let caption: String
    let threshold: String
    let early: String
    let earlyCaption: String
    let earlyThreshold: String
    let menuBar: String

    static func localized(_ language: AppLanguage) -> NotchLowBatteryStrings {
        switch language {
        case .enUS:
            return .init(title: "Turn red when low", caption: "Shows the charge in red at or below this level while on battery.",
                         threshold: "Red level", early: "Turn amber first",
                         earlyCaption: "Shows the charge in amber at or below a higher level, as an early warning.",
                         earlyThreshold: "Amber level", menuBar: "Also in the menu bar")
        case .nl:
            return .init(title: "Kleur rood bij lage lading", caption: "Toont de lading rood op of onder dit niveau bij gebruik van de batterij.",
                         threshold: "Rood niveau", early: "Kleur eerst oranje",
                         earlyCaption: "Toont de lading oranje op of onder een hoger niveau als vroege waarschuwing.",
                         earlyThreshold: "Oranje niveau", menuBar: "Ook in de menubalk")
        case .ptBR:
            return .init(title: "Ficar vermelho com pouca bateria", caption: "Mostra a carga em vermelho neste nível ou abaixo dele enquanto estiver na bateria.",
                         threshold: "Nível vermelho", early: "Ficar âmbar antes",
                         earlyCaption: "Mostra a carga em âmbar em um nível mais alto ou abaixo dele, como um primeiro aviso.",
                         earlyThreshold: "Nível âmbar", menuBar: "Também na barra de menus")
        case .tr:
            return .init(title: "Azaldığında kırmızı yap", caption: "Pilde çalışırken şarjı bu seviyede veya altında kırmızı gösterir.",
                         threshold: "Kırmızı seviye", early: "Önce kehribar yap",
                         earlyCaption: "Erken uyarı olarak şarjı daha yüksek bir seviyede veya altında kehribar gösterir.",
                         earlyThreshold: "Kehribar seviye", menuBar: "Menü çubuğunda da")
        case .ru:
            return .init(title: "Красный при низком заряде", caption: "Показывает заряд красным на этом уровне или ниже при работе от батареи.",
                         threshold: "Красный уровень", early: "Сначала янтарный",
                         earlyCaption: "Показывает заряд янтарным на более высоком уровне или ниже, как раннее предупреждение.",
                         earlyThreshold: "Янтарный уровень", menuBar: "Также в строке меню")
        case .es:
            return .init(title: "Poner en rojo con poca batería", caption: "Muestra la carga en rojo en este nivel o por debajo mientras usa la batería.",
                         threshold: "Nivel rojo", early: "Poner en ámbar antes",
                         earlyCaption: "Muestra la carga en ámbar en un nivel más alto o por debajo, como primer aviso.",
                         earlyThreshold: "Nivel ámbar", menuBar: "También en la barra de menús")
        case .ca:
            return .init(title: "Vermell amb poca bateria", caption: "Mostra la càrrega en vermell quan és igual o inferior a aquest nivell mentre el Mac funciona amb la bateria.",
                         threshold: "Nivell vermell", early: "Avís previ en ambre",
                         earlyCaption: "Mostra la càrrega en ambre quan és igual o inferior a un nivell més alt, com a primer avís.",
                         earlyThreshold: "Nivell ambre", menuBar: "També a la barra de menús")
        case .sk:
            return .init(title: "Sčervenať pri nízkej batérii", caption: "Pri napájaní z batérie zobrazí nabitie červenou na tejto úrovni alebo pod ňou.",
                         threshold: "Červená úroveň", early: "Najprv jantárová",
                         earlyCaption: "Ako včasné upozornenie zobrazí nabitie jantárovou na vyššej úrovni alebo pod ňou.",
                         earlyThreshold: "Jantárová úroveň", menuBar: "Aj na lište ponúk")
        case .cs:
            return .init(title: "Zčervenat při slabé baterii", caption: "Při napájení z baterie zobrazí nabití červeně na této úrovni nebo pod ní.",
                         threshold: "Červená úroveň", early: "Nejprve jantarová",
                         earlyCaption: "Jako včasné upozornění zobrazí nabití jantarově na vyšší úrovni nebo pod ní.",
                         earlyThreshold: "Jantarová úroveň", menuBar: "I na řádku nabídek")
        case .de:
            return .init(title: "Bei niedrigem Akku rot färben", caption: "Zeigt die Ladung im Akkubetrieb ab dieser Stufe und darunter in Rot.",
                         threshold: "Rote Stufe", early: "Zuerst bernsteinfarben",
                         earlyCaption: "Zeigt die Ladung als frühe Warnung ab einer höheren Stufe und darunter in Bernstein.",
                         earlyThreshold: "Bernsteinstufe", menuBar: "Auch in der Menüleiste")
        case .fr:
            return .init(title: "Passer en rouge si faible", caption: "Affiche la charge en rouge à ce niveau ou en dessous lorsque le Mac est sur batterie.",
                         threshold: "Niveau rouge", early: "Passer d’abord en ambre",
                         earlyCaption: "Affiche la charge en ambre à un niveau plus élevé ou en dessous, comme premier avertissement.",
                         earlyThreshold: "Niveau ambre", menuBar: "Aussi dans la barre des menus")
        case .it:
            return .init(title: "Diventa rosso quando è scarica", caption: "Mostra la carica in rosso a questo livello o al di sotto quando il Mac è a batteria.",
                         threshold: "Livello rosso", early: "Prima ambra",
                         earlyCaption: "Mostra la carica in ambra a un livello più alto o al di sotto, come primo avviso.",
                         earlyThreshold: "Livello ambra", menuBar: "Anche nella barra dei menu")
        case .ja:
            return .init(title: "残量が少ないときに赤く表示", caption: "バッテリー駆動中、残量がこのレベル以下になると赤で表示します。",
                         threshold: "赤のレベル", early: "先に黄色で表示",
                         earlyCaption: "早めの警告として、より高いレベル以下になると黄色で表示します。",
                         earlyThreshold: "黄色のレベル", menuBar: "メニューバーにも表示")
        case .ko:
            return .init(title: "배터리가 부족하면 빨간색으로 표시", caption: "배터리로 작동하는 동안 충전량이 이 수준 이하가 되면 빨간색으로 표시합니다.",
                         threshold: "빨간색 수준", early: "먼저 주황색으로 표시",
                         earlyCaption: "조기 경고로, 더 높은 수준 이하가 되면 충전량을 주황색으로 표시합니다.",
                         earlyThreshold: "주황색 수준", menuBar: "메뉴 막대에도 표시")
        case .uk:
            return .init(title: "Червоний при низькому заряді", caption: "Показує заряд червоним на цьому рівні або нижче під час роботи від батареї.",
                         threshold: "Червоний рівень", early: "Спершу бурштиновий",
                         earlyCaption: "Показує заряд бурштиновим на вищому рівні або нижче як раннє попередження.",
                         earlyThreshold: "Бурштиновий рівень", menuBar: "Також у рядку меню")
        case .zhHans:
            return .init(title: "电量低时显示为红色", caption: "使用电池时，电量达到或低于此水平会显示为红色。",
                         threshold: "红色电量", early: "先显示为琥珀色",
                         earlyCaption: "作为提前警告，电量达到或低于更高水平时显示为琥珀色。",
                         earlyThreshold: "琥珀色电量", menuBar: "也在菜单栏中显示")
        case .zhTW:
            return .init(title: "電量低時顯示為紅色", caption: "使用電池時，電量達到或低於此程度會顯示為紅色。",
                         threshold: "紅色電量", early: "先顯示為琥珀色",
                         earlyCaption: "作為提前警告，電量達到或低於較高程度時顯示為琥珀色。",
                         earlyThreshold: "琥珀色電量", menuBar: "也在選單列中顯示")
        case .zhHK:
            return .init(title: "電量低時顯示為紅色", caption: "使用電池時，電量達到或低於此水平會顯示為紅色。",
                         threshold: "紅色電量", early: "先顯示為琥珀色",
                         earlyCaption: "作為提前警告，電量達到或低於較高水平時顯示為琥珀色。",
                         earlyThreshold: "琥珀色電量", menuBar: "亦在選單列中顯示")
        }
    }
}



// MARK: - Notch tour

struct NotchTourStrings {
    let preview: String
    let caption: String
}

extension FeatureStrings {
    static func notchTour(_ language: AppLanguage) -> NotchTourStrings {
        switch language {
        case .enUS: return NotchTourStrings(preview: "Preview for 3.4",
            caption: "Control music, timers, volume and brightness. Choose the floating shortcuts you use most.")
        case .nl: return NotchTourStrings(preview: "Voorproefje van 3.4",
            caption: "Bedien muziek, timers, volume en helderheid. Kies de zwevende snelkoppelingen die je het meest gebruikt.")
        case .ptBR: return NotchTourStrings(preview: "Prévia da 3.4",
            caption: "Controle música, temporizadores, volume e brilho. Escolha os atalhos flutuantes que você mais usa.")
        case .es: return NotchTourStrings(preview: "Vista previa de 3.4",
            caption: "Controla la música, los temporizadores, el volumen y el brillo. Elige los accesos flotantes que más usas.")
        case .ca: return NotchTourStrings(preview: "Previsualització de la 3.4",
            caption: "Controla la música, els temporitzadors, el volum i la brillantor. Tria les dreceres flotants que més fas servir.")
        case .sk: return NotchTourStrings(preview: "Ukážka verzie 3.4",
            caption: "Ovládajte hudbu, časovače, hlasitosť a jas. Vyberte plávajúce skratky, ktoré používate najčastejšie.")
        case .cs: return NotchTourStrings(preview: "Ukázka verze 3.4",
            caption: "Ovládejte hudbu, časovače, hlasitost a jas. Vyberte plovoucí zkratky, které používáte nejčastěji.")
        case .de: return NotchTourStrings(preview: "Vorschau auf 3.4",
            caption: "Steuere Musik, Timer, Lautstärke und Helligkeit. Wähle die schwebenden Kurzbefehle, die du am häufigsten nutzt.")
        case .fr: return NotchTourStrings(preview: "Aperçu de la version 3.4",
            caption: "Contrôlez la musique, les minuteurs, le volume et la luminosité. Choisissez les raccourcis flottants que vous utilisez le plus.")
        case .it: return NotchTourStrings(preview: "Anteprima della 3.4",
            caption: "Controlla musica, timer, volume e luminosità. Scegli le scorciatoie mobili che usi di più.")
        case .ru: return NotchTourStrings(preview: "Предпросмотр версии 3.4",
            caption: "Управляйте музыкой, таймерами, громкостью и яркостью. Выберите плавающие кнопки для частых действий.")
        case .tr: return NotchTourStrings(preview: "3.4 önizlemesi",
            caption: "Müziği, zamanlayıcıları, sesi ve parlaklığı kontrol edin. En çok kullandığınız yüzen kısayolları seçin.")
        case .ja: return NotchTourStrings(preview: "3.4のプレビュー",
            caption: "音楽、タイマー、音量、明るさを操作できます。よく使うフローティングショートカットを選べます。")
        case .ko: return NotchTourStrings(preview: "3.4 미리보기",
            caption: "음악, 타이머, 음량, 밝기를 조절하세요. 자주 쓰는 플로팅 단축키를 선택할 수 있습니다.")
        case .zhHans: return NotchTourStrings(preview: "3.4 预览",
            caption: "控制音乐、计时器、音量和亮度。选择常用的悬浮快捷按钮。")
        case .zhTW: return NotchTourStrings(preview: "3.4 預覽",
            caption: "控制音樂、計時器、音量和亮度。選擇常用的浮動快捷按鈕。")
        case .zhHK: return NotchTourStrings(preview: "3.4 預覽",
            caption: "控制音樂、計時器、音量和亮度。選擇常用的浮動快捷按鈕。")
        case .uk: return NotchTourStrings(preview: "Прев’ю версії 3.4",
            caption: "Керуйте музикою, таймерами, гучністю та яскравістю. Виберіть плаваючі кнопки для ваших найчастіших дій.")
        }
    }
}



// MARK: - Port manager

struct PortManagerFeatureStrings {
    let title: String
    let filter: String
    let openFormat: String
    let empty: String
    let emptyHint: String
    let listeningCaption: String
    let kill: String
    let forceKill: String
    let loadFailed: String
    let refresh: String
    let copyPort: String
    let copyAddress: String
    let terminateFormat: String
    let terminateMessageFormat: String
    let hubDescription: String
    let allInterfaces: String
    let allInterfacesHelp: String
}

extension FeatureStrings {
    static func portManager(_ language: AppLanguage) -> PortManagerFeatureStrings {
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
        }
    }
}

extension PortManagerFeatureStrings {
    static let uk = PortManagerFeatureStrings(
        title: "Менеджер портів", filter: "Фільтрувати за портом, процесом або PID",
        openFormat: "Відкрито: %d", empty: "Не знайдено портів, що очікують з’єднання",
        emptyHint: "Спробуйте оновити список або змінити пошук.",
        listeningCaption: "Порти, що очікують з’єднання", kill: "Завершити",
        forceKill: "Примусово завершити",
        loadFailed: "Не вдалося прочитати список портів. Спробуйте оновити.",
        refresh: "Оновити", copyPort: "Копіювати порт", copyAddress: "Копіювати адресу:порт", terminateFormat: "Завершити %@?",
        terminateMessageFormat: "Це закриє порт %d, завершивши процес із PID %d.",
        hubDescription: "Переглядайте відкриті порти й, якщо встановлено функцію завершення процесів, завершуйте процеси, що їх використовують",
        allInterfaces: "Усі інтерфейси",
        allInterfacesHelp: "Очікує з’єднань на всіх мережевих інтерфейсах, тож інші пристрої в мережі, можливо, зможуть підключитися."
    )

    static let enUS = PortManagerFeatureStrings(title: "Port Manager", filter: "Filter by port, process, or PID", openFormat: "%d open", empty: "No listening ports found", emptyHint: "Try refreshing or changing your search.", listeningCaption: "Your listening ports", kill: "Kill", forceKill: "Force Kill", loadFailed: "Could not read listening ports. Try refreshing.", refresh: "Refresh", copyPort: "Copy port", copyAddress: "Copy address:port", terminateFormat: "Terminate %@?", terminateMessageFormat: "This closes port %d by terminating PID %d.", hubDescription: "View active listening ports and, with Kill Process installed, terminate the processes using them", allInterfaces: "All interfaces", allInterfacesHelp: "Listening on every network interface, so other devices on the network may be able to connect.")

    static let nl = PortManagerFeatureStrings(title: "Poortbeheer", filter: "Filter op poort, proces of PID", openFormat: "%d open", empty: "Geen luisterende poorten gevonden", emptyHint: "Probeer te vernieuwen of je zoekopdracht aan te passen.", listeningCaption: "Je luisterende poorten", kill: "Beëindig", forceKill: "Forceer beëindiging", loadFailed: "Luisterende poorten konden niet worden gelezen. Probeer te vernieuwen.", refresh: "Vernieuw", copyPort: "Kopieer poort", copyAddress: "Kopieer adres:poort", terminateFormat: "%@ beëindigen?", terminateMessageFormat: "Dit sluit poort %d door PID %d te beëindigen.", hubDescription: "Bekijk actieve luisterende poorten en beëindig de processen die ze gebruiken als ‘Beëindig proces’ is geïnstalleerd", allInterfaces: "Alle interfaces", allInterfacesHelp: "Luistert op elke netwerkinterface, waardoor andere apparaten op het netwerk mogelijk verbinding kunnen maken.")
    static let ptBR = PortManagerFeatureStrings(title: "Gerenciador de portas", filter: "Filtrar por porta, processo ou PID", openFormat: "%d abertas", empty: "Nenhuma porta de escuta encontrada", emptyHint: "Atualize ou altere a busca.", listeningCaption: "Suas portas de escuta", kill: "Encerrar", forceKill: "Forçar encerramento", loadFailed: "Não foi possível consultar as portas. Tente atualizar.", refresh: "Atualizar", copyPort: "Copiar porta", copyAddress: "Copiar endereço:porta", terminateFormat: "Encerrar %@?", terminateMessageFormat: "Isso fecha a porta %d encerrando o PID %d.", hubDescription: "Visualize portas de escuta ativas e, com Encerrar Processo instalado, encerre os processos que as utilizam", allInterfaces: "Todas as interfaces", allInterfacesHelp: "Escutando em todas as interfaces de rede, então outros dispositivos na rede podem conseguir se conectar.")
    static let tr = PortManagerFeatureStrings(title: "Port Yöneticisi", filter: "Port, işlem veya PID ile filtrele", openFormat: "%d açık", empty: "Dinleyen port bulunamadı", emptyHint: "Yenilemeyi veya aramanızı değiştirmeyi deneyin.", listeningCaption: "Kullanıcınızın dinleyen portları", kill: "Sonlandır", forceKill: "Zorla sonlandır", loadFailed: "Dinleyen portlar okunamadı. Yenilemeyi deneyin.", refresh: "Yenile", copyPort: "Portu kopyala", copyAddress: "Adres:port kopyala", terminateFormat: "%@ sonlandırılsın mı?", terminateMessageFormat: "Bu işlem PID %2$d sonlandırılarak %1$d portunu kapatır.", hubDescription: "Etkin dinleyen portları görüntüleyin ve İşlemi Sonlandır kuruluysa bunları kullanan işlemleri sonlandırın", allInterfaces: "Tüm arayüzler", allInterfacesHelp: "Tüm ağ arayüzlerinde dinliyor, bu yüzden ağdaki diğer cihazlar bağlanabilir.")
    static let ru = PortManagerFeatureStrings(title: "Диспетчер портов", filter: "Фильтр по порту, процессу или PID", openFormat: "%d открыто", empty: "Прослушиваемые порты не найдены", emptyHint: "Обновите список или измените поиск.", listeningCaption: "Ваши прослушиваемые порты", kill: "Завершить", forceKill: "Завершить принудительно", loadFailed: "Не удалось прочитать список портов. Попробуйте обновить.", refresh: "Обновить", copyPort: "Копировать порт", copyAddress: "Копировать адрес:порт", terminateFormat: "Завершить %@?", terminateMessageFormat: "Порт %d будет закрыт завершением PID %d.", hubDescription: "Просмотр активных прослушиваемых портов и, если установлен «Завершить процесс», завершение использующих их процессов", allInterfaces: "Все интерфейсы", allInterfacesHelp: "Прослушивает все сетевые интерфейсы, поэтому другие устройства в сети могут подключиться.")
    static let es = PortManagerFeatureStrings(title: "Gestor de puertos", filter: "Filtrar por puerto, proceso o PID", openFormat: "%d abiertos", empty: "No se encontraron puertos de escucha", emptyHint: "Actualiza o cambia la búsqueda.", listeningCaption: "Tus puertos de escucha", kill: "Cerrar", forceKill: "Forzar cierre", loadFailed: "No se pudieron consultar los puertos. Intenta actualizar.", refresh: "Actualizar", copyPort: "Copiar puerto", copyAddress: "Copiar dirección:puerto", terminateFormat: "¿Cerrar %@?", terminateMessageFormat: "Esto cierra el puerto %d terminando el PID %d.", hubDescription: "Consulta los puertos de escucha activos y, con Finalizar Proceso instalado, finaliza los procesos que los utilizan", allInterfaces: "Todas las interfaces", allInterfacesHelp: "Escucha en todas las interfaces de red, así que otros dispositivos de la red podrían conectarse.")
    static let ca = PortManagerFeatureStrings(title: "Gestor de ports", filter: "Filtra per port, procés o PID", openFormat: "Oberts: %d", empty: "No s’ha trobat cap port en escolta", emptyHint: "Prova d’actualitzar o de canviar la cerca.", listeningCaption: "Ports en escolta", kill: "Finalitza", forceKill: "Força la finalització", loadFailed: "No s’han pogut llegir els ports en escolta. Prova d’actualitzar.", refresh: "Actualitza", copyPort: "Copia el port", copyAddress: "Copia l’adreça:port", terminateFormat: "Vols finalitzar %@?", terminateMessageFormat: "Això tanca el port %d perquè finalitza el PID %d.", hubDescription: "Mostra els ports actius en escolta i, amb la funció “Finalitza processos” instal·lada, finalitza els processos que els fan servir", allInterfaces: "Totes les interfícies", allInterfacesHelp: "En escolta a totes les interfícies de xarxa, de manera que altres dispositius de la xarxa s’hi poden connectar.")
    static let sk = PortManagerFeatureStrings(title: "Správca portov", filter: "Filtrovať podľa portu, procesu alebo PID", openFormat: "Otvorené: %d", empty: "Nenašli sa žiadne počúvajúce porty", emptyHint: "Skúste obnoviť alebo zmeniť vyhľadávanie.", listeningCaption: "Vaše počúvajúce porty", kill: "Ukončiť", forceKill: "Vynútiť ukončenie", loadFailed: "Nepodarilo sa načítať počúvajúce porty. Skúste obnoviť.", refresh: "Obnoviť", copyPort: "Kopírovať port", copyAddress: "Kopírovať adresu:port", terminateFormat: "Ukončiť %@?", terminateMessageFormat: "Týmto sa zatvorí port %d ukončením PID %d.", hubDescription: "Zobrazte aktívne počúvajúce porty a s nainštalovanou funkciou Ukončiť proces ukončite procesy, ktoré ich používajú", allInterfaces: "Všetky rozhrania", allInterfacesHelp: "Počúva na všetkých sieťových rozhraniach, takže sa môžu pripojiť aj iné zariadenia v sieti.")

    static let cs = PortManagerFeatureStrings(title: "Správce portů", filter: "Filtrovat podle portu, procesu nebo PID", openFormat: "Otevřené: %d", empty: "Nebyly nalezeny žádné naslouchající porty", emptyHint: "Zkuste obnovit nebo změnit vyhledávání.", listeningCaption: "Vaše naslouchající porty", kill: "Ukončit", forceKill: "Vynutit ukončení", loadFailed: "Nepodařilo se načíst naslouchající porty. Zkuste obnovit.", refresh: "Obnovit", copyPort: "Kopírovat port", copyAddress: "Kopírovat adresu:port", terminateFormat: "Ukončit %@?", terminateMessageFormat: "Tímto se zavře port %d ukončením PID %d.", hubDescription: "Zobrazte aktivní naslouchající porty a s nainstalovanou funkcí Ukončit proces ukončete procesy, které je používají", allInterfaces: "Všechna rozhraní", allInterfacesHelp: "Naslouchá na všech síťových rozhraních, takže se mohou připojit i jiná zařízení v síti.")
    static let de = PortManagerFeatureStrings(title: "Portverwaltung", filter: "Nach Port, Prozess oder PID filtern", openFormat: "%d offen", empty: "Keine lauschenden Ports gefunden", emptyHint: "Aktualisiere die Liste oder ändere die Suche.", listeningCaption: "Deine lauschenden Ports", kill: "Beenden", forceKill: "Sofort beenden", loadFailed: "Die Ports konnten nicht abgefragt werden. Versuche es erneut.", refresh: "Aktualisieren", copyPort: "Port kopieren", copyAddress: "Adresse:Port kopieren", terminateFormat: "%@ beenden?", terminateMessageFormat: "Port %d wird durch Beenden von PID %d geschlossen.", hubDescription: "Aktive lauschende Ports anzeigen und, wenn Prozess beenden installiert ist, die zugehörigen Prozesse beenden", allInterfaces: "Alle Schnittstellen", allInterfacesHelp: "Lauscht auf allen Netzwerkschnittstellen, daher können sich andere Geräte im Netzwerk möglicherweise verbinden.")
    static let fr = PortManagerFeatureStrings(title: "Gestionnaire de ports", filter: "Filtrer par port, processus ou PID", openFormat: "%d ouverts", empty: "Aucun port en écoute trouvé", emptyHint: "Actualisez ou modifiez votre recherche.", listeningCaption: "Vos ports en écoute", kill: "Quitter", forceKill: "Forcer l’arrêt", loadFailed: "Impossible de consulter les ports. Essayez d’actualiser.", refresh: "Actualiser", copyPort: "Copier le port", copyAddress: "Copier l’adresse:port", terminateFormat: "Arrêter %@ ?", terminateMessageFormat: "Le port %d sera fermé en arrêtant le PID %d.", hubDescription: "Affichez les ports en écoute actifs et, avec Forcer à quitter installé, arrêtez les processus qui les utilisent", allInterfaces: "Toutes les interfaces", allInterfacesHelp: "En écoute sur toutes les interfaces réseau, d’autres appareils du réseau peuvent donc s’y connecter.")
    static let it = PortManagerFeatureStrings(title: "Gestore porte", filter: "Filtra per porta, processo o PID", openFormat: "%d aperte", empty: "Nessuna porta in ascolto trovata", emptyHint: "Aggiorna o modifica la ricerca.", listeningCaption: "Le tue porte in ascolto", kill: "Termina", forceKill: "Termina forzatamente", loadFailed: "Impossibile leggere le porte in ascolto. Prova ad aggiornare.", refresh: "Aggiorna", copyPort: "Copia porta", copyAddress: "Copia indirizzo:porta", terminateFormat: "Terminare %@?", terminateMessageFormat: "La porta %d verrà chiusa terminando il PID %d.", hubDescription: "Visualizza le porte in ascolto attive e, con Termina Processo installato, termina i processi che le utilizzano", allInterfaces: "Tutte le interfacce", allInterfacesHelp: "In ascolto su tutte le interfacce di rete, quindi altri dispositivi della rete potrebbero connettersi.")
    static let ja = PortManagerFeatureStrings(title: "ポートマネージャー", filter: "ポート、プロセス、PIDで絞り込む", openFormat: "%d 個が開いています", empty: "待ち受けポートがありません", emptyHint: "更新するか検索条件を変更してください。", listeningCaption: "あなたの待ち受けポート", kill: "終了", forceKill: "強制終了", loadFailed: "待ち受けポートを取得できませんでした。更新してください。", refresh: "更新", copyPort: "ポートをコピー", copyAddress: "アドレス:ポートをコピー", terminateFormat: "%@を終了しますか？", terminateMessageFormat: "PID %2$dを終了してポート%1$dを閉じます。", hubDescription: "アクティブな待機ポートを確認し、「プロセスを強制終了」がインストールされていれば、それらを使用しているプロセスを終了します", allInterfaces: "すべてのインターフェイス", allInterfacesHelp: "すべてのネットワークインターフェイスで待ち受けているため、同じネットワーク上の他のデバイスから接続できる可能性があります。")
    static let ko = PortManagerFeatureStrings(title: "포트 관리자", filter: "포트, 프로세스 또는 PID로 필터링", openFormat: "%d개 열림", empty: "수신 대기 중인 포트가 없습니다", emptyHint: "새로 고치거나 검색어를 변경해 보세요.", listeningCaption: "내 수신 대기 포트", kill: "종료", forceKill: "강제 종료", loadFailed: "수신 대기 포트를 확인할 수 없습니다. 새로 고쳐 보세요.", refresh: "새로 고침", copyPort: "포트 복사", copyAddress: "주소:포트 복사", terminateFormat: "%@을(를) 종료할까요?", terminateMessageFormat: "PID %2$d을(를) 종료하여 포트 %1$d을(를) 닫습니다.", hubDescription: "활성 수신 대기 포트를 확인하고, 프로세스 종료가 설치되어 있으면 이를 사용하는 프로세스를 종료합니다", allInterfaces: "모든 인터페이스", allInterfacesHelp: "모든 네트워크 인터페이스에서 수신 대기 중이므로 같은 네트워크의 다른 기기가 연결할 수 있습니다.")
    static let zhHans = PortManagerFeatureStrings(title: "端口管理器", filter: "按端口、进程或 PID 筛选", openFormat: "%d 个开放", empty: "未找到监听端口", emptyHint: "尝试刷新或更改搜索条件。", listeningCaption: "你的监听端口", kill: "终止", forceKill: "强制终止", loadFailed: "无法读取监听端口。请尝试刷新。", refresh: "刷新", copyPort: "复制端口", copyAddress: "复制地址:端口", terminateFormat: "要终止 %@ 吗？", terminateMessageFormat: "终止 PID %2$d 将关闭端口 %1$d。", hubDescription: "查看活动的监听端口，并在已安装“结束进程”时终止使用它们的进程", allInterfaces: "所有接口", allInterfacesHelp: "正在所有网络接口上监听，同一网络中的其他设备可能可以连接。")
    static let zhTW = PortManagerFeatureStrings(title: "連接埠管理器", filter: "依連接埠、程序或 PID 篩選", openFormat: "%d 個開啟", empty: "找不到監聽中的連接埠", emptyHint: "請嘗試重新整理或變更搜尋條件。", listeningCaption: "您的監聽中連接埠", kill: "結束", forceKill: "強制結束", loadFailed: "無法讀取監聽中的連接埠。請嘗試重新整理。", refresh: "重新整理", copyPort: "複製連接埠", copyAddress: "複製位址:連接埠", terminateFormat: "要結束 %@ 嗎？", terminateMessageFormat: "結束 PID %2$d 將關閉連接埠 %1$d。", hubDescription: "檢視使用中的監聽連接埠，並在已安裝「結束處理程序」時結束使用它們的程序", allInterfaces: "所有介面", allInterfacesHelp: "正在所有網路介面上監聽，同一網路中的其他裝置可能可以連線。")
    static let zhHK = PortManagerFeatureStrings(title: "連接埠管理員", filter: "按連接埠、程序或 PID 篩選", openFormat: "%d 個開啟", empty: "找不到監聽中的連接埠", emptyHint: "請嘗試重新整理或變更搜尋條件。", listeningCaption: "您的監聽中連接埠", kill: "結束", forceKill: "強制結束", loadFailed: "無法讀取監聽中的連接埠。請嘗試重新整理。", refresh: "重新整理", copyPort: "複製連接埠", copyAddress: "複製位址:連接埠", terminateFormat: "要結束 %@ 嗎？", terminateMessageFormat: "結束 PID %2$d 會關閉連接埠 %1$d。", hubDescription: "檢視使用中的監聽連接埠，並在已安裝「結束處理程序」時結束使用它們的程序", allInterfaces: "所有介面", allInterfacesHelp: "正在所有網絡介面上監聽，同一網絡中的其他裝置可能可以連線。")
}


// MARK: - Mixer screen sharing

struct MixerScreenSharingStrings {
    let allowVolumeControl: String
    let protectedCaption: String
    let sharingWarning: String

    static func localized(_ language: AppLanguage) -> MixerScreenSharingStrings {
        switch language {
        case .enUS: return .init(
            allowVolumeControl: "Allow volume control",
            protectedCaption: "Volume control is off to prevent echo when sharing audio.",
            sharingWarning: "Turn off volume control before sharing audio to avoid echo.")
        case .nl: return .init(
            allowVolumeControl: "Sta volumeregeling toe",
            protectedCaption: "Volumeregeling staat uit om echo bij het delen van audio te voorkomen.",
            sharingWarning: "Schakel volumeregeling uit voordat je audio deelt om echo te voorkomen.")
        case .ptBR: return .init(
            allowVolumeControl: "Permitir controle de volume",
            protectedCaption: "O controle de volume está desativado para evitar eco ao compartilhar áudio.",
            sharingWarning: "Desative o controle de volume antes de compartilhar áudio para evitar eco.")
        case .tr: return .init(
            allowVolumeControl: "Ses düzeyi kontrolüne izin ver",
            protectedCaption: "Ses paylaşırken yankıyı önlemek için ses düzeyi kontrolü kapalı.",
            sharingWarning: "Yankıyı önlemek için ses paylaşmadan önce ses düzeyi kontrolünü kapatın.")
        case .ru: return .init(
            allowVolumeControl: "Разрешить регулировку громкости",
            protectedCaption: "Регулировка громкости отключена, чтобы избежать эха при передаче звука.",
            sharingWarning: "Отключите регулировку громкости перед передачей звука, чтобы избежать эха.")
        case .es: return .init(
            allowVolumeControl: "Permitir el control de volumen",
            protectedCaption: "El control de volumen está desactivado para evitar eco al compartir audio.",
            sharingWarning: "Desactiva el control de volumen antes de compartir audio para evitar eco.")
        case .ca: return .init(
            allowVolumeControl: "Permet el control de volum",
            protectedCaption: "El control de volum està desactivat per evitar l’eco en compartir àudio.",
            sharingWarning: "Desactiva el control de volum abans de compartir àudio per evitar l’eco.")
        case .sk: return .init(
            allowVolumeControl: "Povoliť ovládanie hlasitosti",
            protectedCaption: "Ovládanie hlasitosti je vypnuté, aby pri zdieľaní zvuku nevznikala ozvena.",
            sharingWarning: "Pred zdieľaním zvuku vypnite ovládanie hlasitosti, aby nevznikala ozvena.")
        case .cs: return .init(
            allowVolumeControl: "Povolit ovládání hlasitosti",
            protectedCaption: "Ovládání hlasitosti je vypnuté, aby při sdílení zvuku nevznikala ozvěna.",
            sharingWarning: "Před sdílením zvuku vypněte ovládání hlasitosti, aby nevznikala ozvěna.")
        case .de: return .init(
            allowVolumeControl: "Lautstärkeregelung erlauben",
            protectedCaption: "Die Lautstärkeregelung ist aus, um Echo beim Teilen von Audio zu vermeiden.",
            sharingWarning: "Schalte die Lautstärkeregelung vor dem Teilen von Audio aus, um Echo zu vermeiden.")
        case .fr: return .init(
            allowVolumeControl: "Autoriser le réglage du volume",
            protectedCaption: "Le réglage du volume est désactivé pour éviter l’écho lors du partage audio.",
            sharingWarning: "Désactivez le réglage du volume avant de partager l’audio pour éviter l’écho.")
        case .it: return .init(
            allowVolumeControl: "Consenti il controllo del volume",
            protectedCaption: "Il controllo del volume è disattivato per evitare l’eco durante la condivisione audio.",
            sharingWarning: "Disattiva il controllo del volume prima di condividere l’audio per evitare l’eco.")
        case .ja: return .init(
            allowVolumeControl: "音量調整を許可",
            protectedCaption: "音声共有時のエコーを防ぐため、音量調整は無効になっています。",
            sharingWarning: "エコーを防ぐため、音声を共有する前に音量調整を無効にしてください。")
        case .ko: return .init(
            allowVolumeControl: "음량 조절 허용",
            protectedCaption: "오디오 공유 시 에코를 방지하기 위해 음량 조절이 꺼져 있습니다.",
            sharingWarning: "에코를 방지하려면 오디오를 공유하기 전에 음량 조절을 끄세요.")
        case .uk: return .init(
            allowVolumeControl: "Дозволити регулювання гучності",
            protectedCaption: "Регулювання гучності вимкнено, щоб уникнути відлуння під час передавання звуку.",
            sharingWarning: "Вимкніть регулювання гучності перед передаванням звуку, щоб уникнути відлуння.")
        case .zhHans: return .init(
            allowVolumeControl: "允许音量控制",
            protectedCaption: "音量控制已关闭，以防止共享音频时产生回声。",
            sharingWarning: "共享音频前请关闭音量控制，以避免回声。")
        case .zhTW: return .init(
            allowVolumeControl: "允許音量控制",
            protectedCaption: "音量控制已關閉，以防止分享音訊時產生回音。",
            sharingWarning: "分享音訊前請關閉音量控制，以避免回音。")
        case .zhHK: return .init(
            allowVolumeControl: "允許音量控制",
            protectedCaption: "音量控制已關閉，以防止分享音訊時產生回音。",
            sharingWarning: "分享音訊前請關閉音量控制，以避免回音。")
        }
    }
}


// MARK: - Graph scale

struct GraphScaleStrings {
    let title: String

    static func localized(_ language: AppLanguage) -> GraphScaleStrings {
        switch language {
        case .enUS: return .init(title: "Show graph scale")
        case .nl: return .init(title: "Toon grafiekschaal")
        case .ptBR: return .init(title: "Mostrar escala dos gráficos")
        case .tr: return .init(title: "Grafik ölçeğini göster")
        case .ru: return .init(title: "Показывать шкалу графиков")
        case .es: return .init(title: "Mostrar escala de las gráficas")
        case .ca: return .init(title: "Mostra l’escala dels gràfics")
        case .sk: return .init(title: "Zobraziť mierku grafov")
        case .cs: return .init(title: "Zobrazit měřítko grafů")
        case .de: return .init(title: "Diagrammskala anzeigen")
        case .fr: return .init(title: "Afficher l’échelle des graphiques")
        case .it: return .init(title: "Mostra la scala dei grafici")
        case .ja: return .init(title: "グラフの上限を表示")
        case .ko: return .init(title: "그래프 상한 표시")
        case .uk: return .init(title: "Показувати шкалу графіків")
        case .zhHans: return .init(title: "显示图表上限")
        case .zhTW: return .init(title: "顯示圖表上限")
        case .zhHK: return .init(title: "顯示圖表上限")
        }
    }
}



// MARK: - Recorder export

struct RecorderExportStrings {
    let speed: String
    let custom: String
    let duration: String
    let previewNote: String
}

extension FeatureStrings {
    static func recorderExport(_ language: AppLanguage) -> RecorderExportStrings {
        switch language {
        case .enUS:
            return RecorderExportStrings(
                speed: "Export speed", custom: "Custom speed", duration: "Export duration",
                previewNote: "Applies to video, GIF and shared links. The editing preview stays at 1×; the original recording is unchanged.")
        case .nl:
            return RecorderExportStrings(
                speed: "Exportsnelheid", custom: "Aangepaste snelheid", duration: "Exportduur",
                previewNote: "Geldt voor video, GIF en gedeelde links. De bewerkingsvoorvertoning blijft op 1×. De oorspronkelijke opname blijft ongewijzigd.")
        case .ptBR:
            return RecorderExportStrings(
                speed: "Velocidade de exportação", custom: "Velocidade personalizada", duration: "Duração exportada",
                previewNote: "Vale para vídeo, GIF e links compartilhados. A prévia de edição continua em 1×; a gravação original não muda.")
        case .tr:
            return RecorderExportStrings(
                speed: "Dışa aktarma hızı", custom: "Özel hız", duration: "Dışa aktarılan süre",
                previewNote: "Video, GIF ve paylaşılan bağlantılara uygulanır. Düzenleme önizlemesi 1× hızında kalır; orijinal kayıt değişmez.")
        case .ru:
            return RecorderExportStrings(
                speed: "Скорость экспорта", custom: "Своя скорость", duration: "Длительность экспорта",
                previewNote: "Применяется к видео, GIF и общим ссылкам. Предпросмотр остаётся на скорости 1×; исходная запись не меняется.")
        case .es:
            return RecorderExportStrings(
                speed: "Velocidad de exportación", custom: "Velocidad personalizada", duration: "Duración exportada",
                previewNote: "Se aplica a vídeos, GIF y enlaces compartidos. La vista previa sigue a 1×; la grabación original no cambia.")
        case .ca:
            return RecorderExportStrings(
                speed: "Velocitat del vídeo", custom: "Velocitat personalitzada", duration: "Durada del vídeo",
                previewNote: "S’aplica als vídeos, als GIF i als enllaços compartits. La previsualització d’edició es manté a 1×; la gravació original no canvia.")
        case .sk:
            return RecorderExportStrings(
                speed: "Rýchlosť exportu", custom: "Vlastná rýchlosť", duration: "Dĺžka exportu",
                previewNote: "Platí pre video, GIF a zdieľané odkazy. Náhľad úprav zostáva na 1×, pôvodná nahrávka sa nemení.")
        case .cs:
            return RecorderExportStrings(
                speed: "Rychlost exportu", custom: "Vlastní rychlost", duration: "Délka exportu",
                previewNote: "Platí pro video, GIF a sdílené odkazy. Náhled úprav zůstává na 1×, původní nahrávka se nemění.")
        case .de:
            return RecorderExportStrings(
                speed: "Exportgeschwindigkeit", custom: "Eigene Geschwindigkeit", duration: "Exportdauer",
                previewNote: "Gilt für Videos, GIFs und geteilte Links. Die Bearbeitungsvorschau bleibt bei 1×; die Originalaufnahme bleibt unverändert.")
        case .fr:
            return RecorderExportStrings(
                speed: "Vitesse d’exportation", custom: "Vitesse personnalisée", duration: "Durée exportée",
                previewNote: "S’applique aux vidéos, GIF et liens partagés. L’aperçu de montage reste à 1× ; l’enregistrement original reste inchangé.")
        case .it:
            return RecorderExportStrings(
                speed: "Velocità di esportazione", custom: "Velocità personalizzata", duration: "Durata esportata",
                previewNote: "Si applica a video, GIF e link condivisi. L’anteprima di modifica resta a 1×; la registrazione originale non cambia.")
        case .ja:
            return RecorderExportStrings(
                speed: "書き出し速度", custom: "カスタム速度", duration: "書き出し後の長さ",
                previewNote: "動画、GIF、共有リンクに適用されます。編集プレビューは1×のままで、元の録画は変更されません。")
        case .ko:
            return RecorderExportStrings(
                speed: "내보내기 속도", custom: "사용자 지정 속도", duration: "내보내기 재생 시간",
                previewNote: "동영상, GIF 및 공유 링크에 적용됩니다. 편집 미리보기는 1×로 유지되며 원본 녹화는 변경되지 않습니다.")
        case .uk:
            return RecorderExportStrings(
                speed: "Швидкість експорту", custom: "Власна швидкість", duration: "Тривалість експорту",
                previewNote: "Застосовується до відео, GIF і спільних посилань. Попередній перегляд під час редагування залишається на швидкості 1×; оригінальний запис не змінюється.")
        case .zhHans:
            return RecorderExportStrings(
                speed: "导出速度", custom: "自定义速度", duration: "导出时长",
                previewNote: "适用于视频、GIF 和分享链接。编辑预览保持 1×，原始录制不会改变。")
        case .zhTW:
            return RecorderExportStrings(
                speed: "匯出速度", custom: "自訂速度", duration: "匯出長度",
                previewNote: "適用於影片、GIF 和分享連結。編輯預覽維持 1×，原始錄影不會變更。")
        case .zhHK:
            return RecorderExportStrings(
                speed: "匯出速度", custom: "自訂速度", duration: "匯出長度",
                previewNote: "適用於影片、GIF 和分享連結。編輯預覽維持 1×，原始錄影不會改變。")
        }
    }
}


// MARK: - Settings navigation

struct SettingsNavigationStrings {
    let go: String
    let back: String
    let forward: String
    /// The names macOS gives its own sidebar command in each language.
    let showSidebar: String
    let hideSidebar: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return Self(go: "Go", back: "Back", forward: "Forward",
                        showSidebar: "Show Sidebar", hideSidebar: "Hide Sidebar")
        case .nl:
            return Self(go: "Ga", back: "Vorige", forward: "Volgende",
                        showSidebar: "Toon navigatiekolom", hideSidebar: "Verberg navigatiekolom")
        case .ptBR:
            return Self(go: "Ir", back: "Voltar", forward: "Avançar",
                        showSidebar: "Mostrar Barra Lateral", hideSidebar: "Ocultar Barra Lateral")
        case .tr:
            return Self(go: "Git", back: "Geri", forward: "İleri",
                        showSidebar: "Kenar Çubuğunu Göster", hideSidebar: "Kenar Çubuğunu Gizle")
        case .ru:
            return Self(go: "Переход", back: "Назад", forward: "Вперёд",
                        showSidebar: "Показать боковое меню", hideSidebar: "Скрыть боковое меню")
        case .es:
            return Self(go: "Ir", back: "Atrás", forward: "Adelante",
                        showSidebar: "Mostrar barra lateral", hideSidebar: "Ocultar barra lateral")
        case .ca:
            return Self(go: "Ves‑hi", back: "Enrere", forward: "Endavant",
                        showSidebar: "Mostra la barra lateral", hideSidebar: "Oculta la barra lateral")
        case .sk:
            return Self(go: "Prejsť", back: "Späť", forward: "Vpred",
                        showSidebar: "Zobraziť postranný panel", hideSidebar: "Skryť postranný panel")
        case .cs:
            return Self(go: "Přejít", back: "Zpět", forward: "Vpřed",
                        showSidebar: "Zobrazit boční panel", hideSidebar: "Skrýt boční panel")
        case .de:
            return Self(go: "Gehe zu", back: "Zurück", forward: "Vorwärts",
                        showSidebar: "Seitenleiste einblenden", hideSidebar: "Seitenleiste ausblenden")
        case .fr:
            return Self(go: "Aller", back: "Précédent", forward: "Suivant",
                        showSidebar: "Afficher la barre latérale", hideSidebar: "Masquer la barre latérale")
        case .it:
            return Self(go: "Vai", back: "Indietro", forward: "Avanti",
                        showSidebar: "Mostra barra laterale", hideSidebar: "Nascondi barra laterale")
        case .ja:
            return Self(go: "移動", back: "戻る", forward: "進む",
                        showSidebar: "サイドバーを表示", hideSidebar: "サイドバーを非表示")
        case .ko:
            return Self(go: "이동", back: "뒤로", forward: "앞으로",
                        showSidebar: "사이드바 보기", hideSidebar: "사이드바 가리기")
        case .uk:
            return Self(go: "Перейти", back: "Назад", forward: "Уперед",
                        showSidebar: "Показати бічну панель", hideSidebar: "Сховати бічну панель")
        case .zhHans:
            return Self(go: "前往", back: "后退", forward: "前进",
                        showSidebar: "显示边栏", hideSidebar: "隐藏边栏")
        case .zhTW, .zhHK:
            return Self(go: "前往", back: "上一頁", forward: "下一頁",
                        showSidebar: "顯示側邊欄", hideSidebar: "隱藏側邊欄")
        }
    }
}


// MARK: - Switcher shortcut

struct SwitcherShortcutStrings {
    let allWindows: String
    let allWindowsCaption: String
}

extension FeatureStrings {
    static func switcherShortcuts(_ language: AppLanguage) -> SwitcherShortcutStrings {
        switch language {
        case .enUS:
            return .init(allWindows: "All windows",
                         allWindowsCaption: "Use a separate shortcut to cycle through windows from all apps in any layout. Your window filters still apply.")
        case .nl:
            return .init(allWindows: "Alle vensters",
                         allWindowsCaption: "Gebruik een aparte sneltoets om vensters van alle apps in elke indeling te doorlopen. Je vensterfilters blijven gelden.")
        case .ptBR:
            return .init(allWindows: "Todas as janelas",
                         allWindowsCaption: "Use um atalho separado para percorrer janelas de todos os apps em qualquer layout. Os filtros de janelas continuam valendo.")
        case .tr:
            return .init(allWindows: "Tüm pencereler",
                         allWindowsCaption: "Her düzende tüm uygulamaların pencereleri arasında geçiş yapmak için ayrı bir kısayol kullanın. Pencere filtreleriniz geçerli kalır.")
        case .ru:
            return .init(allWindows: "Все окна",
                         allWindowsCaption: "Используйте отдельное сочетание клавиш для переключения между окнами всех приложений при любом виде переключателя. Фильтры окон продолжают действовать.")
        case .es:
            return .init(allWindows: "Todas las ventanas",
                         allWindowsCaption: "Usa un atajo independiente para recorrer las ventanas de todas las apps con cualquier diseño. Los filtros de ventanas siguen aplicándose.")
        case .ca:
            return .init(allWindows: "Totes les finestres",
                         allWindowsCaption: "Utilitza una drecera a part per recórrer les finestres de totes les apps amb qualsevol disposició. Els filtres de finestres continuen actius.")
        case .sk:
            return .init(allWindows: "Všetky okná",
                         allWindowsCaption: "Samostatnou skratkou prepínajte medzi oknami všetkých aplikácií v ľubovoľnom rozložení. Filtre okien platia naďalej.")
        case .cs:
            return .init(allWindows: "Všechna okna",
                         allWindowsCaption: "Samostatnou zkratkou přepínejte mezi okny všech aplikací v libovolném rozložení. Filtry oken platí nadále.")
        case .de:
            return .init(allWindows: "Alle Fenster",
                         allWindowsCaption: "Mit einem eigenen Tastenkürzel durch die Fenster aller Apps wechseln, in jedem Layout. Deine Fensterfilter gelten weiterhin.")
        case .fr:
            return .init(allWindows: "Toutes les fenêtres",
                         allWindowsCaption: "Utilisez un raccourci distinct pour parcourir les fenêtres de toutes les apps, quelle que soit la disposition. Vos filtres de fenêtres restent actifs.")
        case .it:
            return .init(allWindows: "Tutte le finestre",
                         allWindowsCaption: "Usa una scorciatoia separata per scorrere le finestre di tutte le app in qualsiasi layout. I filtri delle finestre restano attivi.")
        case .ja:
            return .init(allWindows: "すべてのウインドウ",
                         allWindowsCaption: "専用のショートカットで、どのレイアウトでもすべてのアプリのウインドウを順に切り替えます。ウインドウのフィルタは引き続き適用されます。")
        case .ko:
            return .init(allWindows: "모든 윈도우",
                         allWindowsCaption: "별도의 단축키로 모든 레이아웃에서 모든 앱의 윈도우를 차례로 전환합니다. 윈도우 필터는 계속 적용됩니다.")
        case .zhHans:
            return .init(allWindows: "所有窗口",
                         allWindowsCaption: "使用独立快捷键，在任意布局中依次切换所有应用的窗口。窗口筛选条件仍然适用。")
        case .zhTW:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依序切換所有 App 的視窗。視窗篩選條件仍然適用。")
        case .zhHK:
            return .init(allWindows: "所有視窗",
                         allWindowsCaption: "使用獨立快捷鍵，在任何版面配置中依次切換所有 App 的視窗。視窗篩選條件仍然適用。")
        case .uk:
            return .init(allWindows: "Усі вікна",
                         allWindowsCaption: "Використовуйте окреме сполучення клавіш для перемикання між вікнами всіх програм у будь-якому вигляді перемикача. Фільтри вікон діють і надалі.")
        }
    }
}


// MARK: - Window directional

struct WindowDirectionalStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowDirectionalStrings {
        switch language {
        case .enUS: return .init(title: "Shortcut + pointer layout", caption: "Hold the shortcut, move the pointer toward an edge or corner, then release to place the active window.")
        case .nl: return .init(title: "Vensterindeling met sneltoets en aanwijzer", caption: "Houd de sneltoets ingedrukt, beweeg de aanwijzer naar een rand of hoek en laat los om het actieve venster te plaatsen.")
        case .ptBR: return .init(title: "Atalho + ponteiro", caption: "Segure o atalho, mova o ponteiro para uma borda ou canto e solte para posicionar a janela ativa.")
        case .tr: return .init(title: "Kestirme + işaretçi düzeni", caption: "Kestirmeyi basılı tutun, işaretçiyi bir kenara veya köşeye götürün ve etkin pencereyi yerleştirmek için bırakın.")
        case .ru: return .init(title: "Сочетание + указатель", caption: "Удерживайте сочетание, переместите указатель к краю или углу и отпустите, чтобы разместить активное окно.")
        case .es: return .init(title: "Atajo + puntero", caption: "Mantén el atajo, mueve el puntero hacia un borde o esquina y suéltalo para colocar la ventana activa.")
        case .ca: return .init(title: "Disposició amb drecera + punter", caption: "Mantén premuda la drecera, mou el punter cap a una vora o un angle i deixa-la anar per col·locar la finestra activa.")
        case .sk: return .init(title: "Skratka + kurzor", caption: "Podržte skratku, presuňte kurzor k okraju alebo rohu a uvoľnením umiestnite aktívne okno.")
        case .cs: return .init(title: "Zkratka + kurzor", caption: "Podržte zkratku, přesuňte kurzor k okraji nebo rohu a uvolněním umístěte aktivní okno.")
        case .de: return .init(title: "Kürzel + Zeiger", caption: "Kürzel halten, Zeiger zu einem Rand oder einer Ecke bewegen und loslassen, um das aktive Fenster anzuordnen.")
        case .fr: return .init(title: "Raccourci + pointeur", caption: "Maintenez le raccourci, déplacez le pointeur vers un bord ou un coin, puis relâchez pour placer la fenêtre active.")
        case .it: return .init(title: "Scorciatoia + puntatore", caption: "Tieni premuta la scorciatoia, sposta il puntatore verso un bordo o angolo e rilascia per posizionare la finestra attiva.")
        case .ja: return .init(title: "ショートカット＋ポインタ配置", caption: "ショートカットを押したままポインタを端または角へ動かし、放すとアクティブウインドウを配置します。")
        case .ko: return .init(title: "단축키 + 포인터 배치", caption: "단축키를 누른 채 포인터를 가장자리나 모서리로 이동한 다음 놓아 활성 윈도우를 배치합니다.")
        case .zhHans: return .init(title: "快捷键 + 鼠标布局", caption: "按住快捷键，将鼠标移向屏幕边缘或角落，松开后摆放当前窗口。")
        case .zhTW: return .init(title: "快速鍵 + 滑鼠配置", caption: "按住快速鍵，將滑鼠移向螢幕邊緣或角落，放開後配置目前視窗。")
        case .zhHK: return .init(title: "快捷鍵 + 滑鼠配置", caption: "按住快捷鍵，將滑鼠移向螢幕邊緣或角落，放開後配置目前視窗。")
        case .uk: return .init(title: "Скорочення + вказівник", caption: "Утримуйте клавіатурне скорочення, перемістіть вказівник до краю або кута екрана та відпустіть, щоб розмістити активне вікно.")
        }
    }
}


// MARK: - Window Stage Manager

struct WindowStageManagerStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowStageManagerStrings {
        switch language {
        case .enUS: return .init(title: "Reserve space for Stage Manager", caption: "Keep recent apps visible when maximizing or arranging windows, while Stage Manager and Show recent apps are on.")
        case .nl: return .init(title: "Reserveer ruimte voor Stage Manager", caption: "Houd recente apps zichtbaar bij maximaliseren of ordenen van vensters zolang Stage Manager en ‘Toon recente apps’ aanstaan.")
        case .ptBR: return .init(title: "Reservar espaço para o Organizador Visual", caption: "Mantenha os apps recentes visíveis ao maximizar ou organizar janelas, quando o Organizador Visual e Mostrar apps recentes estiverem ativados.")
        case .tr: return .init(title: "Sahne Yöneticisi için yer ayır", caption: "Sahne Yöneticisi ve Son uygulamaları göster açıkken pencereleri büyütürken veya düzenlerken son uygulamaları görünür tutar.")
        case .ru: return .init(title: "Оставлять место для Постановщика", caption: "Сохраняет недавние приложения видимыми при разворачивании и размещении окон, если Постановщик и показ недавних приложений включены.")
        case .es: return .init(title: "Reservar espacio para el Organizador Visual", caption: "Mantiene las apps recientes visibles al maximizar u organizar ventanas, cuando el Organizador Visual y Mostrar apps recientes están activados.")
        case .ca: return .init(title: "Reserva espai per a l’organitzador visual", caption: "Manté visibles les apps recents en maximitzar o organitzar finestres, mentre l’organitzador visual i “Mostra les apps recents” estan activats.")
        case .sk: return .init(title: "Vyhradiť miesto pre Stage Manager", caption: "Pri maximalizovaní alebo usporiadaní okien ponechá nedávne apky viditeľné, keď je zapnutý Stage Manager a zobrazovanie nedávnych apiek.")
        case .cs: return .init(title: "Vyhradit místo pro Stage Manager", caption: "Při maximalizaci nebo uspořádání oken ponechá nedávné aplikace viditelné, když je zapnutý Stage Manager a zobrazování nedávných aplikací.")
        case .de: return .init(title: "Platz für Stage Manager reservieren", caption: "Hält zuletzt verwendete Apps beim Maximieren oder Anordnen von Fenstern sichtbar, wenn Stage Manager und die Anzeige letzter Apps aktiviert sind.")
        case .fr: return .init(title: "Réserver de l’espace pour Stage Manager", caption: "Garde les apps récentes visibles lors de l’agrandissement ou de l’organisation des fenêtres, si Stage Manager et l’affichage des apps récentes sont activés.")
        case .it: return .init(title: "Riserva spazio per Stage Manager", caption: "Mantiene visibili le app recenti quando ingrandisci o disponi le finestre, se Stage Manager e Mostra app recenti sono attivi.")
        case .ja: return .init(title: "ステージマネージャの領域を確保", caption: "ステージマネージャと最近使ったアプリケーションの表示が有効な場合、ウインドウを最大化・配置しても最近使ったアプリを表示したままにします。")
        case .ko: return .init(title: "스테이지 매니저 공간 확보", caption: "스테이지 매니저와 최근 사용한 앱 표시가 켜져 있으면 윈도우를 최대화하거나 배치할 때 최근 앱을 계속 표시합니다.")
        case .zhHans: return .init(title: "为台前调度预留空间", caption: "开启台前调度和显示最近使用的 App 时，最大化或排列窗口仍保留最近使用的 App 列表。")
        case .zhTW: return .init(title: "為幕前調度保留空間", caption: "開啟幕前調度和顯示最近使用的 App 時，最大化或排列視窗仍保留最近使用的 App 列表。")
        case .zhHK: return .init(title: "為幕前調度預留空間", caption: "開啟幕前調度和顯示最近使用的 App 時，最大化或排列視窗仍保留最近使用的 App 列表。")
        case .uk: return .init(title: "Залишати місце для Постановника", caption: "Зберігає недавні програми видимими під час розгортання й упорядкування вікон, якщо Постановник і показ недавніх програм увімкнені.")
        }
    }
}


// MARK: - Window edge snap restore

struct WindowEdgeSnapRestoreStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> WindowEdgeSnapRestoreStrings {
        switch language {
        case .enUS: return .init(title: "Restore size when dragging a snapped window away", caption: "Drag a snapped window out of its place and it returns to the size it had before snapping, with the pointer kept at the same spot on its title bar. Apps listed under Ignore apps are skipped.")
        case .nl: return .init(title: "Herstel grootte bij wegslepen van een uitgelijnd venster", caption: "Sleep een uitgelijnd venster van zijn plek om de grootte van vóór het uitlijnen te herstellen. De aanwijzer blijft op dezelfde plek op de titelbalk. Apps in de lijst ‘Negeer apps’ worden overgeslagen.")
        case .ptBR: return .init(title: "Restaurar o tamanho ao arrastar uma janela encaixada", caption: "Ao arrastar uma janela encaixada para fora do lugar, ela volta ao tamanho que tinha antes de encaixar, com o ponteiro na mesma posição da barra de título. Apps listados em Ignorar apps são ignorados.")
        case .tr: return .init(title: "Yerleştirilmiş pencere sürüklenince boyutu geri yükle", caption: "Yerleştirilmiş bir pencereyi yerinden sürüklediğinizde, yerleştirilmeden önceki boyutuna döner ve imleç başlık çubuğundaki aynı noktada kalır. Yoksayılacak uygulamalar bölümündeki uygulamalar atlanır.")
        case .ru: return .init(title: "Возвращать размер при вытягивании привязанного окна", caption: "Если вытянуть привязанное окно из его места, оно вернётся к размеру, который был до привязки, а указатель останется в той же точке заголовка. Приложения из раздела «Игнорируемые приложения» пропускаются.")
        case .es: return .init(title: "Restaurar el tamaño al arrastrar una ventana ajustada", caption: "Al arrastrar una ventana ajustada fuera de su sitio, vuelve al tamaño que tenía antes de ajustarse y el puntero se mantiene en el mismo punto de la barra de título. Se omiten las apps de la lista Ignorar apps.")
        case .sk: return .init(title: "Obnoviť veľkosť pri odtiahnutí pritiahnutého okna", caption: "Keď pritiahnuté okno odtiahnete z jeho miesta, vráti sa na veľkosť, akú malo pred pritiahnutím, a ukazovateľ zostane na rovnakom mieste záhlavia. Aplikácie v sekcii Ignorované aplikácie sa preskakujú.")
        case .cs: return .init(title: "Obnovit velikost při odtažení přichyceného okna", caption: "Když přichycené okno odtáhnete z jeho místa, vrátí se na velikost, jakou mělo před přichycením, a ukazatel zůstane na stejném místě záhlaví. Aplikace v sekci Ignorované aplikace se přeskakují.")
        case .de: return .init(title: "Größe beim Wegziehen eines eingerasteten Fensters wiederherstellen", caption: "Ziehst du ein eingerastetes Fenster von seinem Platz weg, erhält es die Größe zurück, die es vor dem Einrasten hatte, und der Zeiger bleibt an derselben Stelle der Titelleiste. Apps unter „Apps ignorieren“ bleiben außen vor.")
        case .fr: return .init(title: "Restaurer la taille en éloignant une fenêtre ancrée", caption: "Quand vous faites glisser une fenêtre ancrée hors de sa place, elle retrouve la taille qu’elle avait avant l’ancrage, et le pointeur reste au même endroit de la barre de titre. Les apps de la liste « Apps à ignorer » sont exclues.")
        case .it: return .init(title: "Ripristina la dimensione trascinando via una finestra allineata", caption: "Se trascini una finestra allineata fuori dal suo posto, torna alla dimensione che aveva prima dell’allineamento e il puntatore resta nello stesso punto della barra del titolo. Le app nell’elenco «Ignora app» vengono saltate.")
        case .ja: return .init(title: "スナップしたウインドウを引き離すと元のサイズに戻す", caption: "スナップしたウインドウをその位置からドラッグして離すと、スナップ前のサイズに戻り、ポインタはタイトルバー上の同じ位置に保たれます。「無視するApp」に入っているAppは対象外です。")
        case .ko: return .init(title: "맞춘 윈도우를 끌어내면 원래 크기로 복원", caption: "맞춰진 윈도우를 제자리에서 끌어내면 맞추기 전의 크기로 돌아가고, 포인터는 제목 막대의 같은 위치에 유지됩니다. 무시할 앱에 있는 앱은 건너뜁니다.")
        case .zhHans: return .init(title: "拖离贴靠的窗口时恢复原来大小", caption: "将贴靠的窗口拖离原位时，窗口会恢复为贴靠前的大小，指针保持在标题栏的同一位置。“忽略的 App”中的 App 不受影响。")
        case .zhTW: return .init(title: "拖離貼齊的視窗時還原原本大小", caption: "將貼齊的視窗拖離原位時，視窗會還原為貼齊前的大小，指標保持在標題列的同一位置。「忽略的 App」中的 App 不受影響。")
        case .zhHK: return .init(title: "拖離貼齊的視窗時還原原本大小", caption: "將貼齊的視窗拖離原位時，視窗會還原為貼齊前的大小，指標保持在標題列的同一位置。「忽略的 App」中的 App 不受影響。")
        case .uk: return .init(title: "Повертати розмір, коли витягуєте прикріплене вікно", caption: "Якщо витягти прикріплене вікно з його місця, воно повернеться до розміру, який мало до прикріплення, а вказівник залишиться в тій самій точці заголовка. Програми з розділу «Ігноровані програми» пропускаються.")
        case .ca: return .init(title: "Restaura la mida en arrossegar una finestra ancorada", caption: "Si arrossegues una finestra ancorada per treure-la de la seva posició, torna a la mida que tenia abans d’ancorar-la, i el punter es manté al mateix lloc de la barra de títol. No s’aplica a les apps de la llista “Apps ignorades”.")
        }
    }
}


// MARK: - Pointer display

struct PointerDisplayStrings {
    let title: String
    let caption: String

    static func localized(_ language: AppLanguage) -> PointerDisplayStrings {
        switch language {
        case .enUS: return .init(title: "Move pointer to next display", caption: "Puts the pointer in the center of the next display.")
        case .nl: return .init(title: "Verplaats aanwijzer naar volgend beeldscherm", caption: "Plaatst de aanwijzer in het midden van het volgende beeldscherm.")
        case .ptBR: return .init(title: "Mover ponteiro para o próximo display", caption: "Coloca o ponteiro no centro do próximo display.")
        case .tr: return .init(title: "İşaretçiyi sonraki ekrana taşı", caption: "İşaretçiyi sonraki ekranın ortasına götürür.")
        case .ru: return .init(title: "Переместить указатель на следующий дисплей", caption: "Ставит указатель в центр следующего дисплея.")
        case .es: return .init(title: "Mover puntero a la siguiente pantalla", caption: "Coloca el puntero en el centro de la siguiente pantalla.")
        case .ca: return .init(title: "Mou el punter a la pantalla següent", caption: "Col·loca el punter al centre de la pantalla següent.")
        case .sk: return .init(title: "Presunúť kurzor na ďalší displej", caption: "Umiestni kurzor do stredu ďalšieho displeja.")
        case .cs: return .init(title: "Přesunout kurzor na další displej", caption: "Umístí kurzor do středu dalšího displeje.")
        case .de: return .init(title: "Zeiger auf nächstes Display bewegen", caption: "Setzt den Zeiger in die Mitte des nächsten Displays.")
        case .fr: return .init(title: "Déplacer le pointeur vers l’écran suivant", caption: "Place le pointeur au centre de l’écran suivant.")
        case .it: return .init(title: "Sposta il puntatore al display successivo", caption: "Porta il puntatore al centro del display successivo.")
        case .ja: return .init(title: "ポインタを次のディスプレイへ移動", caption: "ポインタを次のディスプレイの中央に移動します。")
        case .ko: return .init(title: "포인터를 다음 디스플레이로 이동", caption: "포인터를 다음 디스플레이의 가운데로 옮깁니다.")
        case .uk: return .init(title: "Перемістити вказівник на наступний дисплей", caption: "Ставить вказівник у центр наступного дисплея.")
        case .zhHans: return .init(title: "将指针移到下一台显示器", caption: "将指针移到下一台显示器的中央。")
        case .zhTW: return .init(title: "將指標移到下一台顯示器", caption: "將指標移到下一台顯示器的中央。")
        case .zhHK: return .init(title: "將指標移到下一部顯示器", caption: "將指標移到下一部顯示器的中央。")
        }
    }
}



// MARK: - Window layout ignored apps

struct WindowLayoutIgnoredAppsStrings {
    let sectionTitle: String
    let listTitle: String
    let addButton: String
    let removeButton: String
    let caption: String
}

extension FeatureStrings {
    static func windowLayoutIgnoredApps(_ language: AppLanguage) -> WindowLayoutIgnoredAppsStrings {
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
        }
    }
}

extension WindowLayoutIgnoredAppsStrings {
    static let enUS = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignore apps", listTitle: "Pause in these apps", addButton: "Add an app…", removeButton: "Remove", caption: "Window Layout does not use mouse or keyboard input while one of these apps is focused.")

    static let nl = WindowLayoutIgnoredAppsStrings(sectionTitle: "Negeer apps", listTitle: "Pauzeer in deze apps", addButton: "Voeg een app toe…", removeButton: "Verwijder", caption: "Vensterindeling gebruikt geen muis- of toetsenbordinvoer zolang een van deze apps focus heeft.")
    static let ptBR = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignorar apps", listTitle: "Pausar nestes apps", addButton: "Adicionar app…", removeButton: "Remover", caption: "O Layout de janelas não usa entrada do mouse ou teclado enquanto um destes apps está em foco.")
    static let tr = WindowLayoutIgnoredAppsStrings(sectionTitle: "Yoksayılacak uygulamalar", listTitle: "Bu uygulamalarda duraklat", addButton: "Uygulama ekle…", removeButton: "Kaldır", caption: "Bu uygulamalardan biri odaktayken Pencere yerleşimi fare veya klavye girdisini kullanmaz.")
    static let ru = WindowLayoutIgnoredAppsStrings(sectionTitle: "Игнорируемые приложения", listTitle: "Приостанавливать в этих приложениях", addButton: "Добавить приложение…", removeButton: "Удалить", caption: "Раскладка окон не использует мышь или клавиатуру, пока одно из этих приложений в фокусе.")
    static let es = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignorar apps", listTitle: "Pausar en estas apps", addButton: "Añadir app…", removeButton: "Quitar", caption: "Diseño de ventanas no usa el ratón ni el teclado mientras una de estas apps tiene el foco.")
    static let ca = WindowLayoutIgnoredAppsStrings(sectionTitle: "Apps ignorades", listTitle: "Pausa en aquestes apps", addButton: "Afegeix una app…", removeButton: "Elimina", caption: "La funció “Organitza finestres” no utilitza l’entrada del ratolí ni del teclat mentre una d’aquestes apps està activa.")
    static let sk = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignorované aplikácie", listTitle: "Pozastaviť v týchto aplikáciách", addButton: "Pridať aplikáciu…", removeButton: "Odstrániť", caption: "Rozloženie okien nepoužíva vstup z myši ani klávesnice, kým je jedna z týchto aplikácií v popredí.")

    static let cs = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignorované aplikace", listTitle: "Pozastavit v těchto aplikacích", addButton: "Přidat aplikaci…", removeButton: "Odstranit", caption: "Rozložení oken nepoužívá vstup z myši ani klávesnice, dokud je jedna z těchto aplikací v popředí.")
    static let de = WindowLayoutIgnoredAppsStrings(sectionTitle: "Apps ignorieren", listTitle: "In diesen Apps pausieren", addButton: "App hinzufügen…", removeButton: "Entfernen", caption: "Fensterlayout verwendet keine Maus- oder Tastatureingaben, solange eine dieser Apps fokussiert ist.")
    static let fr = WindowLayoutIgnoredAppsStrings(sectionTitle: "Apps à ignorer", listTitle: "Mettre en pause dans ces apps", addButton: "Ajouter une app…", removeButton: "Retirer", caption: "Disposition des fenêtres n’utilise ni la souris ni le clavier tant que l’une de ces apps est active.")
    static let it = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ignora app", listTitle: "Sospendi in queste app", addButton: "Aggiungi app…", removeButton: "Rimuovi", caption: "Layout finestre non usa mouse o tastiera finché una di queste app è attiva.")
    static let ja = WindowLayoutIgnoredAppsStrings(sectionTitle: "無視するApp", listTitle: "これらのAppで一時停止", addButton: "Appを追加…", removeButton: "削除", caption: "これらのAppが前面にある間、ウインドウ配置はマウスやキーボード入力を使いません。")
    static let ko = WindowLayoutIgnoredAppsStrings(sectionTitle: "무시할 앱", listTitle: "이 앱에서 일시 정지", addButton: "앱 추가…", removeButton: "제거", caption: "이 앱 중 하나에 포커스가 있을 때 윈도우 정렬은 마우스나 키보드 입력을 사용하지 않습니다.")
    static let uk = WindowLayoutIgnoredAppsStrings(sectionTitle: "Ігноровані програми", listTitle: "Призупиняти в цих програмах", addButton: "Додати програму…", removeButton: "Видалити", caption: "Розкладка вікон не використовує введення з миші чи клавіатури, поки одна з цих програм у фокусі.")
    static let zhHans = WindowLayoutIgnoredAppsStrings(sectionTitle: "忽略的 App", listTitle: "在这些 App 中暂停", addButton: "添加 App…", removeButton: "移除", caption: "当这些 App 之一处于焦点时，窗口布局不会使用鼠标或键盘输入。")
    static let zhTW = WindowLayoutIgnoredAppsStrings(sectionTitle: "忽略的 App", listTitle: "在這些 App 中暫停", addButton: "加入 App…", removeButton: "移除", caption: "當這些 App 之一處於焦點時，視窗排列不會使用滑鼠或鍵盤輸入。")
    static let zhHK = WindowLayoutIgnoredAppsStrings(sectionTitle: "忽略的 App", listTitle: "在這些 App 中暫停", addButton: "加入 App…", removeButton: "移除", caption: "當這些 App 之一處於焦點時，視窗排列不會使用滑鼠或鍵盤輸入。")
}

