// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Flexible scaling builds the override macOS reads and the administrator
/// commands that place it. Nothing here touches /Library: the commands run
/// against a scratch folder.
enum DisplayScalingTests {
    static func run(_ suite: TestSuite) {
        typealias Support = DisplayScalingSupport

        // A 3440x1440 ultrawide, 50 % to 100 % of native: the same 51 sizes
        // macOS lists for this panel when another scaling tool configures it.
        let ultrawide = Support.flexibleResolutions(nativeWidth: 3440, nativeHeight: 1440)
        suite.expect(ultrawide.count == 51
                && ultrawide.first == ScaledResolution(width: 3440, height: 1440)
                && ultrawide.last == ScaledResolution(width: 1720, height: 720)
                && ultrawide.contains(ScaledResolution(width: 3371, height: 1411))
                && ultrawide.contains(ScaledResolution(width: 2442, height: 1022)),
               "flexible scaling offers every native-aspect size from half to full native, one percent apart")
        suite.expect(ultrawide == ultrawide.sorted(by: >) && Set(ultrawide).count == ultrawide.count,
               "the size list is largest first without duplicates")
        suite.expect(Support.flexibleResolutions(nativeWidth: 1024, nativeHeight: 768).isEmpty
                && Support.flexibleResolutions(nativeWidth: 3440, nativeHeight: 1440, minimumPercent: 0).isEmpty,
               "a panel too small to scale, or a nonsensical range, gets no list")
        suite.expect(Support.flexibleResolutions(nativeWidth: 7680, nativeHeight: 4320)
                    .allSatisfy { $0.width * 2 <= 8_192 && $0.height * 2 <= 8_192 },
               "no size needs a backing store wider than the GPU scans out")

        // One smallest size serves every display, so on a 6K or 8K panel it can
        // exclude everything the GPU can drive.
        suite.expect(Support.flexibleResolutions(nativeWidth: 7680, nativeHeight: 4320, minimumPercent: 60).isEmpty
                && !Support.installableResolutions(nativeWidth: 7680, nativeHeight: 4320, minimumPercent: 60).isEmpty
                && Support.installableResolutions(nativeWidth: 3440, nativeHeight: 1440, minimumPercent: 60).count == 41,
               "a smallest size that leaves an 8K panel nothing falls back to the default instead of failing")
        suite.expect(Support.panelSize(width: 1440, height: 3440, rotation: 90) == (3440, 1440)
                && Support.panelSize(width: 1440, height: 3440, rotation: 270) == (3440, 1440)
                && Support.panelSize(width: 3440, height: 1440, rotation: 180) == (3440, 1440)
                && Support.panelSize(width: 3440, height: 1440, rotation: 0) == (3440, 1440),
               "a monitor turned on its side gets sizes for the panel as built")

        // Encoding: three entries per size, big-endian words.
        let size = ScaledResolution(width: 2442, height: 1022)
        let entries = Support.scaleResolutionEntries([size])
        suite.expect(entries == [
                    Data([0x00, 0x00, 0x13, 0x14, 0x00, 0x00, 0x07, 0xFC,
                          0x00, 0x00, 0x00, 0x09, 0x00, 0x20, 0x00, 0x00]),
                    Data([0x00, 0x00, 0x13, 0x14, 0x00, 0x00, 0x07, 0xFC]),
                    Data([0x00, 0x00, 0x09, 0x8A, 0x00, 0x00, 0x03, 0xFE]),
                ],
               "each size becomes a HiDPI entry, its pixel twin and its low-resolution twin")
        let allEntries = Support.scaleResolutionEntries(ultrawide)
        suite.expect(allEntries.count == 152 && Set(allEntries).count == 152
                && allEntries.filter { $0.count == 16 }.count == 51,
               "a full ultrawide list shares twins between neighbours instead of repeating them")
        suite.expect(Support.decode(Support.encode([0x1314, 0x07FC, 9, 0x0020_0000])) == [0x1314, 0x07FC, 9, 0x0020_0000]
                && Support.decode(Data([1, 2, 3])).isEmpty,
               "words round-trip and a truncated entry decodes to nothing")

        // Ownership of an existing override.
        let ours = Support.overrideData(vendorID: 0x10AC, productID: 0xA1E3, sizes: ultrawide)
        suite.expect(Support.state(ofOverride: ours) == .vorssaint(sizes: 51),
               "an override Vorssaint wrote reads back as its own, with every HiDPI size")
        let foreignPlist = try? PropertyListSerialization.data(
            fromPropertyList: ["DisplayVendorID": 0x10AC, "DisplayProductID": 0xA1E3,
                               "scale-resolutions": Support.scaleResolutionEntries(Array(ultrawide.prefix(3)))],
            format: .binary, options: 0)
        suite.expect(Support.state(ofOverride: foreignPlist) == .foreign(sizes: 3)
                && Support.state(ofOverride: Data("not a plist".utf8)) == .foreign(sizes: 0)
                && Support.state(ofOverride: nil) == .none,
               "another tool's override, or an unreadable one, is never mistaken for Vorssaint's")
        suite.expect(Support.overrideData(vendorID: 0, productID: 1, sizes: ultrawide) == nil
                && Support.overrideData(vendorID: 1, productID: 1, sizes: []) == nil,
               "no override is built without a real model or any size")

        // Scaling tools mark HiDPI with this bit and flags of their own.
        let otherTool = try? PropertyListSerialization.data(
            fromPropertyList: ["scale-resolutions": [
                Support.encode([5120, 2880, 1, 0x0020_0000]), Support.encode([5120, 2880, 9, 0x00A0_0000]),
                Support.encode([3840, 2160, 1, 0x00A0_0000]), Support.encode([1920, 1080, 1, 0]),
                Support.encode([1920, 1080]),
            ]], format: .xml, options: 0)
        suite.expect(Support.state(ofOverride: otherTool) == .foreign(sizes: 2),
               "HiDPI sizes in another tool's own notation are counted, each once")

        // macOS reads one file per model, so what the old one said is kept.
        let shipped = try? PropertyListSerialization.data(
            fromPropertyList: ["DisplayProductName": "Shipped", "edid-patches": [["offset": 1]],
                               "scale-resolutions": [Support.encode([1920, 1080])]] as [String: Any],
            format: .xml, options: 0)
        let list = try? PropertyListSerialization.data(fromPropertyList: [["offset": 1]], format: .xml, options: 0)
        let base = Support.baseSettings(active: nil, system: shipped)
        let extended = base.flatMap { Support.overrideData(vendorID: 1, productID: 2, sizes: [size], base: $0) }
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        suite.expect(extended?["DisplayProductName"] as? String == "Shipped"
                && (extended?["edid-patches"] as? [Any])?.count == 1
                && extended?[Support.managedKey] as? Bool == true
                && (extended?[Support.scaleResolutionsKey] as? [Data])?.count == 3,
               "an override keeps the settings macOS ships for the monitor and replaces only its sizes")
        suite.expect(Support.baseSettings(active: ours, system: shipped)?["edid-patches"] == nil
                && Support.baseSettings(active: nil, system: nil)?.isEmpty == true
                && Support.baseSettings(active: list, system: nil) == nil,
               "the file in force is the one extended, and a file that is a list is left alone")

        // Paths and administrator commands.
        suite.expect(Support.overridePath(vendorID: 0x10AC, productID: 0xA1E3)
                == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-10ac/DisplayProductID-a1e3",
               "the override lands where WindowServer looks, with lowercase hex names")
        let base64 = ours?.base64EncodedString() ?? "missing"
        OverrideCommandContract.run(suite, ours: ours ?? Data())
        suite.expect(Support.installCommand(vendorID: 0, productID: 1, plist: Data([1])) == nil
                && Support.removeCommand(vendorID: 1, productID: 0) == nil,
               "no command is built for an unidentified display")
        let base64Alphabet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        suite.expect(base64.unicodeScalars.allSatisfy(base64Alphabet.contains),
               "the inline payload cannot break out of its single quotes")
    }
}

