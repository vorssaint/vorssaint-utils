// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MouseButtonFeatureStrings {
    let pageTitle: String
    let hubDescription: String
    let enableLabel: String
    let enableCaption: String
    let addButton: String
    let captureWaiting: String
    let captureCancel: String
    let captureBlind: String
    let captureUnsupported: String
    let captureWheel: String
    let captureExists: String
    let captureHint: String
    let middleButtonName: String
    let backButtonName: String
    let forwardButtonName: String
    let otherButtonFormat: String      // "Button %d"
    let setShortcutButton: String
    let removeButton: String
    let emptyCaption: String
    let rowWheelNote: String
    let manageButton: String
    let panelCaption: String
    let sideWheelLeftName: String
    let sideWheelRightName: String
    let spacesEnableLabel: String
    let spacesEnableCaption: String
    let spacesPickButton: String
    let spacesShortcutsOffNote: String
    // The drag capture cannot borrow the shortcut capture's strings: it
    // refuses the side wheel by design, and its refusals must not point at a
    // list that is off screen with the shortcut switch off. New fields, so the
    // memberwise initializer makes a missing language a compile error.
    let spacesCaptureWaiting: String
    let spacesCaptureUnsupported: String
    let spacesCaptureExists: String
    let spacesFollowsDragLabel: String
    let spacesFollowsDragCaption: String
    // Scroll sideways while a button is held (issue #4736). It borrows the
    // drag's capture prompt and picker label; only its refusals differ.
    let sidewaysEnableLabel: String
    let sidewaysEnableCaption: String
    let sidewaysCaptureUnsupported: String
    /// A held-button capture that met a button the other held job already has.
    let heldButtonTaken: String
}

extension FeatureStrings {
    static func mouseButtons(_ language: AppLanguage) -> MouseButtonFeatureStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        }
    }
}

extension MouseButtonFeatureStrings {
    static let enUS = MouseButtonFeatureStrings(
        pageTitle: "Mouse button shortcuts",
        hubDescription: "Extra buttons and side-wheel directions press a key combination you choose.",
        enableLabel: "Use extra buttons as shortcuts",
        enableCaption: "Each extra button or side-wheel direction can press a key combination for you. While it has a shortcut, it stops doing what it did before.",
        addButton: "Add a button or side wheel",
        captureWaiting: "Now press an extra button or move the side wheel.",
        captureCancel: "Cancel",
        captureBlind: "Vorssaint cannot watch the mouse right now.",
        captureUnsupported: "That input cannot take a shortcut. Use an extra button or a side-wheel direction.",
        captureWheel: "That button already opens the radial menu. Pick another one, or free it there first.",
        captureExists: "That button or direction is already on the list below.",
        captureHint: "If nothing happens, your mouse’s own software may already be using that control.",
        middleButtonName: "Middle button",
        backButtonName: "Back side button",
        forwardButtonName: "Forward side button",
        otherButtonFormat: "Button %d",
        setShortcutButton: "Set shortcut",
        removeButton: "Remove",
        emptyCaption: "No shortcuts yet. Add a button or side-wheel direction.",
        rowWheelNote: "This button opens the radial menu now, so the shortcut waits.",
        manageButton: "Set up…",
        panelCaption: "Extra buttons and side-wheel directions press key combinations you choose.",
        sideWheelLeftName: "Side wheel left",
        sideWheelRightName: "Side wheel right",
        spacesEnableLabel: "Switch Spaces by dragging a button",
        spacesEnableCaption: "Hold the chosen button and drag: left or right moves one Space over, up opens Mission Control, down opens App Exposé. A short click still does what it always did.",
        spacesPickButton: "Choose a button",
        spacesShortcutsOffNote: "The Mission Control keyboard shortcuts are switched off in System Settings, so this gesture has nothing to ask for.",
        spacesCaptureWaiting: "Now press the middle button or an extra button.",
        spacesCaptureUnsupported: "That input cannot be held for a drag. Use the middle button or an extra button.",
        spacesCaptureExists: "That button already has a shortcut. Pick another one.",
        spacesFollowsDragLabel: "Spaces follow the drag",
        spacesFollowsDragCaption: "Dragging right brings the Space on the left, the way a trackpad swipe carries it along with your fingers.",
        sidewaysEnableLabel: "Scroll sideways while holding a button",
        sidewaysEnableCaption: "Hold the chosen button and turn the wheel to scroll left and right. A short click still does what it always did.",
        sidewaysCaptureUnsupported: "That input cannot be held. Use the middle button or an extra button.",
        heldButtonTaken: "That button already has another job here. Pick another one."
    )

    static let ptBR = MouseButtonFeatureStrings(
        pageTitle: "Atalhos nos botões do mouse",
        hubDescription: "Botões extras e os sentidos da roda lateral apertam uma combinação de teclas que você escolher.",
        enableLabel: "Usar botões extras como atalhos",
        enableCaption: "Cada botão extra ou sentido da roda lateral pode apertar uma combinação de teclas por você. Enquanto tem um atalho, deixa de fazer o que fazia antes.",
        addButton: "Adicionar botão ou roda lateral",
        captureWaiting: "Agora aperte um botão extra ou mova a roda lateral.",
        captureCancel: "Cancelar",
        captureBlind: "O Vorssaint não consegue observar o mouse agora.",
        captureUnsupported: "Esse controle não pode receber atalho. Use um botão extra ou um sentido da roda lateral.",
        captureWheel: "Esse botão já abre o menu radial. Escolha outro, ou libere ele lá primeiro.",
        captureExists: "Esse botão ou sentido já está na lista abaixo.",
        captureHint: "Se nada acontecer, o software do próprio mouse pode já estar usando esse controle.",
        middleButtonName: "Botão central",
        backButtonName: "Botão lateral de voltar",
        forwardButtonName: "Botão lateral de avançar",
        otherButtonFormat: "Botão %d",
        setShortcutButton: "Definir atalho",
        removeButton: "Remover",
        emptyCaption: "Nenhum atalho ainda. Adicione um botão ou sentido da roda lateral.",
        rowWheelNote: "Esse botão abre o menu radial agora, então o atalho fica esperando.",
        manageButton: "Configurar…",
        panelCaption: "Botões extras e os sentidos da roda lateral apertam combinações de teclas que você escolher.",
        sideWheelLeftName: "Roda lateral para a esquerda",
        sideWheelRightName: "Roda lateral para a direita",
        spacesEnableLabel: "Trocar de Espaço arrastando um botão",
        spacesEnableCaption: "Segure o botão escolhido e arraste: para a esquerda ou a direita muda um Espaço, para cima abre o Mission Control, para baixo abre o Exposé do app. Um clique curto continua fazendo o que sempre fez.",
        spacesPickButton: "Escolher um botão",
        spacesShortcutsOffNote: "Os atalhos de teclado do Mission Control estão desligados nos Ajustes do Sistema, então este gesto não tem o que pedir.",
        spacesCaptureWaiting: "Agora aperte o botão central ou um botão extra.",
        spacesCaptureUnsupported: "Esse controle não dá para segurar e arrastar. Use o botão central ou um botão extra.",
        spacesCaptureExists: "Esse botão já tem um atalho. Escolha outro.",
        spacesFollowsDragLabel: "Espaços acompanham o arrasto",
        spacesFollowsDragCaption: "Arrastar para a direita traz o Espaço da esquerda, como um deslize no trackpad leva o Espaço junto com os dedos.",
        sidewaysEnableLabel: "Rolar na horizontal segurando um botão",
        sidewaysEnableCaption: "Segure o botão escolhido e gire a roda para rolar para a esquerda e para a direita. Um clique curto continua fazendo o que sempre fez.",
        sidewaysCaptureUnsupported: "Esse controle não dá para segurar. Use o botão central ou um botão extra.",
        heldButtonTaken: "Esse botão já tem outra função aqui. Escolha outro."
    )

