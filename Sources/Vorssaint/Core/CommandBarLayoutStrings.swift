// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The words for how the command bar looks, how big it is and where it stands.
struct CommandBarLayoutStrings {
    let look: String
    let automatic: String
    let standard: String
    let lookCaption: String
    let alignment: String
    let alignmentCaption: String
    let left: String
    let center: String
    let right: String
    let top: String
    let middle: String
    let bottom: String
    let free: String
    let width: String
    let listHeight: String
    let fitsRows: String
    let sizeCaption: String
    let resetSize: String

    /// "Top, Left": how VoiceOver names one of the nine places.
    func name(of place: CommandBarAlignment) -> String {
        let row: String
        switch place.vertical {
        case .top: row = top
        case .middle: row = middle
        case .bottom: row = bottom
        }
        switch place.horizontal {
        case .left: return "\(row), \(left)"
        case .center: return "\(row), \(center)"
        case .right: return "\(row), \(right)"
        }
    }
}

extension FeatureStrings {
    static func commandBarLayout(_ language: AppLanguage) -> CommandBarLayoutStrings {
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

private extension CommandBarLayoutStrings {
    static let enUS = CommandBarLayoutStrings(
        look: "Look",
        automatic: "Like the app",
        standard: "Standard",
        lookCaption: "Liquid Glass draws the field and the list as two pieces of glass. In the Dynamic Island the bar keeps the island’s own look.",
        alignment: "Position on screen",
        alignmentCaption: "The bar also settles on these lines while you drag it by its mark.",
        left: "Left",
        center: "Center",
        right: "Right",
        top: "Top",
        middle: "Middle",
        bottom: "Bottom",
        free: "Placed by hand",
        width: "Width",
        listHeight: "List height",
        fitsRows: "Fits the results",
        sizeCaption: "You can also drag the sides and the lower edge of the open bar. Double-click an edge for the default size.",
        resetSize: "Default size"
    )

    static let nl = CommandBarLayoutStrings(
        look: "Weergave",
        automatic: "Zoals de app",
        standard: "Standaard",
        lookCaption: "Liquid Glass tekent het veld en de lijst als twee stukken glas. In het Dynamic Island houdt de balk de weergave van het eiland.",
        alignment: "Positie op het scherm",
        alignmentCaption: "De balk klikt ook op deze lijnen vast terwijl je hem aan het teken sleept.",
        left: "Links",
        center: "Midden",
        right: "Rechts",
        top: "Boven",
        middle: "Midden",
        bottom: "Onder",
        free: "Zelf geplaatst",
        width: "Breedte",
        listHeight: "Hoogte van de lijst",
        fitsRows: "Past zich aan de resultaten aan",
        sizeCaption: "Je kunt ook de zijkanten en de onderrand van de open balk slepen. Dubbelklik op een rand voor het standaardformaat.",
        resetSize: "Standaardformaat"
    )

    static let ptBR = CommandBarLayoutStrings(
        look: "Aparência",
        automatic: "Como o app",
        standard: "Padrão",
        lookCaption: "O Liquid Glass desenha o campo e a lista como duas peças de vidro. Na Dynamic Island, a barra mantém a aparência da ilha.",
        alignment: "Posição na tela",
        alignmentCaption: "A barra também se encaixa nessas linhas enquanto você a arrasta pela marca.",
        left: "Esquerda",
        center: "Centro",
        right: "Direita",
        top: "Em cima",
        middle: "Meio",
        bottom: "Embaixo",
        free: "Posicionada à mão",
        width: "Largura",
        listHeight: "Altura da lista",
        fitsRows: "Ajusta-se aos resultados",
        sizeCaption: "Você também pode arrastar as laterais e a borda inferior da barra aberta. Clique duas vezes em uma borda para voltar ao tamanho padrão.",
        resetSize: "Tamanho padrão"
    )

    static let tr = CommandBarLayoutStrings(
        look: "Görünüm",
        automatic: "Uygulama gibi",
        standard: "Standart",
        lookCaption: "Liquid Glass, alanı ve listeyi iki ayrı cam parçası olarak çizer. Dynamic Island içinde çubuk adanın görünümünü korur.",
        alignment: "Ekrandaki konum",
        alignmentCaption: "Çubuk, işaretinden sürüklerken de bu çizgilere oturur.",
        left: "Sol",
        center: "Orta",
        right: "Sağ",
        top: "Üst",
        middle: "Orta",
        bottom: "Alt",
        free: "Elle yerleştirildi",
        width: "Genişlik",
        listHeight: "Liste yüksekliği",
        fitsRows: "Sonuçlara uyar",
        sizeCaption: "Açık çubuğun yanlarını ve alt kenarını da sürükleyebilirsiniz. Varsayılan boyut için bir kenara çift tıklayın.",
        resetSize: "Varsayılan boyut"
    )

    static let ru = CommandBarLayoutStrings(
        look: "Вид",
        automatic: "Как в приложении",
        standard: "Обычный",
        lookCaption: "Liquid Glass рисует поле и список двумя отдельными стёклами. В Dynamic Island панель сохраняет вид острова.",
        alignment: "Положение на экране",
        alignmentCaption: "Панель также прилипает к этим линиям, когда вы перетаскиваете её за значок.",
        left: "Слева",
        center: "По центру",
        right: "Справа",
        top: "Сверху",
        middle: "Посередине",
        bottom: "Снизу",
        free: "Размещена вручную",
        width: "Ширина",
        listHeight: "Высота списка",
        fitsRows: "По числу результатов",
        sizeCaption: "Можно также тянуть открытую панель за бока и нижний край. Двойной щелчок по краю вернёт размер по умолчанию.",
        resetSize: "Размер по умолчанию"
    )

    static let es = CommandBarLayoutStrings(
        look: "Aspecto",
        automatic: "Como la app",
        standard: "Estándar",
        lookCaption: "Liquid Glass dibuja el campo y la lista como dos piezas de cristal. En la Dynamic Island, la barra conserva el aspecto de la isla.",
        alignment: "Posición en la pantalla",
        alignmentCaption: "La barra también se ajusta a estas líneas mientras la arrastras por la marca.",
        left: "Izquierda",
        center: "Centro",
        right: "Derecha",
        top: "Arriba",
        middle: "Medio",
        bottom: "Abajo",
        free: "Colocada a mano",
        width: "Ancho",
        listHeight: "Altura de la lista",
        fitsRows: "Se ajusta a los resultados",
        sizeCaption: "También puedes arrastrar los lados y el borde inferior de la barra abierta. Haz doble clic en un borde para volver al tamaño predeterminado.",
        resetSize: "Tamaño predeterminado"
    )

    static let ca = CommandBarLayoutStrings(
        look: "Aspecte",
        automatic: "Com l’app",
        standard: "Estàndard",
        lookCaption: "Liquid Glass dibuixa el camp i la llista com dues peces de vidre. A la Dynamic Island, la barra conserva l’aspecte de l’illa.",
        alignment: "Posició a la pantalla",
        alignmentCaption: "La barra també s’ajusta a aquestes línies mentre l’arrossegues per la marca.",
        left: "Esquerra",
        center: "Centre",
        right: "Dreta",
        top: "A dalt",
        middle: "Al mig",
        bottom: "A baix",
        free: "Col·locada a mà",
        width: "Amplada",
        listHeight: "Alçada de la llista",
        fitsRows: "S’ajusta als resultats",
        sizeCaption: "També pots arrossegar els costats i la vora inferior de la barra oberta. Fes doble clic en una vora per tornar a la mida per defecte.",
        resetSize: "Mida per defecte"
    )

    static let sk = CommandBarLayoutStrings(
        look: "Vzhľad",
        automatic: "Ako aplikácia",
        standard: "Štandardný",
        lookCaption: "Liquid Glass vykreslí pole a zoznam ako dva kusy skla. V Dynamic Islande si lišta zachová vzhľad ostrova.",
        alignment: "Poloha na obrazovke",
        alignmentCaption: "Lišta sa na tieto čiary prichytí aj pri ťahaní za značku.",
        left: "Vľavo",
        center: "V strede",
        right: "Vpravo",
        top: "Hore",
        middle: "Uprostred",
        bottom: "Dole",
        free: "Umiestnená ručne",
        width: "Šírka",
        listHeight: "Výška zoznamu",
        fitsRows: "Podľa výsledkov",
        sizeCaption: "Otvorenú lištu môžete ťahať aj za boky a dolný okraj. Dvojitým kliknutím na okraj obnovíte predvolenú veľkosť.",
        resetSize: "Predvolená veľkosť"
    )

    static let cs = CommandBarLayoutStrings(
        look: "Vzhled",
        automatic: "Jako aplikace",
        standard: "Standardní",
        lookCaption: "Liquid Glass vykreslí pole a seznam jako dva kusy skla. V Dynamic Islandu si lišta zachová vzhled ostrova.",
        alignment: "Poloha na obrazovce",
        alignmentCaption: "Lišta se k těmto čarám přichytí i při tažení za značku.",
        left: "Vlevo",
        center: "Na střed",
        right: "Vpravo",
        top: "Nahoře",
        middle: "Uprostřed",
        bottom: "Dole",
        free: "Umístěná ručně",
        width: "Šířka",
        listHeight: "Výška seznamu",
        fitsRows: "Podle výsledků",
        sizeCaption: "Otevřenou lištu můžete táhnout i za boky a dolní okraj. Dvojitým kliknutím na okraj obnovíte výchozí velikost.",
        resetSize: "Výchozí velikost"
    )

    static let de = CommandBarLayoutStrings(
        look: "Aussehen",
        automatic: "Wie die App",
        standard: "Standard",
        lookCaption: "Liquid Glass zeichnet Feld und Liste als zwei Glasstücke. In der Dynamic Island behält die Leiste das Aussehen der Insel.",
        alignment: "Position auf dem Bildschirm",
        alignmentCaption: "Die Leiste rastet auch beim Ziehen am Zeichen an diesen Linien ein.",
        left: "Links",
        center: "Zentriert",
        right: "Rechts",
        top: "Oben",
        middle: "Mitte",
        bottom: "Unten",
        free: "Frei platziert",
        width: "Breite",
        listHeight: "Höhe der Liste",
        fitsRows: "Passt sich den Ergebnissen an",
        sizeCaption: "Du kannst auch die Seiten und den unteren Rand der offenen Leiste ziehen. Ein Doppelklick auf einen Rand stellt die Standardgröße wieder her.",
        resetSize: "Standardgröße"
    )

    static let fr = CommandBarLayoutStrings(
        look: "Apparence",
        automatic: "Comme l’app",
        standard: "Standard",
        lookCaption: "Liquid Glass dessine le champ et la liste comme deux morceaux de verre. Dans la Dynamic Island, la barre garde l’apparence de l’île.",
        alignment: "Position à l’écran",
        alignmentCaption: "La barre s’aligne aussi sur ces lignes quand vous la faites glisser par sa marque.",
        left: "Gauche",
        center: "Centre",
        right: "Droite",
        top: "Haut",
        middle: "Milieu",
        bottom: "Bas",
        free: "Placée à la main",
        width: "Largeur",
        listHeight: "Hauteur de la liste",
        fitsRows: "S’adapte aux résultats",
        sizeCaption: "Vous pouvez aussi faire glisser les côtés et le bord inférieur de la barre ouverte. Double-cliquez sur un bord pour retrouver la taille par défaut.",
        resetSize: "Taille par défaut"
    )

    static let it = CommandBarLayoutStrings(
        look: "Aspetto",
        automatic: "Come l’app",
        standard: "Standard",
        lookCaption: "Liquid Glass disegna il campo e l’elenco come due pezzi di vetro. Nella Dynamic Island la barra mantiene l’aspetto dell’isola.",
        alignment: "Posizione sullo schermo",
        alignmentCaption: "La barra si aggancia a queste linee anche mentre la trascini dal segno.",
        left: "Sinistra",
        center: "Centro",
        right: "Destra",
        top: "In alto",
        middle: "Al centro",
        bottom: "In basso",
        free: "Posizionata a mano",
        width: "Larghezza",
        listHeight: "Altezza dell’elenco",
        fitsRows: "Si adatta ai risultati",
        sizeCaption: "Puoi anche trascinare i lati e il bordo inferiore della barra aperta. Fai doppio clic su un bordo per tornare alla dimensione predefinita.",
        resetSize: "Dimensione predefinita"
    )

    static let ja = CommandBarLayoutStrings(
        look: "外観",
        automatic: "アプリに合わせる",
        standard: "標準",
        lookCaption: "Liquid Glassでは、入力欄とリストを2枚のガラスとして描きます。Dynamic Islandの中では、アイランドの外観のままです。",
        alignment: "画面上の位置",
        alignmentCaption: "マークをドラッグしているときも、バーはこれらの線に吸着します。",
        left: "左",
        center: "中央",
        right: "右",
        top: "上",
        middle: "中段",
        bottom: "下",
        free: "手動で配置",
        width: "幅",
        listHeight: "リストの高さ",
        fitsRows: "結果に合わせる",
        sizeCaption: "開いているバーの左右と下の端をドラッグしてもサイズを変えられます。端をダブルクリックすると標準サイズに戻ります。",
        resetSize: "標準サイズ"
    )

    static let ko = CommandBarLayoutStrings(
        look: "모양",
        automatic: "앱과 동일",
        standard: "표준",
        lookCaption: "Liquid Glass는 입력란과 목록을 두 개의 유리 조각으로 그립니다. Dynamic Island 안에서는 아일랜드의 모양을 유지합니다.",
        alignment: "화면 위치",
        alignmentCaption: "표식을 잡고 드래그할 때도 막대가 이 선에 맞춰집니다.",
        left: "왼쪽",
        center: "가운데",
        right: "오른쪽",
        top: "위",
        middle: "중간",
        bottom: "아래",
        free: "직접 배치함",
        width: "너비",
        listHeight: "목록 높이",
        fitsRows: "결과에 맞춤",
        sizeCaption: "열려 있는 막대의 양옆과 아래쪽 가장자리를 드래그해도 됩니다. 가장자리를 두 번 클릭하면 기본 크기로 돌아갑니다.",
        resetSize: "기본 크기"
    )

    static let zhHans = CommandBarLayoutStrings(
        look: "外观",
        automatic: "跟随应用",
        standard: "标准",
        lookCaption: "Liquid Glass 会把输入框和列表画成两块玻璃。在灵动岛中，命令栏保持灵动岛的外观。",
        alignment: "屏幕位置",
        alignmentCaption: "拖动标志时，命令栏也会吸附到这些位置。",
        left: "左",
        center: "居中",
        right: "右",
        top: "上",
        middle: "中间",
        bottom: "下",
        free: "手动放置",
        width: "宽度",
        listHeight: "列表高度",
        fitsRows: "随结果调整",
        sizeCaption: "也可以拖动已打开的命令栏的两侧和下边缘。双击边缘可恢复默认大小。",
        resetSize: "默认大小"
    )

    static let zhTW = CommandBarLayoutStrings(
        look: "外觀",
        automatic: "與 App 相同",
        standard: "標準",
        lookCaption: "Liquid Glass 會把輸入欄和列表畫成兩塊玻璃。在動態島中，指令列保持動態島的外觀。",
        alignment: "螢幕位置",
        alignmentCaption: "拖曳標誌時，指令列也會貼齊這些位置。",
        left: "左",
        center: "置中",
        right: "右",
        top: "上",
        middle: "中間",
        bottom: "下",
        free: "手動放置",
        width: "寬度",
        listHeight: "列表高度",
        fitsRows: "隨結果調整",
        sizeCaption: "也可以拖曳已開啟指令列的兩側和下緣。按兩下邊緣可恢復預設大小。",
        resetSize: "預設大小"
    )

    static let zhHK = CommandBarLayoutStrings(
        look: "外觀",
        automatic: "同 App 一樣",
        standard: "標準",
        lookCaption: "Liquid Glass 會將輸入欄同列表畫成兩塊玻璃。喺動態島入面，指令列會保持動態島嘅外觀。",
        alignment: "螢幕位置",
        alignmentCaption: "拖曳標誌嗰陣，指令列亦會貼齊呢啲位置。",
        left: "左",
        center: "置中",
        right: "右",
        top: "上",
        middle: "中間",
        bottom: "下",
        free: "手動擺放",
        width: "闊度",
        listHeight: "列表高度",
        fitsRows: "跟結果調整",
        sizeCaption: "你亦可以拖曳已開啟指令列嘅兩側同下緣。雙擊邊緣就會返到預設大小。",
        resetSize: "預設大小"
    )

    static let uk = CommandBarLayoutStrings(
        look: "Вигляд",
        automatic: "Як у застосунку",
        standard: "Звичайний",
        lookCaption: "Liquid Glass малює поле й список двома окремими шматками скла. У Dynamic Island панель зберігає вигляд острова.",
        alignment: "Розташування на екрані",
        alignmentCaption: "Панель також прилипає до цих ліній, коли ви перетягуєте її за логотип.",
        left: "Ліворуч",
        center: "По центру",
        right: "Праворуч",
        top: "Угорі",
        middle: "Посередині",
        bottom: "Внизу",
        free: "Розміщено вручну",
        width: "Ширина",
        listHeight: "Висота списку",
        fitsRows: "За кількістю результатів",
        sizeCaption: "Можна також тягнути відкриту панель за боки та нижній край. Двічі клацніть край, щоб повернути типовий розмір.",
        resetSize: "Типовий розмір"
    )
}
