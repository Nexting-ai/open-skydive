<h1 align="center">OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

An open-source alternative to OpenAI Skydive for macOS. Find a button by voice, preview a click, or interrupt the app mid-sentence.

[Continue a local Codex or Claude Code conversation](docs/session-link.md), start a separate voice session, or connect a client over MCP. [OpenSkydive Bench](https://github.com/Nexting-ai/open-skydive-bench) runs independently.

<p align="center">
  <img src="docs/practice-demo.gif" width="40%" alt="A new command interrupts a note and switches on Focus in the virtual desktop.">
  &nbsp;
  <img src="docs/live.png" width="40%" alt="Live mode shows local commands with real clicks and typing disabled.">
  <br><em>Interrupt typing in Practice (left) or preview local commands in Live mode (right).</em>
</p>

<p align="center"><a href="#quick-start">Quick start</a> · <a href="docs/GUIDE.md">User guide</a> · <a href="#architecture">Architecture</a> · <a href="#blue-square-click-test">Speed comparison</a></p>

## Quick start

Build from source with **macOS 14+, Swift 6 and the macOS SDK**. Keyboard practice needs no account, API key or screen access.

```bash
git clone --branch codex/agent-session-link https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

In **实时演练** (Practice), select **写长便签** (Write a long note). While it types, select **点击专注** (Click Focus). The virtual switch changes and the unfinished note stays visible.

The app UI is in Simplified Chinese. Practice accepts English. Live local commands use Chinese verbs. [Try one in a disposable window](docs/GUIDE.md#try-a-local-command).

## Bring your own agent

| Connection | OpenSkydive 0.7 · development |
| --- | --- |
| Local voice or keyboard | On-device speech and OCR. Preview a target or approve one click or text entry. |
| Your vision model | [Configure a Chat Completions endpoint](docs/GUIDE.md#connect-a-vision-model). Approve each screenshot separately. |
| Codex and Claude Code | Choose an existing local conversation or a new voice session. |
| Other agents | [Local MCP tools and ACP voice setup](docs/agent.md). Screen sharing and input require separate consent. |

## OpenSkydive vs OpenAI Skydive

[OpenAI Skydive](https://openai.com/index/meet-skydive/) runs inside ChatGPT for Mac with live screen context. OpenSkydive runs as a standalone Swift app. You can use local commands offline, choose a vision endpoint or change the planner in [source](Sources/AssistantCore/ChatPlanner.swift).

Live mode defaults to preview. A shared image can include the entire main display. Stopping cannot undo input already sent. [Permissions and privacy](docs/GUIDE.md#permissions-and-privacy).

## Architecture

```mermaid
flowchart LR
    A["Voice or text"] --> B["LiveLoop"]
    B --> C["Local OCR"]
    B -->|Share a frame| D["Vision model"]
    C --> E["Preview"]
    D --> E
    E -->|Approve| F["Mac input"]
```

When you change a command, the control loop replaces the turn ID before cancelling the old task. Late replies lose permission to update the current proposal. During typing, the app checks the turn and focus for each character.

[Architecture and source map](docs/ARCHITECTURE.md) · [Interruption tests](https://nexting-ai.github.io/open-skydive/interruption-tests/) · [OCR measurements](https://nexting-ai.github.io/open-skydive/ocr-or-vision/)

## Blue square click test

Click the blue square to reveal the next one. On the left, a model decides where to click. On the right, a local detector looks for blue pixels. **The times aren’t directly comparable. None of these runs measures OpenSkydive.**

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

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

## Documentation

[User guide](docs/GUIDE.md) · [FAQ](docs/GUIDE.md#faq) · [Development and tests](docs/ARCHITECTURE.md#development) · [Field notes](https://nexting-ai.github.io/open-skydive/)

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_en) is a separate product for managing coding agents from your phone.

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
