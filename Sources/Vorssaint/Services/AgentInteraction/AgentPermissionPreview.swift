// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A readable projection of supplied permission data. It never reads a target
/// file, evaluates a command, or replaces the original arguments shown below it.
struct AgentPermissionPreview: Equatable {
    enum Kind: Equatable { case command, edit, write, patch }
    enum Style: Equatable { case plain, removed, added, omission }
    struct Line: Identifiable, Equatable {
        let id: Int
        let text: String
        let style: Style
        /// Edit snippets need a separate marker; a supplied patch already has it.
        let marker: String
    }

    let kind: Kind
    let path: String?
    let lines: [Line]
    let truncated: Bool
    /// Kept exactly as supplied, including every unrelated permission argument.
    let raw: String

    static let maximumLines = 160
    static let maximumPreviewBytes = 16 * 1024

    static func make(toolName: String, message: String) -> AgentPermissionPreview? {
        guard message.utf8.count <= AgentInteractionProtocol.maximumBytes,
              let data = message.data(using: .utf8),
              let input = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let tool = toolName.lowercased()
        let kind: Kind
        let path: String?
        var pieces: [(String, Style, String)] = []
        if ["bash", "shell", "command", "shell_command", "exec_command", "write_stdin"].contains(tool) {
            let metadata = input["metadata"] as? [String: Any]
            guard let command = uniqueText([input["command"], input["fullCommandText"], metadata?["command"]]),
                  !command.isEmpty else { return nil }
            kind = .command
            path = nil
            pieces = [(command, .plain, "")]
        } else if tool == "edit" {
            guard let file = uniqueText([input["file_path"], input["path"]]), !file.isEmpty,
                  let old = input["old_string"] as? String, let new = input["new_string"] as? String,
                  old != new else { return nil }
            kind = .edit
            path = file
            if !old.isEmpty { pieces.append((old, .removed, "−")) }
            if !new.isEmpty { pieces.append((new, .added, "+")) }
        } else if tool == "write" {
            guard let file = uniqueText([input["file_path"], input["path"]]), !file.isEmpty,
                  let content = input["content"] as? String else { return nil }
            kind = .write
            path = file
            // Writing may overwrite an existing file. Do not call it a new file
            // or manufacture an old version that was not supplied by the agent.
            pieces = [(content, .plain, "")]
        } else if tool == "apply_patch" {
            guard let patch = uniqueText([input["patch"], input["input"]]), !patch.isEmpty else { return nil }
            kind = .patch
            path = nil
            pieces = [(patch, .plain, "")]
        } else { return nil }

        var lines: [Line] = []
        var bytes = 0
        var truncated = false
        outer: for (content, style, marker) in pieces {
            // Keep blank and trailing lines. Source line numbers are unknown
            // for Edit snippets, so none are invented.
            for source in content.components(separatedBy: "\n") {
                guard lines.count < maximumLines else { truncated = true; break outer }
                let remaining = maximumPreviewBytes - bytes
                guard remaining > 0 else { truncated = true; break outer }
                let text: String
                if source.utf8.count > remaining {
                    text = String(String.UnicodeScalarView(source.unicodeScalars.prefix { scalar in
                        let size = scalar.utf8.count
                        guard bytes + size <= maximumPreviewBytes else { return false }
                        bytes += size
                        return true
                    }))
                    truncated = true
                } else {
                    text = source
                    bytes += source.utf8.count
                }
                let appearance: Style
                if kind == .patch {
                    if source.hasPrefix("+") && !source.hasPrefix("+++") { appearance = .added }
                    else if source.hasPrefix("-") && !source.hasPrefix("---") { appearance = .removed }
                    else { appearance = .plain }
                } else { appearance = style }
                lines.append(Line(id: lines.count, text: text, style: appearance, marker: marker))
                bytes += 1
                if truncated { break outer }
            }
        }
        if truncated { lines.append(Line(id: lines.count, text: "…", style: .omission, marker: "")) }
        return AgentPermissionPreview(kind: kind, path: path, lines: lines, truncated: truncated, raw: message)
    }

    /// Conflicting aliases are ambiguous; show the full original data instead.
    private static func uniqueText(_ values: [Any?]) -> String? {
        let present = values.compactMap { $0 }
        guard !present.isEmpty, present.allSatisfy({ $0 is String }) else { return nil }
        let strings = present.compactMap { $0 as? String }
        guard Set(strings).count == 1 else { return nil }
        return strings.first
    }
}
