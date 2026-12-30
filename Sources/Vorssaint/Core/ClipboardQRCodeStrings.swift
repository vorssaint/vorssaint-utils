// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ClipboardQRCodeStrings {
    let showAction: String
    let commandTitle: String
    let panelTitle: String
    let scanHint: String
    let copyImage: String
    let imageCopied: String
    let noText: String
    let tooLong: String
}

extension FeatureStrings {
    static func clipboardQRCode(_ language: AppLanguage) -> ClipboardQRCodeStrings {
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

extension ClipboardQRCodeStrings {
    static let enUS = ClipboardQRCodeStrings(
        showAction: "Show QR Code",
        commandTitle: "Show QR Code from Clipboard",
        panelTitle: "QR Code",
        scanHint: "Scan with your phone camera to transfer this text.",
        copyImage: "Copy QR Image",
        imageCopied: "QR image copied",
        noText: "No text on clipboard",
        tooLong: "Text is too long for a QR code"
    )

    static let nl = ClipboardQRCodeStrings(
        showAction: "Toon QR-code",
        commandTitle: "Toon QR-code van klembord",
        panelTitle: "QR-code",
        scanHint: "Scan met de camera van je telefoon om deze tekst over te zetten.",
        copyImage: "Kopieer QR-afbeelding",
        imageCopied: "QR-afbeelding gekopieerd",
        noText: "Geen tekst op het klembord",
        tooLong: "Tekst is te lang voor een QR-code"
    )

    static let ptBR = ClipboardQRCodeStrings(
        showAction: "Mostrar QR code",
        commandTitle: "Mostrar QR code da área de transferência",
        panelTitle: "QR code",
        scanHint: "Escaneie com a câmera do celular para transferir este texto.",
        copyImage: "Copiar imagem do QR",
        imageCopied: "Imagem do QR copiada",
        noText: "Nenhum texto na área de transferência",
        tooLong: "O texto é longo demais para um QR code"
    )

    static let tr = ClipboardQRCodeStrings(
        showAction: "QR kodu göster",
        commandTitle: "Panodan QR kodu göster",
        panelTitle: "QR kodu",
        scanHint: "Bu metni aktarmak için telefon kameranızla tarayın.",
        copyImage: "QR görselini kopyala",
        imageCopied: "QR görseli kopyalandı",
        noText: "Panoda metin yok",
        tooLong: "Metin bir QR kodu için çok uzun"
    )

    static let ru = ClipboardQRCodeStrings(
        showAction: "Показать QR-код",
        commandTitle: "Показать QR-код из буфера обмена",
        panelTitle: "QR-код",
        scanHint: "Отсканируйте камерой телефона, чтобы передать этот текст.",
        copyImage: "Скопировать QR-изображение",
        imageCopied: "QR-изображение скопировано",
        noText: "В буфере обмена нет текста",
        tooLong: "Текст слишком длинный для QR-кода"
    )

    static let es = ClipboardQRCodeStrings(
        showAction: "Mostrar código QR",
        commandTitle: "Mostrar código QR del portapapeles",
        panelTitle: "Código QR",
        scanHint: "Escanéalo con la cámara de tu teléfono para transferir este texto.",
        copyImage: "Copiar imagen QR",
        imageCopied: "Imagen QR copiada",
        noText: "No hay texto en el portapapeles",
        tooLong: "El texto es demasiado largo para un código QR"
    )

    static let ca = ClipboardQRCodeStrings(
        showAction: "Mostra el codi QR",
        commandTitle: "Mostra el codi QR del porta-retalls",
        panelTitle: "Codi QR",
        scanHint: "Escaneja’l amb la càmera del telèfon per transferir aquest text.",
        copyImage: "Copia la imatge QR",
        imageCopied: "Imatge QR copiada",
        noText: "No hi ha cap text al porta-retalls",
        tooLong: "El text és massa llarg per a un codi QR"
    )

    static let sk = ClipboardQRCodeStrings(
        showAction: "Zobraziť QR kód",
        commandTitle: "Zobraziť QR kód zo schránky",
        panelTitle: "QR kód",
        scanHint: "Naskenujte fotoaparátom telefónu a preneste tento text.",
        copyImage: "Kopírovať obrázok QR",
        imageCopied: "Obrázok QR bol skopírovaný",
        noText: "V schránke nie je žiadny text",
        tooLong: "Text je príliš dlhý pre QR kód"
    )

    static let cs = ClipboardQRCodeStrings(
        showAction: "Zobrazit QR kód",
        commandTitle: "Zobrazit QR kód ze schránky",
        panelTitle: "QR kód",
        scanHint: "Naskenujte fotoaparátem telefonu pro přenos tohoto textu.",
        copyImage: "Kopírovat obrázek QR",
        imageCopied: "Obrázek QR zkopírován",
        noText: "Ve schránce není žádný text",
        tooLong: "Text je pro QR kód příliš dlouhý"
    )

    static let de = ClipboardQRCodeStrings(
        showAction: "QR-Code anzeigen",
        commandTitle: "QR-Code aus Zwischenablage anzeigen",
        panelTitle: "QR-Code",
        scanHint: "Mit der Handykamera scannen, um diesen Text zu übertragen.",
        copyImage: "QR-Bild kopieren",
        imageCopied: "QR-Bild kopiert",
        noText: "Kein Text in der Zwischenablage",
        tooLong: "Text ist zu lang für einen QR-Code"
    )

    static let fr = ClipboardQRCodeStrings(
        showAction: "Afficher le QR code",
        commandTitle: "Afficher le QR code du presse-papiers",
        panelTitle: "QR code",
        scanHint: "Scannez avec la caméra de votre téléphone pour transférer ce texte.",
        copyImage: "Copier l’image QR",
        imageCopied: "Image QR copiée",
        noText: "Aucun texte dans le presse-papiers",
        tooLong: "Le texte est trop long pour un QR code"
    )

    static let it = ClipboardQRCodeStrings(
        showAction: "Mostra QR code",
        commandTitle: "Mostra QR code dagli appunti",
        panelTitle: "QR code",
        scanHint: "Scansiona con la fotocamera del telefono per trasferire questo testo.",
        copyImage: "Copia immagine QR",
        imageCopied: "Immagine QR copiata",
        noText: "Nessun testo negli appunti",
        tooLong: "Il testo è troppo lungo per un QR code"
    )

    static let ja = ClipboardQRCodeStrings(
        showAction: "QRコードを表示",
        commandTitle: "クリップボードからQRコードを表示",
        panelTitle: "QRコード",
        scanHint: "スマートフォンのカメラでスキャンしてこのテキストを転送します。",
        copyImage: "QR画像をコピー",
        imageCopied: "QR画像をコピーしました",
        noText: "クリップボードにテキストがありません",
        tooLong: "テキストが長すぎてQRコードにできません"
    )

    static let ko = ClipboardQRCodeStrings(
        showAction: "QR 코드 보기",
        commandTitle: "클립보드에서 QR 코드 보기",
        panelTitle: "QR 코드",
        scanHint: "휴대폰 카메라로 스캔하여 이 텍스트를 전송하세요.",
        copyImage: "QR 이미지 복사",
        imageCopied: "QR 이미지가 복사되었습니다",
        noText: "클립보드에 텍스트가 없습니다",
        tooLong: "텍스트가 너무 길어 QR 코드를 만들 수 없습니다"
    )

    static let zhHans = ClipboardQRCodeStrings(
        showAction: "显示二维码",
        commandTitle: "从剪贴板显示二维码",
        panelTitle: "二维码",
        scanHint: "使用手机相机扫描以传输此文本。",
        copyImage: "拷贝二维码图片",
        imageCopied: "已拷贝二维码图片",
        noText: "剪贴板中没有文本",
        tooLong: "文本过长，无法生成二维码"
    )

    static let zhTW = ClipboardQRCodeStrings(
        showAction: "顯示 QR Code",
        commandTitle: "從剪貼簿顯示 QR Code",
        panelTitle: "QR Code",
        scanHint: "使用手機相機掃描以傳送這段文字。",
        copyImage: "拷貝 QR Code 圖片",
        imageCopied: "已拷貝 QR Code 圖片",
        noText: "剪貼簿中沒有文字",
        tooLong: "文字過長，無法產生 QR Code"
    )

    static let zhHK = ClipboardQRCodeStrings(
        showAction: "顯示 QR Code",
        commandTitle: "從剪貼簿顯示 QR Code",
        panelTitle: "QR Code",
        scanHint: "用手機相機掃描以傳送呢段文字。",
        copyImage: "複製 QR Code 圖片",
        imageCopied: "已複製 QR Code 圖片",
        noText: "剪貼簿入面冇文字",
        tooLong: "文字太長，無法產生 QR Code"
    )

    static let uk = ClipboardQRCodeStrings(
        showAction: "Показати QR-код",
        commandTitle: "Показати QR-код із буфера обміну",
        panelTitle: "QR-код",
        scanHint: "Відскануйте камерою телефона, щоб передати цей текст.",
        copyImage: "Скопіювати QR-зображення",
        imageCopied: "QR-зображення скопійовано",
        noText: "У буфері обміну немає тексту",
        tooLong: "Текст занадто довгий для QR-коду"
    )
}
