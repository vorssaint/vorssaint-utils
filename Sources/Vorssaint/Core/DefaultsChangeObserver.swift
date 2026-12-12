// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Follows changes to the user defaults on the main thread without holding up
/// the thread that made the change.
///
/// `UserDefaults.didChangeNotification` is posted on whichever thread writes,
/// for every `UserDefaults` in the process, the ones system frameworks keep
/// included. An observer registered with the main operation queue makes that
/// thread wait until the main thread has run the block. A thread that writes
/// a preference away from the main thread is then parked on it, together with
/// any lock or serial queue it holds. If the main thread is waiting for that
/// lock or queue it never runs the block, and neither thread moves again.
///
/// Here the notification is taken on the thread that posted it. A change made
/// on the main thread reaches the handler at once, as it did before. A change
/// made anywhere else is handed to the main queue and the writer goes on.
enum DefaultsChangeObserver {
    /// Runs `handler` on the main thread after each change. Remove the
    /// returned token from `center` to stop.
    static func observe(center: NotificationCenter = .default,
                        _ handler: @escaping () -> Void) -> NSObjectProtocol {
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            if Thread.isMainThread {
                handler()
            } else {
                DispatchQueue.main.async(execute: handler)
            }
        }
    }
}
