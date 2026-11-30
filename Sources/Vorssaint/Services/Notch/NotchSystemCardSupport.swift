// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the island System page's Temperatures card shows: the hotter chip,
/// both readings, and a graph of the hotter chip over time.
struct NotchTemperatureReading: Equatable {
    enum Chip: Equatable { case cpu, gpu }
    /// The hotter chip; tapping the card opens its detail.
    let chip: Chip
    /// The hotter reading, in °C.
    let celsius: Double
    let cpu: Double?
    let gpu: Double?
    /// 0...1 up the card, the hotter chip at each sample, newest last.
    let graph: [Double]
    /// At or above the CPU-temperature alert threshold.
    let wantsAttention: Bool
}

/// The System page's card decisions that do not need a view, so the page and
/// the island's height agree on them and tests can read them.
enum NotchSystemCardSupport {
    /// The temperature graph spans 20–100 °C: idle chips sit near the bottom
    /// and throttling territory reaches the top.
    static let temperatureGraphFloor = 20.0
    static let temperatureGraphSpan = 80.0

    /// The card shows exactly when the panel's Temperatures grid does: its row
    /// is visible and a chip monitor is installed. The island counts the card
    /// from this same rule, so its height always fits the page.
    static func showsTemperatures(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.monitorSysTemps)
            && (AppFeature.monitorCPU.isAvailable(in: defaults) || AppFeature.monitorGPU.isAvailable(in: defaults))
    }

    /// The hotter chip leads; nil until either chip has a reading, while the
    /// card waits. The threshold is in °C whatever unit the card displays.
    static func temperature(cpu: Double?, gpu: Double?, cpuHistory: [Double], gpuHistory: [Double],
                            threshold: Int) -> NotchTemperatureReading? {
        let lead: (chip: NotchTemperatureReading.Chip, celsius: Double)
        switch (cpu, gpu) {
        case let (cpu?, gpu?): lead = gpu > cpu ? (.gpu, gpu) : (.cpu, cpu)
        case let (cpu?, nil): lead = (.cpu, cpu)
        case let (nil, gpu?): lead = (.gpu, gpu)
        case (nil, nil): return nil
        }
        // Both rings end at the same newest sample; a ring that started later
        // is simply shorter at the old end.
        let count = max(cpuHistory.count, gpuHistory.count)
        let graph = (0..<count).map { index -> Double in
            let fromNewest = count - 1 - index
            let hotter = [sample(cpuHistory, fromNewest), sample(gpuHistory, fromNewest)].compactMap { $0 }.max()
                ?? temperatureGraphFloor
            return min(1, max(0, (hotter - temperatureGraphFloor) / temperatureGraphSpan))
        }
        return NotchTemperatureReading(chip: lead.chip, celsius: lead.celsius, cpu: cpu, gpu: gpu,
                                       graph: graph, wantsAttention: lead.celsius >= Double(threshold))
    }

    private static func sample(_ history: [Double], _ fromNewest: Int) -> Double? {
        fromNewest < history.count ? history[history.count - 1 - fromNewest] : nil
    }
}
