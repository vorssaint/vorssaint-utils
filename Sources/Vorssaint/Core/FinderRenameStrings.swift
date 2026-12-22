// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FinderRenameFeatureStrings {
    let pageTitle: String
    let hubTitle: String
    let hubDescription: String
    let enableLabel: String
    let caption: String
    let shortcutLabel: String
    let returnOpensLabel: String
    let returnOpensCaption: String
}

extension FeatureStrings {
    static func finderRename(_ language: AppLanguage) -> FinderRenameFeatureStrings {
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

extension FinderRenameFeatureStrings {
    static let enUS = FinderRenameFeatureStrings(
        pageTitle: "Finder shortcuts",
        hubTitle: "Rename shortcut",
        hubDescription: "Rename the selected file or folder with a shortcut you choose.",
        enableLabel: "Use a shortcut to rename",
        caption: "The shortcut only acts in Finder and leaves text fields alone. F2 works as a regular key; on keyboards where it controls brightness, use Fn-F2 or choose another shortcut.",
        shortcutLabel: "Rename",
        returnOpensLabel: "Open with Return",
        returnOpensCaption: "Return opens the selected files and folders, like ⌘↓. Your shortcut above still renames them."
    )

    static let nl = FinderRenameFeatureStrings(
        pageTitle: "Finder-sneltoetsen",
        hubTitle: "Sneltoets voor naam wijzigen",
        hubDescription: "Wijzig de naam van het geselecteerde bestand of de geselecteerde map met een eigen sneltoets.",
        enableLabel: "Gebruik een sneltoets om namen te wijzigen",
        caption: "De sneltoets werkt alleen in Finder en laat tekstvelden ongemoeid. F2 werkt als gewone toets. Gebruik Fn-F2 of kies een andere sneltoets als F2 op je toetsenbord de helderheid regelt.",
        shortcutLabel: "Wijzig naam",
        returnOpensLabel: "Open met Return",
        returnOpensCaption: "Return opent de geselecteerde bestanden en mappen, net als ⌘↓. Met je sneltoets hierboven wijzig je nog steeds de naam."
    )

    static let ptBR = FinderRenameFeatureStrings(
        pageTitle: "Atalhos do Finder",
        hubTitle: "Atalho para renomear",
        hubDescription: "Renomeie o arquivo ou a pasta selecionada com um atalho à sua escolha.",
        enableLabel: "Usar um atalho para renomear",
        caption: "O atalho só funciona no Finder e não interfere em campos de texto. F2 funciona como tecla comum; se ela controlar o brilho, use Fn-F2 ou escolha outro atalho.",
        shortcutLabel: "Renomear",
        returnOpensLabel: "Abrir com Return",
        returnOpensCaption: "Return abre os arquivos e as pastas selecionados, como ⌘↓. O atalho acima continua renomeando."
    )

    static let tr = FinderRenameFeatureStrings(
        pageTitle: "Finder kısayolları",
        hubTitle: "Yeniden adlandırma kısayolu",
        hubDescription: "Seçili dosya veya klasörü seçtiğiniz bir kısayolla yeniden adlandırın.",
        enableLabel: "Yeniden adlandırmak için kısayol kullan",
        caption: "Kısayol yalnızca Finder’da çalışır ve metin alanlarına dokunmaz. F2 normal tuş olarak çalışır; parlaklığı denetliyorsa Fn-F2 kullanın veya başka bir kısayol seçin.",
        shortcutLabel: "Yeniden adlandır",
        returnOpensLabel: "Return ile aç",
        returnOpensCaption: "Return, ⌘↓ gibi seçili dosya ve klasörleri açar. Yukarıdaki kısayol yeniden adlandırmaya devam eder."
    )

    static let ru = FinderRenameFeatureStrings(
        pageTitle: "Сочетания Finder",
        hubTitle: "Сочетание для переименования",
        hubDescription: "Переименовывайте выбранный файл или папку заданным сочетанием клавиш.",
        enableLabel: "Использовать сочетание для переименования",
        caption: "Сочетание работает только в Finder и не мешает полям ввода. F2 работает как обычная клавиша; если она меняет яркость, нажмите Fn-F2 или выберите другое сочетание.",
        shortcutLabel: "Переименовать",
        returnOpensLabel: "Открывать клавишей Return",
        returnOpensCaption: "Return открывает выбранные файлы и папки, как ⌘↓. Сочетание выше по-прежнему переименовывает их."
    )

    static let es = FinderRenameFeatureStrings(
        pageTitle: "Atajos del Finder",
        hubTitle: "Atajo para renombrar",
        hubDescription: "Renombra el archivo o la carpeta seleccionada con el atajo que elijas.",
        enableLabel: "Usar un atajo para renombrar",
        caption: "El atajo solo funciona en el Finder y no interfiere con los campos de texto. F2 funciona como tecla normal; si controla el brillo, usa Fn-F2 o elige otro atajo.",
        shortcutLabel: "Renombrar",
        returnOpensLabel: "Abrir con Return",
        returnOpensCaption: "Return abre los archivos y las carpetas seleccionados, como ⌘↓. El atajo de arriba sigue sirviendo para renombrarlos."
    )

    static let ca = FinderRenameFeatureStrings(
        pageTitle: "Dreceres del Finder",
        hubTitle: "Canvia el nom",
        hubDescription: "Canvia el nom de l’arxiu o la carpeta seleccionats amb la drecera que triïs.",
        enableLabel: "Utilitza una drecera per canviar el nom",
        caption: "La drecera només actua al Finder i no afecta els camps de text. F2 funciona com una tecla normal; als teclats on controla la brillantor, fes servir Fn-F2 o tria una altra drecera.",
        shortcutLabel: "Canvia el nom",
        returnOpensLabel: "Obre amb Retorn",
        returnOpensCaption: "Retorn obre els arxius i les carpetes seleccionats, com ⌘↓. La drecera de dalt continua canviant-ne el nom."
    )

    static let sk = FinderRenameFeatureStrings(
        pageTitle: "Skratky Finderu",
        hubTitle: "Skratka na premenovanie",
        hubDescription: "Premenujte vybraný súbor alebo priečinok skratkou, ktorú si zvolíte.",
        enableLabel: "Použiť skratku na premenovanie",
        caption: "Skratka funguje iba vo Finderi a nezasahuje do textových polí. F2 funguje ako bežný kláves, na klávesniciach, kde ovláda jas, použite Fn-F2 alebo zvoľte inú skratku.",
        shortcutLabel: "Premenovať",
        returnOpensLabel: "Otvárať klávesom Return",
        returnOpensCaption: "Return otvorí vybrané súbory a priečinky, rovnako ako ⌘↓. Skratka vyššie ich naďalej premenuje."
    )

    static let cs = FinderRenameFeatureStrings(
        pageTitle: "Zkratky Finderu",
        hubTitle: "Zkratka pro přejmenování",
        hubDescription: "Přejmenujte vybraný soubor nebo složku zkratkou, kterou si zvolíte.",
        enableLabel: "Použít zkratku pro přejmenování",
        caption: "Zkratka funguje pouze ve Finderu a nezasahuje do textových polí. F2 funguje jako běžná klávesa, na klávesnicích, kde ovládá jas, použijte Fn-F2 nebo zvolte jinou zkratku.",
        shortcutLabel: "Přejmenovat",
        returnOpensLabel: "Otevírat klávesou Return",
        returnOpensCaption: "Return otevře vybrané soubory a složky, stejně jako ⌘↓. Zkratka výše je nadále přejmenuje."
    )

    static let de = FinderRenameFeatureStrings(
        pageTitle: "Finder-Kurzbefehle",
        hubTitle: "Kurzbefehl zum Umbenennen",
        hubDescription: "Benenne die ausgewählte Datei oder den Ordner mit einem Kurzbefehl deiner Wahl um.",
        enableLabel: "Mit einem Kurzbefehl umbenennen",
        caption: "Der Kurzbefehl wirkt nur im Finder und lässt Textfelder in Ruhe. F2 funktioniert als normale Taste; steuert sie die Helligkeit, verwende Fn-F2 oder wähle einen anderen Kurzbefehl.",
        shortcutLabel: "Umbenennen",
        returnOpensLabel: "Mit Return öffnen",
        returnOpensCaption: "Return öffnet die ausgewählten Dateien und Ordner, wie ⌘↓. Mit dem Kurzbefehl oben benennst du sie weiterhin um."
    )

    static let fr = FinderRenameFeatureStrings(
        pageTitle: "Raccourcis du Finder",
        hubTitle: "Raccourci pour renommer",
        hubDescription: "Renommez le fichier ou le dossier sélectionné avec le raccourci de votre choix.",
        enableLabel: "Utiliser un raccourci pour renommer",
        caption: "Le raccourci agit uniquement dans le Finder et laisse les champs de texte intacts. F2 fonctionne comme une touche normale\u{00A0}; si elle règle la luminosité, utilisez Fn-F2 ou choisissez un autre raccourci.",
        shortcutLabel: "Renommer",
        returnOpensLabel: "Ouvrir avec Return",
        returnOpensCaption: "Return ouvre les fichiers et dossiers sélectionnés, comme ⌘↓. Le raccourci ci-dessus permet toujours de les renommer."
    )

    static let it = FinderRenameFeatureStrings(
        pageTitle: "Abbreviazioni del Finder",
        hubTitle: "Abbreviazione per rinominare",
        hubDescription: "Rinomina il file o la cartella selezionata con un’abbreviazione a tua scelta.",
        enableLabel: "Usa un’abbreviazione per rinominare",
        caption: "L’abbreviazione funziona solo nel Finder e non interferisce con i campi di testo. F2 funziona come tasto normale; se regola la luminosità, usa Fn-F2 o scegli un’altra abbreviazione.",
        shortcutLabel: "Rinomina",
        returnOpensLabel: "Apri con Invio",
        returnOpensCaption: "Invio apre i file e le cartelle selezionati, come ⌘↓. L’abbreviazione qui sopra continua a rinominarli."
    )

    static let ja = FinderRenameFeatureStrings(
        pageTitle: "Finderのショートカット",
        hubTitle: "名前変更のショートカット",
        hubDescription: "選択したファイルやフォルダを、選んだショートカットで名前変更します。",
        enableLabel: "ショートカットで名前を変更",
        caption: "ショートカットはFinderでのみ動作し、テキスト欄には影響しません。F2は通常のキーとして動作します。明るさを調整する場合はFn-F2を使うか、別のショートカットを選んでください。",
        shortcutLabel: "名前を変更",
        returnOpensLabel: "Returnキーで開く",
        returnOpensCaption: "Returnキーを押すと、⌘↓と同じように選択したファイルやフォルダが開きます。名前の変更には引き続き上のショートカットを使えます。"
    )

    static let ko = FinderRenameFeatureStrings(
        pageTitle: "Finder 단축키",
        hubTitle: "이름 변경 단축키",
        hubDescription: "선택한 파일이나 폴더의 이름을 원하는 단축키로 변경합니다.",
        enableLabel: "단축키로 이름 변경",
        caption: "단축키는 Finder에서만 작동하며 텍스트 필드에는 영향을 주지 않습니다. F2는 일반 키로 작동합니다. 밝기를 조절한다면 Fn-F2를 누르거나 다른 단축키를 선택하세요.",
        shortcutLabel: "이름 변경",
        returnOpensLabel: "Return 키로 열기",
        returnOpensCaption: "Return 키를 누르면 ⌘↓처럼 선택한 파일과 폴더가 열립니다. 이름은 위의 단축키로 계속 변경할 수 있습니다."
    )

    static let zhHans = FinderRenameFeatureStrings(
        pageTitle: "访达快捷键",
        hubTitle: "重命名快捷键",
        hubDescription: "使用你选择的快捷键重命名所选文件或文件夹。",
        enableLabel: "使用快捷键重命名",
        caption: "快捷键仅在访达中生效，不会干扰文本栏。F2 会作为普通按键使用；如果它用于调节亮度，请按 Fn-F2 或选择其他快捷键。",
        shortcutLabel: "重命名",
        returnOpensLabel: "按 Return 键打开",
        returnOpensCaption: "按 Return 键会打开所选文件和文件夹，与 ⌘↓ 相同。你仍可使用上方的快捷键重命名。"
    )

    static let zhTW = FinderRenameFeatureStrings(
        pageTitle: "Finder 快捷鍵",
        hubTitle: "重新命名快捷鍵",
        hubDescription: "使用你選擇的快捷鍵重新命名所選檔案或資料夾。",
        enableLabel: "使用快捷鍵重新命名",
        caption: "快捷鍵只會在 Finder 中生效，不會影響文字欄位。F2 會當作一般按鍵使用；如果它用來調整亮度，請按 Fn-F2 或選擇其他快捷鍵。",
        shortcutLabel: "重新命名",
        returnOpensLabel: "按 Return 鍵打開",
        returnOpensCaption: "按 Return 鍵會打開所選檔案和資料夾，與 ⌘↓ 相同。你仍可使用上方的快捷鍵重新命名。"
    )

    static let zhHK = FinderRenameFeatureStrings(
        pageTitle: "Finder 快捷鍵",
        hubTitle: "重新命名快捷鍵",
        hubDescription: "使用你選擇的快捷鍵重新命名所選檔案或資料夾。",
        enableLabel: "使用快捷鍵重新命名",
        caption: "快捷鍵只會在 Finder 生效，不會影響文字欄位。F2 會當作一般按鍵使用；如果它用來調校亮度，請按 Fn-F2 或選擇其他快捷鍵。",
        shortcutLabel: "重新命名",
        returnOpensLabel: "按 Return 鍵開啟",
        returnOpensCaption: "按 Return 鍵會開啟所選檔案和資料夾，與 ⌘↓ 相同。你仍可使用上方的快捷鍵重新命名。"
    )
    static let uk = FinderRenameFeatureStrings(
        pageTitle: "Клавіатурні скорочення Finder",
        hubTitle: "Клавіатурне скорочення для перейменування",
        hubDescription: "Перейменуйте обраний файл або папку за обраним поєднанням клавіш.",
        enableLabel: "Використовувати клавіатурне скорочення для перейменування",
        caption: "Клавіатурне скорочення діє лише у Finder та не чіпає текстові поля. F2 працює як звичайна клавіша; на клавіатурах, де вона керує яскравістю, використовуйте Fn-F2 або оберіть інше клавіатурне скорочення.",
        shortcutLabel: "Перейменувати",
        returnOpensLabel: "Відкривати клавішею Return",
        returnOpensCaption: "Return відкриває обрані файли й папки, як ⌘↓. Клавіатурне скорочення вище й надалі перейменовує їх."
    )
}
