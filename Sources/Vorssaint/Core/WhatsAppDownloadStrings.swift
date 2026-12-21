// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct WhatsAppDownloadStrings {
    let title: String
    let hubDescription: String
    let intro: String
    let automatic: String
    let automaticCaption: String
    let folder: String
    let accessReady: String
    let accessDenied: String
    let fileTypes: String
    let allTypes: String
    let image: String
    let video: String
    let audio: String
    let document: String
    let archive: String
    let other: String
    let retention: String
    let retentionCaption: String
    let daysFormat: String
    let manualIntro: String
    let noFiles: String
    let resultsFormat: String
    let selectRules: String
    let cleanSelectedFormat: String
    let keep: String
    let manageAgain: String
    let activity: String
    let neverRun: String
    let lastRunFormat: String
    let nextRunFormat: String
    let firstTitle: String
    let firstMessageFormat: String
    let futureOnly: String
    let includeExisting: String
    let trashNote: String
    let localNote: String
    let notificationTitle: String
    let notificationFormat: String
    let scanFailed: String
    let manageButton: String

    static func localized(_ language: AppLanguage) -> WhatsAppDownloadStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .es: return .es
        case .ca: return .ca
        case .sk: return .sk
        case .cs: return .cs
        case .tr: return .tr
        case .ru: return .ru
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .ar: return .ar
        case .fa: return .fa
        }
    }
}

extension WhatsAppDownloadStrings {
    static let enUS = WhatsAppDownloadStrings(
        title: "WhatsApp downloads",
        hubDescription: "Keeps WhatsApp files in Downloads under control",
        intro: "Finds files that macOS confirms came from WhatsApp. File contents and chats are never read.",
        automatic: "Clean up automatically",
        automaticCaption: "Checks once a day and sends matching files older than your limit to the Trash.",
        folder: "Watched folder",
        accessReady: "Downloads is accessible",
        accessDenied: "Vorssaint cannot access Downloads. Allow it in Files & Folders.",
        fileTypes: "File types",
        allTypes: "All",
        image: "Images",
        video: "Videos",
        audio: "Audio and voice notes",
        document: "Documents",
        archive: "Archives",
        other: "Other",
        retention: "Keep for",
        retentionCaption: "Recently edited files wait for the full period again.",
        daysFormat: "%d days",
        manualIntro: "Scan at any time. The initial selection follows your types and age limit; you can review every confirmed file.",
        noFiles: "No confirmed WhatsApp files found in Downloads.",
        resultsFormat: "%1$d confirmed files · %2$@",
        selectRules: "Select by my rules",
        cleanSelectedFormat: "Move %1$d to Trash · %2$@",
        keep: "Keep",
        manageAgain: "Manage again",
        activity: "Activity",
        neverRun: "No cleanup has run yet.",
        lastRunFormat: "Last cleanup %@: %d files · %@ · %d failed",
        nextRunFormat: "Next automatic check %@.",
        firstTitle: "What about existing files?",
        firstMessageFormat: "%d existing files already match your rules. Choose whether automation may manage them or only future downloads.",
        futureOnly: "Only future downloads",
        includeExisting: "Include existing files",
        trashNote: "Files are moved to the Trash and remain recoverable until you empty it.",
        localNote: "Only local file metadata is inspected. Vorssaint never reads chats or file contents.",
        notificationTitle: "WhatsApp cleanup",
        notificationFormat: "%1$d files (%2$@) moved to the Trash. %3$d failed.",
        scanFailed: "Downloads could not be scanned. Check Files & Folders in System Settings.",
        manageButton: "Manage…"
    )

    static let nl = WhatsAppDownloadStrings(
        title: "WhatsApp-downloads",
        hubDescription: "Houdt WhatsApp-bestanden in Downloads onder controle",
        intro: "Vindt bestanden waarvan macOS bevestigt dat ze uit WhatsApp komen. Bestandsinhoud en chats worden nooit gelezen.",
        automatic: "Ruim automatisch op",
        automaticCaption: "Controleert eenmaal per dag en verplaatst passende bestanden ouder dan je limiet naar de prullenmand.",
        folder: "Gevolgde map",
        accessReady: "Downloads is toegankelijk",
        accessDenied: "Vorssaint heeft geen toegang tot Downloads. Sta dit toe bij ‘Bestanden en mappen’.",
        fileTypes: "Bestandstypen",
        allTypes: "Alles",
        image: "Afbeeldingen",
        video: "Video’s",
        audio: "Audio en spraakberichten",
        document: "Documenten",
        archive: "Archieven",
        other: "Overige",
        retention: "Bewaartermijn",
        retentionCaption: "Recent gewijzigde bestanden wachten opnieuw de volledige periode.",
        daysFormat: "Dagen: %d",
        manualIntro: "Scan op elk moment. De eerste selectie volgt je typen en leeftijdslimiet. Je kunt elk bevestigd bestand bekijken.",
        noFiles: "Geen bevestigde WhatsApp-bestanden gevonden in Downloads.",
        resultsFormat: "Bevestigde bestanden: %1$d · %2$@",
        selectRules: "Selecteer volgens mijn regels",
        cleanSelectedFormat: "Verplaats %1$d naar prullenmand · %2$@",
        keep: "Behoud",
        manageAgain: "Beheer opnieuw",
        activity: "Activiteit",
        neverRun: "Er is nog niet opgeruimd.",
        lastRunFormat: "Laatste opruiming %@ · Bestanden: %d · %@ · Mislukt: %d",
        nextRunFormat: "Volgende automatische controle %@.",
        firstTitle: "Wat gebeurt er met bestaande bestanden?",
        firstMessageFormat: "Aantal bestaande bestanden dat al aan je regels voldoet: %d. Kies of je deze ook automatisch wilt beheren of alleen toekomstige downloads.",
        futureOnly: "Alleen toekomstige downloads",
        includeExisting: "Neem bestaande bestanden mee",
        trashNote: "Bestanden worden naar de prullenmand verplaatst en blijven herstelbaar totdat je deze leegt.",
        localNote: "Alleen lokale bestandsmetagegevens worden gecontroleerd. Vorssaint leest nooit chats of bestandsinhoud.",
        notificationTitle: "WhatsApp opruimen",
        notificationFormat: "Naar de prullenmand verplaatst: %1$d (%2$@). Mislukt: %3$d.",
        scanFailed: "Downloads kon niet worden gescand. Controleer ‘Bestanden en mappen’ in Systeeminstellingen.",
        manageButton: "Beheer…"
    )

