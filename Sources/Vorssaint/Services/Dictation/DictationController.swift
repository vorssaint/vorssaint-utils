// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// The live side of Dictation: owns the shortcut, the recording, the engines
/// and the HUD, and walks `phase` from a press to the inserted text.
///
/// Skeleton only. The app already calls the three lifecycle entry points
/// below from the places every feature uses (the feature runtime binding,
/// the shortcut recorder and app termination), so filling them in is all it
/// takes to bring the feature up. Main thread only, like the other services.
final class DictationController: ObservableObject {
    static let shared = DictationController()

    @Published private(set) var phase: DictationPhase = .idle
    /// True when macOS refused the shortcut (another app holds it).
    @Published private(set) var shortcutRegistrationFailed = false

    private init() {}

    /// Applies availability, the master switch and every preference. Called
    /// by `FeatureRuntime` when the feature is installed or uninstalled, at
    /// launch, after a shortcut recording ends, and by Settings after a
    /// change. Must stop all work and release the shortcut, microphone and
    /// models when the feature is unavailable or switched off.
    func syncWithPreferences() {
        let preferences = DictationPreferences.load()
        guard AppFeature.dictation.isAvailable, preferences.isEnabled else {
            tearDown()
            return
        }
    }

    /// Lets go of the global shortcut while a shortcut field is recording, so
    /// the combination being typed lands in the field. The next
    /// `syncWithPreferences` takes it back.
    func suspendShortcut() {
        shortcutRegistrationFailed = false
    }

    /// Cancels any dictation in progress and releases every resource.
    func tearDown() {
        suspendShortcut()
        phase = .idle
    }
}
