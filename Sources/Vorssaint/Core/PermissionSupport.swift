// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

enum AccessibilityScope: Equatable {
    case missing, partial, granted

    // A partial grant still powers the apps the user selected.
    var isGranted: Bool { self != .missing }

    static func resolve(trusted: Bool, allApplications: () -> Bool?) -> Self {
        guard trusted else { return .missing }
        return allApplications() == false ? .partial : .granted
    }

    // Builds against older SDKs must still use the public 27.3 constants
    // on new systems. Cache only their addresses, never the user's answers.
    private static func constant(_ name: String) -> String? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return symbol.load(as: Unmanaged<CFString>?.self)?.takeUnretainedValue() as String?
    }

    private static let targetKey = constant("kAXTrustedCheckOptionTargetBundleIdentifier")
    private static let allTargets = constant("kAXTrustedCheckTargetAllApplications")

    static func current() -> Self {
        resolve(trusted: AXIsProcessTrusted()) {
            guard #available(macOS 27.3, *), let targetKey, let allTargets else { return nil }
            return AXIsProcessTrustedWithOptions([targetKey: allTargets] as CFDictionary)
        }
    }
}

/// A non-interactive status check shared with the capture queue. An unavailable
/// check is not a denial. Never infer full access from one readable folder.
enum PermissionPreflight {
    typealias Check = @convention(c) (CFString, CFDictionary?) -> Int32
    static let check: Check? = {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
              let symbol = dlsym(framework, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(symbol, to: Check.self)
    }()

    static func fullDiskAccess() -> Bool? {
        diskStatus(check?("kTCCServiceSystemPolicyAllFiles" as CFString, nil))
    }

    static func diskStatus(_ result: Int32?) -> Bool? {
        switch result {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }
}

enum TrashAccess: Equatable {
    case allowed, denied, unknown

    /// Open only the watched directory. Don't read or enumerate its contents.
    static func check(_ directory: URL) -> Self {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            switch errno {
            case EPERM, EACCES: return .denied
            default: return .unknown
            }
        }
        close(fd)
        return .allowed
    }

    /// An absent Trash or a transient filesystem error is not a revocation.
    func permitsWatching(alreadyWatching: Bool, fullDiskAccess: Bool) -> Bool {
        switch self {
        case .allowed: return true
        case .denied: return false
        case .unknown: return alreadyWatching || fullDiskAccess
        }
    }
}

enum PrivacySettings {
    static var supportsScopedAccess: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static let overview = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!

    // The extension's Accessibility route opens System & App Protection
    // Override on 27.3. The disk route can stop at Privacy & Security, but
    // unlike the bare overview it leaves a previously selected subpane.
    static func url(for pane: String, scoped: Bool = supportsScopedAccess) -> URL {
        if scoped && (pane == "Privacy_AllFiles" || pane == "Privacy_Accessibility") {
            return URL(string: "\(overview.absoluteString)?\(pane)")!
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }
}

struct DiskAccess: Equatable {
    var full: Bool?
    var trash: TrashAccess = .unknown

    var limited: Bool { full == false && trash == .allowed }

    static func read(watchingTrash: Bool, fullAccess: () -> Bool?,
                     trashAccess: () -> TrashAccess) -> Self {
        Self(full: fullAccess(), trash: watchingTrash ? trashAccess() : .unknown)
    }
}

/// A refused AX query is different from an app having no focused window
/// or editable field. Only the latter permits trying the usual fallback.
enum AccessibilityRead {
    struct Denied: Error {}

    static func attribute(_ element: AXUIElement, _ attribute: String,
                          copy: (AXUIElement, CFString, UnsafeMutablePointer<CFTypeRef?>) -> AXError
                            = AXUIElementCopyAttributeValue) throws -> CFTypeRef? {
        var value: CFTypeRef?
        let result = copy(element, attribute as CFString, &value)
        if result == .apiDisabled { throw Denied() }
        return result == .success ? value : nil
    }
}

// Another app answers these queries, so the value's type is checked before it
// is used. Anything unexpected reads as absent.

func pointAttribute(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
    var point = CGPoint.zero
    return readAXValue(element, attribute, .cgPoint, into: &point) ? point : nil
}

func sizeAttribute(_ element: AXUIElement, _ attribute: String) -> CGSize? {
    var size = CGSize.zero
    return readAXValue(element, attribute, .cgSize, into: &size) ? size : nil
}

func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
          let value,
          CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
}

private func readAXValue(_ element: AXUIElement, _ attribute: String,
                         _ type: AXValueType, into result: UnsafeMutableRawPointer) -> Bool {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
          let value,
          CFGetTypeID(value) == AXValueGetTypeID()
    else { return false }
    let axValue = value as! AXValue
    return AXValueGetType(axValue) == type && AXValueGetValue(axValue, type, result)
}
