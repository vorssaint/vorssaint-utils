// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where GitHub Copilot's monthly limit stands, in the AI section's settings.
struct CopilotLimitStrings {
    let title: String
    let explanation: String
    let missing: String
    let signedOut: String
    let outdated: String
    let unreachable: String
    /// The check was answered, and the plan has nothing to run out of.
    let unmetered: String

    /// Why GitHub Copilot's tool could not check the account's limit.
    func reason(_ failure: AgentCopilotServer.Failure) -> String {
        switch failure {
        case .missing: return missing
        case .needsSignIn: return signedOut
        case .outdated: return outdated
        case .unreachable: return unreachable
        }
    }
}

extension FeatureStrings {
    static func copilotLimit(_ language: AppLanguage) -> CopilotLimitStrings {
        switch language {
        case .enUS: return CopilotLimitStrings(
            title: "GitHub Copilot plan limit",
            explanation: "GitHub Copilot CLI checks what is left of your account’s monthly allowance, including use on other machines, with its own sign-in, which Vorssaint never reads. No prompt is sent.",
            missing: "GitHub Copilot CLI was not found on this Mac.",
            signedOut: "Sign in to GitHub Copilot CLI so it can check your account’s limit.",
            outdated: "Update GitHub Copilot CLI so it can check your account’s limit.",
            unreachable: "GitHub Copilot CLI could not check your account’s limit. It tries again later.",
            unmetered: "This account’s plan has no monthly limit to show.")
        case .nl: return CopilotLimitStrings(
            title: "GitHub Copilot-abonnementslimiet",
            explanation: "GitHub Copilot CLI controleert met eigen inloggegevens, die Vorssaint nooit leest, wat er over is van het maandtegoed van je account, ook bij gebruik op andere computers. Er wordt geen prompt verstuurd.",
            missing: "GitHub Copilot CLI is niet gevonden op deze Mac.",
            signedOut: "Log in bij GitHub Copilot CLI zodat het de limiet van je account kan controleren.",
            outdated: "Werk GitHub Copilot CLI bij zodat het de limiet van je account kan controleren.",
            unreachable: "GitHub Copilot CLI kon de limiet van je account niet controleren. Het probeert het later opnieuw.",
            unmetered: "Het abonnement van dit account heeft geen maandlimiet om te tonen.")
        case .ptBR: return CopilotLimitStrings(
            title: "Limite do plano do GitHub Copilot",
            explanation: "O GitHub Copilot CLI verifica o que resta da cota mensal da sua conta, incluindo o uso em outros computadores, com o próprio login, que o Vorssaint nunca lê. Nenhum prompt é enviado.",
            missing: "O GitHub Copilot CLI não foi encontrado neste Mac.",
            signedOut: "Entre no GitHub Copilot CLI para que ele possa verificar o limite da sua conta.",
            outdated: "Atualize o GitHub Copilot CLI para que ele possa verificar o limite da sua conta.",
            unreachable: "O GitHub Copilot CLI não conseguiu verificar o limite da sua conta. Ele tenta de novo mais tarde.",
            unmetered: "O plano desta conta não tem limite mensal para mostrar.")
        case .es: return CopilotLimitStrings(
            title: "Límite del plan de GitHub Copilot",
            explanation: "GitHub Copilot CLI comprueba lo que queda de la asignación mensual de tu cuenta, incluido el uso en otros equipos, con su propio inicio de sesión, que Vorssaint nunca lee. No se envía ningún prompt.",
            missing: "No se encontró GitHub Copilot CLI en este Mac.",
            signedOut: "Inicia sesión en GitHub Copilot CLI para que pueda comprobar el límite de tu cuenta.",
            outdated: "Actualiza GitHub Copilot CLI para que pueda comprobar el límite de tu cuenta.",
            unreachable: "GitHub Copilot CLI no pudo comprobar el límite de tu cuenta. Volverá a intentarlo más tarde.",
            unmetered: "El plan de esta cuenta no tiene un límite mensual que mostrar.")
        case .ca: return CopilotLimitStrings(
            title: "Límit del pla del GitHub Copilot",
            explanation: "El GitHub Copilot CLI comprova què queda de l’assignació mensual del compte, inclòs l’ús en altres ordinadors, amb el seu propi inici de sessió, que el Vorssaint no llegeix mai. No s’envia cap prompt.",
            missing: "No s’ha trobat el GitHub Copilot CLI en aquest Mac.",
            signedOut: "Inicia la sessió al GitHub Copilot CLI perquè pugui comprovar el límit del compte.",
            outdated: "Actualitza el GitHub Copilot CLI perquè pugui comprovar el límit del compte.",
            unreachable: "El GitHub Copilot CLI no ha pogut comprovar el límit del compte. Ho tornarà a provar més tard.",
            unmetered: "El pla d’aquest compte no té cap límit mensual per mostrar.")
        case .sk: return CopilotLimitStrings(
            title: "Limit plánu GitHub Copilot",
            explanation: "GitHub Copilot CLI kontroluje, koľko zostáva z mesačného limitu vášho účtu vrátane používania na iných počítačoch, vlastným prihlásením, ktoré Vorssaint nikdy nečíta. Neodosiela sa žiadny prompt.",
            missing: "GitHub Copilot CLI sa na tomto Macu nenašiel.",
            signedOut: "Prihláste sa do GitHub Copilot CLI, aby mohol kontrolovať limit vášho účtu.",
            outdated: "Aktualizujte GitHub Copilot CLI, aby mohol kontrolovať limit vášho účtu.",
            unreachable: "GitHub Copilot CLI nemohol skontrolovať limit vášho účtu. Skúsi to znova neskôr.",
            unmetered: "Plán tohto účtu nemá mesačný limit, ktorý by sa dal zobraziť.")
        case .cs: return CopilotLimitStrings(
            title: "Limit plánu GitHub Copilot",
            explanation: "GitHub Copilot CLI kontroluje, kolik zbývá z měsíčního limitu vašeho účtu včetně používání na jiných počítačích, vlastním přihlášením, které Vorssaint nikdy nečte. Neodesílá se žádný prompt.",
            missing: "GitHub Copilot CLI nebyl na tomto Macu nalezen.",
            signedOut: "Přihlaste se do GitHub Copilot CLI, aby mohl kontrolovat limit vašeho účtu.",
            outdated: "Aktualizujte GitHub Copilot CLI, aby mohl kontrolovat limit vašeho účtu.",
            unreachable: "GitHub Copilot CLI nemohl zkontrolovat limit vašeho účtu. Zkusí to znovu později.",
            unmetered: "Plán tohoto účtu nemá měsíční limit, který by šel zobrazit.")
        case .de: return CopilotLimitStrings(
            title: "Planlimit von GitHub Copilot",
            explanation: "GitHub Copilot CLI prüft, was vom monatlichen Kontingent deines Kontos übrig ist, auch bei Nutzung auf anderen Computern, mit seiner eigenen Anmeldung, die Vorssaint nie liest. Es wird kein Prompt gesendet.",
            missing: "GitHub Copilot CLI wurde auf diesem Mac nicht gefunden.",
            signedOut: "Melde dich in GitHub Copilot CLI an, damit es das Limit deines Kontos prüfen kann.",
            outdated: "Aktualisiere GitHub Copilot CLI, damit es das Limit deines Kontos prüfen kann.",
            unreachable: "GitHub Copilot CLI konnte das Limit deines Kontos nicht prüfen. Es versucht es später erneut.",
            unmetered: "Der Plan dieses Kontos hat kein Monatslimit, das angezeigt werden kann.")
        case .fr: return CopilotLimitStrings(
            title: "Limite du forfait GitHub Copilot",
            explanation: "GitHub Copilot CLI vérifie ce qu’il reste du quota mensuel de votre compte, y compris l’utilisation sur d’autres ordinateurs, avec sa propre connexion, que Vorssaint ne lit jamais. Aucun prompt n’est envoyé.",
            missing: "GitHub Copilot CLI est introuvable sur ce Mac.",
            signedOut: "Connectez-vous à GitHub Copilot CLI pour qu’il puisse vérifier la limite de votre compte.",
            outdated: "Mettez à jour GitHub Copilot CLI pour qu’il puisse vérifier la limite de votre compte.",
            unreachable: "GitHub Copilot CLI n’a pas pu vérifier la limite de votre compte. Il réessaiera plus tard.",
            unmetered: "Le forfait de ce compte n’a pas de limite mensuelle à afficher.")
        case .it: return CopilotLimitStrings(
            title: "Limite del piano di GitHub Copilot",
            explanation: "GitHub Copilot CLI controlla quanto resta della quota mensile del tuo account, compreso l’uso su altri computer, con il proprio accesso, che Vorssaint non legge mai. Non viene inviato alcun prompt.",
            missing: "GitHub Copilot CLI non è stato trovato su questo Mac.",
            signedOut: "Accedi a GitHub Copilot CLI perché possa controllare il limite del tuo account.",
            outdated: "Aggiorna GitHub Copilot CLI perché possa controllare il limite del tuo account.",
            unreachable: "GitHub Copilot CLI non è riuscito a controllare il limite del tuo account. Riproverà più tardi.",
            unmetered: "Il piano di questo account non ha un limite mensile da mostrare.")
        case .ru: return CopilotLimitStrings(
            title: "Лимит тарифа GitHub Copilot",
            explanation: "GitHub Copilot CLI проверяет, сколько осталось от месячного лимита аккаунта, включая использование на других компьютерах, через собственный вход, который Vorssaint никогда не читает. Промпты не отправляются.",
            missing: "GitHub Copilot CLI не найден на этом Mac.",
            signedOut: "Войдите в GitHub Copilot CLI, чтобы он мог проверять лимит аккаунта.",
            outdated: "Обновите GitHub Copilot CLI, чтобы он мог проверять лимит аккаунта.",
            unreachable: "GitHub Copilot CLI не смог проверить лимит аккаунта. Он попробует снова позже.",
            unmetered: "У тарифа этого аккаунта нет месячного лимита, который можно показать.")
        case .tr: return CopilotLimitStrings(
            title: "GitHub Copilot plan sınırı",
            explanation: "GitHub Copilot CLI, diğer bilgisayarlardaki kullanım dahil, hesabınızın aylık hakkından ne kadar kaldığını kendi oturum açma bilgisiyle kontrol eder. Vorssaint bunu hiçbir zaman okumaz. Hiçbir istem gönderilmez.",
            missing: "GitHub Copilot CLI bu Mac’te bulunamadı.",
            signedOut: "Hesap sınırınızı kontrol edebilmesi için GitHub Copilot CLI’da oturum açın.",
            outdated: "Hesap sınırınızı kontrol edebilmesi için GitHub Copilot CLI’ı güncelleyin.",
            unreachable: "GitHub Copilot CLI hesap sınırınızı kontrol edemedi. Daha sonra yeniden dener.",
            unmetered: "Bu hesabın planında gösterilecek aylık bir sınır yok.")
        case .ja: return CopilotLimitStrings(
            title: "GitHub Copilotのプラン上限",
            explanation: "GitHub Copilot CLIが独自のサインイン情報を使い、ほかのコンピュータでの使用分も含めて、アカウントの月間利用枠の残りを確認します。Vorssaintがその情報を読み取ることはありません。プロンプトは送信されません。",
            missing: "このMacにGitHub Copilot CLIが見つかりません。",
            signedOut: "アカウントの上限を確認できるよう、GitHub Copilot CLIにサインインしてください。",
            outdated: "アカウントの上限を確認できるよう、GitHub Copilot CLIをアップデートしてください。",
            unreachable: "GitHub Copilot CLIがアカウントの上限を確認できませんでした。あとでもう一度試します。",
            unmetered: "このアカウントのプランには、表示できる月間上限がありません。")
        case .ko: return CopilotLimitStrings(
            title: "GitHub Copilot 플랜 한도",
            explanation: "GitHub Copilot CLI가 자체 로그인으로 다른 컴퓨터에서 사용한 양을 포함해 계정의 월간 한도가 얼마나 남았는지 확인하며, Vorssaint는 이 로그인을 읽지 않습니다. 프롬프트는 전송되지 않습니다.",
            missing: "이 Mac에서 GitHub Copilot CLI를 찾을 수 없습니다.",
            signedOut: "계정 한도를 확인할 수 있도록 GitHub Copilot CLI에 로그인하세요.",
            outdated: "계정 한도를 확인할 수 있도록 GitHub Copilot CLI를 업데이트하세요.",
            unreachable: "GitHub Copilot CLI가 계정 한도를 확인하지 못했습니다. 나중에 다시 시도합니다.",
            unmetered: "이 계정의 플랜에는 표시할 월간 한도가 없습니다.")
        case .uk: return CopilotLimitStrings(
            title: "Ліміт плану GitHub Copilot",
            explanation: "GitHub Copilot CLI перевіряє, скільки залишилося від місячного ліміту облікового запису, зокрема з урахуванням використання на інших комп’ютерах, через власний вхід, який Vorssaint ніколи не читає. Запити не надсилаються.",
            missing: "GitHub Copilot CLI не знайдено на цьому Mac.",
            signedOut: "Увійдіть у GitHub Copilot CLI, щоб він міг перевіряти ліміт облікового запису.",
            outdated: "Оновіть GitHub Copilot CLI, щоб він міг перевіряти ліміт облікового запису.",
            unreachable: "GitHub Copilot CLI не зміг перевірити ліміт облікового запису. Він спробує знову пізніше.",
            unmetered: "План цього облікового запису не має місячного ліміту, який можна показати.")
        case .zhHans: return CopilotLimitStrings(
            title: "GitHub Copilot 套餐额度",
            explanation: "GitHub Copilot CLI 用自己的登录信息检查账户每月额度的剩余量，包括在其他电脑上的使用，Vorssaint 从不读取这些登录信息。不会发送任何提示词。",
            missing: "在这台 Mac 上找不到 GitHub Copilot CLI。",
            signedOut: "请登录 GitHub Copilot CLI，以便它检查账户额度。",
            outdated: "请更新 GitHub Copilot CLI，以便它检查账户额度。",
            unreachable: "GitHub Copilot CLI 无法检查账户额度，稍后会再试。",
            unmetered: "此账户的套餐没有可显示的每月额度。")
        case .zhTW: return CopilotLimitStrings(
            title: "GitHub Copilot 方案額度",
            explanation: "GitHub Copilot CLI 用自己的登入資訊檢查帳戶每月額度的剩餘量，包括在其他電腦上的使用，Vorssaint 從不讀取這些登入資訊。不會送出任何提示詞。",
            missing: "在這台 Mac 上找不到 GitHub Copilot CLI。",
            signedOut: "請登入 GitHub Copilot CLI，讓它檢查帳戶額度。",
            outdated: "請更新 GitHub Copilot CLI，讓它檢查帳戶額度。",
            unreachable: "GitHub Copilot CLI 無法檢查帳戶額度，稍後會再試一次。",
            unmetered: "此帳戶的方案沒有可顯示的每月額度。")
        case .zhHK: return CopilotLimitStrings(
            title: "GitHub Copilot 計劃額度",
            explanation: "GitHub Copilot CLI 用自己的登入資料檢查帳戶每月額度的剩餘量，包括在其他電腦上的使用，Vorssaint 從不讀取這些登入資料。不會傳送任何提示詞。",
            missing: "在這部 Mac 上找不到 GitHub Copilot CLI。",
            signedOut: "請登入 GitHub Copilot CLI，讓它檢查帳戶額度。",
            outdated: "請更新 GitHub Copilot CLI，讓它檢查帳戶額度。",
            unreachable: "GitHub Copilot CLI 無法檢查帳戶額度，稍後會再試一次。",
            unmetered: "此帳戶的計劃沒有可顯示的每月額度。")
        }
    }
}
