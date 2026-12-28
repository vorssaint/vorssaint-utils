// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct ExitCountryStrings {
    let title: String
    let caption: String
    let pin: String
    let unknown: String
    let refresh: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(title: "Exit country", caption: "Cloudflare sees your public IP to estimate the country. Checks run when Network is open or the flag is pinned, on network changes and every 5 minutes. No IP is saved.",
                         pin: "Show a separate flag in the menu bar", unknown: "Unknown", refresh: "Refresh country")
        case .nl:
            return .init(title: "Land van uitgang", caption: "Cloudflare ziet je openbare IP-adres om het land te bepalen. Controle bij het openen van Netwerk of bij een vastgezette vlag, bij netwerkwijzigingen en elke 5 minuten. Je IP-adres wordt niet bewaard.",
                         pin: "Toon een aparte vlag in de menubalk", unknown: "Onbekend", refresh: "Land vernieuwen")
        case .ptBR:
            return .init(title: "País de saída", caption: "A Cloudflare vê seu IP público para estimar o país. A verificação ocorre com Rede aberta ou a bandeira fixada, ao mudar de rede e a cada 5 minutos. O IP não é salvo.",
                         pin: "Mostrar bandeira separada na barra de menus", unknown: "Desconhecido", refresh: "Atualizar país")
        case .tr:
            return .init(title: "Çıkış ülkesi", caption: "Cloudflare ülkeyi tahmin etmek için genel IP adresinizi görür. Ağ açıkken veya bayrak sabitlenmişken ağ değiştiğinde ve her 5 dakikada bir kontrol edilir. IP adresi kaydedilmez.",
                         pin: "Menü çubuğunda ayrı bir bayrak göster", unknown: "Bilinmiyor", refresh: "Ülkeyi yenile")
        case .ru:
            return .init(title: "Страна выхода", caption: "Cloudflare определяет страну по вашему публичному IP. Пока открыта панель «Сеть» или закреплён флаг, проверка идёт при смене сети и каждые 5 минут. IP не сохраняется.",
                         pin: "Показывать отдельный флаг в строке меню", unknown: "Неизвестно", refresh: "Обновить страну")
        case .es:
            return .init(title: "País de salida", caption: "Cloudflare ve tu IP pública para estimar el país. Con Red abierta o la bandera fijada, se comprueba al cambiar de red y cada 5 minutos. No se guarda la IP.",
                         pin: "Mostrar una bandera aparte en la barra de menús", unknown: "Desconocido", refresh: "Actualizar país")
        case .ca:
            return .init(title: "País de sortida", caption: "Cloudflare veu la teva IP pública per estimar el país. Amb Xarxa oberta o la bandera fixada, es comprova quan canvia la xarxa i cada 5 minuts. No es desa la IP.",
                         pin: "Mostra una bandera independent a la barra de menús", unknown: "Desconegut", refresh: "Actualitza el país")
        case .sk:
            return .init(title: "Krajina výstupu", caption: "Cloudflare vidí vašu verejnú IP adresu a odhadne krajinu. Keď je otvorený panel Sieť alebo pripnutá vlajka, kontrola prebehne pri zmene siete a každých 5 minút. IP adresa sa neukladá.",
                         pin: "Zobraziť samostatnú vlajku v lište", unknown: "Neznáma", refresh: "Obnoviť krajinu")
        case .cs:
            return .init(title: "Země výstupu", caption: "Cloudflare vidí vaši veřejnou IP adresu a odhadne zemi. Při otevřeném panelu Síť nebo připnuté vlajce probíhá kontrola při změně sítě a každých 5 minut. IP adresa se neukládá.",
                         pin: "Zobrazit samostatnou vlajku v řádku nabídek", unknown: "Neznámá", refresh: "Aktualizovat zemi")
        case .de:
            return .init(title: "Austrittsland", caption: "Cloudflare erkennt das Land anhand deiner öffentlichen IP. Bei geöffnetem Netzwerkbereich oder angehefteter Flagge erfolgt die Prüfung bei Netzwerkwechsel und alle 5 Minuten. Die IP wird nicht gespeichert.",
                         pin: "Separate Flagge in der Menüleiste anzeigen", unknown: "Unbekannt", refresh: "Land aktualisieren")
        case .fr:
            return .init(title: "Pays de sortie", caption: "Cloudflare voit votre IP publique pour estimer le pays. Si le panneau Réseau est ouvert ou le drapeau épinglé, le pays est vérifié à chaque changement de réseau et toutes les 5 minutes. L’IP n’est pas enregistrée.",
                         pin: "Afficher un drapeau distinct dans la barre des menus", unknown: "Inconnu", refresh: "Actualiser le pays")
        case .it:
            return .init(title: "Paese di uscita", caption: "Cloudflare vede il tuo IP pubblico per stimare il paese. Con Rete aperta o la bandiera fissata, la verifica avviene al cambio di rete e ogni 5 minuti. L’IP non viene salvato.",
                         pin: "Mostra una bandiera separata nella barra dei menu", unknown: "Sconosciuto", refresh: "Aggiorna paese")
        case .ja:
            return .init(title: "出口の国", caption: "Cloudflare が公開 IP アドレスから国を推定します。ネットワークを開いている間、または国旗を固定している間、ネットワークの変更時と5分ごとに確認します。IP アドレスは保存されません。",
                         pin: "メニューバーに国旗を個別に表示", unknown: "不明", refresh: "国を更新")
        case .ko:
            return .init(title: "출구 국가", caption: "Cloudflare가 공개 IP 주소로 국가를 추정합니다. 네트워크 패널이 열려 있거나 국기가 고정되어 있으면 네트워크 변경 시 및 5분마다 확인합니다. IP 주소는 저장되지 않습니다.",
                         pin: "메뉴 막대에 별도 국기 표시", unknown: "알 수 없음", refresh: "국가 새로 고침")
        case .uk:
            return .init(title: "Країна виходу", caption: "Cloudflare визначає країну за вашою публічною IP-адресою. Поки відкрито панель «Мережа» або закріплено прапор, перевірка відбувається під час зміни мережі й кожні 5 хвилин. IP-адреса не зберігається.",
                         pin: "Показувати окремий прапор у смузі меню", unknown: "Невідомо", refresh: "Оновити країну")
        case .zhHans:
            return .init(title: "出口国家或地区", caption: "Cloudflare 会根据你的公网 IP 估算所在国家或地区。打开网络面板或固定旗帜后，每次网络变化时及每 5 分钟检查一次。不会保存 IP。",
                         pin: "在菜单栏单独显示旗帜", unknown: "未知", refresh: "刷新国家或地区")
        case .zhTW:
            return .init(title: "出口國家或地區", caption: "Cloudflare 會根據你的公用 IP 推估國家或地區。開啟網路面板或釘選旗幟後，每當網路變更時及每 5 分鐘檢查一次。不會儲存 IP。",
                         pin: "在選單列單獨顯示旗幟", unknown: "未知", refresh: "重新整理國家或地區")
        case .zhHK:
            return .init(title: "出口國家或地區", caption: "Cloudflare 會根據你的公用 IP 估算國家或地區。開啟網絡面板或固定旗幟後，每當網絡變更時及每 5 分鐘檢查一次。不會儲存 IP。",
                         pin: "在選單列獨立顯示旗幟", unknown: "未知", refresh: "重新整理國家或地區")
        }
    }
}
