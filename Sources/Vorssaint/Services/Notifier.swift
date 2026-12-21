// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import os.log
import UserNotifications

enum Notifier {
    static let whatsAppOrganizerUndoActionIdentifier =
        "com.vorssaint.notification.whatsapp-organizer.undo"
    private static let whatsAppOrganizerTransactionKey =
        "com.vorssaint.notification.whatsapp-organizer.transaction"
    private static let whatsAppOrganizerCategoryIdentifier =
        "com.vorssaint.notification.whatsapp-organizer"
    static let appCPUOpenActionIdentifier =
        "com.vorssaint.notification.app-cpu.open"
    private static let appCPUCategoryIdentifier =
        "com.vorssaint.notification.app-cpu"
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "notifications")

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            // A denied prompt is the user's call; a request that ERRORS means
            // notifications silently cannot work at all — leave a trace so
            // that state is diagnosable instead of invisible.
            if let error {
                log.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
            } else if !granted {
                log.notice("notification authorization not granted")
            }
        }
    }

    /// Reports on the main queue whether Notification Center accepted the request.
    static func post(title: String, body: String, completion: ((Bool) -> Void)? = nil) {
        post(title: title, body: body, categoryIdentifier: nil, userInfo: [:], completion: completion)
    }

    static func postWhatsAppOrganization(title: String,
                                         body: String,
                                         undoTitle: String,
                                         transactionID: UUID) {
        let center = UNUserNotificationCenter.current()
        let undo = UNNotificationAction(
            identifier: whatsAppOrganizerUndoActionIdentifier,
            title: undoTitle,
            options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: whatsAppOrganizerCategoryIdentifier,
                                   actions: [undo], intentIdentifiers: [], options: []),
        ])
        post(title: title, body: body,
             categoryIdentifier: whatsAppOrganizerCategoryIdentifier,
             userInfo: [whatsAppOrganizerTransactionKey: transactionID.uuidString])
    }

    static func postAppCPU(title: String, body: String, openTitle: String) {
        let center = UNUserNotificationCenter.current()
        let open = UNNotificationAction(
            identifier: appCPUOpenActionIdentifier,
            title: openTitle,
            options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: appCPUCategoryIdentifier,
                                   actions: [open], intentIdentifiers: [], options: []),
        ])
        post(title: title, body: body,
             categoryIdentifier: appCPUCategoryIdentifier,
             userInfo: [:])
    }

    static func isAppCPUOpenAction(from response: UNNotificationResponse) -> Bool {
        response.actionIdentifier == appCPUOpenActionIdentifier
    }

    static func whatsAppOrganizerTransactionID(from response: UNNotificationResponse) -> UUID? {
        guard response.actionIdentifier == whatsAppOrganizerUndoActionIdentifier,
              let raw = response.notification.request.content.userInfo[
                whatsAppOrganizerTransactionKey] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    private static func post(title: String,
                             body: String,
                             categoryIdentifier: String?,
                             userInfo: [AnyHashable: Any],
                             completion: ((Bool) -> Void)? = nil) {
        func finish(accepted: Bool) {
            guard let completion else { return }
            DispatchQueue.main.async { completion(accepted) }
        }

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else {
                log.notice("notification dropped: authorization status \(settings.authorizationStatus.rawValue)")
                finish(accepted: false)
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if let categoryIdentifier { content.categoryIdentifier = categoryIdentifier }
            content.userInfo = userInfo
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(request) { error in
                if let error {
                    log.error("notification delivery failed: \(error.localizedDescription, privacy: .public)")
                }
                finish(accepted: error == nil)
            }
        }
    }
}
