// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum AgentPermissionPreviewTests {
    static func run(_ suite: TestSuite) {
        func raw(_ input: [String: Any]) -> String {
            String(decoding: try! JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
        }
        let command = raw(["command": "printf '%s' '[link](https://example.test)'\nexit 0", "timeout": 9000,
                           "dangerouslyDisableSandbox": true])
        let shell = AgentPermissionPreview.make(toolName: "Bash", message: command)
        suite.expect(shell?.kind == .command && shell?.lines.map(\.text).joined(separator: "\n")
                     == "printf '%s' '[link](https://example.test)'\nexit 0" && shell?.raw == command,
                     "a command preview preserves literal shell text and the complete permission flags")
        let edit = raw(["file_path": "/not/read/by/preview.swift", "old_string": "old\n\n", "new_string": "new\nnext\n",
                        "replace_all": true])
        let changed = AgentPermissionPreview.make(toolName: "Edit", message: edit)
        suite.expect(changed?.path == "/not/read/by/preview.swift"
                     && changed?.lines.filter { $0.style == .removed }.map(\.text).joined(separator: "\n") == "old\n\n"
                     && changed?.lines.filter { $0.style == .added }.map(\.text).joined(separator: "\n") == "new\nnext\n"
                     && changed?.raw == edit,
                     "edit snippets retain blank and trailing lines plus replace-all metadata without reading a file")
        let write = raw(["file_path": "existing.txt", "content": "replacement"])
        let written = AgentPermissionPreview.make(toolName: "Write", message: write)
        suite.expect(written?.kind == .write && written?.lines.allSatisfy { $0.style == .plain && $0.marker.isEmpty } == true,
                     "a write preview does not claim the target is a newly created file")
        let patchText = "--- a/file\n+++ b/file\n@@ -1 +1 @@\n-old\n+new\n context\n"
        let patch = AgentPermissionPreview.make(toolName: "apply_patch", message: raw(["input": patchText]))
        suite.expect(patch?.lines.map(\.text).joined(separator: "\n") == patchText
                     && patch?.lines[0].style == .plain && patch?.lines[1].style == .plain
                     && patch?.lines[3].style == .removed && patch?.lines[4].style == .added,
                     "patch headers are distinct from additions and deletions, with original patch text intact")
        let copilot = AgentPermissionPreview.make(toolName: "shell", message: raw(["fullCommandText": "git status"]))
        let openCode = AgentPermissionPreview.make(toolName: "bash", message: raw(["metadata": ["command": "pwd"], "patterns": ["*"]]))
        suite.expect(copilot?.lines.first?.text == "git status" && openCode?.lines.first?.text == "pwd",
                     "known Copilot and OpenCode command envelopes receive the same readable preview")
        suite.expect(AgentPermissionPreview.make(toolName: "MCPUnknown", message: command) == nil
                     && AgentPermissionPreview.make(toolName: "Bash", message: "plain request") == nil
                     && AgentPermissionPreview.make(toolName: "Edit", message: raw(["file_path": "file", "new_string": "only new"])) == nil
                     && AgentPermissionPreview.make(toolName: "Bash", message: raw(["command": "one", "fullCommandText": "two"])) == nil,
                     "unknown, incomplete or conflicting requests retain only their unmodified raw display")
        let many = raw(["command": Array(repeating: "line", count: 300).joined(separator: "\n"), "timeout": 99])
        let limited = AgentPermissionPreview.make(toolName: "Bash", message: many)
        suite.expect(limited?.truncated == true && limited?.lines.count == AgentPermissionPreview.maximumLines + 1
                     && limited?.lines.last?.style == .omission && limited?.raw == many,
                     "long previews have an explicit omission marker while keeping all raw arguments")
        let unicode = raw(["command": String(repeating: "🙂", count: 5000)])
        let bounded = AgentPermissionPreview.make(toolName: "Bash", message: unicode)
        suite.expect(bounded?.truncated == true && bounded?.lines.first?.text.utf8.count == AgentPermissionPreview.maximumPreviewBytes
                     && bounded?.lines.first?.text.contains("�") == false && bounded?.raw == unicode,
                     "the byte budget preserves Unicode scalars without truncating the original request")
    }
}
