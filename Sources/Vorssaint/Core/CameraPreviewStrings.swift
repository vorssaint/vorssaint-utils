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
    let micActivity: String
    let micActivityHint: String
}

extension FeatureStrings {
    static func cameraPreview(_ language: AppLanguage) -> CameraPreviewFeatureStrings {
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
        permExplain: "Shows your camera only in the preview window, so you can check how you look before a call. Nothing is recorded or leaves your Mac.",
        micActivity: "Show microphone activity",
        micActivityHint: "The border turns blue while your microphone picks up sound. It listens only while the mirror is open, and nothing is recorded."
    )

    static let nl = CameraPreviewFeatureStrings(
        pageTitle: "Cameravoorvertoning",
        hubDescription: "Opent een zwevende spiegel met je camerabeeld",
        panelCaption: "Bekijk hoe je eruitziet vóór een gesprek",
        openButton: "Open voorvertoning",
        cameraMenuLabel: "Camera",
        deniedMessage: "Cameratoegang voor Vorssaint is uitgeschakeld in Systeeminstellingen.",
        noCameraMessage: "Geen camera gevonden",
        permName: "Camera",
        permExplain: "Toont je camera alleen in het voorvertoningsvenster, zodat je vóór een gesprek kunt zien hoe je eruitziet. Er wordt niets opgenomen en niets verlaat je Mac.",
        micActivity: "Toon microfoonactiviteit",
        micActivityHint: "De rand wordt blauw zolang je microfoon geluid opvangt. Er wordt alleen geluisterd als de spiegel open is en er wordt niets opgenomen."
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
        permExplain: "Mostra a sua câmera somente na janela de prévia, para você conferir como está antes de uma chamada. Nada é gravado nem sai do seu Mac.",
        micActivity: "Mostrar atividade do microfone",
        micActivityHint: "A borda fica azul enquanto o microfone capta som. Ele só escuta com o espelho aberto, e nada é gravado."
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
        permExplain: "Kameranızı yalnızca önizleme penceresinde gösterir; böylece aramadan önce nasıl göründüğünüzü kontrol edebilirsiniz. Hiçbir şey kaydedilmez ve Mac’inizden çıkmaz.",
        micActivity: "Mikrofon etkinliğini göster",
        micActivityHint: "Mikrofon ses algıladığında kenarlık maviye döner. Yalnızca ayna açıkken dinler ve hiçbir şey kaydedilmez."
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
        permExplain: "Показывает изображение с камеры только в окне предпросмотра, чтобы вы могли проверить, как выглядите перед звонком. Ничего не записывается и не покидает ваш Mac.",
        micActivity: "Показывать активность микрофона",
        micActivityHint: "Рамка становится синей, когда микрофон улавливает звук. Он слушает, только пока открыто зеркало, и ничего не записывается."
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
        permExplain: "Muestra tu cámara solo en la ventana de vista previa, para que compruebes cómo te ves antes de una llamada. No se graba nada y nada sale de tu Mac.",
        micActivity: "Mostrar actividad del micrófono",
        micActivityHint: "El borde se vuelve azul mientras el micrófono capta sonido. Solo escucha con el espejo abierto y no se graba nada."
    )

    static let ca = CameraPreviewFeatureStrings(
        // “Previsualització de la càmera” is cut off in the sidebar, even at its widest.
        pageTitle: "Vista de la càmera",
        hubDescription: "Obre un mirall flotant amb la càmera",
        panelCaption: "Comprova com et veus abans d’una trucada",
        openButton: "Obre la previsualització",
        cameraMenuLabel: "Càmera",
        deniedMessage: "L’accés a la càmera per al Vorssaint està desactivat a l’app Configuració del Sistema.",
        noCameraMessage: "No s’ha detectat cap càmera",
        permName: "Càmera",
        permExplain: "Mostra la càmera només a la finestra de previsualització perquè puguis comprovar com et veus abans d’una trucada. No es grava res ni surt res del Mac.",
        micActivity: "Mostra l’activitat del micròfon",
        micActivityHint: "La vora es torna blava mentre el micròfon capta so. Només escolta mentre el mirall és obert i no es grava res."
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
        permExplain: "Zobrazuje vašu kameru iba v okne náhľadu, aby ste si pred hovorom mohli skontrolovať, ako vyzeráte. Nič sa nenahráva ani neopúšťa váš Mac.",
        micActivity: "Zobraziť aktivitu mikrofónu",
        micActivityHint: "Okraj zmodrie, keď mikrofón zachytí zvuk. Počúva len pri otvorenom zrkadle a nič sa nenahráva."
    )

