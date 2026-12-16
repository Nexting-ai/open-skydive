<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>Add live voice and screen control to your agent.</strong></p>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive is an open-source feature you can [embed in your agent](Runtime/README.md). Users stay in their usual chat and can speak up to point out a button, ask for a click or change their minds mid-task. Your agent keeps its model, session and permission checks. No second model is required.

The [standalone Mac app](#mac-app) also lets you [start or resume a Codex or Claude Code chat](docs/session-link.md) from a floating bar or [connect another client over MCP or ACP](docs/agent.md).

<p align="center">
  <img src="docs/floating-en.gif?v=voice-control" width="820" alt="Choose the mountains, center the title, and start the slideshow.">
</p>

<p align="center"><a href="#bring-your-own-agent">Embed in your agent</a> · <a href="#quick-start">Mac quick start</a> · <a href="docs/GUIDE.md">User guide</a> · <a href="#architecture">Architecture</a> · <a href="#blue-square-click-test">Speed comparison</a></p>

## Bring your own agent

1. Enable the [experimental TypeScript module](Runtime/README.md) in your existing session. Pass in speech transcripts and authorized screen observations. Use your model to plan while the user speaks. Regular text chat keeps working as before.
2. If the user says “Scroll down… actually, up,” discard the pending downward scroll. Once the transcript is final, your agent rechecks permissions, focus and the target before acting.
3. Feed the result and updated view back into the same session. An action already sent may have taken effect. Record late results and verify uncertain outcomes before trying again.

## Mac app

### Quick start

Requires macOS 14+, Swift 6 and the macOS SDK.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git &&
cd open-skydive &&
Support/build-app && open .build/OpenSkydive.app
```

1. On the floating bar, click **Choose agent or session**. Beside Codex or Claude Code, pick **New chat** for a temporary chat without previous messages, or **Choose session** to continue an idle conversation.
2. Tap the mic and say **“Open my browser.”** OpenSkydive sends commands when you pause. Say **“Stop”** to finish. A temporary chat ends when you turn off the mic.

With desktop access, the agent and its model can see your entire main display and control the active app. Click [**Revoke**](docs/session-link.md#in-the-floating-bar) to keep talking without desktop control. **Quick actions** starts enabled. Change it under **Voice** before starting the mic. Visual commands can immediately share the screen and visible control labels and states. Reduced reasoning effort may affect accuracy.

### Mac app connections

| Connection | OpenSkydive 0.8.7 |
| --- | --- |
| Local voice or keyboard | On-device speech and OCR. Preview a target or approve one click or text entry. |
| Your vision model | [Configure a Chat Completions endpoint](docs/GUIDE.md#connect-a-vision-model). Approve each screenshot separately. |
| Codex and Claude Code | [Start or resume a chat](docs/session-link.md#in-the-floating-bar). [Click and type by voice](docs/session-link.md#local-actions). |
| Other agents | [Local MCP tools and ACP voice setup](docs/agent.md). Screen sharing and input require separate consent. |

**Experimental direct Realtime control.** Stream voice and changing images to one selected model in a separate context. In the sharing preview, click-only mode can continue beyond six actions in one bound app for up to 120 seconds or 480 clicks. Typing is disabled in this mode. This branch exports the experimental SwiftPM library `AssistantCore`. [Design decisions in Chinese](docs/continuous-control.md) · [Independent host and headless benchmark](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/direct-realtime)

**What reaches the agent?** Local dictation sends text by default. With explicit opt-in, a compatible Codex model can receive a recording of each utterance. A custom ACP agent that implements the live extension can receive streaming audio and, with separate permission, screen previews. Claude Code currently gets the transcript and tool images. [Media formats, privacy and integration](docs/live-agent.md).

**Can it wait, correct and stop?** [Run the interaction checks](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/interaction). They check the actual changes to a form, delayed edits and a second button that unlocks later. With a direct model, use ↑ and ↓ to recall a typed command or restore a draft. Only Submit sends the recalled text. [Four spoken commands per connection](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/direct-realtime) measure local dictation, the selected agent’s decision and virtual input separately.

**How fast is it?** In our [headless test with real sessions](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/live-results), supported local commands hit a virtual target in about 620 ms after speech ended. Asking the model to interpret the board took seconds. Those timings cover different paths. [See the 170 ms goal, false starts and visual reaction tests](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/latency).

**Try a short sequence in a browser.** With 2048 open, focus the board and say “Play six moves and try to merge the tiles.” The agent can plan up to six arrows together. To choose a direction yourself, say “Press left arrow” for local execution. The Mac checks the target and gets a fresh frame between keys. A new instruction, manual takeover or focus change can stop remaining keys. The first decision still takes a model call. [Browser keys and limits](docs/live-agent.md#browser-navigation) · [Headless 2048 benchmark](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/browser-2048)

**Change your mind while the agent works.** With Quick actions and on-device transcription on macOS 26+, you can add instructions to a temporary or resumed chat. Start with “Select Daily news,” then say “Add Weather” or “Actually, replace Weather with Movies.” Speech can interrupt pending input before the new words are final. An issued key or click stays issued. [How it works](docs/live-agent.md#changing-a-request-in-progress) · [Interruption tests](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/strategy-interrupt)

**Let the agent prepare related actions.** Say “Check the checkbox Daily report.” After the change is verified, try “Check the Weekly report and the Monthly report.” For up to 45 seconds the Mac can handle up to five named boxes per command when the agent identified them, the app exposes their states and each name has a unique match. The same window and desktop access are required. A speech pause may start local capture while dictation finishes. [Voice strategies and corrections](docs/live-agent.md#prepare-for-the-next-spoken-request) · [Follow-up measurements](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/overlap-trials)

**Continue with the next tab.** In a supported native group, say “Select tab Articles”, then “Select the next tab”. The agent can name the group once. Each command still checks the window, the current selection and every member. [Supported commands](docs/live-agent.md#continue-within-a-radio-or-tab-group) · [Speech tests](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/voice-p0)

**If listening stops**, check the selected input under Voice. A configuration update during echo cancellation can leave the mic unchanged. OpenSkydive now checks the active input and audio format before deciding whether to stop. [Microphone checks](docs/live-agent.md#microphone-changes)

## OpenSkydive vs OpenAI Skydive

[OpenAI Skydive](https://openai.com/index/meet-skydive/) streams screen video and voice into its model. OpenSkydive adapts to each agent’s input and interruption capabilities. An agent that accepts text turns still needs a speech transcript. Attaching an audio clip does not give it continuous audio inference.

## Architecture

The standalone Mac app routes voice commands as follows.

```mermaid
flowchart LR
    A["Microphone"] --> B["Speech detection and dictation"]
    B -->|Supported local command| C["Local executor"]
    B -->|Other requests| D["Selected agent session"]
    A -->|Optional clips or live audio| D
    D -->|Tool request| E["Desktop access checks"]
    E -->|Authorized images| D
    C --> E
    E -->|Check target and focus| F["Mac input"]
```

The agent route can share the entire main display while listening. Revoke access to keep talking without desktop control. [Permissions and privacy](docs/GUIDE.md#permissions-and-privacy).

When you change a command, the control loop replaces the turn ID before cancelling the old task. Late replies lose permission to update the current proposal. During typing, the app checks the turn and focus for each character.

[Architecture and source map](docs/ARCHITECTURE.md) · [Interruption tests](https://nexting-ai.github.io/open-skydive/interruption-tests/) · [OCR measurements](https://nexting-ai.github.io/open-skydive/ocr-or-vision/)

## Blue square click test

OpenAI uses a model. The Mac tests use color alone. The averages aren’t directly comparable, and neither test measures OpenSkydive.

<p align="center">
  <picture>
    <source type="image/avif" srcset="docs/blue-grid/blue-traces.avif">
    <img src="docs/blue-grid/trace-preview.webp" width="840" alt="Six runs of the blue square test. Each trail connects successive targets.">
  </picture>
  <br><sub>The trails connect successive targets from OpenAI’s video and local logs. They do not track the cursor.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">Original recordings</a>
</p>

| Source | System | Mean response time |
| --- | --- | ---: |
| OpenAI demo | ChatGPT Computer Use | 4,656 ms |
| OpenAI demo | Skydive Default | 276 ms |
| OpenAI demo | Skydive Fastest | 178 ms |
| Local test | Nexting MCP | 203.20 ms |
| Local test | Cua Driver | 117.91 ms |
| Local test | Nexting Realtime | 26.43 ms |

- [OpenAI’s video](https://player.vimeo.com/video/1255220650?h=bb4965e9e1) reports the mean over 60 seconds, including model reasoning. We used the final scores.
- We ran each **local test** separately on the same Mac with the same target sequence on a 16 × 16 grid. After three warm-up hits, we averaged the time from submitting each draw command to receiving the correct click in the test window.
- **Nexting MCP** stopped after 130 hits at 26.47 seconds when it detected manual input. Cua Driver and Nexting Realtime ran for 60 seconds each, recording 507 and 2,237 hits respectively.

For the **first 130 targets shared by all three local runs**, the local means were 203.20 ms for Nexting MCP, 125.19 ms for Cua Driver and 25.89 ms for Nexting Realtime. [Methods and per-click data](https://nexting-ai.github.io/open-skydive/blue-grid/)

[OpenSkydive Bench](https://github.com/Nexting-ai/open-skydive-bench)

## Documentation

[User guide](docs/GUIDE.md) · [FAQ](docs/GUIDE.md#faq) · [Release notes](CHANGELOG.md) · [Development and tests](docs/ARCHITECTURE.md#development) · [Field notes](https://nexting-ai.github.io/open-skydive/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [How it works](docs/voice-demo.md)<br>
<sub>One voice command, three clicks in a Mac test app. Synthesized speech and a local, rule-based ACP client.</sub>

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_en) is a separate product for managing coding agents from your phone.

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
