// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// The file a snippet script named, ready for the clipboard. `imageData` lets
/// an app that takes pictures but not files receive the original bytes.
struct SnippetScriptFile {
    let url: URL
    let imageData: (data: Data, type: String)?
}

/// Which scripts may run on this Mac. Snippets travel in backups and in the
/// settings file, and either can change what a trigger runs without anyone
/// looking at it. So a script runs only after its snippet was saved in the
/// editor here. The approval covers everything that decides what runs and
/// when, and it is stored under a key no backup or settings file can carry.
enum SnippetScriptApproval {
    static func fingerprint(_ snippet: TextSnippet) -> String? {
        guard let script = snippet.script, script.output != .unsupported else { return nil }
        let parts = [snippet.id.uuidString, script.path, script.output.rawValue, snippet.trigger,
                     snippet.replacement, snippet.expansion.rawValue, String(snippet.ignoresCase)]
        guard let data = try? JSONEncoder().encode(parts) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// True for every snippet without a script, which needs no approval.
    static func allows(_ snippet: TextSnippet, in defaults: UserDefaults = .standard) -> Bool {
        guard snippet.script != nil else { return true }
        guard let fingerprint = fingerprint(snippet) else { return false }
        return defaults.stringArray(forKey: DefaultsKey.textSnippetScriptApprovals)?.contains(fingerprint) == true
    }

    /// Only a save in the editor grants approval. Deletion also prunes
    /// approvals so importing a deleted snippet cannot bring its grant back.
    static func approve(_ snippet: TextSnippet?, among snippets: [TextSnippet],
                        in defaults: UserDefaults = .standard) {
        let current = Set(snippets.compactMap(fingerprint))
        var approved = Set(defaults.stringArray(forKey: DefaultsKey.textSnippetScriptApprovals) ?? [])
        if let snippet, let fingerprint = fingerprint(snippet) { approved.insert(fingerprint) }
        defaults.set(approved.intersection(current).sorted(), forKey: DefaultsKey.textSnippetScriptApprovals)
    }
}

/// The wait for the answer of a typed trigger's script. Whatever the person
/// does next ends it, and either that or the answer takes the delimiter that
/// was held back, never both. The caller provides the lock.
struct SnippetScriptWait {
    struct Key: Equatable {
        let code: CGKeyCode
        let flags: CGEventFlags
        let text: String
    }

    private var id = 0
    private var held: Key?

    mutating func begin(holding key: Key?) -> Int {
        id &+= 1
        held = key
        return id
    }

    func isCurrent(_ wait: Int) -> Bool { wait == id }

    /// Typing on can restore a space, but replaying Return or Tab on
    /// cancellation could submit the bare trigger or move to another field.
    mutating func moveOn() -> Key? {
        giveUp(id)
    }

    /// The answer is about to replace the trigger.
    mutating func claim(_ wait: Int) -> Bool {
        guard wait == id else { return false }
        id &+= 1
        held = nil
        return true
    }

    /// No answer. A space comes back; a Tab or Return does not, because by now
    /// it could send the bare trigger to someone.
    mutating func giveUp(_ wait: Int) -> Key? {
        guard wait == id else { return nil }
        id &+= 1
        defer { held = nil }
        return held?.text == " " ? held : nil
    }
}

/// Runs a snippet's script and owns the private folder it may leave a file in.
enum SnippetScriptRunner {
    enum Outcome {
        case ran
        case text(String)
        case file(SnippetScriptFile)
        case failed
    }

    /// Longer than the few seconds a system tool gets: a script may fetch
    /// something or draw a picture first.
    static let timeout: TimeInterval = 30
    static let maxTextBytes = 64 * 1024
    /// Names the private folder to a script that inserts a file.
    static let folderVariable = "VORSSAINT_SNIPPET_DIR"
    /// Pasting a file hands over its location, and an app can read it much
    /// later: a message or a form keeps the file until it is sent, and nothing
    /// tells the app when that happened.
    static let fileLifetime: TimeInterval = 24 * 60 * 60

    static var defaultFolder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Vorssaint", isDirectory: true)
            .appendingPathComponent("SnippetScripts", isDirectory: true)
    }

