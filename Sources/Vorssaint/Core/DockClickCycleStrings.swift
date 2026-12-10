// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct DockClickCycleStrings {
    let acrossDesktops: String
    let acrossDesktopsCaption: String
}

extension FeatureStrings {
    static func dockClickCycle(_ language: AppLanguage) -> DockClickCycleStrings {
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
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension DockClickCycleStrings {
    static let enUS = DockClickCycleStrings(
        acrossDesktops: "Include windows on other desktops",
        acrossDesktopsCaption: "Each click moves to the app’s next window, switching desktops when it is on another one."
    )

    static let ptBR = DockClickCycleStrings(
        acrossDesktops: "Incluir janelas em outras mesas",
        acrossDesktopsCaption: "Cada clique vai para a próxima janela do app, trocando de mesa quando ela estiver em outra."
    )

    static let tr = DockClickCycleStrings(
        acrossDesktops: "Diğer masaüstlerindeki pencereleri dahil et",
        acrossDesktopsCaption: "Her tıklama uygulamanın sonraki penceresine geçer; pencere başka bir masaüstündeyse oraya geçilir."
    )

    static let ru = DockClickCycleStrings(
        acrossDesktops: "Включать окна на других рабочих столах",
        acrossDesktopsCaption: "Каждый щелчок переходит к следующему окну приложения и переключает рабочий стол, если окно находится на другом."
    )

    static let es = DockClickCycleStrings(
        acrossDesktops: "Incluir ventanas de otros escritorios",
        acrossDesktopsCaption: "Cada clic pasa a la siguiente ventana de la app y cambia de escritorio cuando está en otro."
    )

    static let sk = DockClickCycleStrings(
        acrossDesktops: "Zahrnúť okná na iných plochách",
        acrossDesktopsCaption: "Každé kliknutie prejde na ďalšie okno aplikácie a prepne plochu, ak je okno na inej."
    )

    static let de = DockClickCycleStrings(
        acrossDesktops: "Fenster auf anderen Schreibtischen einbeziehen",
        acrossDesktopsCaption: "Jeder Klick wechselt zum nächsten Fenster der App, bei Bedarf auch auf einen anderen Schreibtisch."
    )

    static let fr = DockClickCycleStrings(
        acrossDesktops: "Inclure les fenêtres des autres bureaux",
        acrossDesktopsCaption: "Chaque clic passe à la fenêtre suivante de l’app, en changeant de bureau si elle se trouve sur un autre."
    )

    static let it = DockClickCycleStrings(
        acrossDesktops: "Includi le finestre sulle altre scrivanie",
        acrossDesktopsCaption: "Ogni clic passa alla finestra successiva dell’app, cambiando scrivania se si trova su un’altra."
    )

    static let ja = DockClickCycleStrings(
        acrossDesktops: "ほかのデスクトップのウインドウも含める",
        acrossDesktopsCaption: "クリックするたびにアプリの次のウインドウへ移動します。ほかのデスクトップにある場合はデスクトップも切り替わります。"
    )

    static let ko = DockClickCycleStrings(
        acrossDesktops: "다른 데스크탑의 윈도우 포함",
        acrossDesktopsCaption: "클릭할 때마다 앱의 다음 윈도우로 이동하며, 윈도우가 다른 데스크탑에 있으면 데스크탑도 전환합니다."
    )

    static let uk = DockClickCycleStrings(
        acrossDesktops: "Включати вікна на інших робочих столах",
        acrossDesktopsCaption: "Кожне клацання переходить до наступного вікна програми й перемикає робочий стіл, якщо вікно на іншому."
    )

    static let zhHans = DockClickCycleStrings(
        acrossDesktops: "包括其他桌面上的窗口",
        acrossDesktopsCaption: "每次点按都会切换到该 App 的下一个窗口；如果窗口在其他桌面上，也会切换桌面。"
    )

    static let zhTW = DockClickCycleStrings(
        acrossDesktops: "包含其他桌面上的視窗",
        acrossDesktopsCaption: "每次按一下都會切換到該 App 的下一個視窗；如果視窗在其他桌面上，也會切換桌面。"
    )

    static let zhHK = DockClickCycleStrings(
        acrossDesktops: "包括其他桌面上的視窗",
        acrossDesktopsCaption: "每次按一下都會切換至該 App 的下一個視窗；如果視窗在其他桌面上，亦會切換桌面。"
    )
}
