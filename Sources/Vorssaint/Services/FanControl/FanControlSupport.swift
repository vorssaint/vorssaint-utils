// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FanControlFanReading: Codable, Equatable, Identifiable, Sendable {
    let index: Int
    let actualRPM: Double
    let minimumRPM: Double
    let maximumRPM: Double
    let targetRPM: Double
    let isManuallyControlled: Bool

    var id: Int { index }
}

enum FanControlMode: String, Codable, Sendable {
    case system
    case manual
    case curve
}

enum FanControlTemperatureSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case averageSoC
    case hottestSoC
    case averageCPU
    case hottestCPU
    case hottestGPU

    var id: String { rawValue }
}

struct FanControlTemperatureReading: Codable, Equatable, Sendable {
    let source: FanControlTemperatureSource
    let celsius: Double
}

struct FanControlTemperatureSample {
    let readings: [FanControlTemperatureReading]
    let gpuPoweredDown: Bool
}

struct FanControlCurvePoint: Codable, Equatable, Sendable {
    var temperature: Int
    var coolingLevel: Int
}

struct FanControlCurve: Codable, Equatable, Sendable {
    var sensor: FanControlTemperatureSource
    var points: [FanControlCurvePoint]
}

struct FanControlConfiguration: Codable, Equatable, Sendable {
    var mode: FanControlMode
    var manualLevel: Int
    var curves: [FanControlCurve]

    static let defaultCurve = FanControlCurve(
        sensor: .hottestSoC,
        points: [
            FanControlCurvePoint(temperature: 50, coolingLevel: 0),
            FanControlCurvePoint(temperature: 70, coolingLevel: 100),
        ]
    )

    static func manual(level: Int) -> FanControlConfiguration {
        FanControlConfiguration(mode: .manual, manualLevel: level,
                                curves: [])
    }

    static func curve(_ curves: [FanControlCurve]) -> FanControlConfiguration {
        FanControlConfiguration(mode: .curve,
                                manualLevel: FanControlPolicy.defaultCoolingLevel,
                                curves: curves)
    }

    static func encodeCurves(_ curves: [FanControlCurve]) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(curves) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decodeCurves(_ value: String) -> [FanControlCurve]? {
        guard let data = value.data(using: .utf8),
              let curves = try? JSONDecoder().decode([FanControlCurve].self, from: data),
              FanControlPolicy.validCurves(curves) else { return nil }
        return curves
    }

    static var defaultCurvesStorage: String {
        encodeCurves([defaultCurve]) ?? "[]"
    }
}

struct FanControlSnapshot: Codable, Equatable, Sendable {
    var fans: [FanControlFanReading]
    var isCooling: Bool
    var endsAt: Date?
    var stopReason: FanControlStopReason?
    var coolingLevel: Int?
    var configuration: FanControlConfiguration?
    var temperatures: [FanControlTemperatureReading]?
    var gpuPoweredDown: Bool?

    static let empty = FanControlSnapshot(fans: [], isCooling: false,
                                          endsAt: nil, stopReason: nil,
                                          coolingLevel: nil,
                                          configuration: nil,
                                          temperatures: nil)

    var availableTemperatureSources: Set<FanControlTemperatureSource> {
        var sources = Set((temperatures ?? []).map(\.source))
        if gpuPoweredDown == true { sources.insert(.hottestGPU) }
        return sources
    }
}

enum FanControlStopReason: String, Codable, Equatable, Sendable {
    case timeLimit
    case appDisconnected
    case heartbeatLost
    case hardwareChanged
    case thermalPressure
    case temperatureUnavailable
    case recovery
}

enum FanControlErrorCode: String, Codable, Equatable, Error, Sendable {
    case noFans
    case unsupportedHardware
    case alreadyControlled
    case authorizationRequired
    case helperUnavailable
    case controlFailed
}

