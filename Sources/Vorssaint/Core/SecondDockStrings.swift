// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct SecondDockStrings {
    let name: String
    let caption: String
    /// Spoken for an open app, which sighted users see as a dot.
    let running: String
}

extension FeatureStrings {
    static func secondDock(_ language: AppLanguage) -> SecondDockStrings {
        switch language {
        case .enUS:
            return SecondDockStrings(
                name: "Second Dock",
                caption: "Shows a Dock on displays that don’t have the macOS Dock, with the apps you keep there and the ones that are open. Rest the pointer at the bottom of the display to reveal it.",
                running: "Running")
        case .nl:
            return SecondDockStrings(
                name: "Tweede Dock",
                caption: "Toont een Dock op beeldschermen zonder het macOS-Dock, met de apps die je daar bewaart en de geopende apps. Laat de aanwijzer onder aan het beeldscherm rusten om het te tonen.",
                running: "Actief")
        case .ptBR:
            return SecondDockStrings(
                name: "Segundo Dock",
                caption: "Mostra um Dock nas telas que não têm o Dock do macOS, com os apps que você mantém nele e os que estão abertos. Deixe o ponteiro parado na borda inferior da tela para exibi-lo.",
                running: "Em execução")
        case .tr:
            return SecondDockStrings(
                name: "İkinci Dock",
                caption: "macOS Dock’unun bulunmadığı ekranlarda, Dock’ta tuttuğunuz uygulamaları ve açık olan diğer uygulamaları içeren bir Dock gösterir. Görünmesi için imleci ekranın alt kenarında bekletin.",
                running: "Çalışıyor")
        case .ru:
            return SecondDockStrings(
                name: "Второй Dock",
                caption: "Показывает Dock на дисплеях, где нет Dock macOS: с закреплёнными в нём и открытыми приложениями. Чтобы он появился, задержите указатель у нижнего края дисплея.",
                running: "Запущено")
        case .es:
            return SecondDockStrings(
                name: "Segundo Dock",
                caption: "Muestra un Dock en las pantallas que no tienen el Dock de macOS, con las apps que guardas en él y las que están abiertas. Deja el puntero en el borde inferior de la pantalla para mostrarlo.",
                running: "En ejecución")
        case .ca:
            return SecondDockStrings(
                name: "Segon Dock",
                caption: "Mostra un Dock a les pantalles que no tenen el Dock del macOS, amb les apps que hi mantens i les que són obertes. Deixa el punter a la vora inferior de la pantalla per mostrar-lo.",
                running: "En execució")
        case .sk:
            return SecondDockStrings(
                name: "Druhý Dock",
                caption: "Zobrazí Dock na displejoch, na ktorých nie je Dock systému macOS, s aplikáciami, ktoré v ňom máte, a s otvorenými aplikáciami. Zobrazíte ho podržaním kurzora pri dolnom okraji displeja.",
                running: "Spustené")
        case .cs:
            return SecondDockStrings(
                name: "Druhý Dock",
                caption: "Zobrazí Dock na displejích, na kterých není Dock systému macOS, s aplikacemi, které v něm máte, a s otevřenými aplikacemi. Zobrazíte ho podržením kurzoru u dolního okraje displeje.",
                running: "Spuštěno")
        case .de:
            return SecondDockStrings(
                name: "Zweites Dock",
                caption: "Zeigt ein Dock auf Displays ohne das macOS-Dock, mit den dort abgelegten und den geöffneten Apps. Lass den Zeiger kurz am unteren Displayrand ruhen, um es einzublenden.",
                running: "Läuft")
        case .fr:
            return SecondDockStrings(
                name: "Second Dock",
                caption: "Affiche un Dock sur les écrans dépourvus du Dock de macOS, avec les apps que vous y gardez et celles qui sont ouvertes. Laissez le pointeur en bas de l’écran pour l’afficher.",
                running: "En cours d’exécution")
        case .it:
            return SecondDockStrings(
                name: "Secondo Dock",
                caption: "Mostra un Dock sugli schermi che non hanno il Dock di macOS, con le app che vi tieni e quelle aperte. Lascia il puntatore sul bordo inferiore dello schermo per mostrarlo.",
                running: "In esecuzione")
        case .ja:
            return SecondDockStrings(
                name: "2つ目のDock",
                caption: "macOSのDockがないディスプレイに、Dockに追加済みのAppと起動中のAppを並べたDockを表示します。ディスプレイの下端でポインタを止めると表示されます。",
                running: "実行中")
        case .ko:
            return SecondDockStrings(
                name: "두 번째 Dock",
                caption: "macOS Dock이 없는 디스플레이에 Dock에 추가한 앱과 열려 있는 앱이 담긴 Dock을 표시합니다. 디스플레이 하단에 포인터를 잠시 두면 나타납니다.",
                running: "실행 중")
        case .uk:
            return SecondDockStrings(
                name: "Другий Dock",
                caption: "Показує Dock на дисплеях, де немає Dock macOS: із закріпленими в ньому та відкритими програмами. Щоб він з’явився, затримайте вказівник біля нижнього краю дисплея.",
                running: "Запущено")
        case .zhHans:
            return SecondDockStrings(
                name: "第二个程序坞",
                caption: "在没有 macOS 程序坞的显示器上显示一个程序坞，包含你保留在程序坞中的 App 和已打开的 App。将指针停留在显示器底部即可显示。",
                running: "正在运行")
        case .zhTW:
            return SecondDockStrings(
                name: "第二個 Dock",
                caption: "在沒有 macOS Dock 的顯示器上顯示一個 Dock，包含你保留在 Dock 中的 App 和已開啟的 App。將指標停留在顯示器底部即可顯示。",
                running: "執行中")
        case .zhHK:
            return SecondDockStrings(
                name: "第二個 Dock",
                caption: "在沒有 macOS Dock 的顯示器上顯示一個 Dock，包含你保留在 Dock 中的 App 和已開啟的 App。將指標停留在顯示器底部即可顯示。",
                running: "執行中")
        }
    }
}
