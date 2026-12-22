"""Run a local OpenSkydive MCP round trip against an in-memory note."""

import json
import os
import select
import subprocess
import sys
import tempfile
from pathlib import Path


def demo(server):
    # One outstanding request, no voice or media notifications negotiated.
    def send(method, params, request_id=None):
        message = {"jsonrpc": "2.0", "method": method, "params": params}
        if request_id is not None:
            message["id"] = request_id
        server.stdin.write(json.dumps(message).encode() + b"\n")
        if request_id is None:
            return
        if not select.select([server.stdout], [], [], 15)[0]:
            raise TimeoutError(method)
        line = server.stdout.readline()
        if not line:
            raise RuntimeError("OpenSkydive closed its output")
        reply = json.loads(line)
        if reply.get("id") != request_id or "error" in reply:
            raise RuntimeError(reply)
        return reply["result"]

    version = "2025-11-25"
    info = send(
        "initialize",
        {
            "protocolVersion": version,
            "capabilities": {},
            "clientInfo": {"name": "note-demo", "version": "1"},
        },
        1,
    )
    if info["protocolVersion"] != version or "tools" not in info["capabilities"]:
        raise RuntimeError("MCP tools unavailable")
    send("notifications/initialized", {})
    tools = {t["name"] for t in send("tools/list", {}, 2)["tools"]}

    for number, (name, expected) in enumerate(
        [
            ("opensky_status", "idle"),
            ("opensky_demo", "Offline note verified: Sky42"),
            ("opensky_stop", "stopped"),
        ],
        start=3,
    ):
        if name not in tools:
            raise RuntimeError(f"Missing tool {name}")
        result = send("tools/call", {"name": name, "arguments": {}}, number)
        if result.get("isError") or not result["content"][0]["text"].startswith(
            expected
        ):
            raise RuntimeError(result)
        print(name, result["content"][0]["text"])


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 examples/mcp_demo.py /path/to/OpenSkydive")
    binary = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home, TMPDIR=home + "/")
        with subprocess.Popen(
            [binary, "--mcp"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            bufsize=0,
            env=env,
        ) as process:
            try:
                demo(process)
                process.stdin.close()
                if process.wait(timeout=5):
                    raise RuntimeError("OpenSkydive exited with an error")
            finally:
                if process.poll() is None:
                    process.kill()
