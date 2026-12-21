// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { setupV1, setupV1TUI, setupV2 } from "../Resources/opencode-vorssaint.mjs";

const events = [["session.created", { info: { id: "chat", title: "Demo" } }],
    ["session.status", { status: { type: "busy" } }],
    ["permission.asked", { id: "p", secret: "private" }], ["question.asked", { id: "q", questions: ["private"] }],
    ["permission.replied", { requestID: "p" }], ["question.replied", { requestID: "q" }], ["session.idle", {}]];
{
    const updates = [];
    const invoke = async (_config, event) => { updates.push(event); return { reply: "once" }; };
    const plugin = await setupV1({ directory: "/test" }, {}, invoke);
    const ingest = (type, properties) => plugin.event({ event: { type, properties } });
    const dispose = plugin.dispose;
    for (const [type, extra] of events) await ingest(type, { sessionID: "chat", ...extra });
    dispose();
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(updates.map(x => x.status).slice(-6), ["working", "waiting", "waiting", "working", "idle", "ended"]);
    assert.ok(updates.every(x => x.hook_event_name === "SessionMonitor" && x.session_id === "chat"));
    assert.ok(!JSON.stringify(updates).includes("private"));
    assert.ok(updates.every(update => !("process_id" in update)));
    assert.equal(updates.find(update => update.status === "waiting").permission_only, true);
    assert.equal(updates.filter(update => update.status === "waiting").at(-1).permission_only, undefined,
        "a native question takes priority over an outstanding permission");
}
// V1 session metadata proves ancestry without sending the parent ID, and a
// partial update must never turn a previously known descendant into a root.
{
    const updates = [];
    const plugin = await setupV1({ directory: "/test" }, {}, async (_, update) => updates.push(update));
    const send = async (type, properties) => {
        await plugin.event({ event: { type, properties } });
        await new Promise(resolve => setImmediate(resolve));
    };
    for (const [id, parentID] of [["root", undefined], ["self", "self"], ["empty", ""], ["bad", "bad\0parent"]]) {
        await send("session.created", { info: { id, parentID } });
        assert.equal(updates.at(-1).is_subagent, undefined, "missing, malformed and self parents prove no ancestry");
    }
    await send("session.created", { info: { id: "child", parentID: "private-parent", title: "Child" } });
    assert.equal(updates.at(-1).is_subagent, true);
    await send("session.updated", { info: { id: "child", title: "Renamed" } });
    assert.equal(updates.at(-1).is_subagent, true);
    await send("session.status", { sessionID: "child", status: { type: "busy" } });
    await send("session.idle", { sessionID: "child" });
    assert.equal(updates.at(-1).status, "idle");
    assert.equal(updates.at(-1).is_subagent, true, "v1 child completions retain their ancestry");
    await send("session.updated", { info: { id: "root", parentID: "private-parent" } });
    assert.equal(updates.at(-1).is_subagent, true, "late metadata classifies an already observed session");
    assert.ok(!JSON.stringify(updates).includes("private-parent"));
    plugin.dispose();
}
// Request IDs are scoped by kind, and resolving one of several requests keeps
// the correct waiting reason. The relay never sends question/permission data.
{
    const updates = [];
    const plugin = await setupV1({ directory: "/test" }, {}, async (_, update) => updates.push(update));
    const send = async (type, properties) => {
        await plugin.event({ event: { type, properties: { sessionID: "requests", ...properties } } });
        await new Promise(resolve => setImmediate(resolve));
    };
    await send("permission.asked", { id: "same", permission: "private-permission" });
    await send("permission.asked", { id: "second" });
    await send("question.asked", { id: "same", questions: ["private-question"] });
    assert.equal(updates.at(-1).permission_only, undefined);
    await send("permission.replied", { requestID: "same" });
    assert.equal(updates.at(-1).permission_only, undefined, "same-ID permission cannot resolve a question");
    await send("question.rejected", { requestID: "same" });
    assert.equal(updates.at(-1).status, "waiting");
    assert.equal(updates.at(-1).permission_only, true, "remaining permissions restore the permission-only reason");
    await send("question.rejected", { requestID: "missing" });
    assert.equal(updates.at(-1).status, "waiting");
    await send("permission.replied", { requestID: "second" });
    assert.equal(updates.at(-1).status, "working");
    assert.equal(updates.at(-1).permission_only, undefined);
    for (let i = 0; i < 32; i++) await send("permission.asked", { id: "burst-" + i });
    await send("question.asked", { id: "question-after-burst" });
    assert.equal(updates.at(-1).permission_only, undefined, "permission floods cannot hide a human question");
    assert.ok(!JSON.stringify(updates).includes("private"));
    plugin.dispose();
}
// v1 SessionProcessor publishes session.error before setting idle for both
// a provider failure and an aborted request. The next busy starts a new turn.
for (const client of ["server", "tui"]) {
    const updates = [], subscriptions = new Map(), id = "ses_failure";
    let send, tick, dispose, ready = false, nativeStatus = "busy";
    const emit = async (_, update) => updates.push(update);
    if (client === "server") {
        const plugin = await setupV1({ directory: "/test" }, {}, emit);
        send = (type, properties) => plugin.event({ event: { type, properties } });
        dispose = plugin.dispose;
    } else {
        const api = { route: { current: { name: "session", params: { sessionID: id } } },
            state: { get ready() { return ready; }, path: { directory: "/test" }, session: {
                status: () => ({ type: nativeStatus }), permission: () => [], question: () => [] } },
            event: { on(type, cb) { subscriptions.set(type, cb); return () => subscriptions.delete(type); } },
            lifecycle: { onDispose(cb) { dispose = cb; } } };
        await setupV1TUI(api, {}, emit, { setInterval(cb) { tick = cb; return {}; }, clearInterval() {} });
        send = (type, properties) => subscriptions.get(type)?.({ type, properties });
    }
    for (const error of [{ name: "APIError", data: { statusCode: 400, message: "private" } },
                         { name: "MessageAbortedError" }]) {
        await send("session.status", { sessionID: id, status: { type: "busy" } });
        await send("permission.asked", { sessionID: id, id: "request" });
        const beforeError = updates.length;
        // A newly ready TUI can already cache idle when it dispatches the error.
        ready = true;
        nativeStatus = "idle";
        await send("session.error", { sessionID: id, error });
        // The TUI snapshot can lag behind the error until the native idle arrives.
        nativeStatus = "busy";
        for (let i = 0; i < 15; i++) tick?.();
        await send("permission.replied", { sessionID: id, requestID: "request" });
        await send("session.status", { sessionID: id, status: { type: "idle" } });
        await send("session.idle", { sessionID: id });
        nativeStatus = "idle";
        for (let i = 0; i < 15; i++) tick?.();
        await new Promise(resolve => setImmediate(resolve));
        const failed = updates.slice(beforeError);
        assert.ok(failed.length && failed.every(update => update.status === "opened"), client + " failed turn");
        assert.ok(!JSON.stringify(failed).includes("private"));
    }
    await send("session.status", { sessionID: id, status: { type: "busy" } });
    await send("session.error", { sessionID: "other", error: {} });
    await send("session.idle", { sessionID: id });
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(updates.filter(update => update.session_id === id).slice(-2).map(update => update.status),
        ["working", "idle"], client + " next successful turn");
    dispose();
}
// A v1 backend may serve other clients, even if launched inside a terminal.
// Only Desktop's bundled host supplies an app hint. Never forward a server PID
// or arbitrary environment values and event-supplied origins.
for (const [execPath, client, args, desktop] of [
    ["/Applications/OpenCode.app/Contents/MacOS/opencode-cli", "desktop", ["--print-logs", "--log-level", "WARN", "serve"], true],
    ["/Applications/OpenCode.app/Contents/MacOS/opencode-cli", "cli", ["serve"], false],
    ["/Applications/OpenCode.app/Contents/MacOS/opencode-cli", "desktop", ["run", "serve"], false],
    ["/Applications/OpenCode.app/Contents/MacOS/opencode-cli", "desktop", [], false],
    ["/opt/homebrew/bin/opencode", "desktop", ["serve"], false],
    ["/opt/homebrew/bin/opencode", undefined, ["serve"], false],
]) {
    const updates = [];
    const plugin = await setupV1({ directory: "/shared" }, {}, async (_, update) => updates.push(update),
        { execPath, argv: [execPath, "cli", ...args], platform: "darwin",
            env: { OPENCODE_CLIENT: client, OPENCODE_SERVER_PASSWORD: "private" } });
    await plugin.event({ event: { type: "session.created", properties: { info: { id: "ses_a", title: "Test" },
        source_app: "untrusted", process_id: 123, questions: ["private"] } } });
    assert.equal(updates[0].source_app, desktop ? "ai.opencode.desktop" : undefined);
    assert.ok(!("process_id" in updates[0]));
    assert.ok(!JSON.stringify(updates[0]).includes("private"));
    plugin.dispose();
}
// Match the v1.3.x @opencode-ai/plugin/tui contract. The exact route scopes
// local and attached clients even when both receive the same server events.
{
    const updates = [], subscriptions = new Map();
    let dispose, tick, liveStatus = { type: "busy" }, route = { name: "session", params: { sessionID: "ses_a", initialPrompt: "private" } };
    const api = { route: { get current() { return route; } }, lifecycle: { onDispose(cb) { dispose = cb; } },
        state: { ready: true, path: { directory: "/test" }, session: { status: () => liveStatus,
            permission: id => id === "ses_a" ? [{ id: "p", payload: "private" }] : [], question: () => [] } },
        event: { on(type, cb) { subscriptions.set(type, cb); return () => subscriptions.delete(type); } } };
    const send = (type, properties) => subscriptions.get(type)({ type, properties });
    const drain = () => new Promise(resolve => setImmediate(resolve));
    await setupV1TUI(api, {}, async (_, update) => updates.push(update), {
        setInterval(cb) { tick = cb; return {}; }, clearInterval() {},
    });
    send("permission.replied", { sessionID: "ses_a", requestID: "p" });
    send("session.idle", { sessionID: "ses_a" });
    send("session.deleted", { info: { id: "other" } });
    route = { name: "session", params: { sessionID: "ses_b" } };
    send("session.updated", { info: { id: "ses_b", title: "Resumed" } });
    await drain();
    assert.deepEqual(updates.filter(x => x.session_id === "ses_a").map(x => x.status),
        ["opened", "waiting", "working", "idle", "ended"]);
    assert.equal(updates.filter(x => x.session_id === "ses_b").at(-1).title, "Resumed");
    // Reconnect or a dropped idle event: the heartbeat samples the current
    // route's live state instead of replaying the previously emitted busy state.
    liveStatus = undefined;
    const observed = updates.length;
    for (let i = 0; i < 15; i++) tick();
    await drain();
    assert.equal(updates.length, observed, "partial state cannot confirm idle or replay stale busy");
    liveStatus = { type: "idle" };
    for (let i = 0; i < 15; i++) tick();
    await drain();
    assert.equal(updates.at(-1).status, "idle");
    route = { name: "home" };
    send("session.status", { sessionID: "other", status: { type: "busy" } });
    dispose();
    await drain();
    assert.equal(updates.at(-1).session_id, "ses_b");
    assert.equal(updates.at(-1).status, "ended");
    assert.ok(updates.every(x => x.process_id === process.pid && !x.source_app && x.session_id !== "other"));
    assert.ok(!JSON.stringify(updates).includes("private"));
    assert.equal(subscriptions.size, 0);
}
// A TUI can open a child directly before or after its cached session metadata
// loads. Missing request collections retain their own kind independently.
for (const initiallyKnown of [false, true]) {
    const updates = [], subscriptions = new Map(), id = "ses_child";
    let tick, dispose, info = initiallyKnown ? { parentID: "private-parent" } : undefined;
    let permissions = [{ id: "p1" }, { id: "p2" }], questions = [];
    const api = { route: { current: { name: "session", params: { sessionID: id } } },
        state: { ready: true, path: { directory: "/test" }, session: {
            get: () => info, status: () => ({ type: "busy" }), permission: () => permissions, question: () => questions } },
        event: { on(type, cb) { subscriptions.set(type, cb); return () => subscriptions.delete(type); } },
        lifecycle: { onDispose(cb) { dispose = cb; } } };
    await setupV1TUI(api, {}, async (_, update) => updates.push(update), {
        setInterval(cb) { tick = cb; return {}; }, clearInterval() {},
    });
    const drain = () => new Promise(resolve => setImmediate(resolve));
    const heartbeat = async () => { for (let i = 0; i < 15; i++) tick(); await drain(); };
    await drain();
    assert.equal(updates.at(-1).is_subagent, initiallyKnown ? true : undefined);
    assert.equal(updates.at(-1).permission_only, true);
    info = { parentID: "private-parent", title: "Child title" };
    await heartbeat();
    assert.equal(updates.at(-1).is_subagent, true, "late TUI metadata changes the already-visible child");
    info = undefined;
    permissions = undefined;
    questions = [{ id: "q1", questions: ["private"] }];
    await heartbeat();
    assert.equal(updates.at(-1).permission_only, undefined);
    permissions = [];
    questions = undefined;
    await heartbeat();
    assert.equal(updates.at(-1).status, "waiting");
    assert.equal(updates.at(-1).permission_only, undefined, "loaded permissions do not clear an unloaded question collection");
    permissions = [{ id: "p3" }];
    questions = [];
    await heartbeat();
    assert.equal(updates.at(-1).permission_only, true, "a loaded empty question list clears only questions");
    assert.equal(updates.at(-1).is_subagent, true, "incomplete session metadata does not forget ancestry");
    permissions = [];
    await heartbeat();
    assert.equal(updates.at(-1).status, "working");
    assert.equal(updates.at(-1).permission_only, undefined);
    assert.ok(!JSON.stringify(updates).includes("private"));
    dispose();
}
// @opencode/plugin 2.5.1 TUI Context, and the same event envelopes consumed
// by packages/client/src/solid/data.ts. No conversation payload is needed.
{
    const updates = [], sessionID = "ses_root", child = "ses_child";
    let route = { type: "session", sessionID }, status = "running", forms = [{ id: "f1", fields: ["private"] }];
    let permissions = [{ id: "p1", metadata: { private: true } }], childForms = [], tick, receive, disposed = false;
    const session = { get: id => ({ id, title: id === sessionID ? "Visible work" : "Child work" }),
        root: id => id === child ? undefined : sessionID, family: () => [sessionID, child, "ses_sibling"],
        status: id => id === route.sessionID ? status : "idle",
        permission: { list: id => id === route.sessionID ? permissions : [] },
        form: { list: id => id === route.sessionID ? forms : id === child ? childForms : [] } };
    const context = { location: { directory: "/shared" }, ui: { router: { current: () => route } },
        data: { session, listen(handler) { receive = handler; return () => { disposed = true; }; } } };
    const cleanup = setupV2(context, {}, async (_, event) => updates.push(event), {
        setInterval(cb) { tick = cb; return {}; }, clearInterval() {},
    });
    const drain = () => new Promise(resolve => setImmediate(resolve));
    const emit = async (type, data) => { receive({ details: { type, data, location: context.location } }); await drain(); };
    const heartbeat = async () => { for (let i = 0; i < 15; i++) tick(); await drain(); };
    await drain();
    assert.equal(updates.at(-1).title, "Visible work");
    assert.equal(updates.at(-1).status, "waiting", "attach observes already pending permissions and forms");
    assert.equal(updates.at(-1).permission_only, undefined);
    assert.equal(updates.at(-1).is_subagent, undefined);
    permissions = [];
    await emit("permission.replied", { sessionID, requestID: "p1" });
    assert.equal(updates.at(-1).status, "waiting");
    forms = [];
    await emit("form.replied", { sessionID, id: "f1", answers: ["private"] });
    assert.equal(updates.at(-1).status, "working");
    await emit("form.created", { form: { sessionID, id: "f2", fields: ["private"] } });
    assert.equal(updates.at(-1).status, "waiting");
    await emit("form.cancelled", { sessionID, id: "f2" });
    assert.equal(updates.at(-1).status, "working");
    for (const type of ["session.step.ended", "session.tool.success", "location.shutdown"]) {
        await emit(type, { sessionID });
        assert.equal(updates.at(-1).status, "working");
    }
    for (const type of ["session.execution.failed", "session.execution.interrupted"]) {
        await emit("session.execution.started", { sessionID });
        await emit(type, { sessionID, error: "private" });
        status = "idle";
        await heartbeat();
        assert.equal(updates.at(-1).status, "opened");
        assert.ok(!updates.some(update => update.status === "completed"));
    }
    await emit("session.execution.started", { sessionID });
    assert.equal(updates.at(-1).status, "working");
    await emit("session.execution.succeeded", { sessionID });
    assert.equal(updates.at(-1).status, "completed", "explicit success handles very short executions");
    await heartbeat();
    assert.equal(updates.at(-1).status, "completed");
    childForms = [{ id: "cf", fields: ["private"] }];
    tick();
    await drain();
    assert.equal(updates.filter(update => update.session_id === child).at(-1).status, "waiting",
        "only a live child is recovered from the cached family");
    assert.equal(updates.filter(update => update.session_id === child).at(-1).is_subagent, true,
        "known root family membership proves ancestry even if the child's own root lookup is not loaded");
    assert.equal(updates.filter(update => update.session_id === child).at(-1).permission_only, undefined);
    await emit("session.execution.succeeded", { sessionID: child });
    assert.equal(updates.at(-1).is_subagent, true, "a background family child's completion is marked");
    assert.equal(updates.at(-1).status, "completed");
    childForms = [];
    route = { type: "session", sessionID: child };
    await heartbeat();
    assert.equal(updates.filter(update => update.session_id === sessionID).at(-1).status, "ended");
    assert.equal(updates.filter(update => update.session_id === child).at(-1).status, "completed");
    await emit("session.execution.succeeded", { sessionID: "ses_sibling" });
    await emit("form.created", { form: { sessionID: "global", id: "outside" } });
    await emit("session.deleted", { sessionID: "outside" });
    assert.ok(updates.every(update => [sessionID, child].includes(update.session_id)));
    status = "running";
    await heartbeat();
    assert.equal(updates.at(-1).status, "working", "heartbeat reads native activity after a missed start");
    status = "idle";
    await heartbeat();
    assert.equal(updates.at(-1).status, "opened", "idle snapshot has no success outcome");
    await emit("session.execution.succeeded", { sessionID: child });
    assert.equal(updates.at(-1).status, "completed", "an observed success does not require the start event");
    assert.equal(updates.at(-1).is_subagent, true, "opening a child directly does not make it a root");
    route = { type: "home" };
    await heartbeat();
    cleanup();
    assert.ok(disposed);
    assert.equal(updates.at(-1).status, "ended");
    assert.ok(updates.every(event => event.process_id === process.pid && !event.source_app));
    assert.ok(!JSON.stringify(updates).includes("private"));
}
// V2 missing ancestry is unknown, while later metadata can establish it. A
// partial cache cannot erase a known parent or an outstanding question/form.
{
    const updates = [], id = "ses_partial";
    let tick, receive, root, info, permissions = [{ id: "p1" }, { id: "p2" }], forms = [];
    const session = { get: () => info, root: () => root, family: () => [], status: () => "running",
        permission: { list: () => permissions }, form: { list: () => forms } };
    const context = { location: { directory: "/test" }, ui: { router: { current: () => ({ type: "session", sessionID: id }) } },
        data: { session, listen(handler) { receive = handler; return () => {}; } } };
    const cleanup = setupV2(context, {}, async (_, update) => updates.push(update), {
        setInterval(cb) { tick = cb; return {}; }, clearInterval() {},
    });
    const drain = () => new Promise(resolve => setImmediate(resolve));
    const sample = async () => { tick(); await drain(); };
    const emit = async (type, data) => { receive({ details: { type, data } }); await drain(); };
    await drain();
    assert.equal(updates.at(-1).is_subagent, undefined);
    assert.equal(updates.at(-1).permission_only, true);
    forms = [{ id: "f1", fields: ["private"] }];
    await sample();
    assert.equal(updates.at(-1).permission_only, undefined,
        "a newly cached form changes a permission-only wait immediately, without a new status or heartbeat");
    permissions = undefined;
    forms = [];
    await sample();
    assert.equal(updates.at(-1).permission_only, true, "clearing forms retains unavailable permissions");
    forms = undefined;
    await emit("form.created", { form: { sessionID: id, id: "f2", fields: ["private"] } });
    await sample();
    assert.equal(updates.at(-1).permission_only, undefined, "event-supplied forms survive incomplete snapshots");
    await emit("permission.replied", { sessionID: id, requestID: "p1" });
    assert.equal(updates.at(-1).permission_only, undefined, "a remaining form keeps priority");
    await emit("form.cancelled", { sessionID: id, formID: "f2" });
    assert.equal(updates.at(-1).status, "waiting");
    assert.equal(updates.at(-1).permission_only, true);
    permissions = [];
    await sample();
    assert.equal(updates.at(-1).status, "working");
    assert.equal(updates.at(-1).permission_only, undefined);
    for (const missing of ["", id, undefined]) {
        root = missing;
        await sample();
        assert.ok(updates.every(update => update.is_subagent === undefined));
    }
    info = { parentID: "private-parent", title: "Child" };
    await sample();
    assert.equal(updates.at(-1).is_subagent, true, "explicit parent metadata works even when root lookup is incomplete");
    info = undefined;
    root = id;
    await emit("session.execution.succeeded", { sessionID: id });
    assert.equal(updates.at(-1).is_subagent, true);
    assert.equal(updates.at(-1).status, "completed");
    assert.ok(!JSON.stringify(updates).includes("private"));
    cleanup();
    const direct = [];
    root = "private-root";
    const stop = setupV2(context, {}, async (_, update) => direct.push(update), {
        setInterval() { return {}; }, clearInterval() {},
    });
    await drain();
    assert.ok(direct.length > 0 && direct.every(update => update.is_subagent === true),
        "first attaching directly to a child marks it before any state is published");
    assert.ok(!JSON.stringify(direct).includes("private-root"));
    stop();
}
// A slow helper must receive each tracked session's final state, including
// when server shutdown follows a burst of waiting and completion events.
{
    const updates = [];
    let unblock;
    const gate = new Promise(resolve => { unblock = resolve; });
    const plugin = await setupV1({ directory: "/test" }, {}, async (_config, update) => {
        await gate;
        updates.push(update);
    });
    const send = (type, properties) => plugin.event({ event: { type, properties } });
    const ids = Array.from({ length: 80 }, (_, i) => "chat-" + i);
    for (const id of ids) await send("session.created", { info: { id } });
    for (const sessionID of ids) {
        await send("permission.asked", { sessionID, id: "p" });
        await send("permission.replied", { sessionID, requestID: "p" });
        await send("session.idle", { sessionID });
    }
    plugin.dispose();
    unblock();
    await new Promise(resolve => setImmediate(resolve));
    for (const id of ids) {
        assert.deepEqual(updates.filter(x => x.session_id === id).map(x => x.status),
            ["opened", "waiting", "working", "idle", "ended"]);
    }
}
console.log("OpenCode native input and completion monitoring passed.");
