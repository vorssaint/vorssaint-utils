// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct FactoryResetStrings {
    let dangerZone: String
    let title: String
    let description: String
    let confirmTitle: String
    let confirmBody: String
    let configFileNotice: String
    let keepPermissions: String
    let completeReset: String
    let failedTitle: String
    let anotherInstanceRunning: String
    let restoreFailed: String
    let configurationInsideResetData: String
}

extension FeatureStrings {
    static func factoryReset(_ language: AppLanguage) -> FactoryResetStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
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
        case .ca: return .ca
        }
    }
}

extension FactoryResetStrings {
    static let enUS = FactoryResetStrings(
        dangerZone: "Danger Zone",
        title: "Factory Reset",
        description: "Erase Vorssaint’s settings and local data. The app stays installed and opens with its defaults next time.",
        confirmTitle: "Reset Vorssaint to factory settings?",
        confirmBody: "Both options erase your settings and local app data, including clipboard history and Scratchpad notes, then quit Vorssaint. Complete Reset also revokes Vorssaint’s macOS privacy permissions.",
        configFileNotice: "Your XDG settings file will be renamed and kept as a backup.",
        keepPermissions: "Keep Permissions",
        completeReset: "Complete Reset",
        failedTitle: "Factory reset stopped",
        anotherInstanceRunning: "Another copy of Vorssaint is running. Quit the other copy and try again.",
        restoreFailed: "Vorssaint couldn’t restore a system setting it changed. Reconnect any affected devices, open the lid if it’s closed, and try again.",
        configurationInsideResetData: "Move the launch settings file or the file it links to outside Vorssaint’s data folders, then try again."
    )

    static let nl = FactoryResetStrings(
        dangerZone: "Gevarenzone",
        title: "Herstel fabrieksinstellingen",
        description: "Wis de instellingen en lokale gegevens van Vorssaint. De app blijft geïnstalleerd en gebruikt de volgende keer de standaardinstellingen.",
        confirmTitle: "Vorssaint terugzetten naar de fabrieksinstellingen?",
        confirmBody: "Beide opties wissen je instellingen en lokale appgegevens, waaronder je klembordgeschiedenis en je notities in Kladblok. Daarna stopt Vorssaint. Als je ‘Herstel volledig’ kiest, worden ook de privacytoestemmingen van Vorssaint in macOS ingetrokken.",
        configFileNotice: "Je XDG-instellingenbestand krijgt een andere naam en blijft als reservekopie bewaard.",
        keepPermissions: "Behoud toestemmingen",
        completeReset: "Herstel volledig",
        failedTitle: "Herstel van de fabrieksinstellingen gestopt",
        anotherInstanceRunning: "Er is nog een exemplaar van Vorssaint actief. Sluit het andere exemplaar en probeer het opnieuw.",
        restoreFailed: "Vorssaint kon een gewijzigde systeeminstelling niet herstellen. Sluit de betrokken apparaten weer aan, open het deksel als het dicht is en probeer het opnieuw.",
        configurationInsideResetData: "Verplaats het opstartinstellingenbestand of het bestand waarnaar het verwijst naar een locatie buiten de gegevensmappen van Vorssaint. Probeer het daarna opnieuw."
    )

    static let ptBR = FactoryResetStrings(
        dangerZone: "Zona de perigo",
        title: "Restaurar padrões de fábrica",
        description: "Apague os ajustes e os dados locais do Vorssaint. O app continuará instalado e usará os ajustes padrão na próxima vez que você o abrir.",
        confirmTitle: "Restaurar os padrões de fábrica do Vorssaint?",
        confirmBody: "As duas opções apagam os ajustes e os dados locais do app, incluindo o histórico da área de transferência e as notas do Rascunho. Em seguida, o Vorssaint é encerrado. A restauração completa também revoga as permissões de privacidade do Vorssaint no macOS.",
        configFileNotice: "O arquivo de configurações XDG será renomeado e guardado como backup.",
        keepPermissions: "Manter permissões",
        completeReset: "Restauração completa",
        failedTitle: "Restauração de fábrica interrompida",
        anotherInstanceRunning: "Outra cópia do Vorssaint está em execução. Encerre a outra cópia e tente novamente.",
        restoreFailed: "O Vorssaint não conseguiu restaurar um ajuste do sistema que ele alterou. Reconecte os dispositivos afetados, abra a tampa se estiver fechada e tente novamente.",
        configurationInsideResetData: "Mova o arquivo de configurações de inicialização ou o arquivo para o qual ele aponta para fora das pastas de dados do Vorssaint e tente novamente."
    )

