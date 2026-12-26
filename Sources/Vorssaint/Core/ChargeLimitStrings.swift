// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct ChargeLimitStrings {
    let title: String
    let description: String
    let unsupported: String
    let pluggedIn: String
    let optimized: String
    let explanation: String
    let temporary: String
    let disable: String
    let suspended: String
    let hold: String
    let failure: String
}

extension FeatureStrings {
    static func chargeLimit(_ language: AppLanguage) -> ChargeLimitStrings {
        switch language {
        case .enUS:
            return ChargeLimitStrings(
                title: "Charge Limit",
                description: "Set the Mac’s charge limit here or right-click the menu bar icon. The limit stays in effect when you quit Vorssaint.",
                unsupported: "Requires a Mac laptop with Apple silicon and macOS 26.4 or later.",
                pluggedIn: "Plugged in, not charging",
                optimized: "Optimized Battery Charging",
                explanation: "Even with a higher limit, macOS may pause charging at 80%.",
                temporary: "Turn Off Until Tomorrow",
                disable: "Turn Off",
                suspended: "Off until tomorrow",
                hold: "Charging paused by Optimized Battery Charging",
                failure: "Couldn’t change the charge limit. Check Battery in System Settings.")
        case .nl:
            return ChargeLimitStrings(
                title: "Oplaadlimiet",
                description: "Stel de oplaadlimiet hier in of klik met rechts op het menubalksymbool. De limiet blijft gelden nadat je Vorssaint stopt.",
                unsupported: "Vereist een Mac-laptop met Apple silicon en macOS 26.4 of nieuwer.",
                pluggedIn: "Aangesloten, laadt niet op",
                optimized: "Geoptimaliseerd opladen",
                explanation: "macOS kan bij 80% pauzeren, ook bij een hogere limiet.",
                temporary: "Schakel uit tot morgen",
                disable: "Schakel uit",
                suspended: "Uit tot morgen",
                hold: "Opladen gepauzeerd door geoptimaliseerd opladen",
                failure: "Wijzigen mislukt. Controleer Batterij in Systeeminstellingen.")
        case .ptBR:
            return ChargeLimitStrings(
                title: "Limite de carga",
                description: "Defina o limite aqui ou clique com o botão direito no ícone da barra de menus. O limite continua valendo ao encerrar o Vorssaint.",
                unsupported: "Requer um notebook Mac com chip da Apple e macOS 26.4 ou posterior.",
                pluggedIn: "Conectado, sem carregar",
                optimized: "Carregamento otimizado",
                explanation: "O macOS pode pausar em 80% mesmo com um limite maior.",
                temporary: "Desativar até amanhã",
                disable: "Desativar",
                suspended: "Desativado até amanhã",
                hold: "Pausa do carregamento otimizado",
                failure: "Não foi possível alterar o limite. Verifique Bateria nos Ajustes do Sistema.")
        case .tr:
            return ChargeLimitStrings(
                title: "Şarj sınırı",
                description: "Sınırı buradan veya menü çubuğu simgesine sağ tıklayarak ayarlayın. Vorssaint kapandıktan sonra da geçerli kalır.",
                unsupported: "Apple çipli bir Mac dizüstü bilgisayar ve macOS 26.4 veya üstü gerekir.",
                pluggedIn: "Güç bağlı, şarj olmuyor",
                optimized: "İyileştirilmiş Pil Şarjı",
                explanation: "Sınır daha yüksek olsa bile macOS şarjı %80’de duraklatabilir.",
                temporary: "Yarına Kadar Kapat",
                disable: "Kapat",
                suspended: "Yarına kadar kapalı",
                hold: "İyileştirilmiş şarj duraklatıldı",
                failure: "Şarj sınırı değiştirilemedi. Sistem Ayarları’nda Pil’i kontrol edin.")
        case .ru:
            return ChargeLimitStrings(
                title: "Лимит зарядки",
                description: "Задайте лимит здесь или нажмите правой кнопкой значок в строке меню. Лимит сохранится после выхода из Vorssaint.",
                unsupported: "Требуется ноутбук Mac с чипом Apple и macOS 26.4 или новее.",
                pluggedIn: "Питание подключено, зарядка не идёт",
                optimized: "Оптимизированная зарядка",
                explanation: "macOS может приостановить зарядку на 80%, даже если лимит выше.",
                temporary: "Выключить до завтра",
                disable: "Выключить",
                suspended: "Выключено до завтра",
                hold: "Зарядка приостановлена для оптимизации",
                failure: "Не удалось изменить лимит. Проверьте раздел «Аккумулятор» в Системных настройках.")
        case .es:
            return ChargeLimitStrings(
                title: "Límite de carga",
                description: "Ajusta el límite aquí o haz clic derecho en el icono de la barra de menús. Se mantiene al salir de Vorssaint.",
                unsupported: "Requiere un portátil Mac con chip de Apple y macOS 26.4 o posterior.",
                pluggedIn: "Conectado, sin cargar",
                optimized: "Carga optimizada",
                explanation: "macOS puede pausar la carga al 80% aunque el límite sea mayor.",
                temporary: "Desactivar hasta mañana",
                disable: "Desactivar",
                suspended: "Desactivada hasta mañana",
                hold: "Carga en pausa por la carga optimizada",
                failure: "No se pudo cambiar el límite. Revisa Batería en Ajustes del Sistema.")
        case .ca:
            return ChargeLimitStrings(
                title: "Límit de càrrega",
                description: "Ajusta el límit aquí o fes clic dret a la icona de la barra de menús. Es manté en sortir del Vorssaint.",
                unsupported: "Cal un portàtil Mac amb xip d’Apple i macOS 26.4 o posterior.",
                pluggedIn: "Connectat, sense carregar",
                optimized: "Càrrega optimitzada",
                explanation: "El macOS pot aturar la càrrega al 80% encara que el límit sigui superior.",
                temporary: "Desactiva fins demà",
                disable: "Desactiva",
                suspended: "Desactivada fins demà",
                hold: "Càrrega optimitzada en pausa",
                failure: "No s’ha pogut canviar el límit. Revisa Bateria a Configuració del Sistema.")
        case .sk:
            return ChargeLimitStrings(
                title: "Limit nabíjania",
                description: "Limit nastavte tu alebo kliknite pravým tlačidlom na ikonu v lište. Platí aj po ukončení aplikácie Vorssaint.",
                unsupported: "Vyžaduje sa prenosný Mac s čipom Apple a macOS 26.4 alebo novším.",
                pluggedIn: "Napájanie pripojené, nenabíja sa",
                optimized: "Optimalizované nabíjanie",
                explanation: "macOS môže pozastaviť nabíjanie pri 80% aj pri vyššom limite.",
                temporary: "Vypnúť do zajtra",
                disable: "Vypnúť",
                suspended: "Vypnuté do zajtra",
                hold: "Nabíjanie pozastavené kvôli optimalizácii",
                failure: "Limit sa nepodarilo zmeniť. Skontrolujte Batériu v Systémových nastaveniach.")
        case .cs:
            return ChargeLimitStrings(
                title: "Limit nabíjení",
                description: "Limit nastavte zde nebo klikněte pravým tlačítkem na ikonu v řádku nabídek. Platí i po ukončení aplikace Vorssaint.",
                unsupported: "Vyžaduje přenosný Mac s čipem Apple a macOS 26.4 nebo novějším.",
                pluggedIn: "Napájení připojeno, nenabíjí se",
                optimized: "Optimalizované nabíjení",
                explanation: "macOS může nabíjení pozastavit při 80% i při vyšším limitu.",
                temporary: "Vypnout do zítřka",
                disable: "Vypnout",
                suspended: "Vypnuto do zítřka",
                hold: "Nabíjení pozastaveno kvůli optimalizaci",
                failure: "Limit se nepodařilo změnit. Zkontrolujte Baterii v Nastavení systému.")
        case .de:
            return ChargeLimitStrings(
                title: "Ladelimit",
                description: "Lege das Ladelimit hier oder per Rechtsklick auf das Menüleistensymbol fest. Es bleibt nach dem Beenden von Vorssaint erhalten.",
                unsupported: "Erfordert einen Mac-Laptop mit Apple-Chip und macOS 26.4 oder neuer.",
                pluggedIn: "Netzteil angeschlossen, lädt nicht",
                optimized: "Optimiertes Laden der Batterie",
                explanation: "macOS kann bei 80% pausieren, auch wenn das Limit höher ist.",
                temporary: "Bis morgen deaktivieren",
                disable: "Deaktivieren",
                suspended: "Bis morgen deaktiviert",
                hold: "Laden durch optimiertes Laden angehalten",
                failure: "Das Ladelimit konnte nicht geändert werden. Prüfe „Batterie“ in den Systemeinstellungen.")
        case .fr:
            return ChargeLimitStrings(
                title: "Limite de recharge",
                description: "Réglez la limite ici ou faites un clic droit sur l’icône de la barre des menus. Elle reste active après avoir quitté Vorssaint.",
                unsupported: "Nécessite un Mac portable avec puce Apple et macOS 26.4 ou version ultérieure.",
                pluggedIn: "Branché, recharge en pause",
                optimized: "Recharge optimisée de la batterie",
                explanation: "macOS peut suspendre la recharge à 80% même si la limite est plus élevée.",
                temporary: "Désactiver jusqu’à demain",
                disable: "Désactiver",
                suspended: "Désactivée jusqu’à demain",
                hold: "Recharge suspendue par la recharge optimisée",
                failure: "Impossible de modifier la limite. Vérifiez Batterie dans Réglages Système.")
        case .it:
            return ChargeLimitStrings(
                title: "Limite di carica",
                description: "Imposta il limite qui o fai clic destro sull’icona nella barra dei menu. Resta attivo anche dopo la chiusura di Vorssaint.",
                unsupported: "Richiede un portatile Mac con chip Apple e macOS 26.4 o successivo.",
                pluggedIn: "Alimentazione collegata, non in carica",
                optimized: "Caricamento ottimizzato",
                explanation: "macOS può sospendere la carica all’80% anche se il limite è più alto.",
                temporary: "Disattiva fino a domani",
                disable: "Disattiva",
                suspended: "Disattivato fino a domani",
                hold: "Carica sospesa per il caricamento ottimizzato",
                failure: "Impossibile modificare il limite. Controlla Batteria in Impostazioni di Sistema.")
        case .ja:
            return ChargeLimitStrings(
                title: "充電上限",
                description: "ここで上限を設定するか、メニューバーのアイコンを右クリックします。Vorssaint を終了しても上限は維持されます。",
                unsupported: "Apple シリコン搭載の Mac ノートブックと macOS 26.4 以降が必要です。",
                pluggedIn: "電源接続中、充電していません",
                optimized: "バッテリー充電の最適化",
                explanation: "上限が高くても、macOS が 80% で充電を一時停止することがあります。",
                temporary: "明日までオフにする",
                disable: "オフにする",
                suspended: "明日までオフ",
                hold: "充電の最適化により一時停止中",
                failure: "充電上限を変更できませんでした。システム設定の「バッテリー」を確認してください。")
        case .ko:
            return ChargeLimitStrings(
                title: "충전 한도",
                description: "여기에서 한도를 설정하거나 메뉴 막대 아이콘을 오른쪽 클릭하세요. Vorssaint를 종료해도 한도가 유지됩니다.",
                unsupported: "Apple Silicon이 탑재된 Mac 노트북과 macOS 26.4 이상이 필요합니다.",
                pluggedIn: "전원 연결됨, 충전 안 함",
                optimized: "최적화된 배터리 충전",
                explanation: "한도가 더 높아도 macOS가 80%에서 충전을 일시 정지할 수 있습니다.",
                temporary: "내일까지 끄기",
                disable: "끄기",
                suspended: "내일까지 꺼짐",
                hold: "최적화된 충전으로 일시 정지됨",
                failure: "충전 한도를 변경할 수 없습니다. 시스템 설정에서 배터리를 확인하세요.")
        case .zhHans:
            return ChargeLimitStrings(
                title: "充电上限",
                description: "在这里设置 Mac 的充电上限，也可以右键点按菜单栏图标切换。退出 Vorssaint 后，上限仍然有效。",
                unsupported: "需要搭载 Apple 芯片的 Mac 笔记本电脑和 macOS 26.4 或更高版本。",
                pluggedIn: "已接通电源，未充电",
                optimized: "优化电池充电",
                explanation: "即使上限高于 80%，macOS 也可能在 80% 暂停充电。",
                temporary: "明天前保持关闭",
                disable: "关闭",
                suspended: "明天前保持关闭",
                hold: "已暂停充电（优化电池充电）",
                failure: "未能更改充电上限，请在“系统设置”的“电池”中检查。")
        case .zhTW:
            return ChargeLimitStrings(
                title: "充電上限",
                description: "在這裡設定 Mac 的充電上限，也可以按右鍵點選選單列圖示切換。結束 Vorssaint 後，上限仍然有效。",
                unsupported: "需要配備 Apple 晶片的 Mac 筆記型電腦和 macOS 26.4 或以上版本。",
                pluggedIn: "已接上電源，未充電",
                optimized: "最佳化電池充電",
                explanation: "即使上限高於 80%，macOS 仍可能在 80% 暫停充電。",
                temporary: "明天前保持關閉",
                disable: "關閉",
                suspended: "明天前保持關閉",
                hold: "因最佳化電池充電而暫停",
                failure: "無法更改充電上限，請在「系統設定」的「電池」中確認。")
        case .zhHK:
            return ChargeLimitStrings(
                title: "充電上限",
                description: "在此設定 Mac 的充電上限，亦可右鍵點按選單列圖像切換。結束 Vorssaint 後，上限仍然有效。",
                unsupported: "需要配備 Apple 晶片的 Mac 手提電腦及 macOS 26.4 或以上版本。",
                pluggedIn: "已接駁電源，未充電",
                optimized: "最佳化電池充電",
                explanation: "即使上限高於 80%，macOS 亦可能在 80% 暫停充電。",
                temporary: "明天前保持關閉",
                disable: "關閉",
                suspended: "明天前保持關閉",
                hold: "因最佳化電池充電而暫停",
                failure: "無法更改充電上限，請在「系統設定」的「電池」中檢查。")
        case .uk:
            return ChargeLimitStrings(
                title: "Ліміт заряджання",
                description: "Установіть ліміт тут або клацніть правою кнопкою іконку в смузі меню. Ліміт діятиме й після виходу з Vorssaint.",
                unsupported: "Потрібен ноутбук Mac із чипом Apple і macOS 26.4 або новішою версією.",
                pluggedIn: "Живлення підключено, не заряджається",
                optimized: "Оптимізоване заряджання",
                explanation: "macOS може призупинити заряджання на 80% навіть за вищого ліміту.",
                temporary: "Вимкнути до завтра",
                disable: "Вимкнути",
                suspended: "Вимкнено до завтра",
                hold: "Заряджання призупинено для оптимізації",
                failure: "Не вдалося змінити ліміт. Перевірте розділ «Акумулятор» у Системних параметрах.")
        }
    }
}
