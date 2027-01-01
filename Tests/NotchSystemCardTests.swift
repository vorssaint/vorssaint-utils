// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The island System page's Temperatures card: which chip leads, its graph,
/// its attention state, and the room the island makes for it.
enum NotchSystemCardTests {
    static func run(_ suite: TestSuite) {
        func reading(cpu: Double?, gpu: Double?, history: [Double] = [],
                     threshold: Int = 90) -> NotchTemperatureReading? {
            NotchSystemCardSupport.temperature(cpu: cpu, gpu: gpu, history: history, threshold: threshold)
        }
        let idle = reading(cpu: 37.5, gpu: 36)
        suite.expect(idle?.chip == .cpu && idle?.celsius == 37.5, "the hotter chip leads the card")
        let gpuBound = reading(cpu: 50, gpu: 61)
        suite.expect(gpuBound?.chip == .gpu && gpuBound?.celsius == 61, "a hotter GPU leads the card")
        suite.expect(reading(cpu: nil, gpu: 40)?.chip == .gpu, "one missing reading leaves the other")
        suite.expect(reading(cpu: nil, gpu: nil) == nil, "no reading leaves the card waiting")
        suite.expect(reading(cpu: 89.9, gpu: nil)?.wantsAttention == false, "below the threshold stays calm")
        suite.expect(reading(cpu: 90, gpu: nil)?.wantsAttention == true, "the threshold itself needs attention")
        suite.expect(reading(cpu: 71, gpu: nil, threshold: 70)?.wantsAttention == true,
                     "the threshold compares Celsius, whatever unit is displayed")
        suite.expect(reading(cpu: 60, gpu: 44, history: [40, 50, 60])?.graph == [0.25, 0.375, 0.5],
                     "the graph draws the hotter chip's recorded history, 20–100 °C up the card")
        suite.expect(reading(cpu: 30, gpu: nil, history: [10, 120])?.graph == [0, 1],
                     "the graph stays inside the card")

        let domain = "com.vorssaint.tests.notch-system-cards"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        for feature in AppFeature.allCases { defaults.set(false, forKey: feature.availabilityKey) }
        defaults.set(true, forKey: DefaultsKey.monitorSysTemps)
        defaults.set(true, forKey: AppFeature.monitorMemory.availabilityKey)
        suite.expect(!NotchSystemCardSupport.showsTemperatures(in: defaults)
                     && NotchSupport.systemCardCount(hasBattery: false, in: defaults) == 1,
                     "without a chip monitor there is no Temperatures card")
        defaults.set(true, forKey: AppFeature.monitorGPU.availabilityKey)
        suite.expect(NotchSystemCardSupport.showsTemperatures(in: defaults)
                     && NotchSupport.systemCardCount(hasBattery: false, in: defaults) == 3,
                     "a chip monitor adds the Temperatures card, and the island makes room for it")
        defaults.set(false, forKey: DefaultsKey.monitorSysTemps)
        suite.expect(!NotchSystemCardSupport.showsTemperatures(in: defaults)
                     && NotchSupport.systemCardCount(hasBattery: false, in: defaults) == 2,
                     "hiding Temperatures removes the card and its room")
    }
}
