# Agent 桥接

平时使用哪个客户端，就让哪个客户端负责推理。OpenSkydive 负责采集、校验、执行和停止。

| 从哪里下指令 | 推荐入口 | 账户和模型 |
| --- | --- | --- |
| 已有 Agent 聊天窗口 | 添加本地 MCP 工具 | 由发起请求的客户端选择。能看图的模型才可以直接理解截图 |
| 浮窗麦克风 | 设为语音 Agent 或选择语音直连 | 本机连续听写，文字交给选择的客户端，沿用该客户端的登录与计费 |
| 悬浮窗模型模式 | 选择 Codex CLI | 由本机已登录 ChatGPT 的 Codex CLI 规划。语音需本机听写或另选转写服务 |
| 自己编写的 Agent | 运行同一可执行文件，传入 `--mcp`，通过进程管道发 JSON-RPC | 可以自行实现客户端，无需嵌入 Swift 代码 |

应用不分发模型或登录凭据，也不将订阅转换为通用 API 密钥。订阅、按量付费、速率限制及可用模型取决于客户端和账户。使用外部转写服务可能另计费用。请参阅 [Codex 认证](https://developers.openai.com/codex/auth/) 和 [非交互调用](https://developers.openai.com/codex/noninteractive/)。

## 连接、聊天和授权

选择 Codex 或 Claude Code 时，应用会在本机查找该客户端的会话记录。查看列表无需录屏、辅助功能或 MCP 连接。选中聊天后，开麦才会启动接续。查看[会话选择和限制](session-link.md)。

| 想做什么 | 需要允许什么 |
| --- | --- |
| 打开浏览器等受支持的应用 | 浮窗收到完整语音指令后在本机打开。外部 MCP 的单独打开请求需点一次「打开应用」。两种方式都不会返回屏幕或取得键鼠权限 |
| 让 Agent 看主屏 | 在「权限」里开启屏幕录制。外部 Agent 需要你核对画面和接收方 |
| 让 Agent 点击或打字 | 再开启辅助功能。浮窗接续会话可在开麦后点「本次允许」，改换接收方或关麦时撤销。外部工具按任务确认 |

macOS 的系统权限由系统管理。授权给应用后，其他 Agent 仍需独立取得本次操作许可。在系统设置中按提示操作后回到 OpenSkydive，应用会重新检查。如果系统要求重启，重开同一份应用并在客户端重连该工具。

「本机已检测到」只说明找到了可执行文件。「已连接」说明客户端完成了 MCP 握手，工具进程仍在回应。每次启动工具进程产生新编号，客户端可能在多个聊天间共用一个进程。在目标聊天中让 Agent 调用 `opensky_status` 并核对编号。客户端自报的名称、模型和编号都不能认证对方身份。旧版工具仅显示 PID，重连后可核对编号。

未指定语音 Agent 时，下一次开麦会跟随浮窗中显示的受支持客户端。开麦后会锁定接收方。切换状态展示不会共享上下文或授权。每次授权请求另有独立标识，停止或撤销后连接编号保持不变。只让信任的客户端接入，尤其是可能跨聊天复用工具进程的客户端。


## 连续语音

在 Agent 页选「新建语音会话」，或从[本机记录](session-link.md)中选择一条聊天并点「继续」，回浮窗点一次麦克风。已经接入工具的受支持客户端也可以直接从浮窗开始。录音会跨句持续，本机把短暂停顿前的文字送到同一会话。单句限制 500 字，建议一次只说一个小任务。听写文本会被当作用户指令发送，注意环境中的其他人声。听写可能出错。

| 路径 | 会话与限制 |
| --- | --- |
| [Codex app-server](https://developers.openai.com/codex/app-server/) | 按完整 ID 继续原会话，或新开临时线程。核对只读限制和可用 MCP 工具。流式接收回答，改口时请求中断并等待旧轮结束 |
| [Claude Code](https://code.claude.com/docs/en/cli-reference) | 调用登录 shell 的 `claude`，以 stream-json 保持独立进程，接收增量文字。保留用户的登录和网络检查。不开终端窗口 |
| Gemini CLI、[OpenCode](https://opencode.ai/docs/acp/)、其他 [ACP](https://agentclientprotocol.com/protocol/prompt-turn) 程序 | 新开 ACP v1 会话，逐轮发送 prompt，改口时取消。自定义程序需填写支持无参数 stdio 启动的绝对路径。只选择自己信任的程序，程序按自身权限运行。宿主不提供终端和文件接口，拒绝 ACP 额外权限请求 |
| 支持语音直连的工具连接 | 只推送文字、打断和停止通知。由客户端决定如何分配到聊天及是否执行中断。界面显示交给本地桥的状态，无法确认模型读到或显示回复 |
| 仅支持普通 MCP 的客户端 | 仍可从客户端调用桌面工具。仅靠这一连接无法向既有聊天追加指令。若没有独立适配器，例如只配置 Cursor MCP 时，请提供 ACP 适配器或启用下面的通知协议 |

macOS 26 装有对应语言资源时，使用本机 SpeechAnalyzer，连续约 60 毫秒有声可触发中断，约 340 毫秒静音请求完成分句。识别器本身也可能分句。其他环境使用可用的系统本机听写，以文字变化触发中断。收音不会把每个未完成的词都发给模型。独立会话等待旧轮确认后再发送改口内容，6 秒未确认会关闭。客户端连接超时 35 秒，单轮回复超时 135 秒。可说「停止」、点击麦克风或红色停止键结束。独立模式下重新开麦会创建新会话。已选原会话的记录发生变化时需要重新选择。

开麦后可随时允许或撤销本次电脑操作。独立连接的外部客户端请求共享时，先核对目标与画面。改口或停止会请求撤销本次语音关联的授权，已完成的外部动作无法回滚。要同时停下其他连接，可在菜单栏选「停止全部任务」。

### 给自己的客户端增加语音直连

在 MCP `initialize` 的 `params.capabilities.experimental` 中声明 `{"org.openskydive/voice":{"version":1}}`，核对服务端回应后发送 `notifications/initialized`。在应用中选择这条连接的「语音直连」。从标准输出读取 JSON-RPC 通知，例如

```json
{"jsonrpc":"2.0","method":"notifications/org.openskydive/voice","params":{"sequence":1,"kind":"instruction","text":"查看当前窗口"}}
```

按连接内递增的 `sequence` 处理。收到 `interrupt` 时先取消旧任务，收到 `stop` 时停止并清空待执行指令。只有 `instruction` 可创建新用户轮次。不要把指令写入前台终端。直连断开、接收方或已报告的模型及计费变化时，应用会关闭麦克风。单个连接如用于多个聊天，需要客户端明确绑定目标聊天。

只在明确启用了 Claude Channel 的客户端环境中，才可手动使用 `--mcp --claude-channel` 请求对应的通知格式。普通 Claude Code 工具握手无法证明支持此功能，默认使用独立会话。语音桥在本机使用临时 Unix 域套接字并检查对端进程。状态同步不传输听写全文。

### 兼容单句草稿

在「语音」开启「只在本机听写草稿」后可以编辑、复制。普通 MCP 的 `opensky_listen` 可等 40 秒，用户核对连接后手动发送一条文字。该工具不能开麦。独立语音会话不提供该工具。

### 连续语音验收

需要 macOS 26、Swift 6.2 或更新版本、本机已安装的普通话识别资源和 Tingting 声音。回放由系统合成，不录真人麦克风。先执行 `Support/build-app`。

- `Support/check-handsfree` 用一个识别器实时回放普通话，驱动本地 ACP 测试客户端，验证改口、取消、继续追问和口头停止。
- `Support/check-handsfree --codex` 使用已登录的真实 Codex，可能产生费用。只提供虚拟便签工具，检查中断、演练工具回执和同一线程记忆。
- `Support/check-handsfree --claude` 通过用户登录 shell 中的 Claude Code 执行同一测试，使用客户端账户额度。测试会禁用桌面工具，只允许演练。需要 Python 3 创建与菜单栏应用相同的无控制终端环境。
- 额外传入 `--test-window` 时，演练工具成功后测试程序会在自己的窗口实际点击 Activate，输入 Sky42，检查窗口回执。需要辅助功能和屏幕录制权限。失焦停止，截图留在本机。动作由验收程序固定，未验证模型自行定位屏幕坐标。
- `Support/check-bar` 验证直连推送、换模型、断开和兼容旧请求。`Support/check-agent` 检查独立语音桥不提供也不接受等待工具。

### 本机回放记录

2026-12-15，同一台 Mac，使用 Tingting 普通话合成音频和系统本机连续识别。计时从客户端就绪后的回放开始，不含启动与登录。以下是单次观察值。

| 客户端 | 第二次检测到有声 → 程序请求中断 | 提交改口 → 完成演练回复 | 同一会话追问 | 说停止后结束 |
| --- | --- | --- | --- | --- |
| Claude Code | 15 ms | 4.2 s | 成功复述 Sky42 | 第 20.2 s |
| Codex | 15 ms | 21.6 s | 成功复述 Sky42 | 第 41.4 s |

每次提交三句，第一轮被打断，后两轮完成，只有一次虚拟便签工具回执。中断时间不含声音检测时间和服务端确认时间。另一次 Codex 回放中，改口提交约 13.8 秒后，测试程序在本机专用窗口验证了点击与输入回执。普通话合成样本中有同音词误识别，以上结果不评估真人收音质量。ACP 与主动通知使用模拟客户端测试，未对其他厂商实测。

## Claude Code 的可选终端入口

在「连接 Agent → Claude Code」点「在终端新开临时会话」会使用 macOS 终端打开应用内的 `Claude.command`。该临时入口显式使用 `--dangerously-skip-permissions` 跳过 Claude 的工具确认，仅在信任该程序时使用。浮窗语音和继续已有会话不使用此选项。脚本在新的临时工作目录中运行用户登录 shell 中的 `claude`，通过 `--strict-mcp-config` 和 `--mcp-config` 只加载当前应用的工具，使用 `--tools ""` 关闭内置工具，并附加桌面任务指引。不会自动提交任务。用户自己的 shell 配置、登录状态、权限和客户端策略仍然生效。临时目录为空时脚本在正常退出时移除它，客户端自身的历史和日志由客户端管理。

终端的「进程已完成」只说明脚本退出。若看不到新编号，先检查终端错误、登录和 `/mcp`。连接本身不授权读取主屏。CC 要进行实际操作时，需要在授权窗口选择操作范围并核对画面。切换到目标应用后再回授权窗口，避免误将终端设为目标。

已有项目可点「复制全局接入命令」，在自己的终端执行。命令调用 `claude mcp add --scope user --transport stdio openskydive --`，后接转义后的本机可执行文件路径和 `--mcp`。这会影响所有项目。已有同名服务时先核对其来源，不要覆盖未知配置。重启 CC 后在 `/mcp` 检查。要移除自己添加的注册，运行 `claude mcp remove --scope user openskydive` 并重启。临时会话只需 `/exit`。

## 在常用客户端中接入

先在项目目录运行 `Support/build-app`，再运行 `Support/start-agent.command`。也可以直接点浮窗「连接 Agent」。应用不会自动安装 MCP 服务、写入客户端配置或读取其他应用的登录文件。


1. 选择客户端，复制对应配置。参考 [Codex TOML](https://developers.openai.com/codex/mcp/)、[OpenCode 本地命令数组](https://opencode.ai/docs/mcp-servers/)、[Claude Code](https://code.claude.com/docs/en/mcp)、[Gemini CLI](https://geminicli.com/docs/tools/mcp-server/) 和 [Cursor](https://cursor.com/docs/context/mcp)。其他客户端可按通用 JSON 中的命令和参数自行适配。复制内容包含当前可执行文件的绝对路径。移动或重新命名项目后应更新这个路径。
2. 把对应项合并进客户端已有的 MCP 配置，保留它的其他服务。只支持远程 URL 的客户端无法直接启动这个本机进程。客户端可能有自己的工具审批规则。
3. 重连后，输入“请调用 opensky_demo 一次，只返回演练结果”。应看到 `Sky42`。此工具仅在内存里写虚拟便签，不获取屏幕、麦克风和辅助功能权限。
4. 要试真实控制，先在无敏感内容的桌面运行 `Support/test-window`。请 Agent 请求控制，点击 Activate，在出现的输入框输入 Sky42，然后观察结果并结束。收到请求后，核对自报名称和任务，切到目标应用，再回授权窗口，勾选允许控制并单独选择点击和打字权限，点「核对屏幕与应用」。核对目标应用、画面和接收方后再同意。若不勾选则只能观察。
5. 点击「结束会话」或按 Esc 停止，停止后未消费的编号全部失效。接管会中止当前输入并废弃旧编号，客户端需重新观察。授权有效期内客户端仍可请求新画面并发出新动作。需要彻底撤销授权时请结束会话。

通用 JSON 示例。每个客户端可能使用不同的顶层字段，核心是同一个命令和参数。

```json
{
  "mcpServers": {
    "openskydive": {
      "command": "/absolute/path/open-skydive/.build/OpenSkydive.app/Contents/MacOS/OpenSkydive",
      "args": ["--mcp"]
    }
  }
}
```

[Codex 配置](https://developers.openai.com/codex/mcp/)示例

```toml
[mcp_servers.openskydive]
command = "/absolute/path/open-skydive/.build/OpenSkydive.app/Contents/MacOS/OpenSkydive"
args = ["--mcp"]
tool_timeout_sec = 60
```

### 调用顺序和边界

实现 [MCP stdio](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) 的工具子集。一个客户端启动一个进程，标准输入和输出每行一条 UTF-8 JSON-RPC 2.0 消息。没有开放网络端口。先 `initialize`、`notifications/initialized`，再 `tools/list`、`tools/call`。同一会话保持同一进程。停止或管道关闭会撤销授权。主版本为 2025-11-25，兼容握手版本还包括 2025-06-18、2025-03-26、2024-11-05。

| 工具 | 行为 |
| --- | --- |
| `opensky_demo` | 运行离线演练，无参数 |
| `opensky_status` | 查看空闲、等待同意、预览或控制状态，不返回屏幕内容 |
| `opensky_listen` | 无参数，等用户明确发送一条文字，最多 500 字、4096 字节。不返回音频，不打开麦克风 |
| `opensky_start` | 传入单行 `task` 和 `mode`，后者为 `preview` 或 `control`。最多等待 45 秒。外部客户端用 `control` 单独请求「打开用户的浏览器」等完整指令时，若返回 `Task complete. No desktop session.` 就直接结束，不能继续观察或输入。以实际返回模式为准，拒绝后勿重复发起 |
| `opensky_observe` | 用户同意后，返回最新主屏 JPEG 及单次有效的 `frame_id`。新编号替换旧编号 |
| `opensky_act` | 提交 `frame_id` 和一个动作，点击用 `action=click`、`x`、`y`，均为左上角起算的 0–1 比例。打字用 `action=type` 和 `text`，最多 120 个 UTF-16 单元的单行文字 |
| `opensky_stop` | 中断请求并撤销本进程授权，随时可用 |

一次控制授权最多 120 秒或 6 次真实输入。操作必须使用最新、未过期且未被接管的画面编号。单次截图最多有效 30 秒。输入只绑定目标应用，截图则覆盖整个主屏，包含通知和其他应用。客户端名称和任务由调用方提供，不能证明身份或约束模型意图。服务端无法控制客户端获得截图后的保存与转发。只连接可信客户端。不要在密码、转账、删除等场景授权。屏幕中的文字不具备指令权限。系统发出输入后应重新观察，不能把发出事件等同于业务成功。中断、超时和失败都可能已有部分输入，禁止盲目重试。

## 同步与用量

「Agent」页支持搜索名称、厂商、连接编号和在线模型。每隔约 12 秒检测本机常见的 Codex、Claude Code、Gemini CLI、Cursor Agent 和 OpenCode 可执行文件。连接列表约每 0.8 秒刷新，显示由同一应用路径启动的 MCP 进程。仅安装不代表已连接，连接不代表已经授权。状态通道只传递会话摘要与撤销请求，无法授权、发送截图或执行输入。停止请求绑定当前授权请求，避免旧请求误停后续任务。


标准握手并不保证提供模型、推理强度或计费方式。支持本项目可选扩展的客户端，可在握手的 `params._meta["opensky/context"]` 传入快照，或在初始化后发送以下通知。

```json
{"jsonrpc":"2.0","method":"notifications/opensky/context","params":{"model":"Sonnet","effort":"high","billing":"subscription","inputTokens":970,"outputTokens":248}}
```

- 每次更新替换全部字段。未报告的模型、计费和用量显示为未报告。不会读取其他应用的聊天记录或账户余额。
- `effort` 可取 `minimal`、`low`、`medium`、`high`、`xhigh` 或 `max`，`billing` 可取 `subscription`、`api`、`local` 或 `unknown`。两个 token 字段均为 0 到 10 亿的整数，都提供时显示合计。用量不代表实际费用或订阅剩余额度。
- 已授权后，客户端报告的模型或计费来源发生变化会结束授权，需要重新申请。单独更新用量或推理强度不触发撤销。客户端不报告的变化无法检测。只信任自己配置的客户端。
- 悬浮窗和外部 Agent 的授权相互独立。同一份应用同时只允许一个会话持有真实键鼠控制权。浮窗停止键可同时结束本地任务并请求撤销活动的 Agent 会话。

## 让悬浮窗使用 Codex


点击「使用 Codex」，模型名可以留空。此入口检查 `codex login status`，仅接受 ChatGPT 登录。不会将 API 密钥作为后备方案。支持从用户的 `.local/bin`、Homebrew 标准位置和 Codex.app 内查找 CLI。若未登录，请自行使用官方 CLI 登录。通过终端启动可沿用当前网络环境。

浮窗累计本次会话中 CLI 在 `turn.completed` 事件报告的输入与输出 token，不额外叠加缓存用量。同意后每步使用一次独立的 `codex exec`，以只读模式启动，禁用 Shell、应用、插件、钩子和多 Agent，忽略用户配置，避免递归调用本桥。截图、登录方式检查结果、事件流和最终动作在权限为 0700 的临时目录中短暂存放，请求返回或取消后清理。异常断电或强制退出可能留下临时文件。CLI 自身的数据处理及日志由客户端控制。模型输出必须通过动作解析和目标检查。此路径存在 CLI 启动延迟，无法连续流式收听原音。实际可运行版本在这台 Mac 上为 codex-cli 0.169.0。

## 验收

```bash
Support/swift-local test
Support/build-app
Support/check-agent
Support/check-sync
```

`Support/check-sync` 以模拟客户端检查连接、模型切换、用量重置、过期撤销拒绝、当前请求撤销及断开。会出现一次授权窗口，在预览前自动撤销。

`Support/check-agent` 在打包应用中实际交换 MCP 消息，覆盖工具发现、未授权拒绝、虚拟便签、取消、停止和断开。需要 Python 3 标准库。单元测试用假设备检查画面编号替换、回放、过期、用户接管、画面改变、执行和撤销。

打包后可运行 `Support/check-sync --connections-only`，检查七条独立模拟连接、同名客户端、编号、停止和断开。测试不启动真实模型，也不请求桌面授权。

安装了 Claude Code 后，可单独运行 `Support/check-claude`。测试隔离 HOME 和 CLI 配置，使用打包脚本的启动参数，向真实 CLI 发送初始化与 MCP 状态查询，不提交用户任务。2026-12-15 本机确认返回已连接和全部六个工具。这次历史验收早于新增的 opensky_listen。此检查不涵盖终端交互登录、云端推理或真实桌面动作。实测 CC 握手没有上报模型与 token 计数。

可选地运行 `Support/check-codex --use-subscription`。它会使用当前 Codex 登录及真实额度。临时启用的 MCP 工具仅有 `opensky_demo`。脚本同时核验工具完成事件和模型最终返回的 Sky42，未修改客户端的永久配置。

2026-12-15 在本机用真实 Codex 客户端完成这项演练。反向测试把新 Logo 作为测试图片交给 Codex，得到浅蓝、深蓝与纸飞机的识别结果，成功样本约 24 秒。另已验证授权面板在同意前可被停止。此次没有用真实 Agent 读取日常桌面或驱动真实键鼠。早前独立测试窗口中的真实键鼠验收见[云端验收](cloud.md)。
