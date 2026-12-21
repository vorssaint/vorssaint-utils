// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct LowBatteryScreenStrings {
    /// The option in Monitor alerts.
    let title: String
    let warnLevel: String
    let blockLevel: String
    let previewWarning: String
    let previewBlock: String
    /// On the screen itself.
    let headline: String
    /// Takes a localized duration, such as "12 minutes".
    let timeLeftFormat: String
    let plugIn: String
    let holdHint: String
    let dismissHint: String
    let percentLeftFormat: String

    static func localized(_ language: AppLanguage) -> LowBatteryScreenStrings {
        switch language {
        case .enUS:
            return .init(title: "Dim the screen when low", warnLevel: "Dim at", blockLevel: "Block at",
                         previewWarning: "Preview dimming", previewBlock: "Preview block",
                         headline: "You need to charge as soon as possible.", timeLeftFormat: "About %@ left.",
                         plugIn: "Plug in the charger to continue.", holdHint: "Or hold Esc to keep working.",
                         dismissHint: "Click anywhere or press Esc to dismiss.", percentLeftFormat: "%d%% battery left")
        case .nl:
            return .init(title: "Scherm dimmen bij lage lading", warnLevel: "Dimmen bij", blockLevel: "Blokkeren bij",
                         previewWarning: "Voorbeeld dimmen", previewBlock: "Voorbeeld blokkeren",
                         headline: "Laad je Mac zo snel mogelijk op.", timeLeftFormat: "Nog ongeveer %@.",
                         plugIn: "Sluit de lader aan om verder te gaan.", holdHint: "Of houd Esc ingedrukt om door te werken.",
                         dismissHint: "Klik ergens of druk op Esc om te sluiten.", percentLeftFormat: "Nog %d%% batterij")
        case .ptBR:
            return .init(title: "Escurecer a tela com pouca bateria", warnLevel: "Escurecer em", blockLevel: "Bloquear em",
                         previewWarning: "Pré-visualizar escurecimento", previewBlock: "Pré-visualizar bloqueio",
                         headline: "Carregue o Mac o quanto antes.", timeLeftFormat: "Restam cerca de %@.",
                         plugIn: "Conecte o carregador para continuar.", holdHint: "Ou mantenha Esc pressionado para continuar trabalhando.",
                         dismissHint: "Clique em qualquer lugar ou pressione Esc para fechar.", percentLeftFormat: "%d%% de bateria restante")
        case .tr:
            return .init(title: "Pil azaldığında ekranı karart", warnLevel: "Karartma seviyesi", blockLevel: "Engelleme seviyesi",
                         previewWarning: "Karartmayı önizle", previewBlock: "Engellemeyi önizle",
                         headline: "Mac’inizi en kısa sürede şarj edin.", timeLeftFormat: "Yaklaşık %@ kaldı.",
                         plugIn: "Devam etmek için şarj aletini takın.", holdHint: "Ya da çalışmaya devam etmek için Esc tuşunu basılı tutun.",
                         dismissHint: "Kapatmak için herhangi bir yere tıklayın veya Esc tuşuna basın.", percentLeftFormat: "%%%d pil kaldı")
        case .ru:
            return .init(title: "Затемнять экран при низком заряде", warnLevel: "Затемнять при", blockLevel: "Блокировать при",
                         previewWarning: "Показать затемнение", previewBlock: "Показать блокировку",
                         headline: "Зарядите Mac как можно скорее.", timeLeftFormat: "Осталось примерно %@.",
                         plugIn: "Подключите зарядку, чтобы продолжить.", holdHint: "Или удерживайте Esc, чтобы продолжить работу.",
                         dismissHint: "Нажмите в любом месте или Esc, чтобы закрыть.", percentLeftFormat: "Осталось %d%% заряда")
        case .es:
            return .init(title: "Oscurecer la pantalla con poca batería", warnLevel: "Oscurecer al", blockLevel: "Bloquear al",
                         previewWarning: "Previsualizar oscurecimiento", previewBlock: "Previsualizar bloqueo",
                         headline: "Carga el Mac lo antes posible.", timeLeftFormat: "Quedan unos %@.",
                         plugIn: "Conecta el cargador para continuar.", holdHint: "O mantén pulsada Esc para seguir trabajando.",
                         dismissHint: "Haz clic en cualquier sitio o pulsa Esc para cerrar.", percentLeftFormat: "Queda un %d%% de batería")
        case .sk:
            return .init(title: "Stmaviť obrazovku pri nízkej batérii", warnLevel: "Stmaviť pri", blockLevel: "Zablokovať pri",
                         previewWarning: "Ukážka stmavenia", previewBlock: "Ukážka zablokovania",
                         headline: "Čo najskôr nabite Mac.", timeLeftFormat: "Zostáva približne %@.",
                         plugIn: "Pokračujte po pripojení nabíjačky.", holdHint: "Alebo podržte Esc a pracujte ďalej.",
                         dismissHint: "Kliknite kamkoľvek alebo stlačte Esc na zatvorenie.", percentLeftFormat: "Zostáva %d %% batérie")
        case .cs:
            return .init(title: "Ztmavit obrazovku při slabé baterii", warnLevel: "Ztmavit při", blockLevel: "Zablokovat při",
                         previewWarning: "Náhled ztmavení", previewBlock: "Náhled zablokování",
                         headline: "Co nejdříve nabijte Mac.", timeLeftFormat: "Zbývá přibližně %@.",
                         plugIn: "Pokračujte po připojení nabíječky.", holdHint: "Nebo podržte Esc a pracujte dál.",
                         dismissHint: "Klikněte kamkoli nebo stiskněte Esc pro zavření.", percentLeftFormat: "Zbývá %d %% baterie")
        case .de:
            return .init(title: "Bildschirm bei niedrigem Akku abdunkeln", warnLevel: "Abdunkeln bei", blockLevel: "Sperren bei",
                         previewWarning: "Abdunkeln ansehen", previewBlock: "Sperre ansehen",
                         headline: "Lade deinen Mac so bald wie möglich.", timeLeftFormat: "Noch etwa %@.",
                         plugIn: "Schließe das Ladegerät an, um fortzufahren.", holdHint: "Oder halte Esc gedrückt, um weiterzuarbeiten.",
                         dismissHint: "Klicke irgendwo oder drücke Esc zum Schließen.", percentLeftFormat: "Noch %d %% Akku")
        case .fr:
            return .init(title: "Assombrir l’écran si la batterie est faible", warnLevel: "Assombrir à", blockLevel: "Bloquer à",
                         previewWarning: "Aperçu de l’assombrissement", previewBlock: "Aperçu du blocage",
                         headline: "Rechargez votre Mac dès que possible.", timeLeftFormat: "Environ %@ restantes.",
                         plugIn: "Branchez le chargeur pour continuer.", holdHint: "Ou maintenez Échap pour continuer à travailler.",
                         dismissHint: "Cliquez n’importe où ou appuyez sur Échap pour fermer.", percentLeftFormat: "%d %% de batterie restante")
        case .it:
            return .init(title: "Oscura lo schermo con batteria scarica", warnLevel: "Oscura al", blockLevel: "Blocca al",
                         previewWarning: "Anteprima oscuramento", previewBlock: "Anteprima blocco",
                         headline: "Ricarica il Mac il prima possibile.", timeLeftFormat: "Circa %@ rimanenti.",
                         plugIn: "Collega il caricatore per continuare.", holdHint: "Oppure tieni premuto Esc per continuare a lavorare.",
                         dismissHint: "Fai clic ovunque o premi Esc per chiudere.", percentLeftFormat: "%d%% di batteria rimanente")
        case .ja:
            return .init(title: "バッテリー残量が少ないときに画面を暗くする", warnLevel: "暗くする残量", blockLevel: "ブロックする残量",
                         previewWarning: "暗転をプレビュー", previewBlock: "ブロックをプレビュー",
                         headline: "できるだけ早く Mac を充電してください。", timeLeftFormat: "残り約 %@。",
                         plugIn: "続けるには充電器を接続してください。", holdHint: "または Esc を長押しして作業を続けます。",
                         dismissHint: "どこかをクリックするか Esc を押すと閉じます。", percentLeftFormat: "バッテリー残量 %d%%")
        case .ko:
            return .init(title: "배터리가 부족하면 화면 어둡게 하기", warnLevel: "어둡게 할 잔량", blockLevel: "차단할 잔량",
                         previewWarning: "어둡게 하기 미리 보기", previewBlock: "차단 미리 보기",
                         headline: "가능한 한 빨리 Mac을 충전하세요.", timeLeftFormat: "약 %@ 남음.",
                         plugIn: "계속하려면 충전기를 연결하세요.", holdHint: "또는 Esc 키를 길게 눌러 계속 작업하세요.",
                         dismissHint: "아무 곳이나 클릭하거나 Esc 키를 눌러 닫으세요.", percentLeftFormat: "배터리 %d%% 남음")
        case .uk:
            return .init(title: "Затемнювати екран за низького заряду", warnLevel: "Затемнювати при", blockLevel: "Блокувати при",
                         previewWarning: "Показати затемнення", previewBlock: "Показати блокування",
                         headline: "Зарядіть Mac якнайшвидше.", timeLeftFormat: "Залишилося приблизно %@.",
                         plugIn: "Підключіть зарядку, щоб продовжити.", holdHint: "Або утримуйте Esc, щоб продовжити роботу.",
                         dismissHint: "Натисніть будь-де або Esc, щоб закрити.", percentLeftFormat: "Залишилося %d%% заряду")
        case .zhHans:
            return .init(title: "电量低时调暗屏幕", warnLevel: "调暗电量", blockLevel: "阻挡电量",
                         previewWarning: "预览调暗", previewBlock: "预览阻挡",
                         headline: "请尽快为 Mac 充电。", timeLeftFormat: "大约还剩 %@。",
                         plugIn: "连接充电器以继续。", holdHint: "或按住 Esc 继续工作。",
                         dismissHint: "点按任意位置或按 Esc 关闭。", percentLeftFormat: "剩余电量 %d%%")
        case .zhTW:
            return .init(title: "電量低時調暗螢幕", warnLevel: "調暗電量", blockLevel: "阻擋電量",
                         previewWarning: "預覽調暗", previewBlock: "預覽阻擋",
                         headline: "請盡快為 Mac 充電。", timeLeftFormat: "大約還剩 %@。",
                         plugIn: "連接充電器以繼續。", holdHint: "或按住 Esc 繼續工作。",
                         dismissHint: "按一下任意位置或按 Esc 關閉。", percentLeftFormat: "剩餘電量 %d%%")
        case .zhHK:
            return .init(title: "電量低時調暗螢幕", warnLevel: "調暗電量", blockLevel: "阻擋電量",
                         previewWarning: "預覽調暗", previewBlock: "預覽阻擋",
                         headline: "請盡快為 Mac 充電。", timeLeftFormat: "大約仲有 %@。",
                         plugIn: "連接充電器以繼續。", holdHint: "或按住 Esc 繼續工作。",
                         dismissHint: "按一下任何位置或按 Esc 關閉。", percentLeftFormat: "剩餘電量 %d%%")
        case .ca:
            return .init(title: "Enfosquir la pantalla amb poca bateria", warnLevel: "Enfosquir al", blockLevel: "Bloquejar al",
                         previewWarning: "Previsualitza l’enfosquiment", previewBlock: "Previsualitza el bloqueig",
                         headline: "Carrega el Mac tan aviat com puguis.", timeLeftFormat: "Queden uns %@.",
                         plugIn: "Connecta el carregador per continuar.", holdHint: "O mantén premuda Esc per continuar treballant.",
                         dismissHint: "Fes clic on vulguis o prem Esc per tancar.", percentLeftFormat: "Queda un %d%% de bateria")
        }
    }
}
