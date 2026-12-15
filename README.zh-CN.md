<h1 align="center"><img src="docs/openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive 是面向 macOS 的 OpenAI Skydive 开源替代方案。用语音指挥 [Codex、Claude Code](docs/session-link.md) 或[你自己的 Agent](docs/agent.md)。经你授权后，Agent 可以看屏、点击和打字。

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

| 接入方式 | OpenSkydive 0.8.5 |
| --- | --- |
| 本机语音或键盘 | 在本机识别语音和文字。可以先指向目标，确认后再点击或输入。 |
| 自选视觉模型 | [配置兼容的 Chat Completions 接口](docs/GUIDE.zh-CN.md#接入视觉模型)。每张截图单独授权。 |
| Codex、Claude Code | [新建或接续会话](docs/session-link.md#本机接续)，用语音[点击或输入](docs/session-link.md#本机快操作)。 |
| 其他 Agent | [接入 MCP 工具或 ACP 语音](docs/agent.md)。屏幕和键鼠需要另行授权。 |

实验选项支持[给 Codex 附上当句录音，以及向自定义 Agent 持续发送音频和画面](docs/live-agent.md)。两项默认关闭。

## 与 OpenAI Skydive 对比

[OpenAI Skydive](https://openai.com/index/meet-skydive/) 在 Mac 版 ChatGPT 中运行，模型持续观察屏幕。OpenSkydive 是独立的 Swift 应用，你可以离线使用本机口令，自选视觉模型，或直接修改[规划逻辑](Sources/AssistantCore/ChatPlanner.swift)。

实时协作默认只预览。发送的截图可能覆盖整个主屏，停止无法撤回已经发出的输入。[权限与隐私](docs/GUIDE.zh-CN.md#权限与隐私)。

## 架构与源码

```mermaid
flowchart LR
    A["语音或文字"] --> B["LiveLoop"]
    B --> C["本机 OCR"]
    B -->|同意发图| D["视觉模型"]
    C --> E["预览"]
    D --> E
    E -->|确认| F["Mac 输入"]
```

你改口时，控制循环先更换本轮指令的标识，再取消旧任务。迟到的回复无法覆盖新建议。打字时，每输入一个字符都会重新检查指令标识和焦点。

[架构详解与代码目录](docs/ARCHITECTURE.zh-CN.md) · [中断实验](https://nexting-ai.github.io/open-skydive/zh/interruption-tests/) · [OCR 实测](https://nexting-ai.github.io/open-skydive/zh/ocr-or-vision/)

## 蓝块点击速度对比

OpenAI 用模型找蓝块，本机测试只识别颜色。两组平均反应时间不能直接比较，也都不代表 OpenSkydive 的速度。

<picture>
  <source media="(max-width: 560px), (min-width: 768px) and (max-width: 899px)" srcset="docs/blue-grid/blue-square-compact.svg">
  <img src="docs/blue-grid/blue-square.svg?v=type" alt="OpenAI 演示与本机测试的平均反应时间">
</picture>

<details>
<summary>观看六路对比 · 1:03</summary>

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

</details>

<details>
<summary>数据表与测试方法</summary>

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

</details>

[独立评测仓库 OpenSkydive Bench](https://github.com/Nexting-ai/open-skydive-bench)

## 文档

[使用指南](docs/GUIDE.zh-CN.md) · [常见问题](docs/GUIDE.zh-CN.md#常见问题) · [更新记录](CHANGELOG.md) · [开发与测试](docs/ARCHITECTURE.zh-CN.md#开发与测试) · [工程笔记](https://nexting-ai.github.io/open-skydive/zh/)

[中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [录制说明](docs/voice-demo.md#中文)<br>
<sub>一句话，三次真实点击。演示使用合成语音、本地规则客户端和 Mac 测试窗口。</sub>

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh) 是另一款独立产品，让你用手机管理电脑上的编程 Agent。

[MIT 许可证](LICENSE) · 独立开源项目，与 OpenAI 无隶属关系。
