<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">讓任何 AI Agent 都擁有 Skydive 的能力。</p>

OpenSkydive 是獨立開源專案，與 OpenAI 無隸屬關係。

這個 OpenAI Skydive 開源替代方案支援本機指令，也能連接自選的視覺模型。你可以先確認按鈕位置，再批准點擊，輸入到一半也能改口。

0.2.0 版尚未提供讓外部 Agent 直接操作桌面的 MCP 伺服器或命令列介面。 [查看整合進度（英文）](../../README.md#bring-your-own-agent)

這是以 Swift 和 SwiftUI 開發的原型。應用程式介面為簡體中文，以下保留畫面上的按鈕名稱，方便對照。

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

OpenAI 用模型找藍色方塊，本機實驗只辨識顏色。兩組耗時無法直接比較，六項測試都未測量 OpenSkydive 本身。 [測試方法與數據](https://ericshang98.github.io/open-skydive/zh/blue-grid/)

[架構與原始碼導覽（簡體中文）](../../README.zh-CN.md#架构与源码)

## 從原始碼建置

需要 macOS 14 以上版本、Swift 6 和 macOS SDK。用鍵盤在虛擬桌面練習時，無須帳號、API 金鑰或螢幕錄製權限。

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 先在虛擬桌面試試

在「实时演练」分頁輸入 `point to todo`，按 Return，藍色游標會指向待辦事項。再輸入 `click todo` 就能勾選。點「写长便签」，趁文字還在出現時點「点击专注」。便條會保留已輸入的文字，Mac 的專注模式不受影響。按「重置」可還原。

<p align="center"><img src="../practice-demo.gif" width="310" alt="輸入便條時切換指令，游標轉向虛擬的專注模式開關。"></p>

## 在主螢幕上找按鈕

在專案資料夾另開終端機，執行 `Support/test-window`。讓 **Activate** 按鈕保持可見。

1. 選「实时协作 → 本机口令」，按「同意读取主屏 · 仅预览」。輸入 `指向 Activate`，若只找到一個符合的按鈕，助手就會圈出它。
2. 要實際操作，先按「停止」，切到測試視窗再回到助手。勾選「本次允许真实点击和打字」，開始後核對目標程式。
3. 輸入 `点击 Activate`，檢查位置後按「确认执行这一步」。看到「已点击」後再輸入 `输入 Sky42`，另外確認。終端機應顯示 `matched`。

每次最多 2 分鐘或 6 個動作。按「停止」或在助手取得焦點時按 Esc。已送出的點擊、文字和請求無法撤回。

## 權限與隱私

預覽需要螢幕錄製權限，實際操作另需輔助使用權限。語音輸入需要麥克風及語音辨識權限，且系統目前的語言須支援裝置端辨識。即時模式的本機口令使用簡體中文動詞，可辨識簡體中文及英文標籤。

本機口令可以離線使用。要接上視覺模型，選「实时协作 → 流式视觉模型」，填入完整的 Chat Completions 網址、模型名稱及選用的權杖。按「同意发送这一张」前，先檢查整個主螢幕的截圖和接收網址。服務會收到這張圖、任務和本次操作紀錄，可能包含輸入過的文字。每張圖和每個動作都要分別確認。

## 離開電腦後

想用手機管理電腦上的 Codex 或 Claude Code？[了解 Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_zh_tw)。這是獨立產品，無法接手 OpenSkydive 的工作階段。

[模型介面（英文）](../GUIDE.md#connect-a-vision-model) · [開發與測試（英文）](../ARCHITECTURE.md#development) · [MIT 授權條款](../../LICENSE)
