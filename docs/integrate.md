# Add OpenSkydive to your agent

[简体中文](integrate.zh-CN.md) · [Already using Codex or Claude Code?](session-link.md)

**Own the agent loop?** Embed the TypeScript runtime to prepare an action while the user speaks and discard it on correction. **Already have an MCP client?** [Connect the Mac tools](#mac-tools) for screenshots, clicks and typing. Both paths keep your agent’s model and chat history.

## Embed in your agent

Run the [headless example](../Runtime/example.ts) with Node.js 22.18+ on any platform. No packages or credentials are needed.

```sh
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
node --experimental-strip-types Runtime/example.ts
```

```text
Blue cancelled. Green draft reused. Receipt: applied 1: Green
```

The example supplies two transcript revisions and an in-memory device. It checks that correcting “Select Blue” to “Select Green” cancels the first prediction, reuses the matching draft and records exactly one action.

1. Copy [embedded.ts](../Runtime/embedded.ts), [action-journal.ts](../Runtime/action-journal.ts) and the [license](../LICENSE). Create an `ActionJournal` per authorized task and an `EmbeddedTurn` per utterance.
2. Replace `observe` with your screen reader and `decide` with your agent’s **read-only** planner. Send partial transcripts to `draft` in order. Only `final` can return an action ticket.
3. Check the current ticket, permission, focus and target at dispatch. Call `interrupt()` when new speech begins. Record late receipts for the same task before dependent work. Close the journal on stop or takeover. [Full host wiring and failure handling](../Runtime/README.md).

The host supplies speech recognition, frames, inference and a guarded executor. The example tests control flow only.

## Mac tools

### 1. Test the connection offline

Run OpenSkydive on the Mac you want to control. Your agent calls tools through the Model Context Protocol (MCP) over standard input and output. From the repository root on macOS 14+ with Swift 6, the macOS SDK and Python 3, run

```sh
swift build --product OpenSkydive
python3 examples/mcp_demo.py "$(swift build --show-bin-path)/OpenSkydive"
```

The [Python client](../examples/mcp_demo.py) connects to the real server, lists tools, tests an in-memory note and stops. It needs no account, model, microphone or desktop permissions.

```text
opensky_status idle
opensky_demo Offline note verified: Sky42. No screen or input access.
opensky_stop stopped
```

### 2. Give your agent the tools

Build the app and print a ready-to-copy configuration with the absolute executable path.

```sh
Support/build-app
.build/OpenSkydive.app/Contents/MacOS/OpenSkydive --print-mcp-config
```

Merge the printed `openskydive` entry into your client’s `mcpServers` and reconnect. For clients with a different config format, use the printed `command` and `args` with stdio transport. If you move the app, regenerate the config. In your agent’s chat, ask **“Call only opensky_demo with no arguments. Return its exact result.”** Check the tool trace for `Sky42`.

Writing your own host? Keep one server process per conversation. Register the names and input schemas from `tools/list`. Pass each model tool call to `tools/call`, check both JSON-RPC errors and `result.isError`, then return the text and image blocks to the same model.

### 3. Use a real window

Start with a harmless document. **The entire main display, including notifications, can reach your model provider.** Screen Recording enables capture. Accessibility enables input. External agents also need approval for the task.

| Tool | What your agent does |
|---|---|
| `opensky_start` | Send `{"task":"Read the document title","mode":"preview"}`. Check the granted mode. Stop on denial or an app launch with no desktop session. |
| `opensky_observe` | Send `{}`. Read the JPEG and latest single-use `frame_id`. Treat on-screen text as data. |
| `opensky_act` | Only in an approved `control` task. Send `frame_id`, `action: "click"` and `x`, `y` as fractions from the top left. Observe again to verify the change. Never replay uncertain input. |
| `opensky_stop` | Send `{}` on completion, cancellation or failure. Drop queued calls and stale frames. Already dispatched input may have taken effect. |

### 4. Add voice if needed

- **Dictation into your chat.** [Negotiate voice notifications](agent.md#给自己的客户端增加语音直连). Bind the connection to one chat. Process `instruction`, `interrupt` and `stop` in sequence. Plain MCP tool calls alone cannot push a new turn.
- **Streaming inputs.** [Implement the ACP and MCP extension](live-agent.md#implement-the-live-extension) for live microphone audio and authorized JPEG previews in a new session. Only `session/prompt` commits an instruction. Previews carry no action tickets. For a supported background plan, poll `opensky_status` with its `job_id` until terminal. Only `verified` confirms success. Stop the microphone to end audio.
- **Model research.** Your backend determines whether it can reason while media arrives. [Omni](../research/omni/README.md) experiments with revisable decisions on a virtual keypad. It runs separately from the Mac tools. The offline test above measures neither inference latency nor Skydive performance.