    static let tr = FactoryResetStrings(
        dangerZone: "Tehlikeli işlemler",
        title: "Fabrika ayarlarına sıfırla",
        description: "Vorssaint’in ayarlarını ve yerel verilerini siler. Uygulama yüklü kalır ve bir sonraki açılışta varsayılan ayarları kullanır.",
        confirmTitle: "Vorssaint fabrika ayarlarına sıfırlansın mı?",
        confirmBody: "Her iki seçenek de ayarlarınızı ve pano geçmişi ile Karalama Defteri notları dahil yerel uygulama verilerini siler. Ardından Vorssaint kapanır. Tam sıfırlama, Vorssaint’e macOS’te verdiğiniz gizlilik izinlerini de kaldırır.",
        configFileNotice: "XDG ayar dosyanız yeniden adlandırılarak yedek olarak saklanacak.",
        keepPermissions: "İzinleri koru",
        completeReset: "Tam sıfırlama",
        failedTitle: "Fabrika ayarlarına sıfırlama durduruldu",
        anotherInstanceRunning: "Vorssaint’in başka bir kopyası çalışıyor. Diğer kopyayı kapatıp yeniden deneyin.",
        restoreFailed: "Vorssaint değiştirdiği bir sistem ayarını geri yükleyemedi. Etkilenen aygıtları yeniden bağlayın, kapak kapalıysa açın ve tekrar deneyin.",
        configurationInsideResetData: "Başlangıç ayarları dosyasını veya bağlantının işaret ettiği dosyayı Vorssaint’in veri klasörlerinin dışına taşıyıp yeniden deneyin."
    )

    static let ru = FactoryResetStrings(
        dangerZone: "Опасные действия",
        title: "Сброс до заводских настроек",
        description: "Удаляет настройки и локальные данные Vorssaint. Приложение останется установленным и при следующем запуске откроется с настройками по умолчанию.",
        confirmTitle: "Сбросить Vorssaint до заводских настроек?",
        confirmBody: "При любом варианте сброса настройки и локальные данные приложения, включая историю буфера обмена и заметки в Черновике, будут удалены. Затем Vorssaint завершит работу. Полный сброс также отзовёт разрешения, выданные Vorssaint в настройках конфиденциальности macOS.",
        configFileNotice: "Файл настроек XDG будет переименован и сохранён как резервная копия.",
        keepPermissions: "Сохранить разрешения",
        completeReset: "Полный сброс",
        failedTitle: "Сброс до заводских настроек остановлен",
        anotherInstanceRunning: "Запущена другая копия Vorssaint. Завершите её работу и повторите попытку.",
        restoreFailed: "Не удалось восстановить системную настройку, которую изменил Vorssaint. Подключите затронутые устройства, откройте крышку, если она закрыта, и повторите попытку.",
        configurationInsideResetData: "Переместите файл настроек запуска или файл, на который он ссылается, за пределы папок данных Vorssaint и повторите попытку."
    )

    static let es = FactoryResetStrings(
        dangerZone: "Zona de peligro",
        title: "Restablecer ajustes de fábrica",
        description: "Borra los ajustes y los datos locales de Vorssaint. La app seguirá instalada y usará los ajustes predeterminados la próxima vez que la abras.",
        confirmTitle: "¿Restablecer los ajustes de fábrica de Vorssaint?",
        confirmBody: "Ambas opciones borran tus ajustes y los datos locales de la app, incluidos el historial del portapapeles y las notas de Borrador. Después, Vorssaint se cierra. El restablecimiento completo también revoca los permisos de privacidad de Vorssaint en macOS.",
        configFileNotice: "El archivo de ajustes XDG se renombrará y se conservará como copia de seguridad.",
        keepPermissions: "Conservar permisos",
        completeReset: "Restablecimiento completo",
        failedTitle: "Se ha detenido el restablecimiento de fábrica",
        anotherInstanceRunning: "Hay otra copia de Vorssaint en ejecución. Cierra la otra copia y vuelve a intentarlo.",
        restoreFailed: "Vorssaint no ha podido restaurar un ajuste del sistema que había cambiado. Vuelve a conectar los dispositivos afectados, abre la tapa si está cerrada e inténtalo de nuevo.",
        configurationInsideResetData: "Mueve el archivo de ajustes de inicio o el archivo al que apunta fuera de las carpetas de datos de Vorssaint y vuelve a intentarlo."
    )

