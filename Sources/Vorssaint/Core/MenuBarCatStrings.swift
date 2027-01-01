// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MenuBarCatStrings {
    let style: String
    let caption: String
    let type: String
    let shorthair: String
    let tabby: String
    let tuxedo: String
    let siamese: String
    let longhair: String
    let bobtail: String
    let ownColor: String
    let ownColorCaption: String
    let color: String
    let percentage: String

    func name(of type: MenuBarCatType) -> String {
        switch type {
        case .shorthair: return shorthair
        case .tabby: return tabby
        case .tuxedo: return tuxedo
        case .siamese: return siamese
        case .longhair: return longhair
        case .bobtail: return bobtail
        }
    }
}

extension FeatureStrings {
    static func menuBarCat(_ language: AppLanguage) -> MenuBarCatStrings {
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

extension MenuBarCatStrings {
    static let enUS = MenuBarCatStrings(
        style: "Cat",
        caption: "A cat runs beside the CPU reading, faster the harder your Mac works. When it is quiet, the cat finds something else to do. Other readings stay numeric.",
        type: "Kind of cat",
        shorthair: "Shorthair",
        tabby: "Tabby",
        tuxedo: "Tuxedo",
        siamese: "Siamese",
        longhair: "Longhair",
        bobtail: "Calico bobtail",
        ownColor: "Give the cat its own color",
        ownColorCaption: "Otherwise it matches the menu bar.",
        color: "Color of the cat",
        percentage: "Show CPU percentage"
    )

    static let nl = MenuBarCatStrings(
        style: "Kat",
        caption: "Naast de CPU-meting rent een kat, sneller naarmate je Mac harder werkt. Als het rustig is, zoekt de kat iets anders te doen. Andere metingen blijven numeriek.",
        type: "Soort kat",
        shorthair: "Korthaar",
        tabby: "Cyperse kat",
        tuxedo: "Zwart-wit",
        siamese: "Siamees",
        longhair: "Langhaar",
        bobtail: "Lapjeskat met stompstaart",
        ownColor: "Geef de kat een eigen kleur",
        ownColorCaption: "Anders neemt de kat de kleur van de menubalk over.",
        color: "Kleur van de kat",
        percentage: "Toon CPU-percentage"
    )

    static let ptBR = MenuBarCatStrings(
        style: "Gato",
        caption: "Um gato corre ao lado da leitura da CPU, mais rápido quanto mais o Mac trabalha. Quando tudo está calmo, ele arranja outra coisa para fazer. As outras leituras continuam numéricas.",
        type: "Tipo de gato",
        shorthair: "Pelo curto",
        tabby: "Rajado",
        tuxedo: "Frajola",
        siamese: "Siamês",
        longhair: "Pelo longo",
        bobtail: "Tricolor de rabo curto",
        ownColor: "Dar uma cor própria ao gato",
        ownColorCaption: "Caso contrário, ele acompanha a barra de menus.",
        color: "Cor do gato",
        percentage: "Mostrar porcentagem da CPU"
    )

    static let tr = MenuBarCatStrings(
        style: "Kedi",
        caption: "CPU ölçümünün yanında bir kedi koşar; Mac’iniz ne kadar çok çalışırsa o kadar hızlanır. Ortalık sakinken kedi kendine başka bir uğraş bulur. Diğer ölçümler sayısal kalır.",
        type: "Kedi türü",
        shorthair: "Kısa tüylü",
        tabby: "Tekir",
        tuxedo: "Smokinli",
        siamese: "Siyam",
        longhair: "Uzun tüylü",
        bobtail: "Kısa kuyruklu alaca",
        ownColor: "Kediye kendi rengini ver",
        ownColorCaption: "Kapalıyken menü çubuğunun rengini alır.",
        color: "Kedinin rengi",
        percentage: "CPU yüzdesini göster"
    )

    static let ru = MenuBarCatStrings(
        style: "Кошка",
        caption: "Рядом с показателем CPU бежит кошка: чем сильнее загружен Mac, тем быстрее. Когда всё спокойно, она находит себе другое занятие. Остальные показатели остаются числовыми.",
        type: "Порода кошки",
        shorthair: "Короткошёрстная",
        tabby: "Полосатая",
        tuxedo: "Чёрно-белая",
        siamese: "Сиамская",
        longhair: "Длинношёрстная",
        bobtail: "Трёхцветный бобтейл",
        ownColor: "Задать кошке свой цвет",
        ownColorCaption: "Иначе она окрашена как строка меню.",
        color: "Цвет кошки",
        percentage: "Показывать загрузку CPU в процентах"
    )

    static let es = MenuBarCatStrings(
        style: "Gato",
        caption: "Un gato corre junto a la lectura de la CPU, más rápido cuanto más trabaja el Mac. Cuando todo está tranquilo, busca otra cosa que hacer. Las demás lecturas siguen siendo numéricas.",
        type: "Tipo de gato",
        shorthair: "Pelo corto",
        tabby: "Atigrado",
        tuxedo: "Esmoquin",
        siamese: "Siamés",
        longhair: "Pelo largo",
        bobtail: "Tricolor de cola corta",
        ownColor: "Dar al gato su propio color",
        ownColorCaption: "Si no, toma el color de la barra de menús.",
        color: "Color del gato",
        percentage: "Mostrar porcentaje de CPU"
    )

    static let ca = MenuBarCatStrings(
        style: "Gat",
        caption: "Un gat corre al costat de la lectura de la CPU, més de pressa com més treballa el Mac. Quan tot està tranquil, troba una altra cosa per fer. Les altres lectures continuen sent numèriques.",
        type: "Tipus de gat",
        shorthair: "Pèl curt",
        tabby: "Tigrat",
        tuxedo: "Esmòquing",
        siamese: "Siamès",
        longhair: "Pèl llarg",
        bobtail: "Tricolor de cua curta",
        ownColor: "Dona al gat un color propi",
        ownColorCaption: "Si no, pren el color de la barra de menús.",
        color: "Color del gat",
        percentage: "Mostra el percentatge de CPU"
    )

    static let sk = MenuBarCatStrings(
        style: "Mačka",
        caption: "Vedľa údaja CPU beží mačka, tým rýchlejšie, čím viac Mac pracuje. Keď je pokoj, nájde si inú zábavu. Ostatné hodnoty zostávajú číselné.",
        type: "Druh mačky",
        shorthair: "Krátkosrstá",
        tabby: "Pásikavá",
        tuxedo: "Čierno-biela",
        siamese: "Siamská",
        longhair: "Dlhosrstá",
        bobtail: "Trojfarebný bobtail",
        ownColor: "Dať mačke vlastnú farbu",
        ownColorCaption: "Inak má farbu lišty s menu.",
        color: "Farba mačky",
        percentage: "Zobraziť percentá CPU"
    )

    static let cs = MenuBarCatStrings(
        style: "Kočka",
        caption: "Vedle údaje CPU běží kočka, tím rychleji, čím víc Mac pracuje. Když je klid, najde si jinou zábavu. Ostatní hodnoty zůstávají číselné.",
        type: "Druh kočky",
        shorthair: "Krátkosrstá",
        tabby: "Mourovatá",
        tuxedo: "Černobílá",
        siamese: "Siamská",
        longhair: "Dlouhosrstá",
        bobtail: "Tříbarevný bobtail",
        ownColor: "Dát kočce vlastní barvu",
        ownColorCaption: "Jinak má barvu řádku nabídek.",
        color: "Barva kočky",
        percentage: "Zobrazit procenta CPU"
    )

    static let de = MenuBarCatStrings(
        style: "Katze",
        caption: "Neben dem CPU-Wert läuft eine Katze, umso schneller, je mehr der Mac arbeitet. Ist es ruhig, sucht sie sich eine andere Beschäftigung. Andere Messwerte bleiben numerisch.",
        type: "Art der Katze",
        shorthair: "Kurzhaar",
        tabby: "Getigert",
        tuxedo: "Schwarz-weiß",
        siamese: "Siamkatze",
        longhair: "Langhaar",
        bobtail: "Glückskatze mit Stummelschwanz",
        ownColor: "Der Katze eine eigene Farbe geben",
        ownColorCaption: "Sonst hat sie die Farbe der Menüleiste.",
        color: "Farbe der Katze",
        percentage: "CPU-Prozentwert anzeigen"
    )

    static let fr = MenuBarCatStrings(
        style: "Chat",
        caption: "Un chat court à côté de la mesure du CPU, d’autant plus vite que le Mac est sollicité. Quand tout est calme, il trouve autre chose à faire. Les autres mesures restent numériques.",
        type: "Type de chat",
        shorthair: "Poil court",
        tabby: "Tigré",
        tuxedo: "Smoking",
        siamese: "Siamois",
        longhair: "Poil long",
        bobtail: "Tricolore à queue courte",
        ownColor: "Donner au chat sa propre couleur",
        ownColorCaption: "Sinon, il prend la couleur de la barre des menus.",
        color: "Couleur du chat",
        percentage: "Afficher le pourcentage du CPU"
    )

    static let it = MenuBarCatStrings(
        style: "Gatto",
        caption: "Un gatto corre accanto alla lettura della CPU, tanto più veloce quanto più il Mac lavora. Quando tutto è tranquillo, trova altro da fare. Le altre letture restano numeriche.",
        type: "Tipo di gatto",
        shorthair: "Pelo corto",
        tabby: "Tigrato",
        tuxedo: "Smoking",
        siamese: "Siamese",
        longhair: "Pelo lungo",
        bobtail: "Tricolore a coda corta",
        ownColor: "Dai al gatto un colore proprio",
        ownColorCaption: "Altrimenti prende il colore della barra dei menu.",
        color: "Colore del gatto",
        percentage: "Mostra la percentuale della CPU"
    )

    static let ja = MenuBarCatStrings(
        style: "ネコ",
        caption: "CPUの測定値の横でネコが走ります。Macが忙しいほど速くなり、暇なときは別のことを始めます。その他の測定値は数値のままです。",
        type: "ネコの種類",
        shorthair: "短毛",
        tabby: "トラネコ",
        tuxedo: "ハチワレ",
        siamese: "シャムネコ",
        longhair: "長毛",
        bobtail: "三毛のボブテイル",
        ownColor: "ネコに専用の色を付ける",
        ownColorCaption: "オフのときはメニューバーの色に合わせます。",
        color: "ネコの色",
        percentage: "CPU使用率を表示"
    )

    static let ko = MenuBarCatStrings(
        style: "고양이",
        caption: "CPU 측정값 옆에서 고양이가 달립니다. Mac이 바쁠수록 빨라지고, 한가하면 다른 놀거리를 찾습니다. 다른 측정값은 숫자로 유지됩니다.",
        type: "고양이 종류",
        shorthair: "단모",
        tabby: "줄무늬",
        tuxedo: "턱시도",
        siamese: "샴",
        longhair: "장모",
        bobtail: "삼색 밥테일",
        ownColor: "고양이 색상 따로 지정",
        ownColorCaption: "끄면 메뉴 막대 색상을 따릅니다.",
        color: "고양이 색상",
        percentage: "CPU 백분율 표시"
    )

    static let zhHans = MenuBarCatStrings(
        style: "猫咪",
        caption: "一只猫在 CPU 读数旁奔跑，Mac 越忙跑得越快；空闲时它会自己找乐子。其他读数保持数字显示。",
        type: "猫咪种类",
        shorthair: "短毛猫",
        tabby: "虎斑猫",
        tuxedo: "燕尾服猫",
        siamese: "暹罗猫",
        longhair: "长毛猫",
        bobtail: "三花短尾猫",
        ownColor: "为猫咪单独设置颜色",
        ownColorCaption: "关闭时与菜单栏颜色一致。",
        color: "猫咪颜色",
        percentage: "显示 CPU 百分比"
    )

    static let zhTW = MenuBarCatStrings(
        style: "貓咪",
        caption: "一隻貓在 CPU 讀數旁奔跑，Mac 越忙跑得越快；閒置時牠會自己找樂子。其他讀數維持數字顯示。",
        type: "貓咪種類",
        shorthair: "短毛貓",
        tabby: "虎斑貓",
        tuxedo: "賓士貓",
        siamese: "暹羅貓",
        longhair: "長毛貓",
        bobtail: "三花短尾貓",
        ownColor: "為貓咪單獨設定顏色",
        ownColorCaption: "關閉時與選單列顏色一致。",
        color: "貓咪顏色",
        percentage: "顯示 CPU 百分比"
    )

    static let zhHK = MenuBarCatStrings(
        style: "貓咪",
        caption: "一隻貓在 CPU 讀數旁奔跑，Mac 愈忙跑得愈快；閒置時牠會自己找樂子。其他讀數維持數字顯示。",
        type: "貓咪種類",
        shorthair: "短毛貓",
        tabby: "虎斑貓",
        tuxedo: "賓士貓",
        siamese: "暹羅貓",
        longhair: "長毛貓",
        bobtail: "三色短尾貓",
        ownColor: "為貓咪另設顏色",
        ownColorCaption: "關閉時與選單列顏色一致。",
        color: "貓咪顏色",
        percentage: "顯示 CPU 百分比"
    )

    static let uk = MenuBarCatStrings(
        style: "Кіт",
        caption: "Поруч із показником CPU біжить кіт: що більше працює Mac, то швидше. Коли все спокійно, він знаходить собі іншу розвагу. Інші показники залишаються числовими.",
        type: "Різновид кота",
        shorthair: "Короткошерстий",
        tabby: "Смугастий",
        tuxedo: "Чорно-білий",
        siamese: "Сіамський",
        longhair: "Довгошерстий",
        bobtail: "Триколірний бобтейл",
        ownColor: "Дати коту власний колір",
        ownColorCaption: "Інакше він має колір смуги меню.",
        color: "Колір кота",
        percentage: "Показувати відсоток CPU"
    )
}
