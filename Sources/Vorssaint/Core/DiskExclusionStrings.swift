// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct DiskExclusionStrings {
    let listTitle: String
    let addButton: String
    let otherDrive: String
    let removeButton: String
    let customPlaceholder: String
    let caption: String
}

extension FeatureStrings {
    static func diskExclusions(_ language: AppLanguage) -> DiskExclusionStrings {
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
        case .ar: return .ar
        case .fa: return .fa
        }
    }
}

extension DiskExclusionStrings {
    static let enUS = DiskExclusionStrings(
        listTitle: "Excluded drives",
        addButton: "Add drive…",
        otherDrive: "Other drive name…",
        removeButton: "Remove",
        customPlaceholder: "Drive or volume name",
        caption: "Drives in this list are never unmounted when using Eject all disks."
    )

    static let nl = DiskExclusionStrings(
        listTitle: "Uitgesloten schijven",
        addButton: "Voeg schijf toe…",
        otherDrive: "Andere schijfnaam…",
        removeButton: "Verwijder",
        customPlaceholder: "Naam van schijf of volume",
        caption: "Schijven in deze lijst worden nooit ontkoppeld met ‘Verwijder alle schijven’."
    )

    static let ptBR = DiskExclusionStrings(
        listTitle: "Discos excluídos",
        addButton: "Adicionar disco…",
        otherDrive: "Outro nome de disco…",
        removeButton: "Remover",
        customPlaceholder: "Nome do disco ou volume",
        caption: "Os discos nesta lista nunca são desmontados ao ejetar todos os discos."
    )

    static let tr = DiskExclusionStrings(
        listTitle: "Hariç tutulan sürücüler",
        addButton: "Sürücü ekle…",
        otherDrive: "Diğer sürücü adı…",
        removeButton: "Kaldır",
        customPlaceholder: "Sürücü veya birim adı",
        caption: "Bu listedeki sürücüler Tüm diskleri çıkar kullanılırken hiçbir zaman çıkarılmaz."
    )

    static let ru = DiskExclusionStrings(
        listTitle: "Исключённые диски",
        addButton: "Добавить диск…",
        otherDrive: "Другое имя диска…",
        removeButton: "Удалить",
        customPlaceholder: "Имя диска или тома",
        caption: "Диски из этого списка никогда не извлекаются при действии «Извлечь все диски»."
    )

    static let es = DiskExclusionStrings(
        listTitle: "Discos excluidos",
        addButton: "Añadir disco…",
        otherDrive: "Otro nombre de disco…",
        removeButton: "Quitar",
        customPlaceholder: "Nombre del disco o volumen",
        caption: "Los discos de esta lista nunca se expulsan al expulsar todos los discos."
    )

    static let ca = DiskExclusionStrings(
        listTitle: "Discos exclosos",
        addButton: "Afegeix un disc…",
        otherDrive: "Un altre nom de disc…",
        removeButton: "Elimina",
        customPlaceholder: "Nom del disc o volum",
        caption: "Els discos d’aquesta llista no es desmunten mai quan fas servir “Expulsa tots els discos”."
    )

    static let sk = DiskExclusionStrings(
        listTitle: "Vylúčené disky",
        addButton: "Pridať disk…",
        otherDrive: "Iný názov disku…",
        removeButton: "Odstrániť",
        customPlaceholder: "Názov disku alebo zväzku",
        caption: "Disky v tomto zozname sa nikdy neodpoja pri použití Vysunúť všetky disky."
    )

    static let cs = DiskExclusionStrings(
        listTitle: "Vyloučené disky",
        addButton: "Přidat disk…",
        otherDrive: "Jiný název disku…",
        removeButton: "Odstranit",
        customPlaceholder: "Název disku nebo svazku",
        caption: "Disky v tomto seznamu se nikdy neodpojí při použití Vysunout všechny disky."
    )

    static let de = DiskExclusionStrings(
        listTitle: "Ausgenommene Laufwerke",
        addButton: "Laufwerk hinzufügen…",
        otherDrive: "Anderer Laufwerksname…",
        removeButton: "Entfernen",
        customPlaceholder: "Laufwerks- oder Volumename",
        caption: "Laufwerke in dieser Liste werden beim Auswerfen aller Festplatten niemals ausgeworfen."
    )