struct FanControlResponse: Codable, Equatable, Sendable {
    // Advertised by status even if the helper cannot read fan telemetry.
    var supportsUnregisterPreparation: Bool?
    let succeeded: Bool
    let snapshot: FanControlSnapshot
    let error: FanControlErrorCode?
    // Advertised by an accepted Apply. Older helpers omit this key.
    let supportsOwnedRestore: Bool?
    // Present only when this request caused the stop. The snapshot is global.
    let localStopReason: FanControlStopReason?
    // The failed Apply made no manual change or rolled its own writes back.
    let retryableApply: Bool?

    static func success(_ snapshot: FanControlSnapshot,
                        supportsOwnedRestore: Bool? = nil) -> FanControlResponse {
        FanControlResponse(succeeded: true, snapshot: snapshot, error: nil,
                           supportsOwnedRestore: supportsOwnedRestore, localStopReason: nil, retryableApply: nil)
    }

    static func failure(_ error: FanControlErrorCode,
                        snapshot: FanControlSnapshot = .empty,
                        localStopReason: FanControlStopReason? = nil,
                        retryableApply: Bool? = nil) -> FanControlResponse {
        FanControlResponse(succeeded: false, snapshot: snapshot, error: error,
                           supportsOwnedRestore: nil, localStopReason: localStopReason, retryableApply: retryableApply)
    }
}

enum FanControlPolicy {
    /// Retained only for the legacy XPC entry point used by older app builds.
    static let coolingDuration: TimeInterval = 15 * 60
    static let heartbeatLimit: TimeInterval = 7
    static let verificationFailureLimit = 3
    static let temperatureFailureLimit = 3
    static let maximumFanCount = 8
    static let maximumSaneRPM = 20_000.0
    static let minimumCoolingLevel = 0
    static let maximumCoolingLevel = 100
    static let coolingLevelStep = 5
    static let defaultCoolingLevel = maximumCoolingLevel
    static let minimumCurveTemperature = 20
    static let maximumCurveTemperature = 110
    static let minimumCurvePointCount = 2
    static let maximumCurvePointCount = 8
    static let maximumCurveCount = FanControlTemperatureSource.allCases.count
    static let curveHysteresis = 2.0

    static func isAutomaticMode(_ mode: UInt8) -> Bool {
        mode == 0 || mode == 3
    }

    static func fanCount(from value: Double) -> Int? {
        guard value.isFinite else { return nil }
        let rounded = value.rounded()
        guard abs(value - rounded) < 0.001 else { return nil }
        let count = Int(rounded)
        return (1...maximumFanCount).contains(count) ? count : nil
    }

    static func validBounds(minimum: Double, maximum: Double) -> Bool {
        minimum.isFinite && maximum.isFinite
            && minimum >= 0 && maximum > minimum && maximum <= maximumSaneRPM
    }

    static func validReading(_ value: Double) -> Bool {
        value.isFinite && value >= 0 && value <= maximumSaneRPM
    }

    static func validCoolingLevel(_ level: Int) -> Bool {
        (minimumCoolingLevel...maximumCoolingLevel).contains(level)
            && level.isMultiple(of: coolingLevelStep)
    }

    static func targetRPMMatches(target: Double, expected: Double) -> Bool {
        target.isFinite && expected.isFinite
            && abs(target - expected) <= max(2, expected * 0.001)
    }

    /// Not every Mac exposes `Ftst`. Where it is present the unlock write has to
    /// succeed; where it is absent there is nothing to force and nothing to fail.
    static func forceTestSatisfied(keyExists: Bool, writeSucceeded: Bool) -> Bool {
        !keyExists || writeSucceeded
    }

    static func coolingTargetRPM(minimum: Double, maximum: Double,
                                 level: Int) -> Double? {
        guard validBounds(minimum: minimum, maximum: maximum),
              validCoolingLevel(level) else { return nil }
        return minimum + (maximum - minimum) * Double(level) / 100
    }

    static func validConfiguration(_ configuration: FanControlConfiguration) -> Bool {
        switch configuration.mode {
        case .system:
            return true
        case .manual:
            return validCoolingLevel(configuration.manualLevel)
        case .curve:
            return validCurves(configuration.curves)
        }
    }

    static func validCurves(_ curves: [FanControlCurve]) -> Bool {
        guard (1...maximumCurveCount).contains(curves.count),
              Set(curves.map(\.sensor)).count == curves.count else { return false }
        return curves.allSatisfy(validCurve)
    }

