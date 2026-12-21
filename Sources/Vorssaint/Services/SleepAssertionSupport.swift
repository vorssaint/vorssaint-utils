// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOKit
import IOKit.pwr_mgt

/// One power assertion as reported by IOPMCopyAssertionsByProcess.
struct SleepAssertionInput: Equatable {
    let pid: Int32
    let type: String
    let level: Int
    let reason: String?
    let processName: String?

    init(pid: Int32, type: String, level: Int, reason: String? = nil, processName: String? = nil) {
        self.pid = pid
        self.type = type
        self.level = level
        self.reason = reason
        self.processName = processName
    }
}

/// One process holding sleep-preventing assertions, merged across all of them.
struct SleepBlocker: Equatable, Identifiable {
    let ownerPid: Int32
    let displayName: String
    let reasons: [String]
    let types: [String]
    let isSelf: Bool

    var id: Int32 { ownerPid }
}

/// Pure rules that turn raw sleep assertions into the blockers shown to the user.
enum SleepAssertionSupport {
    /// Assertion types that actually keep the Mac from sleeping.
    static let sleepPreventingTypes: Set<String> = [
        "PreventUserIdleSystemSleep",
        "PreventSystemSleep",
        "PreventUserIdleDisplaySleep",
    ]

    /// Processes macOS always runs. They hold assertions by design and would
    /// drown out the ones a person can act on.
    static let baselineSystemProcessNames: Set<String> = [
        "powerd", "WindowServer", "runningboardd", "kernel_task", "loginwindow",
    ]

    /// Merges the assertions that prevent sleep by owning process.
    ///
    /// - Parameters:
    ///   - inputs: Raw assertions.
    ///   - owner: Maps an asserting pid to the process that owns it.
    ///   - displayName: Resolves a user-facing name; the second argument is the
    ///     first process name seen for that owner.
    ///   - ownPid: This app's pid. Its assertions are kept even under a baseline
    ///     system name, and they sort last.
    static func blockers(from inputs: [SleepAssertionInput],
                         owner: (Int32) -> Int32,
                         displayName: (Int32, String?) -> String,
                         ownPid: Int32) -> [SleepBlocker] {
        var rows: [(ownerPid: Int32, type: String, reason: String?, processName: String?)] = []
        for input in inputs {
            guard input.level > 0, sleepPreventingTypes.contains(input.type) else { continue }
            rows.append((owner(input.pid), input.type, input.reason, input.processName))
        }

        // The first non-nil process name per owner wins, in input order.
        var firstProcessName: [Int32: String] = [:]
        var orderedOwners: [Int32] = []
        var seenOwners = Set<Int32>()
        for row in rows {
            if firstProcessName[row.ownerPid] == nil, let processName = row.processName {
                firstProcessName[row.ownerPid] = processName
            }
            if seenOwners.insert(row.ownerPid).inserted {
                orderedOwners.append(row.ownerPid)
            }
        }

        var metadata: [Int32: (name: String, isIncluded: Bool)] = [:]
        for ownerPid in orderedOwners {
            let name = displayName(ownerPid, firstProcessName[ownerPid])
            let isIncluded = ownerPid == ownPid || !baselineSystemProcessNames.contains(name)
            metadata[ownerPid] = (name, isIncluded)
        }

        var reasons: [Int32: [String]] = [:]
        var types: [Int32: [String]] = [:]
        var seenReasons: [Int32: Set<String>] = [:]
        var seenTypes: [Int32: Set<String>] = [:]
        for row in rows {
            guard metadata[row.ownerPid]?.isIncluded == true else { continue }
            if seenTypes[row.ownerPid, default: []].insert(row.type).inserted {
                types[row.ownerPid, default: []].append(row.type)
            }
            if let reason = row.reason, !reason.isEmpty,
               seenReasons[row.ownerPid, default: []].insert(reason).inserted {
                reasons[row.ownerPid, default: []].append(reason)
            }
        }

        var blockers: [SleepBlocker] = []
        for ownerPid in orderedOwners {
            guard let entry = metadata[ownerPid], entry.isIncluded else { continue }
            blockers.append(SleepBlocker(
                ownerPid: ownerPid,
                displayName: entry.name,
                reasons: reasons[ownerPid] ?? [],
                types: types[ownerPid] ?? [],
                isSelf: ownerPid == ownPid
            ))
        }
        return blockers.sorted { lhs, rhs in
            if lhs.isSelf != rhs.isSelf { return !lhs.isSelf }
            return lhs.displayName < rhs.displayName
        }
    }
}

/// Reads the live sleep assertions from IOKit.
enum SleepAssertionReader {
    /// Every assertion currently held, one entry per process assertion.
    /// Returns [] when IOKit cannot provide the snapshot.
    static func currentInputs() -> [SleepAssertionInput] {
        var snapshot: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&snapshot) == kIOReturnSuccess,
              let assertions = snapshot?.takeRetainedValue() as? [AnyHashable: Any]
        else { return [] }

        var processes: [(pid: Int32, assertions: [[String: Any]])] = []
        for (key, value) in assertions {
            guard let pid = (key as? NSNumber)?.int32Value,
                  let entries = value as? [[String: Any]]
            else { continue }
            processes.append((pid, entries))
        }
        // The dictionary has no order; pid order keeps the output stable.
        processes.sort { $0.pid < $1.pid }

        var inputs: [SleepAssertionInput] = []
        for process in processes {
            for assertion in process.assertions {
                guard let type = assertion["AssertType"] as? String else { continue }
                let rawLevel = assertion["AssertLevel"]
                let level = (rawLevel as? NSNumber)?.intValue ?? (rawLevel as? Int) ?? 0
                inputs.append(SleepAssertionInput(
                    pid: process.pid,
                    type: type,
                    level: level,
                    reason: assertion["AssertName"] as? String,
                    processName: assertion["Process Name"] as? String
                ))
            }
        }
        return inputs
    }
}
