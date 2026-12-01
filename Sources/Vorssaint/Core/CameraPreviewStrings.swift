// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for the camera preview mirror.
struct CameraPreviewFeatureStrings {
    let pageTitle: String
    let hubDescription: String
    let panelCaption: String
    let openButton: String
    let cameraMenuLabel: String
    let deniedMessage: String
    let noCameraMessage: String
    let permName: String
    let permExplain: String
    let takePhoto: String
    let photosToggle: String
    let photosCaption: String
    let photoSavedFormat: String
    let photoFailed: String
    let photoFileNamePrefix: String
}

extension FeatureStrings {
    static func cameraPreview(_ language: AppLanguage) -> CameraPreviewFeatureStrings {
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
        }
    }
}

extension CameraPreviewFeatureStrings {
    static let enUS = CameraPreviewFeatureStrings(
        pageTitle: "Camera preview",
        hubDescription: "Opens a floating mirror with your camera",
        panelCaption: "Check how you look before a call",
        openButton: "Open preview",
        cameraMenuLabel: "Camera",
        deniedMessage: "Camera access for Vorssaint is turned off in System Settings.",
        noCameraMessage: "No camera detected",
        permName: "Camera",
        permExplain: "Shows your camera only in the preview window, so you can check how you look before a call. A photo is saved only when you take one, and nothing leaves your Mac.",
        takePhoto: "Take photo",
        photosToggle: "Take photos",
        photosCaption: "Shows a round button on the preview that saves a photo to the folder below.",
        photoSavedFormat: "Saved to %@",
        photoFailed: "The photo could not be saved.",
        photoFileNamePrefix: "Photo"
    )

    static let ptBR = CameraPreviewFeatureStrings(
        pageTitle: "Prévia da câmera",
        hubDescription: "Abre um espelho flutuante com a sua câmera",
        panelCaption: "Veja como você está antes de uma chamada",
        openButton: "Abrir prévia",
        cameraMenuLabel: "Câmera",
        deniedMessage: "O acesso à câmera para o Vorssaint está desativado nos Ajustes do Sistema.",
        noCameraMessage: "Nenhuma câmera detectada",
        permName: "Câmera",
        permExplain: "Mostra a sua câmera somente na janela de prévia, para você conferir como está antes de uma chamada. Uma foto só é salva quando você a tira, e nada sai do seu Mac.",
        takePhoto: "Tirar foto",
        photosToggle: "Tirar fotos",
        photosCaption: "Mostra na prévia um botão redondo que salva uma foto na pasta abaixo.",
        photoSavedFormat: "Salva em %@",
        photoFailed: "Não foi possível salvar a foto.",
        photoFileNamePrefix: "Foto"
    )

    static let tr = CameraPreviewFeatureStrings(
        pageTitle: "Kamera önizlemesi",
        hubDescription: "Kameranızı gösteren yüzen bir ayna açar",
        panelCaption: "Aramadan önce nasıl göründüğünüzü kontrol edin",
        openButton: "Önizlemeyi aç",
        cameraMenuLabel: "Kamera",
        deniedMessage: "Vorssaint için kamera erişimi Sistem Ayarları’nda kapalı.",
        noCameraMessage: "Kamera bulunamadı",
        permName: "Kamera",
        permExplain: "Kameranızı yalnızca önizleme penceresinde gösterir; böylece aramadan önce nasıl göründüğünüzü kontrol edebilirsiniz. Fotoğraf yalnızca siz çektiğinizde kaydedilir ve hiçbir şey Mac’inizden çıkmaz.",
        takePhoto: "Fotoğraf çek",
        photosToggle: "Fotoğraf çekme",
        photosCaption: "Önizlemede, aşağıdaki klasöre fotoğraf kaydeden yuvarlak bir düğme gösterir.",
        photoSavedFormat: "Şuraya kaydedildi: %@",
        photoFailed: "Fotoğraf kaydedilemedi.",
        photoFileNamePrefix: "Fotoğraf"
    )

