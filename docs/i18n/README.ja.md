<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">いつものエージェントに声をかけて Mac を操作する</h2>

ChatGPT の [Skydive](https://openai.com/index/meet-skydive/) では、モデルが音声とデスクトップ映像をリアルタイムに受け取り、[操作の途中でも指示を変更できます](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows)。OpenSkydive は、既存の会話に音声入力と Mac の操作機能を加える独立したオープンソースプロジェクトです。標準設定では Codex と Claude Code にローカルで文字起こししたテキストと静止画が届きます。

[Mac で使う](#mac) · [TypeScript](../../Runtime/README.md) · [自作エージェントと連携する](../integrate.md) · [Omni をオフラインで試す](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Skydive のベンチマーク](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="雪山の表紙を選び、タイトルを中央に配置してスライドショーを開始します。">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [デモの仕組み](../voice-demo.md)<br>
<sub>1 回の音声指示で Mac のテストアプリを 3 回クリック。合成音声とローカルのルールベースのクライアントを使用。</sub>

## Mac

macOS 14 以降、Swift 6、macOS SDK が必要です。キーボードで練習するだけならアカウント、API キー、画面収録の許可は不要です。

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

⌘1 でワークスペースを開き、「練習」で「メモを書く」を選びます。入力中に「タスクをクリック」を押すと、途中までのメモが残り、仮想のタスクにチェックが入ります。

「高速操作」は初期設定でオンです。デスクトップへのアクセスを許可すると、画面の操作を指示した時点でメイン画面全体と表示中の操作項目がモデルの提供元に送られる場合があります。マイクをオンにする前に「音声」で設定を変更できます。「許可を取り消す」を押せば、画面を共有せずに話を続けられます。

フローティングバーでエージェント名をクリックし、Codex または Claude Code の[処理が終わっている会話](../session-link.md#in-the-floating-bar)を選びます。マイクをオンにして指示を出してください。必要に応じて macOS で画面収録とアクセシビリティを許可してください。もう一度マイクをクリックするとセッションが終了します。実行済みの操作は元に戻りません。

## 自作エージェントと連携する

実験用の [TypeScript モジュール](../../Runtime/README.md)を自作エージェントのセッションに組み込めます。認識途中のテキストと許可された画面を渡すと、発話中にモデルが操作案を修正できます。テキストが確定したら、エージェントは権限、フォーカス、対象を再確認してから操作し、結果を記録します。

リポジトリのルートで Node.js 22.18 以降を使って次のサンプルを実行できます。オフラインで青の選択を取り消し、仮想の緑のボタンだけをクリックします。

```sh
node --experimental-strip-types Runtime/example.ts
```

Mac アプリを使う場合は、デスクトップ操作ツールは [MCP](../integrate.md) で接続できます。リアルタイムに音声を受け取るには、クライアントに [ACP 拡張](../live-agent.md)を実装します。JPEG プレビューの共有には別途許可が必要です。入力を継続的に処理できるかどうかは推論エンジンによって異なります。

[アーキテクチャ](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Omni をオフラインで試す

Omni は Mac アプリとは独立した実験用の推論エンジンです。リポジトリのルートで次のコマンドを実行すると、仮想テンキーで指示を言い直した記録を再生できます。Python 3.11 以上があれば、GPU やモデルの重みは不要です。

```sh
cd research/omni
python3 -m openskydive_omni demo
```

モデルは候補を 6 から 7 に変更しましたが、「停止」の後にもう一度 7 を押しました。別の再生ではローカルの停止機構が 2 回目の入力を防ぎました。[Qwen2.5-Omni で独自の音声を試す](../../research/omni/DEPLOY.md)には、Linux と H200 を使います。

## Skydive のベンチマーク

[OpenAI](https://openai.com/index/meet-skydive/) は新しい情報が画面に現れてから正しくクリックするまでを計測しています。Omni の計測区間は発話の終了から仮想キーの入力までです。両者の数値は直接比較できません。[測定方法と制約](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

## 外出先からの操作

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ja) を使うと、パソコンで動いている Codex や Claude Code をスマートフォンから操作できます。別製品のため、OpenSkydive のセッションは引き継げません。

[モデルの接続仕様（英語）](../GUIDE.md#connect-a-vision-model) · [開発とテスト（英語）](../ARCHITECTURE.md#development) · [MIT ライセンス](../../LICENSE)
