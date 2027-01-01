// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct PasswordVaultStrings {
    let title: String
    let hubDescription: String
    let pageHint: String
    let search: String
    let add: String
    let empty: String
    let titleField: String
    let username: String
    let password: String
    let website: String
    let notes: String
    let generate: String
    let save: String
    let cancel: String
    let delete: String
    let deleteConfirm: String
    let edit: String
    let copyPassword: String
    let copyUsername: String
    let reveal: String
    let hide: String
    let unlockReason: String
    let unlock: String
    let copied: String
    let usernameCopied: String
    let sourceTitle: String
    let failed: String
}

extension FeatureStrings {
    static func passwordVault(_ language: AppLanguage) -> PasswordVaultStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension PasswordVaultStrings {
    static let enUS = PasswordVaultStrings(
        title: "Passwords",
        hubDescription: "Logins saved in your Keychain, found from the Command Bar.",
        pageHint: "Saved in the login Keychain on this Mac and never sent anywhere. Touch ID or your Mac password unlocks them for five minutes.",
        search: "Search",
        add: "Add Login",
        empty: "No saved logins yet",
        titleField: "Title",
        username: "User name",
        password: "Password",
        website: "Website",
        notes: "Notes",
        generate: "Generate",
        save: "Save",
        cancel: "Cancel",
        delete: "Delete",
        deleteConfirm: "Delete this login? This cannot be undone.",
        edit: "Edit",
        copyPassword: "Copy Password",
        copyUsername: "Copy User Name",
        reveal: "Show",
        hide: "Hide",
        unlockReason: "unlock your saved passwords",
        unlock: "Unlock",
        copied: "Password copied",
        usernameCopied: "User name copied",
        sourceTitle: "Saved passwords",
        failed: "The Keychain did not accept the change.")

    static let ptBR = PasswordVaultStrings(
        title: "Senhas",
        hubDescription: "Logins guardados nas Chaves, encontrados pela Barra de comandos.",
        pageHint: "Guardados nas Chaves deste Mac e nunca enviados a lugar nenhum. O Touch ID ou a senha do Mac os desbloqueia por cinco minutos.",
        search: "Buscar",
        add: "Adicionar login",
        empty: "Nenhum login guardado",
        titleField: "Título",
        username: "Usuário",
        password: "Senha",
        website: "Site",
        notes: "Notas",
        generate: "Gerar",
        save: "Salvar",
        cancel: "Cancelar",
        delete: "Apagar",
        deleteConfirm: "Apagar este login? Isso não pode ser desfeito.",
        edit: "Editar",
        copyPassword: "Copiar senha",
        copyUsername: "Copiar usuário",
        reveal: "Mostrar",
        hide: "Ocultar",
        unlockReason: "desbloquear suas senhas guardadas",
        unlock: "Desbloquear",
        copied: "Senha copiada",
        usernameCopied: "Usuário copiado",
        sourceTitle: "Senhas guardadas",
        failed: "As Chaves não aceitaram a alteração.")

    static let tr = PasswordVaultStrings(
        title: "Parolalar",
        hubDescription: "Anahtar Zinciri’nde saklanan girişler, Komut Çubuğu’ndan bulunur.",
        pageHint: "Bu Mac’in Anahtar Zinciri’nde saklanır ve hiçbir yere gönderilmez. Touch ID veya Mac parolanız onları beş dakikalığına açar.",
        search: "Ara",
        add: "Giriş ekle",
        empty: "Henüz kayıtlı giriş yok",
        titleField: "Başlık",
        username: "Kullanıcı adı",
        password: "Parola",
        website: "Web sitesi",
        notes: "Notlar",
        generate: "Üret",
        save: "Kaydet",
        cancel: "Vazgeç",
        delete: "Sil",
        deleteConfirm: "Bu giriş silinsin mi? Bu geri alınamaz.",
        edit: "Düzenle",
        copyPassword: "Parolayı kopyala",
        copyUsername: "Kullanıcı adını kopyala",
        reveal: "Göster",
        hide: "Gizle",
        unlockReason: "kayıtlı parolalarınızı açmak",
        unlock: "Kilidi aç",
        copied: "Parola kopyalandı",
        usernameCopied: "Kullanıcı adı kopyalandı",
        sourceTitle: "Kayıtlı parolalar",
        failed: "Anahtar Zinciri değişikliği kabul etmedi.")

    static let ru = PasswordVaultStrings(
        title: "Пароли",
        hubDescription: "Логины в Связке ключей, которые находятся из панели команд.",
        pageHint: "Хранятся в Связке ключей этого Mac и никуда не отправляются. Touch ID или пароль Mac открывает их на пять минут.",
        search: "Поиск",
        add: "Добавить логин",
        empty: "Сохранённых логинов пока нет",
        titleField: "Название",
        username: "Имя пользователя",
        password: "Пароль",
        website: "Сайт",
        notes: "Заметки",
        generate: "Создать",
        save: "Сохранить",
        cancel: "Отменить",
        delete: "Удалить",
        deleteConfirm: "Удалить этот логин? Это нельзя отменить.",
        edit: "Изменить",
        copyPassword: "Скопировать пароль",
        copyUsername: "Скопировать имя",
        reveal: "Показать",
        hide: "Скрыть",
        unlockReason: "открыть сохранённые пароли",
        unlock: "Открыть",
        copied: "Пароль скопирован",
        usernameCopied: "Имя пользователя скопировано",
        sourceTitle: "Сохранённые пароли",
        failed: "Связка ключей не приняла изменение.")

    static let es = PasswordVaultStrings(
        title: "Contraseñas",
        hubDescription: "Inicios de sesión guardados en el llavero, a mano desde la barra de comandos.",
        pageHint: "Se guardan en el llavero de este Mac y nunca se envían a ningún sitio. Touch ID o la contraseña del Mac los desbloquea cinco minutos.",
        search: "Buscar",
        add: "Añadir inicio de sesión",
        empty: "Aún no hay inicios de sesión guardados",
        titleField: "Título",
        username: "Usuario",
        password: "Contraseña",
        website: "Sitio web",
        notes: "Notas",
        generate: "Generar",
        save: "Guardar",
        cancel: "Cancelar",
        delete: "Eliminar",
        deleteConfirm: "¿Eliminar este inicio de sesión? No se puede deshacer.",
        edit: "Editar",
        copyPassword: "Copiar contraseña",
        copyUsername: "Copiar usuario",
        reveal: "Mostrar",
        hide: "Ocultar",
        unlockReason: "desbloquear tus contraseñas guardadas",
        unlock: "Desbloquear",
        copied: "Contraseña copiada",
        usernameCopied: "Usuario copiado",
        sourceTitle: "Contraseñas guardadas",
        failed: "El llavero no aceptó el cambio.")

    static let sk = PasswordVaultStrings(
        title: "Heslá",
        hubDescription: "Prihlásenia uložené v Kľúčenke, dostupné z panela príkazov.",
        pageHint: "Uložené v Kľúčenke tohto Macu a nikam sa neposielajú. Touch ID alebo heslo Macu ich odomkne na päť minút.",
        search: "Hľadať",
        add: "Pridať prihlásenie",
        empty: "Zatiaľ žiadne uložené prihlásenia",
        titleField: "Názov",
        username: "Používateľské meno",
        password: "Heslo",
        website: "Web",
        notes: "Poznámky",
        generate: "Vytvoriť",
        save: "Uložiť",
        cancel: "Zrušiť",
        delete: "Vymazať",
        deleteConfirm: "Vymazať toto prihlásenie? Nedá sa to vrátiť.",
        edit: "Upraviť",
        copyPassword: "Kopírovať heslo",
        copyUsername: "Kopírovať meno",
        reveal: "Zobraziť",
        hide: "Skryť",
        unlockReason: "odomknúť uložené heslá",
        unlock: "Odomknúť",
        copied: "Heslo skopírované",
        usernameCopied: "Meno skopírované",
        sourceTitle: "Uložené heslá",
        failed: "Kľúčenka zmenu neprijala.")

    static let de = PasswordVaultStrings(
        title: "Passwörter",
        hubDescription: "Logins im Schlüsselbund, schnell gefunden über die Befehlsleiste.",
        pageHint: "Im Schlüsselbund dieses Mac gespeichert und nirgendwohin gesendet. Touch ID oder das Mac-Passwort entsperrt sie für fünf Minuten.",
        search: "Suchen",
        add: "Login hinzufügen",
        empty: "Noch keine gespeicherten Logins",
        titleField: "Titel",
        username: "Benutzername",
        password: "Passwort",
        website: "Website",
        notes: "Notizen",
        generate: "Erzeugen",
        save: "Sichern",
        cancel: "Abbrechen",
        delete: "Löschen",
        deleteConfirm: "Diesen Login löschen? Das lässt sich nicht widerrufen.",
        edit: "Bearbeiten",
        copyPassword: "Passwort kopieren",
        copyUsername: "Benutzernamen kopieren",
        reveal: "Einblenden",
        hide: "Ausblenden",
        unlockReason: "deine gespeicherten Passwörter zu entsperren",
        unlock: "Entsperren",
        copied: "Passwort kopiert",
        usernameCopied: "Benutzername kopiert",
        sourceTitle: "Gespeicherte Passwörter",
        failed: "Der Schlüsselbund hat die Änderung nicht angenommen.")

    static let fr = PasswordVaultStrings(
        title: "Mots de passe",
        hubDescription: "Identifiants gardés dans le trousseau, trouvés depuis la barre de commandes.",
        pageHint: "Gardés dans le trousseau de ce Mac et jamais envoyés ailleurs. Touch ID ou le mot de passe du Mac les déverrouille pendant cinq minutes.",
        search: "Rechercher",
        add: "Ajouter un identifiant",
        empty: "Aucun identifiant enregistré",
        titleField: "Titre",
        username: "Nom d’utilisateur",
        password: "Mot de passe",
        website: "Site web",
        notes: "Notes",
        generate: "Générer",
        save: "Enregistrer",
        cancel: "Annuler",
        delete: "Supprimer",
        deleteConfirm: "Supprimer cet identifiant\u{00A0}? Cette action est irréversible.",
        edit: "Modifier",
        copyPassword: "Copier le mot de passe",
        copyUsername: "Copier le nom d’utilisateur",
        reveal: "Afficher",
        hide: "Masquer",
        unlockReason: "déverrouiller vos mots de passe enregistrés",
        unlock: "Déverrouiller",
        copied: "Mot de passe copié",
        usernameCopied: "Nom d’utilisateur copié",
        sourceTitle: "Mots de passe enregistrés",
        failed: "Le trousseau n’a pas accepté la modification.")

    static let it = PasswordVaultStrings(
        title: "Password",
        hubDescription: "Login salvati nel portachiavi, a portata della barra dei comandi.",
        pageHint: "Salvati nel portachiavi di questo Mac e mai inviati altrove. Touch ID o la password del Mac li sblocca per cinque minuti.",
        search: "Cerca",
        add: "Aggiungi login",
        empty: "Nessun login salvato",
        titleField: "Titolo",
        username: "Nome utente",
        password: "Password",
        website: "Sito web",
        notes: "Note",
        generate: "Genera",
        save: "Salva",
        cancel: "Annulla",
        delete: "Elimina",
        deleteConfirm: "Eliminare questo login? Non si può annullare.",
        edit: "Modifica",
        copyPassword: "Copia password",
        copyUsername: "Copia nome utente",
        reveal: "Mostra",
        hide: "Nascondi",
        unlockReason: "sbloccare le password salvate",
        unlock: "Sblocca",
        copied: "Password copiata",
        usernameCopied: "Nome utente copiato",
        sourceTitle: "Password salvate",
        failed: "Il portachiavi non ha accettato la modifica.")

    static let ja = PasswordVaultStrings(
        title: "パスワード",
        hubDescription: "キーチェーンに保存したログイン。コマンドバーから探せます。",
        pageHint: "このMacのキーチェーンに保存され、どこにも送信されません。Touch IDまたはMacのパスワードで5分間ロックを解除します。",
        search: "検索",
        add: "ログインを追加",
        empty: "保存されたログインはまだありません",
        titleField: "タイトル",
        username: "ユーザ名",
        password: "パスワード",
        website: "Webサイト",
        notes: "メモ",
        generate: "生成",
        save: "保存",
        cancel: "キャンセル",
        delete: "削除",
        deleteConfirm: "このログインを削除しますか？取り消すことはできません。",
        edit: "編集",
        copyPassword: "パスワードをコピー",
        copyUsername: "ユーザ名をコピー",
        reveal: "表示",
        hide: "隠す",
        unlockReason: "保存されたパスワードのロックを解除",
        unlock: "ロック解除",
        copied: "パスワードをコピーしました",
        usernameCopied: "ユーザ名をコピーしました",
        sourceTitle: "保存されたパスワード",
        failed: "キーチェーンが変更を受け付けませんでした。")

    static let ko = PasswordVaultStrings(
        title: "암호",
        hubDescription: "키체인에 저장된 로그인으로, 명령 막대에서 찾을 수 있습니다.",
        pageHint: "이 Mac의 키체인에 저장되며 어디로도 전송되지 않습니다. Touch ID 또는 Mac 암호로 5분 동안 잠금 해제됩니다.",
        search: "검색",
        add: "로그인 추가",
        empty: "저장된 로그인이 없습니다",
        titleField: "제목",
        username: "사용자 이름",
        password: "암호",
        website: "웹 사이트",
        notes: "메모",
        generate: "생성",
        save: "저장",
        cancel: "취소",
        delete: "삭제",
        deleteConfirm: "이 로그인을 삭제하겠습니까? 되돌릴 수 없습니다.",
        edit: "편집",
        copyPassword: "암호 복사",
        copyUsername: "사용자 이름 복사",
        reveal: "보기",
        hide: "숨기기",
        unlockReason: "저장된 암호 잠금 해제",
        unlock: "잠금 해제",
        copied: "암호를 복사했습니다",
        usernameCopied: "사용자 이름을 복사했습니다",
        sourceTitle: "저장된 암호",
        failed: "키체인이 변경 사항을 받아들이지 않았습니다.")

    static let uk = PasswordVaultStrings(
        title: "Паролі",
        hubDescription: "Логіни у Связці ключів, які знаходяться з панелі команд.",
        pageHint: "Зберігаються у Связці ключів цього Mac і нікуди не надсилаються. Touch ID або пароль Mac відкриває їх на п’ять хвилин.",
        search: "Пошук",
        add: "Додати логін",
        empty: "Збережених логінів поки немає",
        titleField: "Назва",
        username: "Ім’я користувача",
        password: "Пароль",
        website: "Сайт",
        notes: "Нотатки",
        generate: "Створити",
        save: "Зберегти",
        cancel: "Скасувати",
        delete: "Видалити",
        deleteConfirm: "Видалити цей логін? Це не можна скасувати.",
        edit: "Змінити",
        copyPassword: "Скопіювати пароль",
        copyUsername: "Скопіювати ім’я",
        reveal: "Показати",
        hide: "Сховати",
        unlockReason: "відкрити збережені паролі",
        unlock: "Відкрити",
        copied: "Пароль скопійовано",
        usernameCopied: "Ім’я користувача скопійовано",
        sourceTitle: "Збережені паролі",
        failed: "Связка ключів не прийняла зміну.")

    static let zhHans = PasswordVaultStrings(
        title: "密码",
        hubDescription: "存储在钥匙串中的登录信息，可从命令栏查找。",
        pageHint: "存储在这台Mac的钥匙串中，绝不会发送到任何地方。使用触控ID或Mac密码解锁五分钟。",
        search: "搜索",
        add: "添加登录信息",
        empty: "还没有存储的登录信息",
        titleField: "标题",
        username: "用户名",
        password: "密码",
        website: "网站",
        notes: "备注",
        generate: "生成",
        save: "存储",
        cancel: "取消",
        delete: "删除",
        deleteConfirm: "要删除此登录信息吗？此操作无法撤销。",
        edit: "编辑",
        copyPassword: "拷贝密码",
        copyUsername: "拷贝用户名",
        reveal: "显示",
        hide: "隐藏",
        unlockReason: "解锁你存储的密码",
        unlock: "解锁",
        copied: "已拷贝密码",
        usernameCopied: "已拷贝用户名",
        sourceTitle: "存储的密码",
        failed: "钥匙串未接受此更改。")

    static let zhTW = PasswordVaultStrings(
        title: "密碼",
        hubDescription: "儲存在鑰匙圈中的登入資訊，可從指令列尋找。",
        pageHint: "儲存在這部Mac的鑰匙圈中，絕不會傳送到任何地方。使用Touch ID或Mac密碼解鎖五分鐘。",
        search: "搜尋",
        add: "加入登入資訊",
        empty: "尚無儲存的登入資訊",
        titleField: "標題",
        username: "使用者名稱",
        password: "密碼",
        website: "網站",
        notes: "備忘錄",
        generate: "產生",
        save: "儲存",
        cancel: "取消",
        delete: "刪除",
        deleteConfirm: "要刪除此登入資訊嗎？此動作無法還原。",
        edit: "編輯",
        copyPassword: "拷貝密碼",
        copyUsername: "拷貝使用者名稱",
        reveal: "顯示",
        hide: "隱藏",
        unlockReason: "解鎖你儲存的密碼",
        unlock: "解鎖",
        copied: "已拷貝密碼",
        usernameCopied: "已拷貝使用者名稱",
        sourceTitle: "儲存的密碼",
        failed: "鑰匙圈未接受此變更。")

    static let zhHK = PasswordVaultStrings(
        title: "密碼",
        hubDescription: "儲存在鑰匙圈中的登入資料，可從指令列尋找。",
        pageHint: "儲存在這部Mac的鑰匙圈中，絕不會傳送到任何地方。使用Touch ID或Mac密碼解鎖五分鐘。",
        search: "搜尋",
        add: "加入登入資料",
        empty: "尚未有儲存的登入資料",
        titleField: "標題",
        username: "用戶名稱",
        password: "密碼",
        website: "網站",
        notes: "備忘錄",
        generate: "產生",
        save: "儲存",
        cancel: "取消",
        delete: "刪除",
        deleteConfirm: "要刪除此登入資料嗎？此動作無法還原。",
        edit: "編輯",
        copyPassword: "拷貝密碼",
        copyUsername: "拷貝用戶名稱",
        reveal: "顯示",
        hide: "隱藏",
        unlockReason: "解鎖你儲存的密碼",
        unlock: "解鎖",
        copied: "已拷貝密碼",
        usernameCopied: "已拷貝用戶名稱",
        sourceTitle: "儲存的密碼",
        failed: "鑰匙圈未接受此變更。")
}
