# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""An offline Codex JSON-RPC fixture served over an actual Unix WebSocket."""

import base64
import hashlib
import json
from pathlib import Path
import socket
import struct
import sys


def upgrade(stream):
    assert stream.readline(256) == b"GET /rpc HTTP/1.1\r\n"
    headers = {}
    for _ in range(32):
        line = stream.readline(2048)
        if line == b"\r\n":
            break
        key, value = line.decode("ascii").split(":", 1)
        headers[key.lower()] = value.strip()
    assert headers["host"] == "localhost" and headers["upgrade"].lower() == "websocket"
    assert "upgrade" in headers["connection"].lower() and headers["sec-websocket-version"] == "13"
    nonce = headers["sec-websocket-key"]
    assert len(base64.b64decode(nonce, validate=True)) == 16
    digest = hashlib.sha1((nonce + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
    stream.write(b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                 b"Sec-WebSocket-Accept: " + base64.b64encode(digest) + b"\r\n\r\n")
    stream.flush()


def receive(stream):
    first, size = struct.unpack("BB", stream.read(2))
    assert first == 0x81 and size & 0x80, "expected a masked JSON text message"
    size &= 0x7f
    if size == 126:
        size, = struct.unpack("!H", stream.read(2))
    elif size == 127:
        size, = struct.unpack("!Q", stream.read(8))
    assert size <= 1024 * 1024
    mask = stream.read(4)
    payload = stream.read(size)
    assert len(payload) == size
    return json.loads(bytes(value ^ mask[index % 4] for index, value in enumerate(payload)))


def send(stream, packet):
    payload = json.dumps(packet).encode()
    size = len(payload)
    header = bytes([0x81, size]) if size < 126 else bytes([0x81, 126]) + struct.pack("!H", size)
    stream.write(header + payload)
    stream.flush()


def question(identifier, title, other=True, options=None):
    return {"id": identifier, "header": "Choice", "question": title, "isSecret": False,
            "isOther": other, "options": options}


def prompt(identifier, thread, questions):
    return {"id": identifier, "method": "item/tool/requestUserInput",
            "params": {"threadId": thread, "questions": questions}}


def run(stream, directory):
    def request(method):
        packet = receive(stream)
        assert packet["method"] == method, packet
        with (directory / "requests").open("a") as log:
            print(json.dumps(packet), file=log)
        return packet

    def notify(method, thread, **fields):
        send(stream, {"method": method, "params": {"threadId": thread, **fields}})

    upgrade(stream)
    (directory / "upgraded").touch()
    init = request("initialize")
    send(stream, {"id": init["id"], "result": {"userAgent": "fixture"}})
    request("initialized")
    loaded = request("thread/loaded/list")
    sources = {
        "guardian-by-source": {"subAgent": {"other": "guardian"}},
        "guardian-by-classification": "unknown",
        "thread-1": "cli",
        "thread-2": {"subAgent": {"thread_spawn": {"parent_thread_id": "thread-1", "depth": 1}}},
    }
    send(stream, {"id": loaded["id"], "result": {"data": list(sources), "nextCursor": None}})
    for _ in sources:
        read = request("thread/read")
        thread = read["params"]["threadId"]
        assert read["params"] == {"threadId": thread}
        root = thread == "thread-1"
        send(stream, {"id": read["id"], "result": {"thread": {
            "id": thread, "sessionId": "runtime-session", "cwd": "/projects/demo",
            "name": "Main task" if root else "Child task", "source": sources[thread],
            "threadSource": "guardian_review" if thread == "guardian-by-classification" else None,
            "parentThreadId": None if root else "thread-1",
            "status": {"type": "idle"} if root else {"type": "active", "activeFlags": ["waitingOnUserInput"]}
        }}})
    def endpoint(thread, port=None, *, invalid=False, ipv6=False, missing=False, silent=False):
        packet = request("mcpServerStatus/list")
        assert packet["params"] == {"threadId": thread, "serverName": "codex_tui",
                                    "detail": "toolsAndAuthOnly", "limit": 1}
        if silent:
            return
        if missing:
            send(stream, {"id": packet["id"], "error": {"code": -32600, "message": f"thread not found: {thread}"}})
            return
        rows = [] if port is None else [{"name": "codex_tui", "runtimeStatus": "connected",
                                         "httpOrigin": f"http://127.0.0.1:{port}"}]
        if ipv6:
            rows[0]["httpOrigin"] = f"http://[::1]:{port}"
        if invalid:
            rows[0]["httpOrigin"] += "/tools?unexpected"
        send(stream, {"id": packet["id"], "result": {"data": rows, "nextCursor": None}})

    for peer_port in (None, 55555, 54444):
        endpoint("thread-1", 54444)
        check = request("thread/loaded/list")
        send(stream, {"id": check["id"], "result": {"data": [*sources, "another-chat"], "nextCursor": None}})
        endpoint("another-chat", peer_port)
    endpoint("thread-1", 54444, invalid=True)
    endpoint("thread-1", 54444, ipv6=True)
    endpoint("another-chat")
    endpoint("gone", missing=True)
    endpoint("slow", silent=True)
    endpoint("disconnect", silent=True)
    (directory / "disconnect-pending").touch()
    # Keep the link open until the client explicitly disconnects.
    assert not stream.read(1), "read-only client must not send a decision"


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        server.bind(str(folder / "daemon.sock"))
        server.listen(1)
        server.settimeout(10)
        (folder / "listening").touch()
        connection, _ = server.accept()
        with connection, connection.makefile("rwb") as reader:
            connection.settimeout(10)
            run(reader, folder)
