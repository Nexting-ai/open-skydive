<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <strong>Deutsch</strong> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Steuere deinen Mac per Sprache mit deinem eigenen Agenten.</h2>

Bei [Skydive](https://openai.com/index/meet-skydive/) in ChatGPT verarbeitet das Modell Sprache und Bildschirmvideo fortlaufend. Du kannst [während der Arbeit die Richtung ändern](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). OpenSkydive ist ein unabhängiges Open-Source-Projekt. Es bringt Sprachsteuerung und Desktop-Werkzeuge in deine bestehende Unterhaltung. Codex und Claude Code erhalten standardmäßig lokal erkannten Text und bei Bedarf einzelne Screenshots.

[Mac einrichten](#mac) · [TypeScript](../../Runtime/README.md) · [Eigenen Agenten anbinden](../integrate.md) · [Omni offline ausprobieren](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Skydive-Benchmark](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Berge auswählen, Titel zentrieren und Präsentation starten.">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [So funktioniert es](../voice-demo.md)<br>
<sub>Ein Sprachbefehl, drei Klicks in einer Mac-Test-App. Mit synthetischer Stimme und einem lokalen regelbasierten Client.</sub>

## Mac

Du brauchst macOS 14 oder neuer, Swift 6 und das macOS SDK. Für die Übung mit der Tastatur brauchst du weder ein Konto noch einen API-Schlüssel oder Zugriff auf die Bildschirmaufnahme.

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Öffne den Arbeitsbereich mit ⌘1. Wähle **Üben** und dann **Notiz schreiben**. Klicke während der Eingabe auf **Aufgabe klicken**. Der Text bleibt stehen und die virtuelle Aufgabe wird abgehakt.

**Schnellaktionen** sind standardmäßig aktiv. Bei erteiltem Zugriff kann ein visueller Befehl sofort den gesamten Hauptbildschirm und sichtbare Bedienelemente an den Modellanbieter senden. Ändere die Option vor dem Mikrofonstart unter **Sprache**. Mit **Entziehen** kannst du ohne Desktop-Zugriff weitersprechen.

Klicke in der schwebenden Leiste auf den Agenten und wähle eine [Unterhaltung ohne laufende Aufgaben](../session-link.md#in-the-floating-bar) in Codex oder Claude Code. Starte das Mikrofon und nenne deine Aufgabe. Erlaube bei Bedarf in macOS die Bildschirmaufnahme und den Zugriff auf die Bedienungshilfen. Ein weiterer Klick aufs Mikrofon beendet die Sitzung. Bereits ausgeführte Aktionen bleiben bestehen.

## Eigenen Agenten anbinden

Bette das experimentelle [TypeScript-Modul](../../Runtime/README.md) direkt in deine Sitzung ein. Liefere laufende Transkripte und freigegebene Bildschirmbilder. Dein Modell kann Entwürfe ändern, während du sprichst. Erst nach dem endgültigen Text prüft dein Agent Berechtigung, Fokus und Ziel erneut, führt die Aktion aus und speichert das Ergebnis.

Im Projektverzeichnis mit Node.js 22.18 oder neuer ausprobieren. Das Offline-Beispiel verwirft Blau und klickt nur auf die virtuelle grüne Schaltfläche.

```sh
node --experimental-strip-types Runtime/example.ts
```

Mit der Mac-App kannst du Desktop-Werkzeuge über [MCP](../integrate.md) einbinden. Für Live-Audio braucht dein Client die [ACP-Erweiterung](../live-agent.md). JPEG-Vorschauen erfordern eine eigene Freigabe. Ob das Modell die Daten laufend auswerten kann, hängt von deinem Backend ab.

[Architektur](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Omni offline ausprobieren

Omni ist ein eigenständiges Experiment außerhalb der Mac-App. Im Projektverzeichnis kannst du mit Python 3.11 oder neuer eine aufgezeichnete Korrektur auf einem virtuellen Tastenfeld abspielen. Dafür brauchst du weder GPU noch Modellgewichte.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

Das Modell wechselte von 6 auf 7, drückte nach „Stopp“ aber erneut die 7. In einer separaten Wiedergabe blockierte der lokale Schutz diesen zweiten Tastendruck. Die [Anleitung für eigene Tests mit Qwen2.5-Omni](../../research/omni/DEPLOY.md) zeigt die Einrichtung unter Linux mit einer H200.

## Skydive-Benchmark

[OpenAI](https://openai.com/index/meet-skydive/) misst die Zeit vom Erscheinen einer neuen Bildinformation bis zum richtigen Klick. Omni misst vom Ende der Spracheingabe bis zum virtuellen Tastendruck. Diese Werte lassen sich nicht direkt vergleichen. [Testaufbau und Grenzen](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive).

## Unterwegs

[Mit Nexting kannst du Codex oder Claude Code vom Smartphone aus steuern](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_de). Nexting ist ein separates Produkt und übernimmt keine OpenSkydive-Sitzungen.

[Modellanbindung auf Englisch](../GUIDE.md#connect-a-vision-model) · [Entwicklung und Tests auf Englisch](../ARCHITECTURE.md#development) · [MIT-Lizenz](../../LICENSE)