    static func validCurve(_ curve: FanControlCurve) -> Bool {
        guard (minimumCurvePointCount...maximumCurvePointCount).contains(curve.points.count) else {
            return false
        }
        for (index, point) in curve.points.enumerated() {
            guard (minimumCurveTemperature...maximumCurveTemperature).contains(point.temperature),
                  validCoolingLevel(point.coolingLevel) else { return false }
            if index > 0 {
                let previous = curve.points[index - 1]
                guard point.temperature > previous.temperature,
                      point.coolingLevel >= previous.coolingLevel else { return false }
            }
        }
        return true
    }

    static func nextCurvePoint(for points: [FanControlCurvePoint]) -> FanControlCurvePoint? {
        guard points.count < maximumCurvePointCount,
              let first = points.first,
              let last = points.last else { return nil }
        var best: (index: Int, gap: Int)?
        for index in 1..<points.count {
            let gap = points[index].temperature - points[index - 1].temperature
            if gap > 1, gap > (best?.gap ?? 0) { best = (index, gap) }
        }
        if let best {
            let lower = points[best.index - 1]
            let upper = points[best.index]
            let temperature = lower.temperature + best.gap / 2
            let rawLevel = Double(lower.coolingLevel + upper.coolingLevel) / 2
            let level = Int((rawLevel / Double(coolingLevelStep)).rounded())
                * coolingLevelStep
            return FanControlCurvePoint(temperature: temperature, coolingLevel: level)
        }
        if last.temperature < maximumCurveTemperature {
            return FanControlCurvePoint(
                temperature: min(maximumCurveTemperature, last.temperature + 10),
                coolingLevel: last.coolingLevel
            )
        }
        if first.temperature > minimumCurveTemperature {
            return FanControlCurvePoint(
                temperature: max(minimumCurveTemperature, first.temperature - 10),
                coolingLevel: first.coolingLevel
            )
        }
        return nil
    }

    static func addingCurvePoint(to points: [FanControlCurvePoint]) -> [FanControlCurvePoint]? {
        guard let point = nextCurvePoint(for: points) else { return nil }
        var updated = points
        updated.append(point)
        updated.sort { $0.temperature < $1.temperature }
        guard validCurve(FanControlCurve(sensor: .hottestSoC, points: updated)) else { return nil }
        return updated
    }

    static func addingCurvePoint(to points: [FanControlCurvePoint],
                                 at temperature: Int) -> [FanControlCurvePoint]? {
        guard points.count < maximumCurvePointCount,
              let index = points.firstIndex(where: { $0.temperature > temperature }),
              index > 0 else { return nil }
        let lower = points[index - 1]
        let upper = points[index]
        guard lower.temperature < temperature else { return nil }

        let progress = Double(temperature - lower.temperature)
            / Double(upper.temperature - lower.temperature)
        let level = Double(lower.coolingLevel) + Double(upper.coolingLevel - lower.coolingLevel) * progress
        let steppedLevel = Int((level / Double(coolingLevelStep)).rounded()) * coolingLevelStep
        var updated = points
        updated.insert(FanControlCurvePoint(temperature: temperature, coolingLevel: steppedLevel), at: index)
        return updated
    }

    static func curveCoolingLevel(curves: [FanControlCurve],
                                  temperatures: [FanControlTemperatureReading],
                                  gpuPoweredDown: Bool = false,
                                  previousLevel: Int? = nil) -> Int? {
        guard let requested = evaluatedCurveCoolingLevel(curves: curves,
                                                         temperatures: temperatures,
                                                         gpuPoweredDown: gpuPoweredDown) else { return nil }
        guard let previousLevel, requested < previousLevel else { return requested }
        let warmerReadings = temperatures.map {
            FanControlTemperatureReading(source: $0.source,
                                         celsius: $0.celsius + curveHysteresis)
        }
        guard let held = evaluatedCurveCoolingLevel(curves: curves,
                                                    temperatures: warmerReadings,
                                                    gpuPoweredDown: gpuPoweredDown) else { return nil }
        return min(previousLevel, max(requested, held))
    }

