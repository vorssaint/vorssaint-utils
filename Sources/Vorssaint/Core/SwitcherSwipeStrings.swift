// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The App Switcher's trackpad swipe. The notes name the macOS setting the way
/// System Settings shows it in each language.
struct SwitcherSwipeStrings {
    let title: String
    let caption: String
    let threeFingersFullScreen: String
    let fourFingersFullScreen: String
    let threeFingersPages: String
    let threeFingersDrag: String

    func note(for use: SwitcherSwipeSystemUse, fingers: Int) -> String {
        switch use {
        case .threeFingerDrag: return threeFingersDrag
        case .pages: return threeFingersPages
        case .fullScreenApps: return fingers == 4 ? fourFingersFullScreen : threeFingersFullScreen
        }
    }
}

extension FeatureStrings {
    static func switcherSwipe(_ language: AppLanguage) -> SwitcherSwipeStrings {
        switch language {
        case .enUS:
            return .init(
                title: "Swipe with the trackpad",
                caption: "Swipe left or right with three or four fingers to open the switcher. Keep moving to change the selection, then lift your fingers to open it.",
                threeFingersFullScreen: "macOS already uses three fingers for “Swipe between full-screen applications”. To use them here, open System Settings, Trackpad, More Gestures and set it to four fingers or Off.",
                fourFingersFullScreen: "macOS already uses four fingers for “Swipe between full-screen applications”. To use them here, open System Settings, Trackpad, More Gestures and set it to Off.",
                threeFingersPages: "macOS already uses three fingers for “Swipe between pages”. To use them here, open System Settings, Trackpad, More Gestures and set it to two fingers or Off.",
                threeFingersDrag: "macOS already uses three fingers for three-finger drag. To use them here, turn it off in System Settings under Accessibility, Pointer Control, Trackpad Options.")
        case .nl:
            return .init(
                title: "Vegen met het trackpad",
                caption: "Veeg met drie of vier vingers naar links of rechts om de wisselaar te openen. Beweeg verder om de selectie te wijzigen en til je vingers op om die te openen.",
                threeFingersFullScreen: "macOS gebruikt drie vingers al voor ‘Vegen tussen schermvullende apps’. Wil je ze hier gebruiken, open dan Systeeminstellingen, ‘Trackpad’, ‘Meer gebaren’ en kies vier vingers of ‘Uitgeschakeld’.",
                fourFingersFullScreen: "macOS gebruikt vier vingers al voor ‘Vegen tussen schermvullende apps’. Wil je ze hier gebruiken, open dan Systeeminstellingen, ‘Trackpad’, ‘Meer gebaren’ en kies ‘Uitgeschakeld’.",
                threeFingersPages: "macOS gebruikt drie vingers al voor ‘Vegen tussen pagina’s’. Wil je ze hier gebruiken, open dan Systeeminstellingen, ‘Trackpad’, ‘Meer gebaren’ en kies twee vingers of ‘Uitgeschakeld’.",
                threeFingersDrag: "macOS gebruikt drie vingers al voor slepen met drie vingers. Wil je ze hier gebruiken, schakel dat dan uit in Systeeminstellingen onder ‘Toegankelijkheid’, ‘Aanwijzerbediening’, ‘Trackpadopties’.")
        case .ptBR:
            return .init(
                title: "Deslizar no trackpad",
                caption: "Deslize para a esquerda ou para a direita com três ou quatro dedos para abrir o alternador. Continue movendo para mudar a seleção e levante os dedos para abri-la.",
                threeFingersFullScreen: "O macOS já usa três dedos em “Alternar entre aplicativos em tela cheia”. Para usá-los aqui, abra Ajustes do Sistema, Trackpad, Mais Gestos e escolha quatro dedos ou Desativado.",
                fourFingersFullScreen: "O macOS já usa quatro dedos em “Alternar entre aplicativos em tela cheia”. Para usá-los aqui, abra Ajustes do Sistema, Trackpad, Mais Gestos e escolha Desativado.",
                threeFingersPages: "O macOS já usa três dedos em “Alternar entre páginas”. Para usá-los aqui, abra Ajustes do Sistema, Trackpad, Mais Gestos e escolha dois dedos ou Desativado.",
                threeFingersDrag: "O macOS já usa três dedos para arrastar com três dedos. Para usá-los aqui, desative isso nos Ajustes do Sistema em Acessibilidade, Controle do Cursor, Opções do Trackpad.")
        case .tr:
            return .init(
                title: "Trackpad ile kaydırma",
                caption: "Değiştiriciyi açmak için üç veya dört parmakla sola ya da sağa kaydırın. Seçimi değiştirmek için kaydırmaya devam edin, açmak için parmaklarınızı kaldırın.",
                threeFingersFullScreen: "macOS üç parmağı zaten “Tam ekran uygulamalar arasında kaydır” için kullanıyor. Burada kullanmak için Sistem Ayarları, İzleme Dörtgeni, Daha Fazla Hareket bölümünde dört parmağı veya Kapalı seçeneğini seçin.",
                fourFingersFullScreen: "macOS dört parmağı zaten “Tam ekran uygulamalar arasında kaydır” için kullanıyor. Burada kullanmak için Sistem Ayarları, İzleme Dörtgeni, Daha Fazla Hareket bölümünde Kapalı seçeneğini seçin.",
                threeFingersPages: "macOS üç parmağı zaten “Sayfalar arasında kaydır” için kullanıyor. Burada kullanmak için Sistem Ayarları, İzleme Dörtgeni, Daha Fazla Hareket bölümünde iki parmağı veya Kapalı seçeneğini seçin.",
                threeFingersDrag: "macOS üç parmağı zaten üç parmakla sürükleme için kullanıyor. Burada kullanmak için bunu Sistem Ayarları’nda Erişilebilirlik, İmleç Denetimi, Trackpad Seçenekleri bölümünden kapatın.")
        case .ru:
            return .init(
                title: "Смахивание на трекпаде",
                caption: "Смахните влево или вправо тремя или четырьмя пальцами, чтобы открыть переключатель. Ведите пальцы дальше, чтобы сменить выбор, и поднимите их, чтобы открыть выбранное.",
                threeFingersFullScreen: "macOS уже использует три пальца для жеста «Смахивание для перехода между полноэкранными приложениями». Чтобы использовать их здесь, откройте Системные настройки, Трекпад, Другие жесты и выберите четыре пальца или «Выкл.».",
                fourFingersFullScreen: "macOS уже использует четыре пальца для жеста «Смахивание для перехода между полноэкранными приложениями». Чтобы использовать их здесь, откройте Системные настройки, Трекпад, Другие жесты и выберите «Выкл.».",
                threeFingersPages: "macOS уже использует три пальца для жеста «Смахивание между страницами». Чтобы использовать их здесь, откройте Системные настройки, Трекпад, Другие жесты и выберите два пальца или «Выкл.».",
                threeFingersDrag: "macOS уже использует три пальца для перетягивания. Чтобы использовать их здесь, отключите его в Системных настройках в разделе Универсальный доступ, Управление указателем, Параметры трекпада.")
        case .es:
            return .init(
                title: "Deslizar en el trackpad",
                caption: "Desliza a la izquierda o a la derecha con tres o cuatro dedos para abrir el selector. Sigue moviéndolos para cambiar la selección y levántalos para abrirla.",
                threeFingersFullScreen: "macOS ya usa tres dedos para “Cambiar entre aplicaciones a pantalla completa”. Para usarlos aquí, abre Ajustes del Sistema, Trackpad, Más gestos y elige cuatro dedos o Desactivado.",
                fourFingersFullScreen: "macOS ya usa cuatro dedos para “Cambiar entre aplicaciones a pantalla completa”. Para usarlos aquí, abre Ajustes del Sistema, Trackpad, Más gestos y elige Desactivado.",
                threeFingersPages: "macOS ya usa tres dedos para “Pasar de página”. Para usarlos aquí, abre Ajustes del Sistema, Trackpad, Más gestos y elige dos dedos o Desactivado.",
                threeFingersDrag: "macOS ya usa tres dedos para el arrastre con tres dedos. Para usarlos aquí, desactívalo en Ajustes del Sistema, en Accesibilidad, Control del puntero, Opciones del trackpad.")
        case .ca:
            return .init(
                title: "Lliscar amb el trackpad",
                caption: "Llisca cap a l’esquerra o cap a la dreta amb tres o quatre dits per obrir el selector. Continua movent-los per canviar la selecció i aixeca’ls per obrir-la.",
                threeFingersFullScreen: "El macOS ja fa servir tres dits per a “Canvi entre apps a pantalla completa”. Per fer-los servir aquí, obre Configuració del Sistema > Trackpad > Més gestos i tria quatre dits o Desactivat.",
                fourFingersFullScreen: "El macOS ja fa servir quatre dits per a “Canvi entre apps a pantalla completa”. Per fer-los servir aquí, obre Configuració del Sistema > Trackpad > Més gestos i tria Desactivat.",
                threeFingersPages: "El macOS ja fa servir tres dits per a “Canvi de pàgina”. Per fer-los servir aquí, obre Configuració del Sistema > Trackpad > Més gestos i tria dos dits o Desactivat.",
                threeFingersDrag: "El macOS ja fa servir tres dits per a l’arrossegament amb tres dits. Per fer-los servir aquí, desactiva’l a Configuració del Sistema > Accessibilitat > Control del punter > Opcions del trackpad.")
        case .sk:
            return .init(
                title: "Potiahnutie na trackpade",
                caption: "Potiahnutím tromi alebo štyrmi prstami doľava či doprava otvoríte prepínač. Ďalším pohybom zmeníte výber a zdvihnutím prstov ho otvoríte.",
                threeFingersFullScreen: "macOS už používa tri prsty na „Prechádzanie aplikácií potiahnutím“. Ak ich chcete používať tu, otvorte Systémové nastavenia, Trackpad, Ďalšie gestá a vyberte štyri prsty alebo Vypnuté.",
                fourFingersFullScreen: "macOS už používa štyri prsty na „Prechádzanie aplikácií potiahnutím“. Ak ich chcete používať tu, otvorte Systémové nastavenia, Trackpad, Ďalšie gestá a vyberte Vypnuté.",
                threeFingersPages: "macOS už používa tri prsty na „Prechádzanie strán potiahnutím“. Ak ich chcete používať tu, otvorte Systémové nastavenia, Trackpad, Ďalšie gestá a vyberte dva prsty alebo Vypnuté.",
                threeFingersDrag: "macOS už používa tri prsty na ťahanie tromi prstami. Ak ich chcete používať tu, vypnite ho v Systémových nastaveniach v časti Prístupnosť, Ovládanie kurzora, Možnosti trackpadu.")
        case .cs:
            return .init(
                title: "Přejetí na trackpadu",
                caption: "Přejetím třemi nebo čtyřmi prsty doleva či doprava otevřete přepínač. Dalším pohybem změníte výběr a zvednutím prstů ho otevřete.",
                threeFingersFullScreen: "macOS už používá tři prsty pro „Přejetí mezi aplikacemi na celé obrazovce“. Pokud je chcete používat zde, otevřete Nastavení systému, Trackpad, Další gesta a vyberte čtyři prsty nebo Vypnuto.",
                fourFingersFullScreen: "macOS už používá čtyři prsty pro „Přejetí mezi aplikacemi na celé obrazovce“. Pokud je chcete používat zde, otevřete Nastavení systému, Trackpad, Další gesta a vyberte Vypnuto.",
                threeFingersPages: "macOS už používá tři prsty pro „Přejetí mezi stránkami“. Pokud je chcete používat zde, otevřete Nastavení systému, Trackpad, Další gesta a vyberte dva prsty nebo Vypnuto.",
                threeFingersDrag: "macOS už používá tři prsty pro tažení třemi prsty. Pokud je chcete používat zde, vypněte ho v Nastavení systému v části Zpřístupnění, Ovládání ukazatele, Volby trackpadu.")
        case .de:
            return .init(
                title: "Mit dem Trackpad streichen",
                caption: "Streiche mit drei oder vier Fingern nach links oder rechts, um den Umschalter zu öffnen. Bewege die Finger weiter, um die Auswahl zu ändern, und hebe sie an, um sie zu öffnen.",
                threeFingersFullScreen: "macOS nutzt drei Finger bereits für „Mit Streichen Vollbild-Apps wechseln“. Um sie hier zu nutzen, öffne Systemeinstellungen, Trackpad, Weitere Gesten und wähle vier Finger oder „Aus“.",
                fourFingersFullScreen: "macOS nutzt vier Finger bereits für „Mit Streichen Vollbild-Apps wechseln“. Um sie hier zu nutzen, öffne Systemeinstellungen, Trackpad, Weitere Gesten und wähle „Aus“.",
                threeFingersPages: "macOS nutzt drei Finger bereits für „Mit Streichen Seiten blättern“. Um sie hier zu nutzen, öffne Systemeinstellungen, Trackpad, Weitere Gesten und wähle zwei Finger oder „Aus“.",
                threeFingersDrag: "macOS nutzt drei Finger bereits für das Ziehen mit drei Fingern. Um sie hier zu nutzen, schalte es in den Systemeinstellungen unter Bedienungshilfen, Zeigersteuerung, Trackpad-Optionen aus.")
        case .fr:
            return .init(
                title: "Balayer sur le trackpad",
                caption: "Balayez vers la gauche ou la droite avec trois ou quatre doigts pour ouvrir le sélecteur. Continuez à les déplacer pour changer la sélection, puis levez les doigts pour l’ouvrir.",
                threeFingersFullScreen: "macOS utilise déjà trois doigts pour « Balayer entre les applications en plein écran ». Pour les utiliser ici, ouvrez Réglages Système, Trackpad, Gestes supplémentaires et choisissez quatre doigts ou Désactivé.",
                fourFingersFullScreen: "macOS utilise déjà quatre doigts pour « Balayer entre les applications en plein écran ». Pour les utiliser ici, ouvrez Réglages Système, Trackpad, Gestes supplémentaires et choisissez Désactivé.",
                threeFingersPages: "macOS utilise déjà trois doigts pour « Balayer entre les pages ». Pour les utiliser ici, ouvrez Réglages Système, Trackpad, Gestes supplémentaires et choisissez deux doigts ou Désactivé.",
                threeFingersDrag: "macOS utilise déjà trois doigts pour le glissement à trois doigts. Pour les utiliser ici, désactivez-le dans Réglages Système, sous Accessibilité, Contrôle du pointeur, Options du trackpad.")
        case .it:
            return .init(
                title: "Scorri con il trackpad",
                caption: "Scorri a sinistra o a destra con tre o quattro dita per aprire il commutatore. Continua a muoverle per cambiare la selezione e sollevale per aprirla.",
                threeFingersFullScreen: "macOS usa già tre dita per «Scorri tra le applicazioni a tutto schermo». Per usarle qui, apri Impostazioni di Sistema, Trackpad, Altre azioni e scegli quattro dita o Non attivo.",
                fourFingersFullScreen: "macOS usa già quattro dita per «Scorri tra le applicazioni a tutto schermo». Per usarle qui, apri Impostazioni di Sistema, Trackpad, Altre azioni e scegli Non attivo.",
                threeFingersPages: "macOS usa già tre dita per «Scorri tra le pagine». Per usarle qui, apri Impostazioni di Sistema, Trackpad, Altre azioni e scegli due dita o Non attivo.",
                threeFingersDrag: "macOS usa già tre dita per il trascinamento con tre dita. Per usarle qui, disattivalo in Impostazioni di Sistema, in Accessibilità, Controllo puntatore, Opzioni trackpad.")
        case .ja:
            return .init(
                title: "トラックパッドでスワイプ",
                caption: "3本指または4本指で左右にスワイプすると、スイッチャーが開きます。そのまま動かすと選択が変わり、指を離すと選択した項目が開きます。",
                threeFingersFullScreen: "macOSはすでに3本指を「フルスクリーンアプリケーション間をスワイプ」に使用しています。ここで使うには、システム設定の「トラックパッド」、「その他のジェスチャ」で4本指または「オフ」を選んでください。",
                fourFingersFullScreen: "macOSはすでに4本指を「フルスクリーンアプリケーション間をスワイプ」に使用しています。ここで使うには、システム設定の「トラックパッド」、「その他のジェスチャ」で「オフ」を選んでください。",
                threeFingersPages: "macOSはすでに3本指を「ページ間をスワイプ」に使用しています。ここで使うには、システム設定の「トラックパッド」、「その他のジェスチャ」で2本指または「オフ」を選んでください。",
                threeFingersDrag: "macOSはすでに3本指を3本指のドラッグに使用しています。ここで使うには、システム設定のアクセシビリティ、ポインタコントロール、トラックパッドオプションでオフにしてください。")
        case .ko:
            return .init(
                title: "트랙패드로 쓸어넘기기",
                caption: "세 손가락 또는 네 손가락으로 왼쪽이나 오른쪽으로 쓸어넘기면 전환기가 열립니다. 계속 움직여 선택 항목을 바꾸고 손가락을 떼면 열립니다.",
                threeFingersFullScreen: "macOS가 이미 세 손가락을 ‘전체 화면 응용 프로그램 쓸어넘기기’에 사용하고 있습니다. 여기서 사용하려면 시스템 설정 > 트랙패드 > 추가 제스처에서 네 손가락 또는 ‘끔’을 선택하세요.",
                fourFingersFullScreen: "macOS가 이미 네 손가락을 ‘전체 화면 응용 프로그램 쓸어넘기기’에 사용하고 있습니다. 여기서 사용하려면 시스템 설정 > 트랙패드 > 추가 제스처에서 ‘끔’을 선택하세요.",
                threeFingersPages: "macOS가 이미 세 손가락을 ‘페이지 쓸어넘기기’에 사용하고 있습니다. 여기서 사용하려면 시스템 설정 > 트랙패드 > 추가 제스처에서 두 손가락 또는 ‘끔’을 선택하세요.",
                threeFingersDrag: "macOS가 이미 세 손가락을 세 손가락 드래그에 사용하고 있습니다. 여기서 사용하려면 시스템 설정의 손쉬운 사용 > 포인터 제어 > 트랙패드 옵션에서 끄세요.")
        case .zhHans:
            return .init(
                title: "用触控板轻扫",
                caption: "用三根或四根手指向左或向右轻扫即可打开切换器。继续移动可更改所选项，抬起手指即可打开。",
                threeFingersFullScreen: "macOS 已将三指用于“轻扫切换全屏显示应用程序”。如要在此使用，请在系统设置的触控板、更多手势中将其设为四指或“关”。",
                fourFingersFullScreen: "macOS 已将四指用于“轻扫切换全屏显示应用程序”。如要在此使用，请在系统设置的触控板、更多手势中将其设为“关”。",
                threeFingersPages: "macOS 已将三指用于“轻扫切换页面”。如要在此使用，请在系统设置的触控板、更多手势中将其设为双指或“关”。",
                threeFingersDrag: "macOS 已将三指用于三指拖移。如要在此使用，请在系统设置的辅助功能、指针控制、触控板选项中将其关闭。")
        case .zhTW:
            return .init(
                title: "用觸控式軌跡板滑動",
                caption: "用三指或四指向左或向右滑動即可打開切換器。繼續移動可更改所選項目，抬起手指即可打開。",
                threeFingersFullScreen: "macOS 已將三指用於「在全螢幕應用程式之間滑動」。如要在此使用，請在系統設定的觸控式軌跡板、更多手勢中將其設為四指或「關閉」。",
                fourFingersFullScreen: "macOS 已將四指用於「在全螢幕應用程式之間滑動」。如要在此使用，請在系統設定的觸控式軌跡板、更多手勢中將其設為「關閉」。",
                threeFingersPages: "macOS 已將三指用於「在頁面之間滑動」。如要在此使用，請在系統設定的觸控式軌跡板、更多手勢中將其設為兩指或「關閉」。",
                threeFingersDrag: "macOS 已將三指用於三指拖移。如要在此使用，請在系統設定的輔助使用、指標控制、觸控式軌跡板選項中將其關閉。")
        case .zhHK:
            return .init(
                title: "用觸控板輕掃",
                caption: "用三指或四指向左或向右輕掃即可開啟切換器。繼續移動可更改所選項目，提起手指即可開啟。",
                threeFingersFullScreen: "macOS 已將三指用於「在全螢幕應用程式之間輕掃」。如要在此使用，請在系統設定的觸控板、更多手勢中將其設為四指或「關閉」。",
                fourFingersFullScreen: "macOS 已將四指用於「在全螢幕應用程式之間輕掃」。如要在此使用，請在系統設定的觸控板、更多手勢中將其設為「關閉」。",
                threeFingersPages: "macOS 已將三指用於「在頁面之間輕掃」。如要在此使用，請在系統設定的觸控板、更多手勢中將其設為兩指或「關閉」。",
                threeFingersDrag: "macOS 已將三指用於三指拖移。如要在此使用，請在系統設定的輔助使用、指標控制、觸控板選項中將其關閉。")
        case .uk:
            return .init(
                title: "Проведення по трекпеду",
                caption: "Проведіть трьома або чотирма пальцями ліворуч чи праворуч, щоб відкрити перемикач. Рухайте пальцями далі, щоб змінити вибір, і підніміть їх, щоб відкрити вибране.",
                threeFingersFullScreen: "macOS уже використовує три пальці для жесту «Перехід між повними екранами». Щоб використовувати їх тут, відкрийте Системні параметри, «Трекпед», «Інші жести» та виберіть чотири пальці або «Вимкнено».",
                fourFingersFullScreen: "macOS уже використовує чотири пальці для жесту «Перехід між повними екранами». Щоб використовувати їх тут, відкрийте Системні параметри, «Трекпед», «Інші жести» та виберіть «Вимкнено».",
                threeFingersPages: "macOS уже використовує три пальці для жесту «Перехід між сторінками». Щоб використовувати їх тут, відкрийте Системні параметри, «Трекпед», «Інші жести» та виберіть два пальці або «Вимкнено».",
                threeFingersDrag: "macOS уже використовує три пальці для перетягування. Щоб використовувати їх тут, вимкніть його в Системних параметрах у розділі «Доступність › Керування вказівником › Параметри трекпеда».")
        }
    }
}
