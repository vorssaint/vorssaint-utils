// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct TrackpadEdgeSliderStrings {
    let title: String
    let caption: String
    let leftLabel: String
    let rightLabel: String
    let bottomLabel: String
    let actionOff: String
    let actionBrightness: String
    let actionVolume: String
    let actionSeek: String
    let widthLabel: String
    let sensitivityLabel: String
    let hapticsLabel: String
    let reverseLabel: String

    func label(for action: TrackpadEdgeSliderAction) -> String {
        switch action {
        case .off: return actionOff
        case .brightness: return actionBrightness
        case .volume: return actionVolume
        case .seek: return actionSeek
        }
    }
}

extension FeatureStrings {
    static func trackpadEdgeSliders(_ language: AppLanguage) -> TrackpadEdgeSliderStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .nl: return .nl
        case .cs: return .cs
        case .ca: return .ca
        }
    }
}

extension TrackpadEdgeSliderStrings {
    static let enUS = TrackpadEdgeSliderStrings(
        title: "Trackpad edge sliders",
        caption: "Slide one finger along the left or right edge of the trackpad to change brightness or volume, or along the bottom edge to seek in a video.",
        leftLabel: "Left edge",
        rightLabel: "Right edge",
        bottomLabel: "Bottom edge",
        actionOff: "Off",
        actionBrightness: "Brightness",
        actionVolume: "Volume",
        actionSeek: "Seek in video",
        widthLabel: "Edge width",
        sensitivityLabel: "Sensitivity",
        hapticsLabel: "Haptic feedback",
        reverseLabel: "Reverse direction"
    )

    static let ptBR = TrackpadEdgeSliderStrings(
        title: "Controles nas bordas do trackpad",
        caption: "Deslize um dedo pela borda esquerda ou direita do trackpad para mudar o brilho ou o volume, ou pela borda inferior para avançar ou voltar num vídeo.",
        leftLabel: "Borda esquerda",
        rightLabel: "Borda direita",
        bottomLabel: "Borda inferior",
        actionOff: "Desligado",
        actionBrightness: "Brilho",
        actionVolume: "Volume",
        actionSeek: "Avançar ou voltar no vídeo",
        widthLabel: "Largura da borda",
        sensitivityLabel: "Sensibilidade",
        hapticsLabel: "Resposta tátil",
        reverseLabel: "Inverter direção"
    )

    static let tr = TrackpadEdgeSliderStrings(
        title: "İzleme dörtgeni kenar kaydırıcıları",
        caption: "Parlaklığı veya sesi değiştirmek için tek parmağınızı izleme dörtgeninin sol ya da sağ kenarı boyunca kaydırın; alt kenar boyunca kaydırarak videoda ileri veya geri sarın.",
        leftLabel: "Sol kenar",
        rightLabel: "Sağ kenar",
        bottomLabel: "Alt kenar",
        actionOff: "Kapalı",
        actionBrightness: "Parlaklık",
        actionVolume: "Ses",
        actionSeek: "Videoda ileri/geri sar",
        widthLabel: "Kenar genişliği",
        sensitivityLabel: "Hassasiyet",
        hapticsLabel: "Dokunsal geri bildirim",
        reverseLabel: "Yönü ters çevir"
    )

    static let ru = TrackpadEdgeSliderStrings(
        title: "Ползунки по краям трекпада",
        caption: "Проведите одним пальцем вдоль левого или правого края трекпада, чтобы изменить яркость или громкость, или вдоль нижнего края, чтобы перематывать видео.",
        leftLabel: "Левый край",
        rightLabel: "Правый край",
        bottomLabel: "Нижний край",
        actionOff: "Выключено",
        actionBrightness: "Яркость",
        actionVolume: "Громкость",
        actionSeek: "Перемотка видео",
        widthLabel: "Ширина края",
        sensitivityLabel: "Чувствительность",
        hapticsLabel: "Тактильный отклик",
        reverseLabel: "Обратное направление"
    )

    static let es = TrackpadEdgeSliderStrings(
        title: "Deslizadores en los bordes del trackpad",
        caption: "Desliza un dedo por el borde izquierdo o derecho del trackpad para cambiar el brillo o el volumen, o por el borde inferior para avanzar o retroceder en un vídeo.",
        leftLabel: "Borde izquierdo",
        rightLabel: "Borde derecho",
        bottomLabel: "Borde inferior",
        actionOff: "Desactivado",
        actionBrightness: "Brillo",
        actionVolume: "Volumen",
        actionSeek: "Avanzar o retroceder el vídeo",
        widthLabel: "Ancho del borde",
        sensitivityLabel: "Sensibilidad",
        hapticsLabel: "Respuesta háptica",
        reverseLabel: "Invertir dirección"
    )