    static let sk = FactoryResetStrings(
        dangerZone: "Nebezpečné akcie",
        title: "Obnoviť výrobné nastavenia",
        description: "Vymaže nastavenia a miestne dáta aplikácie Vorssaint. Aplikácia zostane nainštalovaná a pri ďalšom spustení použije predvolené nastavenia.",
        confirmTitle: "Obnoviť výrobné nastavenia aplikácie Vorssaint?",
        confirmBody: "Obe možnosti vymažú vaše nastavenia a miestne dáta aplikácie vrátane histórie schránky a poznámok v Poznámkovom bloku. Potom sa Vorssaint ukončí. Úplné obnovenie tiež odoberie povolenia udelené aplikácii Vorssaint v nastaveniach súkromia macOS.",
        configFileNotice: "Súbor nastavení XDG sa premenuje a uloží ako záloha.",
        keepPermissions: "Ponechať povolenia",
        completeReset: "Úplné obnovenie",
        failedTitle: "Obnovenie výrobných nastavení sa zastavilo",
        anotherInstanceRunning: "Je spustená ďalšia kópia aplikácie Vorssaint. Ukončite ju a skúste to znova.",
        restoreFailed: "Aplikácii Vorssaint sa nepodarilo obnoviť systémové nastavenie, ktoré zmenila. Znova pripojte dotknuté zariadenia, otvorte veko, ak je zatvorené, a skúste to znova.",
        configurationInsideResetData: "Presuňte súbor nastavení spustenia alebo súbor, na ktorý odkazuje, mimo priečinkov s dátami aplikácie Vorssaint a skúste to znova."
    )

    static let cs = FactoryResetStrings(
        dangerZone: "Nebezpečné akce",
        title: "Obnovit tovární nastavení",
        description: "Smaže nastavení a místní data aplikace Vorssaint. Aplikace zůstane nainstalovaná a při příštím spuštění použije výchozí nastavení.",
        confirmTitle: "Obnovit tovární nastavení aplikace Vorssaint?",
        confirmBody: "Obě možnosti smažou vaše nastavení a místní data aplikace včetně historie schránky a poznámek v Poznámkovém bloku. Poté se Vorssaint ukončí. Úplné obnovení navíc odebere oprávnění udělená aplikaci Vorssaint v nastavení soukromí macOS.",
        configFileNotice: "Váš soubor nastavení XDG se přejmenuje a zůstane uložený jako záloha.",
        keepPermissions: "Ponechat oprávnění",
        completeReset: "Úplné obnovení",
        failedTitle: "Obnovení továrního nastavení bylo zastaveno",
        anotherInstanceRunning: "Je spuštěna další kopie aplikace Vorssaint. Ukončete ji a zkuste to znovu.",
        restoreFailed: "Aplikaci Vorssaint se nepodařilo obnovit systémové nastavení, které změnila. Znovu připojte dotčená zařízení, otevřete víko, pokud je zavřené, a zkuste to znovu.",
        configurationInsideResetData: "Přesuňte soubor s nastavením spuštění nebo soubor, na který odkazuje, mimo složky s daty aplikace Vorssaint a zkuste to znovu."
    )

    static let de = FactoryResetStrings(
        dangerZone: "Gefahrenbereich",
        title: "Auf Werkseinstellungen zurücksetzen",
        description: "Löscht die Einstellungen und lokalen Daten von Vorssaint. Die App bleibt installiert und startet beim nächsten Öffnen mit den Standardeinstellungen.",
        confirmTitle: "Vorssaint auf Werkseinstellungen zurücksetzen?",
        confirmBody: "Beide Optionen löschen deine Einstellungen und lokalen App-Daten, einschließlich des Zwischenablageverlaufs und der Notizen im Schmierzettel. Danach wird Vorssaint beendet. Beim vollständigen Zurücksetzen werden auch die Berechtigungen widerrufen, die du Vorssaint in den Datenschutzeinstellungen von macOS erteilt hast.",
        configFileNotice: "Deine XDG-Einstellungsdatei wird umbenannt und als Sicherungskopie aufbewahrt.",
        keepPermissions: "Berechtigungen behalten",
        completeReset: "Vollständig zurücksetzen",
        failedTitle: "Zurücksetzen auf Werkseinstellungen gestoppt",
        anotherInstanceRunning: "Eine weitere Kopie von Vorssaint läuft. Beende die andere Kopie und versuche es erneut.",
        restoreFailed: "Vorssaint konnte eine geänderte Systemeinstellung nicht wiederherstellen. Schließe die betroffenen Geräte wieder an, öffne bei geschlossenem MacBook den Deckel und versuche es erneut.",
        configurationInsideResetData: "Verschiebe die beim Start gelesene Einstellungsdatei oder die Datei, auf die sie verweist, aus den Datenordnern von Vorssaint und versuche es erneut."
    )

