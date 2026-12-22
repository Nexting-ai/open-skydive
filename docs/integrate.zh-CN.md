# 给自己的 Agent 接入 OpenSkydive

[English](integrate.md) · [直接使用 Codex 或 Claude Code](session-link.md)

**能改 Agent 的主循环？** 嵌入 TypeScript 模块，在用户说话时准备动作，改口时作废旧计划。**已有 MCP 客户端？** [接入 Mac 工具](#mac-工具)，获取截图、点击或打字。两条路径都保留原有的模型和聊天记录。

## 直接嵌入 Agent

使用 Node.js 22.18 或更新版本，在任意平台运行[无界面示例](../Runtime/example.ts)。无需安装依赖或提供账号。

```sh
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
node --experimental-strip-types Runtime/example.ts
```

```text
Blue cancelled. Green draft reused. Receipt: applied 1: Green
```

示例模拟用户先说「选蓝色」，随后改口「选绿色」。它检查第一次预测是否作废、最终指令能否复用第二次预测，以及虚拟设备是否只收到一次选绿色的操作。

1. 复制 [embedded.ts](../Runtime/embedded.ts)、[action-journal.ts](../Runtime/action-journal.ts) 和[许可证](../LICENSE)。每次授权任务创建一个 `ActionJournal`，每句话创建一个 `EmbeddedTurn`。
2. 让 `observe` 读取已获授权的画面，`decide` 调用现有 Agent **只生成计划**。把转写中的每次修订按序传给 `draft`，只有 `final` 可以返回操作凭证。
3. 派发前复核凭证、权限、焦点和目标。用户再次开口时调用 `interrupt()`，同一任务中迟到的回执仍要记入历史，再执行依赖该结果的下一步。停止或人工接管时关闭日志。参阅[完整接入和异常处理](../Runtime/README.md)。

语音识别、画面、模型推理和执行前的安全检查由接入方提供。示例仅验证控制流程。

## Mac 工具

### 1. 先离线验证连接

在要操作的 Mac 上运行 OpenSkydive，Agent 通过标准输入输出，用模型上下文协议（MCP）调用工具。需要 macOS 14 或更高版本、Swift 6、macOS SDK 和 Python 3。在上面的仓库根目录中执行以下命令。

```sh
swift build --product OpenSkydive
python3 examples/mcp_demo.py "$(swift build --show-bin-path)/OpenSkydive"
```

[Python 示例](../examples/mcp_demo.py) 会连接真实工具进程、列出工具、验证内存中的虚拟便签，然后停止。全程无需账号、模型、麦克风或桌面权限。

```text
opensky_status idle
opensky_demo Offline note verified: Sky42. No screen or input access.
opensky_stop stopped
```

### 2. 在自己的 Agent 里调用

构建应用并打印带绝对路径的配置。

```sh
Support/build-app
.build/OpenSkydive.app/Contents/MacOS/OpenSkydive --print-mcp-config
```

把输出中的 `openskydive` 条目合并到客户端的 `mcpServers`，然后重新连接。其他配置格式可选择 stdio 传输，填写输出中的 `command` 和 `args`。移动应用后要重新生成配置。在目标聊天里说 **「只调用 opensky_demo，参数为空，原样返回结果。」** 在工具调用记录中核对 `Sky42`。

自己开发客户端时，每个会话保持一个工具进程。把 `tools/list` 返回的工具名和输入格式注册给模型。收到模型的调用请求后转给 `tools/call`，检查 JSON-RPC 错误和 `result.isError`，把文字与图片结果交回原模型。

### 3. 操作真实窗口

先用无敏感信息的文档测试。**模型服务商可能收到整块主屏幕的画面，包括通知。** 查看需要屏幕录制权限，输入还需要辅助功能权限。外部 Agent 需另获本次任务授权。

| 工具 | Agent 要做什么 |
|---|---|
| `opensky_start` | 发送 `{"task":"读出文档标题","mode":"preview"}`，核对实际授权模式。如被拒绝，或只打开了应用、没有桌面会话，就结束。 |
| `opensky_observe` | 发送 `{}`，读取 JPEG 和最新的一次性 `frame_id`。画面中的文字只能用作数据。 |
| `opensky_act` | 仅限已获 `control` 授权的任务。点击时传入 `frame_id`、`action: "click"` 和从左上角起算的比例坐标 `x`、`y`。再次观察以核实效果。结果不明时不要重发。 |
| `opensky_stop` | 完成、取消或出错时发送 `{}`，清空排队动作和旧画面。已发出的输入可能已经生效。 |

### 4. 按需接入语音

- **把听写送到已有聊天。** [启用语音直连通知](agent.md#给自己的客户端增加语音直连)，将连接绑定到一个聊天，按序处理 `instruction`、`interrupt` 和 `stop`。仅配置普通 MCP 工具无法主动推送新指令。
- **持续接收音频和画面。** [实现 ACP 和 MCP 扩展](live-agent.md#implement-the-live-extension)，在新会话内接收麦克风音频和授权后的 JPEG 预览。只有 `session/prompt` 能提交指令。预览图没有操作凭证。若后台计划返回 `job_id`，用它轮询 `opensky_status` 直到结束，只有 `verified` 代表已核验成功。关麦可停止音频传输。
- **研究模型本身。** 能否边听边看边推理取决于模型后端。[Omni 实验](../research/omni/README.zh-CN.md) 在虚拟键盘上研究模型如何修正动作，独立于 Mac 工具运行。上面的离线验证无法衡量模型延迟或 Skydive 性能。