/// Runs the install and remove commands with `/bin/sh` in a scratch folder,
/// the way the administrator prompt runs them in /Library, except for the
/// change of owner, which needs root.
enum OverrideCommandContract {
    typealias Support = DisplayScalingSupport

    static func run(_ suite: TestSuite, ours: Data) {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("vorssaint-overrides-\(UUID().uuidString)").path
        defer { try? manager.removeItem(atPath: root) }
        let vendor: UInt32 = 0x10AC, product: UInt32 = 0xA1E3
        let file = Support.overridePath(vendorID: vendor, productID: product, root: root)
        let original = Support.originalPath(vendorID: vendor, productID: product, root: root)
        let directory = Support.directoryPath(vendorID: vendor, root: root)
        let foreign = Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Other</key><true/></dict></plist>".utf8)
        let olderForeign = Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Older</key><true/></dict></plist>".utf8)

        func reset(active: Data?, waiting: Data?) {
            try? manager.removeItem(atPath: root)
            try? manager.createDirectory(atPath: directory, withIntermediateDirectories: true)
            if let active { manager.createFile(atPath: file, contents: active) }
            if let waiting { manager.createFile(atPath: original, contents: waiting) }
        }
        func install(_ plist: Data) -> Bool {
            guard let command = Support.installCommand(vendorID: vendor, productID: product,
                                                       plist: plist, root: root) else { return false }
            return shell(command.replacingOccurrences(of: "/usr/sbin/chown root:wheel", with: "/usr/bin/true"))
        }
        func remove() -> Bool {
            guard let command = Support.removeCommand(vendorID: vendor, productID: product, root: root)
            else { return false }
            return shell(command)
        }
        func contents(_ path: String) -> Data? { manager.contents(atPath: path) }
        func staged() -> Bool { manager.fileExists(atPath: file + ".vorssaint-new") }

        reset(active: nil, waiting: nil)
        suite.expect(install(ours) && contents(file) == ours && contents(original) == nil && !staged(),
                     "installing with no override in place writes Vorssaint's")

        reset(active: foreign, waiting: nil)
        suite.expect(install(ours) && contents(file) == ours && contents(original) == foreign,
                     "installing moves another app's override aside instead of deleting it")
        suite.expect(remove() && contents(file) == foreign && contents(original) == nil,
                     "removing Vorssaint's override puts the other app's back")

        reset(active: foreign, waiting: olderForeign)
        suite.expect(!install(ours) && contents(file) == foreign && contents(original) == olderForeign && !staged(),
                     "with another app's override active and an older one waiting, installing stops and keeps both")

        try? manager.removeItem(atPath: root)
        let installed = Support.installCommand(vendorID: vendor, productID: product, plist: ours, root: root).map {
            shell("umask 077; " + $0.replacingOccurrences(of: "/usr/sbin/chown root:wheel", with: "/usr/bin/true"))
        }
        let modes = [root, directory, file].map {
            (try? manager.attributesOfItem(atPath: $0))?[.posixPermissions] as? Int
        }
        suite.expect(installed == true && modes == [0o755, 0o755, 0o644],
                     "folders made under a strict umask stay readable to the window server")

        reset(active: foreign, waiting: nil)
        suite.expect(!install(Data("not a property list".utf8))
                        && contents(file) == foreign && contents(original) == nil && !staged(),
                     "a file that fails validation leaves the other app's override active")

        reset(active: ours, waiting: foreign)
        let updated = Support.overrideData(vendorID: vendor, productID: product,
                                           sizes: [ScaledResolution(width: 1720, height: 720)]) ?? Data()
        suite.expect(install(updated) && contents(file) == updated && contents(original) == foreign,
                     "updating Vorssaint's sizes keeps the other app's override waiting")

        // What an uninstall has to undo, one model per folder state.
        func managed(active: Data?, waiting: Data?) -> Int {
            reset(active: active, waiting: waiting)
            return Support.managedModels(root: root).filter { $0.vendorID == vendor && $0.productID == product }.count
        }
        suite.expect(managed(active: ours, waiting: nil) == 1 && managed(active: ours, waiting: foreign) == 1,
                     "an uninstall finds Vorssaint's override once, with or without a replaced file")
        suite.expect(managed(active: foreign, waiting: nil) == 0 && managed(active: foreign, waiting: olderForeign) == 0
                     && managed(active: nil, waiting: nil) == 0,
                     "an uninstall leaves another app's override, and a file waiting next to it, alone")
        suite.expect(managed(active: nil, waiting: foreign) == 1 && remove()
                     && contents(file) == foreign && contents(original) == nil,
                     "an uninstall puts back a replaced file that has nothing in its place")

        reset(active: foreign, waiting: nil)
        suite.expect(remove() && contents(file) == foreign,
                     "removing leaves an override Vorssaint did not write in place")
    }

    private static func shell(_ command: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
