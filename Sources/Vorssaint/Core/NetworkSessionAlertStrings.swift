// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the session-ending alert on the Network card. Same contract as
/// the other FeatureStrings structs: memberwise init with labeled arguments in
/// declaration order, one static per language, all in this file.
struct NetworkSessionAlertStrings {
    let alertTitle: String
    let leadsHeading: String
    let leadsNone: String
    let reconnectOption: String
    let reconnectCaption: String
    let caption: String
    let warnTitle: String
    let warnBodyFormat: String
    let endedTitle: String
    let endedBody: String
    let endedReconnectBody: String
}

extension FeatureStrings {
    static func networkSessionAlert(_ language: AppLanguage) -> NetworkSessionAlertStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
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
        }
    }
}

extension NetworkSessionAlertStrings {
    static let enUS = NetworkSessionAlertStrings(
        alertTitle: "Session ending",
        leadsHeading: "Warn me before it ends",
        leadsNone: "At the end only",
        reconnectOption: "Reconnect Wi-Fi when it ends",
        reconnectCaption: "Turns Wi-Fi off and on once the network says the session is over, so macOS can show the login page again. Wi-Fi only, and at most once every 10 minutes.",
        caption: "While this alert is on, checks the network’s session time in the background, roughly every 2 minutes.",
        warnTitle: "Network session ending soon",
        warnBodyFormat: "About %@ left. Renew it before the connection drops.",
        endedTitle: "Network session ended",
        endedBody: "The network says your session is over. Sign in again to get back online.",
        endedReconnectBody: "The network says your session is over. Reconnecting Wi-Fi so the login page can appear."
    )

    static let nl = NetworkSessionAlertStrings(
        alertTitle: "Sessie loopt af",
        leadsHeading: "Waarschuw me vóór het einde",
        leadsNone: "Alleen bij het einde",
        reconnectOption: "Wifi opnieuw verbinden na afloop",
        reconnectCaption: "Zet wifi uit en weer aan zodra het netwerk meldt dat de sessie voorbij is, zodat macOS de inlogpagina opnieuw kan tonen. Alleen wifi, hooguit eens per 10 minuten.",
        caption: "Controleert op de achtergrond de sessietijd van het netwerk zolang deze melding aan staat, ongeveer elke 2 minuten.",
        warnTitle: "Netwerksessie loopt bijna af",
        warnBodyFormat: "Nog ongeveer %@. Verleng de sessie voordat de verbinding wegvalt.",
        endedTitle: "Netwerksessie beëindigd",
        endedBody: "Het netwerk meldt dat je sessie voorbij is. Log opnieuw in om weer online te komen.",
        endedReconnectBody: "Het netwerk meldt dat je sessie voorbij is. Wifi wordt opnieuw verbonden zodat de inlogpagina kan verschijnen."
    )

    static let ptBR = NetworkSessionAlertStrings(
        alertTitle: "Fim da sessão",
        leadsHeading: "Avisar antes do fim",
        leadsNone: "Só no fim",
        reconnectOption: "Reconectar o Wi-Fi no fim",
        reconnectCaption: "Desliga e liga o Wi-Fi quando a rede informa que a sessão acabou, para o macOS poder mostrar a página de login de novo. Só em Wi-Fi e no máximo uma vez a cada 10 minutos.",
        caption: "Enquanto este alerta estiver ativo, consulta em segundo plano o tempo de sessão da rede, a cada 2 minutos aproximadamente.",
        warnTitle: "Sessão da rede quase acabando",
        warnBodyFormat: "Restam cerca de %@. Renove antes que a conexão caia.",
        endedTitle: "Sessão da rede encerrada",
        endedBody: "A rede informa que sua sessão acabou. Entre de novo para voltar a ficar online.",
        endedReconnectBody: "A rede informa que sua sessão acabou. Reconectando o Wi-Fi para a página de login aparecer."
    )

