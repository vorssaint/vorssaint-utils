// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Labels for the shelf's file tools. Format names such as PNG or MP4 stay as
/// they are in every language, so the menu builds its titles from these few.
struct ShelfFileToolsStrings {
    let title: String
    let hubDescription: String
    let menuTitle: String
    let convertFormat: String
    let compress: String
    let resize: String
    let rotateLeft: String
    let rotateRight: String
    let readQRCode: String
    let noQRCode: String
    let combinePDF: String
    let mergePDFs: String
    let splitPages: String
    let pagesAsImagesFormat: String
    let removeAudio: String
    let extractAudio: String
    let joinVideos: String
    let archiveZIP: String

    static func localized(_ language: AppLanguage) -> ShelfFileToolsStrings {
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

extension ShelfFileToolsStrings {
    static let enUS = ShelfFileToolsStrings(
        title: "Shelf File Tools",
        hubDescription: "Convert, compress and edit shelved files from their context menu",
        menuTitle: "File Tools",
        convertFormat: "Convert to %@",
        compress: "Compress",
        resize: "Resize",
        rotateLeft: "Rotate Left",
        rotateRight: "Rotate Right",
        readQRCode: "Read QR Code",
        noQRCode: "No QR code found in this image.",
        combinePDF: "Combine into PDF",
        mergePDFs: "Merge PDFs",
        splitPages: "Split into Pages",
        pagesAsImagesFormat: "Export Pages as %@",
        removeAudio: "Remove Audio",
        extractAudio: "Extract Audio",
        joinVideos: "Join Videos",
        archiveZIP: "Create ZIP Archive"
    )

    static let nl = ShelfFileToolsStrings(
        title: "Bestandstools op de bestandsplank",
        hubDescription: "Zet bestanden op de bestandsplank om, comprimeer en bewerk ze via hun contextmenu",
        menuTitle: "Bestandstools",
        convertFormat: "Zet om naar %@",
        compress: "Comprimeer",
        resize: "Wijzig formaat",
        rotateLeft: "Draai naar links",
        rotateRight: "Draai naar rechts",
        readQRCode: "Lees QR-code",
        noQRCode: "Geen QR-code gevonden in deze afbeelding.",
        combinePDF: "Combineer tot pdf",
        mergePDFs: "Voeg pdf’s samen",
        splitPages: "Splits in pagina’s",
        pagesAsImagesFormat: "Exporteer pagina’s als %@",
        removeAudio: "Verwijder audio",
        extractAudio: "Haal audio eruit",
        joinVideos: "Voeg video’s samen",
        archiveZIP: "Maak zip-archief"
    )

    static let ptBR = ShelfFileToolsStrings(
        title: "Ferramentas de arquivo na área temporária",
        hubDescription: "Converta, comprima e edite arquivos da área temporária pelo menu de contexto",
        menuTitle: "Ferramentas de arquivo",
        convertFormat: "Converter em %@",
        compress: "Comprimir",
        resize: "Redimensionar",
        rotateLeft: "Girar à esquerda",
        rotateRight: "Girar à direita",
        readQRCode: "Ler código QR",
        noQRCode: "Nenhum código QR encontrado nesta imagem.",
        combinePDF: "Combinar em PDF",
        mergePDFs: "Mesclar PDFs",
        splitPages: "Dividir em páginas",
        pagesAsImagesFormat: "Exportar páginas como %@",
        removeAudio: "Remover áudio",
        extractAudio: "Extrair áudio",
        joinVideos: "Unir vídeos",
        archiveZIP: "Criar arquivo ZIP"
    )

    static let tr = ShelfFileToolsStrings(
        title: "Raf dosya araçları",
        hubDescription: "Raftaki dosyaları bağlam menüsünden dönüştürün, sıkıştırın ve düzenleyin",
        menuTitle: "Dosya araçları",
        convertFormat: "%@ biçimine dönüştür",
        compress: "Sıkıştır",
        resize: "Yeniden boyutlandır",
        rotateLeft: "Sola döndür",
        rotateRight: "Sağa döndür",
        readQRCode: "QR kodunu oku",
        noQRCode: "Bu görüntüde QR kodu bulunamadı.",
        combinePDF: "PDF olarak birleştir",
        mergePDFs: "PDF’leri birleştir",
        splitPages: "Sayfalara böl",
        pagesAsImagesFormat: "Sayfaları %@ olarak dışa aktar",
        removeAudio: "Sesi kaldır",
        extractAudio: "Sesi ayıkla",
        joinVideos: "Videoları birleştir",
        archiveZIP: "ZIP arşivi oluştur"
    )

    static let ru = ShelfFileToolsStrings(
        title: "Файловые инструменты полки",
        hubDescription: "Конвертируйте, сжимайте и редактируйте файлы на полке через контекстное меню",
        menuTitle: "Файловые инструменты",
        convertFormat: "Конвертировать в %@",
        compress: "Сжать",
        resize: "Изменить размер",
        rotateLeft: "Повернуть влево",
        rotateRight: "Повернуть вправо",
        readQRCode: "Прочитать QR-код",
        noQRCode: "QR-код на изображении не найден.",
        combinePDF: "Объединить в PDF",
        mergePDFs: "Объединить PDF",
        splitPages: "Разделить на страницы",
        pagesAsImagesFormat: "Экспортировать страницы в %@",
        removeAudio: "Удалить звук",
        extractAudio: "Извлечь звук",
        joinVideos: "Склеить видео",
        archiveZIP: "Создать ZIP-архив"
    )

    static let es = ShelfFileToolsStrings(
        title: "Herramientas de archivo del estante",
        hubDescription: "Convierte, comprime y edita archivos del estante desde su menú contextual",
        menuTitle: "Herramientas de archivo",
        convertFormat: "Convertir a %@",
        compress: "Comprimir",
        resize: "Cambiar tamaño",
        rotateLeft: "Girar a la izquierda",
        rotateRight: "Girar a la derecha",
        readQRCode: "Leer código QR",
        noQRCode: "No se encontró ningún código QR en esta imagen.",
        combinePDF: "Combinar en PDF",
        mergePDFs: "Unir PDF",
        splitPages: "Dividir en páginas",
        pagesAsImagesFormat: "Exportar páginas como %@",
        removeAudio: "Quitar audio",
        extractAudio: "Extraer audio",
        joinVideos: "Unir vídeos",
        archiveZIP: "Crear archivo ZIP"
    )

    static let ca = ShelfFileToolsStrings(
        title: "Eines de fitxers del prestatge",
        hubDescription: "Converteix, comprimeix i edita fitxers del prestatge des del menú contextual",
        menuTitle: "Eines de fitxers",
        convertFormat: "Converteix a %@",
        compress: "Comprimeix",
        resize: "Canvia la mida",
        rotateLeft: "Gira a l’esquerra",
        rotateRight: "Gira a la dreta",
        readQRCode: "Llegeix el codi QR",
        noQRCode: "No s’ha trobat cap codi QR en aquesta imatge.",
        combinePDF: "Combina en un PDF",
        mergePDFs: "Uneix els PDF",
        splitPages: "Divideix en pàgines",
        pagesAsImagesFormat: "Exporta les pàgines com a %@",
        removeAudio: "Elimina l’àudio",
        extractAudio: "Extreu l’àudio",
        joinVideos: "Uneix els vídeos",
        archiveZIP: "Crea un arxiu ZIP"
    )

    static let sk = ShelfFileToolsStrings(
        title: "Nástroje súborov na polici",
        hubDescription: "Konvertujte, komprimujte a upravujte súbory na polici z kontextovej ponuky",
        menuTitle: "Nástroje súborov",
        convertFormat: "Konvertovať na %@",
        compress: "Komprimovať",
        resize: "Zmeniť veľkosť",
        rotateLeft: "Otočiť doľava",
        rotateRight: "Otočiť doprava",
        readQRCode: "Prečítať QR kód",
        noQRCode: "V tomto obrázku sa nenašiel žiadny QR kód.",
        combinePDF: "Spojiť do PDF",
        mergePDFs: "Zlúčiť PDF",
        splitPages: "Rozdeliť na strany",
        pagesAsImagesFormat: "Exportovať strany ako %@",
        removeAudio: "Odstrániť zvuk",
        extractAudio: "Extrahovať zvuk",
        joinVideos: "Spojiť videá",
        archiveZIP: "Vytvoriť archív ZIP"
    )

    static let cs = ShelfFileToolsStrings(
        title: "Nástroje souborů na polici",
        hubDescription: "Převádějte, komprimujte a upravujte soubory na polici z kontextové nabídky",
        menuTitle: "Nástroje souborů",
        convertFormat: "Převést na %@",
        compress: "Komprimovat",
        resize: "Změnit velikost",
        rotateLeft: "Otočit doleva",
        rotateRight: "Otočit doprava",
        readQRCode: "Přečíst QR kód",
        noQRCode: "V tomto obrázku nebyl nalezen žádný QR kód.",
        combinePDF: "Spojit do PDF",
        mergePDFs: "Sloučit PDF",
        splitPages: "Rozdělit na stránky",
        pagesAsImagesFormat: "Exportovat stránky jako %@",
        removeAudio: "Odstranit zvuk",
        extractAudio: "Extrahovat zvuk",
        joinVideos: "Spojit videa",
        archiveZIP: "Vytvořit archiv ZIP"
    )

    static let de = ShelfFileToolsStrings(
        title: "Dateiwerkzeuge der Ablage",
        hubDescription: "Dateien in der Ablage über ihr Kontextmenü konvertieren, komprimieren und bearbeiten",
        menuTitle: "Dateiwerkzeuge",
        convertFormat: "In %@ konvertieren",
        compress: "Komprimieren",
        resize: "Größe ändern",
        rotateLeft: "Nach links drehen",
        rotateRight: "Nach rechts drehen",
        readQRCode: "QR-Code lesen",
        noQRCode: "In diesem Bild wurde kein QR-Code gefunden.",
        combinePDF: "Zu PDF zusammenfügen",
        mergePDFs: "PDFs zusammenführen",
        splitPages: "In Seiten aufteilen",
        pagesAsImagesFormat: "Seiten als %@ exportieren",
        removeAudio: "Audio entfernen",
        extractAudio: "Audio extrahieren",
        joinVideos: "Videos verbinden",
        archiveZIP: "ZIP-Archiv erstellen"
    )

    static let fr = ShelfFileToolsStrings(
        title: "Outils de fichiers de l’étagère",
        hubDescription: "Convertissez, compressez et modifiez les fichiers de l’étagère depuis leur menu contextuel",
        menuTitle: "Outils de fichiers",
        convertFormat: "Convertir en %@",
        compress: "Compresser",
        resize: "Redimensionner",
        rotateLeft: "Faire pivoter à gauche",
        rotateRight: "Faire pivoter à droite",
        readQRCode: "Lire le code QR",
        noQRCode: "Aucun code QR trouvé dans cette image.",
        combinePDF: "Combiner en PDF",
        mergePDFs: "Fusionner les PDF",
        splitPages: "Diviser en pages",
        pagesAsImagesFormat: "Exporter les pages en %@",
        removeAudio: "Supprimer l’audio",
        extractAudio: "Extraire l’audio",
        joinVideos: "Assembler les vidéos",
        archiveZIP: "Créer une archive ZIP"
    )

    static let it = ShelfFileToolsStrings(
        title: "Strumenti file del ripiano",
        hubDescription: "Converti, comprimi e modifica i file del ripiano dal menu contestuale",
        menuTitle: "Strumenti file",
        convertFormat: "Converti in %@",
        compress: "Comprimi",
        resize: "Ridimensiona",
        rotateLeft: "Ruota a sinistra",
        rotateRight: "Ruota a destra",
        readQRCode: "Leggi codice QR",
        noQRCode: "Nessun codice QR trovato in questa immagine.",
        combinePDF: "Combina in PDF",
        mergePDFs: "Unisci PDF",
        splitPages: "Dividi in pagine",
        pagesAsImagesFormat: "Esporta pagine come %@",
        removeAudio: "Rimuovi audio",
        extractAudio: "Estrai audio",
        joinVideos: "Unisci video",
        archiveZIP: "Crea archivio ZIP"
    )

    static let ja = ShelfFileToolsStrings(
        title: "シェルフのファイルツール",
        hubDescription: "シェルフのファイルをコンテキストメニューから変換、圧縮、編集します",
        menuTitle: "ファイルツール",
        convertFormat: "%@に変換",
        compress: "圧縮",
        resize: "サイズを変更",
        rotateLeft: "左に回転",
        rotateRight: "右に回転",
        readQRCode: "QRコードを読み取る",
        noQRCode: "この画像にQRコードが見つかりません。",
        combinePDF: "PDFに結合",
        mergePDFs: "PDFを結合",
        splitPages: "ページに分割",
        pagesAsImagesFormat: "ページを%@として書き出す",
        removeAudio: "オーディオを削除",
        extractAudio: "オーディオを抽出",
        joinVideos: "ビデオを結合",
        archiveZIP: "ZIPアーカイブを作成"
    )

    static let ko = ShelfFileToolsStrings(
        title: "선반 파일 도구",
        hubDescription: "선반의 파일을 컨텍스트 메뉴에서 변환, 압축, 편집합니다",
        menuTitle: "파일 도구",
        convertFormat: "%@(으)로 변환",
        compress: "압축",
        resize: "크기 조절",
        rotateLeft: "왼쪽으로 회전",
        rotateRight: "오른쪽으로 회전",
        readQRCode: "QR 코드 읽기",
        noQRCode: "이 이미지에서 QR 코드를 찾을 수 없습니다.",
        combinePDF: "PDF로 합치기",
        mergePDFs: "PDF 병합",
        splitPages: "페이지로 분할",
        pagesAsImagesFormat: "페이지를 %@(으)로 내보내기",
        removeAudio: "오디오 제거",
        extractAudio: "오디오 추출",
        joinVideos: "비디오 합치기",
        archiveZIP: "ZIP 아카이브 만들기"
    )

    static let zhHans = ShelfFileToolsStrings(
        title: "暂存架文件工具",
        hubDescription: "通过右键菜单转换、压缩和编辑暂存架中的文件",
        menuTitle: "文件工具",
        convertFormat: "转换为 %@",
        compress: "压缩",
        resize: "调整大小",
        rotateLeft: "向左旋转",
        rotateRight: "向右旋转",
        readQRCode: "读取二维码",
        noQRCode: "此图像中未找到二维码。",
        combinePDF: "合并为 PDF",
        mergePDFs: "合并 PDF",
        splitPages: "拆分为页面",
        pagesAsImagesFormat: "将页面导出为 %@",
        removeAudio: "移除音频",
        extractAudio: "提取音频",
        joinVideos: "拼接视频",
        archiveZIP: "创建 ZIP 归档"
    )

    static let zhTW = ShelfFileToolsStrings(
        title: "暫存架檔案工具",
        hubDescription: "透過右鍵選單轉換、壓縮和編輯暫存架中的檔案",
        menuTitle: "檔案工具",
        convertFormat: "轉換為 %@",
        compress: "壓縮",
        resize: "調整大小",
        rotateLeft: "向左旋轉",
        rotateRight: "向右旋轉",
        readQRCode: "讀取 QR 碼",
        noQRCode: "此影像中找不到 QR 碼。",
        combinePDF: "合併為 PDF",
        mergePDFs: "合併 PDF",
        splitPages: "分割為頁面",
        pagesAsImagesFormat: "將頁面輸出為 %@",
        removeAudio: "移除音訊",
        extractAudio: "擷取音訊",
        joinVideos: "合併影片",
        archiveZIP: "建立 ZIP 封存檔"
    )

    static let zhHK = ShelfFileToolsStrings(
        title: "暫存架檔案工具",
        hubDescription: "透過右鍵選單轉換、壓縮及編輯暫存架中的檔案",
        menuTitle: "檔案工具",
        convertFormat: "轉換為 %@",
        compress: "壓縮",
        resize: "調整大小",
        rotateLeft: "向左旋轉",
        rotateRight: "向右旋轉",
        readQRCode: "讀取 QR 碼",
        noQRCode: "此影像中找不到 QR 碼。",
        combinePDF: "合併為 PDF",
        mergePDFs: "合併 PDF",
        splitPages: "分割為頁面",
        pagesAsImagesFormat: "將頁面匯出為 %@",
        removeAudio: "移除音訊",
        extractAudio: "擷取音訊",
        joinVideos: "合併影片",
        archiveZIP: "建立 ZIP 壓縮檔"
    )

    static let uk = ShelfFileToolsStrings(
        title: "Файлові інструменти полиці",
        hubDescription: "Конвертуйте, стискайте та редагуйте файли на полиці з контекстного меню",
        menuTitle: "Файлові інструменти",
        convertFormat: "Конвертувати в %@",
        compress: "Стиснути",
        resize: "Змінити розмір",
        rotateLeft: "Повернути ліворуч",
        rotateRight: "Повернути праворуч",
        readQRCode: "Прочитати QR-код",
        noQRCode: "QR-код на цьому зображенні не знайдено.",
        combinePDF: "Об’єднати в PDF",
        mergePDFs: "Об’єднати PDF",
        splitPages: "Розділити на сторінки",
        pagesAsImagesFormat: "Експортувати сторінки як %@",
        removeAudio: "Видалити звук",
        extractAudio: "Витягти звук",
        joinVideos: "Склеїти відео",
        archiveZIP: "Створити ZIP-архів"
    )
}
