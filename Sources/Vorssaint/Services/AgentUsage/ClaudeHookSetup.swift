// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Connects Claude Code to the "needs you" state on the person's request: a
/// small script next to Claude Code's files, run by hooks in its user
/// settings. Every other setting and hook in that file is kept, a copy is
/// saved before the first change, and a file that is not valid JSON is never
/// touched. Removing takes out only the entries marked as Vorssaint's.
enum ClaudeHookSetup {
    enum Status: Equatable {
        case connected
        /// Entries or the script are missing or from an older version.
        case notConnected
        /// Claude Code's settings could not be read as JSON.
        case unreadable
    }

    enum Failure: Error, Equatable {
        case unreadableSettings, writeFailed
    }

    /// Ends every command Vorssaint adds, so its entries are found again
    /// without touching anyone else's.
    static let marker = "# vorssaint-needs-input"

    /// The events and what the script does on each. A question or a
    /// permission prompt sets the wait; the same tool call finishing, a new
    /// prompt or the turn or session ending clears it.
    static let entries: [(event: String, matcher: String?, action: String)] = [
        ("PreToolUse", "AskUserQuestion", "set"),
        ("PermissionRequest", nil, "set"),
        ("Notification", nil, "set"),
        ("PostToolUse", nil, "done"),
        ("PostToolUseFailure", nil, "done"),
        ("UserPromptSubmit", nil, "clear"),
        ("Stop", nil, "clear"),
        ("SessionEnd", nil, "clear"),
    ]

    /// Each Claude profile has its own settings, so its own hook: the one
    /// AI agents follows, unless asked for another.
    static func settingsURL(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            profile: ClaudeAccountProfile = .selected()) -> URL {
        profile.configurationURL(home: home).appending(path: "settings.json")
    }

