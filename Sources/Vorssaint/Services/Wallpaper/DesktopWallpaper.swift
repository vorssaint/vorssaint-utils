// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CryptoKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// The wallpapers on screen right now, as pictures a background can use.
///
/// A wallpaper is often not a picture file: a color, an aerial and anything an
/// extension draws have none, and for those macOS names its stock picture
/// instead. What is really on the desktop is then read off the desktop itself.
enum DesktopWallpaper {
    struct Picture: Identifiable {
        let url: URL
        let thumbnail: NSImage?
        /// What `url` will hold. Nil when it is the wallpaper's own file.
        fileprivate let contents: Data?

        var id: URL { url }

        /// A picture read off the desktop is only written once it is chosen.
        func prepareFile() -> Bool {
            guard let contents, !FileManager.default.fileExists(atPath: url.path) else { return true }
            guard PrivateFileStore.createDirectory(at: url.deletingLastPathComponent())
            else { return false }
            return PrivateFileStore.write(contents, to: url)
        }
    }

    @MainActor
    static func current() async -> [Picture] {
        var pictures: [Picture] = []
        for screen in NSScreen.screens {
            let file = NSWorkspace.shared.desktopImageURL(for: screen)
            var picture: Picture?
            if !WallpaperSupport.namesWallpaperFile(file) {
                picture = await captured(displayID: screen.displayID,
                                         scale: screen.backingScaleFactor)
            }
            if picture == nil, let file, file.isFileURL,
               FileManager.default.fileExists(atPath: file.path) {
                picture = Picture(url: file, thumbnail: BackdropPickerAssets.thumbnail(for: file),
                                  contents: nil)
            }
            if let picture, !pictures.contains(where: { $0.url == picture.url }) {
                pictures.append(picture)
            }
        }
        return pictures
    }

    /// Everything macOS draws below the desktop icons on one display.
    private static func captured(displayID: CGDirectDisplayID, scale: CGFloat) async -> Picture? {
        // Opening a color picker is no moment to ask for a permission.
        guard CGPreflightScreenCaptureAccess(),
              let directory = PrivateFileStore.containerURL?
                .appendingPathComponent("DesktopWallpapers", isDirectory: true),
              let content = try? await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == displayID })
        else { return nil }
        let windows = content.windows.filter {
            WallpaperSupport.isWallpaperWindow(layer: $0.windowLayer, frame: $0.frame,
                                               displayFrame: display.frame)
        }
        guard !windows.isEmpty else { return nil }

        let configuration = SCStreamConfiguration()
        configuration.width = Int(CGFloat(display.width) * scale)
        configuration.height = Int(CGFloat(display.height) * scale)
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        guard let image = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, including: windows),
            configuration: configuration)
        else { return nil }

        return await Task.detached(priority: .userInitiated) {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data, UTType.heic.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [
                kCGImageDestinationLossyCompressionQuality: 0.92,
            ] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            // Named by what it shows, so a saved background keeps its picture
            // after the wallpaper changes and the same one is kept once.
            let name = SHA256.hash(data: data as Data).prefix(12)
                .map { String(format: "%02x", $0) }.joined()
            return Picture(url: directory.appendingPathComponent(name + ".heic"),
                           thumbnail: NSImage(cgImage: image, size: .zero),
                           contents: data as Data)
        }.value
    }
}