    static let ru = CameraPreviewFeatureStrings(
        pageTitle: "Предпросмотр камеры",
        hubDescription: "Открывает парящее зеркало с изображением с камеры",
        panelCaption: "Проверьте, как вы выглядите, перед звонком",
        openButton: "Открыть предпросмотр",
        cameraMenuLabel: "Камера",
        deniedMessage: "Доступ к камере для Vorssaint отключен в Системных настройках.",
        noCameraMessage: "Камера не обнаружена",
        permName: "Камера",
        permExplain: "Показывает изображение с камеры только в окне предпросмотра, чтобы вы могли проверить, как выглядите перед звонком. Фото сохраняется, только когда вы его делаете, и ничто не покидает ваш Mac.",
        takePhoto: "Сделать фото",
        photosToggle: "Делать фото",
        photosCaption: "Показывает на предпросмотре круглую кнопку, которая сохраняет фото в папку ниже.",
        photoSavedFormat: "Сохранено в %@",
        photoFailed: "Не удалось сохранить фото.",
        photoFileNamePrefix: "Фото"
    )

    static let es = CameraPreviewFeatureStrings(
        pageTitle: "Vista previa de la cámara",
        hubDescription: "Abre un espejo flotante con tu cámara",
        panelCaption: "Mira cómo te ves antes de una llamada",
        openButton: "Abrir vista previa",
        cameraMenuLabel: "Cámara",
        deniedMessage: "El acceso a la cámara para Vorssaint está desactivado en Ajustes del Sistema.",
        noCameraMessage: "No se detectó ninguna cámara",
        permName: "Cámara",
        permExplain: "Muestra tu cámara solo en la ventana de vista previa, para que compruebes cómo te ves antes de una llamada. Solo se guarda una foto cuando la tomas, y nada sale de tu Mac.",
        takePhoto: "Tomar foto",
        photosToggle: "Tomar fotos",
        photosCaption: "Muestra en la vista previa un botón redondo que guarda una foto en la carpeta de abajo.",
        photoSavedFormat: "Guardada en %@",
        photoFailed: "No se pudo guardar la foto.",
        photoFileNamePrefix: "Foto"
    )

    static let sk = CameraPreviewFeatureStrings(
        pageTitle: "Náhľad kamery",
        hubDescription: "Otvorí plávajúce zrkadlo s vašou kamerou",
        panelCaption: "Pred hovorom si skontrolujte, ako vyzeráte",
        openButton: "Otvoriť náhľad",
        cameraMenuLabel: "Kamera",
        deniedMessage: "Prístup ku kamere pre Vorssaint je v Systémových nastaveniach vypnutý.",
        noCameraMessage: "Kamera nebola zistená",
        permName: "Kamera",
        permExplain: "Zobrazuje vašu kameru iba v okne náhľadu, aby ste si pred hovorom mohli skontrolovať, ako vyzeráte. Fotka sa uloží, iba keď ju odfotíte, a nič neopustí váš Mac.",
        takePhoto: "Odfotiť",
        photosToggle: "Fotografovanie",
        photosCaption: "Zobrazí v náhľade okrúhle tlačidlo, ktoré uloží fotku do priečinka nižšie.",
        photoSavedFormat: "Uložené do %@",
        photoFailed: "Fotku sa nepodarilo uložiť.",
        photoFileNamePrefix: "Fotka"
    )

    static let de = CameraPreviewFeatureStrings(
        pageTitle: "Kameravorschau",
        hubDescription: "Öffnet einen schwebenden Spiegel mit deiner Kamera",
        panelCaption: "Prüfe vor einem Anruf, wie du aussiehst",
        openButton: "Vorschau öffnen",
        cameraMenuLabel: "Kamera",
        deniedMessage: "Der Kamerazugriff für Vorssaint ist in den Systemeinstellungen deaktiviert.",
        noCameraMessage: "Keine Kamera gefunden",
        permName: "Kamera",
        permExplain: "Zeigt deine Kamera nur im Vorschaufenster, damit du vor einem Anruf prüfen kannst, wie du aussiehst. Ein Foto wird nur gesichert, wenn du eines aufnimmst, und nichts verlässt deinen Mac.",
        takePhoto: "Foto aufnehmen",
        photosToggle: "Fotos aufnehmen",
        photosCaption: "Zeigt in der Vorschau eine runde Taste, die ein Foto im Ordner unten sichert.",
        photoSavedFormat: "Gesichert in %@",
        photoFailed: "Das Foto konnte nicht gesichert werden.",
        photoFileNamePrefix: "Foto"
    )

