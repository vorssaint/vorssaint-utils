// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct InstantSpacesStrings {
    let title: String
    let caption: String
    let speedLabel: String
    let speedNormal: String
    let speedFast: String
    let speedFaster: String
    let speedFastest: String
    let speedInstant: String
    let shortcutsNote: String
    let noShortcuts: String
    let trackpadTitle: String
    let trackpadCaption: String

    func speedName(_ speed: InstantSpacesSpeed) -> String {
        switch speed {
        case .normal: return speedNormal
        case .fast: return speedFast
        case .faster: return speedFaster
        case .fastest: return speedFastest
        case .instant: return speedInstant
        }
    }
}

extension FeatureStrings {
    static func instantSpaces(_ language: AppLanguage) -> InstantSpacesStrings {
        switch language {
        case .enUS:
            return .init(
                title: "Instant Space switching",
                caption: "Switches Spaces with a shorter slide, or none at all, when you use the Mission Control keyboard shortcuts. The shortcuts go back to macOS when this is turned off.",
                speedLabel: "Switch speed",
                speedNormal: "Normal", speedFast: "Fast", speedFaster: "Faster",
                speedFastest: "Fastest", speedInstant: "Instant",
                shortcutsNote: "Uses your Mission Control shortcuts for moving one Space left or right and for switching to a desktop. System Settings shows them as off while this is on.",
                noShortcuts: "No Spaces shortcut is turned on in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.",
                trackpadTitle: "Trackpad swipes",
                trackpadCaption: "Swiping between Spaces on the trackpad also switches at this speed, one Space per swipe, instead of following your fingers.")
        case .ptBR:
            return .init(
                title: "Troca instantânea de Espaços",
                caption: "Troca de Espaço com uma transição mais curta, ou sem nenhuma, quando você usa os atalhos de teclado do Mission Control. Os atalhos voltam para o macOS ao desligar esta opção.",
                speedLabel: "Velocidade da troca",
                speedNormal: "Normal", speedFast: "Rápida", speedFaster: "Mais rápida",
                speedFastest: "Máxima", speedInstant: "Instantânea",
                shortcutsNote: "Usa os seus atalhos do Mission Control para ir um Espaço à esquerda ou à direita e para ir a uma mesa. Os Ajustes do Sistema mostram esses atalhos como desligados enquanto esta opção estiver ativa.",
                noShortcuts: "Nenhum atalho de Espaços está ativado em Ajustes do Sistema › Teclado › Atalhos de Teclado › Mission Control.",
                trackpadTitle: "Gestos no trackpad",
                trackpadCaption: "Deslizar entre Espaços no trackpad também troca nesta velocidade, um Espaço por gesto, em vez de acompanhar os dedos.")
        case .tr:
            return .init(
                title: "Anında Space geçişi",
                caption: "Mission Control klavye kısayollarını kullandığınızda Space’ler arasında daha kısa bir kaydırmayla ya da hiç kaydırmadan geçer. Bu seçenek kapatıldığında kısayollar macOS’a geri döner.",
                speedLabel: "Geçiş hızı",
                speedNormal: "Normal", speedFast: "Hızlı", speedFaster: "Daha hızlı",
                speedFastest: "En hızlı", speedInstant: "Anında",
                shortcutsNote: "Bir Space sola ya da sağa gitmek ve bir masaüstüne geçmek için Mission Control kısayollarınızı kullanır. Bu seçenek açıkken Sistem Ayarları bu kısayolları kapalı gösterir.",
                noShortcuts: "Sistem Ayarları › Klavye › Klavye Kısayolları › Mission Control bölümünde açık bir Space kısayolu yok.",
                trackpadTitle: "Trackpad kaydırmaları",
                trackpadCaption: "Trackpad’de Space’ler arasında kaydırmak da parmaklarınızı izlemek yerine bu hızda, her kaydırmada bir Space geçer.")
        case .ru:
            return .init(
                title: "Мгновенное переключение Spaces",
                caption: "Переключает Spaces с более короткой анимацией или совсем без неё, когда вы используете сочетания клавиш Mission Control. После выключения сочетания снова обрабатывает macOS.",
                speedLabel: "Скорость переключения",
                speedNormal: "Обычная", speedFast: "Быстрая", speedFaster: "Быстрее",
                speedFastest: "Самая быстрая", speedInstant: "Мгновенно",
                shortcutsNote: "Использует ваши сочетания Mission Control для перехода на один Space влево или вправо и для перехода на рабочий стол. Пока функция включена, Системные настройки показывают их выключенными.",
                noShortcuts: "В Системных настройках › Клавиатура › Сочетания клавиш › Mission Control не включено ни одного сочетания для Spaces.",
                trackpadTitle: "Жесты трекпада",
                trackpadCaption: "Смахивание между Spaces на трекпаде тоже переключает с этой скоростью, по одному Space за жест, а не следует за пальцами.")
        case .es:
            return .init(
                title: "Cambio instantáneo de Espacios",
                caption: "Cambia de Espacio con una transición más corta, o sin ella, cuando usas los atajos de teclado de Mission Control. Los atajos vuelven a macOS al desactivar esta opción.",
                speedLabel: "Velocidad del cambio",
                speedNormal: "Normal", speedFast: "Rápida", speedFaster: "Más rápida",
                speedFastest: "Máxima", speedInstant: "Instantánea",
                shortcutsNote: "Usa tus atajos de Mission Control para moverte un Espacio a la izquierda o a la derecha y para ir a un escritorio. Ajustes del Sistema los muestra desactivados mientras esta opción está activa.",
                noShortcuts: "No hay ningún atajo de Espacios activado en Ajustes del Sistema › Teclado › Funciones rápidas de teclado › Mission Control.",
                trackpadTitle: "Gestos del trackpad",
                trackpadCaption: "Deslizar entre Espacios en el trackpad también cambia a esta velocidad, un Espacio por gesto, en lugar de seguir tus dedos.")
        case .sk:
            return .init(
                title: "Okamžité prepínanie plôch",
                caption: "Prepína plochy s kratšou animáciou alebo úplne bez nej, keď použijete klávesové skratky Mission Control. Po vypnutí skratky opäť obsluhuje macOS.",
                speedLabel: "Rýchlosť prepnutia",
                speedNormal: "Normálna", speedFast: "Rýchla", speedFaster: "Rýchlejšia",
                speedFastest: "Najrýchlejšia", speedInstant: "Okamžitá",
                shortcutsNote: "Používa vaše skratky Mission Control na presun o jednu plochu doľava alebo doprava a na prepnutie na plochu. Kým je to zapnuté, Systémové nastavenia ich zobrazujú ako vypnuté.",
                noShortcuts: "V Systémových nastaveniach › Klávesnica › Klávesové skratky › Mission Control nie je zapnutá žiadna skratka pre plochy.",
                trackpadTitle: "Potiahnutia na trackpade",
                trackpadCaption: "Potiahnutie medzi plochami na trackpade tiež prepína touto rýchlosťou, o jednu plochu na potiahnutie, namiesto sledovania prstov.")
        case .de:
            return .init(
                title: "Sofortiger Wechsel der Spaces",
                caption: "Wechselt Spaces mit einer kürzeren Animation oder ganz ohne, wenn du die Tastenkürzel von Mission Control verwendest. Beim Ausschalten übernimmt macOS die Kurzbefehle wieder.",
                speedLabel: "Wechselgeschwindigkeit",
                speedNormal: "Normal", speedFast: "Schnell", speedFaster: "Schneller",
                speedFastest: "Am schnellsten", speedInstant: "Sofort",
                shortcutsNote: "Verwendet deine Mission Control-Kurzbefehle, um einen Space nach links oder rechts zu wechseln und zu einem Schreibtisch zu springen. Solange dies an ist, zeigen die Systemeinstellungen sie als aus.",
                noShortcuts: "In Systemeinstellungen › Tastatur › Tastaturkurzbefehle › Mission Control ist kein Kurzbefehl für Spaces aktiviert.",
                trackpadTitle: "Trackpad-Wischen",
                trackpadCaption: "Auch das Wischen zwischen Spaces auf dem Trackpad wechselt mit dieser Geschwindigkeit, einen Space pro Wischen, statt deinen Fingern zu folgen.")
        case .fr:
            return .init(
                title: "Changement instantané d’Espace",
                caption: "Change d’Espace avec une transition plus courte, ou sans transition, quand vous utilisez les raccourcis clavier de Mission Control. Les raccourcis reviennent à macOS quand cette option est désactivée.",
                speedLabel: "Vitesse du changement",
                speedNormal: "Normale", speedFast: "Rapide", speedFaster: "Plus rapide",
                speedFastest: "Maximale", speedInstant: "Instantanée",
                shortcutsNote: "Utilise vos raccourcis Mission Control pour passer d’un Espace vers la gauche ou la droite et pour aller à un bureau. Réglages Système les affiche comme désactivés tant que cette option est active.",
                noShortcuts: "Aucun raccourci des Espaces n’est activé dans Réglages Système › Clavier › Raccourcis clavier › Mission Control.",
                trackpadTitle: "Balayages sur le trackpad",
                trackpadCaption: "Balayer entre les Espaces sur le trackpad change aussi à cette vitesse, un Espace par balayage, au lieu de suivre vos doigts.")
        case .it:
            return .init(
                title: "Cambio istantaneo degli Spazi",
                caption: "Cambia Spazio con una transizione più breve, o senza, quando usi le abbreviazioni da tastiera di Mission Control. Le abbreviazioni tornano a macOS quando disattivi questa opzione.",
                speedLabel: "Velocità del cambio",
                speedNormal: "Normale", speedFast: "Veloce", speedFaster: "Più veloce",
                speedFastest: "Massima", speedInstant: "Istantanea",
                shortcutsNote: "Usa le tue abbreviazioni di Mission Control per spostarti di uno Spazio a sinistra o a destra e per passare a una scrivania. Impostazioni di Sistema le mostra disattivate finché questa opzione è attiva.",
                noShortcuts: "Nessuna abbreviazione per gli Spazi è attiva in Impostazioni di Sistema › Tastiera › Abbreviazioni da tastiera › Mission Control.",
                trackpadTitle: "Gesti sul trackpad",
                trackpadCaption: "Anche scorrere tra gli Spazi sul trackpad cambia a questa velocità, uno Spazio per gesto, invece di seguire le dita.")
        case .ja:
            return .init(
                title: "スペースを瞬時に切り替え",
                caption: "Mission Controlのキーボードショートカットを使ったとき、短いアニメーションで、またはアニメーションなしでスペースを切り替えます。オフにするとショートカットはmacOSに戻ります。",
                speedLabel: "切り替え速度",
                speedNormal: "標準", speedFast: "速い", speedFaster: "より速い",
                speedFastest: "最速", speedInstant: "瞬時",
                shortcutsNote: "左右のスペースへの移動とデスクトップへの切り替えに、Mission Controlのショートカットを使います。オンの間、システム設定ではこれらがオフと表示されます。",
                noShortcuts: "システム設定 › キーボード › キーボードショートカット › Mission Controlで、スペースのショートカットが1つもオンになっていません。",
                trackpadTitle: "トラックパッドのスワイプ",
                trackpadCaption: "トラックパッドでスペース間をスワイプしたときも、指の動きに合わせる代わりに、この速度で1回につき1つのスペースを切り替えます。")
        case .ko:
            return .init(
                title: "즉시 공간 전환",
                caption: "Mission Control 키보드 단축키를 사용할 때 더 짧은 애니메이션으로, 또는 애니메이션 없이 공간을 전환합니다. 끄면 단축키는 다시 macOS가 처리합니다.",
                speedLabel: "전환 속도",
                speedNormal: "보통", speedFast: "빠르게", speedFaster: "더 빠르게",
                speedFastest: "가장 빠르게", speedInstant: "즉시",
                shortcutsNote: "왼쪽 또는 오른쪽 공간으로 이동하거나 데스크탑으로 전환할 때 Mission Control 단축키를 사용합니다. 켜져 있는 동안 시스템 설정에는 해당 단축키가 꺼진 것으로 표시됩니다.",
                noShortcuts: "시스템 설정 › 키보드 › 키보드 단축키 › Mission Control에서 켜진 공간 단축키가 없습니다.",
                trackpadTitle: "트랙패드 쓸어넘기기",
                trackpadCaption: "트랙패드로 공간 사이를 쓸어넘길 때도 손가락을 따라가는 대신 이 속도로 한 번에 한 공간씩 전환합니다.")
        case .uk:
            return .init(
                title: "Миттєве перемикання Spaces",
                caption: "Перемикає Spaces із коротшою анімацією або зовсім без неї, коли ви використовуєте сполучення клавіш Mission Control. Після вимкнення сполучення знову обробляє macOS.",
                speedLabel: "Швидкість перемикання",
                speedNormal: "Звичайна", speedFast: "Швидка", speedFaster: "Швидше",
                speedFastest: "Найшвидша", speedInstant: "Миттєво",
                shortcutsNote: "Використовує ваші сполучення Mission Control для переходу на один Space ліворуч або праворуч і для переходу на робочий стіл. Поки функцію ввімкнено, Системні параметри показують їх вимкненими.",
                noShortcuts: "У Системних параметрах › Клавіатура › Клавіатурні скорочення › Mission Control не ввімкнено жодного сполучення для Spaces.",
                trackpadTitle: "Жести трекпада",
                trackpadCaption: "Посування між Spaces на трекпаді теж перемикає з цією швидкістю, по одному Space за жест, а не слідує за пальцями.")
        case .zhHans:
            return .init(
                title: "即时切换空间",
                caption: "使用调度中心键盘快捷键时，以更短的动画或无动画切换空间。关闭此选项后，快捷键会交还给 macOS。",
                speedLabel: "切换速度",
                speedNormal: "正常", speedFast: "快", speedFaster: "更快",
                speedFastest: "最快", speedInstant: "即时",
                shortcutsNote: "使用你在调度中心设置的快捷键向左或向右移动一个空间，以及切换到某个桌面。此选项开启期间，系统设置会将这些快捷键显示为关闭。",
                noShortcuts: "系统设置 › 键盘 › 键盘快捷键 › 调度中心中没有开启任何空间快捷键。",
                trackpadTitle: "触控板轻扫",
                trackpadCaption: "在触控板上轻扫切换空间时，也会按此速度每次切换一个空间，而不是跟随手指移动。")
        case .zhTW:
            return .init(
                title: "即時切換桌面空間",
                caption: "使用「指揮中心」鍵盤快速鍵時，以較短的動畫或無動畫切換桌面空間。關閉此選項後，快速鍵會交還給 macOS。",
                speedLabel: "切換速度",
                speedNormal: "正常", speedFast: "快", speedFaster: "更快",
                speedFastest: "最快", speedInstant: "即時",
                shortcutsNote: "使用你在「指揮中心」設定的快速鍵向左或向右移動一個桌面空間，以及切換到某個桌面。此選項開啟期間，系統設定會將這些快速鍵顯示為關閉。",
                noShortcuts: "系統設定 › 鍵盤 › 鍵盤快速鍵 › 指揮中心中沒有開啟任何桌面空間快速鍵。",
                trackpadTitle: "觸控式軌跡板滑動",
                trackpadCaption: "在觸控式軌跡板上滑動切換桌面空間時，也會以此速度每次切換一個桌面空間，而不是跟隨手指移動。")
        case .zhHK:
            return .init(
                title: "即時切換桌面空間",
                caption: "使用「指揮中心」鍵盤快速鍵時，以較短的動畫或無動畫切換桌面空間。關閉此選項後，快速鍵會交還給 macOS。",
                speedLabel: "切換速度",
                speedNormal: "正常", speedFast: "快", speedFaster: "更快",
                speedFastest: "最快", speedInstant: "即時",
                shortcutsNote: "使用你在「指揮中心」設定的快速鍵向左或向右移動一個桌面空間，以及切換到某個桌面。此選項開啟期間，系統設定會將這些快速鍵顯示為關閉。",
                noShortcuts: "系統設定 › 鍵盤 › 鍵盤快速鍵 › 指揮中心中沒有開啟任何桌面空間快速鍵。",
                trackpadTitle: "觸控板掃動",
                trackpadCaption: "在觸控板上掃動切換桌面空間時，亦會以此速度每次切換一個桌面空間，而不是跟隨手指移動。")
        }
    }
}
