// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Which windows stay sharp while Focus Blur covers the rest of the screen.
enum FocusBlurMode: String, CaseIterable {
    /// Only the front app's topmost window stays sharp.
    case activeWindow
    /// Every visible window of the front app stays sharp.
    case wholeApp

    static func sanitized(_ raw: String?) -> FocusBlurMode {
        raw.flatMap(FocusBlurMode.init(rawValue:)) ?? .activeWindow
    }
}

/// The part of a window-server entry the overlay needs to place itself.
struct FocusBlurWindowInfo: Equatable {
    let number: Int
    let ownerPID: Int32
    let layer: Int
    let bounds: CGRect

    /// Menus, the Dock, status items and tiny helper windows are not what
    /// someone is working in.
    static let minimumSide: CGFloat = 100

    var isNormalWindow: Bool {
        layer == 0 && bounds.width > Self.minimumSide && bounds.height > Self.minimumSide
    }

    init(number: Int, ownerPID: Int32, layer: Int, bounds: CGRect) {
        self.number = number
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
    }

    /// Reads one `CGWindowListCopyWindowInfo` entry. Number, owner and layer
    /// need no Screen Recording permission, unlike window titles.
    init?(dictionary: [String: Any]) {
        guard let number = (dictionary[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let ownerPID = (dictionary[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (dictionary[kCGWindowLayer as String] as? NSNumber)?.intValue
        else { return nil }
        var bounds = CGRect.zero
        if let box = dictionary[kCGWindowBounds as String] as? [String: CGFloat],
           let x = box["X"], let y = box["Y"], let width = box["Width"], let height = box["Height"] {
            bounds = CGRect(x: x, y: y, width: width, height: height)
        }
        self.init(number: number, ownerPID: ownerPID, layer: layer, bounds: bounds)
    }
}

struct FocusBlurRGB: Equatable {
    let red: Double
    let green: Double
    let blue: Double
}

/// Everything the overlay reads from preferences, already clamped so a hand
/// edited or imported value can never produce an invisible or broken layer.
struct FocusBlurSettings: Equatable {
    var mode: FocusBlurMode
    var blurEnabled: Bool
    var tint: FocusBlurRGB
    var tintOpacity: Double
    var grainLevel: Double
    var fadeEnabled: Bool

    static func load(from defaults: UserDefaults = .standard) -> FocusBlurSettings {
        FocusBlurSettings(
            mode: .sanitized(defaults.string(forKey: DefaultsKey.focusBlurMode)),
            blurEnabled: defaults.object(forKey: DefaultsKey.focusBlurBlurEnabled) as? Bool ?? true,
            tint: FocusBlurSupport.rgb(fromHex: defaults.string(forKey: DefaultsKey.focusBlurTintColor)),
            tintOpacity: FocusBlurSupport.sanitizedTintOpacity(
                defaults.object(forKey: DefaultsKey.focusBlurTintOpacity) as? Double
                    ?? FocusBlurSupport.defaultTintOpacity),
            grainLevel: FocusBlurSupport.sanitizedGrainLevel(
                defaults.double(forKey: DefaultsKey.focusBlurGrainLevel)),
            fadeEnabled: defaults.bool(forKey: DefaultsKey.focusBlurFadeEnabled))
    }
}

enum FocusBlurSupport {
    static let defaultTintHex = "000000"
    static let defaultTintOpacity = 0.5
    static let tintOpacityRange: ClosedRange<Double> = 0.1...1.0
    static let grainLevelRange: ClosedRange<Double> = 0...0.5

    // MARK: - Choosing the window the overlay sits under

    /// The window number the overlay is ordered directly below, or nil when the
    /// front app has no normal window on screen (the overlay then hides).
    ///
    /// `windows` is the window server's on-screen list, front to back.
    /// `excluding` holds the overlay's own windows, which are large and sit at
    /// the normal layer: without it the overlay could anchor to itself while
    /// this app is in front.
    static func anchorWindowNumber(in windows: [FocusBlurWindowInfo],
                                   frontmostPID: Int32?,
                                   mode: FocusBlurMode,
                                   excluding ownNumbers: Set<Int> = []) -> Int? {
        guard let frontmostPID else { return nil }
        let candidates = windows.filter {
            $0.ownerPID == frontmostPID && $0.isNormalWindow && !ownNumbers.contains($0.number)
        }
        switch mode {
        case .activeWindow: return candidates.first?.number
        case .wholeApp: return candidates.last?.number
        }
    }

    // MARK: - Clamping

    static func sanitizedTintOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultTintOpacity }
        return min(max(value, tintOpacityRange.lowerBound), tintOpacityRange.upperBound)
    }

    static func sanitizedGrainLevel(_ value: Double) -> Double {
        guard value.isFinite else { return grainLevelRange.lowerBound }
        return min(max(value, grainLevelRange.lowerBound), grainLevelRange.upperBound)
    }

    // MARK: - Tint colour storage

    /// Six hex digits, with or without a leading "#". Anything else is nil.
    static func parseHex(_ text: String?) -> FocusBlurRGB? {
        guard var text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return FocusBlurRGB(red: Double((value >> 16) & 0xFF) / 255,
                            green: Double((value >> 8) & 0xFF) / 255,
                            blue: Double(value & 0xFF) / 255)
    }

    /// The stored colour, or the default black when it is missing or broken.
    static func rgb(fromHex text: String?) -> FocusBlurRGB {
        parseHex(text) ?? parseHex(defaultTintHex) ?? FocusBlurRGB(red: 0, green: 0, blue: 0)
    }

    static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ component: Double) -> Int {
            guard component.isFinite else { return 0 }
            return Int((min(max(component, 0), 1) * 255).rounded())
        }
        return String(format: "%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    // MARK: - Film grain

    static let grainTileSide = 256

    /// One monochrome noise tile, generated on first use and kept for the life
    /// of the process; every overlay repeats it.
    static let grainTile: CGImage? = makeGrainTile()

    private static func makeGrainTile() -> CGImage? {
        let side = grainTileSide
        var pixels = [UInt8](repeating: 0, count: side * side)
        for index in pixels.indices {
            pixels[index] = UInt8.random(in: 0...255)
        }
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress,
                      width: side, height: side,
                      bitsPerComponent: 8, bytesPerRow: side,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        }
    }
}
