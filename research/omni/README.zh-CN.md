# OpenSkydive Omni 推理内核

[English](README.md) · [部署与运行](DEPLOY.zh-CN.md) · [实验报告](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/REPORT.zh-CN.md) · [Mac 应用](https://github.com/Nexting-ai/open-skydive/blob/main/README.zh-CN.md)

**用户还在说话，模型能不能先准备动作，听到改口后再修改？** 这个 Python 实验把连续语音和变化的图像交给同一个 Qwen2.5-Omni 模型。模型可以多次修改动作建议，提交后再读取结果。实验保留原始模型权重，全程没有重训。

目前只操作内存中的数字键盘。数字代表按键，`X` 代表停止。模块没有访问麦克风、截屏或控制系统键鼠的接口。它和 Mac 应用、Claude Code、Codex 独立运行。

| 想做什么 | 从哪里开始 | 所需环境 |
|---|---|---|
| 看一次真实的改口和停止失败 | [下方回放](#离线回放) | Python 3.11 以上 |
| 独立复算 108 项成绩 | [评测仓库](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/README.zh-CN.md) | Python 3.11 以上 |
| 用新语音运行模型 | [部署指南](DEPLOY.zh-CN.md) | Linux、单张 H200、自备合成 WAV |
| 接入自己的实验程序 | [流式接口](#接入自己的实验程序) | 推理依赖和本地权重 |

## 离线回放

无需安装第三方库，也不需要显卡、账号或模型。

```sh
git clone --depth 1 --branch codex/omni-kernel https://github.com/Nexting-ai/open-skydive.git
cd open-skydive/research/omni
python3 -m openskydive_omni demo
```

画面左边是 **6**，右边是 **7**。用户先说“点左边，哎不对，改点右边”，随后单独说“停止”。

| 输出 | 含义 |
|---|---|
| `draft_changes` → 6、7、6、7 | 模型改了三次主意。若把第一条建议直接拿去操作，就会点错。 |
| `model_only_keys` → 7、7 | 改口成功。但听到“停止”后，模型又按了一次 7。 |
| `guard_replay_keys` → 7 | 单独回放时，本地停止识别器拦下第二次按键。 |
| `after_stop` → blocked | 演示再尝试按一次，键盘拒绝执行。 |

[随包片段](openskydive_omni/data/correction.json)摘自[第一轮流式记录](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/results/1-stream.json)及[停止保护回放](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/results/guard-replay.json)，编号 `6cac3be468e30c94`。命令用历史事件检验按键规则，没有重新识别语音或运行模型。

## 内核怎样工作

1. [音频前端](openskydive_omni/audio_front.py)每次接收 20 毫秒的原声，复用稳定的频谱列。由于音频编码器采用双向注意力，当前语段仍需重新编码，长句会增加计算量。
2. [模型](openskydive_omni/kernel.py)记住上一帧和当前帧，把临时预测放在稳定上下文之后。新输入到达时，复核上一候选和结束符，再回滚临时缓存。只有实际按下的键才写回记录。
3. [调度器](openskydive_omni/runner.py)给每次修订编号。新语音和新画面可让旧候选失效。只有一个工作线程写模型缓存，处理不过来时最多保留最新两张待处理画面。
4. [停止识别器](openskydive_omni/guarded.py)可以否决动作，不能代替模型选键。[键盘](openskydive_omni/safety.py)每段语音最多提交一次。手动停止可以独立撤销后续执行权限，已经发生的按键会保留。

| 模式 | 何时开始推理 | 模型接收 |
|---|---|---|
| `stream`，默认 | 讲话中约每 160 毫秒，以及首个安静包 | 原声与图像 |
| `pause` | 首个安静包，恢复讲话就撤销旧候选 | 原声与图像 |
| `native` | 连续六个安静包后 | 原声与图像 |
| `text` | 本地识别器输出完整转写后 | 转写与图像 |

四种模式都先等连续六个安静包确认语音结束，全部启用本地停止保护。振幅阈值容易受环境噪声、长停顿和旁人讲话影响。模块无法辨认说话人身份。

## 接入自己的实验程序

按[部署指南](DEPLOY.zh-CN.md)载入一次模型，之后可以依次创建多个独立任务。下例由宿主按时间顺序提供图像与音频。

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
    return session.drain()  # 包括退出过程中到达的回执
```

- 先送一张 PIL 图片，每边最多 1024 像素。每秒至少刷新两次，目标变化时立即更新。相同画面只刷新有效期。每张图最多有效一秒，宿主可用相对会话起点的 `valid_until_ms` 指定更早的截止时间。
- 每 20 毫秒发送 640 字节，格式为 16 kHz 单声道、小端有符号 16 位 PCM。语音结束后继续送入静音包。关闭会话会取消未提交的动作。单个任务最多五分钟。
- 由同一个输入端按顺序传入画面和语音。用户接管时可从另一线程调用 `session.stop()`。同时到达的输入可能收到 `SessionClosed`。退出会话时等工作线程结束并报告异常。
- `prediction` 只是建议，不能直接连接键鼠。`apply` 是虚拟按键，`readback` 是实际状态，`receipt_committed` 表示回执已经写回模型。真实应用还需要权限、焦点、目标校验和独立结果核验。

[接口源码](openskydive_omni/runtime.py) · [一次加载对比四种模式](examples/compare.py) · [并发与中断测试](tests/test_runtime.py)

## 怎么理解 130 毫秒

一张 H200 将同一条普通话合成音轨重复三次，四句之间间隔 800 毫秒。流式组第二至第四句从说完到虚拟按键的中位数为 **130.137 毫秒**，9 次均在 170 毫秒内且回读正确。单独的停止任务里，无保护模型 **3 次全部失败**。后续本地保护回放拦住了 3 次多余按键。

这份[历史结果](https://github.com/Nexting-ai/open-skydive-bench/blob/codex/omni-evidence/Omni/REPORT.zh-CN.md)不含真实桌面、网络和实时保护开销。当时也没有 `pause` 模式以及新版的队列和画面过期规则。新版尚未在完整模型上重测，无法用这份成绩推断真实用户体验或官方 Skydive 的速度。

## 开发与贡献

```sh
python3 -B -m unittest discover -s tests -v
bash setup/install.sh --check-lock
```

最小环境会标记跳过需要推理依赖的测试。在单独的 Python 3.11 环境中运行 `python3 -m pip install '.[inference]'` 后重跑，可进行完整 CPU 测试。测试使用程序生成的信号和模拟模型，不下载权重。修改调度策略请同时覆盖旧结果晚到、手动停止、已执行动作回执这三种情况。

项目代码采用 [MIT 许可](LICENSE)。[Qwen](https://huggingface.co/Qwen/Qwen2.5-Omni-7B) 与 [Zipformer](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20) 权重单独下载，遵循各自上游条款。可参考 [Qwen 技术报告](https://arxiv.org/abs/2503.20215)与 [OpenAI 对 Skydive 的公开说明](https://openai.com/index/meet-skydive/)。本项目为独立实现。
