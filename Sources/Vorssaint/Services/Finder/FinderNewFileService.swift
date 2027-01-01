// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import FinderSync
import Carbon
import Security

/// No watcher or polling is needed: Finder invokes the feature on demand.
enum FinderNewFileService {
    private static var replayGuard = FinderNewFileReplayGuard()
    private static let io = FinderNewFileIO()
    // Main-thread state: don't accept a queued Finder action while permissions
    // or the app itself are being removed.
    private static var tearingDown = false
    private static var quitting = false
    private static var destinationPanel: NSOpenPanel?

    static var enabled: Bool {
        !tearingDown && AppFeature.finderNewFile.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.finderNewFileEnabled)
    }

    static var items: [FinderNewFileItem] { configuredItems() }

    static func configuredItems(raw: String? = nil, defaults: UserDefaults = .standard) -> [FinderNewFileItem] {
        FinderNewFileItem.items(raw ?? defaults.string(forKey: DefaultsKey.finderNewFileItems) ?? "",
            legacySelection: defaults.string(forKey: DefaultsKey.finderNewFileKinds),
            legacyCustom: defaults.string(forKey: DefaultsKey.finderNewFileCustomItems) ?? "[]")
    }

    static func syncWithPreferences() {
        publish(enabled: enabled)
    }

    static func suspend() {
        publish(enabled: false)
    }

    static func beginSystemTeardown() {
        tearingDown = true
        io.suspend()
        suspend()
    }

    static func endSystemTeardown() {
        tearingDown = false
        io.resume()
        syncWithPreferences()
    }

    /// Called on the teardown worker after admission has stopped. A file
    /// write already in progress may finish before permissions/data are removed.
    static func waitForPendingIO() { io.waitUntilIdle() }

    // Normal quit differs from a permission reset: accepted requests keep
    // their generation and finish, but new work cannot enter. Do not hide
    // the persisted menu: the extension can launch the host again later.
    static func beginTermination() -> Bool {
        quitting = true
        cancelDestinationPanel()
        return !io.isIdle
    }

    static func finishPendingIOBeforeTermination(_ completion: @escaping () -> Void) {
        io.whenIdle(completion)
    }

    static func cancelTermination() { quitting = false }

    static var acceptsTemplateEdits: Bool { io.ticket != nil }
    static var acceptsNewWork: Bool { !quitting && acceptsTemplateEdits }

    static func removeTemplate(_ template: FinderNewFileItem.Template) {
        io.enqueue { FinderNewFileTemplateStore.remove(template) }
    }

    static func importTemplate(_ source: URL,
                               completion: @escaping (Result<FinderNewFileItem.Template, Error>) -> Void) {
        guard acceptsNewWork, let ticket = io.ticket else {
            completion(.failure(CocoaError(.userCancelled)))
            return
        }
        io.enqueue({
            Result { () throws -> FinderNewFileItem.Template in
                guard io.isCurrent(ticket) else { throw CocoaError(.userCancelled) }
                return try FinderNewFileTemplateStore.importFile(source)
            }
        }, completion: { result in
            guard io.isCurrent(ticket) else {
                if case .success(let template) = result { removeTemplate(template) }
                completion(.failure(CocoaError(.userCancelled)))
                return
            }
            completion(result)
        })
    }

    /// Finder Sync enablement is a PlugInKit user election, not a TCC grant.
    /// Only an explicit Clear all permissions/uninstall may change it.
    static func clearExtensionPermission() -> Bool {
        #if VORSSAINT_DEVELOPMENT
        let id = "com.vorssaint.utils.dev.finder-new-file"
        #else
        let id = "com.vorssaint.utils.finder-new-file"
        #endif
        // Use the exact identifier and verify the system election, rather
        // than relying on a potentially stale FinderSync enablement query.
        let ignored = FinderNewFileExtensionElection.ensureIgnored(identifier: id) { arguments in
            let result = Shell.run("/usr/bin/pluginkit", arguments)
            if result.status != 0 {
                NSLog("Vorssaint Finder extension reset failed (%d): %@", result.status, result.output)
            }
            return result
        }
        NSLog("Vorssaint Finder extension reset for %@: %@", id, ignored ? "confirmed" : "unconfirmed")
        return ignored
    }

    private static func publish(enabled: Bool) {
        if !enabled { cancelDestinationPanel() }
        let language = L10n.shared.language
        let strings = FeatureStrings.finderNewFile(language)
        let snapshot = FinderNewFileSnapshot(enabled: enabled, language: language.rawValue,
            entries: enabled ? items.filter(\.isEnabled).map { $0.menuItem(strings) } : [])
        do { try FinderNewFileExchange.publish(snapshot) }
        catch { NSLog("Vorssaint Finder menu preferences could not be shared: %@", error.localizedDescription) }
    }

    /// Reports the system's enablement state, not whether Finder has launched the extension process.
    static var extensionEnabled: Bool { FIFinderSyncController.isExtensionEnabled }

    static func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    /// Capture the OS sender synchronously, before leaving the Apple event.
    static func handleOpenURLs(_ urls: [URL]) {
        guard !quitting, enabled else { return }
        let requests = urls.compactMap { FinderNewFileRequest.decode($0) }
        guard !requests.isEmpty else { return }
        guard FinderNewFileSender.isEmbeddedExtension() else {
            NSLog("Vorssaint Finder New File: rejected unauthenticated Apple event")
            return
        }
        // Register authenticated requests before a subsequent quit can close
        // admission. Only the small preflight runs in the Apple event callback.
        for request in requests { handle(request) }
    }

    private static let pasteboardTimeout: TimeInterval = 5

    private static func handle(_ request: FinderNewFileRequest) {
        guard !quitting, enabled, extensionEnabled,
              replayGuard.accept(request), let ticket = io.ticket else { return }
        if let format = request.clipboardFormat {
            handleClipboard(format, in: request.directory, ticket: ticket)
            return
        }
        guard let id = request.customID ?? request.kind?.itemID,
              let item = items.first(where: { $0.id == id && $0.isEnabled }) else { return }
        if let directory = request.directory {
            enqueueCreation(of: item, in: directory, ticket: ticket)
        } else {
            chooseDirectory(
                message: item.outputName,
                isStillValid: { !quitting && io.isCurrent(ticket) && enabled && extensionEnabled && items.contains(item) },
                completion: { directory in
                    enqueueCreation(of: item, in: directory, ticket: ticket)
                }
            )
        }
    }

    private static func handleClipboard(_ format: FinderNewFileClipboardFormat,
                                        in directory: URL?, ticket: UUID) {
        GeneralPasteboardAccess.shared.async(timeout: pasteboardTimeout, { isExpired -> String? in
            guard !isExpired() else { return nil }
            let pasteboard = NSPasteboard.general
            let typeNames = (pasteboard.types ?? []).map(\.rawValue)
            guard !ClipboardHistorySensitiveText.isConcealed(typeNames),
                  !ClipboardHistorySensitiveText.isTransient(typeNames) else { return nil }
            return PastePlainService.plainText(from: pasteboard)
        }, then: { text in
            guard !quitting, io.isCurrent(ticket), enabled, extensionEnabled else { return }
            switch FinderNewFileClipboardFormat.clipboardData(from: text) {
            case .failure(let error):
                let strings = FeatureStrings.finderNewFile(L10n.shared.language)
                let message = (error as? CocoaError)?.code == .fileReadNoSuchFile
                    ? strings.emptyClipboardError
                    : error.localizedDescription
                showCreationError(message, in: directory)
            case .success(let data):
                if let directory {
                    enqueueClipboardCreation(data: data, format: format, in: directory, ticket: ticket)
                } else {
                    chooseDirectory(
                        message: "Untitled.\(format.suffix)",
                        isStillValid: { !quitting && io.isCurrent(ticket) && enabled && extensionEnabled },
                        completion: { chosen in
                            enqueueClipboardCreation(data: data, format: format, in: chosen, ticket: ticket)
                        }
                    )
                }
            }
        })
    }

    private static func cancelDestinationPanel() {
        let panel = destinationPanel
        destinationPanel = nil
        if panel?.isVisible == true { panel?.cancel(nil) }
    }

    private static func chooseDirectory(message: String,
                                        isStillValid: @escaping () -> Bool,
                                        completion: @escaping (URL) -> Void) {
        cancelDestinationPanel()
        let panel = NSOpenPanel()
        destinationPanel = panel
        let strings = FeatureStrings.finderNewFile(L10n.shared.language)
        panel.title = strings.title
        panel.prompt = strings.create
        panel.message = message
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        // The front Finder window may have changed since its toolbar was
        // clicked. Use its folder only as a suggestion for the user's choice.
        DispatchQueue.global(qos: .userInitiated).async {
            let suggestedPath = FinderBridge.insertionLocationPath(requestPermission: false)
            FinderNewFileIO.onMain {
                guard destinationPanel === panel else { return }
                guard isStillValid() else { cancelDestinationPanel(); return }
                if let suggestedPath {
                    panel.directoryURL = URL(fileURLWithPath: suggestedPath, isDirectory: true)
                }
                NSApp.activate(ignoringOtherApps: true)
                panel.begin { [weak panel] response in
                    guard let panel, destinationPanel === panel else { return }
                    destinationPanel = nil
                    guard response == .OK, let directory = panel.url, isStillValid(),
                          FinderNewFileRequest.isLocalDirectoryURL(directory) else { return }
                    completion(directory)
                }
                panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    private static func enqueueClipboardCreation(data: Data, format: FinderNewFileClipboardFormat,
                                                 in directory: URL, ticket: UUID) {
        enqueueFileCreation(in: directory, ticket: ticket, isConfigured: {
            enabled && extensionEnabled
        }) { directory in
            try FinderNewFileCreator.create(data, filename: "Untitled", suffix: format.suffix, in: directory)
        }
    }

    private static func enqueueCreation(of item: FinderNewFileItem, in directory: URL, ticket: UUID) {
        // The immutable request and item travel together. Before starting
        // I/O, recheck the main-thread configuration: a waiting request must
        // not run after disablement, editing or a permission reset.
        enqueueFileCreation(in: directory, ticket: ticket, isConfigured: {
            enabled && extensionEnabled && items.contains(item)
        }) { directory in
            try FinderNewFileCreator.create(item, in: directory,
                templateDirectory: FinderNewFileTemplateStore.directory,
                bundledTemplates: Bundle.main.resourceURL?.appendingPathComponent("FinderNewFileTemplates", isDirectory: true))
        }
    }

    private static func enqueueFileCreation(in directory: URL, ticket: UUID,
                                            isConfigured: @escaping () -> Bool,
                                            create: @escaping (URL) throws -> URL) {
        io.enqueueCreation(in: directory, ticket: ticket, isConfigured: isConfigured) { directory in
            do {
                _ = try create(directory)
            } catch {
                // Do not open a new modal alert while AppKit is quitting.
                NSLog("Vorssaint Finder New File: creation failed: %@", error.localizedDescription)
                FinderNewFileIO.onMain {
                    guard !quitting, io.isCurrent(ticket), enabled else { return }
                    showCreationError(error.localizedDescription, in: directory)
                }
            }
        }
    }

    private static func showCreationError(_ message: String, in directory: URL?) {
        let strings = FeatureStrings.finderNewFile(L10n.shared.language)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = strings.error
        if let directory {
            alert.informativeText = directory.path + "\n\n" + message
        } else {
            alert.informativeText = message
        }
        alert.addButton(withTitle: strings.cancel)
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

}

/// Authenticate the sender while AppKit is still handling the Apple event.
/// A bundle identifier or a PID supplied in a URL is not proof of identity.
/// The read-only sender audit token is supplied by the OS, and the running
/// code must match the exact signed extension embedded in this installation.
/// This works with stable local, ad-hoc and Developer ID signatures alike.
enum FinderNewFileSender {
    static func isEmbeddedExtension() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let token = event.attributeDescriptor(forKeyword: AEKeyword(keySenderAuditTokenAttr))?.data,
              token.count == 32,
              let plugIns = Bundle.main.builtInPlugInsURL else { return false }
        let extensionURL = plugIns.appendingPathComponent("VorssaintFinderNewFile.appex", isDirectory: true)
        let flags = SecCSFlags(rawValue: 0)
        var expected: SecStaticCode?
        guard SecStaticCodeCreateWithPath(extensionURL as CFURL, flags, &expected) == errSecSuccess,
              let expected,
              SecStaticCodeCheckValidity(expected, flags, nil) == errSecSuccess else { return false }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(expected, SecCSFlags(rawValue: kSecCSSigningInformation),
                                             &info) == errSecSuccess,
              let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              !hash.isEmpty else { return false }
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(("cdhash H\"\(hex)\"" as CFString), flags, &requirement) == errSecSuccess,
              let requirement else { return false }
        var sender: SecCode?
        let attributes = [kSecGuestAttributeAudit as String: token] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, flags, &sender) == errSecSuccess,
              let sender else { return false }
        return SecCodeCheckValidity(sender, flags, requirement) == errSecSuccess
    }
}
