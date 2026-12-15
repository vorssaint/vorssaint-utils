// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The words of the accounts that signed out and of the extra Claude folders.
struct AgentAccountStrings {
    let title: String
    let remember: String
    let rememberHelp: String
    let addFolder: String
    let addHelp: String
    let find: String
    let nothingFound: String
    let foundOne: String
    /// Holds one `%d`, the number of folders added.
    let foundMany: String
    let remove: String
    let forgetAll: String
    let noneRemembered: String
    let invalidFolder: String
    let alreadyShown: String
    let signedOutHint: String
    let forget: String
    /// Holds one `%@`, how long ago the account was last seen.
    let signedOutFormat: String

    func found(_ count: Int) -> String { count == 1 ? foundOne : String(format: foundMany, count) }
    func signedOut(_ seen: String) -> String { String(format: signedOutFormat, seen) }
}

extension FeatureStrings {
    static func agentAccounts(_ language: AppLanguage) -> AgentAccountStrings {
        switch language {
        case .enUS: return AgentAccountStrings(
            title: "Accounts on the island",
            remember: "Remember accounts that sign out",
            rememberHelp: "Keeps each account’s last limits beside the one you sign in to next. Only its address, plan and limits are kept, on this Mac.",
            addFolder: "Add a Claude account folder…",
            addHelp: "Each folder is another Claude login, shown together with the others. Use one folder per account, as Claude Code’s multiple-account setup describes.",
            find: "Find local accounts",
            nothingFound: "No other Claude account folders found. Sign in with CLAUDE_CONFIG_DIR=~/.claude-name claude, then look again.",
            foundOne: "Added 1 account folder.",
            foundMany: "Added %d account folders.",
            remove: "Remove",
            forgetAll: "Forget all signed-out accounts",
            noneRemembered: "No signed-out accounts yet.",
            invalidFolder: "That folder is not a Claude account folder this app can read.",
            alreadyShown: "That account is already shown.",
            signedOutHint: "Signed out. Its last reading shows once it has one.",
            forget: "Forget this account",
            signedOutFormat: "Signed out · last seen %@")
        case .nl: return AgentAccountStrings(
            title: "Accounts op het eiland",
            remember: "Onthoud accounts die uitloggen",
            rememberHelp: "Bewaart de laatste limieten van elk account naast het account waarmee je daarna inlogt. Alleen het adres, het abonnement en de limieten worden bewaard, op deze Mac.",
            addFolder: "Claude-accountmap toevoegen…",
            addHelp: "Elke map is een andere Claude-login en wordt samen met de andere getoond. Gebruik één map per account, zoals de instelling voor meerdere accounts van Claude Code beschrijft.",
            find: "Lokale accounts zoeken",
            nothingFound: "Geen andere Claude-accountmappen gevonden. Log in met CLAUDE_CONFIG_DIR=~/.claude-naam claude en zoek opnieuw.",
            foundOne: "1 accountmap toegevoegd.",
            foundMany: "%d accountmappen toegevoegd.",
            remove: "Verwijderen",
            forgetAll: "Alle uitgelogde accounts vergeten",
            noneRemembered: "Nog geen uitgelogde accounts.",
            invalidFolder: "Die map is geen Claude-accountmap die deze app kan lezen.",
            alreadyShown: "Dat account wordt al getoond.",
            signedOutHint: "Uitgelogd. De laatste meting verschijnt zodra die er is.",
            forget: "Dit account vergeten",
            signedOutFormat: "Uitgelogd · laatst gezien %@")
        case .cs: return AgentAccountStrings(
            title: "Účty na ostrově",
            remember: "Pamatovat si účty, které se odhlásí",
            rememberHelp: "Uchovává poslední limity každého účtu vedle účtu, do kterého se přihlásíte jako dalšího. Na tomto Macu se ukládá jen adresa, tarif a limity.",
            addFolder: "Přidat složku účtu Claude…",
            addHelp: "Každá složka je další přihlášení do Claude a zobrazí se spolu s ostatními. Používejte jednu složku na účet, jak popisuje nastavení více účtů v Claude Code.",
            find: "Najít místní účty",
            nothingFound: "Nenalezeny žádné další složky účtů Claude. Přihlaste se pomocí CLAUDE_CONFIG_DIR=~/.claude-jmeno claude a hledejte znovu.",
            foundOne: "Přidána 1 složka účtu.",
            foundMany: "Přidáno složek účtů: %d.",
            remove: "Odebrat",
            forgetAll: "Zapomenout všechny odhlášené účty",
            noneRemembered: "Zatím žádné odhlášené účty.",
            invalidFolder: "Tato složka není složka účtu Claude, kterou tato aplikace přečte.",
            alreadyShown: "Tento účet už je zobrazen.",
            signedOutHint: "Odhlášeno. Poslední údaj se zobrazí, jakmile bude k dispozici.",
            forget: "Zapomenout tento účet",
            signedOutFormat: "Odhlášeno · naposledy vidět %@")
        case .ca: return AgentAccountStrings(
            title: "Comptes a l’illa",
            remember: "Recorda els comptes que es tanquen",
            rememberHelp: "Conserva els últims límits de cada compte al costat del compte amb què inicieu la sessió després. Només es desen l’adreça, el pla i els límits, en aquest Mac.",
            addFolder: "Afegeix una carpeta de compte de Claude…",
            addHelp: "Cada carpeta és un altre inici de sessió de Claude i es mostra juntament amb els altres. Feu servir una carpeta per compte, tal com descriu la configuració de diversos comptes de Claude Code.",
            find: "Cerca comptes locals",
            nothingFound: "No s’ha trobat cap altra carpeta de compte de Claude. Inicieu la sessió amb CLAUDE_CONFIG_DIR=~/.claude-nom claude i torneu a cercar.",
            foundOne: "S’ha afegit 1 carpeta de compte.",
            foundMany: "S’han afegit %d carpetes de compte.",
            remove: "Elimina",
            forgetAll: "Oblida tots els comptes tancats",
            noneRemembered: "Encara no hi ha comptes tancats.",
            invalidFolder: "Aquesta carpeta no és una carpeta de compte de Claude que l’aplicació pugui llegir.",
            alreadyShown: "Aquest compte ja es mostra.",
            signedOutHint: "Sessió tancada. L’última lectura apareixerà quan n’hi hagi una.",
            forget: "Oblida aquest compte",
            signedOutFormat: "Sessió tancada · vist per últim cop %@")
        case .ptBR: return AgentAccountStrings(
            title: "Contas na ilha",
            remember: "Lembrar contas que saem",
            rememberHelp: "Mantém os últimos limites de cada conta ao lado da próxima em que você entrar. Só o endereço, o plano e os limites ficam guardados, neste Mac.",
            addFolder: "Adicionar pasta de conta do Claude…",
            addHelp: "Cada pasta é outro login do Claude, mostrado junto com os demais. Use uma pasta por conta, como descreve a configuração de várias contas do Claude Code.",
            find: "Buscar contas locais",
            nothingFound: "Nenhuma outra pasta de conta do Claude encontrada. Entre com CLAUDE_CONFIG_DIR=~/.claude-nome claude e procure de novo.",
            foundOne: "1 pasta de conta adicionada.",
            foundMany: "%d pastas de conta adicionadas.",
            remove: "Remover",
            forgetAll: "Esquecer todas as contas que saíram",
            noneRemembered: "Ainda não há contas que saíram.",
            invalidFolder: "Essa pasta não é uma pasta de conta do Claude que o app consiga ler.",
            alreadyShown: "Essa conta já está sendo mostrada.",
            signedOutHint: "Saiu da conta. A última leitura aparece quando houver uma.",
            forget: "Esquecer esta conta",
            signedOutFormat: "Saiu · visto %@")
        case .tr: return AgentAccountStrings(
            title: "Adada hesaplar",
            remember: "Oturumu kapanan hesapları hatırla",
            rememberHelp: "Her hesabın son sınırlarını, sonra oturum açtığınız hesabın yanında tutar. Yalnızca adresi, planı ve sınırları bu Mac’te saklanır.",
            addFolder: "Claude hesap klasörü ekle…",
            addHelp: "Her klasör, diğerleriyle birlikte gösterilen ayrı bir Claude oturumudur. Claude Code’un çoklu hesap kurulumunda anlatıldığı gibi hesap başına bir klasör kullanın.",
            find: "Yerel hesapları bul",
            nothingFound: "Başka Claude hesap klasörü bulunamadı. CLAUDE_CONFIG_DIR=~/.claude-ad claude ile oturum açın, sonra yeniden arayın.",
            foundOne: "1 hesap klasörü eklendi.",
            foundMany: "%d hesap klasörü eklendi.",
            remove: "Kaldır",
            forgetAll: "Oturumu kapanan tüm hesapları unut",
            noneRemembered: "Henüz oturumu kapanan hesap yok.",
            invalidFolder: "Bu klasör, uygulamanın okuyabileceği bir Claude hesap klasörü değil.",
            alreadyShown: "Bu hesap zaten gösteriliyor.",
            signedOutHint: "Oturum kapandı. Son okuma, bir okuma olduğunda görünür.",
            forget: "Bu hesabı unut",
            signedOutFormat: "Oturum kapandı · son görülme %@")
        case .ru: return AgentAccountStrings(
            title: "Аккаунты на острове",
            remember: "Помнить аккаунты, из которых вышли",
            rememberHelp: "Сохраняет последние лимиты каждого аккаунта рядом с тем, в который вы войдёте следом. На этом Mac хранятся только адрес, тариф и лимиты.",
            addFolder: "Добавить папку аккаунта Claude…",
            addHelp: "Каждая папка соответствует отдельному входу в Claude, который показывается вместе с остальными. Используйте одну папку на аккаунт, как описано в настройке нескольких аккаунтов Claude Code.",
            find: "Найти локальные аккаунты",
            nothingFound: "Других папок аккаунтов Claude не найдено. Войдите через CLAUDE_CONFIG_DIR=~/.claude-имя claude и повторите поиск.",
            foundOne: "Добавлена 1 папка аккаунта.",
            foundMany: "Добавлено папок аккаунтов: %d.",
            remove: "Удалить",
            forgetAll: "Забыть все аккаунты, из которых вышли",
            noneRemembered: "Аккаунтов, из которых вышли, пока нет.",
            invalidFolder: "Эта папка не является папкой аккаунта Claude, которую приложение может прочитать.",
            alreadyShown: "Этот аккаунт уже показан.",
            signedOutHint: "Выполнен выход. Последние данные появятся, когда они будут.",
            forget: "Забыть этот аккаунт",
            signedOutFormat: "Выход выполнен · в последний раз %@")
        case .es: return AgentAccountStrings(
            title: "Cuentas en la isla",
            remember: "Recordar las cuentas que se cierran",
            rememberHelp: "Guarda los últimos límites de cada cuenta junto a la siguiente con la que inicies sesión. Solo se guardan su dirección, su plan y sus límites, en este Mac.",
            addFolder: "Añadir una carpeta de cuenta de Claude…",
            addHelp: "Cada carpeta es otro inicio de sesión de Claude, que se muestra junto a los demás. Use una carpeta por cuenta, como describe la configuración de varias cuentas de Claude Code.",
            find: "Buscar cuentas locales",
            nothingFound: "No se encontraron otras carpetas de cuenta de Claude. Inicie sesión con CLAUDE_CONFIG_DIR=~/.claude-nombre claude y busque de nuevo.",
            foundOne: "Se añadió 1 carpeta de cuenta.",
            foundMany: "Se añadieron %d carpetas de cuenta.",
            remove: "Quitar",
            forgetAll: "Olvidar todas las cuentas cerradas",
            noneRemembered: "Aún no hay cuentas cerradas.",
            invalidFolder: "Esa carpeta no es una carpeta de cuenta de Claude que la app pueda leer.",
            alreadyShown: "Esa cuenta ya se muestra.",
            signedOutHint: "Sesión cerrada. La última lectura aparece cuando haya una.",
            forget: "Olvidar esta cuenta",
            signedOutFormat: "Sesión cerrada · visto %@")
        case .sk: return AgentAccountStrings(
            title: "Účty na ostrove",
            remember: "Pamätať si účty, z ktorých sa odhlásite",
            rememberHelp: "Uchová posledné limity každého účtu vedľa toho, do ktorého sa prihlásite ďalej. Na tomto Macu sa ukladá iba jeho adresa, plán a limity.",
            addFolder: "Pridať priečinok účtu Claude…",
            addHelp: "Každý priečinok je ďalšie prihlásenie do Claude, zobrazené spolu s ostatnými. Použite jeden priečinok na účet, ako opisuje nastavenie viacerých účtov v Claude Code.",
            find: "Nájsť lokálne účty",
            nothingFound: "Nenašli sa ďalšie priečinky účtov Claude. Prihláste sa cez CLAUDE_CONFIG_DIR=~/.claude-meno claude a hľadajte znova.",
            foundOne: "Pridaný 1 priečinok účtu.",
            foundMany: "Pridané priečinky účtov: %d.",
            remove: "Odstrániť",
            forgetAll: "Zabudnúť všetky odhlásené účty",
            noneRemembered: "Zatiaľ žiadne odhlásené účty.",
            invalidFolder: "Tento priečinok nie je priečinok účtu Claude, ktorý vie aplikácia čítať.",
            alreadyShown: "Tento účet sa už zobrazuje.",
            signedOutHint: "Odhlásené. Posledné údaje sa zobrazia, keď budú k dispozícii.",
            forget: "Zabudnúť tento účet",
            signedOutFormat: "Odhlásené · naposledy %@")
        case .de: return AgentAccountStrings(
            title: "Konten auf der Insel",
            remember: "Abgemeldete Konten merken",
            rememberHelp: "Behält die letzten Limits jedes Kontos neben dem, bei dem Sie sich als Nächstes anmelden. Nur Adresse, Tarif und Limits werden auf diesem Mac gespeichert.",
            addFolder: "Claude-Kontoordner hinzufügen …",
            addHelp: "Jeder Ordner ist eine weitere Claude-Anmeldung, die zusammen mit den anderen angezeigt wird. Verwenden Sie einen Ordner pro Konto, wie es die Mehrkonten-Einrichtung von Claude Code beschreibt.",
            find: "Lokale Konten suchen",
            nothingFound: "Keine weiteren Claude-Kontoordner gefunden. Melden Sie sich mit CLAUDE_CONFIG_DIR=~/.claude-name claude an und suchen Sie erneut.",
            foundOne: "1 Kontoordner hinzugefügt.",
            foundMany: "%d Kontoordner hinzugefügt.",
            remove: "Entfernen",
            forgetAll: "Alle abgemeldeten Konten vergessen",
            noneRemembered: "Noch keine abgemeldeten Konten.",
            invalidFolder: "Dieser Ordner ist kein Claude-Kontoordner, den die App lesen kann.",
            alreadyShown: "Dieses Konto wird bereits angezeigt.",
            signedOutHint: "Abgemeldet. Der letzte Wert erscheint, sobald es einen gibt.",
            forget: "Dieses Konto vergessen",
            signedOutFormat: "Abgemeldet · zuletzt gesehen %@")
        case .fr: return AgentAccountStrings(
            title: "Comptes sur l’île",
            remember: "Mémoriser les comptes déconnectés",
            rememberHelp: "Conserve les dernières limites de chaque compte à côté de celui auquel vous vous connectez ensuite. Seuls son adresse, son forfait et ses limites sont gardés, sur ce Mac.",
            addFolder: "Ajouter un dossier de compte Claude…",
            addHelp: "Chaque dossier est une autre connexion Claude, affichée avec les autres. Utilisez un dossier par compte, comme le décrit la configuration multicompte de Claude Code.",
            find: "Chercher les comptes locaux",
            nothingFound: "Aucun autre dossier de compte Claude trouvé. Connectez-vous avec CLAUDE_CONFIG_DIR=~/.claude-nom claude, puis cherchez à nouveau.",
            foundOne: "1 dossier de compte ajouté.",
            foundMany: "%d dossiers de compte ajoutés.",
            remove: "Retirer",
            forgetAll: "Oublier tous les comptes déconnectés",
            noneRemembered: "Aucun compte déconnecté pour l’instant.",
            invalidFolder: "Ce dossier n’est pas un dossier de compte Claude que l’app peut lire.",
            alreadyShown: "Ce compte est déjà affiché.",
            signedOutHint: "Déconnecté. La dernière mesure s’affichera dès qu’il y en aura une.",
            forget: "Oublier ce compte",
            signedOutFormat: "Déconnecté · vu %@")
        case .it: return AgentAccountStrings(
            title: "Account sull’isola",
            remember: "Ricorda gli account disconnessi",
            rememberHelp: "Conserva gli ultimi limiti di ogni account accanto a quello a cui accedi dopo. Su questo Mac vengono salvati solo indirizzo, piano e limiti.",
            addFolder: "Aggiungi una cartella account Claude…",
            addHelp: "Ogni cartella è un altro accesso a Claude, mostrato insieme agli altri. Usa una cartella per account, come descrive la configurazione multi-account di Claude Code.",
            find: "Trova account locali",
            nothingFound: "Nessun’altra cartella account Claude trovata. Accedi con CLAUDE_CONFIG_DIR=~/.claude-nome claude e cerca di nuovo.",
            foundOne: "Aggiunta 1 cartella account.",
            foundMany: "Aggiunte %d cartelle account.",
            remove: "Rimuovi",
            forgetAll: "Dimentica tutti gli account disconnessi",
            noneRemembered: "Ancora nessun account disconnesso.",
            invalidFolder: "Questa cartella non è una cartella account Claude che l’app possa leggere.",
            alreadyShown: "Questo account è già mostrato.",
            signedOutHint: "Disconnesso. L’ultima lettura compare quando ce n’è una.",
            forget: "Dimentica questo account",
            signedOutFormat: "Disconnesso · visto %@")
        case .ja: return AgentAccountStrings(
            title: "アイランドのアカウント",
            remember: "サインアウトしたアカウントを記憶する",
            rememberHelp: "各アカウントの最後の使用上限を、次にサインインしたアカウントの横に残します。このMacに保存されるのはアドレス、プラン、上限のみです。",
            addFolder: "Claudeアカウントのフォルダを追加…",
            addHelp: "各フォルダは別のClaudeログインで、ほかのものと並べて表示されます。Claude Codeの複数アカウント設定の説明どおり、アカウントごとに1つのフォルダを使ってください。",
            find: "ローカルのアカウントを探す",
            nothingFound: "ほかのClaudeアカウントフォルダは見つかりませんでした。CLAUDE_CONFIG_DIR=~/.claude-名前 claude でサインインしてから、もう一度探してください。",
            foundOne: "アカウントフォルダを1件追加しました。",
            foundMany: "アカウントフォルダを%d件追加しました。",
            remove: "削除",
            forgetAll: "サインアウトしたアカウントをすべて忘れる",
            noneRemembered: "サインアウトしたアカウントはまだありません。",
            invalidFolder: "このフォルダは、アプリが読み取れるClaudeアカウントフォルダではありません。",
            alreadyShown: "このアカウントはすでに表示されています。",
            signedOutHint: "サインアウトしました。最後の値は、取得できると表示されます。",
            forget: "このアカウントを忘れる",
            signedOutFormat: "サインアウト · 最終確認 %@")
        case .ko: return AgentAccountStrings(
            title: "아일랜드의 계정",
            remember: "로그아웃한 계정 기억하기",
            rememberHelp: "각 계정의 마지막 한도를 다음에 로그인하는 계정 옆에 남겨 둡니다. 이 Mac에는 주소, 요금제, 한도만 저장됩니다.",
            addFolder: "Claude 계정 폴더 추가…",
            addHelp: "각 폴더는 다른 Claude 로그인이며 나머지와 함께 표시됩니다. Claude Code의 다중 계정 설정에 설명된 대로 계정당 폴더 하나를 사용하세요.",
            find: "로컬 계정 찾기",
            nothingFound: "다른 Claude 계정 폴더를 찾지 못했습니다. CLAUDE_CONFIG_DIR=~/.claude-이름 claude 로 로그인한 뒤 다시 찾아보세요.",
            foundOne: "계정 폴더 1개를 추가했습니다.",
            foundMany: "계정 폴더 %d개를 추가했습니다.",
            remove: "제거",
            forgetAll: "로그아웃한 계정 모두 잊기",
            noneRemembered: "로그아웃한 계정이 아직 없습니다.",
            invalidFolder: "이 폴더는 앱이 읽을 수 있는 Claude 계정 폴더가 아닙니다.",
            alreadyShown: "이 계정은 이미 표시되어 있습니다.",
            signedOutHint: "로그아웃됨. 마지막 값은 생기면 표시됩니다.",
            forget: "이 계정 잊기",
            signedOutFormat: "로그아웃됨 · 마지막 확인 %@")
        case .uk: return AgentAccountStrings(
            title: "Облікові записи на острові",
            remember: "Пам’ятати облікові записи, з яких вийшли",
            rememberHelp: "Зберігає останні ліміти кожного облікового запису поруч із тим, до якого ви ввійдете далі. На цьому Mac зберігаються лише адреса, тариф і ліміти.",
            addFolder: "Додати теку облікового запису Claude…",
            addHelp: "Кожна тека відповідає окремому входу в Claude, який показується разом з іншими. Використовуйте одну теку на обліковий запис, як описано в налаштуванні кількох облікових записів Claude Code.",
            find: "Знайти локальні облікові записи",
            nothingFound: "Інших тек облікових записів Claude не знайдено. Увійдіть через CLAUDE_CONFIG_DIR=~/.claude-ім’я claude і повторіть пошук.",
            foundOne: "Додано 1 теку облікового запису.",
            foundMany: "Додано тек облікових записів: %d.",
            remove: "Вилучити",
            forgetAll: "Забути всі облікові записи, з яких вийшли",
            noneRemembered: "Облікових записів, з яких вийшли, поки немає.",
            invalidFolder: "Ця тека не є текою облікового запису Claude, яку застосунок може прочитати.",
            alreadyShown: "Цей обліковий запис уже показано.",
            signedOutHint: "Вихід виконано. Останні дані з’являться, коли вони будуть.",
            forget: "Забути цей обліковий запис",
            signedOutFormat: "Вихід виконано · востаннє %@")
        case .zhHans: return AgentAccountStrings(
            title: "灵动岛上的账户",
            remember: "记住已退出登录的账户",
            rememberHelp: "把每个账户最近的额度保留在你接下来登录的账户旁边。此 Mac 上只保存其地址、套餐和额度。",
            addFolder: "添加 Claude 账户文件夹…",
            addHelp: "每个文件夹对应另一个 Claude 登录，并与其他登录一起显示。请按 Claude Code 多账户设置的说明，每个账户使用一个文件夹。",
            find: "查找本地账户",
            nothingFound: "未找到其他 Claude 账户文件夹。请用 CLAUDE_CONFIG_DIR=~/.claude-名称 claude 登录，然后再查找。",
            foundOne: "已添加 1 个账户文件夹。",
            foundMany: "已添加 %d 个账户文件夹。",
            remove: "移除",
            forgetAll: "忘记所有已退出登录的账户",
            noneRemembered: "还没有已退出登录的账户。",
            invalidFolder: "该文件夹不是本应用可读取的 Claude 账户文件夹。",
            alreadyShown: "该账户已在显示。",
            signedOutHint: "已退出登录。有最新读数后会显示。",
            forget: "忘记此账户",
            signedOutFormat: "已退出登录 · 上次看到 %@")
        case .zhTW, .zhHK: return AgentAccountStrings(
            title: "動態島上的帳號",
            remember: "記住已登出的帳號",
            rememberHelp: "把每個帳號最近的額度保留在你接著登入的帳號旁邊。此 Mac 上只會儲存其位址、方案和額度。",
            addFolder: "加入 Claude 帳號資料夾…",
            addHelp: "每個資料夾對應另一個 Claude 登入，並與其他登入一起顯示。請依 Claude Code 多帳號設定的說明，每個帳號使用一個資料夾。",
            find: "尋找本機帳號",
            nothingFound: "找不到其他 Claude 帳號資料夾。請用 CLAUDE_CONFIG_DIR=~/.claude-名稱 claude 登入，然後再尋找。",
            foundOne: "已加入 1 個帳號資料夾。",
            foundMany: "已加入 %d 個帳號資料夾。",
            remove: "移除",
            forgetAll: "忘記所有已登出的帳號",
            noneRemembered: "尚無已登出的帳號。",
            invalidFolder: "這個資料夾不是本 App 可讀取的 Claude 帳號資料夾。",
            alreadyShown: "這個帳號已在顯示。",
            signedOutHint: "已登出。有最新讀數後會顯示。",
            forget: "忘記此帳號",
            signedOutFormat: "已登出 · 上次看到 %@")
        }
    }
}