    static let fr = FactoryResetStrings(
        dangerZone: "Zone de danger",
        title: "Rétablir les réglages d’usine",
        description: "Efface les réglages et les données locales de Vorssaint. L’app reste installée et utilisera ses réglages par défaut à la prochaine ouverture.",
        confirmTitle: "Rétablir les réglages d’usine de Vorssaint ?",
        confirmBody: "Les deux options effacent vos réglages et les données locales de l’app, y compris l’historique du presse-papiers et les notes de Brouillon. Vorssaint se ferme ensuite. La réinitialisation complète révoque également les autorisations accordées à Vorssaint dans les réglages de confidentialité de macOS.",
        configFileNotice: "Votre fichier de réglages XDG sera renommé et conservé comme copie de sauvegarde.",
        keepPermissions: "Conserver les autorisations",
        completeReset: "Réinitialisation complète",
        failedTitle: "Réinitialisation interrompue",
        anotherInstanceRunning: "Une autre copie de Vorssaint est ouverte. Quittez l’autre copie et réessayez.",
        restoreFailed: "Vorssaint n’a pas pu rétablir un réglage système qu’il avait modifié. Rebranchez les appareils concernés, ouvrez le capot s’il est fermé et réessayez.",
        configurationInsideResetData: "Déplacez le fichier de réglages lu au démarrage ou le fichier vers lequel il pointe hors des dossiers de données de Vorssaint, puis réessayez."
    )

    static let it = FactoryResetStrings(
        dangerZone: "Zona di pericolo",
        title: "Ripristina impostazioni di fabbrica",
        description: "Cancella le impostazioni e i dati locali di Vorssaint. L’app resta installata e al prossimo avvio userà le impostazioni predefinite.",
        confirmTitle: "Ripristinare le impostazioni di fabbrica di Vorssaint?",
        confirmBody: "Entrambe le opzioni cancellano le impostazioni e i dati locali dell’app, inclusi la cronologia degli appunti e le note di Bozza. Vorssaint si chiuderà al termine. Il ripristino completo revoca anche le autorizzazioni concesse a Vorssaint nelle impostazioni di privacy di macOS.",
        configFileNotice: "Il file delle impostazioni XDG verrà rinominato e conservato come copia di backup.",
        keepPermissions: "Mantieni autorizzazioni",
        completeReset: "Ripristino completo",
        failedTitle: "Ripristino delle impostazioni di fabbrica interrotto",
        anotherInstanceRunning: "È in esecuzione un’altra copia di Vorssaint. Chiudi l’altra copia e riprova.",
        restoreFailed: "Vorssaint non ha potuto ripristinare un’impostazione di sistema che aveva modificato. Ricollega i dispositivi interessati, apri il coperchio se è chiuso e riprova.",
        configurationInsideResetData: "Sposta il file delle impostazioni di avvio o il file a cui punta fuori dalle cartelle dei dati di Vorssaint e riprova."
    )

    static let ja = FactoryResetStrings(
        dangerZone: "注意が必要な操作",
        title: "初期設定に戻す",
        description: "Vorssaintの設定とローカルデータを消去します。アプリはインストールされたまま、次回は初期設定で起動します。",
        confirmTitle: "Vorssaintを初期設定に戻しますか？",
        confirmBody: "どちらを選んでも、設定とアプリのローカルデータ（クリップボード履歴、クイックメモの内容など）を消去してからVorssaintを終了します。「完全にリセット」を選ぶと、macOSのプライバシー設定でVorssaintに付与した権限も取り消されます。",
        configFileNotice: "XDG設定ファイルは名前を変更してバックアップとして保存します。",
        keepPermissions: "権限を保持",
        completeReset: "完全にリセット",
        failedTitle: "初期設定へのリセットが中断されました",
        anotherInstanceRunning: "別のVorssaintが起動しています。そちらを終了してからやり直してください。",
        restoreFailed: "Vorssaintが変更したシステム設定を元に戻せませんでした。該当するデバイスを接続し直し、Macの蓋が閉じている場合は開いてからやり直してください。",
        configurationInsideResetData: "起動時に読み込む設定ファイル、またはそのリンク先のファイルをVorssaintのデータフォルダの外に移動してからやり直してください。"
    )

