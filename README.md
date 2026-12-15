# OpenSkydive

**An open-source alternative to OpenAI Skydive for Mac.** Point at a button by name, preview a click, or interrupt a task mid-sentence with your voice or keyboard.

[简体中文](README.zh-CN.md) · [Quick start](#quick-start) · [Compare with Skydive](#openskydive-vs-openai-skydive) · [Vision models](#connect-a-vision-model) · [FAQ](#faq) · [Nexting](#remote-agent-control-with-nexting)

OpenSkydive 是一个可以随时改口的 Mac 桌面助手，也是 OpenAI Skydive 的开源替代方案。[阅读中文指南 →](README.zh-CN.md)

<p align="center">
  <img src="docs/practice-demo.gif" width="42%" alt="A 15-second demo on the virtual desktop. A new command interrupts typing and switches on Focus.">
  <img src="docs/live.png" width="42%" alt="Live mode opens with local commands selected and real clicks and typing disabled.">
</p>

<p align="center"><em>Left: the built-in practice desktop. Right: Live mode before you grant screen access.</em></p>

## Why OpenSkydive?

- **Find a control without clicking it.** Apple Vision reads Chinese and English labels on your main display. A local command can highlight a unique match without calling a model.
- **Change your mind mid-task.** In Live mode, a new instruction cancels pending work. A late model reply cannot take over the new task.
- **Choose what leaves your Mac.** Use local commands offline or connect a compatible vision model. You approve each screenshot separately from each real click or text entry.

OpenSkydive is an independent, [MIT-licensed](LICENSE) Swift and SwiftUI prototype. The interface is in Simplified Chinese. The examples below include the exact labels and commands you can use.

## Quick start

You'll need macOS 14 or later, a Swift 6 toolchain and the macOS SDK. There are no third-party Swift packages. The first demo needs no API key, screen recording access or Accessibility permission.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

The script builds an ad hoc signed app in `.build/`. Launch the app bundle to use the microphone.

**Try interrupting it.** In the default Practice tab (实时演练), click **写长便签** to start a long note. While the words are appearing, click **点击专注**. The note stops mid-sentence and the blue pointer moves to the virtual Focus switch. Your Mac's Focus setting stays unchanged. Click **重置** to reset the demo. You can also type `type Hello from my Mac`, `point to todo` or `click focus` in Practice.

## OpenSkydive vs OpenAI Skydive

| | OpenSkydive 0.2.0 | OpenAI Skydive |
| --- | --- | --- |
| Getting started | Build this Mac app from source. Local commands require no ChatGPT account or API key. | Open Skydive in the ChatGPT desktop app for Mac with an eligible account. |
| Screen context | Local text recognition or one approved JPEG per model request. | A live desktop video feed gives the model continuous context. |
| Taking action | Preview by default. Enable real input for the session and approve each click or short text entry. | Users can interrupt actions. Skydive pauses for review before certain actions. |

The OpenAI column follows its [product announcement](https://openai.com/index/meet-skydive/) and [Mac setup guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac). OpenSkydive has its own implementation and does not open or control a ChatGPT session.

## Explore the four tabs

| Tab | What to try |
| --- | --- |
| 实时演练 · Practice | Write notes, check off a task and interrupt actions on a virtual desktop. |
| 实时协作 · Live | Choose local commands or a streaming vision model. Sessions start in preview mode and last up to two minutes or six actions. |
| 本机指路 · Find text | Highlight visible Chinese or English text on the main display for up to 60 seconds. Switching tabs stops capture. |
| 任务助手 · Task assistant | Run an offline demo, inspect a single screenshot locally or use a non-streaming model. |

### Try a local command

Run `Support/test-window` from another terminal in the project folder. Keep the test window visible on your main display and move the assistant away from the **Activate** button. The commands below use the Chinese verbs accepted in Live mode.

1. Choose **实时协作 → 本机口令**. Leave real input off and click **同意读取主屏 · 仅预览**. Type `指向 Activate` and press Return. A unique match should be circled. The test window should still say 等待点击 (waiting for a click).
2. To try real input, click **停止** (Stop). Switch to the test window, then back to the assistant. Enable **本次允许真实点击和打字** and start the session. Check the target app shown at the top.
3. Submit `点击 Activate`. Inspect the marker and click **确认执行这一步** to approve just that click. Once the test window shows 已点击, submit `输入 Sky42` and approve again. Look for `Sky42` in the field and `matched` in the test window's terminal.
4. Click **停止** and close the test window to discard its contents. Esc stops work when the assistant has focus. Press ⌘Q to quit.

If several labels match, try more specific text. If the screen changes or the screenshot is 30 seconds old, check the target again and resubmit. **Stopping cannot undo a click, text or a network request already sent.**

### Change course by voice

In Live mode, tap the microphone. Try saying “指向搜索” (point to Search), then “换成指向设置” (switch to Settings). A new instruction interrupts the previous one. Say “停止” to end the session. Speech recognition runs on the device. Use the keyboard if your system language is unavailable.

Voice approval is off by default. If you explicitly enable it, “执行这一步” can approve a pending action. Nearby speech could trigger it by mistake. Sharing a screenshot always requires a button click.

## Connect a vision model

Choose **实时协作 → 流式视觉模型**. Enter the full Chat Completions endpoint, a vision model name and an optional Bearer token. For example, `http://127.0.0.1:8000/v1/chat/completions` works only if you already run a compatible local server there. Remote endpoints require HTTPS. The project includes no model or server.

In preview mode, try “Find the zoom-in button in the toolbar.” The app observes the main display locally and freezes one frame for review. **The model's reply streams back.** Only when you click **同意发送这一张** does the endpoint receive that JPEG, your task and the current task's action history, which may include typed text. Each new image needs fresh approval.

Partial replies appear as text. Only a complete, validated suggestion can reach the approval step. For non-streaming responses, choose **任务助手 → 视觉模型**.

<details>
<summary>Endpoint contract and examples</summary>

Requests contain `text` and an `image_url` with a JPEG data URL. Streaming endpoints must return `text/event-stream`. The client joins `choices[0].delta.content` fragments and requires `finish_reason: "stop"` followed by `[DONE]`. In non-streaming mode it reads the string in `choices[0].message.content`.

Return one JSON object per turn. Omit Markdown fences, extra fields and tool calls.

| Action | Example | Constraints |
| --- | --- | --- |
| Click | `{"action":"click","x":0.25,"y":0.7}` | Coordinates range from 0 to 1 across the full image, right and down from the top left. |
| Type | `{"action":"type","text":"Sky42"}` | One line of 1–120 UTF-16 units in a focused, editable text field. |
| Finish | `{"action":"done","text":"The page is zoomed in."}` | A message for the user. Check the result yourself. |

</details>

## Permissions and privacy

Grant permissions as needed under **System Settings → Privacy & Security**. Reopen `.build/OpenSkydive.app` if prompted. If permissions stop working after a rebuild, check the authorized app path.

| Feature | Permission |
| --- | --- |
| Keyboard-only practice | None |
| Screen preview, text highlighting, Live mode and vision tasks | Screen & System Audio Recording (Screen Recording on some versions). The app captures images only. |
| Real clicks and typing | Accessibility in addition to screen capture |
| Voice input | Microphone and Speech Recognition |

Screenshots cover the **entire main display**. The assistant excludes its windows, but notifications and other apps may be visible. Check the image and destination before sharing. The app uses an ephemeral network session and does not intentionally save screenshots or tokens to disk. The endpoint operator controls server-side retention.

Real input is limited to single clicks and short text on the local Mac's main display. Focus can move, windows can change and on-screen text can mislead a model. Use a disposable test window. Avoid passwords, payments, deletions and sending messages.

## FAQ

### Can I use OpenSkydive without ChatGPT Pro?

Yes. Practice, on-device text recognition and local voice or keyboard commands work without a subscription. A model provider you choose may charge for API calls.

### Can I run it entirely offline?

Yes, for local commands and practice. Voice input requires on-device recognition for your system language. To try a more open-ended task offline, you need a compatible vision server running locally.

### Can I use Ollama or another local model?

The app expects a [vision-capable Chat Completions endpoint](#connect-a-vision-model). Check that your server accepts JPEG data URLs and that your model returns one valid action. Live mode also requires server-sent events. The bundled loopback test uses a simulated endpoint. It does not verify a specific Ollama model.

### Can I control Windows, Linux or a second Mac?

OpenSkydive 0.2.0 operates on the main display of the Mac running it. It has no remote desktop client or device pairing.

## Remote agent control with Nexting

Stepping away while Codex or Claude Code is working on your computer? [Use Nexting to manage your AI agents from your phone →](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_en)

Nexting is a separate product. OpenSkydive runs on its own, and its sessions do not transfer to Nexting.

## How it works

- [LiveLoop.swift](Sources/AssistantCore/LiveLoop.swift) handles observation, interruption and approvals. [VoiceTurns.swift](Sources/AssistantCore/VoiceTurns.swift) processes speech revisions.
- [ChatPlanner.swift](Sources/AssistantCore/ChatPlanner.swift) builds requests. [StreamingPlanner.swift](Sources/AssistantCore/StreamingPlanner.swift) reads the stream and [Planning.swift](Sources/AssistantCore/Planning.swift) validates actions.
- [MacDesktop.swift](Sources/OpenSkydive/MacDesktop.swift) checks the target and delivers input. The [tests](Tests/AssistantCoreTests) cover stale frames, late replies, duplicate approvals and manual takeover.

## Development

```bash
Support/swift-local test
Support/check-live
```

The first command runs the Swift tests. The second requires Python 3. A temporary loopback server sends a suggestion in two chunks. The test checks that a native text view stays empty until approval, then receives “你好 Mac”. The view lives inside the test process. No keystrokes go to other apps.

## Roadmap and contributions

The most useful next steps are reproducible model compatibility reports, tests of real input in the disposable window, and measurements of how quickly typing stops after an interruption. These are open areas for testing.

[Report a result or issue](https://github.com/ericshang98/open-skydive/issues) with your macOS and Swift versions, the tab you used, steps to reproduce, and what happened. Remove tokens, personal information and sensitive screenshots before posting.

## License

[MIT](LICENSE). OpenSkydive is an independent project unaffiliated with OpenAI.