    static let tr = MouseButtonFeatureStrings(
        pageTitle: "Fare düğmesi kısayolları",
        hubDescription: "Ekstra fare düğmeleri ve yan teker yönleri seçtiğiniz bir tuş birleşimine basar.",
        enableLabel: "Ekstra düğmeleri kısayol olarak kullan",
        enableCaption: "Her ekstra düğme veya yan teker yönü sizin yerinize bir tuş birleşimine basabilir. Kısayolu varken önceki işlevini yapmayı bırakır.",
        addButton: "Düğme veya yan teker ekle",
        captureWaiting: "Şimdi ek bir düğmeye basın veya yan tekeri hareket ettirin.",
        captureCancel: "Vazgeç",
        captureBlind: "Vorssaint şu anda fareyi izleyemiyor.",
        captureUnsupported: "Bu girişe kısayol verilemez. Ek bir düğme veya yan teker yönü kullanın.",
        captureWheel: "Bu düğme zaten dairesel menüyü açıyor. Başka bir düğme seçin veya önce orada serbest bırakın.",
        captureExists: "Bu düğme veya yön zaten aşağıdaki listede.",
        captureHint: "Hiçbir şey olmuyorsa farenin kendi yazılımı bu denetimi kullanıyor olabilir.",
        middleButtonName: "Orta düğme",
        backButtonName: "Geri yan düğmesi",
        forwardButtonName: "İleri yan düğmesi",
        otherButtonFormat: "Düğme %d",
        setShortcutButton: "Kısayol belirle",
        removeButton: "Kaldır",
        emptyCaption: "Henüz kısayol yok. Bir düğme veya yan teker yönü ekleyin.",
        rowWheelNote: "Bu düğme şu anda dairesel menüyü açıyor, kısayol bekliyor.",
        manageButton: "Ayarla…",
        panelCaption: "Ekstra düğmeler ve yan teker yönleri seçtiğiniz tuş birleşimlerine basar.",
        sideWheelLeftName: "Yan teker sola",
        sideWheelRightName: "Yan teker sağa",
        spacesEnableLabel: "Düğmeyi sürükleyerek Alanlar arasında geçiş yap",
        spacesEnableCaption: "Seçtiğiniz düğmeyi basılı tutup sürükleyin: sola veya sağa bir Alan kaydırır, yukarı Mission Control’ü, aşağı Uygulama Exposé’sini açar. Kısa bir tıklama eskiden yaptığını yapmaya devam eder.",
        spacesPickButton: "Bir düğme seç",
        spacesShortcutsOffNote: "Mission Control klavye kısayolları Sistem Ayarları’nda kapalı, bu yüzden bu hareketin isteyeceği bir şey yok.",
        spacesCaptureWaiting: "Şimdi orta düğmeye veya ek bir düğmeye basın.",
        spacesCaptureUnsupported: "Bu giriş basılı tutulup sürüklenemez. Orta düğmeyi veya ek bir düğmeyi kullanın.",
        spacesCaptureExists: "Bu düğmenin zaten bir kısayolu var. Başka bir düğme seçin.",
        spacesFollowsDragLabel: "Alanlar sürüklemeyi izler",
        spacesFollowsDragCaption: "Sağa sürüklemek soldaki Alanı getirir; izleme dörtgeninde kaydırmanın Alanı parmaklarınızla birlikte taşıması gibi.",
        sidewaysEnableLabel: "Düğme basılıyken yatay kaydırma",
        sidewaysEnableCaption: "Seçtiğiniz düğmeyi basılı tutup tekerleği çevirerek sola ve sağa kaydırın. Kısa bir tıklama eskiden yaptığını yapmaya devam eder.",
        sidewaysCaptureUnsupported: "Bu giriş basılı tutulamaz. Orta düğmeyi veya ek bir düğmeyi kullanın.",
        heldButtonTaken: "Bu düğmenin burada zaten başka bir görevi var. Başka bir düğme seçin."
    )

    static let ru = MouseButtonFeatureStrings(
        pageTitle: "Сочетания на кнопках мыши",
        hubDescription: "Дополнительные кнопки и направления бокового колёсика нажимают выбранное вами сочетание клавиш.",
        enableLabel: "Использовать дополнительные кнопки как сочетания",
        enableCaption: "Каждая дополнительная кнопка или направление бокового колёсика может нажимать сочетание клавиш за вас. Пока у него есть сочетание, прежнее действие не выполняется.",
        addButton: "Добавить кнопку или боковое колёсико",
        captureWaiting: "Теперь нажмите дополнительную кнопку или прокрутите боковое колёсико.",
        captureCancel: "Отменить",
        captureBlind: "Vorssaint сейчас не может отслеживать мышь.",
        captureUnsupported: "Этому элементу нельзя назначить сочетание. Используйте дополнительную кнопку или направление бокового колёсика.",
        captureWheel: "Эта кнопка уже открывает радиальное меню. Выберите другую или сначала освободите её там.",
        captureExists: "Эта кнопка или направление уже есть в списке ниже.",
        captureHint: "Если ничего не происходит, этот элемент уже может использоваться программой мыши.",
        middleButtonName: "Средняя кнопка",
        backButtonName: "Боковая кнопка «Назад»",
        forwardButtonName: "Боковая кнопка «Вперёд»",
        otherButtonFormat: "Кнопка %d",
        setShortcutButton: "Задать сочетание",
        removeButton: "Удалить",
        emptyCaption: "Сочетаний пока нет. Добавьте кнопку или направление бокового колёсика.",
        rowWheelNote: "Эта кнопка сейчас открывает радиальное меню, поэтому сочетание ждёт.",
        manageButton: "Настроить…",
        panelCaption: "Дополнительные кнопки и направления бокового колёсика нажимают выбранные вами сочетания клавиш.",
        sideWheelLeftName: "Боковое колёсико влево",
        sideWheelRightName: "Боковое колёсико вправо",
        spacesEnableLabel: "Переключать рабочие столы перетаскиванием кнопки",
        spacesEnableCaption: "Удерживайте выбранную кнопку и перетаскивайте: влево или вправо переключает на соседний рабочий стол, вверх открывает Mission Control, вниз открывает Exposé приложения. Короткое нажатие по-прежнему делает то, что делало раньше.",
        spacesPickButton: "Выбрать кнопку",
        spacesShortcutsOffNote: "Сочетания клавиш Mission Control отключены в Системных настройках, поэтому этому жесту не о чем просить.",
        spacesCaptureWaiting: "Теперь нажмите среднюю или дополнительную кнопку.",
        spacesCaptureUnsupported: "Этот элемент нельзя удерживать для перетаскивания. Используйте среднюю или дополнительную кнопку.",
        spacesCaptureExists: "У этой кнопки уже есть сочетание. Выберите другую.",
        spacesFollowsDragLabel: "Рабочие столы следуют за перетаскиванием",
        spacesFollowsDragCaption: "Перетаскивание вправо открывает рабочий стол слева, как жест на трекпаде уводит его вместе с пальцами.",
        sidewaysEnableLabel: "Горизонтальная прокрутка с зажатой кнопкой",
        sidewaysEnableCaption: "Удерживайте выбранную кнопку и крутите колесо, чтобы прокручивать влево и вправо. Короткое нажатие по-прежнему делает то, что делало раньше.",
        sidewaysCaptureUnsupported: "Этот элемент нельзя удерживать. Используйте среднюю или дополнительную кнопку.",
        heldButtonTaken: "У этой кнопки уже есть другая задача в этом разделе. Выберите другую."
    )

