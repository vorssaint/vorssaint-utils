// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Shared by the app and the Finder extension; the latter cannot load L10n.
struct FinderNewFileStrings {
    let title: String
    let description: String
    let toolbarHint: String
    let restoreToolbar: String
    let restoreInstructions: String
    let enable: String
    let extensionWarning: String
    let create: String
    let cancel: String
    let error: String
    let text: String
    let page: String
    let customTitle: String
    let addItem: String
    let menuName: String
    let fileName: String
    let suffixLabel: String
    let templateLabel: String
    let emptyTemplate: String
    let defaultContent: String
    let templateHelp: String
    let invalidItem: String

    static let supportedCodes = Set(table.keys)

    static func localized(_ code: String) -> Self {
        // The host publishes the exact AppLanguage.rawValue. Do not duplicate
        // AppLanguage.systemDefault's locale normalization in the extension.
        table[code] ?? table["en-US"]!
    }

    private static let table: [String: Self] = [
        "en-US": .init(
            title: "New File",
            description: "Create documents from templates in Finder, including in iCloud Drive.",
            toolbarHint: "Look for New File in the Finder toolbar or under » in a narrow window.",
            restoreToolbar: "Restore toolbar button",
            restoreInstructions: "In Finder, choose View > Customize Toolbar. Drag New File to the toolbar, then click Done.",
            enable: "Enable New File",
            extensionWarning: "The Finder extension is off.",
            create: "Create",
            cancel: "Cancel",
            error: "Could not create the file",
            text: "Text document",
            page: "Finder",
            customTitle: "Custom documents",
            addItem: "Add document",
            menuName: "Menu name",
            fileName: "File name",
            suffixLabel: "Extension",
            templateLabel: "Template",
            emptyTemplate: "Empty file",
            defaultContent: "Default content",
            templateHelp: "Choose a regular file up to 64 MB. A private copy is stored on this Mac. Without a template, an empty file is created.",
            invalidItem: "Enter a menu name and a valid file name and extension."
        ),
        "nl": .init(
            title: "Nieuw bestand",
            description: "Maak documenten aan op basis van sjablonen in Finder, ook in iCloud Drive.",
            toolbarHint: "Je vindt ‘Nieuw bestand’ in de Finder-knoppenbalk of in een smal venster via ‘Meer knoppenbalkonderdelen’.",
            restoreToolbar: "Zet knop terug in knoppenbalk",
            restoreInstructions: "Kies in Finder ‘Weergave’ > ‘Pas knoppenbalk aan’. Sleep ‘Nieuw bestand’ naar de knoppenbalk en klik op ‘Gereed’.",
            enable: "Schakel Nieuw bestand in",
            extensionWarning: "De Finder-extensie is uitgeschakeld.",
            create: "Maak aan",
            cancel: "Annuleer",
            error: "Het bestand kon niet worden aangemaakt",
            text: "Tekstdocument",
            page: "Finder",
            customTitle: "Aangepaste documenten",
            addItem: "Voeg document toe",
            menuName: "Menunaam",
            fileName: "Bestandsnaam",
            suffixLabel: "Extensie",
            templateLabel: "Sjabloon",
            emptyTemplate: "Leeg bestand",
            defaultContent: "Standaardinhoud",
            templateHelp: "Kies een gewoon bestand van maximaal 64 MB. Er wordt een privékopie op deze Mac bewaard. Zonder sjabloon wordt een leeg bestand aangemaakt.",
            invalidItem: "Voer een menunaam en een geldige bestandsnaam en extensie in."
        ),
        "pt-BR": .init(
            title: "Novo arquivo",
            description: "Crie documentos a partir de modelos no Finder, inclusive no iCloud Drive.",
            toolbarHint: "Procure Novo arquivo na barra do Finder ou em » se a janela estiver estreita.",
            restoreToolbar: "Restaurar botão da barra",
            restoreInstructions: "No Finder, abra Visualizar > Personalizar Barra de Ferramentas. Arraste Novo arquivo para a barra e clique em OK.",
            enable: "Ativar Novo arquivo",
            extensionWarning: "A extensão do Finder está desativada.",
            create: "Criar",
            cancel: "Cancelar",
            error: "Não foi possível criar o arquivo",
            text: "Documento de texto",
            page: "Finder",
            customTitle: "Documentos personalizados",
            addItem: "Adicionar documento",
            menuName: "Nome no menu",
            fileName: "Nome do arquivo",
            suffixLabel: "Extensão",
            templateLabel: "Modelo",
            emptyTemplate: "Arquivo vazio",
            defaultContent: "Conteúdo padrão",
            templateHelp: "Escolha um arquivo de até 64 MB. Uma cópia privada é armazenada neste Mac. Sem modelo, será criado um arquivo vazio.",
            invalidItem: "Informe um nome no menu, um nome de arquivo e uma extensão válidos."
        ),
        "tr": .init(
            title: "Yeni dosya",
            description: "iCloud Drive dahil Finder’da şablonlardan belge oluşturun.",
            toolbarHint: "Yeni dosya düğmesini Finder araç çubuğunda veya dar pencerelerde » menüsünde bulabilirsiniz.",
            restoreToolbar: "Araç çubuğu düğmesini geri getir",
            restoreInstructions: "Finder’da Görüntü > Araç Çubuğunu Özelleştir’i seçin. Yeni dosya düğmesini araç çubuğuna sürükleyip Bitti’yi tıklayın.",
            enable: "Yeni dosyayı etkinleştir",
            extensionWarning: "Finder uzantısı kapalı.",
            create: "Oluştur",
            cancel: "Vazgeç",
            error: "Dosya oluşturulamadı",
            text: "Metin belgesi",
            page: "Finder",
            customTitle: "Özel belgeler",
            addItem: "Belge ekle",
            menuName: "Menü adı",
            fileName: "Dosya adı",
            suffixLabel: "Uzantı",
            templateLabel: "Şablon",
            emptyTemplate: "Boş dosya",
            defaultContent: "Varsayılan içerik",
            templateHelp: "En fazla 64 MB boyutunda normal bir dosya seçin. Bu Mac’te özel bir kopya saklanır. Şablon yoksa boş dosya oluşturulur.",
            invalidItem: "Bir menü adı, geçerli dosya adı ve uzantı girin."
        ),
        "ru": .init(
            title: "Новый файл",
            description: "Создавайте документы из шаблонов в Finder, в том числе в iCloud Drive.",
            toolbarHint: "Ищите «Новый файл» на панели инструментов Finder или в меню » в узком окне.",
            restoreToolbar: "Вернуть кнопку на панель",
            restoreInstructions: "В Finder выберите «Вид» > «Настроить панель инструментов». Перетащите «Новый файл» на панель и нажмите «Готово».",
            enable: "Включить создание файлов",
            extensionWarning: "Расширение Finder выключено.",
            create: "Создать",
            cancel: "Отмена",
            error: "Не удалось создать файл",
            text: "Текстовый документ",
            page: "Finder",
            customTitle: "Пользовательские документы",
            addItem: "Добавить документ",
            menuName: "Название в меню",
            fileName: "Имя файла",
            suffixLabel: "Расширение",
            templateLabel: "Шаблон",
            emptyTemplate: "Пустой файл",
            defaultContent: "Содержимое по умолчанию",
            templateHelp: "Выберите обычный файл размером до 64 МБ. На этом Mac сохраняется личная копия. Без шаблона создаётся пустой файл.",
            invalidItem: "Укажите название в меню, допустимое имя файла и расширение."
        ),
        "es": .init(
            title: "Nuevo archivo",
            description: "Crea documentos a partir de plantillas en el Finder, también en iCloud Drive.",
            toolbarHint: "Busca Nuevo archivo en la barra de herramientas del Finder o en » si la ventana es estrecha.",
            restoreToolbar: "Restaurar botón de la barra",
            restoreInstructions: "En el Finder, abre Visualización > Personalizar barra de herramientas. Arrastra Nuevo archivo a la barra y haz clic en Aceptar.",
            enable: "Activar Nuevo archivo",
            extensionWarning: "La extensión del Finder está desactivada.",
            create: "Crear",
            cancel: "Cancelar",
            error: "No se pudo crear el archivo",
            text: "Documento de texto",
            page: "Finder",
            customTitle: "Documentos personalizados",
            addItem: "Añadir documento",
            menuName: "Nombre del menú",
            fileName: "Nombre del archivo",
            suffixLabel: "Extensión",
            templateLabel: "Plantilla",
            emptyTemplate: "Archivo vacío",
            defaultContent: "Contenido predeterminado",
            templateHelp: "Elige un archivo de hasta 64 MB. Se guarda una copia privada en este Mac. Sin plantilla, se crea un archivo vacío.",
            invalidItem: "Introduce un nombre de menú, un nombre de archivo y una extensión válidos."
        ),
        "ca": .init(
            title: "Nou arxiu",
            description: "Crea documents a partir de plantilles al Finder, també a l’iCloud Drive.",
            toolbarHint: "Busca “Nou arxiu” a la barra d’eines del Finder o a » si la finestra és estreta.",
            restoreToolbar: "Restaura el botó de la barra d’eines",
            restoreInstructions: "Al Finder, selecciona Mostra > Personalitza la barra d’eines. Arrossega “Nou arxiu” a la barra d’eines i fes clic a Fet.",
            enable: "Activa “Nou arxiu”",
            extensionWarning: "L’extensió del Finder està desactivada.",
            create: "Crea",
            cancel: "Cancel·la",
            error: "No s’ha pogut crear l’arxiu",
            text: "Document de text",
            page: "Finder",
            customTitle: "Documents personalitzats",
            addItem: "Afegeix un document",
            menuName: "Nom al menú",
            fileName: "Nom de l’arxiu",
            suffixLabel: "Extensió",
            templateLabel: "Plantilla",
            emptyTemplate: "Arxiu buit",
            defaultContent: "Contingut per omissió",
            templateHelp: "Tria un arxiu normal de fins a 64 MB. Se’n desa una còpia privada en aquest Mac. Sense plantilla, es crea un arxiu buit.",
            invalidItem: "Escriu un nom per al menú i un nom d’arxiu i una extensió vàlids."
        ),
        "sk": .init(
            title: "Nový súbor",
            description: "Vytvárajte dokumenty zo šablón vo Finderi aj v iCloud Drive.",
            toolbarHint: "Nový súbor nájdete na paneli s nástrojmi Findera alebo v ponuke » v úzkom okne.",
            restoreToolbar: "Obnoviť tlačidlo na paneli",
            restoreInstructions: "Vo Finderi vyberte Zobraziť > Prispôsobiť panel s nástrojmi. Potiahnite Nový súbor na panel a kliknite na Hotovo.",
            enable: "Zapnúť vytváranie súborov",
            extensionWarning: "Rozšírenie Findera je vypnuté.",
            create: "Vytvoriť",
            cancel: "Zrušiť",
            error: "Súbor sa nepodarilo vytvoriť",
            text: "Textový dokument",
            page: "Finder",
            customTitle: "Vlastné dokumenty",
            addItem: "Pridať dokument",
            menuName: "Názov v ponuke",
            fileName: "Názov súboru",
            suffixLabel: "Prípona",
            templateLabel: "Šablóna",
            emptyTemplate: "Prázdny súbor",
            defaultContent: "Predvolený obsah",
            templateHelp: "Vyberte bežný súbor do 64 MB. Súkromná kópia sa uloží na tomto Macu. Bez šablóny sa vytvorí prázdny súbor.",
            invalidItem: "Zadajte názov v ponuke, platný názov súboru a príponu."
        ),
        "cs": .init(
            title: "Nový soubor",
            description: "Vytvářejte dokumenty ze šablon ve Finderu i na iCloud Drive.",
            toolbarHint: "Nový soubor najdete na panelu nástrojů Finderu nebo v nabídce » v úzkém okně.",
            restoreToolbar: "Obnovit tlačítko na panelu",
            restoreInstructions: "Ve Finderu vyberte Zobrazení > Upravit panel nástrojů. Přetáhněte Nový soubor na panel a klikněte na Hotovo.",
            enable: "Zapnout vytváření souborů",
            extensionWarning: "Rozšíření Finderu je vypnuté.",
            create: "Vytvořit",
            cancel: "Zrušit",
            error: "Soubor se nepodařilo vytvořit",
            text: "Textový dokument",
            page: "Finder",
            customTitle: "Vlastní dokumenty",
            addItem: "Přidat dokument",
            menuName: "Název v nabídce",
            fileName: "Název souboru",
            suffixLabel: "Přípona",
            templateLabel: "Šablona",
            emptyTemplate: "Prázdný soubor",
            defaultContent: "Výchozí obsah",
            templateHelp: "Vyberte běžný soubor do 64 MB. Soukromá kopie se uloží na tomto Macu. Bez šablony se vytvoří prázdný soubor.",
            invalidItem: "Zadejte název v nabídce, platný název souboru a příponu."
        ),
        "de": .init(
            title: "Neue Datei",
            description: "Erstelle im Finder Dokumente aus Vorlagen, auch in iCloud Drive.",
            toolbarHint: "Du findest „Neue Datei“ in der Finder-Symbolleiste, in schmalen Fenstern unter ».",
            restoreToolbar: "Taste in der Symbolleiste wiederherstellen",
            restoreInstructions: "Wähle im Finder „Darstellung“ > „Symbolleiste anpassen“. Ziehe „Neue Datei“ in die Symbolleiste und klicke auf „Fertig“.",
            enable: "Neue Datei aktivieren",
            extensionWarning: "Die Finder-Erweiterung ist deaktiviert.",
            create: "Erstellen",
            cancel: "Abbrechen",
            error: "Datei konnte nicht erstellt werden",
            text: "Textdokument",
            page: "Finder",
            customTitle: "Eigene Dokumente",
            addItem: "Dokument hinzufügen",
            menuName: "Menüname",
            fileName: "Dateiname",
            suffixLabel: "Dateiendung",
            templateLabel: "Vorlage",
            emptyTemplate: "Leere Datei",
            defaultContent: "Standardinhalt",
            templateHelp: "Wähle eine normale Datei bis 64 MB. Eine private Kopie wird auf diesem Mac gespeichert. Ohne Vorlage wird eine leere Datei erstellt.",
            invalidItem: "Gib einen Menünamen sowie einen gültigen Dateinamen und eine gültige Endung ein."
        ),
        "fr": .init(
            title: "Nouveau fichier",
            description: "Créez des documents à partir de modèles dans le Finder, y compris sur iCloud Drive.",
            toolbarHint: "Cherchez Nouveau fichier dans la barre d’outils du Finder ou dans le menu » si la fenêtre est étroite.",
            restoreToolbar: "Rétablir le bouton de la barre d’outils",
            restoreInstructions: "Dans le Finder, ouvrez Présentation > Personnaliser la barre d’outils. Faites glisser Nouveau fichier dans la barre, puis cliquez sur Fermer.",
            enable: "Activer Nouveau fichier",
            extensionWarning: "L’extension Finder est désactivée.",
            create: "Créer",
            cancel: "Annuler",
            error: "Impossible de créer le fichier",
            text: "Document texte",
            page: "Finder",
            customTitle: "Documents personnalisés",
            addItem: "Ajouter un document",
            menuName: "Nom du menu",
            fileName: "Nom du fichier",
            suffixLabel: "Extension",
            templateLabel: "Modèle",
            emptyTemplate: "Fichier vide",
            defaultContent: "Contenu par défaut",
            templateHelp: "Choisissez un fichier ordinaire de 64 Mo maximum. Une copie privée est conservée sur ce Mac. Sans modèle, un fichier vide est créé.",
            invalidItem: "Saisissez un nom de menu, un nom de fichier et une extension valides."
        ),
        "it": .init(
            title: "Nuovo file",
            description: "Crea documenti dai modelli nel Finder, anche su iCloud Drive.",
            toolbarHint: "Cerca Nuovo file nella barra strumenti del Finder o nel menu » se la finestra è stretta.",
            restoreToolbar: "Ripristina il pulsante nella barra",
            restoreInstructions: "Nel Finder scegli Vista > Personalizza la barra strumenti. Trascina Nuovo file nella barra e fai clic su Fine.",
            enable: "Attiva Nuovo file",
            extensionWarning: "L’estensione del Finder è disattivata.",
            create: "Crea",
            cancel: "Annulla",
            error: "Impossibile creare il file",
            text: "Documento di testo",
            page: "Finder",
            customTitle: "Documenti personalizzati",
            addItem: "Aggiungi documento",
            menuName: "Nome nel menu",
            fileName: "Nome del file",
            suffixLabel: "Estensione",
            templateLabel: "Modello",
            emptyTemplate: "File vuoto",
            defaultContent: "Contenuto predefinito",
            templateHelp: "Scegli un file di massimo 64 MB. Una copia privata viene conservata su questo Mac. Senza modello viene creato un file vuoto.",
            invalidItem: "Inserisci un nome nel menu, un nome di file e un’estensione validi."
        ),
        "ja": .init(
            title: "新規ファイル",
            description: "Finderでテンプレートから書類を作成できます。iCloud Driveでも使えます。",
            toolbarHint: "「新規ファイル」はFinderのツールバーにあります。ウインドウの幅が狭い場合は「»」を開いてください。",
            restoreToolbar: "ツールバーのボタンを元に戻す",
            restoreInstructions: "Finderで「表示」>「ツールバーをカスタマイズ」を選びます。「新規ファイル」をツールバーにドラッグし、「完了」をクリックします。",
            enable: "新規ファイルを有効にする",
            extensionWarning: "Finder拡張機能はオフです。",
            create: "作成",
            cancel: "キャンセル",
            error: "ファイルを作成できませんでした",
            text: "テキスト書類",
            page: "Finder",
            customTitle: "カスタム書類",
            addItem: "書類を追加",
            menuName: "メニュー名",
            fileName: "ファイル名",
            suffixLabel: "拡張子",
            templateLabel: "テンプレート",
            emptyTemplate: "空のファイル",
            defaultContent: "既定の内容",
            templateHelp: "64 MB 以下の通常のファイルを選択してください。この Mac に非公開のコピーを保存します。テンプレートがない場合は空のファイルを作成します。",
            invalidItem: "メニュー名と有効なファイル名および拡張子を入力してください。"
        ),
        "ko": .init(
            title: "새로운 파일",
            description: "Finder에서 템플릿으로 문서를 만드세요. iCloud Drive에서도 사용할 수 있습니다.",
            toolbarHint: "Finder 도구 막대에서 ‘새로운 파일’을 찾으세요. 창이 좁으면 » 메뉴에 있습니다.",
            restoreToolbar: "도구 막대 버튼 복원",
            restoreInstructions: "Finder에서 보기 > 도구 막대 사용자화를 선택하세요. ‘새로운 파일’을 도구 막대로 드래그한 다음 완료를 클릭하세요.",
            enable: "새로운 파일 활성화",
            extensionWarning: "Finder 확장 프로그램이 꺼져 있습니다.",
            create: "생성",
            cancel: "취소",
            error: "파일을 생성할 수 없음",
            text: "텍스트 문서",
            page: "Finder",
            customTitle: "사용자 설정 문서",
            addItem: "문서 추가",
            menuName: "메뉴 이름",
            fileName: "파일 이름",
            suffixLabel: "확장자",
            templateLabel: "템플릿",
            emptyTemplate: "빈 파일",
            defaultContent: "기본 내용",
            templateHelp: "64 MB 이하의 일반 파일을 선택하세요. 이 Mac에 비공개 복사본을 저장합니다. 템플릿이 없으면 빈 파일이 생성됩니다.",
            invalidItem: "메뉴 이름과 유효한 파일 이름 및 확장자를 입력하세요."
        ),
        "uk": .init(
            title: "Новий файл",
            description: "Створюйте документи з шаблонів у Finder, зокрема в iCloud Drive.",
            toolbarHint: "Шукайте «Новий файл» на панелі інструментів Finder або в меню » у вузькому вікні.",
            restoreToolbar: "Повернути кнопку на панель",
            restoreInstructions: "У Finder відкрийте «Перегляд» > «Настроїти панель інструментів». Перетягніть «Новий файл» на панель і натисніть «Готово».",
            enable: "Увімкнути створення файлів",
            extensionWarning: "Розширення Finder вимкнено.",
            create: "Створити",
            cancel: "Скасувати",
            error: "Не вдалося створити файл",
            text: "Текстовий документ",
            page: "Finder",
            customTitle: "Власні документи",
            addItem: "Додати документ",
            menuName: "Назва в меню",
            fileName: "Ім’я файлу",
            suffixLabel: "Розширення",
            templateLabel: "Шаблон",
            emptyTemplate: "Порожній файл",
            defaultContent: "Типовий вміст",
            templateHelp: "Виберіть звичайний файл розміром до 64 МБ. Приватна копія зберігається на цьому Mac. Без шаблону створюється порожній файл.",
            invalidItem: "Введіть назву в меню, допустиме ім’я файлу та розширення."
        ),
        "zh-Hans": .init(
            title: "新建文件",
            description: "在访达中使用模板创建文稿，也可在 iCloud 云盘中使用。",
            toolbarHint: "在访达工具栏中找到“新建文件”。如果窗口较窄，请打开 » 菜单。",
            restoreToolbar: "恢复工具栏按钮",
            restoreInstructions: "在访达中选取“显示”>“自定义工具栏”。将“新建文件”拖到工具栏，然后点按“完成”。",
            enable: "启用新建文件",
            extensionWarning: "访达扩展已关闭。",
            create: "创建",
            cancel: "取消",
            error: "无法新建文件",
            text: "文本文档",
            page: "访达",
            customTitle: "自定义文档",
            addItem: "添加文档",
            menuName: "菜单名称",
            fileName: "文件名",
            suffixLabel: "后缀名",
            templateLabel: "模板",
            emptyTemplate: "空白文件",
            defaultContent: "默认内容",
            templateHelp: "选择不超过 64 MB 的普通文件。模板副本保存在本机；不选择模板时创建空白文件。",
            invalidItem: "请输入菜单名称以及有效的文件名和后缀名。"
        ),
        "zh-TW": .init(
            title: "新增檔案",
            description: "在 Finder 中使用範本建立文件，也可在「iCloud 雲碟」中使用。",
            toolbarHint: "在 Finder 工具列中尋找「新增檔案」。若視窗較窄，請打開 » 選單。",
            restoreToolbar: "回復工具列按鈕",
            restoreInstructions: "在 Finder 中選擇「顯示方式」>「自訂工具列」。將「新增檔案」拖到工具列，然後按一下「完成」。",
            enable: "啟用新增檔案",
            extensionWarning: "Finder 延伸功能已關閉。",
            create: "建立",
            cancel: "取消",
            error: "無法建立檔案",
            text: "文字文件",
            page: "Finder",
            customTitle: "自訂文件",
            addItem: "新增文件",
            menuName: "選單名稱",
            fileName: "檔案名稱",
            suffixLabel: "副檔名",
            templateLabel: "範本",
            emptyTemplate: "空白檔案",
            defaultContent: "預設內容",
            templateHelp: "選擇不超過 64 MB 的一般檔案。範本副本儲存在此 Mac；未選擇範本時建立空白檔案。",
            invalidItem: "請輸入選單名稱及有效的檔案名稱與副檔名。"
        ),
        "zh-HK": .init(
            title: "新增檔案",
            description: "在 Finder 使用範本建立文件，也可在「iCloud 雲碟」使用。",
            toolbarHint: "在 Finder 工具列中尋找「新增檔案」。如視窗較窄，請打開 » 選單。",
            restoreToolbar: "還原工具列按鈕",
            restoreInstructions: "在 Finder 選擇「顯示方式」>「自訂工具列」。將「新增檔案」拖到工具列，然後按一下「完成」。",
            enable: "啟用新增檔案",
            extensionWarning: "Finder 延伸功能已關閉。",
            create: "建立",
            cancel: "取消",
            error: "無法建立檔案",
            text: "文字文件",
            page: "Finder",
            customTitle: "自訂文件",
            addItem: "新增文件",
            menuName: "選單名稱",
            fileName: "檔案名稱",
            suffixLabel: "副檔名",
            templateLabel: "範本",
            emptyTemplate: "空白檔案",
            defaultContent: "預設內容",
            templateHelp: "選擇不超過 64 MB 的一般檔案。範本副本儲存在此 Mac；未選擇範本時建立空白檔案。",
            invalidItem: "請輸入選單名稱及有效的檔案名稱與副檔名。"
        ),
    ]
}

