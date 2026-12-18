// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct DisplayArrangementStrings {
    let title: String
    let caption: String
    let useAsMain: String
    let failed: String

    static func localized(_ language: AppLanguage) -> DisplayArrangementStrings {
        switch language {
        case .enUS: return .init(
            title: "Arrange displays",
            caption: "Drag a display to move it. Drag the white menu bar to another display to make it the main one.",
            useAsMain: "Use as main display", failed: "Could not change the arrangement.")
        case .ptBR: return .init(
            title: "Organizar telas",
            caption: "Arraste uma tela para movê-la. Arraste a barra de menus branca para outra tela para torná-la a principal.",
            useAsMain: "Usar como tela principal", failed: "Não foi possível alterar a organização.")
        case .tr: return .init(
            title: "Ekranları düzenle",
            caption: "Taşımak için bir ekranı sürükleyin. Ana ekran yapmak için beyaz menü çubuğunu başka bir ekrana sürükleyin.",
            useAsMain: "Ana ekran olarak kullan", failed: "Düzen değiştirilemedi.")
        case .ru: return .init(
            title: "Расположение экранов",
            caption: "Перетащите экран, чтобы переместить его. Перетащите белую строку меню на другой экран, чтобы сделать его основным.",
            useAsMain: "Сделать основным", failed: "Не удалось изменить расположение.")
        case .es: return .init(
            title: "Organizar pantallas",
            caption: "Arrastra una pantalla para moverla. Arrastra la barra de menús blanca a otra pantalla para que sea la principal.",
            useAsMain: "Usar como pantalla principal", failed: "No se pudo cambiar la disposición.")
        case .sk: return .init(
            title: "Usporiadať displeje",
            caption: "Potiahnutím displej presuniete. Potiahnutím bieleho pruhu ponúk na iný displej ho nastavíte ako hlavný.",
            useAsMain: "Použiť ako hlavný displej", failed: "Usporiadanie sa nepodarilo zmeniť.")
        case .de: return .init(
            title: "Displays anordnen",
            caption: "Ziehe ein Display, um es zu verschieben. Ziehe die weiße Menüleiste auf ein anderes Display, um es zum Hauptdisplay zu machen.",
            useAsMain: "Als Hauptdisplay verwenden", failed: "Die Anordnung konnte nicht geändert werden.")
        case .fr: return .init(
            title: "Disposer les écrans",
            caption: "Faites glisser un écran pour le déplacer. Faites glisser la barre des menus blanche sur un autre écran pour en faire l’écran principal.",
            useAsMain: "Utiliser comme écran principal", failed: "Impossible de modifier la disposition.")
        case .it: return .init(
            title: "Disponi i display",
            caption: "Trascina un display per spostarlo. Trascina la barra dei menu bianca su un altro display per renderlo principale.",
            useAsMain: "Usa come display principale", failed: "Impossibile modificare la disposizione.")
        case .ja: return .init(
            title: "ディスプレイを配置",
            caption: "ディスプレイをドラッグして移動します。白いメニューバーを別のディスプレイにドラッグすると、そのディスプレイが主ディスプレイになります。",
            useAsMain: "主ディスプレイとして使用", failed: "配置を変更できませんでした。")
        case .ko: return .init(
            title: "디스플레이 정렬",
            caption: "디스플레이를 드래그하여 옮기세요. 흰색 메뉴 막대를 다른 디스플레이로 드래그하면 주 디스플레이가 됩니다.",
            useAsMain: "주 디스플레이로 사용", failed: "배열을 변경할 수 없습니다.")
        case .uk: return .init(
            title: "Розташування екранів",
            caption: "Перетягніть екран, щоб перемістити його. Перетягніть білу смугу меню на інший екран, щоб зробити його основним.",
            useAsMain: "Зробити основним", failed: "Не вдалося змінити розташування.")
        case .zhHans: return .init(
            title: "排列显示器",
            caption: "拖移显示器即可移动。将白色菜单栏拖到另一台显示器上，即可将其设为主显示器。",
            useAsMain: "用作主显示器", failed: "无法更改排列方式。")
        case .zhTW: return .init(
            title: "排列顯示器",
            caption: "拖移顯示器即可移動。將白色選單列拖到另一台顯示器上，即可將其設為主顯示器。",
            useAsMain: "用作主要顯示器", failed: "無法更改排列方式。")
        case .zhHK: return .init(
            title: "排列顯示器",
            caption: "拖移顯示器即可移動。將白色選單列拖到另一部顯示器上，即可將其設為主顯示器。",
            useAsMain: "用作主要顯示器", failed: "無法更改排列方式。")
        }
    }
}
