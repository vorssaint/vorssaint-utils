// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MiddleClickAutoscrollStrings {
    let title: String
    let caption: String
    let clickStarts: String
    let clickStartsCaption: String
    let buttonTakenFormat: String

    /// Names the Spaces drag the way its own switch does.
    func buttonTaken(_ language: AppLanguage) -> String {
        String(format: buttonTakenFormat, FeatureStrings.mouseButtons(language).spacesEnableLabel)
    }
}

extension FeatureStrings {
    static func middleClickAutoscroll(_ language: AppLanguage) -> MiddleClickAutoscrollStrings {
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

extension MiddleClickAutoscrollStrings {
    static let enUS = MiddleClickAutoscrollStrings(
        title: "Middle-click autoscroll",
        caption: "Hold down the wheel where content scrolls and move the pointer away to scroll. Release it to stop.",
        clickStarts: "Start with a click too",
        clickStartsCaption: "A click on plain content also starts scrolling, until the next click or Esc. Links and buttons keep their normal click.",
        buttonTakenFormat: "The middle button is used by “%@”, so autoscroll stays off until it is free."
    )

    static let nl = MiddleClickAutoscrollStrings(
        title: "Automatisch scrollen met middelklik",
        caption: "Houd het wiel ingedrukt waar inhoud scrolt en beweeg de aanwijzer weg om te scrollen. Laat los om te stoppen.",
        clickStarts: "Ook starten met een klik",
        clickStartsCaption: "Een klik op gewone inhoud start het scrollen ook, tot de volgende klik of Esc. Koppelingen en knoppen houden hun normale klik.",
        buttonTakenFormat: "De middelste knop wordt gebruikt door ‘%@’, dus automatisch scrollen blijft uit tot die vrij is."
    )

    static let ptBR = MiddleClickAutoscrollStrings(
        title: "Rolagem automática com o botão do meio",
        caption: "Mantenha a roda pressionada onde o conteúdo rola e afaste o ponteiro para rolar. Solte para parar.",
        clickStarts: "Iniciar também com um clique",
        clickStartsCaption: "Um clique em conteúdo comum também inicia a rolagem, até o próximo clique ou Esc. Links e botões mantêm o clique normal.",
        buttonTakenFormat: "O botão do meio está em uso por “%@”, então a rolagem automática fica desativada até ele ficar livre."
    )

    static let tr = MiddleClickAutoscrollStrings(
        title: "Orta tıklamayla otomatik kaydırma",
        caption: "İçeriğin kaydığı bir yerde tekerleği basılı tutun ve kaydırmak için imleci uzaklaştırın. Durdurmak için bırakın.",
        clickStarts: "Tıklamayla da başlat",
        clickStartsCaption: "Düz içeriğe tıklamak da kaydırmayı başlatır; sonraki tıklama veya Esc durdurur. Bağlantılar ve düğmeler normal tıklamayı korur.",
        buttonTakenFormat: "Orta düğmeyi “%@” kullanıyor; düğme boşalana kadar otomatik kaydırma kapalı kalır."
    )

    static let ru = MiddleClickAutoscrollStrings(
        title: "Автопрокрутка средней кнопкой",
        caption: "Удерживайте колесо там, где содержимое прокручивается, и отведите указатель, чтобы прокручивать. Отпустите, чтобы остановить.",
        clickStarts: "Запускать и щелчком",
        clickStartsCaption: "Щелчок по обычному содержимому тоже запускает прокрутку до следующего щелчка или Esc. Ссылки и кнопки реагируют на щелчок как обычно.",
        buttonTakenFormat: "Средняя кнопка занята функцией «%@», поэтому автопрокрутка не работает, пока кнопка не освободится."
    )

    static let es = MiddleClickAutoscrollStrings(
        title: "Desplazamiento automático con el botón central",
        caption: "Mantén pulsada la rueda donde el contenido se desplaza y aleja el puntero para desplazarte. Suéltala para parar.",
        clickStarts: "Iniciar también con un clic",
        clickStartsCaption: "Un clic en contenido normal también inicia el desplazamiento, hasta el siguiente clic o Esc. Los enlaces y botones conservan su clic normal.",
        buttonTakenFormat: "El botón central lo usa «%@», así que el desplazamiento automático no funcionará hasta que quede libre."
    )

    static let ca = MiddleClickAutoscrollStrings(
        title: "Desplaçament automàtic amb el botó central",
        caption: "Mantén premuda la roda on el contingut es desplaça i allunya el punter per desplaçar-te. Deixa-la anar per aturar-te.",
        clickStarts: "Inicia també amb un clic",
        clickStartsCaption: "Un clic en contingut normal també inicia el desplaçament, fins al clic següent o Esc. Els enllaços i botons conserven el clic normal.",
        buttonTakenFormat: "El botó central el fa servir «%@», de manera que el desplaçament automàtic no funcionarà fins que quedi lliure."
    )

    static let sk = MiddleClickAutoscrollStrings(
        title: "Automatické posúvanie stredným tlačidlom",
        caption: "Podržte koliesko tam, kde sa obsah dá posúvať, a pohybom kurzora posúvajte. Pustením kolieska posúvanie zastavíte.",
        clickStarts: "Spustiť aj kliknutím",
        clickStartsCaption: "Posúvanie spustí aj kliknutie na bežný obsah a trvá do ďalšieho kliknutia alebo stlačenia Esc. Na odkazoch a tlačidlách funguje kliknutie ako zvyčajne.",
        buttonTakenFormat: "Stredné tlačidlo používa funkcia „%@“, preto automatické posúvanie nefunguje, kým sa neuvoľní."
    )

    static let cs = MiddleClickAutoscrollStrings(
        title: "Automatické posouvání prostředním tlačítkem",
        caption: "Podržte kolečko tam, kde se obsah dá posouvat, a pohybem kurzoru posouvejte. Puštěním kolečka posouvání zastavíte.",
        clickStarts: "Spustit i kliknutím",
        clickStartsCaption: "Posouvání spustí i kliknutí na běžný obsah a trvá do dalšího kliknutí nebo stisknutí Esc. Na odkazech a tlačítkách funguje kliknutí jako obvykle.",
        buttonTakenFormat: "Prostřední tlačítko používá funkce „%@“, proto automatické posouvání nefunguje, dokud se neuvolní."
    )

    static let de = MiddleClickAutoscrollStrings(
        title: "Automatisches Scrollen per Mittelklick",
        caption: "Halte das Rad auf scrollbarem Inhalt gedrückt und bewege den Zeiger weg, um zu scrollen. Loslassen beendet das Scrollen.",
        clickStarts: "Auch per Klick starten",
        clickStartsCaption: "Ein Klick auf normalen Inhalt startet das Scrollen ebenfalls, bis zum nächsten Klick oder Esc. Links und Tasten behalten ihren normalen Klick.",
        buttonTakenFormat: "Die mittlere Taste wird von „%@“ verwendet. Das automatische Scrollen bleibt aus, bis sie frei ist."
    )

    static let fr = MiddleClickAutoscrollStrings(
        title: "Défilement automatique au clic central",
        caption: "Maintenez la molette enfoncée là où le contenu défile et éloignez le pointeur pour faire défiler. Relâchez pour arrêter.",
        clickStarts: "Démarrer aussi avec un clic",
        clickStartsCaption: "Un clic sur du contenu ordinaire lance aussi le défilement, jusqu’au prochain clic ou à Échap. Les liens et les boutons gardent leur clic normal.",
        buttonTakenFormat: "Le bouton central est utilisé par « %@ » ; le défilement automatique reste inactif tant qu’il n’est pas libre."
    )

    static let it = MiddleClickAutoscrollStrings(
        title: "Scorrimento automatico con il clic centrale",
        caption: "Tieni premuta la rotellina dove il contenuto scorre e allontana il puntatore per scorrere. Rilascia per fermarti.",
        clickStarts: "Avvia anche con un clic",
        clickStartsCaption: "Anche un clic sul contenuto normale avvia lo scorrimento, fino al clic successivo o a Esc. Link e pulsanti mantengono il clic normale.",
        buttonTakenFormat: "Il pulsante centrale è usato da “%@”, quindi lo scorrimento automatico resta inattivo finché non si libera."
    )

    static let ja = MiddleClickAutoscrollStrings(
        title: "中クリックで自動スクロール",
        caption: "スクロールできる場所でホイールを押したままポインタを離すとスクロールします。放すと止まります。",
        clickStarts: "クリックでも開始",
        clickStartsCaption: "通常のコンテンツをクリックしてもスクロールが始まり、次のクリックまたはEscで止まります。リンクやボタンは通常どおりクリックできます。",
        buttonTakenFormat: "中央ボタンは「%@」で使用中のため、空くまで自動スクロールは動作しません。"
    )

    static let ko = MiddleClickAutoscrollStrings(
        title: "가운데 클릭 자동 스크롤",
        caption: "스크롤되는 곳에서 휠을 누른 채 포인터를 멀리 움직이면 스크롤됩니다. 놓으면 멈춥니다.",
        clickStarts: "클릭으로도 시작",
        clickStartsCaption: "일반 콘텐츠를 클릭해도 스크롤이 시작되며, 다음 클릭이나 Esc로 멈춥니다. 링크와 버튼은 평소처럼 클릭됩니다.",
        buttonTakenFormat: "가운데 버튼을 ‘%@’에서 사용 중이므로 버튼이 비워질 때까지 자동 스크롤이 동작하지 않습니다."
    )

    static let zhHans = MiddleClickAutoscrollStrings(
        title: "中键自动滚动",
        caption: "在可滚动的内容上按住滚轮并移开指针即可滚动，松开即停止。",
        clickStarts: "点按也可开始",
        clickStartsCaption: "点按普通内容也会开始滚动，直到下一次点按或按下 Esc。链接和按钮仍照常响应点按。",
        buttonTakenFormat: "鼠标中键正由“%@”使用，在其空出之前自动滚动不会生效。"
    )

    static let zhTW = MiddleClickAutoscrollStrings(
        title: "中鍵自動捲動",
        caption: "在可捲動的內容上按住滾輪並移開指標即可捲動，放開即停止。",
        clickStarts: "點按也可開始",
        clickStartsCaption: "點按一般內容也會開始捲動，直到下一次點按或按下 Esc。連結和按鈕仍照常回應點按。",
        buttonTakenFormat: "滑鼠中鍵正由「%@」使用，在其空出之前自動捲動不會生效。"
    )

    static let zhHK = MiddleClickAutoscrollStrings(
        title: "中鍵自動捲動",
        caption: "在可捲動的內容上按住滾輪並移開指標即可捲動，放開即停止。",
        clickStarts: "點按也可開始",
        clickStartsCaption: "點按一般內容也會開始捲動，直到下一次點按或按下 Esc。連結和按鈕仍照常回應點按。",
        buttonTakenFormat: "滑鼠中鍵正由「%@」使用，在其空出之前自動捲動不會生效。"
    )

    static let uk = MiddleClickAutoscrollStrings(
        title: "Автопрокручування середньою кнопкою",
        caption: "Утримуйте коліщатко там, де вміст прокручується, і відведіть вказівник, щоб прокручувати. Відпустіть, щоб зупинити.",
        clickStarts: "Запускати й клацанням",
        clickStartsCaption: "Клацання на звичайному вмісті також запускає прокручування до наступного клацання або Esc. Посилання й кнопки реагують на клацання як завжди.",
        buttonTakenFormat: "Середню кнопку використовує «%@», тож автопрокручування не працюватиме, доки вона не звільниться."
    )
}
