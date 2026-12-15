# OpenSkydive

**An open-source Mac assistant you can interrupt mid-task.** Ask it to point at a button, check where it plans to click, and decide whether to let it act.

[简体中文](README.md) · [Quick start](#quick-start) · [Connect a vision model](#connect-a-vision-model) · [Development](#development) · [MIT](LICENSE)

OpenSkydive is an independent prototype built with Swift and SwiftUI. The interface is in Simplified Chinese. Simple commands run on your Mac. For more involved tasks, connect a vision model of your choice. **Sharing a screenshot and taking an action require separate approvals.**

<p align="center">
  <img src="docs/practice.png" width="43%" alt="Practice mode with a half-written note and the virtual Focus switch turned on">
  <img src="docs/live.png" width="43%" alt="Live mode showing local commands with real input disabled by default">
</p>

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

## Development

```bash
Support/swift-local test
Support/check-live
```

The first command runs the Swift tests. The second requires Python 3. A temporary loopback server sends a suggestion in two chunks. The test checks that a native text view stays empty until approval, then receives “你好 Mac”. The view lives inside the test process. No keystrokes go to other apps.

- [LiveLoop.swift](Sources/AssistantCore/LiveLoop.swift) handles observation, interruption and approvals. [VoiceTurns.swift](Sources/AssistantCore/VoiceTurns.swift) processes speech revisions.
- [ChatPlanner.swift](Sources/AssistantCore/ChatPlanner.swift) builds requests. [StreamingPlanner.swift](Sources/AssistantCore/StreamingPlanner.swift) reads the stream and [Planning.swift](Sources/AssistantCore/Planning.swift) validates actions.
- [MacDesktop.swift](Sources/OpenSkydive/MacDesktop.swift) checks the target and delivers input. The [tests](Tests/AssistantCoreTests) cover stale frames, late replies, duplicate approvals and manual takeover.

Issues and contributions are welcome. Include your macOS and Swift versions, the tab you used, reproduction steps and the expected result. Remove tokens, personal information and sensitive screenshots before posting.

OpenSkydive is an independent project unaffiliated with OpenAI. Released under the [MIT License](LICENSE).
