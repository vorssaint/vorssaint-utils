// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// Exercise the process rows and eligibility guards without force-quitting a row.
enum ProcessForceQuitTests {
    enum ResponsibleProcess {
        static var owners: [pid_t: pid_t] = [:]
        static func owner(of pid: pid_t) -> pid_t { owners[pid] ?? pid }
        static func displayName(pid: pid_t, fallback: String) -> String { fallback }
    }

    struct NSRunningApplication {
        let bundleURL: URL?
        let isTerminated: Bool
        static var apps: [pid_t: Self] = [:]

        init(bundleURL: URL?, isTerminated: Bool = false) {
            self.bundleURL = bundleURL
            self.isTerminated = isTerminated
        }

        init?(processIdentifier: pid_t) {
            guard let app = Self.apps[processIdentifier] else { return nil }
            self = app
        }
    }

    class Fixture {
        static var executablePaths: [pid_t: String] = [:]

        static func proc_pidpath(_ pid: pid_t, _ buffer: UnsafeMutablePointer<CChar>, _ size: UInt32) -> Int32 {
            guard let bytes = executablePaths[pid]?.utf8CString, bytes.count <= Int(size) else { return 0 }
            for (offset, byte) in bytes.enumerated() { buffer[offset] = byte }
            return Int32(bytes.count - 1)
        }
    }

    enum KillProcessService {
        static var startTimes: [pid_t: UInt64] = [:]
        static var lookups = 0
        static func startTime(for pid: pid_t) -> UInt64? {
            lookups += 1
            return startTimes[pid]
        }
    }

    enum Shell {
        static var additionalProcesses: [(pid_t, pid_t, Int, String)] = []

        static func run(_ command: String, _ arguments: [String]) -> (status: Int32, output: String) {
            let includesParent = arguments.contains("pid,ppid,rss,comm")
            let header = includesParent ? "PID PPID RSS COMM" : "PID RSS COMM"
            let processes: [(pid_t, pid_t, Int, String)] = [
                (2_000_010, 1, 900, "Ghostty"),
                (2_000_020, 1, 800, "colima VM"),
                (2_000_030, 2_000_050, 700, "tmux session"),
                (2_000_040, 2_000_060, 600, "terminal tab command"),
                (2_000_050, 1, 50, "tmux server"),
                (2_000_070, 1, 40, "daemon after terminal exit"),
                (2_000_060, 2_000_010, 0, "tab shell"),
            ]
            let rows = (processes + additionalProcesses).map { pid, parent, rss, name in
                includesParent ? "\(pid) \(parent) \(rss) \(name)" : "\(pid) \(rss) \(name)"
            }
            return (0, ([header] + rows).joined(separator: "\n"))
        }
    }

