// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { setupV1, setupV2 } from "../Resources/opencode-vorssaint.mjs";

const events = [["session.created", { info: { id: "chat", title: "Demo" } }],
    ["session.status", { status: { type: "busy" } }],
    ["permission.asked", { id: "p", secret: "private" }], ["question.asked", { id: "q", questions: ["private"] }],
    ["permission.replied", { requestID: "p" }], ["question.replied", { requestID: "q" }], ["session.idle", {}]];
for (const version of [1, 2]) {
    const updates = [];
    const invoke = async (_config, event) => { updates.push(event); return { reply: "once" }; };
    let ingest, dispose;
    if (version === 1) {
        const plugin = await setupV1({ directory: "/test" }, {}, invoke);
        ingest = (type, properties) => plugin.event({ event: { type, properties } });
        dispose = plugin.dispose;
    } else {
        const context = { location: { directory: "/test" }, ui: { router: { current: () => ({ sessionID: "chat" }) } },
            data: { session: { family: () => [] }, listen: cb => { ingest = (type, data) => cb({ details: { type, data } }); return () => {}; } } };
        dispose = setupV2(context, {}, invoke);
    }
    for (const [type, extra] of events) await ingest(type, { sessionID: "chat", ...extra });
    dispose();
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(updates.map(x => x.status).slice(-6), ["working", "waiting", "waiting", "working", "idle", "ended"]);
    assert.ok(updates.every(x => x.hook_event_name === "SessionMonitor" && x.session_id === "chat"));
    assert.ok(!JSON.stringify(updates).includes("private"));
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
