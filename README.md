<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

**Give your agent a voice and a way to operate your Mac.** Pick an existing Codex or Claude Code conversation, or connect your own agent. Speak while it works, correct a request, or take control back. Your agent keeps its model and conversation. OpenSkydive handles the microphone, screen access and input.

[Embed in your agent](#bring-your-own-agent) · [Run on a Mac](#quick-start) · [Self-host the research kernel](#inference-research) · [Compare with Skydive](#blue-square-click-test)

<p align="center">
  <img src="docs/floating-en.gif?v=voice-control" width="820" alt="A spoken request changes the slide cover to mountains, centers the title and starts the slideshow.">
  <br><sub>One command, three clicks. A Mac test app, synthesized speech and a rule-based ACP client. <a href="docs/voice-demo.md">How the demo works</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control">Video</a></sub>
</p>

[Skydive](https://openai.com/index/meet-skydive/) is our reference for how it should feel to work together. Its model receives live desktop video and audio while acting. The built-in Mac adapters use dictation and tool images. If you build your own agent, you can also receive live media. What the model understands while you speak depends on its inference backend.

## Bring your own agent

**If you own the agent loop**, start with this [TypeScript example](Runtime/example.ts). It runs on Node.js 22.18+ with no packages, account or desktop access.

```sh
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
node --experimental-strip-types Runtime/example.ts
```

You should see `Blue cancelled. Green draft reused. Receipt: applied 1: Green`. The example uses simulated speech transcripts, a planner and a virtual device. Replace those three pieces with your own. A partial instruction can prepare a draft. After the final transcript, the host rechecks permissions and the target before acting. A late receipt still belongs to the original action.

[Embed step by step](docs/integrate.md) · [Runtime API](Runtime/README.md) · [SwiftPM AssistantCore](Package.swift)

**If your agent already supports MCP**, use the Mac tools below. Run this from the checkout on a Mac with Python 3. It connects a [small Python client](examples/mcp_demo.py) to the actual MCP server, writes `Sky42` to a virtual note, verifies it and stops. It needs no model, account or desktop permission.

```sh
swift build --product OpenSkydive
python3 examples/mcp_demo.py "$(swift build --show-bin-path)/OpenSkydive"
```

Look for `Offline note verified: Sky42` and `opensky_stop stopped`. Then [generate your MCP configuration and connect your tool loop](docs/integrate.md).

| What you want | What to implement |
| --- | --- |
| Let your agent see and act | [MCP over stdio](docs/integrate.md#3-use-a-real-window). Observe, act with a single-use frame ID, observe again to check the result, then stop. |
| Dictate into a specific chat | [Voice notifications](docs/agent.md#给自己的客户端增加语音直连). Bind one chat and handle new instructions, interruptions and stop events. Ordinary tool calls alone do not deliver speech. |
| Feed a streaming backend | [ACP live audio and MCP previews](docs/live-agent.md). Opt in to mic audio and separately authorize JPEG previews. A preview gives no permission to click. |

## Quick start

For the standalone Mac app, build locally on **macOS 14+** with Swift 6 and the macOS SDK. Use an installed, signed-in Codex or Claude Code client for the steps below. No GPU server or second model is required. Already cloned the repo? Start at `Support/build-app`.

```sh
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

1. Click **Choose agent or session** on the floating bar. Pick an idle conversation or a temporary **New chat**. Finish ongoing work in the original client first.
2. Start the mic. Try **“Open my browser.”** That shortcut runs locally. To check the agent connection, ask it to read the title of a harmless test document and check its reply.
3. Click **Revoke** to keep talking without desktop control. Say **“Stop”** or turn off the mic to end the session. A stop cannot undo input already sent.

**Before you start the mic**, hide sensitive windows and notifications. The agent and its provider may receive the **entire main display** and control the foreground app. Follow the macOS prompts for missing permissions. Nearby speech can trigger commands. [Permissions and troubleshooting](docs/GUIDE.md) · [Session identity and privacy](docs/session-link.md)

## Architecture

The Mac checks the active session, target and focus before sending input. General requests go to your agent. On macOS 26+ with on-device dictation, [Quick actions](docs/live-agent.md#quick-actions) can reuse controls the agent identified. This option starts enabled. You can change it under **Voice** before turning on the mic. With two known checkboxes, try **“勾选日报，不对，改成月报”** (“Daily… actually, Monthly”). When the correction arrives before dispatch, only Monthly should be checked. [See the successful and misheard commands](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Product/voice-revisions).

Claude Code gets text and tool images. On macOS 26+, supported Codex models can also receive a matching audio clip per turn. [Input formats](docs/live-agent.md) · [Code map and tests](docs/ARCHITECTURE.md) · [Direct model configuration](docs/GUIDE.md#connect-a-vision-model)

For a separate [direct Realtime session](docs/continuous-control.md), the Mac can send audio and sampled frames to a compatible service. This path has its own permissions and provider costs. It does not resume your agent’s chat.

## Inference research

Can one model start preparing an action while you speak, then change its mind before committing? [Omni](research/omni/) explores this with Qwen2.5-Omni-7B, audio chunks, changing images and a virtual keypad. It runs separately from the Mac app.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

Python 3.11+ replays recorded decisions offline. Watch the draft change from 6 to 7, then see why a separate stop check matters. For fresh inference, [deploy on your own Linux GPU host](research/omni/DEPLOY.md). The guide covers input checks, weights and the single-H200 experiment. No hosted service or weights are included.

## Blue square click test

**How fast can an agent react to a new target while it is already working?** In [OpenAI’s demo](https://player.vimeo.com/video/1255220650?h=bb4965e9e1), Skydive Fastest hit **322 targets in 60 seconds**, averaging **178 ms** per target. In our [historical replay](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.0/Product/latency/README.md), Codex and Claude Code each hit five targets in a minute with sequential screenshots. The input paths and environments differ. A matched desktop comparison remains open.

Our separate 170 ms goal starts **when speech ends**. A virtual keypress, a color detector and a model finding a moving target answer different questions. [Skydive benchmark and gaps](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive) · [Local color-only tests](https://nexting-ai.github.io/open-skydive/blue-grid/) · [Omni results, including stop failures](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.0/Omni/REPORT.md)

## Documentation

[User guide and FAQ](docs/GUIDE.md) · [Release notes](CHANGELOG.md) · [Field notes](https://nexting-ai.github.io/open-skydive/) · [Nexting](https://nexting.ai/)

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
