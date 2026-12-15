<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <strong>Deutsch</strong> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Skydive für jeden KI-Agenten.</p>

OpenSkydive ist ein unabhängiges Projekt und nicht mit OpenAI verbunden.

OpenSkydive ist eine Open-Source-Alternative zu OpenAI Skydive. Nutze lokale Befehle oder verbinde ein Bildverarbeitungsmodell deiner Wahl. Prüfe vor dem Klick das Ziel und ändere den Auftrag noch während der Eingabe.

<p align="center">
  <img src="../practice-demo.gif" width="40%" alt="Ein neuer Befehl unterbricht die Eingabe einer Notiz und schaltet den Fokus auf dem virtuellen Schreibtisch ein.">
  &nbsp;
  <img src="../live.png" width="40%" alt="Vorschau lokaler Befehle im Live-Modus.">
  <br><em>Links unterbricht ein neuer Befehl die Eingabe. Rechts siehst du die Vorschau im Live-Modus.</em>
</p>

Version 0.2.0 bietet noch keinen MCP-Server und keine Kommandozeilenschnittstelle für die Desktopsteuerung durch externe Agenten. [Stand der Integrationen auf Englisch](../../README.md#bring-your-own-agent)

Der Prototyp ist in Swift und SwiftUI geschrieben. Die Oberfläche ist auf vereinfachtem Chinesisch. Die Anleitung zeigt die Beschriftungen so, wie sie in der App stehen.

[Architektur und Quellcode im Überblick (Englisch)](../../README.md#architecture)

## Aus dem Quellcode bauen

Du brauchst macOS 14 oder neuer, Swift 6 und das macOS SDK. Für die Übung mit der Tastatur brauchst du weder ein Konto noch einen API-Schlüssel oder Zugriff auf die Bildschirmaufnahme.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Auf dem virtuellen Schreibtisch üben

Gib im ersten Tab **实时演练** (Übung) den Befehl `point to todo` ein und drücke die Eingabetaste. Der blaue Zeiger wandert zur Aufgabe. Mit `click todo` hakst du sie ab.

Klicke auf **写长便签** (lange Notiz schreiben) und noch während der Eingabe auf **点击专注** (Fokus einschalten). Die angefangene Notiz bleibt stehen. Nur der virtuelle Schalter ändert sich. Mit **重置** setzt du die Übung zurück.

## Eine Schaltfläche auf dem Hauptbildschirm finden

Öffne im Projektordner ein zweites Terminal und führe `Support/test-window` aus. Die Schaltfläche **Activate** muss sichtbar bleiben.

1. Wähle **实时协作 → 本机口令** und klicke auf **同意读取主屏 · 仅预览** (nur Vorschau). Gib `指向 Activate` ein. Bei genau einem Treffer markiert ein Kreis die Schaltfläche.
2. Für einen echten Klick drückst du **停止**, wechselst zum Testfenster und zurück zum Assistenten. Aktiviere **本次允许真实点击和打字**, starte die Sitzung und prüfe die Zielanwendung.
3. Gib `点击 Activate` ein, prüfe die Markierung und klicke auf **确认执行这一步** (diesen Schritt bestätigen). Sobald **已点击** erscheint, gib `输入 Sky42` ein und bestätige erneut. Im Terminal sollte `matched` erscheinen.

Eine Sitzung endet nach spätestens zwei Minuten oder sechs Aktionen. Klicke auf **停止** oder drücke bei aktivem Assistenten Esc. Bereits ausgeführte Klicks, Eingaben und gesendete Anfragen lassen sich dadurch nicht zurücknehmen.

## Berechtigungen und Datenschutz

Für die Vorschau ist die Bildschirmaufnahme erforderlich, für Klicks und Texteingaben zusätzlich die Freigabe unter „Bedienungshilfen“. Für Sprachbefehle brauchst du Zugriff auf das Mikrofon und die lokale Spracherkennung in deiner Systemsprache. Im Live-Modus verwenden lokale Befehle chinesische Verben. Die Texterkennung unterstützt vereinfachtes Chinesisch und Englisch.

Lokale Befehle funktionieren offline. Für ein Bildverarbeitungsmodell wählst du **实时协作 → 流式视觉模型** und gibst die vollständige URL für Chat Completions, den Modellnamen und bei Bedarf ein Token ein. Prüfe vor dem Klick auf **同意发送这一张** die Zieladresse und das Bild des gesamten Hauptbildschirms. Der Dienst erhält dieses Bild, deinen Auftrag und den Aktionsverlauf, der eingegebenen Text enthalten kann. Jedes Bild und jede Aktion bestätigst du einzeln.

## Reaktionszeit beim Klick auf das blaue Feld

Nach jedem Treffer erscheint ein neues blaues Feld. Links erkennt ein Modell das Ziel, rechts zählt nur die Farbe. Die Zeiten sind nicht direkt vergleichbar. Keiner der Tests misst die Leistung von OpenSkydive.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

| Quelle | System | Mittlere Reaktionszeit |
| --- | --- | ---: |
| OpenAI-Demo | ChatGPT Computer Use | 4.656 ms |
| OpenAI-Demo | Skydive Default | 276 ms |
| OpenAI-Demo | Skydive Fastest | 178 ms |
| Lokaler Test | Nexting MCP | 203,20 ms |
| Lokaler Test | Cua Driver | 117,91 ms |
| Lokaler Test | Nexting Realtime | 26,43 ms |

Die Mittelwerte am Ende des OpenAI-Videos beziehen sich auf 60 Sekunden und schließen die Entscheidungszeit des Modells ein. Die lokalen Tests liefen auf demselben Mac mit derselben Zielfolge auf einem Raster aus 16 × 16 Feldern. Nach drei Probetreffern haben wir die Zeit vom Absenden des Zeichenbefehls bis zum Eingang des richtigen Klicks im Testfenster gemittelt.

Nexting MCP erkannte eine manuelle Eingabe und stoppte nach 26,47 s mit 130 Treffern. Cua Driver und Nexting Realtime erreichten in jeweils 60 s 507 bzw. 2.237 Treffer. [Testverfahren und Messdaten](https://ericshang98.github.io/open-skydive/blue-grid/)

## Unterwegs

[Mit Nexting kannst du Codex oder Claude Code vom Smartphone aus steuern](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_de). Nexting ist ein separates Produkt und übernimmt keine OpenSkydive-Sitzungen.

[Modellanbindung auf Englisch](../GUIDE.md#connect-a-vision-model) · [Entwicklung und Tests auf Englisch](../ARCHITECTURE.md#development) · [MIT-Lizenz](../../LICENSE)
