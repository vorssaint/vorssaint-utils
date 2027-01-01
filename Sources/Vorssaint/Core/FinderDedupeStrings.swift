// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct FinderDedupeStrings {
    let title: String
    let caption: String
    let automatic: String
    let none: String
    let closed: String
    let permission: String
    let check: String
}

extension FeatureStrings {
    static func finderDedupe(_ language: AppLanguage) -> FinderDedupeStrings {
        switch language {
        case .enUS:
            return FinderDedupeStrings(
                title: "Deduplicate Finder Windows",
                caption: "Keep one window per folder across displays and Spaces. Tabs may be affected.",
                automatic: "Automatically close new duplicates while Finder is active",
                none: "No duplicate windows found.",
                closed: "Duplicate windows closed: %d",
                permission: "Allow Finder access in Privacy & Security → Automation.",
                check: "Couldn’t confirm cleanup. Check Finder.")
        case .nl:
            return FinderDedupeStrings(
                title: "Dubbele Finder-vensters sluiten",
                caption: "Behoud één venster per map op alle schermen en Spaces. Ook tabbladen kunnen sluiten.",
                automatic: "Nieuwe duplicaten automatisch sluiten als Finder actief is",
                none: "Geen dubbele vensters gevonden.",
                closed: "Dubbele vensters gesloten: %d",
                permission: "Sta Finder toe in Privacy en beveiliging → Automatisering.",
                check: "Controleer in Finder welke vensters zijn gesloten.")
        case .ptBR:
            return FinderDedupeStrings(
                title: "Fechar janelas duplicadas do Finder",
                caption: "Mantenha uma janela por pasta entre telas e Spaces. Abas também podem ser fechadas.",
                automatic: "Fechar novas duplicatas automaticamente com o Finder ativo",
                none: "Nenhuma janela duplicada encontrada.",
                closed: "Janelas duplicadas fechadas: %d",
                permission: "Permita o acesso ao Finder em Privacidade e Segurança → Automação.",
                check: "Confira no Finder quais janelas foram fechadas.")
        case .tr:
            return FinderDedupeStrings(
                title: "Yinelenen Finder pencerelerini kapat",
                caption: "Tüm ekranlarda ve Spaces alanlarında klasör başına tek pencere tutar. Sekmeler de kapanabilir.",
                automatic: "Finder etkinken yeni kopyaları otomatik kapat",
                none: "Yinelenen pencere bulunamadı.",
                closed: "Kapatılan yinelenen pencere sayısı: %d",
                permission: "Gizlilik ve Güvenlik → Otomasyon bölümünde Finder erişimine izin verin.",
                check: "Kapanan pencereleri Finder’da kontrol edin.")
        case .ru:
            return FinderDedupeStrings(
                title: "Закрыть дубликаты окон Finder",
                caption: "Оставлять одно окно на папку на всех экранах и рабочих столах. Вкладки тоже могут закрыться.",
                automatic: "Автоматически закрывать новые дубликаты, когда Finder активен",
                none: "Дубликатов окон нет.",
                closed: "Закрыто дубликатов окон: %d",
                permission: "Разрешите доступ к Finder в разделе «Конфиденциальность и безопасность» → «Автоматизация».",
                check: "Проверьте в Finder, какие окна закрылись.")
        case .es:
            return FinderDedupeStrings(
                title: "Cerrar ventanas duplicadas del Finder",
                caption: "Conserva una ventana por carpeta entre pantallas y espacios. También pueden cerrarse pestañas.",
                automatic: "Cerrar duplicados nuevos automáticamente con el Finder activo",
                none: "No hay ventanas duplicadas.",
                closed: "Ventanas duplicadas cerradas: %d",
                permission: "Permite el acceso al Finder en Privacidad y seguridad → Automatización.",
                check: "Comprueba en el Finder qué ventanas se han cerrado.")
        case .ca:
            return FinderDedupeStrings(
                title: "Tanca les finestres duplicades del Finder",
                caption: "Conserva una finestra per carpeta entre pantalles i espais. També es poden tancar pestanyes.",
                automatic: "Tanca automàticament els duplicats nous quan el Finder estigui actiu",
                none: "No hi ha finestres duplicades.",
                closed: "Finestres duplicades tancades: %d",
                permission: "Permet accedir al Finder a Privacitat i seguretat → Automatització.",
                check: "Comprova al Finder quines finestres s’han tancat.")
        case .sk:
            return FinderDedupeStrings(
                title: "Zatvoriť duplicitné okná Findera",
                caption: "Ponechá jedno okno na priečinok na všetkých displejoch a plochách. Môžu sa zatvoriť aj taby.",
                automatic: "Automaticky zatvárať nové duplikáty, keď je Finder aktívny",
                none: "Žiadne duplicitné okná.",
                closed: "Počet zatvorených duplikátov: %d",
                permission: "Povoľte prístup k Finderu v časti Súkromie a bezpečnosť → Automatizácia.",
                check: "Skontrolujte zatvorené okná vo Finderi.")
        case .cs:
            return FinderDedupeStrings(
                title: "Zavřít duplicitní okna Finderu",
                caption: "Ponechá jedno okno na složku na všech displejích a plochách. Mohou se zavřít i panely.",
                automatic: "Automaticky zavírat nové duplicity, když je Finder aktivní",
                none: "Žádná duplicitní okna.",
                closed: "Počet zavřených duplicitních oken: %d",
                permission: "Povolte přístup k Finderu v části Soukromí a zabezpečení → Automatizace.",
                check: "Zkontrolujte zavřená okna ve Finderu.")
        case .de:
            return FinderDedupeStrings(
                title: "Doppelte Finder-Fenster schließen",
                caption: "Behält pro Ordner ein Fenster über alle Displays und Spaces hinweg. Auch Tabs können geschlossen werden.",
                automatic: "Neue Duplikate automatisch schließen, solange der Finder aktiv ist",
                none: "Keine doppelten Fenster gefunden.",
                closed: "Geschlossene doppelte Fenster: %d",
                permission: "Erlaube den Finder-Zugriff unter Datenschutz & Sicherheit → Automation.",
                check: "Prüfe im Finder, welche Fenster geschlossen wurden.")
        case .fr:
            return FinderDedupeStrings(
                title: "Fermer les fenêtres du Finder en double",
                caption: "Conserve une fenêtre par dossier sur tous les écrans et espaces. Des onglets peuvent aussi être fermés.",
                automatic: "Fermer automatiquement les nouveaux doublons quand le Finder est actif",
                none: "Aucune fenêtre en double.",
                closed: "Fenêtres en double fermées : %d",
                permission: "Autorisez le Finder dans Confidentialité et sécurité → Automatisation.",
                check: "Vérifiez dans le Finder quelles fenêtres ont été fermées.")
        case .it:
            return FinderDedupeStrings(
                title: "Chiudi le finestre duplicate del Finder",
                caption: "Mantieni una finestra per cartella su tutti gli schermi e gli spazi. Anche i pannelli potrebbero chiudersi.",
                automatic: "Chiudi i nuovi duplicati automaticamente quando il Finder è attivo",
                none: "Nessuna finestra duplicata.",
                closed: "Finestre duplicate chiuse: %d",
                permission: "Consenti l’accesso al Finder in Privacy e sicurezza → Automazione.",
                check: "Verifica nel Finder quali finestre sono state chiuse.")
        case .ja:
            return FinderDedupeStrings(
                title: "Finderの重複ウインドウを閉じる",
                caption: "すべてのディスプレイと操作スペースでフォルダごとに1つ残します。タブも閉じる場合があります。",
                automatic: "Finderの使用中に新しい重複を自動で閉じる",
                none: "重複するウインドウはありません。",
                closed: "重複したウインドウを%d個閉じました。",
                permission: "「プライバシーとセキュリティ」→「オートメーション」でFinderへのアクセスを許可してください。",
                check: "閉じたウインドウをFinderで確認してください。")
        case .ko:
            return FinderDedupeStrings(
                title: "Finder 중복 윈도우 닫기",
                caption: "모든 디스플레이와 Spaces에서 폴더당 윈도우 하나를 유지합니다. 탭도 닫힐 수 있습니다.",
                automatic: "Finder가 활성 상태일 때 새 중복 윈도우 자동 닫기",
                none: "중복 윈도우가 없습니다.",
                closed: "중복 윈도우 %d개를 닫았습니다.",
                permission: "개인정보 보호 및 보안 → 자동화에서 Finder 접근을 허용하세요.",
                check: "Finder에서 닫힌 윈도우를 확인하세요.")
        case .zhHans:
            return FinderDedupeStrings(
                title: "关闭重复的访达窗口",
                caption: "所有显示器和空间中每个文件夹仅保留一个窗口。标签页也可能被关闭。",
                automatic: "访达处于活跃状态时自动关闭新开的重复窗口",
                none: "未找到重复窗口。",
                closed: "已关闭 %d 个重复窗口。",
                permission: "请在“隐私与安全性”→“自动化”中允许访问访达。",
                check: "请在访达中检查已关闭的窗口。")
        case .zhTW:
            return FinderDedupeStrings(
                title: "關閉重複的 Finder 視窗",
                caption: "在所有顯示器和空間中，每個檔案夾只保留一個視窗。標籤頁也可能關閉。",
                automatic: "使用 Finder 時自動關閉新開的重複視窗",
                none: "找不到重複視窗。",
                closed: "已關閉 %d 個重複視窗。",
                permission: "請在「隱私權與安全性」→「自動化」中允許取用 Finder。",
                check: "請在 Finder 中確認已關閉的視窗。")
        case .zhHK:
            return FinderDedupeStrings(
                title: "關閉重複的 Finder 視窗",
                caption: "在所有顯示器和空間中，每個資料夾只保留一個視窗。分頁也可能關閉。",
                automatic: "使用 Finder 時自動關閉新開的重複視窗",
                none: "找不到重複視窗。",
                closed: "已關閉 %d 個重複視窗。",
                permission: "請在「私隱與保安」→「自動操作」中允許取用 Finder。",
                check: "請在 Finder 中確認已關閉的視窗。")
        case .uk:
            return FinderDedupeStrings(
                title: "Закрити дублікати вікон Finder",
                caption: "Залишає одне вікно на папку на всіх дисплеях і робочих столах. Вкладки також можуть закритися.",
                automatic: "Автоматично закривати нові дублікати, коли Finder активний",
                none: "Дублікатів вікон немає.",
                closed: "Закрито дублікатів вікон: %d",
                permission: "Дозвольте доступ до Finder у розділі «Приватність і безпека» → «Автоматизація».",
                check: "Перевірте у Finder, які вікна закрито.")
        }
    }
}
