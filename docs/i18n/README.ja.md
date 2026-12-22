<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## 話しながら画面が変わったら、モデルは押すキーを選び直せるか

OpenSkydive の Omni 実験では、**Qwen2.5-Omni-7B** の重みを固定し、再学習せずに推論のタイミングを変えました。モデルは音声の続きを受け取り、画面の変化を見ながら候補を更新します。実際にキーを押すのは発話の終了を確認してからです。

[推論コードと Python API](../../research/omni/README.md) · [Linux と H200 での実行方法](../../research/omni/DEPLOY.md) · [実験データと検証方法](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [自作エージェントと連携する](../integrate.md) · [Mac で使う](#mac)

H200 1 枚で、中国語の合成音声による 4 つの指示を 800 ミリ秒間隔で流し、同じ音源と画像で 3 回繰り返しました。2〜4 番目の指示について、記録上の発話終了から仮想テンキーで正しいキーを押すまでを計測しました。170 ミリ秒以内に成功したのは、発話終了後に音声全体を渡した場合が **3/9**、ストリーミング推論が **9/9** でした。

別の試験では、ストリーミング推論で言い直しに対応できたのは **3/3**、単独の「停止」に従えたのは **0/3** でした。毎回余計に 1 回押しました。実際のデスクトップでの計測や、公式の [Skydive](https://openai.com/index/meet-skydive/) との同条件での比較は行っていません。

## 記録から結果を再計算する

Python 3.11 以上で記録済みのイベントを集計できます。モデルの推論は実行せず、GPU や重みのダウンロードも不要です。

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## 自作エージェントと連携する

実験用の [TypeScript モジュール](../../Runtime/README.md)を自作エージェントのセッションに組み込めます。認識途中のテキストと許可された画面を渡すと、発話中にモデルが操作案を修正できます。テキストが確定したら、エージェントは権限、フォーカス、対象を再確認してから操作し、結果を記録します。

Mac アプリを使う場合は、デスクトップ操作ツールは [MCP](../integrate.md) で接続できます。リアルタイムに音声を受け取るには、クライアントに [ACP 拡張](../live-agent.md)を実装します。JPEG プレビューの共有には別途許可が必要です。入力を継続的に処理できるかどうかは推論エンジンによって異なります。

## Mac

Mac アプリは Omni の実験とは独立しています。標準設定では Codex と Claude Code にローカルの音声認識結果とツールが返すスクリーンショットが届きます。macOS 14 以降、Swift 6、macOS SDK が必要です。

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

「高速操作」は初期設定でオンです。デスクトップへのアクセスを許可すると、画面の操作を指示した時点でメイン画面全体と表示中の操作項目がモデルの提供元に送られる場合があります。マイクをオンにする前に「音声」で設定を変更できます。「許可を取り消す」を押せば、画面を共有せずに話を続けられます。

フローティングバーでエージェント名をクリックし、Codex または Claude Code の[処理が終わっている会話](../session-link.md#in-the-floating-bar)を選びます。マイクをオンにして指示を出してください。必要に応じて macOS で画面収録とアクセシビリティを許可してください。もう一度マイクをクリックするとセッションが終了します。実行済みの操作は元に戻りません。

[モデルの接続仕様（英語）](../GUIDE.md#connect-a-vision-model) · [開発とテスト（英語）](../ARCHITECTURE.md#development) · [MIT ライセンス](../../LICENSE)
