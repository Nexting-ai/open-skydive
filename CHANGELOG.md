# OpenSkydive releases

## 0.9.1

- Show only the paired whole-audio and streaming inference experiment on the same frozen Qwen2.5-Omni-7B checkpoint. [Audit all six traces](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive).
- Replay the model’s correction and its failed stop in the offline Omni demo. The separate safety check remains a regression test.
- Keep integration examples separate from model results. Mac behavior and model weights are unchanged.

## 0.9.0

- Embed voice corrections, changing screen observations and late action receipts into an existing session with the [TypeScript runtime](Runtime/README.md). Try it with Node 22.18+ without desktop access.
- [Connect your own agent](docs/integrate.md) with a working Python MCP client. Verify an offline note and stop the session before granting desktop access.
- Separate Skydive’s visual reaction test, task completion and voice interruption in the [benchmark report](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive).
- Add an independent [Qwen2.5-Omni experiment](research/omni/) with a Python streaming API, an offline correction replay, a virtual keypad and an independent stop detector.
- Direct Realtime can now follow changing click targets in a single session. The optional click-only grant ends at 120 seconds or 480 clicks. The normal six-input grant and external agent permissions stay unchanged.
- Send the newest changed frame while the model is working, interrupt pending input at local speech onset, and correlate each spoken turn before requesting a reply. Sharing at the higher active cadence can increase bandwidth and charges.
- Export an experimental SwiftPM product, AssistantCore. The [headless probe](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Product/direct-realtime) imports it from a separate repository.

## 0.8.7

- Stop pending desktop input when Codex reports an interruption, even after a background action has started. Clear the previous result when an action fails. Distinguish an issued input from a verified state change.
- Keep “取消勾选” together across speech fragments. A standalone “取消” interrupts work immediately and briefly waits for the rest of the phrase before ending dictation. “停止” ends it immediately. Handle one explicit Chinese correction between two indexed names before committing a click.
- Keep questions about commands and ambiguous English “check” requests out of screen sharing. Say “Check the checkbox Daily” to start a new visual task.
- Prepare an idle local connection during eligible partial speech, invalidate it on model changes and send no partial command. Include up to five recent local results in the next agent request so follow-ups have context.

## 0.8.6

- Check or uncheck up to five indexed options in one explicit follow-up. Recheck the control under the pointer even when a different option moves into a previous position.
- Let a managed live agent submit one independent checkbox plan in the background. Keep a single writer, consume the frame at submission and withhold the final answer until verification. Stop remaining inputs on cancellation. Changes already made can remain.

- Keep listening in a resumed Codex or Claude Code chat while a request is running. Quick actions can deliver additions and corrections as finalized text with on-device transcription on macOS 26+. Stop the old desktop channel on voice activity and require a fresh, matching request before any further input.
- Keep partial recognition separate from queued instructions. Verify client receipts, suppress superseded replies and stop on uncertain delivery without replaying a request.

- Let a resumed Codex or Claude Code conversation index checkboxes during a verified action. Exact follow-up voice commands can use those controls for up to 45 seconds after rechecking the window, grant, identity and state.
- Discover local bridge metadata when ready and wake on socket activity. The microphone session keeps one client process. Each authorized desktop request still opens a fresh, revocable channel.

- In Quick actions, let the chosen Codex or Claude Code session select controls in the focused window and request a final checkbox state. Recheck identity and state after layout changes.
- Follow a single distinctive moving icon locally for up to five requested clicks. Stop on a missing, ambiguous or repeated target.

- Include the first authorized main-display image in supported visual commands. Interrupting the command closes the local input channel before waiting for the client to stop.
- Allow up to three independent visible clicks in one managed plan. Recheck the window, focus, target, session and observed feedback before continuing.
- On a large screen change before the first action, Codex can receive one replacement image for the same turn. Claude Code receives subsequent images in tool results.

- Add an optional quick action mode in Voice for managed Codex and Claude Code conversations. Codex checks for low reasoning support before requesting it. Claude Code needs a CLI and model that accept `--effort low`. Turn the option off and reconnect if the client rejects that flag.
- Show Codex percentage rulers outside the image in quick mode. The model chooses the point on the original image. Existing focus, frame and access checks still apply. The option defaults to off at launch.

## 0.8.5

- Identify the current OpenSkydive tool namespace on every Codex connection, including resumed sessions.
- Allow only the registered voice tools through Codex's noninteractive approval policy. OpenSkydive still checks the session owner and desktop access.

## 0.8.4

