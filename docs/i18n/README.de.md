<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <strong>Deutsch</strong> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Skydive für jeden KI-Agenten.</p>

OpenSkydive ist ein unabhängiges Projekt und nicht mit OpenAI verbunden.

OpenSkydive ist eine Open-Source-Alternative zu OpenAI Skydive. Nutze lokale Befehle oder verbinde ein Bildverarbeitungsmodell deiner Wahl. Prüfe vor dem Klick das Ziel und ändere den Auftrag noch während der Eingabe.

<p align="center">
  <img src="../floating-en.gif" width="760" alt="Ein lokaler Testclient simuliert Claude Code. Vor dem Senden wird Donnerstag auf Freitag geändert.">
  <br><sub><a href="https://github.com/Nexting-ai/open-skydive/tree/codex/skydive-localized-preview">Entwicklungsvorschau</a> · Ein lokaler Testclient simuliert Claude Code. Vor dem Senden wird Donnerstag auf Freitag geändert.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/floating-en.mp4">English MP4</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-zh.mp4">中文 MP4</a>
</p>

Version 0.2.0 bietet noch keinen MCP-Server und keine Kommandozeilenschnittstelle für die Desktopsteuerung durch externe Agenten. [Stand der Integrationen auf Englisch](../../README.md#bring-your-own-agent)

Die App unterstützt acht Sprachen, darunter Chinesisch in beiden Schriftvarianten. Unter **Systemeinstellungen → Allgemein → Sprache & Region → Programme** die Sprache wählen und OpenSkydive neu öffnen.

[Architektur und Quellcode im Überblick (Englisch)](../../README.md#architecture)

## Aus dem Quellcode bauen

Du brauchst macOS 14 oder neuer, Swift 6 und das macOS SDK. Für die Übung mit der Tastatur brauchst du weder ein Konto noch einen API-Schlüssel oder Zugriff auf die Bildschirmaufnahme.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Auf dem virtuellen Schreibtisch üben

Gib im ersten Tab **Üben** den Befehl `point to todo` ein und drücke die Eingabetaste. Der blaue Zeiger wandert zur Aufgabe. Mit `click todo` hakst du sie ab.

Klicke auf **Lange Notiz** und noch während der Eingabe auf **Fokus klicken**. Die angefangene Notiz bleibt stehen. Nur der virtuelle Schalter ändert sich. Mit **Zurücksetzen** setzt du die Übung zurück.

## Eine Schaltfläche auf dem Hauptbildschirm finden

Öffne im Projektordner ein zweites Terminal und führe `Support/test-window` aus. Die Schaltfläche **Activate** muss sichtbar bleiben.

1. Wähle **Live → Lokale Befehle** und klicke auf **Bildschirmlesen erlauben · Nur Vorschau**. Gib `指向 Activate` ein. Bei genau einem Treffer markiert ein Kreis die Schaltfläche.
2. Für einen echten Klick drückst du **Stopp**, wechselst zum Testfenster und zurück zum Assistenten. Aktiviere **Echte Klicks und Eingaben für diese Sitzung erlauben**, starte die Sitzung und prüfe die Zielanwendung.
3. Gib `点击 Activate` ein, prüfe die Markierung und klicke auf **Schritt bestätigen**. Sobald **已点击** erscheint, gib `输入 Sky42` ein und bestätige erneut. Im Terminal sollte `matched` erscheinen.

Eine Sitzung endet nach spätestens zwei Minuten oder sechs Aktionen. Klicke auf **Stopp** oder drücke bei aktivem Assistenten Esc. Bereits ausgeführte Klicks, Eingaben und gesendete Anfragen lassen sich dadurch nicht zurücknehmen.

## Berechtigungen und Datenschutz

Für die Vorschau ist die Bildschirmaufnahme erforderlich, für Klicks und Texteingaben zusätzlich die Freigabe unter „Bedienungshilfen“. Für Sprachbefehle brauchst du Zugriff auf das Mikrofon und die lokale Spracherkennung in deiner Systemsprache. Im Live-Modus verwenden lokale Befehle chinesische Verben. Die Texterkennung unterstützt vereinfachtes Chinesisch und Englisch.

Lokale Befehle funktionieren offline. Für ein Bildverarbeitungsmodell wählst du **Live → Bildstream** und gibst die vollständige URL für Chat Completions, den Modellnamen und bei Bedarf ein Token ein. Prüfe vor dem Klick auf **Dieses Bild senden** die Zieladresse und das Bild des gesamten Hauptbildschirms. Der Dienst erhält dieses Bild, deinen Auftrag und den Aktionsverlauf, der eingegebenen Text enthalten kann. Jedes Bild und jede Aktion bestätigst du einzeln.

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

Nexting MCP erkannte eine manuelle Eingabe und stoppte nach 26,47 s mit 130 Treffern. Cua Driver und Nexting Realtime erreichten in jeweils 60 s 507 bzw. 2.237 Treffer. [Testverfahren und Messdaten](https://nexting-ai.github.io/open-skydive/blue-grid/)

## Unterwegs

[Mit Nexting kannst du Codex oder Claude Code vom Smartphone aus steuern](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_de). Nexting ist ein separates Produkt und übernimmt keine OpenSkydive-Sitzungen.

[Modellanbindung auf Englisch](../GUIDE.md#connect-a-vision-model) · [Entwicklung und Tests auf Englisch](../ARCHITECTURE.md#development) · [MIT-Lizenz](../../LICENSE)
