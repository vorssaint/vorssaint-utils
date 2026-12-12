// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Claude Code profiles the AI page shows and counts, each with a switch.
struct ClaudeProfileCardsStrings {
    let title: String
    let everyProfile: String
    let explanation: String
}

extension FeatureStrings {
    static func claudeProfileCards(_ language: AppLanguage) -> ClaudeProfileCardsStrings {
        switch language {
        case .enUS: return ClaudeProfileCardsStrings(
            title: "Claude Code accounts",
            everyProfile: "Show every profile at once",
            explanation: "Each Claude Code profile on this Mac, such as ~/.claude-work, and the folder chosen above get their own limits card and count toward spend. Turn one off to drop its card and leave its spend out.")
        case .ptBR: return ClaudeProfileCardsStrings(
            title: "Contas do Claude Code",
            everyProfile: "Mostrar todos os perfis de uma vez",
            explanation: "Cada perfil do Claude Code neste Mac, como ~/.claude-work, e a pasta escolhida acima ganham o próprio cartão de limites e entram nos gastos. Desative um para remover o cartão e deixar os gastos dele de fora.")
        case .tr: return ClaudeProfileCardsStrings(
            title: "Claude Code hesapları",
            everyProfile: "Tüm profilleri aynı anda göster",
            explanation: "Bu Mac’teki her Claude Code profili, örneğin ~/.claude-work, ve yukarıda seçilen klasör kendi sınır kartını alır ve harcamaya sayılır. Birini kapatırsanız kartı kalkar ve harcaması sayılmaz.")
        case .ru: return ClaudeProfileCardsStrings(
            title: "Аккаунты Claude Code",
            everyProfile: "Показывать все профили сразу",
            explanation: "Каждый профиль Claude Code на этом Mac, например ~/.claude-work, и выбранная выше папка получают свою карточку лимитов и учитываются в расходах. Выключите профиль, чтобы убрать карточку и не учитывать его расходы.")
        case .es: return ClaudeProfileCardsStrings(
            title: "Cuentas de Claude Code",
            everyProfile: "Mostrar todos los perfiles a la vez",
            explanation: "Cada perfil de Claude Code en este Mac, como ~/.claude-work, y la carpeta elegida arriba tienen su propia tarjeta de límites y cuentan en el gasto. Desactiva uno para quitar su tarjeta y dejar fuera su gasto.")
        case .sk: return ClaudeProfileCardsStrings(
            title: "Účty Claude Code",
            everyProfile: "Zobraziť všetky profily naraz",
            explanation: "Každý profil Claude Code v tomto Macu, napríklad ~/.claude-work, a priečinok vybraný vyššie majú vlastnú kartu limitov a započítavajú sa do výdavkov. Vypnutím profilu zmizne jeho karta a jeho výdavky sa nezapočítajú.")
        case .de: return ClaudeProfileCardsStrings(
            title: "Claude Code-Konten",
            everyProfile: "Alle Profile gleichzeitig zeigen",
            explanation: "Jedes Claude Code-Profil auf diesem Mac, etwa ~/.claude-work, und der oben gewählte Ordner erhalten eine eigene Limitkarte und zählen zu den Ausgaben. Schalte eines aus, um seine Karte zu entfernen und seine Ausgaben nicht mitzuzählen.")
        case .fr: return ClaudeProfileCardsStrings(
            title: "Comptes Claude Code",
            everyProfile: "Afficher tous les profils à la fois",
            explanation: "Chaque profil Claude Code sur ce Mac, comme ~/.claude-work, et le dossier choisi ci-dessus ont leur propre carte de limites et comptent dans les dépenses. Désactivez-en un pour retirer sa carte et exclure ses dépenses.")
        case .it: return ClaudeProfileCardsStrings(
            title: "Account Claude Code",
            everyProfile: "Mostra tutti i profili insieme",
            explanation: "Ogni profilo di Claude Code su questo Mac, come ~/.claude-work, e la cartella scelta sopra hanno la propria scheda dei limiti e contano nella spesa. Disattivane uno per togliere la sua scheda ed escluderne la spesa.")
        case .ja: return ClaudeProfileCardsStrings(
            title: "Claude Codeアカウント",
            everyProfile: "すべてのプロファイルを同時に表示",
            explanation: "このMacにあるClaude Codeのプロファイル（~/.claude-workなど）と上で選んだフォルダには、それぞれ上限カードが表示され、利用額に含まれます。オフにすると、そのカードが消え、利用額にも含まれなくなります。")
        case .ko: return ClaudeProfileCardsStrings(
            title: "Claude Code 계정",
            everyProfile: "모든 프로필을 한 번에 표시",
            explanation: "이 Mac에 있는 Claude Code 프로필(예: ~/.claude-work)과 위에서 선택한 폴더마다 한도 카드가 따로 표시되고 지출에 포함됩니다. 끄면 해당 카드가 사라지고 지출에서도 제외됩니다.")
        case .uk: return ClaudeProfileCardsStrings(
            title: "Облікові записи Claude Code",
            everyProfile: "Показувати всі профілі одночасно",
            explanation: "Кожен профіль Claude Code на цьому Mac, наприклад ~/.claude-work, і вибрана вище папка мають власну картку лімітів і враховуються у витратах. Вимкніть профіль, щоб прибрати картку й не враховувати його витрати.")
        case .zhHans: return ClaudeProfileCardsStrings(
            title: "Claude Code 账户",
            everyProfile: "同时显示所有配置",
            explanation: "这台 Mac 上的每个 Claude Code 配置（例如 ~/.claude-work）以及上方选择的文件夹都有自己的额度卡片，并计入花费。关闭后，其卡片会隐藏，花费也不再计入。")
        case .zhTW: return ClaudeProfileCardsStrings(
            title: "Claude Code 帳號",
            everyProfile: "同時顯示所有設定檔",
            explanation: "這台 Mac 上的每個 Claude Code 設定檔（例如 ~/.claude-work）以及上方選擇的資料夾都有自己的額度卡片，並計入花費。關閉後，其卡片會隱藏，花費也不再計入。")
        case .zhHK: return ClaudeProfileCardsStrings(
            title: "Claude Code 帳戶",
            everyProfile: "同時顯示所有設定檔",
            explanation: "這部 Mac 上的每個 Claude Code 設定檔（例如 ~/.claude-work）以及上方選擇的資料夾都有自己的額度卡片，並計入花費。關閉後，其卡片會隱藏，花費亦不再計入。")
        }
    }
}