- Keep the Codex MCP execution host available for tool calls within the restricted voice session. Preserve the read-only sandbox and server allowlist.
- Connect Cursor Agent versions with an ACP server as a new voice conversation.

## 0.8.3

- Wake the active turn on desktop feedback and allow a voice correction to stop repeated clicks.
- Add [optional Codex voice clips and live media for custom agents](docs/live-agent.md). Both are off by default.
- Preserve Dock and floating bar updates. Launch with `--background` to keep the bar hidden until requested.

## 0.8.2

- Return focus to the previous app when the floating microphone still owns it. A switch to another app still blocks input intended for the original window.
- Recognize spoken requests such as “帮我把 Chrome 打开”. A verified Codex or Claude Code control request to open a supported app can also end with a launch receipt, without sharing the desktop.
- Clear old desktop errors on the next instruction and distinguish cancelled voice requests from pending approvals.

## 0.8.1

- Starting the mic in a new or resumed Codex or Claude Code chat enables desktop control with existing macOS permissions. OpenSkydive guides you to any missing settings and checks again automatically.
- The agent and its model can see the full main display and interact with the active app. Use **Revoke** to keep talking without control, or stop the mic to end the session. External MCP and ACP clients still require separate approval.

## 0.8.0

- Select an idle local Codex or Claude Code conversation directly from the floating bar. Enable desktop control for that microphone session to use [local screen actions](docs/session-link.md#local-actions).
- A partial transcript can start a local screen stream. Only a stable command can click a unique label, follow a colored square or type a short line. Voice activity stops pending local input before a new transcript is available.
- Complex requests continue through the original client. A short local status accompanies the next agent turn. The local shortcut never forwards its screenshot or the text it typed.
- This build uses local speech recognition for Agent mode. It does not stream desktop video or speech into the selected agent.

## 0.7.4

This source release brings the floating bar, local conversation picker, continuous speech and localized workspace together on macOS. [Build and run](README.md#quick-start) · [中文使用指南](docs/GUIDE.zh-CN.md)

- **Resume a conversation.** Choose an idle local Codex or Claude Code session, or start a separate voice session. The picker checks the original session ID again when you connect. Avoid using both clients at the same time.
- **Talk directly.** Tap the mic, ask a question or open an app. Pauses send the transcript automatically. Speak again to interrupt, then say “stop” or tap the mic to end. No wake phrase or per-message review is required for continuous Agent speech.
- **Control access.** The local list and app shortcuts work without screen capture. Grant screen and input access separately to the selected agent. Closing the mic revokes its session grant. A resumed conversation can retain transcripts, replies and tool output. The optional [temporary Claude terminal](docs/agent.md#claude-code-的可选终端入口) skips Claude tool prompts. Normal voice sessions use the default permission mode.
- **Connect other clients.** Use the [local MCP bridge or ACP voice setup](docs/agent.md). [Nexting host integration](docs/session-link.md#nexting-host-integration) accepts a local session selection. The host still needs to provide its own launch button.
- **Language support.** The bar and workspace use eight languages, including both Chinese scripts. Some advanced settings and diagnostics remain in Chinese.

### Maintenance map

| Change | Start here | Local check |
| --- | --- | --- |
| Session discovery and identity | [LocalSession.swift](Sources/AssistantCore/LocalSession.swift) | `Support/swift-local test` |
| Microphone filtering and interruption | [ForegroundAudio.swift](Sources/AssistantCore/ForegroundAudio.swift), [Dictation.swift](Sources/OpenSkydive/Dictation.swift), [ContinuousTurns.swift](Sources/AssistantCore/ContinuousTurns.swift) | `Support/check-handsfree` |
| Floating bar and session access | [BarSurface.swift](Sources/OpenSkydive/BarSurface.swift), [VoiceAgent.swift](Sources/OpenSkydive/VoiceAgent.swift) | `Support/check-bar` |
| MCP routing and cancellation | [AgentServer.swift](Sources/OpenSkydive/AgentServer.swift), [AgentSync.swift](Sources/OpenSkydive/AgentSync.swift) | `Support/check-agent` and `Support/check-sync` |

Build the app first. The recorded checks used Swift 6.2 or later and macOS 26 with Mandarin speech resources. The separate [OpenSkydive Bench v0.1.0](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.1.0) contains the product and speech replay suites. The local checks use simulated clients and generated speech. They do not establish performance with live accounts or in a crowded room.

**Known limit.** Filtering uses audio levels and timestamps, without speaker identification. Nearby speech can trigger a command. Very quiet speech can be missed. Use a headset in shared spaces and turn off the mic when leaving.