    private static func evaluatedCurveCoolingLevel(curves: [FanControlCurve],
                                                   temperatures: [FanControlTemperatureReading],
                                                   gpuPoweredDown: Bool) -> Int? {
        guard validCurves(curves) else { return nil }
        let values = Dictionary(temperatures.map { ($0.source, $0.celsius) },
                                uniquingKeysWith: { _, newest in newest })
        var levels: [Int] = []
        for curve in curves {
            if curve.sensor == .hottestGPU, gpuPoweredDown, values[.hottestGPU] == nil {
                levels.append(curve.points[0].coolingLevel)
                continue
            }
            guard let temperature = values[curve.sensor], validTemperature(temperature) else {
                return nil
            }
            levels.append(interpolatedCoolingLevel(points: curve.points,
                                                   temperature: temperature))
        }
        return levels.max()
    }

    static func interpolatedCoolingLevel(points: [FanControlCurvePoint],
                                         temperature: Double) -> Int {
        guard let first = points.first, let last = points.last else {
            return minimumCoolingLevel
        }
        if temperature <= Double(first.temperature) { return first.coolingLevel }
        if temperature >= Double(last.temperature) { return last.coolingLevel }
        for index in 1..<points.count {
            let upper = points[index]
            guard temperature <= Double(upper.temperature) else { continue }
            let lower = points[index - 1]
            let progress = (temperature - Double(lower.temperature))
                / Double(upper.temperature - lower.temperature)
            let raw = Double(lower.coolingLevel)
                + Double(upper.coolingLevel - lower.coolingLevel) * progress
            let stepped = Int(ceil(raw / Double(coolingLevelStep) - 1e-9))
                * coolingLevelStep
            return min(maximumCoolingLevel, max(minimumCoolingLevel, stepped))
        }
        return last.coolingLevel
    }

    static func validTemperature(_ value: Double) -> Bool {
        value.isFinite && value >= 1 && value < 125
    }

    /// On MacBookPro18,3 these four keys reported 0.0 and 9.2 °C (to one
    /// decimal place) during GPU sleep. Other M1 layouts can return zeros
    /// when no working GPU sensor is available.
    static func gpuIsPoweredDown(modelIdentifier: String?,
                                 readings: [(key: String, value: Double?)]) -> Bool {
        guard modelIdentifier == "MacBookPro18,3", readings.count == 4 else { return false }
        let answers = readings.compactMap { reading in
            reading.value.map { (reading.key, $0) }
        }
        let values = Dictionary(answers, uniquingKeysWith: { _, latest in latest })
        guard values["Tg04"] == 0, values["Tg0C"] == 0,
              let tg05 = values["Tg05"], let tg0D = values["Tg0D"] else { return false }
        return (tg05 * 10).rounded() == 92 && (tg0D * 10).rounded() == 92
    }

    static func aggregatedTemperatures(
        cpuReadings: [(key: String, value: Double)],
        gpuReadings: [Double],
        platform: CPUTemperaturePlatform
    ) -> [FanControlTemperatureReading] {
        let validCPU = cpuReadings.filter {
            $0.value >= TemperatureSensorSelector.minimumChipTemperature
                && validTemperature($0.value)
        }
        let preferredCPU = validCPU.filter {
            TemperatureSensorSelector.isCPUCoreKey($0.key, platform: platform)
        }
        let cpu: [Double]
        if TemperatureSensorSelector.hasCPUCoreSet(platform: platform) {
            cpu = preferredCPU.map(\.value)
        } else if platform == .generic {
            cpu = validCPU.map(\.value)
        } else {
            cpu = []
        }
        let gpu = gpuReadings.filter {
            $0 >= TemperatureSensorSelector.minimumChipTemperature && validTemperature($0)
        }
        let soc = cpu + gpu

        var readings: [FanControlTemperatureReading] = []
        if !soc.isEmpty {
            readings.append(.init(source: .averageSoC,
                                  celsius: soc.reduce(0, +) / Double(soc.count)))
            if let hottest = soc.max() {
                readings.append(.init(source: .hottestSoC, celsius: hottest))
            }
        }
        if !cpu.isEmpty {
            readings.append(.init(source: .averageCPU,
                                  celsius: cpu.reduce(0, +) / Double(cpu.count)))
            if let hottest = cpu.max() {
                readings.append(.init(source: .hottestCPU, celsius: hottest))
            }
        }
        if let hottest = gpu.max() {
            readings.append(.init(source: .hottestGPU, celsius: hottest))
        }
        return readings
    }