    static let es = WhatsAppDownloadStrings(
        title: "Descargas de WhatsApp",
        hubDescription: "Mantiene bajo control los archivos de WhatsApp en Descargas",
        intro: "Encuentra los archivos que macOS confirma que proceden de WhatsApp. Nunca lee su contenido ni tus chats.",
        automatic: "Limpiar automáticamente",
        automaticCaption: "Comprueba una vez al día y envía a la Papelera los archivos seleccionados que superen el plazo.",
        folder: "Carpeta vigilada",
        accessReady: "Descargas está accesible",
        accessDenied: "Vorssaint no puede acceder a Descargas. Permite el acceso en Archivos y carpetas.",
        fileTypes: "Tipos de archivo",
        allTypes: "Todos",
        image: "Imágenes",
        video: "Vídeos",
        audio: "Audios y notas de voz",
        document: "Documentos",
        archive: "Comprimidos",
        other: "Otros",
        retention: "Conservar durante",
        retentionCaption: "Los archivos editados recientemente vuelven a esperar el plazo completo.",
        daysFormat: "%d días",
        manualIntro: "Analiza cuando quieras. La selección inicial respeta tus tipos y antigüedad, pero puedes revisar todos los archivos confirmados.",
        noFiles: "No se encontraron archivos confirmados de WhatsApp en Descargas.",
        resultsFormat: "%1$d archivos confirmados · %2$@",
        selectRules: "Seleccionar según mis reglas",
        cleanSelectedFormat: "Mover %1$d a la Papelera · %2$@",
        keep: "Conservar",
        manageAgain: "Volver a gestionar",
        activity: "Actividad",
        neverRun: "Todavía no se ha realizado ninguna limpieza.",
        lastRunFormat: "Última limpieza %@: %d archivos · %@ · %d fallidos",
        nextRunFormat: "Próxima comprobación automática %@.",
        firstTitle: "¿Qué hacemos con los archivos existentes?",
        firstMessageFormat: "%d archivos existentes ya cumplen tus reglas. Elige si la automatización puede gestionarlos o solo las futuras descargas.",
        futureOnly: "Solo futuras descargas",
        includeExisting: "Incluir los existentes",
        trashNote: "Los archivos se mueven a la Papelera y pueden recuperarse hasta que la vacíes.",
        localNote: "Solo se consultan metadatos locales. Vorssaint nunca lee los chats ni el contenido de los archivos.",
        notificationTitle: "Limpieza de WhatsApp",
        notificationFormat: "%1$d archivos (%2$@) movidos a la Papelera. %3$d fallidos.",
        scanFailed: "No se pudo analizar Descargas. Comprueba Archivos y carpetas en Ajustes del Sistema.",
        manageButton: "Gestionar…"
    )

    static let ca = WhatsAppDownloadStrings(
        title: "Descàrregues del WhatsApp",
        hubDescription: "Manté controlats els arxius del WhatsApp a Descàrregues",
        intro: "Troba els arxius que el macOS confirma que provenen del WhatsApp. No es llegeixen mai ni el contingut dels arxius ni els xats.",
        automatic: "Neteja automàticament",
        automaticCaption: "Comprova un cop al dia i trasllada a la paperera els arxius coincidents que superen el límit d’antiguitat.",
        folder: "Carpeta supervisada",
        accessReady: "Es pot accedir a Descàrregues",
        accessDenied: "El Vorssaint no pot accedir a Descàrregues. Permet-ho a Arxius i carpetes.",
        fileTypes: "Tipus d’arxiu",
        allTypes: "Tots",
        image: "Imatges",
        video: "Vídeos",
        audio: "Àudio i notes de veu",
        document: "Documents",
        archive: "Arxius comprimits",
        other: "Altres",
        retention: "Conserva durant",
        retentionCaption: "Els arxius editats recentment tornen a esperar el període complet.",
        daysFormat: "Dies: %d",
        manualIntro: "Analitza quan vulguis. La selecció inicial segueix els tipus i el límit d’antiguitat que has triat; pots revisar tots els arxius confirmats.",
        noFiles: "No s’ha trobat cap arxiu del WhatsApp confirmat a Descàrregues.",
        resultsFormat: "Arxius confirmats: %1$d · %2$@",
        selectRules: "Selecciona segons les regles",
        cleanSelectedFormat: "Trasllada %1$d a la paperera · %2$@",
        keep: "Conserva",
        manageAgain: "Torna a gestionar",
        activity: "Activitat",
        neverRun: "Encara no s’ha fet cap neteja.",
        lastRunFormat: "Última neteja (%@) · Arxius: %d · %@ · Errors: %d",
        nextRunFormat: "Propera comprovació automàtica: %@.",
        firstTitle: "Què vols fer amb els arxius existents?",
        firstMessageFormat: "Arxius existents que ja compleixen les regles: %d. Tria si l’automatització els pot gestionar o si només ha de gestionar les descàrregues futures.",
        futureOnly: "Només les descàrregues futures",
        includeExisting: "Inclou els arxius existents",
        trashNote: "Els arxius es traslladen a la paperera i es poden recuperar fins que la buidis.",
        localNote: "Només es consulten les metadades locals dels arxius. El Vorssaint no llegeix mai els xats ni el contingut dels arxius.",
        notificationTitle: "Neteja del WhatsApp",
        notificationFormat: "Arxius traslladats a la paperera: %1$d (%2$@). Errors: %3$d.",
        scanFailed: "No s’ha pogut analitzar Descàrregues. Comprova Arxius i carpetes a l’app Configuració del Sistema.",
        manageButton: "Gestiona…"
    )

    static let sk = WhatsAppDownloadStrings(
        title: "Sťahovania z WhatsAppu",
        hubDescription: "Udržiava súbory z WhatsAppu v Stiahnutých pod kontrolou",
        intro: "Nájde súbory, ktoré macOS potvrdí, že pochádzajú z WhatsAppu. Obsah súborov ani konverzácie sa nikdy nečítajú.",
        automatic: "Čistiť automaticky",
        automaticCaption: "Raz denne skontroluje a súbory staršie než váš limit presunie do Koša.",
        folder: "Sledovaný priečinok",
        accessReady: "Stiahnuté sú dostupné",
        accessDenied: "Vorssaint nemá prístup k priečinku Stiahnuté. Povoľte ho v Súboroch a priečinkoch.",
        fileTypes: "Typy súborov",
        allTypes: "Všetky",
        image: "Obrázky",
        video: "Videá",
        audio: "Zvuk a hlasové správy",
        document: "Dokumenty",
        archive: "Archívy",
        other: "Ostatné",
        retention: "Uchovávať",
        retentionCaption: "Nedávno upravené súbory čakajú celú lehotu odznova.",
        daysFormat: "Počet dní: %d",
        manualIntro: "Skenujte kedykoľvek. Počiatočný výber vychádza z vašich typov a vekového limitu, no môžete skontrolovať každý potvrdený súbor.",
        noFiles: "V Stiahnutých sa nenašli žiadne potvrdené súbory z WhatsAppu.",
        resultsFormat: "Potvrdené súbory: %1$d · %2$@",
        selectRules: "Vybrať podľa mojich pravidiel",
        cleanSelectedFormat: "Presunúť %1$d do Koša · %2$@",
        keep: "Ponechať",
        manageAgain: "Spravovať znova",
        activity: "Aktivita",
        neverRun: "Zatiaľ neprebehlo žiadne čistenie.",
        lastRunFormat: "Posledné čistenie %@ · súbory: %d · %@ · zlyhalo: %d",
        nextRunFormat: "Ďalšia automatická kontrola %@.",
        firstTitle: "Čo s existujúcimi súbormi?",
        firstMessageFormat: "Vašim pravidlám už zodpovedá existujúcich súborov: %d. Vyberte, či ich môže automatizácia spravovať, alebo len budúce sťahovania.",
        futureOnly: "Iba budúce sťahovania",
        includeExisting: "Zahrnúť existujúce súbory",
        trashNote: "Súbory sa presunú do Koša a zostanú obnoviteľné, kým ho nevyprázdnite.",
        localNote: "Kontrolujú sa iba lokálne metadáta súborov. Vorssaint nikdy nečíta konverzácie ani obsah súborov.",
        notificationTitle: "Čistenie WhatsAppu",
        notificationFormat: "Do Koša presunuté súbory: %1$d (%2$@). Zlyhalo: %3$d.",
        scanFailed: "Stiahnuté sa nepodarilo skenovať. Skontrolujte Súbory a priečinky v Systémových nastaveniach.",
        manageButton: "Spravovať…"
    )

