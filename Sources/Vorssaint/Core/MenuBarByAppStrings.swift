// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for hiding menu bar icons by app. Follows the FeatureStrings
/// contract: memberwise init with labeled arguments in declaration order, one
/// static per language, all in this file.
struct MenuBarByAppStrings {
    let sectionTitle: String
    let enable: String
    let caption: String
    let accessCaption: String
    let allowAccess: String
    let removeAccess: String
    let hideWhenCollapsed: String
    let listCaption: String
    let offInSystem: String
    let showAgain: String
    let accessProblem: String
    let formatProblem: String
    let writeProblem: String
    let wifi: String
    let bluetooth: String
    let sound: String
    let airDrop: String
    let focus: String
    let nowPlaying: String
    let userSwitcher: String

    func name(of icon: MenuBarSystemIcon) -> String {
        switch icon {
        case .wifi: return wifi
        case .bluetooth: return bluetooth
        case .sound: return sound
        case .airDrop: return airDrop
        case .focus: return focus
        case .nowPlaying: return nowPlaying
        case .userSwitcher: return userSwitcher
        }
    }
}

extension FeatureStrings {
    static func menuBarByApp(_ language: AppLanguage) -> MenuBarByAppStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .sk: return .sk
        case .cs: return .cs
        case .uk: return .uk
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension MenuBarByAppStrings {
    static let enUS = MenuBarByAppStrings(
        sectionTitle: "Hide by app",
        enable: "Hide icons by app",
        caption: "Uses each app’s switch in System Settings > Menu Bar, so hidden icons leave no gap on any display. Quitting Vorssaint brings them back.",
        accessCaption: "Choose the Control Center settings folder once. Full Disk Access and Screen Recording are not needed.",
        allowAccess: "Allow Access…",
        removeAccess: "Remove Access",
        hideWhenCollapsed: "Hide when collapsed",
        listCaption: "Each choice covers all of an app’s icons. The clock, Control Center and privacy indicators always stay visible.",
        offInSystem: "Off in System Settings",
        showAgain: "Show Again",
        accessProblem: "Vorssaint cannot read the folder. Allow access again.",
        formatProblem: "This version of macOS stores these settings differently. Nothing was changed.",
        writeProblem: "The icons could not be changed. Try again.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Sound",
        airDrop: "AirDrop",
        focus: "Focus",
        nowPlaying: "Now Playing",
        userSwitcher: "Fast User Switching"
    )

    static let nl = MenuBarByAppStrings(
        sectionTitle: "Verberg per app",
        enable: "Verberg symbolen per app",
        caption: "Gebruikt de schakelaar van elke app in Systeeminstellingen > Menubalk, zodat verborgen symbolen op geen enkel scherm ruimte innemen. Ze komen terug als je Vorssaint stopt.",
        accessCaption: "Kies één keer de instellingenmap van het bedieningspaneel. Volledige schijftoegang en schermopname zijn niet nodig.",
        allowAccess: "Sta toegang toe…",
        removeAccess: "Trek toegang in",
        hideWhenCollapsed: "Verberg bij inklappen",
        listCaption: "Elke keuze geldt voor alle symbolen van een app. De klok, het bedieningspaneel en privacy-indicatoren blijven altijd zichtbaar.",
        offInSystem: "Uit in Systeeminstellingen",
        showAgain: "Toon opnieuw",
        accessProblem: "Vorssaint kan de map niet lezen. Sta toegang opnieuw toe.",
        formatProblem: "Deze macOS-versie bewaart deze instellingen anders. Er is niets gewijzigd.",
        writeProblem: "De symbolen konden niet worden gewijzigd. Probeer het opnieuw.",
        wifi: "Wifi",
        bluetooth: "Bluetooth",
        sound: "Geluid",
        airDrop: "AirDrop",
        focus: "Focus",
        nowPlaying: "Huidig onderdeel",
        userSwitcher: "Snelle gebruikersoverschakeling"
    )

    static let sk = MenuBarByAppStrings(
        sectionTitle: "Skrytie podľa aplikácie",
        enable: "Skrývať ikony podľa aplikácie",
        caption: "Používa prepínač každej aplikácie v Systémových nastaveniach > Lišta, takže skryté ikony nenechajú medzeru na žiadnom displeji. Po ukončení Vorssaint sa vrátia.",
        accessCaption: "Raz vyberte priečinok nastavení Ovládacieho centra. Úplný prístup k disku ani nahrávanie obrazovky nie sú potrebné.",
        allowAccess: "Povoliť prístup…",
        removeAccess: "Odobrať prístup",
        hideWhenCollapsed: "Skryť pri zbalení",
        listCaption: "Každá voľba platí pre všetky ikony aplikácie. Hodiny, Ovládacie centrum a indikátory súkromia zostávajú vždy viditeľné.",
        offInSystem: "Vypnuté v Systémových nastaveniach",
        showAgain: "Znova zobraziť",
        accessProblem: "Vorssaint nemôže čítať priečinok. Znova povoľte prístup.",
        formatProblem: "Táto verzia macOS ukladá tieto nastavenia inak. Nič sa nezmenilo.",
        writeProblem: "Ikony sa nepodarilo zmeniť. Skúste to znova.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Zvuk",
        airDrop: "AirDrop",
        focus: "Môj čas",
        nowPlaying: "Práve hrá",
        userSwitcher: "Rýchle prepínanie užívateľov"
    )

    static let cs = MenuBarByAppStrings(
        sectionTitle: "Skrytí podle aplikace",
        enable: "Skrývat ikony podle aplikace",
        caption: "Používá přepínač každé aplikace v Nastavení systému > Řádek nabídek, takže skryté ikony nenechají mezeru na žádném displeji. Po ukončení Vorssaint se vrátí.",
        accessCaption: "Jednou vyberte složku nastavení Ovládacího centra. Plný přístup k disku ani nahrávání obrazovky nejsou potřeba.",
        allowAccess: "Povolit přístup…",
        removeAccess: "Odebrat přístup",
        hideWhenCollapsed: "Skrýt při sbalení",
        listCaption: "Každá volba platí pro všechny ikony aplikace. Hodiny, Ovládací centrum a indikátory soukromí zůstávají vždy viditelné.",
        offInSystem: "Vypnuto v Nastavení systému",
        showAgain: "Znovu zobrazit",
        accessProblem: "Vorssaint nemůže číst složku. Povolte přístup znovu.",
        formatProblem: "Tato verze macOS ukládá tato nastavení jinak. Nic se nezměnilo.",
        writeProblem: "Ikony se nepodařilo změnit. Zkuste to znovu.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Zvuk",
        airDrop: "AirDrop",
        focus: "Soustředění",
        nowPlaying: "Právě hraje",
        userSwitcher: "Rychlé přepínání uživatelů"
    )

    static let uk = MenuBarByAppStrings(
        sectionTitle: "Приховування за програмами",
        enable: "Приховувати значки за програмами",
        caption: "Використовує перемикач кожної програми в Системних параметрах > Смуга меню, тому приховані значки не залишають проміжку на жодному дисплеї. Після завершення Vorssaint вони повернуться.",
        accessCaption: "Один раз виберіть папку параметрів Центру керування. Повний доступ до диска й запис екрана не потрібні.",
        allowAccess: "Дозволити доступ…",
        removeAccess: "Відкликати доступ",
        hideWhenCollapsed: "Ховати під час згортання",
        listCaption: "Кожен вибір стосується всіх значків програми. Годинник, Центр керування та індикатори приватності завжди залишаються видимими.",
        offInSystem: "Вимкнено в Системних параметрах",
        showAgain: "Показати знову",
        accessProblem: "Vorssaint не може прочитати папку. Дозвольте доступ ще раз.",
        formatProblem: "Ця версія macOS зберігає ці параметри інакше. Нічого не змінено.",
        writeProblem: "Не вдалося змінити значки. Спробуйте ще раз.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Звук",
        airDrop: "AirDrop",
        focus: "Зосередження",
        nowPlaying: "Зараз грає",
        userSwitcher: "Швидке перемикання між користувачами"
    )

    static let ptBR = MenuBarByAppStrings(
        sectionTitle: "Ocultar por app",
        enable: "Ocultar ícones por app",
        caption: "Usa o controle de cada app em Ajustes do Sistema > Barra de Menus, então os ícones ocultos não deixam espaço vazio em nenhuma tela. Ao encerrar o Vorssaint, eles voltam.",
        accessCaption: "Escolha uma vez a pasta de ajustes da Central de Controle. Não é preciso Acesso Total ao Disco nem Gravação de Tela.",
        allowAccess: "Permitir Acesso…",
        removeAccess: "Remover Acesso",
        hideWhenCollapsed: "Ocultar ao recolher",
        listCaption: "Cada escolha vale para todos os ícones do app. O relógio, a Central de Controle e os indicadores de privacidade ficam sempre visíveis.",
        offInSystem: "Desativado nos Ajustes do Sistema",
        showAgain: "Mostrar Novamente",
        accessProblem: "O Vorssaint não consegue ler a pasta. Permita o acesso novamente.",
        formatProblem: "Esta versão do macOS guarda esses ajustes de outra forma. Nada foi alterado.",
        writeProblem: "Não foi possível alterar os ícones. Tente novamente.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Som",
        airDrop: "AirDrop",
        focus: "Foco",
        nowPlaying: "Reproduzindo",
        userSwitcher: "Troca Rápida de Usuário"
    )

    static let tr = MenuBarByAppStrings(
        sectionTitle: "Uygulamaya göre gizle",
        enable: "Simgeleri uygulamaya göre gizle",
        caption: "Her uygulamanın Sistem Ayarları > Menü Çubuğu’ndaki anahtarını kullanır, böylece gizlenen simgeler hiçbir ekranda boşluk bırakmaz. Vorssaint’ten çıkınca geri gelirler.",
        accessCaption: "Denetim Merkezi ayarları klasörünü bir kez seçin. Tam Disk Erişimi ve Ekran Kaydı gerekmez.",
        allowAccess: "Erişime İzin Ver…",
        removeAccess: "Erişimi Kaldır",
        hideWhenCollapsed: "Daraltıldığında gizle",
        listCaption: "Her seçim bir uygulamanın tüm simgelerini kapsar. Saat, Denetim Merkezi ve gizlilik göstergeleri her zaman görünür kalır.",
        offInSystem: "Sistem Ayarları’nda kapalı",
        showAgain: "Yeniden Göster",
        accessProblem: "Vorssaint klasörü okuyamıyor. Erişime yeniden izin verin.",
        formatProblem: "Bu macOS sürümü bu ayarları farklı saklıyor. Hiçbir şey değiştirilmedi.",
        writeProblem: "Simgeler değiştirilemedi. Yeniden deneyin.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Ses",
        airDrop: "AirDrop",
        focus: "Odak",
        nowPlaying: "Şu An Çalınan",
        userSwitcher: "Kullanıcılar Arası Hızlı Geçiş"
    )

    static let ru = MenuBarByAppStrings(
        sectionTitle: "Скрытие по приложениям",
        enable: "Скрывать значки по приложениям",
        caption: "Использует переключатель каждого приложения в Системных настройках > Строка меню, поэтому скрытые значки не оставляют пустого места ни на одном дисплее. После завершения Vorssaint они вернутся.",
        accessCaption: "Один раз выберите папку настроек Пункта управления. Полный доступ к диску и запись экрана не нужны.",
        allowAccess: "Разрешить доступ…",
        removeAccess: "Отозвать доступ",
        hideWhenCollapsed: "Скрывать при сворачивании",
        listCaption: "Каждый выбор относится ко всем значкам приложения. Часы, Пункт управления и индикаторы конфиденциальности всегда остаются видимыми.",
        offInSystem: "Выключено в Системных настройках",
        showAgain: "Показать снова",
        accessProblem: "Vorssaint не может прочитать папку. Разрешите доступ ещё раз.",
        formatProblem: "Эта версия macOS хранит эти настройки иначе. Ничего не изменено.",
        writeProblem: "Не удалось изменить значки. Повторите попытку.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Звук",
        airDrop: "AirDrop",
        focus: "Фокусирование",
        nowPlaying: "Исполняется",
        userSwitcher: "Быстрое переключение пользователей"
    )

    static let es = MenuBarByAppStrings(
        sectionTitle: "Ocultar por app",
        enable: "Ocultar iconos por app",
        caption: "Usa el interruptor de cada app en Ajustes del Sistema > Barra de menús, así los iconos ocultos no dejan hueco en ninguna pantalla. Al salir de Vorssaint vuelven a aparecer.",
        accessCaption: "Elige una sola vez la carpeta de ajustes del Centro de Control. No hace falta acceso total al disco ni grabación de pantalla.",
        allowAccess: "Permitir acceso…",
        removeAccess: "Retirar acceso",
        hideWhenCollapsed: "Ocultar al plegar",
        listCaption: "Cada opción afecta a todos los iconos de la app. El reloj, el centro de control y los indicadores de privacidad siempre quedan visibles.",
        offInSystem: "Desactivado en Ajustes del Sistema",
        showAgain: "Volver a mostrar",
        accessProblem: "Vorssaint no puede leer la carpeta. Permite el acceso de nuevo.",
        formatProblem: "Esta versión de macOS guarda estos ajustes de otra forma. No se ha cambiado nada.",
        writeProblem: "No se han podido cambiar los iconos. Inténtalo de nuevo.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Sonido",
        airDrop: "AirDrop",
        focus: "Modos de concentración",
        nowPlaying: "Ahora suena",
        userSwitcher: "Cambio rápido de usuario"
    )

    static let ca = MenuBarByAppStrings(
        sectionTitle: "Amaga per app",
        enable: "Amaga les icones per app",
        caption: "Fa servir l’interruptor de cada app a Configuració del Sistema > Barra de menús, així les icones ocultes no deixen cap buit a cap pantalla. En sortir de Vorssaint tornen a aparèixer.",
        accessCaption: "Tria una sola vegada la carpeta de configuració del Centre de Control. No cal l’accés total al disc ni l’enregistrament de pantalla.",
        allowAccess: "Permet l’accés…",
        removeAccess: "Retira l’accés",
        hideWhenCollapsed: "Amaga en plegar",
        listCaption: "Cada opció afecta totes les icones de l’app. El rellotge, el centre de control i els indicadors de privacitat sempre queden visibles.",
        offInSystem: "Desactivat a Configuració del Sistema",
        showAgain: "Torna a mostrar",
        accessProblem: "Vorssaint no pot llegir la carpeta. Permet l’accés de nou.",
        formatProblem: "Aquesta versió de macOS desa aquesta configuració d’una altra manera. No s’ha canviat res.",
        writeProblem: "No s’han pogut canviar les icones. Torna-ho a provar.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "So",
        airDrop: "AirDrop",
        focus: "Modes de concentració",
        nowPlaying: "Ara sona",
        userSwitcher: "Canvi ràpid d’usuari"
    )

    static let de = MenuBarByAppStrings(
        sectionTitle: "Nach App ausblenden",
        enable: "Symbole nach App ausblenden",
        caption: "Nutzt den Schalter jeder App unter Systemeinstellungen > Menüleiste, sodass ausgeblendete Symbole auf keinem Bildschirm eine Lücke lassen. Beim Beenden von Vorssaint erscheinen sie wieder.",
        accessCaption: "Wähle einmalig den Einstellungsordner des Kontrollzentrums. Festplattenvollzugriff und Bildschirmaufnahme sind nicht nötig.",
        allowAccess: "Zugriff erlauben…",
        removeAccess: "Zugriff entfernen",
        hideWhenCollapsed: "Beim Einklappen ausblenden",
        listCaption: "Jede Auswahl gilt für alle Symbole einer App. Uhr, Kontrollzentrum und Datenschutzanzeigen bleiben immer sichtbar.",
        offInSystem: "In den Systemeinstellungen aus",
        showAgain: "Wieder einblenden",
        accessProblem: "Vorssaint kann den Ordner nicht lesen. Erlaube den Zugriff erneut.",
        formatProblem: "Diese macOS-Version speichert diese Einstellungen anders. Es wurde nichts geändert.",
        writeProblem: "Die Symbole konnten nicht geändert werden. Versuche es erneut.",
        wifi: "WLAN",
        bluetooth: "Bluetooth",
        sound: "Ton",
        airDrop: "AirDrop",
        focus: "Fokus",
        nowPlaying: "Jetzt läuft",
        userSwitcher: "Schneller Benutzerwechsel"
    )

    static let fr = MenuBarByAppStrings(
        sectionTitle: "Masquer par app",
        enable: "Masquer les icônes par app",
        caption: "Utilise le réglage de chaque app dans Réglages Système > Barre des menus. Les icônes masquées ne laissent aucun vide, quel que soit l’écran, et reviennent quand vous quittez Vorssaint.",
        accessCaption: "Choisissez une seule fois le dossier de réglages du centre de contrôle. L’accès complet au disque et l’enregistrement de l’écran ne sont pas nécessaires.",
        allowAccess: "Autoriser l’accès…",
        removeAccess: "Retirer l’accès",
        hideWhenCollapsed: "Masquer au repli",
        listCaption: "Chaque choix concerne toutes les icônes d’une app. L’horloge, le centre de contrôle et les indicateurs de confidentialité restent toujours visibles.",
        offInSystem: "Désactivé dans Réglages Système",
        showAgain: "Afficher à nouveau",
        accessProblem: "Vorssaint ne peut pas lire le dossier. Autorisez de nouveau l’accès.",
        formatProblem: "Cette version de macOS enregistre ces réglages autrement. Rien n’a été modifié.",
        writeProblem: "Impossible de modifier les icônes. Réessayez.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Son",
        airDrop: "AirDrop",
        focus: "Concentration",
        nowPlaying: "À l’écoute",
        userSwitcher: "Permutation d’utilisateur"
    )

    static let it = MenuBarByAppStrings(
        sectionTitle: "Nascondi per app",
        enable: "Nascondi le icone per app",
        caption: "Usa l’interruttore di ogni app in Impostazioni di Sistema > Barra dei menu, così le icone nascoste non lasciano spazi vuoti su nessuno schermo. Uscendo da Vorssaint ricompaiono.",
        accessCaption: "Scegli una sola volta la cartella delle impostazioni del Centro di Controllo. Non servono l’accesso completo al disco né la registrazione dello schermo.",
        allowAccess: "Consenti accesso…",
        removeAccess: "Rimuovi accesso",
        hideWhenCollapsed: "Nascondi alla compressione",
        listCaption: "Ogni scelta vale per tutte le icone di un’app. L’orologio, Centro di Controllo e gli indicatori di privacy restano sempre visibili.",
        offInSystem: "Disattivata in Impostazioni di Sistema",
        showAgain: "Mostra di nuovo",
        accessProblem: "Vorssaint non può leggere la cartella. Consenti di nuovo l’accesso.",
        formatProblem: "Questa versione di macOS salva queste impostazioni in modo diverso. Non è stato modificato nulla.",
        writeProblem: "Impossibile modificare le icone. Riprova.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "Suono",
        airDrop: "AirDrop",
        focus: "Full immersion",
        nowPlaying: "In riproduzione",
        userSwitcher: "Cambio utente rapido"
    )

    static let ja = MenuBarByAppStrings(
        sectionTitle: "アプリごとに隠す",
        enable: "アプリごとにアイコンを隠す",
        caption: "システム設定 > メニューバーにある各アプリのスイッチを使うため、どのディスプレイにも隙間が残りません。Vorssaintを終了するとアイコンは元に戻ります。",
        accessCaption: "コントロールセンターの設定フォルダを一度だけ選択してください。フルディスクアクセスと画面収録は不要です。",
        allowAccess: "アクセスを許可…",
        removeAccess: "アクセスを解除",
        hideWhenCollapsed: "折りたたむと隠す",
        listCaption: "選択はアプリのすべてのアイコンに適用されます。時計、コントロールセンター、プライバシーインジケータは常に表示されます。",
        offInSystem: "システム設定でオフ",
        showAgain: "再表示",
        accessProblem: "Vorssaintがフォルダを読み取れません。もう一度アクセスを許可してください。",
        formatProblem: "このバージョンのmacOSではこれらの設定の保存形式が異なります。変更は行われていません。",
        writeProblem: "アイコンを変更できませんでした。もう一度お試しください。",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "サウンド",
        airDrop: "AirDrop",
        focus: "集中モード",
        nowPlaying: "再生中",
        userSwitcher: "ファストユーザスイッチ"
    )

    static let ko = MenuBarByAppStrings(
        sectionTitle: "앱별로 가리기",
        enable: "앱별로 아이콘 가리기",
        caption: "시스템 설정 > 메뉴 막대의 앱별 스위치를 사용하므로 어떤 디스플레이에도 빈 공간이 남지 않습니다. Vorssaint를 종료하면 아이콘이 다시 나타납니다.",
        accessCaption: "제어 센터 설정 폴더를 한 번만 선택하세요. 전체 디스크 접근 권한과 화면 기록은 필요하지 않습니다.",
        allowAccess: "접근 허용…",
        removeAccess: "접근 해제",
        hideWhenCollapsed: "접을 때 가리기",
        listCaption: "선택은 앱의 모든 아이콘에 적용됩니다. 시계, 제어 센터 및 개인정보 보호 표시기는 항상 표시됩니다.",
        offInSystem: "시스템 설정에서 꺼짐",
        showAgain: "다시 보기",
        accessProblem: "Vorssaint가 폴더를 읽을 수 없습니다. 접근을 다시 허용하세요.",
        formatProblem: "이 macOS 버전은 이 설정을 다르게 저장합니다. 변경된 내용이 없습니다.",
        writeProblem: "아이콘을 변경하지 못했습니다. 다시 시도하세요.",
        wifi: "Wi-Fi",
        bluetooth: "Bluetooth",
        sound: "사운드",
        airDrop: "AirDrop",
        focus: "집중 모드",
        nowPlaying: "지금 재생 중",
        userSwitcher: "빠른 사용자 전환"
    )

    static let zhHans = MenuBarByAppStrings(
        sectionTitle: "按应用隐藏",
        enable: "按应用隐藏图标",
        caption: "使用“系统设置 > 菜单栏”中每个应用的开关，因此隐藏的图标在任何显示器上都不会留下空隙。退出 Vorssaint 后图标会恢复显示。",
        accessCaption: "只需选择一次控制中心的设置文件夹。无需完全磁盘访问权限或屏幕录制权限。",
        allowAccess: "允许访问…",
        removeAccess: "移除访问权限",
        hideWhenCollapsed: "折叠时隐藏",
        listCaption: "每个选项会作用于该应用的所有图标。时钟、控制中心和隐私指示器始终可见。",
        offInSystem: "已在系统设置中关闭",
        showAgain: "重新显示",
        accessProblem: "Vorssaint 无法读取该文件夹。请重新允许访问。",
        formatProblem: "此版本的 macOS 以不同方式存储这些设置。未做任何更改。",
        writeProblem: "无法更改图标。请重试。",
        wifi: "Wi-Fi",
        bluetooth: "蓝牙",
        sound: "声音",
        airDrop: "隔空投送",
        focus: "专注模式",
        nowPlaying: "播放中",
        userSwitcher: "快速用户切换"
    )

    static let zhTW = MenuBarByAppStrings(
        sectionTitle: "依 App 隱藏",
        enable: "依 App 隱藏圖像",
        caption: "使用「系統設定 > 選單列」中每個 App 的開關，因此隱藏的圖像在任何顯示器上都不會留下空隙。結束 Vorssaint 後圖像會恢復顯示。",
        accessCaption: "只需選擇一次控制中心的設定檔案夾。不需要完全取用磁碟或螢幕錄製權限。",
        allowAccess: "允許取用…",
        removeAccess: "移除權限",
        hideWhenCollapsed: "收合時隱藏",
        listCaption: "每個選項會套用到該 App 的所有圖像。時鐘、控制中心和隱私權指示器一律保持顯示。",
        offInSystem: "已在系統設定中關閉",
        showAgain: "重新顯示",
        accessProblem: "Vorssaint 無法讀取該檔案夾。請重新允許取用。",
        formatProblem: "此版本的 macOS 以不同方式儲存這些設定。未做任何更改。",
        writeProblem: "無法更改圖像。請再試一次。",
        wifi: "Wi-Fi",
        bluetooth: "藍牙",
        sound: "聲音",
        airDrop: "AirDrop",
        focus: "專注模式",
        nowPlaying: "播放中",
        userSwitcher: "快速使用者切換"
    )

    static let zhHK = MenuBarByAppStrings(
        sectionTitle: "按 App 隱藏",
        enable: "按 App 隱藏圖像",
        caption: "使用「系統設定 > 選單列」中每個 App 的開關，因此隱藏的圖像在任何顯示器上都不會留下空隙。結束 Vorssaint 後圖像會重新顯示。",
        accessCaption: "只需選擇一次控制中心的設定資料夾。毋須完全取用磁碟或螢幕錄製權限。",
        allowAccess: "允許取用…",
        removeAccess: "移除權限",
        hideWhenCollapsed: "收合時隱藏",
        listCaption: "每個選項會套用到該 App 的所有圖像。時鐘、控制中心和私隱指示器一律保持顯示。",
        offInSystem: "已在系統設定中關閉",
        showAgain: "再次顯示",
        accessProblem: "Vorssaint 無法讀取該資料夾。請重新允許取用。",
        formatProblem: "此版本的 macOS 以不同方式儲存這些設定。未作任何更改。",
        writeProblem: "無法更改圖像。請再試一次。",
        wifi: "Wi-Fi",
        bluetooth: "藍牙",
        sound: "聲音",
        airDrop: "AirDrop",
        focus: "專注模式",
        nowPlaying: "播放中",
        userSwitcher: "快速用户切換"
    )
}