    static func telemetryReadings(expectedCount: Int,
                                  readings: [Double?]) -> [Double]? {
        guard (1...maximumFanCount).contains(expectedCount),
              readings.count == expectedCount else { return nil }
        let values = readings.compactMap { $0 }
        guard values.count == expectedCount,
              values.allSatisfy(validReading) else { return nil }
        return values
    }

    static func menuBarValue(for speeds: [Double]) -> String? {
        guard !speeds.isEmpty, speeds.allSatisfy(validReading) else { return nil }
        return speeds.map { String(Int($0.rounded())) }.joined(separator: "/")
    }

    /// Hardware that does not report a usable maximum still reserves the
    /// historical four-digit "9999" width. Kept as a pure policy value so the
    /// standalone fan helper does not need sensor fixtures to use it.
    static let fallbackFanMaximumRPM = 9_999.0
    static let minimumFanReserveDigits = 4

    /// A maximum is only useful for sizing when it is a real, positive reading
    /// inside the same safe range fan readings use. Missing keys and nonsense
    /// values become the four-digit fallback.
    static func fanReserveMaximum(_ value: Double?) -> Double {
        guard let value, validReading(value), value > 0 else { return fallbackFanMaximumRPM }
        return value
    }

    /// Digits needed to show `maxRPM`. The reserve is a floor: a live reading
    /// above the reported maximum still grows the block, it is never clipped.
    static func menuBarReserveDigits(maxRPM: Double?) -> Int {
        let maximum = fanReserveMaximum(maxRPM)
        return max(minimumFanReserveDigits, String(Int(maximum.rounded())).count)
    }

    /// Widest reserve across the reported maxima; a short or empty list keeps
    /// the four-digit fallback.
    static func menuBarReserveDigits(maxSpeeds: [Double]) -> Int {
        maxSpeeds.map { menuBarReserveDigits(maxRPM: $0) }.max() ?? minimumFanReserveDigits
    }

    /// Per-fan "8888/8888"-style reservation. Each fan uses its own maximum,
    /// and any fan without a reported maximum falls back to four digits.
    static func menuBarReserveString(fanCount: Int, maxSpeeds: [Double]) -> String {
        guard fanCount > 0 else { return "" }
        return (0..<fanCount).map { index in
            let maximum = index < maxSpeeds.count ? maxSpeeds[index] : nil
            return String(repeating: "8", count: menuBarReserveDigits(maxRPM: maximum))
        }.joined(separator: "/")
    }

    /// Single-number reservation, sized by the fastest fan's maximum.
    static func menuBarAverageReserveString(maxSpeeds: [Double]) -> String {
        String(repeating: "8", count: menuBarReserveDigits(maxSpeeds: maxSpeeds))
    }

    static func menuBarWidthUnits(fanCount: Int, digits: Int = 5) -> Int {
        guard (1...maximumFanCount).contains(fanCount) else { return 0 }
        return 7 + fanCount * digits + (fanCount - 1)
    }

    /// The single averaged RPM number for the menu bar. Every reading must be
    /// valid, just like the per-fan form, so an absent or malformed fan hides
    /// the readout instead of skewing the mean. Zero is a valid reading and
    /// takes part in the average.
    static func averageMenuBarValue(for speeds: [Double]) -> String? {
        guard !speeds.isEmpty, speeds.allSatisfy(validReading) else { return nil }
        let total = speeds.reduce(0, +)
        return String(Int((total / Double(speeds.count)).rounded()))
    }

