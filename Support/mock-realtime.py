"""Loopback-only Realtime fixture for synthetic Swift tests. No model or media storage."""

import base64
import hashlib
import json
import struct
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


class MockRealtime(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass  # Don't print request paths, headers or payloads.

    def do_GET(self):
        self.close_connection = True
        url = urlsplit(self.path)
        key = self.headers.get("Sec-WebSocket-Key")
        if (self.headers.get("Authorization") or not key
                or self.headers.get("Upgrade", "").lower() != "websocket"
                or url.path != "/v1/realtime" or url.query not in ("model=mock", "model=mock-session")):
            self.send_error(400)
            return
        digest = hashlib.sha1((key + GUID).encode("ascii")).digest()
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", base64.b64encode(digest).decode("ascii"))
        self.end_headers()
        self.connection.settimeout(10)
        self.turn = 0
        self.seen = []
        self.conversation = url.query == "model=mock-session"
        self.turns = set()
        self.last_text = ""
        self.last_image = ""
        self.cancelled = False
        try:
            self.event("session.created")
            while True:
                head, size = self.read(2)
                if not head & 0x80 or not size & 0x80:
                    return  # Synthetic tests only send small, masked, unfragmented frames.
                n = size & 127
                if n == 126:
                    n = struct.unpack("!H", self.read(2))[0]
                elif n == 127:
                    n = struct.unpack("!Q", self.read(8))[0]
                if n > 65535:
                    return
                mask = self.read(4)
                data = bytes(ch ^ mask[i % 4] for i, ch in enumerate(self.read(n)))
                op = head & 15
                if op == 8:
                    self.write(8, data)
                    return
                if op == 9:
                    self.write(10, data)
                elif op == 1:
                    self.handle_event(json.loads(data))
        except (OSError, EOFError, ValueError, KeyError, TypeError):
            return

    def read(self, n):
        data = self.rfile.read(n)
        if len(data) != n:
            raise EOFError
        return data

    def write(self, op, data):
        n = len(data)
        size = bytes([n]) if n < 126 else b"\x7e" + struct.pack("!H", n)
        self.wfile.write(bytes([128 | op]) + size + data)

    def event(self, kind, **payload):
        self.write(1, json.dumps(dict(type=kind, **payload)).encode())

    def handle_event(self, msg):
        kind = msg["type"]
        if kind == "session.update":
            self.event("session.updated", session=msg["session"])
        elif kind == "input_audio_buffer.append":
            self.seen.append("audio")
            if self.conversation and base64.b64decode(msg["audio"], validate=True) != bytes([16]) * 2880:
                raise ValueError("Unexpected synthetic audio")
            self.event("input_audio_buffer.speech_started", item_id="a1")
            self.event("input_audio_buffer.committed", item_id="a1")
        elif kind == "input_audio_buffer.clear":
            if self.conversation:
                self.seen.append("clear")
            else:
                self.seen.clear()
            self.event("input_audio_buffer.cleared")
        elif kind == "conversation.item.create":
            content = msg["item"]["content"][0]
            self.seen.append(content["type"])
            if content["type"] == "input_image":
                self.last_image = content["image_url"]
            elif content["type"] == "input_text":
                self.last_text = content["text"]
        elif kind == "response.cancel":
            if self.conversation:
                if self.turn != 1 or self.cancelled or msg["response_id"] != "r1":
                    raise ValueError("Wrong response cancelled")
                self.cancelled = True
                # The old response crossed the client's cancel in transit.
                # It must not produce an action or poison the next response.
                self.reply("r1", ['{"action":"type","text":"obsolete"}'])
                self.event("error", error={"code": "response_cancel_not_active",
                                           "event_id": msg["event_id"]})
            else:
                self.event("response.done", response={"id": msg["response_id"], "status": "cancelled"})
        elif kind == "response.create":
            if self.conversation:
                self.conversation_reply(msg["response"]["metadata"])
                self.seen.clear()
                return
            if self.seen != ["audio", "input_image", "input_text"]:
                self.event("error", error={"code": "order_mismatch"})
                return
            self.seen.clear()
            self.turn += 1
            rid = f"r{self.turn}"
            self.event("response.created", response={"id": rid, "metadata": msg["response"]["metadata"]})
            self.reply(rid, ['{"action":"done",', '"text":"ok"}'])

    def reply(self, rid, parts):
        for piece in parts:
            self.event("response.output_text.delta", response_id=rid, delta=piece)
        item = {"type": "message", "role": "assistant", "status": "completed",
                "content": [{"type": "output_text", "text": "".join(parts)}]}
        self.event("response.done", response={"id": rid, "status": "completed", "output": [item]})

    def conversation_reply(self, metadata):
        token = metadata["turn"]
        if not token or token in self.turns:
            raise ValueError("Missing or repeated turn token")
        self.turns.add(token)
        self.turn += 1
        rid = f"r{self.turn}"
        self.event("response.created", response={"id": rid, "metadata": metadata})
        if (self.turn == 1 and self.seen == ["input_image", "audio"]
                and self.last_image == "data:image/jpeg;base64,AQ=="):
            self.event("response.output_text.delta", response_id=rid, delta="partial")
            # Wait until the client supersedes this voice turn with text.
        elif (self.turn == 2 and self.cancelled and self.seen == ["clear", "input_text"]
              and self.last_text == "replace"):
            self.reply(rid, ['{"action":"click",', '"x":0.5,"y":0.5}'])
        elif (self.turn == 3 and sorted(self.seen) == ["input_image", "input_text"]
              and self.last_image == "data:image/jpeg;base64,Ag=="
              and self.last_text and self.last_text != "replace"):
            self.reply(rid, ['{"action":"done","text":"feedback-ok"}'])
        else:
            raise ValueError("Conversation order or action feedback mismatch")


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), MockRealtime) as server:
        print(server.server_port, flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
