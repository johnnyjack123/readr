# readr-Server

Der readr-Server ist der kleine, selbst gehostete Hintergrund für die readr-App:

- **Konten & Geräte** – Anmeldung mit Benutzername und Passwort, jedes Gerät bekommt eine eigene, widerrufbare Sitzung. Admins verwalten Konten in der App oder per Kommandozeile.
- **Sync** – Bibliothek, Sammlungen, Lesezeichen, Markierungen, Notizen und Lesefortschritt werden zwischen allen Geräten abgeglichen. Die App arbeitet *offline first*; der Server ist nur Vermittler. Gleichzeitige Änderungen werden feldweise zusammengeführt, echte Konflikte (z. B. derselbe Titel auf zwei Geräten umbenannt) werden als „2 Versionen“ an die App gemeldet.
- **Dateien** – PDFs, EPUBs, Comics usw. werden inhaltsadressiert (SHA-256) gespeichert und können in der App offline verfügbar gemacht werden.
- **Webartikel** (wie Wallabag) – Die Chrome-Erweiterung schickt eine Seite, der Server extrahiert den Lesetext (Mozilla Readability), lädt Bilder herunter, verkleinert sie und verpackt alles als EPUB.
- **Konvertierung** – MOBI/AZW3/FB2 → EPUB (Calibre), CBR → CBZ (unar/7z).
- **OCR für gescannte PDFs** – Seiten ohne Text werden im Hintergrund mit Tesseract erkannt. Das Original bleibt unverändert; die erkannte Textebene wird als eigene Datei gespeichert und auf alle Geräte synchronisiert (Markieren, Kopieren, Suchen).
- **Volltextsuche** – SQLite-FTS5-Index über PDFs (inkl. OCR), EPUBs, Artikel, TXT und Markdown.

Das genaue Protokoll steht in [`docs/SYNC.md`](../docs/SYNC.md), Server-spezifische Details in [`docs/SERVER.md`](../docs/SERVER.md).

## Schnellstart mit Docker (empfohlen)

Die `docker-compose.yml` liegt im **Hauptordner des Repos** und zieht das fertige Image `ghcr.io/johnnyjack123/readr-server:latest` (amd64 und arm64, also auch für den Raspberry Pi). Gebaut wird nichts – im Hauptordner (bzw. in dem Ordner, in den du `docker-compose.yml` kopiert hast):

```bash
docker compose up -d
```

Der Container startet als root, gibt `./data` dem Benutzer aus `READR_UID`/`READR_GID` (Standard `1000`) und läuft danach nur noch als dieser Benutzer, ohne weitere Rechte (`no-new-privileges`, nur fünf Capabilities für den Start, siehe `docs/SERVER.md`, „Container“). Ein Ordner, den Docker oder Portainer als root angelegt hat, ist deshalb kein Problem. Das Image des neuesten Releases wird jeden Montag mit aktuellen Paketen neu gebaut; `docker compose pull` holt es.

Danach ist der Server unter `http://<host>:8080` erreichbar, die Web-App direkt unter `http://<host>:8080/`. Prüfen:

```bash
curl http://localhost:8080/api/health
```

Aktualisieren: `docker compose pull && docker compose up -d`.

Das Image enthält die Web-App, unar, Poppler, Tesseract (Deutsch + Englisch) und Calibre.

### Image selbst bauen

Lokal bauen geht weiterhin (vom Hauptordner aus; ohne Web-App, außer `server/web-dist/` enthält einen `flutter build web`):

```bash
docker build -t readr-server server
docker build --build-arg WITH_CALIBRE=false -t readr-server server   # ohne Calibre: ca. 400 MB kleiner, keine MOBI/AZW3-Konvertierung
docker buildx build --platform linux/amd64,linux/arm64 -t readr-server server   # mehrere Architekturen
```

Damit `docker compose` das eigene Image nimmt, in der `docker-compose.yml` `image:` auf `readr-server` ändern.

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