    static func run(_ suite: TestSuite) {
        let defaults = UserDefaults.standard
        let featureKey = AppFeature.killProcess.availabilityKey
        let previous = defaults.object(forKey: featureKey)
        defer {
            if let previous { defaults.set(previous, forKey: featureKey) }
            else { defaults.removeObject(forKey: featureKey) }
            KillProcessService.startTimes = [:]
            KillProcessService.lookups = 0
            ResponsibleProcess.owners = [:]
        }

        let terminal: pid_t = 2_000_010
        ResponsibleProcess.owners = [2_000_020: terminal, 2_000_030: terminal,
                                     2_000_040: terminal, 2_000_050: terminal, 2_000_070: 2_000_080]
        let memoryRows = Service().topMemory()
        suite.expect(memoryRows.map(\.pid) == [terminal, 2_000_020, 2_000_030, 2_000_050, 2_000_070]
                     && memoryRows.map(\.value) == [1_500, 800, 700, 50, 40].map { Double($0) * 1024 }
                     && memoryRows[1].name == "colima VM",
                     "memory lists detached processes separately and groups live terminal descendants")
        do {
            try checkBundledXPCMemoryRows(suite, owner: terminal)
        } catch {
            suite.expect(false, "bundled XPC memory fixtures can be created: \(error)")
        }
        ResponsibleProcess.owners = [:]

        let sampleStartedAt = mach_absolute_time()
        let victim = Process()
        victim.executableURL = URL(fileURLWithPath: "/bin/sleep")
        victim.arguments = ["60"]
        guard (try? victim.run()) != nil else {
            suite.expect(false, "an ordinary test process can launch")
            return
        }
        defer { victim.terminate(); victim.waitUntilExit() }
        let victimPID = victim.processIdentifier
        KillProcessService.startTimes[victimPID] = 42
        let service = Service()

        defaults.set(false, forKey: featureKey)
        suite.expect(!service.canForceQuit(ProcessUsage(pid: victimPID, name: "sleep", value: 1, startedAt: 42))
                     && KillProcessService.lookups == 0,
                     "uninstalled Kill Process does not inspect or expose a process")

        defaults.set(true, forKey: featureKey)
        let row = ProcessUsage(pid: victimPID, name: "sleep", value: 1)
        let replaced = service.withForceQuitIdentity([row], sampleStartedAt: sampleStartedAt,
                                                     unsafeOwners: [])
        suite.expect(replaced.first?.startedAt == nil,
                     "a PID replaced during sampling cannot acquire the replacement's identity")
        let stable = service.withForceQuitIdentity([row], sampleStartedAt: mach_absolute_time(),
                                                   unsafeOwners: [])
        suite.expect(stable.first?.startedAt == 42,
                     "a process that existed before sampling retains its identity")
        let lookups = KillProcessService.lookups
        let untracked = service.groupedByApp([row], sampleStartedAt: nil)
        suite.expect(untracked.first?.startedAt == nil && KillProcessService.lookups == lookups,
                     "enabling Kill Process after sampling does not bind an untracked row")

        // A reused helper can resolve to an older, still-running owner. The
        // helper must also predate the sample, not just that owner.
        KillProcessService.startTimes[getpid()] = 42
        ResponsibleProcess.owners[victimPID] = getpid()
        let helper = service.groupedByApp([row], sampleStartedAt: sampleStartedAt)
        suite.expect(helper.first?.pid == getpid() && helper.first?.startedAt == nil
                     && helper.first?.value == 1,
                     "a replacement helper cannot make a stable owner's row killable")
        let mixed = service.groupedByApp(
            [ProcessUsage(pid: getpid(), name: "owner", value: 2), row],
            sampleStartedAt: sampleStartedAt)
        suite.expect(mixed.first?.startedAt == nil && mixed.first?.value == 3,
                     "one unsafe contributor disables killing while preserving grouped usage")
        let networkSample = NetworkProcessSample(pid: victimPID, name: "sleep", bytesIn: 10, bytesOut: 20)
        let network = service.groupedNetworkByApp([networkSample], sampleStartedAt: sampleStartedAt)
        suite.expect(network.first?.startedAt == nil && network.first?.networkDownBytesPerSec == 10
                     && network.first?.networkUpBytesPerSec == 20,
                     "network rejects a replacement helper while preserving both rates")
        let stableNetwork = service.groupedNetworkByApp([networkSample], sampleStartedAt: mach_absolute_time())
        suite.expect(stableNetwork.first?.startedAt == 42,
                     "network binds a stable helper's responsible owner")

        ResponsibleProcess.owners = [getpid(): victimPID]
        let owner = service.groupedByApp([ProcessUsage(pid: getpid(), name: "helper", value: 1)],
                                         sampleStartedAt: sampleStartedAt)
        suite.expect(owner.first?.pid == victimPID && owner.first?.startedAt == nil,
                     "a stable helper cannot bind an owner created during sampling")
        ResponsibleProcess.owners = [:]

        defaults.set(false, forKey: featureKey)
        let disabledLookups = KillProcessService.lookups
        let disabled = service.groupedByApp([row], sampleStartedAt: mach_absolute_time())
        suite.expect(disabled.first?.startedAt == nil && KillProcessService.lookups == disabledLookups,
                     "uninstalled Kill Process skips identity binding during grouping")
        defaults.set(true, forKey: featureKey)
        suite.expect(!service.canForceQuit(ProcessUsage(pid: victimPID, name: "sleep", value: 1, startedAt: nil)),
                     "a row without a sampled identity cannot be killed")
        suite.expect(!service.canForceQuit(ProcessUsage(pid: victimPID, name: "sleep", value: 1, startedAt: 41)),
                     "a PID reused before menu selection cannot be killed")
        suite.expect(service.canForceQuit(ProcessUsage(pid: victimPID, name: "sleep", value: 1, startedAt: 42)),
                     "an ordinary process with a matching identity can be force killed")
        KillProcessService.startTimes[victimPID] = 43
        suite.expect(!service.canForceQuit(ProcessUsage(pid: victimPID, name: "sleep", value: 1, startedAt: 42)),
                     "a PID reused while confirmation is open cannot be killed")
        KillProcessService.startTimes[victimPID] = 42
        suite.expect(!service.canForceQuit(ProcessUsage(pid: victimPID, name: "WindowServer", value: 1, startedAt: 42)),
                     "a protected display name cannot be killed")

        KillProcessService.startTimes[getpid()] = 42
        suite.expect(!service.canForceQuit(ProcessUsage(pid: getpid(), name: "Whatever", value: 1, startedAt: 42)),
                     "the app's own process stays protected")
        KillProcessService.startTimes[1] = 42
        suite.expect(!service.canForceQuit(ProcessUsage(pid: 1, name: "pid 1", value: 1, startedAt: 42)),
                     "launchd stays protected")
        for name in ["WindowServer", "loginwindow", "kernel_task"] {
            guard let pid = pid(named: name) else { continue }
            KillProcessService.startTimes[pid] = 42
            suite.expect(!service.canForceQuit(ProcessUsage(pid: pid, name: "pid \(pid)", value: 1, startedAt: 42)),
                         "\(name) stays protected behind an unresolved display name")
            suite.expect(!service.canForceQuit(ProcessUsage(pid: pid, name: name, value: 1, startedAt: 42)),
                         "\(name) stays protected under its own name")
        }
    }

