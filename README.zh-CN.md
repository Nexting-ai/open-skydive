<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive 是给现有 Agent 加上**语音和电脑操作能力的开源模块（Harness）**。我们的目标是让你用任何 Agent 操作 Mac，都能像使用 Skydive 一样自然。选中 [Codex 或 Claude Code 的已有会话](docs/session-link.md)，直接说出需求，执行途中也可以改口。[其他 Agent 可以通过 MCP 或 ACP 接入](docs/agent.md)。

OpenSkydive 负责收音、把语音转换成所选 Agent 能接收的格式，并在 Mac 上管理看屏、点击和输入。原来的 Agent 保留对话上下文，继续负责理解和决策。无需再启动一个大模型。

<p align="center">
  <img src="docs/floating-zh.gif?v=voice-control" width="820" alt="把封面换成雪山，标题居中，然后开始放映。">
</p>

<p align="center"><a href="#快速开始">快速开始</a> · <a href="docs/GUIDE.zh-CN.md">使用指南</a> · <a href="#架构与源码">架构与源码</a> · <a href="#蓝块点击速度对比">速度对比</a></p>

## 快速开始

需要 macOS 14+、Swift 6 和 macOS SDK。

```bash
git clone https://github.com/Nexting-ai/open-skydive.git &&
cd open-skydive &&
Support/build-app && open .build/OpenSkydive.app
```

1. 点悬浮条的 **选 Agent 或会话**，在 Codex 或 Claude Code 旁点 **新会话**。
2. 点麦克风，说 **「打开浏览器」**。停顿后自动发送，说 **「停止」** 结束。