    static let es = MouseButtonFeatureStrings(
        pageTitle: "Atajos en los botones del ratón",
        hubDescription: "Los botones extra y las direcciones de la rueda lateral pulsan una combinación de teclas que tú eliges.",
        enableLabel: "Usar botones extra como atajos",
        enableCaption: "Cada botón extra o dirección de la rueda lateral puede pulsar una combinación de teclas por ti. Mientras tiene un atajo, deja de hacer lo que hacía antes.",
        addButton: "Añadir botón o rueda lateral",
        captureWaiting: "Ahora pulsa un botón extra o mueve la rueda lateral.",
        captureCancel: "Cancelar",
        captureBlind: "Vorssaint no puede observar el ratón ahora mismo.",
        captureUnsupported: "Esa entrada no puede recibir un atajo. Usa un botón extra o una dirección de la rueda lateral.",
        captureWheel: "Ese botón ya abre el menú radial. Elige otro, o libéralo allí primero.",
        captureExists: "Ese botón o dirección ya está en la lista de abajo.",
        captureHint: "Si no pasa nada, puede que el software del propio ratón ya use ese control.",
        middleButtonName: "Botón central",
        backButtonName: "Botón lateral de retroceso",
        forwardButtonName: "Botón lateral de avance",
        otherButtonFormat: "Botón %d",
        setShortcutButton: "Definir atajo",
        removeButton: "Eliminar",
        emptyCaption: "Aún no hay atajos. Añade un botón o una dirección de la rueda lateral.",
        rowWheelNote: "Ese botón abre el menú radial ahora, así que el atajo queda en espera.",
        manageButton: "Configurar…",
        panelCaption: "Los botones extra y las direcciones de la rueda lateral pulsan combinaciones de teclas que tú eliges.",
        sideWheelLeftName: "Rueda lateral a la izquierda",
        sideWheelRightName: "Rueda lateral a la derecha",
        spacesEnableLabel: "Cambiar de Espacio arrastrando un botón",
        spacesEnableCaption: "Mantén pulsado el botón elegido y arrastra: a la izquierda o a la derecha cambia un Espacio, hacia arriba abre Mission Control y hacia abajo abre Exposé de apps. Un clic corto sigue haciendo lo de siempre.",
        spacesPickButton: "Elegir un botón",
        spacesShortcutsOffNote: "Los atajos de teclado de Mission Control están desactivados en Ajustes del Sistema, así que este gesto no tiene nada que pedir.",
        spacesCaptureWaiting: "Ahora pulsa el botón central o un botón extra.",
        spacesCaptureUnsupported: "Esa entrada no se puede mantener pulsada para arrastrar. Usa el botón central o un botón extra.",
        spacesCaptureExists: "Ese botón ya tiene un atajo. Elige otro.",
        spacesFollowsDragLabel: "Los Espacios siguen el arrastre",
        spacesFollowsDragCaption: "Arrastrar a la derecha trae el Espacio de la izquierda, igual que un deslizamiento en el trackpad lo lleva con tus dedos.",
        sidewaysEnableLabel: "Desplazamiento horizontal al mantener un botón",
        sidewaysEnableCaption: "Mantén pulsado el botón elegido y gira la rueda para desplazarte a izquierda y derecha. Un clic corto sigue haciendo lo de siempre.",
        sidewaysCaptureUnsupported: "Esa entrada no se puede mantener pulsada. Usa el botón central o un botón extra.",
        heldButtonTaken: "Ese botón ya tiene otra función aquí. Elige otro."
    )