    static let cs = WhatsAppDownloadStrings(
        title: "Stahování z WhatsAppu",
        hubDescription: "Udržuje soubory z WhatsAppu ve Stažených souborech pod kontrolou",
        intro: "Najde soubory, o kterých macOS potvrdí, že pocházejí z WhatsAppu. Obsah souborů ani konverzace se nikdy nečtou.",
        automatic: "Čistit automaticky",
        automaticCaption: "Jednou denně přesune do Koše soubory, které odpovídají vašim pravidlům a jsou starší než zvolený limit.",
        folder: "Sledovaná složka",
        accessReady: "Stažené soubory jsou dostupné",
        accessDenied: "Vorssaint nemá přístup ke složce Stažené soubory. Povolte ho v Souborech a složkách.",
        fileTypes: "Typy souborů",
        allTypes: "Všechny",
        image: "Obrázky",
        video: "Videa",
        audio: "Zvuk a hlasové zprávy",
        document: "Dokumenty",
        archive: "Archivy",
        other: "Ostatní",
        retention: "Uchovávat",
        retentionCaption: "Nedávno upravené soubory čekají celou lhůtu znovu.",
        daysFormat: "Počet dní: %d",
        manualIntro: "Skenujte kdykoli. Počáteční výběr vychází z vašich typů a věkového limitu, ale můžete zkontrolovat každý potvrzený soubor.",
        noFiles: "Ve Stažených souborech nebyly nalezeny žádné potvrzené soubory z WhatsAppu.",
        resultsFormat: "Potvrzené soubory: %1$d · %2$@",
        selectRules: "Vybrat podle mých pravidel",
        cleanSelectedFormat: "Přesunout %1$d do Koše · %2$@",
        keep: "Ponechat",
        manageAgain: "Spravovat znovu",
        activity: "Aktivita",
        neverRun: "Zatím neproběhlo žádné čištění.",
        lastRunFormat: "Poslední čištění %@ · soubory: %d · %@ · selhalo: %d",
        nextRunFormat: "Další automatická kontrola %@.",
        firstTitle: "Co s existujícími soubory?",
        firstMessageFormat: "Vašim pravidlům už odpovídá existujících souborů: %d. Vyberte, zda je může automatizace spravovat, nebo jen budoucí stahování.",
        futureOnly: "Pouze budoucí stahování",
        includeExisting: "Zahrnout existující soubory",
        trashNote: "Soubory se přesunou do Koše a zůstanou obnovitelné, dokud ho nevysypete.",
        localNote: "Kontrolují se pouze místní metadata souborů. Vorssaint nikdy nečte konverzace ani obsah souborů.",
        notificationTitle: "Čištění WhatsAppu",
        notificationFormat: "Soubory přesunuté do Koše: %1$d (%2$@). Selhalo: %3$d.",
        scanFailed: "Stažené soubory se nepodařilo prohledat. Zkontrolujte Soubory a složky v Nastavení systému.",
        manageButton: "Spravovat…"
    )

    static let ptBR = WhatsAppDownloadStrings(
        title: "Downloads do WhatsApp",
        hubDescription: "Mantém sob controle os arquivos do WhatsApp em Downloads",
        intro: "Encontra arquivos que o macOS confirma que vieram do WhatsApp. Nunca lê o conteúdo nem suas conversas.",
        automatic: "Limpar automaticamente",
        automaticCaption: "Verifica uma vez por dia e envia para a Lixeira os arquivos selecionados acima do prazo.",
        folder: "Pasta monitorada",
        accessReady: "Downloads está acessível",
        accessDenied: "O Vorssaint não pode acessar Downloads. Permita em Arquivos e Pastas.",
        fileTypes: "Tipos de arquivo",
        allTypes: "Todos",
        image: "Imagens",
        video: "Vídeos",
        audio: "Áudios e mensagens de voz",
        document: "Documentos",
        archive: "Compactados",
        other: "Outros",
        retention: "Manter por",
        retentionCaption: "Arquivos editados recentemente aguardam o prazo completo novamente.",
        daysFormat: "%d dias",
        manualIntro: "Verifique quando quiser. A seleção inicial segue seus tipos e prazo; você pode revisar todos os arquivos confirmados.",
        noFiles: "Nenhum arquivo confirmado do WhatsApp em Downloads.",
        resultsFormat: "%1$d arquivos confirmados · %2$@",
        selectRules: "Selecionar pelas minhas regras",
        cleanSelectedFormat: "Mover %1$d para a Lixeira · %2$@",
        keep: "Manter",
        manageAgain: "Gerenciar novamente",
        activity: "Atividade",
        neverRun: "Nenhuma limpeza foi executada ainda.",
        lastRunFormat: "Última limpeza %@: %d arquivos · %@ · %d falharam",
        nextRunFormat: "Próxima verificação automática %@.",
        firstTitle: "E os arquivos existentes?",
        firstMessageFormat: "%d arquivos existentes já seguem suas regras. Escolha incluí-los ou gerenciar apenas downloads futuros.",
        futureOnly: "Só downloads futuros",
        includeExisting: "Incluir arquivos existentes",
        trashNote: "Os arquivos vão para a Lixeira e podem ser recuperados até ela ser esvaziada.",
        localNote: "Apenas metadados locais são consultados. O Vorssaint nunca lê conversas nem o conteúdo dos arquivos.",
        notificationTitle: "Limpeza do WhatsApp",
        notificationFormat: "%1$d arquivos (%2$@) movidos para a Lixeira. %3$d falharam.",
        scanFailed: "Não foi possível verificar Downloads. Confira Arquivos e Pastas nos Ajustes do Sistema.",
        manageButton: "Gerenciar…"
    )

    static let de = translated(language: .de,
        title: "WhatsApp-Downloads", hub: "Hält WhatsApp-Dateien in Downloads unter Kontrolle",
        intro: "Findet Dateien, deren Herkunft von macOS als WhatsApp bestätigt wird. Inhalte und Chats werden nie gelesen.",
        automatic: "Automatisch aufräumen", folder: "Überwachter Ordner", accessReady: "Downloads ist zugänglich",
        accessDenied: "Vorssaint kann nicht auf Downloads zugreifen. Erlaube den Zugriff unter Dateien & Ordner.",
        types: "Dateitypen", all: "Alle", image: "Bilder", video: "Videos", audio: "Audio und Sprachnachrichten",
        document: "Dokumente", archive: "Archive", other: "Andere", retention: "Aufbewahren für", days: "%d Tage",
        noFiles: "Keine bestätigten WhatsApp-Dateien in Downloads gefunden.", keep: "Behalten", manage: "Wieder verwalten",
        activity: "Aktivität", never: "Noch keine Bereinigung ausgeführt.", future: "Nur zukünftige Downloads",
        existing: "Vorhandene Dateien einbeziehen", firstTitle: "Was ist mit vorhandenen Dateien?",
        trash: "Dateien werden in den Papierkorb verschoben und bleiben bis zu dessen Leerung wiederherstellbar.",
        notificationTitle: "WhatsApp-Bereinigung")

    static let fr = translated(language: .fr,
        title: "Téléchargements WhatsApp", hub: "Garde les fichiers WhatsApp de Téléchargements sous contrôle",
        intro: "Repère les fichiers dont macOS confirme la provenance WhatsApp. Le contenu et les discussions ne sont jamais lus.",
        automatic: "Nettoyer automatiquement", folder: "Dossier surveillé", accessReady: "Téléchargements est accessible",
        accessDenied: "Vorssaint ne peut pas accéder à Téléchargements. Autorisez-le dans Fichiers et dossiers.",
        types: "Types de fichiers", all: "Tous", image: "Images", video: "Vidéos", audio: "Audio et messages vocaux",
        document: "Documents", archive: "Archives", other: "Autres", retention: "Conserver pendant", days: "%d jours",
        noFiles: "Aucun fichier WhatsApp confirmé dans Téléchargements.", keep: "Conserver", manage: "Gérer à nouveau",
        activity: "Activité", never: "Aucun nettoyage effectué pour le moment.", future: "Téléchargements futurs uniquement",
        existing: "Inclure les fichiers existants", firstTitle: "Que faire des fichiers existants\u{00A0}?",
        trash: "Les fichiers sont placés dans la Corbeille et restent récupérables jusqu’à ce qu’elle soit vidée.",
        notificationTitle: "Nettoyage WhatsApp")

