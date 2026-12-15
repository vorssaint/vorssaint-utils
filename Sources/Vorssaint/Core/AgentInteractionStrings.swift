// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentInteractionStrings {
    let title: String
    let setupHint: String
    let privacyHint: String
    let install: String
    let uninstall: String
    let installed: String
    let notInstalled: String
    let installationFailed: String
    let connectionFailed: String
    let defaultProfileHint: String
    let restartHint: String
}

extension FeatureStrings {
    static func agentInteraction(_ language: AppLanguage) -> AgentInteractionStrings {
        switch language {
        case .enUS: return AgentInteractionStrings(
            title: "Monitor agent sessions",
            setupHint: "When a session needs attention, its card glows in the agent’s color.",
            privacyHint: "Session details stay in memory on this Mac.",
            install: "Install integration", uninstall: "Remove integration",
            installed: "Integration installed", notInstalled: "Integration not installed",
            installationFailed: "Could not update the integration. Check that the agent settings are valid and writable, then try again.",
            connectionFailed: "Could not connect to the session monitor.",
            defaultProfileHint: "This connection uses the default Claude Code profile.",
            restartHint: "Restart agent sessions after installing or removing an integration.")
        case .nl: return AgentInteractionStrings(
            title: "Agentsessies volgen",
            setupHint: "Als een sessie je aandacht vraagt, licht de kaart op in de kleur van de agent.",
            privacyHint: "De sessiegegevens blijven in het geheugen van deze Mac.",
            install: "Integratie installeren", uninstall: "Integratie verwijderen",
            installed: "Integratie geïnstalleerd", notInstalled: "Integratie niet geïnstalleerd",
            installationFailed: "De integratie kon niet worden bijgewerkt. Controleer of de agentinstellingen geldig zijn en of je ze kunt wijzigen. Probeer het daarna opnieuw.",
            connectionFailed: "Kan geen verbinding maken met de sessiemonitor.",
            defaultProfileHint: "Deze verbinding gebruikt het standaardprofiel van Claude Code.",
            restartHint: "Herstart de agentsessies nadat je een integratie hebt geïnstalleerd of verwijderd.")
        case .cs: return AgentInteractionStrings(
            title: "Sledovat relace agentů",
            setupHint: "Když relace vyžaduje vaši pozornost, její karta se rozsvítí barvou agenta.",
            privacyHint: "Podrobnosti o relacích zůstávají v paměti tohoto Macu.",
            install: "Nainstalovat integraci", uninstall: "Odebrat integraci",
            installed: "Integrace je nainstalovaná", notInstalled: "Integrace není nainstalovaná",
            installationFailed: "Integraci se nepodařilo aktualizovat. Zkontrolujte, zda jsou nastavení agenta platná a máte právo je měnit, a zkuste to znovu.",
            connectionFailed: "Nepodařilo se připojit k monitoru relací.",
            defaultProfileHint: "Toto připojení používá výchozí profil Claude Code.",
            restartHint: "Po instalaci nebo odebrání integrace restartujte relace agenta.")
        case .ca: return AgentInteractionStrings(
            title: "Segueix les sessions dels agents",
            setupHint: "Quan una sessió requereix la teva atenció, la seva targeta s’il·lumina amb el color de l’agent.",
            privacyHint: "Les dades de les sessions es mantenen a la memòria d’aquest Mac.",
            install: "Instal·la la integració", uninstall: "Elimina la integració",
            installed: "Integració instal·lada", notInstalled: "Integració no instal·lada",
            installationFailed: "No s’ha pogut actualitzar la integració. Comprova que els ajustos de l’agent siguin vàlids i que els puguis modificar. Després, torna-ho a provar.",
            connectionFailed: "No s’ha pogut connectar amb el monitor de sessions.",
            defaultProfileHint: "Aquesta connexió fa servir el perfil per omissió del Claude Code.",
            restartHint: "Reinicia les sessions de l’agent després d’instal·lar o eliminar una integració.")
        case .ptBR: return AgentInteractionStrings(
            title: "Monitorar sessões dos agentes",
            setupHint: "Quando uma sessão precisa de atenção, o cartão dela se ilumina na cor do agente.",
            privacyHint: "Os detalhes das sessões ficam na memória deste Mac.",
            install: "Instalar integração", uninstall: "Remover integração",
            installed: "Integração instalada", notInstalled: "Integração não instalada",
            installationFailed: "Não foi possível atualizar a integração. Confira se os ajustes do agente são válidos e graváveis e tente novamente.",
            connectionFailed: "Não foi possível conectar ao monitor de sessões.",
            defaultProfileHint: "Esta conexão usa o perfil padrão do Claude Code.",
            restartHint: "Reinicie as sessões do agente após instalar ou remover uma integração.")
        case .es: return AgentInteractionStrings(
            title: "Seguir las sesiones de los agentes",
            setupHint: "Cuando una sesión requiere tu atención, su tarjeta se ilumina con el color del agente.",
            privacyHint: "Los detalles de las sesiones permanecen en la memoria de este Mac.",
            install: "Instalar integración", uninstall: "Eliminar integración",
            installed: "Integración instalada", notInstalled: "Integración no instalada",
            installationFailed: "No se pudo actualizar la integración. Comprueba que los ajustes del agente sean válidos y modificables.",
            connectionFailed: "No se pudo conectar con el monitor de sesiones.",
            defaultProfileHint: "Esta conexión utiliza el perfil predeterminado de Claude Code.",
            restartHint: "Reinicia las sesiones del agente después de instalar o eliminar una integración.")
        case .sk: return AgentInteractionStrings(
            title: "Sledovať relácie agentov",
            setupHint: "Keď relácia vyžaduje vašu pozornosť, jej karta sa rozsvieti farbou agenta.",
            privacyHint: "Podrobnosti o reláciách zostávajú v pamäti tohto Macu.",
            install: "Nainštalovať integráciu", uninstall: "Odstrániť integráciu",
            installed: "Integrácia je nainštalovaná", notInstalled: "Integrácia nie je nainštalovaná",
            installationFailed: "Integráciu sa nepodarilo aktualizovať. Skontrolujte, či sú nastavenia agenta platné a zapisovateľné.",
            connectionFailed: "Nepodarilo sa pripojiť k monitoru relácií.",
            defaultProfileHint: "Toto pripojenie používa predvolený profil Claude Code.",
            restartHint: "Po inštalácii alebo odstránení integrácie reštartujte relácie agenta.")
        case .de: return AgentInteractionStrings(
            title: "Agentensitzungen verfolgen",
            setupHint: "Wenn eine Sitzung deine Aufmerksamkeit benötigt, leuchtet ihre Karte in der Farbe des Agenten.",
            privacyHint: "Sitzungsdetails bleiben im Arbeitsspeicher dieses Macs.",
            install: "Integration installieren", uninstall: "Integration entfernen",
            installed: "Integration installiert", notInstalled: "Integration nicht installiert",
            installationFailed: "Die Integration konnte nicht aktualisiert werden. Prüfe, ob die Agenteneinstellungen gültig und beschreibbar sind.",
            connectionFailed: "Die Verbindung zur Sitzungsüberwachung ist fehlgeschlagen.",
            defaultProfileHint: "Diese Verbindung verwendet das Standardprofil von Claude Code.",
            restartHint: "Starte Agentensitzungen nach dem Installieren oder Entfernen einer Integration neu.")
        case .fr: return AgentInteractionStrings(
            title: "Suivre les sessions des agents",
            setupHint: "Quand une session demande votre attention, sa carte s’éclaire dans la couleur de l’agent.",
            privacyHint: "Les détails des sessions restent en mémoire sur ce Mac.",
            install: "Installer l’intégration", uninstall: "Retirer l’intégration",
            installed: "Intégration installée", notInstalled: "Intégration non installée",
            installationFailed: "Impossible de mettre à jour l’intégration. Vérifiez que les réglages de l’agent sont valides et modifiables.",
            connectionFailed: "Impossible de se connecter au suivi des sessions.",
            defaultProfileHint: "Cette connexion utilise le profil Claude Code par défaut.",
            restartHint: "Redémarrez les sessions de l’agent après l’installation ou le retrait d’une intégration.")
        case .it: return AgentInteractionStrings(
            title: "Monitora le sessioni degli agenti",
            setupHint: "Quando una sessione richiede la tua attenzione, la sua scheda si illumina con il colore dell’agente.",
            privacyHint: "I dettagli delle sessioni rimangono nella memoria di questo Mac.",
            install: "Installa integrazione", uninstall: "Rimuovi integrazione",
            installed: "Integrazione installata", notInstalled: "Integrazione non installata",
            installationFailed: "Impossibile aggiornare l’integrazione. Verifica che le impostazioni dell’agente siano valide e modificabili.",
            connectionFailed: "Impossibile connettersi al monitor delle sessioni.",
            defaultProfileHint: "Questa connessione usa il profilo predefinito di Claude Code.",
            restartHint: "Riavvia le sessioni dell’agente dopo aver installato o rimosso un’integrazione.")
        case .ja: return AgentInteractionStrings(
            title: "エージェントのセッションを監視",
            setupHint: "確認が必要なセッションのカードは、エージェントの色で光ります。",
            privacyHint: "セッションの詳細はこのMacのメモリに保持されます。",
            install: "連携をインストール", uninstall: "連携を削除",
            installed: "連携をインストール済み", notInstalled: "連携は未インストール",
            installationFailed: "連携を更新できませんでした。エージェントの設定が有効で書き込み可能か確認してください。",
            connectionFailed: "セッションモニタに接続できませんでした。",
            defaultProfileHint: "この接続は Claude Code のデフォルトプロファイルを使用します。",
            restartHint: "連携のインストールまたは削除後にエージェントのセッションを再起動してください。")
        case .ko: return AgentInteractionStrings(
            title: "에이전트 세션 모니터링",
            setupHint: "확인이 필요한 세션의 카드는 에이전트 색상으로 빛납니다.",
            privacyHint: "세션 정보는 이 Mac의 메모리에 유지됩니다.",
            install: "연동 설치", uninstall: "연동 제거",
            installed: "연동 설치됨", notInstalled: "연동 설치되지 않음",
            installationFailed: "연동을 업데이트할 수 없습니다. 에이전트 설정이 유효하고 쓰기 가능한지 확인하세요.",
            connectionFailed: "세션 모니터에 연결할 수 없습니다.",
            defaultProfileHint: "이 연결은 Claude Code의 기본 프로필을 사용합니다.",
            restartHint: "연동을 설치하거나 제거한 후 에이전트 세션을 다시 시작하세요.")
        case .zhHans: return AgentInteractionStrings(
            title: "监控智能体会话",
            setupHint: "会话需要关注时，会话卡片会以对应智能体的颜色发光。",
            privacyHint: "会话详情仅保存在此 Mac 的内存中。",
            install: "安装集成", uninstall: "移除集成",
            installed: "已安装集成", notInstalled: "未安装集成",
            installationFailed: "无法更新集成。请检查代理设置是否有效且可写入。",
            connectionFailed: "无法连接会话监视器。",
            defaultProfileHint: "此连接使用 Claude Code 的默认配置。",
            restartHint: "安装或移除集成后，请重新启动代理会话。")
        case .tr: return AgentInteractionStrings(
            title: "Ajan oturumlarını izle",
            setupHint: "Bir oturum ilgini beklediğinde kartı ajanın renginde parlar.",
            privacyHint: "Oturum ayrıntıları bu Mac’in belleğinde kalır.",
            install: "Entegrasyonu yükle", uninstall: "Entegrasyonu kaldır",
            installed: "Entegrasyon yüklü", notInstalled: "Entegrasyon yüklü değil",
            installationFailed: "Entegrasyon güncellenemedi. Ajan ayarlarının geçerli ve yazılabilir olduğunu kontrol edin.",
            connectionFailed: "Oturum izleyicisine bağlanılamadı.",
            defaultProfileHint: "Bu bağlantı, varsayılan Claude Code profilini kullanır.",
            restartHint: "Entegrasyon yükledikten veya kaldırdıktan sonra ajan oturumlarını yeniden başlatın.")
        case .ru: return AgentInteractionStrings(
            title: "Отслеживать сеансы агентов",
            setupHint: "Когда сеанс требует внимания, его карточка подсвечивается цветом агента.",
            privacyHint: "Сведения о сеансах остаются в памяти этого Mac.",
            install: "Установить интеграцию", uninstall: "Удалить интеграцию",
            installed: "Интеграция установлена", notInstalled: "Интеграция не установлена",
            installationFailed: "Не удалось обновить интеграцию. Проверьте, что настройки агента корректны и доступны для записи.",
            connectionFailed: "Не удалось подключиться к монитору сеансов.",
            defaultProfileHint: "Это подключение использует профиль Claude Code по умолчанию.",
            restartHint: "Перезапустите сеансы агента после установки или удаления интеграции.")
        case .uk: return AgentInteractionStrings(
            title: "Відстежувати сеанси агентів",
            setupHint: "Коли сеанс потребує уваги, його картка підсвічується кольором агента.",
            privacyHint: "Відомості про сеанси залишаються в пам’яті цього Mac.",
            install: "Установити інтеграцію", uninstall: "Видалити інтеграцію",
            installed: "Інтеграцію встановлено", notInstalled: "Інтеграцію не встановлено",
            installationFailed: "Не вдалося оновити інтеграцію. Перевірте правильність і доступність налаштувань агента для запису.",
            connectionFailed: "Не вдалося під’єднатися до монітора сеансів.",
            defaultProfileHint: "Це підключення використовує типовий профіль Claude Code.",
            restartHint: "Перезапустіть сеанси агента після встановлення або видалення інтеграції.")
        case .zhTW: return AgentInteractionStrings(
            title: "監看代理程式工作階段",
            setupHint: "工作階段需要留意時，卡片會以代理程式的顏色發光。",
            privacyHint: "工作階段詳細資訊僅保留在這部 Mac 的記憶體中。",
            install: "安裝整合", uninstall: "移除整合",
            installed: "已安裝整合", notInstalled: "未安裝整合",
            installationFailed: "無法更新整合。請檢查代理程式設定是否有效且可寫入。",
            connectionFailed: "無法連接工作階段監視器。",
            defaultProfileHint: "此連線使用 Claude Code 的預設設定檔。",
            restartHint: "安裝或移除整合後，請重新啟動代理程式工作階段。")
        case .zhHK: return AgentInteractionStrings(
            title: "監察代理程式工作階段",
            setupHint: "工作階段需要留意時，卡片會以代理程式的顏色發光。",
            privacyHint: "工作階段詳情只會保留在這部 Mac 的記憶體中。",
            install: "安裝整合", uninstall: "移除整合",
            installed: "已安裝整合", notInstalled: "未安裝整合",
            installationFailed: "無法更新整合。請檢查代理程式設定是否有效及可寫入。",
            connectionFailed: "無法連接工作階段監察器。",
            defaultProfileHint: "此連線使用 Claude Code 的預設設定檔。",
            restartHint: "安裝或移除整合後，請重新啟動代理程式工作階段。")
        }
    }
}
