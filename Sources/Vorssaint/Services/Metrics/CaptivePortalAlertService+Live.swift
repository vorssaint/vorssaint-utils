// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The alert wired to the real notifications, language, features and radio. Kept
/// apart from the service so the tests, which build only what they need, can
/// drive it with stand-ins.
extension CaptivePortalAlertService {
    static let shared: CaptivePortalAlertService = {
        // First touched at launch: a radio left off by an interrupted reconnect is put right.
        WiFiReconnect.repairInterruptedCycle()
        return CaptivePortalAlertService(environment: .live)
    }()
}

extension CaptivePortalAlertService.Environment {
    static var live: Self {
        Self(
            preferences: {
                .read(from: .standard, networkAvailable: AppFeature.monitorNetwork.isAvailable)
            },
            session: .shared,
            post: { Notifier.post(title: $0, body: $1) },
            reconnect: { WiFiReconnect.cycle(interfaceName: $0, completion: $1) },
            strings: { FeatureStrings.networkSessionAlert(L10n.shared.language) },
            locale: { L10n.shared.language.formattingLocale() },
            requestNotificationPermission: { Notifier.requestPermission(completion: $0) })
    }
}