    static let sk = MouseButtonFeatureStrings(
        pageTitle: "Skratky tlačidiel myši",
        hubDescription: "Extra tlačidlá a smery bočného kolieska stláčajú kombináciu klávesov, ktorú si vyberiete.",
        enableLabel: "Používať extra tlačidlá ako skratky",
        enableCaption: "Každé extra tlačidlo alebo smer bočného kolieska môže za vás stlačiť kombináciu klávesov. Kým má skratku, prestane robiť to, čo predtým.",
        addButton: "Pridať tlačidlo alebo bočné koliesko",
        captureWaiting: "Teraz stlačte extra tlačidlo alebo pohnite bočným kolieskom.",
        captureCancel: "Zrušiť",
        captureBlind: "Vorssaint teraz nemôže sledovať myš.",
        captureUnsupported: "Tomuto vstupu nemožno priradiť skratku. Použite extra tlačidlo alebo smer bočného kolieska.",
        captureWheel: "Toto tlačidlo už otvára radiálne menu. Vyberte iné, alebo ho tam najprv uvoľnite.",
        captureExists: "Toto tlačidlo alebo smer už je v zozname nižšie.",
        captureHint: "Ak sa nič nestane, tento ovládací prvok už možno používa vlastný softvér myši.",
        middleButtonName: "Stredné tlačidlo",
        backButtonName: "Bočné tlačidlo späť",
        forwardButtonName: "Bočné tlačidlo dopredu",
        otherButtonFormat: "Tlačidlo %d",
        setShortcutButton: "Nastaviť skratku",
        removeButton: "Odstrániť",
        emptyCaption: "Zatiaľ žiadne skratky. Pridajte tlačidlo alebo smer bočného kolieska.",
        rowWheelNote: "Toto tlačidlo teraz otvára radiálne menu, takže skratka čaká.",
        manageButton: "Nastaviť…",
        panelCaption: "Extra tlačidlá a smery bočného kolieska stláčajú kombinácie klávesov, ktoré si vyberiete.",
        sideWheelLeftName: "Bočné koliesko vľavo",
        sideWheelRightName: "Bočné koliesko vpravo",
        spacesEnableLabel: "Prepínať plochy presunutím tlačidla",
        spacesEnableCaption: "Podržte zvolené tlačidlo a presuňte: vľavo alebo vpravo prejde o jednu plochu, hore otvorí Mission Control, dole otvorí Exposé aplikácie. Krátke kliknutie naďalej robí to, čo vždy.",
        spacesPickButton: "Vybrať tlačidlo",
        spacesShortcutsOffNote: "Klávesové skratky pre Mission Control sú v Systémových nastaveniach vypnuté, takže toto gesto nemá o čo požiadať.",
        spacesCaptureWaiting: "Teraz stlačte stredné alebo extra tlačidlo.",
        spacesCaptureUnsupported: "Tento vstup nemožno podržať pre presunutie. Použite stredné alebo extra tlačidlo.",
        spacesCaptureExists: "Toto tlačidlo už má skratku. Vyberte iné.",
        spacesFollowsDragLabel: "Plochy sledujú presun",
        spacesFollowsDragCaption: "Presunutie doprava privedie plochu vľavo, rovnako ako ju ťah po trackpade unáša spolu s vašimi prstami.",
        sidewaysEnableLabel: "Rolovať do strán pri podržaní tlačidla",
        sidewaysEnableCaption: "Podržte zvolené tlačidlo a otáčaním kolieska rolujte doľava a doprava. Krátke kliknutie naďalej robí to, čo vždy.",
        sidewaysCaptureUnsupported: "Tento vstup nemožno podržať. Použite stredné alebo extra tlačidlo.",
        heldButtonTaken: "Toto tlačidlo už má tu inú úlohu. Vyberte iné."
    )

    static let de = MouseButtonFeatureStrings(
        pageTitle: "Kurzbefehle auf Maustasten",
        hubDescription: "Zusätzliche Maustasten und Richtungen des seitlichen Rads drücken einen Tastaturkurzbefehl deiner Wahl.",
        enableLabel: "Zusatztasten als Kurzbefehle verwenden",
        enableCaption: "Jede zusätzliche Maustaste oder Richtung des seitlichen Rads kann einen Tastaturkurzbefehl für dich drücken. Solange sie einen Kurzbefehl hat, gilt ihre bisherige Funktion nicht.",
        addButton: "Taste oder seitliches Rad hinzufügen",
        captureWaiting: "Drücke jetzt eine Zusatztaste oder bewege das seitliche Rad.",
        captureCancel: "Abbrechen",
        captureBlind: "Vorssaint kann die Maus gerade nicht beobachten.",
        captureUnsupported: "Diese Eingabe kann keinen Kurzbefehl bekommen. Verwende eine Zusatztaste oder eine Richtung des seitlichen Rads.",
        captureWheel: "Diese Taste öffnet bereits das Radialmenü. Wähle eine andere oder gib sie dort zuerst frei.",
        captureExists: "Diese Taste oder Richtung steht schon in der Liste unten.",
        captureHint: "Wenn nichts passiert, verwendet vielleicht die Software der Maus diese Steuerung bereits.",
        middleButtonName: "Mittlere Maustaste",
        backButtonName: "Seitliche Zurück-Taste",
        forwardButtonName: "Seitliche Vorwärts-Taste",
        otherButtonFormat: "Taste %d",
        setShortcutButton: "Kurzbefehl festlegen",
        removeButton: "Entfernen",
        emptyCaption: "Noch keine Kurzbefehle. Füge eine Taste oder Richtung des seitlichen Rads hinzu.",
        rowWheelNote: "Diese Taste öffnet gerade das Radialmenü, der Kurzbefehl wartet daher.",
        manageButton: "Einrichten…",
        panelCaption: "Zusätzliche Maustasten und Richtungen des seitlichen Rads drücken Tastaturkurzbefehle deiner Wahl.",
        sideWheelLeftName: "Seitliches Rad nach links",
        sideWheelRightName: "Seitliches Rad nach rechts",
        spacesEnableLabel: "Spaces durch Ziehen einer Taste wechseln",
        spacesEnableCaption: "Halte die gewählte Taste gedrückt und ziehe: nach links oder rechts einen Space weiter, nach oben öffnet Mission Control, nach unten App-Exposé. Ein kurzer Klick tut weiterhin, was er immer tat.",
        spacesPickButton: "Taste wählen",
        spacesShortcutsOffNote: "Die Tastaturkurzbefehle für Mission Control sind in den Systemeinstellungen ausgeschaltet, also hat diese Geste nichts, worum sie bitten könnte.",
        spacesCaptureWaiting: "Drücke jetzt die mittlere Maustaste oder eine Zusatztaste.",
        spacesCaptureUnsupported: "Diese Eingabe lässt sich nicht gedrückt halten und ziehen. Verwende die mittlere Maustaste oder eine Zusatztaste.",
        spacesCaptureExists: "Diese Taste hat schon einen Kurzbefehl. Wähle eine andere.",
        spacesFollowsDragLabel: "Spaces folgen der Ziehbewegung",
        spacesFollowsDragCaption: "Nach rechts ziehen holt den Space links daneben, so wie eine Streichbewegung auf dem Trackpad ihn mit den Fingern mitnimmt.",
        sidewaysEnableLabel: "Mit gedrückter Maustaste horizontal scrollen",
        sidewaysEnableCaption: "Halte die gewählte Taste gedrückt und dreh am Rad, um nach links und rechts zu scrollen. Ein kurzer Klick tut weiterhin, was er immer tat.",
        sidewaysCaptureUnsupported: "Diese Eingabe lässt sich nicht gedrückt halten. Verwende die mittlere Maustaste oder eine Zusatztaste.",
        heldButtonTaken: "Diese Taste hat in diesem Bereich schon eine andere Aufgabe. Wähle eine andere."
    )

