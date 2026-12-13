// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Muse session logs: one event record per line, stamped in microseconds,
/// with each model call's tokens in a run's `model_completed` event.
enum MuseAgentTests {
    static func run(_ suite: TestSuite) {
        parsing(suite)
        layout(suite)
        timestamps(suite)
        turns(suite)
        reminders(suite)
        privacy(suite)
        discovery(suite)
    }

    private static let session = "01a142ac-8848-7bd0-9f3f-32057d77d605"
    private static let run = "01a142ad-a246-7031-875d-ee7566c88c42"

    private static func line(_ json: String) -> Data { Data(json.utf8) }

    private static func record(_ id: String, at micros: Int, _ payload: String,
                               type: String = "runtime.session") -> Data {
        line(#"{"schema_version":1,"id":"\#(id)","stream":{"kind":"session","id":"\#(session)"},"sequence":1,"recorded_at":\#(micros),"record_type":"event","durability":"durable","causation_id":null,"payload_type":"\#(type)","payload_schema_version":1,"payload":\#(payload)}"#)
    }

    private static func metadata(at micros: Int) -> Data {
        record("meta", at: micros, #"{"kind":"metadata","record":{"workspace_root":"/Users/me/code/app","provider_id":"meta","model_id":"muse-wonder-full-1.0"}}"#,
               type: "runtime.session.metadata")
    }

    private static func started(_ id: String, at micros: Int, prompt: String = "work") -> Data {
        record(id, at: micros, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"started","prompt":"\#(prompt)"}}"#)
    }

