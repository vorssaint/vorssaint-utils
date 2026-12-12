// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { spawn } from "node:child_process";
import { readFile } from "node:fs/promises";

const requested = new Set(["permission.requested", "user_input.requested", "elicitation.requested"]);
const completed = new Set(["permission.completed", "user_input.completed", "elicitation.completed"]);
const lifecycle = new Set(["session.shutdown", "session.idle", "abort"]);

/** Subscribe as an observer, keeping the native terminal prompt available. */
export function attachCopilotBridge(session, send, cwd = process.cwd()) {
    const pending = new Set();
    let disposed = false;
    let lastStatus = "opened";
    let title;
    let detail = "";
    let sending = false;
    let heartbeat;
    const updates = [];
    const bounded = (value, limit) => typeof value === "string" && !value.includes("\0")
        && Buffer.byteLength(value) <= limit ? value : undefined;
    const flush = async () => {
        if (sending) return;
        sending = true;
        while (updates.length) {
            const event = updates.shift();
            try { await send(event); } catch { /* Observing a session never blocks its CLI. */ }
        }
        sending = false;
    };
    const monitor = (status = lastStatus) => {
        lastStatus = status;
        const update = { hook_event_name: "SessionMonitor", session_id: session.sessionId,
            status, cwd: bounded(cwd, 4096) ?? "", title, detail, process_id: process.pid };
        // Coalesce bursts of status changes while retaining the newest state.
        if (updates.length >= 16) updates.splice(0, updates.length - 1);
        updates.push(update);
        void flush();
    };
    const unsubscribe = session.on((event) => {
        if (disposed) return;
        if (["session.start", "session.resume"].includes(event.type)) { monitor("opened"); return; }
        if (event.type === "session.title_changed") {
            title = bounded(event.data?.title, 256);
            monitor();
            return;
        }
        if (["assistant.turn_start", "user.message", "tool.execution_start"].includes(event.type)) {
            // Tool names are useful status, but arguments, user messages and
            // assistant reasoning are not needed in the monitor.
            detail = event.type === "tool.execution_start" ? bounded(event.data?.toolName, 256) ?? "" : "";
            monitor(pending.size ? "waiting" : "working");
            return;
        }
        if (lifecycle.has(event.type)) {
            pending.clear();
            detail = "";
            monitor(event.type === "session.shutdown" ? "ended" : event.type === "abort" ? "opened" : "idle");
            if (event.type === "session.shutdown") clearInterval(heartbeat);
            return;
        }
        const requestId = event.data?.requestId;
        if (typeof requestId !== "string" || !requestId || requestId.length > 256) return;
        if (requested.has(event.type) && pending.size < 32) {
            pending.add(requestId);
            monitor("waiting");
        } else if (completed.has(event.type) && pending.delete(requestId) && !pending.size) {
            monitor("working");
        }
    });
    monitor();
    heartbeat = setInterval(() => { if (!disposed && lastStatus !== "ended") monitor(); }, 15_000);
    heartbeat.unref?.();
    return () => {
        if (disposed) return;
        disposed = true;
        clearInterval(heartbeat);
        unsubscribe();
        pending.clear();
        monitor("ended");
    };
}

function helperSender(configuration) {
    return (event, signal) => new Promise((resolve) => {
        const encoded = JSON.stringify(event);
        if (Buffer.byteLength(encoded) > 120 * 1024 || signal?.aborted) { resolve({}); return; }
        let output = "";
        let length = 0;
        let done = false;
        const child = spawn(configuration.helper, ["--socket", configuration.socket, "--provider", "copilot",
            "--event", event.hook_event_name], { stdio: ["pipe", "pipe", "ignore"] });
        const abort = () => { child.kill("SIGTERM"); finish({}); };
        const timer = setTimeout(abort, 2_000);
        const finish = (value) => {
            if (done) return;
            done = true;
            clearTimeout(timer);
            signal?.removeEventListener("abort", abort);
            resolve(value);
        };
        signal?.addEventListener("abort", abort, { once: true });
        child.on("error", () => finish({}));
        child.stdin.on("error", abort);
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", (chunk) => {
            length += Buffer.byteLength(chunk);
            if (length > 256 * 1024) { abort(); return; }
            output += chunk;
        });
        child.on("close", (code) => {
            if (code !== 0) { finish({}); return; }
            try { finish(JSON.parse(output)); } catch { finish({}); }
        });
        child.stdin.end(encoded);
    });
}

async function start() {
    const configuration = JSON.parse(await readFile(new URL("./configuration.json", import.meta.url), "utf8"));
    if (configuration.owner !== "vorssaint" || configuration.version !== 1
        || typeof configuration.helper !== "string" || !configuration.helper.startsWith("/")
        || typeof configuration.socket !== "string" || !configuration.socket.startsWith("/")) return;
    let sdk;
    try { sdk = await import("@microsoft/copilot-sdk/extension"); }
    catch { sdk = await import("@github/copilot-sdk/extension"); }
    // Default joinSession permission handling is `no-result`, never approve-all.
    const session = await sdk.joinSession();
    const stop = attachCopilotBridge(session, helperSender(configuration));
    process.once("SIGTERM", stop);
}

// Copilot sets SESSION_ID for extension children. Importing the transport in
// isolated tests does not attach to a user session or load credentials.
if (process.env.SESSION_ID) {
    try { await start(); } catch { /* The native CLI remains usable. */ }
}