    static let tr = NetworkSessionAlertStrings(
        alertTitle: "Oturum bitiyor",
        leadsHeading: "Bitmeden önce uyar",
        leadsNone: "Yalnızca bitişte",
        reconnectOption: "Bitince Wi-Fi’yi yeniden bağla",
        reconnectCaption: "Ağ oturumun bittiğini bildirdiğinde Wi-Fi’yi kapatıp açar; böylece macOS giriş sayfasını yeniden gösterebilir. Yalnızca Wi-Fi’de ve en çok 10 dakikada bir.",
        caption: "Bu uyarı açıkken ağın oturum süresini arka planda yaklaşık 2 dakikada bir kontrol eder.",
        warnTitle: "Ağ oturumu yakında bitiyor",
        warnBodyFormat: "Yaklaşık %@ kaldı. Bağlantı kopmadan önce yenile.",
        endedTitle: "Ağ oturumu bitti",
        endedBody: "Ağ, oturumunun bittiğini bildiriyor. Yeniden çevrimiçi olmak için tekrar giriş yap.",
        endedReconnectBody: "Ağ, oturumunun bittiğini bildiriyor. Giriş sayfası görünsün diye Wi-Fi yeniden bağlanıyor."
    )

    static let ru = NetworkSessionAlertStrings(
        alertTitle: "Сеанс заканчивается",
        leadsHeading: "Предупреждать до конца",
        leadsNone: "Только по окончании",
        reconnectOption: "Переподключать Wi-Fi по окончании",
        reconnectCaption: "Выключает и снова включает Wi-Fi, когда сеть сообщает, что сеанс закончился, чтобы macOS снова показала страницу входа. Только для Wi-Fi и не чаще раза в 10 минут.",
        caption: "Пока оповещение включено, в фоне проверяет время сеанса сети примерно раз в 2 минуты.",
        warnTitle: "Сеанс сети скоро закончится",
        warnBodyFormat: "Осталось около %@. Продлите его, пока соединение не оборвалось.",
        endedTitle: "Сеанс сети закончился",
        endedBody: "Сеть сообщает, что ваш сеанс закончился. Войдите снова, чтобы вернуться в сеть.",
        endedReconnectBody: "Сеть сообщает, что ваш сеанс закончился. Wi-Fi переподключается, чтобы появилась страница входа."
    )

    static let es = NetworkSessionAlertStrings(
        alertTitle: "Fin de la sesión",
        leadsHeading: "Avisarme antes del final",
        leadsNone: "Solo al terminar",
        reconnectOption: "Reconectar el Wi-Fi al terminar",
        reconnectCaption: "Apaga y enciende el Wi-Fi cuando la red indica que la sesión ha terminado, para que macOS vuelva a mostrar la página de inicio de sesión. Solo con Wi-Fi y como máximo una vez cada 10 minutos.",
        caption: "Mientras este aviso esté activado, consulta en segundo plano el tiempo de sesión de la red, aproximadamente cada 2 minutos.",
        warnTitle: "La sesión de la red está por terminar",
        warnBodyFormat: "Quedan unos %@. Renuévala antes de que se corte la conexión.",
        endedTitle: "Sesión de la red terminada",
        endedBody: "La red indica que tu sesión ha terminado. Inicia sesión de nuevo para volver a estar en línea.",
        endedReconnectBody: "La red indica que tu sesión ha terminado. Reconectando el Wi-Fi para que aparezca la página de inicio de sesión."
    )

    static let ca = NetworkSessionAlertStrings(
        alertTitle: "Final de la sessió",
        leadsHeading: "Avisa’m abans del final",
        leadsNone: "Només al final",
        reconnectOption: "Reconnecta la Wi‑Fi en acabar",
        reconnectCaption: "Apaga i torna a encendre la Wi‑Fi quan la xarxa indica que la sessió ha acabat, perquè macOS torni a mostrar la pàgina d’inici de sessió. Només amb Wi‑Fi i com a màxim un cop cada 10 minuts.",
        caption: "Mentre aquest avís estigui activat, consulta en segon pla el temps de sessió de la xarxa, aproximadament cada 2 minuts.",
        warnTitle: "La sessió de la xarxa està a punt d’acabar",
        warnBodyFormat: "Queden uns %@. Renova-la abans que es talli la connexió.",
        endedTitle: "Sessió de la xarxa acabada",
        endedBody: "La xarxa indica que la teva sessió ha acabat. Torna a iniciar sessió per tornar a estar en línia.",
        endedReconnectBody: "La xarxa indica que la teva sessió ha acabat. Reconnectant la Wi‑Fi perquè aparegui la pàgina d’inici de sessió."
    )

