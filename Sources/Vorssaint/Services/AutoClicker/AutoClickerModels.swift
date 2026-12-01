// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

public enum AutoClickerMode: String, CaseIterable, Identifiable, Codable {
    case single
    case macro

    public var id: String { rawValue }
}

public enum AutoClickerTargetMode: String, CaseIterable, Identifiable, Codable {
    case cursor
    case fixedPoint

    public var id: String { rawValue }
}

public struct AutoClickerMacroStep: Identifiable, Codable, Equatable {
    public var id: UUID
    public var x: Double
    public var y: Double
    public var button: AutoClickerButton
    public var delayAfterMs: Int
    public var clickCount: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case x
        case y
        case button
        case delayAfterMs
        case clickCount
    }

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        button: AutoClickerButton = .left,
        delayAfterMs: Int = 200,
        clickCount: Int = 1
    ) {
        self.id = id
        self.x = AutoClickerCoordinates.sanitizedCoordinate(x)
        self.y = AutoClickerCoordinates.sanitizedCoordinate(y)
        self.button = button
        self.delayAfterMs = AutoClickerCoordinates.clampedDelayMs(delayAfterMs)
        self.clickCount = max(1, min(clickCount, 2))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let x = try container.decode(Double.self, forKey: .x)
        let y = try container.decode(Double.self, forKey: .y)
        guard AutoClickerCoordinates.isValidPoint(x: x, y: y) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Macro step coordinates must be finite and within supported display bounds."
                )
            )
        }
        let button = try container.decode(AutoClickerButton.self, forKey: .button)
        let delayAfterMs = try container.decode(Int.self, forKey: .delayAfterMs)
        let clickCount = try container.decode(Int.self, forKey: .clickCount)
        self.init(
            id: id,
            x: x,
            y: y,
            button: button,
            delayAfterMs: delayAfterMs,
            clickCount: clickCount
        )
    }
}

public struct AutoClickerMacro: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var steps: [AutoClickerMacroStep]
    public var repeatCount: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case steps
        case repeatCount
    }

    public init(
        id: UUID = UUID(),
        name: String,
        steps: [AutoClickerMacroStep] = [],
        repeatCount: Int = 1
    ) {
        self.id = id
        self.name = name
        self.steps = steps
        self.repeatCount = max(0, repeatCount)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let steps = try container.decode([AutoClickerMacroStep].self, forKey: .steps)
        let repeatCount = try container.decode(Int.self, forKey: .repeatCount)
        self.init(id: id, name: name, steps: steps, repeatCount: repeatCount)
    }
}

public enum AutoClickerMacroStore {
    public static func encode(_ macros: [AutoClickerMacro]) -> String {
        guard let data = try? JSONEncoder().encode(macros),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        return json
    }

    private struct LossyMacro: Decodable {
        let value: AutoClickerMacro?

        init(from decoder: Decoder) {
            self.value = try? AutoClickerMacro(from: decoder)
        }
    }

    public static func decode(_ raw: String) -> [AutoClickerMacro] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([LossyMacro].self, from: data) else {
            return []
        }
        return decoded.compactMap(\.value)
    }
}

public enum AutoClickerCoordinates {
    public static let minDelayMs = 10
    public static let maxDelayMs = 3_600_000
    public static let maxCoordinate = 100_000.0

    public static func cgPoint(fromAppKitPoint point: CGPoint, primaryScreenMaxY: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenMaxY - point.y)
    }

    public static func appKitPoint(fromCGPoint point: CGPoint, primaryScreenMaxY: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenMaxY - point.y)
    }

    public static func clampedDelayMs(_ ms: Int) -> Int {
        min(max(ms, minDelayMs), maxDelayMs)
    }

    public static func clampedDelayMs(fromSeconds seconds: Double) -> Int {
        guard seconds.isFinite else {
            if seconds.isNaN { return minDelayMs }
            return seconds > 0 ? maxDelayMs : minDelayMs
        }
        let minSeconds = Double(minDelayMs) / 1000.0
        let maxSeconds = Double(maxDelayMs) / 1000.0
        let boundedSeconds = min(max(seconds, minSeconds), maxSeconds)
        return clampedDelayMs(Int((boundedSeconds * 1000.0).rounded()))
    }

    public static func isValidCoordinate(_ value: Double) -> Bool {
        value.isFinite && abs(value) <= maxCoordinate
    }

    public static func isValidPoint(x: Double, y: Double) -> Bool {
        isValidCoordinate(x) && isValidCoordinate(y)
    }

    public static func isValidPoint(_ point: CGPoint) -> Bool {
        isValidPoint(x: Double(point.x), y: Double(point.y))
    }

    public static func sanitizedCoordinate(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, -maxCoordinate), maxCoordinate)
    }

    public static func roundedCoordinateInt(_ value: Double) -> Int {
        Int(sanitizedCoordinate(value).rounded())
    }
}