Alle Einstellungen kommen aus Umgebungsvariablen. `docker compose` liest sie aus einer `.env`-Datei neben der `docker-compose.yml`, falls vorhanden.

| Variable | Standard | Bedeutung |
|---|---|---|
| `PORT` | `8080` | Port |
| `HOST` | `0.0.0.0` | Netzwerkschnittstelle |
| `DATA_DIR` | `./data` (Docker: `/data`) | Datenbank, Dateien und das erzeugte JWT-Secret |
| `JWT_SECRET` | – | Signaturschlüssel für Anmelde-Tokens. Leer lassen: wird einmalig zufällig erzeugt und in `DATA_DIR/jwt-secret` gespeichert. Gesetzt mindestens 32 Zeichen (`openssl rand -hex 32`), sonst startet der Server nicht. Ändern meldet alle Geräte ab. |
| `ADMIN_USERNAME` | `admin` | Name des Admin-Kontos, das beim ersten Start angelegt wird |
| `ADMIN_PASSWORD` | – | Dessen Passwort. Leer: ein zufälliges wird einmalig ins Log geschrieben. |
| `ALLOW_REGISTRATION` | `false` | Startwert, ob sich weitere Personen selbst registrieren dürfen. Sobald ein Admin die Registrierung in der App oder mit `readr-admin registration` öffnet oder schließt, gilt seine Wahl. |
| `MAX_UPLOAD_MB` | `500` | Maximale Größe einer hochgeladenen Datei |
| `STATIC_DIR` | – (Docker: `/app/web`) | Ordner mit einem Flutter-Web-Build (`flutter build web`), wird unter `/` ausgeliefert. Ohne `index.html` darin bleibt er aus. |
| `LOG_LEVEL` | `info` | `fatal`, `error`, `warn`, `info`, `debug`, `trace` oder `silent` |
| `OCR_LANGS` | `deu+eng` | Tesseract-Sprachen für die OCR |
| `TRUST_PROXY` | `false` | Hinter einem Reverse Proxy setzen, damit Rate-Limits die echte Client-IP sehen: `true`, wenn nur der Proxy den Port erreicht; sonst die Adresse oder das Netz des Proxys (z. B. `172.18.0.0/16`, mehrere mit Komma) |
| `SESSION_TTL_DAYS` | `180` | Ein Gerät, das so viele Tage keine Anfrage gestellt hat, wird abgemeldet. Jede Synchronisierung verlängert die Frist. |
| `CORS_ORIGINS` | – | Weitere Web-Ursprünge, die die API aus dem Browser aufrufen dürfen (Komma-Liste, z. B. `https://readr.example`). Die vom Server ausgelieferte Web-App und die Erweiterung brauchen keinen Eintrag; alle anderen Webseiten erreichen den Server nicht. |
| `FETCH_ALLOW_PRIVATE` | `false` | Beim Speichern von Artikeln darf der Server auch private Adressen abrufen (Heimnetz, Intranet, `localhost`). Standardmäßig blockiert, damit niemand über den Server interne Dienste abfragt. |

Nur für die `docker-compose.yml` (nicht für den Server selbst): `READR_VERSION` (Image-Tag, Standard `latest`), `READR_PORT` (Port auf dem Host, Standard `8080`), `READR_UID`/`READR_GID` (Benutzer, als der der Server läuft und dem `./data` gehört, Standard `1000`), `READR_MEMORY` (Speichergrenze des Containers, Standard `2g`).

## Erster Start: Admin-Konto im Log

Hat der Server noch kein Konto, legt er vor dem Start das Admin-Konto `admin` (oder `ADMIN_USERNAME`) an und schreibt das zufällige Passwort **einmalig ins Log**:

```bash
docker compose logs readr | grep "admin account"
```

Damit meldest du dich im Browser oder in der App an und änderst das Passwort unter *Profil → Passwort ändern*. So kann niemand einen frisch gestarteten Server übernehmen, indem er sich als Erster registriert. Mit `ADMIN_PASSWORD` legst du das Passwort selbst fest; es erscheint dann nicht im Log.

