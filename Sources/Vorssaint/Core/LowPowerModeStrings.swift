// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the Low Power Mode feature. Same contract as the other
/// FeatureStrings structs: memberwise init with labeled arguments in
/// declaration order, one static per language, all in this file.
struct LowPowerModeStrings {
    let pageTitle: String
    let hubDescription: String
    let stateCaptionOn: String
    let stateCaptionOff: String
    let toggleCaption: String
    let autoEnable: String
    let autoEnableCaption: String
    let triggerLabel: String
    let triggerUnplug: String
    let triggerPlugIn: String
    let triggerBoth: String
    let permissionTitle: String
    let permissionGranted: String
    let permissionMissing: String
    let permissionAllow: String
    let permissionRemove: String
    let hudOn: String
    let hudOff: String
    let hudFailed: String
    let adminPromptInstall: String
    let adminPromptRemove: String
}

extension FeatureStrings {
    static func lowPowerMode(_ language: AppLanguage) -> LowPowerModeStrings {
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

extension LowPowerModeStrings {
    static let enUS = LowPowerModeStrings(
        pageTitle: "Low Power Mode",
        hubDescription: "Switches Low Power Mode from a shortcut and turns it back on when the Mac moves between the charger and the battery.",
        stateCaptionOn: "Low Power Mode is on.",
        stateCaptionOff: "Low Power Mode is off.",
        toggleCaption: "Switches Low Power Mode on or off.",
        autoEnable: "Turn back on when the power source changes",
        autoEnableCaption: "After you turn it off for more performance, it turns on again at the power change you choose. With one direction chosen, the opposite change turns it off.",
        triggerLabel: "When",
        triggerUnplug: "Charger unplugged",
        triggerPlugIn: "Charger plugged in",
        triggerBoth: "Both",
        permissionTitle: "Permission without password",
        permissionGranted: "A restricted rule lets Vorssaint run only pmset -a lowpowermode 1 and 0.",
        permissionMissing: "Switching Low Power Mode needs an administrator password once, to install a restricted rule.",
        permissionAllow: "Allow…",
        permissionRemove: "Remove…",
        hudOn: "Low Power Mode on",
        hudOff: "Low Power Mode off",
        hudFailed: "Low Power Mode could not be changed. Allow it in Settings › Energy.",
        adminPromptInstall: "Vorssaint will create a restricted rule (only pmset -a lowpowermode) to switch Low Power Mode without a password. This is the only time the password is needed.",
        adminPromptRemove: "Vorssaint will remove its Low Power Mode rule."
    )

    static let ptBR = LowPowerModeStrings(
        pageTitle: "Modo de Pouca Energia",
        hubDescription: "Alterna o Modo de Pouca Energia por um atalho e o liga de novo quando o Mac passa do carregador para a bateria ou vice-versa.",
        stateCaptionOn: "O Modo de Pouca Energia está ativado.",
        stateCaptionOff: "O Modo de Pouca Energia está desativado.",
        toggleCaption: "Liga ou desliga o Modo de Pouca Energia.",
        autoEnable: "Ligar de novo quando a fonte de energia mudar",
        autoEnableCaption: "Depois que você o desliga para ter mais desempenho, ele liga de novo na mudança de energia que você escolher. Com uma só direção escolhida, a mudança oposta o desliga.",
        triggerLabel: "Quando",
        triggerUnplug: "Carregador desconectado",
        triggerPlugIn: "Carregador conectado",
        triggerBoth: "Ambos",
        permissionTitle: "Permissão sem senha",
        permissionGranted: "Uma regra restrita permite ao Vorssaint executar apenas pmset -a lowpowermode 1 e 0.",
        permissionMissing: "Alternar o Modo de Pouca Energia exige a senha de administrador uma vez, para instalar uma regra restrita.",
        permissionAllow: "Permitir…",
        permissionRemove: "Remover…",
        hudOn: "Modo de Pouca Energia ativado",
        hudOff: "Modo de Pouca Energia desativado",
        hudFailed: "Não foi possível alterar o Modo de Pouca Energia. Permita em Ajustes › Energia.",
        adminPromptInstall: "O Vorssaint vai criar uma regra restrita (somente pmset -a lowpowermode) para alternar o Modo de Pouca Energia sem pedir senha. Esta é a única vez que a senha será necessária.",
        adminPromptRemove: "O Vorssaint vai remover sua regra do Modo de Pouca Energia."
    )

    static let tr = LowPowerModeStrings(
        pageTitle: "Düşük Güç Modu",
        hubDescription: "Düşük Güç Modu’nu bir kısayolla açıp kapatır ve Mac şarj aleti ile pil arasında geçiş yaptığında yeniden açar.",
        stateCaptionOn: "Düşük Güç Modu açık.",
        stateCaptionOff: "Düşük Güç Modu kapalı.",
        toggleCaption: "Düşük Güç Modu’nu açar veya kapatır.",
        autoEnable: "Güç kaynağı değiştiğinde yeniden aç",
        autoEnableCaption: "Daha fazla performans için kapattıktan sonra, seçtiğiniz güç değişikliğinde yeniden açılır. Tek yön seçildiğinde, ters yöndeki değişiklik onu kapatır.",
        triggerLabel: "Ne zaman",
        triggerUnplug: "Şarj aleti çıkarıldığında",
        triggerPlugIn: "Şarj aleti takıldığında",
        triggerBoth: "Her ikisi",
        permissionTitle: "Parolasız izin",
        permissionGranted: "Kısıtlı bir kural Vorssaint’in yalnızca pmset -a lowpowermode 1 ve 0 çalıştırmasına izin verir.",
        permissionMissing: "Düşük Güç Modu’nu değiştirmek, kısıtlı bir kural kurmak için bir kez yönetici parolası gerektirir.",
        permissionAllow: "İzin ver…",
        permissionRemove: "Kaldır…",
        hudOn: "Düşük Güç Modu açık",
        hudOff: "Düşük Güç Modu kapalı",
        hudFailed: "Düşük Güç Modu değiştirilemedi. Ayarlar › Enerji’den izin verin.",
        adminPromptInstall: "Vorssaint, Düşük Güç Modu’nu parola sormadan değiştirmek için kısıtlı bir kural (yalnızca pmset -a lowpowermode) oluşturacak. Parola yalnızca bu kez gerekir.",
        adminPromptRemove: "Vorssaint, Düşük Güç Modu kuralını kaldıracak."
    )

    static let ru = LowPowerModeStrings(
        pageTitle: "Режим энергосбережения",
        hubDescription: "Переключает режим энергосбережения сочетанием клавиш и снова включает его, когда Mac переходит с зарядки на аккумулятор и обратно.",
        stateCaptionOn: "Режим энергосбережения включён.",
        stateCaptionOff: "Режим энергосбережения выключен.",
        toggleCaption: "Включает или выключает режим энергосбережения.",
        autoEnable: "Снова включать при смене источника питания",
        autoEnableCaption: "Если вы выключили его ради производительности, он снова включится при выбранной смене питания. Если выбрано одно направление, обратная смена его выключает.",
        triggerLabel: "Когда",
        triggerUnplug: "Зарядка отключена",
        triggerPlugIn: "Зарядка подключена",
        triggerBoth: "Оба случая",
        permissionTitle: "Разрешение без пароля",
        permissionGranted: "Ограниченное правило разрешает Vorssaint запускать только pmset -a lowpowermode 1 и 0.",
        permissionMissing: "Для переключения режима энергосбережения один раз нужен пароль администратора, чтобы установить ограниченное правило.",
        permissionAllow: "Разрешить…",
        permissionRemove: "Удалить…",
        hudOn: "Энергосбережение включено",
        hudOff: "Энергосбережение выключено",
        hudFailed: "Не удалось изменить режим энергосбережения. Разрешите это в Настройках › Питание.",
        adminPromptInstall: "Vorssaint создаст ограниченное правило (только pmset -a lowpowermode), чтобы переключать режим энергосбережения без пароля. Пароль понадобится только сейчас.",
        adminPromptRemove: "Vorssaint удалит своё правило для режима энергосбережения."
    )

    static let es = LowPowerModeStrings(
        pageTitle: "Modo de bajo consumo",
        hubDescription: "Activa o desactiva el modo de bajo consumo con un atajo y lo vuelve a activar cuando el Mac pasa del cargador a la batería o al revés.",
        stateCaptionOn: "El modo de bajo consumo está activado.",
        stateCaptionOff: "El modo de bajo consumo está desactivado.",
        toggleCaption: "Activa o desactiva el modo de bajo consumo.",
        autoEnable: "Volver a activarlo al cambiar la fuente de energía",
        autoEnableCaption: "Si lo desactivas para tener más rendimiento, se vuelve a activar con el cambio de energía que elijas. Si eliges una sola dirección, el cambio contrario lo desactiva.",
        triggerLabel: "Cuándo",
        triggerUnplug: "Cargador desconectado",
        triggerPlugIn: "Cargador conectado",
        triggerBoth: "Ambos",
        permissionTitle: "Permiso sin contraseña",
        permissionGranted: "Una regla restringida permite a Vorssaint ejecutar solo pmset -a lowpowermode 1 y 0.",
        permissionMissing: "Cambiar el modo de bajo consumo requiere la contraseña de administrador una vez, para instalar una regla restringida.",
        permissionAllow: "Permitir…",
        permissionRemove: "Eliminar…",
        hudOn: "Bajo consumo activado",
        hudOff: "Bajo consumo desactivado",
        hudFailed: "No se pudo cambiar el modo de bajo consumo. Permítelo en Ajustes › Energía.",
        adminPromptInstall: "Vorssaint creará una regla restringida (solo pmset -a lowpowermode) para cambiar el modo de bajo consumo sin pedir contraseña. Es la única vez que se necesita la contraseña.",
        adminPromptRemove: "Vorssaint eliminará su regla del modo de bajo consumo."
    )

    static let sk = LowPowerModeStrings(
        pageTitle: "Režim nízkej spotreby",
        hubDescription: "Prepína režim nízkej spotreby skratkou a znova ho zapne, keď Mac prejde z nabíjačky na batériu alebo naopak.",
        stateCaptionOn: "Režim nízkej spotreby je zapnutý.",
        stateCaptionOff: "Režim nízkej spotreby je vypnutý.",
        toggleCaption: "Zapne alebo vypne režim nízkej spotreby.",
        autoEnable: "Znova zapnúť pri zmene napájania",
        autoEnableCaption: "Keď ho vypnete kvôli výkonu, znova sa zapne pri zmene napájania, ktorú si zvolíte. Ak zvolíte len jeden smer, opačná zmena ho vypne.",
        triggerLabel: "Kedy",
        triggerUnplug: "Odpojenie nabíjačky",
        triggerPlugIn: "Pripojenie nabíjačky",
        triggerBoth: "Oboje",
        permissionTitle: "Povolenie bez hesla",
        permissionGranted: "Obmedzené pravidlo dovoľuje Vorssaintu spúšťať iba pmset -a lowpowermode 1 a 0.",
        permissionMissing: "Prepínanie režimu nízkej spotreby raz vyžaduje heslo správcu, aby sa nainštalovalo obmedzené pravidlo.",
        permissionAllow: "Povoliť…",
        permissionRemove: "Odstrániť…",
        hudOn: "Nízka spotreba zapnutá",
        hudOff: "Nízka spotreba vypnutá",
        hudFailed: "Režim nízkej spotreby sa nepodarilo zmeniť. Povoľte ho v Nastaveniach › Energia.",
        adminPromptInstall: "Vorssaint vytvorí obmedzené pravidlo (iba pmset -a lowpowermode), aby mohol prepínať režim nízkej spotreby bez hesla. Heslo bude potrebné iba teraz.",
        adminPromptRemove: "Vorssaint odstráni svoje pravidlo pre režim nízkej spotreby."
    )

    static let de = LowPowerModeStrings(
        pageTitle: "Stromsparmodus",
        hubDescription: "Schaltet den Stromsparmodus per Kurzbefehl um und schaltet ihn wieder ein, wenn der Mac zwischen Netzteil und Batterie wechselt.",
        stateCaptionOn: "Der Stromsparmodus ist eingeschaltet.",
        stateCaptionOff: "Der Stromsparmodus ist ausgeschaltet.",
        toggleCaption: "Schaltet den Stromsparmodus ein oder aus.",
        autoEnable: "Bei Wechsel der Stromquelle wieder einschalten",
        autoEnableCaption: "Wenn du ihn für mehr Leistung ausschaltest, schaltet er sich beim gewählten Stromwechsel wieder ein. Bei nur einer gewählten Richtung schaltet ihn der umgekehrte Wechsel aus.",
        triggerLabel: "Wann",
        triggerUnplug: "Netzteil abgesteckt",
        triggerPlugIn: "Netzteil angesteckt",
        triggerBoth: "Beides",
        permissionTitle: "Berechtigung ohne Passwort",
        permissionGranted: "Eine eingeschränkte Regel erlaubt Vorssaint nur pmset -a lowpowermode 1 und 0.",
        permissionMissing: "Zum Umschalten des Stromsparmodus wird einmal das Administratorpasswort benötigt, um eine eingeschränkte Regel zu installieren.",
        permissionAllow: "Erlauben …",
        permissionRemove: "Entfernen …",
        hudOn: "Stromsparmodus an",
        hudOff: "Stromsparmodus aus",
        hudFailed: "Der Stromsparmodus konnte nicht geändert werden. Erlaube es unter Einstellungen › Energie.",
        adminPromptInstall: "Vorssaint erstellt eine eingeschränkte Regel (nur pmset -a lowpowermode), um den Stromsparmodus ohne Passwort umzuschalten. Das Passwort wird nur dieses eine Mal benötigt.",
        adminPromptRemove: "Vorssaint entfernt seine Regel für den Stromsparmodus."
    )

    static let fr = LowPowerModeStrings(
        pageTitle: "Mode économie d’énergie",
        hubDescription: "Active ou désactive le mode économie d’énergie avec un raccourci et le réactive quand le Mac passe du chargeur à la batterie ou l’inverse.",
        stateCaptionOn: "Le mode économie d’énergie est activé.",
        stateCaptionOff: "Le mode économie d’énergie est désactivé.",
        toggleCaption: "Active ou désactive le mode économie d’énergie.",
        autoEnable: "Réactiver quand la source d’alimentation change",
        autoEnableCaption: "Après l’avoir désactivé pour plus de performances, il se réactive au changement d’alimentation choisi. Avec une seule direction choisie, le changement inverse le désactive.",
        triggerLabel: "Quand",
        triggerUnplug: "Chargeur débranché",
        triggerPlugIn: "Chargeur branché",
        triggerBoth: "Les deux",
        permissionTitle: "Autorisation sans mot de passe",
        permissionGranted: "Une règle restreinte permet à Vorssaint d’exécuter uniquement pmset -a lowpowermode 1 et 0.",
        permissionMissing: "Changer le mode économie d’énergie demande une fois le mot de passe administrateur, pour installer une règle restreinte.",
        permissionAllow: "Autoriser…",
        permissionRemove: "Supprimer…",
        hudOn: "Économie d’énergie activée",
        hudOff: "Économie d’énergie désactivée",
        hudFailed: "Impossible de changer le mode économie d’énergie. Autorisez-le dans Réglages › Énergie.",
        adminPromptInstall: "Vorssaint va créer une règle restreinte (uniquement pmset -a lowpowermode) pour changer le mode économie d’énergie sans mot de passe. C’est la seule fois où le mot de passe est nécessaire.",
        adminPromptRemove: "Vorssaint va supprimer sa règle du mode économie d’énergie."
    )

    static let it = LowPowerModeStrings(
        pageTitle: "Modalità risparmio energetico",
        hubDescription: "Attiva o disattiva la modalità risparmio energetico con un’abbreviazione e la riattiva quando il Mac passa dal caricatore alla batteria o viceversa.",
        stateCaptionOn: "La modalità risparmio energetico è attiva.",
        stateCaptionOff: "La modalità risparmio energetico è disattivata.",
        toggleCaption: "Attiva o disattiva la modalità risparmio energetico.",
        autoEnable: "Riattiva quando cambia la fonte di alimentazione",
        autoEnableCaption: "Dopo averla disattivata per avere più prestazioni, si riattiva al cambio di alimentazione che scegli. Con una sola direzione scelta, il cambio opposto la disattiva.",
        triggerLabel: "Quando",
        triggerUnplug: "Caricatore scollegato",
        triggerPlugIn: "Caricatore collegato",
        triggerBoth: "Entrambi",
        permissionTitle: "Autorizzazione senza password",
        permissionGranted: "Una regola limitata consente a Vorssaint di eseguire solo pmset -a lowpowermode 1 e 0.",
        permissionMissing: "Cambiare la modalità risparmio energetico richiede una volta la password di amministratore, per installare una regola limitata.",
        permissionAllow: "Consenti…",
        permissionRemove: "Rimuovi…",
        hudOn: "Risparmio energetico attivo",
        hudOff: "Risparmio energetico disattivato",
        hudFailed: "Impossibile cambiare la modalità risparmio energetico. Consentilo in Impostazioni › Energia.",
        adminPromptInstall: "Vorssaint creerà una regola limitata (solo pmset -a lowpowermode) per cambiare la modalità risparmio energetico senza password. È l’unica volta in cui serve la password.",
        adminPromptRemove: "Vorssaint rimuoverà la sua regola per la modalità risparmio energetico."
    )

    static let ja = LowPowerModeStrings(
        pageTitle: "低電力モード",
        hubDescription: "ショートカットで低電力モードを切り替え、Macが電源アダプタとバッテリーを切り替えたときに再びオンにします。",
        stateCaptionOn: "低電力モードはオンです。",
        stateCaptionOff: "低電力モードはオフです。",
        toggleCaption: "低電力モードをオンまたはオフにします。",
        autoEnable: "電源が切り替わったら再びオンにする",
        autoEnableCaption: "性能のためにオフにした後でも、選んだ電源の切り替え時に再びオンになります。一方向だけを選ぶと、逆の切り替えでオフになります。",
        triggerLabel: "タイミング",
        triggerUnplug: "充電器を外したとき",
        triggerPlugIn: "充電器をつないだとき",
        triggerBoth: "両方",
        permissionTitle: "パスワード不要の許可",
        permissionGranted: "制限付きルールにより、Vorssaintは pmset -a lowpowermode 1 と 0 のみを実行できます。",
        permissionMissing: "低電力モードを切り替えるには、制限付きルールをインストールするために一度だけ管理者パスワードが必要です。",
        permissionAllow: "許可…",
        permissionRemove: "削除…",
        hudOn: "低電力モード オン",
        hudOff: "低電力モード オフ",
        hudFailed: "低電力モードを変更できませんでした。設定 › 省エネルギーで許可してください。",
        adminPromptInstall: "Vorssaintは、パスワードなしで低電力モードを切り替えるための制限付きルール（pmset -a lowpowermode のみ）を作成します。パスワードが必要なのは今回だけです。",
        adminPromptRemove: "Vorssaintは低電力モードのルールを削除します。"
    )

    static let ko = LowPowerModeStrings(
        pageTitle: "저전력 모드",
        hubDescription: "단축키로 저전력 모드를 전환하고, Mac이 충전기와 배터리 사이를 오갈 때 다시 켭니다.",
        stateCaptionOn: "저전력 모드가 켜져 있습니다.",
        stateCaptionOff: "저전력 모드가 꺼져 있습니다.",
        toggleCaption: "저전력 모드를 켜거나 끕니다.",
        autoEnable: "전원이 바뀌면 다시 켜기",
        autoEnableCaption: "성능을 위해 꺼도 선택한 전원 변경 시 다시 켜집니다. 한 방향만 선택하면 반대 변경 시 꺼집니다.",
        triggerLabel: "시점",
        triggerUnplug: "충전기 분리 시",
        triggerPlugIn: "충전기 연결 시",
        triggerBoth: "둘 다",
        permissionTitle: "암호 없는 권한",
        permissionGranted: "제한된 규칙으로 Vorssaint는 pmset -a lowpowermode 1과 0만 실행할 수 있습니다.",
        permissionMissing: "저전력 모드를 전환하려면 제한된 규칙을 설치하기 위해 관리자 암호가 한 번 필요합니다.",
        permissionAllow: "허용…",
        permissionRemove: "제거…",
        hudOn: "저전력 모드 켬",
        hudOff: "저전력 모드 끔",
        hudFailed: "저전력 모드를 변경할 수 없습니다. 설정 › 에너지에서 허용하세요.",
        adminPromptInstall: "Vorssaint가 암호 없이 저전력 모드를 전환하기 위해 제한된 규칙(pmset -a lowpowermode만)을 만듭니다. 암호는 이번 한 번만 필요합니다.",
        adminPromptRemove: "Vorssaint가 저전력 모드 규칙을 제거합니다."
    )

    static let uk = LowPowerModeStrings(
        pageTitle: "Режим енергозбереження",
        hubDescription: "Перемикає режим енергозбереження сполученням клавіш і знову вмикає його, коли Mac переходить із зарядки на акумулятор і навпаки.",
        stateCaptionOn: "Режим енергозбереження увімкнено.",
        stateCaptionOff: "Режим енергозбереження вимкнено.",
        toggleCaption: "Вмикає або вимикає режим енергозбереження.",
        autoEnable: "Знову вмикати при зміні джерела живлення",
        autoEnableCaption: "Якщо ви вимкнули його заради продуктивності, він знову ввімкнеться при вибраній зміні живлення. Якщо вибрано один напрямок, зворотна зміна його вимикає.",
        triggerLabel: "Коли",
        triggerUnplug: "Зарядку відключено",
        triggerPlugIn: "Зарядку підключено",
        triggerBoth: "Обидва випадки",
        permissionTitle: "Дозвіл без пароля",
        permissionGranted: "Обмежене правило дозволяє Vorssaint запускати лише pmset -a lowpowermode 1 і 0.",
        permissionMissing: "Для перемикання режиму енергозбереження один раз потрібен пароль адміністратора, щоб установити обмежене правило.",
        permissionAllow: "Дозволити…",
        permissionRemove: "Видалити…",
        hudOn: "Енергозбереження ввімкнено",
        hudOff: "Енергозбереження вимкнено",
        hudFailed: "Не вдалося змінити режим енергозбереження. Дозвольте це в Налаштуваннях › Живлення.",
        adminPromptInstall: "Vorssaint створить обмежене правило (лише pmset -a lowpowermode), щоб перемикати режим енергозбереження без пароля. Пароль знадобиться лише зараз.",
        adminPromptRemove: "Vorssaint видалить своє правило для режиму енергозбереження."
    )

    static let zhHans = LowPowerModeStrings(
        pageTitle: "低电量模式",
        hubDescription: "用快捷键切换低电量模式，并在 Mac 于充电器和电池之间切换时重新开启它。",
        stateCaptionOn: "低电量模式已开启。",
        stateCaptionOff: "低电量模式已关闭。",
        toggleCaption: "开启或关闭低电量模式。",
        autoEnable: "电源变化时重新开启",
        autoEnableCaption: "为了性能关闭它之后，会在你选择的电源变化时再次开启。只选一个方向时，相反的变化会将其关闭。",
        triggerLabel: "时机",
        triggerUnplug: "拔下充电器",
        triggerPlugIn: "接上充电器",
        triggerBoth: "两者",
        permissionTitle: "无需密码的权限",
        permissionGranted: "一条受限规则只允许 Vorssaint 运行 pmset -a lowpowermode 1 和 0。",
        permissionMissing: "切换低电量模式需要输入一次管理员密码，以安装一条受限规则。",
        permissionAllow: "允许…",
        permissionRemove: "移除…",
        hudOn: "低电量模式已开启",
        hudOff: "低电量模式已关闭",
        hudFailed: "无法更改低电量模式。请在设置 › 能源中允许。",
        adminPromptInstall: "Vorssaint 将创建一条受限规则（仅 pmset -a lowpowermode），以便无需密码切换低电量模式。只有这一次需要密码。",
        adminPromptRemove: "Vorssaint 将移除其低电量模式规则。"
    )

    static let zhTW = LowPowerModeStrings(
        pageTitle: "低耗電模式",
        hubDescription: "用快速鍵切換低耗電模式，並在 Mac 於充電器與電池之間切換時重新開啟。",
        stateCaptionOn: "低耗電模式已開啟。",
        stateCaptionOff: "低耗電模式已關閉。",
        toggleCaption: "開啟或關閉低耗電模式。",
        autoEnable: "電源變更時重新開啟",
        autoEnableCaption: "為了效能關閉之後，會在你選擇的電源變更時再次開啟。只選一個方向時，相反的變更會將其關閉。",
        triggerLabel: "時機",
        triggerUnplug: "拔除充電器",
        triggerPlugIn: "接上充電器",
        triggerBoth: "兩者",
        permissionTitle: "免密碼權限",
        permissionGranted: "一條受限規則只允許 Vorssaint 執行 pmset -a lowpowermode 1 和 0。",
        permissionMissing: "切換低耗電模式需要輸入一次管理者密碼，以安裝一條受限規則。",
        permissionAllow: "允許⋯",
        permissionRemove: "移除⋯",
        hudOn: "低耗電模式已開啟",
        hudOff: "低耗電模式已關閉",
        hudFailed: "無法變更低耗電模式。請在設定 › 電源中允許。",
        adminPromptInstall: "Vorssaint 將建立一條受限規則（僅 pmset -a lowpowermode），以便免密碼切換低耗電模式。只有這一次需要密碼。",
        adminPromptRemove: "Vorssaint 將移除其低耗電模式規則。"
    )

    static let zhHK = LowPowerModeStrings(
        pageTitle: "低耗電模式",
        hubDescription: "用快速鍵切換低耗電模式，並在 Mac 於充電器與電池之間切換時重新開啟。",
        stateCaptionOn: "低耗電模式已開啟。",
        stateCaptionOff: "低耗電模式已關閉。",
        toggleCaption: "開啟或關閉低耗電模式。",
        autoEnable: "電源變更時重新開啟",
        autoEnableCaption: "為咗效能關閉之後，會喺你揀選嘅電源變更時再次開啟。只揀一個方向時，相反嘅變更會將佢關閉。",
        triggerLabel: "時機",
        triggerUnplug: "拔除充電器",
        triggerPlugIn: "接上充電器",
        triggerBoth: "兩者",
        permissionTitle: "免密碼權限",
        permissionGranted: "一條受限規則只允許 Vorssaint 執行 pmset -a lowpowermode 1 和 0。",
        permissionMissing: "切換低耗電模式需要輸入一次管理員密碼，以安裝一條受限規則。",
        permissionAllow: "允許⋯",
        permissionRemove: "移除⋯",
        hudOn: "低耗電模式已開啟",
        hudOff: "低耗電模式已關閉",
        hudFailed: "無法更改低耗電模式。請在設定 › 電源中允許。",
        adminPromptInstall: "Vorssaint 將建立一條受限規則（僅 pmset -a lowpowermode），以便免密碼切換低耗電模式。只有這一次需要密碼。",
        adminPromptRemove: "Vorssaint 將移除其低耗電模式規則。"
    )
}
