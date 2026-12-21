<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">あらゆる AI エージェントに Skydive の機能を。</p>

OpenSkydive は OpenAI とは関係のない独立したプロジェクトです。

OpenSkydive は、普段のエージェントに音声入力と Mac の操作機能を追加するオープンソースのモジュールです。どのエージェントでも Skydive のように自然に操作できることを目指しています。会話の文脈はエージェントが保持し、通常はテキストを受け取ります。対応するエージェントでは音声も送信できます。別の言語モデルは不要です。

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="雪山の表紙を選び、タイトルを中央に配置してスライドショーを開始します。">
</p>

OpenSkydive 0.7.4 · Codex や Claude Code のローカルの会話を再開できます。MCP でクライアントを接続することもできます。 [Agent / MCP](../../README.md#bring-your-own-agent)

画面は8言語に対応し、中国語は簡体字と繁体字を選べます。「システム設定 → 一般 → 言語と地域 → アプリケーション」で言語を選び、OpenSkydive を開き直してください。

[アーキテクチャとソースコードの構成（英語）](../../README.md#architecture) · [Omni 推論エンジンとオフライン再生（英語）](../../research/omni/README.md)

## ソースからビルドする

macOS 14 以降、Swift 6、macOS SDK が必要です。キーボードで練習するだけならアカウント、API キー、画面収録の許可は不要です。

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 仮想デスクトップで試す

⌘1 でワークスペースを開き、「練習」で「メモを書く」を選びます。入力中に「タスクをクリック」を押すと、途中までのメモが残り、仮想のタスクにチェックが入ります。

## メイン画面でボタンを探す

プロジェクトのディレクトリで別のターミナルを開き、`Support/test-window` を実行します。**Activate** ボタンが隠れないようにしてください。

1. 「ライブ → 端末内コマンド」を選び、「画面の読み取りを許可・プレビューのみ」を押します。`指向 Activate` と入力すると、一致する箇所がひとつなら丸で囲まれます。
2. 実際にクリックするには「停止」を押し、テストウインドウに切り替えてからアシスタントに戻ります。「このセッションで実際のクリックと入力を許可」を有効にして開始し、対象のアプリを確認します。
3. `点击 Activate` を送信し、位置を確認して「この操作を承認」を押します。「已点击」が表示されたら `输入 Sky42` を送信し、もう一度承認します。ターミナルに `matched` と表示されれば成功です。

1 回の上限は 2 分または 6 操作です。「停止」か、アシスタントにフォーカスがある状態で Esc を押すと終了します。送信済みの入力やリクエストは取り消せません。

## 権限とプライバシー

プレビューには画面収録、実際の操作にはさらにアクセシビリティの許可が必要です。音声入力にはマイクと音声認識の許可、および現在のシステム言語でのオンデバイス認識が必要です。ライブモードのローカルコマンドは中国語の動詞を使い、簡体字中国語と英語の画面表示を認識します。

ローカルコマンドはオフラインで使えます。画像対応モデルを使う場合は「ライブ → 視覚モデル（ストリーム）」で Chat Completions の完全な URL、モデル名、必要に応じてトークンを入力します。「この画像だけ送信」を押す前にメイン画面全体の画像と送信先を確認してください。画像と指示に加え、入力した文字を含む場合がある操作履歴も送信されます。画像の送信と操作の実行は毎回別々に承認します。

## 青いマスをクリックするまでの時間

OpenAI はモデルで青いマスを探し、Mac でのテストは色だけで判定します。両者の時間は直接比較できず、いずれも OpenSkydive 自体の測定値ではありません。

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="青いマスの位置を示す6つのテスト。上段は OpenAI、下段は Mac での実測です。">
  </picture>
  <br><sub>光の線は OpenAI の動画と Mac のログから取得したマスの位置を出現順に結んだものです。マウスの動きは示していません。</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">元の映像</a>
</p>

| 出典 | テスト対象 | 平均反応時間 |
| --- | --- | ---: |
| OpenAI 公式 | ChatGPT Computer Use | 4,656 ms |
| OpenAI 公式 | Skydive Default | 276 ms |
| OpenAI 公式 | Skydive Fastest | 178 ms |
| 手元の Mac | Nexting MCP | 203.20 ms |
| 手元の Mac | Cua Driver | 117.91 ms |
| 手元の Mac | Nexting Realtime | 26.43 ms |

OpenAI の数値は公式動画の最後に表示される 60 秒間の平均で、モデルの判断時間を含みます。手元の Mac では 16 × 16 のマスに同じ順序で目標を表示しました。練習用の 3 回を除き、描画命令の送信からテストウィンドウが正しいクリックを受け取るまでの時間を平均しました。

Nexting MCP は手動操作を検出し、26.47 秒で停止しました（130 回成功）。Cua Driver と Nexting Realtime はそれぞれ 60 秒間で 507 回、2,237 回成功しました。 [測定方法とデータ](https://nexting-ai.github.io/open-skydive/blue-grid/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [デモの仕組み](../voice-demo.md)<br>
<sub>1 回の音声指示で Mac のテストアプリを 3 回クリック。合成音声とローカルのルールベースのクライアントを使用。</sub>

## 外出先からの操作

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ja) を使うと、パソコンで動いている Codex や Claude Code をスマートフォンから操作できます。別製品のため、OpenSkydive のセッションは引き継げません。

[モデルの接続仕様（英語）](../GUIDE.md#connect-a-vision-model) · [開発とテスト（英語）](../ARCHITECTURE.md#development) · [MIT ライセンス](../../LICENSE)
