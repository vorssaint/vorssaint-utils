// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct WaterReminderStrings {
    let title: String
    let message: String
    let hint: String
    let interval: String
    let fullscreen: String
    let quietHours, microphone: String
    let sound: String
    let snooze: String
    let snoozeLong: String
    let sip, droplet, bubbles, pour, system, listen: String

    func name(for tone: WaterReminderTone) -> String {
        switch tone {
        case .sip: return sip
        case .droplet: return droplet
        case .bubbles: return bubbles
        case .pour: return pour
        case .pop, .bottle, .glass: return tone.rawValue
        case .system: return system
        }
    }

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS: return Self(
            title: "Take a sip", message: "Take a sip now",
            hint: "A 3-second bubble in the Dynamic Island. Use snooze to pause it during Focus.",
            interval: "Remind me every", fullscreen: "Skip in full screen",
            quietHours: "Quiet hours (10 PM–7 AM)", microphone: "Skip when the mic is in use", sound: "Play a sound",
            snooze: "Snooze for 1 hour", snoozeLong: "Snooze for 3 hours",
            sip: "Sip bubbles", droplet: "Droplet", bubbles: "Bubbling water", pour: "Gentle pour",
            system: "System default", listen: "Play sample")
        case .nl: return Self(
            title: "Waterherinneringen", message: "Tijd voor een slok water.",
            hint: "Een melding van 3 seconden in het Dynamic Island. Stel uit tijdens Focus.",
            interval: "Herinner me elke", fullscreen: "Overslaan bij volledig scherm",
            quietHours: "Stille uren (22:00–07:00)", microphone: "Overslaan bij microfoongebruik", sound: "Geluid afspelen",
            snooze: "1 uur uitstellen", snoozeLong: "3 uur uitstellen",
            sip: "Slokje", droplet: "Druppel", bubbles: "Borrelend water", pour: "Zacht schenken",
            system: "Systeemstandaard", listen: "Voorbeeld afspelen")
        case .ptBR: return Self(
            title: "Lembretes de hidratação", message: "Hora de beber água.",
            hint: "Um aviso de 3 segundos na Ilha Dinâmica. Adie durante o Foco.",
            interval: "Lembrar a cada", fullscreen: "Ignorar em tela cheia",
            quietHours: "Horário silencioso (22h–7h)", microphone: "Pular com microfone em uso", sound: "Reproduzir som",
            snooze: "Adiar por 1 hora", snoozeLong: "Adiar por 3 horas",
            sip: "Gole", droplet: "Gota", bubbles: "Água borbulhando", pour: "Água caindo",
            system: "Padrão do sistema", listen: "Ouvir amostra")
        case .tr: return Self(
            title: "Su hatırlatıcıları", message: "Bir yudum su içme zamanı.",
            hint: "Dinamik Ada’da 3 saniye görünür. Odak sırasında erteleyin.",
            interval: "Hatırlatma aralığı", fullscreen: "Tam ekranda atla",
            quietHours: "Sessiz saatler (22.00–07.00)", microphone: "Mikrofon kullanımdayken atla", sound: "Ses çal",
            snooze: "1 saat ertele", snoozeLong: "3 saat ertele",
            sip: "Yudum", droplet: "Damla", bubbles: "Kabarcıklar", pour: "Su dökme",
            system: "Sistem sesi", listen: "Örneği çal")
        case .ru: return Self(
            title: "Напоминания о воде", message: "Пора выпить воды.",
            hint: "Появляется на 3 секунды в Dynamic Island. При фокусировании отложите вручную.",
            interval: "Интервал", fullscreen: "Пропускать в полноэкранном режиме",
            quietHours: "Тихие часы (22:00–7:00)", microphone: "Пропускать при работе микрофона", sound: "Воспроизводить звук",
            snooze: "Отложить на 1 час", snoozeLong: "Отложить на 3 часа",
            sip: "Глоток", droplet: "Капля", bubbles: "Пузырьки", pour: "Струйка воды",
            system: "Системный звук", listen: "Прослушать")
        case .es: return Self(
            title: "Recordatorios para beber agua", message: "Es hora de beber agua.",
            hint: "Burbuja de 3 segundos en la Isla Dinámica. Posponla durante la concentración.",
            interval: "Recordarme cada", fullscreen: "Omitir en pantalla completa",
            quietHours: "Horas de silencio (22:00–7:00)", microphone: "Omitir si se usa el micrófono", sound: "Reproducir sonido",
            snooze: "Posponer 1 hora", snoozeLong: "Posponer 3 horas",
            sip: "Sorbo", droplet: "Gota", bubbles: "Burbujas", pour: "Agua al servir",
            system: "Sonido del sistema", listen: "Reproducir muestra")
        case .sk: return Self(
            title: "Pripomienky pitia vody", message: "Je čas napiť sa vody.",
            hint: "Na 3 sekundy sa zobrazí v Dynamic Island. Pri sústredení ho odložte.",
            interval: "Interval pripomienok", fullscreen: "Vynechať na celej obrazovke",
            quietHours: "Tiché hodiny (22:00–7:00)", microphone: "Vynechať pri používaní mikrofónu", sound: "Prehrať zvuk",
            snooze: "Odložiť o 1 hodinu", snoozeLong: "Odložiť o 3 hodiny",
            sip: "Dúšok", droplet: "Kvapka", bubbles: "Bublinky", pour: "Nalievanie",
            system: "Systémový zvuk", listen: "Prehrať ukážku")
        case .cs: return Self(
            title: "Připomínky pití vody", message: "Je čas napít se vody.",
            hint: "Na 3 sekundy se zobrazí v Dynamic Island. Při soustředění ho odložte.",
            interval: "Interval připomínek", fullscreen: "Přeskočit na celé obrazovce",
            quietHours: "Tiché hodiny (22:00–7:00)", microphone: "Přeskočit při používání mikrofonu", sound: "Přehrát zvuk",
            snooze: "Odložit o 1 hodinu", snoozeLong: "Odložit o 3 hodiny",
            sip: "Doušek", droplet: "Kapka", bubbles: "Bublinky", pour: "Nalévání",
            system: "Systémový zvuk", listen: "Přehrát ukázku")
        case .de: return Self(
            title: "Trinkerinnerungen", message: "Zeit für einen Schluck Wasser.",
            hint: "Für 3 Sekunden in der Dynamic Island. Bei aktivem Fokus manuell pausieren.",
            interval: "Erinnern alle", fullscreen: "Im Vollbild überspringen",
            quietHours: "Ruhezeit (22–7 Uhr)", microphone: "Bei aktivem Mikrofon überspringen", sound: "Ton abspielen",
            snooze: "1 Stunde pausieren", snoozeLong: "3 Stunden pausieren",
            sip: "Schluck", droplet: "Tropfen", bubbles: "Sprudel", pour: "Eingießen",
            system: "Systemstandard", listen: "Ton anhören")
        case .fr: return Self(
            title: "Rappels d’hydratation", message: "C’est le moment de boire de l’eau.",
            hint: "Une bulle de 3 secondes dans la Dynamic Island. Suspendez-la en mode Concentration.",
            interval: "Intervalle des rappels", fullscreen: "Ignorer en plein écran",
            quietHours: "Heures calmes (22 h–7 h)", microphone: "Ignorer si le micro est utilisé", sound: "Émettre un son",
            snooze: "Reporter d’une heure", snoozeLong: "Reporter de 3 heures",
            sip: "Gorgée", droplet: "Goutte", bubbles: "Bulles", pour: "Filet d’eau",
            system: "Son du système", listen: "Écouter un extrait")
        case .it: return Self(
            title: "Promemoria per bere", message: "È ora di bere un sorso d’acqua.",
            hint: "Un avviso di 3 secondi nella Dynamic Island. Posticipalo durante la full immersion.",
            interval: "Ricordamelo ogni", fullscreen: "Salta a tutto schermo",
            quietHours: "Ore di silenzio (22–7)", microphone: "Salta se il microfono è in uso", sound: "Riproduci suono",
            snooze: "Rimanda di 1 ora", snoozeLong: "Rimanda di 3 ore",
            sip: "Sorso", droplet: "Goccia", bubbles: "Bolle", pour: "Acqua versata",
            system: "Suono di sistema", listen: "Ascolta anteprima")
        case .ja: return Self(
            title: "水分補給のリマインダー", message: "水をひと口飲みましょう。",
            hint: "Dynamic Island に3秒間表示します。集中モード中は手動で一時停止できます。",
            interval: "通知間隔", fullscreen: "フルスクリーン中は通知しない",
            quietHours: "おやすみ時間（22時〜7時）", microphone: "マイク使用中はスキップ", sound: "サウンドを再生",
            snooze: "1時間後に再通知", snoozeLong: "3時間後に再通知",
            sip: "ひと口", droplet: "しずく", bubbles: "泡の音", pour: "水を注ぐ音",
            system: "システムのデフォルト", listen: "試聴")
        case .ko: return Self(
            title: "물 마시기 알림", message: "물 한 모금 마실 시간이에요.",
            hint: "Dynamic Island에 3초 동안 표시됩니다. 집중 모드에서는 직접 미룰 수 있습니다.",
            interval: "알림 간격", fullscreen: "전체 화면에서 건너뛰기",
            quietHours: "방해 금지 시간 (22시~7시)", microphone: "마이크 사용 중 건너뛰기", sound: "사운드 재생",
            snooze: "1시간 후 다시 알림", snoozeLong: "3시간 후 다시 알림",
            sip: "한 모금", droplet: "물방울", bubbles: "물거품", pour: "물 따르는 소리",
            system: "시스템 기본값", listen: "미리 듣기")
        case .uk: return Self(
            title: "Нагадування про воду", message: "Час випити води.",
            hint: "З’являється на 3 секунди в Dynamic Island. Під час зосередження відкладіть вручну.",
            interval: "Інтервал нагадувань", fullscreen: "Пропускати в повноекранному режимі",
            quietHours: "Тихі години (22:00–7:00)", microphone: "Пропускати під час роботи мікрофона", sound: "Відтворювати звук",
            snooze: "Відкласти на 1 годину", snoozeLong: "Відкласти на 3 години",
            sip: "Ковток", droplet: "Крапля", bubbles: "Бульбашки", pour: "Цівка води",
            system: "Системний звук", listen: "Прослухати")
        case .zhHans: return Self(
            title: "喝水提醒", message: "该喝口水了。",
            hint: "在灵动岛显示 3 秒。专注期间可手动暂停。",
            interval: "提醒间隔", fullscreen: "全屏时跳过",
            quietHours: "安静时段（22:00–7:00）", microphone: "麦克风使用时跳过", sound: "播放提示音",
            snooze: "推迟 1 小时", snoozeLong: "推迟 3 小时",
            sip: "咕噜", droplet: "水滴", bubbles: "气泡", pour: "倒水",
            system: "系统默认", listen: "试听")
        case .zhTW: return Self(
            title: "喝水提醒", message: "該喝口水了。",
            hint: "在動態島顯示 3 秒。專注期間可手動暫停。",
            interval: "提醒間隔", fullscreen: "全螢幕時略過",
            quietHours: "安靜時段（22:00–7:00）", microphone: "使用麥克風時略過", sound: "播放提示音",
            snooze: "延後 1 小時", snoozeLong: "延後 3 小時",
            sip: "咕嚕", droplet: "水滴", bubbles: "氣泡", pour: "倒水",
            system: "系統預設", listen: "試聽")
        case .zhHK: return Self(
            title: "飲水提醒", message: "是時候喝口水了。",
            hint: "在動態島顯示 3 秒。專注期間可手動暫停。",
            interval: "提醒間隔", fullscreen: "全螢幕時略過",
            quietHours: "靜音時段（22:00–7:00）", microphone: "使用咪高峰時略過", sound: "播放提示音",
            snooze: "延後 1 小時", snoozeLong: "延後 3 小時",
            sip: "咕嚕", droplet: "水滴", bubbles: "氣泡", pour: "倒水",
            system: "系統預設", listen: "試聽")
        case .ca: return Self(
            title: "Recordatoris per beure aigua", message: "És hora de beure aigua.",
            hint: "Una bombolla de 3 segons a l’illa dinàmica. Ajornau-la durant la concentració.",
            interval: "Interval dels recordatoris", fullscreen: "Omet en pantalla completa",
            quietHours: "Hores de silenci (22:00–7:00)", microphone: "Omet si es fa servir el micròfon", sound: "Reprodueix un so",
            snooze: "Ajornar 1 hora", snoozeLong: "Ajornar 3 hores",
            sip: "Glop", droplet: "Gota", bubbles: "Bombolles", pour: "Rajolí d’aigua",
            system: "So del sistema", listen: "Escolta la mostra")
        }
    }
}