    static let fr = MouseButtonFeatureStrings(
        pageTitle: "Raccourcis sur les boutons de la souris",
        hubDescription: "Les boutons supplémentaires et les directions de la molette latérale appuient sur une combinaison de touches de votre choix.",
        enableLabel: "Utiliser les boutons supplémentaires comme raccourcis",
        enableCaption: "Chaque bouton supplémentaire ou direction de la molette latérale peut appuyer sur une combinaison de touches pour vous. Tant qu’un raccourci lui est attribué, son ancienne action est suspendue.",
        addButton: "Ajouter un bouton ou la molette latérale",
        captureWaiting: "Appuyez sur un bouton supplémentaire ou tournez la molette latérale.",
        captureCancel: "Annuler",
        captureBlind: "Vorssaint ne peut pas observer la souris pour le moment.",
        captureUnsupported: "Cette commande ne peut pas recevoir de raccourci. Utilisez un bouton supplémentaire ou une direction de la molette latérale.",
        captureWheel: "Ce bouton ouvre déjà le menu radial. Choisissez-en un autre, ou libérez-le là-bas d’abord.",
        captureExists: "Ce bouton ou cette direction est déjà dans la liste ci-dessous.",
        captureHint: "Si rien ne se passe, le logiciel de la souris utilise peut-être déjà cette commande.",
        middleButtonName: "Bouton du milieu",
        backButtonName: "Bouton latéral précédent",
        forwardButtonName: "Bouton latéral suivant",
        otherButtonFormat: "Bouton %d",
        setShortcutButton: "Définir le raccourci",
        removeButton: "Supprimer",
        emptyCaption: "Aucun raccourci pour l’instant. Ajoutez un bouton ou une direction de la molette latérale.",
        rowWheelNote: "Ce bouton ouvre le menu radial en ce moment, le raccourci attend donc.",
        manageButton: "Configurer…",
        panelCaption: "Les boutons supplémentaires et les directions de la molette latérale appuient sur des combinaisons de touches de votre choix.",
        sideWheelLeftName: "Molette latérale vers la gauche",
        sideWheelRightName: "Molette latérale vers la droite",
        spacesEnableLabel: "Changer d’espace en faisant glisser un bouton",
        spacesEnableCaption: "Maintenez le bouton choisi et faites glisser\u{00A0}: à gauche ou à droite pour changer d’espace, vers le haut pour Mission Control, vers le bas pour Exposé d’app. Un clic bref fait toujours ce qu’il faisait avant.",
        spacesPickButton: "Choisir un bouton",
        spacesShortcutsOffNote: "Les raccourcis clavier de Mission Control sont désactivés dans Réglages Système, donc ce geste n’a rien à demander.",
        spacesCaptureWaiting: "Appuyez sur le bouton du milieu ou un bouton supplémentaire.",
        spacesCaptureUnsupported: "Cette commande ne peut pas être maintenue pour un glissement. Utilisez le bouton du milieu ou un bouton supplémentaire.",
        spacesCaptureExists: "Ce bouton a déjà un raccourci. Choisissez-en un autre.",
        spacesFollowsDragLabel: "Les espaces suivent le glissement",
        spacesFollowsDragCaption: "Glisser vers la droite amène l’espace de gauche, comme un balayage sur le trackpad qui l’emporte avec les doigts.",
        sidewaysEnableLabel: "Défilement horizontal avec un bouton",
        sidewaysEnableCaption: "Maintenez le bouton choisi et tournez la molette pour faire défiler à gauche et à droite. Un clic bref fait toujours ce qu’il faisait avant.",
        sidewaysCaptureUnsupported: "Cette commande ne peut pas être maintenue. Utilisez le bouton du milieu ou un bouton supplémentaire.",
        heldButtonTaken: "Ce bouton a déjà une autre fonction dans cette section. Choisissez-en un autre."
    )

    static let it = MouseButtonFeatureStrings(
        pageTitle: "Abbreviazioni sui pulsanti del mouse",
        hubDescription: "I pulsanti extra e le direzioni della rotella laterale premono una combinazione di tasti a tua scelta.",
        enableLabel: "Usa i pulsanti extra come abbreviazioni",
        enableCaption: "Ogni pulsante extra o direzione della rotella laterale può premere una combinazione di tasti per te. Finché ha un’abbreviazione, la sua azione precedente resta sospesa.",
        addButton: "Aggiungi pulsante o rotella laterale",
        captureWaiting: "Ora premi un pulsante extra o muovi la rotella laterale.",
        captureCancel: "Annulla",
        captureBlind: "Vorssaint al momento non riesce a osservare il mouse.",
        captureUnsupported: "Questo comando non può ricevere un’abbreviazione. Usa un pulsante extra o una direzione della rotella laterale.",
        captureWheel: "Quel pulsante apre già il menu radiale. Scegline un altro, oppure liberalo prima lì.",
        captureExists: "Quel pulsante o quella direzione è già nell’elenco qui sotto.",
        captureHint: "Se non succede nulla, il software del mouse potrebbe già usare quel comando.",
        middleButtonName: "Pulsante centrale",
        backButtonName: "Pulsante laterale indietro",
        forwardButtonName: "Pulsante laterale avanti",
        otherButtonFormat: "Pulsante %d",
        setShortcutButton: "Imposta abbreviazione",
        removeButton: "Rimuovi",
        emptyCaption: "Ancora nessuna abbreviazione. Aggiungi un pulsante o una direzione della rotella laterale.",
        rowWheelNote: "Questo pulsante ora apre il menu radiale, quindi l’abbreviazione resta in attesa.",
        manageButton: "Configura…",
        panelCaption: "I pulsanti extra e le direzioni della rotella laterale premono combinazioni di tasti a tua scelta.",
        sideWheelLeftName: "Rotella laterale a sinistra",
        sideWheelRightName: "Rotella laterale a destra",
        spacesEnableLabel: "Cambiare Spazio trascinando un pulsante",
        spacesEnableCaption: "Tieni premuto il pulsante scelto e trascina: a sinistra o a destra cambi Spazio, in alto apri Mission Control, in basso Exposé app. Un clic breve continua a fare quello che ha sempre fatto.",
        spacesPickButton: "Scegli un pulsante",
        spacesShortcutsOffNote: "Le abbreviazioni da tastiera di Mission Control sono disattivate in Impostazioni di Sistema, quindi questo gesto non ha nulla da chiedere.",
        spacesCaptureWaiting: "Ora premi il pulsante centrale o un pulsante extra.",
        spacesCaptureUnsupported: "Questo comando non si può tenere premuto per trascinare. Usa il pulsante centrale o un pulsante extra.",
        spacesCaptureExists: "Quel pulsante ha già un’abbreviazione. Scegline un altro.",
        spacesFollowsDragLabel: "Gli Spazi seguono il trascinamento",
        spacesFollowsDragCaption: "Trascinare a destra porta lo Spazio di sinistra, come uno scorrimento sul trackpad che lo trascina con le dita.",
        sidewaysEnableLabel: "Scorrimento orizzontale tenendo premuto un pulsante",
        sidewaysEnableCaption: "Tieni premuto il pulsante scelto e gira la rotellina per scorrere a sinistra e a destra. Un clic breve continua a fare quello che ha sempre fatto.",
        sidewaysCaptureUnsupported: "Questo comando non si può tenere premuto. Usa il pulsante centrale o un pulsante extra.",
        heldButtonTaken: "Quel pulsante ha già un’altra funzione in questa sezione. Scegline un altro."
    )

