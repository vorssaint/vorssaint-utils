// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MenuBarPinStrings {
    let pin: String
    let unpin: String
    let title: String
    let caption: String
    let stateOn: String
    let stateOff: String
    /// Opens the editor from a menu.
    let customize: String
    let editorHint: String
    let dropHere: String
    let moveHint: String
    let hideReadings: String
    let iconStays: String
    let iconHidden: String
    let panelTabs: String
    let panelTabsCaption: String
    let openPanel: String
}

extension FeatureStrings {
    static func menuBarPins(_ language: AppLanguage) -> MenuBarPinStrings {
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

extension MenuBarPinStrings {
    static let enUS = MenuBarPinStrings(
        pin: "Pin to Menu Bar",
        unpin: "Unpin from Menu Bar",
        title: "Menu bar buttons",
        caption: "Give a control its own icon in the menu bar. Click it to use it, or right-click for more.",
        stateOn: "On",
        stateOff: "Off",
        customize: "Customize Menu Bar…",
        editorHint: "Drag anything below into the bar, or click it. Drag it back down or click it again to hide it.",
        dropHere: "Drag items here",
        moveHint: "To move an icon in the real menu bar, hold Command (⌘) and drag it.",
        hideReadings: "Hide all readings",
        iconStays: "The Vorssaint icon leaves as soon as something else is in the menu bar.",
        iconHidden: "The Vorssaint icon is hidden. Right-click any of its other items in the menu bar for Settings.",
        panelTabs: "Panel tabs",
        panelTabsCaption: "A click opens just that tab. You can also drag a tab out of the panel onto the menu bar.",
        openPanel: "Open Panel"
    )

    static let nl = MenuBarPinStrings(
        pin: "Zet vast in menubalk",
        unpin: "Maak los van menubalk",
        title: "Knoppen in de menubalk",
        caption: "Geef een functie een eigen symbool in de menubalk. Klik om het te gebruiken of klik met de rechtermuisknop voor meer.",
        stateOn: "Aan",
        stateOff: "Uit",
        customize: "Pas menubalk aan…",
        editorHint: "Sleep iets van hieronder naar de balk of klik erop. Sleep het terug of klik nogmaals om het te verbergen.",
        dropHere: "Sleep onderdelen hierheen",
        moveHint: "Houd Command (⌘) ingedrukt en sleep om een symbool in de echte menubalk te verplaatsen.",
        hideReadings: "Verberg alle metingen",
        iconStays: "Het Vorssaint-symbool verdwijnt zodra er iets anders in de menubalk staat.",
        iconHidden: "Het Vorssaint-symbool is verborgen. Klik met de rechtermuisknop op een ander onderdeel van Vorssaint in de menubalk voor de instellingen.",
        panelTabs: "Paneeltabbladen",
        panelTabsCaption: "Een klik opent alleen dat tabblad. Je kunt een tabblad ook vanuit het paneel naar de menubalk slepen.",
        openPanel: "Open paneel"
    )

    static let ptBR = MenuBarPinStrings(
        pin: "Fixar na barra de menus",
        unpin: "Desafixar da barra de menus",
        title: "Botões na barra de menus",
        caption: "Dê a um controle um ícone próprio na barra de menus. Clique para usar ou clique com o botão direito para ver mais.",
        stateOn: "Ativado",
        stateOff: "Desativado",
        customize: "Personalizar barra de menus…",
        editorHint: "Arraste qualquer item abaixo para a barra ou clique nele. Arraste de volta ou clique de novo para ocultar.",
        dropHere: "Arraste itens para cá",
        moveHint: "Para mover um ícone na barra de menus real, segure Command (⌘) e arraste.",
        hideReadings: "Ocultar todas as métricas",
        iconStays: "O ícone do Vorssaint sai assim que houver outra coisa na barra de menus.",
        iconHidden: "O ícone do Vorssaint está oculto. Clique com o botão direito em outro item dele na barra de menus para abrir os Ajustes.",
        panelTabs: "Abas do painel",
        panelTabsCaption: "Um clique abre só essa aba. Você também pode arrastar uma aba do painel para a barra de menus.",
        openPanel: "Abrir painel"
    )

    static let tr = MenuBarPinStrings(
        pin: "Menü çubuğuna sabitle",
        unpin: "Menü çubuğundan kaldır",
        title: "Menü çubuğu düğmeleri",
        caption: "Bir denetime menü çubuğunda kendi simgesini verin. Kullanmak için tıklayın, daha fazlası için sağ tıklayın.",
        stateOn: "Açık",
        stateOff: "Kapalı",
        customize: "Menü çubuğunu özelleştir…",
        editorHint: "Aşağıdan bir öğeyi çubuğa sürükleyin veya tıklayın. Gizlemek için geri sürükleyin ya da yeniden tıklayın.",
        dropHere: "Öğeleri buraya sürükleyin",
        moveHint: "Gerçek menü çubuğunda bir simgeyi taşımak için Command (⌘) tuşunu basılı tutup sürükleyin.",
        hideReadings: "Tüm metrikleri gizle",
        iconStays: "Menü çubuğunda başka bir şey olduğunda Vorssaint simgesi kalkar.",
        iconHidden: "Vorssaint simgesi gizli. Ayarlar için menü çubuğundaki başka bir Vorssaint öğesine sağ tıklayın.",
        panelTabs: "Panel sekmeleri",
        panelTabsCaption: "Tıklamak yalnızca o sekmeyi açar. Bir sekmeyi panelden menü çubuğuna da sürükleyebilirsiniz.",
        openPanel: "Paneli Aç"
    )

    static let ru = MenuBarPinStrings(
        pin: "Закрепить в строке меню",
        unpin: "Открепить от строки меню",
        title: "Кнопки в строке меню",
        caption: "Отдельный значок функции в строке меню. Нажмите, чтобы использовать, или щёлкните правой кнопкой для других действий.",
        stateOn: "Включено",
        stateOff: "Выключено",
        customize: "Настроить строку меню…",
        editorHint: "Перетащите любой элемент снизу в строку или нажмите его. Чтобы скрыть, перетащите обратно или нажмите ещё раз.",
        dropHere: "Перетащите элементы сюда",
        moveHint: "Чтобы переместить значок в настоящей строке меню, удерживайте Command (⌘) и перетащите его.",
        hideReadings: "Скрыть все метрики",
        iconStays: "Значок Vorssaint исчезнет, как только в строке меню появится что-то ещё.",
        iconHidden: "Значок Vorssaint скрыт. Чтобы открыть настройки, щёлкните правой кнопкой другой элемент Vorssaint в строке меню.",
        panelTabs: "Вкладки панели",
        panelTabsCaption: "Щелчок открывает только эту вкладку. Вкладку также можно перетащить из панели в строку меню.",
        openPanel: "Открыть панель"
    )

    static let es = MenuBarPinStrings(
        pin: "Fijar en la barra de menús",
        unpin: "Quitar de la barra de menús",
        title: "Botones en la barra de menús",
        caption: "Da a un control su propio icono en la barra de menús. Haz clic para usarlo o clic derecho para ver más.",
        stateOn: "Activado",
        stateOff: "Desactivado",
        customize: "Personalizar la barra de menús…",
        editorHint: "Arrastra cualquier elemento de abajo a la barra o haz clic en él. Arrástralo de vuelta o haz clic otra vez para ocultarlo.",
        dropHere: "Arrastra elementos aquí",
        moveHint: "Para mover un icono en la barra de menús real, mantén pulsada Comando (⌘) y arrástralo.",
        hideReadings: "Ocultar todas las métricas",
        iconStays: "El icono de Vorssaint se va en cuanto haya otra cosa en la barra de menús.",
        iconHidden: "El icono de Vorssaint está oculto. Haz clic derecho en otro de sus elementos en la barra de menús para abrir los ajustes.",
        panelTabs: "Pestañas del panel",
        panelTabsCaption: "Un clic abre solo esa pestaña. También puedes arrastrar una pestaña del panel a la barra de menús.",
        openPanel: "Abrir panel"
    )

    static let ca = MenuBarPinStrings(
        pin: "Fixa a la barra de menús",
        unpin: "Treu de la barra de menús",
        title: "Botons a la barra de menús",
        caption: "Dona a un control la seva pròpia icona a la barra de menús. Fes clic per utilitzar-lo o clic dret per veure’n més.",
        stateOn: "Activat",
        stateOff: "Desactivat",
        customize: "Personalitza la barra de menús…",
        editorHint: "Arrossega qualsevol element de sota a la barra o fes-hi clic. Torna’l a arrossegar avall o fes-hi clic un altre cop per ocultar-lo.",
        dropHere: "Arrossega elements aquí",
        moveHint: "Per moure una icona a la barra de menús real, mantén premuda Ordre (⌘) i arrossega-la.",
        hideReadings: "Oculta totes les mètriques",
        iconStays: "La icona de Vorssaint desapareix quan hi ha alguna altra cosa a la barra de menús.",
        iconHidden: "La icona de Vorssaint està oculta. Fes clic dret en un altre dels seus elements a la barra de menús per obrir la configuració.",
        panelTabs: "Pestanyes del tauler",
        panelTabsCaption: "Un clic obre només aquesta pestanya. També pots arrossegar una pestanya del tauler a la barra de menús.",
        openPanel: "Obre el tauler"
    )

    static let sk = MenuBarPinStrings(
        pin: "Pripnúť do lišty",
        unpin: "Odopnúť z lišty",
        title: "Tlačidlá v lište",
        caption: "Dajte ovládaciemu prvku vlastnú ikonu v lište. Kliknutím ho použijete, kliknutím pravým tlačidlom zobrazíte viac.",
        stateOn: "Zapnuté",
        stateOff: "Vypnuté",
        customize: "Prispôsobiť lištu…",
        editorHint: "Potiahnite čokoľvek zdola do lišty alebo na to kliknite. Potiahnutím späť alebo ďalším kliknutím to skryjete.",
        dropHere: "Sem potiahnite položky",
        moveHint: "Ak chcete presunúť ikonu v skutočnej lište, podržte Command (⌘) a potiahnite ju.",
        hideReadings: "Skryť všetky metriky",
        iconStays: "Ikona Vorssaint zmizne, keď bude v lište niečo iné.",
        iconHidden: "Ikona Vorssaint je skrytá. Nastavenia otvoríte kliknutím pravým tlačidlom na inú položku Vorssaint v lište.",
        panelTabs: "Karty panela",
        panelTabsCaption: "Kliknutie otvorí iba danú kartu. Kartu môžete aj presunúť z panela na lištu.",
        openPanel: "Otvoriť panel"
    )

    static let cs = MenuBarPinStrings(
        pin: "Připnout do řádku nabídek",
        unpin: "Odepnout z řádku nabídek",
        title: "Tlačítka v řádku nabídek",
        caption: "Dejte ovládacímu prvku vlastní ikonu v řádku nabídek. Kliknutím ho použijete, kliknutím pravým tlačítkem zobrazíte více.",
        stateOn: "Zapnuto",
        stateOff: "Vypnuto",
        customize: "Přizpůsobit řádek nabídek…",
        editorHint: "Přetáhněte cokoli zespodu do řádku nebo na to klikněte. Přetažením zpět nebo dalším kliknutím to skryjete.",
        dropHere: "Sem přetáhněte položky",
        moveHint: "Chcete-li přesunout ikonu ve skutečném řádku nabídek, podržte Command (⌘) a přetáhněte ji.",
        hideReadings: "Skrýt všechny metriky",
        iconStays: "Ikona Vorssaint zmizí, jakmile bude v řádku nabídek něco jiného.",
        iconHidden: "Ikona Vorssaint je skrytá. Nastavení otevřete kliknutím pravým tlačítkem na jinou položku Vorssaint v řádku nabídek.",
        panelTabs: "Karty panelu",
        panelTabsCaption: "Kliknutí otevře jen danou kartu. Kartu můžete také přetáhnout z panelu na řádek nabídek.",
        openPanel: "Otevřít panel"
    )

    static let de = MenuBarPinStrings(
        pin: "An Menüleiste anheften",
        unpin: "Von Menüleiste lösen",
        title: "Tasten in der Menüleiste",
        caption: "Gib einer Funktion ein eigenes Symbol in der Menüleiste. Klicke, um sie zu verwenden, oder klicke mit der rechten Maustaste für mehr.",
        stateOn: "Ein",
        stateOff: "Aus",
        customize: "Menüleiste anpassen…",
        editorHint: "Ziehe etwas von unten in die Leiste oder klicke darauf. Ziehe es zurück oder klicke erneut, um es auszublenden.",
        dropHere: "Objekte hierher ziehen",
        moveHint: "Um ein Symbol in der echten Menüleiste zu bewegen, halte Command (⌘) gedrückt und ziehe es.",
        hideReadings: "Alle Messwerte ausblenden",
        iconStays: "Das Vorssaint-Symbol verschwindet, sobald etwas anderes in der Menüleiste ist.",
        iconHidden: "Das Vorssaint-Symbol ist ausgeblendet. Klicke mit der rechten Maustaste auf ein anderes Vorssaint-Objekt in der Menüleiste, um die Einstellungen zu öffnen.",
        panelTabs: "Tabs des Panels",
        panelTabsCaption: "Ein Klick öffnet nur diesen Tab. Du kannst einen Tab auch aus dem Panel in die Menüleiste ziehen.",
        openPanel: "Panel öffnen"
    )

    static let fr = MenuBarPinStrings(
        pin: "Épingler dans la barre des menus",
        unpin: "Retirer de la barre des menus",
        title: "Boutons dans la barre des menus",
        caption: "Donner à une commande sa propre icône dans la barre des menus. Cliquer pour l’utiliser, ou faire un clic droit pour en voir plus.",
        stateOn: "Activé",
        stateOff: "Désactivé",
        customize: "Personnaliser la barre des menus…",
        editorHint: "Glissez un élément du bas dans la barre ou cliquez dessus. Glissez-le vers le bas ou cliquez de nouveau pour le masquer.",
        dropHere: "Glissez des éléments ici",
        moveHint: "Pour déplacer une icône dans la vraie barre des menus, maintenez Commande (⌘) et faites-la glisser.",
        hideReadings: "Masquer toutes les métriques",
        iconStays: "L’icône Vorssaint disparaît dès qu’il y a autre chose dans la barre des menus.",
        iconHidden: "L’icône Vorssaint est masquée. Faites un clic droit sur un autre de ses éléments dans la barre des menus pour ouvrir les réglages.",
        panelTabs: "Onglets du panneau",
        panelTabsCaption: "Un clic ouvre uniquement cet onglet. Vous pouvez aussi faire glisser un onglet du panneau vers la barre des menus.",
        openPanel: "Ouvrir le panneau"
    )

    static let it = MenuBarPinStrings(
        pin: "Fissa nella barra dei menu",
        unpin: "Rimuovi dalla barra dei menu",
        title: "Pulsanti nella barra dei menu",
        caption: "Dai a un controllo la propria icona nella barra dei menu. Fai clic per usarlo o clic destro per altre opzioni.",
        stateOn: "Attivo",
        stateOff: "Non attivo",
        customize: "Personalizza barra dei menu…",
        editorHint: "Trascina un elemento dal basso nella barra o fai clic. Trascinalo di nuovo in basso o fai ancora clic per nasconderlo.",
        dropHere: "Trascina qui gli elementi",
        moveHint: "Per spostare un’icona nella vera barra dei menu, tieni premuto Comando (⌘) e trascinala.",
        hideReadings: "Nascondi tutte le metriche",
        iconStays: "L’icona di Vorssaint scompare appena c’è altro nella barra dei menu.",
        iconHidden: "L’icona di Vorssaint è nascosta. Fai clic destro su un altro dei suoi elementi nella barra dei menu per aprire le impostazioni.",
        panelTabs: "Schede del pannello",
        panelTabsCaption: "Un clic apre solo quella scheda. Puoi anche trascinare una scheda dal pannello alla barra dei menu.",
        openPanel: "Apri pannello"
    )

    static let ja = MenuBarPinStrings(
        pin: "メニューバーに固定",
        unpin: "メニューバーから外す",
        title: "メニューバーのボタン",
        caption: "コントロールごとのアイコンをメニューバーに表示します。クリックで実行、右クリックでその他の操作ができます。",
        stateOn: "オン",
        stateOff: "オフ",
        customize: "メニューバーをカスタマイズ…",
        editorHint: "下の項目をバーにドラッグするか、クリックします。下に戻すか、もう一度クリックすると隠れます。",
        dropHere: "ここに項目をドラッグ",
        moveHint: "実際のメニューバーでアイコンを動かすには、Command（⌘）を押しながらドラッグします。",
        hideReadings: "すべてのメトリクスを隠す",
        iconStays: "Vorssaintのアイコンは、メニューバーにほかの項目が入ると消えます。",
        iconHidden: "Vorssaintのアイコンは隠れています。設定を開くには、メニューバーにあるほかのVorssaintの項目を右クリックします。",
        panelTabs: "パネルのタブ",
        panelTabsCaption: "クリックするとそのタブだけが開きます。パネルのタブをメニューバーにドラッグすることもできます。",
        openPanel: "パネルを開く"
    )

    static let ko = MenuBarPinStrings(
        pin: "메뉴 막대에 고정",
        unpin: "메뉴 막대에서 제거",
        title: "메뉴 막대 버튼",
        caption: "제어 항목에 메뉴 막대 전용 아이콘을 줍니다. 클릭하면 실행되고 오른쪽 클릭하면 더 많은 동작이 표시됩니다.",
        stateOn: "켬",
        stateOff: "끔",
        customize: "메뉴 막대 사용자화…",
        editorHint: "아래 항목을 막대로 드래그하거나 클릭하세요. 다시 아래로 드래그하거나 한 번 더 클릭하면 숨겨집니다.",
        dropHere: "여기로 항목 드래그",
        moveHint: "실제 메뉴 막대에서 아이콘을 옮기려면 Command(⌘) 키를 누른 채 드래그하세요.",
        hideReadings: "모든 지표 숨기기",
        iconStays: "메뉴 막대에 다른 항목이 있으면 Vorssaint 아이콘이 사라집니다.",
        iconHidden: "Vorssaint 아이콘이 숨겨져 있습니다. 설정을 열려면 메뉴 막대의 다른 Vorssaint 항목을 오른쪽 클릭하세요.",
        panelTabs: "패널 탭",
        panelTabsCaption: "클릭하면 해당 탭만 열립니다. 패널의 탭을 메뉴 막대로 드래그할 수도 있습니다.",
        openPanel: "패널 열기"
    )

    static let zhHans = MenuBarPinStrings(
        pin: "固定到菜单栏",
        unpin: "从菜单栏取消固定",
        title: "菜单栏按钮",
        caption: "为控制项在菜单栏中显示单独的图标。点按即可使用，右键点按查看更多操作。",
        stateOn: "已开启",
        stateOff: "已关闭",
        customize: "自定义菜单栏…",
        editorHint: "将下方的项目拖到栏中，或点按它。拖回下方或再次点按即可隐藏。",
        dropHere: "将项目拖到这里",
        moveHint: "要在真正的菜单栏中移动图标，请按住 Command (⌘) 并拖动。",
        hideReadings: "隐藏所有指标",
        iconStays: "菜单栏中有其他项目后，Vorssaint 图标就会消失。",
        iconHidden: "Vorssaint 图标已隐藏。右键点按菜单栏中 Vorssaint 的其他项目即可打开设置。",
        panelTabs: "面板标签页",
        panelTabsCaption: "点按即可只打开该标签页。你也可以将标签页从面板拖到菜单栏。",
        openPanel: "打开面板"
    )

    static let zhTW = MenuBarPinStrings(
        pin: "固定在選單列",
        unpin: "從選單列取消固定",
        title: "選單列按鈕",
        caption: "為控制項目在選單列顯示專屬圖像。按一下即可使用，按右鍵可查看更多操作。",
        stateOn: "已開啟",
        stateOff: "已關閉",
        customize: "自訂選單列…",
        editorHint: "將下方的項目拖到列上，或按一下。拖回下方或再按一下即可隱藏。",
        dropHere: "將項目拖到這裡",
        moveHint: "若要在真正的選單列移動圖示，請按住 Command (⌘) 並拖移。",
        hideReadings: "隱藏所有指標",
        iconStays: "選單列有其他項目後，Vorssaint 圖示就會消失。",
        iconHidden: "Vorssaint 圖示已隱藏。以右鍵按一下選單列中 Vorssaint 的其他項目即可打開設定。",
        panelTabs: "面板標籤頁",
        panelTabsCaption: "按一下即可只開啟該標籤頁。你也可以將標籤頁從面板拖到選單列。",
        openPanel: "開啟面板"
    )

    static let zhHK = MenuBarPinStrings(
        pin: "固定在選單列",
        unpin: "從選單列取消固定",
        title: "選單列按鈕",
        caption: "為控制項目在選單列顯示專屬圖像。按一下即可使用，按右鍵可查看更多操作。",
        stateOn: "已開啟",
        stateOff: "已關閉",
        customize: "自訂選單列…",
        editorHint: "將下方的項目拖到列上，或按一下。拖回下方或再按一下即可隱藏。",
        dropHere: "將項目拖到這裏",
        moveHint: "如要在真正的選單列移動圖示，請按住 Command (⌘) 並拖移。",
        hideReadings: "隱藏所有指標",
        iconStays: "選單列有其他項目後，Vorssaint 圖示就會消失。",
        iconHidden: "Vorssaint 圖示已隱藏。以右鍵按一下選單列中 Vorssaint 的其他項目即可打開設定。",
        panelTabs: "面板分頁",
        panelTabsCaption: "按一下即可只開啟該分頁。你亦可將分頁從面板拖到選單列。",
        openPanel: "開啟面板"
    )

    static let uk = MenuBarPinStrings(
        pin: "Закріпити в рядку меню",
        unpin: "Відкріпити від рядка меню",
        title: "Кнопки в рядку меню",
        caption: "Окрема піктограма функції в рядку меню. Натисніть, щоб використати, або клацніть правою кнопкою для інших дій.",
        stateOn: "Увімкнено",
        stateOff: "Вимкнено",
        customize: "Налаштувати рядок меню…",
        editorHint: "Перетягніть будь-який елемент знизу в рядок або натисніть його. Щоб сховати, перетягніть назад або натисніть ще раз.",
        dropHere: "Перетягніть елементи сюди",
        moveHint: "Щоб перемістити значок у справжньому рядку меню, утримуйте Command (⌘) і перетягніть його.",
        hideReadings: "Сховати всі метрики",
        iconStays: "Значок Vorssaint зникне, щойно в рядку меню з’явиться щось інше.",
        iconHidden: "Значок Vorssaint приховано. Щоб відкрити налаштування, клацніть правою кнопкою інший елемент Vorssaint у рядку меню.",
        panelTabs: "Вкладки панелі",
        panelTabsCaption: "Клацання відкриває лише цю вкладку. Вкладку також можна перетягнути з панелі на рядок меню.",
        openPanel: "Відкрити панель"
    )
}
