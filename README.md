<h1 align="center">OpenSkydive</h1>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Give your AI agents eyes, ears, and hands on your computer.<br>
<strong>Open source · Local-first · Agent-agnostic by design</strong></p>

OpenSkydive is an independent, **open-source alternative to OpenAI Skydive for macOS**. It is unaffiliated with OpenAI.

**Our goal** is to let the agent you already use see your screen, hear your corrections and operate your Mac while you stay in the same conversation. You can interrupt at any step.

**Available today** · Use local voice or keyboard commands in the Mac app, or connect a vision model of your choice. [Direct access for external agents](#bring-your-own-agent) is planned.

<p align="center"><a href="#quick-start">Quick start</a> · <a href="#bring-your-own-agent">Agent support</a> · <a href="#openskydive-vs-openai-skydive">Compare</a> · <a href="#connect-a-vision-model">Vision models</a> · <a href="#architecture">Architecture</a> · <a href="https://ericshang98.github.io/open-skydive/">Field notes</a> · <a href="#remote-agent-control-with-nexting">Nexting</a></p>

<p align="center">
  <img src="docs/practice-demo.gif" width="310" alt="In Practice, the command click focus interrupts a note mid-sentence. The virtual Focus switch turns on and the unfinished note stays visible.">
  <br><em>In Practice, “click focus” interrupts the note and leaves the last word unfinished.</em>
</p>

## Bring your own agent

Imagine your coding agent has just built a Mac app. You ask it to test the settings screen. It highlights **Reset**. You say, “Wait, the other button.” OpenSkydive cancels the pending click and tells your agent you interrupted it. You keep working in the same conversation.

That’s the workflow we’re building. Here’s where things stand in **OpenSkydive 0.2.0**.

| Who starts the action? | What works today |
| --- | --- |
| You, by voice or keyboard | [Local commands](#try-a-local-command) use on-device OCR to find a label. Preview a target, approve a click or interrupt typing. No model key required. |
| OpenSkydive, asking a model for a suggestion | [Choose a compatible vision endpoint](#connect-a-vision-model). You review each screenshot before it leaves the app and approve the resulting click or text entry separately. |
| An external agent calling OpenSkydive | **Planned.** Version 0.2.0 has no MCP server or command-line interface (CLI) for desktop control. Codex, Claude Code and OpenClaw are integration targets. |

**What happens to a late reply?** In [ten simulated interruptions](https://ericshang98.github.io/open-skydive/interruption-tests/), the old request returned a valid typing action every time. The test device executed it zero times. [Read the Swift test](https://github.com/ericshang98/open-skydive/blob/23425d0ded58352bca46afa9ca738cb64fc1a92b/Tests/AssistantCoreTests/LiveLoopTests.swift#L91-L108) or [download the observations](https://ericshang98.github.io/open-skydive/data/results.csv).

## OpenSkydive vs OpenAI Skydive

Both let you interrupt a task. The biggest difference for developers is where the task runs and what you can change.

| | OpenSkydive 0.2.0 | OpenAI Skydive |
| --- | --- | --- |
| Where you start | Build the standalone Mac app from [MIT-licensed source](LICENSE). | Open Skydive inside ChatGPT for Mac with an eligible account. |
| How the next step is chosen | Use local commands offline, choose a vision endpoint or modify the [Swift planner](Sources/AssistantCore/ChatPlanner.swift). | Give ChatGPT a task by voice or text. |
| What the model sees | Local OCR needs no model request. Each vision request includes one approved JPEG, the task and its action history. | A live desktop video feed gives the model continuous screen context. |
| Who approves input | Preview is the default. Enable real input for the session and confirm each click or short text entry. | You can intervene during a task. Skydive asks for confirmation before certain actions. |

See OpenAI’s [announcement](https://openai.com/index/meet-skydive/) and [Mac setup guide](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac). OpenSkydive runs independently of ChatGPT.

## Quick start

Build from source with **macOS 14+, Swift 6 and the macOS SDK**. There are no third-party Swift packages. The keyboard demo needs no account, API key or system permissions.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Open the app bundle for microphone support. The build script signs it locally.

**Try it in English.** The app interface is in Simplified Chinese. The first tab, **实时演练** (Practice), accepts these English commands. Type one at a time and press Return.

| Command | What you should see |
| --- | --- |
| `point to todo` | The blue pointer moves to the task without checking it off. |
| `click todo` | The task is checked off. |
| `type Plan a beach trip for Saturday` | A note appears one character at a time. |
| `click focus` | The virtual Focus switch toggles. Your Mac’s Focus setting stays unchanged. |

To reproduce the interruption in the demo, click **写长便签** (Write a long note), then **点击专注** (Click Focus) while the text is appearing. **重置** resets the virtual desktop.

## Explore the four tabs

| Tab | Use it to | What it can access |
| --- | --- | --- |
| 实时演练 · Practice | Try commands and interrupt them. | The virtual desktop only. |
| 实时协作 · Live | Point, click or type using local commands or a streaming vision model. | Your main display for up to two minutes or six actions. Preview is the default. |
| 本机指路 · Find text | Highlight Chinese or English text using Apple Vision OCR. | Your main display for up to 60 seconds. Switching tabs stops capture. |
| 任务助手 · Task assistant | Try a simulated task, inspect one screenshot or use a non-streaming model. | The simulation or a single screenshot at a time. |

### Try a local command

**Local commands in Live mode use Chinese verbs.** You can paste the examples below even if your Mac uses another language. Run `Support/test-window` in another terminal from the project directory. Keep the **Activate** button visible on the main display.

1. **Point.** In **实时协作 → 本机口令**, leave real input off. Choose **同意读取主屏 · 仅预览** (preview only). Enter `指向 Activate`. A unique match gets a ring around it. The window should still say 等待点击 (waiting for a click).
2. **Click.** To try real input, press **停止** (Stop), switch to the test window, then back to the assistant. Enable **本次允许真实点击和打字** and start the session. Verify the target app, enter `点击 Activate`, check the marker and select **确认执行这一步** (confirm this step).
3. **Type.** Once the window says 已点击, enter `输入 Sky42` and approve again. Look for `Sky42` in the field and `matched` in the terminal.
4. **Stop.** Click **停止** or press Esc with the assistant focused. Close the test window to discard its contents. Use ⌘Q to quit the assistant.

<details>
<summary>Live mode screenshot and troubleshooting</summary>

<img src="docs/live.png" width="330" alt="Live mode with local commands selected and real input disabled.">

If multiple labels match, hide duplicates or use a more specific label. If the screen changes or the screenshot is 30 seconds old, check the target and submit again. If a permission is missing, see [Permissions and privacy](#permissions-and-privacy).

</details>

### Change course by voice

Tap the microphone in Live mode. Speech recognition runs on your Mac. If your system language is unavailable, use the keyboard. Say “指向搜索” (point to Search), then “换成指向设置” (switch to Settings). A new instruction cancels pending work, including late model replies. Say “停止” to end the session.

Voice approval is off by default. If enabled, “执行这一步” approves the pending action. Background speech can trigger it accidentally. Sharing a screenshot always requires a button click.

## Connect a vision model

Choose **实时协作 → 流式视觉模型**. Enter the full Chat Completions URL, model name and optional Bearer token. Remote endpoints require HTTPS. For a local server you already run, an example URL is `http://127.0.0.1:8000/v1/chat/completions`.

Try “Find the zoom-in button in the toolbar” in preview mode. OpenSkydive freezes one image for review. Click **同意发送这一张** only after checking the image and destination. The service receives that JPEG, your task and the task’s action history, including any text entered in those actions.

**The reply streams back.** Only a complete, validated suggestion can be approved. Each new screenshot needs separate permission. For a non-streaming endpoint, use **任务助手 → 视觉模型**.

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

## Architecture

**Live mode follows one rule.** A local command or a model can propose a click. Only [`LiveLoop`](Sources/AssistantCore/LiveLoop.swift) can accept your approval and ask macOS to perform it. Screen capture runs on your Mac even while a model request is in flight.

```mermaid
flowchart TD
    A["Voice or keyboard"] --> C["LiveLoop · current turn"]
    B["ScreenCaptureKit"] --> C
    C -->|Local commands| D["OCR or text input"]
    C -->|Vision model| E["Review a frozen frame"]
    E -->|You approve sharing| F["Validate the full reply"]
    D -->|Click or type| G["Preview the action"]
    F -->|Click or type| G
    G -->|You approve one action| H["Recheck frame and focus"]
    H -->|MacDesktop sends input| J["Observe screen changes"]
    classDef control fill:#1649a8,color:#fff,stroke:#1649a8
    classDef review fill:#fff4d6,color:#583a03,stroke:#c8912e
    classDef step fill:#edf5ff,color:#153580,stroke:#7496ce
    class C control
    class E,G review
    class A,B,D,F,H,J step
```

### How it works

1. **Capture the screen.** [LiveSession](Sources/OpenSkydive/LiveSession.swift) encodes each frame as a JPEG and a 192 × 108 grayscale copy. The app compares the small images locally to detect changes near a click or across the screen. The OCR queue keeps only the newest pending frame.
2. **Choose a target.** For `点击 Activate`, [Apple Vision OCR](Sources/AssistantCore/LocalGuidance.swift) must find one matching label. The app uses the center of its box and flips the vertical coordinate because Vision measures from the bottom. `指向 Activate` just draws a marker. `输入 Sky42` supplies text directly.
3. **Or ask a model.** In vision mode, sending one reviewed JPEG, task and action history requires a button press. [StreamingPlanner](Sources/AssistantCore/StreamingPlanner.swift) shows fragments as a draft. Only a complete stream with `finish_reason: "stop"` followed by `[DONE]` reaches the [action parser](Sources/AssistantCore/Planning.swift). A `done` reply displays a message and ends the turn.
4. **Approve once.** Real input must be enabled. The frame must be less than 30 seconds old and pass the screen comparison. The loop switches to `executing` before starting input, so a second approval cannot repeat it. [MacDesktop](Sources/OpenSkydive/MacDesktop.swift) uses Accessibility to check the target app and the element at the click location or the focused text field before posting input events.
5. **Look for feedback.** A changed JPEG prompts you to check the result. A notification can also change the picture. If no change is detected within 900 ms of waiting, the loop returns to `ready` without retrying. In vision mode the next frame needs fresh consent.

<details>
<summary>How does the app detect a stale click?</summary>

[Scene.differs](Sources/AssistantCore/LiveLoop.swift) counts grayscale samples whose brightness has changed by more than 18 on a 0–255 scale. Five such samples in a 13 × 9 area around the target, or more than 4% across the image, invalidate the click. A small change elsewhere can pass. This comparison can miss a subtle change, so check the marker before approving.

</details>

### What if you change your mind?

Say “换成指向设置” (point to Settings instead) while the old request is pending. [VoiceTurns](Sources/AssistantCore/VoiceTurns.swift) signals a correction as the transcript changes. The loop replaces the turn ID **before** cancelling the worker. Both the streaming draft and final reply must match that ID. A late reply from the previous turn is discarded.

The default **350 ms** pause helps decide when a new phrase is stable. A final transcript can arrive sooner, and a stop command skips the wait. During typing, the app rechecks the turn and focus for each character. Text already sent stays in the field. [Inspect the interruption tests](Tests/AssistantCoreTests/LiveLoopTests.swift).

### Source map

[Package.swift](Package.swift) defines the Mac app, its core logic and a test target. Start at [Entry.swift](Sources/OpenSkydive/Entry.swift) to see how the app wires the UI to the control loops and the desktop.

| Directory | What to read |
| --- | --- |
| [Sources/OpenSkydive](Sources/OpenSkydive) | [WorkspaceView](Sources/OpenSkydive/WorkspaceView.swift) routes the four tabs. [Dictation](Sources/OpenSkydive/Dictation.swift) handles on-device speech. [GuideSession](Sources/OpenSkydive/GuideSession.swift) provides the screen stream and text highlights. |
| [Sources/AssistantCore](Sources/AssistantCore) | `LiveLoop` runs Live mode. [Playground](Sources/AssistantCore/Playground.swift) simulates a desktop. [TaskLoop](Sources/AssistantCore/TaskLoop.swift) runs the separate, single-frame Task assistant. |
| [Tests/AssistantCoreTests](Tests/AssistantCoreTests) | Simulated devices and delayed responses exercise interruption, approval and stale frames. |
| [Support](Support) | Build scripts, a [loopback server](Support/check-live) and a [disposable test window](Support/Target.swift). |

**For agent developers** · [ChatPlanner](Sources/AssistantCore/ChatPlanner.swift) calls a vision endpoint through `StreamingPlanner`. `MacDesktop` implements `LiveDevice`. These are Swift interfaces inside the app. [External agent access](#bring-your-own-agent) is planned.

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

The app UI is in Simplified Chinese. Practice accepts English and Chinese commands. Live local commands use Chinese verbs with Chinese or English screen labels. Speech recognition depends on your Mac’s current language and on-device support. The language links above switch the documentation.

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

Nexting is a separate product. OpenSkydive sessions cannot be transferred to it.

## Development

```bash
Support/swift-local test
Support/check-live
```

The first command runs the Swift tests. The second requires Python 3. A temporary loopback server sends a suggestion in two chunks. The test checks that a native text view stays empty until approval, then receives “你好 Mac”. The view lives inside the test process. No keystrokes go to other apps.

## Roadmap and contributions

The next milestone is a round trip with an external agent. It should be able to request a preview, wait for your decision and learn whether an action finished, was declined or was interrupted after partial input. A late response must never restart a cancelled action.

When testing an integration, include the client version, connection method and what the agent received after you took over. Model compatibility reports and measurements of how quickly typing stops are also welcome.

[Report a result or issue](https://github.com/ericshang98/open-skydive/issues) with your macOS and Swift versions, the tab you used, steps to reproduce, and what happened. Remove tokens, personal information and sensitive screenshots before posting.

## License

[MIT](LICENSE). OpenSkydive is an independent project unaffiliated with OpenAI.