    static let ko = FactoryResetStrings(
        dangerZone: "주의가 필요한 작업",
        title: "초기 설정으로 재설정",
        description: "Vorssaint의 설정과 로컬 데이터를 지웁니다. 앱은 설치된 상태로 유지되며 다음에 열 때 기본 설정으로 시작합니다.",
        confirmTitle: "Vorssaint를 초기 설정으로 재설정할까요?",
        confirmBody: "어느 쪽을 선택해도 설정과 로컬 앱 데이터(클립보드 기록, 빠른 메모 등)를 지운 후 Vorssaint가 종료됩니다. ‘완전히 재설정’을 선택하면 macOS 개인정보 보호 설정에서 Vorssaint에 부여한 권한도 취소됩니다.",
        configFileNotice: "XDG 설정 파일의 이름을 변경하여 백업으로 보관합니다.",
        keepPermissions: "권한 유지",
        completeReset: "완전히 재설정",
        failedTitle: "초기 설정으로 재설정하는 작업이 중단됨",
        anotherInstanceRunning: "Vorssaint의 다른 복사본이 실행 중입니다. 다른 복사본을 종료한 후 다시 시도하세요.",
        restoreFailed: "Vorssaint가 변경한 시스템 설정을 복원하지 못했습니다. 관련 기기를 다시 연결하고 Mac의 덮개가 닫혀 있다면 연 후 다시 시도하세요.",
        configurationInsideResetData: "시작 시 읽는 설정 파일이나 해당 파일이 가리키는 파일을 Vorssaint의 데이터 폴더 밖으로 옮긴 후 다시 시도하세요."
    )

    static let zhHans = FactoryResetStrings(
        dangerZone: "危险操作",
        title: "恢复出厂设置",
        description: "清除 Vorssaint 的设置和本地数据。应用会保留在 Mac 上，下次打开时将使用默认设置。",
        confirmTitle: "要将 Vorssaint 恢复为出厂设置吗？",
        confirmBody: "两种方式都会清除设置和本地应用数据，包括剪贴板历史和草稿板笔记，然后退出 Vorssaint。选择“完全重置”还会撤销你在 macOS 隐私设置中授予 Vorssaint 的权限。",
        configFileNotice: "你的 XDG 设置文件将被重命名并保留为备份。",
        keepPermissions: "保留权限",
        completeReset: "完全重置",
        failedTitle: "恢复出厂设置已停止",
        anotherInstanceRunning: "另一个 Vorssaint 副本正在运行。请退出另一个副本后重试。",
        restoreFailed: "Vorssaint 无法还原它更改过的一项系统设置。请重新连接受影响的设备，如果 Mac 的上盖已合上，请打开上盖，然后重试。",
        configurationInsideResetData: "请将启动时读取的设置文件或它所指向的文件移到 Vorssaint 数据文件夹之外，然后重试。"
    )

    static let zhTW = FactoryResetStrings(
        dangerZone: "危險操作",
        title: "回復原廠設定",
        description: "清除 Vorssaint 的設定和本機資料。App 會保留在 Mac 上，下次開啟時會使用預設值。",
        confirmTitle: "要將 Vorssaint 回復為原廠設定嗎？",
        confirmBody: "兩種方式都會清除設定和 App 的本機資料，包含剪貼板歷史和草稿板筆記，然後結束 Vorssaint。選擇「完整重置」也會撤銷你在 macOS 隱私權設定中授予 Vorssaint 的權限。",
        configFileNotice: "你的 XDG 設定檔會重新命名並保留為備份。",
        keepPermissions: "保留權限",
        completeReset: "完整重置",
        failedTitle: "回復原廠設定已中止",
        anotherInstanceRunning: "另一個 Vorssaint 副本正在執行。請結束另一個副本後再試一次。",
        restoreFailed: "Vorssaint 無法回復先前更改的一項系統設定。請重新連接受影響的裝置，如果 Mac 的上蓋已闔上，請打開上蓋後再試一次。",
        configurationInsideResetData: "請將啟動時讀取的設定檔或其連結指向的檔案移至 Vorssaint 資料檔案夾以外，再試一次。"
    )

