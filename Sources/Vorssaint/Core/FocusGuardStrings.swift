// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FocusGuardStrings {
    let name: String
    let description: String
    let enable: String
    let enableCaption: String
    let recentTitle: String
    let recentEmpty: String
    let allow: String
    let allowedTitle: String
    let allowedCaption: String
    let allowedEmpty: String
}

extension FeatureStrings {
    static func focusGuard(_ language: AppLanguage) -> FocusGuardStrings {
        switch language {
        case .enUS:
            return .init(
                name: "Focus guard",
                description: "Stops apps from jumping in front of what you are doing.",
                enable: "Stop apps from taking over the screen",
                enableCaption: "When an app comes forward and you did not click or switch to it, you go straight back to what you were doing. The app stays open behind. You may see a brief flicker.",
                recentTitle: "Recently stopped",
                recentEmpty: "Nothing yet",
                allow: "Always allow",
                allowedTitle: "Allowed apps",
                allowedCaption: "These apps can always come to the front.",
                allowedEmpty: "None"
            )
        case .nl:
            return .init(
                name: "Focusbewaker",
                description: "Voorkomt dat apps voor je werk springen.",
                enable: "Voorkom dat apps het scherm overnemen",
                enableCaption: "Als een app naar voren komt zonder dat je erop klikte of ernaar overschakelde, ga je meteen terug naar waar je mee bezig was. De app blijft erachter open. Je kunt een korte flits zien.",
                recentTitle: "Onlangs tegengehouden",
                recentEmpty: "Nog niets",
                allow: "Sta altijd toe",
                allowedTitle: "Toegestane apps",
                allowedCaption: "Deze apps mogen altijd naar voren komen.",
                allowedEmpty: "Geen"
            )
        case .ptBR:
            return .init(
                name: "Proteção de foco",
                description: "Impede que apps apareçam na frente do que você está fazendo.",
                enable: "Impedir que apps tomem conta da tela",
                enableCaption: "Quando um app vem para a frente sem você clicar ou mudar para ele, você volta direto ao que estava fazendo. O app continua aberto atrás. Pode haver uma breve piscada.",
                recentTitle: "Barrados recentemente",
                recentEmpty: "Nada ainda",
                allow: "Permitir sempre",
                allowedTitle: "Apps permitidos",
                allowedCaption: "Estes apps sempre podem vir para a frente.",
                allowedEmpty: "Nenhum"
            )
        case .tr:
            return .init(
                name: "Odak koruması",
                description: "Uygulamaların yaptığınız işin önüne geçmesini engeller.",
                enable: "Uygulamaların ekranı ele geçirmesini engelle",
                enableCaption: "Tıklamadığınız veya geçiş yapmadığınız bir uygulama öne geldiğinde hemen yaptığınız işe dönersiniz. Uygulama arkada açık kalır. Kısa bir titreme görebilirsiniz.",
                recentTitle: "Son engellenenler",
                recentEmpty: "Henüz yok",
                allow: "Her zaman izin ver",
                allowedTitle: "İzin verilen uygulamalar",
                allowedCaption: "Bu uygulamalar her zaman öne gelebilir.",
                allowedEmpty: "Yok"
            )
        case .ru:
            return .init(
                name: "Защита фокуса",
                description: "Не даёт приложениям появляться поверх вашей работы.",
                enable: "Не давать приложениям перехватывать экран",
                enableCaption: "Если приложение выходит на передний план без вашего щелчка или переключения, вы сразу вернётесь к своему занятию. Приложение останется открытым позади. Возможно короткое мерцание.",
                recentTitle: "Недавно остановленные",
                recentEmpty: "Пока ничего",
                allow: "Всегда разрешать",
                allowedTitle: "Разрешённые приложения",
                allowedCaption: "Эти приложения всегда могут выходить на передний план.",
                allowedEmpty: "Нет"
            )
        case .es:
            return .init(
                name: "Protección del foco",
                description: "Evita que las apps se pongan delante de lo que estás haciendo.",
                enable: "Evitar que las apps se adueñen de la pantalla",
                enableCaption: "Cuando una app pasa al frente sin que hagas clic en ella ni cambies a ella, vuelves enseguida a lo que estabas haciendo. La app sigue abierta detrás. Puede verse un breve parpadeo.",
                recentTitle: "Detenidas recientemente",
                recentEmpty: "Nada todavía",
                allow: "Permitir siempre",
                allowedTitle: "Apps permitidas",
                allowedCaption: "Estas apps siempre pueden pasar al frente.",
                allowedEmpty: "Ninguna"
            )
        case .ca:
            return .init(
                name: "Protecció del focus",
                description: "Evita que les apps es posin davant del que estàs fent.",
                enable: "Evita que les apps s’apoderin de la pantalla",
                enableCaption: "Quan una app passa al davant sense que hi facis clic ni hi canviïs, tornes de seguida al que estaves fent. L’app continua oberta al darrere. Pots veure un breu parpelleig.",
                recentTitle: "Aturades recentment",
                recentEmpty: "Encara res",
                allow: "Permet sempre",
                allowedTitle: "Apps permeses",
                allowedCaption: "Aquestes apps sempre poden passar al davant.",
                allowedEmpty: "Cap"
            )
        case .sk:
            return .init(
                name: "Ochrana zamerania",
                description: "Zabráni apkám vyskakovať pred to, čo práve robíte.",
                enable: "Zabrániť apkám v preberaní obrazovky",
                enableCaption: "Keď sa apka dostane dopredu bez toho, aby ste na ňu klikli alebo prepli, hneď sa vrátite k tomu, čo ste robili. Apka zostane otvorená v pozadí. Môžete zahliadnuť krátke bliknutie.",
                recentTitle: "Nedávno zastavené",
                recentEmpty: "Zatiaľ nič",
                allow: "Vždy povoliť",
                allowedTitle: "Povolené apky",
                allowedCaption: "Tieto apky sa môžu vždy dostať dopredu.",
                allowedEmpty: "Žiadne"
            )
        case .cs:
            return .init(
                name: "Ochrana soustředění",
                description: "Zabrání aplikacím vyskakovat před to, co právě děláte.",
                enable: "Zabránit aplikacím v převzetí obrazovky",
                enableCaption: "Když se aplikace dostane dopředu, aniž byste na ni klikli nebo přepnuli, hned se vrátíte k tomu, co jste dělali. Aplikace zůstane otevřená v pozadí. Můžete zahlédnout krátké bliknutí.",
                recentTitle: "Nedávno zastavené",
                recentEmpty: "Zatím nic",
                allow: "Vždy povolit",
                allowedTitle: "Povolené aplikace",
                allowedCaption: "Tyto aplikace se mohou vždy dostat dopředu.",
                allowedEmpty: "Žádné"
            )
        case .de:
            return .init(
                name: "Fokusschutz",
                description: "Verhindert, dass sich Apps vor deine Arbeit drängen.",
                enable: "Apps daran hindern, den Bildschirm zu übernehmen",
                enableCaption: "Wenn eine App nach vorne kommt, ohne dass du sie angeklickt oder zu ihr gewechselt hast, kehrst du sofort zu deiner Arbeit zurück. Die App bleibt dahinter geöffnet. Ein kurzes Flackern ist möglich.",
                recentTitle: "Kürzlich gestoppt",
                recentEmpty: "Noch nichts",
                allow: "Immer erlauben",
                allowedTitle: "Erlaubte Apps",
                allowedCaption: "Diese Apps dürfen immer nach vorne kommen.",
                allowedEmpty: "Keine"
            )
        case .fr:
            return .init(
                name: "Protection du focus",
                description: "Empêche les apps de passer devant ce que vous faites.",
                enable: "Empêcher les apps de prendre le contrôle de l’écran",
                enableCaption: "Lorsqu’une app passe au premier plan sans que vous ayez cliqué dessus ou basculé vers elle, vous revenez aussitôt à ce que vous faisiez. L’app reste ouverte derrière. Un bref scintillement est possible.",
                recentTitle: "Bloquées récemment",
                recentEmpty: "Rien pour l’instant",
                allow: "Toujours autoriser",
                allowedTitle: "Apps autorisées",
                allowedCaption: "Ces apps peuvent toujours passer au premier plan.",
                allowedEmpty: "Aucune"
            )
        case .it:
            return .init(
                name: "Protezione focus",
                description: "Impedisce alle app di mettersi davanti a ciò che stai facendo.",
                enable: "Impedisci alle app di occupare lo schermo",
                enableCaption: "Quando un’app passa in primo piano senza che tu abbia fatto clic o sia passato ad essa, torni subito a ciò che stavi facendo. L’app resta aperta dietro. Potresti notare un breve sfarfallio.",
                recentTitle: "Fermate di recente",
                recentEmpty: "Ancora niente",
                allow: "Consenti sempre",
                allowedTitle: "App consentite",
                allowedCaption: "Queste app possono sempre passare in primo piano.",
                allowedEmpty: "Nessuna"
            )
        case .ja:
            return .init(
                name: "フォーカスガード",
                description: "作業中の画面の前にアプリが割り込むのを防ぎます。",
                enable: "アプリが画面を奪うのを防ぐ",
                enableCaption: "クリックや切り替えをしていないアプリが前面に出ると、すぐに元の作業に戻ります。アプリは背後で開いたままです。一瞬ちらつくことがあります。",
                recentTitle: "最近止めたアプリ",
                recentEmpty: "まだありません",
                allow: "常に許可",
                allowedTitle: "許可するアプリ",
                allowedCaption: "これらのアプリはいつでも前面に出られます。",
                allowedEmpty: "なし"
            )
        case .ko:
            return .init(
                name: "포커스 보호",
                description: "앱이 작업 중인 화면 앞으로 끼어드는 것을 막습니다.",
                enable: "앱이 화면을 차지하지 못하게 하기",
                enableCaption: "클릭하거나 전환하지 않은 앱이 앞으로 나오면 하던 작업으로 바로 돌아갑니다. 앱은 뒤에 열린 채로 있습니다. 잠깐 깜빡일 수 있습니다.",
                recentTitle: "최근에 막은 앱",
                recentEmpty: "아직 없음",
                allow: "항상 허용",
                allowedTitle: "허용된 앱",
                allowedCaption: "이 앱들은 언제든지 앞으로 나올 수 있습니다.",
                allowedEmpty: "없음"
            )
        case .zhHans:
            return .init(
                name: "焦点保护",
                description: "防止 App 突然跳到你正在做的事情前面。",
                enable: "阻止 App 抢占屏幕",
                enableCaption: "如果某个 App 在你没有点按或切换的情况下来到最前面，你会立即回到刚才的工作。该 App 仍在后面保持打开。可能会短暂闪烁。",
                recentTitle: "最近阻止",
                recentEmpty: "暂无",
                allow: "始终允许",
                allowedTitle: "允许的 App",
                allowedCaption: "这些 App 始终可以来到最前面。",
                allowedEmpty: "无"
            )
        case .zhTW:
            return .init(
                name: "焦點保護",
                description: "防止 App 突然跳到你正在做的事情前面。",
                enable: "阻止 App 搶佔螢幕",
                enableCaption: "如果某個 App 在你沒有點按或切換的情況下來到最前面，你會立即回到剛才的工作。該 App 仍會在後方保持開啟。可能會短暫閃爍。",
                recentTitle: "最近阻止",
                recentEmpty: "尚無項目",
                allow: "永遠允許",
                allowedTitle: "允許的 App",
                allowedCaption: "這些 App 永遠可以來到最前面。",
                allowedEmpty: "無"
            )
        case .zhHK:
            return .init(
                name: "焦點保護",
                description: "防止 App 突然跳到你正在做的事情前面。",
                enable: "阻止 App 佔據螢幕",
                enableCaption: "如果某個 App 在你沒有點按或切換的情況下來到最前面，你會立即返回剛才的工作。該 App 仍會在後方保持開啟。可能會短暫閃爍。",
                recentTitle: "最近阻止",
                recentEmpty: "暫無項目",
                allow: "永遠允許",
                allowedTitle: "允許的 App",
                allowedCaption: "這些 App 永遠可以來到最前面。",
                allowedEmpty: "無"
            )
        case .uk:
            return .init(
                name: "Захист фокуса",
                description: "Не дає програмам з’являтися поверх вашої роботи.",
                enable: "Не давати програмам перехоплювати екран",
                enableCaption: "Якщо програма виходить на передній план без вашого клацання чи перемикання, ви одразу повернетеся до своєї справи. Програма залишиться відкритою позаду. Можливе коротке мерехтіння.",
                recentTitle: "Нещодавно зупинені",
                recentEmpty: "Поки нічого",
                allow: "Завжди дозволяти",
                allowedTitle: "Дозволені програми",
                allowedCaption: "Ці програми завжди можуть виходити на передній план.",
                allowedEmpty: "Немає"
            )
        }
    }
}
