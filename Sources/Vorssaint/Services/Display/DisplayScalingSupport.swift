// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A logical (point) size macOS can offer as a display mode.
struct ScaledResolution: Hashable, Comparable {
    let width: Int
    let height: Int

    static func < (lhs: ScaledResolution, rhs: ScaledResolution) -> Bool {
        (lhs.width, lhs.height) < (rhs.width, rhs.height)
    }
}

/// Who owns the override macOS reads for a display model.
enum DisplayScalingOverrideState: Equatable {
    case none
    /// Written by Vorssaint; `sizes` HiDPI point sizes.
    case vorssaint(sizes: Int)
    /// Placed by another app (BetterDisplay, SwitchResX) or by hand.
    case foreign(sizes: Int)
}

/// The override property list WindowServer reads for one display model, the
/// flexible resolution list Vorssaint offers through it, and the one-shot
/// administrator commands that install and remove it.
enum DisplayScalingSupport {
    static let overridesDirectory = "/Library/Displays/Contents/Resources/Overrides"
    /// Overrides macOS ships. One in `overridesDirectory` replaces it whole.
    static let systemOverridesDirectory = "/System/Library/Displays/Contents/Resources/Overrides"
    /// Marks a file Vorssaint wrote. WindowServer ignores keys it does not know.
    static let managedKey = "VorssaintManaged"
    static let scaleResolutionsKey = "scale-resolutions"
    static let originalSuffix = ".vorssaint-original"
    /// The trailing words macOS uses in a 16-byte entry to mark a HiDPI mode.
    static let hiDPIFlags: [UInt32] = [0x0000_0009, 0x0020_0000]

    /// Narrower than this the panel is not worth scaling (and the list
    /// would start below 720p points).
    static let minimumNativeWidth = 1_280
    /// The 2x backing store of the largest size stays inside what current
    /// Apple silicon GPUs scan out (8K wide).
    static let maximumBackingDimension = 8_192
    static let defaultMinimumPercent = 50

    // MARK: - Paths

    /// `root` is the overrides directory; tests point it at a scratch folder.
    static func directoryPath(vendorID: UInt32, root: String = overridesDirectory) -> String {
        "\(root)/DisplayVendorID-\(String(vendorID, radix: 16))"
    }

    static func overridePath(vendorID: UInt32, productID: UInt32, root: String = overridesDirectory) -> String {
        "\(directoryPath(vendorID: vendorID, root: root))/DisplayProductID-\(String(productID, radix: 16))"
    }

    /// Where a foreign override waits while Vorssaint's replaces it.
    static func originalPath(vendorID: UInt32, productID: UInt32, root: String = overridesDirectory) -> String {
        overridePath(vendorID: vendorID, productID: productID, root: root) + originalSuffix
    }

    // MARK: - Resolutions

    /// Every point size with the panel's aspect ratio from `minimumPercent` of
    /// the native size up to the native size itself, one step per percent of
    /// width, largest first. Each is offered at 2x, so text stays sharp at any
    /// scale the user picks.
    static func flexibleResolutions(nativeWidth: Int, nativeHeight: Int,
                                    minimumPercent: Int = defaultMinimumPercent) -> [ScaledResolution] {
        guard nativeWidth >= minimumNativeWidth, nativeHeight > 0,
              (1...100).contains(minimumPercent) else { return [] }
        var seen = Set<ScaledResolution>()
        var sizes: [ScaledResolution] = []
        for percent in stride(from: 100, through: minimumPercent, by: -1) {
            let width = Int((Double(nativeWidth) * Double(percent) / 100).rounded())
            let height = Int((Double(width) * Double(nativeHeight) / Double(nativeWidth)).rounded())
            let size = ScaledResolution(width: width, height: height)
            guard fitsBacking(size), seen.insert(size).inserted else { continue }
            sizes.append(size)
        }
        return sizes
    }

    /// The sizes to install. The smallest size is one setting for every
    /// display, and on a 6K or 8K panel a high one leaves nothing that fits
    /// the backing store, so the default takes over there.
    static func installableResolutions(nativeWidth: Int, nativeHeight: Int,
                                       minimumPercent: Int) -> [ScaledResolution] {
        let sizes = flexibleResolutions(nativeWidth: nativeWidth, nativeHeight: nativeHeight,
                                        minimumPercent: minimumPercent)
        return sizes.isEmpty ? flexibleResolutions(nativeWidth: nativeWidth, nativeHeight: nativeHeight) : sizes
    }

