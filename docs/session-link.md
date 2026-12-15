# Continue a local conversation

The Mac app can run by itself. It can also open a local conversation selected in [Nexting](https://github.com/Nexting-ai/nexting). Both use the same native Codex or Claude Code session ID. A tool connection number can be shared by several conversations.

## In the floating bar

1. Click **Choose agent or session** or the current agent’s name on the floating bar. Click Codex or Claude Code, or its **Choose session** button, to see that client’s local history. The latest 60 eligible sessions can be filtered by title, project or ID. Paste a complete native UUID and press Return to look up an older record.
2. Check the project, timestamp and ID suffix. Hover over the title for the full identity. Click the row to resume and check the ID on the bar. Use **New chat** for a separate conversation. Picking a destination does not start the mic. Press Escape to dismiss the picker without changing the selection.
3. Finish any ongoing work in the original client first. Start the microphone. Speak normally. After a pause, the transcript goes to that agent under its existing login, and the resumed conversation may retain the transcript, replies and tool results. Local shortcuts such as opening the browser run on the Mac without a model round trip. Background noise is filtered locally. Nearby speech can still trigger actions. Say “stop” or click the microphone to end the session.
4. Grant screen and input access separately when needed. Screens can include the entire main display. Stop with the microphone button, Stop or Escape. Stop ends the voice process and revokes its grant. It cannot undo a completed input. Refresh the selection after the transcript changes.

The app reads bounded excerpts of local Codex rollouts and Claude project logs on demand. Titles may be abbreviated or missing. It skips duplicate IDs, subagent files and detected busy sessions. A file cannot establish exclusive ownership of a live agent. Avoid sending from two clients at once. The launcher checks the file again before starting the voice process. Codex must confirm the requested idle thread and the isolated tool inventory. Claude Code receives the exact ID via `--resume`; the app checks its session identity before accepting desktop tool calls. There is no fallback to the latest conversation. Other clients can connect with [MCP or ACP](agent.md).

## Nexting host integration

A local macOS launcher can pass the [selected Nexting session row](https://github.com/Nexting-ai/nexting/blob/8724a6f9f/apps/web/src/session-identity.ts) to an OpenSkydive process. Use a trusted local device ID from the host separately. Pass each argument directly, without shell interpolation.

```js
import { spawn } from 'node:child_process'

export function selectForVoice(executable, localDeviceId, row) {
  const { engine, sourceDeviceId, sessionId } = row
  return spawn(executable, [
    '--nexting-session', localDeviceId,
    JSON.stringify({ engine, sourceDeviceId, sessionId })
  ], { shell: false, stdio: 'ignore' })
}
```

Use the binary inside the app bundle. The accepted engine values are `cc` and `codex`. A source mismatch, unsupported engine or malformed UUID exits with code 64. This local hint opens the picker filtered to one ID. It grants no authority, starts no recording and sends no prompt. The host must enforce account and device authorization before launching. Never expose this as a remote shell command. The standard Nexting clients do not yet include a launch button.

## 本机接续

点浮窗的「选 Agent 或会话」或当前 Agent 名称。要开新对话，点对应的「新会话」。要接续聊天，点 Codex 或 Claude Code 旁的「选会话」，核对项目、时间和编号后点整行。按 Esc 可退出并保留原选择。选会话不会开麦。开麦直接说话，停顿后自动发送。附近清晰的人声也可能触发操作，说「停止」或点麦克风结束。屏幕和键鼠需要另行授权。普通 MCP 连接编号不能代表某一条聊天。原会话发生变化时，先刷新再选。不要在两端同时向同一会话发言。独立模式和其他客户端的入口见[接入指南](agent.md)。

[Independent benchmark and sample evidence](https://github.com/Nexting-ai/open-skydive-bench)
