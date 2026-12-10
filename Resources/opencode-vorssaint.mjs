// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { spawn } from "node:child_process";

// Send lifecycle metadata directly to the local hook helper.
export function runHelper(configuration, event, signal) {
  return new Promise((resolve) => {
    let child;
    const chunks = [];
    let outputBytes = 0;
    let finished = false;
    const finish = (value = {}) => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      signal?.removeEventListener("abort", abort);
      resolve(value);
    };
    const abort = () => { child?.kill(); finish(); };
    const timer = setTimeout(abort, 2_000);
    timer.unref?.();
    if (signal?.aborted) { finish(); return; }
    let packet;
    try { packet = JSON.stringify(event); } catch { finish(); return; }
    if (Buffer.byteLength(packet) > 120 * 1024) { finish(); return; }
    try {
      child = spawn(configuration.helper, ["--socket", configuration.socket, "--provider", "opencode"], {
        stdio: ["pipe", "pipe", "ignore"], shell: false,
      });
    } catch { finish(); return; }
    signal?.addEventListener("abort", abort, { once: true });
    child.on("error", () => finish());
    child.stdin.on("error", abort);
    child.stdout.on("data", (data) => {
      outputBytes += data.length;
      if (outputBytes > 256 * 1024) { abort(); return; }
      chunks.push(data);
    });
    child.on("close", (code) => {
      if (code !== 0) { finish(); return; }
      try { finish(JSON.parse(Buffer.concat(chunks).toString("utf8"))); } catch { finish(); }
    });
    child.stdin.end(packet);
  });
}

function relay(configuration, version, invoke = runHelper) {
  const pending = new Map();
  const sessions = new Map();
  const updates = new Map();
  const maxSessions = 256;
  const maxQueuedPerSession = 16;
  let sending = false;
  let disposed = false;
  const bounded = (value, limit) => typeof value === "string" && !value.includes("\0")
    && Buffer.byteLength(value) <= limit ? value : undefined;
  async function flush() {
    if (sending) return;
    sending = true;
    while (updates.size) {
      const [id, queue] = updates.entries().next().value;
      const update = queue.shift();
      updates.delete(id);
      if (queue.length) updates.set(id, queue);
      try { await invoke(configuration, update, new AbortController().signal); } catch { /* Metadata is optional. */ }
    }
    sending = false;
  }
  function monitor(sessionID, status, directory, title) {
    if (!bounded(sessionID, 256) || disposed) return;
    const prior = sessions.get(sessionID);
    // Reserve delivery for sessions already observed, even if they all close
    // while the helper is busy. Unknown IDs cannot flood their pending queues.
    if (!prior && !updates.has(sessionID) && updates.size >= maxSessions) return;
    const update = { hook_event_name: "SessionMonitor", session_id: sessionID,
      status: status ?? prior?.status ?? "opened", cwd: bounded(directory, 4096) ?? prior?.cwd ?? "",
      title: bounded(title, 256) ?? prior?.title, detail: "" };
    // Only the V2 TUI process proves this client is still open. A V1 server
    // can serve disconnected/remote clients, so do not advertise its PID.
    if (version === 2) update.process_id = process.pid;
    if (status === "ended") { sessions.delete(sessionID); pending.delete(sessionID); }
    else {
      if (!prior && sessions.size >= maxSessions) return;
      sessions.set(sessionID, update);
    }
    const queue = updates.get(sessionID) ?? [];
    if (queue.at(-1)?.status === update.status) queue.pop();
    if (queue.length >= maxQueuedPerSession) queue.shift();
    queue.push(update);
    updates.set(sessionID, queue);
    void flush();
  }
  function reconcile(sessionIDs, directory, primaryID) {
    const current = new Set(sessionIDs.filter((id) => bounded(id, 256)));
    for (const id of sessions.keys()) if (!current.has(id)) monitor(id, "ended", directory);
    // family() includes stored descendants; do not mistake their history for
    // open sessions. Children enter the list only after their own live event.
    if (current.has(primaryID) && !sessions.has(primaryID)) monitor(primaryID, "opened", directory);
  }
  function event(type, properties, directory) {
    if (disposed || typeof properties?.sessionID !== "string") return;
    const sessionID = properties.sessionID;
    if (["session.created", "session.updated", "session.renamed"].includes(type)) {
      monitor(sessionID, undefined, directory, properties.info?.title ?? properties.title);
    } else if (["permission.asked", "question.asked", "form.created"].includes(type)) {
      const id = bounded(properties.id, 256);
      if (!id || (!pending.has(sessionID) && pending.size >= maxSessions)) return;
      const requests = pending.get(sessionID) ?? new Set();
      if (requests.size >= 32) return;
      requests.add(id);
      pending.set(sessionID, requests);
      monitor(sessionID, "waiting", directory);
    } else if (["permission.replied", "question.replied", "question.rejected", "form.replied", "form.cancelled"].includes(type)) {
      const requests = pending.get(sessionID);
      if (!requests?.delete(properties.requestID ?? properties.formID ?? properties.id)) return;
      if (!requests.size) { pending.delete(sessionID); monitor(sessionID, "working", directory); }
    } else if (type === "session.deleted" || type === "session.cancelled") {
      pending.delete(sessionID);
      monitor(sessionID, type === "session.deleted" ? "ended" : "opened", directory);
    } else if (type === "session.idle" || (type === "session.status" && properties.status?.type === "idle")) {
      pending.delete(sessionID);
      monitor(sessionID, "idle", directory);
    } else if (type === "session.status" && ["busy", "retry"].includes(properties.status?.type)) {
      monitor(sessionID, pending.has(sessionID) ? "waiting" : "working", directory);
    }
  }
  return { event, monitor, reconcile, heartbeat() {
    for (const [id, value] of sessions) monitor(id, value.status, value.cwd, value.title);
  }, dispose() {
    if (disposed) return;
    for (const [id, value] of sessions) monitor(id, "ended", value.cwd);
    disposed = true;
    pending.clear();
  } };
}

