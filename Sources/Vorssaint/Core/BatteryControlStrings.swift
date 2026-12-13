// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct BatteryControlStrings {
    let title: String
    let description: String
    let requiresBattery: String
    let authorize: String
    let systemCharging: String
    let chargeLimit: String
    let apply: String
    let unavailable: String
    let applyFailed: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(title: "Battery Controls",
                         description: "Set a charge limit, pause charging when the battery gets hot, or discharge to the limit while plugged in.",
                         requiresBattery: "Requires a Mac with an internal battery.",
                         authorize: "Allow battery control", systemCharging: "Use system charging",
                         chargeLimit: "Charge limit", apply: "Apply",
                         unavailable: "Vorssaint battery controls are unavailable.",
                         applyFailed: "Vorssaint could not confirm the change.")
        case .ptBR:
            return .init(title: "Controles da bateria",
                         description: "Defina um limite de carga, pause a recarga se a bateria aquecer ou descarregue até o limite com o carregador conectado.",
                         requiresBattery: "Requer um Mac com bateria interna.",
                         authorize: "Permitir controle da bateria", systemCharging: "Usar carregamento do sistema",
                         chargeLimit: "Limite de carga", apply: "Aplicar",
                         unavailable: "Os controles de bateria do Vorssaint estão indisponíveis.",
                         applyFailed: "O Vorssaint não conseguiu confirmar a alteração.")
        case .tr:
            return .init(title: "Pil denetimleri",
                         description: "Şarj sınırı belirleyin, pil ısındığında şarjı duraklatın veya adaptör bağlıyken sınıra kadar deşarj edin.",
                         requiresBattery: "Dahili pili olan bir Mac gerekir.",
                         authorize: "Pil denetimine izin ver", systemCharging: "Sistem şarjını kullan",
                         chargeLimit: "Şarj sınırı", apply: "Uygula",
                         unavailable: "Vorssaint pil denetimleri kullanılamıyor.",
                         applyFailed: "Vorssaint değişikliği doğrulayamadı.")
        case .ru:
            return .init(title: "Управление аккумулятором",
                         description: "Установите лимит зарядки, приостанавливайте зарядку при перегреве или разряжайте аккумулятор до лимита при подключённом адаптере.",
                         requiresBattery: "Требуется Mac со встроенным аккумулятором.",
                         authorize: "Разрешить управление аккумулятором", systemCharging: "Использовать системную зарядку",
                         chargeLimit: "Лимит зарядки", apply: "Применить",
                         unavailable: "Управление аккумулятором Vorssaint недоступно.",
                         applyFailed: "Vorssaint не удалось подтвердить изменение.")
        case .es:
            return .init(title: "Controles de batería",
                         description: "Define un límite de carga, pausa la carga si la batería se calienta o descárgala hasta el límite con el cargador conectado.",
                         requiresBattery: "Requiere un Mac con batería interna.",
                         authorize: "Permitir el control de la batería", systemCharging: "Usar la carga del sistema",
                         chargeLimit: "Límite de carga", apply: "Aplicar",
                         unavailable: "Los controles de batería de Vorssaint no están disponibles.",
                         applyFailed: "Vorssaint no pudo confirmar el cambio.")
        case .sk:
            return .init(title: "Ovládanie batérie",
                         description: "Nastavte limit nabíjania, pozastavte nabíjanie pri zahriatí batérie alebo ju vybite na limit s pripojeným adaptérom.",
                         requiresBattery: "Vyžaduje Mac s internou batériou.",
                         authorize: "Povoliť ovládanie batérie", systemCharging: "Použiť systémové nabíjanie",
                         chargeLimit: "Limit nabíjania", apply: "Použiť",
                         unavailable: "Ovládanie batérie vo Vorssaint nie je dostupné.",
                         applyFailed: "Vorssaint nedokázal potvrdiť zmenu.")
        case .de:
            return .init(title: "Batteriesteuerung",
                         description: "Lege ein Ladelimit fest, pausiere das Laden bei Hitze oder entlade die Batterie bei angeschlossenem Netzteil bis zum Limit.",
                         requiresBattery: "Erfordert einen Mac mit interner Batterie.",
                         authorize: "Batteriesteuerung erlauben", systemCharging: "System-Ladesteuerung verwenden",
                         chargeLimit: "Ladelimit", apply: "Anwenden",
                         unavailable: "Die Batteriesteuerung von Vorssaint ist nicht verfügbar.",
                         applyFailed: "Vorssaint konnte die Änderung nicht bestätigen.")
        case .fr:
            return .init(title: "Commandes de batterie",
                         description: "Définissez une limite de charge, suspendez la charge si la batterie chauffe ou déchargez-la jusqu’à la limite avec le chargeur branché.",
                         requiresBattery: "Nécessite un Mac avec une batterie interne.",
                         authorize: "Autoriser le contrôle de la batterie", systemCharging: "Utiliser la charge du système",
                         chargeLimit: "Limite de charge", apply: "Appliquer",
                         unavailable: "Les commandes de batterie de Vorssaint sont indisponibles.",
                         applyFailed: "Vorssaint n’a pas pu confirmer la modification.")
        case .it:
            return .init(title: "Controlli batteria",
                         description: "Imposta un limite di carica, sospendi la ricarica se la batteria si scalda o scaricala fino al limite con l’alimentatore collegato.",
                         requiresBattery: "Richiede un Mac con batteria interna.",
                         authorize: "Consenti il controllo della batteria", systemCharging: "Usa la ricarica di sistema",
                         chargeLimit: "Limite di carica", apply: "Applica",
                         unavailable: "I controlli della batteria di Vorssaint non sono disponibili.",
                         applyFailed: "Vorssaint non ha potuto confermare la modifica.")
        case .ja:
            return .init(title: "バッテリー制御",
                         description: "充電上限を設定したり、高温時に充電を一時停止したり、電源につないだまま上限まで放電したりできます。",
                         requiresBattery: "内蔵バッテリーを搭載したMacが必要です。",
                         authorize: "バッテリー制御を許可", systemCharging: "システムの充電制御を使用",
                         chargeLimit: "充電上限", apply: "適用",
                         unavailable: "Vorssaintのバッテリー制御は利用できません。",
                         applyFailed: "Vorssaintで変更を確認できませんでした。")
        case .ko:
            return .init(title: "배터리 제어",
                         description: "충전 한도를 설정하고, 배터리가 뜨거워지면 충전을 일시 정지하거나, 전원에 연결한 채 한도까지 방전합니다.",
                         requiresBattery: "내장 배터리가 있는 Mac이 필요합니다.",
                         authorize: "배터리 제어 허용", systemCharging: "시스템 충전 사용",
                         chargeLimit: "충전 한도", apply: "적용",
                         unavailable: "Vorssaint 배터리 제어를 사용할 수 없습니다.",
                         applyFailed: "Vorssaint에서 변경 사항을 확인하지 못했습니다.")
        case .zhHans:
            return .init(title: "电池控制",
                         description: "设置充电上限，在电池过热时暂停充电，或接通电源时放电至上限。",
                         requiresBattery: "需要配有内置电池的 Mac。",
                         authorize: "允许电池控制", systemCharging: "使用系统充电",
                         chargeLimit: "充电上限", apply: "应用",
                         unavailable: "Vorssaint 电池控制不可用。",
                         applyFailed: "Vorssaint 无法确认更改。")
        case .zhTW:
            return .init(title: "電池控制",
                         description: "設定充電上限，在電池過熱時暫停充電，或接上電源時放電至上限。",
                         requiresBattery: "需要配備內建電池的 Mac。",
                         authorize: "允許電池控制", systemCharging: "使用系統充電",
                         chargeLimit: "充電上限", apply: "套用",
                         unavailable: "Vorssaint 電池控制目前無法使用。",
                         applyFailed: "Vorssaint 無法確認變更。")
        case .zhHK:
            return .init(title: "電池控制",
                         description: "設定充電上限，在電池過熱時暫停充電，或接駁電源時放電至上限。",
                         requiresBattery: "需要配備內置電池的 Mac。",
                         authorize: "允許電池控制", systemCharging: "使用系統充電",
                         chargeLimit: "充電上限", apply: "套用",
                         unavailable: "Vorssaint 電池控制暫時未能使用。",
                         applyFailed: "Vorssaint 未能確認變更。")
        case .uk:
            return .init(title: "Керування акумулятором",
                         description: "Задайте ліміт заряду, призупиняйте заряджання при нагріванні або розряджайте до ліміту з підключеним адаптером.",
                         requiresBattery: "Потрібен Mac із вбудованим акумулятором.",
                         authorize: "Дозволити керування акумулятором", systemCharging: "Використовувати системне заряджання",
                         chargeLimit: "Ліміт заряджання", apply: "Застосувати",
                         unavailable: "Керування акумулятором Vorssaint недоступне.",
                         applyFailed: "Vorssaint не вдалося підтвердити зміну.")
        }
    }
}

