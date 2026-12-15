<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">あらゆる AI エージェントに Skydive の機能を。</p>

OpenSkydive は OpenAI とは関係のない独立したプロジェクトです。

OpenSkydive は、OpenAI Skydive の代わりに使えるオープンソースの Mac アプリです。ローカルコマンドを使うか、画像対応モデルを自分で選べます。クリック前に位置を確認でき、入力の途中でも指示を変更できます。

バージョン 0.2.0 には、外部エージェントがデスクトップを操作するための MCP サーバーや CLI はまだありません。 [連携の進捗（英語）](../../README.md#bring-your-own-agent)

Swift と SwiftUI で開発した試作版です。画面は簡体字中国語のため、以下の手順では実際のボタン名を併記しています。

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

OpenAI はモデルで、ローカルテストは色で青いマスを探します。所要時間は直接比較できません。OpenSkydive 自体の測定結果ではありません。 [測定方法とデータ](https://ericshang98.github.io/open-skydive/blue-grid/)

[アーキテクチャとソースコードの構成（英語）](../../README.md#architecture)

## ソースからビルドする

macOS 14 以降、Swift 6、macOS SDK が必要です。キーボードで練習するだけならアカウント、API キー、画面収録の許可は不要です。

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 仮想デスクトップで試す

最初の「实时演练」（練習）タブで `point to todo` と入力し、Return キーを押します。青いポインタが移動したら、`click todo` でチェックを入れます。

「写长便签」（長いメモを書く）を押し、入力中に「点击专注」（集中モードをクリック）を押してみてください。メモは途中まで残り、仮想スイッチが切り替わります。Mac 本体の設定は変わりません。「重置」で最初の状態に戻せます。

<p align="center"><img src="../practice-demo.gif" width="310" alt="仮想デスクトップでメモの入力を中断し、集中モードのスイッチをオンにする様子。"></p>

## メイン画面でボタンを探す

プロジェクトのディレクトリで別のターミナルを開き、`Support/test-window` を実行します。**Activate** ボタンが隠れないようにしてください。

1. 「实时协作 → 本机口令」を選び、「同意读取主屏 · 仅预览」（プレビューのみ）を押します。`指向 Activate` と入力すると、一致する箇所がひとつなら丸で囲まれます。
2. 実際にクリックするには「停止」を押し、テストウインドウに切り替えてからアシスタントに戻ります。「本次允许真实点击和打字」を有効にして開始し、対象のアプリを確認します。
3. `点击 Activate` を送信し、位置を確認して「确认执行这一步」（この操作を実行）を押します。「已点击」が表示されたら `输入 Sky42` を送信し、もう一度承認します。ターミナルに `matched` と表示されれば成功です。

1 回の上限は 2 分または 6 操作です。「停止」か、アシスタントにフォーカスがある状態で Esc を押すと終了します。送信済みの入力やリクエストは取り消せません。

## 権限とプライバシー

プレビューには画面収録、実際の操作にはさらにアクセシビリティの許可が必要です。音声入力にはマイクと音声認識の許可、および現在のシステム言語でのオンデバイス認識が必要です。ライブモードのローカルコマンドは中国語の動詞を使い、簡体字中国語と英語の画面表示を認識します。

ローカルコマンドはオフラインで使えます。画像対応モデルを使う場合は「实时协作 → 流式视觉模型」で Chat Completions の完全な URL、モデル名、必要に応じてトークンを入力します。「同意发送这一张」を押す前にメイン画面全体の画像と送信先を確認してください。画像と指示に加え、入力した文字を含む場合がある操作履歴も送信されます。画像の送信と操作の実行は毎回別々に承認します。

## 外出先からの操作

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ja) を使うと、パソコンで動いている Codex や Claude Code をスマートフォンから操作できます。別製品のため、OpenSkydive のセッションは引き継げません。

[モデルの接続仕様（英語）](../GUIDE.md#connect-a-vision-model) · [開発とテスト（英語）](../ARCHITECTURE.md#development) · [MIT ライセンス](../../LICENSE)
