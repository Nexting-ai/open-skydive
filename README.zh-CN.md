<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> · <a href="docs/i18n/README.zh-TW.md">繁體中文</a> · <a href="docs/i18n/README.ja.md">日本語</a> · <a href="docs/i18n/README.ko.md">한국어</a> · <a href="docs/i18n/README.es.md">Español</a> · <a href="docs/i18n/README.fr.md">Français</a> · <a href="docs/i18n/README.de.md">Deutsch</a> · <a href="docs/i18n/README.pt-BR.md">Português (Brasil)</a>
</p>

<p align="center"><strong>OpenAI Skydive 的开源替代方案，适用于 Mac。</strong><br>
让助手圈出按钮，确认后再点。写到一半改了主意，也可以随时打断。</p>

<p align="center"><a href="https://ericshang98.github.io/open-skydive/zh/">工程笔记</a> · <a href="https://ericshang98.github.io/open-skydive/zh/interruption-tests/">中断实验</a> · <a href="#快速开始">快速开始</a> · <a href="#用自带的测试窗口试一次">本机口令</a> · <a href="#接入视觉模型">视觉模型</a> · <a href="#与-openai-skydive-对比">功能对比</a> · <a href="#常见问题">常见问题</a> · <a href="#用-nexting-远程管理-ai-智能体">Nexting</a></p>

<p align="center">
  <img src="docs/practice-demo.gif" width="310" alt="在虚拟桌面上写便签，中途切换指令后，指针转向专注开关，已输入的半句话保留下来。">
  <br><em>还没写完 Saturday，助手就收到新口令，转去打开虚拟专注开关。</em>
</p>

OpenSkydive 是用 Swift 和 SwiftUI 开发的 macOS 原生桌面助手原型。它可以在本机识别屏幕文字，接受语音或键盘指令，每次真实点击和输入前都会请你确认。常用口令可以离线运行，复杂任务可以接入视觉模型。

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

## 与 OpenAI Skydive 对比

| | OpenSkydive 0.2.0 | OpenAI Skydive |
| --- | --- | --- |
| 怎么开始 | 从源码构建 Mac 应用。本机口令无需 ChatGPT 账号或 API 密钥。 | 用符合条件的账号，在 Mac 版 ChatGPT 桌面应用中打开 Skydive。 |
| 模型能看到什么 | 可在本机识别文字。使用视觉模型时，每次请求只附一张你同意发送的截图。 | 模型通过实时桌面视频持续观察屏幕。 |
| 什么时候会动手 | 默认只预览。本次启用真实输入后，每次点击或输入短文本都要确认。 | 可以中途打断，执行部分操作前会暂停让用户检查。 |

OpenAI 一栏依据其[产品介绍](https://openai.com/index/meet-skydive/)和 [Mac 使用指南](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac)。OpenSkydive 独立运行，不会打开或控制你的 ChatGPT 会话。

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

## 工作原理

- [LiveLoop.swift](Sources/AssistantCore/LiveLoop.swift) 管理画面、改口、确认和中断。[VoiceTurns.swift](Sources/AssistantCore/VoiceTurns.swift) 处理语音识别结果的修订。
- [ChatPlanner.swift](Sources/AssistantCore/ChatPlanner.swift) 构造模型请求。[StreamingPlanner.swift](Sources/AssistantCore/StreamingPlanner.swift) 解析流式回复，[Planning.swift](Sources/AssistantCore/Planning.swift) 校验动作。
- [MacDesktop.swift](Sources/OpenSkydive/MacDesktop.swift) 负责目标应用检查和系统输入。[测试用例](Tests/AssistantCoreTests) 覆盖过期画面、迟到的回复、重复确认和人工接管。

## 开发与测试

```bash
Support/swift-local test
Support/check-live
```

第一条运行 Swift 测试。第二条需要 Python 3，会在本机回环地址启动临时服务，分两段返回输入建议，验证确认前文本框保持为空、确认后才写入「你好 Mac」。它使用测试进程内的原生文本框，不会给其他应用发按键。

## 后续方向与贡献

目前最需要验证的是不同视觉模型的兼容性、独立测试窗口里的真实键鼠输入，以及用户打断后多久能停止打字。

欢迎[提交测试结果或问题](https://github.com/ericshang98/open-skydive/issues)。请附上 macOS 和 Swift 版本、所用页签、复现步骤和实际结果。公开前请移除令牌、个人信息和敏感截图。

## 许可证

[MIT](LICENSE)。OpenSkydive 是独立开源项目，与 OpenAI 无隶属关系。