    static let it = translated(language: .it,
        title: "Download di WhatsApp", hub: "Tiene sotto controllo i file WhatsApp in Download",
        intro: "Trova i file che macOS conferma provenire da WhatsApp. Non legge mai contenuti o chat.",
        automatic: "Pulisci automaticamente", folder: "Cartella monitorata", accessReady: "Download è accessibile",
        accessDenied: "Vorssaint non può accedere a Download. Consenti l’accesso in File e cartelle.",
        types: "Tipi di file", all: "Tutti", image: "Immagini", video: "Video", audio: "Audio e messaggi vocali",
        document: "Documenti", archive: "Archivi", other: "Altro", retention: "Conserva per", days: "%d giorni",
        noFiles: "Nessun file WhatsApp confermato in Download.", keep: "Conserva", manage: "Gestisci di nuovo",
        activity: "Attività", never: "Nessuna pulizia ancora eseguita.", future: "Solo download futuri",
        existing: "Includi i file esistenti", firstTitle: "Cosa fare con i file esistenti?",
        trash: "I file vengono spostati nel Cestino e restano recuperabili finché non viene svuotato.",
        notificationTitle: "Pulizia WhatsApp")

    static let tr = translated(language: .tr,
        title: "WhatsApp indirmeleri", hub: "İndirilenler’deki WhatsApp dosyalarını kontrol altında tutar",
        intro: "macOS’in WhatsApp’tan geldiğini doğruladığı dosyaları bulur. İçerikler ve sohbetler asla okunmaz.",
        automatic: "Otomatik temizle", folder: "İzlenen klasör", accessReady: "İndirilenler erişilebilir",
        accessDenied: "Vorssaint İndirilenler’e erişemiyor. Dosyalar ve Klasörler’den izin verin.",
        types: "Dosya türleri", all: "Tümü", image: "Görseller", video: "Videolar", audio: "Ses ve sesli mesajlar",
        document: "Belgeler", archive: "Arşivler", other: "Diğer", retention: "Şu kadar sakla", days: "%d gün",
        noFiles: "İndirilenler’de doğrulanmış WhatsApp dosyası bulunamadı.", keep: "Sakla", manage: "Yeniden yönet",
        activity: "Etkinlik", never: "Henüz temizlik yapılmadı.", future: "Yalnızca gelecekteki indirmeler",
        existing: "Mevcut dosyaları dahil et", firstTitle: "Mevcut dosyalar ne olacak?",
        trash: "Dosyalar Çöp Sepeti’ne taşınır ve boşaltılana kadar kurtarılabilir.",
        notificationTitle: "WhatsApp temizliği")

    static let ru = translated(language: .ru,
        title: "Загрузки WhatsApp", hub: "Наводит порядок среди файлов WhatsApp в Загрузках",
        intro: "Находит файлы, происхождение из WhatsApp которых подтверждает macOS. Содержимое и чаты не читаются.",
        automatic: "Очищать автоматически", folder: "Отслеживаемая папка", accessReady: "Папка «Загрузки» доступна",
        accessDenied: "Vorssaint не может открыть Загрузки. Разрешите доступ в разделе «Файлы и папки».",
        types: "Типы файлов", all: "Все", image: "Изображения", video: "Видео", audio: "Аудио и голосовые сообщения",
        document: "Документы", archive: "Архивы", other: "Другие", retention: "Хранить", days: "%d дн.",
        noFiles: "Подтверждённых файлов WhatsApp в Загрузках нет.", keep: "Сохранить", manage: "Снова управлять",
        activity: "Активность", never: "Очистка ещё не выполнялась.", future: "Только будущие загрузки",
        existing: "Включить существующие файлы", firstTitle: "Что делать с существующими файлами?",
        trash: "Файлы перемещаются в Корзину и доступны для восстановления до её очистки.",
        notificationTitle: "Очистка WhatsApp")

    static let ja = translated(language: .ja,
        title: "WhatsAppのダウンロード", hub: "ダウンロード内のWhatsAppファイルを整理します",
        intro: "macOSがWhatsApp由来と確認したファイルを検出します。内容やチャットは一切読みません。",
        automatic: "自動的に整理", folder: "監視フォルダ", accessReady: "ダウンロードにアクセスできます",
        accessDenied: "ダウンロードにアクセスできません。「ファイルとフォルダ」で許可してください。",
        types: "ファイルの種類", all: "すべて", image: "画像", video: "ビデオ", audio: "音声とボイスメッセージ",
        document: "書類", archive: "アーカイブ", other: "その他", retention: "保存期間", days: "%d日",
        noFiles: "確認済みのWhatsAppファイルはありません。", keep: "保持", manage: "再び管理",
        activity: "履歴", never: "まだ整理を実行していません。", future: "今後のダウンロードのみ",
        existing: "既存ファイルを含める", firstTitle: "既存ファイルの扱い",
        trash: "ファイルはゴミ箱へ移動し、空にするまでは復元できます。", notificationTitle: "WhatsAppの整理")

    static let ko = translated(language: .ko,
        title: "WhatsApp 다운로드", hub: "다운로드 폴더의 WhatsApp 파일을 정리합니다",
        intro: "macOS가 WhatsApp에서 왔다고 확인한 파일을 찾습니다. 내용과 채팅은 읽지 않습니다.",
        automatic: "자동으로 정리", folder: "감시 폴더", accessReady: "다운로드 폴더에 접근할 수 있음",
        accessDenied: "다운로드 폴더에 접근할 수 없습니다. 파일 및 폴더에서 허용하세요.",
        types: "파일 유형", all: "모두", image: "이미지", video: "비디오", audio: "오디오 및 음성 메시지",
        document: "문서", archive: "압축 파일", other: "기타", retention: "보관 기간", days: "%d일",
        noFiles: "확인된 WhatsApp 파일이 없습니다.", keep: "보관", manage: "다시 관리",
        activity: "활동", never: "아직 정리한 기록이 없습니다.", future: "향후 다운로드만",
        existing: "기존 파일 포함", firstTitle: "기존 파일은 어떻게 할까요?",
        trash: "파일은 휴지통으로 이동하며 휴지통을 비우기 전까지 복구할 수 있습니다.", notificationTitle: "WhatsApp 정리")

    static let zhHans = translated(language: .zhHans,
        title: "WhatsApp 下载", hub: "管理下载文件夹中的 WhatsApp 文件",
        intro: "查找经 macOS 确认为来自 WhatsApp 的文件。绝不读取文件内容或聊天。",
        automatic: "自动清理", folder: "监视的文件夹", accessReady: "可以访问下载文件夹",
        accessDenied: "Vorssaint 无法访问下载文件夹。请在“文件与文件夹”中允许访问。",
        types: "文件类型", all: "全部", image: "图像", video: "视频", audio: "音频和语音消息",
        document: "文稿", archive: "压缩包", other: "其他", retention: "保留时间", days: "%d 天",
        noFiles: "下载文件夹中没有确认的 WhatsApp 文件。", keep: "保留", manage: "重新管理",
        activity: "活动", never: "尚未运行清理。", future: "仅未来下载",
        existing: "包括现有文件", firstTitle: "如何处理现有文件？",
        trash: "文件会移到废纸篓，在清倒前仍可恢复。", notificationTitle: "WhatsApp 清理")

