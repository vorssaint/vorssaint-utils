// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

final class PortManagerService: ObservableObject {
    static let shared = PortManagerService()
    @Published private(set) var entries: [PortManagerEntry] = []
    @Published var query = ""
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var refreshFailed = false
    @Published var kindFilter: PortManagerSource.Kind?
    @Published var groupBySource = UserDefaults.standard.bool(forKey: DefaultsKey.portManagerGroupBySource) {
        didSet { UserDefaults.standard.set(groupBySource, forKey: DefaultsKey.portManagerGroupBySource) }
    }
    @Published var sortOrder = PortManagerSortOrder(
        rawValue: UserDefaults.standard.string(forKey: DefaultsKey.portManagerSortOrder) ?? "") ?? .port {
        didSet { UserDefaults.standard.set(sortOrder.rawValue, forKey: DefaultsKey.portManagerSortOrder) }
    }

    var filteredEntries: [PortManagerEntry] {
        PortManagerSupport.visible(entries, query: query, kind: kindFilter, sort: sortOrder)
    }

    var groups: [PortManagerGroup] {
        PortManagerSupport.groups(filteredEntries, sort: sortOrder)
    }

    func stopTargets(for group: PortManagerGroup) -> [PortManagerStopTarget] {
        guard AppFeature.killProcess.isAvailable else { return [] }
        return PortManagerSupport.stopTargets(for: group, among: entries) {
            KillProcessService.isProtected(pid: $0, name: $1)
        }
    }

    /// Asks each listed program to quit. `KillProcessService` checks every
    /// start time again, so a PID reused since the list was shown is left alone.
    func terminate(_ targets: [PortManagerStopTarget]) {
        guard AppFeature.killProcess.isAvailable else { return }
        let pending = DispatchGroup()
        for target in targets {
            pending.enter()
            KillProcessService.shared.kill(pid: target.pid, name: target.name,
                                           startedAt: target.startedAt, force: false) { pending.leave() }
        }
        pending.notify(queue: .main) { [weak self] in self?.refresh() }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        refreshFailed = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.snapshot()
            DispatchQueue.main.async {
                if let result {
                    self.entries = result
                    self.hasLoadedOnce = true
                }
                self.refreshFailed = result == nil
                self.isRefreshing = false
            }
        }
    }

    func terminate(_ entry: PortManagerEntry, force: Bool) {
        guard AppFeature.killProcess.isAvailable, let startedAt = entry.startedAt else { return }
        KillProcessService.shared.kill(pid: entry.pid,
                                       name: entry.processName,
                                       startedAt: startedAt,
                                       force: force) { [weak self] in
            self?.refresh()
        }
    }

    private static func startTimes() -> [pid_t: UInt64] {
        let estimatedCount = max(1, Int(proc_listallpids(nil, 0)))
        var pids = [pid_t](repeating: 0, count: estimatedCount + 32)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { return [:] }
        var identities: [pid_t: UInt64] = [:]
        for pid in pids.prefix(min(Int(count), pids.count)) where pid > 0 {
            identities[pid] = KillProcessService.startTime(for: pid)
        }
        return identities
    }

    private static func snapshot() -> [PortManagerEntry]? {
        let identities = startTimes()
        let result = Shell.run("/usr/sbin/lsof", PortManagerSupport.lsofArguments)
        // Negative status means Shell.run hit its own timeout — always bail.
        guard result.status >= 0 else { return nil }
        let listed = PortManagerSupport.parseLsof(result.output)
        // Read before the start times are checked again, so a source taken from
        // a reused PID never comes with a termination identity.
        let sources = Self.sources(for: Set(listed.map(\.pid)))
        let parsed = listed.map { entry in
            // Only the same process observed across the entire listing may
            // be terminated. New or reused PIDs remain visible without actions
            // until a subsequent refresh can establish their identity.
            let startedAt = identities[entry.pid]
            let stable = startedAt != nil && startedAt == KillProcessService.startTime(for: entry.pid)
            return PortManagerEntry(port: entry.port,
                             protocolName: entry.protocolName,
                             address: entry.address,
                             pid: entry.pid,
                             processName: entry.processName,
                             startedAt: stable ? startedAt : nil,
                             source: sources[entry.pid] ?? .other)
        }
        // lsof exits 1 when no listening sockets are found or when it prints a
        // warning. Both cases yield a clean result: an empty list or the parsed rows.
        // A negative status code above (timeout) is the only infrastructure failure.
        return parsed
    }

    /// What started each program. Without the launchd job list a service would
    /// pass for a project's own server, so then nothing is attributed.
    private static func sources(for pids: Set<pid_t>) -> [pid_t: PortManagerSource] {
        let launchctl = Shell.run("/bin/launchctl", ["list"])
        guard launchctl.status == 0 else { return [:] }
        let services = PortManagerSupport.parseServices(launchctl.output)
        let home = NSHomeDirectory()
        return Dictionary(uniqueKeysWithValues: pids.map { pid in
            let service = PortManagerSupport.service(for: pid, services: services, parent: parentPID)
            return (pid, PortManagerSupport.source(service: service,
                                                   executablePath: executablePath(pid),
                                                   workingDirectory: workingDirectory(pid),
                                                   home: home,
                                                   fileExists: FileManager.default.fileExists(atPath:)))
        })
    }

    private static func parentPID(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private static func executablePath(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    private static func workingDirectory(_ pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return "" }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