    static let sk = TrackpadEdgeSliderStrings(
        title: "Posuvníky na okrajoch trackpadu",
        caption: "Posunutím jedného prsta po ľavom alebo pravom okraji trackpadu zmeníte jas alebo hlasitosť, po spodnom okraji sa posúvate vo videu.",
        leftLabel: "Ľavý okraj",
        rightLabel: "Pravý okraj",
        bottomLabel: "Spodný okraj",
        actionOff: "Vypnuté",
        actionBrightness: "Jas",
        actionVolume: "Hlasitosť",
        actionSeek: "Posun vo videu",
        widthLabel: "Šírka okraja",
        sensitivityLabel: "Citlivosť",
        hapticsLabel: "Haptická odozva",
        reverseLabel: "Obrátiť smer"
    )

    static let de = TrackpadEdgeSliderStrings(
        title: "Schieberegler am Trackpad-Rand",
        caption: "Mit einem Finger am linken oder rechten Rand des Trackpads entlangstreichen, um Helligkeit oder Lautstärke zu ändern, oder am unteren Rand, um in einem Video zu spulen.",
        leftLabel: "Linker Rand",
        rightLabel: "Rechter Rand",
        bottomLabel: "Unterer Rand",
        actionOff: "Aus",
        actionBrightness: "Helligkeit",
        actionVolume: "Lautstärke",
        actionSeek: "Im Video spulen",
        widthLabel: "Randbreite",
        sensitivityLabel: "Empfindlichkeit",
        hapticsLabel: "Haptisches Feedback",
        reverseLabel: "Richtung umkehren"
    )

    static let fr = TrackpadEdgeSliderStrings(
        title: "Curseurs sur les bords du trackpad",
        caption: "Faites glisser un doigt le long du bord gauche ou droit du trackpad pour modifier la luminosité ou le volume, ou le long du bord inférieur pour avancer ou reculer dans une vidéo.",
        leftLabel: "Bord gauche",
        rightLabel: "Bord droit",
        bottomLabel: "Bord inférieur",
        actionOff: "Désactivé",
        actionBrightness: "Luminosité",
        actionVolume: "Volume",
        actionSeek: "Avancer ou reculer la vidéo",
        widthLabel: "Largeur du bord",
        sensitivityLabel: "Sensibilité",
        hapticsLabel: "Retour haptique",
        reverseLabel: "Inverser le sens"
    )

    static let it = TrackpadEdgeSliderStrings(
        title: "Cursori sui bordi del trackpad",
        caption: "Fai scorrere un dito lungo il bordo sinistro o destro del trackpad per cambiare la luminosità o il volume, oppure lungo il bordo inferiore per scorrere in un video.",
        leftLabel: "Bordo sinistro",
        rightLabel: "Bordo destro",
        bottomLabel: "Bordo inferiore",
        actionOff: "Disattivato",
        actionBrightness: "Luminosità",
        actionVolume: "Volume",
        actionSeek: "Scorri nel video",
        widthLabel: "Larghezza del bordo",
        sensitivityLabel: "Sensibilità",
        hapticsLabel: "Feedback aptico",
        reverseLabel: "Inverti direzione"
    )

    static let ja = TrackpadEdgeSliderStrings(
        title: "トラックパッドのエッジスライダー",
        caption: "トラックパッドの左端または右端に沿って指を1本滑らせると、輝度または音量を変更でき、下端に沿って滑らせると動画をシークできます。",
        leftLabel: "左端",
        rightLabel: "右端",
        bottomLabel: "下端",
        actionOff: "オフ",
        actionBrightness: "輝度",
        actionVolume: "音量",
        actionSeek: "動画のシーク",
        widthLabel: "端の幅",
        sensitivityLabel: "感度",
        hapticsLabel: "触覚フィードバック",
        reverseLabel: "方向を反転"
    )

    static let ko = TrackpadEdgeSliderStrings(
        title: "트랙패드 가장자리 슬라이더",
        caption: "트랙패드의 왼쪽 또는 오른쪽 가장자리를 따라 손가락 하나를 밀어 밝기나 음량을 조절하고, 아래쪽 가장자리를 따라 밀면 동영상을 탐색합니다.",
        leftLabel: "왼쪽 가장자리",
        rightLabel: "오른쪽 가장자리",
        bottomLabel: "아래쪽 가장자리",
        actionOff: "끔",
        actionBrightness: "밝기",
        actionVolume: "음량",
        actionSeek: "동영상 탐색",
        widthLabel: "가장자리 너비",
        sensitivityLabel: "감도",
        hapticsLabel: "햅틱 피드백",
        reverseLabel: "방향 반전"
    )

    static let zhHans = TrackpadEdgeSliderStrings(
        title: "触控板边缘滑动条",
        caption: "用一根手指沿触控板的左边缘或右边缘滑动，即可调节亮度或音量；沿底部边缘滑动可在视频中快进或快退。",
        leftLabel: "左边缘",
        rightLabel: "右边缘",
        bottomLabel: "底部边缘",
        actionOff: "关闭",
        actionBrightness: "亮度",
        actionVolume: "音量",
        actionSeek: "视频快进快退",
        widthLabel: "边缘宽度",
        sensitivityLabel: "灵敏度",
        hapticsLabel: "触感反馈",
        reverseLabel: "反转方向"
    )