    static let zhTW = translated(language: .zhTW,
        title: "WhatsApp 下載項目", hub: "管理下載項目中的 WhatsApp 檔案",
        intro: "尋找經 macOS 確認來自 WhatsApp 的檔案。絕不讀取檔案內容或對話。",
        automatic: "自動清理", folder: "監察的資料夾", accessReady: "可以取用下載項目",
        accessDenied: "Vorssaint 無法取用下載項目。請在「檔案與資料夾」允許取用。",
        types: "檔案類型", all: "全部", image: "圖片", video: "影片", audio: "音訊和語音訊息",
        document: "文件", archive: "壓縮檔", other: "其他", retention: "保留時間", days: "%d 天",
        noFiles: "下載項目中沒有已確認的 WhatsApp 檔案。", keep: "保留", manage: "重新管理",
        activity: "活動", never: "尚未執行清理。", future: "只限日後下載",
        existing: "包括現有檔案", firstTitle: "如何處理現有檔案？",
        trash: "檔案會移至垃圾桶，清空前仍可復原。", notificationTitle: "WhatsApp 清理")

    static let zhHK = translated(language: .zhHK,
        title: "WhatsApp 下載項目", hub: "管理下載項目中的 WhatsApp 檔案",
        intro: "尋找經 macOS 確認來自 WhatsApp 的檔案。絕不讀取檔案內容或對話。",
        automatic: "自動清理", folder: "監察的資料夾", accessReady: "可以取用下載項目",
        accessDenied: "Vorssaint 無法取用下載項目。請在「檔案與資料夾」允許取用。",
        types: "檔案類型", all: "全部", image: "圖片", video: "影片", audio: "音訊和語音訊息",
        document: "文件", archive: "壓縮檔", other: "其他", retention: "保留時間", days: "%d 日",
        noFiles: "下載項目中沒有已確認的 WhatsApp 檔案。", keep: "保留", manage: "重新管理",
        activity: "活動", never: "尚未執行清理。", future: "只限日後下載",
        existing: "包括現有檔案", firstTitle: "如何處理現有檔案？",
        trash: "檔案會移至垃圾桶，清空前仍可還原。", notificationTitle: "WhatsApp 清理")

    struct OperationalStrings {
        let automaticCaption: String
        let retentionCaption: String
        let manualIntro: String
        let resultsFormat: String
        let selectRules: String
        let cleanSelectedFormat: String
        let lastRunFormat: String
        let nextRunFormat: String
        let firstMessageFormat: String
        let localNote: String
        let notificationFormat: String
        let scanFailed: String
        let manageButton: String
    }