    static let fr = DiskExclusionStrings(
        listTitle: "Disques exclus",
        addButton: "Ajouter un disque…",
        otherDrive: "Autre nom de disque…",
        removeButton: "Retirer",
        customPlaceholder: "Nom du disque ou volume",
        caption: "Les disques de cette liste ne sont jamais éjectés lors de l’éjection de tous les disques."
    )

    static let it = DiskExclusionStrings(
        listTitle: "Dischi esclusi",
        addButton: "Aggiungi disco…",
        otherDrive: "Altro nome del disco…",
        removeButton: "Rimuovi",
        customPlaceholder: "Nome del disco o volume",
        caption: "I dischi in questo elenco non vengono mai espulsi quando si espellono tutti i dischi."
    )

    static let ja = DiskExclusionStrings(
        listTitle: "除外するドライブ",
        addButton: "ドライブを追加…",
        otherDrive: "その他のドライブ名…",
        removeButton: "削除",
        customPlaceholder: "ドライブまたはボリューム名",
        caption: "このリストにあるドライブは「すべてのディスクを取り出す」を実行しても取り出されません。"
    )

    static let ko = DiskExclusionStrings(
        listTitle: "제외된 드라이브",
        addButton: "드라이브 추가…",
        otherDrive: "다른 드라이브 이름…",
        removeButton: "제거",
        customPlaceholder: "드라이브 또는 볼륨 이름",
        caption: "이 목록에 있는 드라이브는 모든 디스크 추출 시 추출되지 않습니다."
    )

    static let zhHans = DiskExclusionStrings(
        listTitle: "排除的驱动器",
        addButton: "添加驱动器…",
        otherDrive: "其他驱动器名称…",
        removeButton: "移除",
        customPlaceholder: "驱动器或宗卷名称",
        caption: "使用“推出所有磁盘”时，此列表中的驱动器绝不会被推出。"
    )

    static let zhTW = DiskExclusionStrings(
        listTitle: "排除的磁碟機",
        addButton: "加入磁碟機…",
        otherDrive: "其他磁碟機名稱…",
        removeButton: "移除",
        customPlaceholder: "磁碟機或卷宗名稱",
        caption: "使用「退出所有磁碟」時，此列表中的磁碟機絕不會被退出。"
    )

    static let zhHK = DiskExclusionStrings(
        listTitle: "排除的磁碟機",
        addButton: "加入磁碟機…",
        otherDrive: "其他磁碟機名稱…",
        removeButton: "移除",
        customPlaceholder: "磁碟機或宗卷名稱",
        caption: "使用「推出所有磁碟」時，此清單中的磁碟機絕不會被推出。"
    )
    static let uk = DiskExclusionStrings(
        listTitle: "Виключені диски",
        addButton: "Додати диск…",
        otherDrive: "Інша назва диска…",
        removeButton: "Видалити",
        customPlaceholder: "Назва диска або тому",
        caption: "Диски з цього списку ніколи не демонтуються при використанні «Вийняти всі диски»."
    )

    static let ar = DiskExclusionStrings(
        listTitle: "الأقراص المستثناة",
        addButton: "إضافة قرص…",
        otherDrive: "اسم قرص آخر…",
        removeButton: "إزالة",
        customPlaceholder: "اسم القرص أو الوحدة",
        caption: "لا تُفصل الأقراص الموجودة في هذه القائمة أبدًا عند استخدام “إخراج كل الأقراص”."
    )

    static let fa = DiskExclusionStrings(
        listTitle: "درایوهای مستثنا",
        addButton: "افزودن درایو…",
        otherDrive: "نام درایو دیگر…",
        removeButton: "حذف",
        customPlaceholder: "نام درایو یا حجم",
        caption: "درایوهای این فهرست هنگام “بیرون دادن همهٔ دیسک‌ها” هرگز جدا نمی‌شوند.")
}