struct BatteryHeatStrings {
    let title: String
    let paused: String
    let lowBattery: String
    let usesBattery: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(title: "Heat protection", paused: "Charging paused",
                         lowBattery: "Charging to protect battery reserve",
                         usesBattery: "Uses battery power while hot.")
        case .ptBR:
            return .init(title: "Proteção térmica", paused: "Carregamento em pausa",
                         lowBattery: "Carregando para preservar a reserva da bateria",
                         usesBattery: "Usa a bateria enquanto estiver quente.")
        case .tr:
            return .init(title: "Isı koruması", paused: "Şarj duraklatıldı",
                         lowBattery: "Pil rezervini korumak için şarj ediliyor",
                         usesBattery: "Sıcakken pil gücü kullanır.")
        case .ru:
            return .init(title: "Защита от перегрева", paused: "Зарядка приостановлена",
                         lowBattery: "Зарядка для сохранения резерва аккумулятора",
                         usesBattery: "При перегреве питание идёт от аккумулятора.")
        case .es:
            return .init(title: "Protección térmica", paused: "Carga en pausa",
                         lowBattery: "Cargando para preservar la reserva de la batería",
                         usesBattery: "Usa la batería mientras está caliente.")
        case .sk:
            return .init(title: "Ochrana pred prehriatím", paused: "Nabíjanie pozastavené",
                         lowBattery: "Nabíjanie na zachovanie rezervy batérie",
                         usesBattery: "Pri prehriatí používa batériu.")
        case .de:
            return .init(title: "Hitzeschutz", paused: "Laden pausiert",
                         lowBattery: "Lädt zum Schutz der Batteriereserve",
                         usesBattery: "Bei Hitze wird die Batterie verwendet.")
        case .fr:
            return .init(title: "Protection thermique", paused: "Charge en pause",
                         lowBattery: "Charge en cours pour préserver la réserve de la batterie",
                         usesBattery: "Utilise la batterie pendant la surchauffe.")
        case .it:
            return .init(title: "Protezione termica", paused: "Carica in pausa",
                         lowBattery: "Ricarica per preservare la riserva della batteria",
                         usesBattery: "Usa la batteria quando è calda.")
        case .ja:
            return .init(title: "過熱保護", paused: "充電を一時停止中",
                         lowBattery: "バッテリー残量を確保するため充電中",
                         usesBattery: "高温時はバッテリーで動作します。")
        case .ko:
            return .init(title: "과열 보호", paused: "충전 일시 정지",
                         lowBattery: "배터리 예비량을 유지하기 위해 충전 중",
                         usesBattery: "뜨거울 때 배터리 전원을 사용합니다.")
        case .zhHans:
            return .init(title: "过热保护", paused: "充电已暂停",
                         lowBattery: "正在充电以维持电池储备",
                         usesBattery: "电池过热时使用电池供电。")
        case .zhTW:
            return .init(title: "過熱保護", paused: "充電已暫停",
                         lowBattery: "正在充電以維持電池儲備",
                         usesBattery: "電池過熱時使用電池供電。")
        case .zhHK:
            return .init(title: "過熱保護", paused: "充電已暫停",
                         lowBattery: "正在充電以維持電池儲備",
                         usesBattery: "電池過熱時使用電池供電。")
        case .uk:
            return .init(title: "Захист від перегрівання", paused: "Заряджання призупинено",
                         lowBattery: "Заряджання для збереження резерву батареї",
                         usesBattery: "Під час перегрівання використовується живлення від батареї.")
        }
    }
}

