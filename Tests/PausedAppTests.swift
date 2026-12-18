// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

enum PausedAppTests {
    static func run(_ suite: TestSuite) {
        typealias Target = KillProcessSupport.PausedApp
        let pid: pid_t = getpid() == 12345 ? 12346 : 12345
        var info = proc_bsdinfo()
        info.pbi_pid = UInt32(pid)
        info.pbi_uid = getuid()
        info.pbi_ruid = getuid()
        info.pbi_status = UInt32(SSTOP)
        info.pbi_start_tvsec = 42
        info.pbi_start_tvusec = 17

        func target(_ sample: proc_bsdinfo?, regular: Bool = true, protected: Bool = false) -> Target? {
            Target(pid: pid, info: sample, isRegularApp: regular, isProtected: protected)
        }

        guard let paused = target(info) else {
            suite.expect(false, "a stopped app owned by the current user can resume")
            return
        }
        suite.expect(paused.startedAt == 42_000_017, "resume preserves the full kernel start time")
        suite.expect(target(nil) == nil && target(info, regular: false) == nil
                     && target(info, protected: true) == nil,
                     "missing identity, helper processes and protected apps are excluded")

        var signals: [(pid_t, Int32)] = []
        func record(_ pid: pid_t, _ signal: Int32) -> Int32 {
            signals.append((pid, signal))
            return 0
        }
        for change: (inout proc_bsdinfo) -> Void in [
            { $0.pbi_status = UInt32(SRUN) },
            { $0.pbi_status = UInt32(SSLEEP) },
            { $0.pbi_flags = UInt32(PROC_FLAG_TRACED) },
            { $0.pbi_flags = UInt32(PROC_FLAG_SYSTEM) },
            { $0.pbi_flags = UInt32(PROC_FLAG_INEXIT) },
            { $0.pbi_ruid &+= 1 },
            { $0.pbi_uid &+= 1 },
            { $0.pbi_pid += 1 },
            { $0.pbi_start_tvsec = 0 }
        ] {
            var sample = info
            change(&sample)
            suite.expect(target(sample) == nil && !paused.resume(ifMatching: target(sample), signal: record),
                         "ineligible processes cannot be offered or sent Resume")
        }
        var replacement = info
        replacement.pbi_start_tvusec += 1
        suite.expect(!paused.resume(ifMatching: target(replacement), signal: record)
                     && !paused.resume(ifMatching: nil, signal: record) && signals.isEmpty,
                     "reused or vanished PIDs receive no signal")
        suite.expect(paused.resume(ifMatching: target(info), signal: record)
                     && signals.count == 1 && signals.first?.0 == pid && signals.first?.1 == SIGCONT,
                     "only the selected stopped process receives Continue")
        info.pbi_status = UInt32(SRUN)
        suite.expect(!paused.resume(ifMatching: target(info), signal: record) && signals.count == 1,
                     "repeating Resume after the app starts running sends nothing")
        suite.expect(!paused.resume(ifMatching: paused, signal: { _, _ in -1 }),
                     "a failed signal is reported without a fallback action")
    }
}
