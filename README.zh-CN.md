<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>给你的 Agent 加上实时语音、看屏和电脑操作。</strong></p>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive 是一项可以[嵌入现有 Agent](Runtime/README.md) 的开源功能。用户仍在原来的对话里工作，随时可以开口让 Agent 看屏、点击或打字，也可以中途改口。Agent 沿用原来的模型、会话和权限规则，无需另开一个模型。

也可以直接使用[独立 Mac 应用](#mac-应用)。在悬浮条里[新开或接续 Codex、Claude Code 会话](docs/session-link.md#本机接续)，或[通过 MCP 或 ACP 连接其他客户端](docs/agent.md)。

<p align="center">
  <img src="docs/floating-zh.gif?v=voice-control" width="820" alt="把封面换成雪山，标题居中，然后开始放映。">
</p>

<p align="center"><a href="#接入你自己的-agent">内嵌到 Agent</a> · <a href="#快速开始">Mac 快速开始</a> · <a href="docs/GUIDE.zh-CN.md">使用指南</a> · <a href="#架构与源码">架构与源码</a> · <a href="#蓝块点击速度对比">速度对比</a></p>

## 接入你自己的 Agent

1. 在原有会话里启用[实验性 TypeScript 模块](Runtime/README.md)。把语音转写和获准读取的画面交给它，用现有模型预判下一步。普通文字聊天照常使用。
2. 用户说「往下滚……不对，往上」时，废弃还没发出的旧动作。听写定稿后，由你的 Agent 重新核对权限、焦点和目标，再执行。
3. 把执行结果和最新画面交回同一会话。已发出的操作可能生效，即使回执晚到也要记录。结果不明时先核实，避免重复操作。

## Mac 应用

### 快速开始

需要 macOS 14+、Swift 6 和 macOS SDK。

```bash
git clone https://github.com/Nexting-ai/open-skydive.git &&
cd open-skydive &&
Support/build-app && open .build/OpenSkydive.app
```

1. 点悬浮条的 **选 Agent 或会话**。在 Codex 或 Claude Code 旁点 **新会话**，就会使用不带历史消息的临时聊天。想接着之前的工作，点 **选会话**，挑一条空闲的聊天。
2. 点麦克风，说 **「打开浏览器」**。停顿后自动发送，说 **「停止」** 结束。临时聊天在关麦后结束。

有桌面权限时，Agent 及其模型可以看到整个主屏并控制前台应用。点 [**撤销**](docs/session-link.md#本机接续) 可收回控制权，继续聊天。**快速操作** 默认开启，在「语音」中修改后，下次开麦生效。看屏指令可能立即发送主屏画面、可见控件名称和状态。减少推理可能降低准确率。

### Mac 应用支持的接入方式

| 接入方式 | OpenSkydive 0.8.7 |
| --- | --- |
| 本机语音或键盘 | 在本机识别语音和文字。可以先指向目标，确认后再点击或输入。 |
| 自选视觉模型 | [配置兼容的 Chat Completions 接口](docs/GUIDE.zh-CN.md#接入视觉模型)。每张截图单独授权。 |
| Codex、Claude Code | [新建或接续会话](docs/session-link.md#本机接续)，用语音[点击或输入](docs/session-link.md#本机快操作)。 |
| 其他 Agent | [接入 MCP 工具或 ACP 语音](docs/agent.md)。屏幕和键鼠需要另行授权。 |

**直连 Realtime 实验。** 选一个模型，持续向它发送语音和变化的画面。共享预览中的「仅连续点击」可在同一应用内超过六步，最长 120 秒或 480 次，禁止打字。直连使用独立上下文。这个分支还提供 SwiftPM 库 `AssistantCore`。[设计决定与接入顺序](docs/continuous-control.md) · [独立宿主与后台评测](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/direct-realtime)

**Agent 能听到什么？** 默认在本机听写，发送文字。Claude Code 目前接收文字和工具返回的图片。开启实验选项后，支持音频的 Codex 模型可以收到当句录音。实现实时扩展的自定义 ACP Agent 可以持续接收音频，另行授权后还可接收屏幕预览。[音频接入协议与隐私说明](docs/live-agent.md)。

**它能先不点、接着做、改对再停下吗？** [交互测试](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/interaction)直接检查网页上的字段、点击次数和停止后的迟到动作。直连模型时，可用 ↑ 找回上一条文字指令，↓ 恢复草稿，按提交才会发送。[同一会话连续说四句](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/direct-realtime)分开计时本机听写、Agent 决策和虚拟输入。

**操作有多快？** 在[真实会话后台测试](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/live-results)中，支持的简单口令由本机执行，说完到点中虚拟目标约 620 毫秒。让模型看图决定点击位置需要数秒。[查看 170 毫秒目标、抢点反例和视觉反应测试](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/latency)。

**试试连续操作。** 在浏览器里打开 2048，把焦点放在棋盘上，说「玩一下这个游戏，连续走六步，尽量合并数字」。想自己决定走法，可以说「按方向键左、下、右」，本机按顺序执行。Agent 最多可以一次规划六个方向键，Mac 每步检查目标并获取新画面。第一次决策仍需等待模型。再次开口、手动接管或切换焦点，都可能让剩下的按键停下来。[按键和限制](docs/session-link.md#浏览器操作) · [2048 后台评测](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/browser-2048)

**上一句还没做完，也可以接着说。** 在 macOS 26 或更高版本使用快速操作和本机听写，临时聊天和已有会话都可以接收补充指令。试试「勾选每日新闻」「再加上天气预报」「不对，把天气预报换成电影推荐」。新发声可以在听写定稿前中断操作，已经发出的按键和点击不会自动撤回。[工作原理](docs/live-agent.md#changing-a-request-in-progress) · [改口实测](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/strategy-interrupt)

**让 Agent 提前准备操作。** 先说「勾选日报」，完成后再说「勾选周报和月报」。首次操作核验成功后，Agent 标记的同组复选框最多保留 45 秒。应用能提供控件状态、名称唯一且桌面授权有效时，本机可以在原窗口一次处理最多五个选项。语音停顿时可提前准备画面。说「不对，改成月报」时，只有回执、当前状态和反向权限都能确认，才会恢复已经改动的选项。[策略和限制](docs/live-agent.md#prepare-for-the-next-spoken-request) · [连续指令实测](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/overlap-trials)

**接着切换标签页。** 可以先说「选择标签页文章」，再说「选择下一个标签页」。如果应用能提供完整的原生标签页组，Agent 可以一次标记这组控件。每句执行前都会重新检查窗口、选中状态和组内成员。[支持的指令](docs/live-agent.md#continue-within-a-radio-or-tab-group) · [语音测试](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/voice-p0)

**如果收音中断**，先在「语音」里检查所选麦克风。开启回声消除时也可能收到音频配置变化通知。OpenSkydive 会核对实际输入设备和音频格式，再判断能否继续听写。[麦克风检查](docs/live-agent.md#microphone-changes)

## 与 OpenAI Skydive 对比

[OpenAI Skydive](https://openai.com/index/meet-skydive/) 将连续的屏幕视频和语音直接交给模型。OpenSkydive 根据所选 Agent 的接口传递信息。只支持文字的客户端需要先听写，支持录音附件的模型也未必能边听边推理。

## 架构与源码

下图展示独立 Mac 应用如何处理语音指令。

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
