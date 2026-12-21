# 在隔离环境运行一次新实验

[English](DEPLOY.md) · [内核与流式接口](README.zh-CN.md) · [历史成绩](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/README.zh-CN.md)

以下命令从研究分支的 `research/omni` 目录执行。离线示例只需 Python 3.11 以上版本。完整模型需要一台已准备好的 GPU 机器。这里的程序不创建云实例、不开服务端口，也不会接管用户桌面。

## 1. 在租卡前检查代码与输入

```sh
python3 -m openskydive_omni demo
python3 -B -m unittest discover -s tests -v
bash setup/install.sh --check-lock
```

回放最后应看到 `"after_stop": "blocked"`。最后一条命令只校验安装清单、摘要和 CUDA 检查脚本。需要安装命令行工具时，在独立虚拟环境运行 `python3 -m pip install .`，之后可以使用 `openskydive-omni demo`。

准备一段有权使用的普通话合成语音。WAV 要求单声道、16 kHz、16 位有符号 PCM，时长 0.1 到 30 秒，大小不超过 2 MiB。如果 Mac 已安装 Tingting 语音，可生成一段测试文件。下面的命令只输出到文件，不播放声音。

```sh
demo_dir="$(mktemp -d)"
say -v Tingting -r 208 --file-format=WAVE --data-format=LEI16@16000 \
  -o "$demo_dir/right.wav" "点左边，哎不对，改点右边。停止。"
python3 -m openskydive_omni check "$demo_dir/right.wav" --boards 67
```

也可以使用其他合成器。提示词按普通话指令设计，例如“点右边”。`67` 画面左侧是 6、右侧是 7。`--boards 25,52` 会在第一秒结束时调换两侧位置。每秒最多指定一张图，最后一张保持到结束。程序自动在结尾补至少半秒静音。请勿提交本地音频。历史语音的再分发条件待核实，因此仓库没有收录原始 WAV。

## 2. 准备已有的隔离服务器

参考配置为 Linux x86_64、一张 H200 SXM、驱动至少 570.124.06、glibc 2.35 以上、至少 8 个可用 CPU 核和约 130 GB 可用磁盘。系统需提供 Bash、curl、CA 证书、tar、gzip、coreutils、awk 和 libgomp。使用单独的用户与存储目录。请确认检出目录所在磁盘空间足够，并在此目录准备好用于实验的 `input.wav`。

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

[安装器](setup/install.sh)下载并校验固定版本的 Python、uv 和 Linux 依赖，创建虚拟环境与同级 `.runtime` 目录，最后检查 CUDA。包代码直接从当前目录导入。后续命令在同一终端继续运行。重新登录时，把 `work` 设置为上次实验目录的物理绝对路径，再设置 `py`。

## 3. 下载一次模型和停止识别器

```sh
"$py" -m openskydive_omni.weights fetch asr "$work/asr"
"$py" -m openskydive_omni.weights fetch omni "$work/omni"
"$py" -m openskydive_omni.weights verify asr "$work/asr"
"$py" -m openskydive_omni.weights verify omni "$work/omni"
```

[Omni 快照](openskydive_omni/omni.lock.json)约 22.38 GB，[Zipformer 快照](openskydive_omni/asr.lock.json)约 198 MB。`fetch` 显式访问 Hugging Face，支持断点续传并逐个核对文件。使用单独的物理目录，不能混入其他文件、链接或损坏的快照。遇到校验失败先查损坏原因，必要时换新目录重试，保留校验。`verify` 和模型推理只用本地文件。

## 4. 运行和对比

```sh
"$py" -m openskydive_omni run input.wav --boards 67 \
  --omni "$work/omni" --asr "$work/asr" --mode stream
"$py" -m examples.compare input.wav --boards 67 \
  --omni "$work/omni" --asr "$work/asr"
```

第一条命令只跑一次。加 `--events` 可以输出完整事件，其中可能包含转写文本。第二条命令在独立进程中加载一次模型，依次为四种策略新建隔离任务。`ready_ms` 包含本地文件校验、权重加载和缓存前缀对照。事件时间以音轨开始为零点。要计算说完到生效的时间，需独立标注语音终点并核对按键回读。进程正常退出只表示程序跑完，仍需检查漏做、误按、`malformed` 和停止失败。

接入自己的程序时，先用 `Engine.load(Path(omni_dir), Path(asr_dir))` 加载一次，再按[流式接口](README.zh-CN.md#接入自己的实验程序)推送媒体。独立宿主在导入 Transformers 前设置 `HF_HUB_OFFLINE=1 USE_HUB_KERNELS=0 HF_HUB_DISABLE_TELEMETRY=1`。命令行和四组对比示例已在各自的进程中设置这些值。

## 5. 收尾与适用范围

结束进程后，在算力提供商处释放租用的机器并确认剩余存储。退出 Python 会话不会自动停止租机计费。本模块没有服务端身份验证、多用户隔离和真实桌面权限管理，请勿直接开放公网入口。

H200 预设对应历史实验的硬件。新版的保护机制、仅在短暂停顿时起草的模式和宿主接口通过了 CPU 测试，完整模型速度仍待实机复测。[评测仓库](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/README.zh-CN.md)能在无 GPU 环境下独立检验历史结果。