    private static func checkBundledXPCMemoryRows(_ suite: TestSuite, owner: pid_t) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("memory-xpc-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: root)
            Fixture.executablePaths = [:]
            NSRunningApplication.apps = [:]
            Shell.additionalProcesses = []
        }

        func makeService(at service: URL) throws -> URL {
            let contents = service.appendingPathComponent("Contents", isDirectory: true)
            let executable = contents.appendingPathComponent("MacOS/Worker")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: executable)
            let info = ["CFBundlePackageType": "XPC!", "CFBundleExecutable": "Worker"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return executable
        }

        let app = root.appendingPathComponent("Ghostty.app", isDirectory: true)
        let servicePath = "Contents/XPCServices/Worker.xpc"
        let helper = try makeService(at: app.appendingPathComponent(servicePath, isDirectory: true))
        let frameworkHelper = try makeService(at: app.appendingPathComponent(
            "Contents/Frameworks/Worker.framework/Versions/A/XPCServices/Worker.xpc", isDirectory: true))
        let nestedAppHelper = try makeService(at: app.appendingPathComponent(
            "Contents/Helpers/Other.app/\(servicePath)", isDirectory: true))
        let externalBundle = root.appendingPathComponent("Ghostty.app-copy.app/\(servicePath)", isDirectory: true)
        _ = try makeService(at: externalBundle)
        let link = app.appendingPathComponent("Contents/XPCServices/External.xpc", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: externalBundle)
        let appAlias = root.appendingPathComponent("Ghostty Alias.app", isDirectory: true)
        try fm.createSymbolicLink(at: appAlias, withDestinationURL: app)
        let otherExecutable = helper.deletingLastPathComponent().appendingPathComponent("Other")
        try Data().write(to: otherExecutable)

        let helperPID: pid_t = 2_000_091
        let frameworkHelperPID: pid_t = 2_000_092
        let missingPathPID: pid_t = 2_000_093
        let externalPID: pid_t = 2_000_094
        let otherExecutablePID: pid_t = 2_000_095
        let nestedAppHelperPID: pid_t = 2_000_096
        Shell.additionalProcesses = [
            (helperPID, 1, 300, "XPC worker"),
            (frameworkHelperPID, 1, 200, "Framework XPC worker"),
            (missingPathPID, 1, 100, "Missing executable path"),
            (externalPID, 1, 90, "External XPC worker"),
            (otherExecutablePID, 1, 80, "Other executable in XPC bundle"),
            (nestedAppHelperPID, 1, 70, "Nested app XPC worker"),
        ]
        for (pid, _, _, _) in Shell.additionalProcesses { ResponsibleProcess.owners[pid] = owner }
        Fixture.executablePaths = [
            2_000_020: "/bin/sh",
            2_000_030: "/bin/sh",
            2_000_050: "/bin/sh",
            helperPID: helper.path,
            frameworkHelperPID: frameworkHelper.path,
            externalPID: link.appendingPathComponent("Contents/MacOS/Worker").path,
            otherExecutablePID: otherExecutable.path,
            nestedAppHelperPID: nestedAppHelper.path,
        ]
        NSRunningApplication.apps[owner] = NSRunningApplication(bundleURL: appAlias)

        let rows = Service().topMemory(limit: 15)
        suite.expect(rows.map(\.pid) == [owner, 2_000_020, 2_000_030, missingPathPID, externalPID,
                                        otherExecutablePID, nestedAppHelperPID, 2_000_050, 2_000_070]
                     && rows.map(\.value) == [2_000, 800, 700, 100, 90, 80, 70, 50, 40].map { Double($0) * 1024 },
                     "memory groups verified app and framework XPC services but keeps Colima, tmux and unverified processes separate")

        NSRunningApplication.apps[owner] = NSRunningApplication(bundleURL: appAlias, isTerminated: true)
        let afterExit = Service().topMemory(limit: 15)
        suite.expect(afterExit.first?.pid == owner && afterExit.first?.value == 1_500 * 1024
                     && afterExit.contains { $0.pid == helperPID && $0.value == 300 * 1024 }
                     && afterExit.contains { $0.pid == frameworkHelperPID && $0.value == 200 * 1024 },
                     "memory keeps XPC footprints separate when the reported app has exited")
    }

    /// `ps` rather than `proc_name`, which returns nothing for processes owned
    /// by root — exactly the ones these assertions have to reach.
    private static func pid(named target: String) -> pid_t? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-Aceo", "pid,comm"]
        let pipe = Pipe()
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let columns = line.split(separator: " ", omittingEmptySubsequences: true)
            guard columns.count == 2, columns[1] == target else { continue }
            return pid_t(columns[0])
        }
        return nil
    }
}
