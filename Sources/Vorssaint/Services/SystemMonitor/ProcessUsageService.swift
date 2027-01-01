// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import IOKit

/// One row of the per-app breakdown shown when a System stat is expanded.
struct ProcessUsage: Identifiable, Equatable {
    let pid: pid_t
    let name: String
    /// CPU/GPU/energy: percentage (0–100). Memory: bytes. Network: total bytes/s.
    let value: Double
    let networkDownBytesPerSec: Double?
    let networkUpBytesPerSec: Double?
    /// Kernel start time of the responsible process; a PID can be reused while this row is cached.
    let startedAt: UInt64?

    var id: pid_t { pid }

    init(pid: pid_t,
         name: String,
         value: Double,
         networkDownBytesPerSec: Double? = nil,
         networkUpBytesPerSec: Double? = nil,
         startedAt: UInt64? = nil) {
        self.pid = pid
        self.name = name
        self.value = value
        self.networkDownBytesPerSec = networkDownBytesPerSec
        self.networkUpBytesPerSec = networkUpBytesPerSec
        self.startedAt = startedAt
    }
}

/// One app-level CPU reading for the alert evaluator.
struct AppCPUSample: Equatable {
    /// Bundle identifier, or "pid:<pid>" when the owner is not a running app.
    let key: String
    let ownerPid: pid_t
    let displayName: String
    /// CPU used, in cores (100% of one core = 1.0).
    let cores: Double
    let sampledAt: TimeInterval
}

/// Answers "which apps are eating this resource?" for the panel's System
/// section. CPU and GPU come from cumulative per-process counters sampled as
/// deltas; memory uses `ps` to rank candidates before reading kernel footprint.
/// Helper processes are consolidated under the app responsible for them, so one
/// app shows up once instead of as a pile of helper rows.
final class ProcessUsageService {
    static let shared = ProcessUsageService()

    private struct CachedRows {
        var rows: [ProcessUsage]
        var updatedAt: TimeInterval
    }

    private let cacheLock = NSLock()
    private let cacheFreshSeconds: TimeInterval = 5
    private let memoryCacheFreshSeconds: TimeInterval = 8
    private let staleCacheSeconds: TimeInterval = 18
    private let maximumCachedRows = 60
    private var cpuCache: CachedRows?
    private var memoryCache: CachedRows?
    private var gpuCache: CachedRows?
    private var energyCache: CachedRows?
    private var networkCache: CachedRows?
    private var cpuLoading = false
    private var memoryLoading = false
    private var gpuLoading = false
    private var energyLoading = false
    private var networkLoading = false
    private var networkLeaseExpiresAt: TimeInterval = 0
    private var networkDeltaTracker = NetworkProcessDeltaTracker()
    private let networkSamplerLock = NSLock()
    private var networkSamplerRunning = false
    private var networkSamplerGeneration = 0

    private init() {}

    func cachedTop(_ kind: BreakdownKind, limit: Int, maxAge: TimeInterval = 18) -> [ProcessUsage]? {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let cache: CachedRows?
        switch kind {
        case .cpu: cache = cpuCache
        case .gpu: cache = gpuCache
        case .memory: cache = memoryCache
        case .energy: cache = energyCache
        case .network: cache = networkCache
        }
        return limitedRows(cache, limit: limit, now: now, maxAge: maxAge)
    }

    func top(_ kind: BreakdownKind,
             limit: Int,
             sampleInterval: TimeInterval = 2,
             cpuPercentage: Double? = nil,
             gpuPercentage: Double? = nil) -> [ProcessUsage] {
        switch kind {
        case .cpu:
            return topCPU(limit: limit,
                          sampleInterval: sampleInterval,
                          aggregatePercentage: cpuPercentage)
        case .gpu:
            return topGPU(limit: limit,
                          sampleInterval: sampleInterval,
                          aggregatePercentage: gpuPercentage)
        case .memory: return topMemory(limit: limit)
        case .energy:
            return topEnergy(limit: limit,
                             sampleInterval: sampleInterval,
                             cpuPercentage: cpuPercentage,
                             gpuPercentage: gpuPercentage)
        case .network: return topNetwork(limit: limit)
        }
    }