    static let sk = NetworkSessionAlertStrings(
        alertTitle: "Koniec relácie",
        leadsHeading: "Upozorniť pred koncom",
        leadsNone: "Iba na konci",
        reconnectOption: "Znova pripojiť Wi-Fi na konci",
        reconnectCaption: "Vypne a znova zapne Wi-Fi, keď sieť oznámi, že relácia skončila, aby macOS mohol znova zobraziť prihlasovaciu stránku. Iba pri Wi-Fi a najviac raz za 10 minút.",
        caption: "Kým je toto upozornenie zapnuté, na pozadí zisťuje čas relácie siete približne každé 2 minúty.",
        warnTitle: "Relácia v sieti sa čoskoro skončí",
        warnBodyFormat: "Zostáva približne %@. Obnovte ju skôr, než sa spojenie preruší.",
        endedTitle: "Relácia v sieti skončila",
        endedBody: "Sieť oznamuje, že vaša relácia skončila. Prihláste sa znova, aby ste boli opäť online.",
        endedReconnectBody: "Sieť oznamuje, že vaša relácia skončila. Wi-Fi sa znova pripája, aby sa zobrazila prihlasovacia stránka."
    )

    static let cs = NetworkSessionAlertStrings(
        alertTitle: "Konec relace",
        leadsHeading: "Upozornit před koncem",
        leadsNone: "Jen na konci",
        reconnectOption: "Znovu připojit Wi-Fi na konci",
        reconnectCaption: "Vypne a znovu zapne Wi-Fi, když síť oznámí, že relace skončila, aby macOS mohl znovu zobrazit přihlašovací stránku. Jen u Wi-Fi a nejvýše jednou za 10 minut.",
        caption: "Dokud je toto upozornění zapnuté, na pozadí zjišťuje čas relace sítě přibližně každé 2 minuty.",
        warnTitle: "Relace v síti brzy skončí",
        warnBodyFormat: "Zbývá přibližně %@. Obnovte ji, než se spojení přeruší.",
        endedTitle: "Relace v síti skončila",
        endedBody: "Síť hlásí, že vaše relace skončila. Přihlaste se znovu, abyste byli zase online.",
        endedReconnectBody: "Síť hlásí, že vaše relace skončila. Wi-Fi se znovu připojuje, aby se zobrazila přihlašovací stránka."
    )

    static let de = NetworkSessionAlertStrings(
        alertTitle: "Sitzungsende",
        leadsHeading: "Vor dem Ende warnen",
        leadsNone: "Nur am Ende",
        reconnectOption: "WLAN am Ende neu verbinden",
        reconnectCaption: "Schaltet das WLAN aus und wieder ein, sobald das Netzwerk meldet, dass die Sitzung vorbei ist, damit macOS die Anmeldeseite erneut zeigen kann. Nur bei WLAN und höchstens alle 10 Minuten.",
        caption: "Fragt im Hintergrund die Sitzungszeit des Netzwerks ab, solange diese Meldung aktiv ist, etwa alle 2 Minuten.",
        warnTitle: "Netzwerksitzung läuft bald ab",
        warnBodyFormat: "Noch etwa %@. Verlängere sie, bevor die Verbindung abbricht.",
        endedTitle: "Netzwerksitzung beendet",
        endedBody: "Das Netzwerk meldet, dass deine Sitzung vorbei ist. Melde dich erneut an, um wieder online zu sein.",
        endedReconnectBody: "Das Netzwerk meldet, dass deine Sitzung vorbei ist. Das WLAN wird neu verbunden, damit die Anmeldeseite erscheinen kann."
    )

