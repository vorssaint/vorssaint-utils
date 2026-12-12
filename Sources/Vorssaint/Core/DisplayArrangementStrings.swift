// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct DisplayArrangementStrings {
    /// The island tile and the editor's heading.
    let title: String
    let hint: String
    let apply: String
    /// Puts a changed draft back to what macOS has now.
    let revert: String
    let singleDisplay: String
    let mirrored: String
    /// A display was connected, removed or moved elsewhere during editing.
    let changed: String
    let failed: String
    /// Read out on the main display's box, which does not move.
    let mainDisplay: String
    /// Names a display macOS gives no name.
    let display: String
    /// The placement buttons and VoiceOver actions putting the selected
    /// display against a side of the main display; the others make way.
    let moveLeft: String
    let moveRight: String
    let moveAbove: String
    let moveBelow: String
}

extension FeatureStrings {
    static func displayArrangement(_ language: AppLanguage) -> DisplayArrangementStrings {
        switch language {
        case .enUS: return DisplayArrangementStrings(
            title: "Arrange Displays",
            hint: "Drag a display to move it. The main display stays in place.",
            apply: "Apply",
            revert: "Revert",
            singleDisplay: "Connect another display to arrange displays.",
            mirrored: "Turn off mirroring to arrange displays.",
            changed: "Your displays changed. This is the current arrangement.",
            failed: "macOS could not apply this arrangement.",
            mainDisplay: "Main display",
            display: "Display",
            moveLeft: "Move Left of Main Display",
            moveRight: "Move Right of Main Display",
            moveAbove: "Move Above Main Display",
            moveBelow: "Move Below Main Display")
        case .ptBR: return DisplayArrangementStrings(
            title: "Organizar Telas",
            hint: "Arraste uma tela para movê-la. A tela principal fica no lugar.",
            apply: "Aplicar",
            revert: "Reverter",
            singleDisplay: "Conecte outra tela para organizar as telas.",
            mirrored: "Desative o espelhamento para organizar as telas.",
            changed: "Suas telas mudaram. Esta é a organização atual.",
            failed: "O macOS não pôde aplicar esta organização.",
            mainDisplay: "Tela principal",
            display: "Tela",
            moveLeft: "Mover à Esquerda da Tela Principal",
            moveRight: "Mover à Direita da Tela Principal",
            moveAbove: "Mover Acima da Tela Principal",
            moveBelow: "Mover Abaixo da Tela Principal")
        case .tr: return DisplayArrangementStrings(
            title: "Ekranları Diz",
            hint: "Taşımak için bir ekranı sürükleyin. Ana ekran yerinde kalır.",
            apply: "Uygula",
            revert: "Geri Al",
            singleDisplay: "Ekranları dizmek için başka bir ekran bağlayın.",
            mirrored: "Ekranları dizmek için yansıtmayı kapatın.",
            changed: "Ekranlarınız değişti. Güncel dizilim gösteriliyor.",
            failed: "macOS bu dizilimi uygulayamadı.",
            mainDisplay: "Ana ekran",
            display: "Ekran",
            moveLeft: "Ana Ekranın Soluna Taşı",
            moveRight: "Ana Ekranın Sağına Taşı",
            moveAbove: "Ana Ekranın Üstüne Taşı",
            moveBelow: "Ana Ekranın Altına Taşı")
        case .ru: return DisplayArrangementStrings(
            title: "Расположить дисплеи",
            hint: "Перетащите дисплей, чтобы переместить его. Основной дисплей остается на месте.",
            apply: "Применить",
            revert: "Вернуть",
            singleDisplay: "Подключите еще один дисплей, чтобы расположить дисплеи.",
            mirrored: "Выключите видеоповтор, чтобы расположить дисплеи.",
            changed: "Дисплеи изменились. Показано текущее расположение.",
            failed: "macOS не удалось применить это расположение.",
            mainDisplay: "Основной дисплей",
            display: "Дисплей",
            moveLeft: "Слева от основного дисплея",
            moveRight: "Справа от основного дисплея",
            moveAbove: "Над основным дисплеем",
            moveBelow: "Под основным дисплеем")
        case .es: return DisplayArrangementStrings(
            title: "Organizar Pantallas",
            hint: "Arrastra una pantalla para moverla. La pantalla principal se queda en su sitio.",
            apply: "Aplicar",
            revert: "Revertir",
            singleDisplay: "Conecta otra pantalla para organizar las pantallas.",
            mirrored: "Desactiva la duplicación para organizar las pantallas.",
            changed: "Tus pantallas cambiaron. Esta es la organización actual.",
            failed: "macOS no pudo aplicar esta organización.",
            mainDisplay: "Pantalla principal",
            display: "Pantalla",
            moveLeft: "Mover a la Izquierda de la Pantalla Principal",
            moveRight: "Mover a la Derecha de la Pantalla Principal",
            moveAbove: "Mover Encima de la Pantalla Principal",
            moveBelow: "Mover Debajo de la Pantalla Principal")
        case .sk: return DisplayArrangementStrings(
            title: "Usporiadať displeje",
            hint: "Potiahnutím displej presuniete. Hlavný displej zostane na mieste.",
            apply: "Použiť",
            revert: "Vrátiť",
            singleDisplay: "Pripojte ďalší displej, aby ste mohli displeje usporiadať.",
            mirrored: "Vypnite zrkadlenie, aby ste mohli displeje usporiadať.",
            changed: "Vaše displeje sa zmenili. Zobrazuje sa aktuálne usporiadanie.",
            failed: "macOS nemohol použiť toto usporiadanie.",
            mainDisplay: "Hlavný displej",
            display: "Displej",
            moveLeft: "Presunúť naľavo od hlavného displeja",
            moveRight: "Presunúť napravo od hlavného displeja",
            moveAbove: "Presunúť nad hlavný displej",
            moveBelow: "Presunúť pod hlavný displej")
        case .de: return DisplayArrangementStrings(
            title: "Displays anordnen",
            hint: "Ziehe ein Display, um es zu bewegen. Das Hauptdisplay bleibt an seinem Platz.",
            apply: "Anwenden",
            revert: "Zurücksetzen",
            singleDisplay: "Schließe ein weiteres Display an, um Displays anzuordnen.",
            mirrored: "Deaktiviere die Spiegelung, um Displays anzuordnen.",
            changed: "Deine Displays haben sich geändert. Dies ist die aktuelle Anordnung.",
            failed: "macOS konnte diese Anordnung nicht anwenden.",
            mainDisplay: "Hauptdisplay",
            display: "Display",
            moveLeft: "Links vom Hauptdisplay platzieren",
            moveRight: "Rechts vom Hauptdisplay platzieren",
            moveAbove: "Über dem Hauptdisplay platzieren",
            moveBelow: "Unter dem Hauptdisplay platzieren")
        case .fr: return DisplayArrangementStrings(
            title: "Disposer les écrans",
            hint: "Faites glisser un écran pour le déplacer. L’écran principal reste en place.",
            apply: "Appliquer",
            revert: "Rétablir",
            singleDisplay: "Branchez un autre écran pour disposer les écrans.",
            mirrored: "Désactivez la recopie vidéo pour disposer les écrans.",
            changed: "Vos écrans ont changé. Voici la disposition actuelle.",
            failed: "macOS n’a pas pu appliquer cette disposition.",
            mainDisplay: "Écran principal",
            display: "Écran",
            moveLeft: "Placer à gauche de l’écran principal",
            moveRight: "Placer à droite de l’écran principal",
            moveAbove: "Placer au-dessus de l’écran principal",
            moveBelow: "Placer sous l’écran principal")
        case .it: return DisplayArrangementStrings(
            title: "Disponi monitor",
            hint: "Trascina un monitor per spostarlo. Il monitor principale resta al suo posto.",
            apply: "Applica",
            revert: "Ripristina",
            singleDisplay: "Collega un altro monitor per disporre i monitor.",
            mirrored: "Disattiva la duplicazione per disporre i monitor.",
            changed: "I monitor sono cambiati. Questa è la disposizione attuale.",
            failed: "macOS non è riuscito ad applicare questa disposizione.",
            mainDisplay: "Monitor principale",
            display: "Monitor",
            moveLeft: "Sposta a sinistra del monitor principale",
            moveRight: "Sposta a destra del monitor principale",
            moveAbove: "Sposta sopra il monitor principale",
            moveBelow: "Sposta sotto il monitor principale")
        case .ja: return DisplayArrangementStrings(
            title: "ディスプレイを配置",
            hint: "ディスプレイをドラッグして移動します。メインディスプレイは移動しません。",
            apply: "適用",
            revert: "元に戻す",
            singleDisplay: "ディスプレイを配置するには、別のディスプレイを接続してください。",
            mirrored: "ディスプレイを配置するには、ミラーリングをオフにしてください。",
            changed: "ディスプレイが変更されました。現在の配置を表示しています。",
            failed: "macOSはこの配置を適用できませんでした。",
            mainDisplay: "メインディスプレイ",
            display: "ディスプレイ",
            moveLeft: "メインディスプレイの左に移動",
            moveRight: "メインディスプレイの右に移動",
            moveAbove: "メインディスプレイの上に移動",
            moveBelow: "メインディスプレイの下に移動")
        case .ko: return DisplayArrangementStrings(
            title: "디스플레이 정렬",
            hint: "디스플레이를 드래그하여 이동합니다. 주 디스플레이는 그대로 유지됩니다.",
            apply: "적용",
            revert: "되돌리기",
            singleDisplay: "디스플레이를 정렬하려면 다른 디스플레이를 연결하십시오.",
            mirrored: "디스플레이를 정렬하려면 미러링을 끄십시오.",
            changed: "디스플레이가 변경되었습니다. 현재 배열을 표시합니다.",
            failed: "macOS에서 이 배열을 적용할 수 없습니다.",
            mainDisplay: "주 디스플레이",
            display: "디스플레이",
            moveLeft: "주 디스플레이 왼쪽으로 이동",
            moveRight: "주 디스플레이 오른쪽으로 이동",
            moveAbove: "주 디스플레이 위로 이동",
            moveBelow: "주 디스플레이 아래로 이동")
        case .zhHans: return DisplayArrangementStrings(
            title: "排列显示器",
            hint: "拖移显示器以移动它。主显示器保持不动。",
            apply: "应用",
            revert: "还原",
            singleDisplay: "连接另一台显示器以排列显示器。",
            mirrored: "关闭镜像以排列显示器。",
            changed: "显示器已更改。这是当前的排列方式。",
            failed: "macOS 无法应用此排列方式。",
            mainDisplay: "主显示器",
            display: "显示器",
            moveLeft: "移到主显示器左侧",
            moveRight: "移到主显示器右侧",
            moveAbove: "移到主显示器上方",
            moveBelow: "移到主显示器下方")
        case .zhTW: return DisplayArrangementStrings(
            title: "排列顯示器",
            hint: "拖移顯示器來移動。主顯示器會保持不動。",
            apply: "套用",
            revert: "還原",
            singleDisplay: "連接另一台顯示器來排列顯示器。",
            mirrored: "關閉鏡像輸出來排列顯示器。",
            changed: "顯示器已變更。這是目前的排列方式。",
            failed: "macOS 無法套用此排列方式。",
            mainDisplay: "主顯示器",
            display: "顯示器",
            moveLeft: "移到主顯示器左側",
            moveRight: "移到主顯示器右側",
            moveAbove: "移到主顯示器上方",
            moveBelow: "移到主顯示器下方")
        case .zhHK: return DisplayArrangementStrings(
            title: "排列顯示器",
            hint: "拖移顯示器來移動。主顯示器會保持不動。",
            apply: "套用",
            revert: "還原",
            singleDisplay: "連接另一部顯示器來排列顯示器。",
            mirrored: "關閉鏡像輸出來排列顯示器。",
            changed: "顯示器已變更。這是目前的排列方式。",
            failed: "macOS 無法套用此排列方式。",
            mainDisplay: "主顯示器",
            display: "顯示器",
            moveLeft: "移到主顯示器左面",
            moveRight: "移到主顯示器右面",
            moveAbove: "移到主顯示器上面",
            moveBelow: "移到主顯示器下面")
        case .uk: return DisplayArrangementStrings(
            title: "Розташувати дисплеї",
            hint: "Перетягніть дисплей, щоб перемістити його. Основний дисплей залишається на місці.",
            apply: "Застосувати",
            revert: "Повернути",
            singleDisplay: "Підключіть ще один дисплей, щоб розташувати дисплеї.",
            mirrored: "Вимкніть дзеркалення, щоб розташувати дисплеї.",
            changed: "Дисплеї змінилися. Показано поточне розташування.",
            failed: "macOS не вдалося застосувати це розташування.",
            mainDisplay: "Основний дисплей",
            display: "Дисплей",
            moveLeft: "Ліворуч від основного дисплея",
            moveRight: "Праворуч від основного дисплея",
            moveAbove: "Над основним дисплеєм",
            moveBelow: "Під основним дисплеєм")
        }
    }
}
