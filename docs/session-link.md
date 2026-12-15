# Continue a local conversation

The Mac app can run by itself. It can also open a local conversation selected in [Nexting](https://github.com/Nexting-ai/nexting). Both use the same native Codex or Claude Code session ID. A tool connection number can be shared by several conversations.

## In the floating bar

1. Click **Choose agent or session** or the current agent’s name on the floating bar. Click Codex or Claude Code, or its **Choose session** button, to see that client’s local history. The latest 60 eligible sessions can be filtered by title, project or ID. Paste a complete native UUID and press Return to look up an older record.
2. Check the project, timestamp and ID suffix. Hover over the title for the full identity. Click the row to resume and check the ID on the bar. Use **New chat** for a separate conversation. Picking a destination does not start the mic. Press Escape to dismiss the picker without changing the selection.
3. Finish any ongoing work in the original client first. Start the microphone. Speak normally. After a pause, the transcript goes to that agent under its existing login, and the resumed conversation may retain the transcript, replies and tool results. Local shortcuts such as opening the browser run on the Mac without a model round trip. Background noise is filtered locally. Nearby speech can still trigger actions. Say “stop” or click the microphone to end the session.
4. When the mic starts, Codex and Claude Code can use Screen Recording and Accessibility. OpenSkydive opens the relevant macOS settings if access is missing. After allowing access, focus the target app and repeat any blocked command. If macOS requires a restart, reopen OpenSkydive. Screens can include the entire main display. Select **Revoke** to turn off control until the next microphone session. Stop with the microphone button, Stop or Escape. Stop ends the voice process and revokes its grant. It cannot undo a completed input. Refresh the selection after the transcript changes.

The app reads bounded excerpts of local Codex rollouts and Claude project logs on demand. Titles may be abbreviated or missing. It skips duplicate IDs, subagent files and detected busy sessions. A file cannot establish exclusive ownership of a live agent. Avoid sending from two clients at once. The launcher checks the file again before starting the voice process. Codex must confirm the requested idle thread and the isolated tool inventory. Claude Code receives the exact ID via `--resume`; the app checks its session identity before accepting desktop tool calls. There is no fallback to the latest conversation. Other clients can connect with [MCP or ACP](agent.md).

## What runs in real time

[OpenAI's Skydive design](https://openai.com/index/meet-skydive/) sends live desktop video and audio tokens directly to the model. The [Terra system card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive) describes fast probes for safety monitoring. Neither source describes a separate language model for routing user commands.

OpenSkydive uses the agent you selected for general reasoning. The current Codex and Claude Code adapters send text turns after on-device dictation. No second language model or API key is required for routing. Partial speech can interrupt a task or prepare a local action. Only a stable command can trigger local input.

During an authorized control session, the Mac keeps receiving display updates while an action runs. The managed bridge wakes on the first frame, then returns the updated observation with the action receipt when available. It checks the original session, target and single-use frame before input. A cancelled turn cannot use a later turn's feedback. The model sees individual tool results. Continuous video stays on the Mac.

## Local actions

Resume an idle Codex or Claude Code chat, start the microphone and focus the target. No additional API key is needed for these commands.

| What to say | What happens |
|---|---|
| Click label Help | Local OCR must find exactly one matching text region on the main display. |
| Type text Hello | Type into the focused ordinary field, up to 120 UTF-16 units. No Return key. |
| Click the blue square | Require a unique blue square. Red and green also work. |
| Keep clicking the blue square | Follow up to five distinct positions, checking the updated display after each click. |

For repeated moving-target clicks, the first action can start immediately. After each issued click the executor can process fresh frames while it leaves at least 80 ms before starting another click. This covers three 20 ms voice detection blocks plus one block of slack. A late or missed speech signal can still allow another click. The app checks focus and the target again before acting.

The grant is scoped to this voice connection. Local actions use the same foreground checks, exclusive control lock and single-use frames as the desktop bridge. New speech, Escape, manual input or loss of focus can cancel pending actions. Input already issued remains. A sound can interrupt without becoming a command. Nearby speech can also be transcribed, so turn off the microphone in shared environments.

While permission is active, a matching partial transcript can warm the local display stream. Execution waits for stable text. If local control is unavailable or a target is ambiguous, the shortcut is not retried through the model. Other natural-language requests, including multi-step edits, are sent to the selected agent and may share the main display via its voice session tools. The next agent request can carry up to five local results from the past 45 seconds, once. Verified checkbox changes include spoken target names and before/after states. Other input counts are marked unverified. This history contains no typed payload or screenshot and never authorizes another action. Stopping, revoking access or switching sessions clears it. Use the original agent to check the document before relying on a change.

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

点浮窗的「选 Agent 或会话」或当前 Agent 名称。要开新对话，点对应的「新会话」。要接续聊天，点 Codex 或 Claude Code 旁的「选会话」，核对项目、时间和编号后点整行。按 Esc 可退出并保留原选择。选会话不会开麦。开麦直接说话，停顿后自动发送。附近清晰的人声也可能触发操作，说「停止」或点麦克风结束。开麦后，Codex 或 Claude Code 及其模型可按需查看整个主屏、在前台应用点击和输入。缺少系统权限时会打开相应设置，生效后自动继续。切回目标应用后，请重说被拦截的指令。若系统提示重启，请重新打开应用。点「撤销」后仍可聊天，重新开麦才会恢复电脑操作。普通 MCP 连接编号不能代表某一条聊天。原会话发生变化时，先刷新再选。不要在两端同时向同一会话发言。独立模式和其他客户端的入口见[接入指南](agent.md)。

## 本机快操作

恢复空闲的 Claude Code 或 Codex 聊天，开麦后允许本次控制。说「点击文字帮助」会查找主屏上唯一匹配的文字。说「输入文字你好」会在已聚焦的普通输入框打字，不按回车。也支持「点击蓝色方块」和「连续点击蓝色方块」，可换成红色或绿色。连续点击最多跟随五个不同位置。没有唯一目标时停止，不猜位置。

识别中间结果只用于提前准备画面。文字定稿后才执行。再次开口、手动接管、焦点变化或撤销权限可停止剩余操作，已输入的内容会保留。旁人的清晰说话声也可能触发指令。短命令在本机处理，下一次发给同一 Agent 的请求只附上最近一次本机操作的简短状态，不附输入内容或截图。普通自然语言和复杂修改仍交给原 Agent，授权后可经工具共享主屏。关麦清除未发送状态。

[Independent benchmark and sample evidence](https://github.com/Nexting-ai/open-skydive-bench)
