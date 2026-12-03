// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum CameraPreviewLayout {
    static let cornerRadius: CGFloat = 14
    static let borderWidth: CGFloat = 1

    /// Keep the corners of the rectangular video inside the rounded inner border.
    static func videoSize(in surface: CGSize) -> CGSize {
        let inset = cornerRadius / 2 + borderWidth
        return CGSize(width: max(0, surface.width - 2 * inset),
                      height: max(0, surface.height - 2 * inset))
    }
}

/// Queued capture configuration can be cancelled before it touches a device.
/// The serial capture queue still owns every actual session mutation.
final class CameraPreviewRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

/// Photos from the camera mirror: off until turned on, then saved in the
/// chosen folder, or on the Desktop while none is set or it is gone, the same
/// way screenshots and recordings land.
enum CameraPhotoSupport {
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        AppFeature.cameraPreview.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.cameraPreviewPhotosEnabled)
    }

    static func folder(stored: String, manager: FileManager = .default) -> URL {
        if !stored.isEmpty {
            let expanded = (stored as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return manager.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? manager.homeDirectoryForCurrentUser
    }

    /// A dated name no file in the folder has taken yet.
    static func destination(in folder: URL, prefix: String, date: Date, fileExtension: String,
                            exists: (URL) -> Bool) -> URL {
        let name = ScreenshotSupport.fileName(prefix: prefix, date: date, fileExtension: fileExtension)
        return folder.appendingPathComponent(ScreenshotSupport.uniqueFileName(name) {
            exists(folder.appendingPathComponent($0))
        })
    }
}

enum NotchCameraSupport {
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        NotchSupport.isEnabled(in: defaults) && AppFeature.cameraPreview.isAvailable(in: defaults)
            && defaults.bool(forKey: DefaultsKey.notchCameraEnabled)
            && NotchSupport.modules(in: defaults).contains(.camera)
    }

    static func canPresent(expanded: Bool, selected: NotchModule, appPanel: Bool,
                           captureControls: Bool, in defaults: UserDefaults = .standard) -> Bool {
        isEnabled(in: defaults) && expanded && selected == .camera && !appPanel && !captureControls
    }
}
