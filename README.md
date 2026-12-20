# readr

Eine Lese-App im Geiste von Apple Books: PDFs, E-Books, Comics, Textdateien und
gespeicherte Webartikel an einem Ort. Die Bücher liegen in einem Reels-artigen
Feed und einer klassischen Bibliothek. Lesefortschritt, Lesezeichen und
Markierungen werden offline gespeichert und über einen eigenen kleinen Server
auf alle Geräte synchronisiert.

| Teil | Ordner | Technik |
|---|---|---|
| App (Android, Windows, macOS, Linux, Web) | [`app/`](app) | Flutter 3.44 |
| Server (Konten, Sync, Dateien, Artikel, OCR, Suche) | [`server/`](server) | Node 24, TypeScript, Fastify, SQLite, Docker |
| Browser-Erweiterung (Webseiten speichern) | [`extension/`](extension) | Chrome Manifest V3 |

## Funktionen

### Formate und Lesen

- PDF, EPUB, CBZ/CBR, HTML, TXT, Markdown.
- MOBI/AZW3 über Server-Konvertierung.
- Der Lesefortschritt wird pro Gerät gespeichert. Beim Öffnen gibt es den Hinweis
  „Auf Gerät X warst du bei N %“.

### Reflow für Handys

- Mehrspaltige PDFs (Magazin-Layout) werden auf schmalen Bildschirmen automatisch
  als Fließtext geöffnet:
  - Spalten-, Kopf- und Fußzeilenerkennung
  - Silbentrennung wird zusammengefügt
- Webartikel werden auf den Lesetext reduziert, Bilder verkleinert.

### Markieren und Zeichnen

- Marker mit Zeilenführung: Er rastet auf den PDF-Text ein, bei Scans auf die OCR-Ebene.
- Stift, Textfeld, Radierer, Rückgängig.
- Im Fließtext: Text lange drücken und ziehen.
- Markierungen erscheinen in Original- *und* Fließtextansicht.

### Sync

- Offline first.
- Feldweise Zusammenführung mit hybriden logischen Uhren.
- Echte Konflikte werden als zwei Versionen angezeigt. Details: [`docs/SYNC.md`](docs/SYNC.md).

### OCR und Suche

- Gescannte PDFs bekommen auf dem Server eine Textebene (Tesseract). Das Original
  bleibt unverändert.
- Volltextsuche über alle Bücher.

### Design

- Vier Themes (Blush, Nocturne, Papier, Lagune), beliebig erweiterbar.
- Wischgesten.
- Statistiken mit Tages- und Jahreszielen.
- Details: [`docs/DESIGN.md`](docs/DESIGN.md).

## Builds herunterladen

Gebaut wird ausschließlich auf GitHub Actions:

- **Bei jedem Push** auf `main`:
  - Unter *Actions* → letzter Lauf von **App** liegen die Artefakte
    `readr-android` (APK je Architektur), `readr-windows-x64`, `readr-linux-x64`,
    `readr-macos` und `readr-web`.
  - Unter **Extension** liegt `readr-extension`.
- **Bei einem Tag** `v*`, z. B. `git tag v0.1.0 && git push --tags`:
  - Es entsteht ein GitHub-Release mit allen Dateien.

Die Android-APKs sind derzeit mit dem Debug-Schlüssel signiert. Für eine
Veröffentlichung im Play Store braucht es einen eigenen Upload-Schlüssel als
Repository-Secret.

## Server betreiben

Siehe [`server/README.md`](server/README.md). Kurzfassung:

```bash
cd server && mkdir -p data && docker compose up -d --build
```

## Erweiterung installieren

Siehe [`extension/README.md`](extension/README.md): `chrome://extensions` →
Entwicklermodus → *Entpackte Erweiterung laden* → Ordner `extension/`.

## Entwicklung

- **App:**
  - Flutter 3.44.2.
  - `cd app && flutter pub get && flutter run -d chrome` (oder `-d windows`).
  - Prüfungen wie in der CI: `dart format --set-exit-if-changed lib test`,
    `flutter analyze`, `flutter test`.
- **Server:** `cd server && npm ci && npm run dev`. Tests mit `npm test`.
- **Icons:** `node app/tool/generate_icons.mjs` erzeugt die App-Icons aus
  `extension/icons/*.svg`.

## Dokumentation

- [`docs/DESIGN.md`](docs/DESIGN.md): Design-System, Tokens, Themes, neues Theme anlegen.
- [`docs/SYNC.md`](docs/SYNC.md): Sync-Protokoll und Datenmodell.
- [`docs/SERVER.md`](docs/SERVER.md): Server-Interna.
