# OpenSkydive 架构与源码

[项目首页](../README.zh-CN.md) · [English](ARCHITECTURE.md) · [使用指南](GUIDE.zh-CN.md)

开发者可以把 [TypeScript 模块](../Runtime/README.md) 嵌入已有 Agent。Agent 提供语音转写和画面，用原模型规划，在执行前检查权限和目标，把结果记回原会话。

## Mac 应用的实时协作

本机口令和视觉模型都可以提出点击建议。只有 [`LiveLoop`](../Sources/AssistantCore/LiveLoop.swift) 收到你的确认并通过检查后，才会把动作交给 macOS。即使模型还没回复，Mac 也会继续在本机观察屏幕。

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

## 工作原理

1. **采集画面。** [LiveSession](../Sources/OpenSkydive/LiveSession.swift) 把同一帧编码成 JPEG，再生成一张 192 × 108 的灰度小图。本机比较小图，就能判断点击位置附近或整个屏幕有没有明显变化。等候文字识别的队列只保留最新一帧。
2. **用本机口令定位。** 输入 `点击 Activate` 时，[Apple Vision 文字识别](../Sources/AssistantCore/LocalGuidance.swift)必须找到唯一匹配的标签。程序取文字框中心，把从底部起算的纵坐标换成从顶部起算。`指向 Activate` 只画标记圈，`输入 Sky42` 则直接从口令提取文字。
3. **也可以交给视觉模型。** 只有你点击同意，应用才会发送这一张 JPEG、任务和动作历史。[StreamingPlanner](../Sources/AssistantCore/StreamingPlanner.swift) 逐段读入回复，界面先显示草稿。依次收到 `finish_reason: "stop"` 和 `[DONE]` 后，才把完整内容交给[动作解析器](../Sources/AssistantCore/Planning.swift)。如果结果是 `done`，只显示说明并结束本轮。
4. **一次确认只执行一步。** 本次会话必须已启用真实输入，截图未满 30 秒且画面对比通过。控制循环先切到 `executing` 再开始操作，连按两次确认也不会重复执行。[MacDesktop](../Sources/OpenSkydive/MacDesktop.swift) 通过辅助功能接口核对目标应用、点击位置或输入焦点，再发送鼠标或键盘事件。
5. **检查结果。** 新的 JPEG 有变化时，应用会提示你核对结果，因为一条新通知也可能改变画面。进入等待后 900 毫秒仍未检测到变化，就回到 `ready`，不会自动重试。使用视觉模型时，下一张图仍要重新征得同意。

<details>
<summary>怎样判断原来的点击位置已经失效？</summary>

[Scene.differs](../Sources/AssistantCore/LiveLoop.swift) 会逐点比较两张灰度小图。在 0 到 255 的灰度范围内，亮度差超过 18 就算该点发生变化。目标周围 13 × 9 的区域内有至少 5 个点变化，或整张图超过 4% 的点变化，点击建议就会失效。远离按钮的小变化可能通过检查。这个方法也可能漏掉细微变化，确认前仍需核对标记位置。

</details>

## 中途改口时，旧指令怎么失效？

假设模型还在回复，你说“换成指向设置”。[VoiceTurns](../Sources/AssistantCore/VoiceTurns.swift) 在转写内容变化时就通知控制循环。它会**先更换本轮指令的标识，再取消旧任务**。无论是流式片段还是最终动作，标识都必须与当前这轮一致，迟到的旧回复会被丢弃。

默认的 **350 毫秒**用于等待新口令稳定。最终转写可以提前到达，“停止”口令则直接跳过等待。打字过程中，每输入一个字符都会重新检查指令标识和焦点，已经写入的字符会保留。[查看中断测试](../Tests/AssistantCoreTests/LiveLoopTests.swift)。

## 代码目录

[Package.swift](../Package.swift) 定义了应用、核心逻辑和测试三个目标。从 [Entry.swift](../Sources/OpenSkydive/Entry.swift) 可以看到应用启动时如何把界面、控制循环和桌面操作连接起来。

| 目录 | 从哪里读起 |
| --- | --- |
| [Sources/OpenSkydive](../Sources/OpenSkydive) | [WorkspaceView](../Sources/OpenSkydive/WorkspaceView.swift) 组织四个页签，[Dictation](../Sources/OpenSkydive/Dictation.swift) 处理本机语音识别，[GuideSession](../Sources/OpenSkydive/GuideSession.swift) 提供屏幕采集和文字高亮。 |
| [Sources/AssistantCore](../Sources/AssistantCore) | `LiveLoop` 负责实时协作，[Playground](../Sources/AssistantCore/Playground.swift) 模拟演练桌面，[TaskLoop](../Sources/AssistantCore/TaskLoop.swift) 单独处理任务助手的逐帧流程。 |
| [Tests/AssistantCoreTests](../Tests/AssistantCoreTests) | 通过模拟设备和延迟回复验证中断、逐步确认和画面过期等情况。 |
| [Support](../Support) | 构建脚本、[本地回环服务](../Support/check-live)和[一次性测试窗口](../Support/Target.swift)。 |

**Mac 应用内部接口** · [ChatPlanner](../Sources/AssistantCore/ChatPlanner.swift) 实现 `StreamingPlanner`，负责请求视觉模型。`MacDesktop` 实现 `LiveDevice`，负责执行输入。两者都是应用内部的 Swift 接口。外部客户端可以[通过 Mac 应用接入](../README.zh-CN.md#mac-应用支持的接入方式)。

**改口后，旧回复还会触发打字吗？** 在 [10 次模拟改口实验](https://nexting-ai.github.io/open-skydive/zh/interruption-tests/)中，旧请求每次都返回了有效的打字指令，模拟设备执行旧指令的次数为零。[查看 Swift 测试](https://github.com/Nexting-ai/open-skydive/blob/23425d0ded58352bca46afa9ca738cb64fc1a92b/Tests/AssistantCoreTests/LiveLoopTests.swift#L91-L108) · [下载实验记录](https://nexting-ai.github.io/open-skydive/data/results.csv)

## 开发与测试

```bash
Support/swift-local test
Support/check-live
```

第一条运行 Swift 测试。第二条需要 Python 3，会在本机回环地址启动临时服务，分两段返回输入建议，验证确认前文本框保持为空、确认后才写入「你好 Mac」。它使用测试进程内的原生文本框，不会给其他应用发按键。

## 后续方向与贡献

可以在点击已发出、结果还没返回时改口。检查旧指令是否停止派发后续动作，原会话能否记录已发出动作的结果。结果不明时，先核实再决定是否重试。

测试接入时，请注明客户端版本、连接方式，以及你接管后 Agent 收到了什么结果。也欢迎提交视觉模型兼容性报告和打断后的停止耗时。

欢迎[提交测试结果或问题](https://github.com/Nexting-ai/open-skydive/issues)。请附上 macOS 和 Swift 版本、所用页签、复现步骤和实际结果。公开前请移除令牌、个人信息和敏感截图。