    static let cs = CameraPreviewFeatureStrings(
        pageTitle: "Náhled kamery",
        hubDescription: "Otevře plovoucí zrcadlo s vaší kamerou",
        panelCaption: "Před hovorem si zkontrolujte, jak vypadáte",
        openButton: "Otevřít náhled",
        cameraMenuLabel: "Kamera",
        deniedMessage: "Přístup ke kameře pro Vorssaint je v Nastavení systému vypnutý.",
        noCameraMessage: "Kamera nebyla zjištěna",
        permName: "Kamera",
        permExplain: "Zobrazuje vaši kameru pouze v okně náhledu, abyste si před hovorem mohli zkontrolovat, jak vypadáte. Nic se nenahrává ani neopouští váš Mac.",
        micActivity: "Zobrazit aktivitu mikrofonu",
        micActivityHint: "Okraj zmodrá, když mikrofon zachytí zvuk. Poslouchá jen při otevřeném zrcadle a nic se nenahrává."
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
        permExplain: "Zeigt deine Kamera nur im Vorschaufenster, damit du vor einem Anruf prüfen kannst, wie du aussiehst. Nichts wird aufgezeichnet und nichts verlässt deinen Mac.",
        micActivity: "Mikrofonaktivität anzeigen",
        micActivityHint: "Der Rand wird blau, solange dein Mikrofon Ton erfasst. Es hört nur zu, solange der Spiegel offen ist, und nichts wird aufgezeichnet."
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
        permExplain: "Affiche votre caméra uniquement dans la fenêtre d’aperçu, pour vérifier votre apparence avant un appel. Rien n’est enregistré et rien ne quitte votre Mac.",
        micActivity: "Afficher l’activité du micro",
        micActivityHint: "Le contour devient bleu quand votre micro capte du son. Il n’écoute que lorsque le miroir est ouvert, et rien n’est enregistré."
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
        permExplain: "Mostra la tua fotocamera solo nella finestra di anteprima, così controlli il tuo aspetto prima di una chiamata. Nulla viene registrato e nulla lascia il tuo Mac.",
        micActivity: "Mostra attività del microfono",
        micActivityHint: "Il bordo diventa blu quando il microfono capta un suono. Ascolta solo mentre lo specchio è aperto e non registra nulla."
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
        permExplain: "プレビューウインドウにのみカメラを表示し、通話前に写り方を確認できます。録画されることはなく、Macの外に出ることもありません。",
        micActivity: "マイクの動作を表示",
        micActivityHint: "マイクが音を拾っている間、枠が青くなります。ミラーを開いている間だけ聞き取り、何も録音しません。"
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
        permExplain: "미리보기 윈도우에만 카메라를 표시하여 통화 전에 모습을 확인할 수 있습니다. 아무것도 녹화되지 않으며 Mac 밖으로 나가지 않습니다.",
        micActivity: "마이크 활동 표시",
        micActivityHint: "마이크가 소리를 감지하는 동안 테두리가 파란색으로 바뀝니다. 거울이 열려 있을 때만 듣고, 아무것도 녹음하지 않습니다."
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
        permExplain: "仅在预览窗口中显示相机画面，方便你在通话前查看自己的状态。不会录制任何内容，也不会离开你的 Mac。",
        micActivity: "显示麦克风活动",
        micActivityHint: "麦克风收到声音时，边框会变成蓝色。仅在镜子打开时监听，不会录制任何内容。"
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
        permExplain: "只在預覽視窗中顯示相機畫面，讓你在通話前確認自己的狀態。不會錄製任何內容，也不會離開你的 Mac。",
        micActivity: "顯示麥克風活動",
        micActivityHint: "麥克風收到聲音時，邊框會變成藍色。只在鏡子開啟時監聽，不會錄製任何內容。"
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
        permExplain: "只在預覽視窗中顯示相機畫面，讓你在通話前確認自己的狀態。不會錄製任何內容，也不會離開你的 Mac。",
        micActivity: "顯示咪高風活動",
        micActivityHint: "咪高風收到聲音時，邊框會變成藍色。只在鏡子開啟時監聽，不會錄製任何內容。"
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
        permExplain: "Показує вашу камеру лише у вікні попереднього перегляду, щоб ви могли перевірити, як виглядаєте перед дзвінком. Нічого не записується та не залишає ваш Mac.",
        micActivity: "Показувати активність мікрофона",
        micActivityHint: "Рамка стає синьою, коли мікрофон вловлює звук. Він слухає лише поки відкрите дзеркало, і нічого не записується."
    )
}
