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

    /// A saved frame is reused only while one display still shows all of it;
    /// a monitor unplugged since then sends the mirror back to its default spot.
    static func savedFrame(_ raw: String?, screens: [CGRect]) -> CGRect? {
        guard let raw else { return nil }
        let frame = NSRectFromString(raw)
        guard !frame.isEmpty, screens.contains(where: { $0.contains(frame) }) else { return nil }
        return frame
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