struct BatteryDischargeStrings {
    let start: String
    let active: String
    let stop: String
    let confirmFormat: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(start: "Discharge", active: "Discharge in progress",
                         stop: "Stop discharge", confirmFormat: "Vorssaint will discharge to %@ while the charger stays connected.")
        case .ptBR:
            return .init(start: "Descarregar", active: "Descarga em andamento",
                         stop: "Parar descarga", confirmFormat: "O Vorssaint descarregará até %@ com o carregador conectado.")
        case .tr:
            return .init(start: "Deşarj et", active: "Deşarj ediliyor",
                         stop: "Deşarjı durdur", confirmFormat: "Şarj cihazı bağlı kalırken Vorssaint pili %@ düzeyine kadar deşarj edecek.")
        case .ru:
            return .init(start: "Разрядить", active: "Идёт разрядка",
                         stop: "Остановить разрядку", confirmFormat: "Vorssaint разрядит аккумулятор до %@ при подключённом адаптере.")
        case .es:
            return .init(start: "Descargar", active: "Descarga en curso",
                         stop: "Detener descarga", confirmFormat: "Vorssaint descargará la batería hasta %@ con el cargador conectado.")
        case .sk:
            return .init(start: "Vybiť", active: "Prebieha vybíjanie",
                         stop: "Zastaviť vybíjanie", confirmFormat: "Vorssaint vybije batériu na %@ s pripojenou nabíjačkou.")
        case .de:
            return .init(start: "Entladen", active: "Entladung läuft",
                         stop: "Entladung stoppen", confirmFormat: "Vorssaint entlädt die Batterie auf %@, während das Netzteil verbunden bleibt.")
        case .fr:
            return .init(start: "Décharger", active: "Décharge en cours",
                         stop: "Arrêter la décharge", confirmFormat: "Vorssaint déchargera la batterie jusqu’à %@ en laissant le chargeur branché.")
        case .it:
            return .init(start: "Scarica", active: "Scarica in corso",
                         stop: "Interrompi scarica", confirmFormat: "Vorssaint scaricherà la batteria fino al %@ con il caricatore collegato.")
        case .ja:
            return .init(start: "放電", active: "放電中",
                         stop: "放電を停止", confirmFormat: "充電器を接続したまま、Vorssaintで%@まで放電します。")
        case .ko:
            return .init(start: "방전", active: "방전 중",
                         stop: "방전 중지", confirmFormat: "충전기를 연결한 상태에서 Vorssaint이 %@까지 방전합니다.")
        case .zhHans:
            return .init(start: "放电", active: "正在放电",
                         stop: "停止放电", confirmFormat: "充电器保持连接时，Vorssaint 将放电至 %@。")
        case .zhTW:
            return .init(start: "放電", active: "正在放電",
                         stop: "停止放電", confirmFormat: "充電器保持連接時，Vorssaint 會放電至 %@。")
        case .zhHK:
            return .init(start: "放電", active: "正在放電",
                         stop: "停止放電", confirmFormat: "充電器保持連接時，Vorssaint 會放電至 %@。")
        case .uk:
            return .init(start: "Розрядити", active: "Триває розряджання",
                         stop: "Зупинити розряджання", confirmFormat: "Vorssaint розрядить батарею до %@ з підключеним зарядним пристроєм.")
        }
    }
}

