// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FocusGuardStrings {
    let name: String
    let description: String
    let enable: String
    let enableCaption: String
    let recentTitle: String
    let recentEmpty: String
    let allow: String
    let allowedTitle: String
    let allowedCaption: String
    let allowedEmpty: String
}

extension FeatureStrings {
    /// Trial: English everywhere until the wording settles.
    static func focusGuard(_ language: AppLanguage) -> FocusGuardStrings {
        FocusGuardStrings(
            name: "Focus guard",
            description: "Stops apps from jumping in front of what you are doing.",
            enable: "Stop apps from taking over the screen",
            enableCaption: "When an app comes forward and you did not click or switch to it, you go straight back to what you were doing. The app stays open behind. You may see a brief flicker.",
            recentTitle: "Recently stopped",
            recentEmpty: "Nothing yet",
            allow: "Always allow",
            allowedTitle: "Allowed apps",
            allowedCaption: "These apps can always come to the front.",
            allowedEmpty: "None"
        )
    }
}
