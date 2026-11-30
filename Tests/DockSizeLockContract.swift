// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production request and removal bodies against a manual serial
/// queue, an in-memory Dock preference and an isolated defaults suite, without
/// touching the real Dock.
enum DockSizeLockContract {
    static let store = UserDefaults(suiteName: "vorss.tests.dock-size-lock")!
    static var preference = false
    static var managed = false
    static var writeSucceeds = true
    static var featureAvailable = true
    static var writes: [Bool] = []

    enum DispatchQueue {
        static let main = Queue()
    }

    final class Queue {
        var pending: [() -> Void] = []
        func async(execute work: @escaping () -> Void) { pending.append(work) }
        func flush() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
    }

    enum AppFeature {
        case dockTweaks
        var isAvailable: Bool { featureAvailable }
    }

    static func run(_ suite: TestSuite) {
        func reset(locked: Bool = false) {
            preference = locked
            managed = false
            writeSucceeds = true
            featureAvailable = true
            writes = []
            Host.queue.pending = []
            DispatchQueue.main.pending = []
            store.removePersistentDomain(forName: "vorss.tests.dock-size-lock")
        }
        var saved: Bool? { store.object(forKey: DefaultsKey.dockSizeLockRestore) as? Bool }
        func remove() {
            featureAvailable = false
            Host.syncWithAvailability()
            settle()
        }
        func settle() {
            Host.queue.flush()
            DispatchQueue.main.flush()
        }

        suite.run("Dock size lock: a quick switch back writes nothing") {
            reset()
            Host.request(true)
            Host.request(false)
            settle()
            suite.expect(writes.isEmpty, "superseded lock was written: \(writes)")
            suite.expect(!preference, "Dock stayed locked after the switch went off")
        }

        suite.run("Dock size lock: only the last of several requests applies") {
            reset()
            Host.request(true)
            Host.request(false)
            Host.request(true)
            settle()
            suite.expect(writes == [true], "expected one lock write, got \(writes)")
            suite.expect(preference, "last requested lock was not applied")
        }

        suite.run("Dock size lock: removing the feature supersedes a queued lock") {
            reset()
            Host.request(true)
            featureAvailable = false
            Host.syncWithAvailability()
            settle()
            suite.expect(writes.isEmpty, "lock outlived feature removal: \(writes)")
            suite.expect(!preference, "Dock locked after the feature was removed")

            reset()
            Host.request(true)
            settle()
            Host.syncWithAvailability()
            settle()
            suite.expect(writes == [true] && preference, "available feature dropped the lock")
        }

        suite.run("Dock size lock: removal leaves a lock the switch never touched") {
            reset(locked: true)
            remove()
            suite.expect(writes.isEmpty && preference, "Terminal lock deleted on removal: \(writes)")

            reset(locked: true)
            Host.request(false)
            Host.request(true)
            settle()
            remove()
            suite.expect(writes.isEmpty && preference && saved == nil,
                         "switching back to the Terminal lock took ownership: \(writes)")

            reset(locked: true)
            Host.request(false)
            settle()
            Host.request(true)
            settle()
            remove()
            suite.expect(writes == [false, true] && preference && saved == nil,
                         "switch off and on again left a removal to unlock: \(writes)")
        }

        suite.run("Dock size lock: removal puts back the setting before the switch") {
            reset()
            Host.request(true)
            settle()
            suite.expect(saved == false, "lock written without saving the prior setting")
            remove()
            suite.expect(writes == [true, false] && !preference && saved == nil,
                         "switch lock outlived removal: \(writes)")

            reset(locked: true)
            Host.request(false)
            settle()
            remove()
            suite.expect(writes == [false, true] && preference && saved == nil,
                         "Terminal lock not restored after the switch removed it: \(writes)")

            reset()
            Host.request(true)
            settle()
            Host.request(false)
            settle()
            suite.expect(saved == nil, "switching back to the prior setting kept ownership")
            remove()
            suite.expect(writes == [true, false], "removal wrote with nothing to put back: \(writes)")
        }

        suite.run("Dock size lock: removal respects a later Terminal change") {
            reset()
            Host.request(true)
            settle()
            preference = false
            remove()
            suite.expect(writes == [true] && !preference && saved == nil,
                         "removal rewrote a setting changed in Terminal: \(writes)")

            reset()
            Host.request(true)
            settle()
            writeSucceeds = false
            remove()
            suite.expect(preference && saved == false, "failed restore forgot what to put back")
        }

        suite.run("Dock size lock: a failure reports only for the latest request") {
            var reported: [Bool] = []
            reset()
            writeSucceeds = false
            Host.request(true) { reported.append($0) }
            settle()
            suite.expect(reported == [false], "failed lock did not restore the toggle: \(reported)")

            reported = []
            reset()
            writeSucceeds = false
            Host.request(true) { reported.append($0) }
            Host.queue.flush()
            Host.request(false) { reported.append($0) }
            settle()
            suite.expect(reported.isEmpty, "stale failure overrode a newer toggle: \(reported)")

            reported = []
            reset()
            managed = true
            Host.request(true) { reported.append($0) }
            settle()
            suite.expect(writes.isEmpty && reported == [false], "managed value was written: \(writes)")
        }
    }
}