    static let fr = NetworkSessionAlertStrings(
        alertTitle: "Fin de session",
        leadsHeading: "M’avertir avant la fin",
        leadsNone: "Seulement à la fin",
        reconnectOption: "Reconnecter le Wi-Fi à la fin",
        reconnectCaption: "Désactive puis réactive le Wi-Fi quand le réseau indique que la session est terminée, afin que macOS puisse afficher de nouveau la page de connexion. Wi-Fi uniquement, au plus une fois toutes les 10 minutes.",
        caption: "Tant que cette alerte est activée, vérifie en arrière-plan la durée de session du réseau, environ toutes les 2 minutes.",
        warnTitle: "La session du réseau va bientôt se terminer",
        warnBodyFormat: "Il reste environ %@. Renouvelez-la avant la coupure de la connexion.",
        endedTitle: "Session du réseau terminée",
        endedBody: "Le réseau indique que votre session est terminée. Reconnectez-vous pour retrouver l’accès.",
        endedReconnectBody: "Le réseau indique que votre session est terminée. Reconnexion du Wi-Fi pour afficher la page de connexion."
    )

    static let it = NetworkSessionAlertStrings(
        alertTitle: "Fine della sessione",
        leadsHeading: "Avvisami prima della fine",
        leadsNone: "Solo alla fine",
        reconnectOption: "Riconnetti il Wi-Fi alla fine",
        reconnectCaption: "Spegne e riaccende il Wi-Fi quando la rete segnala che la sessione è finita, così macOS può mostrare di nuovo la pagina di accesso. Solo con il Wi-Fi e al massimo una volta ogni 10 minuti.",
        caption: "Finché questo avviso è attivo, controlla in background il tempo di sessione della rete, circa ogni 2 minuti.",
        warnTitle: "La sessione di rete sta per finire",
        warnBodyFormat: "Restano circa %@. Rinnovala prima che la connessione cada.",
        endedTitle: "Sessione di rete terminata",
        endedBody: "La rete segnala che la tua sessione è finita. Accedi di nuovo per tornare online.",
        endedReconnectBody: "La rete segnala che la tua sessione è finita. Riconnessione del Wi-Fi per far apparire la pagina di accesso."
    )

    static let ja = NetworkSessionAlertStrings(
        alertTitle: "セッション終了",
        leadsHeading: "終了前に知らせる",
        leadsNone: "終了時のみ",
        reconnectOption: "終了時に Wi-Fi を再接続",
        reconnectCaption: "ネットワークがセッションの終了を伝えたときに Wi-Fi をオフにしてからオンに戻し、macOS がログインページをもう一度表示できるようにします。Wi-Fi のみ、10分に1回までです。",
        caption: "この通知がオンの間、ネットワークのセッション時間をバックグラウンドで約2分ごとに確認します。",
        warnTitle: "ネットワークのセッションがまもなく終了",
        warnBodyFormat: "残り約%@です。接続が切れる前に更新してください。",
        endedTitle: "ネットワークのセッションが終了しました",
        endedBody: "ネットワークからセッション終了の通知がありました。もう一度ログインするとオンラインに戻れます。",
        endedReconnectBody: "ネットワークからセッション終了の通知がありました。ログインページを表示するため Wi-Fi を再接続しています。"
    )

    static let ko = NetworkSessionAlertStrings(
        alertTitle: "세션 종료",
        leadsHeading: "종료 전에 알림",
        leadsNone: "종료 시에만",
        reconnectOption: "종료 시 Wi-Fi 다시 연결",
        reconnectCaption: "네트워크가 세션이 끝났다고 알리면 Wi-Fi를 껐다가 다시 켜서 macOS가 로그인 페이지를 다시 표시할 수 있게 합니다. Wi-Fi에서만, 10분에 한 번까지만 실행됩니다.",
        caption: "이 알림이 켜져 있는 동안 네트워크의 세션 시간을 백그라운드에서 약 2분마다 확인합니다.",
        warnTitle: "네트워크 세션이 곧 종료됩니다",
        warnBodyFormat: "약 %@ 남았습니다. 연결이 끊기기 전에 갱신하세요.",
        endedTitle: "네트워크 세션이 종료되었습니다",
        endedBody: "네트워크에서 세션이 끝났다고 알려 왔습니다. 다시 로그인하면 온라인으로 돌아갈 수 있습니다.",
        endedReconnectBody: "네트워크에서 세션이 끝났다고 알려 왔습니다. 로그인 페이지가 나타나도록 Wi-Fi를 다시 연결하는 중입니다."
    )