    private static func completed(_ id: String, at micros: Int, input: Int, cached: Int, output: Int,
                                  reasoning: Int = 0, model: String = "muse-wonder-full-1.0") -> Data {
        record(id, at: micros, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"model_completed","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cached_tokens":\#(cached),"cache_write_tokens":0,"cache_read_tokens":\#(cached),"reasoning_tokens":\#(reasoning)},"duration_ms":11513,"finish_reason":"tool_calls","model":"\#(model)"}}"#)
    }

    private static func terminal(_ id: String, at micros: Int, _ outcome: String, duration: Int) -> Data {
        record(id, at: micros, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"terminal","terminal":"\#(outcome)","reason":null,"turn_duration_ms":\#(duration)}}"#)
    }

    private static func parsing(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var state = AgentLogState()
        _ = reader.parse(metadata(at: 1_792_119_965_848_659), state: &state, now: now)
        suite.expect(state.session == session && state.project == "app" && state.model == "muse-wonder-full-1.0",
                     "Muse metadata names the session, its folder and the model")

        let entries = reader.parse(completed("call-1", at: 1_792_120_049_000_000, input: 35_435, cached: 34_292,
                                             output: 161, reasoning: 9, model: "muse-spark-1.3"),
                                   state: &state, now: now)
        guard case .usage(let key, let usage, let billable)? = entries.first else {
            suite.expect(false, "a completed Muse model call reports usage")
            return
        }
        suite.expect(key == "muse:call-1", "Muse usage is keyed by its record so a repeated line counts once")
        suite.expect(usage.tokens == AgentTokens(input: 1_143, cacheWrite: 0, cacheRead: 34_292, output: 161, reasoning: 9)
                        && billable.tokens == usage.tokens,
                     "Muse input counts include the cache, which is split out of them")
        suite.expect(usage.date == Date(timeIntervalSince1970: 1_792_120_049),
                     "Muse records are stamped in microseconds")
        suite.expect(usage.provider == .muse && usage.model == "muse-spark-1.3" && usage.project == "app"
                        && usage.session == session,
                     "a Muse call keeps the model it ran on, the folder and the session")
        suite.expect(usage.cost == nil, "Muse models have no published price, so no API value is invented")

        let review = record("review", at: 1_792_120_050_000_000, #"{"kind":"approval","run_id":"\#(run)","event":{"kind":"automated_review_completed","status":"approved","assessment":{"rationale":"private"},"model":{"provider_id":"meta","model_id":"muse-wonder-full-1.0"},"usage":{"input_tokens":35435,"cached_input_tokens":34292,"non_cached_input_tokens":1143,"output_tokens":306,"reasoning_tokens":154,"total_tokens":35741}}}"#)
        let reviewed = reader.parse(review, state: &state, now: now)
        if case .usage(let key, let usage, _)? = reviewed.first {
            suite.expect(key == "muse:review" && usage.model == "muse-wonder-full-1.0" && usage.project == "app"
                            && usage.tokens == AgentTokens(input: 1_143, cacheWrite: 0, cacheRead: 34_292, output: 306, reasoning: 154)
                            && !String(describing: reviewed).contains("private"),
                         "an automated approval review counts its reviewer's tokens, not its reasoning")
        } else {
            suite.expect(false, "an automated approval review reports usage")
        }
        suite.expect(state.model == "muse-spark-1.3", "a reviewer's model does not replace the session's")

        let overstated = MuseReader.tokens(["input_tokens": 10, "cached_tokens": 50, "output_tokens": 1])
        suite.expect(overstated == AgentTokens(input: 0, cacheWrite: 0, cacheRead: 10, output: 1, reasoning: 0),
                     "a cache count above the input never makes a negative input")
        suite.expect(AgentProvider.muse.reportsLimits,
                     "Muse gets a card of its own")
    }

    /// Valid JSON can space its fields or order them differently. Each kind
    /// the reader keeps is read the same either way.
    private static func layout(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        let now = Date(timeIntervalSince1970: 0)
        let stream = #""stream" : { "id" : "\#(session)", "kind" : "session" }"#
        var state = AgentLogState()
        _ = reader.parse(line(#"{ "payload" : { "record" : { "model_id" : "muse-wonder-full-1.0", "workspace_root" : "/Users/me/code/app" }, "kind" : "metadata" }, \#(stream), "recorded_at" : 1000000, "id" : "meta" }"#),
                         state: &state, now: now)
        suite.expect(state.session == session && state.project == "app" && state.model == "muse-wonder-full-1.0",
                     "spaced Muse metadata with its kind last still names the session, folder and model")

        let began = reader.parse(line(#"{"id":"start","recorded_at":2000000,"payload":\#t{"run_id":"\#(run)","event":{"prompt":"work","kind":"started"},"kind":"run"}}"#),
                                 state: &state, now: now)
        suite.expect(began == [.turnBegan(Date(timeIntervalSince1970: 2)), .turnContext(model: "muse-wonder-full-1.0", project: "app")],
                     "a Muse run whose kind follows its event still opens a turn")

        _ = reader.parse(line(#"{"payload": {"record": {"model_id": "muse-spark-1.3"}, "kind": "run_model"}, "recorded_at": 3000000, "id": "model"}"#),
                         state: &state, now: now)
        suite.expect(state.model == "muse-spark-1.3", "a spaced model change with its kind last is read")

        let call = reader.parse(line(#"{"recorded_at" : 4000000, "id" : "call", "payload" : { "event" : { "usage" : { "output_tokens" : 2, "input_tokens" : 10, "cached_tokens" : 4 }, "model" : "muse-spark-1.3", "kind" : "model_completed" }, "kind" : "run" }}"#),
                                state: &state, now: now)
        if case .usage(let key, let usage, _)? = call.first {
            suite.expect(key == "muse:call" && usage.tokens == AgentTokens(input: 6, cacheWrite: 0, cacheRead: 4, output: 2, reasoning: 0),
                         "a spaced model call whose kinds come after its usage still counts its tokens")
        } else {
            suite.expect(false, "a spaced model call whose kinds come after its usage still reports usage")
        }

        let review = reader.parse(line(#"{"id": "review", "recorded_at": 5000000, "payload": {"event": {"usage": {"input_tokens": 8, "output_tokens": 1}, "model": {"model_id": "muse-wonder-full-1.0"}, "kind": "automated_review_completed"}, "kind": "approval"}}"#),
                                  state: &state, now: now)
        if case .usage(let key, let usage, _)? = review.first {
            suite.expect(key == "muse:review" && usage.model == "muse-wonder-full-1.0" && usage.tokens.output == 1,
                         "a spaced approval review with its kinds last still counts its reviewer's tokens")
        } else {
            suite.expect(false, "a spaced approval review with its kinds last still reports usage")
        }

        let ended = reader.parse(line(#"{ "payload" : { "event" : { "turn_duration_ms" : 3000, "terminal" : "completed", "kind" : "terminal" }, "kind" : "run" }, "recorded_at" : 6000000, "id" : "end" }"#),
                                 state: &state, now: now)
        suite.expect(ended == [.turnEnded(Date(timeIntervalSince1970: 6), completed: true, duration: 3)],
                     "a spaced run end with its kind last closes the turn")

        var fresh = AgentLogState()
        let other = line(#"{"stream":{"id":"\#(session)"},"payload":{"kind":"task","record":{"kind":"output"}}}"#)
        suite.expect(reader.parse(other, state: &fresh, now: now).isEmpty && fresh.session.isEmpty,
                     "a record of a kind the reader skips leaves the session untouched")
    }

    /// Usage and turns are filed under the time Muse recorded. A record whose
    /// time is missing or unreadable is skipped instead of landing at the
    /// moment of the read. Session details need no time.
    private static func timestamps(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func stamped(_ time: String?, _ payload: String) -> Data {
            let field = time.map { #""recorded_at":\#($0),"# } ?? ""
            return line(#"{"id":"x","stream":{"kind":"session","id":"\#(session)"},\#(field)"payload":\#(payload)}"#)
        }
        let call = #"{"kind":"run","run_id":"r","event":{"kind":"model_completed","usage":{"input_tokens":10,"output_tokens":2},"model":"muse-spark-1.3"}}"#
        let start = #"{"kind":"run","run_id":"r","event":{"kind":"started","prompt":"work"}}"#
        let end = #"{"kind":"run","run_id":"r","event":{"kind":"terminal","terminal":"completed","turn_duration_ms":1000}}"#
        let review = #"{"kind":"approval","run_id":"r","event":{"kind":"automated_review_completed","usage":{"input_tokens":8,"output_tokens":1}}}"#
        // Nanoseconds, and a time a day ahead of the clock, are not times Muse wrote.
        let missing: [String?] = [nil, "null", #""1792120049000000""#, "true", "0", "-5",
                                  "1800000000000000000", "1800086400000000"]

        var state = AgentLogState()
        _ = reader.parse(stamped(nil, #"{"kind":"metadata","record":{"workspace_root":"/Users/me/code/app","model_id":"muse-wonder-full-1.0"}}"#),
                         state: &state, now: now)
        suite.expect(state.session == session && state.project == "app" && state.model == "muse-wonder-full-1.0",
                     "undated Muse metadata still names the session, folder and model")
        for time in missing {
            suite.expect(reader.parse(stamped(time, call), state: &state, now: now).isEmpty
                            && reader.parse(stamped(time, review), state: &state, now: now).isEmpty,
                         "a Muse call without a readable time is not counted at the moment of the read: \(time ?? "none")")
            suite.expect(reader.parse(stamped(time, start), state: &state, now: now).isEmpty && !state.turnOpen,
                         "a Muse run without a readable time does not open a turn: \(time ?? "none")")
        }
        _ = reader.parse(stamped("2000000", start), state: &state, now: now)
        suite.expect(reader.parse(stamped(nil, end), state: &state, now: now).isEmpty && state.turnOpen,
                     "a Muse run end without a readable time leaves the turn as it was")
        suite.expect(reader.parse(stamped("3000000", end), state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 3), completed: true, duration: 1)],
                     "the dated run end closes it")
    }

    private static func turns(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        let now = Date(timeIntervalSince1970: 0)
        var state = AgentLogState()
        _ = reader.parse(metadata(at: 1_000_000), state: &state, now: now)
        let begin = Date(timeIntervalSince1970: 2)
        suite.expect(reader.parse(started("start", at: 2_000_000), state: &state, now: now)
                        == [.turnBegan(begin), .turnContext(model: "muse-wonder-full-1.0", project: "app")]
                        && state.turnOpen,
                     "a Muse run opens a turn with its model and folder")
        let call = reader.parse(completed("call", at: 5_000_000, input: 10, cached: 0, output: 2), state: &state, now: now)
        suite.expect(call.count == 2 && call.last == .turnActive(Date(timeIntervalSince1970: 5)),
                     "a model call during a run keeps the turn active")
        let switched = record("model", at: 6_000_000, #"{"kind":"run_model","record":{"provider_id":"meta","model_id":"muse-spark-1.3"}}"#,
                              type: "run.model.configured")
        suite.expect(reader.parse(switched, state: &state, now: now)
                        == [.turnContext(model: "muse-spark-1.3", project: "app")],
                     "a model chosen mid-run updates the open turn")
        suite.expect(reader.parse(terminal("end", at: 9_000_000, "completed", duration: 7_000), state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 9), completed: true, duration: 7)]
                        && !state.turnOpen,
                     "a completed Muse run ends its turn with the duration Muse measured")
        suite.expect(reader.parse(terminal("again", at: 10_000_000, "completed", duration: 1), state: &state, now: now).isEmpty,
                     "a second terminal record without an open run reports nothing")
        _ = reader.parse(started("retry", at: 11_000_000), state: &state, now: now)
        suite.expect(reader.parse(terminal("failed", at: 12_000_000, "failed", duration: 1_000), state: &state, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 12), completed: false, duration: 1)],
                     "a failed Muse run ends its turn without counting as finished")

        // A run that never wrote its end leaves its turn open. The next run
        // starts a turn of its own instead of adding to that one.
        var runs = AgentLogState()
        func run(_ id: String, _ event: String, at seconds: Int) -> Data {
            record(id + event, at: seconds * 1_000_000,
                   #"{"kind":"run","run_id":"\#(id)","event":{"kind":"\#(event)","terminal":"completed","turn_duration_ms":1000}}"#)
        }
        _ = reader.parse(run("a", "started", at: 20), state: &runs, now: now)
        suite.expect(reader.parse(run("b", "started", at: 30), state: &runs, now: now).first
                        == .turnBegan(Date(timeIntervalSince1970: 30)),
                     "a Muse run that starts while another is open begins its own turn")
        suite.expect(reader.parse(run("a", "terminal", at: 31), state: &runs, now: now).isEmpty && runs.turnOpen,
                     "the end of an earlier Muse run leaves the run that is working open")
        suite.expect(reader.parse(run("b", "terminal", at: 32), state: &runs, now: now)
                        == [.turnEnded(Date(timeIntervalSince1970: 32), completed: true, duration: 1)] && !runs.turnOpen,
                     "the working Muse run's own end closes its turn")
    }

    /// A reminder runs as a child session. Many keep no log, and their tokens
    /// appear only in the session's log, as a usage attribution.
    private static func reminders(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var state = AgentLogState()
        _ = reader.parse(metadata(at: 1_000_000), state: &state, now: now)
        _ = reader.parse(started("start", at: 2_000_000), state: &state, now: now)
        func link(_ child: String, log: String?, at micros: Int = 3_000_000) -> Data {
            let path = log.map { $0 == "null" ? #","child_session_log_path":null"# : #","child_session_log_path":"\#($0)""# } ?? ""
            return record("link-" + child, at: micros, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"memory_reminder_child_session_linked","parent_session_id":"\#(session)","child_session_id":"\#(child)","reminder_agent_id":"skill-reminder"\#(path)}}"#)
        }
        func usage(_ id: String, owner: String, type: String = "reminder_child", family: String = "provider",
                   reported: String = "true") -> Data {
            record("attr-" + id, at: 4_000_000, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"goal_usage_attribution","record":{"schema_version":1,"usage_id":"\#(id)","usage_family":"\#(family)","quantity":{"unit":"tokens","reported":\#(reported),"input_tokens":10064,"output_tokens":1244,"cached_tokens":64,"reasoning_tokens":1081,"main_llm_steps":0},"owner":{"requester_kind":"reminder","session_id":"\#(session)","run_id":"\#(run)","owner_id":"\#(owner)","owner_type":"\#(type)"},"goal_attribution":{"mode":"none"}}}}"#)
        }
        let logPath = "/Users/me/.local/share/muse/sessions/2026/10/15/s/subagent/logged/session.jsonl"
        _ = reader.parse(link("quiet", log: nil), state: &state, now: now)
        _ = reader.parse(link("logged", log: logPath), state: &state, now: now)
        suite.expect(state.museUnloggedReminders == ["quiet"] && !String(describing: state).contains(logPath),
                     "a reminder is remembered only when it keeps no log, and its log's path is never kept")
        _ = reader.parse(link("null", log: "null"), state: &state, now: now)
        _ = reader.parse(link("blank", log: ""), state: &state, now: now)
        _ = reader.parse(link("ahead", log: nil, at: 1_900_000_000_000_000), state: &state, now: now)
        suite.expect(state.museUnloggedReminders == ["quiet", "null", "blank", "ahead"],
                     "a null or empty log path means no log, and a misdated link is still remembered")

        let entries = reader.parse(usage("usage-1", owner: "quiet"), state: &state, now: now)
        if case .usage(let key, let record, _)? = entries.first {
            suite.expect(key == "muse:usage-1"
                            && record.tokens == AgentTokens(input: 10_000, cacheWrite: 0, cacheRead: 64, output: 1_244, reasoning: 1_081)
                            && record.model == "muse-wonder-full-1.0" && record.project == "app"
                            && record.date == Date(timeIntervalSince1970: 4),
                         "a reminder without a log counts its tokens under the session's model, once by its usage id")
            suite.expect(entries.last == .turnActive(Date(timeIntervalSince1970: 4)),
                         "a reminder's call keeps the working turn alive")
        } else {
            suite.expect(false, "a reminder without a log reports usage")
        }
        suite.expect(reader.parse(usage("usage-2", owner: "logged"), state: &state, now: now).isEmpty,
                     "a reminder with its own log is counted there, not twice")
        suite.expect(reader.parse(usage("usage-3", owner: "unknown"), state: &state, now: now).isEmpty,
                     "a reminder Muse never linked is not counted, since it may keep a log")
        suite.expect(reader.parse(usage("usage-4", owner: "quiet", type: "main_root"), state: &state, now: now).isEmpty,
                     "the session's own calls are not counted again from their attribution")
        suite.expect(reader.parse(usage("usage-5", owner: "quiet", family: "tool", reported: "false"), state: &state, now: now).isEmpty
                        && reader.parse(usage("usage-6", owner: "quiet", reported: "false"), state: &state, now: now).isEmpty
                        && reader.parse(usage("usage-7", owner: "quiet", reported: "1"), state: &state, now: now).isEmpty,
                     "tool and unreported attributions are skipped")
        func compaction(_ id: String, owner: String = "main_root", reported: String = "true") -> Data {
            record("attr-" + id, at: 5_000_000, #"{"kind":"run","run_id":"\#(run)","event":{"kind":"goal_usage_attribution","record":{"usage_id":"\#(id)","usage_family":"compaction","quantity":{"reported":\#(reported),"input_tokens":196149,"output_tokens":900},"owner":{"owner_id":"\#(session)","owner_type":"\#(owner)"}}}}"#)
        }
        if case .usage(let key, let record, _)? = reader.parse(compaction("usage-c"), state: &state, now: now).first {
            suite.expect(key == "muse:usage-c" && record.tokens.input == 196_149 && record.model == "muse-wonder-full-1.0",
                         "a context compaction, reported nowhere else, counts under the session's model")
        } else {
            suite.expect(false, "a context compaction reports usage")
        }
        suite.expect(reader.parse(compaction("usage-c2", reported: "false"), state: &state, now: now).isEmpty
                        && reader.parse(compaction("usage-c3", owner: "native_child"), state: &state, now: now).isEmpty,
                     "an unreported compaction or one a child reports is skipped")

        _ = reader.parse(terminal("end", at: 6_000_000, "completed", duration: 1), state: &state, now: now)
        let idle = reader.parse(usage("usage-8", owner: "quiet"), state: &state, now: now)
        suite.expect(idle.count == 1, "a reminder's call after its run ended adds usage but no working turn")
        var next = state
        _ = reader.parse(record("next", at: 7_000_000, #"{"kind":"run","run_id":"next","event":{"kind":"started"}}"#), state: &next, now: now)
        suite.expect(next.museUnloggedReminders.isEmpty, "a new run starts its own list of reminders")
    }

    private static func privacy(_ suite: TestSuite) {
        let reader = AgentProvider.muse.reader
        var state = AgentLogState()
        let secret = "private prompt text"
        let entries = reader.parse(started("start", at: 2_000_000, prompt: secret), state: &state, now: Date())
        suite.expect(!String(describing: entries).contains(secret) && !String(describing: state).contains(secret),
                     "a Muse prompt never reaches what the island keeps")
        let task = record("task", at: 3_000_000, #"{"kind":"task","task_id":"t","record":{"kind":"output","text":"secret output","event":{"kind":"model_completed","usage":{"input_tokens":5}}}}"#)
        suite.expect(reader.parse(task, state: &state, now: Date()).isEmpty,
                     "tool records are not read for usage, even when their output looks like a model event")
        let fake = #"\"payload\":{\"kind\":\"run\",\"event\":{\"kind\":\"model_completed\",\"usage\":{\"input_tokens\":5}}}"#
        let quoted = record("quoted", at: 4_000_000, #"{"kind":"task","task_id":"t","record":{"kind":"output","text":"\#(fake)"}}"#)
        let prompted = reader.parse(started("prompted", at: 5_000_000, prompt: fake), state: &state, now: Date())
        suite.expect(reader.parse(quoted, state: &state, now: Date()).isEmpty
                        && !prompted.contains { if case .usage = $0 { return true } else { return false } },
                     "a record's text that spells out a model call is never read as one")
    }

    private static func discovery(_ suite: TestSuite) {
        let home = URL(fileURLWithPath: "/Users/me", isDirectory: true)
        guard let root = AgentLogRoot.all(home: home).first(where: { $0.provider == .muse }) else {
            suite.expect(false, "Muse has a log root")
            return
        }
        let base = root.url.path
        suite.expect(base.hasSuffix("/.local/share/muse/sessions"), "Muse logs are read from its sessions folder")
        let main = "\(base)/2026/10/15/\(session)/session.jsonl"
        let child = "\(base)/2026/10/15/\(session)/subagent/b712025c/session.jsonl"
        suite.expect(root.accepts(main) && root.accepts(child), "Muse session and subagent logs are read")
        suite.expect(!root.accepts("\(base)/2026/10/15/\(session)/approval-review/r.jsonl")
                        && !root.accepts("\(base)/.msp-view-v1/\(session)/session.jsonl")
                        && !root.accepts("\(base)/2026/10/15/\(session)/cli-1.log"),
                     "approval reviews, hidden caches and other files beside a Muse session are skipped")
        let folder = "\(base)/2026/10/15/\(session)"
        suite.expect(!root.accepts("\(folder)/approval-review/r/session.jsonl")
                        && !root.accepts("\(folder)/tool-output/call-1/session.jsonl")
                        && !root.accepts("\(folder)/subagent/b712025c/tool-output/session.jsonl")
                        && !root.accepts("\(folder)/subagent/b712025c/subagent/c1/session.jsonl")
                        && !root.accepts("\(folder)/subagent/session.jsonl")
                        && !root.accepts("\(folder)/other/b712025c/session.jsonl"),
                     "a file named session.jsonl elsewhere inside a Muse session is not read as a session")
        suite.expect(!root.accepts("\(base)/session.jsonl")
                        && !root.accepts("\(base)/imports/old/\(session)/session.jsonl")
                        && !root.accepts("\(base)/2026/10/\(session)/session.jsonl")
                        && !root.accepts("\(base)/26/10/15/\(session)/session.jsonl")
                        && !root.accepts("\(base)/2026/oct/15/\(session)/session.jsonl")
                        && !root.accepts("\(base)/２０２６/10/15/\(session)/session.jsonl")
                        && !root.accepts("\(base)/2026/10/15/.\(session)/session.jsonl")
                        && !root.accepts("\(base)/2026/10/15/\(session)/subagent/.cache/session.jsonl"),
                     "Muse logs outside the dated session layout are not read")
        suite.expect(AgentLogCursor.parent(of: child, provider: .muse) == main
                        && AgentLogCursor.parent(of: main, provider: .muse) == nil,
                     "a Muse subagent works for the session whose folder holds it")
        let cursor = AgentLogCursor(path: child, provider: .muse)
        suite.expect(!cursor.tracksTurns && cursor.parent == main && AgentLogCursor(path: main, provider: .muse).tracksTurns,
                     "a Muse subagent's calls count toward its session's turn instead of opening their own")
        let named = "\(base)/2026/10/15/subagent/session.jsonl"
        suite.expect(root.accepts(named) && AgentLogCursor.parent(of: named, provider: .muse) == nil
                        && AgentLogCursor(path: named, provider: .muse).tracksTurns,
                     "a Muse session whose own folder is named subagent is still a session")
        suite.expect(AgentLogCursor.parent(of: "/x/subagent/y/session.jsonl", provider: .codex) == nil,
                     "other agents keep their own subagent layout")
    }
}
