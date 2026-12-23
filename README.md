# readr

A reading app in the spirit of Apple Books. It keeps PDFs, e-books, comics,
text files and saved web articles in one place. Books are shown in a
reels-style feed and in a classic library. Reading progress, bookmarks and
highlights are stored offline first and synced to all your devices through a
small server that you host yourself.

<p align="center">
  <img src="docs/screenshots/feed.png" width="200" alt="Feed with a book card">
  <img src="docs/screenshots/library.png" width="200" alt="Library grid">
  <img src="docs/screenshots/reader.png" width="200" alt="E-book reader with its top bar and scrubber">
  <img src="docs/screenshots/stats.png" width="200" alt="Reading statistics">
</p>

<p align="center">
  <img src="docs/screenshots/annotations.png" width="820" alt="Marker, pen and toolbar on a two-column PDF, with the pinned reader bar">
</p>

<p align="center">
  <img src="docs/screenshots/pdf-reflow.png" width="200" alt="The same PDF reflowed on a phone, with the highlight carried over">
  <img src="docs/screenshots/feed-liquid.png" width="200" alt="Feed in the Liquid Glass theme">
  <img src="docs/screenshots/stats-liquid.png" width="200" alt="Liquid glass navigation bending the statistics tiles behind it">
  <img src="docs/screenshots/themes.png" width="200" alt="Theme picker with the Liquid Glass themes">
</p>

<p align="center">
  <img src="docs/screenshots/desktop-library.png" width="820" alt="Library on the desktop with side navigation">
</p>

The app is available in English and German; it follows the device language
and can be switched under *Profile → Settings*.

| Part | Folder | Stack |
|---|---|---|
| App (Android, Windows, macOS, Linux, Web) | [`app/`](app) | Flutter 3.44 |
| Server (accounts, sync, files, articles, OCR, search) | [`server/`](server) | Node 24, TypeScript, Fastify, SQLite, Docker |
| Browser extension (save web pages) | [`extension/`](extension) | Chrome Manifest V3 |

## Features

### Formats and reading

- PDF, EPUB, CBZ/CBR, HTML, TXT and Markdown.
- MOBI/AZW3 through conversion on the server.
- Reading progress is kept per device. When you open a book, readr tells you
  where you stopped on your other devices.

### Reflow for phones

- On narrow screens, multi-column PDFs (magazine layout) open as flowing text:
  - columns, headers and footers are detected;
  - hyphenated words are joined again.
- Web articles are reduced to the readable text, and their images are scaled down.

### Highlighting and drawing

- The marker snaps to the words of the PDF. On scans it uses the OCR text layer.
- Pen, text box, eraser, undo and redo.
- In reflowed text, press and hold, then drag to select.
- Highlights show up in both the original page and the reflowed text.

### Sync

- Offline first: everything works without the server.
- Changes are merged field by field using hybrid logical clocks.
- Real conflicts are shown as two versions. Details: [`docs/SYNC.md`](docs/SYNC.md).

### OCR and search

- The server adds a text layer to scanned PDFs (Tesseract). The original file
  is never changed.
- Full-text search across all books.

### Design

- Six themes: Blush, Nocturne, Paper, Lagoon and Liquid Glass (light and
  dark). New ones are easy to add.
- Liquid Glass bends whatever scrolls behind the navigation and reader bars,
  with chromatic dispersion and a rim light. It runs on every platform,
  including Windows and the web, because it does not depend on Impeller.
- Swipe gestures.
- Statistics with daily and yearly goals.
- Details: [`docs/DESIGN.md`](docs/DESIGN.md).

## Download

Every push to `main` is built on GitHub Actions. Each build publishes a release
on the [Releases page](../../releases/latest):

| Platform | File |
|---|---|
| Windows on ARM (e.g. Snapdragon) | `readr-<version>-windows-arm64-setup.exe` |
| Windows x64 | `readr-<version>-windows-x64-setup.exe` |
| Android (64-bit ARM, all current phones) | `readr-<version>-android-arm64-v8a.apk` |
| macOS | `readr-<version>-macos.dmg` |
| Linux x64 | `readr-<version>-linux-x64.tar.gz` |
| Web (static files; the server image already serves them) | `readr-<version>-web.zip` |
| Chrome extension | `readr-extension-<version>.zip` |
| Server | `ghcr.io/johnnyjack123/readr-server:latest` (amd64 and arm64) |

Notes:

- The Windows installer needs no admin rights. It installs readr for your user
  (`%LOCALAPPDATA%\Programs\readr`), adds a Start menu entry and updates an
  existing installation in place; your library stays where it is. The
  installer is not code-signed, so SmartScreen asks once: *More info → Run
  anyway*. Uninstall it under *Settings → Apps*.
- macOS: open the disk image and drag readr into *Applications*. The app is
  not notarised, so open it the first time with right-click → *Open*.
- The Android APK is signed with a debug key that CI keeps in its cache, so a
  new APK installs over the previous one. If an update ever refuses to install,
  uninstall readr first; your library syncs back from the server. Publishing
  to the Play Store would need a real upload key.

## Run the server