    func clearCachedRows() {
        cacheLock.lock()
        cpuCache = nil
        memoryCache = nil
        gpuCache = nil
        energyCache = nil
        networkCache = nil
        cacheLock.unlock()
    }

    func startNetworkMonitoring() {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        networkLeaseExpiresAt = NetworkProcessSamplingPolicy.renewedLease(now: now)
        if networkCache?.rows.isEmpty ?? true {
            networkLoading = true
        }
        cacheLock.unlock()
        startNetworkSampler()
    }

    func stopNetworkMonitoring(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        if force {
            networkLeaseExpiresAt = 0
            networkLoading = false
            networkDeltaTracker.reset()
        } else {
            networkLeaseExpiresAt = NetworkProcessSamplingPolicy.shortenedLease(
                currentExpiresAt: networkLeaseExpiresAt,
                now: now
            )
        }
        cacheLock.unlock()
        if force {
            stopNetworkSampler()
        }
    }

    var networkMonitoringIsWarmingUp: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let hasCachedRows = networkCache?.rows.isEmpty == false
        return networkMonitoringActive(now: now) && networkLoading && !hasCachedRows
    }

    func canActivate(_ row: ProcessUsage) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: row.pid),
              app.activationPolicy == .regular,
              !app.isTerminated
        else { return false }
        return true
    }

    /// CPU/GPU rows may be named "pid N"; check the executable as well as the
    /// cached process identity before offering a destructive action.
    func canForceQuit(_ row: ProcessUsage) -> Bool {
        guard AppFeature.killProcess.isAvailable,
              let startedAt = row.startedAt,
              KillProcessService.startTime(for: row.pid) == startedAt,
              let executable = Self.executableName(row.pid) else { return false }
        return !KillProcessSupport.isProtected(pid: row.pid, name: executable)
            && !KillProcessSupport.isProtected(pid: row.pid, name: row.name)
    }

    func confirmForceQuit(_ row: ProcessUsage, inNotch: Bool) {
        guard canForceQuit(row), let startedAt = row.startedAt else { return }
        let strings = FeatureStrings.killProcess(L10n.shared.language)
        let title = String(format: strings.confirmForceKillFormat, row.name)
        let cancel = L10n.shared.s.uninstallerCancel
        if inNotch {
            DispatchQueue.main.async { [weak self] in
                guard NSAlert.confirmAboveIsland(title, message: "", action: strings.forceKillButton,
                                                 destructive: true, cancel: cancel) else { return }
                self?.forceQuit(row, startedAt: startedAt)
            }
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.addButton(withTitle: strings.forceKillButton).hasDestructiveAction = true
        // Escape cancels in every language, as in the island's confirmation.
        alert.addButton(withTitle: cancel).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        forceQuit(row, startedAt: startedAt)
    }

    private func forceQuit(_ row: ProcessUsage, startedAt: UInt64) {
        guard canForceQuit(row) else { return }
        KillProcessService.shared.kill(pid: row.pid, name: row.name, startedAt: startedAt, force: true)
    }

    private static func executableName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    func activate(_ row: ProcessUsage) {
        guard canActivate(row),
              let app = NSRunningApplication(processIdentifier: row.pid)
        else { return }
        ActivationHandoff.yield(to: app)
        if !app.activate(from: NSRunningApplication.current, options: []) {
            app.activate(options: [])
        }
    }

    // MARK: - Energy

    /// macOS does not expose Activity Monitor's Energy Impact as a `ps` column.
    /// For the live battery list, combine the current CPU and GPU app shares and
    /// keep only rows that are meaningfully active right now.
    func topEnergy(limit: Int = 5,
                   sampleInterval: TimeInterval = 2,
                   cpuPercentage: Double? = nil,
                   gpuPercentage: Double? = nil) -> [ProcessUsage] {
        let now = ProcessInfo.processInfo.systemUptime
        let freshness = max(0.5, sampleInterval * 0.8)
        cacheLock.lock()
        if let cached = limitedRows(energyCache, limit: limit, now: now, maxAge: freshness) {
            cacheLock.unlock()
            return cached
        }
        if energyLoading {
            let cached = limitedRows(energyCache, limit: limit, now: now, maxAge: staleCacheSeconds) ?? []
            cacheLock.unlock()
            return cached
        }
        energyLoading = true
        cacheLock.unlock()

        let sampleLimit = max(limit * 3, 12)
        let cpuRows = topCPU(limit: sampleLimit,
                             sampleInterval: sampleInterval,
                             aggregatePercentage: cpuPercentage)
        let gpuRows = topGPU(limit: sampleLimit,
                             sampleInterval: sampleInterval,
                             aggregatePercentage: gpuPercentage)
        var scores: [pid_t: (name: String, value: Double, startedAt: UInt64?)] = [:]

        for row in cpuRows + gpuRows {
            var score = scores[row.pid] ?? (row.name, 0, row.startedAt)
            score.value += row.value
            if score.name.hasPrefix("pid ") { score.name = row.name }
            if score.startedAt != row.startedAt { score.startedAt = nil }
            scores[row.pid] = score
        }

        let rows = scores
            .filter { _, score in score.value >= 2 }
            .sorted { $0.value.value > $1.value.value }
            .map { pid, score in
                ProcessUsage(pid: pid,
                             name: score.name,
                             value: MetricFormat.boundedPercentage(score.value),
                             startedAt: score.startedAt)
            }
        cacheLock.lock()
        energyCache = cachedRows(from: rows)
        energyLoading = false
        cacheLock.unlock()
        return Array(rows.prefix(limit))
    }

    // MARK: - Network

    func topNetwork(limit: Int = 5) -> [ProcessUsage] {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        let monitoring = networkMonitoringActive(now: now)
        if monitoring {
            networkLeaseExpiresAt = NetworkProcessSamplingPolicy.renewedLease(now: now)
        }
        if let cached = limitedRows(networkCache, limit: limit, now: now, maxAge: monitoring ? staleCacheSeconds : cacheFreshSeconds) {
            cacheLock.unlock()
            return cached
        }
        if monitoring {
            networkLoading = true
            cacheLock.unlock()
            startNetworkSampler()
            return []
        }
        cacheLock.unlock()
        return []
    }

    private func startNetworkSampler() {
        networkSamplerLock.lock()
        guard !networkSamplerRunning else {
            networkSamplerLock.unlock()
            return
        }
        networkSamplerRunning = true
        networkSamplerGeneration &+= 1
        let generation = networkSamplerGeneration
        networkSamplerLock.unlock()
        scheduleNetworkSample(generation: generation, delay: 0)
    }

    private func stopNetworkSampler() {
        networkSamplerLock.lock()
        networkSamplerRunning = false
        networkSamplerGeneration &+= 1
        networkSamplerLock.unlock()
    }

    private func scheduleNetworkSample(generation: Int, delay: TimeInterval) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.networkSamplerIsCurrent(generation) else { return }
            guard self.networkLeaseIsCurrent() else {
                self.stopNetworkSampler()
                return
            }
            let sampleStartedAt: UInt64? = AppFeature.killProcess.isAvailable ? mach_absolute_time() : nil
            let samples = NetworkProcessSupport.currentActivitySamples()
            guard self.networkSamplerIsCurrent(generation) else { return }
            guard self.networkLeaseIsCurrent() else {
                self.stopNetworkSampler()
                return
            }
            self.publishNetworkSamples(samples, sampleStartedAt: sampleStartedAt)
            guard self.networkLeaseIsCurrent() else {
                self.stopNetworkSampler()
                return
            }
            self.scheduleNetworkSample(generation: generation,
                                       delay: NetworkProcessSamplingPolicy.sampleInterval)
        }
    }

    private func networkSamplerIsCurrent(_ generation: Int) -> Bool {
        networkSamplerLock.lock()
        let current = networkSamplerRunning && networkSamplerGeneration == generation
        networkSamplerLock.unlock()
        return current
    }

    private func networkLeaseIsCurrent() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        let current = networkMonitoringActive(now: now)
        if !current {
            networkLoading = false
            networkDeltaTracker.reset()
        }
        cacheLock.unlock()
        return current
    }

    private func publishNetworkSamples(_ samples: [NetworkProcessSample], sampleStartedAt: UInt64?) {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        // A priming sample only records the baseline and yields no rates; keep
        // the warming-up state until a real delta exists, or the UI would show
        // "no activity" for the first ~5 s even during a heavy download.
        let hadBaseline = networkDeltaTracker.hasBaseline(now: now)
        let rateSamples = networkDeltaTracker.rates(from: samples, now: now)
        if hadBaseline {
            networkLoading = false
        }
        cacheLock.unlock()

        let rows = groupedNetworkByApp(rateSamples, sampleStartedAt: sampleStartedAt)

        cacheLock.lock()
        if rows.isEmpty,
           let cache = networkCache,
           !cache.rows.isEmpty,
           now - cache.updatedAt <= cacheFreshSeconds {
            cacheLock.unlock()
            return
        }
        networkCache = cachedRows(from: rows)
        cacheLock.unlock()
    }

    private func networkMonitoringActive(now: TimeInterval) -> Bool {
        NetworkProcessSamplingPolicy.leaseIsActive(expiresAt: networkLeaseExpiresAt,
                                                   now: now)
    }

    // MARK: - CPU

    private var previousCPUSample: (time: TimeInterval, perPid: [pid_t: UInt64])?
    private let cpuSampleLock = NSLock()

    func topCPU(limit: Int = 5,
                sampleInterval: TimeInterval = 2,
                aggregatePercentage: Double? = nil) -> [ProcessUsage] {
        let now = ProcessInfo.processInfo.systemUptime
        let minimumInterval = max(0.5, sampleInterval * 0.8)

        cpuSampleLock.lock()
        let previousTime = previousCPUSample?.time
        cpuSampleLock.unlock()
        if let previousTime, now - previousTime < minimumInterval {
            return cachedTop(.cpu, limit: limit, maxAge: staleCacheSeconds) ?? []
        }

        cacheLock.lock()
        if cpuLoading {
            let cached = limitedRows(cpuCache, limit: limit, now: now, maxAge: staleCacheSeconds) ?? []
            cacheLock.unlock()
            return cached
        }
        cpuLoading = true
        cacheLock.unlock()

        let sampleStartedAt: UInt64? = AppFeature.killProcess.isAvailable ? mach_absolute_time() : nil
        let current = Self.cpuTimePerPid()
        cpuSampleLock.lock()
        let previous = previousCPUSample
        previousCPUSample = (now, current)
        cpuSampleLock.unlock()

        guard let previous, now > previous.time,
              now - previous.time < max(30, sampleInterval * 4) else {
            return finishCPU(nil, limit: limit)
        }

        let elapsed = now - previous.time
        let processorCount = ProcessInfo.processInfo.activeProcessorCount
        var rows: [ProcessUsage] = []
        rows.reserveCapacity(current.count)
        for (pid, total) in current {
            guard let before = previous.perPid[pid] else { continue }
            let percentage = MetricFormat.processCPUPercentage(previousNanoseconds: before,
                                                                currentNanoseconds: total,
                                                                elapsed: elapsed,
                                                                processorCount: processorCount)
            guard percentage >= 0.01 else { continue }
            rows.append(ProcessUsage(pid: pid, name: "pid \(pid)", value: percentage))
        }
        return finishCPU(reconciledUsageRows(groupedByApp(rows, sampleStartedAt: sampleStartedAt),
                                             aggregatePercentage: aggregatePercentage),
                         limit: limit)
    }

    /// Cumulative user + system CPU nanoseconds for every process visible to
    /// libproc. Deltas over the monitor interval avoid `ps`'s separate average.
    private static func cpuTimePerPid() -> [pid_t: UInt64] {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS else { return [:] }
        let estimatedCount = max(1, Int(proc_listallpids(nil, 0)))
        var pids = [pid_t](repeating: 0, count: estimatedCount + 32)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { return [:] }

        var perPid: [pid_t: UInt64] = [:]
        perPid.reserveCapacity(Int(count))
        for pid in pids.prefix(min(Int(count), pids.count)) where pid > 0 {
            var info = rusage_info_current()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                    proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, rebound)
                }
            }
            guard status == 0 else { continue }
            let total = info.ri_user_time.addingReportingOverflow(info.ri_system_time)
            guard !total.overflow,
                  let nanoseconds = MetricFormat.machTimeNanoseconds(
                      total.partialValue,
                      numerator: timebase.numer,
                      denominator: timebase.denom
                  ) else { continue }
            perPid[pid] = nanoseconds
        }
        return perPid
    }

    // MARK: - App CPU Alerts

    /// Baseline for `appCPUAlertSamples`, kept apart from `previousCPUSample`
    /// so panel refreshes of `topCPU` cannot consume or overwrite it.
    private var alertCPUPrevious: (time: TimeInterval, perPid: [pid_t: UInt64])?
    private let alertCPUSampleLock = NSLock()

    /// Drops the alert baseline so the next `appCPUAlertSamples()` call only primes.
    func resetAppCPUAlertBaseline() {
        alertCPUSampleLock.lock()
        alertCPUPrevious = nil
        alertCPUSampleLock.unlock()
    }

    /// App-level CPU shares for the alert evaluator, sampled against its own
    /// baseline. Priming calls (no baseline yet, a stale one, or a clock that
    /// did not advance) return [].
    func appCPUAlertSamples() -> [AppCPUSample] {
        let now = ProcessInfo.processInfo.systemUptime
        let current = Self.cpuTimePerPid()
        alertCPUSampleLock.lock()
        let previous = alertCPUPrevious
        alertCPUPrevious = (now, current)
        alertCPUSampleLock.unlock()

        guard let previous, now > previous.time, now - previous.time <= 30 else {
            return []
        }

        let elapsed = now - previous.time
        let processorCount = ProcessInfo.processInfo.activeProcessorCount
        var rows: [ProcessUsage] = []
        rows.reserveCapacity(current.count)
        for (pid, total) in current {
            guard let before = previous.perPid[pid] else { continue }
            let percentage = MetricFormat.processCPUPercentage(previousNanoseconds: before,
                                                                currentNanoseconds: total,
                                                                elapsed: elapsed,
                                                                processorCount: processorCount)
            guard percentage >= 0.01 else { continue }
            rows.append(ProcessUsage(pid: pid, name: "pid \(pid)", value: percentage))
        }

        return groupedByApp(rows, sampleStartedAt: nil).map { row in
            AppCPUSample(key: NSRunningApplication(processIdentifier: row.pid)?.bundleIdentifier ?? "pid:\(row.pid)",
                         ownerPid: row.pid,
                         displayName: row.name,
                         cores: Self.appCPUCores(percentage: row.value, processorCount: processorCount),
                         sampledAt: now)
        }
    }

    /// Converts a machine-share percentage (0–100) into CPU cores used.
    static func appCPUCores(percentage: Double, processorCount: Int) -> Double {
        MetricFormat.appCPUCores(percentage: percentage, processorCount: processorCount)
    }

    // MARK: - Memory

    func topMemory(limit: Int = 5) -> [ProcessUsage] {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        if let cached = limitedRows(memoryCache, limit: limit, now: now, maxAge: memoryCacheFreshSeconds) {
            cacheLock.unlock()
            return cached
        }
        if memoryLoading {
            let cached = limitedRows(memoryCache, limit: limit, now: now, maxAge: staleCacheSeconds) ?? []
            cacheLock.unlock()
            return cached
        }
        memoryLoading = true
        cacheLock.unlock()

        let sampleStartedAt: UInt64? = AppFeature.killProcess.isAvailable ? mach_absolute_time() : nil
        let result = Shell.run("/bin/ps", ["-Aceo", "pid,rss,comm", "-m"])
        // ps enumerates and ranks the candidates; rss (KiB) is only the
        // fallback value. The figure shown is the kernel's physical
        // footprint, the same one Activity Monitor's Memory column uses —
        // rss counts shared and purgeable pages and over-reports (issue #174).
        let rows = result.status == 0
            ? groupedByApp(parsePS(result.output, maxRows: rawProcessRowLimit(for: limit)) { (Double($0) ?? 0) * 1024 }
                .map { row in
                    guard let footprint = Self.physicalFootprint(of: row.pid) else { return row }
                    return ProcessUsage(pid: row.pid, name: row.name, value: footprint)
                }, sampleStartedAt: sampleStartedAt)
            : nil
        return finishMemory(rows, limit: limit)
    }

    /// The kernel's physical memory footprint of a process, readable for any
    /// process without special privileges. Returns nil when the process died
    /// between the ps snapshot and this call.
    private static func physicalFootprint(of pid: pid_t) -> Double? {
        var info = rusage_info_current()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, rebound)
            }
        }
        guard status == 0, info.ri_phys_footprint > 0 else { return nil }
        return Double(info.ri_phys_footprint)
    }

    /// Lines look like "  437  12.5 WindowServer" (value column varies).
    private func parsePS(_ output: String, maxRows: Int, transform: (String) -> Double) -> [ProcessUsage] {
        var rows: [ProcessUsage] = []
        for line in output.split(separator: "\n").dropFirst() {
            let columns = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard columns.count == 3, let pid = pid_t(columns[0]) else { continue }
            let value = transform(String(columns[1]))
            guard value > 0 else { continue }
            rows.append(ProcessUsage(pid: pid,
                                     name: String(columns[2]).trimmingCharacters(in: .whitespaces),
                                     value: value))
            if rows.count >= maxRows { break }
        }
        return rows
    }

    private func rawProcessRowLimit(for limit: Int) -> Int {
        max(limit * 10, 120)
    }

    // MARK: - Consolidation

    /// Sums per-process values under each process's responsible app and keeps
    /// the heaviest `limit` rows. The row's pid becomes the responsible pid,
    /// so the app's proper name and icon are shown.
    private func groupedByApp(_ rows: [ProcessUsage], sampleStartedAt: UInt64?) -> [ProcessUsage] {
        var totals: [pid_t: Double] = [:]
        var fallbackNames: [pid_t: String] = [:]
        var unsafeOwners: Set<pid_t> = []
        let identityCutoff = AppFeature.killProcess.isAvailable ? sampleStartedAt : nil

        for row in rows {
            let owner = ResponsibleProcess.owner(of: row.pid)
            if let identityCutoff, !Self.processExisted(row.pid, before: identityCutoff) {
                unsafeOwners.insert(owner)
            }
            totals[owner, default: 0] += row.value
            if fallbackNames[owner] == nil {
                fallbackNames[owner] = row.name
            }
        }

        let grouped = totals
            .sorted { $0.value > $1.value }
            .map { owner, value in
                ProcessUsage(pid: owner,
                             name: ResponsibleProcess.displayName(pid: owner,
                                                                  fallback: fallbackNames[owner] ?? "pid \(owner)"),
                             value: value)
            }
        return withForceQuitIdentity(grouped, sampleStartedAt: identityCutoff, unsafeOwners: unsafeOwners)
    }

    private func reconciledUsageRows(_ rows: [ProcessUsage],
                                     aggregatePercentage: Double?) -> [ProcessUsage] {
        let sampledTotal = rows.reduce(0) { $0 + $1.value }
        let scale = MetricFormat.processReconciliationScale(sampledTotal: sampledTotal,
                                                             aggregatePercentage: aggregatePercentage)
        return rows.map { row in
            ProcessUsage(pid: row.pid,
                         name: row.name,
                         value: MetricFormat.boundedPercentage(row.value * scale),
                         startedAt: row.startedAt)
        }
    }

    private func groupedNetworkByApp(_ samples: [NetworkProcessSample], sampleStartedAt: UInt64?) -> [ProcessUsage] {
        var totals: [pid_t: (down: Double, up: Double)] = [:]
        var fallbackNames: [pid_t: String] = [:]
        var unsafeOwners: Set<pid_t> = []
        let identityCutoff = AppFeature.killProcess.isAvailable ? sampleStartedAt : nil

        for sample in samples {
            let owner = ResponsibleProcess.owner(of: sample.pid)
            if let identityCutoff, !Self.processExisted(sample.pid, before: identityCutoff) {
                unsafeOwners.insert(owner)
            }
            var total = totals[owner] ?? (0, 0)
            total.down += sample.bytesIn
            total.up += sample.bytesOut
            totals[owner] = total
            if fallbackNames[owner] == nil {
                fallbackNames[owner] = sample.name
            }
        }

        let grouped = totals
            .map { owner, value in
                ProcessUsage(pid: owner,
                             name: ResponsibleProcess.displayName(pid: owner,
                                                                  fallback: fallbackNames[owner] ?? "pid \(owner)"),
                             value: value.down + value.up,
                             networkDownBytesPerSec: value.down,
                             networkUpBytesPerSec: value.up)
            }
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
        return withForceQuitIdentity(grouped, sampleStartedAt: identityCutoff, unsafeOwners: unsafeOwners)
    }

    /// Bind only processes that existed before sampling began. A new process
    /// holding a sampled PID must never supply the cached row's kill identity.
    private func withForceQuitIdentity(_ rows: [ProcessUsage],
                                       sampleStartedAt: UInt64?,
                                       unsafeOwners: Set<pid_t>) -> [ProcessUsage] {
        guard AppFeature.killProcess.isAvailable, let sampleStartedAt else { return rows }
        return rows.enumerated().map { index, row in
            guard index < maximumCachedRows, !unsafeOwners.contains(row.pid),
                  let startedAt = KillProcessService.startTime(for: row.pid),
                  Self.processExisted(row.pid, before: sampleStartedAt) else { return row }
            return ProcessUsage(pid: row.pid, name: row.name, value: row.value,
                                networkDownBytesPerSec: row.networkDownBytesPerSec,
                                networkUpBytesPerSec: row.networkUpBytesPerSec,
                                startedAt: startedAt)
        }
    }

    /// Kernel boot-relative time avoids wall-clock changes during a sample.
    private static func processExisted(_ pid: pid_t, before sampleStartedAt: UInt64) -> Bool {
        var info = rusage_info_current()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, rebound)
            }
        }
        return status == 0 && info.ri_proc_start_abstime > 0
            && info.ri_proc_start_abstime <= sampleStartedAt
    }

    // MARK: - GPU

    private var previousGPUSample: (time: TimeInterval, perPid: [pid_t: Double])?
    private let gpuSampleLock = NSLock()

    /// Per-process GPU share since the previous call. The first call after a
    /// while only primes the baseline and returns [] — callers show a
    /// "measuring" placeholder until the next tick.
    func topGPU(limit: Int = 5,
                sampleInterval: TimeInterval = 2,
                aggregatePercentage: Double? = nil) -> [ProcessUsage] {
        let now = ProcessInfo.processInfo.systemUptime
        let minimumInterval = max(0.5, sampleInterval * 0.8)

        gpuSampleLock.lock()
        let previousTime = previousGPUSample?.time
        gpuSampleLock.unlock()
        if let previousTime, now - previousTime < minimumInterval {
            return cachedTop(.gpu, limit: limit, maxAge: staleCacheSeconds) ?? []
        }

        cacheLock.lock()
        if gpuLoading {
            let cached = limitedRows(gpuCache, limit: limit, now: now, maxAge: staleCacheSeconds) ?? []
            cacheLock.unlock()
            return cached
        }
        gpuLoading = true
        cacheLock.unlock()

        let sampleStartedAt: UInt64? = AppFeature.killProcess.isAvailable ? mach_absolute_time() : nil
        let current = Self.gpuTimePerPid()
        gpuSampleLock.lock()
        let previous = previousGPUSample
        previousGPUSample = (now, current)
        gpuSampleLock.unlock()

        guard let previous, now > previous.time,
              now - previous.time < max(30, sampleInterval * 4) // stale baseline => re-prime
        else { return finishGPU(nil, limit: limit) }

        let elapsedNs = (now - previous.time) * 1_000_000_000
        var rows: [ProcessUsage] = []
        for (pid, total) in current {
            guard let before = previous.perPid[pid], total > before else { continue }
            let percent = (total - before) / elapsedNs * 100
            guard percent >= 0.05 else { continue }
            rows.append(ProcessUsage(pid: pid, name: "pid \(pid)", value: min(percent, 100)))
        }
        let groupedRows = reconciledUsageRows(groupedByApp(rows, sampleStartedAt: sampleStartedAt),
                                               aggregatePercentage: aggregatePercentage)
        return finishGPU(groupedRows, limit: limit)
    }

    private func finishCPU(_ rows: [ProcessUsage]?, limit: Int) -> [ProcessUsage] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        cpuLoading = false
        if let rows {
            cpuCache = cachedRows(from: rows)
            return Array(rows.prefix(limit))
        }
        return limitedRows(cpuCache, limit: limit, now: ProcessInfo.processInfo.systemUptime, maxAge: staleCacheSeconds) ?? []
    }

    private func finishMemory(_ rows: [ProcessUsage]?, limit: Int) -> [ProcessUsage] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        memoryLoading = false
        if let rows {
            memoryCache = cachedRows(from: rows)
            return Array(rows.prefix(limit))
        }
        return limitedRows(memoryCache, limit: limit, now: ProcessInfo.processInfo.systemUptime, maxAge: staleCacheSeconds) ?? []
    }

    private func finishGPU(_ rows: [ProcessUsage]?, limit: Int) -> [ProcessUsage] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        gpuLoading = false
        if let rows {
            gpuCache = cachedRows(from: rows)
            return Array(rows.prefix(limit))
        }
        return limitedRows(gpuCache, limit: limit, now: ProcessInfo.processInfo.systemUptime, maxAge: staleCacheSeconds) ?? []
    }

    private func cachedRows(from rows: [ProcessUsage]) -> CachedRows {
        CachedRows(rows: Array(rows.prefix(maximumCachedRows)),
                   updatedAt: ProcessInfo.processInfo.systemUptime)
    }

    private func limitedRows(_ cache: CachedRows?, limit: Int, now: TimeInterval, maxAge: TimeInterval) -> [ProcessUsage]? {
        guard let cache, now - cache.updatedAt <= maxAge else { return nil }
        return Array(cache.rows.prefix(limit))
    }

    /// Walks the accelerator's user clients and sums `accumulatedGPUTime`
    /// (nanoseconds of GPU work since the context was created) per process.
    private static func gpuTimePerPid() -> [pid_t: Double] {
        var perPid: [pid_t: Double] = [:]

        var accelIterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOAccelerator"),
                                           &accelIterator) == kIOReturnSuccess else { return perPid }
        defer { IOObjectRelease(accelIterator) }

        var accelerator = IOIteratorNext(accelIterator)
        while accelerator != 0 {
            defer {
                IOObjectRelease(accelerator)
                accelerator = IOIteratorNext(accelIterator)
            }

            var clients = io_iterator_t()
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &clients) == kIOReturnSuccess
            else { continue }
            defer { IOObjectRelease(clients) }

            var client = IOIteratorNext(clients)
            while client != 0 {
                defer {
                    IOObjectRelease(client)
                    client = IOIteratorNext(clients)
                }

                guard let creatorRef = IORegistryEntryCreateCFProperty(
                          client, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0),
                      let creator = creatorRef.takeRetainedValue() as? String,
                      let pid = Self.pid(fromCreator: creator)
                else { continue }

                guard let usageRef = IORegistryEntryCreateCFProperty(
                          client, "AppUsage" as CFString, kCFAllocatorDefault, 0),
                      let usage = usageRef.takeRetainedValue() as? [[String: Any]]
                else { continue }

                for entry in usage {
                    if let time = entry["accumulatedGPUTime"] as? Double {
                        perPid[pid, default: 0] += time
                    } else if let time = entry["accumulatedGPUTime"] as? Int64 {
                        perPid[pid, default: 0] += Double(time)
                    }
                }
            }
        }
        return perPid
    }

    /// "pid 437, WindowServer" → 437
    private static func pid(fromCreator creator: String) -> pid_t? {
        guard creator.hasPrefix("pid ") else { return nil }
        let digits = creator.dropFirst(4).prefix { $0.isNumber }
        return pid_t(digits)
    }

}