    static func operational(_ language: AppLanguage) -> OperationalStrings {
        switch language {
        case .de:
            return OperationalStrings(
                automaticCaption: "Prüft einmal täglich und verschiebt passende Dateien nach Ablauf der Frist in den Papierkorb.",
                retentionCaption: "Kürzlich bearbeitete Dateien warten erneut die volle Frist.",
                manualIntro: "Jederzeit prüfen. Die Vorauswahl folgt Typen und Frist; alle bestätigten Dateien bleiben überprüfbar.",
                resultsFormat: "%1$d bestätigte Dateien · %2$@", selectRules: "Nach meinen Regeln auswählen",
                cleanSelectedFormat: "%1$d in den Papierkorb · %2$@",
                lastRunFormat: "Letzte Bereinigung %@: %d Dateien · %@ · %d fehlgeschlagen",
                nextRunFormat: "Nächste automatische Prüfung %@.",
                firstMessageFormat: "%d vorhandene Dateien erfüllen bereits deine Regeln. Wähle, ob sie oder nur künftige Downloads verwaltet werden.",
                localNote: "Nur lokale Metadaten werden geprüft. Vorssaint liest weder Chats noch Dateiinhalte.",
                notificationFormat: "%1$d Dateien (%2$@) in den Papierkorb verschoben. %3$d fehlgeschlagen.",
                scanFailed: "Downloads konnte nicht geprüft werden. Kontrolliere Dateien & Ordner in den Systemeinstellungen.", manageButton: "Verwalten…")
        case .fr:
            return OperationalStrings(
                automaticCaption: "Vérifie une fois par jour et place dans la Corbeille les fichiers correspondants arrivés à échéance.",
                retentionCaption: "Un fichier récemment modifié attend à nouveau toute la durée.",
                manualIntro: "Analysez à tout moment. La sélection initiale suit vos types et votre durée, mais tous les fichiers confirmés restent vérifiables.",
                resultsFormat: "%1$d fichiers confirmés · %2$@", selectRules: "Sélectionner selon mes règles",
                cleanSelectedFormat: "Placer %1$d dans la Corbeille · %2$@",
                lastRunFormat: "Dernier nettoyage %@ : %d fichiers · %@ · %d échecs",
                nextRunFormat: "Prochaine vérification automatique %@.",
                firstMessageFormat: "%d fichiers existants correspondent déjà à vos règles. Choisissez de les inclure ou de ne gérer que les futurs téléchargements.",
                localNote: "Seules les métadonnées locales sont consultées. Vorssaint ne lit ni les discussions ni le contenu des fichiers.",
                notificationFormat: "%1$d fichiers (%2$@) placés dans la Corbeille. %3$d échecs.",
                scanFailed: "Impossible d’analyser Téléchargements. Vérifiez Fichiers et dossiers dans Réglages Système.", manageButton: "Gérer…")
        case .it:
            return OperationalStrings(
                automaticCaption: "Controlla una volta al giorno e sposta nel Cestino i file corrispondenti oltre il limite.",
                retentionCaption: "I file modificati di recente attendono nuovamente l’intero periodo.",
                manualIntro: "Controlla in qualsiasi momento. La selezione iniziale segue tipi e durata; puoi rivedere tutti i file confermati.",
                resultsFormat: "%1$d file confermati · %2$@", selectRules: "Seleziona con le mie regole",
                cleanSelectedFormat: "Sposta %1$d nel Cestino · %2$@",
                lastRunFormat: "Ultima pulizia %@: %d file · %@ · %d non riusciti",
                nextRunFormat: "Prossimo controllo automatico %@.",
                firstMessageFormat: "%d file esistenti rispettano già le regole. Scegli se includerli o gestire solo i download futuri.",
                localNote: "Vengono controllati solo metadati locali. Vorssaint non legge chat o contenuti dei file.",
                notificationFormat: "%1$d file (%2$@) spostati nel Cestino. %3$d non riusciti.",
                scanFailed: "Impossibile controllare Download. Verifica File e cartelle nelle Impostazioni di Sistema.", manageButton: "Gestisci…")
        case .tr:
            return OperationalStrings(
                automaticCaption: "Günde bir kez denetler ve süresi dolan eşleşen dosyaları Çöp Sepeti’ne taşır.",
                retentionCaption: "Yakın zamanda düzenlenen dosyalar tam süreyi yeniden bekler.",
                manualIntro: "İstediğiniz zaman tarayın. İlk seçim tür ve süre kurallarınıza uyar; doğrulanan tüm dosyaları inceleyebilirsiniz.",
                resultsFormat: "%1$d doğrulanmış dosya · %2$@", selectRules: "Kurallarıma göre seç",
                cleanSelectedFormat: "%1$d dosyayı Çöp Sepeti’ne taşı · %2$@",
                lastRunFormat: "Son temizlik %@: %d dosya · %@ · %d başarısız",
                nextRunFormat: "Sonraki otomatik denetim %@.",
                firstMessageFormat: "%d mevcut dosya kurallarınıza uyuyor. Bunları dahil etmeyi veya yalnızca gelecekteki indirmeleri yönetmeyi seçin.",
                localNote: "Yalnızca yerel meta veriler incelenir. Vorssaint sohbetleri veya dosya içeriklerini okumaz.",
                notificationFormat: "%1$d dosya (%2$@) Çöp Sepeti’ne taşındı. %3$d başarısız.",
                scanFailed: "İndirilenler taranamadı. Sistem Ayarları’nda Dosyalar ve Klasörler’i denetleyin.", manageButton: "Yönet…")
        case .ru:
            return OperationalStrings(
                automaticCaption: "Раз в день проверяет и перемещает в Корзину подходящие файлы старше выбранного срока.",
                retentionCaption: "Для недавно изменённых файлов срок начинается заново.",
                manualIntro: "Запускайте проверку в любое время. Начальный выбор следует типам и сроку; все подтверждённые файлы доступны для просмотра.",
                resultsFormat: "%1$d подтверждённых файлов · %2$@", selectRules: "Выбрать по моим правилам",
                cleanSelectedFormat: "Переместить %1$d в Корзину · %2$@",
                lastRunFormat: "Последняя очистка %@: %d файлов · %@ · ошибок: %d",
                nextRunFormat: "Следующая автоматическая проверка %@.",
                firstMessageFormat: "%d существующих файлов уже подходят под правила. Включите их или управляйте только будущими загрузками.",
                localNote: "Проверяются только локальные метаданные. Vorssaint не читает чаты и содержимое файлов.",
                notificationFormat: "%1$d файлов (%2$@) перемещено в Корзину. Ошибок: %3$d.",
                scanFailed: "Не удалось проверить Загрузки. Проверьте «Файлы и папки» в Системных настройках.", manageButton: "Управление…")
        case .ja:
            return OperationalStrings(
                automaticCaption: "1日1回確認し、期限を過ぎた対象ファイルをゴミ箱へ移動します。",
                retentionCaption: "最近編集したファイルは保存期間を最初から待ちます。",
                manualIntro: "いつでも確認できます。初期選択は種類と期間に従い、確認済みファイルをすべて見直せます。",
                resultsFormat: "確認済み%1$d件 · %2$@", selectRules: "ルールに従って選択",
                cleanSelectedFormat: "%1$d件をゴミ箱へ · %2$@",
                lastRunFormat: "前回の整理 %@：%d件 · %@ · 失敗%d件", nextRunFormat: "次回の自動確認は%@です。",
                firstMessageFormat: "既存の%d件がすでにルールに一致します。含めるか、今後のダウンロードだけを管理するか選んでください。",
                localNote: "ローカルのメタデータだけを確認します。チャットやファイル内容は読みません。",
                notificationFormat: "%1$d件（%2$@）をゴミ箱へ移動しました。失敗%3$d件。",
                scanFailed: "ダウンロードを確認できません。「ファイルとフォルダ」の許可を確認してください。", manageButton: "管理…")
        case .ko:
            return OperationalStrings(
                automaticCaption: "하루 한 번 확인하고 보관 기간이 지난 대상 파일을 휴지통으로 이동합니다.",
                retentionCaption: "최근 편집한 파일은 전체 보관 기간을 다시 기다립니다.",
                manualIntro: "언제든 검사할 수 있습니다. 최초 선택은 유형과 기간을 따르며 확인된 모든 파일을 검토할 수 있습니다.",
                resultsFormat: "확인된 파일 %1$d개 · %2$@", selectRules: "내 규칙으로 선택",
                cleanSelectedFormat: "%1$d개를 휴지통으로 이동 · %2$@",
                lastRunFormat: "마지막 정리 %@: %d개 · %@ · 실패 %d개", nextRunFormat: "다음 자동 확인 %@.",
                firstMessageFormat: "기존 파일 %d개가 이미 규칙에 맞습니다. 포함하거나 향후 다운로드만 관리하도록 선택하세요.",
                localNote: "로컬 메타데이터만 확인합니다. 채팅이나 파일 내용은 읽지 않습니다.",
                notificationFormat: "%1$d개(%2$@)를 휴지통으로 이동했습니다. %3$d개 실패.",
                scanFailed: "다운로드 폴더를 검사할 수 없습니다. 시스템 설정의 파일 및 폴더를 확인하세요.", manageButton: "관리…")
        case .zhHans:
            return OperationalStrings(
                automaticCaption: "每天检查一次，并将超过期限的匹配文件移到废纸篓。",
                retentionCaption: "最近编辑过的文件会重新等待完整保留期。",
                manualIntro: "可随时扫描。初始选择遵循类型和期限设置，所有确认文件均可查看。",
                resultsFormat: "%1$d 个确认文件 · %2$@", selectRules: "按我的规则选择",
                cleanSelectedFormat: "将 %1$d 个移到废纸篓 · %2$@",
                lastRunFormat: "上次清理 %@：%d 个文件 · %@ · %d 个失败", nextRunFormat: "下次自动检查 %@。",
                firstMessageFormat: "已有 %d 个文件符合规则。请选择包括它们，或仅管理未来下载。",
                localNote: "只检查本地元数据。Vorssaint 绝不读取聊天或文件内容。",
                notificationFormat: "%1$d 个文件（%2$@）已移到废纸篓。%3$d 个失败。",
                scanFailed: "无法扫描下载文件夹。请检查系统设置中的“文件与文件夹”。", manageButton: "管理…")
        case .zhTW, .zhHK:
            return OperationalStrings(
                automaticCaption: "每天檢查一次，並將超過期限的相符檔案移至垃圾桶。",
                retentionCaption: "最近編輯過的檔案會重新等待完整保留期。",
                manualIntro: "可隨時掃描。初始選擇依照類型和期限設定，所有已確認檔案均可檢視。",
                resultsFormat: "%1$d 個已確認檔案 · %2$@", selectRules: "依我的規則選擇",
                cleanSelectedFormat: "將 %1$d 個移至垃圾桶 · %2$@",
                lastRunFormat: "上次清理 %@：%d 個檔案 · %@ · %d 個失敗", nextRunFormat: "下次自動檢查 %@。",
                firstMessageFormat: "已有 %d 個檔案符合規則。請選擇包括它們，或只管理日後下載。",
                localNote: "只檢查本機中繼資料。Vorssaint 絕不讀取對話或檔案內容。",
                notificationFormat: "%1$d 個檔案（%2$@）已移至垃圾桶。%3$d 個失敗。",
                scanFailed: "無法掃描下載項目。請檢查系統設定中的「檔案與資料夾」。", manageButton: "管理…")
        case .uk: return OperationalStrings(
            automaticCaption: uk.automaticCaption, retentionCaption: uk.retentionCaption,
            manualIntro: uk.manualIntro, resultsFormat: uk.resultsFormat,
            selectRules: uk.selectRules, cleanSelectedFormat: uk.cleanSelectedFormat,
            lastRunFormat: uk.lastRunFormat, nextRunFormat: uk.nextRunFormat,
            firstMessageFormat: uk.firstMessageFormat, localNote: uk.localNote,
            notificationFormat: uk.notificationFormat, scanFailed: uk.scanFailed, manageButton: uk.manageButton)
        case .enUS: return OperationalStrings(
            automaticCaption: enUS.automaticCaption, retentionCaption: enUS.retentionCaption,
            manualIntro: enUS.manualIntro, resultsFormat: enUS.resultsFormat,
            selectRules: enUS.selectRules, cleanSelectedFormat: enUS.cleanSelectedFormat,
            lastRunFormat: enUS.lastRunFormat, nextRunFormat: enUS.nextRunFormat,
            firstMessageFormat: enUS.firstMessageFormat, localNote: enUS.localNote,
            notificationFormat: enUS.notificationFormat, scanFailed: enUS.scanFailed, manageButton: enUS.manageButton)
        case .nl: return OperationalStrings(
            automaticCaption: nl.automaticCaption, retentionCaption: nl.retentionCaption,
            manualIntro: nl.manualIntro, resultsFormat: nl.resultsFormat,
            selectRules: nl.selectRules, cleanSelectedFormat: nl.cleanSelectedFormat,
            lastRunFormat: nl.lastRunFormat, nextRunFormat: nl.nextRunFormat,
            firstMessageFormat: nl.firstMessageFormat, localNote: nl.localNote,
            notificationFormat: nl.notificationFormat, scanFailed: nl.scanFailed, manageButton: nl.manageButton)
        case .ptBR: return OperationalStrings(
            automaticCaption: ptBR.automaticCaption, retentionCaption: ptBR.retentionCaption,
            manualIntro: ptBR.manualIntro, resultsFormat: ptBR.resultsFormat,
            selectRules: ptBR.selectRules, cleanSelectedFormat: ptBR.cleanSelectedFormat,
            lastRunFormat: ptBR.lastRunFormat, nextRunFormat: ptBR.nextRunFormat,
            firstMessageFormat: ptBR.firstMessageFormat, localNote: ptBR.localNote,
            notificationFormat: ptBR.notificationFormat, scanFailed: ptBR.scanFailed, manageButton: ptBR.manageButton)
        case .es: return OperationalStrings(
            automaticCaption: es.automaticCaption, retentionCaption: es.retentionCaption,
            manualIntro: es.manualIntro, resultsFormat: es.resultsFormat,
            selectRules: es.selectRules, cleanSelectedFormat: es.cleanSelectedFormat,
            lastRunFormat: es.lastRunFormat, nextRunFormat: es.nextRunFormat,
            firstMessageFormat: es.firstMessageFormat, localNote: es.localNote,
            notificationFormat: es.notificationFormat, scanFailed: es.scanFailed, manageButton: es.manageButton)
        case .ca: return OperationalStrings(
            automaticCaption: ca.automaticCaption, retentionCaption: ca.retentionCaption,
            manualIntro: ca.manualIntro, resultsFormat: ca.resultsFormat,
            selectRules: ca.selectRules, cleanSelectedFormat: ca.cleanSelectedFormat,
            lastRunFormat: ca.lastRunFormat, nextRunFormat: ca.nextRunFormat,
            firstMessageFormat: ca.firstMessageFormat, localNote: ca.localNote,
            notificationFormat: ca.notificationFormat, scanFailed: ca.scanFailed, manageButton: ca.manageButton)
        case .sk: return OperationalStrings(
            automaticCaption: sk.automaticCaption, retentionCaption: sk.retentionCaption,
            manualIntro: sk.manualIntro, resultsFormat: sk.resultsFormat,
            selectRules: sk.selectRules, cleanSelectedFormat: sk.cleanSelectedFormat,
            lastRunFormat: sk.lastRunFormat, nextRunFormat: sk.nextRunFormat,
            firstMessageFormat: sk.firstMessageFormat, localNote: sk.localNote,
            notificationFormat: sk.notificationFormat, scanFailed: sk.scanFailed, manageButton: sk.manageButton)
        case .cs: return OperationalStrings(
            automaticCaption: cs.automaticCaption, retentionCaption: cs.retentionCaption,
            manualIntro: cs.manualIntro, resultsFormat: cs.resultsFormat,
            selectRules: cs.selectRules, cleanSelectedFormat: cs.cleanSelectedFormat,
            lastRunFormat: cs.lastRunFormat, nextRunFormat: cs.nextRunFormat,
            firstMessageFormat: cs.firstMessageFormat, localNote: cs.localNote,
            notificationFormat: cs.notificationFormat, scanFailed: cs.scanFailed, manageButton: cs.manageButton)
        case .ar:
            return OperationalStrings(
                automaticCaption: "يتحقق مرة يوميًا وينقل الملفات المطابقة التي تجاوزت المدة إلى المهملات.",
                retentionCaption: "الملفات المعدَّلة حديثًا تنتظر المدة كاملةً من جديد.",
                manualIntro: "افحص في أي وقت. يتبع التحديد المبدئي أنواعك ومدتك، وتبقى كل الملفات المؤكدة قابلة للمراجعة.",
                resultsFormat: "الملفات المؤكدة: %1$d · \u{2068}%2$@\u{2069}", selectRules: "التحديد وفق قواعدي",
                cleanSelectedFormat: "نقل %1$d إلى المهملات · \u{2068}%2$@\u{2069}",
                lastRunFormat: "آخر تنظيف \u{2068}%@\u{2069}: الملفات %d · \u{2068}%@\u{2069} · الفاشلة %d",
                nextRunFormat: "التحقق التلقائي التالي \u{2068}%@\u{2069}.",
                firstMessageFormat: "عدد الملفات الحالية التي تطابق قواعدك أصلًا: %d. اختر تضمينها أو إدارة التنزيلات المستقبلية فقط.",
                localNote: "تُفحص البيانات الوصفية المحلية فقط. ولا يقرأ Vorssaint المحادثات ولا محتويات الملفات.",
                notificationFormat: "الملفات المنقولة إلى المهملات: %1$d (\u{2068}%2$@\u{2069}). والفاشلة: %3$d.",
                scanFailed: "تعذّر فحص مجلد التنزيلات. تحقق من “الملفات والمجلدات” في إعدادات النظام.", manageButton: "إدارة…")
        case .fa:
            return OperationalStrings(
                automaticCaption: "روزی یک بار بررسی می‌کند و فایل‌های مطابقی را که از حد شما قدیمی‌ترند به سطل زباله می‌برد.",
                retentionCaption: "فایل‌هایی که اخیراً ویرایش شده‌اند دوباره منتظر کل مدت می‌مانند.",
                manualIntro: "هر زمان پویش کنید. انتخاب اولیه از نوع‌ها و حد سن شما پیروی می‌کند؛ می‌توانید هر فایل تأییدشده را بررسی کنید.",
                resultsFormat: "%1$d فایل تأییدشده · \u{2068}%2$@\u{2069}", selectRules: "انتخاب بر اساس قواعد من",
                cleanSelectedFormat: "انتقال %1$d به سطل زباله · \u{2068}%2$@\u{2069}",
                lastRunFormat: "آخرین پاک‌سازی \u{2068}%@\u{2069}: %d فایل · \u{2068}%@\u{2069} · %d ناموفق",
                nextRunFormat: "بررسی خودکار بعدی \u{2068}%@\u{2069}.",
                firstMessageFormat: "%d فایل موجود از قبل با قواعد شما مطابقت دارند. انتخاب کنید خودکارسازی بتواند آن‌ها را مدیریت کند یا فقط دانلودهای آینده را.",
                localNote: "فقط فراداده‌های محلی فایل‌ها بررسی می‌شود. Vorssaint هرگز گفت‌وگوها یا محتوای فایل‌ها را نمی‌خواند.",
                notificationFormat: "%1$d فایل (\u{2068}%2$@\u{2069}) به سطل زباله رفت. %3$d ناموفق.",
                scanFailed: "\u{200F}Downloads پویش نشد. “فایل‌ها و پوشه‌ها” را در تنظیمات سیستم بررسی کنید.", manageButton: "مدیریت…")
        }
    }

