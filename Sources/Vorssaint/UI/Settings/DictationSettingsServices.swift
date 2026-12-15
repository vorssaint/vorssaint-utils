// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

extension DictationSettingsModel {
    /// The app's services behind the Dictation settings page. The model
    /// store conforms to `DictationModelListing`, the Apple engine to
    /// `DictationAppleSpeechStatusProviding`, and the correction pass already
    /// is a `DictationTextCorrector`; a service left nil shows nothing to
    /// list rather than failing. Kept out of the test build, which has none
    /// of them.
    static func live() -> DictationSettingsModel {
        DictationSettingsModel(models: nil, appleSpeech: nil, corrector: nil)
    }
}
