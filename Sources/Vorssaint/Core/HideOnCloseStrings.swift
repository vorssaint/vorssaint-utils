// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct HideOnCloseStrings {
    let title: String
    let caption: String
    let exceptions: String
    let exceptionCaption: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .ptBR:
            return Self(title: "Ocultar ao fechar",
                        caption: "O botão vermelho oculta o app em vez de fechar sua última janela. Clique com Option para fechar normalmente.",
                        exceptions: "Fechar normalmente nestes apps",
                        exceptionCaption: "O botão vermelho mantém o comportamento padrão nestes apps.")
        default:
            return Self(title: "Hide on close",
                        caption: "The red button hides the app instead of closing its last window. Option-click to close normally.",
                        exceptions: "Close normally in these apps",
                        exceptionCaption: "The red button keeps its native behavior in these apps.")
        }
    }
}
