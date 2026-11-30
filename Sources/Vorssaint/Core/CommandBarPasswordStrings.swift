// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct CommandBarPasswordStrings {
    let sourceTitle: String
    /// The word that asks for a password in this language, beside the English ones.
    let keyword: String
    /// "{n}" stands for the number of characters.
    let rowSubtitle: String
    let copied: String
    let length: String
    let uppercase: String
    let digits: String
    let symbols: String
    let caption: String
    let regenerate: String
    let copy: String

    func subtitle(length: Int) -> String {
        rowSubtitle.replacingOccurrences(of: "{n}", with: String(length))
    }

    var keywords: [String] { [keyword] + CommandBarPasswords.englishKeywords }
}

extension FeatureStrings {
    static func commandBarPasswords(_ language: AppLanguage) -> CommandBarPasswordStrings {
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

extension CommandBarPasswordStrings {
    static let enUS = CommandBarPasswordStrings(
        sourceTitle: "Password generator",
        keyword: "password",
        rowSubtitle: "New password, {n} characters · Return copies it",
        copied: "Password copied",
        length: "Length",
        uppercase: "Uppercase letters",
        digits: "Digits",
        symbols: "Symbols",
        caption: "Type password in the bar, with a length if you like, such as password 32. Return copies it, and no clipboard history keeps it.",
        regenerate: "Another",
        copy: "Copy")

    static let ptBR = CommandBarPasswordStrings(
        sourceTitle: "Gerador de senhas",
        keyword: "senha",
        rowSubtitle: "Nova senha, {n} caracteres · Return copia",
        copied: "Senha copiada",
        length: "Tamanho",
        uppercase: "Letras maiúsculas",
        digits: "Números",
        symbols: "Símbolos",
        caption: "Digite senha na barra, com um tamanho se quiser, como senha 32. Return copia, e nenhum histórico da área de transferência a guarda.",
        regenerate: "Outra",
        copy: "Copiar")

    static let tr = CommandBarPasswordStrings(
        sourceTitle: "Parola üretici",
        keyword: "parola",
        rowSubtitle: "Yeni parola, {n} karakter · Return kopyalar",
        copied: "Parola kopyalandı",
        length: "Uzunluk",
        uppercase: "Büyük harfler",
        digits: "Rakamlar",
        symbols: "Simgeler",
        caption: "Çubuğa parola yazın, isterseniz uzunlukla, örneğin parola 32. Return kopyalar ve hiçbir pano geçmişi onu saklamaz.",
        regenerate: "Başka",
        copy: "Kopyala")

    static let ru = CommandBarPasswordStrings(
        sourceTitle: "Генератор паролей",
        keyword: "пароль",
        rowSubtitle: "Новый пароль, символов: {n} · Return копирует",
        copied: "Пароль скопирован",
        length: "Длина",
        uppercase: "Заглавные буквы",
        digits: "Цифры",
        symbols: "Символы",
        caption: "Введите в панели пароль, при желании с длиной, например пароль 32. Return копирует его, и ни одна история буфера обмена его не сохранит.",
        regenerate: "Другой",
        copy: "Скопировать")

    static let es = CommandBarPasswordStrings(
        sourceTitle: "Generador de contraseñas",
        keyword: "contraseña",
        rowSubtitle: "Nueva contraseña, {n} caracteres · Return la copia",
        copied: "Contraseña copiada",
        length: "Longitud",
        uppercase: "Mayúsculas",
        digits: "Números",
        symbols: "Símbolos",
        caption: "Escribe contraseña en la barra, con una longitud si quieres, como contraseña 32. Return la copia y ningún historial del portapapeles la guarda.",
        regenerate: "Otra",
        copy: "Copiar")

    static let sk = CommandBarPasswordStrings(
        sourceTitle: "Generátor hesiel",
        keyword: "heslo",
        rowSubtitle: "Nové heslo, počet znakov: {n} · Return ho skopíruje",
        copied: "Heslo skopírované",
        length: "Dĺžka",
        uppercase: "Veľké písmená",
        digits: "Číslice",
        symbols: "Symboly",
        caption: "Napíšte do panela heslo, ak chcete aj s dĺžkou, napríklad heslo 32. Return ho skopíruje a žiadna história schránky si ho neuloží.",
        regenerate: "Iné",
        copy: "Kopírovať")

    static let de = CommandBarPasswordStrings(
        sourceTitle: "Passwortgenerator",
        keyword: "passwort",
        rowSubtitle: "Neues Passwort, {n} Zeichen · Return kopiert es",
        copied: "Passwort kopiert",
        length: "Länge",
        uppercase: "Großbuchstaben",
        digits: "Ziffern",
        symbols: "Sonderzeichen",
        caption: "Tippe passwort in die Leiste, auf Wunsch mit einer Länge, etwa passwort 32. Return kopiert es, und kein Zwischenablageverlauf behält es.",
        regenerate: "Neues",
        copy: "Kopieren")

    static let fr = CommandBarPasswordStrings(
        sourceTitle: "Générateur de mots de passe",
        keyword: "mdp",
        rowSubtitle: "Nouveau mot de passe, {n} caractères · Retour le copie",
        copied: "Mot de passe copié",
        length: "Longueur",
        uppercase: "Majuscules",
        digits: "Chiffres",
        symbols: "Symboles",
        caption: "Tapez mdp ou password dans la barre, avec une longueur si vous voulez, comme mdp 32. Retour le copie et aucun historique du presse-papiers ne le garde.",
        regenerate: "Un autre",
        copy: "Copier")

    static let it = CommandBarPasswordStrings(
        sourceTitle: "Generatore di password",
        keyword: "password",
        rowSubtitle: "Nuova password, {n} caratteri · Invio la copia",
        copied: "Password copiata",
        length: "Lunghezza",
        uppercase: "Maiuscole",
        digits: "Numeri",
        symbols: "Simboli",
        caption: "Scrivi password nella barra, con una lunghezza se vuoi, come password 32. Invio la copia e nessuna cronologia degli appunti la conserva.",
        regenerate: "Un’altra",
        copy: "Copia")

    static let ja = CommandBarPasswordStrings(
        sourceTitle: "パスワード生成",
        keyword: "パスワード",
        rowSubtitle: "新しいパスワード、{n}文字 · Returnでコピー",
        copied: "パスワードをコピーしました",
        length: "長さ",
        uppercase: "大文字",
        digits: "数字",
        symbols: "記号",
        caption: "バーにパスワードと入力します。長さも指定できます（例: パスワード 32）。Returnでコピーされ、クリップボード履歴には残りません。",
        regenerate: "別のパスワード",
        copy: "コピー")

    static let ko = CommandBarPasswordStrings(
        sourceTitle: "암호 생성기",
        keyword: "암호",
        rowSubtitle: "새 암호, {n}자 · Return으로 복사",
        copied: "암호를 복사했습니다",
        length: "길이",
        uppercase: "대문자",
        digits: "숫자",
        symbols: "기호",
        caption: "막대에 암호를 입력하고 원하면 길이도 입력하세요(예: 암호 32). Return으로 복사되며 클립보드 기록에는 남지 않습니다.",
        regenerate: "다른 암호",
        copy: "복사")

    static let uk = CommandBarPasswordStrings(
        sourceTitle: "Генератор паролів",
        keyword: "пароль",
        rowSubtitle: "Новий пароль, символів: {n} · Return копіює",
        copied: "Пароль скопійовано",
        length: "Довжина",
        uppercase: "Великі літери",
        digits: "Цифри",
        symbols: "Символи",
        caption: "Введіть у панелі пароль, за бажання з довжиною, наприклад пароль 32. Return копіює його, і жодна історія буфера обміну його не збереже.",
        regenerate: "Інший",
        copy: "Скопіювати")

    static let zhHans = CommandBarPasswordStrings(
        sourceTitle: "密码生成器",
        keyword: "密码",
        rowSubtitle: "新密码，{n} 个字符 · 按 Return 拷贝",
        copied: "已拷贝密码",
        length: "长度",
        uppercase: "大写字母",
        digits: "数字",
        symbols: "符号",
        caption: "在命令栏中输入密码，也可加上长度，例如 密码 32。按 Return 拷贝，任何剪贴板历史都不会保存它。",
        regenerate: "换一个",
        copy: "拷贝")

    static let zhTW = CommandBarPasswordStrings(
        sourceTitle: "密碼產生器",
        keyword: "密碼",
        rowSubtitle: "新密碼，{n} 個字元 · 按 Return 拷貝",
        copied: "已拷貝密碼",
        length: "長度",
        uppercase: "大寫字母",
        digits: "數字",
        symbols: "符號",
        caption: "在指令列中輸入密碼，也可加上長度，例如 密碼 32。按 Return 拷貝，任何剪貼簿記錄都不會保存它。",
        regenerate: "換一個",
        copy: "拷貝")

    static let zhHK = CommandBarPasswordStrings(
        sourceTitle: "密碼產生器",
        keyword: "密碼",
        rowSubtitle: "新密碼，{n} 個字元 · 按 Return 拷貝",
        copied: "已拷貝密碼",
        length: "長度",
        uppercase: "大楷字母",
        digits: "數字",
        symbols: "符號",
        caption: "在指令列中輸入密碼，亦可加上長度，例如 密碼 32。按 Return 拷貝，任何剪貼簿記錄都不會保存它。",
        regenerate: "換一個",
        copy: "拷貝")
}
