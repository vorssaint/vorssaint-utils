// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized copy for macOS global menu bar item spacing controls.
struct SystemMenuBarSpacingStrings {
    let cardTitle: String
    let rowTitle: String
    let rowCaption: String
    let systemDefaultLabel: String
    let presetTight: String
    let presetCompact: String
    let presetCozy: String
    let presetDefault: String
    let applyButton: String
    let resetButton: String
    let relaunchSelfButton: String
    let appliedCustomFormat: String
    let appliedDefaultMessage: String
    let applyFailedMessage: String

    static func localized(_ language: AppLanguage) -> SystemMenuBarSpacingStrings {
        switch language {
        case .enUS:
            return .init(
                cardTitle: "Menu bar app spacing",
                rowTitle: "Spacing between menu bar apps",
                rowCaption: "Adjust the horizontal spacing between all app icons in the macOS menu bar (default 16 pt; lower is tighter).",
                systemDefaultLabel: "System default (16 pt)",
                presetTight: "Tight",
                presetCompact: "Compact",
                presetCozy: "Cozy",
                presetDefault: "Default",
                applyButton: "Apply",
                resetButton: "Reset",
                relaunchSelfButton: "Relaunch Vorssaint",
                appliedCustomFormat: "Applied %d pt and refreshed system items. Other apps update after relaunch or sign-out.",
                appliedDefaultMessage: "Restored macOS default spacing and refreshed system items. Other apps update after relaunch or sign-out.",
                applyFailedMessage: "Could not write menu bar spacing preferences."
            )
        case .zhHans:
            return .init(
                cardTitle: "全局菜单栏 App 间距",
                rowTitle: "菜单栏各 App 图标间距",
                rowCaption: "调整 macOS 菜单栏所有应用图标之间的水平留白（默认 16 pt，数值越小越紧凑）。",
                systemDefaultLabel: "系统默认 (16 pt)",
                presetTight: "极紧",
                presetCompact: "紧凑",
                presetCozy: "适中",
                presetDefault: "默认",
                applyButton: "应用",
                resetButton: "恢复默认",
                relaunchSelfButton: "重启 Vorssaint",
                appliedCustomFormat: "已设为 %d pt，系统菜单栏已刷新；其他 App 重启或重新登录后生效。",
                appliedDefaultMessage: "已恢复 macOS 默认间距，系统菜单栏已刷新；其他 App 重启或重新登录后生效。",
                applyFailedMessage: "写入系统菜单栏间距失败。"
            )
        case .zhTW:
            return .init(
                cardTitle: "全域選單列 App 間距",
                rowTitle: "選單列各 App 圖示間距",
                rowCaption: "調整 macOS 選單列所有應用程式圖示之間的水平留白（預設 16 pt，數值越小越緊湊）。",
                systemDefaultLabel: "系統預設 (16 pt)",
                presetTight: "極緊",
                presetCompact: "緊湊",
                presetCozy: "適中",
                presetDefault: "預設",
                applyButton: "套用",
                resetButton: "重設預設值",
                relaunchSelfButton: "重新啟動 Vorssaint",
                appliedCustomFormat: "已設為 %d pt，系統選單列已重新整理；其他 App 重新啟動或重新登入後生效。",
                appliedDefaultMessage: "已恢復 macOS 預設間距，系統選單列已重新整理；其他 App 重新啟動或重新登入後生效。",
                applyFailedMessage: "寫入系統選單列間距失敗。"
            )
        case .zhHK:
            return .init(
                cardTitle: "全域選單列 App 間距",
                rowTitle: "選單列各 App 圖示間距",
                rowCaption: "調整 macOS 選單列所有應用程式圖示之間的水平留白（預設 16 pt，數值越細越緊湊）。",
                systemDefaultLabel: "系統預設 (16 pt)",
                presetTight: "極緊",
                presetCompact: "緊湊",
                presetCozy: "適中",
                presetDefault: "預設",
                applyButton: "套用",
                resetButton: "重設預設值",
                relaunchSelfButton: "重新啟動 Vorssaint",
                appliedCustomFormat: "已設為 %d pt，系統選單列已重新整理；其他 App 重新啟動或重新登入後生效。",
                appliedDefaultMessage: "已恢復 macOS 預設間距，系統選單列已重新整理；其他 App 重新啟動或重新登入後生效。",
                applyFailedMessage: "寫入系統選單列間距失敗。"
            )
        case .ja:
            return .init(
                cardTitle: "メニューバーのアプリ間隔",
                rowTitle: "メニューバーアイコンの間隔",
                rowCaption: "macOS メニューバーの全アプリアイコン間の水平余白を調整します（既定 16 pt、小さいほど狭くなります）。",
                systemDefaultLabel: "システム既定 (16 pt)",
                presetTight: "極小",
                presetCompact: "コンパクト",
                presetCozy: "やや狭い",
                presetDefault: "既定",
                applyButton: "適用",
                resetButton: "既定に戻す",
                relaunchSelfButton: "Vorssaint を再起動",
                appliedCustomFormat: "%d pt を適用しシステム項目を更新しました。他のアプリは再起動または再ログイン後に反映されます。",
                appliedDefaultMessage: "macOS 既定の間隔に戻しシステム項目を更新しました。他のアプリは再起動または再ログイン後に反映されます。",
                applyFailedMessage: "メニューバー間隔の設定を書き込めませんでした。"
            )
        case .ko:
            return .init(
                cardTitle: "메뉴 막대 앱 간격",
                rowTitle: "메뉴 막대 앱 아이콘 간격",
                rowCaption: "macOS 메뉴 막대의 모든 앱 아이콘 사이 가로 여백을 조정합니다(기본값 16 pt, 낮을수록 좁아집니다).",
                systemDefaultLabel: "시스템 기본값 (16 pt)",
                presetTight: "매우 좁게",
                presetCompact: "좁게",
                presetCozy: "보통",
                presetDefault: "기본값",
                applyButton: "적용",
                resetButton: "기본값 복원",
                relaunchSelfButton: "Vorssaint 재시작",
                appliedCustomFormat: "%d pt 적용 및 시스템 항목 새로고침 완료. 다른 앱은 재시작 또는 재로그인 후 반영됩니다.",
                appliedDefaultMessage: "macOS 기본 간격 복원 및 시스템 항목 새로고침 완료. 다른 앱은 재시작 또는 재로그인 후 반영됩니다.",
                applyFailedMessage: "메뉴 막대 간격 설정을 저장하지 못했습니다."
            )
        case .de:
            return .init(
                cardTitle: "Menüleisten-App-Abstand",
                rowTitle: "Abstand zwischen Menüleisten-Apps",
                rowCaption: "Passt den horizontalen Abstand zwischen allen App-Symbolen in der macOS-Menüleiste an (Standard 16 pt, kleiner ist enger).",
                systemDefaultLabel: "Systemstandard (16 pt)",
                presetTight: "Eng",
                presetCompact: "Kompakt",
                presetCozy: "Mittel",
                presetDefault: "Standard",
                applyButton: "Anwenden",
                resetButton: "Zurücksetzen",
                relaunchSelfButton: "Vorssaint neu starten",
                appliedCustomFormat: "%d pt angewendet und Systemelemente aktualisiert. Andere Apps übernehmen dies nach Neustart oder Abmeldung.",
                appliedDefaultMessage: "macOS-Standardabstand wiederhergestellt und Systemelemente aktualisiert. Andere Apps übernehmen dies nach Neustart oder Abmeldung.",
                applyFailedMessage: "Einstellungen für den Menüleisten-Abstand konnten nicht gespeichert werden."
            )
        case .fr:
            return .init(
                cardTitle: "Espacement des apps de la barre",
                rowTitle: "Espacement entre les icônes de la barre",
                rowCaption: "Ajuste l’espacement horizontal entre toutes les icônes de la barre des menus macOS (16 pt par défaut, plus petit est plus serré).",
                systemDefaultLabel: "Défaut système (16 pt)",
                presetTight: "Serré",
                presetCompact: "Compact",
                presetCozy: "Modéré",
                presetDefault: "Défaut",
                applyButton: "Appliquer",
                resetButton: "Réinitialiser",
                relaunchSelfButton: "Relancer Vorssaint",
                appliedCustomFormat: "%d pt appliqué et éléments système actualisés. Les autres apps se mettent à jour après relance ou reconnexion.",
                appliedDefaultMessage: "Espacement par défaut restauré et éléments système actualisés. Les autres apps se mettent à jour après relance ou reconnexion.",
                applyFailedMessage: "Impossible d’enregistrer l’espacement de la barre des menus."
            )
        case .es:
            return .init(
                cardTitle: "Espaciado de apps en la barra",
                rowTitle: "Espaciado entre apps de la barra de menús",
                rowCaption: "Ajusta el espacio horizontal entre todos los iconos de la barra de menús de macOS (16 pt por defecto, menor es más compacto).",
                systemDefaultLabel: "Predeterminado (16 pt)",
                presetTight: "Muy junto",
                presetCompact: "Compacto",
                presetCozy: "Medio",
                presetDefault: "Predeterminado",
                applyButton: "Aplicar",
                resetButton: "Restablecer",
                relaunchSelfButton: "Reiniciar Vorssaint",
                appliedCustomFormat: "Aplicados %d pt y actualizados los iconos del sistema. Las demás apps cambian al reiniciarlas o cerrar sesión.",
                appliedDefaultMessage: "Espaciado predeterminado restaurado y actualizados los iconos del sistema. Las demás apps cambian al reiniciarlas o cerrar sesión.",
                applyFailedMessage: "No se pudo guardar el espaciado de la barra de menús."
            )
        case .ptBR:
            return .init(
                cardTitle: "Espaçamento de apps na barra",
                rowTitle: "Espaçamento entre apps na barra de menus",
                rowCaption: "Ajusta o espaço horizontal entre todos os ícones da barra de menus do macOS (padrão 16 pt, menor é mais compacto).",
                systemDefaultLabel: "Padrão do sistema (16 pt)",
                presetTight: "Justo",
                presetCompact: "Compacto",
                presetCozy: "Médio",
                presetDefault: "Padrão",
                applyButton: "Aplicar",
                resetButton: "Restaurar",
                relaunchSelfButton: "Reiniciar Vorssaint",
                appliedCustomFormat: "%d pt aplicado e itens do sistema atualizados. Outros apps mudam ao reiniciar ou encerrar a sessão.",
                appliedDefaultMessage: "Espaçamento padrão restaurado e itens do sistema atualizados. Outros apps mudam ao reiniciar ou encerrar a sessão.",
                applyFailedMessage: "Não foi possível salvar o espaçamento da barra de menus."
            )
        case .it:
            return .init(
                cardTitle: "Spaziatura app barra dei menu",
                rowTitle: "Spaziatura tra le app nella barra dei menu",
                rowCaption: "Regola la distanza orizzontale tra tutte le icone nella barra dei menu di macOS (predefinito 16 pt, valori minori sono più compatti).",
                systemDefaultLabel: "Predefinito (16 pt)",
                presetTight: "Stretta",
                presetCompact: "Compatta",
                presetCozy: "Media",
                presetDefault: "Predefinita",
                applyButton: "Applica",
                resetButton: "Ripristina",
                relaunchSelfButton: "Riavvia Vorssaint",
                appliedCustomFormat: "Applicati %d pt e aggiornati gli elementi di sistema. Le altre app si aggiornano al riavvio o nuovo accesso.",
                appliedDefaultMessage: "Ripristinata la spaziatura predefinita e aggiornati gli elementi di sistema. Le altre app si aggiornano al riavvio o nuovo accesso.",
                applyFailedMessage: "Impossibile salvare la spaziatura della barra dei menu."
            )
        case .nl:
            return .init(
                cardTitle: "Menubalk-app-afstand",
                rowTitle: "Afstand tussen menubalk-apps",
                rowCaption: "Past de horizontale ruimte tussen alle app-symbolen in de macOS-menubalk aan (standaard 16 pt, lager is compacter).",
                systemDefaultLabel: "Systeemstandaard (16 pt)",
                presetTight: "Strak",
                presetCompact: "Compact",
                presetCozy: "Gemiddeld",
                presetDefault: "Standaard",
                applyButton: "Toepassen",
                resetButton: "Herstel",
                relaunchSelfButton: "Vorssaint herstarten",
                appliedCustomFormat: "%d pt toegepast en systeemitems vernieuwd. Andere apps passen zich aan na herstart of opnieuw inloggen.",
                appliedDefaultMessage: "Standaardafstand hersteld en systeemitems vernieuwd. Andere apps passen zich aan na herstart of opnieuw inloggen.",
                applyFailedMessage: "Kan menubalkafstand niet opslaan."
            )
        case .ru:
            return .init(
                cardTitle: "Интервал значков в строке меню",
                rowTitle: "Интервал между приложениями в строке меню",
                rowCaption: "Настраивает горизонтальный отступ между всеми значками в строке меню macOS (по умолчанию 16 pt, меньше значит плотнее).",
                systemDefaultLabel: "По умолчанию (16 pt)",
                presetTight: "Плотный",
                presetCompact: "Компактный",
                presetCozy: "Средний",
                presetDefault: "Стандарт",
                applyButton: "Применить",
                resetButton: "Сбросить",
                relaunchSelfButton: "Перезапустить Vorssaint",
                appliedCustomFormat: "Применено %d pt, системные значки обновлены. Остальные приложения обновятся после перезапуска или повторного входа.",
                appliedDefaultMessage: "Восстановлен стандартный интервал, системные значки обновлены. Остальные приложения обновятся после перезапуска или повторного входа.",
                applyFailedMessage: "Не удалось сохранить интервал строки меню."
            )
        case .uk:
            return .init(
                cardTitle: "Інтервал програм на смузі меню",
                rowTitle: "Інтервал між значками на смузі меню",
                rowCaption: "Налаштовує горизонтальний відступ між усіма значками на смузі меню macOS (типово 16 pt, менше означає щільніше).",
                systemDefaultLabel: "Типово (16 pt)",
                presetTight: "Щільний",
                presetCompact: "Компактний",
                presetCozy: "Середній",
                presetDefault: "Типовий",
                applyButton: "Застосувати",
                resetButton: "Скинути",
                relaunchSelfButton: "Перезапустити Vorssaint",
                appliedCustomFormat: "Застосовано %d pt, системні елементи оновлено. Інші програми оновляться після перезапуску або повторного входу.",
                appliedDefaultMessage: "Відновлено типовий інтервал, системні елементи оновлено. Інші програми оновляться після перезапуску або повторного входу.",
                applyFailedMessage: "Не вдалося зберегти інтервал смуги меню."
            )
        case .tr:
            return .init(
                cardTitle: "Menü çubuğu uygulama aralığı",
                rowTitle: "Menü çubuğu uygulamaları arası boşluk",
                rowCaption: "macOS menü çubuğundaki tüm uygulama simgeleri arasındaki yatay boşluğu ayarlar (varsayılan 16 pt, düşük değer daha sıkıdır).",
                systemDefaultLabel: "Sistem varsayılanı (16 pt)",
                presetTight: "Çok sıkı",
                presetCompact: "Sıkışık",
                presetCozy: "Orta",
                presetDefault: "Varsayılan",
                applyButton: "Uygula",
                resetButton: "Sıfırla",
                relaunchSelfButton: "Vorssaint’i yeniden başlat",
                appliedCustomFormat: "%d pt uygulandı ve sistem öğeleri yenilendi. Diğer uygulamalar yeniden başlatıldığında veya oturum yeniden açıldığında güncellenir.",
                appliedDefaultMessage: "Varsayılan aralık geri yüklendi ve sistem öğeleri yenilendi. Diğer uygulamalar yeniden başlatıldığında veya oturum yeniden açıldığında güncellenir.",
                applyFailedMessage: "Menü çubuğu aralığı tercihleri yazılamadı."
            )
        case .ca:
            return .init(
                cardTitle: "Espaiat d’apps a la barra",
                rowTitle: "Espaiat entre apps a la barra de menús",
                rowCaption: "Ajusta l’espai horitzontal entre totes les icones de la barra de menús de macOS (16 pt per defecte, menor és més compacte).",
                systemDefaultLabel: "Per defecte (16 pt)",
                presetTight: "Molt junt",
                presetCompact: "Compacte",
                presetCozy: "Mitjà",
                presetDefault: "Per defecte",
                applyButton: "Aplica",
                resetButton: "Restableix",
                relaunchSelfButton: "Reinicia Vorssaint",
                appliedCustomFormat: "Aplicats %d pt i actualitzats els elements del sistema. La resta d’apps s’actualitzen en reiniciar o tornar a iniciar sessió.",
                appliedDefaultMessage: "Restablert l’espaiat per defecte i actualitzats els elements del sistema. La resta d’apps s’actualitzen en reiniciar o tornar a iniciar sessió.",
                applyFailedMessage: "No s’ha pogut desar l’espaiat de la barra de menús."
            )
        case .cs:
            return .init(
                cardTitle: "Rozestup aplikací v řádku nabídek",
                rowTitle: "Rozestup mezi aplikacemi v řádku nabídek",
                rowCaption: "Upraví vodorovný rozestup mezi všemi ikonami v řádku nabídek macOS (výchozí 16 pt, nižší hodnota je těsnější).",
                systemDefaultLabel: "Výchozí systémové (16 pt)",
                presetTight: "Těsný",
                presetCompact: "Kompaktní",
                presetCozy: "Střední",
                presetDefault: "Výchozí",
                applyButton: "Použít",
                resetButton: "Obnovit",
                relaunchSelfButton: "Restartovat Vorssaint",
                appliedCustomFormat: "Nastaveno %d pt a systémové prvky obnoveny. Ostatní aplikace se upraví po restartu nebo odhlášení.",
                appliedDefaultMessage: "Výchozí rozestup obnoven a systémové prvky aktualizovány. Ostatní aplikace se upraví po restartu nebo odhlášení.",
                applyFailedMessage: "Rozestup řádku nabídek se nepodařilo uložit."
            )
        case .sk:
            return .init(
                cardTitle: "Rozstup aplikácií v lište s ponukami",
                rowTitle: "Rozstup medzi aplikáciami v lište s ponukami",
                rowCaption: "Upraví vodorovný rozstup medzi všetkými ikonami v lište s ponukami macOS (predvolené 16 pt, nižšia hodnota je tesnejšia).",
                systemDefaultLabel: "Predvolené systémové (16 pt)",
                presetTight: "Tesný",
                presetCompact: "Kompaktný",
                presetCozy: "Stredný",
                presetDefault: "Predvolené",
                applyButton: "Použiť",
                resetButton: "Obnoviť",
                relaunchSelfButton: "Reštartovať Vorssaint",
                appliedCustomFormat: "Nastavených %d pt a systémové prvky obnovené. Ostatné aplikácie sa upravia po reštarte alebo odhlásení.",
                appliedDefaultMessage: "Predvolený rozstup obnovený a systémové prvky aktualizované. Ostatné aplikácie sa upravia po reštarte alebo odhlásení.",
                applyFailedMessage: "Rozstup lišty s ponukami sa nepodarilo uložiť."
            )
        }
    }
}