Ob sich weitere Personen selbst registrieren dürfen, stellt ein Admin unter *Profil → Benutzer verwalten* ein (oder mit `readr-admin registration open|closed`). Weitere Konten legt ein Admin dort oder per Kommandozeile an (siehe unten).

Die Web-App beginnt immer mit der Anmeldung: Sie speichert die Bibliothek nur als Kopie des Kontos im Browser und löscht sie beim Abmelden.

Angemeldete Geräte lassen sich in der App einzeln abmelden. Wer sein Passwort ändert, bleibt auf dem aktuellen Gerät angemeldet; alle anderen Geräte werden abgemeldet.

## Benutzer verwalten

Admins verwalten Konten in der App oder direkt auf dem Server mit `readr-admin`. Das Werkzeug arbeitet ohne Anmeldung direkt auf der Datenbank – damit kommst du auch wieder hinein, wenn niemand mehr das Admin-Passwort kennt. Es darf laufen, während der Server läuft.

```bash
docker compose exec readr readr-admin user list
docker compose exec readr readr-admin user add alice --admin --display-name "Alice"
docker compose exec readr readr-admin user passwd alice       # meldet alle Geräte von alice ab
docker compose exec readr readr-admin user admin alice off    # Admin-Rechte entziehen (on = vergeben)
docker compose exec readr readr-admin user delete alice       # löscht das Konto mit allen Büchern, Notizen und Dateien
docker compose exec readr readr-admin registration closed     # oder open; ohne Argument: aktueller Stand
```

- Das Passwort wird zweimal verdeckt abgefragt. Für Skripte: `--password-stdin` liest die erste Zeile der Standardeingabe, dann mit `exec -T`:
  `echo 'neues passwort' | docker compose exec -T readr readr-admin user passwd alice --password-stdin`
- `user delete` fragt zur Sicherheit nach dem Benutzernamen; `--yes` überspringt das.
- Der letzte Admin kann weder gelöscht noch herabgestuft werden.
- Rückgabewerte: `0` = erfolgreich, `1` = Fehler (z. B. unbekannter Benutzer, Name vergeben, letzter Admin), `2` = falscher Aufruf.
- Ohne Docker: `npm run admin -- user list` (nach `npm run build`) im Ordner `server/`, mit demselben `DATA_DIR` wie der Server.

## Sicherheit beim Abrufen von Webseiten

Speichert die Erweiterung nur eine URL, lädt der Server die Seite selbst herunter, außerdem die Bilder jedes Artikels. Dabei blockiert er Adressen im eigenen Netz (z. B. `192.168.…`, `10.…`, `localhost`, Router-Oberflächen, Cloud-Metadaten) – auch nach Weiterleitungen und gegen DNS-Tricks. Eine solche URL wird mit dem Fehler `blocked_address` abgelehnt, solche Bilder fehlen im Artikel einfach. Wer bewusst Seiten aus dem Heimnetz oder Intranet speichern will, setzt `FETCH_ALLOW_PRIVATE=true`.

## HTTPS und Reverse Proxy

Der Server spricht selbst nur HTTP. Für den Zugriff aus dem Internet gehört ein Reverse Proxy mit HTTPS davor, z. B. [Caddy](https://caddyserver.com):

```caddyfile
readr.example.com {
    reverse_proxy localhost:8080
}
```

Dabei `TRUST_PROXY=true` setzen und den Port nur für den Proxy erreichbar machen (`127.0.0.1:8080:8080`, oder ohne `ports:`, wenn der Proxy im selben Docker-Netz läuft). Erreichen andere Geräte den Port direkt, stattdessen die Adresse des Proxys eintragen, sonst kann sich jeder Client als beliebige Adresse ausgeben. Uploads können groß sein – bei nginx `client_max_body_size` passend zu `MAX_UPLOAD_MB` erhöhen.

## Backup

Alles Wichtige liegt in `DATA_DIR` (bei Docker: der Ordner `data/` neben der `docker-compose.yml`):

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
