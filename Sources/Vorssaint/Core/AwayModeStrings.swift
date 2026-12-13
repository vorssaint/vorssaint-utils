// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AwayModeStrings {
    let title: String
    let caption: String
    let graceTitle: String
    let secondsFormat: String
    let lockNote: String
    let noTouchIDNote: String
    let turnOffReason: String
    let episodeReason: String
    let panelButton: String
    let panelCountdownFormat: String
    let notificationTitle: String
    let notificationBody: String
    let cameraOffNote: String
    let screenRecordingOffNote: String
    let retentionTitle: String
    let retentionNever: String
    let retentionDayOne: String
    let retentionDayFew: String
    let retentionDayMany: String

    /// The picker label for a retention choice, 0 meaning never. The day count
    /// agrees with its noun by the language's own rule.
    func retentionLabel(days: Int, agreement: CountAgreement) -> String {
        guard days > 0 else { return retentionNever }
        let format: String
        switch agreement {
        case .oneAndMany:
            format = days == 1 ? retentionDayOne : retentionDayMany
        case .byWholeNumber:
            format = days == 1 ? retentionDayOne : (2...4).contains(days) ? retentionDayFew : retentionDayMany
        case .byLastDigits:
            if (11...14).contains(days % 100) { format = retentionDayMany }
            else {
                switch days % 10 {
                case 1: format = retentionDayOne
                case 2, 3, 4: format = retentionDayFew
                default: format = retentionDayMany
                }
            }
        }
        return String(format: format, days)
    }
}

