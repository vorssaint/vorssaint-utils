// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct HideOnCloseStrings {
    let featureTitle: String
    let featureCaption: String
    let modeLabel: String
    let title: String
    let caption: String
    let exceptionCaption: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .ptBR:
            return Self(featureTitle: "Encerrar ou ocultar ao fechar",
                        featureCaption: "Encerre ou oculte o app ao fechar a última janela.",
                        modeLabel: "Ao fechar a última janela",
                        title: "Ocultar ao fechar",
                        caption: "O botão vermelho oculta o app em vez de fechar sua última janela. Clique com Option para fechar normalmente.",
                        exceptionCaption: "O botão vermelho mantém o comportamento padrão nestes apps.")
        default:
            return Self(featureTitle: "Quit or Hide on Close",
                        featureCaption: "Quit or hide apps when closing their last window.",
                        modeLabel: "On last window close",
                        title: "Hide on close",
                        caption: "The red button hides the app instead of closing its last window. Option-click to close normally.",
                        exceptionCaption: "Apps in this list retain their normal macOS behavior.")
        }
    }
}
