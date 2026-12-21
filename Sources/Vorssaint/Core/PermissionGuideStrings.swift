// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for the floating permission guide: the little card that walks the
/// person through System Settings and notices the grant by itself. Same
/// contract as the other FeatureStrings structs: memberwise init in
/// declaration order, one static per language, all in this file.
struct PermissionGuideStrings {
    let title: String
    let stepOpen: String
    let stepToggle: String
    let stepReturn: String
    let waiting: String
    let granted: String
    let closeHelp: String
    /// Shown once the wait has gone on a while: the usual cause is an entry
    /// left by an earlier copy of the app, which macOS shows as on but no
    /// longer honours.
    let staleHint: String
    let startOver: String
    let relaunch: String

    // The two privacy panes on macOS 27.3 can offer access by app or folder.
    let partial: String
    let privacy: String
    let appControlTitle: String
    let appControl: String
    let chooseApps: String
    let diskScan: String
    let diskFailure: String
    let diskHint: String
    let trashHint: String

    var appControlPath: String { "\(privacy) › \(appControl)" }
    var appControlInstructions: String { "\(appControlPath)\n\(chooseApps)" }
    func diskPath(_ hub: FeatureHubStrings) -> String { "\(privacy) › \(hub.permFullDisk)" }
    func diskInstructions(_ hub: FeatureHubStrings) -> String { "\(diskPath(hub))\n\(diskHint)" }
}

