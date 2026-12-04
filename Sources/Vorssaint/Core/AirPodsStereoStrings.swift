// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct AirPodsStereoStrings {
    let title, description, instantMic, instantCaption, idle, never: String
    let keepPlaying, sleep, lock, device, automatic, noDevice: String
    let waitingAudio, waitingMic, paused, off, switching, degraded: String
    let permission, limitations, unsupported: String
    let awaitingProfile: String

    var searchTerms: [String] {
        [title, instantMic, idle, keepPlaying, sleep, lock, device,
         "AirPods", "Airband", "Bluetooth", "Stereo HFP", "48 kHz"]
    }

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS: return enUS
        case .ptBR: return ptBR
        case .tr: return tr
        case .ru: return ru
        case .es: return es
        case .sk: return sk
        case .de: return de
        case .fr: return fr
        case .it: return it
        case .ja: return ja
        case .ko: return ko
        case .uk: return uk
        case .zhHans: return zhHans
        case .zhTW: return zhTW
        case .zhHK: return zhHK
        }
    }

    static let enUS = Self(
        title: "AirPods stereo microphone",
        description: "Keep supported AirPods in 48 kHz stereo while using their microphone. Requires macOS 26 or later, Apple silicon and AirPods Pro 2 or later, or AirPods 4.",
        instantMic: "Keep microphone ready",
        instantCaption: "Optional microphone permission. Keeps the Bluetooth input active with all audio streams disabled; no audio is recorded or stored. Uses more AirPods battery.",
        idle: "Pause after inactivity", never: "Never",
        keepPlaying: "Stay active while audio plays", sleep: "Pause on sleep", lock: "Pause on screen lock",
        device: "Headset", automatic: "Follow system output", noDevice: "No supported AirPods on the selected output",
        waitingAudio: "Waiting for playback to pause before switching to 48 kHz",
        waitingMic: "Waiting for the current microphone session to end", paused: "Paused",
        off: "Off", switching: "Switching…", degraded: "High stereo unavailable",
        permission: "Allow microphone access",
        limitations: "Stereo HFP changes the sound tuning and disables Spatial Audio. A stem press may mute calls instead of pausing media. Some Bluetooth devices can reduce the sample rate.",
        unsupported: "Requires macOS 26 or later on Apple silicon",
        awaitingProfile: "Bluetooth switch not confirmed. Start audio, or turn this feature off and on to retry.")

    static let ptBR = Self(
        title: "Microfone estéreo dos AirPods", description: "Mantenha os AirPods compatíveis em estéreo de 48 kHz ao usar o microfone. Requer macOS 26 ou posterior, Apple silicon e AirPods Pro 2 ou posterior, ou AirPods 4.",
        instantMic: "Manter microfone pronto", instantCaption: "Permissão opcional de microfone. Mantém a entrada Bluetooth ativa com todos os fluxos de áudio desativados; não grava nem armazena áudio. Consome mais bateria dos AirPods.",
        idle: "Pausar após inatividade", never: "Nunca", keepPlaying: "Manter ativo durante a reprodução", sleep: "Pausar ao repousar", lock: "Pausar ao bloquear a tela", device: "Fone", automatic: "Seguir saída do sistema", noDevice: "Nenhum AirPods compatível na saída selecionada",
        waitingAudio: "Aguardando pausa na reprodução para mudar para 48 kHz", waitingMic: "Aguardando o fim da sessão do microfone", paused: "Pausado", off: "Desativado", switching: "Alternando…", degraded: "Estéreo de alta qualidade indisponível", permission: "Permitir acesso ao microfone",
        limitations: "O HFP estéreo altera o timbre e desativa o Áudio Espacial. Pressionar a haste pode silenciar chamadas em vez de pausar a mídia. Alguns dispositivos Bluetooth podem reduzir a taxa de amostragem.", unsupported: "Requer macOS 26 ou posterior com Apple silicon",
        awaitingProfile: "Troca Bluetooth não confirmada. Inicie o áudio ou desative e reative este recurso para tentar novamente.")

    static let tr = Self(
        title: "AirPods stereo mikrofon", description: "Mikrofonu kullanırken desteklenen AirPods’u 48 kHz stereoda tutun. macOS 26 veya sonrası, Apple silicon ve AirPods Pro 2 veya sonrası ya da AirPods 4 gerekir.",
        instantMic: "Mikrofonu hazır tut", instantCaption: "İsteğe bağlı mikrofon izni. Tüm ses akışları kapalıyken Bluetooth girişini açık tutar; ses kaydetmez veya saklamaz. AirPods pilini daha fazla tüketir.",
        idle: "Hareketsizlikten sonra duraklat", never: "Asla", keepPlaying: "Ses çalarken etkin kal", sleep: "Uykuda duraklat", lock: "Ekran kilidinde duraklat", device: "Kulaklık", automatic: "Sistem çıkışını izle", noDevice: "Seçilen çıkışta desteklenen AirPods yok",
        waitingAudio: "48 kHz’e geçmek için çalmanın duraklaması bekleniyor", waitingMic: "Geçerli mikrofon oturumunun bitmesi bekleniyor", paused: "Duraklatıldı", off: "Kapalı", switching: "Geçiş yapılıyor…", degraded: "Yüksek stereo kullanılamıyor", permission: "Mikrofon erişimine izin ver",
        limitations: "Stereo HFP ses tonunu değiştirir ve Uzamsal Ses’i kapatır. Sapı sıkmak medyayı duraklatmak yerine aramayı sessize alabilir. Bazı Bluetooth aygıtları örnekleme hızını düşürebilir.", unsupported: "Apple silicon üzerinde macOS 26 veya sonrası gerekir",
        awaitingProfile: "Bluetooth geçişi doğrulanmadı. Sesi başlatın veya yeniden denemek için bu özelliği kapatıp açın.")

    static let ru = Self(
        title: "Стереомикрофон AirPods", description: "Сохраняйте стереозвук 48 кГц на совместимых AirPods при работе микрофона. Требуются macOS 26 или новее, Apple silicon и AirPods Pro 2 или новее либо AirPods 4.",
        instantMic: "Держать микрофон готовым", instantCaption: "Необязательное разрешение на микрофон. Поддерживает вход Bluetooth активным с отключёнными аудиопотоками; звук не записывается и не сохраняется. Увеличивает расход батареи AirPods.",
        idle: "Пауза при бездействии", never: "Никогда", keepPlaying: "Оставаться активным при воспроизведении", sleep: "Пауза при переходе в сон", lock: "Пауза при блокировке экрана", device: "Гарнитура", automatic: "Следовать системному выходу", noDevice: "На выбранном выходе нет совместимых AirPods",
        waitingAudio: "Ожидание паузы воспроизведения для перехода на 48 кГц", waitingMic: "Ожидание завершения текущего сеанса микрофона", paused: "Приостановлено", off: "Выкл.", switching: "Переключение…", degraded: "Высококачественное стерео недоступно", permission: "Разрешить доступ к микрофону",
        limitations: "Stereo HFP меняет характер звучания и отключает пространственное аудио. Нажатие на ножку может выключать микрофон вместо паузы воспроизведения. Некоторые устройства Bluetooth снижают частоту дискретизации.", unsupported: "Требуется macOS 26 или новее на Apple silicon",
        awaitingProfile: "Переключение Bluetooth не подтверждено. Включите звук или выключите и снова включите функцию для повтора.")

    static let es = Self(
        title: "Micrófono estéreo de AirPods", description: "Mantén los AirPods compatibles en estéreo a 48 kHz al usar su micrófono. Requiere macOS 26 o posterior, Apple silicon y AirPods Pro 2 o posteriores, o AirPods 4.",
        instantMic: "Mantener el micrófono listo", instantCaption: "Permiso opcional de micrófono. Mantiene activa la entrada Bluetooth con todos los flujos de audio desactivados; no graba ni almacena audio. Consume más batería de los AirPods.",
        idle: "Pausar por inactividad", never: "Nunca", keepPlaying: "Seguir activo mientras se reproduce audio", sleep: "Pausar al entrar en reposo", lock: "Pausar al bloquear la pantalla", device: "Auriculares", automatic: "Seguir la salida del sistema", noDevice: "No hay AirPods compatibles en la salida seleccionada",
        waitingAudio: "Esperando una pausa de reproducción para cambiar a 48 kHz", waitingMic: "Esperando a que termine la sesión del micrófono", paused: "En pausa", off: "Desactivado", switching: "Cambiando…", degraded: "Estéreo de alta calidad no disponible", permission: "Permitir acceso al micrófono",
        limitations: "Stereo HFP cambia el sonido y desactiva el audio espacial. Pulsar el tallo puede silenciar llamadas en vez de pausar el contenido. Algunos dispositivos Bluetooth pueden reducir la frecuencia de muestreo.", unsupported: "Requiere macOS 26 o posterior en Apple silicon",
        awaitingProfile: "Cambio Bluetooth sin confirmar. Inicia el audio o desactiva y activa esta función para reintentarlo.")

    static let sk = Self(
        title: "Stereo mikrofón AirPods", description: "Zachovajte na podporovaných AirPods stereo 48 kHz pri používaní mikrofónu. Vyžaduje macOS 26 alebo novší, Apple silicon a AirPods Pro 2 alebo novšie či AirPods 4.",
        instantMic: "Udržiavať mikrofón pripravený", instantCaption: "Voliteľné povolenie mikrofónu. Udržiava vstup Bluetooth aktívny so zakázanými zvukovými tokmi; zvuk sa nenahráva ani neukladá. Zvyšuje spotrebu batérie AirPods.",
        idle: "Pozastaviť pri nečinnosti", never: "Nikdy", keepPlaying: "Zostať aktívny počas prehrávania", sleep: "Pozastaviť pri uspatí", lock: "Pozastaviť pri zamknutí obrazovky", device: "Slúchadlá", automatic: "Sledovať systémový výstup", noDevice: "Na zvolenom výstupe nie sú podporované AirPods",
        waitingAudio: "Čaká sa na pauzu prehrávania na prepnutie na 48 kHz", waitingMic: "Čaká sa na ukončenie relácie mikrofónu", paused: "Pozastavené", off: "Vypnuté", switching: "Prepína sa…", degraded: "Vysokokvalitné stereo nie je dostupné", permission: "Povoliť prístup k mikrofónu",
        limitations: "Stereo HFP mení ladenie zvuku a vypína priestorový zvuk. Stlačenie stopky môže stíšiť hovor namiesto pozastavenia médií. Niektoré zariadenia Bluetooth môžu znížiť vzorkovaciu frekvenciu.", unsupported: "Vyžaduje macOS 26 alebo novší na Apple silicon",
        awaitingProfile: "Prepnutie Bluetooth nie je potvrdené. Spustite zvuk alebo funkciu vypnite a zapnite a skúste to znova.")

    static let de = Self(
        title: "AirPods-Stereomikrofon", description: "Behalte mit unterstützten AirPods 48-kHz-Stereo bei, während das Mikrofon verwendet wird. Erfordert macOS 26 oder neuer, Apple silicon und AirPods Pro 2 oder neuer oder AirPods 4.",
        instantMic: "Mikrofon bereithalten", instantCaption: "Optionaler Mikrofonzugriff. Hält den Bluetooth-Eingang bei deaktivierten Audiostreams aktiv; Audio wird weder aufgenommen noch gespeichert. Erhöht den Akkuverbrauch der AirPods.",
        idle: "Bei Inaktivität pausieren", never: "Nie", keepPlaying: "Während der Audiowiedergabe aktiv bleiben", sleep: "Im Ruhezustand pausieren", lock: "Bei Bildschirmsperre pausieren", device: "Headset", automatic: "Systemausgabe folgen", noDevice: "Keine unterstützten AirPods am gewählten Ausgang",
        waitingAudio: "Warte auf eine Wiedergabepause zum Wechsel auf 48 kHz", waitingMic: "Warte auf das Ende der aktuellen Mikrofonsitzung", paused: "Pausiert", off: "Aus", switching: "Wechsel läuft…", degraded: "Hochwertiges Stereo nicht verfügbar", permission: "Mikrofonzugriff erlauben",
        limitations: "Stereo HFP verändert die Klangabstimmung und deaktiviert 3D-Audio. Ein Druck auf den Stiel kann Anrufe stummschalten statt Medien zu pausieren. Manche Bluetooth-Geräte können die Abtastrate verringern.", unsupported: "Erfordert macOS 26 oder neuer auf Apple silicon",
        awaitingProfile: "Bluetooth-Wechsel nicht bestätigt. Starte die Audiowiedergabe oder schalte diese Funktion zum Wiederholen aus und ein.")

    static let fr = Self(
        title: "Microphone stéréo AirPods", description: "Gardez les AirPods compatibles en stéréo 48 kHz pendant l’utilisation du microphone. Nécessite macOS 26 ou ultérieur, Apple silicon et des AirPods Pro 2 ou ultérieurs, ou des AirPods 4.",
        instantMic: "Garder le microphone prêt", instantCaption: "Autorisation du microphone facultative. Maintient l’entrée Bluetooth active avec tous les flux audio désactivés ; aucun son n’est enregistré ni stocké. Consomme davantage la batterie des AirPods.",
        idle: "Pause après inactivité", never: "Jamais", keepPlaying: "Rester actif pendant la lecture audio", sleep: "Pause lors de la mise en veille", lock: "Pause au verrouillage de l’écran", device: "Écouteurs", automatic: "Suivre la sortie du système", noDevice: "Aucun AirPods compatible sur la sortie sélectionnée",
        waitingAudio: "En attente d’une pause de lecture pour passer à 48 kHz", waitingMic: "En attente de la fin de la session du microphone", paused: "En pause", off: "Désactivé", switching: "Changement…", degraded: "Stéréo haute qualité indisponible", permission: "Autoriser l’accès au microphone",
        limitations: "Stereo HFP modifie la signature sonore et désactive l’audio spatial. Une pression sur la tige peut couper le micro d’un appel au lieu de mettre les médias en pause. Certains appareils Bluetooth peuvent réduire la fréquence d’échantillonnage.", unsupported: "Nécessite macOS 26 ou ultérieur sur Apple silicon",
        awaitingProfile: "Changement Bluetooth non confirmé. Lancez l’audio ou désactivez puis réactivez cette fonction pour réessayer.")

    static let it = Self(
        title: "Microfono stereo AirPods", description: "Mantieni gli AirPods compatibili in stereo a 48 kHz mentre usi il microfono. Richiede macOS 26 o successivo, Apple silicon e AirPods Pro 2 o successivi, oppure AirPods 4.",
        instantMic: "Tieni il microfono pronto", instantCaption: "Permesso microfono facoltativo. Mantiene attivo l’ingresso Bluetooth con tutti i flussi audio disabilitati; non registra né conserva audio. Consuma più batteria degli AirPods.",
        idle: "Pausa dopo inattività", never: "Mai", keepPlaying: "Resta attivo durante la riproduzione audio", sleep: "Pausa durante lo stop", lock: "Pausa al blocco dello schermo", device: "Auricolari", automatic: "Segui l’uscita di sistema", noDevice: "Nessun AirPods compatibile sull’uscita selezionata",
        waitingAudio: "In attesa di una pausa per passare a 48 kHz", waitingMic: "In attesa della fine della sessione microfono", paused: "In pausa", off: "Disattivato", switching: "Cambio in corso…", degraded: "Stereo ad alta qualità non disponibile", permission: "Consenti l’accesso al microfono",
        limitations: "Stereo HFP cambia la resa sonora e disabilita l’audio spaziale. Premere lo stelo può silenziare le chiamate invece di mettere in pausa i media. Alcuni dispositivi Bluetooth possono ridurre la frequenza di campionamento.", unsupported: "Richiede macOS 26 o successivo su Apple silicon",
        awaitingProfile: "Passaggio Bluetooth non confermato. Avvia l’audio oppure disattiva e riattiva la funzione per riprovare.")

    static let ja = Self(
        title: "AirPodsステレオマイク", description: "対応AirPodsでマイク使用中も48 kHzステレオを維持します。macOS 26以降、Appleシリコン、AirPods Pro 2以降またはAirPods 4が必要です。",
        instantMic: "マイクを待機状態に保つ", instantCaption: "マイクの許可は任意です。すべての音声ストリームを無効にしてBluetooth入力を維持します。録音や保存はしません。AirPodsのバッテリー消費が増えます。",
        idle: "操作がない場合に一時停止", never: "しない", keepPlaying: "音声再生中は有効にする", sleep: "スリープ時に一時停止", lock: "画面ロック時に一時停止", device: "ヘッドセット", automatic: "システム出力に従う", noDevice: "選択した出力に対応AirPodsがありません",
        waitingAudio: "48 kHzへの切り替えに再生の一時停止を待っています", waitingMic: "現在のマイクセッションの終了を待っています", paused: "一時停止中", off: "オフ", switching: "切り替え中…", degraded: "高品質ステレオを利用できません", permission: "マイクへのアクセスを許可",
        limitations: "ステレオHFPでは音の調整が変わり、空間オーディオが無効になります。ステムを押すと再生停止の代わりに通話が消音される場合があります。一部のBluetooth機器はサンプルレートを下げることがあります。", unsupported: "Appleシリコン搭載MacとmacOS 26以降が必要です",
        awaitingProfile: "Bluetoothの切り替えを確認できません。音声を再生するか、この機能をオフにしてから再度オンにしてください。")

    static let ko = Self(
        title: "AirPods 스테레오 마이크", description: "지원되는 AirPods에서 마이크를 사용하는 동안 48 kHz 스테레오를 유지합니다. macOS 26 이상, Apple silicon 및 AirPods Pro 2 이상 또는 AirPods 4가 필요합니다.",
        instantMic: "마이크 준비 상태 유지", instantCaption: "마이크 권한은 선택 사항입니다. 모든 오디오 스트림을 비활성화한 채 Bluetooth 입력을 유지하며 녹음하거나 저장하지 않습니다. AirPods 배터리를 더 사용합니다.",
        idle: "비활성 상태에서 일시 정지", never: "안 함", keepPlaying: "오디오 재생 중 활성 상태 유지", sleep: "잠자기 시 일시 정지", lock: "화면 잠금 시 일시 정지", device: "헤드셋", automatic: "시스템 출력 따르기", noDevice: "선택한 출력에 지원되는 AirPods가 없습니다",
        waitingAudio: "48 kHz로 전환하기 위해 재생 일시 정지를 기다리는 중", waitingMic: "현재 마이크 세션이 끝나기를 기다리는 중", paused: "일시 정지됨", off: "끔", switching: "전환 중…", degraded: "고품질 스테레오를 사용할 수 없음", permission: "마이크 접근 허용",
        limitations: "스테레오 HFP는 음색을 바꾸고 공간 음향을 비활성화합니다. 스템을 누르면 미디어 일시 정지 대신 통화가 음소거될 수 있습니다. 일부 Bluetooth 기기는 샘플률을 낮출 수 있습니다.", unsupported: "Apple silicon에서 macOS 26 이상 필요",
        awaitingProfile: "Bluetooth 전환이 확인되지 않았습니다. 오디오를 재생하거나 이 기능을 껐다 켜서 다시 시도하세요.")

    static let uk = Self(
        title: "Стереомікрофон AirPods", description: "Зберігайте стереозвук 48 кГц на сумісних AirPods під час роботи мікрофона. Потрібні macOS 26 або новіша, Apple silicon та AirPods Pro 2 або новіші чи AirPods 4.",
        instantMic: "Тримати мікрофон напоготові", instantCaption: "Необов’язковий дозвіл мікрофона. Зберігає вхід Bluetooth активним із вимкненими аудіопотоками; звук не записується й не зберігається. Збільшує витрату батареї AirPods.",
        idle: "Пауза за відсутності дій", never: "Ніколи", keepPlaying: "Залишатися активним під час відтворення", sleep: "Пауза під час сну", lock: "Пауза при блокуванні екрана", device: "Гарнітура", automatic: "Слідувати за системним виходом", noDevice: "На вибраному виході немає сумісних AirPods",
        waitingAudio: "Очікування паузи відтворення для переходу на 48 кГц", waitingMic: "Очікування завершення поточного сеансу мікрофона", paused: "Призупинено", off: "Вимкнено", switching: "Перемикання…", degraded: "Високоякісне стерео недоступне", permission: "Дозволити доступ до мікрофона",
        limitations: "Stereo HFP змінює характер звучання та вимикає просторове аудіо. Натискання ніжки може вимикати мікрофон замість паузи медіа. Деякі пристрої Bluetooth можуть знизити частоту дискретизації.", unsupported: "Потрібна macOS 26 або новіша на Apple silicon",
        awaitingProfile: "Перемикання Bluetooth не підтверджено. Увімкніть звук або вимкніть і знову ввімкніть функцію для повтору.")

    static let zhHans = Self(
        title: "AirPods 立体声麦克风", description: "使用麦克风时，让兼容的 AirPods 保持 48 kHz 立体声。需要 macOS 26 或更新版本、Apple 芯片，以及 AirPods Pro 2 或后续机型，或 AirPods 4。",
        instantMic: "保持麦克风就绪", instantCaption: "麦克风权限可选。在禁用所有音频流的情况下保持蓝牙输入活跃，不录制或存储音频。会增加 AirPods 耗电量。",
        idle: "闲置后暂停", never: "永不", keepPlaying: "播放音频时保持活跃", sleep: "睡眠时暂停", lock: "锁屏时暂停", device: "耳机", automatic: "跟随系统输出", noDevice: "所选输出中没有兼容的 AirPods",
        waitingAudio: "等待播放暂停后切换至 48 kHz", waitingMic: "等待当前麦克风会话结束", paused: "已暂停", off: "关闭", switching: "正在切换…", degraded: "高品质立体声不可用", permission: "允许访问麦克风",
        limitations: "立体声 HFP 会改变音色并关闭空间音频。按压耳机柄可能会将通话静音，而不是暂停媒体。某些蓝牙设备可能会降低采样率。", unsupported: "需要搭载 Apple 芯片的 Mac 和 macOS 26 或更新版本",
        awaitingProfile: "蓝牙切换尚未确认。请播放音频，或关闭并重新开启此功能以重试。")

    static let zhTW = Self(
        title: "AirPods 立體聲麥克風", description: "使用麥克風時，讓相容的 AirPods 保持 48 kHz 立體聲。需要 macOS 26 或以上版本、Apple 晶片，以及 AirPods Pro 2 或後續機型，或 AirPods 4。",
        instantMic: "保持麥克風就緒", instantCaption: "麥克風權限為選用。在停用所有音訊串流的情況下保持藍牙輸入運作，不錄製或儲存音訊。會增加 AirPods 耗電量。",
        idle: "閒置後暫停", never: "永不", keepPlaying: "播放音訊時保持運作", sleep: "睡眠時暫停", lock: "鎖定螢幕時暫停", device: "耳機", automatic: "跟隨系統輸出", noDevice: "所選輸出中沒有相容的 AirPods",
        waitingAudio: "等待播放暫停後切換至 48 kHz", waitingMic: "等待目前的麥克風工作階段結束", paused: "已暫停", off: "關閉", switching: "正在切換…", degraded: "高品質立體聲無法使用", permission: "允許存取麥克風",
        limitations: "立體聲 HFP 會改變音色並關閉空間音訊。按壓耳機柄可能會將通話靜音，而非暫停媒體。部分藍牙裝置可能會降低取樣率。", unsupported: "需要配備 Apple 晶片的 Mac 及 macOS 26 或以上版本",
        awaitingProfile: "尚未確認藍牙切換。請播放音訊，或關閉再重新開啟此功能以重試。")

    static let zhHK = Self(
        title: "AirPods 立體聲咪高峰", description: "使用咪高峰時，讓兼容的 AirPods 保持 48 kHz 立體聲。需要 macOS 26 或以上版本、Apple 晶片，以及 AirPods Pro 2 或後續型號，或 AirPods 4。",
        instantMic: "保持咪高峰就緒", instantCaption: "咪高峰權限為選用。在停用所有音訊串流的情況下保持藍牙輸入運作，不錄製或儲存音訊。會增加 AirPods 耗電量。",
        idle: "閒置後暫停", never: "永不", keepPlaying: "播放音訊時保持運作", sleep: "睡眠時暫停", lock: "鎖定螢幕時暫停", device: "耳機", automatic: "跟隨系統輸出", noDevice: "所選輸出沒有兼容的 AirPods",
        waitingAudio: "等待播放暫停後切換至 48 kHz", waitingMic: "等待目前的咪高峰工作階段結束", paused: "已暫停", off: "關閉", switching: "正在切換…", degraded: "無法使用高品質立體聲", permission: "允許取用咪高峰",
        limitations: "立體聲 HFP 會改變音色並關閉空間音訊。按壓耳機柄可能會將通話靜音，而不是暫停媒體。部分藍牙裝置可能會降低取樣率。", unsupported: "需要配備 Apple 晶片的 Mac 及 macOS 26 或以上版本",
        awaitingProfile: "尚未確認藍牙切換。請播放音訊，或關閉再重新開啟此功能以重試。")
}
