# Continue a local conversation

The Mac app can run by itself. It can also open a local conversation selected in [Nexting](https://github.com/Nexting-ai/nexting). Both use the same native Codex or Claude Code session ID. A tool connection number can be shared by several conversations.

## In the floating bar

Click **Choose agent or session** or the agent’s name. For Codex and Claude Code, choose where the next spoken command should go.

- **New chat** starts a temporary conversation when you turn on the mic. It starts without earlier chat messages and ends when you turn off the mic. Codex requests an ephemeral thread. Claude Code uses `--no-session-persistence`. The client still uses your account and quota. The provider may keep its own records.
- **Choose session** opens local history. Filter the latest 60 eligible conversations by title, project or ID, or enter a full UUID to find an older one. Check the project, timestamp and ID suffix. Finish ongoing work in the original client before resuming. The chat may retain transcripts, replies and tool results.

Picking a destination keeps the mic off. Escape dismisses the picker. **Quick actions** starts enabled for both choices. Changes under **Voice** apply the next time you turn on the mic. With on-device dictation on macOS 26 or later, you can add instructions or correct a request while the agent works. [Browser keys](live-agent.md#browser-navigation) and local actions require desktop access.

Start the mic and speak normally. Nearby voices may also trigger actions. The agent can use Screen Recording and Accessibility to see the entire main display and control the active app. OpenSkydive opens the relevant macOS settings if access is missing. If macOS requires a restart, reopen OpenSkydive. Return to the target app and repeat any blocked command.

Select **Revoke** to keep talking without desktop control. Say “stop”, turn off the mic or press Escape to end the session. Stopping cancels remaining work and revokes access. Inputs already sent can remain. If audio stops unexpectedly, [check the selected microphone](live-agent.md#microphone-changes).

The app reads bounded excerpts of local Codex rollouts and Claude project logs on demand. Titles may be abbreviated or missing. It skips duplicate IDs, subagent files and detected busy sessions. A file cannot establish exclusive ownership of a live agent. Avoid sending from two clients at once. The launcher checks the file again before starting the voice process. Codex must confirm the requested idle thread and the isolated tool inventory. To resume, Claude Code receives the exact ID via `--resume`. For a new chat with Quick actions, the app binds to the UUID returned by Claude Code at initialization. It checks the session identity before accepting desktop tool calls. There is no fallback to the latest conversation. Other clients can connect with [MCP or ACP](agent.md).

## What runs in real time

[OpenAI's Skydive design](https://openai.com/index/meet-skydive/) sends live desktop video and audio tokens directly to the model. The [Terra system card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive) describes fast probes for safety monitoring. Neither source describes a separate language model for routing user commands.

OpenSkydive uses the agent you selected for general reasoning. The current Codex and Claude Code adapters send text turns after on-device dictation. No second language model or API key is required for routing. Partial speech can interrupt a task or prepare a local action. Only a stable command can trigger local input.

During an authorized control session, the Mac keeps receiving display updates while an action runs. The managed bridge wakes on the first frame, then returns the updated observation with the action receipt when available. It checks the original session, target and single-use frame before input. A cancelled turn cannot use a later turn's feedback. The model sees individual tool results. Continuous video stays on the Mac.

## Local actions

Choose a temporary chat with Quick actions or resume an idle Codex or Claude Code chat. Start the microphone and focus the target. No additional API key is needed for these commands.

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

点浮窗的「选 Agent 或会话」或当前 Agent 名称，在 Codex 或 Claude Code 旁选择入口。

- **新会话** 会在开麦时新建临时聊天，不带之前的聊天内容，关麦后结束。仍使用客户端账号和额度，服务提供方可能保留记录。
- **选会话** 读取本机聊天列表。核对项目、时间和编号，等原客户端空闲后再接续。语音文字、回复和工具结果可能留在原会话里。不要同时从两端发送指令。

选择会话不会开麦。两种方式默认都开启快速操作，在「语音」中修改后，下次开麦生效。在 macOS 26 或更高版本使用本机听写时，Agent 工作中也能接收补充指令。

开麦后，Agent 及其模型可按需查看整个主屏、操作前台应用。缺少系统权限时会打开相应设置。若系统提示重启，请重新打开应用。回到目标应用后，重说被拦截的指令。点「撤销」后仍可聊天，重新开麦才会恢复电脑操作。说「停止」、点麦克风或按 Esc 可以结束。

开启回声消除时，音频配置有时会更新。只要实际麦克风没变、权限和格式有效且仍能正常收音，听写就会继续。开始送入语音前，可以在同一设备上重连一次。若设备无法确认、权限被撤销或收音过程中确实中断，先在「语音」中检查麦克风，核对已经执行的操作，再重新开麦。

## 浏览器操作

在 Chrome、Safari、Edge、Brave 或 Firefox 打开 2048，点一下棋盘，说「玩一下这个游戏，连续走六步，尽量合并数字」。有输入权限时，Agent 可以一次规划最多六个方向键，和点击、打字共用六步额度。Mac 每步检查窗口、页面和焦点，等待新画面。需要按局面重新判断时，可以只走一步。按键已发出并不保证棋盘有变化。

想直接指定按键，可以说「按左方向键」「按方向键左、下、右」或「向下翻页」。快速操作开启时，这些明确的指令由本机执行，方向之间要分开说。

翻页、查找和聚焦地址栏需分别执行。回车只能确认刚在同一地址栏输入并核验过的 HTTPS 网址。焦点在输入框中时，先切回网页再用方向键。浏览器未提供足够的辅助功能信息时会停止。改口、手动接管或切换窗口也会中断后续操作。

## 本机快操作

在快速操作开启时使用临时聊天，或接续空闲的 Claude Code 或 Codex 会话。开麦后把焦点放在目标应用。说「点击文字帮助」会查找主屏上唯一匹配的文字。说「输入文字你好」会在已聚焦的普通输入框打字，不按回车。也支持「点击蓝色方块」和「连续点击蓝色方块」，可换成红色或绿色。连续点击最多跟随五个不同位置。没有唯一目标时停止，不猜位置。

识别中间结果只用于提前准备画面。文字定稿后才执行。再次开口、手动接管、焦点变化或撤销权限可停止剩余操作，已输入的内容会保留。旁人的清晰说话声也可能触发指令。短命令在本机处理，下一次发给同一 Agent 的请求可附上最近 45 秒内最多五条本机操作的状态，不附输入内容或截图。普通自然语言和复杂修改仍交给原 Agent，授权后可经工具共享主屏。关麦清除未发送状态。

[Independent benchmark and sample evidence](https://github.com/Nexting-ai/open-skydive-bench)