    static let ja = MouseButtonFeatureStrings(
        pageTitle: "マウスボタンのショートカット",
        hubDescription: "マウスの拡張ボタンとサイドホイールの左右に、選んだキーの組み合わせを割り当てられます。",
        enableLabel: "拡張ボタンをショートカットとして使う",
        enableCaption: "拡張ボタンやサイドホイールの左右に、キーの組み合わせを割り当てられます。ショートカットを割り当てている間、元の動作は行われません。",
        addButton: "ボタンまたはサイドホイールを追加",
        captureWaiting: "拡張ボタンを押すか、サイドホイールを動かしてください。",
        captureCancel: "キャンセル",
        captureBlind: "Vorssaintは今マウスを監視できません。",
        captureUnsupported: "この入力にはショートカットを割り当てられません。拡張ボタンかサイドホイールの左右を使ってください。",
        captureWheel: "そのボタンはすでにラジアルメニューを開きます。別のボタンを選ぶか、先にそちらで解除してください。",
        captureExists: "そのボタンまたは方向はすでに下のリストにあります。",
        captureHint: "何も起きない場合は、マウス自体のソフトウェアがその操作を使っているかもしれません。",
        middleButtonName: "中央ボタン",
        backButtonName: "サイドの「戻る」ボタン",
        forwardButtonName: "サイドの「進む」ボタン",
        otherButtonFormat: "ボタン %d",
        setShortcutButton: "ショートカットを設定",
        removeButton: "削除",
        emptyCaption: "まだショートカットがありません。ボタンまたはサイドホイールの方向を追加してください。",
        rowWheelNote: "このボタンは今ラジアルメニューを開くため、ショートカットは待機中です。",
        manageButton: "設定…",
        panelCaption: "拡張ボタンとサイドホイールの左右が、選んだキーの組み合わせを押します。",
        sideWheelLeftName: "サイドホイールを左へ",
        sideWheelRightName: "サイドホイールを右へ",
        spacesEnableLabel: "ボタンをドラッグしてスペースを切り替える",
        spacesEnableCaption: "選んだボタンを押したままドラッグします。左右で1つ隣のスペースへ、上で Mission Control、下で App Exposé が開きます。短いクリックは今までどおりの動きのままです。",
        spacesPickButton: "ボタンを選ぶ",
        spacesShortcutsOffNote: "Mission Control のキーボードショートカットがシステム設定でオフになっているため、このジェスチャは何も呼び出せません。",
        spacesCaptureWaiting: "中央ボタンまたは拡張ボタンを押してください。",
        spacesCaptureUnsupported: "この入力は押したままドラッグできません。中央ボタンまたは拡張ボタンを使ってください。",
        spacesCaptureExists: "そのボタンにはすでにショートカットがあります。別のボタンを選んでください。",
        spacesFollowsDragLabel: "スペースがドラッグに追従",
        spacesFollowsDragCaption: "右にドラッグすると左のスペースが現れます。トラックパッドのスワイプが指と一緒にスペースを動かすのと同じ向きです。",
        sidewaysEnableLabel: "ボタンを押して横スクロール",
        sidewaysEnableCaption: "選んだボタンを押したままホイールを回すと、左右にスクロールします。短いクリックは今までどおりの動きのままです。",
        sidewaysCaptureUnsupported: "この入力は押したままにできません。中央ボタンまたは拡張ボタンを使ってください。",
        heldButtonTaken: "そのボタンにはこの項目ですでに別の役割があります。別のボタンを選んでください。"
    )

    static let ko = MouseButtonFeatureStrings(
        pageTitle: "마우스 버튼 단축키",
        hubDescription: "마우스의 추가 버튼과 측면 휠 방향이 선택한 키 조합을 눌러 줍니다.",
        enableLabel: "추가 버튼을 단축키로 사용",
        enableCaption: "추가 버튼이나 측면 휠 방향마다 키 조합을 대신 누르게 할 수 있습니다. 단축키가 있는 동안 원래 동작은 하지 않습니다.",
        addButton: "버튼 또는 측면 휠 추가",
        captureWaiting: "이제 추가 버튼을 누르거나 측면 휠을 움직이세요.",
        captureCancel: "취소",
        captureBlind: "Vorssaint가 지금은 마우스를 지켜볼 수 없습니다.",
        captureUnsupported: "이 입력에는 단축키를 지정할 수 없습니다. 추가 버튼이나 측면 휠 방향을 사용하세요.",
        captureWheel: "그 버튼은 이미 방사형 메뉴를 엽니다. 다른 버튼을 고르거나 먼저 거기서 해제하세요.",
        captureExists: "그 버튼이나 방향은 이미 아래 목록에 있습니다.",
        captureHint: "아무 일도 없다면 마우스 자체 소프트웨어가 이미 그 조작을 사용 중일 수 있습니다.",
        middleButtonName: "가운데 버튼",
        backButtonName: "뒤로 가기 측면 버튼",
        forwardButtonName: "앞으로 가기 측면 버튼",
        otherButtonFormat: "버튼 %d",
        setShortcutButton: "단축키 설정",
        removeButton: "제거",
        emptyCaption: "아직 단축키가 없습니다. 버튼이나 측면 휠 방향을 추가하세요.",
        rowWheelNote: "이 버튼은 지금 방사형 메뉴를 열기 때문에 단축키는 대기합니다.",
        manageButton: "설정…",
        panelCaption: "추가 버튼과 측면 휠 방향이 선택한 키 조합을 누릅니다.",
        sideWheelLeftName: "측면 휠 왼쪽",
        sideWheelRightName: "측면 휠 오른쪽",
        spacesEnableLabel: "버튼을 드래그해 스페이스 전환",
        spacesEnableCaption: "선택한 버튼을 누른 채 드래그하세요. 좌우로는 한 칸 옆 스페이스로, 위로는 미션 컨트롤, 아래로는 앱 엑스포제가 열립니다. 짧게 누르면 원래 하던 동작을 그대로 합니다.",
        spacesPickButton: "버튼 선택",
        spacesShortcutsOffNote: "미션 컨트롤 키보드 단축키가 시스템 설정에서 꺼져 있어 이 제스처가 요청할 것이 없습니다.",
        spacesCaptureWaiting: "이제 가운데 버튼이나 추가 버튼을 누르세요.",
        spacesCaptureUnsupported: "이 입력은 누른 채 드래그할 수 없습니다. 가운데 버튼이나 추가 버튼을 사용하세요.",
        spacesCaptureExists: "그 버튼에는 이미 단축키가 있습니다. 다른 버튼을 고르세요.",
        spacesFollowsDragLabel: "스페이스가 드래그를 따라감",
        spacesFollowsDragCaption: "오른쪽으로 드래그하면 왼쪽 스페이스가 나타납니다. 트랙패드 쓸어넘기기가 손가락과 함께 스페이스를 옮기는 방향과 같습니다.",
        sidewaysEnableLabel: "버튼을 눌러 가로 스크롤",
        sidewaysEnableCaption: "선택한 버튼을 누른 채 휠을 돌리면 좌우로 스크롤됩니다. 짧게 누르면 원래 하던 동작을 그대로 합니다.",
        sidewaysCaptureUnsupported: "이 입력은 누른 채 유지할 수 없습니다. 가운데 버튼이나 추가 버튼을 사용하세요.",
        heldButtonTaken: "그 버튼은 이 항목에서 이미 다른 역할이 있습니다. 다른 버튼을 고르세요."
    )

