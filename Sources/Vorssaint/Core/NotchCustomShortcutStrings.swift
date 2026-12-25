// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchCustomShortcutStrings {
    let title: String
    let add: String
    let edit: String
    let delete: String
    let shortcutName: String
    let shortcutNameHint: String
    let empty: String
    let name: String
    let showIn: String
    let cancel: String
    let save: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return .init(title: "Custom shortcuts", add: "Add shortcut", edit: "Edit shortcut", delete: "Delete",
                         shortcutName: "Shortcut name", shortcutNameHint: "Use the name shown in the Shortcuts app.",
                         empty: "Add a shortcut to show it in the Island and Explore.",
                         name: "Name", showIn: "Show in", cancel: "Cancel", save: "Save")
        case .nl:
            return .init(title: "Eigen opdrachten", add: "Voeg opdracht toe", edit: "Wijzig opdracht", delete: "Verwijder",
                         shortcutName: "Naam van opdracht", shortcutNameHint: "Gebruik de naam uit de app Opdrachten.",
                         empty: "Voeg een opdracht toe om deze in het eiland en Verken te tonen.",
                         name: "Naam", showIn: "Toon in", cancel: "Annuleer", save: "Bewaar")
        case .ca:
            return .init(title: "Dreceres personalitzades", add: "Afegeix una drecera", edit: "Edita la drecera", delete: "Elimina",
                         shortcutName: "Nom de la drecera", shortcutNameHint: "Fes servir el nom que apareix a l’app Dreceres.",
                         empty: "Afegeix una drecera per mostrar-la a la Dynamic Island i a Explora.",
                         name: "Nom", showIn: "Mostra a", cancel: "Cancel·la", save: "Desa")
        case .cs:
            return .init(title: "Vlastní zkratky", add: "Přidat zkratku", edit: "Upravit zkratku", delete: "Smazat",
                         shortcutName: "Název zkratky", shortcutNameHint: "Použijte název z aplikace Zkratky.",
                         empty: "Přidejte zkratku a zobrazí se na ostrově a v části Prozkoumat.",
                         name: "Název", showIn: "Zobrazit v", cancel: "Zrušit", save: "Uložit")
        case .ptBR:
            return .init(title: "Atalhos personalizados", add: "Adicionar atalho", edit: "Editar atalho", delete: "Apagar",
                         shortcutName: "Nome do atalho", shortcutNameHint: "Use o nome exibido no app Atalhos.",
                         empty: "Adicione um atalho para exibi-lo na Ilha e em Explorar.",
                         name: "Nome", showIn: "Mostrar em", cancel: "Cancelar", save: "Salvar")
        case .tr:
            return .init(title: "Özel kestirmeler", add: "Kestirme ekle", edit: "Kestirmeyi düzenle", delete: "Sil",
                         shortcutName: "Kestirme adı", shortcutNameHint: "Kestirmeler uygulamasında görünen adı kullanın.",
                         empty: "Adada ve Keşfet’te göstermek için bir kestirme ekleyin.",
                         name: "Ad", showIn: "Göster", cancel: "Vazgeç", save: "Kaydet")
        case .ru:
            return .init(title: "Свои команды", add: "Добавить команду", edit: "Изменить команду", delete: "Удалить",
                         shortcutName: "Название команды", shortcutNameHint: "Используйте название из приложения «Команды».",
                         empty: "Добавьте команду, чтобы она появилась на острове и в разделе «Обзор».",
                         name: "Имя", showIn: "Показывать в", cancel: "Отменить", save: "Сохранить")
        case .es:
            return .init(title: "Atajos personalizados", add: "Añadir atajo", edit: "Editar atajo", delete: "Eliminar",
                         shortcutName: "Nombre del atajo", shortcutNameHint: "Usa el nombre que aparece en la app Atajos.",
                         empty: "Añade un atajo para mostrarlo en la Isla y en Explorar.",
                         name: "Nombre", showIn: "Mostrar en", cancel: "Cancelar", save: "Guardar")
        case .sk:
            return .init(title: "Vlastné skratky", add: "Pridať skratku", edit: "Upraviť skratku", delete: "Odstrániť",
                         shortcutName: "Názov skratky", shortcutNameHint: "Použite názov zobrazený v apke Skratky.",
                         empty: "Pridajte skratku, aby sa zobrazila na ostrove a v časti Preskúmať.",
                         name: "Názov", showIn: "Zobraziť v", cancel: "Zrušiť", save: "Uložiť")
        case .de:
            return .init(title: "Eigene Kurzbefehle", add: "Kurzbefehl hinzufügen", edit: "Kurzbefehl bearbeiten", delete: "Löschen",
                         shortcutName: "Kurzbefehlsname", shortcutNameHint: "Verwende den Namen aus der App Kurzbefehle.",
                         empty: "Füge einen Kurzbefehl hinzu, damit er in der Insel und unter „Entdecken“ erscheint.",
                         name: "Name", showIn: "Anzeigen in", cancel: "Abbrechen", save: "Sichern")
        case .fr:
            return .init(title: "Raccourcis personnalisés", add: "Ajouter un raccourci", edit: "Modifier le raccourci", delete: "Supprimer",
                         shortcutName: "Nom du raccourci", shortcutNameHint: "Utilisez le nom affiché dans l’app Raccourcis.",
                         empty: "Ajoutez un raccourci pour l’afficher dans l’îlot et Explorer.",
                         name: "Nom", showIn: "Afficher dans", cancel: "Annuler", save: "Enregistrer")
        case .it:
            return .init(title: "Comandi rapidi personalizzati", add: "Aggiungi comando rapido", edit: "Modifica comando rapido", delete: "Elimina",
                         shortcutName: "Nome del comando rapido", shortcutNameHint: "Usa il nome mostrato nell’app Comandi Rapidi.",
                         empty: "Aggiungi un comando rapido per mostrarlo nell’isola e in Esplora.",
                         name: "Nome", showIn: "Mostra in", cancel: "Annulla", save: "Salva")
        case .ja:
            return .init(title: "カスタムショートカット", add: "ショートカットを追加", edit: "ショートカットを編集", delete: "削除",
                         shortcutName: "ショートカット名", shortcutNameHint: "ショートカットアプリに表示される名前を入力します。",
                         empty: "ショートカットを追加すると、Island と Explore に表示されます。",
                         name: "名前", showIn: "表示する場所", cancel: "キャンセル", save: "保存")
        case .ko:
            return .init(title: "사용자 설정 단축어", add: "단축어 추가", edit: "단축어 편집", delete: "삭제",
                         shortcutName: "단축어 이름", shortcutNameHint: "단축어 앱에 표시된 이름을 사용하세요.",
                         empty: "단축어를 추가하면 Island와 탐색에 표시됩니다.",
                         name: "이름", showIn: "표시 위치", cancel: "취소", save: "저장")
        case .uk:
            return .init(title: "Власні команди", add: "Додати команду", edit: "Змінити команду", delete: "Вилучити",
                         shortcutName: "Назва команди", shortcutNameHint: "Використайте назву з програми «Команди».",
                         empty: "Додайте команду, щоб вона з’явилася на острові та в розділі «Огляд».",
                         name: "Назва", showIn: "Показувати в", cancel: "Скасувати", save: "Зберегти")
        case .zhHans:
            return .init(title: "自定义快捷指令", add: "添加快捷指令", edit: "编辑快捷指令", delete: "删除",
                         shortcutName: "快捷指令名称", shortcutNameHint: "使用“快捷指令”App 中显示的名称。",
                         empty: "添加快捷指令后，它会显示在灵动岛和“探索”中。",
                         name: "名称", showIn: "显示位置", cancel: "取消", save: "保存")
        case .zhTW:
            return .init(title: "自訂捷徑", add: "加入捷徑", edit: "編輯捷徑", delete: "刪除",
                         shortcutName: "捷徑名稱", shortcutNameHint: "請使用「捷徑」App 中顯示的名稱。",
                         empty: "加入捷徑後，它會顯示在動態島和「探索」中。",
                         name: "名稱", showIn: "顯示位置", cancel: "取消", save: "儲存")
        case .zhHK:
            return .init(title: "自訂捷徑", add: "加入捷徑", edit: "編輯捷徑", delete: "刪除",
                         shortcutName: "捷徑名稱", shortcutNameHint: "請使用「捷徑」App 中顯示的名稱。",
                         empty: "加入捷徑後，它會顯示在動態島和「探索」中。",
                         name: "名稱", showIn: "顯示位置", cancel: "取消", save: "儲存")
        }
    }
}
