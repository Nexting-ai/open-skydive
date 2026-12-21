<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">讓任何 AI Agent 都擁有 Skydive 的能力。</p>

OpenSkydive 是獨立開源專案，與 OpenAI 無隸屬關係。

OpenSkydive 是為現有 Agent 加上語音輸入和 Mac 操作能力的開源模組。我們希望你用任何 Agent 都能像使用 Skydive 一樣自然。原本的 Agent 保留對話脈絡，預設收到聽寫文字。支援音訊的 Agent 也能在你啟用後接收錄音或音訊串流，不必另開一個語言模型。

<p align="center">
  <img src="../floating-zh.gif?v=voice-control" width="820" alt="把封面換成雪山，標題置中，然後開始播放。">
</p>

OpenSkydive 0.7.4 · 可接續本機的 Codex 或 Claude Code 對話，也能透過 MCP 連接其他用戶端。 [Agent / MCP](../../README.md#bring-your-own-agent)

介面支援八種語言，中文可選繁體或簡體。在「系統設定 → 一般 → 語言與地區 → 應用程式」指定語言，然後重新開啟 OpenSkydive。

[架構與原始碼導覽（簡體中文）](../../README.zh-CN.md#架构与源码) · [Omni 推論核心與離線重播（簡體中文）](../../research/omni/README.zh-CN.md)

## 從原始碼建置

需要 macOS 14 以上版本、Swift 6 和 macOS SDK。用鍵盤在虛擬桌面練習時，無須帳號、API 金鑰或螢幕錄製權限。

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 先在虛擬桌面試試

按 ⌘1 開啟工作區，在「即時演練」選「寫一張便籤」。輸入時按「點選待辦」，已輸入的文字會保留，虛擬待辦事項會被勾選。

## 在主螢幕上找按鈕

在專案資料夾另開終端機，執行 `Support/test-window`。讓 **Activate** 按鈕保持可見。

1. 選「即時協作 → 本機口令」，按「同意讀取主螢幕 · 僅預覽」。輸入 `指向 Activate`，若只找到一個符合的按鈕，助手就會圈出它。
2. 要實際操作，先按「停止」，切到測試視窗再回到助手。勾選「本次允許真實點選和打字」，開始後核對目標程式。
3. 輸入 `点击 Activate`，檢查位置後按「確認執行這一步」。看到「已点击」後再輸入 `输入 Sky42`，另外確認。終端機應顯示 `matched`。

每次最多 2 分鐘或 6 個動作。按「停止」或在助手取得焦點時按 Esc。已送出的點擊、文字和請求無法撤回。

## 權限與隱私

預覽需要螢幕錄製權限，實際操作另需輔助使用權限。語音輸入需要麥克風及語音辨識權限，且系統目前的語言須支援裝置端辨識。即時模式的本機口令使用簡體中文動詞，可辨識簡體中文及英文標籤。

本機口令可以離線使用。要接上視覺模型，選「即時協作 → 流式視覺模型」，填入完整的 Chat Completions 網址、模型名稱及選用的權杖。按「同意傳送這一張」前，先檢查整個主螢幕的截圖和接收網址。服務會收到這張圖、任務和本次操作紀錄，可能包含輸入過的文字。每張圖和每個動作都要分別確認。

## 點擊藍色方塊的反應時間

OpenAI 用模型找出藍色方塊，本機測試只辨識顏色。兩組平均反應時間不能直接比較，也都不代表 OpenSkydive 的速度。

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="六組藍色方塊測試，上排為 OpenAI 示範，下排為本機實測。">
  </picture>
  <br><sub>光跡根據 OpenAI 影片和本機紀錄重繪，連接依序出現的方塊，不代表滑鼠軌跡。</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">原始影片</a>
</p>

| 來源 | 測試對象 | 平均反應時間 |
| --- | --- | ---: |
| OpenAI 官方 | ChatGPT Computer Use | 4,656 ms |
| OpenAI 官方 | Skydive Default | 276 ms |
| OpenAI 官方 | Skydive Fastest | 178 ms |
| 本機實測 | Nexting MCP | 203.20 ms |
| 本機實測 | Cua Driver | 117.91 ms |
| 本機實測 | Nexting Realtime | 26.43 ms |

OpenAI 的數字取自影片結尾的 60 秒平均值，包含模型判斷所需的時間。本機三次實驗使用相同的 16 × 16 網格和目標順序。預熱三次後，從提交繪圖指令開始計時，直到測試視窗收到正確的點擊。

Nexting MCP 偵測到手動操作，在 26.47 秒後停止，共命中 130 次。Cua Driver 和 Nexting Realtime 各執行 60 秒，分別命中 507 次和 2,237 次。 [測試方法與數據](https://nexting-ai.github.io/open-skydive/zh/blue-grid/)

[中文影片](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [錄製說明](../voice-demo.md#中文)<br>
<sub>一句話，在 Mac 測試視窗中實際點按三次。使用合成語音與本機規則用戶端。</sub>

## 離開電腦後

想用手機管理電腦上的 Codex 或 Claude Code？[了解 Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh_tw)。這是獨立產品，無法接手 OpenSkydive 的工作階段。

[模型介面（英文）](../GUIDE.md#connect-a-vision-model) · [開發與測試（英文）](../ARCHITECTURE.md#development) · [MIT 授權條款](../../LICENSE)
