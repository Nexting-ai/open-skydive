<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <strong>Deutsch</strong> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Skydive für jeden KI-Agenten.</p>

OpenSkydive ist ein unabhängiges Projekt und nicht mit OpenAI verbunden.

OpenSkydive ist ein quelloffenes Modul für Sprachsteuerung und Computerbedienung auf dem Mac. Unser Ziel ist es, jeden Agenten so intuitiv wie Skydive zu bedienen. Dein Agent behält den Gesprächskontext und erhält je nach Schnittstelle Text oder optional Audio. Ein zweites Sprachmodell ist nicht erforderlich.

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Berge auswählen, Titel zentrieren und Präsentation starten.">
</p>

OpenSkydive 0.7.4 · Setze eine lokale Unterhaltung mit Codex oder Claude Code fort oder verbinde einen Client über MCP. [Agent / MCP](../../README.md#bring-your-own-agent)

Die App unterstützt acht Sprachen, darunter Chinesisch in beiden Schriftvarianten. Unter **Systemeinstellungen → Allgemein → Sprache & Region → Programme** die Sprache wählen und OpenSkydive neu öffnen.

[Architektur und Quellcode im Überblick (Englisch)](../../README.md#architecture) · [Omni-Inferenz und Offline-Wiedergabe (Englisch)](../../research/omni/README.md)

## Aus dem Quellcode bauen

Du brauchst macOS 14 oder neuer, Swift 6 und das macOS SDK. Für die Übung mit der Tastatur brauchst du weder ein Konto noch einen API-Schlüssel oder Zugriff auf die Bildschirmaufnahme.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Auf dem virtuellen Schreibtisch üben

Öffne den Arbeitsbereich mit ⌘1. Wähle **Üben** und dann **Notiz schreiben**. Klicke während der Eingabe auf **Aufgabe klicken**. Der Text bleibt stehen und die virtuelle Aufgabe wird abgehakt.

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

OpenAI findet das blaue Feld mit einem Modell. Die lokalen Tests erkennen nur die Farbe. Die Zeiten sind weder direkt vergleichbar noch Messwerte für OpenSkydive.

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="Sechs Testläufe mit den aufeinanderfolgenden Positionen des blauen Feldes.">
  </picture>
  <br><sub>Die Linien verbinden die Zielpositionen aus dem OpenAI-Video und den lokalen Protokollen. Sie zeigen keine Mausbewegungen.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">Originalaufnahmen</a>
</p>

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

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [So funktioniert es](../voice-demo.md)<br>
<sub>Ein Sprachbefehl, drei Klicks in einer Mac-Test-App. Mit synthetischer Stimme und einem lokalen regelbasierten Client.</sub>

## Unterwegs

[Mit Nexting kannst du Codex oder Claude Code vom Smartphone aus steuern](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_de). Nexting ist ein separates Produkt und übernimmt keine OpenSkydive-Sitzungen.

[Modellanbindung auf Englisch](../GUIDE.md#connect-a-vision-model) · [Entwicklung und Tests auf Englisch](../ARCHITECTURE.md#development) · [MIT-Lizenz](../../LICENSE)