extension FeatureStrings {
    static func permissionGuide(_ language: AppLanguage) -> PermissionGuideStrings {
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

extension PermissionGuideStrings {
    /// Replaces the two steps that name the System Settings destination and
    /// action when macOS moved/renamed the permission. Other fields stay in
    /// the user's language.
    func applying(_ override: AccessibilityPermissionNaming.GuideOverride?) -> PermissionGuideStrings {
        guard let override else { return self }
        return PermissionGuideStrings(
            title: title,
            stepOpen: override.stepOpen,
            stepToggle: override.stepToggle,
            stepReturn: stepReturn,
            waiting: waiting,
            granted: granted,
            closeHelp: closeHelp,
            staleHint: staleHint,
            startOver: startOver,
            relaunch: relaunch,
            partial: partial,
            privacy: privacy,
            appControlTitle: appControlTitle,
            appControl: appControl,
            chooseApps: chooseApps,
            diskScan: diskScan,
            diskFailure: diskFailure,
            diskHint: diskHint,
            trashHint: trashHint
        )
    }

    /// The numbered steps shown on the card. Legacy systems keep the three
    /// localized steps; macOS 27.0–27.2 overrides only replace stepOpen and
    /// stepToggle, while 27.3+ keeps the localized steps unchanged.
    func steps(with override: AccessibilityPermissionNaming.GuideOverride?) -> [String] {
        guard let override else { return [stepOpen, stepToggle, stepReturn] }
        return [override.stepOpen, override.stepToggle, stepReturn]
    }

    static let ko = PermissionGuideStrings(
        title: "한 단계만 남았습니다",
        stepOpen: "macOS가 시스템 설정의 올바른 목록을 열었습니다.",
        stepToggle: "그 목록에서 Vorssaint를 켜세요.",
        stepReturn: "여기로 돌아오세요. 이 카드가 자동으로 확인합니다.",
        waiting: "권한을 기다리는 중…",
        granted: "권한이 허용되었습니다!",
        closeHelp: "닫기",
        staleHint: "목록에서 이미 켜져 있나요? 그 항목은 이전 앱 사본의 것입니다. 다시 시작하여 교체하세요.",
        startOver: "다시 시작",
        relaunch: "적용하려면 다시 실행",
        partial: "부분 접근",
        privacy: "개인정보 보호 및 보안",
        appControlTitle: "앱 제어",
        appControl: "시스템 및 앱 보호 기능 오버라이드",
        chooseApps: "+를 클릭해 Recently Requested에서 Vorssaint를 선택한 다음 Vorssaint가 제어할 앱을 선택하세요.",
        diskScan: "보호된 폴더도 검사할 수 있습니다.",
        diskFailure: "이 항목이 있는 폴더에 접근을 허용해야 할 수 있습니다.",
        diskHint: "Vorssaint가 없으면 +로 추가하세요. 가능하면 필요한 폴더만 선택하세요.",
        trashHint: "Finder에서 앱을 휴지통으로 옮기면 앱 제거기가 열립니다. 휴지통 접근 권한이 필요합니다."
    )
    static let uk = PermissionGuideStrings(
        title: "Залишився один крок",
        stepOpen: "macOS відкрила Системні параметри на потрібному списку.",
        stepToggle: "Увімкніть Vorssaint у тому списку.",
        stepReturn: "Поверніться. Ця картка помітить сама.",
        waiting: "Очікування дозволу…",
        granted: "Дозвіл надано!",
        closeHelp: "Закрити",
        staleHint: "Вже є в тому списку? Той запис належить попередній копії програми. Почніть заново, щоб замінити її.",
        startOver: "Почати заново",
        relaunch: "Перезапустити для застосування",
        partial: "Частковий доступ",
        privacy: "Приватність і безпека",
        appControlTitle: "Керування програмами",
        appControl: "Обхід захисту системи та програм",
        chooseApps: "Натисніть +, виберіть Vorssaint у Recently Requested, а потім виберіть програми, якими може керувати Vorssaint.",
        diskScan: "До перевірки можна додати захищені папки.",
        diskFailure: "Можливо, потрібно дозволити доступ до папок із цими об’єктами.",
        diskHint: "Якщо Vorssaint немає у списку, додайте його кнопкою «+». За можливості виберіть лише потрібні папки.",
        trashHint: "Відкриває деінсталятор, коли ви переміщуєте програму до Смітника у Finder. Потрібен доступ до Смітника."
    )
}

extension PermissionGuideStrings {
    static let enUS = PermissionGuideStrings(
        title: "One step left",
        stepOpen: "macOS opened System Settings on the right list.",
        stepToggle: "Turn Vorssaint on in that list.",
        stepReturn: "Come back. This card notices by itself.",
        waiting: "Waiting for the permission…",
        granted: "Permission granted!",
        closeHelp: "Close",
        staleHint: "Already on in that list? That entry belongs to an earlier copy of the app. Start over to replace it.",
        startOver: "Start over",
        relaunch: "Relaunch to apply",
        partial: "Partial access",
        privacy: "Privacy & Security",
        appControlTitle: "App control",
        appControl: "System & App Protection Override",
        chooseApps: "Click + and choose Vorssaint under Recently Requested, then choose the apps Vorssaint can control.",
        diskScan: "You can include protected folders in the scan.",
        diskFailure: "You may need to allow access to the folders containing these items.",
        diskHint: "If Vorssaint is missing, add it with +. When available, choose just the folders you need.",
        trashHint: "Opens the uninstaller when you move an app to the Trash in Finder. Requires access to the Trash."
    )

    static let nl = PermissionGuideStrings(
        title: "Nog één stap",
        stepOpen: "macOS heeft Systeeminstellingen bij de juiste lijst geopend.",
        stepToggle: "Schakel Vorssaint in die lijst in.",
        stepReturn: "Kom terug. Deze kaart merkt het vanzelf.",
        waiting: "Wachten op toestemming…",
        granted: "Toestemming verleend!",
        closeHelp: "Sluit",
        staleHint: "Staat Vorssaint al aan in die lijst? Die vermelding hoort bij een eerdere kopie van de app. Begin opnieuw om deze te vervangen.",
        startOver: "Begin opnieuw",
        relaunch: "Herstart om toe te passen",
        partial: "Gedeeltelijke toegang",
        privacy: "Privacy en beveiliging",
        appControlTitle: "Apps bedienen",
        appControl: "Opheffing systeem- en appbeveiliging",
        chooseApps: "Klik op + en kies Vorssaint onder Recently Requested, kies daarna welke apps Vorssaint mag bedienen.",
        diskScan: "Je kunt beveiligde mappen laten scannen.",
        diskFailure: "Mogelijk moet je toegang toestaan tot de mappen met deze onderdelen.",
        diskHint: "Ontbreekt Vorssaint? Voeg het toe met +. Kies zo mogelijk alleen de mappen die je nodig hebt.",
        trashHint: "Opent de appverwijderaar als je een app in de Finder naar de prullenmand verplaatst. Vereist toegang tot de prullenmand."
    )

    static let ptBR = PermissionGuideStrings(
        title: "Falta um passo",
        stepOpen: "O macOS abriu os Ajustes do Sistema na lista certa.",
        stepToggle: "Ligue o Vorssaint nessa lista.",
        stepReturn: "Volte para cá. Este cartão percebe sozinho.",
        waiting: "Esperando a permissão…",
        granted: "Permissão concedida!",
        closeHelp: "Fechar",
        staleHint: "Já está ativado nessa lista? Essa entrada pertence a uma cópia anterior do app. Recomece para substituí-la.",
        startOver: "Recomeçar",
        relaunch: "Reabrir para aplicar",
        partial: "Acesso parcial",
        privacy: "Privacidade e Segurança",
        appControlTitle: "Controle de apps",
        appControl: "Ignorar Proteção do Sistema e dos Apps",
        chooseApps: "Clique em + e escolha o Vorssaint em Recently Requested; depois escolha quais apps o Vorssaint pode controlar.",
        diskScan: "Você pode incluir pastas protegidas na análise.",
        diskFailure: "Pode ser necessário autorizar o acesso às pastas desses itens.",
        diskHint: "Se o Vorssaint não aparecer, adicione-o com +. Se houver essa opção, escolha só as pastas necessárias.",
        trashHint: "Abre o Desinstalador quando você move um app para a Lixeira no Finder. Precisa de acesso à Lixeira."
    )

    static let tr = PermissionGuideStrings(
        title: "Bir adım kaldı",
        stepOpen: "macOS, Sistem Ayarları’nı doğru listede açtı.",
        stepToggle: "O listede Vorssaint’i açın.",
        stepReturn: "Buraya dönün. Bu kart kendiliğinden fark eder.",
        waiting: "İzin bekleniyor…",
        granted: "İzin verildi!",
        closeHelp: "Kapat",
        staleHint: "Bu listede zaten açık mı? O kayıt uygulamanın önceki bir kopyasına ait. Değiştirmek için baştan başlayın.",
        startOver: "Baştan başla",
        relaunch: "Uygulamak için yeniden başlat",
        partial: "Kısmi erişim",
        privacy: "Gizlilik ve Güvenlik",
        appControlTitle: "Uygulama denetimi",
        appControl: "Sistem ve Uygulama Korumasını Geçersiz Kılma",
        chooseApps: "+ düğmesine tıklayıp Recently Requested altından Vorssaint’i seçin, ardından Vorssaint’in denetleyebileceği uygulamaları seçin.",
        diskScan: "Korumalı klasörleri taramaya ekleyebilirsiniz.",
        diskFailure: "Bu öğelerin bulunduğu klasörlere erişime izin vermeniz gerekebilir.",
        diskHint: "Vorssaint listede yoksa + ile ekleyin. Mümkünse yalnızca gereken klasörleri seçin.",
        trashHint: "Finder’da bir uygulamayı Çöp Sepeti’ne taşıdığınızda kaldırıcıyı açar. Çöp Sepeti’ne erişim gerekir."
    )

    static let ru = PermissionGuideStrings(
        title: "Остался один шаг",
        stepOpen: "macOS открыл Системные настройки на нужном списке.",
        stepToggle: "Включите Vorssaint в этом списке.",
        stepReturn: "Вернитесь сюда. Карточка заметит сама.",
        waiting: "Ожидание разрешения…",
        granted: "Разрешение получено!",
        closeHelp: "Закрыть",
        staleHint: "Уже включено в этом списке? Эта запись относится к прежней копии приложения. Начните заново, чтобы заменить её.",
        startOver: "Начать заново",
        relaunch: "Перезапустить для применения",
        partial: "Частичный доступ",
        privacy: "Конфиденциальность и безопасность",
        appControlTitle: "Управление приложениями",
        appControl: "Обход защиты системы и приложений",
        chooseApps: "Нажмите +, выберите Vorssaint в разделе Recently Requested, затем выберите приложения, которыми может управлять Vorssaint.",
        diskScan: "В поиск можно включить защищённые папки.",
        diskFailure: "Может потребоваться разрешить доступ к папкам с этими объектами.",
        diskHint: "Если Vorssaint нет в списке, добавьте его кнопкой «+». По возможности выберите только нужные папки.",
        trashHint: "Открывает деинсталлятор при перемещении приложения в Корзину в Finder. Нужен доступ к Корзине."
    )

    static let es = PermissionGuideStrings(
        title: "Falta un paso",
        stepOpen: "macOS abrió los Ajustes del Sistema en la lista correcta.",
        stepToggle: "Activa Vorssaint en esa lista.",
        stepReturn: "Vuelve aquí. Esta tarjeta lo nota sola.",
        waiting: "Esperando el permiso…",
        granted: "¡Permiso concedido!",
        closeHelp: "Cerrar",
        staleHint: "¿Ya está activado en esa lista? Esa entrada pertenece a una copia anterior de la app. Empieza de nuevo para reemplazarla.",
        startOver: "Empezar de nuevo",
        relaunch: "Reabrir para aplicar",
        partial: "Acceso parcial",
        privacy: "Privacidad y seguridad",
        appControlTitle: "Control de apps",
        appControl: "Anulación de las protecciones del sistema y las apps",
        chooseApps: "Haz clic en +, elige Vorssaint en Recently Requested y luego elige las apps que puede controlar Vorssaint.",
        diskScan: "Puedes incluir carpetas protegidas en el análisis.",
        diskFailure: "Es posible que debas permitir el acceso a las carpetas que contienen estos ítems.",
        diskHint: "Si Vorssaint no aparece, añádelo con +. Si es posible, elige solo las carpetas necesarias.",
        trashHint: "Abre el desinstalador cuando mueves una app a la papelera en el Finder. Requiere acceso a la papelera."
    )

    static let ca = PermissionGuideStrings(
        title: "Queda un pas",
        stepOpen: "El macOS ha obert l’app Configuració del Sistema a la llista correcta.",
        stepToggle: "Activa el Vorssaint en aquesta llista.",
        stepReturn: "Torna aquí. Aquesta targeta ho detecta automàticament.",
        waiting: "S’està esperant el permís…",
        granted: "Permís concedit!",
        closeHelp: "Tanca",
        staleHint: "Ja està activat en aquesta llista? Aquesta entrada és d’una còpia anterior de l’app. Torna a començar per substituir-la.",
        startOver: "Torna a començar",
        relaunch: "Torna a obrir per aplicar-ho",
        partial: "Accés parcial",
        privacy: "Privacitat i seguretat",
        appControlTitle: "Control d’apps",
        appControl: "Omissió de les proteccions del sistema i de les apps",
        chooseApps: "Fes clic a +, tria Vorssaint a Recently Requested i després tria quines apps pot controlar Vorssaint.",
        diskScan: "Pots incloure carpetes protegides a l’anàlisi.",
        diskFailure: "Potser has de permetre l’accés a les carpetes que contenen aquests ítems.",
        diskHint: "Si el Vorssaint no hi apareix, afegeix-lo amb +. Si és possible, tria només les carpetes necessàries.",
        trashHint: "Obre el desinstal·lador quan trasllades una app a la paperera al Finder. Cal accés a la paperera."
    )

    static let sk = PermissionGuideStrings(
        title: "Ostáva jeden krok",
        stepOpen: "macOS otvoril Systémové nastavenia na správnom zozname.",
        stepToggle: "V tomto zozname zapnite Vorssaint.",
        stepReturn: "Vráťte sa sem. Táto karta si to všimne sama.",
        waiting: "Čaká sa na povolenie…",
        granted: "Povolenie udelené!",
        closeHelp: "Zavrieť",
        staleHint: "Je to v zozname už zapnuté? Táto položka patrí staršej kópii aplikácie. Začnite znova, aby ste ju nahradili.",
        startOver: "Začať znova",
        relaunch: "Reštartovať na použitie",
        partial: "Čiastočný prístup",
        privacy: "Súkromie a bezpečnosť",
        appControlTitle: "Ovládanie apiek",
        appControl: "Obchádzanie ochrany systému a apiek",
        chooseApps: "Kliknite na +, vyberte Vorssaint v Recently Requested a potom vyberte apky, ktoré môže Vorssaint ovládať.",
        diskScan: "Do kontroly môžete zahrnúť chránené priečinky.",
        diskFailure: "Možno budete musieť povoliť prístup k priečinkom s týmito položkami.",
        diskHint: "Ak Vorssaint chýba, pridajte ho tlačidlom +. Ak je to možné, vyberte len potrebné priečinky.",
        trashHint: "Pri presunutí apky do Koša vo Finderi otvorí nástroj na odinštalovanie. Vyžaduje prístup ku Košu."
    )

    static let cs = PermissionGuideStrings(
        title: "Zbývá jeden krok",
        stepOpen: "macOS otevřel Nastavení systému na správném seznamu.",
        stepToggle: "V tomto seznamu zapněte Vorssaint.",
        stepReturn: "Vraťte se sem. Tato karta si toho všimne sama.",
        waiting: "Čeká se na oprávnění…",
        granted: "Oprávnění uděleno!",
        closeHelp: "Zavřít",
        staleHint: "Je to v seznamu už zapnuté? Tato položka patří starší kopii aplikace. Začněte znovu, abyste ji nahradili.",
        startOver: "Začít znovu",
        relaunch: "Restartovat pro použití",
        partial: "Částečný přístup",
        privacy: "Soukromí a zabezpečení",
        appControlTitle: "Ovládání aplikací",
        appControl: "Obcházení ochrany systému a aplikací",
        chooseApps: "Klikněte na +, vyberte Vorssaint v Recently Requested a poté vyberte aplikace, které může Vorssaint ovládat.",
        diskScan: "Do kontroly můžete zahrnout chráněné složky.",
        diskFailure: "Možná budete muset povolit přístup ke složkám s těmito položkami.",
        diskHint: "Pokud Vorssaint chybí, přidejte ho tlačítkem +. Pokud to jde, vyberte jen potřebné složky.",
        trashHint: "Při přesunutí aplikace do koše ve Finderu otevře odinstalátor. Vyžaduje přístup ke koši."
    )

    static let de = PermissionGuideStrings(
        title: "Ein Schritt fehlt",
        stepOpen: "macOS hat die Systemeinstellungen mit der richtigen Liste geöffnet.",
        stepToggle: "Schalte Vorssaint in dieser Liste ein.",
        stepReturn: "Komm zurück. Diese Karte merkt es von selbst.",
        waiting: "Warten auf die Berechtigung…",
        granted: "Berechtigung erteilt!",
        closeHelp: "Schließen",
        staleHint: "In der Liste schon eingeschaltet? Dieser Eintrag gehört zu einer früheren Kopie der App. Neu beginnen, um ihn zu ersetzen.",
        startOver: "Neu beginnen",
        relaunch: "Zum Übernehmen neu starten",
        partial: "Teilzugriff",
        privacy: "Datenschutz & Sicherheit",
        appControlTitle: "App-Steuerung",
        appControl: "Umgehen von Schutzfunktionen für System und Apps",
        chooseApps: "Klicke auf +, wähle Vorssaint unter Recently Requested und dann die Apps, die Vorssaint steuern darf.",
        diskScan: "Du kannst geschützte Ordner in den Scan einbeziehen.",
        diskFailure: "Eventuell musst du den Zugriff auf die Ordner mit diesen Objekten erlauben.",
        diskHint: "Falls Vorssaint fehlt, füge es mit + hinzu. Wähle nach Möglichkeit nur die benötigten Ordner aus.",
        trashHint: "Öffnet den Deinstallierer, wenn du eine App im Finder in den Papierkorb bewegst. Erfordert Zugriff auf den Papierkorb."
    )

    static let fr = PermissionGuideStrings(
        title: "Plus qu’une étape",
        stepOpen: "macOS a ouvert les Réglages Système sur la bonne liste.",
        stepToggle: "Activez Vorssaint dans cette liste.",
        stepReturn: "Revenez ici. Cette carte le remarque toute seule.",
        waiting: "En attente de l’autorisation…",
        granted: "Autorisation accordée\u{00A0}!",
        closeHelp: "Fermer",
        staleHint: "Déjà activé dans cette liste\u{00A0}? Cette entrée appartient à une copie précédente de l’app. Recommencez pour la remplacer.",
        startOver: "Recommencer",
        relaunch: "Relancer pour appliquer",
        partial: "Accès partiel",
        privacy: "Confidentialité et sécurité",
        appControlTitle: "Contrôle des apps",
        appControl: "Ignorer les protections du système et des apps",
        chooseApps: "Cliquez sur +, choisissez Vorssaint dans Recently Requested, puis choisissez les apps que Vorssaint peut contrôler.",
        diskScan: "Vous pouvez inclure les dossiers protégés dans l’analyse.",
        diskFailure: "Vous devrez peut-être autoriser l’accès aux dossiers contenant ces éléments.",
        diskHint: "Si Vorssaint est absent, ajoutez-le avec +. Si possible, choisissez uniquement les dossiers nécessaires.",
        trashHint: "Ouvre le désinstalleur quand vous placez une app dans la corbeille du Finder. Nécessite l’accès à la corbeille."
    )

    static let it = PermissionGuideStrings(
        title: "Manca un passo",
        stepOpen: "macOS ha aperto le Impostazioni di Sistema sull’elenco giusto.",
        stepToggle: "Attiva Vorssaint in quell’elenco.",
        stepReturn: "Torna qui. Questa scheda se ne accorge da sola.",
        waiting: "In attesa del permesso…",
        granted: "Permesso concesso!",
        closeHelp: "Chiudi",
        staleHint: "Già attivo in quell’elenco? Quella voce appartiene a una copia precedente dell’app. Ricomincia per sostituirla.",
        startOver: "Ricomincia",
        relaunch: "Riavvia per applicare",
        partial: "Accesso parziale",
        privacy: "Privacy e sicurezza",
        appControlTitle: "Controllo delle app",
        appControl: "Ignora protezioni di sistema e app",
        chooseApps: "Fai clic su +, scegli Vorssaint in Recently Requested, poi scegli le app che Vorssaint può controllare.",
        diskScan: "Puoi includere le cartelle protette nella scansione.",
        diskFailure: "Potrebbe essere necessario autorizzare l’accesso alle cartelle che contengono questi elementi.",
        diskHint: "Se Vorssaint non compare, aggiungilo con +. Se possibile, scegli solo le cartelle necessarie.",
        trashHint: "Apre lo strumento di disinstallazione quando sposti un’app nel Cestino dal Finder. Richiede l’accesso al Cestino."
    )

    static let ja = PermissionGuideStrings(
        title: "あと一歩",
        stepOpen: "macOSがシステム設定の該当リストを開きました。",
        stepToggle: "そのリストでVorssaintをオンにしてください。",
        stepReturn: "ここに戻ってください。このカードが自動で気づきます。",
        waiting: "許可を待っています…",
        granted: "許可されました！",
        closeHelp: "閉じる",
        staleHint: "リストではすでにオンになっていますか？その項目は以前のコピーのものです。やり直して置き換えてください。",
        startOver: "やり直す",
        relaunch: "再起動して適用",
        partial: "一部のアクセス",
        privacy: "プライバシーとセキュリティ",
        appControlTitle: "アプリの制御",
        appControl: "システムとアプリの保護の上書き",
        chooseApps: "「+」をクリックし、Recently RequestedからVorssaintを選んでから、Vorssaintによる操作を許可するアプリを選択してください。",
        diskScan: "保護されたフォルダもスキャンできます。",
        diskFailure: "これらの項目を含むフォルダへのアクセス許可が必要な場合があります。",
        diskHint: "Vorssaintが表示されない場合は「+」で追加してください。選択できる場合は、必要なフォルダだけを選んでください。",
        trashHint: "Finderでアプリをゴミ箱に移動するとアンインストーラを開きます。ゴミ箱へのアクセスが必要です。"
    )

    static let zhHans = PermissionGuideStrings(
        title: "还差一步",
        stepOpen: "macOS 已打开系统设置的对应列表。",
        stepToggle: "在列表中开启 Vorssaint。",
        stepReturn: "回到这里，本卡片会自动察觉。",
        waiting: "正在等待权限…",
        granted: "权限已授予！",
        closeHelp: "关闭",
        staleHint: "列表里已经打开了？那条记录属于此 App 的早期副本。重新开始以替换它。",
        startOver: "重新开始",
        relaunch: "重新启动以生效",
        partial: "部分访问权限",
        privacy: "隐私与安全",
        appControlTitle: "控制 App",
        appControl: "系统与App保护覆盖",
        chooseApps: "点按 + 并在 Recently Requested 中选择 Vorssaint，然后选择允许 Vorssaint 控制的 App。",
        diskScan: "你可以在扫描中包含受保护的文件夹。",
        diskFailure: "你可能需要允许访问这些项目所在的文件夹。",
        diskHint: "如果列表中没有 Vorssaint，请点按“+”添加。如果可以选择文件夹，请仅选择所需的文件夹。",
        trashHint: "在访达中将 App 移到废纸篓时打开卸载器。需要废纸篓访问权限。"
    )

    static let zhTW = PermissionGuideStrings(
        title: "只差一步",
        stepOpen: "macOS 已開啟系統設定的對應清單。",
        stepToggle: "在清單中開啟 Vorssaint。",
        stepReturn: "回到這裡，本卡片會自動察覺。",
        waiting: "正在等待權限…",
        granted: "已授予權限！",
        closeHelp: "關閉",
        staleHint: "清單裡已經開啟了？那筆項目屬於此 App 的早期副本。重新開始以取代它。",
        startOver: "重新開始",
        relaunch: "重新啟動以套用",
        partial: "部分取用權限",
        privacy: "隱私權與安全性",
        appControlTitle: "控制 App",
        appControl: "覆蓋系統與App防護",
        chooseApps: "按一下 + 並在 Recently Requested 中選擇 Vorssaint，然後選擇允許 Vorssaint 控制的 App。",
        diskScan: "你可以將受保護的檔案夾納入掃描。",
        diskFailure: "你可能需要允許取用這些項目所在的檔案夾。",
        diskHint: "如果列表中沒有 Vorssaint，請按一下「+」來加入。若可選擇檔案夾，請只選擇所需的檔案夾。",
        trashHint: "在 Finder 中將 App 移到垃圾桶時開啟移除器。需要垃圾桶取用權限。"
    )

    static let zhHK = PermissionGuideStrings(
        title: "只差一步",
        stepOpen: "macOS 已開啟系統設定的對應清單。",
        stepToggle: "在清單中開啟 Vorssaint。",
        stepReturn: "回到這裡，本卡片會自動察覺。",
        waiting: "正在等待權限…",
        granted: "已授予權限！",
        closeHelp: "關閉",
        staleHint: "清單裡已經開啟了？那筆項目屬於此 App 的早期副本。重新開始以取代它。",
        startOver: "重新開始",
        relaunch: "重新啟動以套用",
        partial: "部分取用權限",
        privacy: "私隱與保安",
        appControlTitle: "控制 App",
        appControl: "系統與App保護覆蓋",
        chooseApps: "按一下 + 並在 Recently Requested 中選擇 Vorssaint，然後選擇允許 Vorssaint 控制的 App。",
        diskScan: "你可以將受保護的資料夾納入掃描。",
        diskFailure: "你可能需要允許取用這些項目所在的資料夾。",
        diskHint: "如果列表中沒有 Vorssaint，請按一下「+」來加入。若可選擇資料夾，請只選擇所需的資料夾。",
        trashHint: "在 Finder 中將 App 移到垃圾桶時開啟解除安裝器。需要垃圾桶取用權限。"
    )
}
