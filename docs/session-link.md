# Continue a local conversation

The Mac app can run by itself. It can also open a local conversation selected in [Nexting](https://github.com/Nexting-ai/nexting). Both use the same native Codex or Claude Code session ID. A tool connection number can be shared by several conversations.

## In the floating bar

1. Open **连接 Agent** and choose Codex or Claude Code. The app lists that agent’s local sessions automatically. An existing connection also has a **选会话** shortcut. The latest 60 eligible sessions can be filtered by title, project or ID. Paste a complete native UUID and press Return to look up an older record.
2. Check the project, timestamp and ID suffix. Hover over the title for the full identity. Choose **继续** and check the ID on the bar. Use **新建语音会话** for a separate conversation.
3. Finish any ongoing work in the original client first. Start the microphone. By default, start each command with “Hey Sky” or “小助手”. Choose **语音 → 逐句确认** in shared spaces to review each instruction, including local app launches. A wake phrase cannot verify the speaker. Approved text goes to that agent under its existing login, and the resumed conversation may retain the transcript, replies and tool results. Local shortcuts such as opening the browser run on the Mac without a model round trip.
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

在「连接 Agent」里选 Codex 或 Claude Code，就能看到该客户端的本机记录。已连接时也可点「选会话」。核对项目名、时间和编号后点「继续」。开麦后默认每句先说「小助手」。旁边有人时建议在「语音」页选择「逐句确认」。屏幕和键鼠需要另行授权。普通 MCP 连接编号不能代表某一条聊天。原会话发生变化时，先刷新再选。不要在两端同时向同一会话发言。独立模式和其他客户端的入口见[接入指南](agent.md)。

[Independent benchmark and sample evidence](https://github.com/Nexting-ai/open-skydive-bench)