    /// `completion` arrives on the main thread. After `.file`, the caller says
    /// through `keepsFile` whether the file was handed to an app; its folder
    /// is deleted at once when it was not, and after `fileLifetime` when it was.
    static func run(_ script: TextSnippet.Script, input: String,
                    completion: @escaping (Outcome, _ keepsFile: @escaping (Bool) -> Void) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = runNow(script, input: input, in: defaultFolder)
            DispatchQueue.main.async {
                completion(result.outcome) { keep in
                    guard let folder = result.folder else { return }
                    let delay = keep ? fileLifetime : 0
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
                        discard(folder)
                    }
                }
            }
        }
    }

    /// `folder` is set only while a file inside it still has to be inserted.
    /// Only that folder is ever deleted, never the path a script prints, so no
    /// output and no link can point the deletion at anything else.
    static func runNow(_ script: TextSnippet.Script, input: String, in parent: URL,
                       timeout: TimeInterval = timeout) -> (outcome: Outcome, folder: URL?) {
        let path = (script.path as NSString).expandingTildeInPath
        guard script.output != .unsupported, path.hasPrefix("/"), !path.utf8.contains(0),
              FileManager.default.isExecutableFile(atPath: path),
              !hasLinkedRoot(parent) else { return (.failed, nil) }
        let folder = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard PrivateFileStore.createDirectory(at: folder, container: parent) else { return (.failed, nil) }
        var keepsFolder = false
        defer { if !keepsFolder { discard(folder) } }

        // A file, unlike a pipe, cannot block the app on a script that never
        // reads its input. The open handle outlives the name.
        let inputURL = folder.appendingPathComponent("input")
        guard PrivateFileStore.write(Data(input.utf8), to: inputURL),
              let inputHandle = try? FileHandle(forReadingFrom: inputURL) else { return (.failed, nil) }
        defer { try? inputHandle.close() }
        guard (try? FileManager.default.removeItem(at: inputURL)) != nil else { return (.failed, nil) }

        var environment = ProcessInfo.processInfo.environment
        environment[folderVariable] = script.output == .file ? folder.path : nil
        let result = BoundedProcessRunner.run(path, [],
                                              timeout: timeout, maxOutputBytes: maxTextBytes + 1,
                                              environment: environment, input: inputHandle,
                                              discardsErrors: true,
                                              discardsOutput: script.output == .action)
        guard result.status == 0 else { return (.failed, nil) }
        if script.output == .action { return (.ran, nil) }
        // A cut answer would look complete once it is inserted.
        guard result.output.count <= maxTextBytes,
              let text = String(data: result.output, encoding: .utf8).map(withoutTrailingNewlines)
        else { return (.failed, nil) }
        if script.output == .text { return (.text(text), nil) }
        guard let file = file(at: text) else { return (.failed, nil) }
        keepsFolder = isInside(file.url, folder)
        return (.file(file), keepsFolder ? folder : nil)
    }

    /// What `$(command)` gives in a shell.
    static func withoutTrailingNewlines(_ output: String) -> String {
        var text = Substring(output)
        while text.last?.isNewline == true { text.removeLast() }
        return String(text)
    }

    /// One absolute path of a regular file with something in it. Links are
    /// followed first, so what is inserted is the file and not the link.
    static func file(at path: String) -> SnippetScriptFile? {
        guard path.hasPrefix("/"), !path.utf8.contains(0), !path.contains(where: \.isNewline) else { return nil }
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0,
              FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        guard let type = values.contentType, type.conforms(to: .image), size <= maxImageBytes,
              let data = try? Data(contentsOf: url) else { return SnippetScriptFile(url: url, imageData: nil) }
        return SnippetScriptFile(url: url, imageData: (data, type.identifier))
    }

    /// Above this an image travels as a file only.
    private static let maxImageBytes = 32 * 1024 * 1024

    private static func isInside(_ url: URL, _ folder: URL) -> Bool {
        url.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/")
    }

    /// A link in place of either app-owned cache directory must never
    /// redirect the sweep or the delayed cleanup into another directory.
    private static func hasLinkedRoot(_ parent: URL) -> Bool {
        [parent, parent.deletingLastPathComponent()].contains {
            (try? FileManager.default.destinationOfSymbolicLink(atPath: $0.path)) != nil
        }
    }

    private static func discard(_ folder: URL) {
        guard !hasLinkedRoot(folder.deletingLastPathComponent()) else { return }
        // removeItem unlinks a replaced leaf symlink without following it.
        try? FileManager.default.removeItem(at: folder)
    }

    /// At launch: clears what a quit before the timer left, now and once the
    /// younger folders are a day old too.
    static func sweepAtLaunch() {
        for delay in [0, fileLifetime] {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
                removeExpiredFolders(in: defaultFolder)
            }
        }
    }

    static func removeExpiredFolders(in parent: URL, now: Date = Date()) {
        guard !hasLinkedRoot(parent) else { return }
        let manager = FileManager.default
        for url in (try? manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? []
        where UUID(uuidString: url.lastPathComponent) != nil {
            guard let info = try? manager.attributesOfItem(atPath: url.path),
                  info[.type] as? FileAttributeType == .typeDirectory,
                  let created = info[.creationDate] as? Date,
                  now.timeIntervalSince(created) >= fileLifetime else { continue }
            discard(url)
        }
    }
}
