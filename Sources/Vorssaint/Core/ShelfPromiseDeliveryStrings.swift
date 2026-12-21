// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// User-facing copy when an incoming file fails to finish saving
/// or cannot fit on the shelf after it was accepted.
struct ShelfPromiseDeliveryStrings {
    let failedTitle: String
    let failedBody: String
    let fullTitle: String
    let fullBody: String
    let okButton: String

    static func localized(_ language: AppLanguage) -> ShelfPromiseDeliveryStrings {
        switch language {
        case .enUS:
            return .init(
                failedTitle: "Couldn’t add attachment",
                failedBody: "The file never finished saving to the shelf.",
                fullTitle: "Shelf is full",
                fullBody: "The attachment finished saving but there is no room left on the shelf.",
                okButton: "OK")
        case .nl:
            return .init(
                failedTitle: "Bijlage toevoegen mislukt",
                failedBody: "Het bestand is niet volledig op de bestandsplank bewaard.",
                fullTitle: "Bestandsplank is vol",
                fullBody: "De bijlage is volledig bewaard, maar de bestandsplank heeft geen ruimte meer.",
                okButton: "OK")
        case .ptBR:
            return .init(
                failedTitle: "Não foi possível adicionar o anexo",
                failedBody: "O arquivo não terminou de ser salvo na prateleira.",
                fullTitle: "Prateleira cheia",
                fullBody: "O anexo terminou de ser salvo, mas não há espaço na prateleira.",
                okButton: "OK")
        case .tr:
            return .init(
                failedTitle: "Eklenemedi",
                failedBody: "Dosya rafa kaydedilirken tamamlanmadı.",
                fullTitle: "Raf dolu",
                fullBody: "Ek kaydedildi ancak rafta yer kalmadı.",
                okButton: "Tamam")
        case .ru:
            return .init(
                failedTitle: "Не удалось добавить вложение",
                failedBody: "Файл так и не закончил сохраняться на полку.",
                fullTitle: "Полка заполнена",
                fullBody: "Вложение сохранилось, но на полке больше нет места.",
                okButton: "OK")
        case .es:
            return .init(
                failedTitle: "No se pudo añadir el adjunto",
                failedBody: "El archivo no terminó de guardarse en la bandeja.",
                fullTitle: "Bandeja llena",
                fullBody: "El adjunto terminó de guardarse, pero no queda sitio en la bandeja.",
                okButton: "OK")
        case .ca:
            return .init(
                failedTitle: "No s’ha pogut afegir l’adjunt",
                failedBody: "L’arxiu no s’ha acabat de desar al prestatge.",
                fullTitle: "El prestatge és ple",
                fullBody: "L’adjunt s’ha acabat de desar, però no queda espai al prestatge.",
                okButton: "D’acord")
        case .sk:
            return .init(
                failedTitle: "Nepodarilo sa pridať prílohu",
                failedBody: "Ukladanie súboru na policu sa nedokončilo.",
                fullTitle: "Polica je plná",
                fullBody: "Príloha sa uložila, no na polici už nie je miesto.",
                okButton: "OK")
        case .cs:
            return .init(
                failedTitle: "Nepodařilo se přidat přílohu",
                failedBody: "Ukládání souboru na polici se nedokončilo.",
                fullTitle: "Police je plná",
                fullBody: "Příloha se uložila, ale na polici už není místo.",
                okButton: "OK")
        case .de:
            return .init(
                failedTitle: "Anhang konnte nicht hinzugefügt werden",
                failedBody: "Die Datei wurde nicht vollständig im Ablagefach gespeichert.",
                fullTitle: "Ablagefach voll",
                fullBody: "Der Anhang wurde gespeichert, aber im Ablagefach ist kein Platz mehr.",
                okButton: "OK")
        case .fr:
            return .init(
                failedTitle: "Impossible d’ajouter la pièce jointe",
                failedBody: "Le fichier n’a pas fini d’être enregistré sur l’étagère.",
                fullTitle: "Étagère pleine",
                fullBody: "La pièce jointe a fini d’être enregistrée, mais il n’y a plus de place.",
                okButton: "OK")
        case .it:
            return .init(
                failedTitle: "Impossibile aggiungere l’allegato",
                failedBody: "Il file non ha finito di salvarsi sullo scaffale.",
                fullTitle: "Scaffale pieno",
                fullBody: "L’allegato si è salvato, ma sullo scaffale non c’è più spazio.",
                okButton: "OK")
        case .ja:
            return .init(
                failedTitle: "添付ファイルを追加できませんでした",
                failedBody: "ファイルのシェルフへの保存が完了しませんでした。",
                fullTitle: "シェルフがいっぱいです",
                fullBody: "保存は完了しましたが、シェルフに空きがありません。",
                okButton: "OK")
        case .ko:
            return .init(
                failedTitle: "첨부 파일을 추가할 수 없음",
                failedBody: "파일이 선반에 완전히 저장되지 않았습니다.",
                fullTitle: "선반이 가득 참",
                fullBody: "첨부가 저장되었지만 선반에 남은 공간이 없습니다.",
                okButton: "확인")
        case .zhHans:
            return .init(
                failedTitle: "无法添加附件",
                failedBody: "文件未能完成保存到临时搁板。",
                fullTitle: "临时搁板已满",
                fullBody: "附件已保存，但临时搁板已没有空间。",
                okButton: "好")
        case .zhTW, .zhHK:
            return .init(
                failedTitle: "無法加入附件",
                failedBody: "檔案未能完成儲存到暫存架。",
                fullTitle: "暫存架已滿",
                fullBody: "附件已儲存，但暫存架已沒有空間。",
                okButton: "好")
        case .uk:
            return .init(
                failedTitle: "Не вдалося додати вкладення",
                failedBody: "Файл так і не завершив зберігання на полицю.",
                fullTitle: "Полиця заповнена",
                fullBody: "Вкладення збереглося, але на полиці більше немає місця.",
                okButton: "OK")
        case .ar:
            return .init(
                failedTitle: "تعذّرت إضافة المرفق",
                failedBody: "لم يُكمل الملف حفظه على الرف.",
                fullTitle: "الرف ممتلئ",
                fullBody: "أكمل المرفق حفظه لكن لم تبقَ مساحة على الرف.",
                okButton: "موافق")
        case .fa:
            return .init(
                failedTitle: "پیوست اضافه نشد",
                failedBody: "ذخیرهٔ فایل در قفسه هرگز تمام نشد.",
                fullTitle: "قفسه پر است",
                fullBody: "ذخیرهٔ پیوست تمام شد اما جایی در قفسه نمانده است.",
                okButton: "تأیید")
        }
    }
}