    /// A display's modes come rotated with it, while an override describes the
    /// panel as built.
    static func panelSize(width: Int, height: Int, rotation: Double) -> (width: Int, height: Int) {
        Int(rotation.rounded()) % 180 == 0 ? (width, height) : (height, width)
    }

    static func fitsBacking(_ size: ScaledResolution) -> Bool {
        size.width > 0 && size.height > 0
            && size.width * 2 <= maximumBackingDimension
            && size.height * 2 <= maximumBackingDimension
    }

    // MARK: - Property list

    /// Three entries per size, in the order macOS lists them: the HiDPI mode
    /// (a 2x backing store shown as `width x height` points), the same pixel
    /// size as a plain mode, and the low-resolution mode at `width x height`.
    /// Each word is a big-endian UInt32.
    static func scaleResolutionEntries(_ sizes: [ScaledResolution]) -> [Data] {
        var seen = Set<Data>()
        var entries: [Data] = []
        func add(_ words: [UInt32]) {
            let data = encode(words)
            if seen.insert(data).inserted { entries.append(data) }
        }
        for size in sizes where fitsBacking(size) {
            let doubledWidth = UInt32(size.width * 2), doubledHeight = UInt32(size.height * 2)
            add([doubledWidth, doubledHeight] + hiDPIFlags)
            add([doubledWidth, doubledHeight])
            add([UInt32(size.width), UInt32(size.height)])
        }
        return entries
    }

    /// The settings a new override starts from. macOS reads one file per
    /// model and never merges them, so what the file in force says besides
    /// sizes, such as the EDID corrections Apple ships for some monitors, has
    /// to be carried over. Nil when that file holds a list of overrides, which
    /// cannot be extended safely.
    static func baseSettings(active: Data?, system: Data?) -> [String: Any]? {
        guard let current = active ?? system,
              let object = try? PropertyListSerialization.propertyList(from: current, format: nil)
        else { return [:] }
        return object as? [String: Any]
    }