    static let fr = CameraPreviewFeatureStrings(
        pageTitle: "Aperçu de la caméra",
        hubDescription: "Ouvre un miroir flottant avec votre caméra",
        panelCaption: "Vérifiez votre apparence avant un appel",
        openButton: "Ouvrir l’aperçu",
        cameraMenuLabel: "Caméra",
        deniedMessage: "L’accès à la caméra pour Vorssaint est désactivé dans Réglages Système.",
        noCameraMessage: "Aucune caméra détectée",
        permName: "Caméra",
        permExplain: "Affiche votre caméra uniquement dans la fenêtre d’aperçu, pour vérifier votre apparence avant un appel. Une photo n’est enregistrée que lorsque vous en prenez une, et rien ne quitte votre Mac.",
        takePhoto: "Prendre une photo",
        photosToggle: "Prendre des photos",
        photosCaption: "Affiche sur l’aperçu un bouton rond qui enregistre une photo dans le dossier ci-dessous.",
        photoSavedFormat: "Enregistrée dans %@",
        photoFailed: "Impossible d’enregistrer la photo.",
        photoFileNamePrefix: "Photo"
    )

    static let it = CameraPreviewFeatureStrings(
        pageTitle: "Anteprima della fotocamera",
        hubDescription: "Apre uno specchio fluttuante con la tua fotocamera",
        panelCaption: "Controlla il tuo aspetto prima di una chiamata",
        openButton: "Apri anteprima",
        cameraMenuLabel: "Fotocamera",
        deniedMessage: "L’accesso alla fotocamera per Vorssaint è disattivato in Impostazioni di Sistema.",
        noCameraMessage: "Nessuna fotocamera rilevata",
        permName: "Fotocamera",
        permExplain: "Mostra la tua fotocamera solo nella finestra di anteprima, così controlli il tuo aspetto prima di una chiamata. Una foto viene salvata solo quando ne scatti una, e nulla lascia il tuo Mac.",
        takePhoto: "Scatta una foto",
        photosToggle: "Scatta foto",
        photosCaption: "Mostra nell’anteprima un pulsante rotondo che salva una foto nella cartella qui sotto.",
        photoSavedFormat: "Salvata in %@",
        photoFailed: "Impossibile salvare la foto.",
        photoFileNamePrefix: "Foto"
    )

    static let ja = CameraPreviewFeatureStrings(
        pageTitle: "カメラプレビュー",
        hubDescription: "カメラを映すフローティングミラーを開きます",
        panelCaption: "通話の前に写り方を確認できます",
        openButton: "プレビューを開く",
        cameraMenuLabel: "カメラ",
        deniedMessage: "システム設定でVorssaintのカメラへのアクセスがオフになっています。",
        noCameraMessage: "カメラが見つかりません",
        permName: "カメラ",
        permExplain: "プレビューウインドウにのみカメラを表示し、通話前に写り方を確認できます。写真は撮影したときだけ保存され、Macの外に出ることはありません。",
        takePhoto: "写真を撮る",
        photosToggle: "写真を撮影",
        photosCaption: "プレビューに丸いボタンを表示し、下のフォルダに写真を保存します。",
        photoSavedFormat: "%@に保存しました",
        photoFailed: "写真を保存できませんでした。",
        photoFileNamePrefix: "写真"
    )

    static let ko = CameraPreviewFeatureStrings(
        pageTitle: "카메라 미리보기",
        hubDescription: "카메라를 비추는 떠 있는 거울을 엽니다",
        panelCaption: "통화 전에 내 모습을 확인하세요",
        openButton: "미리보기 열기",
        cameraMenuLabel: "카메라",
        deniedMessage: "시스템 설정에서 Vorssaint의 카메라 접근이 꺼져 있습니다.",
        noCameraMessage: "카메라를 찾을 수 없습니다",
        permName: "카메라",
        permExplain: "미리보기 윈도우에만 카메라를 표시하여 통화 전에 모습을 확인할 수 있습니다. 사진은 직접 찍을 때만 저장되며 Mac 밖으로 나가지 않습니다.",
        takePhoto: "사진 찍기",
        photosToggle: "사진 촬영",
        photosCaption: "미리보기에 아래 폴더로 사진을 저장하는 둥근 버튼을 표시합니다.",
        photoSavedFormat: "%@에 저장했습니다",
        photoFailed: "사진을 저장할 수 없습니다.",
        photoFileNamePrefix: "사진"
    )

