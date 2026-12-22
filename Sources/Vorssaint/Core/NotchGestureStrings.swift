// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchGestureStrings {
    let title: String
    let description: String
    let hint: String
    let trackpadTitle: String
    let trackpadHint: String
}

extension FeatureStrings {
    static func notchGestures(_ language: AppLanguage) -> NotchGestureStrings {
        switch language {
        case .enUS: return NotchGestureStrings(
            title: "Dynamic Island Gestures",
            description: "Open and close the Dynamic Island with scrolling, and swipe to change tracks or pages.",
            hint: "Scroll down to open. Scroll up over the top row to close. Swipe left or right over the music to change tracks. Swipe sideways over the top row or any other page to move between pages. Lists keep their own scrolling.",
            trackpadTitle: "Open with Trackpad Swipe",
            trackpadHint: "Swipe down with the fingers set for Mission Control to open the island anywhere. While it is open, swiping up closes it instead of opening Mission Control.")
        case .nl: return NotchGestureStrings(
            title: "Dynamic Island-gebaren",
            description: "Open en sluit Dynamic Island door te scrollen en veeg om van nummer of pagina te wisselen.",
            hint: "Scrol omlaag om te openen. Scrol omhoog boven de bovenste rij om te sluiten. Veeg links of rechts over de muziek om van nummer te wisselen. Veeg opzij over de bovenste rij of een andere pagina om tussen pagina’s te wisselen. Lijsten behouden hun eigen scrolgedrag.",
            trackpadTitle: "Openen met een trackpadveeg",
            trackpadHint: "Veeg omlaag met het aantal vingers dat voor Mission Control is ingesteld om Dynamic Island overal te openen. Zolang het open is, sluit omhoog vegen het in plaats van Mission Control te openen.")
        case .ptBR: return NotchGestureStrings(
            title: "Gestos do Dynamic Island",
            description: "Abra e feche o Dynamic Island com a rolagem e deslize para trocar de música ou de página.",
            hint: "Role para baixo para abrir. Role para cima sobre a faixa superior para fechar. Deslize para os lados sobre a música para trocar de faixa. Deslize para os lados sobre a faixa superior ou outra página para mudar de página. As listas mantêm a própria rolagem.",
            trackpadTitle: "Abrir com gesto no trackpad",
            trackpadHint: "Deslize para baixo com os dedos definidos para o Mission Control para abrir o Dynamic Island em qualquer lugar. Enquanto ele estiver aberto, deslizar para cima o fecha em vez de abrir o Mission Control.")
        case .es: return NotchGestureStrings(
            title: "Gestos del Dynamic Island",
            description: "Abre y cierra el Dynamic Island al desplazarte y desliza para cambiar de canción o de página.",
            hint: "Desplázate hacia abajo para abrir. Hacia arriba sobre la fila superior para cerrar. Desliza a los lados sobre la música para cambiar de pista. Desliza a los lados sobre la fila superior u otra página para cambiar de página. Las listas conservan su desplazamiento.",
            trackpadTitle: "Abrir con gesto del trackpad",
            trackpadHint: "Desliza hacia abajo con los dedos configurados para Mission Control para abrir el Dynamic Island desde cualquier lugar. Mientras está abierto, deslizar hacia arriba lo cierra en lugar de abrir Mission Control.")
        case .ca: return NotchGestureStrings(
            title: "Gestos de la Dynamic Island",
            description: "Obre i tanca la Dynamic Island amb el desplaçament i fes lliscar els dits per canviar de pista o de pàgina.",
            hint: "Desplaça’t cap avall per obrir. Desplaça’t cap amunt sobre la fila superior per tancar. Fes lliscar els dits cap a l’esquerra o cap a la dreta sobre la música per canviar de pista. Fes lliscar els dits cap als costats sobre la fila superior o sobre una altra pàgina per canviar de pàgina. Les llistes conserven el seu desplaçament.",
            trackpadTitle: "Obre amb un gest al trackpad",
            trackpadHint: "Fes lliscar cap avall els dits configurats per a Mission Control per obrir la Dynamic Island des de qualsevol lloc. Mentre és oberta, lliscar cap amunt la tanca en lloc d’obrir Mission Control.")
        case .sk: return NotchGestureStrings(
            title: "Gestá Dynamic Island",
            description: "Otvorte a zatvorte Dynamic Island posúvaním a potiahnutím zmeňte skladbu alebo stránku.",
            hint: "Posunutím nadol otvoríte. Posunutím nahor nad horným riadkom zatvoríte. Potiahnutím doľava alebo doprava nad hudbou zmeníte skladbu. Potiahnutím do strán nad horným riadkom alebo inou stránkou prejdete na susednú stránku. Zoznamy si zachovávajú vlastné posúvanie.",
            trackpadTitle: "Otvoriť gestom na trackpade",
            trackpadHint: "Potiahnite nadol prstami nastavenými pre Mission Control a Dynamic Island sa otvorí kdekoľvek. Kým je otvorený, potiahnutie nahor ho zatvorí namiesto otvorenia Mission Control.")
        case .cs: return NotchGestureStrings(
            title: "Gesta Dynamic Island",
            description: "Otevírejte a zavírejte Dynamic Island posouváním a přejetím změňte skladbu nebo stránku.",
            hint: "Posunutím dolů otevřete. Posunutím nahoru nad horním řádkem zavřete. Přejetím doleva nebo doprava nad hudbou změníte skladbu. Přejetím do stran nad horním řádkem nebo jinou stránkou přejdete na sousední stránku. Seznamy si zachovávají vlastní posouvání.",
            trackpadTitle: "Otevřít gestem na trackpadu",
            trackpadHint: "Přejetím dolů prsty nastavenými pro Mission Control otevřete Dynamic Island odkudkoli. Dokud je otevřený, přejetí nahoru ho zavře místo otevření Mission Control.")
        case .de: return NotchGestureStrings(
            title: "Dynamic Island-Gesten",
            description: "Öffne und schließe den Dynamic Island durch Scrollen und wechsle Titel oder Seiten durch Wischen.",
            hint: "Scrolle zum Öffnen nach unten und über der oberen Zeile zum Schließen nach oben. Wische über der Musik seitlich, um den Titel zu wechseln. Wische über der oberen Zeile oder einer anderen Seite seitlich, um die Seite zu wechseln. Listen behalten ihr Scrollverhalten.",
            trackpadTitle: "Mit Trackpad-Wischen öffnen",
            trackpadHint: "Wische mit den für Mission Control eingestellten Fingern nach unten, um den Dynamic Island überall zu öffnen. Solange er offen ist, schließt ihn Wischen nach oben, statt Mission Control zu öffnen.")
        case .fr: return NotchGestureStrings(
            title: "Gestes du Dynamic Island",
            description: "Ouvrez et fermez le Dynamic Island par défilement et balayez pour changer de morceau ou de page.",
            hint: "Faites défiler vers le bas pour ouvrir, vers le haut sur la rangée supérieure pour fermer. Balayez latéralement sur la musique pour changer de morceau. Balayez latéralement sur la rangée supérieure ou une autre page pour changer de page. Les listes gardent leur défilement.",
            trackpadTitle: "Ouvrir d’un balayage sur le trackpad",
            trackpadHint: "Balayez vers le bas avec les doigts réglés pour Mission Control pour ouvrir le Dynamic Island n’importe où. Tant qu’il est ouvert, un balayage vers le haut le ferme au lieu d’ouvrir Mission Control.")
        case .it: return NotchGestureStrings(
            title: "Gesti del Dynamic Island",
            description: "Apri e chiudi il Dynamic Island scorrendo e cambia brano o pagina con un gesto laterale.",
            hint: "Scorri verso il basso per aprire e verso l’alto sulla riga superiore per chiudere. Scorri lateralmente sulla musica per cambiare brano. Scorri lateralmente sulla riga superiore o su un’altra pagina per cambiare pagina. Le liste mantengono il loro scorrimento.",
            trackpadTitle: "Apri con un gesto sul trackpad",
            trackpadHint: "Scorri verso il basso con le dita impostate per Mission Control per aprire il Dynamic Island ovunque. Mentre è aperto, scorrere verso l’alto lo chiude invece di aprire Mission Control.")
        case .ru: return NotchGestureStrings(
            title: "Жесты для выреза",
            description: "Открывайте и закрывайте панель прокруткой, меняйте треки и страницы смахиванием.",
            hint: "Прокрутите вниз для открытия и вверх над верхней строкой для закрытия. Смахните влево или вправо над музыкой для смены трека. Смахните в сторону над верхней строкой или другой страницей, чтобы перейти на соседнюю страницу. Прокрутка списков работает как обычно.",
            trackpadTitle: "Открывать жестом трекпада",
            trackpadHint: "Смахните вниз пальцами, заданными для Mission Control, чтобы открыть панель где угодно. Пока она открыта, смахивание вверх закрывает её вместо Mission Control.")
        case .tr: return NotchGestureStrings(
            title: "Çentik Hareketleri",
            description: "Kaydırarak çentiği açıp kapatın ve parçaları ya da sayfaları değiştirin.",
            hint: "Açmak için aşağı kaydırın. Kapatmak için üst satırda yukarı kaydırın. Parçayı değiştirmek için müziğin üzerinde yana kaydırın. Sayfalar arasında geçmek için üst satırda veya başka bir sayfada yana kaydırın. Listeler kendi kaydırma davranışını korur.",
            trackpadTitle: "İzleme dörtgeni hareketiyle aç",
            trackpadHint: "Çentiği her yerden açmak için Mission Control için ayarlı parmaklarla aşağı kaydırın. Açıkken yukarı kaydırmak Mission Control yerine onu kapatır.")
        case .ja: return NotchGestureStrings(
            title: "Dynamic Islandのジェスチャ",
            description: "スクロールでDynamic Islandを開閉し、スワイプで曲やページを切り替えます。",
            hint: "下にスクロールすると開き、上部の行で上にスクロールすると閉じます。音楽の上で左右にスワイプすると曲が切り替わります。上部の行やほかのページで左右にスワイプするとページが切り替わります。リストは通常どおりスクロールできます。",
            trackpadTitle: "トラックパッドのスワイプで開く",
            trackpadHint: "Mission Controlに設定した本数の指で下にスワイプすると、どこからでもDynamic Islandが開きます。開いている間は、上にスワイプするとMission Controlの代わりに閉じます。")
        case .ko: return NotchGestureStrings(
            title: "Dynamic Island 제스처",
            description: "스크롤로 Dynamic Island를 열고 닫고, 옆으로 쓸어 곡이나 페이지를 바꾸세요.",
            hint: "아래로 스크롤하면 열립니다. 상단 줄에서 위로 스크롤하면 닫힙니다. 음악 위에서 좌우로 쓸면 곡이 바뀝니다. 상단 줄이나 다른 페이지에서 좌우로 쓸면 페이지가 바뀝니다. 목록은 기존처럼 스크롤됩니다.",
            trackpadTitle: "트랙패드 쓸어내리기로 열기",
            trackpadHint: "Mission Control에 설정된 손가락으로 아래로 쓸어내리면 어디서든 Dynamic Island가 열립니다. 열려 있는 동안 위로 쓸어올리면 Mission Control 대신 닫힙니다.")
        case .zhHans: return NotchGestureStrings(
            title: "Dynamic Island手势",
            description: "滚动以打开或关闭Dynamic Island，左右轻扫以切换歌曲或页面。",
            hint: "向下滚动以打开，在顶部栏向上滚动以关闭。在音乐上左右轻扫以切换歌曲。在顶部栏或其他页面上左右轻扫以切换页面。列表保持原有滚动方式。",
            trackpadTitle: "用触控板轻扫打开",
            trackpadHint: "用为调度中心设置的手指数向下轻扫，即可在任何位置打开Dynamic Island。打开时向上轻扫会将其关闭，而不是打开调度中心。")
        case .zhTW: return NotchGestureStrings(
            title: "Dynamic Island手勢",
            description: "捲動以打開或關閉Dynamic Island，左右滑動以切換歌曲或頁面。",
            hint: "向下捲動以打開，在頂部列向上捲動以關閉。在音樂上左右滑動以切換歌曲。在頂部列或其他頁面上左右滑動以切換頁面。列表保留原有的捲動方式。",
            trackpadTitle: "以觸控式軌跡板滑動打開",
            trackpadHint: "以設定給「指揮中心」的手指數向下滑動，即可在任何位置打開Dynamic Island。打開時向上滑動會將其關閉，而不是打開「指揮中心」。")
        case .zhHK: return NotchGestureStrings(
            title: "Dynamic Island手勢",
            description: "捲動以開啟或關閉Dynamic Island，左右滑動以切換歌曲或頁面。",
            hint: "向下捲動以開啟，在頂部列向上捲動以關閉。在音樂上左右滑動以切換歌曲。在頂部列或其他頁面上左右滑動以切換頁面。列表保留原有的捲動方式。",
            trackpadTitle: "以觸控板掃動開啟",
            trackpadHint: "以設定給「指揮中心」的手指數向下掃動，即可在任何位置開啟Dynamic Island。開啟時向上掃動會將其關閉，而不是開啟「指揮中心」。")
        case .uk: return NotchGestureStrings(
            title: "Жести Dynamic Island",
            description: "Відкривайте та закривайте Dynamic Island прокручуванням і змінюйте треки та сторінки змахуванням.",
            hint: "Прокрутіть униз, щоб відкрити, і вгору над верхнім рядком, щоб закрити. Змахніть ліворуч або праворуч над музикою, щоб змінити трек. Змахніть убік над верхнім рядком або іншою сторінкою, щоб перейти на сусідню сторінку. Списки прокручуються як зазвичай.",
            trackpadTitle: "Відкривати жестом трекпада",
            trackpadHint: "Змахніть униз пальцями, заданими для Mission Control, щоб відкрити Dynamic Island будь-де. Поки він відкритий, змахування вгору закриває його замість Mission Control.")
        }
    }
}