    static func overrideData(vendorID: UInt32, productID: UInt32, sizes: [ScaledResolution],
                             base: [String: Any] = [:]) -> Data? {
        let entries = scaleResolutionEntries(sizes)
        guard vendorID != 0, productID != 0, !entries.isEmpty else { return nil }
        let plist = base.merging([
            "DisplayVendorID": Int(vendorID),
            "DisplayProductID": Int(productID),
            scaleResolutionsKey: entries,
            managedKey: true,
        ]) { _, ours in ours }
        return try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// What an existing override (from `Data(contentsOf:)`, nil when absent)
    /// means for this model.
    static func state(ofOverride plist: Data?) -> DisplayScalingOverrideState {
        guard let plist else { return .none }
        guard let object = try? PropertyListSerialization.propertyList(from: plist, format: nil),
              let dictionary = object as? [String: Any] else { return .foreign(sizes: 0) }
        let sizes = Set(hiDPIResolutions(in: dictionary)).count
        return dictionary[managedKey] as? Bool == true ? .vorssaint(sizes: sizes) : .foreign(sizes: sizes)
    }

    static func hiDPIResolutions(in dictionary: [String: Any]) -> [ScaledResolution] {
        guard let entries = dictionary[scaleResolutionsKey] as? [Data] else { return [] }
        return entries.compactMap { entry -> ScaledResolution? in
            let words = decode(entry)
            // Other tools combine this bit with other flags than ours.
            guard words.count == 4, words[3] & hiDPIFlags[1] != 0 else { return nil }
            return ScaledResolution(width: Int(words[0] / 2), height: Int(words[1] / 2))
        }
    }

    /// The models with something to undo on uninstall: an override Vorssaint
    /// wrote, or a replaced file still waiting with no override in its place.
    /// Next to another app's own file, a waiting one stays where it is.
    static func managedModels(root: String = overridesDirectory) -> [(vendorID: UInt32, productID: UInt32)] {
        let manager = FileManager.default
        guard let vendors = try? manager.contentsOfDirectory(atPath: root) else { return [] }
        var found: [(vendorID: UInt32, productID: UInt32)] = []
        for vendor in vendors.sorted() where vendor.hasPrefix("DisplayVendorID-") {
            guard let vendorID = UInt32(vendor.dropFirst("DisplayVendorID-".count), radix: 16),
                  let files = try? manager.contentsOfDirectory(atPath: "\(root)/\(vendor)") else { continue }
            let products = Set(files.filter { $0.hasPrefix("DisplayProductID-") }.compactMap {
                UInt32($0.dropFirst("DisplayProductID-".count).replacingOccurrences(of: originalSuffix, with: ""),
                       radix: 16)
            })
            for productID in products.sorted() {
                let override = overridePath(vendorID: vendorID, productID: productID, root: root)
                switch state(ofOverride: manager.contents(atPath: override)) {
                case .vorssaint: found.append((vendorID, productID))
                case .none where !manager.fileExists(atPath: override)
                        && manager.fileExists(atPath: override + originalSuffix):
                    found.append((vendorID, productID))
                case .none, .foreign: break
                }
            }
        }
        return found
    }

    static func encode(_ words: [UInt32]) -> Data {
        var data = Data(capacity: words.count * 4)
        for word in words {
            withUnsafeBytes(of: word.bigEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    static func decode(_ data: Data) -> [UInt32] {
        guard data.count % 4 == 0 else { return [] }
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count, by: 4).map { offset in
            bytes[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        }
    }

    // MARK: - Administrator commands

    /// One `do shell script` body that installs the override. The property list
    /// travels inside the command as base64, so root never reads a file the
    /// user could swap mid-write; every path is built from integers. The new
    /// file is checked before anything else moves. A foreign override is then
    /// moved aside, never deleted, and only when no earlier one is waiting
    /// there: with both a foreign override and a waiting one, the install
    /// stops and leaves both as they are. If the last step fails, the foreign
    /// override goes back in place.
    static func installCommand(vendorID: UInt32, productID: UInt32, plist: Data,
                               root: String = overridesDirectory) -> String? {
        guard vendorID != 0, productID != 0, !plist.isEmpty else { return nil }
        let directory = directoryPath(vendorID: vendorID, root: root)
        let file = overridePath(vendorID: vendorID, productID: productID, root: root)
        let original = originalPath(vendorID: vendorID, productID: productID, root: root)
        let staged = file + ".vorssaint-new"
        return [
            // WindowServer is not root: folders made under a strict umask
            // would hide the file from it.
            "umask 022",
            "/bin/mkdir -p '\(directory)'",
            "/bin/chmod 0755 '\(directory)'",
            "/usr/bin/printf %s '\(plist.base64EncodedString())' | /usr/bin/base64 -D -o '\(staged)'",
            "/usr/bin/plutil -lint -s '\(staged)'",
            "/usr/sbin/chown root:wheel '\(staged)'",
            "/bin/chmod 0644 '\(staged)'",
            "{ [ ! -f '\(file)' ] || /usr/bin/grep -q \(managedKey) '\(file)' || { [ ! -e '\(original)' ] && /bin/mv '\(file)' '\(original)'; }; }",
            "/bin/mv -f '\(staged)' '\(file)'",
        ].joined(separator: " && ")
            + " || { /bin/rm -f '\(staged)'; [ -e '\(file)' ] || [ ! -f '\(original)' ] || /bin/mv '\(original)' '\(file)'; exit 1; }"
    }

    /// Removes Vorssaint's override and puts back the one it moved aside.
    /// Leaves any file Vorssaint did not write exactly where it is.
    static func removeCommand(vendorID: UInt32, productID: UInt32,
                              root: String = overridesDirectory) -> String? {
        guard vendorID != 0, productID != 0 else { return nil }
        let directory = directoryPath(vendorID: vendorID, root: root)
        let file = overridePath(vendorID: vendorID, productID: productID, root: root)
        let original = originalPath(vendorID: vendorID, productID: productID, root: root)
        return [
            "if [ -f '\(file)' ] && /usr/bin/grep -q \(managedKey) '\(file)'; then /bin/rm -f '\(file)' || exit 1; fi",
            "if [ -f '\(original)' ] && [ ! -e '\(file)' ]; then /bin/mv '\(original)' '\(file)' || exit 1; fi",
            "/bin/rmdir '\(directory)' 2>/dev/null",
            "exit 0",
        ].joined(separator: "; ")
    }
}
