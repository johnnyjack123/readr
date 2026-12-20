# readr-Server

Der readr-Server ist der kleine, selbst gehostete Hintergrund für die readr-App:

- **Konten & Geräte** – Anmeldung mit Benutzername und Passwort, jedes Gerät bekommt eine eigene, widerrufbare Sitzung.
- **Sync** – Bibliothek, Sammlungen, Lesezeichen, Markierungen, Notizen und Lesefortschritt werden zwischen allen Geräten abgeglichen. Die App arbeitet *offline first*; der Server ist nur Vermittler. Gleichzeitige Änderungen werden feldweise zusammengeführt, echte Konflikte (z. B. derselbe Titel auf zwei Geräten umbenannt) werden als „2 Versionen“ an die App gemeldet.
- **Dateien** – PDFs, EPUBs, Comics usw. werden inhaltsadressiert (SHA-256) gespeichert und können in der App offline verfügbar gemacht werden.
- **Webartikel** (wie Wallabag) – Die Chrome-Erweiterung schickt eine Seite, der Server extrahiert den Lesetext (Mozilla Readability), lädt Bilder herunter, verkleinert sie und verpackt alles als EPUB.
- **Konvertierung** – MOBI/AZW3/FB2 → EPUB (Calibre), CBR → CBZ (unar/7z).
- **OCR für gescannte PDFs** – Seiten ohne Text werden im Hintergrund mit Tesseract erkannt. Das Original bleibt unverändert; die erkannte Textebene wird als eigene Datei gespeichert und auf alle Geräte synchronisiert (Markieren, Kopieren, Suchen).
- **Volltextsuche** – SQLite-FTS5-Index über PDFs (inkl. OCR), EPUBs, Artikel, TXT und Markdown.

Das genaue Protokoll steht in [`docs/SYNC.md`](../docs/SYNC.md), Server-spezifische Details in [`docs/SERVER.md`](../docs/SERVER.md).

## Schnellstart mit Docker (empfohlen)

```bash
cd server
mkdir -p data
sudo chown 1000:1000 data          # der Container läuft als Benutzer 1000
docker compose up -d --build
```

Danach ist der Server unter `http://<host>:8080` erreichbar. Prüfen:

```bash
curl http://localhost:8080/api/health
```

Das Image enthält unar, Poppler, Tesseract (Deutsch + Englisch) und Calibre. Ohne Calibre (spart ca. 400 MB, dafür keine MOBI/AZW3-Konvertierung):

```bash
docker compose build --build-arg WITH_CALIBRE=false
```

Für mehrere Architekturen (z. B. Raspberry Pi und VPS):

```bash
docker buildx build --platform linux/amd64,linux/arm64 -t readr-server .
```

## Schnellstart ohne Docker

Voraussetzung: Node.js 24.

```bash
cd server
npm install
npm run build
npm start                 # Produktion (dist/)
npm run dev               # Entwicklung mit automatischem Neustart
```

Optionale Werkzeuge im `PATH` werden beim Start erkannt und in `/api/health` gemeldet:
`ebook-convert` (Calibre), `unar` oder `7z`, `pdftotext` + `pdftoppm` (Poppler) und `tesseract`.

## Konfiguration

Alle Einstellungen kommen aus Umgebungsvariablen. `docker compose` liest zusätzlich eine `.env`-Datei im Ordner `server/`, falls vorhanden.

| Variable | Standard | Bedeutung |
|---|---|---|
| `PORT` | `8080` | Port |
| `HOST` | `0.0.0.0` | Netzwerkschnittstelle |
| `DATA_DIR` | `./data` (Docker: `/data`) | Datenbank, Dateien und das erzeugte JWT-Secret |
| `JWT_SECRET` | – | Signaturschlüssel für Anmelde-Tokens. Leer lassen: wird einmalig zufällig erzeugt und in `DATA_DIR/jwt-secret` gespeichert. Ändern meldet alle Geräte ab. |
| `ALLOW_REGISTRATION` | `false` | Weitere Personen dürfen sich selbst registrieren |
| `MAX_UPLOAD_MB` | `500` | Maximale Größe einer hochgeladenen Datei |
| `STATIC_DIR` | – | Ordner mit einem Flutter-Web-Build (`flutter build web`), wird unter `/` ausgeliefert |
| `LOG_LEVEL` | `info` | `fatal`, `error`, `warn`, `info`, `debug`, `trace` oder `silent` |
| `OCR_LANGS` | `deu+eng` | Tesseract-Sprachen für die OCR |
| `TRUST_PROXY` | `false` | Hinter einem Reverse Proxy auf `true` setzen, damit Rate-Limits die echte Client-IP sehen |

## Erstes Konto = Admin

Solange noch kein Konto existiert, ist die Registrierung immer offen. Das **erste Konto wird Admin**, danach ist die Registrierung geschlossen. Für weitere Personen kurzzeitig `ALLOW_REGISTRATION=true` setzen, Konten anlegen lassen und wieder auf `false` stellen.

Angemeldete Geräte lassen sich in der App einzeln abmelden (`DELETE /api/auth/sessions/:id`).

## HTTPS und Reverse Proxy

Der Server spricht selbst nur HTTP. Für den Zugriff aus dem Internet gehört ein Reverse Proxy mit HTTPS davor, z. B. [Caddy](https://caddyserver.com):

```caddyfile
readr.example.com {
    reverse_proxy localhost:8080
}
```

Dabei `TRUST_PROXY=true` setzen. Uploads können groß sein – bei nginx `client_max_body_size` passend zu `MAX_UPLOAD_MB` erhöhen.

## Backup

Alles Wichtige liegt in `DATA_DIR`:

- `readr.db` (+ `readr.db-wal`) – Konten, Sync-Daten, Suchindex
- `users/` – alle Dateien
- `jwt-secret` – ohne diese Datei müssen sich alle Geräte neu anmelden

Am einfachsten den Container kurz stoppen und den ganzen Ordner sichern. Im laufenden Betrieb die Datenbank mit `sqlite3 data/readr.db ".backup backup.db"` sichern und `users/` danach kopieren. Die Apps haben ohnehin eine vollständige lokale Kopie ihrer Daten und gleichen nach einer Wiederherstellung automatisch wieder ab.

## OCR und Suche

- Nach dem Hochladen eines PDFs prüft der Server jede Seite: Seiten mit eingebettetem Text bleiben unverändert, Seiten ohne Text werden mit 300 dpi gerendert und mit Tesseract erkannt. Es läuft immer nur ein OCR-Auftrag gleichzeitig; Aufträge überstehen Neustarts.
- Der Fortschritt ist über `GET /api/ocr/<hash>` abrufbar, ein erneuter Lauf über `POST /api/ocr` mit `force: true`.
- Weitere Sprachen: Tesseract-Sprachpaket installieren (z. B. `tesseract-ocr-fra` im Dockerfile ergänzen) und `OCR_LANGS=deu+eng+fra` setzen.
- Der Suchindex wird im Hintergrund aufgebaut und bei neuen Dateien, Konvertierungen und OCR-Ergebnissen automatisch aktualisiert. Suche: `GET /api/search?q=…`.

## Entwicklung

```bash
npm run dev     # tsx watch
npm run lint    # TypeScript-Typprüfung
npm test        # node:test, jede Testdatei mit eigenem temporären DATA_DIR
npm run build   # nach dist/
```

Der OCR-Integrationstest läuft nur, wenn Poppler und Tesseract lokal installiert sind, sonst wird er übersprungen.