    private static func translated(language: AppLanguage,
                                   title: String, hub: String, intro: String,
                                   automatic: String, folder: String, accessReady: String,
                                   accessDenied: String, types: String, all: String,
                                   image: String, video: String, audio: String,
                                   document: String, archive: String, other: String,
                                   retention: String, days: String, noFiles: String,
                                   keep: String, manage: String, activity: String,
                                   never: String, future: String, existing: String,
                                   firstTitle: String, trash: String,
                                   notificationTitle: String) -> WhatsAppDownloadStrings {
        let value = operational(language)
        return WhatsAppDownloadStrings(
            title: title, hubDescription: hub, intro: intro,
            automatic: automatic, automaticCaption: value.automaticCaption,
            folder: folder, accessReady: accessReady, accessDenied: accessDenied,
            fileTypes: types, allTypes: all, image: image, video: video, audio: audio,
            document: document, archive: archive, other: other,
            retention: retention, retentionCaption: value.retentionCaption, daysFormat: days,
            manualIntro: value.manualIntro, noFiles: noFiles, resultsFormat: value.resultsFormat,
            selectRules: value.selectRules, cleanSelectedFormat: value.cleanSelectedFormat,
            keep: keep, manageAgain: manage, activity: activity, neverRun: never,
            lastRunFormat: value.lastRunFormat, nextRunFormat: value.nextRunFormat,
            firstTitle: firstTitle, firstMessageFormat: value.firstMessageFormat,
            futureOnly: future, includeExisting: existing, trashNote: trash,
            localNote: value.localNote, notificationTitle: notificationTitle,
            notificationFormat: value.notificationFormat, scanFailed: value.scanFailed, manageButton: value.manageButton)
    }
    static let uk = WhatsAppDownloadStrings(
        title: "Завантаження WhatsApp",
        hubDescription: "Тримає під контролем файли WhatsApp у папці «Викачане»",
        intro: "Знаходить файли, які macOS підтверджує як такі, що прийшли з WhatsApp. Вміст файлів та чати ніколи не читаються.",
        automatic: "Очищати автоматично",
        automaticCaption: "Перевіряє раз на день та відправляє відповідні файли старші за ваш ліміт у Смітник.",
        folder: "Папка спостереження",
        accessReady: "Папка «Викачане» доступна",
        accessDenied: "Vorssaint не має доступу до папки «Викачане». Дозвольте його в розділі «Файли та папки».",
        fileTypes: "Типи файлів",
        allTypes: "Усі",
        image: "Зображення",
        video: "Відео",
        audio: "Аудіо та голосові нотатки",
        document: "Документи",
        archive: "Архіви",
        other: "Інше",
        retention: "Зберегти на",
        retentionCaption: "Нещодавно змінені файли знову чекають повний період.",
        daysFormat: "%d дн.",
        manualIntro: "Скануйте будь-коли. Початковий вибір слідує вашим типам та віковому ліміту; ви можете переглянути кожен підтверджений файл.",
        noFiles: "У папці «Викачане» не знайдено підтверджених файлів WhatsApp.",
        resultsFormat: "Підтверджених файлів: %1$d · %2$@",
        selectRules: "Вибрати за моїми правилами",
        cleanSelectedFormat: "Перемістити в Смітник: %1$d · %2$@",
        keep: "Зберегти",
        manageAgain: "Керувати знову",
        activity: "Активність",
        neverRun: "Очищення ще не запускалося.",
        lastRunFormat: "Останнє очищення %@: файлів: %d · %@ · не вдалося: %d",
        nextRunFormat: "Наступна автоматична перевірка %@.",
        firstTitle: "Що з наявними файлами?",
        firstMessageFormat: "Наявних файлів за вашими правилами: %d. Виберіть, чи автоматизація може керувати ними, чи лише майбутніми завантаженнями.",
        futureOnly: "Лише майбутні завантаження",
        includeExisting: "Включити наявні файли",
        trashNote: "Файли переміщуються в Смітник і залишаються відновлюваними, поки ви не очистите його.",
        localNote: "Перевіряються лише локальні метадані файлів. Vorssaint ніколи не читає чати або вміст файлів.",
        notificationTitle: "Очищення WhatsApp",
        notificationFormat: "Переміщено в Смітник: %1$d (%2$@). Не вдалося: %3$d.",
        scanFailed: "Не вдалося перевірити папку «Викачане». Перевірте «Файли та папки» в Системних параметрах.",
        manageButton: "Керувати…"
    )