enum ShelfReplacementStrings {
    static func question(_ language: AppLanguage) -> String {
        switch language {
        case .enUS: return "A different file is here. Open it and update the Shelf?"
        case .nl: return "Hier staat een ander bestand. Openen en de bestandsplank bijwerken?"
        case .ptBR: return "Há outro arquivo neste local. Abrir e atualizar a prateleira?"
        case .tr: return "Burada başka bir dosya var. Açılsın ve raf güncellensin mi?"
        case .ru: return "Здесь другой файл. Открыть его и обновить полку?"
        case .es: return "Hay otro archivo en esta ubicación. ¿Abrirlo y actualizar la bandeja?"
        case .ca: return "Hi ha un altre arxiu aquí. Vols obrir-lo i actualitzar el prestatge?"
        case .sk: return "Na tomto mieste je iný súbor. Otvoriť ho a aktualizovať policu?"
        case .cs: return "Na tomto místě je jiný soubor. Otevřít ho a aktualizovat polici?"
        case .de: return "Hier liegt eine andere Datei. Öffnen und die Ablage aktualisieren?"
        case .fr: return "Un autre fichier se trouve ici. L’ouvrir et mettre à jour l’étagère ?"
        case .it: return "Qui si trova un altro file. Aprirlo e aggiornare lo scaffale?"
        case .ja: return "この場所には別のファイルがあります。開いてシェルフを更新しますか？"
        case .ko: return "이 위치에 다른 파일이 있습니다. 열고 선반을 업데이트할까요?"
        case .zhHans: return "此位置已有其他文件。要打开它并更新文件架吗？"
        case .zhTW, .zhHK: return "此位置有其他檔案。要打開並更新檔案架嗎？"
        case .uk: return "Тут інший файл. Відкрити його й оновити полицю?"
        case .ar: return "يوجد ملف آخر هنا. هل تريد فتحه وتحديث الرف؟"
        case .fa: return "فایل دیگری اینجا هست. باز شود و قفسه به‌روز شود؟"
        }
    }
}
