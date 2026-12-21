// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum FactoryReset {
    private static let helperArgument = "--finish-factory-reset"
    private static var session: Int32?
    private static var configBackup: URL?

    private static var files: FactoryResetFiles? {
        guard let id = Bundle.main.bundleIdentifier,
              ["com.vorssaint.utils", "com.vorssaint.utils.dev"].contains(id) else { return nil }
        return FactoryResetFiles(library: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library"),
                                 temporary: FileManager.default.temporaryDirectory, bundleID: id)
    }

    static func prepare() throws {
        guard let files, let session else { throw CocoaError(.executableNotLoadable) }
        try checkVideoBeforeReset()
        let strings = FeatureStrings.factoryReset(L10n.shared.language)
        do {
            try files.setSessionLock(session, exclusive: true)
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain
                    && (error.code == Int(EAGAIN) || error.code == Int(EACCES)) {
            throw NSError(domain: error.domain, code: error.code,
                          userInfo: [NSLocalizedDescriptionKey: strings.anotherInstanceRunning])
        }
        do {
            // Older releases sharing this bundle ID do not hold a session lock.
            if SettingsBackup.anotherInstanceIsRunning(files.bundleID) {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY),
                              userInfo: [NSLocalizedDescriptionKey: strings.anotherInstanceRunning])
            }
            let config = SettingsBackup.configFileURL
            if try files.configurationOverlapsReset(at: config) {
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteInvalidFileNameError,
                              userInfo: [NSLocalizedDescriptionKey: strings.configurationInsideResetData])
            }
            configBackup = try FactoryResetFiles.backUpConfiguration(at: config)
        } catch {
            try files.setSessionLock(session, exclusive: false)
            throw error
        }
    }

    static func cancelPreparation() throws {
        guard let files, let session else { return }
        defer { configBackup = nil }
        // Release other launches only after the config has been put back.
        do {
            if let configBackup { try FileManager.default.moveItem(at: configBackup, to: SettingsBackup.configFileURL) }
        } catch {
            try files.setSessionLock(session, exclusive: false)
            throw error
        }
        try files.setSessionLock(session, exclusive: false)
    }

    static func scheduleAndQuit() throws {
        guard let files, let executable = Bundle.main.executableURL else { throw CocoaError(.executableNotLoadable) }
        // A video can start saving while the reset waits for an administrator prompt.
        try checkVideoBeforeReset()
        let lease = try files.begin()
        do {
            try DetachedProcess.spawn(executable.path, [helperArgument])
        } catch {
            defer { close(lease) }
            try FileManager.default.removeItem(at: files.marker)
            throw error
        }
        // Keep both descriptors open through AppKit's entire termination
        // sequence. The kernel releases them even if the app crashes.
        NSApp.terminate(nil)
    }

    private static func checkVideoBeforeReset() throws {
        if ScreenRecorderService.shared.shouldCancelTerminationForVideo() {
            let message = FeatureStrings.recorder(L10n.shared.language).exportingLabel
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY),
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    static func finishBeforeLaunch() {
        let arguments = CommandLine.arguments
        let helper = Array(arguments.dropFirst()) == [helperArgument]
        // Input recovery workers can run synchronously inside quit. They must
        // finish before the parent releases the reset lock.
        guard !arguments.contains(MouseAccelerationGuard.cleanupArgument) else { return }
        do {
            if helper {
                try files?.finishIfPending()
                exit(EXIT_SUCCESS)
            }
            session = try files?.joinSession()
        } catch {
            if !helper {
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = FeatureStrings.factoryReset(L10n.shared.language).failedTitle
                alert.informativeText = error.localizedDescription
                NSApplication.shared.activate(ignoringOtherApps: true)
                alert.runModal()
            }
            exit(EXIT_FAILURE)
        }
    }
}
