<h1 align="center">OpenSkydive</h1>

<p align="center"><strong>Bring Skydive to Any AI Agent.</strong></p>

<p align="center"><sub><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a></sub></p>

OpenSkydive 是面向 macOS 的 OpenAI Skydive 开源替代方案。用语音找按钮，先看清位置再点。打字到一半，也能随时改口。

**当前版本**支持本机口令和自选视觉模型。[外部 Agent 直接调用](#接入你自己的-agent)仍在计划中。

<p align="center"><a href="#快速开始">快速开始</a> · <a href="docs/GUIDE.zh-CN.md">使用指南</a> · <a href="#架构与源码">架构与源码</a></p>

[![点击播放六路对比。左侧为 OpenAI 模型判断，右侧为本机固定颜色定位。](docs/blue-grid/cover.zh.svg)](https://ericshang98.github.io/open-skydive/zh/blue-grid/)

**[观看六路同步对比 →](https://ericshang98.github.io/open-skydive/zh/blue-grid/)** · [OpenAI 原片](https://player.vimeo.com/video/1255220650?h=bb4965e9e1) · [本机回放 MP4](https://ericshang98.github.io/open-skydive/blue-grid/local-60s.mp4)

OpenAI 用模型找蓝块，本机实验只识别颜色。两组耗时不能直接比较，六路都没有测试 OpenSkydive 本身。\*Nexting MCP 在 26.47 秒时中止。

## 快速开始

需要 **macOS 14 或更高版本、Swift 6 和 macOS SDK**。键盘演练无需账号、API 密钥或录屏权限。

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

打开「实时演练」，点「写长便签」。文字还在出现时点「点击专注」，虚拟开关会打开，未写完的句子留在便签里。[查看演练动图](docs/GUIDE.zh-CN.md#快速开始)。

界面为简体中文。演练支持中英文，实时协作的本机口令使用中文动词。[用测试窗口试一次](docs/GUIDE.zh-CN.md#用自带的测试窗口试一次)。

## 接入你自己的 Agent

| 接入方式 | OpenSkydive 0.2.0 |
| --- | --- |
| 本机语音或键盘 | 在本机识别语音和文字。可以先指向目标，确认后再点击或输入。 |
| 自选视觉模型 | [配置兼容的 Chat Completions 接口](docs/GUIDE.zh-CN.md#接入视觉模型)。每张截图单独授权。 |
| Codex、Claude Code、OpenClaw | 计划中。当前版本没有 MCP 服务或控制桌面的命令行接口。 |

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

[架构详解与代码目录](docs/ARCHITECTURE.zh-CN.md) · [中断实验](https://ericshang98.github.io/open-skydive/zh/interruption-tests/) · [OCR 实测](https://ericshang98.github.io/open-skydive/zh/ocr-or-vision/)

## 文档

[使用指南](docs/GUIDE.zh-CN.md) · [常见问题](docs/GUIDE.zh-CN.md#常见问题) · [开发与测试](docs/ARCHITECTURE.zh-CN.md#开发与测试) · [工程笔记](https://ericshang98.github.io/open-skydive/zh/)

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh) 是另一款独立产品，让你用手机管理电脑上的编程 Agent。

[MIT 许可证](LICENSE) · 独立开源项目，与 OpenAI 无隶属关系。
