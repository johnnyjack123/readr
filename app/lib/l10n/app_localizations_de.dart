// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get commonCancel => 'Abbrechen';

  @override
  String get commonOk => 'OK';

  @override
  String get commonBack => 'Zurück';

  @override
  String get commonDelete => 'Löschen';

  @override
  String get commonDone => 'Fertig';

  @override
  String get commonRetry => 'Erneut versuchen';

  @override
  String get commonCopied => 'Kopiert';

  @override
  String get commonCreate => 'Anlegen';

  @override
  String get commonAdd => 'Hinzufügen';

  @override
  String get commonDetails => 'Details';

  @override
  String get commonSettings => 'Einstellungen';

  @override
  String get commonSearch => 'Suchen';

  @override
  String get commonNoResults => 'Keine Treffer';

  @override
  String get commonAll => 'Alle';

  @override
  String get commonArticles => 'Artikel';

  @override
  String get commonSaved => 'Gemerkt';

  @override
  String commonQuoted(String text) {
    return '„$text“';
  }

  @override
  String commonPage(int page) {
    return 'Seite $page';
  }

  @override
  String commonPageOf(int page, int total) {
    return 'Seite $page von $total';
  }

  @override
  String commonTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Titel', one: '1 Titel');
    return '$_temp0';
  }

  @override
  String commonDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Tage', one: '1 Tag');
    return '$_temp0';
  }

  @override
  String get fmtDatePattern => 'dd.MM.y';

  @override
  String fmtMinutes(int minutes) {
    return '$minutes Min';
  }

  @override
  String get fmtUnderAMinute => '< 1 Min';

  @override
  String fmtHours(int hours) {
    return '$hours Std';
  }

  @override
  String fmtHoursMinutes(int hours, int minutes) {
    return '$hours Std $minutes Min';
  }

  @override
  String get fmtJustNow => 'gerade eben';

  @override
  String fmtMinutesAgo(int minutes) {
    return 'vor $minutes Min';
  }

  @override
  String fmtHoursAgo(int hours) {
    return 'vor $hours Std';
  }

  @override
  String get fmtYesterday => 'gestern';

  @override
  String fmtDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: 'vor $days Tagen', one: 'vor 1 Tag');
    return '$_temp0';
  }

  @override
  String fmtOnDate(String date) {
    return 'am $date';
  }

  @override
  String get bookUntitled => 'Ohne Titel';

  @override
  String get collectionUnnamed => 'Sammlung';

  @override
  String get progressOtherDevice => 'anderes Gerät';

  @override
  String get formatArticle => 'Artikel';

  @override
  String get formatText => 'Text';

  @override
  String get formatComic => 'Comic';

  @override
  String get navFeed => 'Feed';

  @override
  String get navLibrary => 'Bibliothek';

  @override
  String get navStats => 'Statistik';

  @override
  String get navProfile => 'Profil';

  @override
  String get importTitle => 'Bücher & Dokumente hinzufügen';

  @override
  String importProgress(int current, int total) {
    return 'Importiere $current von $total …';
  }

  @override
  String importAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Titel hinzugefügt',
      one: '1 Titel hinzugefügt',
    );
    return '$_temp0';
  }

  @override
  String importDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count schon vorhanden',
      one: '1 schon vorhanden',
    );
    return '$_temp0';
  }

  @override
  String importFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fehlgeschlagen',
      one: '1 fehlgeschlagen',
    );
    return '$_temp0';
  }

  @override
  String get feedTabReading => 'Weiterlesen';

  @override
  String get feedEmptyTitle => 'Dein Regal ist noch leer';

  @override
  String get feedEmptyMessage =>
      'Füge PDFs, EPUBs, Comics oder Textdateien hinzu – oder speichere Artikel mit der Browser-Erweiterung.';

  @override
  String get feedEmptyAction => 'Dateien hinzufügen';

  @override
  String get feedCollectionEmptyTitle => 'Noch nichts hier';

  @override
  String get feedCollectionEmptyMessage =>
      'Ordne Titel dieser Sammlung zu – lange auf ein Buch drücken öffnet die Details.';

  @override
  String feedCardSource(String site) {
    return 'Quelle: $site';
  }

  @override
  String feedCardAuthor(String author) {
    return 'Autor*in: $author';
  }

  @override
  String get feedCardAuthorUnknown => 'Autor*in: unbekannt';

  @override
  String feedCardSavedOn(String date) {
    return 'Gespeichert: $date';
  }

  @override
  String feedCardPublished(String date) {
    return 'Erscheinungsdatum: $date';
  }

  @override
  String feedCardPages(int count) {
    return 'Seiten: $count';
  }

  @override
  String feedCardPagesApprox(int count) {
    return 'Seiten: ca. $count';
  }

  @override
  String feedCardProgress(String percent) {
    return 'Fortschritt: $percent';
  }

  @override
  String get feedCardFinished => 'Fortschritt: gelesen ✓';

  @override
  String feedCardReadingTime(String duration) {
    return 'Lesezeit: $duration';
  }

  @override
  String feedCardEstimate(String duration) {
    return 'Lesedauer: ca. $duration';
  }

  @override
  String get feedCardOffline => 'Offline verfügbar';

  @override
  String get feedCardDownload => 'Herunterladen';

  @override
  String feedCardDownloading(String title) {
    return '„$title“ wird heruntergeladen';
  }

  @override
  String feedCardOpen(String title) {
    return '$title, öffnen';
  }

  @override
  String feedCardOpenByAuthor(String title, String author) {
    return '$title von $author, öffnen';
  }

  @override
  String get libraryTitle => 'Bibliothek';

  @override
  String get libraryFilterReading => 'Weiterlesen';

  @override
  String get libraryFilterUnread => 'Ungelesen';

  @override
  String get libraryFilterFinished => 'Gelesen';

  @override
  String get libraryFilterEbooks => 'E-Books';

  @override
  String get libraryFilterComics => 'Comics';

  @override
  String get libraryFilterText => 'Text';

  @override
  String get libraryManageCollections => 'Sammlungen verwalten';

  @override
  String get librarySort => 'Sortieren';

  @override
  String get librarySortRecent => 'Zuletzt gelesen';

  @override
  String get librarySortAdded => 'Zuletzt hinzugefügt';

  @override
  String get librarySortTitle => 'Titel';

  @override
  String get librarySortAuthor => 'Autor*in';

  @override
  String get libraryListView => 'Listenansicht';

  @override
  String get libraryGridView => 'Rasteransicht';

  @override
  String get librarySearchHint => 'Titel oder Autor*in suchen';

  @override
  String get libraryEmptyTitle => 'Noch keine Titel';

  @override
  String get libraryEmptyMessage => 'Tippe auf + um Dateien hinzuzufügen.';

  @override
  String librarySuggestion(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sammlung „$name“ mit $count Titeln anlegen?',
      one: 'Sammlung „$name“ mit 1 Titel anlegen?',
    );
    return '$_temp0';
  }

  @override
  String libraryCollectionCreated(String name) {
    return 'Sammlung „$name“ angelegt';
  }

  @override
  String get collectionsTitle => 'Sammlungen';

  @override
  String get collectionsHint => 'Sammlungen erscheinen als Reiter im Feed.';

  @override
  String get collectionsRename => 'Umbenennen';

  @override
  String get collectionsDeleteTitle => 'Sammlung löschen?';

  @override
  String get collectionsDeleteMessage => 'Die Titel bleiben in deiner Bibliothek.';

  @override
  String get collectionsNew => 'Neue Sammlung';

  @override
  String get collectionsNewHint => 'z. B. Fantasy';

  @override
  String get bookContinue => 'Weiterlesen';

  @override
  String get bookRead => 'Lesen';

  @override
  String get bookSave => 'Merken';

  @override
  String get bookUnsave => 'Nicht mehr merken';

  @override
  String bookAheadElsewhere(String device, String percent, String time) {
    return 'Auf „$device“ bist du bei $percent ($time).';
  }

  @override
  String get bookStatProgress => 'Fortschritt';

  @override
  String get bookStatPages => 'Seiten';

  @override
  String get bookStatPagesApprox => 'Seiten (ca.)';

  @override
  String get bookStatReadingTime => 'Lesezeit';

  @override
  String get bookMarkFinished => 'Als gelesen markieren';

  @override
  String get bookMarkUnread => 'Als ungelesen markieren';

  @override
  String get bookFile => 'Datei';

  @override
  String get bookRemove => 'Aus Bibliothek entfernen';

  @override
  String get bookRemoveTitle => 'Entfernen?';

  @override
  String bookRemoveMessage(String title) {
    return '„$title“ wird auf allen Geräten aus der Bibliothek entfernt.';
  }

  @override
  String get bookRemoveAction => 'Entfernen';

  @override
  String get statsTitle => 'Statistik';

  @override
  String get statsMinutesUnit => 'Min';

  @override
  String get statsToday => 'Heute';

  @override
  String get statsGoalReached => 'Tagesziel erreicht!';

  @override
  String statsGoalRemaining(String duration) {
    return 'Noch $duration bis zum Tagesziel';
  }

  @override
  String statsStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tage in Folge',
      one: '1 Tag in Folge',
    );
    return '$_temp0';
  }

  @override
  String get statsLast7Days => 'Letzte 7 Tage';

  @override
  String get statsGoal => 'Ziel';

  @override
  String statsYearGoal(String year) {
    return 'Jahresziel $year';
  }

  @override
  String statsOfTitles(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'von $count Titeln', one: 'von 1 Titel');
    return '$_temp0';
  }

  @override
  String get statsMonthly => 'Lesezeit pro Monat';

  @override
  String get statsTotalTime => 'Gesamte Lesezeit';

  @override
  String get statsFinished => 'Titel beendet';

  @override
  String get statsPagesTurned => 'Seiten umgeblättert';

  @override
  String get statsLongestStreak => 'Längste Serie';

  @override
  String get statsDailyAverage => 'Ø pro Tag (30 Tage)';

  @override
  String get statsSessions => 'Lesesitzungen';

  @override
  String get searchHint => 'Titel oder Autor*in';

  @override
  String get searchHintFullText => 'Titel, Autor*in oder Textstelle';

  @override
  String get searchIntro => 'Findet Titel und Autor*innen. Mit einem verbundenen Server auch Textstellen im Volltext.';

  @override
  String get searchIntroFullText =>
      'Findet Titel und – über deinen Server – auch Textstellen in allen Büchern und gescannten PDFs.';

  @override
  String get searchTitles => 'Titel';

  @override
  String get searchInText => 'Im Text';

  @override
  String get searchOffline => 'Volltextsuche gerade nicht erreichbar.';

  @override
  String searchSection(int number) {
    return 'Abschnitt $number';
  }

  @override
  String get profileTitle => 'Profil';

  @override
  String get profileLocalOnly => 'Nur auf diesem Gerät';

  @override
  String get profileSyncing => 'Synchronisiere …';

  @override
  String get profileOffline => 'Offline – Änderungen werden später übertragen';

  @override
  String get profileSyncFailed => 'Fehler beim Synchronisieren';

  @override
  String get profileReady => 'Bereit';

  @override
  String profileSynced(String time) {
    return 'Synchronisiert $time';
  }

  @override
  String get profileSyncGroup => 'Synchronisation';

  @override
  String get profileSyncFooter =>
      'Alles funktioniert auch offline. Änderungen werden übertragen, sobald der Server erreichbar ist.';

  @override
  String get profileSyncFooterSignedOut =>
      'Verbinde dich mit deinem readr-Server, um Bücher, Fortschritt und Markierungen auf allen Geräten zu haben.';

  @override
  String get profileNotConnected => 'Nicht verbunden';

  @override
  String get profileSyncNow => 'Jetzt synchronisieren';

  @override
  String get profileConnect => 'Mit Server verbinden';

  @override
  String get profileDevices => 'Geräte';

  @override
  String get profileDevicesSubtitle => 'Angemeldete Geräte verwalten';

  @override
  String get profileSaveWebPage => 'Webseite speichern';

  @override
  String get profileSaveWebPageSubtitle => 'Artikel per Link hinzufügen';

  @override
  String get profileChangePassword => 'Passwort ändern';

  @override
  String get profileManageUsers => 'Benutzer verwalten';

  @override
  String get profileManageUsersSubtitle => 'Konten auf diesem Server';

  @override
  String get profileSignOut => 'Abmelden';

  @override
  String get profileSignOutTitle => 'Abmelden?';

  @override
  String get profileSignOutMessage =>
      'Deine Bibliothek bleibt auf diesem Gerät. Änderungen werden nicht mehr übertragen.';

  @override
  String get profileStorage => 'Speicher';

  @override
  String profileStorageLocal(int total, int local) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$local von $total Titeln auf diesem Gerät',
      one: '$local von 1 Titel auf diesem Gerät',
    );
    return '$_temp0';
  }

  @override
  String get profileDownloadAll => 'Alle Titel offline verfügbar';

  @override
  String get profileDownloadAllSubtitle => 'Sonst nur gemerkte und geöffnete Titel';

  @override
  String get profileThisDevice => 'Dieses Gerät';

  @override
  String profileDeviceId(String id) {
    return 'Geräte-ID $id';
  }

  @override
  String get syncSessionExpired => 'Deine Anmeldung ist abgelaufen. Bitte melde dich neu an.';

  @override
  String get syncSessionRevoked => 'Dieses Gerät wurde abgemeldet. Bitte melde dich neu an.';

  @override
  String get syncSessionInvalid => 'Diese Anmeldung ist nicht mehr gültig. Bitte melde dich neu an.';

  @override
  String syncUploading(int current, int total, String title) {
    return 'Lade hoch ($current/$total): $title';
  }

  @override
  String syncConverting(String title) {
    return 'Wandle um: $title';
  }

  @override
  String syncDownloading(String title) {
    return 'Lade herunter: $title';
  }

  @override
  String get articleSaved => 'Artikel gespeichert';

  @override
  String get articleDuplicate => 'Diesen Artikel hast du schon gespeichert.';

  @override
  String get errorServerUnreachable => 'Server nicht erreichbar.';

  @override
  String get errorServerUnreachableCheckAddress => 'Server nicht erreichbar. Stimmt die Adresse?';

  @override
  String errorServer(int status) {
    return 'Fehler auf dem Server ($status).';
  }

  @override
  String get errorRateLimited => 'Zu viele Versuche. Bitte warte etwas und versuche es dann noch einmal.';

  @override
  String get errorSignedOut => 'Nicht angemeldet.';

  @override
  String get errorNotReadr => 'Unter dieser Adresse läuft kein readr-Server.';

  @override
  String get errorInvalidServerAddress => 'Die Serveradresse ist ungültig.';

  @override
  String get errorInvalidCredentials => 'Benutzername oder Passwort stimmt nicht.';

  @override
  String get errorRegistrationClosed => 'Auf diesem Server sind keine neuen Konten erlaubt.';

  @override
  String get errorUsernameTaken => 'Dieser Benutzername ist vergeben.';

  @override
  String get errorBlockedAddress =>
      'Diese Adresse liegt in einem internen Netz und ist auf dem Server gesperrt. Speichere die Seite über die Browser-Erweiterung.';

  @override
  String get errorInvalidUrl => 'Das ist keine gültige Webadresse.';

  @override
  String get errorFetchFailed => 'Die Seite konnte nicht geladen werden.';

  @override
  String get errorNoArticle => 'Auf dieser Seite wurde kein lesbarer Artikel gefunden.';

  @override
  String get accountErrorWrongPassword => 'Das aktuelle Passwort stimmt nicht.';

  @override
  String get accountErrorInvalid =>
      'Benutzername: 3–32 Zeichen (Buchstaben, Ziffern, . _ -). Passwort: mindestens 8 Zeichen.';

  @override
  String get accountErrorLastAdmin => 'Es muss mindestens ein Administrator übrig bleiben.';

  @override
  String get accountErrorDeleteSelf => 'Du kannst dein eigenes Konto hier nicht löschen.';

  @override
  String get accountErrorForbidden => 'Dafür brauchst du Administratorrechte.';

  @override
  String get accountErrorUserGone => 'Diesen Benutzer gibt es nicht mehr.';

  @override
  String get signInTitle => 'Anmelden';

  @override
  String get signInRegisterTitle => 'Konto anlegen';

  @override
  String get signInServer => 'Server';

  @override
  String get signInServerHint => 'z. B. 192.168.1.10:8787';

  @override
  String get signInUsername => 'Benutzername';

  @override
  String get signInPassword => 'Passwort';

  @override
  String get signInPasswordHelper => 'Mindestens 8 Zeichen';

  @override
  String get signInHaveAccount => 'Ich habe schon ein Konto';

  @override
  String get signInCreateAccount => 'Neues Konto anlegen';

  @override
  String get devicesUnavailable => 'Geräteliste nicht verfügbar (offline?).';

  @override
  String get devicesUnknown => 'Gerät';

  @override
  String devicesCurrent(String name) {
    return '$name (dieses Gerät)';
  }

  @override
  String devicesLastActive(String time) {
    return 'Zuletzt aktiv $time';
  }

  @override
  String get devicesSignOut => 'Gerät abmelden';

  @override
  String get passwordNewTooShort => 'Das neue Passwort braucht mindestens 8 Zeichen.';

  @override
  String get passwordTooShort => 'Das Passwort braucht mindestens 8 Zeichen.';

  @override
  String get passwordMismatch => 'Die beiden neuen Passwörter stimmen nicht überein.';

  @override
  String get passwordChanged => 'Passwort geändert – deine anderen Geräte wurden abgemeldet.';

  @override
  String get passwordChangeNote => 'Alle anderen Geräte werden danach abgemeldet.';

  @override
  String get passwordCurrent => 'Aktuelles Passwort';

  @override
  String get passwordNew => 'Neues Passwort';

  @override
  String get passwordRepeat => 'Neues Passwort wiederholen';

  @override
  String get usersTitle => 'Benutzer';

  @override
  String get usersAdd => 'Benutzer anlegen';

  @override
  String usersYou(String name) {
    return '$name (du)';
  }

  @override
  String get usersAdmin => 'Administrator';

  @override
  String usersDeviceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count Geräte', one: '1 Gerät');
    return '$_temp0';
  }

  @override
  String usersActive(String time) {
    return 'aktiv $time';
  }

  @override
  String get usersUsernameHelper => '3–32 Zeichen: Buchstaben, Ziffern, . _ -';

  @override
  String get usersDisplayName => 'Anzeigename (optional)';

  @override
  String get usersAdminHint => 'Darf Benutzer anlegen, ändern und löschen';

  @override
  String get usersAdminHintShort => 'Darf Benutzer verwalten';

  @override
  String get usersAdminSelf => 'Eigene Rechte lassen sich hier nicht ändern';

  @override
  String usersCreated(String name) {
    return '„$name“ angelegt';
  }

  @override
  String usersNewPasswordFor(String name) {
    return 'Neues Passwort für „$name“';
  }

  @override
  String usersPasswordReset(String name) {
    return 'Passwort geändert – alle Geräte von „$name“ wurden abgemeldet.';
  }

  @override
  String usersDeleteTitle(String name) {
    return '„$name“ löschen?';
  }

  @override
  String get usersDeleteMessage =>
      'Das Konto wird mit allen Büchern, Markierungen, Lesefortschritten und Dateien endgültig vom Server gelöscht. Das lässt sich nicht rückgängig machen.';

  @override
  String get usersDeleteAction => 'Endgültig löschen';

  @override
  String usersDeleted(String name) {
    return '„$name“ gelöscht';
  }

  @override
  String usersSince(String date) {
    return 'seit $date';
  }

  @override
  String get usersSelfFooter => 'Dein eigenes Konto verwaltest du über „Passwort ändern“ im Profil.';

  @override
  String get usersResetPassword => 'Passwort zurücksetzen';

  @override
  String get usersResetPasswordHint => 'Meldet alle Geräte dieses Kontos ab';

  @override
  String get usersDelete => 'Benutzer löschen';

  @override
  String get settingsTheme => 'Theme';

  @override
  String settingsThemeOption(String name) {
    return 'Theme $name';
  }

  @override
  String settingsThemeOptionSelected(String name) {
    return 'Theme $name, ausgewählt';
  }

  @override
  String get settingsThemePreviewTitle => 'Der Titel';

  @override
  String get settingsAutoDark => 'Automatisch dunkel';

  @override
  String get settingsAutoDarkHint => 'Folgt dem Systemmodus';

  @override
  String get settingsCardColor => 'Kartenfarbe im Feed';

  @override
  String get settingsCardColorTheme => 'Theme';

  @override
  String get settingsCardColorCover => 'Cover';

  @override
  String get settingsReading => 'Lesen';

  @override
  String get settingsReadingFooter => 'Schrift, Größe und Papier stellst du direkt im Reader über „Aa“ ein.';

  @override
  String get settingsPdfReflow => 'Mehrspaltige PDFs als Fließtext';

  @override
  String get settingsPdfReflowHint => 'Auf schmalen Bildschirmen automatisch umbrechen';

  @override
  String get settingsReaderMode => 'Lesemodus';

  @override
  String get settingsReaderModePaged => 'Blättern';

  @override
  String get settingsReaderModeScroll => 'Scrollen';

  @override
  String get settingsGoals => 'Ziele';

  @override
  String get settingsDailyGoal => 'Tägliches Leseziel';

  @override
  String get settingsYearlyGoal => 'Titel pro Jahr';

  @override
  String get settingsGeneral => 'Allgemein';

  @override
  String get settingsLanguage => 'Sprache';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsHaptics => 'Haptisches Feedback';

  @override
  String get settingsGallery => 'Design-Galerie';

  @override
  String get settingsGalleryHint => 'Alle Bausteine in allen Themes';

  @override
  String get settingsLicenses => 'Lizenzen';

  @override
  String get settingsFontLicense => 'Schriften (SIL Open Font License)';

  @override
  String get readerErrorTitle => 'Kann nicht öffnen';

  @override
  String get readerErrorGone => 'Dieses Buch gibt es nicht mehr.';

  @override
  String readerErrorNeedsConversion(String format) {
    return '$format-Dateien werden vom readr-Server in ein lesbares Format umgewandelt. Verbinde dich unter Profil → Synchronisation mit deinem Server.';
  }

  @override
  String get readerErrorNoFile => 'Zu diesem Titel gibt es keine Datei.';

  @override
  String get readerErrorNotLocal =>
      'Die Datei liegt nicht auf diesem Gerät. Verbinde dich unter Profil mit deinem Server.';

  @override
  String get readerErrorDownload => 'Download fehlgeschlagen. Bist du online?';

  @override
  String get readerErrorUnsupported => 'Dieses Format kann (noch) nicht geöffnet werden.';

  @override
  String get readerErrorFailed => 'Die Datei konnte nicht geöffnet werden.';

  @override
  String get readerDownloading => 'Wird heruntergeladen …';

  @override
  String get readerPreparing => 'Buch wird vorbereitet …';

  @override
  String readerOtherDevice(String percent, String device) {
    return 'Auf „$device“ warst du bei $percent';
  }

  @override
  String get readerJump => 'Springen';

  @override
  String get readerContents => 'Inhalt & Lesezeichen';

  @override
  String get readerAppearance => 'Darstellung';

  @override
  String get readerBookmark => 'Lesezeichen';

  @override
  String get readerBookmarkAdd => 'Lesezeichen setzen';

  @override
  String get readerBookmarkRemove => 'Lesezeichen entfernen';

  @override
  String readerBookmarkAt(String section, int page) {
    return '$section · S. $page';
  }

  @override
  String readerFinished(String title) {
    return 'Geschafft! „$title“ ist als gelesen markiert.';
  }

  @override
  String get readerHighlight => 'Markieren';

  @override
  String get readerCopy => 'Kopieren';

  @override
  String get readerAddNote => 'Notiz hinzufügen';

  @override
  String get readerSearch => 'In diesem Buch suchen';

  @override
  String get readerSearchNone => 'Keine Treffer';

  @override
  String readerSearchCount(int current, int total) {
    return '$current von $total';
  }

  @override
  String get readerSearchPrevious => 'Vorheriger Treffer';

  @override
  String get readerSearchNext => 'Nächster Treffer';

  @override
  String get readerSearchClose => 'Suche schließen';

  @override
  String get readerMoreActions => 'Mehr';

  @override
  String get readerReflowedNotice => 'Mehrspaltiges PDF – als Fließtext geöffnet';

  @override
  String get readerOriginal => 'Original';

  @override
  String get readerOriginalLayout => 'Originallayout';

  @override
  String get readerAnnotate => 'Markieren & Zeichnen';

  @override
  String get readerReflow => 'Fließtext (Reflow)';

  @override
  String get readerNoTextLayer =>
      'Dieses PDF enthält keinen Text – Reflow ist erst nach der Texterkennung (OCR) möglich.';

  @override
  String get readerPaper => 'Papier';

  @override
  String readerPageMarker(int page) {
    return 'Seite $page · Original';
  }

  @override
  String get readerDirectionRtl => 'Leserichtung: rechts nach links';

  @override
  String get readerDirectionLtr => 'Leserichtung: links nach rechts';

  @override
  String get readerTocContents => 'Inhalt';

  @override
  String readerTocBookmarks(int count) {
    return 'Lesezeichen ($count)';
  }

  @override
  String get readerTocEmptyTitle => 'Kein Inhaltsverzeichnis';

  @override
  String get readerTocEmptyMessage => 'Dieses Dokument bringt keins mit.';

  @override
  String get readerBookmarksEmptyTitle => 'Noch keine Lesezeichen';

  @override
  String get readerBookmarksEmptyMessage => 'Tippe oben auf das Lesezeichen-Symbol, um eine Seite zu merken.';

  @override
  String get readerFont => 'Schrift';

  @override
  String get readerFontTheme => 'Theme';

  @override
  String get readerFontSize => 'Schriftgröße';

  @override
  String get readerLineHeight => 'Zeilenabstand';

  @override
  String get readerMargins => 'Seitenränder';

  @override
  String get readerJustify => 'Blocksatz';

  @override
  String get readerPageTurn => 'Blättern';

  @override
  String get readerPageTurnSlide => 'Schieben';

  @override
  String get readerPageTurnDepth => 'Stapel';

  @override
  String get readerPageTurnFade => 'Überblenden';

  @override
  String get readerPaperTheme => 'Papier wie Theme';

  @override
  String get readerPaperWhite => 'Weiß';

  @override
  String get readerPaperSepia => 'Sepia';

  @override
  String get readerPaperGray => 'Grau';

  @override
  String get readerPaperNight => 'Nacht';

  @override
  String get annotPen => 'Stift';

  @override
  String get annotMarker => 'Marker';

  @override
  String get annotTextbox => 'Textfeld';

  @override
  String get annotEraser => 'Radierer';

  @override
  String get annotColor => 'Farbe';

  @override
  String get annotChangeColor => 'Farbe ändern';

  @override
  String get annotUndo => 'Rückgängig';

  @override
  String get annotRedo => 'Wiederholen';

  @override
  String get annotTextHint => 'Text eingeben';

  @override
  String get annotCopyText => 'Text kopieren';

  @override
  String get annotEditNote => 'Notiz bearbeiten';

  @override
  String get annotDeleteHighlight => 'Markierung löschen';

  @override
  String librarySearchFullText(String query) {
    return 'Im Volltext nach „$query“ suchen';
  }

  @override
  String get statsInLibrary => 'Titel in der Bibliothek';

  @override
  String get statsReadingNow => 'Gerade am Lesen';

  @override
  String get settingsAbout => 'Info';

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsVersionDev => 'Entwicklungs-Build';

  @override
  String get settingsServerVersion => 'Server-Version';

  @override
  String get settingsOnlineCovers => 'Fehlende Cover online suchen';

  @override
  String get settingsOnlineCoversHint =>
      'Fragt Open Library nach Covern für Bücher, die keins mitbringen. Dabei werden Titel, Autor und ISBN übertragen.';

  @override
  String get bookFindCover => 'Cover suchen';

  @override
  String get bookFindCoverHint => 'Bei Open Library';

  @override
  String get bookCoverFound => 'Cover hinzugefügt';

  @override
  String get bookCoverNotFound => 'Kein Cover gefunden';

  @override
  String get usersRegistrationOpen => 'Registrierung offen';

  @override
  String get usersRegistrationOpenHint => 'Jeder, der diesen Server erreicht, kann ein Konto anlegen.';

  @override
  String get usersRegistrationClosedHint => 'Nur Administratoren legen neue Konten an.';

  @override
  String get signInOtherServer => 'Anderer Server';

  @override
  String get loginWebHint => 'Melde dich an, um deine Bibliothek im Browser zu lesen.';

  @override
  String get addFiles => 'Dateien importieren';

  @override
  String get addFilesHint => 'Bücher, PDFs, Comics und Dokumente von diesem Gerät';

  @override
  String get addLink => 'Link einfügen';

  @override
  String get addLinkHint => 'Webseite als Artikel speichern';

  @override
  String get addLinkTitle => 'Webseite speichern';

  @override
  String get addLinkNeedsServer => 'Zum Speichern von Webseiten brauchst du einen Server – er lädt die Seite.';

  @override
  String get addLinkSaving => 'Seite wird gespeichert …';

  @override
  String get shareNoLink => 'Im Geteilten ist kein Link.';

  @override
  String get shareConfirmTitle => 'Diese Seite in readr speichern?';

  @override
  String get shareConfirmSave => 'Speichern';
}