    static let zhHK = FactoryResetStrings(
        dangerZone: "危險操作",
        title: "還原原廠設定",
        description: "清除 Vorssaint 的設定及本機資料。App 會保留在 Mac 上，下次開啟時會使用預設設定。",
        confirmTitle: "要將 Vorssaint 還原為原廠設定嗎？",
        confirmBody: "兩個選項都會清除設定及 App 的本機資料，包括剪貼板記錄和草稿板筆記，然後結束 Vorssaint。選擇「完整重設」亦會撤銷你在 macOS 私隱設定中授予 Vorssaint 的權限。",
        configFileNotice: "你的 XDG 設定檔會重新命名並保留作備份。",
        keepPermissions: "保留權限",
        completeReset: "完整重設",
        failedTitle: "還原原廠設定已中止",
        anotherInstanceRunning: "另一個 Vorssaint 副本正在執行。請結束另一個副本後再試一次。",
        restoreFailed: "Vorssaint 無法還原先前更改的一項系統設定。請重新連接受影響的裝置，如 Mac 的機蓋已合上，請打開機蓋後再試一次。",
        configurationInsideResetData: "請將啟動時讀取的設定檔或其連結指向的檔案移至儲存 Vorssaint 資料的檔案夾以外，再試一次。"
    )

    static let uk = FactoryResetStrings(
        dangerZone: "Небезпечні дії",
        title: "Скинути до заводських налаштувань",
        description: "Видаляє налаштування й локальні дані Vorssaint. Програма залишиться встановленою й під час наступного запуску використає типові налаштування.",
        confirmTitle: "Скинути Vorssaint до заводських налаштувань?",
        confirmBody: "Обидва варіанти видаляють налаштування та локальні дані програми, зокрема історію буфера обміну й нотатки в Нотатнику. Після цього Vorssaint завершить роботу. Повне скидання також відкличе дозволи, надані Vorssaint у налаштуваннях приватності macOS.",
        configFileNotice: "Ваш файл налаштувань XDG буде перейменовано та збережено як резервну копію.",
        keepPermissions: "Зберегти дозволи",
        completeReset: "Повне скидання",
        failedTitle: "Скидання до заводських налаштувань зупинено",
        anotherInstanceRunning: "Запущено іншу копію Vorssaint. Закрийте її та спробуйте ще раз.",
        restoreFailed: "Не вдалося відновити системне налаштування, яке змінив Vorssaint. Знову під’єднайте відповідні пристрої, відкрийте кришку, якщо вона закрита, і спробуйте ще раз.",
        configurationInsideResetData: "Перемістіть файл налаштувань запуску або файл, на який він посилається, за межі папок даних Vorssaint і спробуйте ще раз."
    )

    static let ca = FactoryResetStrings(
        dangerZone: "Zona de perill",
        title: "Restableix la configuració de fàbrica",
        description: "Esborra la configuració i les dades locals de Vorssaint. L’app continuarà instal·lada i s’obrirà amb la configuració per omissió la pròxima vegada.",
        confirmTitle: "Vols restablir la configuració de fàbrica de Vorssaint?",
        confirmBody: "Totes dues opcions esborren la configuració i les dades locals de l’app, inclosos l’historial del porta-retalls i les notes del Bloc de notes. Després, Vorssaint es tanca. Si tries «Restabliment complet», també es revocaran els permisos de privacitat que has concedit a Vorssaint al macOS.",
        configFileNotice: "L’arxiu de configuració XDG es desarà amb un altre nom com a còpia de seguretat.",
        keepPermissions: "Conserva els permisos",
        completeReset: "Restabliment complet",
        failedTitle: "S’ha aturat el restabliment de la configuració de fàbrica",
        anotherInstanceRunning: "Hi ha una altra còpia de Vorssaint en execució. Tanca-la i torna-ho a provar.",
        restoreFailed: "Vorssaint no ha pogut restaurar un ajust del sistema que havia modificat. Torna a connectar els dispositius afectats, obre la tapa si és tancada i torna-ho a provar.",
        configurationInsideResetData: "Mou l’arxiu de configuració d’inici o l’arxiu al qual apunta fora de les carpetes de dades de Vorssaint i torna-ho a provar."
    )
}
