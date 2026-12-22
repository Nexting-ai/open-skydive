<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

**给你正在用的 Agent 加上听你说话、看屏幕和操作 Mac 的能力。** 选一个已有的 Codex 或 Claude Code 会话，或者接入自己写的 Agent。你可以在它工作时改口、叫停或接管。原来的模型和对话继续用，OpenSkydive 负责收音、看屏授权和执行操作。

[接入自己的 Agent](#接入自己的-agent) · [在 Mac 上试用](#在-mac-上试用) · [自己部署推理内核](#自己部署推理内核) · [与 Skydive 还有多大差距](#与-skydive-还有多大差距)

<p align="center">
  <img src="docs/floating-zh.gif?v=voice-control" width="820" alt="说一句话，给幻灯片换上雪山封面、居中标题，然后开始放映。">
  <br><sub>一句话，三次点击。演示用的是 Mac 测试应用、合成语音和按规则执行的 ACP 客户端。<a href="docs/voice-demo.md">演示原理</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control">视频</a></sub>
</p>

我们对标 [Skydive](https://openai.com/index/meet-skydive/) 边听、边看、边操作的体验。官方模型在操作时持续接收桌面视频和语音。当前内置的 Agent 主要接收听写文字和工具返回的图片。自建 Agent 可以接收实时音频和画面预览，能否在你说话时持续推理取决于接入的模型。

## 接入自己的 Agent

**能改 Agent 的主循环**，先跑[这个 TypeScript 示例](Runtime/example.ts)。任意平台装好 Node.js 22.18 以上版本就能试，无需装依赖、登录账号或授权桌面。

```sh
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
node --experimental-strip-types Runtime/example.ts
```

预期输出 `Blue cancelled. Green draft reused. Receipt: applied 1: Green`。用户说“选蓝色……改成绿色”，旧计划作废，只执行一次绿色操作。示例模拟了转写、规划和设备。换成自己的实现后，边说边预判，定稿后由宿主复核授权和目标再执行。已经发出的动作即使晚到也会保留回执。

[逐步接入](docs/integrate.zh-CN.md) · [TypeScript 接口](Runtime/README.md) · [SwiftPM AssistantCore](Package.swift)

**已经支持 MCP**，可以直接用 Mac 上的工具。在 Mac 上进入仓库根目录，用 Python 3 跑下面两行。这个[最小客户端](examples/mcp_demo.py)会连接真实的 MCP 工具进程，向虚拟便签写入 `Sky42`，核验结果后停止。全程不需要账号、模型或桌面权限。

```sh
swift build --product OpenSkydive
python3 examples/mcp_demo.py "$(swift build --show-bin-path)/OpenSkydive"
```

看到 `Offline note verified: Sky42` 和 `opensky_stop stopped` 就接通了。接下来[生成 MCP 配置，把工具注册到自己的 Agent](docs/integrate.zh-CN.md)。

| 希望 Agent 做什么 | 接入方式 |
| --- | --- |
| 看屏、点击、输入 | [通过标准输入输出连接 MCP](docs/integrate.zh-CN.md#3-操作真实窗口)。先取图，带一次性画面编号执行，重新观察核验结果，结束时释放权限。 |
| 把口述指令交给某个会话 | [订阅语音事件](docs/agent.md#给自己的客户端增加语音直连)。绑定一个会话，依次处理指令、打断和停止。仅注册工具不会收到语音。 |
| 边操作边接收音频和画面 | [实现 ACP 音频与 MCP 预览扩展](docs/live-agent.md)。单独开启实时音频和画面授权。预览图不能直接用来点击。 |

## 在 Mac 上试用

需要 **macOS 14 以上、Swift 6 和 macOS SDK**。先安装并登录 Codex 或 Claude Code。用现有会话无需租 GPU，也无需再启动一个大模型。已下载仓库可以从 `Support/build-app` 开始。

```sh
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

1. 点悬浮条的「选 Agent 或会话」，选择一个空闲会话或点「新会话」开启临时聊天。先让原客户端完成手头的任务。
2. 开麦说「打开浏览器」。这是本机快捷操作。想验证 Agent 是否真的接通，可以打开一份无敏感内容的测试文档，请它读出标题，再看它的回复。
3. 点「撤销」可收回电脑控制权，继续聊天。说「停止」或关麦结束。已经发出的按键和点击无法靠喊停撤回。

**开麦前请收起敏感窗口和通知。** Agent 及其模型服务商可能看到整个主屏，Agent 可以操作前台应用。缺少权限时按 macOS 提示开启。旁人说话也可能触发指令。[权限与常见问题](docs/GUIDE.zh-CN.md) · [会话如何接续](docs/session-link.md#本机接续)

## 一句话里改口会怎样

一般任务交给原 Agent。在 macOS 26 以上使用本机听写时，[快速操作](docs/live-agent.md#quick-actions)可以复用 Agent 已找到的控件。此功能默认开启，开麦前可在「语音」里调整。例如，先让 Agent 标记「日报」和「月报」，再说「勾选日报，不对，改成月报」。如果赶在派发前改口，应该只勾选月报。执行前 Mac 会检查会话、目标和焦点。[查看成功和听错的例子](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Product/voice-revisions)

Claude Code 接收文字和工具图片。在 macOS 26 以上，明确支持音频的 Codex 模型还可按轮接收对应录音。[输入格式](docs/live-agent.md) · [代码结构与测试](docs/ARCHITECTURE.zh-CN.md) · [直连模型](docs/GUIDE.zh-CN.md)

也可以[单独直连 Realtime](docs/continuous-control.md)，向兼容服务发送语音和抽样画面。该模式另开连接，单独授权和计费，不读取已有 Agent 聊天。

## 自己部署推理内核

如果用户还在说话，模型能不能提前准备动作，听到改口再修正？[Omni 推理内核](research/omni/README.zh-CN.md)将分段音频和变化的画面交给同一个 Qwen2.5-Omni-7B。它独立于 Mac 应用运行，目前操作虚拟数字键盘。

```sh
cd research/omni
python3 -m openskydive_omni demo
```

用 Python 3.11 以上版本即可离线回放已有决策，观察模型如何把按键从 6 改成 7，以及为什么需要单独拦截停止指令。想用新音频实际运行模型，请看 [Linux 单卡 H200 部署指南](research/omni/DEPLOY.zh-CN.md)，包含输入检查、权重准备和运行命令。仓库不含模型权重，也不提供托管推理服务。

## 与 Skydive 还有多大差距

**任务进行中，画面突然出现新目标，Agent 多快能点对？** [OpenAI 蓝块演示](https://player.vimeo.com/video/1255220650?h=bb4965e9e1)里，Skydive Fastest 一分钟命中 322 次，平均 178 毫秒。[我们用相同目标顺序做的历史回放](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.0/Product/latency/README.md)里，Codex 和 Claude Code 通过工具逐张看图，一分钟各命中 5 次。两边输入方式和运行环境不同，仍缺同机实测。

另一个问题是**说完话多久执行**。170 毫秒是我们给这项测试设的目标。虚拟按键、按颜色找蓝块、模型理解新画面分别计分。[Skydive 对标报告](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.0/Skydive/README.zh-CN.md) · [本地颜色识别测试](https://nexting-ai.github.io/open-skydive/blue-grid/) · [Omni 实验及停止失败记录](https://github.com/Nexting-ai/open-skydive-bench/blob/v0.2.0/Omni/REPORT.zh-CN.md)

## 更多资料

[使用指南与常见问题](docs/GUIDE.zh-CN.md) · [版本记录](CHANGELOG.md) · [技术文章](https://nexting-ai.github.io/open-skydive/zh/) · [Nexting](https://nexting.ai/)

[MIT 许可](LICENSE) · 独立开源项目，与 OpenAI 无隶属关系。
