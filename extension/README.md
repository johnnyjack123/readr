# readr für Chrome

Browser-Erweiterung, die Webseiten mit einem Klick in deiner readr-Bibliothek speichert –
ähnlich wie bei Wallabag. Die Erweiterung schickt den aktuell angezeigten Seiteninhalt an
deinen readr-Server. Der Server zieht daraus den eigentlichen Artikel heraus, lädt die
Bilder, verpackt alles als EPUB und synchronisiert es auf alle deine Geräte.

Weil der Inhalt direkt aus dem geöffneten Tab kommt, funktionieren auch Seiten, für die du
eingeloggt sein musst (Abo-Artikel, Intranet usw.).

## Installation (entpackt laden)

1. Chrome (oder Edge, Brave, Vivaldi …) öffnen und `chrome://extensions` aufrufen.
2. Oben rechts den **Entwicklermodus** einschalten.
3. **Entpackte Erweiterung laden** wählen und diesen Ordner `extension/` auswählen.
4. Das readr-Symbol über das Puzzle-Menü an die Symbolleiste anheften.

Nach Änderungen am Code auf der Erweiterungskarte auf ↻ (Neu laden) klicken.

**Update aus einem Release:** `readr-extension-<version>.zip` in denselben Ordner entpacken und alle Dateien ersetzen, dann auf der Erweiterungskarte auf ↻ klicken. Anmeldung und Einstellungen bleiben erhalten, solange der Ordner am selben Ort liegt (Chrome leitet die ID der Erweiterung aus dem Pfad ab). Die installierte Version steht unten auf der Einstellungsseite.

## Einrichten

1. Auf das readr-Symbol klicken → **Einrichten** (oder Rechtsklick auf das Symbol →
   *Optionen*).
2. **Server-Adresse** eintragen, z. B. `https://readr.example.com` oder
   `192.168.1.10:8080`, und **Verbindung testen** klicken.
   - Fehlt `http://`/`https://`, ergänzt die Erweiterung es selbst (lokale Adressen wie
     `192.168.…`, `localhost` oder `*.local` bekommen `http://`, alles andere `https://`).
   - Ein angehängtes `/api` wird entfernt.
3. Mit Benutzername und Passwort deines readr-Kontos **anmelden**. Die Erweiterung
   erscheint danach als eigenes Gerät („Chrome – Windows“ o. ä.) in der Sitzungsliste
   deines Kontos und lässt sich dort jederzeit abmelden.

Das Passwort wird nicht gespeichert, nur das Sitzungs-Token (lokal in
`chrome.storage.local`, es wird nicht über dein Google-Konto synchronisiert).

## Benutzung

- **Popup:** Auf das readr-Symbol klicken, optional Sammlungen antippen, dann
  **Speichern**. Ist die Seite schon in deiner Bibliothek, bietet das Popup
  **Trotzdem neu speichern** an.
- **Tastenkürzel:** `Alt+Shift+S` speichert die aktuelle Seite ohne Popup. Ändern lässt es
  sich unter `chrome://extensions/shortcuts`.
- **Rechtsklick:** *Seite in readr speichern* auf einer Seite, *Link in readr speichern*
  auf einem Link (dann lädt der Server die verlinkte Seite selbst).
- Ohne Popup zeigt das Symbol kurz ✓ (gespeichert) oder ! (Fehler, Details im Tooltip).

Seiten, auf denen Chrome keine Erweiterungen zulässt (z. B. `chrome://…` oder der Chrome
Web Store), werden nur als Adresse an den Server geschickt; er lädt sie dann selbst.

## Berechtigungen

| Berechtigung | Wofür |
|---|---|
| `activeTab` | Zugriff auf den Tab, in dem du gerade auf Speichern geklickt hast – nur in diesem Moment. |
| `scripting` | Den Seiteninhalt dieses Tabs auslesen. |
| `storage` | Server-Adresse und Sitzungs-Token speichern. |
| `contextMenus` | Die Einträge im Rechtsklick-Menü. |

Es gibt bewusst keinen Zugriff auf alle Webseiten. Die Anfragen an deinen Server
funktionieren über CORS, das der readr-Server für jede Herkunft erlaubt.

## Aufbau

```
extension/
├─ manifest.json          Manifest V3
├─ background.js          Service Worker: Kontextmenü, Tastenkürzel, Badge
├─ popup/                 Popup (HTML, CSS, JS)
├─ options/               Einstellungsseite
├─ lib/                   gemeinsame Module (API, Erfassung, Einstellungen, i18n)
├─ styles/tokens.css      Design-Tokens (Themes „Blush“ hell und „Nocturne“ dunkel)
├─ styles/base.css        gemeinsame Bausteine (Buttons, Chips, Eingabefelder)
├─ _locales/en/, de/      alle Texte der Oberfläche (Englisch ist Standard)
├─ fonts/                 Shrikhand und Archivo Narrow (SIL Open Font License, siehe OFL-*.txt)
├─ icons/                 SVG-Quellen und daraus erzeugte PNGs
└─ tools/generate-icons.mjs
```

Hell/Dunkel folgt der Systemeinstellung, „Bewegung reduzieren“ des Systems schaltet die
Animationen ab. Neue Themes sind ein weiterer Block in `styles/tokens.css`, der die
Farbrollen neu belegt; die Rollennamen entsprechen denen der App.

### Icons neu erzeugen

Die PNGs entstehen aus `icons/icon.svg` (48 und 128 px) und `icons/icon-small.svg`
(16 und 32 px). Das Skript nutzt `sharp` aus den Abhängigkeiten des Servers:

```sh
cd server && npm install && cd ..
node extension/tools/generate-icons.mjs
```