    static let zhHans = MouseButtonFeatureStrings(
        pageTitle: "鼠标按键快捷键",
        hubDescription: "鼠标的额外按键和侧滚轮方向会按下你选择的按键组合。",
        enableLabel: "将额外按键用作快捷键",
        enableCaption: "每个额外按键或侧滚轮方向都可以替你按下一组按键。设有快捷键期间，它不再执行原来的功能。",
        addButton: "添加按键或侧滚轮",
        captureWaiting: "现在请按下额外按键或转动侧滚轮。",
        captureCancel: "取消",
        captureBlind: "Vorssaint 目前无法监听鼠标。",
        captureUnsupported: "该输入无法设置快捷键。请使用额外按键或侧滚轮方向。",
        captureWheel: "该按键已用于打开径向菜单。请换一个，或先在那里释放它。",
        captureExists: "该按键或方向已在下方列表中。",
        captureHint: "如果没有任何反应，可能是鼠标自带的软件已在使用该操作。",
        middleButtonName: "鼠标中键",
        backButtonName: "侧面后退键",
        forwardButtonName: "侧面前进键",
        otherButtonFormat: "按键 %d",
        setShortcutButton: "设置快捷键",
        removeButton: "移除",
        emptyCaption: "还没有快捷键。请添加按键或侧滚轮方向。",
        rowWheelNote: "该按键目前用于打开径向菜单，快捷键暂不生效。",
        manageButton: "设置…",
        panelCaption: "额外按键和侧滚轮方向会按下你选择的按键组合。",
        sideWheelLeftName: "侧滚轮向左",
        sideWheelRightName: "侧滚轮向右",
        spacesEnableLabel: "拖动按键切换桌面",
        spacesEnableCaption: "按住所选按键并拖动：向左或向右切换一个桌面，向上打开调度中心，向下打开应用程序窗口。短按仍然做它一直做的事。",
        spacesPickButton: "选择一个按键",
        spacesShortcutsOffNote: "调度中心的键盘快捷键在系统设置中已关闭，所以这个手势无从调用。",
        spacesCaptureWaiting: "现在请按下鼠标中键或额外按键。",
        spacesCaptureUnsupported: "该输入无法按住拖动。请使用鼠标中键或额外按键。",
        spacesCaptureExists: "该按键已设有快捷键。请换一个。",
        spacesFollowsDragLabel: "桌面跟着拖动走",
        spacesFollowsDragCaption: "向右拖动会带来左边的桌面，就像在触控板上滑动时桌面跟着手指移动一样。",
        sidewaysEnableLabel: "按住按键横向滚动",
        sidewaysEnableCaption: "按住所选按键并转动滚轮，即可向左和向右滚动。短按仍然做它一直做的事。",
        sidewaysCaptureUnsupported: "该输入无法按住。请使用鼠标中键或额外按键。",
        heldButtonTaken: "该按键在此处已有其他用途。请换一个。"
    )

    static let zhTW = MouseButtonFeatureStrings(
        pageTitle: "滑鼠按鍵快速鍵",
        hubDescription: "滑鼠的額外按鍵和側滾輪方向會按下你選擇的按鍵組合。",
        enableLabel: "將額外按鍵用作快速鍵",
        enableCaption: "每個額外按鍵或側滾輪方向都可以替你按下一組按鍵。設有快速鍵期間，它不再執行原本的功能。",
        addButton: "加入按鍵或側滾輪",
        captureWaiting: "現在請按下額外按鍵或轉動側滾輪。",
        captureCancel: "取消",
        captureBlind: "Vorssaint 目前無法監看滑鼠。",
        captureUnsupported: "此操作無法設定快速鍵。請使用額外按鍵或側滾輪方向。",
        captureWheel: "該按鍵已用於打開放射狀選單。請換一個，或先在那裡釋放它。",
        captureExists: "該按鍵或方向已在下方列表中。",
        captureHint: "如果沒有任何反應，可能是滑鼠本身的軟體已在使用此操作。",
        middleButtonName: "滑鼠中鍵",
        backButtonName: "側面上一頁鍵",
        forwardButtonName: "側面下一頁鍵",
        otherButtonFormat: "按鍵 %d",
        setShortcutButton: "設定快速鍵",
        removeButton: "移除",
        emptyCaption: "還沒有快速鍵。請加入按鍵或側滾輪方向。",
        rowWheelNote: "該按鍵目前用於打開放射狀選單，快速鍵暫不生效。",
        manageButton: "設定…",
        panelCaption: "額外按鍵和側滾輪方向會按下你選擇的按鍵組合。",
        sideWheelLeftName: "側滾輪向左",
        sideWheelRightName: "側滾輪向右",
        spacesEnableLabel: "拖曳按鍵切換桌面",
        spacesEnableCaption: "按住所選按鍵並拖曳：向左或向右切換一個桌面，向上開啟指揮中心，向下開啟 App Exposé。短按仍然做它一直做的事。",
        spacesPickButton: "選擇一個按鍵",
        spacesShortcutsOffNote: "指揮中心的鍵盤快速鍵在系統設定中已關閉，所以這個手勢無從呼叫。",
        spacesCaptureWaiting: "現在請按下滑鼠中鍵或額外按鍵。",
        spacesCaptureUnsupported: "此操作無法按住拖曳。請使用滑鼠中鍵或額外按鍵。",
        spacesCaptureExists: "該按鍵已設有快速鍵。請換一個。",
        spacesFollowsDragLabel: "桌面跟著拖曳走",
        spacesFollowsDragCaption: "向右拖曳會帶來左邊的桌面，就像在觸控式軌跡板上滑動時桌面跟著手指移動一樣。",
        sidewaysEnableLabel: "按住按鍵水平捲動",
        sidewaysEnableCaption: "按住所選按鍵並轉動滾輪，即可向左和向右捲動。短按仍然做它一直做的事。",
        sidewaysCaptureUnsupported: "此操作無法按住。請使用滑鼠中鍵或額外按鍵。",
        heldButtonTaken: "該按鍵在此處已有其他用途。請換一個。"
    )