    static let zhHans = CameraPreviewFeatureStrings(
        pageTitle: "相机预览",
        hubDescription: "打开一面显示相机画面的浮动镜子",
        panelCaption: "通话前看看自己的状态",
        openButton: "打开预览",
        cameraMenuLabel: "相机",
        deniedMessage: "Vorssaint 的相机访问权限已在系统设置中关闭。",
        noCameraMessage: "未检测到相机",
        permName: "相机",
        permExplain: "仅在预览窗口中显示相机画面，方便你在通话前查看自己的状态。只有你拍照时才会存储照片，任何内容都不会离开你的 Mac。",
        takePhoto: "拍照",
        photosToggle: "允许拍照",
        photosCaption: "在预览上显示一个圆形按钮，用于将照片存储到下方的文件夹。",
        photoSavedFormat: "已存储到 %@",
        photoFailed: "无法存储照片。",
        photoFileNamePrefix: "照片"
    )

    static let zhTW = CameraPreviewFeatureStrings(
        pageTitle: "相機預覽",
        hubDescription: "打開一面顯示相機畫面的浮動鏡子",
        panelCaption: "通話前看看自己的狀態",
        openButton: "打開預覽",
        cameraMenuLabel: "相機",
        deniedMessage: "Vorssaint 的相機取用權限已在系統設定中關閉。",
        noCameraMessage: "未偵測到相機",
        permName: "相機",
        permExplain: "只在預覽視窗中顯示相機畫面，讓你在通話前確認自己的狀態。只有你拍照時才會儲存照片，任何內容都不會離開你的 Mac。",
        takePhoto: "拍照",
        photosToggle: "允許拍照",
        photosCaption: "在預覽上顯示圓形按鈕，用來將照片儲存到下方的資料夾。",
        photoSavedFormat: "已儲存到 %@",
        photoFailed: "無法儲存照片。",
        photoFileNamePrefix: "照片"
    )

    static let zhHK = CameraPreviewFeatureStrings(
        pageTitle: "相機預覽",
        hubDescription: "打開一面顯示相機畫面的浮動鏡子",
        panelCaption: "通話前看看自己的狀態",
        openButton: "打開預覽",
        cameraMenuLabel: "相機",
        deniedMessage: "Vorssaint 的相機取用權限已在系統設定中關閉。",
        noCameraMessage: "未偵測到相機",
        permName: "相機",
        permExplain: "只在預覽視窗中顯示相機畫面，讓你在通話前確認自己的狀態。只有你拍照時才會儲存相片，任何內容都不會離開你的 Mac。",
        takePhoto: "拍照",
        photosToggle: "允許拍照",
        photosCaption: "在預覽上顯示圓形按鈕，用來將相片儲存到下方的資料夾。",
        photoSavedFormat: "已儲存到 %@",
        photoFailed: "無法儲存相片。",
        photoFileNamePrefix: "相片"
    )
    static let uk = CameraPreviewFeatureStrings(
        pageTitle: "Попередній перегляд камери",
        hubDescription: "Відкриває плаваюче дзеркало з вашою камерою",
        panelCaption: "Перевірте, як ви виглядаєте перед дзвінком",
        openButton: "Відкрити попередній перегляд",
        cameraMenuLabel: "Камера",
        deniedMessage: "Доступ до камери для Vorssaint вимкнено в Системних параметрах.",
        noCameraMessage: "Камеру не виявлено",
        permName: "Камера",
        permExplain: "Показує вашу камеру лише у вікні попереднього перегляду, щоб ви могли перевірити, як виглядаєте перед дзвінком. Фото зберігається, лише коли ви його робите, і ніщо не залишає ваш Mac.",
        takePhoto: "Зробити фото",
        photosToggle: "Робити фото",
        photosCaption: "Показує на попередньому перегляді круглу кнопку, яка зберігає фото в теку нижче.",
        photoSavedFormat: "Збережено в %@",
        photoFailed: "Не вдалося зберегти фото.",
        photoFileNamePrefix: "Фото"
    )
}