    /// Width for the single-number average form, as opposed to the joined
    /// per-fan form. Both reserve the same per-number digit count.
    static func menuBarAverageWidthUnits(fanCount: Int, digits: Int = 5) -> Int {
        guard (1...maximumFanCount).contains(fanCount) else { return 0 }
        return menuBarWidthUnits(fanCount: 1, digits: digits)
    }

    /// Averaging only makes sense for two-fan Macs with Fan Control available.
    static func averageMenuBarValueAvailable(fanCount: Int, featureAvailable: Bool) -> Bool {
        featureAvailable && fanCount >= 2
    }

    /// Opt-in gate shared by the menu bar renderer and the settings row. The
    /// preference is supplied by the caller so this file stays compilable in
    /// the standalone fan helper, which does not link the app's Defaults keys.
    static func usesAverageMenuBarValue(fanCount: Int,
                                        featureAvailable: Bool,
                                        isEnabled: Bool) -> Bool {
        guard averageMenuBarValueAvailable(fanCount: fanCount,
                                           featureAvailable: featureAvailable) else { return false }
        return isEnabled
    }

    static func restoreReason(now: Date,
                              endsAt: Date?,
                              heartbeatAge: TimeInterval,
                              verificationFailures: Int,
                              temperatureFailures: Int = 0,
                              thermalState: ProcessInfo.ThermalState) -> FanControlStopReason? {
        if let endsAt, now >= endsAt { return .timeLimit }
        if heartbeatAge > heartbeatLimit { return .heartbeatLost }
        if verificationFailures >= verificationFailureLimit { return .hardwareChanged }
        if temperatureFailures >= temperatureFailureLimit { return .temperatureUnavailable }
        if thermalState == .serious || thermalState == .critical {
            return .thermalPressure
        }
        return nil
    }
}

enum SMCValueCodec {
    static func decode(_ bytes: [UInt8], type: String) -> Double? {
        switch type {
        case "flt " where bytes.count == 4:
            let bits = UInt32(bytes[0])
                | UInt32(bytes[1]) << 8
                | UInt32(bytes[2]) << 16
                | UInt32(bytes[3]) << 24
            let value = Double(Float32(bitPattern: bits))
            return value.isFinite ? value : nil
        case "fpe2" where bytes.count == 2:
            let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(raw) / 4.0
        case "sp78" where bytes.count == 2:
            let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw)) / 256.0
        case "ui8 " where bytes.count == 1:
            return Double(bytes[0])
        case "ui16" where bytes.count == 2:
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32" where bytes.count == 4:
            return Double(UInt32(bytes[0]) << 24
                          | UInt32(bytes[1]) << 16
                          | UInt32(bytes[2]) << 8
                          | UInt32(bytes[3]))
        case "ioft" where bytes.count == 8:
            var raw: UInt64 = 0
            for (offset, byte) in bytes.enumerated() {
                raw |= UInt64(byte) << UInt64(offset * 8)
            }
            return Double(raw) / 65_536.0
        default:
            return nil
        }
    }

    static func encode(_ value: Double, type: String, size: Int) -> [UInt8]? {
        guard value.isFinite, value >= 0 else { return nil }
        switch type {
        case "flt " where size == 4:
            let float = Float32(value)
            guard float.isFinite else { return nil }
            let bits = float.bitPattern
            return [UInt8(bits & 0xff), UInt8((bits >> 8) & 0xff),
                    UInt8((bits >> 16) & 0xff), UInt8((bits >> 24) & 0xff)]
        case "fpe2" where size == 2:
            let scaled = (value * 4).rounded()
            guard scaled <= Double(UInt16.max) else { return nil }
            let raw = UInt16(scaled)
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        case "ui8 " where size == 1:
            guard value.rounded() == value, value <= Double(UInt8.max) else { return nil }
            return [UInt8(value)]
        case "ui16" where size == 2:
            guard value.rounded() == value, value <= Double(UInt16.max) else { return nil }
            let raw = UInt16(value)
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        case "ui32" where size == 4:
            guard value.rounded() == value, value <= Double(UInt32.max) else { return nil }
            let raw = UInt32(value)
            return [UInt8((raw >> 24) & 0xff), UInt8((raw >> 16) & 0xff),
                    UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        default:
            return nil
        }
    }
}