struct BatteryPanelStrings {
    let topUp: String
    let stopTopUp: String
    let strict: String
    let balanced: String
    let relaxed: String
    let custom: String
    let pause: String
    let resume: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(topUp: "Top-Up", stopTopUp: "Stop Top-Up",
                         strict: "Strict", balanced: "Balanced", relaxed: "Relaxed",
                         custom: "Custom", pause: "Pause at", resume: "Resume at")
        case .ptBR:
            return .init(topUp: "Carga total", stopTopUp: "Parar carga total",
                         strict: "Rigoroso", balanced: "Equilibrado", relaxed: "Flexível",
                         custom: "Personalizado", pause: "Pausar a", resume: "Retomar a")
        case .tr:
            return .init(topUp: "Tam şarj", stopTopUp: "Tam şarjı durdur",
                         strict: "Sıkı", balanced: "Dengeli", relaxed: "Esnek",
                         custom: "Özel", pause: "Duraklat", resume: "Sürdür")
        case .ru:
            return .init(topUp: "До 100%", stopTopUp: "Остановить зарядку до 100%",
                         strict: "Строгий", balanced: "Сбалансированный", relaxed: "Мягкий",
                         custom: "Свой", pause: "Пауза при", resume: "Возобновить при")
        case .es:
            return .init(topUp: "Carga completa", stopTopUp: "Parar carga completa",
                         strict: "Estricto", balanced: "Equilibrado", relaxed: "Flexible",
                         custom: "Personalizado", pause: "Pausar a", resume: "Reanudar a")
        case .sk:
            return .init(topUp: "Dobiť", stopTopUp: "Zastaviť dobíjanie",
                         strict: "Prísne", balanced: "Vyvážené", relaxed: "Mierne",
                         custom: "Vlastné", pause: "Pozastaviť pri", resume: "Pokračovať pri")
        case .de:
            return .init(topUp: "Vollladen", stopTopUp: "Vollladen stoppen",
                         strict: "Streng", balanced: "Ausgewogen", relaxed: "Locker",
                         custom: "Eigene Werte", pause: "Pause ab", resume: "Fortsetzen bei")
        case .fr:
            return .init(topUp: "Charge complète", stopTopUp: "Arrêter la charge complète",
                         strict: "Strict", balanced: "Équilibré", relaxed: "Souple",
                         custom: "Personnalisé", pause: "Suspendre à", resume: "Reprendre à")
        case .it:
            return .init(topUp: "Carica completa", stopTopUp: "Interrompi carica completa",
                         strict: "Rigorosa", balanced: "Bilanciata", relaxed: "Moderata",
                         custom: "Personalizzata", pause: "Pausa a", resume: "Riprendi a")
        case .ja:
            return .init(topUp: "満充電", stopTopUp: "満充電を停止",
                         strict: "厳格", balanced: "標準", relaxed: "緩やか",
                         custom: "カスタム", pause: "停止温度", resume: "再開温度")
        case .ko:
            return .init(topUp: "완전 충전", stopTopUp: "완전 충전 중지",
                         strict: "엄격", balanced: "균형", relaxed: "완화",
                         custom: "사용자 설정", pause: "일시 정지 온도", resume: "재개 온도")
        case .zhHans:
            return .init(topUp: "充满", stopTopUp: "停止充满",
                         strict: "严格", balanced: "均衡", relaxed: "宽松",
                         custom: "自定义", pause: "暂停温度", resume: "恢复温度")
        case .zhTW:
            return .init(topUp: "充飽電", stopTopUp: "停止充飽電",
                         strict: "嚴格", balanced: "平衡", relaxed: "寬鬆",
                         custom: "自訂", pause: "暫停溫度", resume: "恢復溫度")
        case .zhHK:
            return .init(topUp: "充滿電", stopTopUp: "停止充滿電",
                         strict: "嚴格", balanced: "平衡", relaxed: "寬鬆",
                         custom: "自訂", pause: "暫停溫度", resume: "恢復溫度")
        case .uk:
            return .init(topUp: "До 100%", stopTopUp: "Зупинити заряджання до 100%",
                         strict: "Суворий", balanced: "Збалансований", relaxed: "М’який",
                         custom: "Власний", pause: "Пауза при", resume: "Відновити при")
        }
    }
}
