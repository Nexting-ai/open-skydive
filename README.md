<h1 align="center">OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

An open-source alternative to OpenAI Skydive for macOS. Find a button by voice, preview a click, or interrupt the app mid-sentence.

Use local commands or connect your own vision model. Direct access for external agents is [planned](#bring-your-own-agent).

<p align="center"><a href="#quick-start">Quick start</a> · <a href="docs/GUIDE.md">User guide</a> · <a href="#architecture">Architecture</a></p>

[![Play the six-way comparison. OpenAI model decisions on the left, local color detection on the right.](docs/blue-grid/cover.svg)](https://ericshang98.github.io/open-skydive/blue-grid/)

**[Watch all six runs side by side →](https://ericshang98.github.io/open-skydive/blue-grid/)** · [OpenAI original](https://player.vimeo.com/video/1255220650?h=bb4965e9e1) · [Local MP4](https://ericshang98.github.io/open-skydive/blue-grid/local-60s.mp4)

OpenAI uses a model to find the blue square. The local tests use color alone. The times aren’t directly comparable. None of the six runs measures OpenSkydive. \*Nexting MCP stopped at 26.47 s.

## Quick start

Build from source with **macOS 14+, Swift 6 and the macOS SDK**. Keyboard practice needs no account, API key or screen access.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

In **实时演练** (Practice), select **写长便签** (Write a long note). While it types, select **点击专注** (Click Focus). The virtual switch changes and the unfinished note stays visible. [See the demo](docs/GUIDE.md#quick-start).

The app UI is in Simplified Chinese. Practice accepts English. Live local commands use Chinese verbs. [Try one in a disposable window](docs/GUIDE.md#try-a-local-command).

## Bring your own agent

| Connection | OpenSkydive 0.2.0 |
| --- | --- |
| Local voice or keyboard | On-device speech and OCR. Preview a target or approve one click or text entry. |
| Your vision model | [Configure a Chat Completions endpoint](docs/GUIDE.md#connect-a-vision-model). Approve each screenshot separately. |
| Codex, Claude Code, OpenClaw | Planned. No MCP server or desktop-control CLI ships in this version. |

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

[Architecture and source map](docs/ARCHITECTURE.md) · [Interruption tests](https://ericshang98.github.io/open-skydive/interruption-tests/) · [OCR measurements](https://ericshang98.github.io/open-skydive/ocr-or-vision/)

## Documentation

[User guide](docs/GUIDE.md) · [FAQ](docs/GUIDE.md#faq) · [Development and tests](docs/ARCHITECTURE.md#development) · [Field notes](https://ericshang98.github.io/open-skydive/)

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_en) is a separate product for managing coding agents from your phone.

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
