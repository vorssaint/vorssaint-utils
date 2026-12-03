// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct SoundOutputFeedbackStrings {
    let alreadySelected: String
    let rejected: String
    let unconfirmed: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS: return .init(alreadySelected: "Already selected", rejected: "Couldn’t switch output",
                                unconfirmed: "Output change not confirmed")
        case .ptBR: return .init(alreadySelected: "Já selecionada", rejected: "Não foi possível trocar a saída",
                                unconfirmed: "Mudança de saída não confirmada")
        case .tr: return .init(alreadySelected: "Zaten seçili", rejected: "Ses çıkışı değiştirilemedi",
                              unconfirmed: "Çıkış değişikliği doğrulanamadı")
        case .ru: return .init(alreadySelected: "Уже выбран", rejected: "Не удалось сменить аудиовыход",
                              unconfirmed: "Смена аудиовыхода не подтверждена")
        case .es: return .init(alreadySelected: "Ya seleccionada", rejected: "No se pudo cambiar la salida",
                              unconfirmed: "Cambio de salida sin confirmar")
        case .sk: return .init(alreadySelected: "Už vybratý", rejected: "Výstup sa nepodarilo prepnúť",
                              unconfirmed: "Zmena výstupu sa nepotvrdila")
        case .de: return .init(alreadySelected: "Bereits ausgewählt", rejected: "Ausgabewechsel fehlgeschlagen",
                              unconfirmed: "Ausgabewechsel nicht bestätigt")
        case .fr: return .init(alreadySelected: "Déjà sélectionnée", rejected: "Impossible de changer de sortie",
                              unconfirmed: "Changement de sortie non confirmé")
        case .it: return .init(alreadySelected: "Già selezionata", rejected: "Impossibile cambiare uscita",
                              unconfirmed: "Cambio di uscita non confermato")
        case .ja: return .init(alreadySelected: "選択済み", rejected: "出力を切り替えられませんでした",
                              unconfirmed: "出力の切り替えを確認できませんでした")
        case .ko: return .init(alreadySelected: "이미 선택됨", rejected: "출력을 전환할 수 없습니다",
                              unconfirmed: "출력 변경을 확인하지 못했습니다")
        case .uk: return .init(alreadySelected: "Уже вибрано", rejected: "Не вдалося змінити аудіовихід",
                              unconfirmed: "Зміну аудіовиходу не підтверджено")
        case .zhHans: return .init(alreadySelected: "已选中", rejected: "无法切换音频输出",
                                  unconfirmed: "未确认音频输出切换")
        case .zhTW, .zhHK: return .init(alreadySelected: "已選取", rejected: "無法切換音訊輸出",
                                      unconfirmed: "未確認音訊輸出切換")
        }
    }
}
