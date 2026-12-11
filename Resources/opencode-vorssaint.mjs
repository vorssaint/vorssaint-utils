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

// The v1 Desktop launches this bundled server with its client marker. This
// identifies the host only. The native helper checks its actual ancestry, and
// opening a Desktop conversation still requires a matching native session ID.
export function serverSource(runtime = process) {
  if (runtime.platform !== "darwin" || runtime.env.OPENCODE_CLIENT !== "desktop"
      || !runtime.execPath.endsWith(".app/Contents/MacOS/opencode-cli")) return {};
  // The installed Desktop starts "opencode-cli --print-logs --log-level WARN
  // serve ...". A nested CLI can inherit the marker. Check the command before
  // any positionals, and never serialize arguments, credentials or endpoints.
  let i = 2;
  while (runtime.argv[i] === "--print-logs" || runtime.argv[i] === "--log-level") {
    i += runtime.argv[i] === "--log-level" ? 2 : 1;
  }
  return runtime.argv[i] === "serve" ? { source_app: "ai.opencode.desktop" } : {};
}

function relay(configuration, source, invoke = runHelper) {
  const pending = new Map();
  const sessions = new Map();
  const interrupted = new Set();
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
    // Both native idle events and TUI heartbeats can follow session.error.
    // "opened" keeps the chat visible without completing the failed turn.
    const activity = interrupted.has(sessionID) && status !== "ended" ? "opened" : status ?? prior?.status ?? "opened";
    const update = { hook_event_name: "SessionMonitor", session_id: sessionID,
      status: activity, cwd: bounded(directory, 4096) ?? prior?.cwd ?? "",
      title: bounded(title, 256) ?? prior?.title, detail: "", ...source };
    if (status === "ended") { sessions.delete(sessionID); pending.delete(sessionID); interrupted.delete(sessionID); }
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
  function snapshot(id, directory, status, permissions, questions) {
    if (!sessions.has(id) || disposed) return;
    const requests = new Set();
    for (const list of [permissions, questions]) {
      for (const item of list) {
        if (requests.size >= 32) break;
        if (bounded(item.id, 256)) requests.add(item.id);
      }
    }
    if (requests.size) pending.set(id, requests);
    else pending.delete(id);
    // The TUI keeps explicit idle events. A missing status is also possible
    // during the initial, partially loaded state. Do not invent a completion.
    if (requests.size) monitor(id, "waiting", directory);
    else if (["busy", "retry"].includes(status?.type)) monitor(id, "working", directory);
    else if (status?.type === "idle") monitor(id, "idle", directory);
    else if (sessions.get(id)?.status === "opened") monitor(id, "opened", directory);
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
    } else if (type === "session.error" || type === "session.cancelled") {
      pending.delete(sessionID);
      monitor(sessionID, "opened", directory);
      if (sessions.has(sessionID)) interrupted.add(sessionID);
    } else if (type === "session.deleted") {
      monitor(sessionID, "ended", directory);
    } else if (type === "session.idle" || (type === "session.status" && properties.status?.type === "idle")) {
      pending.delete(sessionID);
      monitor(sessionID, "idle", directory);
    } else if (type === "session.status" && ["busy", "retry"].includes(properties.status?.type)) {
      if (interrupted.delete(sessionID)) pending.delete(sessionID);
      monitor(sessionID, pending.has(sessionID) ? "waiting" : "working", directory);
    }
  }
  return { event, monitor, reconcile, snapshot, heartbeat() {
    for (const [id, value] of sessions) monitor(id, value.status, value.cwd, value.title);
  }, dispose() {
    if (disposed) return;
    for (const [id, value] of sessions) monitor(id, "ended", value.cwd);
    disposed = true;
    pending.clear();
  } };
}

function v1Properties(event) {
  const properties = event.properties;
  if (["session.deleted", "session.created", "session.updated"].includes(event.type)) {
    return { sessionID: properties?.info?.id ?? properties?.sessionID, title: properties?.info?.title };
  }
  return properties;
}

export async function setupV1(context, configuration, invoke, runtime = process) {
  const bridge = relay(configuration, serverSource(runtime), invoke);
  return {
    async event({ event }) {
      if (event.type === "server.instance.disposed") { bridge.dispose(); return; }
      bridge.event(event.type, v1Properties(event), context.directory);
    },
    dispose: () => bridge.dispose(),
  };
}

// v1.3.x exposes route.current and named bus subscriptions in the interactive
// TUI, including a TUI attached to a remote server. Never read prompt content.
export async function setupV1TUI(api, configuration, invoke, timers = globalThis) {
  const bridge = relay(configuration, { process_id: process.pid }, invoke);
  let visible;
  let sampled = false;
  function reconcile({ heartbeat = false, sample = true } = {}) {
    const route = api.route.current;
    const id = route.name === "session" ? route.params?.sessionID : undefined;
    const cwd = api.state.path.directory;
    if (id !== visible) {
      visible = id;
      sampled = false;
      bridge.reconcile(id ? [id] : [], cwd, id);
    }
    if (sample && id && api.state.ready && (!sampled || heartbeat)) {
      const session = api.state.session;
      bridge.snapshot(id, cwd, session.status(id), session.permission(id), session.question(id));
      sampled = true;
    }
    return cwd;
  }
  reconcile();
  const subscriptions = ["session.created", "session.updated", "session.deleted", "session.error", "session.idle", "session.status",
    "permission.asked", "permission.replied", "question.asked", "question.replied", "question.rejected"]
    .map(type => api.event.on(type, event => {
      // On bootstrap the cached status can already be idle when this queued
      // error arrives. Record the failure before sampling that status.
      const cwd = reconcile({ sample: type !== "session.error" });
      const properties = v1Properties(event);
      if (visible && properties?.sessionID === visible) bridge.event(type, properties, cwd);
    }));
  // v1 has no route-change callback. A route switch may be entirely local.
  let ticks = 0;
  const timer = timers.setInterval(() => reconcile({ heartbeat: ++ticks % 15 === 0 }), 1_000);
  timer.unref?.();
  api.lifecycle.onDispose(() => { timers.clearInterval(timer); for (const stop of subscriptions) stop(); bridge.dispose(); });
}

export function setupV2(context, configuration, invoke) {
  const bridge = relay(configuration, { process_id: process.pid }, invoke);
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
      return;
    }
    bridge.event(event.type, properties, location?.directory ?? "", location);
  });
  return () => { clearInterval(heartbeat); stop(); bridge.dispose(); };
}