    static let ar = translated(language: .ar,
        title: "تنزيلات WhatsApp", hub: "يضبط ملفات WhatsApp داخل مجلد التنزيلات",
        intro: "يعثر على الملفات التي يؤكد macOS أنها جاءت من WhatsApp. ولا تُقرأ محتويات الملفات ولا المحادثات أبدًا.",
        automatic: "التنظيف تلقائيًا", folder: "المجلد المراقَب", accessReady: "يمكن الوصول إلى مجلد التنزيلات",
        accessDenied: "لا يستطيع Vorssaint الوصول إلى مجلد التنزيلات. اسمح بذلك في “الملفات والمجلدات”.",
        types: "أنواع الملفات", all: "الكل", image: "الصور", video: "الفيديوهات", audio: "الصوت والرسائل الصوتية",
        document: "المستندات", archive: "الأرشيفات", other: "أخرى", retention: "الاحتفاظ", days: "%d ي",
        noFiles: "لا توجد ملفات WhatsApp مؤكدة في مجلد التنزيلات.", keep: "الاحتفاظ", manage: "الإدارة مجددًا",
        activity: "النشاط", never: "لم يُجرَ أي تنظيف بعد.", future: "التنزيلات المستقبلية فقط",
        existing: "تضمين الملفات الحالية", firstTitle: "ماذا نفعل بالملفات الحالية؟",
        trash: "تُنقل الملفات إلى المهملات ويمكن استعادتها قبل إفراغها.", notificationTitle: "تنظيف WhatsApp")

    static let fa = translated(language: .fa,
        title: "دانلودهای WhatsApp", hub: "فایل‌های WhatsApp در Downloads را زیر کنترل نگه می‌دارد",
        intro: "فایل‌هایی را پیدا می‌کند که macOS تأیید می‌کند از WhatsApp آمده‌اند. محتوای فایل‌ها و گفت‌وگوها هرگز خوانده نمی‌شود.",
        automatic: "پاک‌سازی خودکار", folder: "پوشهٔ زیر نظر",
        accessReady: "\u{200F}Downloads در دسترس است",
        accessDenied: "\u{200F}Vorssaint نمی‌تواند به Downloads دسترسی پیدا کند. در «فایل‌ها و پوشه‌ها» اجازه دهید.",
        types: "نوع‌های فایل", all: "همه", image: "تصاویر", video: "ویدیوها", audio: "صدا و پیام‌های صوتی",
        document: "اسناد", archive: "بایگانی‌ها", other: "سایر", retention: "نگه داشتن به مدت", days: "%d روز",
        noFiles: "فایل تأییدشدهٔ WhatsApp در Downloads پیدا نشد.", keep: "نگه داشتن", manage: "مدیریت دوباره",
        activity: "فعالیت", never: "هنوز پاک‌سازی‌ای اجرا نشده است.", future: "فقط دانلودهای آینده",
        existing: "شامل فایل‌های موجود", firstTitle: "با فایل‌های موجود چه کنیم؟",
        trash: "فایل‌ها به سطل زباله می‌روند و تا وقتی آن را خالی نکنید قابل بازیابی می‌مانند.",
        notificationTitle: "پاک‌سازی WhatsApp")
}
