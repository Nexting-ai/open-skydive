<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## 模型能一邊聽、一邊看畫面，還能在按鍵前改變決定嗎？

OpenSkydive 的 Omni 實驗調整了 **Qwen2.5-Omni-7B** 的推論方式，保留原始權重，沒有重新訓練。模型一邊接收語音片段和變化中的畫面，一邊修正候選按鍵。系統確認話尾後才執行。

[推論核心與 Python 介面](../../research/omni/README.zh-CN.md) · [在 Linux 和 H200 上部署](../../research/omni/DEPLOY.zh-CN.md) · [核對原始紀錄](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [接入自己的 Agent](../integrate.zh-CN.md) · [在 Mac 上使用](#mac)

在一張 H200 上，我們將同一組四句合成的中文指令重播三次，句間隔 800 毫秒。計時從標記的話尾到虛擬數字鍵盤按下正確按鍵。第二、三、四句合計九次，等整句語音收完再推論有 **3/9** 在 170 毫秒內完成，串流推論有 **9/9**。兩組使用相同的畫面和模型權重。

另測改口與停止時，串流模型正確處理了 **3/3** 次改口，單獨說「停止」則 **0/3** 成功，每次都多按了一鍵。這是實驗紀錄，尚未在真實桌面上測試，也未與官方 [Skydive](https://openai.com/index/meet-skydive/) 同場比較。

## 離線復算

使用 Python 3.11 以上版本即可從紀錄重新計分，不必下載模型權重或使用 GPU。這個指令不會重新執行推論。

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## 接入自己的 Agent

將實驗性的 [TypeScript 模組](../../Runtime/README.md) 嵌入現有對話，傳入逐步更新的聽寫文字和獲准分享的畫面，讓模型在你說話時修正操作計畫。文字定稿後，Agent 必須再次核對權限、焦點與目標，才能執行操作並記錄結果。

若使用 Mac 應用程式，請透過 [MCP](../integrate.zh-CN.md) 接上桌面操作工具。如果需要即時音訊，請在用戶端實作 [ACP 擴充功能](../live-agent.md)。分享 JPEG 預覽需要另外授權。模型能否持續處理這些輸入，取決於你的推論引擎。

## Mac

Mac 應用程式獨立於 Omni 實驗。Codex 和 Claude Code 預設接收本機聽寫的文字與工具回傳的截圖。需要 macOS 14 以上版本、Swift 6 和 macOS SDK。

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

「快速操作」預設開啟。授予桌面存取權後，指示 Agent 操作畫面時，整個主螢幕及可見控制項的資訊可能立即傳給模型供應商。你可以在開啟麥克風前到「語音」變更設定。點選「撤銷」就能停止分享桌面，繼續對話。

點選浮動列上的 Agent 名稱，挑選 Codex 或 Claude Code 中[目前沒有工作在執行的對話](../session-link.md#in-the-floating-bar)。開啟麥克風後就能說出指令。如有需要，依 macOS 提示開啟螢幕錄製與輔助使用權限。再次點選麥克風即可結束，已執行的操作會保留。

[模型介面（英文）](../GUIDE.md#connect-a-vision-model) · [開發與測試（英文）](../ARCHITECTURE.md#development) · [MIT 授權條款](../../LICENSE)