    static func vorssaintFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                profile: ClaudeAccountProfile = .selected()) -> URL {
        profile.configurationURL(home: home).appending(path: "vorssaint", directoryHint: .isDirectory)
    }

    static func scriptURL(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                          profile: ClaudeAccountProfile = .selected()) -> URL {
        vorssaintFolder(home: home, profile: profile).appending(path: "needs-input-hook.sh")
    }

    static func command(script: URL, action: String) -> String {
        "\(quoted(script)) \(action) \(marker)"
    }

    /// The script's path as a single-quoted shell word.
    static func quoted(_ script: URL) -> String {
        "'\(script.path.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    // MARK: Settings, as JSON objects

    static func isOurs(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.hasSuffix(marker) == true
    }

    /// Whether every entry is present with this script.
    static func isConnected(_ settings: [String: Any], script: URL) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return entries.allSatisfy { entry in
            let wanted = command(script: script, action: entry.action)
            return (hooks[entry.event] as? [Any] ?? []).contains { group in
                guard let group = group as? [String: Any],
                      (group["matcher"] as? String) == entry.matcher else { return false }
                return (group["hooks"] as? [Any] ?? []).contains {
                    ($0 as? [String: Any])?["command"] as? String == wanted
                }
            }
        }
    }

    /// The settings without any of Vorssaint's entries; a group left empty
    /// and an event left empty go too, nothing else changes.
    static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
        for (event, value) in hooks {
            guard let groups = value as? [Any] else { continue }
            var kept: [Any] = []
            var changed = false
            for group in groups {
                guard var object = group as? [String: Any], let list = object["hooks"] as? [Any] else {
                    kept.append(group)
                    continue
                }
                let others = list.filter { !isOurs($0) }
                if others.count == list.count { kept.append(group); continue }
                changed = true
                if !others.isEmpty {
                    object["hooks"] = others
                    kept.append(object)
                }
            }
            guard changed else { continue }
            if kept.isEmpty { hooks[event] = nil } else { hooks[event] = kept }
        }
        if hooks.isEmpty { result["hooks"] = nil } else { result["hooks"] = hooks }
        return result
    }

    /// Every profile Set up may have touched: the default, the ones found in
    /// the usual places and the selected one. Uninstalling clears them all.
    static func knownProfiles(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              selected: ClaudeAccountProfile = .selected()) -> [ClaudeAccountProfile] {
        var seen = Set<String>()
        let defaultFolder = ClaudeAccountProfile().configurationURL(home: home).standardizedFileURL.path
        return ([ClaudeAccountProfile()] + ClaudeAccountProfile.discover(home: home) + [selected]).filter {
            // The default folder found by discovery is the default profile.
            let path = $0.isDefault ? defaultFolder : $0.configurationURL(home: home).standardizedFileURL.path
            return seen.insert(path).inserted
        }
    }

    /// The settings with Vorssaint's entries, replacing any older ones, or
    /// nil when `hooks` or one of its events has a shape this version does
    /// not know: that file is left as it is rather than rewritten.
    static func adding(to settings: [String: Any], script: URL) -> [String: Any]? {
        if let hooks = settings["hooks"], !(hooks is [String: Any]) { return nil }
        let existing = settings["hooks"] as? [String: Any] ?? [:]
        guard entries.allSatisfy({ existing[$0.event] == nil || existing[$0.event] is [Any] }) else { return nil }
        var result = removing(from: settings)
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        for entry in entries {
            var group: [String: Any] = ["hooks": [["type": "command",
                                                   "command": command(script: script, action: entry.action),
                                                   "timeout": 5]]]
            if let matcher = entry.matcher { group["matcher"] = matcher }
            hooks[entry.event] = (hooks[entry.event] as? [Any] ?? []) + [group]
        }
        result["hooks"] = hooks
        return result
    }

    // MARK: Files

    /// Reads Claude Code's settings; an absent file reads as empty.
    static func readSettings(at url: URL) -> [String: Any]? {
        // A pipe or device in its place is never read, so nothing can block.
        if FileManager.default.fileExists(atPath: url.path),
           (try? linkTarget(of: url).resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile != true {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else {
            return FileManager.default.fileExists(atPath: url.path) ? nil : [:]
        }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func status(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       profile: ClaudeAccountProfile = .selected()) -> Status {
        guard profile.isAvailable(home: home),
              let settings = readSettings(at: settingsURL(home: home, profile: profile)) else { return .unreadable }
        let script = scriptURL(home: home, profile: profile)
        let current = (try? String(contentsOf: script, encoding: .utf8)) == scriptSource
        return current && isConnected(settings, script: script) ? .connected : .notConnected
    }

    static func connect(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                        profile: ClaudeAccountProfile = .selected()) throws {
        let url = settingsURL(home: home, profile: profile)
        guard profile.isAvailable(home: home), let settings = readSettings(at: url) else { throw Failure.unreadableSettings }
        let script = scriptURL(home: home, profile: profile)
        guard let updated = adding(to: settings, script: script) else { throw Failure.unreadableSettings }
        do {
            try FileManager.default.createDirectory(at: script.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try scriptSource.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            try backUpOnce(url)
            try write(updated, to: url)
        } catch {
            throw Failure.writeFailed
        }
    }

    /// Brings an installed script up to date after Vorssaint updates, so a
    /// hook set up by an older version keeps working without pressing Set up
    /// again. Only the script is rewritten, and only when the profile's
    /// settings hold every current entry: an older set of entries would run
    /// actions this script handles differently, so those wait for Set up.
    /// settings.json is never touched. True when it
    /// rewrote the script.
    @discardableResult
    static func refreshScript(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              profile: ClaudeAccountProfile = .selected()) -> Bool {
        let script = scriptURL(home: home, profile: profile)
        guard let values = try? script.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              (try? String(contentsOf: script, encoding: .utf8)) != scriptSource,
              profile.isAvailable(home: home),
              let settings = readSettings(at: settingsURL(home: home, profile: profile)),
              isConnected(settings, script: script) else { return false }
        do {
            try scriptSource.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            return true
        } catch {
            return false
        }
    }

    static func disconnect(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           profile: ClaudeAccountProfile = .selected()) throws {
        let url = settingsURL(home: home, profile: profile)
        guard let settings = readSettings(at: url) else { throw Failure.unreadableSettings }
        let cleaned = removing(from: settings)
        do {
            if !NSDictionary(dictionary: cleaned).isEqual(to: settings) {
                try backUpOnce(url)
                try write(cleaned, to: url)
            }
            try? FileManager.default.removeItem(at: scriptURL(home: home, profile: profile))
            // Any wait still on disk would otherwise linger for six hours.
            // The folder itself stays, so a running watcher keeps watching
            // the folder a later Set up writes to.
            let folder = AgentInputSupport.folder(home: home, profile: profile)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
                try? FileManager.default.removeItem(at: folder.appending(path: name))
            }
        } catch {
            throw Failure.writeFailed
        }
    }

    /// The person's own settings as they were before Vorssaint first changed
    /// them; later changes leave that copy alone.
    private static func backUpOnce(_ url: URL) throws {
        let backup = url.deletingLastPathComponent().appending(path: "settings.json.before-vorssaint")
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path), !fileManager.fileExists(atPath: backup.path) else { return }
        // A copy of the contents, not of a link to them.
        try fileManager.copyItem(at: linkTarget(of: url), to: backup)
    }

    /// Where a settings file really lives: the file a link points to, even
    /// one not created yet, so writing it keeps the link.
    static func linkTarget(of url: URL) -> URL {
        guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else {
            return url.resolvingSymlinksInPath()
        }
        let target = destination.hasPrefix("/") ? URL(fileURLWithPath: destination)
            : url.deletingLastPathComponent().appending(path: destination)
        return target.standardizedFileURL.resolvingSymlinksInPath()
    }

    private static func write(_ settings: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: settings,
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // A settings file linked from elsewhere, as from a dotfiles folder,
        // is written where it lives, so the link stays.
        let target = linkTarget(of: url)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (data + Data("\n".utf8)).write(to: target, options: .atomic)
    }

    /// The script Claude Code runs. It reads the event from its input,
    /// writes or removes one small file per waiting call, named after the
    /// session and the call, and always exits 0 so it can never hold Claude
    /// Code up. It never stores a prompt.
    static let scriptSource = #"""
    #!/bin/bash
    # Written by Vorssaint: tells it when Claude Code waits for an answer or a
    # permission. Remove it from Vorssaint's AI settings (Remove), not by hand.
    # Stores only the session id, reason, tool name, folder, app id and time.
    # The waits sit beside this script, in the Claude profile it was set up in,
    # one file per waiting call: <session>.<call>.json.
    DIR="$(cd "$(dirname "$0")" && pwd)/needs-input"
    INPUT=$(cat)
    field() { printf '%s' "$INPUT" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null; }
    # A call is named by a hash of its tool call id, or, for a permission
    # prompt, which carries no id, of its tool and arguments.
    by_id() { printf '%s' "$1" | /sbin/md5 -q; }
    by_input() {
      { field tool_name; printf '\n'
        printf '%s' "$INPUT" | /usr/bin/plutil -extract tool_input json -o - - 2>/dev/null
      } | /sbin/md5 -q
    }
    SESSION=$(field session_id)
    [[ "$SESSION" =~ ^[0-9a-fA-F-]{36}$ ]] || exit 0
    # A permission notification names no call: it waits until the prompt or
    # the turn ends, never until some tool finishes or another call waits.
    NOTICE="$DIR/$SESSION.notice.json"
    case "${1:-}" in
      clear)
        rm -f "$DIR/$SESSION".*.json
        ;;
      done)
        # Most tools finish with nothing waiting: stop before any other work.
        for waiting in "$DIR/$SESSION".*.json; do [ -e "$waiting" ] && break; done
        [ -e "$waiting" ] || exit 0
        # A tool finishing ends only its own wait: others may run alongside.
        ID=$(field tool_use_id)
        if [ -n "$ID" ] && [ -e "$DIR/$SESSION.$(by_id "$ID").json" ]; then
          rm -f "$DIR/$SESSION.$(by_id "$ID").json"
          exit 0
        fi
        # Identical permission requests each hold a copy; one call ends one.
        # A rename succeeds for one run only, so two calls finishing together
        # each take a different copy.
        KEY=$(by_input)
        GONE="$DIR/.$SESSION.$$.gone"
        for copy in "$DIR/$SESSION.$KEY"-*.json "$DIR/$SESSION.$KEY.json"; do
          if mv "$copy" "$GONE" 2>/dev/null; then
            rm -f "$GONE"
            break
          fi
        done
        ;;
      set)
        EVENT=$(field hook_event_name)
        TOOL=$(field tool_name)
        if [ "$EVENT" = "Notification" ]; then
          MESSAGE=$(field message)
          if [ "$(field notification_type)" != "permission_prompt" ]; then
            case "$MESSAGE" in *permission*) ;; *) exit 0 ;; esac
          fi
          case "$MESSAGE" in *AskUserQuestion*) TOOL="AskUserQuestion" ;; esac
          # A call already waiting is the one this notice is about.
          for waiting in "$DIR/$SESSION".*.json; do [ -e "$waiting" ] && exit 0; done
          FILE="$NOTICE"
          mkdir -p "$DIR"
        else
          # A question is recorded when it starts; its permission prompt is
          # the same wait, and a second file would outlast the answer.
          [ "$EVENT" != "PreToolUse" ] && [ "$TOOL" = "AskUserQuestion" ] && exit 0
          ID=$(field tool_use_id)
          mkdir -p "$DIR"
          if [ "$EVENT" = "PreToolUse" ] && [ -n "$ID" ]; then
            FILE="$DIR/$SESSION.$(by_id "$ID").json"
          else
            # The same tool and arguments may wait more than once: each
            # request claims its own copy, <call>-2, <call>-3…
            KEY=$(by_input)
            FILE="$DIR/$SESSION.$KEY.json"
            COPY=1
            CLAIMED=1
            until ( set -C; : > "$FILE" ) 2>/dev/null; do
              COPY=$((COPY + 1))
              [ "$COPY" -le 99 ] || exit 0
              FILE="$DIR/$SESSION.$KEY-$COPY.json"
            done
          fi
        fi
        REASON=permission
        [ "$TOOL" = "AskUserQuestion" ] && REASON=question
        TMP="$DIR/.$(basename "$FILE" .json).$$.tmp"
        rm -f "$TMP"
        # plutil ships with every Mac; it builds a plist, then writes it as JSON.
        /usr/bin/plutil -create xml1 "$TMP" 2>/dev/null \
          && /usr/bin/plutil -insert session_id -string "$SESSION" "$TMP" \
          && /usr/bin/plutil -insert reason -string "$REASON" "$TMP" \
          && /usr/bin/plutil -insert tool -string "$TOOL" "$TMP" \
          && /usr/bin/plutil -insert cwd -string "$(field cwd)" "$TMP" \
          && /usr/bin/plutil -insert app -string "${__CFBundleIdentifier:-}" "$TMP" \
          && /usr/bin/plutil -insert since -float "$(date +%s)" "$TMP" \
          && /usr/bin/plutil -convert json "$TMP" \
          && mv -f "$TMP" "$FILE" && WROTE=1
        rm -f "$TMP"
        # A copy this run claimed but could not fill is not a wait. Only this
        # run's own failure removes it: by now the name may hold another wait.
        [ "${WROTE:-}" = 1 ] || [ -z "${CLAIMED:-}" ] || rm -f "$FILE"
        ;;
    esac
    exit 0
    """# + "\n"
}
