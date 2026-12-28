// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ExitCountryStrings {
    let title: String
    let captionFormat: String
    let pin: String
    let unknown: String
    let refresh: String

    var caption: String {
        String(format: captionFormat, ExitCountryService.refreshMinutes)
    }

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(title: "Exit country", captionFormat: "Cloudflare sees your public IP to estimate the country. Checks run when Network is open or the flag is pinned, on network changes and every %d minutes. No IP is saved.",
                         pin: "Show a separate flag in the menu bar", unknown: "Unknown", refresh: "Refresh country")
        case .nl:
            return .init(title: "Land van uitgang", captionFormat: "Cloudflare ziet je openbare IP-adres om het land te bepalen. Controle bij het openen van Netwerk of bij een vastgezette vlag, bij netwerkwijzigingen en elke %d minuten. Je IP-adres wordt niet bewaard.",
                         pin: "Toon een aparte vlag in de menubalk", unknown: "Onbekend", refresh: "Land vernieuwen")
        case .ptBR:
            return .init(title: "País de saída", captionFormat: "A Cloudflare vê seu IP público para estimar o país. A verificação ocorre com Rede aberta ou a bandeira fixada, ao mudar de rede e a cada %d minutos. O IP não é salvo.",
                         pin: "Mostrar bandeira separada na barra de menus", unknown: "Desconhecido", refresh: "Atualizar país")
        case .tr:
            return .init(title: "Çıkış ülkesi", captionFormat: "Cloudflare ülkeyi tahmin etmek için genel IP adresinizi görür. Ağ açıkken veya bayrak sabitlenmişken ağ değiştiğinde ve her %d dakikada bir kontrol edilir. IP adresi kaydedilmez.",
                         pin: "Menü çubuğunda ayrı bir bayrak göster", unknown: "Bilinmiyor", refresh: "Ülkeyi yenile")
        case .ru:
            return .init(title: "Страна выхода", captionFormat: "Cloudflare определяет страну по вашему публичному IP. Пока открыта панель «Сеть» или закреплён флаг, проверка идёт при смене сети и каждые %d минут. IP не сохраняется.",
                         pin: "Показывать отдельный флаг в строке меню", unknown: "Неизвестно", refresh: "Обновить страну")
        case .es:
            return .init(title: "País de salida", captionFormat: "Cloudflare ve tu IP pública para estimar el país. Con Red abierta o la bandera fijada, se comprueba al cambiar de red y cada %d minutos. No se guarda la IP.",
                         pin: "Mostrar una bandera aparte en la barra de menús", unknown: "Desconocido", refresh: "Actualizar país")
        case .ca:
            return .init(title: "País de sortida", captionFormat: "Cloudflare veu la teva IP pública per estimar el país. Amb Xarxa oberta o la bandera fixada, es comprova quan canvia la xarxa i cada %d minuts. No es desa la IP.",
                         pin: "Mostra una bandera independent a la barra de menús", unknown: "Desconegut", refresh: "Actualitza el país")
        case .sk:
            return .init(title: "Krajina výstupu", captionFormat: "Cloudflare vidí vašu verejnú IP adresu a odhadne krajinu. Keď je otvorený panel Sieť alebo pripnutá vlajka, kontrola prebehne pri zmene siete a každých %d minút. IP adresa sa neukladá.",
                         pin: "Zobraziť samostatnú vlajku v lište", unknown: "Neznáma", refresh: "Obnoviť krajinu")
        case .cs:
            return .init(title: "Země výstupu", captionFormat: "Cloudflare vidí vaši veřejnou IP adresu a odhadne zemi. Při otevřeném panelu Síť nebo připnuté vlajce probíhá kontrola při změně sítě a každých %d minut. IP adresa se neukládá.",
                         pin: "Zobrazit samostatnou vlajku v řádku nabídek", unknown: "Neznámá", refresh: "Aktualizovat zemi")
        case .de:
            return .init(title: "Austrittsland", captionFormat: "Cloudflare erkennt das Land anhand deiner öffentlichen IP. Bei geöffnetem Netzwerkbereich oder angehefteter Flagge erfolgt die Prüfung bei Netzwerkwechsel und alle %d Minuten. Die IP wird nicht gespeichert.",
                         pin: "Separate Flagge in der Menüleiste anzeigen", unknown: "Unbekannt", refresh: "Land aktualisieren")
        case .fr:
            return .init(title: "Pays de sortie", captionFormat: "Cloudflare voit votre IP publique pour estimer le pays. Si le panneau Réseau est ouvert ou le drapeau épinglé, le pays est vérifié à chaque changement de réseau et toutes les %d minutes. L’IP n’est pas enregistrée.",
                         pin: "Afficher un drapeau distinct dans la barre des menus", unknown: "Inconnu", refresh: "Actualiser le pays")
        case .it:
            return .init(title: "Paese di uscita", captionFormat: "Cloudflare vede il tuo IP pubblico per stimare il paese. Con Rete aperta o la bandiera fissata, la verifica avviene al cambio di rete e ogni %d minuti. L’IP non viene salvato.",
                         pin: "Mostra una bandiera separata nella barra dei menu", unknown: "Sconosciuto", refresh: "Aggiorna paese")
        case .ja:
            return .init(title: "出口の国", captionFormat: "Cloudflare が公開 IP アドレスから国を推定します。ネットワークを開いている間、または国旗を固定している間、ネットワークの変更時と%d分ごとに確認します。IP アドレスは保存されません。",
                         pin: "メニューバーに国旗を個別に表示", unknown: "不明", refresh: "国を更新")
        case .ko:
            return .init(title: "출구 국가", captionFormat: "Cloudflare가 공개 IP 주소로 국가를 추정합니다. 네트워크 패널이 열려 있거나 국기가 고정되어 있으면 네트워크 변경 시 및 %d분마다 확인합니다. IP 주소는 저장되지 않습니다.",
                         pin: "메뉴 막대에 별도 국기 표시", unknown: "알 수 없음", refresh: "국가 새로 고침")
        case .uk:
            return .init(title: "Країна виходу", captionFormat: "Cloudflare визначає країну за вашою публічною IP-адресою. Поки відкрито панель «Мережа» або закріплено прапор, перевірка відбувається під час зміни мережі й кожні %d хвилин. IP-адреса не зберігається.",
                         pin: "Показувати окремий прапор у смузі меню", unknown: "Невідомо", refresh: "Оновити країну")
        case .zhHans:
            return .init(title: "出口国家或地区", captionFormat: "Cloudflare 会根据你的公网 IP 估算所在国家或地区。打开网络面板或固定旗帜后，每次网络变化时及每 %d 分钟检查一次。不会保存 IP。",
                         pin: "在菜单栏单独显示旗帜", unknown: "未知", refresh: "刷新国家或地区")
        case .zhTW:
            return .init(title: "出口國家或地區", captionFormat: "Cloudflare 會根據你的公用 IP 推估國家或地區。開啟網路面板或釘選旗幟後，每當網路變更時及每 %d 分鐘檢查一次。不會儲存 IP。",
                         pin: "在選單列單獨顯示旗幟", unknown: "未知", refresh: "重新整理國家或地區")
        case .zhHK:
            return .init(title: "出口國家或地區", captionFormat: "Cloudflare 會根據你的公用 IP 估算國家或地區。開啟網絡面板或固定旗幟後，每當網絡變更時及每 %d 分鐘檢查一次。不會儲存 IP。",
                         pin: "在選單列獨立顯示旗幟", unknown: "未知", refresh: "重新整理國家或地區")
        }
    }
}

