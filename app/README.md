# readr – App

Flutter-App für Android, Windows, macOS, Linux und Web. Überblick, Builds und
Entwicklung: siehe [README im Hauptordner](../README.md); Design-System:
[`docs/DESIGN.md`](../docs/DESIGN.md).

## Aufbau von `lib/`

| Ordner | Inhalt |
|---|---|
| `app/` | Start, Router, Einstellungen, Dienste, Sync-Engine, Repositories |
| `core/design/` | Tokens und Themes |
| `core/widgets/` | Basis-Komponenten |
| `data/` | Datenmodell, Datenbank, Dateiablage (nativ / Web), Sync-Datensätze und API |
| `import/` | Import und Metadaten (Cover, Seitenzahl, EPUB-Metadaten) |
| `features/` | Feed, Bibliothek, Statistik, Profil, Suche, Einstellungen, Shell |
| `reader/` | Reader-Engine: Dokumentquellen (EPUB, PDF-Reflow, Text), Layout, Reader-Screens, Markieren |
