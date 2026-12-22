<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <strong>Deutsch</strong> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## Kann das Modell seine Entscheidung noch während des Sprechens ändern?

Im Omni-Experiment von OpenSkydive haben wir den Ablauf der Inferenz von **Qwen2.5-Omni-7B** geändert. Die Gewichte blieben unverändert, ein weiteres Training war nicht nötig. Das Modell verarbeitet die eintreffenden Audiopakete und wechselnde Bilder. Es kann die vorgeschlagene Taste ändern, bis das Ende der Äußerung bestätigt ist. Erst dann wird die Taste gedrückt.

[Inferenzcode und Python-API](../../research/omni/README.md) · [Betrieb auf Linux mit H200](../../research/omni/DEPLOY.md) · [Messdaten und Methode](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [Eigenen Agenten anbinden](../integrate.md) · [Mac einrichten](#mac)

Auf einer H200 liefen dieselben vier synthetisch gesprochenen Anweisungen auf Mandarin mit 800 ms Pause dreimal durch. Bei den Anweisungen zwei bis vier haben wir vom markierten Sprachende bis zum korrekten Tastendruck auf einem virtuellen Ziffernblock gemessen. Mit vollständigem Audio nach Sprachende lagen **3/9** Eingaben innerhalb von 170 ms, mit Streaming **9/9**. Beide Durchläufe verwendeten dieselben Bilder und Modellgewichte.

Im separaten Korrekturtest folgte das Modell im Streaming-Modus **3/3** geänderten Anweisungen. Beim anschließenden einzelnen Stoppbefehl lag die Erfolgsquote bei **0/3**. Das Modell drückte jedes Mal eine Taste zu viel. Es gab weder einen Test auf einem echten Desktop noch einen direkten Vergleich mit [Skydive](https://openai.com/index/meet-skydive/).

## Ergebnisse offline nachrechnen

Mit Python 3.11 oder neuer kannst du die aufgezeichneten Ereignisse auswerten. Es läuft keine neue Inferenz. Du brauchst dafür weder eine GPU noch die Modellgewichte.

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## Eigenen Agenten anbinden

Bette das experimentelle [TypeScript-Modul](../../Runtime/README.md) direkt in deine Sitzung ein. Liefere laufende Transkripte und freigegebene Bildschirmbilder. Dein Modell kann Entwürfe ändern, während du sprichst. Erst nach dem endgültigen Text prüft dein Agent Berechtigung, Fokus und Ziel erneut, führt die Aktion aus und speichert das Ergebnis.

Mit der Mac-App kannst du Desktop-Werkzeuge über [MCP](../integrate.md) einbinden. Für Live-Audio braucht dein Client die [ACP-Erweiterung](../live-agent.md). JPEG-Vorschauen erfordern eine eigene Freigabe. Ob das Modell die Daten laufend auswerten kann, hängt von deinem Backend ab.

## Mac

Die Mac-App läuft unabhängig vom Omni-Experiment. Codex und Claude Code erhalten standardmäßig lokal transkribierten Text und Screenshots aus den Werkzeugen. Du brauchst macOS 14 oder neuer, Swift 6 und das macOS SDK.

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

**Schnellaktionen** sind standardmäßig aktiv. Bei erteiltem Zugriff kann ein visueller Befehl sofort den gesamten Hauptbildschirm und sichtbare Bedienelemente an den Modellanbieter senden. Ändere die Option vor dem Mikrofonstart unter **Sprache**. Mit **Entziehen** kannst du ohne Desktop-Zugriff weitersprechen.

Klicke in der schwebenden Leiste auf den Agenten und wähle eine [Unterhaltung ohne laufende Aufgaben](../session-link.md#in-the-floating-bar) in Codex oder Claude Code. Starte das Mikrofon und nenne deine Aufgabe. Erlaube bei Bedarf in macOS die Bildschirmaufnahme und den Zugriff auf die Bedienungshilfen. Ein weiterer Klick aufs Mikrofon beendet die Sitzung. Bereits ausgeführte Aktionen bleiben bestehen.

[Modellanbindung auf Englisch](../GUIDE.md#connect-a-vision-model) · [Entwicklung und Tests auf Englisch](../ARCHITECTURE.md#development) · [MIT-Lizenz](../../LICENSE)