    static let zhTW = TrackpadEdgeSliderStrings(
        title: "觸控式軌跡板邊緣滑桿",
        caption: "用一根手指沿著觸控式軌跡板的左邊緣或右邊緣滑動，即可調整亮度或音量；沿底部邊緣滑動可在影片中快轉或倒轉。",
        leftLabel: "左邊緣",
        rightLabel: "右邊緣",
        bottomLabel: "底部邊緣",
        actionOff: "關閉",
        actionBrightness: "亮度",
        actionVolume: "音量",
        actionSeek: "影片快轉倒轉",
        widthLabel: "邊緣寬度",
        sensitivityLabel: "靈敏度",
        hapticsLabel: "觸覺回饋",
        reverseLabel: "反轉方向"
    )

    static let zhHK = TrackpadEdgeSliderStrings(
        title: "觸控板邊緣滑桿",
        caption: "用一隻手指沿著觸控板的左邊緣或右邊緣滑動，即可調整亮度或音量；沿底部邊緣滑動可在影片中快進或快退。",
        leftLabel: "左邊緣",
        rightLabel: "右邊緣",
        bottomLabel: "底部邊緣",
        actionOff: "關閉",
        actionBrightness: "亮度",
        actionVolume: "音量",
        actionSeek: "影片快進快退",
        widthLabel: "邊緣寬度",
        sensitivityLabel: "靈敏度",
        hapticsLabel: "觸感回饋",
        reverseLabel: "反轉方向"
    )

    static let uk = TrackpadEdgeSliderStrings(
        title: "Повзунки по краях трекпеда",
        caption: "Проведіть одним пальцем уздовж лівого або правого краю трекпеда, щоб змінити яскравість або гучність, або вздовж нижнього краю, щоб перемотувати відео.",
        leftLabel: "Лівий край",
        rightLabel: "Правий край",
        bottomLabel: "Нижній край",
        actionOff: "Вимкнено",
        actionBrightness: "Яскравість",
        actionVolume: "Гучність",
        actionSeek: "Перемотування відео",
        widthLabel: "Ширина краю",
        sensitivityLabel: "Чутливість",
        hapticsLabel: "Тактильний відгук",
        reverseLabel: "Зворотний напрям"
    )

    static let nl = TrackpadEdgeSliderStrings(
        title: "Schuifregelaars aan de trackpadranden",
        caption: "Schuif met één vinger langs de linker- of rechterrand van het trackpad om de helderheid of het volume te wijzigen, of langs de onderrand om door een video te spoelen.",
        leftLabel: "Linkerrand",
        rightLabel: "Rechterrand",
        bottomLabel: "Onderrand",
        actionOff: "Uit",
        actionBrightness: "Helderheid",
        actionVolume: "Volume",
        actionSeek: "Door video spoelen",
        widthLabel: "Randbreedte",
        sensitivityLabel: "Gevoeligheid",
        hapticsLabel: "Haptische feedback",
        reverseLabel: "Richting omkeren"
    )

    static let cs = TrackpadEdgeSliderStrings(
        title: "Posuvníky na okrajích trackpadu",
        caption: "Posunutím jednoho prstu po levém nebo pravém okraji trackpadu změníte jas nebo hlasitost, po spodním okraji se posouváte ve videu.",
        leftLabel: "Levý okraj",
        rightLabel: "Pravý okraj",
        bottomLabel: "Spodní okraj",
        actionOff: "Vypnuto",
        actionBrightness: "Jas",
        actionVolume: "Hlasitost",
        actionSeek: "Posun ve videu",
        widthLabel: "Šířka okraje",
        sensitivityLabel: "Citlivost",
        hapticsLabel: "Haptická odezva",
        reverseLabel: "Obrátit směr"
    )

    static let ca = TrackpadEdgeSliderStrings(
        title: "Controls lliscants a les vores del trackpad",
        caption: "Fes lliscar un dit per la vora esquerra o dreta del trackpad per canviar la brillantor o el volum, o per la vora inferior per avançar o retrocedir en un vídeo.",
        leftLabel: "Vora esquerra",
        rightLabel: "Vora dreta",
        bottomLabel: "Vora inferior",
        actionOff: "Desactivat",
        actionBrightness: "Brillantor",
        actionVolume: "Volum",
        actionSeek: "Avança o retrocedeix el vídeo",
        widthLabel: "Amplada de la vora",
        sensitivityLabel: "Sensibilitat",
        hapticsLabel: "Resposta hàptica",
        reverseLabel: "Inverteix la direcció"
    )
}
