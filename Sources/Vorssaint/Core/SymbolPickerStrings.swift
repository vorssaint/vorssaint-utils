// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The icon picker's own text, the same wherever an icon is chosen.
struct SymbolPickerStrings {
    let icon: String
    let search: String
    let noResults: String
    let more: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(icon: "Icon", search: "Search icons",
                         noResults: "No icons found", more: "More icons")
        case .nl:
            return .init(icon: "Symbool", search: "Zoek symbolen",
                         noResults: "Geen symbolen gevonden", more: "Meer symbolen")
        case .ptBR:
            return .init(icon: "Ícone", search: "Buscar ícones",
                         noResults: "Nenhum ícone encontrado", more: "Mais ícones")
        case .tr:
            return .init(icon: "Simge", search: "Simge ara",
                         noResults: "Simge bulunamadı", more: "Diğer simgeler")
        case .ru:
            return .init(icon: "Значок", search: "Поиск значков",
                         noResults: "Значки не найдены", more: "Другие значки")
        case .es:
            return .init(icon: "Icono", search: "Buscar iconos",
                         noResults: "No se encontraron iconos", more: "Más iconos")
        case .ca:
            return .init(icon: "Icona", search: "Cerca icones",
                         noResults: "No s’ha trobat cap icona", more: "Més icones")
        case .sk:
            return .init(icon: "Ikona", search: "Hľadať ikony",
                         noResults: "Nenašli sa žiadne ikony", more: "Ďalšie ikony")
        case .cs:
            return .init(icon: "Ikona", search: "Hledat ikony",
                         noResults: "Žádné ikony nenalezeny", more: "Další ikony")
        case .de:
            return .init(icon: "Symbol", search: "Symbole suchen",
                         noResults: "Keine Symbole gefunden", more: "Weitere Symbole")
        case .fr:
            return .init(icon: "Icône", search: "Rechercher des icônes",
                         noResults: "Aucune icône trouvée", more: "Plus d’icônes")
        case .it:
            return .init(icon: "Icona", search: "Cerca icone",
                         noResults: "Nessuna icona trovata", more: "Altre icone")
        case .ja:
            return .init(icon: "アイコン", search: "アイコンを検索",
                         noResults: "アイコンが見つかりません", more: "その他のアイコン")
        case .ko:
            return .init(icon: "아이콘", search: "아이콘 검색",
                         noResults: "아이콘을 찾을 수 없음", more: "아이콘 더 보기")
        case .uk:
            return .init(icon: "Значок", search: "Пошук значків",
                         noResults: "Значків не знайдено", more: "Інші значки")
        case .zhHans:
            return .init(icon: "图标", search: "搜索图标",
                         noResults: "未找到图标", more: "更多图标")
        case .zhTW:
            return .init(icon: "圖像", search: "搜尋圖像",
                         noResults: "找不到圖像", more: "更多圖像")
        case .zhHK:
            return .init(icon: "圖像", search: "搜尋圖像",
                         noResults: "找不到圖像", more: "更多圖像")
        }
    }
}
