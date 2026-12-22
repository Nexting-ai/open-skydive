<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">用語音指揮你慣用的 Agent 操作 Mac</h2>

ChatGPT 的 [Skydive](https://openai.com/index/meet-skydive/) 讓模型持續接收語音和桌面影像，你可以[在操作中途改口](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows)。OpenSkydive 是獨立的開源專案，為你原本的對話加上語音輸入與 Mac 操作工具。預設情況下，Codex 和 Claude Code 會收到 Mac 本機聽寫的文字與單張螢幕截圖。

[在 Mac 上使用](#mac) · [TypeScript](../../Runtime/README.md) · [接入自己的 Agent](../integrate.zh-CN.md) · [離線重播 Omni](../../research/omni/README.zh-CN.md) · [Linux + H200](../../research/omni/DEPLOY.zh-CN.md) · [Skydive 評測](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-zh.gif?v=voice-control" width="820" alt="把封面換成雪山，標題置中，然後開始播放。">
</p>

[中文影片](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [錄製說明](../voice-demo.md#中文)<br>
<sub>一句話，在 Mac 測試視窗中實際點按三次。使用合成語音與本機規則用戶端。</sub>

## Mac

需要 macOS 14 以上版本、Swift 6 和 macOS SDK。用鍵盤在虛擬桌面練習時，無須帳號、API 金鑰或螢幕錄製權限。

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

按 ⌘1 開啟工作區，在「即時演練」選「寫一張便籤」。輸入時按「點選待辦」，已輸入的文字會保留，虛擬待辦事項會被勾選。

「快速操作」預設開啟。授予桌面存取權後，指示 Agent 操作畫面時，整個主螢幕及可見控制項的資訊可能立即傳給模型供應商。你可以在開啟麥克風前到「語音」變更設定。點選「撤銷」就能停止分享桌面，繼續對話。

點選浮動列上的 Agent 名稱，挑選 Codex 或 Claude Code 中[目前沒有工作在執行的對話](../session-link.md#in-the-floating-bar)。開啟麥克風後就能說出指令。如有需要，依 macOS 提示開啟螢幕錄製與輔助使用權限。再次點選麥克風即可結束，已執行的操作會保留。

## 接入自己的 Agent

將實驗性的 [TypeScript 模組](../../Runtime/README.md) 嵌入現有對話，傳入逐步更新的聽寫文字和獲准分享的畫面，讓模型在你說話時修正操作計畫。文字定稿後，Agent 必須再次核對權限、焦點與目標，才能執行操作並記錄結果。

在專案根目錄用 Node.js 22.18 以上版本執行離線範例。範例會取消點選藍色的計畫，只點選虛擬的綠色按鈕。

```sh
node --experimental-strip-types Runtime/example.ts
```

若使用 Mac 應用程式，請透過 [MCP](../integrate.zh-CN.md) 接上桌面操作工具。如果需要即時音訊，請在用戶端實作 [ACP 擴充功能](../live-agent.md)。分享 JPEG 預覽需要另外授權。模型能否持續處理這些輸入，取決於你的推論引擎。

[架構](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## 離線重播 Omni

Omni 是獨立於 Mac 應用程式的實驗性推論核心。在專案根目錄執行以下指令，重播一次在虛擬數字鍵盤上中途改口的紀錄。只需 Python 3.11 以上版本，不用下載模型權重或準備 GPU。

```sh
cd research/omni
python3 -m openskydive_omni demo
```

模型將候選按鍵從 6 改為 7，但聽到「停止」後又多按了一次 7。另一次重播加入本機攔截機制，擋下這次多餘的輸入。若要換成自己的錄音，請參考 [Linux 與 H200 上的 Qwen2.5-Omni 部署指南](../../research/omni/DEPLOY.zh-CN.md)。

## Skydive 評測

[OpenAI](https://openai.com/index/meet-skydive/) 測量的是畫面出現新資訊到正確點擊的時間。Omni 從說完話算到虛擬按鍵生效。兩者的起點與終點都不同，數字無法直接比較。[評測方法與限制](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

## 離開電腦後

想用手機管理電腦上的 Codex 或 Claude Code？[了解 Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh_tw)。這是獨立產品，無法接手 OpenSkydive 的工作階段。

[模型介面（英文）](../GUIDE.md#connect-a-vision-model) · [開發與測試（英文）](../ARCHITECTURE.md#development) · [MIT 授權條款](../../LICENSE)
