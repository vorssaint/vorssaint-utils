// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NetworkIndicatorStrings {
    let colors: String
    let indicator: String
    let decimalPlaces: String
    let resetColors: String
    let captionFormat: String
    let checking: String
    let online: String
    let unverified: String
    let offline: String

    var caption: String {
        String(format: captionFormat, NetworkReachability.checkIntervalSeconds)
    }

    func label(for status: NetworkReachability.Status) -> String {
        switch status {
        case .checking: return checking
        case .online: return online
        case .unverified: return unverified
        case .offline: return offline
        }
    }
}

extension FeatureStrings {
    static func networkIndicator(_ language: AppLanguage) -> NetworkIndicatorStrings {
        switch language {
        case .enUS:
            return .init(colors: "Color download and upload speeds", indicator: "Show internet status",
                         decimalPlaces: "Decimal places", resetColors: "Reset colors",
                         captionFormat: "Checks Cloudflare every %d seconds and after network changes while network speeds are shown.",
                         checking: "Checking internet access…", online: "Internet available",
                         unverified: "Internet access unconfirmed", offline: "No network connection")
        case .nl:
            return .init(colors: "Download- en uploadsnelheid in kleur", indicator: "Internetstatus tonen",
                         decimalPlaces: "Aantal decimalen", resetColors: "Kleuren herstellen",
                         captionFormat: "Controleert Cloudflare elke %d seconden en na netwerkwijzigingen wanneer de netwerksnelheden zichtbaar zijn.",
                         checking: "Internettoegang controleren…", online: "Internet beschikbaar",
                         unverified: "Internettoegang niet bevestigd", offline: "Geen netwerkverbinding")
        case .ptBR:
            return .init(colors: "Colorir as velocidades de download e upload", indicator: "Mostrar status da internet",
                         decimalPlaces: "Casas decimais", resetColors: "Redefinir cores",
                         captionFormat: "Consulta a Cloudflare a cada %d segundos e após mudanças de rede enquanto as velocidades estão visíveis.",
                         checking: "Verificando acesso à internet…", online: "Internet disponível",
                         unverified: "Acesso à internet não confirmado", offline: "Sem conexão de rede")
        case .tr:
            return .init(colors: "İndirme ve yükleme hızlarını renklendir", indicator: "İnternet durumunu göster",
                         decimalPlaces: "Ondalık basamak sayısı", resetColors: "Renkleri sıfırla",
                         captionFormat: "Ağ hızları gösterilirken her %d saniyede bir ve ağ değiştiğinde Cloudflare bağlantısını kontrol eder.",
                         checking: "İnternet erişimi denetleniyor…", online: "İnternet erişimi var",
                         unverified: "İnternet erişimi doğrulanamadı", offline: "Ağ bağlantısı yok")
        case .ru:
            return .init(colors: "Выделять скорости загрузки и отдачи цветом", indicator: "Показывать состояние интернета",
                         decimalPlaces: "Знаков после запятой", resetColors: "Сбросить цвета",
                         captionFormat: "Пока видна скорость сети, проверяет доступ к Cloudflare каждые %d секунд и при смене сети.",
                         checking: "Проверка доступа в интернет…", online: "Интернет доступен",
                         unverified: "Доступ в интернет не подтверждён", offline: "Нет подключения к сети")
        case .es:
            return .init(colors: "Colorear las velocidades de bajada y subida", indicator: "Mostrar el estado de internet",
                         decimalPlaces: "Decimales", resetColors: "Restablecer colores",
                         captionFormat: "Comprueba el acceso a Cloudflare cada %d segundos y al cambiar de red mientras se muestran las velocidades.",
                         checking: "Comprobando el acceso a internet…", online: "Internet disponible",
                         unverified: "Acceso a internet sin confirmar", offline: "Sin conexión de red")
        case .ca:
            return .init(colors: "Acolorir les velocitats de baixada i pujada", indicator: "Mostrar l’estat d’internet",
                         decimalPlaces: "Decimals", resetColors: "Restableix els colors",
                         captionFormat: "Comprova l’accés a Cloudflare cada %d segons i en canviar de xarxa mentre es mostren les velocitats.",
                         checking: "Comprovant l’accés a internet…", online: "Internet disponible",
                         unverified: "Accés a internet sense confirmar", offline: "Sense connexió de xarxa")
        case .sk:
            return .init(colors: "Farebne odlíšiť rýchlosť sťahovania a odosielania", indicator: "Zobraziť stav internetu",
                         decimalPlaces: "Počet desatinných miest", resetColors: "Obnoviť pôvodné farby",
                         captionFormat: "Pri zobrazení rýchlosti siete overuje prístup ku Cloudflare každých %d sekúnd a po zmene siete.",
                         checking: "Overuje sa prístup na internet…", online: "Internet je dostupný",
                         unverified: "Prístup na internet nepotvrdený", offline: "Bez pripojenia k sieti")
        case .cs:
            return .init(colors: "Barevně odlišit rychlost stahování a odesílání", indicator: "Zobrazit stav internetu",
                         decimalPlaces: "Počet desetinných míst", resetColors: "Obnovit výchozí barvy",
                         captionFormat: "Při zobrazení rychlostí sítě ověřuje přístup ke Cloudflare každých %d sekund a po změně sítě.",
                         checking: "Ověřování přístupu k internetu…", online: "Internet je dostupný",
                         unverified: "Přístup k internetu nepotvrzen", offline: "Bez připojení k síti")
        case .de:
            return .init(colors: "Download- und Uploadraten farbig anzeigen", indicator: "Internetstatus anzeigen",
                         decimalPlaces: "Nachkommastellen", resetColors: "Farben zurücksetzen",
                         captionFormat: "Prüft bei sichtbaren Netzwerkraten alle %d Sekunden und nach Netzwerkwechseln die Verbindung zu Cloudflare.",
                         checking: "Internetzugang wird geprüft…", online: "Internet verfügbar",
                         unverified: "Internetzugang unbestätigt", offline: "Keine Netzwerkverbindung")
        case .fr:
            return .init(colors: "Colorer les débits de réception et d’envoi", indicator: "Afficher l’état de la connexion Internet",
                         decimalPlaces: "Nombre de décimales", resetColors: "Réinitialiser les couleurs",
                         captionFormat: "Vérifie l’accès à Cloudflare toutes les %d secondes et après un changement de réseau quand les débits sont affichés.",
                         checking: "Vérification de l’accès à Internet…", online: "Internet disponible",
                         unverified: "Accès à Internet non confirmé", offline: "Aucune connexion réseau")
        case .it:
            return .init(colors: "Colora le velocità di download e upload", indicator: "Mostra lo stato di Internet",
                         decimalPlaces: "Cifre decimali", resetColors: "Ripristina colori",
                         captionFormat: "Quando le velocità sono visibili, verifica l’accesso a Cloudflare ogni %d secondi e al cambio di rete.",
                         checking: "Verifica dell’accesso a Internet…", online: "Internet disponibile",
                         unverified: "Accesso a Internet non confermato", offline: "Nessuna connessione di rete")
        case .ja:
            return .init(colors: "ダウンロードとアップロードの速度を色分け", indicator: "インターネットの状態を表示",
                         decimalPlaces: "小数点以下の桁数", resetColors: "色をリセット",
                         captionFormat: "通信速度の表示中は、%d秒ごととネットワークの変更時にCloudflareへの接続を確認します。",
                         checking: "インターネット接続を確認中…", online: "インターネットに接続済み",
                         unverified: "インターネット接続を確認できません", offline: "ネットワークに未接続")
        case .ko:
            return .init(colors: "다운로드 및 업로드 속도를 색상으로 구분", indicator: "인터넷 상태 표시",
                         decimalPlaces: "소수 자릿수", resetColors: "색상 재설정",
                         captionFormat: "네트워크 속도가 표시되는 동안 %d초마다 그리고 네트워크가 변경될 때 Cloudflare 연결을 확인합니다.",
                         checking: "인터넷 연결 확인 중…", online: "인터넷 사용 가능",
                         unverified: "인터넷 연결을 확인할 수 없음", offline: "네트워크 연결 없음")
        case .zhHans:
            return .init(colors: "用颜色区分下载和上传速度", indicator: "显示互联网状态",
                         decimalPlaces: "小数位数", resetColors: "重置颜色",
                         captionFormat: "显示网速时，每 %d 秒及网络变化后检查能否连接到 Cloudflare。",
                         checking: "正在检查互联网连接…", online: "互联网可用",
                         unverified: "无法确认互联网连接", offline: "未连接到网络")
        case .zhTW:
            return .init(colors: "以顏色區分下載和上傳速度", indicator: "顯示網際網路狀態",
                         decimalPlaces: "小數位數", resetColors: "重置顏色",
                         captionFormat: "顯示網路速度時，每 %d 秒及網路變更後檢查能否連線至 Cloudflare。",
                         checking: "正在檢查網際網路連線…", online: "可使用網際網路",
                         unverified: "無法確認網際網路連線", offline: "未連接網路")
        case .zhHK:
            return .init(colors: "以顏色區分下載和上載速度", indicator: "顯示互聯網狀態",
                         decimalPlaces: "小數位數", resetColors: "重設顏色",
                         captionFormat: "顯示網絡速度時，每 %d 秒及網絡變更後檢查能否連接 Cloudflare。",
                         checking: "正在檢查互聯網連線…", online: "可使用互聯網",
                         unverified: "無法確認互聯網連線", offline: "未連接網絡")
        case .uk:
            return .init(colors: "Виділяти швидкості завантаження й віддачі кольором", indicator: "Показувати стан інтернету",
                         decimalPlaces: "Знаків після коми", resetColors: "Скинути кольори",
                         captionFormat: "Коли видно швидкість мережі, перевіряє доступ до Cloudflare кожні %d секунд і після зміни мережі.",
                         checking: "Перевірка доступу до інтернету…", online: "Інтернет доступний",
                         unverified: "Доступ до інтернету не підтверджено", offline: "Немає підключення до мережі")
        }
    }
}
