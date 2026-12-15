# One voice command, three clicks

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [中文](#中文)

> Choose the mountains, center the title, and start the slideshow.

The recording starts with desktop access granted for one session. OpenSkydive forwards the completed utterance to **Slide Agent**, a local rule-based test client, over ACP. The client uses the slide app’s control positions and calls OpenSkydive’s MCP tools to observe the screen and click. The Mac test window reports each change. The cursor highlight follows the system pointer.

The clips use synthesized speech. The Chinese recording uses the app’s on-device speech replay. For English, the recording harness uses PocketSphinx with a slide-command grammar and feeds recognized words into the same turn handler. The waveform comes from the audio. Both runs exercise real Mac clicks. They do not measure model reasoning or live microphone accuracy.

[Use your own agent](agent.md) · [Connect a local conversation](session-link.md)

## 中文

> 把封面换成雪山，标题居中，然后开始放映。

录制开始前已为本次会话授权。OpenSkydive 在一句话结束后自动通过 ACP 把文字交给本地规则客户端 **Slide Agent**。客户端根据测试窗口提供的控件位置，通过 OpenSkydive 的 MCP 工具观察屏幕、发出点击。Mac 测试窗口逐步核对封面、标题位置和放映状态。光标高亮跟随系统鼠标位置。

两段录屏均使用合成语音。中文走应用内的本机语音回放识别，英文由录制工具用 PocketSphinx 和幻灯片指令语法识别，再把识别结果交给同一套语音处理逻辑。波形来自原始音频。演示验证了 Mac 上的实际点击，未测试大模型推理能力或现场麦克风识别率。

[接入自己的 Agent](agent.md) · [继续本机对话](session-link.md)
