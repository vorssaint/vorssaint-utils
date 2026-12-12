// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import SQLite3

enum AgentOpenCodeInteractionTests {
    static func run(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-opencode-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try desktopTurn(suite, database: root.appendingPathComponent("opencode.db"))
            let helper = root.appendingPathComponent("helper")
            let plugin = root.appendingPathComponent("source.mjs")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
            _ = chmod(helper.path, 0o700)
            try Data("export const fixture = true;\n".utf8).write(to: plugin)
            let installer = AgentOpenCodeInstaller(home: root, helper: helper, plugin: plugin)
            try installer.install()
            let tuiConfig = installer.configurationDirectory.appendingPathComponent("tui.jsonc")
            let registration = "./plugins/vorssaint-\(AgentInteractionPaths.variant)/tui-v1.js"
            let first = try String(contentsOf: tuiConfig, encoding: .utf8)
            suite.expect(installer.isInstalled && first.contains(registration),
                "OpenCode registers the v1 TUI alongside its server and v2 plugin files")
            try Data("#!/bin/sh\n# rebuilt helper\nexit 0\n".utf8).write(to: helper)
            suite.expect(installer.isInstalled, "Rebuilding or re-signing a compatible helper keeps the installed monitor active")
            try Data("export const updated = true;\n".utf8).write(to: plugin)
            suite.expect(!installer.isInstalled, "An older cached plugin can be upgraded for Desktop support")
            let neighbor = installer.legacyPlugin.deletingLastPathComponent().appendingPathComponent("existing.js")
            try Data("user plugin".utf8).write(to: neighbor)
            try installer.install()
            try installer.uninstall()
            suite.expect(!installer.isInstalled && !FileManager.default.fileExists(atPath: tuiConfig.path)
                && (try? String(contentsOf: neighbor, encoding: .utf8)) == "user plugin",
                "OpenCode installation is idempotent and removal preserves unrelated plugins")
            let previous = """
            // My theme and plugin options 🎨
            { "theme": "my-theme", "plugin": [ /* keep */ ["extra", {"literal":"[ // plugin"}], ], }
            """
            try Data(previous.utf8).write(to: tuiConfig)
            try installer.install()
            try installer.install()
            suite.expect((try String(contentsOf: tuiConfig, encoding: .utf8)).components(separatedBy: registration).count == 2,
                "A repeated install keeps a single TUI registration")
            try installer.uninstall()
            suite.expect((try? String(contentsOf: tuiConfig, encoding: .utf8)) == previous, "OpenCode keeps existing JSONC comments, settings and plugins byte for byte")
            let noPlugins = "{ // preserve this configuration\n \"theme\": \"solarized\" }"
            try Data(noPlugins.utf8).write(to: tuiConfig)
            try installer.install()
            try installer.uninstall()
            suite.expect((try? String(contentsOf: tuiConfig, encoding: .utf8)) == noPlugins,
                "OpenCode removes the TUI setting it introduced in a previously plugin-free config")
            try Data("{ malformed".utf8).write(to: tuiConfig)
            do { try installer.install(); suite.expect(false, "OpenCode altered a malformed TUI config") }
            catch { suite.expect((try? String(contentsOf: tuiConfig, encoding: .utf8)) == "{ malformed", "OpenCode refuses a malformed TUI registration") }
            try FileManager.default.removeItem(at: tuiConfig)
            try Data("user collision".utf8).write(to: installer.legacyPlugin)
            do { try installer.install(); suite.expect(false, "OpenCode installer overwrote an unrelated file") }
            catch { suite.expect((try? String(contentsOf: installer.legacyPlugin, encoding: .utf8)) == "user collision", "OpenCode refuses filename collisions") }
            try FileManager.default.removeItem(at: installer.legacyPlugin)
            try FileManager.default.createSymbolicLink(at: installer.legacyPlugin, withDestinationURL: neighbor)
            do { try installer.install(); suite.expect(false, "OpenCode installer followed a symbolic link") }
            catch { suite.expect((try? String(contentsOf: neighbor, encoding: .utf8)) == "user plugin", "OpenCode refuses symlink targets") }
        } catch { suite.expect(false, "OpenCode installer fixture failed: \(error)") }
    }

    private static func desktopTurn(_ suite: TestSuite, database: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open(database.path, &db) == SQLITE_OK else { throw AgentInteractionError.invalidConfiguration }
        defer { sqlite3_close(db) }
        func execute(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw AgentInteractionError.invalidConfiguration }
        }
        let visible = "ses_Visible"
        func sample(_ id: String = visible) -> OpenCodeDesktopSessionMetadata? {
            OpenCodeDesktopTurnReader.snapshot(sessionID: id, database: database)
        }
        try execute("""
            CREATE TABLE session (id TEXT PRIMARY KEY, title TEXT NOT NULL, revert TEXT);
            CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, time_updated INTEGER, data TEXT);
            CREATE INDEX message_session_time_created_id_idx ON message(session_id,time_created,id);
            CREATE TABLE part (id TEXT PRIMARY KEY, message_id TEXT, data TEXT);
            CREATE INDEX part_message_id_id_idx ON part(message_id,id);
            INSERT INTO session VALUES ('ses_Visible','Displayed title',NULL),('ses_Child','Different chat',NULL);
            """)
        suite.expect(sample()?.title == "Displayed title" && sample()?.turn == nil && sample("ses_Unknown") == nil,
            "The exact open Desktop route can have a title and no turn")
        try execute("""
            INSERT INTO message VALUES ('msg_user','ses_Visible',1000,1000,'{"role":"user","summary":{"title":"Private text"}}');
            INSERT INTO message VALUES ('msg_child','ses_Child',2100,2300,'{"role":"assistant","parentID":"msg_user","finish":"stop","time":{"completed":2300}}');
            """)
        suite.expect(sample()?.turn == .init(messageID: "msg_user", started: Date(timeIntervalSince1970: 1), completed: nil),
            "A different session or subagent cannot finish the visible prompt")
        try execute("""
            INSERT INTO message VALUES ('msg_step','ses_Visible',2000,3000,'{"role":"assistant","parentID":"msg_user","finish":"tool-calls","time":{"completed":3000}}');
            """)
        suite.expect(sample()?.turn?.messageID == "msg_user" && sample()?.turn?.completed == nil,
            "A completed tool-calls step is part of the original Desktop turn")
        try execute("""
            UPDATE message SET data=json_set(data,'$.finish','stop') WHERE id='msg_step';
            INSERT INTO part VALUES ('p1','msg_step','{"type":"tool","state":{"status":"completed","output":"Private result"}}');
            """)
        suite.expect(sample()?.turn?.completed == nil, "An assistant stop containing locally executed tools continues")
        try execute("""
            INSERT INTO message VALUES ('msg_final','ses_Visible',3100,4000,'{"role":"assistant","parentID":"msg_user","finish":"stop","time":{"completed":4000}}');
            INSERT INTO part VALUES ('p2','msg_final','{"type":"text","text":"Private response"}');
            """)
        suite.expect(sample()?.turn == .init(messageID: "msg_user", started: Date(timeIntervalSince1970: 1), completed: Date(timeIntervalSince1970: 4)),
            "A final assistant stop confirms the parent turn and its actual completion time")
        try execute("""
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<65)
            INSERT INTO part SELECT 'overflow'||i, 'msg_final', '{"type":"text"}' FROM n
            """)
        suite.expect(sample()?.turn?.completed == nil, "An uninspected tail of message parts cannot confirm a final answer")
        try execute("DELETE FROM part WHERE id LIKE 'overflow%'")
        try execute("UPDATE message SET data=json_set(data,'$.summary',1) WHERE id='msg_final'")
        suite.expect(sample()?.turn?.completed == nil, "Compaction is not a new successful reply")
        try execute("""
            INSERT INTO message VALUES ('msg_next','ses_Visible',4200,4200,'{"role":"user"}');
            INSERT INTO message VALUES ('msg_old','ses_Visible',4300,4400,'{"role":"assistant","parentID":"msg_user","finish":"stop","time":{"completed":4400}}');
            """)
        suite.expect(sample()?.turn?.messageID == "msg_next" && sample()?.turn?.completed == nil,
            "A reply finishing after a newer prompt cannot complete that new prompt")
        try execute("""
            INSERT INTO message VALUES ('msg_fail','ses_Visible',4500,4550,'{"role":"assistant","parentID":"msg_next","error":{"name":"MessageAbortedError","data":{"message":"Private failure"}}}');
            """)
        suite.expect(sample()?.turn?.interrupted == true && sample()?.turn?.completed == Date(timeIntervalSince1970: 4.55),
            "A cancelled or failed response does not trigger a successful completion")
        try execute("UPDATE session SET revert='{}' WHERE id='ses_Visible'")
        suite.expect(sample()?.title == "Displayed title" && sample()?.turn == nil, "Reverted history cannot generate a completion")
        try execute("BEGIN EXCLUSIVE")
        suite.expect(sample() == nil, "An unavailable database supplies no turn")
        try execute("ROLLBACK; CREATE TABLE session_v2(id TEXT PRIMARY KEY)")
        suite.expect(sample() == nil, "A v2 database cannot resurface stale v1 tables")
    }
}
