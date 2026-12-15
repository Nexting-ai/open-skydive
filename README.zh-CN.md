<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">让任何 AI Agent 都拥有 Skydive 的能力。<br>
<strong>开源 · 本地优先 · 面向不同 Agent 设计</strong></p>

OpenSkydive 是面向 macOS 的 **OpenAI Skydive 开源替代方案**。本项目独立开发，与 OpenAI 无隶属关系。

**我们的目标**是让你熟悉的 Agent 在同一段对话里看见屏幕、听懂你临时改口的指令、操作你的 Mac。你随时可以打断它。

**现在就能用** · 在 Mac 应用里用语音或键盘下达本机口令，也可以接入自选的视觉模型。[外部 Agent 直接调用](#接入你自己的-agent)仍在计划中。

<p align="center"><a href="#快速开始">快速开始</a> · <a href="#接入你自己的-agent">Agent 接入进度</a> · <a href="#与-openai-skydive-对比">功能对比</a> · <a href="#接入视觉模型">视觉模型</a> · <a href="#架构与源码">架构与源码</a> · <a href="https://ericshang98.github.io/open-skydive/zh/">工程笔记</a> · <a href="#用-nexting-远程管理-ai-智能体">Nexting</a></p>

<p align="center">
  <img src="docs/practice-demo.gif" width="310" alt="在虚拟桌面上写便签，中途切换指令后，指针转向专注开关，已输入的半句话保留下来。">
  <br><em>还没写完 Saturday，助手就收到新口令，转去打开虚拟专注开关。</em>
</p>

## 接入你自己的 Agent

设想你的编程 Agent 刚写好一个 Mac 应用。你让它测试设置页，发现它圈出了“重置”，赶紧说“等等，点旁边那个”。原来的点击立即失效，Agent 知道你刚才打断了它，你们可以接着原来的对话继续测试。

这是我们想实现的协作方式。**OpenSkydive 0.2.0** 的接入进度见下表。

| 谁发起操作 | 当前进度 |
| --- | --- |
| 你用语音或键盘下指令 | [本机口令](#用自带的测试窗口试一次)用本地 OCR 查找文字。可以先指向、确认后点击，也可以中途打断输入。无需模型密钥。 |
| OpenSkydive 向模型询问下一步 | [选择兼容的视觉模型接口](#接入视觉模型)。你逐张检查并同意发送截图，再单独确认点击或输入。 |
| 外部 Agent 调用 OpenSkydive | **计划中。** 此版本尚未提供 MCP 服务或控制桌面的命令行接口。计划接入的客户端包括 Codex、Claude Code 和 OpenClaw。 |

**改口后，旧回复还会触发打字吗？** 在 [10 次模拟改口实验](https://ericshang98.github.io/open-skydive/zh/interruption-tests/)中，旧请求每次都返回了有效的打字指令，模拟设备执行旧指令的次数为零。[查看 Swift 测试](https://github.com/ericshang98/open-skydive/blob/23425d0ded58352bca46afa9ca738cb64fc1a92b/Tests/AssistantCoreTests/LiveLoopTests.swift#L91-L108) · [下载实验记录](https://ericshang98.github.io/open-skydive/data/results.csv)

## 与 OpenAI Skydive 对比

两者都能在任务中途打断。对开发者来说，主要区别在于任务从哪里发起、哪些环节可以自己修改。

| | OpenSkydive 0.2.0 | OpenAI Skydive |
| --- | --- | --- |
| 从哪里开始 | 用 [MIT 许可的源码](LICENSE)构建独立 Mac 应用。 | 用符合条件的账号，在 Mac 版 ChatGPT 中打开 Skydive。 |
| 谁决定下一步 | 离线使用本机口令，自选视觉模型接口，或直接修改 [Swift 规划逻辑](Sources/AssistantCore/ChatPlanner.swift)。 | 用语音或文字给 ChatGPT 交代任务。 |
| 模型能看到什么 | 本机 OCR 无需调用模型。每次视觉请求附一张你同意发送的 JPEG、任务和动作历史。 | 模型通过实时桌面视频持续观察屏幕。 |
| 什么时候会动手 | 默认只预览。本次会话启用真实输入后，每次点击或输入短文本都要确认。 | 可以中途干预，执行部分操作前会请用户确认。 |

OpenAI 一栏依据其[产品介绍](https://openai.com/index/meet-skydive/)和 [Mac 使用指南](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac)。OpenSkydive 独立于 ChatGPT 运行。

## 快速开始

需要 **macOS 14 或更高版本、Swift 6 和 macOS SDK**。项目没有第三方 Swift 包。第一次用键盘演练，无需账号、API 密钥或系统权限。

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

脚本会为生成的应用做本机签名。要用麦克风，请从应用包启动。

**先试试打断助手。** 默认打开「实时演练」，在输入框里逐条输入下列口令，按回车提交。

| 口令 | 对应的英文口令 | 预期结果 |
| --- | --- | --- |
| `指向待办` | `point to todo` | 蓝色指针移到待办上，勾选状态不变。 |
| `点击待办` | `click todo` | 待办变为已完成。 |
| `输入 周六去海边` | `type Plan a beach trip for Saturday` | 便签逐字显示你提供的文字。 |
| `点击专注` | `click focus` | 切换虚拟开关，Mac 的专注模式保持原样。 |

想复现动图里的效果，点「写长便签」，趁文字还在出现时点「点击专注」。便签会保留已经写好的半句话。点「重置」可恢复初始状态。

## 从指路到动手

| 想做什么 | 打开哪个页签 | 会发生什么 |
| --- | --- | --- |
| 练习打断和改口 | 实时演练 | 在虚拟桌面上写便签、勾待办、切换专注。 |
| 找到一段文字 | 本机指路 | 输入要找的词，同意读取主屏后，匹配处会出现橙色标记。最多持续 60 秒，切走即停。 |
| 边看边下指令 | 实时协作 | 选本机口令或流式视觉模型。默认只预览，每次会话最长 2 分钟，最多执行 6 步。 |
| 逐张检查画面 | 任务助手 | 可以离线模拟、只在本机预览一张主屏截图，或使用非流式视觉模型。 |

### 用自带的测试窗口试一次

**「实时协作」的本机口令使用中文动词。** 在项目目录的另一个终端运行 `Support/test-window`。把测试窗口放在主屏上，确保浮窗没有遮住 **Activate** 按钮。

1. 切回「实时协作」→「本机口令」，保持真实输入关闭，点「同意读取主屏 · 仅预览」。输入 `指向 Activate`，按回车。如果只匹配到一处，助手会圈出按钮，测试窗口仍显示「等待点击」。
2. 想试真实输入时，先点「停止」。切到测试窗口，再回到助手，勾选「本次允许真实点击和打字」，开启逐步操作。核对顶部显示的目标应用。
3. 输入 `点击 Activate`，检查标记后点「确认执行这一步」。看到「已点击」后，再输入 `输入 Sky42`，单独确认。成功时文本框里会出现 `Sky42`，测试窗口所在的终端会打印 `matched`。
4. 点「停止」结束协作，关闭测试窗口即可丢弃里面的文字。浮窗有焦点时也可按 Esc 停止，按 ⌘Q 退出应用。

找不到按钮或匹配到多处时，检查主屏上是否还有同名文字，换更具体的词再试。画面变化或截图超过 30 秒可能使操作失效，请重新检查目标。**停止无法撤回已经发出的点击、文字或网络请求。**

<details>
<summary>查看实时协作界面</summary>

<img src="docs/live.png" width="330" alt="实时协作默认选中本机口令，真实点击和打字默认关闭。">

</details>

### 用语音改口

在「实时协作」中点麦克风，说「指向搜索」，再说「换成指向设置」。识别到新指令时，助手会打断旧任务。说「停止」可结束协作。语音在本机识别，当前系统语言不支持时可以打字。

语音确认默认关闭。只有额外启用后，说「执行这一步」才可以确认当前动作。环境声音可能被误识别，建议先用按钮确认。发送截图始终要手动点击。

## 接入视觉模型

打开「实时协作」→「流式视觉模型」，填写完整的 Chat Completions 地址、视觉模型名和可选的 Bearer 令牌。例如，若你已在本机启动兼容服务，可填 `http://127.0.0.1:8000/v1/chat/completions`。远端接口要求 HTTPS。应用不附带模型或服务端。

先用仅预览模式试一句「找到工具栏里的放大按钮」。助手会在本机持续观察主屏，冻结一张图供你检查。**流式传输的是模型回复。** 你点「同意发送这一张」后，服务才会收到这张 JPEG、任务文字和本轮已发出的动作记录，其中可能包含输入过的文字。下一张要重新同意。

回复可以逐段显示。只有完整、通过校验的建议才能进入确认环节。如果服务只支持普通响应，改用「任务助手」→「视觉模型」。

<details>
<summary>接口格式和动作示例</summary>

请求以 `text` 和 `image_url`（JPEG data URL）发送。流式接口需返回 `text/event-stream`，将 `choices[0].delta.content` 拼成一个 JSON 对象，以 `finish_reason: "stop"` 和 `[DONE]` 结束。普通接口从 `choices[0].message.content` 读取对象字符串。

每轮只返回以下三种对象中的一个，不加 Markdown 围栏、多余字段或工具调用。

| 动作 | 示例 | 约束 |
| --- | --- | --- |
| 点击 | `{"action":"click","x":0.25,"y":0.7}` | 整图左上角为原点，向右、向下各为 0 到 1。 |
| 输入 | `{"action":"type","text":"Sky42"}` | 已聚焦的可写文本框，单行 1–120 个 UTF-16 单元。 |
| 结束 | `{"action":"done","text":"已看到放大后的页面"}` | 仅显示说明，实际结果需要自行核对。 |

</details>

## 架构与源码

**实时协作里，谁能让 Mac 真正点下去？** 本机口令和视觉模型都可以提出点击建议。只有 [`LiveLoop`](Sources/AssistantCore/LiveLoop.swift) 收到你的确认并通过检查后，才会把动作交给 macOS。即使模型还没回复，Mac 也会继续在本机观察屏幕。

```mermaid
flowchart TD
    A["语音或键盘"] --> C["LiveLoop · 当前指令"]
    B["主屏画面 · ScreenCaptureKit"] --> C
    C -->|本机口令| D["OCR 定位或解析输入"]
    C -->|视觉模型| E["冻结一帧供你检查"]
    E -->|你同意发送| F["校验完整的模型回复"]
    D -->|点击或输入| G["预览动作"]
    F -->|点击或输入| G
    G -->|你确认这一步| H["复查画面、应用和焦点"]
    H -->|MacDesktop 发送输入事件| J["观察屏幕变化"]
    classDef control fill:#1649a8,color:#fff,stroke:#1649a8
    classDef review fill:#fff4d6,color:#583a03,stroke:#c8912e
    classDef step fill:#edf5ff,color:#153580,stroke:#7496ce
    class C control
    class E,G review
    class A,B,D,F,H,J step
```

### 工作原理

1. **采集画面。** [LiveSession](Sources/OpenSkydive/LiveSession.swift) 把同一帧编码成 JPEG，再生成一张 192 × 108 的灰度小图。本机比较小图，就能判断点击位置附近或整个屏幕有没有明显变化。等候文字识别的队列只保留最新一帧。
2. **用本机口令定位。** 输入 `点击 Activate` 时，[Apple Vision 文字识别](Sources/AssistantCore/LocalGuidance.swift)必须找到唯一匹配的标签。程序取文字框中心，把从底部起算的纵坐标换成从顶部起算。`指向 Activate` 只画标记圈，`输入 Sky42` 则直接从口令提取文字。
3. **也可以交给视觉模型。** 只有你点击同意，应用才会发送这一张 JPEG、任务和动作历史。[StreamingPlanner](Sources/AssistantCore/StreamingPlanner.swift) 逐段读入回复，界面先显示草稿。依次收到 `finish_reason: "stop"` 和 `[DONE]` 后，才把完整内容交给[动作解析器](Sources/AssistantCore/Planning.swift)。如果结果是 `done`，只显示说明并结束本轮。
4. **一次确认只执行一步。** 本次会话必须已启用真实输入，截图未满 30 秒且画面对比通过。控制循环先切到 `executing` 再开始操作，连按两次确认也不会重复执行。[MacDesktop](Sources/OpenSkydive/MacDesktop.swift) 通过辅助功能接口核对目标应用、点击位置或输入焦点，再发送鼠标或键盘事件。
5. **检查结果。** 新的 JPEG 有变化时，应用会提示你核对结果，因为一条新通知也可能改变画面。进入等待后 900 毫秒仍未检测到变化，就回到 `ready`，不会自动重试。使用视觉模型时，下一张图仍要重新征得同意。

<details>
<summary>怎样判断原来的点击位置已经失效？</summary>

[Scene.differs](Sources/AssistantCore/LiveLoop.swift) 会逐点比较两张灰度小图。在 0 到 255 的灰度范围内，亮度差超过 18 就算该点发生变化。目标周围 13 × 9 的区域内有至少 5 个点变化，或整张图超过 4% 的点变化，点击建议就会失效。远离按钮的小变化可能通过检查。这个方法也可能漏掉细微变化，确认前仍需核对标记位置。

</details>

### 中途改口时，旧指令怎么失效？

假设模型还在回复，你说“换成指向设置”。[VoiceTurns](Sources/AssistantCore/VoiceTurns.swift) 在转写内容变化时就通知控制循环。它会**先更换本轮指令的标识，再取消旧任务**。无论是流式片段还是最终动作，标识都必须与当前这轮一致，迟到的旧回复会被丢弃。

默认的 **350 毫秒**用于等待新口令稳定。最终转写可以提前到达，“停止”口令则直接跳过等待。打字过程中，每输入一个字符都会重新检查指令标识和焦点，已经写入的字符会保留。[查看中断测试](Tests/AssistantCoreTests/LiveLoopTests.swift)。

### 代码目录

[Package.swift](Package.swift) 定义了应用、核心逻辑和测试三个目标。从 [Entry.swift](Sources/OpenSkydive/Entry.swift) 可以看到应用启动时如何把界面、控制循环和桌面操作连接起来。

| 目录 | 从哪里读起 |
| --- | --- |
| [Sources/OpenSkydive](Sources/OpenSkydive) | [WorkspaceView](Sources/OpenSkydive/WorkspaceView.swift) 组织四个页签，[Dictation](Sources/OpenSkydive/Dictation.swift) 处理本机语音识别，[GuideSession](Sources/OpenSkydive/GuideSession.swift) 提供屏幕采集和文字高亮。 |
| [Sources/AssistantCore](Sources/AssistantCore) | `LiveLoop` 负责实时协作，[Playground](Sources/AssistantCore/Playground.swift) 模拟演练桌面，[TaskLoop](Sources/AssistantCore/TaskLoop.swift) 单独处理任务助手的逐帧流程。 |
| [Tests/AssistantCoreTests](Tests/AssistantCoreTests) | 通过模拟设备和延迟回复验证中断、逐步确认和画面过期等情况。 |
| [Support](Support) | 构建脚本、[本地回环服务](Support/check-live)和[一次性测试窗口](Support/Target.swift)。 |

**给 Agent 开发者** · [ChatPlanner](Sources/AssistantCore/ChatPlanner.swift) 实现 `StreamingPlanner`，负责请求视觉模型。`MacDesktop` 实现 `LiveDevice`，负责执行输入。两者都是应用内部的 Swift 接口。[外部 Agent 直接调用](#接入你自己的-agent)仍在计划中。

## 权限与隐私

在「系统设置 → 隐私与安全性」中按需授权。若系统要求重启应用，退出后重新打开 `.build/OpenSkydive.app`。重新构建后如权限失效，请核对授权的应用路径。

| 功能 | macOS 权限 |
| --- | --- |
| 键盘操作虚拟桌面 | 无 |
| 主屏预览、指路、实时协作、视觉模型 | 屏幕与系统音频录制（部分版本叫屏幕录制）。应用只取画面。 |
| 真实点击和打字 | 另需辅助功能 |
| 语音输入 | 麦克风和语音识别 |

截图覆盖**整个主显示器**，会排除助手窗口，但可能包含通知和其他应用。发送前请检查图片和接收地址。应用使用临时网络会话，不主动保存令牌或截图文件。服务端如何保留数据取决于你选择的服务。

当前只支持本机 Mac 主屏上的单击和短文本输入。窗口、焦点和屏幕内容都可能变化，模型也可能被画面里的文字误导。请用无敏感信息的测试窗口，避免处理密码、支付、删除和对外发送等操作。

## 常见问题

### 支持哪些语言？

应用界面是简体中文。演练支持中英文口令，实时协作的本机口令使用中文动词，可匹配中英文屏幕文字。语音识别取决于 Mac 当前语言和设备端支持情况。页首语言切换只影响文档。

### 不用 ChatGPT Pro，也能免费体验吗？

可以。演练、本机文字识别、语音和键盘口令都无需订阅。如果接入第三方视觉模型，服务商可能收取 API 调用费用。

### 能完全离线运行吗？

演练和本机口令都可以离线使用。语音输入需要系统当前语言支持设备端识别。如果希望离线处理更复杂的任务，需要自行运行兼容的本地视觉模型服务。

### 能接入 Ollama 或其他本地模型吗？

先检查服务是否提供[兼容的视觉接口](#接入视觉模型)，能否接收 JPEG data URL，以及模型能否只返回一个有效动作。「实时协作」还要求服务支持 SSE 流式响应。项目自带的回环测试使用模拟接口，没有验证具体的 Ollama 模型。

### 支持 Windows、Linux 或远程控制另一台 Mac 吗？

OpenSkydive 0.2.0 只操作运行应用的这台 Mac 的主屏，暂不支持远程桌面或设备配对。

## 用 Nexting 远程管理 AI 智能体

出门时，电脑上的 Codex 或 Claude Code 还在工作？[用 Nexting 在手机上管理电脑里的 AI 智能体 →](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh)

Nexting 是独立产品。OpenSkydive 可以单独使用，当前不支持把 OpenSkydive 会话转到 Nexting。

## 开发与测试

```bash
Support/swift-local test
Support/check-live
```

第一条运行 Swift 测试。第二条需要 Python 3，会在本机回环地址启动临时服务，分两段返回输入建议，验证确认前文本框保持为空、确认后才写入「你好 Mac」。它使用测试进程内的原生文本框，不会给其他应用发按键。

## 后续方向与贡献

下一个目标是打通外部 Agent 的一次完整调用。Agent 请求预览，等待你的决定，再收到明确的执行结果。它应该能区分已完成、已拒绝和输入中途被打断。即使旧回复迟到，已取消的动作也不能重新开始。

测试接入时，请注明客户端版本、连接方式，以及你接管后 Agent 收到了什么结果。也欢迎提交视觉模型兼容性报告和打断后的停止耗时。

欢迎[提交测试结果或问题](https://github.com/ericshang98/open-skydive/issues)。请附上 macOS 和 Swift 版本、所用页签、复现步骤和实际结果。公开前请移除令牌、个人信息和敏感截图。

## 许可证

[MIT](LICENSE)。OpenSkydive 是独立开源项目，与 OpenAI 无隶属关系。