struct ExitFlagStrings {
    let publicIP: String
    let copyIP: String
    let refresh: String
    let copied: String
    let copyFailed: String
    let local: String
    let settings: String
    let showIP: String
    let showLocal: String
    let ipHint: String
    let empty: String
    let hideIP: String
    let revealIP: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(publicIP: "Public IP", copyIP: "Copy IP", refresh: "Refresh",
                         copied: "Copied", copyFailed: "Copy failed", local: "Local addresses",
                         settings: "Flag settings", showIP: "Show public IP",
                         showLocal: "Show local addresses",
                         ipHint: "The IP address Cloudflare sees for this connection.",
                         empty: "None", hideIP: "Hide IP", revealIP: "Show IP")
        case .nl:
            return .init(publicIP: "Openbaar IP-adres", copyIP: "Kopieer IP", refresh: "Vernieuw",
                         copied: "Gekopieerd", copyFailed: "Kopiëren mislukt", local: "Lokale adressen",
                         settings: "Vlaginstellingen", showIP: "Toon openbaar IP-adres",
                         showLocal: "Toon lokale adressen",
                         ipHint: "Het IP-adres dat Cloudflare ziet voor deze verbinding.",
                         empty: "Geen", hideIP: "Verberg IP", revealIP: "Toon IP")
        case .ptBR:
            return .init(publicIP: "IP público", copyIP: "Copiar IP", refresh: "Atualizar",
                         copied: "Copiado", copyFailed: "Falha ao copiar", local: "Endereços locais",
                         settings: "Ajustes da bandeira", showIP: "Mostrar IP público",
                         showLocal: "Mostrar endereços locais",
                         ipHint: "O endereço IP que a Cloudflare vê nesta conexão.",
                         empty: "Nenhum", hideIP: "Ocultar IP", revealIP: "Mostrar IP")
        case .tr:
            return .init(publicIP: "Genel IP", copyIP: "IP’yi kopyala", refresh: "Yenile",
                         copied: "Kopyalandı", copyFailed: "Kopyalanamadı", local: "Yerel adresler",
                         settings: "Bayrak ayarları", showIP: "Genel IP adresini göster",
                         showLocal: "Yerel adresleri göster",
                         ipHint: "Cloudflare’in bu bağlantıda gördüğü IP adresi.",
                         empty: "Yok", hideIP: "IP’yi gizle", revealIP: "IP’yi göster")
        case .ru:
            return .init(publicIP: "Публичный IP", copyIP: "Копировать IP", refresh: "Обновить",
                         copied: "Скопировано", copyFailed: "Не удалось скопировать", local: "Локальные адреса",
                         settings: "Настройки флага", showIP: "Показывать публичный IP",
                         showLocal: "Показывать локальные адреса",
                         ipHint: "IP-адрес, который видит Cloudflare при этом подключении.",
                         empty: "Нет", hideIP: "Скрыть IP", revealIP: "Показать IP")
        case .es:
            return .init(publicIP: "IP pública", copyIP: "Copiar IP", refresh: "Actualizar",
                         copied: "Copiada", copyFailed: "No se pudo copiar", local: "Direcciones locales",
                         settings: "Ajustes de la bandera", showIP: "Mostrar IP pública",
                         showLocal: "Mostrar direcciones locales",
                         ipHint: "La dirección IP que ve Cloudflare en esta conexión.",
                         empty: "Ninguna", hideIP: "Ocultar IP", revealIP: "Mostrar IP")
        case .ca:
            return .init(publicIP: "IP pública", copyIP: "Copia la IP", refresh: "Actualitza",
                         copied: "Copiada", copyFailed: "No s’ha pogut copiar", local: "Adreces locals",
                         settings: "Configuració de la bandera", showIP: "Mostra la IP pública",
                         showLocal: "Mostra les adreces locals",
                         ipHint: "L’adreça IP que veu Cloudflare en aquesta connexió.",
                         empty: "Cap", hideIP: "Amaga la IP", revealIP: "Mostra la IP")
        case .sk:
            return .init(publicIP: "Verejná IP adresa", copyIP: "Kopírovať IP", refresh: "Obnoviť",
                         copied: "Skopírované", copyFailed: "Kopírovanie zlyhalo", local: "Lokálne adresy",
                         settings: "Nastavenia vlajky", showIP: "Zobraziť verejnú IP adresu",
                         showLocal: "Zobraziť lokálne adresy",
                         ipHint: "IP adresa, ktorú Cloudflare vidí pri tomto pripojení.",
                         empty: "Žiadne", hideIP: "Skryť IP", revealIP: "Zobraziť IP")
        case .cs:
            return .init(publicIP: "Veřejná IP adresa", copyIP: "Kopírovat IP", refresh: "Obnovit",
                         copied: "Zkopírováno", copyFailed: "Kopírování selhalo", local: "Místní adresy",
                         settings: "Nastavení vlajky", showIP: "Zobrazit veřejnou IP adresu",
                         showLocal: "Zobrazit místní adresy",
                         ipHint: "IP adresa, kterou Cloudflare vidí při tomto připojení.",
                         empty: "Žádné", hideIP: "Skrýt IP", revealIP: "Zobrazit IP")
        case .de:
            return .init(publicIP: "Öffentliche IP", copyIP: "IP kopieren", refresh: "Aktualisieren",
                         copied: "Kopiert", copyFailed: "Kopieren fehlgeschlagen", local: "Lokale Adressen",
                         settings: "Flaggeneinstellungen", showIP: "Öffentliche IP anzeigen",
                         showLocal: "Lokale Adressen anzeigen",
                         ipHint: "Die IP-Adresse, die Cloudflare bei dieser Verbindung sieht.",
                         empty: "Keine", hideIP: "IP ausblenden", revealIP: "IP anzeigen")
        case .fr:
            return .init(publicIP: "IP publique", copyIP: "Copier l’IP", refresh: "Actualiser",
                         copied: "Copiée", copyFailed: "Échec de la copie", local: "Adresses locales",
                         settings: "Réglages du drapeau", showIP: "Afficher l’IP publique",
                         showLocal: "Afficher les adresses locales",
                         ipHint: "L’adresse IP que Cloudflare voit pour cette connexion.",
                         empty: "Aucune", hideIP: "Masquer l’IP", revealIP: "Afficher l’IP")
        case .it:
            return .init(publicIP: "IP pubblico", copyIP: "Copia IP", refresh: "Aggiorna",
                         copied: "Copiato", copyFailed: "Copia non riuscita", local: "Indirizzi locali",
                         settings: "Impostazioni della bandiera", showIP: "Mostra IP pubblico",
                         showLocal: "Mostra indirizzi locali",
                         ipHint: "L’indirizzo IP che Cloudflare vede per questa connessione.",
                         empty: "Nessuno", hideIP: "Nascondi IP", revealIP: "Mostra IP")
        case .ja:
            return .init(publicIP: "公開 IP アドレス", copyIP: "IP をコピー", refresh: "更新",
                         copied: "コピーしました", copyFailed: "コピーできませんでした", local: "ローカルアドレス",
                         settings: "国旗の設定", showIP: "公開 IP アドレスを表示",
                         showLocal: "ローカルアドレスを表示",
                         ipHint: "この接続で Cloudflare に表示される IP アドレスです。",
                         empty: "なし", hideIP: "IP を隠す", revealIP: "IP を表示")
        case .ko:
            return .init(publicIP: "공인 IP", copyIP: "IP 복사", refresh: "새로 고침",
                         copied: "복사됨", copyFailed: "복사 실패", local: "로컬 주소",
                         settings: "국기 설정", showIP: "공인 IP 표시",
                         showLocal: "로컬 주소 표시",
                         ipHint: "이 연결에서 Cloudflare에 표시되는 IP 주소입니다.",
                         empty: "없음", hideIP: "IP 가리기", revealIP: "IP 표시")
        case .uk:
            return .init(publicIP: "Публічна IP-адреса", copyIP: "Копіювати IP", refresh: "Оновити",
                         copied: "Скопійовано", copyFailed: "Не вдалося скопіювати", local: "Локальні адреси",
                         settings: "Параметри прапора", showIP: "Показувати публічну IP-адресу",
                         showLocal: "Показувати локальні адреси",
                         ipHint: "IP-адреса, яку бачить Cloudflare під час цього з’єднання.",
                         empty: "Немає", hideIP: "Сховати IP", revealIP: "Показати IP")
        case .zhHans:
            return .init(publicIP: "公网 IP", copyIP: "复制 IP", refresh: "刷新",
                         copied: "已复制", copyFailed: "复制失败", local: "本地地址",
                         settings: "旗帜设置", showIP: "显示公网 IP",
                         showLocal: "显示本地地址",
                         ipHint: "Cloudflare 在此连接中看到的 IP 地址。",
                         empty: "无", hideIP: "隐藏 IP", revealIP: "显示 IP")
        case .zhTW:
            return .init(publicIP: "公用 IP", copyIP: "拷貝 IP", refresh: "重新整理",
                         copied: "已拷貝", copyFailed: "拷貝失敗", local: "本機位址",
                         settings: "旗幟設定", showIP: "顯示公用 IP",
                         showLocal: "顯示本機位址",
                         ipHint: "Cloudflare 在此連線中看到的 IP 位址。",
                         empty: "無", hideIP: "隱藏 IP", revealIP: "顯示 IP")
        case .zhHK:
            return .init(publicIP: "公用 IP", copyIP: "複製 IP", refresh: "重新整理",
                         copied: "已複製", copyFailed: "複製失敗", local: "本機地址",
                         settings: "旗幟設定", showIP: "顯示公用 IP",
                         showLocal: "顯示本機地址",
                         ipHint: "Cloudflare 在此連線中看到的 IP 地址。",
                         empty: "無", hideIP: "隱藏 IP", revealIP: "顯示 IP")
        }
    }
}