    static let zhHK = MouseButtonFeatureStrings(
        pageTitle: "滑鼠按鍵快捷鍵",
        hubDescription: "滑鼠的額外按鍵和側滾輪方向會按下你選擇的按鍵組合。",
        enableLabel: "將額外按鍵用作快捷鍵",
        enableCaption: "每個額外按鍵或側滾輪方向都可以替你按下一組按鍵。設有快捷鍵期間，它不再執行原本的功能。",
        addButton: "加入按鍵或側滾輪",
        captureWaiting: "現在請按下額外按鍵或轉動側滾輪。",
        captureCancel: "取消",
        captureBlind: "Vorssaint 目前無法監看滑鼠。",
        captureUnsupported: "此操作無法設定快捷鍵。請使用額外按鍵或側滾輪方向。",
        captureWheel: "該按鍵已用於打開放射狀選單。請換一個，或先在那裡釋放它。",
        captureExists: "該按鍵或方向已在下方列表中。",
        captureHint: "如果沒有任何反應，可能是滑鼠本身的軟體已在使用此操作。",
        middleButtonName: "滑鼠中鍵",
        backButtonName: "側面上一頁鍵",
        forwardButtonName: "側面下一頁鍵",
        otherButtonFormat: "按鍵 %d",
        setShortcutButton: "設定快捷鍵",
        removeButton: "移除",
        emptyCaption: "還沒有快捷鍵。請加入按鍵或側滾輪方向。",
        rowWheelNote: "該按鍵目前用於打開放射狀選單，快捷鍵暫不生效。",
        manageButton: "設定…",
        panelCaption: "額外按鍵和側滾輪方向會按下你選擇的按鍵組合。",
        sideWheelLeftName: "側滾輪向左",
        sideWheelRightName: "側滾輪向右",
        spacesEnableLabel: "拖曳按鍵切換桌面",
        spacesEnableCaption: "按住所選按鍵並拖曳：向左或向右切換一個桌面，向上開啟指揮中心，向下開啟 App Exposé。短按仍然做它一直做的事。",
        spacesPickButton: "選擇一個按鍵",
        spacesShortcutsOffNote: "指揮中心的鍵盤快捷鍵在系統設定中已關閉，所以這個手勢無從呼叫。",
        spacesCaptureWaiting: "現在請按下滑鼠中鍵或額外按鍵。",
        spacesCaptureUnsupported: "此操作無法按住拖曳。請使用滑鼠中鍵或額外按鍵。",
        spacesCaptureExists: "該按鍵已設有快捷鍵。請換一個。",
        spacesFollowsDragLabel: "桌面跟著拖曳走",
        spacesFollowsDragCaption: "向右拖曳會帶來左邊的桌面，就像在觸控式軌跡板上滑動時桌面跟著手指移動一樣。",
        sidewaysEnableLabel: "按住按鍵水平捲動",
        sidewaysEnableCaption: "按住所選按鍵並轉動滾輪，即可向左和向右捲動。短按仍然做它一直做的事。",
        sidewaysCaptureUnsupported: "此操作無法按住。請使用滑鼠中鍵或額外按鍵。",
        heldButtonTaken: "該按鍵在此處已有其他用途。請換一個。"
    )
    static let uk = MouseButtonFeatureStrings(
        pageTitle: "Клавіатурні скорочення кнопок миші",
        hubDescription: "Додаткові кнопки та напрямки бокового колеса натискають обране вами клавіатурне скорочення.",
        enableLabel: "Використовувати додаткові кнопки як клавіатурні скорочення",
        enableCaption: "Кожна додаткова кнопка або напрямок бокового колеса може натискати клавіатурне скорочення замість вас. Поки для неї призначено клавіатурне скорочення, вона не виконує попередню дію.",
        addButton: "Додати кнопку або бокове колесо",
        captureWaiting: "Тепер натисніть додаткову кнопку або проверніть бокове колесо.",
        captureCancel: "Скасувати",
        captureBlind: "Vorssaint не може стежити за мишею зараз.",
        captureUnsupported: "Це введення не може мати клавіатурне скорочення. Використовуйте додаткову кнопку або напрямок бокового колеса.",
        captureWheel: "Ця кнопка вже відкриває радіальне меню. Виберіть іншу або спочатку звільніть її там.",
        captureExists: "Ця кнопка або напрямок вже є в списку нижче.",
        captureHint: "Якщо нічого не відбувається, ПЗ вашої миші, можливо, вже використовує цей елемент керування.",
        middleButtonName: "Середня кнопка",
        backButtonName: "Задня бокова кнопка",
        forwardButtonName: "Передня бокова кнопка",
        otherButtonFormat: "Кнопка %d",
        setShortcutButton: "Призначити",
        removeButton: "Видалити",
        emptyCaption: "Ще немає клавіатурних скорочень. Додайте кнопку або напрямок бокового колеса.",
        rowWheelNote: "Ця кнопка зараз відкриває радіальне меню, тому клавіатурне скорочення недоступне.",
        manageButton: "Налаштувати…",
        panelCaption: "Додаткові кнопки та напрямки бокового колеса натискають обрані вами клавіатурні скорочення.",
        sideWheelLeftName: "Бокове колесо ліворуч",
        sideWheelRightName: "Бокове колесо праворуч",
        spacesEnableLabel: "Перемикати Space перетягуванням кнопки",
        spacesEnableCaption: "Утримуйте обрану кнопку та перетягуйте: вліво або вправо перемикає на один Space, вгору відкриває Mission Control, вниз відкриває App Exposé. Короткий клац все ще робить те, що робив раніше.",
        spacesPickButton: "Виберіть кнопку",
        spacesShortcutsOffNote: "Клавіатурні скорочення Mission Control вимкнені в Системних параметрах, тому цей жест нічого не може викликати.",
        spacesCaptureWaiting: "Тепер натисніть середню або додаткову кнопку.",
        spacesCaptureUnsupported: "Це введення не можна утримувати для перетягування. Використовуйте середню або додаткову кнопку.",
        spacesCaptureExists: "Ця кнопка вже має клавіатурне скорочення. Виберіть іншу.",
        spacesFollowsDragLabel: "Space слідує за перетягуванням",
        spacesFollowsDragCaption: "Перетягування вправо підтягує Space ліворуч, як на трекпеді, коли робочий стіл слідує за пальцем.",
        sidewaysEnableLabel: "Прокручувати вбік під час утримання кнопки",
        sidewaysEnableCaption: "Утримуйте обрану кнопку та крутіть коліщатко, щоб прокручувати вліво та вправо. Короткий клац все ще робить те, що робив раніше.",
        sidewaysCaptureUnsupported: "Це введення не можна утримувати. Використовуйте середню або додаткову кнопку.",
        heldButtonTaken: "Ця кнопка вже має інше завдання в цьому розділі. Виберіть іншу."
    )
}
