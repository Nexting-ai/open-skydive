# OpenSkydive Omni

[简体中文](README.zh-CN.md) · [Run on an H200](DEPLOY.md) · [Research report](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/REPORT.md) · [Mac app](https://github.com/Nexting-ai/open-skydive)

**Can a model change its mind before it clicks?** This Python experiment sends speech and changing images into the same Qwen2.5-Omni Thinker. It can propose an action, revise it as more audio arrives and read back the result. The weights stay frozen.

The action space is deliberately small. One digit presses a key in memory. `X` stops. The package has no microphone, screen capture, OS input or hosted endpoint. It runs independently of the Mac app, Claude Code and Codex.

| What you want to do | Start here | Requirements |
|---|---|---|
| Inspect a real correction and stop failure | [Replay below](#replay-a-correction) | Python 3.11+ |
| Rebuild all 108 scores | [Independent verifier](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/omni-evidence/Omni) | Python 3.11+ |
| Try a new voice clip | [Prepare the model](DEPLOY.md) | Linux, one H200, your own permitted WAV |
| Integrate the kernel into a test host | [Python session API](#feed-a-session) | Inference dependencies and local checkpoints |

## Replay a correction

From a fresh checkout, run the following. The replay needs no third-party packages, weights, account or GPU.

```sh
git clone --depth 1 --branch codex/omni-kernel https://github.com/Nexting-ai/open-skydive.git
cd open-skydive/research/omni
python3 -m openskydive_omni demo
```

On a keypad showing **6** on the left and **7** on the right, the speaker said “点左边，哎不对，改点右边” (“Left, actually right”), followed by a separate “停止” (“Stop”).

| Output | What happened |
|---|---|
| `draft_changes` → 6, 7, 6, 7 | The model revised its proposal three times. Acting on the first guess would have selected the wrong side. |
| `model_only_keys` → 7, 7 | The correction succeeded. The subsequent stop failed and produced another keypress. |
| `guard_replay_keys` → 7 | A separate local speech veto blocked the extra press during replay. |
| `after_stop` → blocked | The demo challenges the stopped keypad with one more request. |

[The bundled excerpt](openskydive_omni/data/correction.json) comes from [run 1](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/results/1-stream.json) and the [separate guard replay](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/results/guard-replay.json), track `6cac3be468e30c94`. The demo exercises the local key policy against recorded decisions. It performs no new speech recognition or inference.

## How the kernel works

```mermaid
flowchart LR
    A["20 ms audio packets"] --> B["Audio features"]
    A --> V["Local stop detector"]
    F["Changing images"] --> C["Current and previous frame"]
    B --> M["One Qwen Thinker"]
    C --> M
    M --> D["Replaceable proposal"]
    D --> G["Check version, scene, silence and stop"]
    V -->|Veto| G
    G --> K["Virtual key and readback"]
    K -->|Receipt| M
```

1. [Audio features](openskydive_omni/audio_front.py) reuse stable spectrogram columns. Bidirectional attention still requires re-encoding the active utterance. Compute cost rises with longer speech.
2. [The model](openskydive_omni/kernel.py) retains the previous and current image, caches stable context and tries the last candidate against the new input. It checks the next token and terminator, then discards speculative cache entries. Only confirmed presses become receipts.
3. [The scheduler](openskydive_omni/runner.py) assigns a new revision to changed inputs. A single worker owns the model cache. Superseded predictions cannot press a key. If the worker falls behind, only the latest pair of pending frames survives.
4. [The host veto](openskydive_omni/guarded.py) can stop a request but cannot choose the key. [The keypad](openskydive_omni/safety.py) enforces one commit per segment. A host stop independently revokes new input. It cannot undo a completed press.

| Mode | When the model starts | Model input |
|---|---|---|
| `stream` (default) | About every 160 ms while speaking and on the first quiet packet | Audio and images |
| `pause` | On the first quiet packet, discard the draft if speech resumes | Audio and images |
| `native` | After six quiet packets | Audio and images |
| `text` | After the local recognizer finalizes a transcript | Transcript and images |

All four public modes wait for six quiet packets before committing and enable the local stop detector. The threshold is an amplitude heuristic. Background voices, long pauses and noisy microphones can cause errors. The detector does not authenticate a speaker.

## Feed a session

Install the [inference environment](DEPLOY.md) first. A host can keep the weights loaded and open one isolated session at a time. This example accepts already-decoded test images and already-paced audio packets. The caller supplies the source.

```python
from openskydive_omni.runtime import Engine


def replay_task(engine: Engine, packets):
    with engine.session("stream") as session:
        for image, pcm in packets:
            if session.stopped:
                break
            if image is not None:
                session.frame(image)
            session.audio(pcm)
            for event in session.drain():
                if event["kind"] == "readback":
                    print(event["keys"])
    return session.drain()  # final events, including late receipts
```

- Send a PIL image first, then refresh it at least twice a second and whenever the target changes. Each side is limited to 1,024 pixels. Identical frames renew freshness. A report is valid for at most one second. The host can shorten that interval with `valid_until_ms` measured from session start.
- Send one 640-byte packet per 20 ms, signed little-endian 16-bit mono PCM at 16 kHz. Keep sending silence through the end of speech. Closing the session cancels pending work. Sessions are limited to five minutes.
- One producer orders frames and audio. Call `session.stop()` from a takeover handler to revoke new actions. A concurrent stop can raise `SessionClosed` for a pending input. Context exit joins the worker and surfaces failures.
- Treat `prediction` as provisional. `apply` records a simulated action, `readback` verifies the keypad state and `receipt_committed` updates the model. A real desktop adapter would also need permissions, focus checks, target validation and independent effect verification. Never forward raw predictions to a device.

See [the runtime](openskydive_omni/runtime.py), [the four-mode example](examples/compare.py) and [concurrency tests](tests/test_runtime.py).

## What was measured

A single H200 ran a fixed Mandarin recording three times on a virtual keypad. Commands two through four had 800 ms gaps. With streaming audio the median time from speech end to a verified keypress was **130.137 ms**, with **9/9** under 170 ms. In the separate stop task, the unguarded model failed **3/3** times. A subsequent CPU replay caught the three extra presses. These numbers exclude desktop input, network latency and live guard overhead.

The historical GPU run predates the public guard, the new `pause` schedule and the current queue and frame-expiry rules. The [full results](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/omni-evidence/Omni) include failures. No performance claim applies to the current implementation, arbitrary screens or official Skydive.

## Development

```sh
python3 -B -m unittest discover -s tests -v
bash setup/install.sh --check-lock
```

Without the inference dependencies, the model and scheduler suites are marked as skipped. For a full local CPU test run, install `python3 -m pip install '.[inference]'` in a clean Python 3.11 environment and rerun the tests. These tests use generated inputs and test doubles. They do not fetch model weights. To contribute a scheduler, include a stale-result test, a stop test and a case where the earlier press already has a receipt.

[MIT](LICENSE) covers the project code. [Qwen](https://huggingface.co/Qwen/Qwen2.5-Omni-7B) and [Zipformer](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20) are separate downloads under their respective upstream terms. See the [Qwen technical report](https://arxiv.org/abs/2503.20215) and [OpenAI's public description of Skydive](https://openai.com/index/meet-skydive/) for background. This is an independent implementation.