struct FinderPathStrings {
    let title: String
    private let absolute, git, home, shell, fileURL: String

    private init(_ title: String, _ absolute: String, _ git: String, _ home: String, _ shell: String, _ fileURL: String) {
        self.title = title
        self.absolute = absolute
        self.git = git
        self.home = home
        self.shell = shell
        self.fileURL = fileURL
    }

    func label(for format: FinderPathFormat) -> String {
        switch format {
        case .absolute: return absolute
        case .git: return git
        case .home: return home
        case .shell: return shell
        case .fileURL: return fileURL
        }
    }

    static let supportedCodes = Set(table.keys)

    static func localized(_ code: String) -> Self {
        table[code] ?? table["en-US"]!
    }

    private static let table: [String: Self] = [
        "en-US": .init("Copy Path", "Absolute Path", "Relative to Git Root", "Relative to Home", "Shell-Quoted Path", "File URL"),
        "nl": .init("Kopieer pad", "Absoluut pad", "Relatief aan Git-hoofdmap", "Relatief aan thuismap", "Pad voor shell", "Bestands-URL"),
        "pt-BR": .init("Copiar caminho", "Caminho absoluto", "Relativo à raiz do Git", "Relativo à pasta pessoal", "Caminho entre aspas para o shell", "URL do arquivo"),
        "tr": .init("Yolu Kopyala", "Mutlak Yol", "Git Köküne Göre", "Ana Klasöre Göre", "Kabuk İçin Tırnaklı Yol", "Dosya URL’si"),
        "ru": .init("Скопировать путь", "Абсолютный путь", "От корня Git", "От домашней папки", "Путь в кавычках для терминала", "URL файла"),
        "es": .init("Copiar ruta", "Ruta absoluta", "Relativa a la raíz de Git", "Relativa a la carpeta de inicio", "Ruta entre comillas para Terminal", "URL del archivo"),
        "ca": .init("Copia el camí", "Camí absolut", "Relatiu a l’arrel de Git", "Relatiu a la carpeta d’inici", "Camí entre cometes per al Terminal", "URL del fitxer"),
        "sk": .init("Kopírovať cestu", "Absolútna cesta", "Od koreňa Git", "Od domovského priečinka", "Cesta v úvodzovkách pre terminál", "URL súboru"),
        "cs": .init("Kopírovat cestu", "Absolutní cesta", "Od kořene Gitu", "Od domovské složky", "Cesta v uvozovkách pro terminál", "URL souboru"),
        "de": .init("Pfad kopieren", "Absoluter Pfad", "Relativ zum Git-Stammverzeichnis", "Relativ zum Benutzerordner", "Pfad in Anführungszeichen für die Shell", "Datei-URL"),
        "fr": .init("Copier le chemin", "Chemin absolu", "Relatif à la racine Git", "Relatif au dossier de départ", "Chemin entre guillemets pour le terminal", "URL du fichier"),
        "it": .init("Copia percorso", "Percorso assoluto", "Relativo alla radice Git", "Relativo alla cartella Inizio", "Percorso tra virgolette per il terminale", "URL del file"),
        "ja": .init("パスをコピー", "絶対パス", "Git ルートからの相対パス", "ホームからの相対パス", "シェル用の引用符付きパス", "ファイル URL"),
        "ko": .init("경로 복사", "절대 경로", "Git 루트 기준 상대 경로", "홈 폴더 기준 상대 경로", "셸용 따옴표로 묶은 경로", "파일 URL"),
        "uk": .init("Скопіювати шлях", "Абсолютний шлях", "Від кореня Git", "Від домашньої теки", "Шлях у лапках для термінала", "URL файлу"),
        "zh-Hans": .init("复制路径", "绝对路径", "相对于 Git 根目录", "相对于个人目录", "带引号的 Shell 路径", "文件 URL"),
        "zh-TW": .init("拷貝路徑", "絕對路徑", "相對於 Git 根目錄", "相對於個人專屬目錄", "加上引號的 Shell 路徑", "檔案 URL"),
        "zh-HK": .init("複製路徑", "絕對路徑", "相對於 Git 根目錄", "相對於個人專屬目錄", "加上引號的 Shell 路徑", "檔案 URL")
    ]
}
