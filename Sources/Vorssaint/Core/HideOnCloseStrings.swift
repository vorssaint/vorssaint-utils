// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct HideOnCloseStrings {
    let featureTitle: String
    let featureCaption: String
    let modeLabel: String
    let title: String
    let caption: String
    let closeStep: String
    let hideStep: String
    let keyboardNote: String
    let exceptionCaption: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .ptBR:
            return Self(featureTitle: "Encerrar ou ocultar ao fechar",
                        featureCaption: "Encerre ou oculte o app ao fechar a última janela.",
                        modeLabel: "Ao fechar a última janela",
                        title: "Ocultar ao fechar",
                        caption: "O botão vermelho oculta o app em vez de fechar sua última janela. Clique com Option para fechar normalmente.",
                        closeStep: "Clique no botão vermelho para fechar as janelas. As janelas anteriores fecham normalmente.",
                        hideStep: "Ao clicar no botão vermelho da última janela, o app é ocultado sem perder o estado da janela.",
                        keyboardNote: "⌘W continua fechando a janela normalmente. Clique no botão vermelho com Option para fechar em vez de ocultar.",
                        exceptionCaption: "O botão vermelho mantém o comportamento padrão nestes apps.")
        default:
            return Self(featureTitle: "Quit or Hide on Close",
                        featureCaption: "Quit or hide apps when closing their last window.",
                        modeLabel: "On last window close",
                        title: "Hide on close",
                        caption: "The red button hides the app instead of closing its last window. Option-click to close normally.",
                        closeStep: "Click the red button to close windows. All but the last window close normally.",
                        hideStep: "Clicking the red button on the last window hides the app and preserves that window.",
                        keyboardNote: "⌘W still closes the window normally. Option-click the red button to close instead of hiding.",
                        exceptionCaption: "Apps in this list retain their normal macOS behavior.")
        }
    }
}