    static let zhHans = NetworkSessionAlertStrings(
        alertTitle: "会话结束",
        leadsHeading: "结束前提醒我",
        leadsNone: "仅在结束时",
        reconnectOption: "结束时重新连接无线局域网",
        reconnectCaption: "网络告知会话已结束后，先关闭再打开无线局域网，让 macOS 能再次显示登录页面。仅限无线局域网，且最多每 10 分钟一次。",
        caption: "此提醒开启期间，会在后台大约每 2 分钟查询一次网络的会话时间。",
        warnTitle: "网络会话即将结束",
        warnBodyFormat: "还剩约 %@。请在连接中断前续期。",
        endedTitle: "网络会话已结束",
        endedBody: "网络告知你的会话已结束。请重新登录以恢复上网。",
        endedReconnectBody: "网络告知你的会话已结束。正在重新连接无线局域网，以便显示登录页面。"
    )

    static let zhTW = NetworkSessionAlertStrings(
        alertTitle: "工作階段結束",
        leadsHeading: "結束前提醒我",
        leadsNone: "僅在結束時",
        reconnectOption: "結束時重新連接 Wi-Fi",
        reconnectCaption: "網路告知工作階段已結束後，先關閉再開啟 Wi-Fi，讓 macOS 能再次顯示登入頁面。僅限 Wi-Fi，且最多每 10 分鐘一次。",
        caption: "此提醒開啟期間，會在背景大約每 2 分鐘查詢一次網路的工作階段時間。",
        warnTitle: "網路工作階段即將結束",
        warnBodyFormat: "還剩約 %@。請在連線中斷前續期。",
        endedTitle: "網路工作階段已結束",
        endedBody: "網路告知你的工作階段已結束。請重新登入以恢復上網。",
        endedReconnectBody: "網路告知你的工作階段已結束。正在重新連接 Wi-Fi，以便顯示登入頁面。"
    )

    static let zhHK = NetworkSessionAlertStrings(
        alertTitle: "時段結束",
        leadsHeading: "結束前提醒我",
        leadsNone: "只在結束時",
        reconnectOption: "結束時重新連接 Wi-Fi",
        reconnectCaption: "網絡通知時段已結束後，先關閉再打開 Wi-Fi，讓 macOS 可以再次顯示登入頁面。只限 Wi-Fi，而且最多每 10 分鐘一次。",
        caption: "此提醒開啟期間，會在背景大約每 2 分鐘查詢一次網絡的時段時間。",
        warnTitle: "網絡時段即將結束",
        warnBodyFormat: "尚餘約 %@。請在連線中斷前續期。",
        endedTitle: "網絡時段已結束",
        endedBody: "網絡通知你的時段已結束。請重新登入以恢復上網。",
        endedReconnectBody: "網絡通知你的時段已結束。正在重新連接 Wi-Fi，以便顯示登入頁面。"
    )

    static let uk = NetworkSessionAlertStrings(
        alertTitle: "Кінець сеансу",
        leadsHeading: "Попереджати до завершення",
        leadsNone: "Лише по завершенні",
        reconnectOption: "Перепідключати Wi-Fi по завершенні",
        reconnectCaption: "Вимикає й знову вмикає Wi-Fi, коли мережа повідомляє, що сеанс завершено, щоб macOS знову показала сторінку входу. Лише для Wi-Fi і не частіше ніж раз на 10 хвилин.",
        caption: "Поки це сповіщення ввімкнене, у фоні перевіряє час сеансу мережі приблизно раз на 2 хвилини.",
        warnTitle: "Сеанс мережі скоро завершиться",
        warnBodyFormat: "Залишилося приблизно %@. Продовжте його, поки з’єднання не обірвалося.",
        endedTitle: "Сеанс мережі завершено",
        endedBody: "Мережа повідомляє, що ваш сеанс завершено. Увійдіть знову, щоб повернутися в мережу.",
        endedReconnectBody: "Мережа повідомляє, що ваш сеанс завершено. Wi-Fi перепідключається, щоб з’явилася сторінка входу."
    )
}
