// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Plain-language copy for the General page: one short line per control and
/// one per panel section, so the page explains itself without paragraphs.
struct GeneralSettingsStrings {
    let pageDescription: String
    let appearanceCaption: String
    let launchAtLoginCaption: String
    let liquidGlassCaption: String
    let liquidGlassOtherWindows: String
    let panelIntro: String
    let panelReorderHint: String
    let menuBarIconTitle: String
    let menuBarIconCaption: String
    let menuBarIconOther: String
    let menuBarIconOtherCaption: String
    let menuBarIconUnknown: String
    let menuBarIconReset: String
    let iconMissingTitle: String
    let iconMissingCaption: String
    let sectionKeepAwake: String
    let sectionDisplays: String
    let sectionMixer: String
    let sectionSystem: String
    let sectionNetwork: String
    let sectionDisks: String
    let sectionPower: String
    let sectionFanControl: String
    let sectionUtilities: String
    let sectionControls: String
    let sectionToggles: String
    let hideIndicatorTitle: String
    let hideIndicatorCaption: String
    let hideIndicatorGuidance: String
    let hideIndicatorUnavailable: String
    let hideIndicatorOpenSettings: String
}

extension FeatureStrings {
    static func generalSettings(_ language: AppLanguage) -> GeneralSettingsStrings {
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
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension GeneralSettingsStrings {
    static let uk = GeneralSettingsStrings(
        pageDescription: "Як запускається Vorssaint, який має вигляд і що показує панель на смузі меню.",
        appearanceCaption: "Стосується лише вікон і панелей Vorssaint, а не всього Mac.",
        launchAtLoginCaption: "Автоматично відкривається щоразу після запуску Mac.",
        liquidGlassCaption: "Прозорі панелі з ефектом скла.",
        liquidGlassOtherWindows: "Інші вікна й панелі",
        panelIntro: "Натисніть значок Vorssaint на смузі меню, щоб відкрити панель. Вкладки розташовані в такому порядку.",
        panelReorderHint: "Перетягуйте, щоб змінити порядок. Вимкніть те, що вам не потрібно.",
        menuBarIconTitle: "Значок на смузі меню",
        menuBarIconCaption: "Виберіть значок, який Vorssaint показує на смузі меню.",
        menuBarIconOther: "Інший символ",
        menuBarIconOtherCaption: "Введіть назву будь-якого символу SF Symbols. Залиште поле порожнім, щоб використовувати значок Vorssaint.",
        menuBarIconUnknown: "На цьому Mac немає символу з такою назвою.",
        menuBarIconReset: "Використовувати значок Vorssaint",
        iconMissingTitle: "Не можете знайти значок?",
        iconMissingCaption: "Переповнена смуга меню може його приховати, особливо на Mac із вирізом.",
        sectionKeepAwake: "Не дає Mac заснути стільки, скільки потрібно.",
        sectionDisplays: "Яскравість екранів.",
        sectionMixer: "Гучність кожної програми на окремому повзунку.",
        sectionSystem: "Процесор, графіка й пам’ять з першого погляду.",
        sectionNetwork: "Швидкість інтернету та програми, що ним користуються.",
        sectionDisks: "Вільне місце й активність дисків.",
        sectionPower: "Акумулятор, заряджання та споживання енергії.",
        sectionFanControl: "Швидкість вентиляторів і власна крива їхньої роботи.",
        sectionUtilities: "Знімки екрана, очищення, оновлення та інші інструменти.",
        sectionControls: "Перемикачі функцій миші, клавіатури й вікон.",
        sectionToggles: "Дії одним натисканням, як-от темний режим і вимкнення мікрофона.",
        hideIndicatorTitle: "Сховати індикатор System & App Protection Override",
        hideIndicatorCaption: "macOS показує цей індикатор безпеки, доки Vorssaint має доступ до спеціальних можливостей. Vorssaint може приховати його, не змінюючи ваш дозвіл. Вимкнено за замовчуванням.",
        hideIndicatorGuidance: "Індикатор приховано, доки Vorssaint має доступ до спеціальних можливостей. Вимкніть цей параметр, щоб знову його показувати.",
        hideIndicatorUnavailable: "Цей Mac не приховав індикатор. Відкрийте параметри System & App Protection Override, щоб керувати дозволом.",
        hideIndicatorOpenSettings: "Відкрити параметри System & App Protection Override"
    )

    static let enUS = GeneralSettingsStrings(
        pageDescription: "How Vorssaint starts, how it looks and what its menu bar panel shows.",
        appearanceCaption: "Applies to Vorssaint’s own windows and panels, not to the whole Mac.",
        launchAtLoginCaption: "Opens by itself every time you turn on your Mac.",
        liquidGlassCaption: "See-through, glass-like panels.",
        liquidGlassOtherWindows: "Other windows and panels",
        panelIntro: "Click Vorssaint’s icon in the menu bar to open the panel. Its tabs appear in this order.",
        panelReorderHint: "Drag to reorder. Switch off anything you don’t need.",
        menuBarIconTitle: "Menu bar icon",
        menuBarIconCaption: "Choose the icon Vorssaint shows in the menu bar.",
        menuBarIconOther: "Other symbol",
        menuBarIconOtherCaption: "Type the name of any SF Symbol. Leave it empty to use the Vorssaint icon.",
        menuBarIconUnknown: "This Mac has no symbol with that name.",
        menuBarIconReset: "Use the Vorssaint icon",
        iconMissingTitle: "Can’t find the icon?",
        iconMissingCaption: "A crowded menu bar can hide it, especially on Macs with a notch.",
        sectionKeepAwake: "Keeps your Mac awake for as long as you want.",
        sectionDisplays: "Brightness of your displays.",
        sectionMixer: "Volume of each app, one slider each.",
        sectionSystem: "Processor, graphics and memory at a glance.",
        sectionNetwork: "Internet speed and which apps are using it.",
        sectionDisks: "Free space and disk activity.",
        sectionPower: "Battery, charging and power use.",
        sectionFanControl: "Fan speeds and your own fan curve.",
        sectionUtilities: "Screenshots, cleaner, updates and other tools.",
        sectionControls: "Switches for mouse, keyboard and window features.",
        sectionToggles: "One-click actions like dark mode and muting the mic.",
        hideIndicatorTitle: "Hide the System & App Protection Override indicator",
        hideIndicatorCaption: "macOS draws this security indicator while Vorssaint has Accessibility access. Vorssaint can hide it without changing your permission. Off by default.",
        hideIndicatorGuidance: "The indicator is hidden while Vorssaint has Accessibility access. Turn this option off to show it again.",
        hideIndicatorUnavailable: "This Mac did not hide the indicator. Open System & App Protection Override settings to manage the permission.",
        hideIndicatorOpenSettings: "Open System & App Protection Override settings"
    )

    static let nl = GeneralSettingsStrings(
        pageDescription: "Hoe Vorssaint start, eruitziet en wat het menubalkpaneel toont.",
        appearanceCaption: "Geldt voor vensters en panelen van Vorssaint, niet voor de hele Mac.",
        launchAtLoginCaption: "Opent automatisch telkens wanneer je de Mac aanzet.",
        liquidGlassCaption: "Doorzichtige, glasachtige panelen.",
        liquidGlassOtherWindows: "Andere vensters en panelen",
        panelIntro: "Klik op het Vorssaint-symbool in de menubalk om het paneel te openen. De tabbladen staan in deze volgorde.",
        panelReorderHint: "Sleep om de volgorde te wijzigen. Schakel uit wat je niet nodig hebt.",
        menuBarIconTitle: "Menubalksymbool",
        menuBarIconCaption: "Kies het symbool van Vorssaint in de menubalk.",
        menuBarIconOther: "Ander symbool",
        menuBarIconOtherCaption: "Typ de naam van een SF Symbol. Laat dit leeg om het Vorssaint-symbool te gebruiken.",
        menuBarIconUnknown: "Deze Mac heeft geen symbool met die naam.",
        menuBarIconReset: "Gebruik het Vorssaint-symbool",
        iconMissingTitle: "Kun je het symbool niet vinden?",
        iconMissingCaption: "Een volle menubalk kan het verbergen, vooral op Macs met een inkeping.",
        sectionKeepAwake: "Houdt je Mac wakker zolang je wilt.",
        sectionDisplays: "Helderheid van je beeldschermen.",
        sectionMixer: "Volume per app, elk met een eigen schuifknop.",
        sectionSystem: "Processor, grafische processor en geheugen in één oogopslag.",
        sectionNetwork: "Internetsnelheid en welke apps het gebruiken.",
        sectionDisks: "Vrije ruimte en schijfactiviteit.",
        sectionPower: "Batterij, opladen en stroomverbruik.",
        sectionFanControl: "Ventilatorsnelheden en je eigen ventilatorcurve.",
        sectionUtilities: "Schermafbeeldingen, opruimen, updates en andere hulpmiddelen.",
        sectionControls: "Schakelaars voor muis-, toetsenbord- en vensterfuncties.",
        sectionToggles: "Acties met één klik, zoals donkere modus en microfoon uitschakelen.",
        hideIndicatorTitle: "Verberg de System & App Protection Override-indicator",
        hideIndicatorCaption: "macOS toont deze beveiligingsindicator zolang Vorssaint toegang heeft tot Toegankelijkheid. Vorssaint kan hem verbergen zonder je toestemming te wijzigen. Standaard uitgezet.",
        hideIndicatorGuidance: "De indicator is verborgen zolang Vorssaint toegang heeft tot Toegankelijkheid. Zet deze optie uit om hem weer te tonen.",
        hideIndicatorUnavailable: "Deze Mac heeft de indicator niet verborgen. Open de instellingen voor System & App Protection Override om de toestemming te beheren.",
        hideIndicatorOpenSettings: "Open de instellingen voor System & App Protection Override"
    )

    static let ptBR = GeneralSettingsStrings(
        pageDescription: "Como o Vorssaint inicia, como ele aparece e o que o painel da barra de menus mostra.",
        appearanceCaption: "Vale para as janelas e painéis do Vorssaint, não para o Mac inteiro.",
        launchAtLoginCaption: "Abre sozinho toda vez que você liga o Mac.",
        liquidGlassCaption: "Painéis translúcidos, com aparência de vidro.",
        liquidGlassOtherWindows: "Outras janelas e painéis",
        panelIntro: "Clique no ícone do Vorssaint na barra de menus para abrir o painel. As abas aparecem nesta ordem.",
        panelReorderHint: "Arraste para reordenar. Desligue o que você não precisa.",
        menuBarIconTitle: "Ícone da barra de menus",
        menuBarIconCaption: "Escolha o ícone que o Vorssaint mostra na barra de menus.",
        menuBarIconOther: "Outro símbolo",
        menuBarIconOtherCaption: "Digite o nome de qualquer SF Symbol. Deixe vazio para usar o ícone do Vorssaint.",
        menuBarIconUnknown: "Este Mac não tem um símbolo com esse nome.",
        menuBarIconReset: "Usar o ícone do Vorssaint",
        iconMissingTitle: "Não encontra o ícone?",
        iconMissingCaption: "Uma barra de menus cheia pode escondê-lo, principalmente em Macs com notch.",
        sectionKeepAwake: "Mantém o Mac acordado pelo tempo que você quiser.",
        sectionDisplays: "Brilho das suas telas.",
        sectionMixer: "Volume de cada app, um controle para cada um.",
        sectionSystem: "Processador, gráficos e memória num relance.",
        sectionNetwork: "Velocidade da internet e quais apps estão usando.",
        sectionDisks: "Espaço livre e atividade dos discos.",
        sectionPower: "Bateria, carregamento e consumo de energia.",
        sectionFanControl: "Velocidade das ventoinhas e sua própria curva.",
        sectionUtilities: "Capturas de tela, limpeza, atualizações e outras ferramentas.",
        sectionControls: "Chaves para recursos de mouse, teclado e janelas.",
        sectionToggles: "Ações de um clique, como modo escuro e silenciar o microfone.",
        hideIndicatorTitle: "Ocultar o indicador de System & App Protection Override",
        hideIndicatorCaption: "O macOS exibe esse indicador de segurança enquanto o Vorssaint tem acesso de Acessibilidade. O Vorssaint pode ocultá-lo sem alterar sua permissão. Desativado por padrão.",
        hideIndicatorGuidance: "O indicador fica oculto enquanto o Vorssaint tem acesso de Acessibilidade. Desative esta opção para mostrá-lo novamente.",
        hideIndicatorUnavailable: "Este Mac não ocultou o indicador. Abra os ajustes de System & App Protection Override para gerenciar a permissão.",
        hideIndicatorOpenSettings: "Abrir os ajustes de System & App Protection Override"
    )

    static let tr = GeneralSettingsStrings(
        pageDescription: "Vorssaint’in nasıl başladığı, nasıl göründüğü ve menü çubuğu panelinin neler gösterdiği.",
        appearanceCaption: "Yalnızca Vorssaint’in kendi pencereleri ve panelleri için geçerlidir, tüm Mac için değil.",
        launchAtLoginCaption: "Mac’i her açtığınızda kendiliğinden açılır.",
        liquidGlassCaption: "Cam görünümlü, yarı saydam paneller.",
        liquidGlassOtherWindows: "Diğer pencereler ve paneller",
        panelIntro: "Paneli açmak için menü çubuğundaki Vorssaint simgesine tıklayın. Sekmeler bu sırayla görünür.",
        panelReorderHint: "Sıralamak için sürükleyin. İhtiyaç duymadıklarınızı kapatın.",
        menuBarIconTitle: "Menü çubuğu simgesi",
        menuBarIconCaption: "Vorssaint’in menü çubuğunda gösterdiği simgeyi seçin.",
        menuBarIconOther: "Başka bir sembol",
        menuBarIconOtherCaption: "Herhangi bir SF Symbol adını yazın. Vorssaint simgesini kullanmak için boş bırakın.",
        menuBarIconUnknown: "Bu Mac’te bu adda bir sembol yok.",
        menuBarIconReset: "Vorssaint simgesini kullan",
        iconMissingTitle: "Simgeyi bulamıyor musunuz?",
        iconMissingCaption: "Dolu bir menü çubuğu simgeyi gizleyebilir; özellikle çentikli Mac’lerde.",
        sectionKeepAwake: "Mac’i istediğiniz süre boyunca uyanık tutar.",
        sectionDisplays: "Ekranlarınızın parlaklığı.",
        sectionMixer: "Her uygulamanın sesi, her biri için ayrı bir sürgü.",
        sectionSystem: "İşlemci, grafik ve bellek bir bakışta.",
        sectionNetwork: "İnternet hızı ve hangi uygulamaların kullandığı.",
        sectionDisks: "Boş alan ve disk etkinliği.",
        sectionPower: "Pil, şarj ve güç kullanımı.",
        sectionFanControl: "Fan hızları ve kendi fan eğriniz.",
        sectionUtilities: "Ekran görüntüleri, temizleyici, güncellemeler ve diğer araçlar.",
        sectionControls: "Fare, klavye ve pencere özellikleri için anahtarlar.",
        sectionToggles: "Karanlık mod ve mikrofonu sessize alma gibi tek tıklık eylemler.",
        hideIndicatorTitle: "System & App Protection Override göstergesini gizle",
        hideIndicatorCaption: "macOS, Vorssaint’in Erişilebilirlik erişimi varken bu güvenlik göstergesini gösterir. Vorssaint, izninizi değiştirmeden bunu gizleyebilir. Varsayılan olarak kapalıdır.",
        hideIndicatorGuidance: "Gösterge, Vorssaint’in Erişilebilirlik erişimi olduğu sürece gizlidir. Yeniden göstermek için bu seçeneği kapatın.",
        hideIndicatorUnavailable: "Bu Mac göstergeyi gizlemedi. İzni yönetmek için System & App Protection Override ayarlarını açın.",
        hideIndicatorOpenSettings: "System & App Protection Override ayarlarını aç"
    )

    static let ru = GeneralSettingsStrings(
        pageDescription: "Как Vorssaint запускается, как выглядит и что показывает панель в строке меню.",
        appearanceCaption: "Действует только на окна и панели Vorssaint, а не на весь Mac.",
        launchAtLoginCaption: "Открывается сам при каждом включении Mac.",
        liquidGlassCaption: "Полупрозрачные панели, похожие на стекло.",
        liquidGlassOtherWindows: "Другие окна и панели",
        panelIntro: "Нажмите значок Vorssaint в строке меню, чтобы открыть панель. Вкладки идут в этом порядке.",
        panelReorderHint: "Перетаскивайте, чтобы изменить порядок. Выключите то, что вам не нужно.",
        menuBarIconTitle: "Значок в строке меню",
        menuBarIconCaption: "Выберите значок, который Vorssaint показывает в строке меню.",
        menuBarIconOther: "Другой символ",
        menuBarIconOtherCaption: "Введите название любого символа SF Symbols. Оставьте поле пустым, чтобы использовать значок Vorssaint.",
        menuBarIconUnknown: "На этом Mac нет символа с таким названием.",
        menuBarIconReset: "Использовать значок Vorssaint",
        iconMissingTitle: "Не находите значок?",
        iconMissingCaption: "Переполненная строка меню может его скрыть, особенно на Mac с вырезом.",
        sectionKeepAwake: "Не даёт Mac уснуть столько, сколько вы захотите.",
        sectionDisplays: "Яркость ваших экранов.",
        sectionMixer: "Громкость каждого приложения, свой ползунок для каждого.",
        sectionSystem: "Процессор, графика и память с одного взгляда.",
        sectionNetwork: "Скорость интернета и какие приложения его используют.",
        sectionDisks: "Свободное место и активность дисков.",
        sectionPower: "Батарея, зарядка и энергопотребление.",
        sectionFanControl: "Скорость вентиляторов и ваша собственная кривая.",
        sectionUtilities: "Снимки экрана, очистка, обновления и другие инструменты.",
        sectionControls: "Переключатели для функций мыши, клавиатуры и окон.",
        sectionToggles: "Действия в одно нажатие, например тёмный режим и отключение микрофона.",
        hideIndicatorTitle: "Скрыть индикатор System & App Protection Override",
        hideIndicatorCaption: "macOS показывает этот индикатор безопасности, пока у Vorssaint есть доступ к специальным возможностям. Vorssaint может скрыть его, не меняя ваше разрешение. По умолчанию выключено.",
        hideIndicatorGuidance: "Индикатор скрыт, пока у Vorssaint есть доступ к специальным возможностям. Выключите этот параметр, чтобы снова его показывать.",
        hideIndicatorUnavailable: "Этот Mac не скрыл индикатор. Откройте настройки System & App Protection Override, чтобы управлять разрешением.",
        hideIndicatorOpenSettings: "Открыть настройки System & App Protection Override"
    )

    static let es = GeneralSettingsStrings(
        pageDescription: "Cómo se inicia Vorssaint, cómo se ve y qué muestra el panel de la barra de menús.",
        appearanceCaption: "Solo afecta a las ventanas y paneles de Vorssaint, no a todo el Mac.",
        launchAtLoginCaption: "Se abre solo cada vez que enciendes el Mac.",
        liquidGlassCaption: "Paneles translúcidos, con aspecto de cristal.",
        liquidGlassOtherWindows: "Otras ventanas y paneles",
        panelIntro: "Haz clic en el icono de Vorssaint en la barra de menús para abrir el panel. Sus pestañas aparecen en este orden.",
        panelReorderHint: "Arrastra para reordenar. Desactiva lo que no necesites.",
        menuBarIconTitle: "Icono de la barra de menús",
        menuBarIconCaption: "Elige el icono que Vorssaint muestra en la barra de menús.",
        menuBarIconOther: "Otro símbolo",
        menuBarIconOtherCaption: "Escribe el nombre de cualquier SF Symbol. Déjalo vacío para usar el icono de Vorssaint.",
        menuBarIconUnknown: "Este Mac no tiene ningún símbolo con ese nombre.",
        menuBarIconReset: "Usar el icono de Vorssaint",
        iconMissingTitle: "¿No encuentras el icono?",
        iconMissingCaption: "Una barra de menús llena puede ocultarlo, sobre todo en Macs con notch.",
        sectionKeepAwake: "Mantiene el Mac despierto todo el tiempo que quieras.",
        sectionDisplays: "Brillo de tus pantallas.",
        sectionMixer: "Volumen de cada app, con un control para cada una.",
        sectionSystem: "Procesador, gráficos y memoria de un vistazo.",
        sectionNetwork: "Velocidad de internet y qué apps la están usando.",
        sectionDisks: "Espacio libre y actividad de los discos.",
        sectionPower: "Batería, carga y consumo de energía.",
        sectionFanControl: "Velocidad de los ventiladores y tu propia curva.",
        sectionUtilities: "Capturas de pantalla, limpieza, actualizaciones y otras herramientas.",
        sectionControls: "Interruptores para funciones de ratón, teclado y ventanas.",
        sectionToggles: "Acciones de un clic, como el modo oscuro y silenciar el micrófono.",
        hideIndicatorTitle: "Ocultar el indicador de System & App Protection Override",
        hideIndicatorCaption: "macOS muestra este indicador de seguridad mientras Vorssaint tiene acceso de Accesibilidad. Vorssaint puede ocultarlo sin cambiar tu permiso. Desactivado por defecto.",
        hideIndicatorGuidance: "El indicador se oculta mientras Vorssaint tiene acceso de Accesibilidad. Desactiva esta opción para volver a mostrarlo.",
        hideIndicatorUnavailable: "Este Mac no ocultó el indicador. Abre los ajustes de System & App Protection Override para gestionar el permiso.",
        hideIndicatorOpenSettings: "Abrir los ajustes de System & App Protection Override"
    )

    static let ca = GeneralSettingsStrings(
        pageDescription: "Com s’inicia el Vorssaint, quin aspecte té i què mostra el tauler de la barra de menús.",
        appearanceCaption: "S’aplica a les finestres i els taulers del Vorssaint, no a tot el Mac.",
        launchAtLoginCaption: "S’obre sol cada vegada que engegues el Mac.",
        liquidGlassCaption: "Taulers translúcids, amb aspecte de vidre.",
        liquidGlassOtherWindows: "Altres finestres i taulers",
        panelIntro: "Fes clic a la icona del Vorssaint a la barra de menús per obrir el tauler. Les pestanyes apareixen en aquest ordre.",
        panelReorderHint: "Arrossega per reordenar. Desactiva el que no necessitis.",
        menuBarIconTitle: "Icona de la barra de menús",
        menuBarIconCaption: "Tria la icona que el Vorssaint mostra a la barra de menús.",
        menuBarIconOther: "Un altre símbol",
        menuBarIconOtherCaption: "Escriu el nom de qualsevol SF Symbol. Deixa-ho en blanc per fer servir la icona del Vorssaint.",
        menuBarIconUnknown: "Aquest Mac no té cap símbol amb aquest nom.",
        menuBarIconReset: "Utilitza la icona del Vorssaint",
        iconMissingTitle: "No trobes la icona?",
        // No Apple or TERMCAT form exists for the display cutout, and “osca” and “notch” both circulate. “Osca” is in Softcatalà’s dictionary and Viquipèdia, so this first mention gives both; “osca” elsewhere.
        iconMissingCaption: "Una barra de menús plena pot ocultar-la, sobretot als Mac amb osca (notch).",
        sectionKeepAwake: "Manté el Mac actiu tant de temps com vulguis.",
        sectionDisplays: "Brillantor de les pantalles.",
        sectionMixer: "Volum de cada app, amb un regulador per a cadascuna.",
        sectionSystem: "Processador, gràfics i memòria d’un cop d’ull.",
        sectionNetwork: "Velocitat d’internet i quines apps en fan ús.",
        sectionDisks: "Espai lliure i activitat dels discos.",
        sectionPower: "Bateria, càrrega i consum d’energia.",
        sectionFanControl: "Velocitat dels ventiladors i corba de ventilació pròpia.",
        sectionUtilities: "Captures de pantalla, netejador, actualitzacions i altres eines.",
        sectionControls: "Interruptors per a funcions del ratolí, el teclat i les finestres.",
        sectionToggles: "Accions d’un sol clic, com ara el mode fosc o silenciar el micròfon.",
        hideIndicatorTitle: "Amaga l’indicador de System & App Protection Override",
        hideIndicatorCaption: "macOS mostra aquest indicador de seguretat mentre el Vorssaint té accés d’Accessibilitat. El Vorssaint pot amagar-lo sense canviar el teu permís. Desactivat per defecte.",
        hideIndicatorGuidance: "L’indicador s’amaga mentre el Vorssaint té accés d’Accessibilitat. Desactiva aquesta opció per tornar-lo a mostrar.",
        hideIndicatorUnavailable: "Aquest Mac no ha amagat l’indicador. Obre els paràmetres de System & App Protection Override per gestionar el permís.",
        hideIndicatorOpenSettings: "Obrir els paràmetres de System & App Protection Override"
    )

    static let sk = GeneralSettingsStrings(
        pageDescription: "Ako sa Vorssaint spúšťa, ako vyzerá a čo zobrazuje jeho panel v lište.",
        appearanceCaption: "Platí len pre vlastné okná a panely Vorssaint, nie pre celý Mac.",
        launchAtLoginCaption: "Otvorí sa sám vždy, keď zapnete Mac.",
        liquidGlassCaption: "Priehľadné panely v štýle skla.",
        liquidGlassOtherWindows: "Ostatné okná a panely",
        panelIntro: "Kliknutím na ikonu Vorssaint v lište otvoríte panel. Jeho karty sa zobrazujú v tomto poradí.",
        panelReorderHint: "Presunutím zmeníte poradie. Vypnite čokoľvek, čo nepotrebujete.",
        menuBarIconTitle: "Ikona v lište s ponukami",
        menuBarIconCaption: "Vyberte ikonu, ktorú Vorssaint zobrazuje v lište s ponukami.",
        menuBarIconOther: "Iný symbol",
        menuBarIconOtherCaption: "Zadajte názov ľubovoľného symbolu SF Symbols. Ak chcete použiť ikonu Vorssaint, nechajte pole prázdne.",
        menuBarIconUnknown: "Tento Mac nemá symbol s týmto názvom.",
        menuBarIconReset: "Použiť ikonu Vorssaint",
        iconMissingTitle: "Nemôžete nájsť ikonu?",
        iconMissingCaption: "Preplnená lišta ju môže skryť, najmä na Macoch s výrezom.",
        sectionKeepAwake: "Udrží váš Mac prebudený tak dlho, ako chcete.",
        sectionDisplays: "Jas vašich obrazoviek.",
        sectionMixer: "Hlasitosť každej aplikácie, každá má vlastný posuvník.",
        sectionSystem: "Procesor, grafika a pamäť na jeden pohľad.",
        sectionNetwork: "Rýchlosť internetu a ktoré aplikácie ho využívajú.",
        sectionDisks: "Voľné miesto a aktivita disku.",
        sectionPower: "Batéria, nabíjanie a spotreba energie.",
        sectionFanControl: "Rýchlosť ventilátorov a vlastná krivka ventilátora.",
        sectionUtilities: "Snímky obrazovky, čistenie, aktualizácie a ďalšie nástroje.",
        sectionControls: "Prepínače pre funkcie myši, klávesnice a okien.",
        sectionToggles: "Akcie na jedno kliknutie, napríklad tmavý režim a stlmenie mikrofónu.",
        hideIndicatorTitle: "Skryť indikátor System & App Protection Override",
        hideIndicatorCaption: "macOS zobrazuje tento bezpečnostný indikátor, kým má Vorssaint prístup k dostupnosti. Vorssaint ho môže skryť bez zmeny vášho povolenia. Štandardne vypnuté.",
        hideIndicatorGuidance: "Indikátor je skrytý, kým má Vorssaint prístup k dostupnosti. Vypnite túto možnosť, ak ho chcete znova zobraziť.",
        hideIndicatorUnavailable: "Tento Mac indikátor neskryl. Otvorte nastavenia System & App Protection Override a spravujte povolenie.",
        hideIndicatorOpenSettings: "Otvoriť nastavenia System & App Protection Override"
    )

    static let cs = GeneralSettingsStrings(
        pageDescription: "Jak se Vorssaint spouští, jak vypadá a co zobrazuje jeho panel na liště.",
        appearanceCaption: "Platí jen pro vlastní okna a panely Vorssaint, ne pro celý Mac.",
        launchAtLoginCaption: "Otevře se sám pokaždé, když zapnete Mac.",
        liquidGlassCaption: "Průhledné panely ve stylu skla.",
        liquidGlassOtherWindows: "Ostatní okna a panely",
        panelIntro: "Kliknutím na ikonu Vorssaint na liště otevřete panel. Jeho karty se zobrazují v tomto pořadí.",
        panelReorderHint: "Přetažením změníte pořadí. Vypněte cokoli, co nepotřebujete.",
        menuBarIconTitle: "Ikona na řádku nabídek",
        menuBarIconCaption: "Vyberte ikonu, kterou Vorssaint zobrazuje na řádku nabídek.",
        menuBarIconOther: "Jiný symbol",
        menuBarIconOtherCaption: "Zadejte název libovolného symbolu SF Symbols. Pokud chcete použít ikonu Vorssaint, nechte pole prázdné.",
        menuBarIconUnknown: "Tento Mac nemá symbol s tímto názvem.",
        menuBarIconReset: "Použít ikonu Vorssaint",
        iconMissingTitle: "Nemůžete najít ikonu?",
        iconMissingCaption: "Přeplněný řádek nabídek ji může skrýt, zejména na Macích s výřezem.",
        sectionKeepAwake: "Udrží váš Mac probuzený tak dlouho, jak chcete.",
        sectionDisplays: "Jas vašich obrazovek.",
        sectionMixer: "Hlasitost každé aplikace, každá má vlastní posuvník.",
        sectionSystem: "Procesor, grafika a paměť na jeden pohled.",
        sectionNetwork: "Rychlost internetu a které aplikace ho využívají.",
        sectionDisks: "Volné místo a aktivita disku.",
        sectionPower: "Baterie, nabíjení a spotřeba energie.",
        sectionFanControl: "Rychlost ventilátorů a vlastní křivka ventilátoru.",
        sectionUtilities: "Snímky obrazovky, čištění, aktualizace a další nástroje.",
        sectionControls: "Přepínače pro funkce myši, klávesnice a oken.",
        sectionToggles: "Akce na jedno kliknutí, například tmavý režim a ztlumení mikrofonu.",
        hideIndicatorTitle: "Skrýt indikátor System & App Protection Override",
        hideIndicatorCaption: "macOS zobrazuje tento bezpečnostní indikátor, dokud má Vorssaint přístup k usnadnění přístupu. Vorssaint jej může skrýt bez změny vašeho oprávnění. Ve výchozím nastavení vypnuto.",
        hideIndicatorGuidance: "Indikátor je skrytý, dokud má Vorssaint přístup k usnadnění přístupu. Vypnutím této možnosti jej znovu zobrazíte.",
        hideIndicatorUnavailable: "Tento Mac indikátor neskryl. Otevřete nastavení System & App Protection Override pro správu oprávnění.",
        hideIndicatorOpenSettings: "Otevřít nastavení System & App Protection Override"
    )

    static let de = GeneralSettingsStrings(
        pageDescription: "Wie Vorssaint startet, wie es aussieht und was das Panel in der Menüleiste zeigt.",
        appearanceCaption: "Gilt nur für die Fenster und Panels von Vorssaint, nicht für den ganzen Mac.",
        launchAtLoginCaption: "Öffnet sich von selbst, sobald du den Mac einschaltest.",
        liquidGlassCaption: "Durchscheinende Panels wie aus Glas.",
        liquidGlassOtherWindows: "Andere Fenster und Panels",
        panelIntro: "Klicke auf das Vorssaint-Symbol in der Menüleiste, um das Panel zu öffnen. Die Tabs erscheinen in dieser Reihenfolge.",
        panelReorderHint: "Zum Umsortieren ziehen. Was du nicht brauchst, einfach ausschalten.",
        menuBarIconTitle: "Menüleistensymbol",
        menuBarIconCaption: "Wähle das Symbol, das Vorssaint in der Menüleiste zeigt.",
        menuBarIconOther: "Anderes Symbol",
        menuBarIconOtherCaption: "Gib den Namen eines beliebigen SF Symbols ein. Lass das Feld leer, um das Vorssaint-Symbol zu verwenden.",
        menuBarIconUnknown: "Auf diesem Mac gibt es kein Symbol mit diesem Namen.",
        menuBarIconReset: "Vorssaint-Symbol verwenden",
        iconMissingTitle: "Symbol nicht zu finden?",
        iconMissingCaption: "Eine volle Menüleiste kann es verbergen, vor allem bei Macs mit Notch.",
        sectionKeepAwake: "Hält den Mac so lange wach, wie du willst.",
        sectionDisplays: "Helligkeit deiner Bildschirme.",
        sectionMixer: "Lautstärke jeder App, mit einem eigenen Regler.",
        sectionSystem: "Prozessor, Grafik und Speicher auf einen Blick.",
        sectionNetwork: "Internetgeschwindigkeit und welche Apps sie nutzen.",
        sectionDisks: "Freier Speicherplatz und Festplattenaktivität.",
        sectionPower: "Batterie, Laden und Stromverbrauch.",
        sectionFanControl: "Lüfterdrehzahlen und deine eigene Lüfterkurve.",
        sectionUtilities: "Bildschirmfotos, Bereinigung, Updates und weitere Werkzeuge.",
        sectionControls: "Schalter für Maus-, Tastatur- und Fensterfunktionen.",
        sectionToggles: "Aktionen mit einem Klick, etwa Dunkelmodus und Mikrofon stummschalten.",
        hideIndicatorTitle: "Indikator für System & App Protection Override ausblenden",
        hideIndicatorCaption: "macOS zeigt diesen Sicherheitsindikator, solange Vorssaint Zugriff auf Bedienungshilfen hat. Vorssaint kann ihn ausblenden, ohne deine Berechtigung zu ändern. Standardmäßig deaktiviert.",
        hideIndicatorGuidance: "Der Indikator ist ausgeblendet, solange Vorssaint Zugriff auf Bedienungshilfen hat. Deaktiviere diese Option, um ihn wieder anzuzeigen.",
        hideIndicatorUnavailable: "Dieser Mac hat den Indikator nicht ausgeblendet. Öffne die Einstellungen für System & App Protection Override, um die Berechtigung zu verwalten.",
        hideIndicatorOpenSettings: "Einstellungen für System & App Protection Override öffnen"
    )

    static let fr = GeneralSettingsStrings(
        pageDescription: "Comment Vorssaint démarre, à quoi il ressemble et ce que montre le panneau de la barre des menus.",
        appearanceCaption: "Ne concerne que les fenêtres et panneaux de Vorssaint, pas tout le Mac.",
        launchAtLoginCaption: "S’ouvre tout seul à chaque démarrage du Mac.",
        liquidGlassCaption: "Panneaux translucides, à l’aspect de verre.",
        liquidGlassOtherWindows: "Autres fenêtres et panneaux",
        panelIntro: "Cliquez sur l’icône de Vorssaint dans la barre des menus pour ouvrir le panneau. Ses onglets apparaissent dans cet ordre.",
        panelReorderHint: "Glissez pour réordonner. Désactivez ce dont vous n’avez pas besoin.",
        menuBarIconTitle: "Icône de la barre des menus",
        menuBarIconCaption: "Choisissez l’icône que Vorssaint affiche dans la barre des menus.",
        menuBarIconOther: "Autre symbole",
        menuBarIconOtherCaption: "Saisissez le nom de n’importe quel SF Symbol. Laissez vide pour utiliser l’icône de Vorssaint.",
        menuBarIconUnknown: "Ce Mac n’a aucun symbole portant ce nom.",
        menuBarIconReset: "Utiliser l’icône de Vorssaint",
        iconMissingTitle: "Vous ne trouvez pas l’icône\u{00A0}?",
        iconMissingCaption: "Une barre des menus encombrée peut la masquer, surtout sur les Mac avec encoche.",
        sectionKeepAwake: "Garde le Mac éveillé aussi longtemps que vous voulez.",
        sectionDisplays: "Luminosité de vos écrans.",
        sectionMixer: "Volume de chaque app, avec un curseur pour chacune.",
        sectionSystem: "Processeur, graphismes et mémoire en un coup d’œil.",
        sectionNetwork: "Vitesse d’Internet et apps qui l’utilisent.",
        sectionDisks: "Espace libre et activité des disques.",
        sectionPower: "Batterie, charge et consommation d’énergie.",
        sectionFanControl: "Vitesse des ventilateurs et votre propre courbe.",
        sectionUtilities: "Captures d’écran, nettoyage, mises à jour et autres outils.",
        sectionControls: "Interrupteurs pour les fonctions de souris, clavier et fenêtres.",
        sectionToggles: "Actions en un clic, comme le mode sombre et la coupure du micro.",
        hideIndicatorTitle: "Masquer l’indicateur de System & App Protection Override",
        hideIndicatorCaption: "macOS affiche cet indicateur de sécurité pendant que Vorssaint dispose de l’accès aux fonctionnalités d’accessibilité. Vorssaint peut le masquer sans modifier votre autorisation. Désactivé par défaut.",
        hideIndicatorGuidance: "L’indicateur est masqué pendant que Vorssaint dispose de l’accès aux fonctionnalités d’accessibilité. Désactivez cette option pour le réafficher.",
        hideIndicatorUnavailable: "Ce Mac n’a pas masqué l’indicateur. Ouvrez les réglages de System & App Protection Override pour gérer l’autorisation.",
        hideIndicatorOpenSettings: "Ouvrir les réglages de System & App Protection Override"
    )

    static let it = GeneralSettingsStrings(
        pageDescription: "Come si avvia Vorssaint, che aspetto ha e cosa mostra il pannello nella barra dei menu.",
        appearanceCaption: "Vale solo per le finestre e i pannelli di Vorssaint, non per tutto il Mac.",
        launchAtLoginCaption: "Si apre da solo ogni volta che accendi il Mac.",
        liquidGlassCaption: "Pannelli traslucidi, con l’aspetto del vetro.",
        liquidGlassOtherWindows: "Altre finestre e pannelli",
        panelIntro: "Fai clic sull’icona di Vorssaint nella barra dei menu per aprire il pannello. Le sue schede compaiono in questo ordine.",
        panelReorderHint: "Trascina per riordinare. Disattiva ciò che non ti serve.",
        menuBarIconTitle: "Icona della barra dei menu",
        menuBarIconCaption: "Scegli l’icona che Vorssaint mostra nella barra dei menu.",
        menuBarIconOther: "Altro simbolo",
        menuBarIconOtherCaption: "Digita il nome di un qualsiasi SF Symbol. Lascia vuoto per usare l’icona di Vorssaint.",
        menuBarIconUnknown: "Questo Mac non ha nessun simbolo con questo nome.",
        menuBarIconReset: "Usa l’icona di Vorssaint",
        iconMissingTitle: "Non trovi l’icona?",
        iconMissingCaption: "Una barra dei menu affollata può nasconderla, soprattutto sui Mac con notch.",
        sectionKeepAwake: "Tiene il Mac sveglio per tutto il tempo che vuoi.",
        sectionDisplays: "Luminosità dei tuoi schermi.",
        sectionMixer: "Volume di ogni app, con un cursore per ciascuna.",
        sectionSystem: "Processore, grafica e memoria a colpo d’occhio.",
        sectionNetwork: "Velocità di Internet e quali app la stanno usando.",
        sectionDisks: "Spazio libero e attività dei dischi.",
        sectionPower: "Batteria, ricarica e consumo di energia.",
        sectionFanControl: "Velocità delle ventole e la tua curva personale.",
        sectionUtilities: "Istantanee, pulizia, aggiornamenti e altri strumenti.",
        sectionControls: "Interruttori per le funzioni di mouse, tastiera e finestre.",
        sectionToggles: "Azioni con un clic, come la modalità scura e il silenziamento del microfono.",
        hideIndicatorTitle: "Nascondi l’indicatore di System & App Protection Override",
        hideIndicatorCaption: "macOS mostra questo indicatore di sicurezza mentre Vorssaint ha accesso ad Accessibilità. Vorssaint può nasconderlo senza modificare il tuo permesso. Disattivata per impostazione predefinita.",
        hideIndicatorGuidance: "L’indicatore è nascosto mentre Vorssaint ha accesso ad Accessibilità. Disattiva questa opzione per mostrarlo di nuovo.",
        hideIndicatorUnavailable: "Questo Mac non ha nascosto l’indicatore. Apri le impostazioni di System & App Protection Override per gestire il permesso.",
        hideIndicatorOpenSettings: "Apri le impostazioni di System & App Protection Override"
    )

    static let ja = GeneralSettingsStrings(
        pageDescription: "Vorssaint の起動方法、外観、メニューバーのパネルに表示する内容。",
        appearanceCaption: "Vorssaint のウインドウとパネルにだけ適用され、Mac 全体には影響しません。",
        launchAtLoginCaption: "Mac の電源を入れるたびに自動で開きます。",
        liquidGlassCaption: "ガラスのように透ける半透明のパネル。",
        liquidGlassOtherWindows: "ほかのウインドウとパネル",
        panelIntro: "メニューバーの Vorssaint アイコンをクリックするとパネルが開きます。タブはこの順番で表示されます。",
        panelReorderHint: "ドラッグして並べ替え。不要なものはオフにします。",
        menuBarIconTitle: "メニューバーのアイコン",
        menuBarIconCaption: "Vorssaint がメニューバーに表示するアイコンを選びます。",
        menuBarIconOther: "ほかのシンボル",
        menuBarIconOtherCaption: "SF Symbols のシンボル名を入力します。空欄にすると Vorssaint のアイコンを使います。",
        menuBarIconUnknown: "この Mac にはその名前のシンボルがありません。",
        menuBarIconReset: "Vorssaint のアイコンを使用",
        iconMissingTitle: "アイコンが見つからない場合",
        iconMissingCaption: "メニューバーがいっぱいだと隠れることがあります。ノッチのある Mac では特によく起こります。",
        sectionKeepAwake: "好きな時間だけ Mac をスリープさせません。",
        sectionDisplays: "ディスプレイの明るさ。",
        sectionMixer: "アプリごとの音量。それぞれにスライダーがあります。",
        sectionSystem: "プロセッサ、グラフィックス、メモリをひと目で。",
        sectionNetwork: "インターネットの速度と、それを使っているアプリ。",
        sectionDisks: "空き容量とディスクのアクティビティ。",
        sectionPower: "バッテリー、充電、消費電力。",
        sectionFanControl: "ファンの回転数と自分で決めるファンカーブ。",
        sectionUtilities: "スクリーンショット、クリーナー、アップデートなどのツール。",
        sectionControls: "マウス、キーボード、ウインドウ機能のスイッチ。",
        sectionToggles: "ダークモードやマイクのミュートなど、ワンクリックの操作。",
        hideIndicatorTitle: "System & App Protection Override のインジケータを非表示にする",
        hideIndicatorCaption: "macOS は、Vorssaint がアクセシビリティへのアクセス権を持つ間、このセキュリティインジケータを表示します。Vorssaint は許可を変更せずに非表示にできます。初期設定ではオフです。",
        hideIndicatorGuidance: "Vorssaint がアクセシビリティへのアクセス権を持つ間、インジケータは非表示です。再び表示するにはこのオプションをオフにしてください。",
        hideIndicatorUnavailable: "この Mac はインジケータを非表示にしませんでした。許可を管理するには、System & App Protection Override の設定を開いてください。",
        hideIndicatorOpenSettings: "System & App Protection Override の設定を開く"
    )

    static let ko = GeneralSettingsStrings(
        pageDescription: "Vorssaint가 시작되는 방식, 모습, 그리고 메뉴 막대 패널에 표시되는 내용.",
        appearanceCaption: "Vorssaint의 윈도우와 패널에만 적용되며 Mac 전체에는 영향을 주지 않습니다.",
        launchAtLoginCaption: "Mac을 켤 때마다 자동으로 열립니다.",
        liquidGlassCaption: "유리처럼 비치는 반투명 패널.",
        liquidGlassOtherWindows: "다른 윈도우와 패널",
        panelIntro: "메뉴 막대의 Vorssaint 아이콘을 클릭하면 패널이 열립니다. 탭은 이 순서로 표시됩니다.",
        panelReorderHint: "드래그하여 순서를 바꾸고, 필요 없는 것은 끄세요.",
        menuBarIconTitle: "메뉴 막대 아이콘",
        menuBarIconCaption: "Vorssaint가 메뉴 막대에 표시할 아이콘을 선택하세요.",
        menuBarIconOther: "다른 심볼",
        menuBarIconOtherCaption: "SF Symbols의 심볼 이름을 입력하세요. 비워 두면 Vorssaint 아이콘을 사용합니다.",
        menuBarIconUnknown: "이 Mac에는 해당 이름의 심볼이 없습니다.",
        menuBarIconReset: "Vorssaint 아이콘 사용",
        iconMissingTitle: "아이콘이 보이지 않나요?",
        iconMissingCaption: "메뉴 막대가 가득 차면 숨겨질 수 있습니다. 노치가 있는 Mac에서 특히 흔합니다.",
        sectionKeepAwake: "원하는 시간만큼 Mac을 깨어 있게 합니다.",
        sectionDisplays: "화면의 밝기.",
        sectionMixer: "앱별 음량, 각각 슬라이더로 조절.",
        sectionSystem: "프로세서, 그래픽, 메모리를 한눈에.",
        sectionNetwork: "인터넷 속도와 이를 사용하는 앱.",
        sectionDisks: "남은 공간과 디스크 활동.",
        sectionPower: "배터리, 충전, 전력 사용량.",
        sectionFanControl: "팬 속도와 직접 만드는 팬 곡선.",
        sectionUtilities: "스크린샷, 클리너, 업데이트 및 기타 도구.",
        sectionControls: "마우스, 키보드, 윈도우 기능 스위치.",
        sectionToggles: "다크 모드, 마이크 음소거 같은 원클릭 동작.",
        hideIndicatorTitle: "System & App Protection Override 표시기 숨기기",
        hideIndicatorCaption: "macOS는 Vorssaint가 손쉬운 사용 접근 권한을 가진 동안 이 보안 표시기를 표시합니다. Vorssaint는 권한을 변경하지 않고 표시기를 숨길 수 있습니다. 기본적으로 꺼져 있습니다.",
        hideIndicatorGuidance: "Vorssaint가 손쉬운 사용 접근 권한을 가진 동안 표시기가 숨겨집니다. 다시 표시하려면 이 옵션을 끄십시오.",
        hideIndicatorUnavailable: "이 Mac은 표시기를 숨기지 않았습니다. 권한을 관리하려면 System & App Protection Override 설정을 여십시오.",
        hideIndicatorOpenSettings: "System & App Protection Override 설정 열기"
    )

    static let zhHans = GeneralSettingsStrings(
        pageDescription: "Vorssaint 的启动方式、外观，以及菜单栏面板显示的内容。",
        appearanceCaption: "仅影响 Vorssaint 自己的窗口和面板，不影响整台 Mac。",
        launchAtLoginCaption: "每次开机时自动打开。",
        liquidGlassCaption: "像玻璃一样通透的半透明面板。",
        liquidGlassOtherWindows: "其他窗口和面板",
        panelIntro: "点按菜单栏中的 Vorssaint 图标即可打开面板。标签页按此顺序显示。",
        panelReorderHint: "拖动可重新排序。不需要的关掉即可。",
        menuBarIconTitle: "菜单栏图标",
        menuBarIconCaption: "选择 Vorssaint 在菜单栏中显示的图标。",
        menuBarIconOther: "其他符号",
        menuBarIconOtherCaption: "输入任意 SF Symbol 的名称。留空则使用 Vorssaint 图标。",
        menuBarIconUnknown: "此 Mac 上没有该名称的符号。",
        menuBarIconReset: "使用 Vorssaint 图标",
        iconMissingTitle: "找不到图标？",
        iconMissingCaption: "菜单栏太满时图标可能被隐藏，带刘海的 Mac 上尤其常见。",
        sectionKeepAwake: "让 Mac 在你需要的时间内保持唤醒。",
        sectionDisplays: "显示器亮度。",
        sectionMixer: "每个 App 的音量，各有一个滑块。",
        sectionSystem: "处理器、图形和内存一目了然。",
        sectionNetwork: "网速以及正在使用网络的 App。",
        sectionDisks: "可用空间和磁盘活动。",
        sectionPower: "电池、充电和功耗。",
        sectionFanControl: "风扇转速和你自己的风扇曲线。",
        sectionUtilities: "截屏、清理、更新和其他工具。",
        sectionControls: "鼠标、键盘和窗口功能的开关。",
        sectionToggles: "深色模式、静音麦克风等一键操作。",
        hideIndicatorTitle: "隐藏 System & App Protection Override 指示器",
        hideIndicatorCaption: "当 Vorssaint 拥有辅助功能访问权限时，macOS 会显示此安全指示器。Vorssaint 可以在不更改权限的情况下隐藏它。默认关闭。",
        hideIndicatorGuidance: "当 Vorssaint 拥有辅助功能访问权限时，该指示器会隐藏。关闭此选项可重新显示。",
        hideIndicatorUnavailable: "此 Mac 未隐藏该指示器。打开 System & App Protection Override 设置以管理权限。",
        hideIndicatorOpenSettings: "打开 System & App Protection Override 设置"
    )

    static let zhTW = GeneralSettingsStrings(
        pageDescription: "Vorssaint 的啟動方式、外觀，以及選單列面板顯示的內容。",
        appearanceCaption: "僅影響 Vorssaint 自己的視窗和面板，不影響整台 Mac。",
        launchAtLoginCaption: "每次開機時自動開啟。",
        liquidGlassCaption: "像玻璃一樣通透的半透明面板。",
        liquidGlassOtherWindows: "其他視窗和面板",
        panelIntro: "按一下選單列中的 Vorssaint 圖示即可開啟面板。標籤頁會依此順序顯示。",
        panelReorderHint: "拖曳可重新排序。不需要的關掉即可。",
        menuBarIconTitle: "選單列圖示",
        menuBarIconCaption: "選擇 Vorssaint 在選單列中顯示的圖示。",
        menuBarIconOther: "其他符號",
        menuBarIconOtherCaption: "輸入任一 SF Symbol 的名稱。留空則使用 Vorssaint 圖示。",
        menuBarIconUnknown: "此 Mac 上沒有該名稱的符號。",
        menuBarIconReset: "使用 Vorssaint 圖示",
        iconMissingTitle: "找不到圖示？",
        iconMissingCaption: "選單列太滿時圖示可能被隱藏，有瀏海的 Mac 上尤其常見。",
        sectionKeepAwake: "讓 Mac 在你需要的時間內保持喚醒。",
        sectionDisplays: "顯示器亮度。",
        sectionMixer: "每個 App 的音量，各有一個滑桿。",
        sectionSystem: "處理器、圖形和記憶體一目了然。",
        sectionNetwork: "網路速度以及正在使用網路的 App。",
        sectionDisks: "可用空間和磁碟活動。",
        sectionPower: "電池、充電和耗電。",
        sectionFanControl: "風扇轉速和你自訂的風扇曲線。",
        sectionUtilities: "截圖、清理、更新和其他工具。",
        sectionControls: "滑鼠、鍵盤和視窗功能的開關。",
        sectionToggles: "深色模式、將麥克風靜音等一鍵操作。",
        hideIndicatorTitle: "隱藏 System & App Protection Override 指示器",
        hideIndicatorCaption: "當 Vorssaint 擁有輔助使用存取權時，macOS 會顯示此安全指示器。Vorssaint 可以在不變更權限的情況下隱藏它。預設為關閉。",
        hideIndicatorGuidance: "當 Vorssaint 擁有輔助使用存取權時，該指示器會隱藏。關閉此選項可重新顯示。",
        hideIndicatorUnavailable: "此 Mac 未隱藏該指示器。打開 System & App Protection Override 設定以管理權限。",
        hideIndicatorOpenSettings: "打開 System & App Protection Override 設定"
    )

    static let zhHK = GeneralSettingsStrings(
        pageDescription: "Vorssaint 的啟動方式、外觀，以及選單列面板顯示的內容。",
        appearanceCaption: "只影響 Vorssaint 自己的視窗和面板，不影響整部 Mac。",
        launchAtLoginCaption: "每次開機時自動開啟。",
        liquidGlassCaption: "像玻璃一樣通透的半透明面板。",
        liquidGlassOtherWindows: "其他視窗和面板",
        panelIntro: "按一下選單列中的 Vorssaint 圖示即可開啟面板。分頁會按此次序顯示。",
        panelReorderHint: "拖曳可重新排序。不需要的關掉即可。",
        menuBarIconTitle: "選單列圖示",
        menuBarIconCaption: "選擇 Vorssaint 在選單列中顯示的圖示。",
        menuBarIconOther: "其他符號",
        menuBarIconOtherCaption: "輸入任何 SF Symbol 的名稱。留空則使用 Vorssaint 圖示。",
        menuBarIconUnknown: "此 Mac 上沒有該名稱的符號。",
        menuBarIconReset: "使用 Vorssaint 圖示",
        iconMissingTitle: "找不到圖示？",
        iconMissingCaption: "選單列太滿時圖示可能被隱藏，有瀏海的 Mac 上尤其常見。",
        sectionKeepAwake: "讓 Mac 在你需要的時間內保持喚醒。",
        sectionDisplays: "顯示器亮度。",
        sectionMixer: "每個 App 的音量，各有一個滑桿。",
        sectionSystem: "處理器、圖像和記憶體一目了然。",
        sectionNetwork: "網絡速度以及正在使用網絡的 App。",
        sectionDisks: "可用空間和磁碟活動。",
        sectionPower: "電池、充電和耗電。",
        sectionFanControl: "風扇轉速和你自訂的風扇曲線。",
        sectionUtilities: "截圖、清理、更新和其他工具。",
        sectionControls: "滑鼠、鍵盤和視窗功能的開關。",
        sectionToggles: "深色模式、將麥克風靜音等一鍵操作。",
        hideIndicatorTitle: "隱藏 System & App Protection Override 指示器",
        hideIndicatorCaption: "當 Vorssaint 擁有輔助使用存取權時，macOS 會顯示此安全指示器。Vorssaint 可以在不變更權限的情況下隱藏它。預設為關閉。",
        hideIndicatorGuidance: "當 Vorssaint 擁有輔助使用存取權時，該指示器會隱藏。關閉此選項可重新顯示。",
        hideIndicatorUnavailable: "此 Mac 未隱藏該指示器。開啟 System & App Protection Override 設定以管理權限。",
        hideIndicatorOpenSettings: "開啟 System & App Protection Override 設定"
    )
}
