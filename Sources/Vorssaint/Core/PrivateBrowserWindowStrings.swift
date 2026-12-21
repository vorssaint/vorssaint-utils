// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct PrivateBrowserWindowStrings {
    let title: String
    let caption: String
    let showNormally: String
    let showIconOnly: String
    let hideCompletely: String
    let privateWindowTitle: String
    let permissionTitle: String
    let permissionCaption: String
    let grantAccess: String
    let openAutomationSettings: String
}

extension FeatureStrings {
    static func privateBrowserWindows(_ language: AppLanguage) -> PrivateBrowserWindowStrings {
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

extension PrivateBrowserWindowStrings {
    static let enUS = PrivateBrowserWindowStrings(
        title: "Private browsing windows",
        caption: "Choose how incognito and private windows from Chrome, Brave, Edge and Opera appear in the App Switcher and Dock Preview. Their windows are treated as private until detected, including when Automation access is denied.",
        showNormally: "Show normally",
        showIconOnly: "Show browser icon only",
        hideCompletely: "Hide completely",
        privateWindowTitle: "Private window",
        permissionTitle: "Automation access",
        permissionCaption: "Vorssaint needs macOS Automation access to tell normal and private windows apart in Chrome, Brave, Edge and Opera.",
        grantAccess: "Allow access…",
        openAutomationSettings: "Open Automation settings"
    )

    static let nl = PrivateBrowserWindowStrings(
        title: "Private browservensters",
        caption: "Kies hoe incognito- en privévensters van Chrome, Brave, Edge en Opera verschijnen in de app-wisselaar en Dock-voorvertoning. Hun vensters worden als privé behandeld tot ze zijn gedetecteerd, ook wanneer Automatisering-toegang is geweigerd.",
        showNormally: "Normaal tonen",
        showIconOnly: "Alleen browserpictogram tonen",
        hideCompletely: "Volledig verbergen",
        privateWindowTitle: "Privévenster",
        permissionTitle: "Automatisering-toegang",
        permissionCaption: "Vorssaint heeft toegang tot macOS-automatisering nodig om normale en privévensters in Chrome, Brave, Edge en Opera te onderscheiden.",
        grantAccess: "Toegang toestaan…",
        openAutomationSettings: "Automatiseringsinstellingen openen"
    )

    static let ptBR = PrivateBrowserWindowStrings(
        title: "Janelas de navegação privada",
        caption: "Escolha como janelas anônimas e privadas do Chrome, Brave, Edge e Opera aparecem no Alternador de Apps e na Prévia do Dock. Essas janelas são tratadas como privadas até serem detectadas, inclusive quando o acesso à Automação é negado.",
        showNormally: "Mostrar normalmente",
        showIconOnly: "Mostrar apenas o ícone do navegador",
        hideCompletely: "Ocultar completamente",
        privateWindowTitle: "Janela privada",
        permissionTitle: "Acesso à Automação",
        permissionCaption: "O Vorssaint precisa de acesso à Automação do macOS para distinguir janelas normais e privadas no Chrome, Brave, Edge e Opera.",
        grantAccess: "Permitir acesso…",
        openAutomationSettings: "Abrir ajustes de Automação"
    )

    static let tr = PrivateBrowserWindowStrings(
        title: "Gizli tarama pencereleri",
        caption: "Chrome, Brave, Edge ve Opera uygulamalarındaki gizli ve özel pencerelerin Uygulama Değiştirici ve Dock Önizlemesi’nde nasıl görüneceğini seçin. Bu pencereler algılanana kadar, Otomasyon erişimi reddedildiğinde bile özel sayılır.",
        showNormally: "Normal göster",
        showIconOnly: "Yalnızca tarayıcı simgesini göster",
        hideCompletely: "Tamamen gizle",
        privateWindowTitle: "Özel pencere",
        permissionTitle: "Otomasyon erişimi",
        permissionCaption: "Vorssaint’in Chrome, Brave, Edge ve Opera içindeki normal ve özel pencereleri ayırt etmesi için macOS Otomasyon erişimine ihtiyacı var.",
        grantAccess: "Erişime izin ver…",
        openAutomationSettings: "Otomasyon ayarlarını aç"
    )

    static let ru = PrivateBrowserWindowStrings(
        title: "Окна приватного просмотра",
        caption: "Выберите, как окна инкогнито и приватного просмотра в Chrome, Brave, Edge и Opera отображаются в переключателе приложений и предпросмотре Dock. Их окна считаются приватными до обнаружения, в том числе при запрете доступа к автоматизации.",
        showNormally: "Показывать обычно",
        showIconOnly: "Показывать только значок браузера",
        hideCompletely: "Полностью скрывать",
        privateWindowTitle: "Приватное окно",
        permissionTitle: "Доступ к автоматизации",
        permissionCaption: "Vorssaint нужен доступ к автоматизации macOS, чтобы отличать обычные и приватные окна в Chrome, Brave, Edge и Opera.",
        grantAccess: "Разрешить доступ…",
        openAutomationSettings: "Открыть настройки автоматизации"
    )

    static let es = PrivateBrowserWindowStrings(
        title: "Ventanas de navegación privada",
        caption: "Elige cómo se muestran las ventanas de incógnito y privadas de Chrome, Brave, Edge y Opera en el selector de apps y la vista previa del Dock. Sus ventanas se tratan como privadas hasta detectarlas, incluso cuando se deniega el acceso a Automatización.",
        showNormally: "Mostrar normalmente",
        showIconOnly: "Mostrar solo el icono del navegador",
        hideCompletely: "Ocultar por completo",
        privateWindowTitle: "Ventana privada",
        permissionTitle: "Acceso a Automatización",
        permissionCaption: "Vorssaint necesita acceso a Automatización de macOS para distinguir ventanas normales y privadas en Chrome, Brave, Edge y Opera.",
        grantAccess: "Permitir acceso…",
        openAutomationSettings: "Abrir ajustes de Automatización"
    )

    static let ca = PrivateBrowserWindowStrings(
        title: "Finestres de navegació privada",
        caption: "Tria com es mostren les finestres d’incògnit i privades del Chrome, el Brave, l’Edge i l’Opera al selector d’apps i a la previsualització del Dock. Les seves finestres es tracten com a privades fins que es detecten, fins i tot quan es denega l’accés a Automatització.",
        showNormally: "Mostra normalment",
        showIconOnly: "Mostra només la icona del navegador",
        hideCompletely: "Amaga-les del tot",
        privateWindowTitle: "Finestra privada",
        permissionTitle: "Accés a Automatització",
        permissionCaption: "Vorssaint necessita accés a Automatització del macOS per distingir les finestres normals de les privades al Chrome, el Brave, l’Edge i l’Opera.",
        grantAccess: "Permet l’accés…",
        openAutomationSettings: "Obre la configuració d’Automatització"
    )

    static let sk = PrivateBrowserWindowStrings(
        title: "Okná súkromného prehliadania",
        caption: "Vyberte, ako sa okná inkognito a súkromného prehliadania z Chrome, Brave, Edge a Opera zobrazujú v prepínači aplikácií a náhľade Docku. Ich okná sa považujú za súkromné, kým sa nezistia, aj keď je prístup k automatizácii zamietnutý.",
        showNormally: "Zobraziť normálne",
        showIconOnly: "Zobraziť iba ikonu prehliadača",
        hideCompletely: "Úplne skryť",
        privateWindowTitle: "Súkromné okno",
        permissionTitle: "Prístup k automatizácii",
        permissionCaption: "Vorssaint potrebuje prístup k automatizácii macOS, aby rozlíšil normálne a súkromné okná v Chrome, Brave, Edge a Opera.",
        grantAccess: "Povoliť prístup…",
        openAutomationSettings: "Otvoriť nastavenia automatizácie"
    )

    static let cs = PrivateBrowserWindowStrings(
        title: "Okna soukromého prohlížení",
        caption: "Zvolte, jak se okna inkognito a soukromého prohlížení z Chrome, Brave, Edge a Opera zobrazují v přepínači aplikací a náhledu Docku. Jejich okna se považují za soukromá, dokud nejsou zjištěna, i když je přístup k automatizaci zamítnut.",
        showNormally: "Zobrazit normálně",
        showIconOnly: "Zobrazit pouze ikonu prohlížeče",
        hideCompletely: "Úplně skrýt",
        privateWindowTitle: "Soukromé okno",
        permissionTitle: "Přístup k automatizaci",
        permissionCaption: "Vorssaint potřebuje přístup k automatizaci macOS, aby rozlišil běžná a soukromá okna v Chrome, Brave, Edge a Opera.",
        grantAccess: "Povolit přístup…",
        openAutomationSettings: "Otevřít nastavení automatizace"
    )

    static let de = PrivateBrowserWindowStrings(
        title: "Private Browserfenster",
        caption: "Wähle, wie Inkognito- und private Fenster von Chrome, Brave, Edge und Opera im App-Umschalter und in der Dock-Vorschau erscheinen. Ihre Fenster gelten bis zur Erkennung als privat, auch wenn der Automatisierungszugriff verweigert wurde.",
        showNormally: "Normal anzeigen",
        showIconOnly: "Nur Browsersymbol anzeigen",
        hideCompletely: "Vollständig ausblenden",
        privateWindowTitle: "Privates Fenster",
        permissionTitle: "Automatisierungszugriff",
        permissionCaption: "Vorssaint benötigt Zugriff auf die macOS-Automatisierung, um normale und private Fenster in Chrome, Brave, Edge und Opera zu unterscheiden.",
        grantAccess: "Zugriff erlauben…",
        openAutomationSettings: "Automatisierungseinstellungen öffnen"
    )

    static let fr = PrivateBrowserWindowStrings(
        title: "Fenêtres de navigation privée",
        caption: "Choisissez comment les fenêtres incognito et privées de Chrome, Brave, Edge et Opera apparaissent dans le sélecteur d’apps et l’aperçu du Dock. Leurs fenêtres sont traitées comme privées jusqu’à leur détection, même si l’accès à l’automatisation est refusé.",
        showNormally: "Afficher normalement",
        showIconOnly: "Afficher uniquement l’icône du navigateur",
        hideCompletely: "Masquer complètement",
        privateWindowTitle: "Fenêtre privée",
        permissionTitle: "Accès à l’automatisation",
        permissionCaption: "Vorssaint a besoin de l’accès à l’automatisation de macOS pour distinguer les fenêtres normales et privées dans Chrome, Brave, Edge et Opera.",
        grantAccess: "Autoriser l’accès…",
        openAutomationSettings: "Ouvrir les réglages d’automatisation"
    )

    static let it = PrivateBrowserWindowStrings(
        title: "Finestre di navigazione privata",
        caption: "Scegli come mostrare le finestre in incognito e private di Chrome, Brave, Edge e Opera nel selettore app e nell’anteprima del Dock. Le loro finestre sono trattate come private fino al rilevamento, anche quando l’accesso ad Automazione è negato.",
        showNormally: "Mostra normalmente",
        showIconOnly: "Mostra solo l’icona del browser",
        hideCompletely: "Nascondi completamente",
        privateWindowTitle: "Finestra privata",
        permissionTitle: "Accesso ad Automazione",
        permissionCaption: "Vorssaint ha bisogno dell’accesso ad Automazione di macOS per distinguere le finestre normali da quelle private in Chrome, Brave, Edge e Opera.",
        grantAccess: "Consenti accesso…",
        openAutomationSettings: "Apri impostazioni di Automazione"
    )

    static let ja = PrivateBrowserWindowStrings(
        title: "プライベートブラウジングのウインドウ",
        caption: "Chrome、Brave、Edge、Opera のシークレットおよびプライベートウインドウをアプリスイッチャーと Dock プレビューでどう表示するか選びます。自動化へのアクセスが拒否された場合も含め、検出されるまでプライベートとして扱われます。",
        showNormally: "通常どおり表示",
        showIconOnly: "ブラウザのアイコンのみ表示",
        hideCompletely: "完全に隠す",
        privateWindowTitle: "プライベートウインドウ",
        permissionTitle: "自動化へのアクセス",
        permissionCaption: "Chrome、Brave、Edge、Opera で通常のウインドウとプライベートウインドウを区別するには、macOS の自動化へのアクセスが必要です。",
        grantAccess: "アクセスを許可…",
        openAutomationSettings: "自動化の設定を開く"
    )

    static let ko = PrivateBrowserWindowStrings(
        title: "비공개 브라우징 윈도우",
        caption: "Chrome, Brave, Edge, Opera의 시크릿 및 비공개 윈도우가 앱 전환기와 Dock 미리보기에 표시되는 방식을 선택합니다. 자동화 접근이 거부된 경우를 포함해 감지될 때까지 해당 윈도우는 비공개로 처리됩니다.",
        showNormally: "평소처럼 표시",
        showIconOnly: "브라우저 아이콘만 표시",
        hideCompletely: "완전히 숨기기",
        privateWindowTitle: "비공개 윈도우",
        permissionTitle: "자동화 접근",
        permissionCaption: "Chrome, Brave, Edge, Opera에서 일반 윈도우와 비공개 윈도우를 구분하려면 macOS 자동화 접근 권한이 필요합니다.",
        grantAccess: "접근 허용…",
        openAutomationSettings: "자동화 설정 열기"
    )

    static let zhHans = PrivateBrowserWindowStrings(
        title: "隐私浏览窗口",
        caption: "选择 Chrome、Brave、Edge 和 Opera 的无痕及隐私窗口在 App 切换器和程序坞预览中的显示方式。在检测到之前（包括自动化访问被拒绝时），这些窗口都会按隐私窗口处理。",
        showNormally: "正常显示",
        showIconOnly: "仅显示浏览器图标",
        hideCompletely: "完全隐藏",
        privateWindowTitle: "隐私窗口",
        permissionTitle: "自动化访问",
        permissionCaption: "Vorssaint 需要 macOS 自动化访问权限，才能区分 Chrome、Brave、Edge 和 Opera 中的普通窗口与隐私窗口。",
        grantAccess: "允许访问…",
        openAutomationSettings: "打开自动化设置"
    )

    static let zhTW = PrivateBrowserWindowStrings(
        title: "私密瀏覽視窗",
        caption: "選擇 Chrome、Brave、Edge 和 Opera 的無痕及私密視窗在 App 切換器與 Dock 預覽中的顯示方式。在偵測到之前（包括自動化存取遭拒時），這些視窗都會視為私密視窗。",
        showNormally: "正常顯示",
        showIconOnly: "只顯示瀏覽器圖像",
        hideCompletely: "完全隱藏",
        privateWindowTitle: "私密視窗",
        permissionTitle: "自動化存取",
        permissionCaption: "Vorssaint 需要 macOS 自動化存取權限，才能區分 Chrome、Brave、Edge 和 Opera 中的一般視窗與私密視窗。",
        grantAccess: "允許存取…",
        openAutomationSettings: "開啟自動化設定"
    )

    static let zhHK = PrivateBrowserWindowStrings(
        title: "私密瀏覽視窗",
        caption: "選擇 Chrome、Brave、Edge 和 Opera 的無痕及私密視窗在 App 切換器與 Dock 預覽中的顯示方式。在偵測到之前（包括自動化存取遭拒時），這些視窗都會視為私密視窗。",
        showNormally: "正常顯示",
        showIconOnly: "只顯示瀏覽器圖像",
        hideCompletely: "完全隱藏",
        privateWindowTitle: "私密視窗",
        permissionTitle: "自動化存取",
        permissionCaption: "Vorssaint 需要 macOS 自動化存取權限，才能區分 Chrome、Brave、Edge 和 Opera 中的一般視窗與私密視窗。",
        grantAccess: "允許存取…",
        openAutomationSettings: "開啟自動化設定"
    )

    static let uk = PrivateBrowserWindowStrings(
        title: "Вікна приватного перегляду",
        caption: "Виберіть, як вікна інкогніто та приватного перегляду в Chrome, Brave, Edge і Opera показуються в перемикачі програм і попередньому перегляді Dock. Їхні вікна вважаються приватними до виявлення, зокрема коли доступ до автоматизації заборонено.",
        showNormally: "Показувати звичайно",
        showIconOnly: "Показувати лише значок браузера",
        hideCompletely: "Повністю приховувати",
        privateWindowTitle: "Приватне вікно",
        permissionTitle: "Доступ до автоматизації",
        permissionCaption: "Vorssaint потрібен доступ до автоматизації macOS, щоб розрізняти звичайні та приватні вікна в Chrome, Brave, Edge і Opera.",
        grantAccess: "Дозволити доступ…",
        openAutomationSettings: "Відкрити налаштування автоматизації"
    )
}