开麦后，Agent 及其模型能看到整个主屏，并能操作前台应用。点 [**撤销**](docs/session-link.md#本机接续) 可收回控制权，继续聊天。

## 接入你自己的 Agent

| 接入方式 | OpenSkydive 0.8.7 |
| --- | --- |
| 本机语音或键盘 | 在本机识别语音和文字。可以先指向目标，确认后再点击或输入。 |
| 自选视觉模型 | [配置兼容的 Chat Completions 接口](docs/GUIDE.zh-CN.md#接入视觉模型)。每张截图单独授权。 |
| Codex、Claude Code | [新建或接续会话](docs/session-link.md#本机接续)，用语音[点击或输入](docs/session-link.md#本机快操作)。 |
| 其他 Agent | [接入 MCP 工具或 ACP 语音](docs/agent.md)。屏幕和键鼠需要另行授权。 |

**Agent 能听到什么？** 默认在本机听写，发送文字。Claude Code 目前接收文字和工具返回的图片。开启实验选项后，支持音频的 Codex 模型可以收到当句录音。实现实时扩展的自定义 ACP Agent 可以持续接收音频，另行授权后还可接收屏幕预览。[音频接入协议与隐私说明](docs/live-agent.md)。

**操作有多快？** 在[真实会话后台测试](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/live-results)中，支持的简单口令由本机执行，说完到点中虚拟目标约 620 毫秒。让模型看图决定点击位置需要数秒。[查看 170 毫秒目标、抢点反例和视觉反应测试](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/latency)。

**试用快速操作。** 连接前，在「语音」里打开「Codex 和 Claude Code 快速操作」。试着说“勾选日报、周报和月报”。如果应用提供了这些控件的信息，Agent 可以一次选好目标。OpenSkydive 会跳过已经勾选的项，列表重排后重新定位剩余选项，最后核对结果。对于外观独特的移动图标，也可以指定点击次数。

**上一句还没做完，也可以接着说。** 在 macOS 26 或更高版本上打开快速操作，从浮窗选一个已有的 Codex 或 Claude Code 会话，使用本机听写。试试“勾选每日新闻”“再加上天气预报”“不对，把天气预报换成电影推荐”。检测到新发声时，OpenSkydive 会先停下旧的桌面操作，再把定稿文字按顺序送进原会话。由所选 Agent 判断哪些内容要保留。即使保持同一个连接，模型仍可能分几次回答。[工作原理](docs/live-agent.md#changing-a-request-in-progress) · [实测和失败样本](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/stream-results)。

**改口时会怎样？** 新发声会停止后续桌面输入。已经点过的选项可能保留。处理一组复选框时，工具可以先接收任务，浮窗会等本机核验结果再显示答复。普通操作仍按顺序执行。[取消和失败测试](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/verified-plan)。

**一句话里改口。** 当 Agent 已经标记日报和月报，试试说“勾选日报，不对，改成月报”。如果第一条指令还没提交，听写合并后只会勾选月报。已经发生的点击无法靠喊停撤销。[查看语音回放和听错的样本](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/voice-revisions)。

**接着切换标签页。** 可以先说“选择标签页文章”，再说“选择下一个标签页”。如果应用能提供完整的原生标签页组，Agent 可以一次标记这组控件。每句执行前都会重新检查窗口、选中状态和组内成员。[支持的指令和限制](docs/live-agent.md#continue-within-a-radio-or-tab-group) · [第 2 至 4 句实测、改口和误听记录](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/voice-p0)

**让 Agent 提前准备操作。** 首次核验成功后，Claude Code 或 Codex 可以分别指定哪些复选框支持本机勾选、哪些支持取消勾选。后续单句点名一个选项，听写定稿且匹配策略，就能缩短等待。开麦并授权后，听写停顿时可在本机提前准备画面。说「勾选日报」，紧接着说「不对，改成月报」。如果上次已点中，只有回执、当前状态和反向权限都能确认时才会恢复原选项。[策略和限制](docs/live-agent.md#prepare-for-the-next-spoken-request) · [三组后台实测](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/strategy-results)

**在同一个窗口接着说。** 开启快速操作后选一个已有的 Codex 或 Claude Code 会话。先说“勾选日报”，完成后再说“勾选周报和月报”。Agent 第一次操作时可以标记同组复选框，标记最多保留 45 秒。后面每句可以点名最多五个选项，统一勾选或取消。只有所有名称都能唯一对应，才会直接在本机执行。每次点击前核对控件身份，点击后检查结果。需要 macOS 26 以上的本机最终听写结果、能提供控件信息的应用，以及本次语音的桌面操作权限。[四句实测与失败样本](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/warm-results)。

实验功能默认关闭。本次语音已授权桌面访问时，看屏指令可能立即把整个主屏画面、可见控件名称和状态发给所选 Agent。减少推理可能降低准确率。[共享范围和中断机制](docs/live-agent.md#quick-actions) · [后台实测](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/policies)。

## 与 OpenAI Skydive 对比

[OpenAI Skydive](https://openai.com/index/meet-skydive/) 将连续的屏幕视频和语音直接交给模型。OpenSkydive 根据所选 Agent 的接口传递信息。只支持文字的客户端需要先听写，支持录音附件的模型也未必能边听边推理。

## 架构与源码

```mermaid
flowchart LR
    A["麦克风"] --> B["语音检测和本机听写"]
    B -->|支持的本机口令| C["本机执行器"]
    B -->|其他指令| D["选定的 Agent 会话"]
    A -->|可选的录音或音频流| D
    D -->|工具请求| E["检查电脑操作权限"]
    E -->|已授权的画面| D
    C --> E
    E -->|核对目标和焦点| F["在 Mac 上点击或输入"]
```

开麦后，Agent 可能看到整个主屏。撤销电脑操作权限后仍可继续交谈。[权限与隐私](docs/GUIDE.zh-CN.md#权限与隐私)。

你改口时，控制循环先更换本轮指令的标识，再取消旧任务。迟到的回复无法覆盖新建议。打字时，每输入一个字符都会重新检查指令标识和焦点。

[架构详解与代码目录](docs/ARCHITECTURE.zh-CN.md) · [中断实验](https://nexting-ai.github.io/open-skydive/zh/interruption-tests/) · [OCR 实测](https://nexting-ai.github.io/open-skydive/zh/ocr-or-vision/)

## 蓝块点击速度对比

OpenAI 用模型找蓝块，本机测试只识别颜色。两组平均反应时间不能直接比较，也都不代表 OpenSkydive 的速度。

<p align="center">
  <picture>
    <source type="image/avif" srcset="docs/blue-grid/blue-traces.avif">
    <img src="docs/blue-grid/trace-preview.webp" width="840" alt="六路蓝块测试，上排为 OpenAI 演示，下排为本机实测。">
  </picture>
  <br><sub>光迹根据 OpenAI 原片和本机日志重绘，连接依次出现的蓝块，不代表鼠标轨迹。</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">原始录像</a>
</p>

| 来源 | 测试对象 | 平均反应时间 |
| --- | --- | ---: |
| OpenAI 官方 | ChatGPT Computer Use | 4,656 ms |
| OpenAI 官方 | Skydive Default | 276 ms |
| OpenAI 官方 | Skydive Fastest | 178 ms |
| 本机实测 | Nexting MCP | 203.20 ms |
| 本机实测 | Cua Driver | 117.91 ms |
| 本机实测 | Nexting Realtime | 26.43 ms |

- **官方数据**取自 [OpenAI 原片](https://player.vimeo.com/video/1255220650?h=bb4965e9e1)片尾，列出 60 秒内的平均反应时间，包含模型判断点击位置的时间。
- **本机实测**在同一台 Mac 上分别运行，使用相同的 16 × 16 网格和目标顺序。预热 3 次后，每次从提交蓝块绘制指令计时，直到测试窗口收到正确点击，再对所有命中取平均。
- **Nexting MCP** 在 26.47 秒时因检测到人工接管而停止，共命中 130 次。Cua Driver 和 Nexting Realtime 各运行 60 秒，分别命中 507 次和 2,237 次。

只统计相同的**前 130 个目标**，Nexting MCP 平均耗时 203.20 ms，Cua Driver 为 125.19 ms，Nexting Realtime 为 25.89 ms。[测试方法与逐次记录](https://nexting-ai.github.io/open-skydive/zh/blue-grid/)

[独立评测仓库 OpenSkydive Bench](https://github.com/Nexting-ai/open-skydive-bench)

## 文档

[使用指南](docs/GUIDE.zh-CN.md) · [常见问题](docs/GUIDE.zh-CN.md#常见问题) · [更新记录](CHANGELOG.md) · [开发与测试](docs/ARCHITECTURE.zh-CN.md#开发与测试) · [工程笔记](https://nexting-ai.github.io/open-skydive/zh/)

[中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [录制说明](docs/voice-demo.md#中文)<br>
<sub>一句话，三次真实点击。演示使用合成语音、本地规则客户端和 Mac 测试窗口。</sub>

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh) 是另一款独立产品，让你用手机管理电脑上的编程 Agent。

[MIT 许可证](LICENSE) · 独立开源项目，与 OpenAI 无隶属关系。
