// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { attachCopilotBridge } from "../Resources/vorssaint-copilot-extension.mjs";

const updates = [];
let dispatch;
const session = { sessionId: "fixture", on(callback) { dispatch = callback; return () => {}; },
    get rpc() { throw new Error("A monitor cannot acquire a response channel"); } };
const stop = attachCopilotBridge(session, async data => { updates.push(data); return { kind: "approve-once" }; }, "/demo");
for (const [type, data = {}] of [
    ["assistant.turn_start"], ["permission.requested", { requestId: "r", secret: "private" }],
    ["user_input.requested", { requestId: "q", question: "private" }],
    ["permission.completed", { requestId: "r" }], ["user_input.completed", { requestId: "q" }],
    ["session.idle"], ["session.title_changed", { title: "Demo" }]]) dispatch({ type, data });
stop();
await new Promise(resolve => setImmediate(resolve));
assert.deepEqual(updates.map(x => x.status), ["opened", "working", "waiting", "waiting", "working", "idle", "idle", "ended"]);
assert.ok(updates.every(event => event.hook_event_name === "SessionMonitor" && event.session_id === "fixture"));
assert.ok(!JSON.stringify(updates).includes("private"));
console.log("Copilot native input and completion monitoring passed.");
