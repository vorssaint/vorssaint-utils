// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon
import Foundation

/// A hidden floating hotkey panel can be absent from AppleScript's "windows".
/// iTerm2's own session list includes these panels, and its reveal URL knows how
/// to show the matched panel with its configured hotkey behavior.
struct ITermHiddenSession {
    let guid: String
    let tty: String
    let revealURL: URL

    private static let outputLimit = 32 * 1024

    static func resolve(_ data: Data, origin: AgentPromptOrigin) -> Self? {
        guard origin.terminal == "iTerm.app", origin.canFocus, data.count < outputLimit,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let hookID = UUID(uuidString: origin.terminalSession)
        var match: Self?
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 2 else { return nil }
            let term = fields[0].split(separator: ".", maxSplits: 1)
            let tty = String(fields[1])
            // session.termid is iTerm's ITERM_SESSION_ID with its colon replaced by a dot.
            guard term.count == 2, let guid = UUID(uuidString: String(term[1])) else {
                if tty == origin.tty { return nil }
                continue
            }
            if let hookID {
                guard guid == hookID else { continue }
                if AgentPromptOrigin.validTTY(origin.tty), tty != origin.tty { return nil }
            } else if tty != origin.tty { continue }
            guard match == nil, AgentPromptOrigin.validTTY(tty), term[0].utf8.count < 64,
                  term[0].range(of: #"^w[0-9]+t[0-9]+p[0-9]+$"#, options: .regularExpression) != nil,
                  let url = URL(string: "iterm2:reveal?sessionid=\(term[0]):\(term[1])") else { return nil }
            match = Self(guid: String(term[1]), tty: tty, revealURL: url)
        }
        return match
    }

    /// The bundled CLI asks for a single-use cookie via the existing Automation
    /// grant. If the optional iTerm API is disabled it simply fails. Only the
    /// two requested metadata fields are returned to Vorssaint.
    static func lookup(origin: AgentPromptOrigin, app: NSRunningApplication) -> Self? {
        guard !app.isTerminated, app.bundleIdentifier == "com.googlecode.iterm2", let bundle = app.bundleURL,
              !bundle.path.contains("\""), !bundle.path.contains("\\"),
              bundle.path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let cli = bundle.appendingPathComponent("Contents/Resources/utilities/it2")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else { return nil }
        let format = #"\(session.termid)"# + "\t" + #"\(session.tty)"#
        let result = BoundedProcessRunner.run(cli.path, ["session", "list", "--format", format], timeout: 4,
            maxOutputBytes: outputLimit, environment: ["PATH": "/usr/bin:/bin", "IT2_APP_PATH": bundle.path])
        guard !result.timedOut, result.status == 0 else { return nil }
        return resolve(result.output, origin: origin)
    }

    /// Deliver the URL directly to the running PID. Launch Services may
    /// otherwise activate the app even if the session has meanwhile closed.
    func reveal(in app: NSRunningApplication) -> Bool {
        guard !app.isTerminated else { return false }
        let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL),
            targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: revealURL.absoluteString), forKeyword: keyDirectObject)
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord], timeout: 2) else { return false }
        return (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0
    }

    /// Ask for scalar properties in a single Apple Event each. If AppleScript
    /// materializes the window or session first, iTerm has to serialize a window
    /// reference using its ordered windows, which can exclude the floating panel.
    func confirmed(in app: NSRunningApplication) -> Bool {
        guard !app.isTerminated else { return false }
        let script = """
        on run argv
            tell application id "com.googlecode.iterm2"
                repeat 25 times
                    try
                        if (visible of current window) and (unique id of current session of current window) is item 1 of argv and (tty of current session of current window) is item 2 of argv then return 0
                    end try
                    delay 0.06
                end repeat
            end tell
            return -27002
        end run
        """
        let result = BoundedProcessRunner.run("/usr/bin/osascript", ["-e", script, "--", guid, tty], timeout: 4, maxOutputBytes: 512)
        return !result.timedOut && result.status == 0
            && String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "0"
    }
}