extension FeatureStrings {
    static func awayMode(_ language: AppLanguage) -> AwayModeStrings {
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

extension AwayModeStrings {
    static let enUS = AwayModeStrings(
        title: "Away mode",
        caption: "When the lid opens, takes a photo and records the screen. Turn it off with Touch ID within the countdown or the Mac locks.",
        graceTitle: "Time to confirm",
        secondsFormat: "%d s",
        lockNote: "The lock only protects the Mac if macOS asks for the password immediately. Check Lock Screen in System Settings.",
        noTouchIDNote: "Away mode needs a Mac with Touch ID and at least one enrolled fingerprint.",
        turnOffReason: "Turn off Away mode",
        episodeReason: "Confirm it is you to stop Away mode",
        panelButton: "Turn off with Touch ID",
        panelCountdownFormat: "Locks in %d s",
        notificationTitle: "Away mode captured activity",
        notificationBody: "The lid was opened while you were away. Click to see the photos and the screen recording.",
        cameraOffNote: "Camera access is off, so no photos are taken.",
        screenRecordingOffNote: "Screen Recording is off, so the screen is not recorded.",
        retentionTitle: "Delete captures after",
        retentionNever: "Never delete",
        retentionDayOne: "%d day",
        retentionDayFew: "%d days",
        retentionDayMany: "%d days"
    )

    static let ptBR = AwayModeStrings(
        title: "Modo ausente",
        caption: "Quando a tampa abre, tira uma foto e grava a tela. Desative com Touch ID durante a contagem ou o Mac bloqueia.",
        graceTitle: "Tempo para confirmar",
        secondsFormat: "%d s",
        lockNote: "O bloqueio só protege o Mac se o macOS pedir a senha imediatamente. Confira Tela Bloqueada nos Ajustes do Sistema.",
        noTouchIDNote: "O modo ausente precisa de um Mac com Touch ID e pelo menos uma digital cadastrada.",
        turnOffReason: "Desativar o modo ausente",
        episodeReason: "Confirme que é você para interromper o modo ausente",
        panelButton: "Desativar com Touch ID",
        panelCountdownFormat: "Bloqueia em %d s",
        notificationTitle: "O modo ausente registrou atividade",
        notificationBody: "A tampa foi aberta enquanto você estava fora. Clique para ver as fotos e a gravação da tela.",
        cameraOffNote: "O acesso à câmera está desativado, então nenhuma foto é tirada.",
        screenRecordingOffNote: "A Gravação de Tela está desativada, então a tela não é gravada.",
        retentionTitle: "Excluir capturas após",
        retentionNever: "Nunca excluir",
        retentionDayOne: "%d dia",
        retentionDayFew: "%d dias",
        retentionDayMany: "%d dias"
    )

    static let tr = AwayModeStrings(
        title: "Uzakta modu",
        caption: "Kapak açıldığında fotoğraf çeker ve ekranı kaydeder. Geri sayım bitmeden Touch ID ile kapatın, yoksa Mac kilitlenir.",
        graceTitle: "Onay süresi",
        secondsFormat: "%d sn",
        lockNote: "Kilit, yalnızca macOS parolayı hemen istiyorsa Mac’i korur. Sistem Ayarları’nda Kilit Ekranı bölümüne bakın.",
        noTouchIDNote: "Uzakta modu için Touch ID’li bir Mac ve en az bir kayıtlı parmak izi gerekir.",
        turnOffReason: "Uzakta modunu kapat",
        episodeReason: "Uzakta modunu durdurmak için kimliğinizi doğrulayın",
        panelButton: "Touch ID ile kapat",
        panelCountdownFormat: "%d sn sonra kilitlenir",
        notificationTitle: "Uzakta modu etkinlik yakaladı",
        notificationBody: "Siz yokken kapak açıldı. Fotoğrafları ve ekran kaydını görmek için tıklayın.",
        cameraOffNote: "Kamera erişimi kapalı, bu yüzden fotoğraf çekilmez.",
        screenRecordingOffNote: "Ekran Kaydı kapalı, bu yüzden ekran kaydedilmez.",
        retentionTitle: "Kayıtları şu süre sonra sil",
        retentionNever: "Asla silme",
        retentionDayOne: "%d gün",
        retentionDayFew: "%d gün",
        retentionDayMany: "%d gün"
    )

    static let ru = AwayModeStrings(
        title: "Режим отсутствия",
        caption: "При открытии крышки делает снимок и записывает экран. Отключите его по Touch ID до конца обратного отсчёта, иначе Mac заблокируется.",
        graceTitle: "Время на подтверждение",
        secondsFormat: "%d с",
        lockNote: "Блокировка защищает Mac, только если macOS сразу запрашивает пароль. Проверьте раздел Экран блокировки в Системных настройках.",
        noTouchIDNote: "Режиму отсутствия нужен Mac с Touch ID и хотя бы одним сохранённым отпечатком.",
        turnOffReason: "Отключить режим отсутствия",
        episodeReason: "Подтвердите, что это вы, чтобы остановить режим отсутствия",
        panelButton: "Отключить по Touch ID",
        panelCountdownFormat: "Блокировка через %d с",
        notificationTitle: "Режим отсутствия зафиксировал активность",
        notificationBody: "Крышку открыли, пока вас не было. Нажмите, чтобы посмотреть снимки и запись экрана.",
        cameraOffNote: "Доступ к камере выключен, поэтому снимки не делаются.",
        screenRecordingOffNote: "Запись экрана выключена, поэтому экран не записывается.",
        retentionTitle: "Удалять записи через",
        retentionNever: "Никогда не удалять",
        retentionDayOne: "%d день",
        retentionDayFew: "%d дня",
        retentionDayMany: "%d дней"
    )

    static let es = AwayModeStrings(
        title: "Modo ausente",
        caption: "Al abrir la tapa, hace una foto y graba la pantalla. Desactívalo con Touch ID durante la cuenta atrás o el Mac se bloquea.",
        graceTitle: "Tiempo para confirmar",
        secondsFormat: "%d s",
        lockNote: "El bloqueo solo protege el Mac si macOS pide la contraseña de inmediato. Revisa Pantalla bloqueada en Ajustes del Sistema.",
        noTouchIDNote: "El modo ausente necesita un Mac con Touch ID y al menos una huella registrada.",
        turnOffReason: "Desactivar el modo ausente",
        episodeReason: "Confirma que eres tú para detener el modo ausente",
        panelButton: "Desactivar con Touch ID",
        panelCountdownFormat: "Se bloquea en %d s",
        notificationTitle: "El modo ausente registró actividad",
        notificationBody: "Se abrió la tapa mientras estabas fuera. Haz clic para ver las fotos y la grabación de pantalla.",
        cameraOffNote: "El acceso a la cámara está desactivado, así que no se hacen fotos.",
        screenRecordingOffNote: "La grabación de pantalla está desactivada, así que no se graba la pantalla.",
        retentionTitle: "Eliminar capturas tras",
        retentionNever: "No eliminar nunca",
        retentionDayOne: "%d día",
        retentionDayFew: "%d días",
        retentionDayMany: "%d días"
    )

    static let sk = AwayModeStrings(
        title: "Režim neprítomnosti",
        caption: "Pri otvorení krytu urobí fotografiu a nahrá obrazovku. Vypnite ho cez Touch ID počas odpočítavania, inak sa Mac zamkne.",
        graceTitle: "Čas na potvrdenie",
        secondsFormat: "%d s",
        lockNote: "Zámok chráni Mac, len ak macOS okamžite vyžaduje heslo. Skontrolujte Zamknutú obrazovku v Nastaveniach systému.",
        noTouchIDNote: "Režim neprítomnosti vyžaduje Mac s Touch ID a aspoň jeden uložený odtlačok prsta.",
        turnOffReason: "Vypnúť režim neprítomnosti",
        episodeReason: "Potvrďte, že ste to vy, a zastavte režim neprítomnosti",
        panelButton: "Vypnúť cez Touch ID",
        panelCountdownFormat: "Zamkne sa o %d s",
        notificationTitle: "Režim neprítomnosti zachytil aktivitu",
        notificationBody: "Kryt sa otvoril, keď ste boli preč. Kliknutím zobrazíte fotografie a záznam obrazovky.",
        cameraOffNote: "Prístup ku kamere je vypnutý, preto sa nerobia fotografie.",
        screenRecordingOffNote: "Nahrávanie obrazovky je vypnuté, preto sa obrazovka nenahráva.",
        retentionTitle: "Odstrániť zábery po",
        retentionNever: "Nikdy neodstraňovať",
        retentionDayOne: "%d deň",
        retentionDayFew: "%d dni",
        retentionDayMany: "%d dní"
    )

    static let de = AwayModeStrings(
        title: "Abwesenheitsmodus",
        caption: "Beim Öffnen des Deckels wird ein Foto gemacht und der Bildschirm aufgezeichnet. Mit Touch ID während des Countdowns ausschalten, sonst sperrt sich der Mac.",
        graceTitle: "Zeit zur Bestätigung",
        secondsFormat: "%d s",
        lockNote: "Die Sperre schützt den Mac nur, wenn macOS sofort nach dem Passwort fragt. Prüfe Bildschirm sperren in den Systemeinstellungen.",
        noTouchIDNote: "Der Abwesenheitsmodus benötigt einen Mac mit Touch ID und mindestens einem eingerichteten Fingerabdruck.",
        turnOffReason: "Abwesenheitsmodus ausschalten",
        episodeReason: "Bestätige, dass du es bist, um den Abwesenheitsmodus zu beenden",
        panelButton: "Mit Touch ID ausschalten",
        panelCountdownFormat: "Sperre in %d s",
        notificationTitle: "Der Abwesenheitsmodus hat Aktivität erfasst",
        notificationBody: "Der Deckel wurde geöffnet, während du weg warst. Klicke, um die Fotos und die Bildschirmaufnahme zu sehen.",
        cameraOffNote: "Der Kamerazugriff ist aus, daher werden keine Fotos gemacht.",
        screenRecordingOffNote: "Die Bildschirmaufnahme ist aus, daher wird der Bildschirm nicht aufgezeichnet.",
        retentionTitle: "Aufnahmen löschen nach",
        retentionNever: "Nie löschen",
        retentionDayOne: "%d Tag",
        retentionDayFew: "%d Tage",
        retentionDayMany: "%d Tage"
    )

    static let fr = AwayModeStrings(
        title: "Mode absence",
        caption: "À l’ouverture du capot, prend une photo et enregistre l’écran. Désactivez-le avec Touch ID pendant le compte à rebours, sinon le Mac se verrouille.",
        graceTitle: "Délai de confirmation",
        secondsFormat: "%d s",
        lockNote: "Le verrouillage ne protège le Mac que si macOS demande le mot de passe immédiatement. Vérifiez Écran verrouillé dans Réglages Système.",
        noTouchIDNote: "Le mode absence nécessite un Mac avec Touch ID et au moins une empreinte enregistrée.",
        turnOffReason: "Désactiver le mode absence",
        episodeReason: "Confirmez que c’est vous pour arrêter le mode absence",
        panelButton: "Désactiver avec Touch ID",
        panelCountdownFormat: "Verrouillage dans %d s",
        notificationTitle: "Le mode absence a capturé une activité",
        notificationBody: "Le capot a été ouvert pendant votre absence. Cliquez pour voir les photos et l’enregistrement de l’écran.",
        cameraOffNote: "L’accès à la caméra est désactivé, aucune photo n’est donc prise.",
        screenRecordingOffNote: "L’enregistrement de l’écran est désactivé, l’écran n’est donc pas enregistré.",
        retentionTitle: "Supprimer les captures après",
        retentionNever: "Ne jamais supprimer",
        retentionDayOne: "%d jour",
        retentionDayFew: "%d jours",
        retentionDayMany: "%d jours"
    )

    static let it = AwayModeStrings(
        title: "Modalità assenza",
        caption: "Quando il coperchio si apre, scatta una foto e registra lo schermo. Disattivala con Touch ID durante il conto alla rovescia, altrimenti il Mac si blocca.",
        graceTitle: "Tempo per confermare",
        secondsFormat: "%d s",
        lockNote: "Il blocco protegge il Mac solo se macOS richiede subito la password. Controlla Schermata di blocco in Impostazioni di Sistema.",
        noTouchIDNote: "La modalità assenza richiede un Mac con Touch ID e almeno un’impronta registrata.",
        turnOffReason: "Disattiva la modalità assenza",
        episodeReason: "Conferma che sei tu per fermare la modalità assenza",
        panelButton: "Disattiva con Touch ID",
        panelCountdownFormat: "Si blocca tra %d s",
        notificationTitle: "La modalità assenza ha rilevato attività",
        notificationBody: "Il coperchio è stato aperto mentre eri via. Fai clic per vedere le foto e la registrazione dello schermo.",
        cameraOffNote: "L’accesso alla fotocamera è disattivato, quindi non vengono scattate foto.",
        screenRecordingOffNote: "La registrazione dello schermo è disattivata, quindi lo schermo non viene registrato.",
        retentionTitle: "Elimina le acquisizioni dopo",
        retentionNever: "Non eliminare mai",
        retentionDayOne: "%d giorno",
        retentionDayFew: "%d giorni",
        retentionDayMany: "%d giorni"
    )

    static let ja = AwayModeStrings(
        title: "不在モード",
        caption: "蓋が開くと、写真を撮影して画面を録画します。カウントダウン中にTouch IDでオフにしないと、Macがロックされます。",
        graceTitle: "確認までの時間",
        secondsFormat: "%d秒",
        lockNote: "macOSがすぐにパスワードを求める設定の場合にのみ、ロックでMacを保護できます。システム設定のロック画面を確認してください。",
        noTouchIDNote: "不在モードには、Touch IDを搭載し、指紋が1つ以上登録されたMacが必要です。",
        turnOffReason: "不在モードをオフにする",
        episodeReason: "不在モードを停止するには本人確認をしてください",
        panelButton: "Touch IDでオフにする",
        panelCountdownFormat: "%d秒後にロック",
        notificationTitle: "不在モードがアクティビティを記録しました",
        notificationBody: "不在中に蓋が開けられました。クリックすると写真と画面録画を確認できます。",
        cameraOffNote: "カメラへのアクセスがオフのため、写真は撮影されません。",
        screenRecordingOffNote: "画面収録がオフのため、画面は録画されません。",
        retentionTitle: "キャプチャを削除するまでの期間",
        retentionNever: "削除しない",
        retentionDayOne: "%d日",
        retentionDayFew: "%d日",
        retentionDayMany: "%d日"
    )

    static let ko = AwayModeStrings(
        title: "자리 비움 모드",
        caption: "덮개가 열리면 사진을 찍고 화면을 녹화합니다. 카운트다운 안에 Touch ID로 끄지 않으면 Mac이 잠깁니다.",
        graceTitle: "확인 시간",
        secondsFormat: "%d초",
        lockNote: "macOS가 즉시 암호를 요구할 때만 잠금이 Mac을 보호합니다. 시스템 설정의 잠금 화면을 확인하세요.",
        noTouchIDNote: "자리 비움 모드에는 Touch ID가 있는 Mac과 등록된 지문이 하나 이상 필요합니다.",
        turnOffReason: "자리 비움 모드 끄기",
        episodeReason: "자리 비움 모드를 중지하려면 본인임을 확인하세요",
        panelButton: "Touch ID로 끄기",
        panelCountdownFormat: "%d초 후 잠금",
        notificationTitle: "자리 비움 모드가 활동을 기록했습니다",
        notificationBody: "자리를 비운 동안 덮개가 열렸습니다. 클릭하여 사진과 화면 녹화를 확인하세요.",
        cameraOffNote: "카메라 접근이 꺼져 있어 사진을 찍지 않습니다.",
        screenRecordingOffNote: "화면 기록이 꺼져 있어 화면을 녹화하지 않습니다.",
        retentionTitle: "캡처 삭제 기간",
        retentionNever: "삭제 안 함",
        retentionDayOne: "%d일",
        retentionDayFew: "%d일",
        retentionDayMany: "%d일"
    )

    static let zhHans = AwayModeStrings(
        title: "离开模式",
        caption: "掀开屏幕时，会拍摄照片并录制屏幕。请在倒计时结束前用 Touch ID 关闭，否则 Mac 会锁定。",
        graceTitle: "确认时间",
        secondsFormat: "%d 秒",
        lockNote: "只有当 macOS 要求立即输入密码时，锁定才能保护 Mac。请在系统设置中检查锁定屏幕。",
        noTouchIDNote: "离开模式需要带 Touch ID 且至少录入了一枚指纹的 Mac。",
        turnOffReason: "关闭离开模式",
        episodeReason: "请验证身份以停止离开模式",
        panelButton: "用 Touch ID 关闭",
        panelCountdownFormat: "%d 秒后锁定",
        notificationTitle: "离开模式记录到了活动",
        notificationBody: "你离开期间屏幕被掀开过。点按即可查看照片和屏幕录制。",
        cameraOffNote: "摄像头访问已关闭，因此不会拍照。",
        screenRecordingOffNote: "屏幕录制已关闭，因此不会录制屏幕。",
        retentionTitle: "删除捕获内容的时间",
        retentionNever: "从不删除",
        retentionDayOne: "%d 天",
        retentionDayFew: "%d 天",
        retentionDayMany: "%d 天"
    )

    static let zhTW = AwayModeStrings(
        title: "離開模式",
        caption: "掀開上蓋時，會拍攝照片並錄製螢幕。請在倒數結束前使用 Touch ID 關閉，否則 Mac 會鎖定。",
        graceTitle: "確認時間",
        secondsFormat: "%d 秒",
        lockNote: "只有在 macOS 要求立即輸入密碼時，鎖定才能保護 Mac。請在系統設定中檢查鎖定畫面。",
        noTouchIDNote: "離開模式需要配備 Touch ID 且至少已設定一個指紋的 Mac。",
        turnOffReason: "關閉離開模式",
        episodeReason: "請驗證身分以停止離開模式",
        panelButton: "使用 Touch ID 關閉",
        panelCountdownFormat: "%d 秒後鎖定",
        notificationTitle: "離開模式記錄到活動",
        notificationBody: "你不在時上蓋被掀開過。按一下即可查看照片與螢幕錄影。",
        cameraOffNote: "相機存取已關閉，因此不會拍照。",
        screenRecordingOffNote: "螢幕錄製已關閉，因此不會錄製螢幕。",
        retentionTitle: "刪除擷取內容的時間",
        retentionNever: "永不刪除",
        retentionDayOne: "%d 天",
        retentionDayFew: "%d 天",
        retentionDayMany: "%d 天"
    )

    static let zhHK = AwayModeStrings(
        title: "離開模式",
        caption: "掀開機蓋時，會拍攝相片並錄製螢幕。請在倒數結束前使用 Touch ID 關閉，否則 Mac 會鎖定。",
        graceTitle: "確認時間",
        secondsFormat: "%d 秒",
        lockNote: "只有在 macOS 要求立即輸入密碼時，鎖定才能保護 Mac。請在系統設定中檢查鎖定畫面。",
        noTouchIDNote: "離開模式需要配備 Touch ID 並已登記至少一個指紋的 Mac。",
        turnOffReason: "關閉離開模式",
        episodeReason: "請驗證身分以停止離開模式",
        panelButton: "使用 Touch ID 關閉",
        panelCountdownFormat: "%d 秒後鎖定",
        notificationTitle: "離開模式已記錄活動",
        notificationBody: "你不在時機蓋曾被打開。按一下即可查看相片和螢幕錄影。",
        cameraOffNote: "相機取用權限已關閉，因此不會拍攝相片。",
        screenRecordingOffNote: "螢幕錄製已關閉，因此不會錄製螢幕。",
        retentionTitle: "刪除擷取內容的時間",
        retentionNever: "永不刪除",
        retentionDayOne: "%d 天",
        retentionDayFew: "%d 天",
        retentionDayMany: "%d 天"
    )

    static let uk = AwayModeStrings(
        title: "Режим відсутності",
        caption: "Коли кришку відкрито, робить знімок і записує екран. Вимкніть його через Touch ID до завершення відліку, інакше Mac заблокується.",
        graceTitle: "Час на підтвердження",
        secondsFormat: "%d с",
        lockNote: "Блокування захищає Mac лише тоді, коли macOS одразу вимагає пароль. Перевірте розділ Заблокований екран у Системних параметрах.",
        noTouchIDNote: "Для режиму відсутності потрібен Mac із Touch ID і щонайменше одним збереженим відбитком.",
        turnOffReason: "Вимкнути режим відсутності",
        episodeReason: "Підтвердьте, що це ви, щоб зупинити режим відсутності",
        panelButton: "Вимкнути через Touch ID",
        panelCountdownFormat: "Блокування через %d с",
        notificationTitle: "Режим відсутності зафіксував активність",
        notificationBody: "Кришку відкрили, поки вас не було. Натисніть, щоб побачити знімки та запис екрана.",
        cameraOffNote: "Доступ до камери вимкнено, тому знімки не робляться.",
        screenRecordingOffNote: "Запис екрана вимкнено, тому екран не записується.",
        retentionTitle: "Видаляти записи через",
        retentionNever: "Ніколи не видаляти",
        retentionDayOne: "%d день",
        retentionDayFew: "%d дні",
        retentionDayMany: "%d днів"
    )
}
