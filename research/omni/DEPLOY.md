# Run a new experiment

[中文](DEPLOY.zh-CN.md) · [Kernel and session API](README.md) · [Historical experiment](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/omni-evidence/Omni)

Use a fresh checkout of the research branch and run the commands below from `research/omni`. The demo uses Python 3.11+ only. Running the real model requires a separately provisioned GPU. The commands never create a cloud instance, open a service port or request access to your desktop.

## 1. Check the checkout before reserving hardware

```sh
python3 -m openskydive_omni demo
python3 -B -m unittest discover -s tests -v
bash setup/install.sh --check-lock
```

The demo should end with `"after_stop": "blocked"`. The last command verifies the Linux dependency manifest, hashes and smoke test. It installs nothing. For a local install of the offline CLI, use a fresh virtual environment and run `python3 -m pip install .`. The installed entry point is `openskydive-omni demo`.

Prepare a synthetic Mandarin WAV you can use locally. Use mono 16 kHz, signed 16-bit PCM, 0.1–30 seconds and at most 2 MiB. For example, on a Mac with the Tingting voice already installed, write a new file in a fresh directory. The command writes audio to disk without playing it.

```sh
demo_dir="$(mktemp -d)"
say -v Tingting -r 208 --file-format=WAVE --data-format=LEI16@16000 \
  -o "$demo_dir/right.wav" "点左边，哎不对，改点右边。停止。"
python3 -m openskydive_omni check "$demo_dir/right.wav" --boards 67
```

A file made with another permitted synthesizer works too. The language prompt expects Mandarin, for example “点右边” (“press the right key”). The test board `67` has 6 on the left and 7 on the right. In `--boards 25,52` the sides swap at one second. Specify at most one board per second of source audio. The final image stays visible through at least 500 ms of added silence. Keep local recordings out of Git. The original synthetic WAVs used for the historical measurements are excluded pending redistribution clearance.

## 2. Prepare an existing isolated host

Use Linux x86_64, one H200 SXM, a driver at least 570.124.06, glibc 2.35+, at least 8 available CPU cores and about 130 GB of free local disk. Include Bash, curl, CA certificates, tar, gzip, coreutils, awk and libgomp. Use a dedicated account and storage. Ensure the current directory is on a volume with enough space. Start with your synthetic file available as `input.wav` in this directory on that host.

```sh
set -eu
root="$(pwd -P)/runs"
mkdir -p "$root"
work="$(mktemp -d "$root/omni.XXXXXXXX")"
bash setup/install.sh "$work/venv"
py="$work/venv/bin/python"
"$py" -m openskydive_omni check input.wav --boards 67
"$py" -B -m unittest discover -s tests -v
```

The [installer](setup/install.sh) downloads pinned Python, uv and Linux wheels, creates the new virtual environment plus a sibling `.runtime` directory and runs a CUDA smoke test. The source checkout supplies the package. Use the same shell for the remaining commands. To reuse a prepared environment in a new shell, set `work` to its absolute path and set `py` again.

## 3. Fetch only the two required models

```sh
"$py" -m openskydive_omni.weights fetch asr "$work/asr"
"$py" -m openskydive_omni.weights fetch omni "$work/omni"
"$py" -m openskydive_omni.weights verify asr "$work/asr"
"$py" -m openskydive_omni.weights verify omni "$work/omni"
```

The [Omni snapshot](openskydive_omni/omni.lock.json) is about 22.38 GB. The [Zipformer snapshot](openskydive_omni/asr.lock.json) is about 198 MB. The explicit fetch commands contact Hugging Face. They resume incomplete transfers, validate pinned file hashes and reject unrelated entries, links or damaged snapshots. Use physical paths and dedicated directories. If a partial file fails validation, inspect it and retry in a fresh directory. Never bypass a hash failure. Verification and inference use local files.

## 4. Run and compare

```sh
"$py" -m openskydive_omni run input.wav --boards 67 \
  --omni "$work/omni" --asr "$work/asr" --mode stream
"$py" -m examples.compare input.wav --boards 67 \
  --omni "$work/omni" --asr "$work/asr"
```

The first command runs a single clip. Add `--events` only if you want the full trace, which can include transcripts. The second loads the model once in its own process and runs all four schedules with fresh task state. `ready_ms` covers local snapshot checks, model loading and cached-versus-full prefix checks. Times in the new runs are relative to the clip start. Use independent speech-end labels and state readbacks for a latency measurement. A successful process exit only means the run completed. Check for incorrect keys, misses, `malformed` outputs and stop failures.

To embed, call `Engine.load(Path(omni_dir), Path(asr_dir))` once and follow the [session API](README.md#feed-a-session). In a dedicated host process, set `HF_HUB_OFFLINE=1 USE_HUB_KERNELS=0 HF_HUB_DISABLE_TELEMETRY=1` before importing Transformers. The CLI and comparison example set these flags for their own process.

## 5. Finish

Stop the process, release any rented compute and check for retained disks with your provider. Closing a session does not release a rented server. Never expose this research package directly to the internet. It has no authentication, multi-tenant isolation or desktop permission layer.

The H200 preset reflects the hardware used for the archived experiment. The guarded package, pause-only mode and host API have CPU tests. They still require a new full-model GPU run before publishing latency claims. The [independent verifier](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/README.md) audits recorded results without that hardware.
