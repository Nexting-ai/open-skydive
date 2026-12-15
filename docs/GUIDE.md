# OpenSkydive user guide

[Overview](../README.md) · [简体中文](GUIDE.zh-CN.md) · [Architecture](ARCHITECTURE.md)

## Quick start

Build from source with **macOS 14+, Swift 6 and the macOS SDK**. There are no third-party Swift packages. The keyboard demo needs no account, API key or system permissions.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Open the app bundle for microphone support. The build script signs it locally.

Click the blue Dock icon to open the floating bar. The paper plane lifts off and expands into the bar. Closing the bar stops its tasks and sends the plane back. With Reduce Motion enabled, the bar opens and closes immediately. You can also choose **Show bar** from the menu bar. Press ⌘Q to quit.

**Use the floating bar.** Click **Choose agent or session**. Next to Codex or Claude Code, click **New chat** or **Choose session** to [resume an idle chat](session-link.md#in-the-floating-bar). Turning on the mic lets the agent and its model see the entire main display and control the active app. Click **Revoke** to keep talking without desktop control.

Try saying “Open my browser.” A pause sends your command. Nearby voices can also trigger actions. Say “Stop” or tap the mic again to end the session. In a resumed chat, you can also [click and type by voice](session-link.md#local-actions).

**Try it offline.** Press ⌘1 for the workspace. The first tab, **Practice**, accepts these English commands. Type one at a time and press Return.

| Command | What you should see |
| --- | --- |
| `point to todo` | The blue pointer moves to the task without checking it off. |
| `click todo` | The task is checked off. |
| `type Plan a beach trip for Saturday` | A note appears one character at a time. |
| `click focus` | The virtual Focus switch toggles. Your Mac’s Focus setting stays unchanged. |

To reproduce the interruption in the demo, select **Write a note**, then enter `click focus` while the text is appearing. **Reset** resets the virtual desktop.

<p align="center">
  <img src="practice-demo.gif" width="310" alt="In Practice, the command click focus interrupts a note mid-sentence. The virtual Focus switch turns on and the unfinished note stays visible.">
  <br><em>In Practice, “click focus” interrupts the note and leaves the last word unfinished.</em>
</p>

## Explore the four tabs

The following examples use the workspace in preview or step-by-step mode. See [Agent sessions](session-link.md) and [continuous model access](cloud.md) for other permission scopes.

| Tab | Use it to | What it can access |
| --- | --- | --- |
| Practice | Try commands and interrupt them. | The virtual desktop only. |
| Live | Point, click or type using local commands or a streaming vision model. | Your main display for up to two minutes or six actions. Preview is the default. |
| Find text | Highlight Chinese or English text using Apple Vision OCR. | Your main display for up to 60 seconds. Switching tabs stops capture. |
| Tasks | Try a simulated task, inspect one screenshot or use a non-streaming model. | The simulation or a single screenshot at a time. |

### Try a local command

**Local commands in Live mode use Chinese verbs.** You can paste the examples below even if your Mac uses another language. Run `Support/test-window` in another terminal from the project directory. Keep the **Activate** button visible on the main display.

1. **Point.** In **Live → Local commands**, leave real input off. Choose **Allow screen reading · Preview only**. Enter `指向 Activate`. A unique match gets a ring around it. The window should still say 等待点击 (waiting for a click).
2. **Click.** To try real input, press **Stop**, switch to the test window, then back to the assistant. Enable **Allow real clicks and typing this session** and start the session. Verify the target app, enter `点击 Activate`, check the marker and select **Approve this step**.
3. **Type.** Once the window says 已点击, enter `输入 Sky42` and approve again. Look for `Sky42` in the field and `matched` in the terminal.
4. **Stop.** Click **Stop** or press Esc with the assistant focused. Close the test window to discard its contents. Use ⌘Q to quit the assistant.

<details>
<summary>Live mode screenshot and troubleshooting</summary>

<img src="live.png" width="330" alt="Live mode with local commands selected and real input disabled.">

If multiple labels match, hide duplicates or use a more specific label. If the screen changes or the screenshot is 30 seconds old, check the target and submit again. If a permission is missing, see [Permissions and privacy](#permissions-and-privacy).

</details>

### Change course by voice

Tap the microphone in Live mode. Speech recognition runs on your Mac. If your system language is unavailable, use the keyboard. Say “指向搜索” (point to Search), then “换成指向设置” (switch to Settings). A new instruction cancels pending work, including late model replies. Say “Stop” to end the session.

Voice approval is off by default. If enabled, “执行这一步” approves the pending action. Background speech can trigger it accidentally. In step-by-step mode, click to approve each screenshot.

## Connect a vision model

Choose **Live → Streaming vision**. Enter the full Chat Completions URL, model name and optional Bearer token. Remote endpoints require HTTPS. For a local server you already run, an example URL is `http://127.0.0.1:8000/v1/chat/completions`.

Try “Find the zoom-in button in the toolbar” in preview mode. OpenSkydive freezes one image for review. Click **Send this image only** only after checking the image and destination. The service receives that JPEG, your task and the task’s action history, including any text entered in those actions.

**The reply streams back.** Only a complete, validated suggestion can be approved. Each new screenshot needs separate permission. For a non-streaming endpoint, use **Tasks → Vision model**.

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

**Stopping cannot undo clicks, typing or network requests already sent.** Real input is limited to single clicks and short text on the local Mac's main display. Focus can move, windows can change and on-screen text can mislead a model. Use a disposable test window. Avoid passwords, payments, deletions and sending messages.

## FAQ

### Which languages does OpenSkydive support?

The app supports eight languages, with both Simplified and Traditional Chinese. It follows macOS by default. To switch, select a language in **System Settings → General → Language & Region → Applications** and reopen OpenSkydive. Some advanced settings, connection diagnostics and Live prompts are still in Chinese.

Practice accepts English and Chinese commands. Live local commands use Chinese verbs with Chinese or English screen labels. Speech recognition depends on your Mac’s current language and on-device support. The language links above switch the documentation.

### Can I use OpenSkydive without ChatGPT Pro?

Yes. Practice, on-device text recognition and local voice or keyboard commands work without a subscription. A model provider you choose may charge for API calls.

### Can I run it entirely offline?

Yes, for local commands and practice. Voice input requires on-device recognition for your system language. To try a more open-ended task offline, you need a compatible vision server running locally.

### Can I use Ollama or another local model?

The app expects a [vision-capable Chat Completions endpoint](#connect-a-vision-model). Check that your server accepts JPEG data URLs and that your model returns one valid action. Live mode also requires server-sent events. The bundled loopback test uses a simulated endpoint. It does not verify a specific Ollama model.

### Can I control Windows, Linux or a second Mac?

OpenSkydive 0.7.4 operates on the main display of the Mac running it. It has no remote desktop client or device pairing.

## OpenSkydive vs OpenAI Skydive

Both let you interrupt a task. The biggest difference for developers is where the task runs and what you can change.

| | OpenSkydive 0.7.4 | OpenAI Skydive |
| --- | --- | --- |
| Where you start | Build the standalone Mac app from [MIT-licensed source](../LICENSE). | Open Skydive inside ChatGPT for Mac with an eligible account. |
| How the next step is chosen | Use local commands offline, choose a vision endpoint or modify the [Swift planner](../Sources/AssistantCore/ChatPlanner.swift). | Give ChatGPT a task by voice or text. |
| What the model sees | Local OCR needs no model request. Each vision request includes one approved JPEG, the task and its action history. | A live desktop video feed gives the model continuous screen context. |
| Who approves input | Preview is the default. Use step-by-step approvals or grant session access for continuous control. | You can intervene during a task. Skydive asks for confirmation before certain actions. |

See OpenAI’s [announcement](https://openai.com/index/meet-skydive/) and [Mac setup guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac). OpenSkydive runs independently of ChatGPT.
