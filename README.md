<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive is an open-source **voice and computer-use harness for the agent you already use**. Our goal is to make controlling a Mac with any agent feel as natural as talking to Skydive. Pick a [Codex or Claude Code conversation](docs/session-link.md), speak, and change direction while it works. [Connect another agent](docs/agent.md) through MCP or ACP.

OpenSkydive captures speech, passes it to the selected agent in a format it accepts, and handles screen access and input on the Mac. Your agent keeps its conversation and does the reasoning. No second language model is required.

<p align="center">
  <img src="docs/floating-en.gif?v=voice-control" width="820" alt="Choose the mountains, center the title, and start the slideshow.">
</p>

<p align="center"><a href="#quick-start">Quick start</a> · <a href="docs/GUIDE.md">User guide</a> · <a href="#architecture">Architecture</a> · <a href="#blue-square-click-test">Speed comparison</a></p>

## Quick start

Requires macOS 14+, Swift 6 and the macOS SDK.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git &&
cd open-skydive &&
Support/build-app && open .build/OpenSkydive.app
```

1. On the floating bar, click **Choose agent or session** → **New chat** beside Codex or Claude Code.
2. Tap the mic and say **“Open my browser.”** OpenSkydive sends commands when you pause. Say **“Stop”** to finish.

With the mic on, the agent and its model can see your entire main display and control the active app. Click [**Revoke**](docs/session-link.md#in-the-floating-bar) to keep talking without desktop control.

## Bring your own agent

| Connection | OpenSkydive 0.8.7 |
| --- | --- |
| Local voice or keyboard | On-device speech and OCR. Preview a target or approve one click or text entry. |
| Your vision model | [Configure a Chat Completions endpoint](docs/GUIDE.md#connect-a-vision-model). Approve each screenshot separately. |
| Codex and Claude Code | [Start or resume a chat](docs/session-link.md#in-the-floating-bar). [Click and type by voice](docs/session-link.md#local-actions). |
| Other agents | [Local MCP tools and ACP voice setup](docs/agent.md). Screen sharing and input require separate consent. |

**What reaches the agent?** Local dictation sends text by default. With explicit opt-in, a compatible Codex model can receive a recording of each utterance. A custom ACP agent that implements the live extension can receive streaming audio and, with separate permission, screen previews. Claude Code currently gets the transcript and tool images. [Media formats, privacy and integration](docs/live-agent.md).

**How fast is it?** In our [headless test with real sessions](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/live-results), supported local commands hit a virtual target in about 620 ms after speech ended. Asking the model to interpret the board took seconds. Those timings cover different paths. [See the 170 ms goal, false starts and visual reaction tests](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/latency).

**Try quick actions.** In Voice, enable **Quick actions for Codex and Claude Code** before connecting. Say “Check the checkboxes Daily, Weekly and Monthly.” When the app exposes those controls, the agent can name them once. OpenSkydive skips checked boxes, finds each remaining control again after a reorder and verifies the result. It can also follow a distinct moving icon for a specified number of clicks.

**Change your mind while the agent is working.** With Quick actions on, resume a Codex or Claude Code chat on macOS 26+ with on-device transcription. Say “Select Daily news,” then “Add Weather,” then “Actually, replace Weather with Movies.” You can keep talking while the agent answers. OpenSkydive stops the old desktop operation and sends finalized speech in order to the selected chat. The agent decides what to keep. These updates are text. One connection can include multiple model responses. [How it works](docs/live-agent.md#changing-a-request-in-progress) · [Speech tests, including failures](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/stream-results).

**Correct a name in the same breath.** With 日报 and 月报 already indexed, say “勾选日报，不对，改成月报” (check Daily, actually change it to Monthly). If the correction arrives before the first command is committed, only Monthly should be checked. If the first click has already happened, stopping cannot undo it. [Replay the speech tests and see the misses](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/voice-revisions).

**Interrupt a group of changes.** Speaking again stops further input. Changes already made can remain. For a background checkbox request, the bar waits for a verified outcome before showing the agent’s final answer. [See the cancellation and failure tests](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/verified-plan).

**Continue with the next tab.** In a supported native group, say “Select tab Articles”, then “Select the next tab”. The agent can name the group once. Each new command still needs a fresh check of the window, the current selection and every member. [Supported commands and limits](docs/live-agent.md#continue-within-a-radio-or-tab-group) · [Requests 2–4, interruptions and missed speech](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/voice-p0)

**Let the agent prepare related actions.** The first verified checkbox change can carry a short-lived [voice strategy](docs/live-agent.md#prepare-for-the-next-spoken-request). Codex or Claude Code chooses which boxes you may check and uncheck locally. During an authorized mic session the Mac can start preparing the next frame during a speech pause. Only an exact final can use it. A new sound can stop pending input. A Chinese correction such as “不对，改成月报” can restore a previous checkbox change when the result is verified, the window still matches and the agent allowed the reverse direction. [Compare all three paths](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/strategy-results).

**Try several requests in the same window.** With Quick actions enabled, resume a Codex or Claude Code chat. Say “Check the checkbox Daily report.” After it finishes, say “Check the Weekly report and the Monthly report.” The first tool call can index related checkboxes for 45 seconds. Name up to five indexed options to check or uncheck together. When every name matches uniquely, the Mac verifies each control and its state locally, skipping another model call. This requires final on-device dictation on macOS 26+, accessible controls and an active desktop grant. [Four-request benchmark and failures](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/warm-results).

This experiment defaults to off. During an authorized voice session, a visual request may send the entire main display and visible control labels and states to the selected agent. Lower reasoning effort may reduce accuracy. [Scope and interruption](docs/live-agent.md#quick-actions) · [Background tests](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/policies).

## OpenSkydive vs OpenAI Skydive

[OpenAI Skydive](https://openai.com/index/meet-skydive/) streams screen video and voice into its model. OpenSkydive adapts to each agent’s input and interruption capabilities. An agent that accepts text turns still needs a speech transcript. Attaching an audio clip does not give it continuous audio inference.

## Architecture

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
