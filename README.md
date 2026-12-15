<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive is an open-source alternative to OpenAI Skydive for macOS. Give [Codex, Claude Code](docs/session-link.md) or [your own agent](docs/agent.md) a voice command. With your permission, the agent can see the screen, click and type.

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

| Connection | OpenSkydive 0.8.5 |
| --- | --- |
| Local voice or keyboard | On-device speech and OCR. Preview a target or approve one click or text entry. |
| Your vision model | [Configure a Chat Completions endpoint](docs/GUIDE.md#connect-a-vision-model). Approve each screenshot separately. |
| Codex and Claude Code | [Start or resume a chat](docs/session-link.md#in-the-floating-bar). [Click and type by voice](docs/session-link.md#local-actions). |
| Other agents | [Local MCP tools and ACP voice setup](docs/agent.md). Screen sharing and input require separate consent. |

Experimental options · [Codex voice clips and live media for custom agents](docs/live-agent.md). Both are off by default.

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

Each hit reveals a new square. OpenAI uses a model to locate it. The Mac tests use color alone. The average response times aren’t directly comparable and don’t measure OpenSkydive.

<p align="center">
  <img src="docs/blue-grid/blue-square.svg" width="840" alt="Blue square positions over 8 seconds and mean response times for the full runs">
</p>

<details>
<summary>Watch all six runs · 1:03</summary>

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

</details>

<details>
<summary>Results and test methods</summary>

| Source | System | Mean response time |
| --- | --- | ---: |
| OpenAI demo | ChatGPT Computer Use | 4,656 ms |
| OpenAI demo | Skydive Default | 276 ms |
| OpenAI demo | Skydive Fastest | 178 ms |
| Local test | Nexting MCP | 203.20 ms |
| Local test | Cua Driver | 117.91 ms |
| Local test | Nexting Realtime | 26.43 ms |

The animation replays eight seconds of target positions from the OpenAI video and local logs. Each average covers the full run.

- [OpenAI’s video](https://player.vimeo.com/video/1255220650?h=bb4965e9e1) reports the mean over 60 seconds, including model reasoning. We used the final scores.
- We ran each **local test** separately on the same Mac with the same target sequence on a 16 × 16 grid. After three warm-up hits, we averaged the time from submitting each draw command to receiving the correct click in the test window.
- **Nexting MCP** stopped after 130 hits at 26.47 seconds when it detected manual input. Cua Driver and Nexting Realtime ran for 60 seconds each, recording 507 and 2,237 hits respectively.

For the **first 130 targets shared by all three local runs**, the local means were 203.20 ms for Nexting MCP, 125.19 ms for Cua Driver and 25.89 ms for Nexting Realtime. [Methods and per-click data](https://nexting-ai.github.io/open-skydive/blue-grid/)

</details>

[OpenSkydive Bench](https://github.com/Nexting-ai/open-skydive-bench)

## Documentation

[User guide](docs/GUIDE.md) · [FAQ](docs/GUIDE.md#faq) · [Release notes](CHANGELOG.md) · [Development and tests](docs/ARCHITECTURE.md#development) · [Field notes](https://nexting-ai.github.io/open-skydive/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [How it works](docs/voice-demo.md)<br>
<sub>One voice command, three clicks in a Mac test app. Synthesized speech and a local, rule-based ACP client.</sub>

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_en) is a separate product for managing coding agents from your phone.

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
