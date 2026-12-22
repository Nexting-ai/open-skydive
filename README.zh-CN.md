<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

**能不能让同一个模型边听、边看画面，在你改口时改掉它准备执行的动作？** OpenSkydive 把 [Skydive](https://openai.com/index/meet-skydive/) 的这一交互拆成可复现的推理实验。你可以在自己的 GPU 上运行，也可以给现有 Agent 接入语音和电脑操作工具。

[回放模型决策](#自己部署推理内核) · [GPU 部署](research/omni/DEPLOY.zh-CN.md) · [接入自己的 Agent](#接入自己的-agent) · [在 Mac 上试用](#在-mac-上试用)

## 模型听到改口后做了什么

画面左边是 **6**，右边是 **7**。用户说“点左边，哎不对，改点右边”。[第一轮记录](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.1/Omni/results/1-stream.json)里，模型依次提出 **6 → 7 → 6 → 7**，最终只按了 7。用户接着说“停止”，模型又按了一次 7。这次停止计为失败。

我们改了 **Qwen2.5-Omni-7B 推理内核发起计算的时机**。两组权重、音频和画面相同。整句组等确认说完才送入原声，流式组用已收到的音频提前预测，检测到首个安静包时做最后一次预测。模型自己选键，虚拟键盘等确认说完才执行。

| 说完到正确按键的中位数 | 第二句 | 第三句 | 第四句 | 170 毫秒内做对 |
| --- | ---: | ---: | ---: | ---: |
| 整句原声 | 174.2 毫秒 | 173.1 毫秒 | 162.1 毫秒 | 3/9 |
| 流式原声 | 130.1 毫秒 | 130.5 毫秒 | 119.9 毫秒 | 9/9 |

逐句配对后，等待时间缩短的中位数为 **43.6 毫秒**。两组最后一次推理本身都用了约 42 至 44 毫秒。流式组提前开始计算，利用了等待静音确认的时间。两组改口都成功 3/3，**停止都成功 0/3**。

成绩来自一张 H200 和虚拟数字键盘。同一段四句合成普通话重复三轮，句间隔 800 毫秒。九次后续指令都等说完才按键。真实桌面、任意任务和官方 Skydive 同场表现尚未验证。[查看计时、失败样本和计算开销](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.1/Skydive/README.zh-CN.md)

## 自己部署推理内核

先用 Python 3.11 以上版本回放记录，无需权重、GPU 或账号。

```sh
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
(cd research/omni && python3 -m openskydive_omni demo)
```

输出中的 `draft_changes` 是候选变化，`model_only_keys` 是实际按键，`extra_keys_on_stop` 是喊停后多按的键。要用新音频跑推理，请看 [Linux 单卡部署指南](research/omni/DEPLOY.zh-CN.md)。当前软件包另有独立停止保护，上述历史实测未开启它。

## 接入自己的 Agent

| 你能修改的部分 | 从哪里开始 |
| --- | --- |
| 模型服务 | 用 [Omni 接口](research/omni/README.zh-CN.md#接入自己的实验程序)送入音频和图像，查看候选变化，读取虚拟键盘回执。 |
| Agent 主循环 | [嵌入 TypeScript 模块](docs/integrate.zh-CN.md)，提供自己的规划器、转写和已授权画面，在原会话中保留已完成的动作。 |
| 现有 MCP 或 ACP 客户端 | [连接 Mac 工具](docs/integrate.zh-CN.md#mac-工具)。MCP 提供看屏和输入工具。实时音频、画面预览需要[单独接入和授权](docs/live-agent.md)。 |

## 在 Mac 上试用

Mac 应用和 Qwen 实验独立运行。需要 macOS 14 以上、Swift 6 和 macOS SDK。在上面的仓库根目录执行下面两行。

```sh
Support/build-app
open .build/OpenSkydive.app
```

在悬浮条点「选 Agent 或会话」，选择本机已登录的 Codex 或 Claude Code 的空闲会话，或者开一个临时会话。开麦后可以请它读出测试文档的标题。

**开麦前请收起敏感窗口和通知。** Agent 及其服务商可能看到整个主屏。「语音」中的快速操作默认开启。点「撤销」可收回电脑控制权、继续聊天。关麦结束会话，已执行的输入可能保留。[权限和常见问题](docs/GUIDE.zh-CN.md) · [会话隐私](docs/session-link.md#本机接续)

## 架构

Mac 适配器主要交付转写和工具图片，TypeScript 模块管理草稿与回执。两者均未参与上面的模型推理计分。[主循环接口](Runtime/README.md) · [Swift 源码结构](docs/ARCHITECTURE.zh-CN.md) · [推理内核](research/omni/README.zh-CN.md) · [版本记录](CHANGELOG.md)

[MIT 许可](LICENSE) · 独立开源项目，与 OpenAI 无隶属关系。
