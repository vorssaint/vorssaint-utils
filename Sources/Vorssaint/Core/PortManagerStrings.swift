// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct PortManagerFeatureStrings {
    let title: String
    let filter: String
    let openFormat: String
    let empty: String
    let emptyHint: String
    let listeningCaption: String
    let kill: String
    let forceKill: String
    let loadFailed: String
    let refresh: String
    let copyPort: String
    let copyAddress: String
    let terminateFormat: String
    let terminateMessageFormat: String
    let hubDescription: String
    let allInterfaces: String
    let allInterfacesHelp: String
    let viewOptions: String
    let groupBySource: String
    let sortBy: String
    let sortPort: String
    let sortNewest: String
    let show: String
    let showAll: String
    let sourceProject: String
    let sourceService: String
    let sourceApp: String
    let sourceOther: String
    let killAll: String
    let killGroupTitleFormat: String
    let killGroupMessage: String

    func sourceName(_ kind: PortManagerSource.Kind) -> String {
        switch kind {
        case .project: return sourceProject
        case .service: return sourceService
        case .app: return sourceApp
        case .other: return sourceOther
        }
    }
}

extension FeatureStrings {
    static func portManager(_ language: AppLanguage) -> PortManagerFeatureStrings {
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

extension PortManagerFeatureStrings {
    static let uk = PortManagerFeatureStrings(
        title: "Менеджер портів", filter: "Фільтрувати за портом, процесом або PID",
        openFormat: "Відкрито: %d", empty: "Не знайдено портів, що очікують з’єднання",
        emptyHint: "Спробуйте оновити список або змінити пошук.",
        listeningCaption: "Порти, що очікують з’єднання", kill: "Завершити",
        forceKill: "Примусово завершити",
        loadFailed: "Не вдалося прочитати список портів. Спробуйте оновити.",
        refresh: "Оновити", copyPort: "Копіювати порт", copyAddress: "Копіювати адресу:порт", terminateFormat: "Завершити %@?",
        terminateMessageFormat: "Це закриє порт %d, завершивши процес із PID %d.",
        hubDescription: "Переглядайте відкриті порти й, якщо встановлено функцію завершення процесів, завершуйте процеси, що їх використовують",
        allInterfaces: "Усі інтерфейси",
        allInterfacesHelp: "Очікує з’єднань на всіх мережевих інтерфейсах, тож інші пристрої в мережі, можливо, зможуть підключитися.",
        viewOptions: "Параметри перегляду", groupBySource: "Групувати за джерелом", sortBy: "Сортувати за", sortPort: "Порт", sortNewest: "Спочатку новіші",
        show: "Показати", showAll: "Усі", sourceProject: "Теки проєктів", sourceService: "Фонові служби", sourceApp: "Програми", sourceOther: "Інше",
        killAll: "Завершити все", killGroupTitleFormat: "Завершити все в «%@»?", killGroupMessage: "Ці програми буде завершено, і ці порти закриються:"
    )

    static let enUS = PortManagerFeatureStrings(title: "Port Manager", filter: "Filter by port, process, or PID", openFormat: "%d open", empty: "No listening ports found", emptyHint: "Try refreshing or changing your search.", listeningCaption: "Your listening ports", kill: "Kill", forceKill: "Force Kill", loadFailed: "Could not read listening ports. Try refreshing.", refresh: "Refresh", copyPort: "Copy port", copyAddress: "Copy address:port", terminateFormat: "Terminate %@?", terminateMessageFormat: "This closes port %d by terminating PID %d.", hubDescription: "View active listening ports and, with Kill Process installed, terminate the processes using them", allInterfaces: "All interfaces", allInterfacesHelp: "Listening on every network interface, so other devices on the network may be able to connect.",
        viewOptions: "View options", groupBySource: "Group by source", sortBy: "Sort by", sortPort: "Port", sortNewest: "Newest first", show: "Show",
        showAll: "All", sourceProject: "Project folders", sourceService: "Background services", sourceApp: "Apps", sourceOther: "Other", killAll: "Kill All",
        killGroupTitleFormat: "Terminate everything in %@?", killGroupMessage: "These programs will be terminated, closing these ports:"
    )

    static let nl = PortManagerFeatureStrings(title: "Poortbeheer", filter: "Filter op poort, proces of PID", openFormat: "%d open", empty: "Geen luisterende poorten gevonden", emptyHint: "Probeer te vernieuwen of je zoekopdracht aan te passen.", listeningCaption: "Je luisterende poorten", kill: "Beëindig", forceKill: "Forceer beëindiging", loadFailed: "Luisterende poorten konden niet worden gelezen. Probeer te vernieuwen.", refresh: "Vernieuw", copyPort: "Kopieer poort", copyAddress: "Kopieer adres:poort", terminateFormat: "%@ beëindigen?", terminateMessageFormat: "Dit sluit poort %d door PID %d te beëindigen.", hubDescription: "Bekijk actieve luisterende poorten en beëindig de processen die ze gebruiken als ‘Beëindig proces’ is geïnstalleerd", allInterfaces: "Alle interfaces", allInterfacesHelp: "Luistert op elke netwerkinterface, waardoor andere apparaten op het netwerk mogelijk verbinding kunnen maken.",
        viewOptions: "Weergaveopties", groupBySource: "Groepeer op herkomst", sortBy: "Sorteer op", sortPort: "Poort", sortNewest: "Nieuwste eerst",
        show: "Toon", showAll: "Alles", sourceProject: "Projectmappen", sourceService: "Achtergronddiensten", sourceApp: "Apps", sourceOther: "Overig",
        killAll: "Beëindig alles", killGroupTitleFormat: "Alles in %@ beëindigen?",
        killGroupMessage: "Deze programma’s worden beëindigd, waarmee deze poorten sluiten:"
    )
    static let ptBR = PortManagerFeatureStrings(title: "Gerenciador de portas", filter: "Filtrar por porta, processo ou PID", openFormat: "%d abertas", empty: "Nenhuma porta de escuta encontrada", emptyHint: "Atualize ou altere a busca.", listeningCaption: "Suas portas de escuta", kill: "Encerrar", forceKill: "Forçar encerramento", loadFailed: "Não foi possível consultar as portas. Tente atualizar.", refresh: "Atualizar", copyPort: "Copiar porta", copyAddress: "Copiar endereço:porta", terminateFormat: "Encerrar %@?", terminateMessageFormat: "Isso fecha a porta %d encerrando o PID %d.", hubDescription: "Visualize portas de escuta ativas e, com Encerrar Processo instalado, encerre os processos que as utilizam", allInterfaces: "Todas as interfaces", allInterfacesHelp: "Escutando em todas as interfaces de rede, então outros dispositivos na rede podem conseguir se conectar.",
        viewOptions: "Opções de visualização", groupBySource: "Agrupar por origem", sortBy: "Ordenar por", sortPort: "Porta",
        sortNewest: "Mais recentes primeiro", show: "Mostrar", showAll: "Tudo", sourceProject: "Pastas de projeto",
        sourceService: "Serviços em segundo plano", sourceApp: "Apps", sourceOther: "Outros", killAll: "Encerrar tudo",
        killGroupTitleFormat: "Encerrar tudo em %@?", killGroupMessage: "Estes programas serão encerrados, fechando estas portas:"
    )
    static let tr = PortManagerFeatureStrings(title: "Port Yöneticisi", filter: "Port, işlem veya PID ile filtrele", openFormat: "%d açık", empty: "Dinleyen port bulunamadı", emptyHint: "Yenilemeyi veya aramanızı değiştirmeyi deneyin.", listeningCaption: "Kullanıcınızın dinleyen portları", kill: "Sonlandır", forceKill: "Zorla sonlandır", loadFailed: "Dinleyen portlar okunamadı. Yenilemeyi deneyin.", refresh: "Yenile", copyPort: "Portu kopyala", copyAddress: "Adres:port kopyala", terminateFormat: "%@ sonlandırılsın mı?", terminateMessageFormat: "Bu işlem PID %2$d sonlandırılarak %1$d portunu kapatır.", hubDescription: "Etkin dinleyen portları görüntüleyin ve İşlemi Sonlandır kuruluysa bunları kullanan işlemleri sonlandırın", allInterfaces: "Tüm arayüzler", allInterfacesHelp: "Tüm ağ arayüzlerinde dinliyor, bu yüzden ağdaki diğer cihazlar bağlanabilir.",
        viewOptions: "Görünüm seçenekleri", groupBySource: "Kaynağa göre grupla", sortBy: "Sıralama", sortPort: "Port", sortNewest: "Önce en yeni",
        show: "Göster", showAll: "Tümü", sourceProject: "Proje klasörleri", sourceService: "Arka plan hizmetleri", sourceApp: "Uygulamalar",
        sourceOther: "Diğer", killAll: "Tümünü sonlandır", killGroupTitleFormat: "%@ içindeki her şey sonlandırılsın mı?",
        killGroupMessage: "Bu programlar sonlandırılacak ve şu portlar kapanacak:"
    )
    static let ru = PortManagerFeatureStrings(title: "Диспетчер портов", filter: "Фильтр по порту, процессу или PID", openFormat: "%d открыто", empty: "Прослушиваемые порты не найдены", emptyHint: "Обновите список или измените поиск.", listeningCaption: "Ваши прослушиваемые порты", kill: "Завершить", forceKill: "Завершить принудительно", loadFailed: "Не удалось прочитать список портов. Попробуйте обновить.", refresh: "Обновить", copyPort: "Копировать порт", copyAddress: "Копировать адрес:порт", terminateFormat: "Завершить %@?", terminateMessageFormat: "Порт %d будет закрыт завершением PID %d.", hubDescription: "Просмотр активных прослушиваемых портов и, если установлен «Завершить процесс», завершение использующих их процессов", allInterfaces: "Все интерфейсы", allInterfacesHelp: "Прослушивает все сетевые интерфейсы, поэтому другие устройства в сети могут подключиться.",
        viewOptions: "Параметры отображения", groupBySource: "Группировать по источнику", sortBy: "Сортировать по", sortPort: "Порт",
        sortNewest: "Сначала новые", show: "Показать", showAll: "Все", sourceProject: "Папки проектов", sourceService: "Фоновые службы",
        sourceApp: "Приложения", sourceOther: "Прочее", killAll: "Завершить все", killGroupTitleFormat: "Завершить всё в «%@»?",
        killGroupMessage: "Эти программы будут завершены, и эти порты закроются:"
    )
    static let es = PortManagerFeatureStrings(title: "Gestor de puertos", filter: "Filtrar por puerto, proceso o PID", openFormat: "%d abiertos", empty: "No se encontraron puertos de escucha", emptyHint: "Actualiza o cambia la búsqueda.", listeningCaption: "Tus puertos de escucha", kill: "Cerrar", forceKill: "Forzar cierre", loadFailed: "No se pudieron consultar los puertos. Intenta actualizar.", refresh: "Actualizar", copyPort: "Copiar puerto", copyAddress: "Copiar dirección:puerto", terminateFormat: "¿Cerrar %@?", terminateMessageFormat: "Esto cierra el puerto %d terminando el PID %d.", hubDescription: "Consulta los puertos de escucha activos y, con Finalizar Proceso instalado, finaliza los procesos que los utilizan", allInterfaces: "Todas las interfaces", allInterfacesHelp: "Escucha en todas las interfaces de red, así que otros dispositivos de la red podrían conectarse.",
        viewOptions: "Opciones de visualización", groupBySource: "Agrupar por origen", sortBy: "Ordenar por", sortPort: "Puerto",
        sortNewest: "Más recientes primero", show: "Mostrar", showAll: "Todo", sourceProject: "Carpetas de proyecto",
        sourceService: "Servicios en segundo plano", sourceApp: "Apps", sourceOther: "Otros", killAll: "Cerrar todo",
        killGroupTitleFormat: "¿Cerrar todo en %@?", killGroupMessage: "Estos programas se cerrarán, lo que cierra estos puertos:"
    )
    static let ca = PortManagerFeatureStrings(title: "Gestor de ports", filter: "Filtra per port, procés o PID", openFormat: "Oberts: %d", empty: "No s’ha trobat cap port en escolta", emptyHint: "Prova d’actualitzar o de canviar la cerca.", listeningCaption: "Ports en escolta", kill: "Finalitza", forceKill: "Força la finalització", loadFailed: "No s’han pogut llegir els ports en escolta. Prova d’actualitzar.", refresh: "Actualitza", copyPort: "Copia el port", copyAddress: "Copia l’adreça:port", terminateFormat: "Vols finalitzar %@?", terminateMessageFormat: "Això tanca el port %d perquè finalitza el PID %d.", hubDescription: "Mostra els ports actius en escolta i, amb la funció “Finalitza processos” instal·lada, finalitza els processos que els fan servir", allInterfaces: "Totes les interfícies", allInterfacesHelp: "En escolta a totes les interfícies de xarxa, de manera que altres dispositius de la xarxa s’hi poden connectar.",
        viewOptions: "Opcions de visualització", groupBySource: "Agrupa per origen", sortBy: "Ordena per", sortPort: "Port",
        sortNewest: "Els més nous primer", show: "Mostra", showAll: "Tot", sourceProject: "Carpetes de projecte", sourceService: "Serveis en segon pla",
        sourceApp: "Apps", sourceOther: "Altres", killAll: "Finalitza-ho tot", killGroupTitleFormat: "Vols finalitzar-ho tot a %@?",
        killGroupMessage: "Aquests programes es finalitzaran i es tancaran aquests ports:"
    )
    static let sk = PortManagerFeatureStrings(title: "Správca portov", filter: "Filtrovať podľa portu, procesu alebo PID", openFormat: "Otvorené: %d", empty: "Nenašli sa žiadne počúvajúce porty", emptyHint: "Skúste obnoviť alebo zmeniť vyhľadávanie.", listeningCaption: "Vaše počúvajúce porty", kill: "Ukončiť", forceKill: "Vynútiť ukončenie", loadFailed: "Nepodarilo sa načítať počúvajúce porty. Skúste obnoviť.", refresh: "Obnoviť", copyPort: "Kopírovať port", copyAddress: "Kopírovať adresu:port", terminateFormat: "Ukončiť %@?", terminateMessageFormat: "Týmto sa zatvorí port %d ukončením PID %d.", hubDescription: "Zobrazte aktívne počúvajúce porty a s nainštalovanou funkciou Ukončiť proces ukončite procesy, ktoré ich používajú", allInterfaces: "Všetky rozhrania", allInterfacesHelp: "Počúva na všetkých sieťových rozhraniach, takže sa môžu pripojiť aj iné zariadenia v sieti.",
        viewOptions: "Možnosti zobrazenia", groupBySource: "Zoskupiť podľa pôvodu", sortBy: "Zoradiť podľa", sortPort: "Port", sortNewest: "Najnovšie prvé",
        show: "Zobraziť", showAll: "Všetko", sourceProject: "Priečinky projektov", sourceService: "Služby na pozadí", sourceApp: "Aplikácie",
        sourceOther: "Ostatné", killAll: "Ukončiť všetko", killGroupTitleFormat: "Ukončiť všetko v %@?",
        killGroupMessage: "Tieto programy sa ukončia a tieto porty sa zatvoria:"
    )

    static let cs = PortManagerFeatureStrings(title: "Správce portů", filter: "Filtrovat podle portu, procesu nebo PID", openFormat: "Otevřené: %d", empty: "Nebyly nalezeny žádné naslouchající porty", emptyHint: "Zkuste obnovit nebo změnit vyhledávání.", listeningCaption: "Vaše naslouchající porty", kill: "Ukončit", forceKill: "Vynutit ukončení", loadFailed: "Nepodařilo se načíst naslouchající porty. Zkuste obnovit.", refresh: "Obnovit", copyPort: "Kopírovat port", copyAddress: "Kopírovat adresu:port", terminateFormat: "Ukončit %@?", terminateMessageFormat: "Tímto se zavře port %d ukončením PID %d.", hubDescription: "Zobrazte aktivní naslouchající porty a s nainstalovanou funkcí Ukončit proces ukončete procesy, které je používají", allInterfaces: "Všechna rozhraní", allInterfacesHelp: "Naslouchá na všech síťových rozhraních, takže se mohou připojit i jiná zařízení v síti.",
        viewOptions: "Možnosti zobrazení", groupBySource: "Seskupit podle původu", sortBy: "Seřadit podle", sortPort: "Port", sortNewest: "Nejnovější první",
        show: "Zobrazit", showAll: "Vše", sourceProject: "Složky projektů", sourceService: "Služby na pozadí", sourceApp: "Aplikace", sourceOther: "Ostatní",
        killAll: "Ukončit vše", killGroupTitleFormat: "Ukončit vše v %@?", killGroupMessage: "Tyto programy budou ukončeny a tyto porty se zavřou:"
    )
    static let de = PortManagerFeatureStrings(title: "Portverwaltung", filter: "Nach Port, Prozess oder PID filtern", openFormat: "%d offen", empty: "Keine lauschenden Ports gefunden", emptyHint: "Aktualisiere die Liste oder ändere die Suche.", listeningCaption: "Deine lauschenden Ports", kill: "Beenden", forceKill: "Sofort beenden", loadFailed: "Die Ports konnten nicht abgefragt werden. Versuche es erneut.", refresh: "Aktualisieren", copyPort: "Port kopieren", copyAddress: "Adresse:Port kopieren", terminateFormat: "%@ beenden?", terminateMessageFormat: "Port %d wird durch Beenden von PID %d geschlossen.", hubDescription: "Aktive lauschende Ports anzeigen und, wenn Prozess beenden installiert ist, die zugehörigen Prozesse beenden", allInterfaces: "Alle Schnittstellen", allInterfacesHelp: "Lauscht auf allen Netzwerkschnittstellen, daher können sich andere Geräte im Netzwerk möglicherweise verbinden.",
        viewOptions: "Darstellungsoptionen", groupBySource: "Nach Herkunft gruppieren", sortBy: "Sortieren nach", sortPort: "Port",
        sortNewest: "Neueste zuerst", show: "Anzeigen", showAll: "Alle", sourceProject: "Projektordner", sourceService: "Hintergrunddienste",
        sourceApp: "Apps", sourceOther: "Sonstige", killAll: "Alle beenden", killGroupTitleFormat: "Alles in %@ beenden?",
        killGroupMessage: "Diese Programme werden beendet, wodurch diese Ports geschlossen werden:"
    )
    static let fr = PortManagerFeatureStrings(title: "Gestionnaire de ports", filter: "Filtrer par port, processus ou PID", openFormat: "%d ouverts", empty: "Aucun port en écoute trouvé", emptyHint: "Actualisez ou modifiez votre recherche.", listeningCaption: "Vos ports en écoute", kill: "Quitter", forceKill: "Forcer l’arrêt", loadFailed: "Impossible de consulter les ports. Essayez d’actualiser.", refresh: "Actualiser", copyPort: "Copier le port", copyAddress: "Copier l’adresse:port", terminateFormat: "Arrêter %@ ?", terminateMessageFormat: "Le port %d sera fermé en arrêtant le PID %d.", hubDescription: "Affichez les ports en écoute actifs et, avec Forcer à quitter installé, arrêtez les processus qui les utilisent", allInterfaces: "Toutes les interfaces", allInterfacesHelp: "En écoute sur toutes les interfaces réseau, d’autres appareils du réseau peuvent donc s’y connecter.",
        viewOptions: "Options d’affichage", groupBySource: "Grouper par origine", sortBy: "Trier par", sortPort: "Port",
        sortNewest: "Les plus récents d’abord", show: "Afficher", showAll: "Tout", sourceProject: "Dossiers de projet",
        sourceService: "Services en arrière-plan", sourceApp: "Apps", sourceOther: "Autres", killAll: "Tout quitter",
        killGroupTitleFormat: "Tout arrêter dans %@ ?", killGroupMessage: "Ces programmes seront arrêtés, ce qui fermera ces ports :"
    )
    static let it = PortManagerFeatureStrings(title: "Gestore porte", filter: "Filtra per porta, processo o PID", openFormat: "%d aperte", empty: "Nessuna porta in ascolto trovata", emptyHint: "Aggiorna o modifica la ricerca.", listeningCaption: "Le tue porte in ascolto", kill: "Termina", forceKill: "Termina forzatamente", loadFailed: "Impossibile leggere le porte in ascolto. Prova ad aggiornare.", refresh: "Aggiorna", copyPort: "Copia porta", copyAddress: "Copia indirizzo:porta", terminateFormat: "Terminare %@?", terminateMessageFormat: "La porta %d verrà chiusa terminando il PID %d.", hubDescription: "Visualizza le porte in ascolto attive e, con Termina Processo installato, termina i processi che le utilizzano", allInterfaces: "Tutte le interfacce", allInterfacesHelp: "In ascolto su tutte le interfacce di rete, quindi altri dispositivi della rete potrebbero connettersi.",
        viewOptions: "Opzioni di visualizzazione", groupBySource: "Raggruppa per origine", sortBy: "Ordina per", sortPort: "Porta",
        sortNewest: "Prima i più recenti", show: "Mostra", showAll: "Tutto", sourceProject: "Cartelle di progetto", sourceService: "Servizi in background",
        sourceApp: "App", sourceOther: "Altro", killAll: "Termina tutto", killGroupTitleFormat: "Terminare tutto in %@?",
        killGroupMessage: "Questi programmi verranno terminati, chiudendo queste porte:"
    )
    static let ja = PortManagerFeatureStrings(title: "ポートマネージャー", filter: "ポート、プロセス、PIDで絞り込む", openFormat: "%d 個が開いています", empty: "待ち受けポートがありません", emptyHint: "更新するか検索条件を変更してください。", listeningCaption: "あなたの待ち受けポート", kill: "終了", forceKill: "強制終了", loadFailed: "待ち受けポートを取得できませんでした。更新してください。", refresh: "更新", copyPort: "ポートをコピー", copyAddress: "アドレス:ポートをコピー", terminateFormat: "%@を終了しますか？", terminateMessageFormat: "PID %2$dを終了してポート%1$dを閉じます。", hubDescription: "アクティブな待機ポートを確認し、「プロセスを強制終了」がインストールされていれば、それらを使用しているプロセスを終了します", allInterfaces: "すべてのインターフェイス", allInterfacesHelp: "すべてのネットワークインターフェイスで待ち受けているため、同じネットワーク上の他のデバイスから接続できる可能性があります。",
        viewOptions: "表示オプション", groupBySource: "起動元でグループ化", sortBy: "並べ替え", sortPort: "ポート", sortNewest: "新しい順", show: "表示", showAll: "すべて",
        sourceProject: "プロジェクトフォルダ", sourceService: "バックグラウンドサービス", sourceApp: "アプリ", sourceOther: "その他", killAll: "すべて終了",
        killGroupTitleFormat: "%@内のすべてを終了しますか？", killGroupMessage: "次のプログラムを終了し、これらのポートを閉じます："
    )
    static let ko = PortManagerFeatureStrings(title: "포트 관리자", filter: "포트, 프로세스 또는 PID로 필터링", openFormat: "%d개 열림", empty: "수신 대기 중인 포트가 없습니다", emptyHint: "새로 고치거나 검색어를 변경해 보세요.", listeningCaption: "내 수신 대기 포트", kill: "종료", forceKill: "강제 종료", loadFailed: "수신 대기 포트를 확인할 수 없습니다. 새로 고쳐 보세요.", refresh: "새로 고침", copyPort: "포트 복사", copyAddress: "주소:포트 복사", terminateFormat: "%@을(를) 종료할까요?", terminateMessageFormat: "PID %2$d을(를) 종료하여 포트 %1$d을(를) 닫습니다.", hubDescription: "활성 수신 대기 포트를 확인하고, 프로세스 종료가 설치되어 있으면 이를 사용하는 프로세스를 종료합니다", allInterfaces: "모든 인터페이스", allInterfacesHelp: "모든 네트워크 인터페이스에서 수신 대기 중이므로 같은 네트워크의 다른 기기가 연결할 수 있습니다.",
        viewOptions: "보기 옵션", groupBySource: "실행 출처별로 묶기", sortBy: "정렬 기준", sortPort: "포트", sortNewest: "최신 항목 먼저", show: "표시", showAll: "전체",
        sourceProject: "프로젝트 폴더", sourceService: "백그라운드 서비스", sourceApp: "앱", sourceOther: "기타", killAll: "모두 종료", killGroupTitleFormat: "%@의 모든 항목을 종료할까요?",
        killGroupMessage: "다음 프로그램을 종료하여 해당 포트를 닫습니다:"
    )
    static let zhHans = PortManagerFeatureStrings(title: "端口管理器", filter: "按端口、进程或 PID 筛选", openFormat: "%d 个开放", empty: "未找到监听端口", emptyHint: "尝试刷新或更改搜索条件。", listeningCaption: "你的监听端口", kill: "终止", forceKill: "强制终止", loadFailed: "无法读取监听端口。请尝试刷新。", refresh: "刷新", copyPort: "复制端口", copyAddress: "复制地址:端口", terminateFormat: "要终止 %@ 吗？", terminateMessageFormat: "终止 PID %2$d 将关闭端口 %1$d。", hubDescription: "查看活动的监听端口，并在已安装“结束进程”时终止使用它们的进程", allInterfaces: "所有接口", allInterfacesHelp: "正在所有网络接口上监听，同一网络中的其他设备可能可以连接。",
        viewOptions: "显示选项", groupBySource: "按来源分组", sortBy: "排序方式", sortPort: "端口", sortNewest: "最新优先", show: "显示", showAll: "全部", sourceProject: "项目文件夹",
        sourceService: "后台服务", sourceApp: "应用", sourceOther: "其他", killAll: "全部终止", killGroupTitleFormat: "要终止 %@ 中的所有程序吗？",
        killGroupMessage: "以下程序将被终止，并关闭这些端口："
    )
    static let zhTW = PortManagerFeatureStrings(title: "連接埠管理器", filter: "依連接埠、程序或 PID 篩選", openFormat: "%d 個開啟", empty: "找不到監聽中的連接埠", emptyHint: "請嘗試重新整理或變更搜尋條件。", listeningCaption: "您的監聽中連接埠", kill: "結束", forceKill: "強制結束", loadFailed: "無法讀取監聽中的連接埠。請嘗試重新整理。", refresh: "重新整理", copyPort: "複製連接埠", copyAddress: "複製位址:連接埠", terminateFormat: "要結束 %@ 嗎？", terminateMessageFormat: "結束 PID %2$d 將關閉連接埠 %1$d。", hubDescription: "檢視使用中的監聽連接埠，並在已安裝「結束處理程序」時結束使用它們的程序", allInterfaces: "所有介面", allInterfacesHelp: "正在所有網路介面上監聽，同一網路中的其他裝置可能可以連線。",
        viewOptions: "顯示選項", groupBySource: "依來源分組", sortBy: "排序方式", sortPort: "連接埠", sortNewest: "最新的在前", show: "顯示", showAll: "全部", sourceProject: "專案檔案夾",
        sourceService: "背景服務", sourceApp: "App", sourceOther: "其他", killAll: "全部結束", killGroupTitleFormat: "要結束 %@ 中的所有程序嗎？",
        killGroupMessage: "以下程序將被結束，並關閉這些連接埠："
    )
    static let zhHK = PortManagerFeatureStrings(title: "連接埠管理員", filter: "按連接埠、程序或 PID 篩選", openFormat: "%d 個開啟", empty: "找不到監聽中的連接埠", emptyHint: "請嘗試重新整理或變更搜尋條件。", listeningCaption: "您的監聽中連接埠", kill: "結束", forceKill: "強制結束", loadFailed: "無法讀取監聽中的連接埠。請嘗試重新整理。", refresh: "重新整理", copyPort: "複製連接埠", copyAddress: "複製位址:連接埠", terminateFormat: "要結束 %@ 嗎？", terminateMessageFormat: "結束 PID %2$d 會關閉連接埠 %1$d。", hubDescription: "檢視使用中的監聽連接埠，並在已安裝「結束處理程序」時結束使用它們的程序", allInterfaces: "所有介面", allInterfacesHelp: "正在所有網絡介面上監聽，同一網絡中的其他裝置可能可以連線。",
        viewOptions: "顯示選項", groupBySource: "按來源分組", sortBy: "排序方式", sortPort: "連接埠", sortNewest: "最新的在前", show: "顯示", showAll: "全部", sourceProject: "項目資料夾",
        sourceService: "背景服務", sourceApp: "App", sourceOther: "其他", killAll: "全部結束", killGroupTitleFormat: "要結束 %@ 中的所有程序嗎？",
        killGroupMessage: "以下程序會被結束，並關閉這些連接埠："
    )
}