export async function setupV1(context, configuration, invoke) {
  const bridge = relay(configuration, 1, invoke);
  return {
    async event({ event }) {
      if (event.type === "server.instance.disposed") { bridge.dispose(); return; }
      const properties = event.properties;
      if (["session.deleted", "session.created", "session.updated"].includes(event.type)) {
        const sessionID = properties?.info?.id ?? properties?.sessionID;
        if (typeof sessionID === "string") bridge.event(event.type, { ...properties, sessionID }, context.directory);
        return;
      }
      bridge.event(event.type, properties, context.directory);
    },
    dispose: () => bridge.dispose(),
  };
}

export function setupV2(context, configuration, invoke) {
  const bridge = relay(configuration, 2, invoke);
  const reconcile = () => {
    const route = context.ui.router.current();
    const ids = route?.sessionID ? [route.sessionID, ...context.data.session.family(route.sessionID)] : [];
    const location = context.location ?? context.data.location.default();
    bridge.reconcile(ids, location?.directory ?? "", route?.sessionID);
    return { route, family: ids };
  };
  reconcile();
  let locationDown = false;
  const heartbeat = setInterval(() => { if (!locationDown) { reconcile(); bridge.heartbeat(); } }, 15_000);
  heartbeat.unref?.();
  const stop = context.data.listen(({ details: event }) => {
    if (event.type === "location.shutdown") { locationDown = true; bridge.reconcile([], ""); return; }
    const properties = event.type === "form.created" ? event.data?.form : event.data;
    const location = event.location ?? context.location ?? context.data.location.default();
    if (locationDown && typeof properties?.sessionID !== "string") return;
    locationDown = false;
    // Bind focus to the TUI displaying the session (including its subagents),
    // not every session served by a possibly shared or remote OpenCode server.
    const { route, family } = reconcile();
    if (properties?.sessionID !== route?.sessionID && !family.includes(properties?.sessionID)) {
      if (["permission.replied", "form.replied", "form.cancelled", "session.deleted"].includes(event.type)
          && typeof properties?.sessionID === "string") {
        bridge.event(event.type, properties, location?.directory ?? "", location);
      }
      return;
    }
    bridge.event(event.type, properties, location?.directory ?? "", location);
  });
  return () => { clearInterval(heartbeat); stop(); bridge.dispose(); };
}