The server image includes the web app, OCR (Tesseract) and the e-book converter
(Calibre). It runs on any 64-bit Linux with Docker, including a Raspberry Pi 4
or 5 with a 64-bit OS.

```bash
mkdir readr && cd readr
curl -LO https://github.com/johnnyjack123/readr/releases/latest/download/docker-compose.yml
nano .env             # optional, see below
docker compose up -d
docker compose exec readr readr-admin user add alice --admin   # asks for a password
```

Then open `http://<your-server>:8080` in a browser, or enter that address in the
app under *Profile → Connect to server*.

To update, run `docker compose pull && docker compose up -d`. Your data stays
in `./data`, so back up that folder.

At every start the container gives `./data` to the user in `READR_UID` and
`READR_GID` and then drops root, so a folder that Docker or Portainer created
as root works too. An older `docker-compose.yml` with a `user:` line starts
the container without root, so it cannot: download the current file, or run
`sudo chown -R 1000:1000 ./data`.

### `.env`

Put a `.env` file next to `docker-compose.yml`. Every line is optional; the
values below are the defaults.

```dotenv
# Image tag: "latest" or a fixed version such as 1.0.12.
READR_VERSION=latest

# Host port the server listens on.
READR_PORT=8080

# User and group the server runs as; ./data is given to them at start.
# Set them to your own (`id -u`, `id -g`) to edit ./data without sudo.
READR_UID=1000
READR_GID=1000

# Let anyone who can reach the server create an account.
# Keep this false and add accounts with readr-admin or in the app instead.
ALLOW_REGISTRATION=false

# Secret used to sign login tokens. Leave it empty: the server then creates a
# random one in ./data/jwt-secret. Changing it signs out every device.
JWT_SECRET=

# Devices that have not synced for this many days must sign in again.
SESSION_TTL_DAYS=180

# Largest file you can upload, in megabytes.
MAX_UPLOAD_MB=500

# Tesseract languages for OCR, joined by "+". The image ships deu and eng.
OCR_LANGS=deu+eng

# Allow "save web page" to fetch addresses in private networks (192.168.x.x,
# 10.x.x.x, localhost, ...). Off by default so the server cannot be used to
# probe your home network. The browser extension does not need it.
FETCH_ALLOW_PRIVATE=false

# Set to true when a reverse proxy (Caddy, nginx, Traefik) sits in front of
# readr, so rate limits see the real client address.
TRUST_PROXY=false

# fatal, error, warn, info, debug or trace.
LOG_LEVEL=info
```

### User management

Admins manage accounts in the app under *Profile → Manage users*. They can add
users, reset passwords, grant admin rights and delete accounts. Every user can
change their own password under *Profile → Change password*; this signs out
their other devices.

On the server itself, `readr-admin` works even when nobody can sign in:

```bash
docker compose exec readr readr-admin user list
docker compose exec readr readr-admin user add bob             # asks for a password
docker compose exec readr readr-admin user passwd bob          # also signs bob out everywhere
docker compose exec readr readr-admin user admin bob on        # or off
docker compose exec readr readr-admin user delete bob
```

### Reaching it from outside your home

Put readr behind a reverse proxy with HTTPS (for example Caddy), or use a VPN
such as Tailscale or WireGuard. Do not expose plain HTTP to the internet:
passwords and tokens would travel unencrypted. With a proxy, set
`TRUST_PROXY=true`.

More about the server: [`server/README.md`](server/README.md) and
[`docs/SERVER.md`](docs/SERVER.md).

## Browser extension

1. Download `readr-extension-<version>.zip` from the release and unzip it.
2. Open `chrome://extensions` and turn on *Developer mode*.
3. Click *Load unpacked* and pick the unzipped folder.
4. In the extension's options, enter your server address and sign in.

The extension sends the page you are viewing, including pages behind a login, to
your server. See [`extension/README.md`](extension/README.md).

## Development

Builds run only on GitHub Actions (`.github/workflows/build.yml`). All builds
start in parallel; the image tags and the release are published only once every
check has passed. Pull requests run the checks and builds without publishing.

- **App**
  - Flutter 3.44.2.
  - Run: `cd app && flutter pub get && flutter run -d chrome` (or `-d windows`).
  - Checks as in CI: `dart format --set-exit-if-changed lib test`,
    `flutter analyze`, `flutter test`.
  - UI strings live in `app/lib/l10n/app_en.arb` (template) and
    `app_de.arb`; run `flutter gen-l10n` after changing them.
  - `READR_DATA_DIR=<folder>` makes a desktop build use its own library, so a
    test build can run next to your installed copy.
- **Server**
  - Run: `cd server && npm ci && npm run dev`.
  - Test: `npm test`.
- **Icons:** `node app/tool/generate_icons.mjs` renders the app icons from
  `extension/icons/*.svg`.

## Documentation

- [`docs/DESIGN.md`](docs/DESIGN.md): design system, tokens, themes, how to add a theme.
- [`docs/SYNC.md`](docs/SYNC.md): sync protocol and data model.
- [`docs/SERVER.md`](docs/SERVER.md): server internals and security.
- [`docs/PROGRESS.md`](docs/PROGRESS.md): current state and next steps.

## License

No license has been chosen yet. Until one is added, all rights are reserved.
