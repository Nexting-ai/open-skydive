<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><sub><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

**Can one model listen, look at a changing screen and revise its next action as you speak?** OpenSkydive explores this part of the [Skydive](https://openai.com/index/meet-skydive/) experience with an open inference kernel. You can run the experiment on your own GPU or add voice and desktop tools to an existing agent.

[Replay the model](#inference-research) · [Deploy on a GPU](research/omni/DEPLOY.md) · [Embed in your agent](#bring-your-own-agent) · [Mac app](#quick-start)

## Inference research

Say “Press the left one… actually, the right one.” The screen shows **6** on the left and **7** on the right. In [one recorded trial](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.1/Omni/results/1-stream.json), the model proposed **6 → 7 → 6 → 7**. Only the final 7 was pressed. When the speaker then said “Stop”, the model pressed 7 again. That counts as a failure.

We changed **when Qwen2.5-Omni-7B runs inference**. Both paths use the same frozen weights and the same audio and images. One waits for the utterance to end. The other predicts from the audio received so far, then makes a final prediction at the first quiet packet. The model chooses the key. The virtual keypad waits for confirmation before applying it.

| Time from speech end to correct virtual keypress | Command 2 | Command 3 | Command 4 | Within 170 ms |
| --- | ---: | ---: | ---: | ---: |
| Whole audio after confirmation | 174.2 ms | 173.1 ms | 162.1 ms | 3/9 |
| Streaming audio | 130.1 ms | 130.5 ms | 119.9 ms | 9/9 |

The median paired saving was **43.6 ms**. The final prediction took about 42–44 ms in both paths. Starting earlier let it finish during the wait for silence. Both paths corrected 3/3 requests and stopped successfully on **0/3**.

These are recorded H200 results on a virtual keypad. We repeated one synthetic four-command Mandarin sequence three times, with 800 ms gaps. No keys were pressed before speech ended on those follow-ups. Real desktop performance, arbitrary tasks and parity with Skydive remain unmeasured. [Scoring rules, failures and compute cost](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive)

### Replay a recorded decision

Run from a terminal with Python 3.11+. No weights, GPU or account needed.

```sh
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
(cd research/omni && python3 -m openskydive_omni demo)
```

Check `draft_changes`, `model_only_keys` and `extra_keys_on_stop`. For fresh inference, [deploy on a Linux GPU host](research/omni/DEPLOY.md) with your own audio and the pinned checkpoint. The current package includes a separate stop safeguard. The archived timings predate that safeguard.

## Bring your own agent

| What you control | Where to start |
| --- | --- |
| A model host | [Omni session API](research/omni/README.md#feed-a-session). Feed audio and images to the experimental backend, inspect revisions and read back virtual keypresses. |
| Your agent loop | [TypeScript integration](docs/integrate.md). Supply your own planner, transcripts and authorized observations. Keep the conversation and action receipts in your host. |
| An MCP or ACP client | [Connect the Mac tools](docs/integrate.md#mac-tools). Use MCP for screenshots and input. Opt in to [live audio and authorized image previews](docs/live-agent.md) separately. |

## Quick start

The standalone Mac app runs independently of the Qwen experiment. From the checkout above, build with Swift 6 and the macOS SDK on macOS 14+.

```sh
Support/build-app
open .build/OpenSkydive.app
```

Click **Choose agent or session**. Pick an idle conversation in an installed, signed-in Codex or Claude Code client, or start a temporary chat. Turn on the mic and ask the agent to read a test document’s title.

**Before sharing**, hide sensitive windows. Your agent and its provider may see the entire main display. Quick actions are enabled by default under **Voice**. Click **Revoke** to keep talking without desktop control, or turn off the mic to stop. Completed inputs can remain. [Permissions](docs/GUIDE.md) · [Session privacy](docs/session-link.md)

## Architecture

The Mac adapters normally send transcripts and tool images. The TypeScript runtime manages drafts and receipts. Both are separate from the Qwen inference benchmark. [Runtime](Runtime/README.md) · [Swift code map](docs/ARCHITECTURE.md) · [Inference kernel](research/omni/) · [Release notes](CHANGELOG.md)

[MIT](LICENSE) · Independent project, unaffiliated with OpenAI.
