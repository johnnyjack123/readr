// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonOk => 'OK';

  @override
  String get commonBack => 'Back';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonDone => 'Done';

  @override
  String get commonRetry => 'Try again';

  @override
  String get commonCopied => 'Copied';

  @override
  String get commonCreate => 'Create';

  @override
  String get commonAdd => 'Add';

  @override
  String get commonDetails => 'Details';

  @override
  String get commonSettings => 'Settings';

  @override
  String get commonSearch => 'Search';

  @override
  String get commonNoResults => 'No results';

  @override
  String get commonAll => 'All';

  @override
  String get commonArticles => 'Articles';

  @override
  String get commonSaved => 'Saved';

  @override
  String commonQuoted(String text) {
    return '“$text”';
  }

  @override
  String commonPage(int page) {
    return 'Page $page';
  }

  @override
  String commonPageOf(int page, int total) {
    return 'Page $page of $total';
  }

  @override
  String commonTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count titles', one: '1 title');
    return '$_temp0';
  }

  @override
  String commonDayCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days', one: '1 day');
    return '$_temp0';
  }

  @override
  String get fmtDatePattern => 'MMM d, y';

  @override
  String fmtMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get fmtUnderAMinute => '< 1 min';

  @override
  String fmtHours(int hours) {
    return '$hours h';
  }

  @override
  String fmtHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get fmtJustNow => 'just now';

  @override
  String fmtMinutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String fmtHoursAgo(int hours) {
    return '$hours h ago';
  }

  @override
  String get fmtYesterday => 'yesterday';

  @override
  String fmtDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(days, locale: localeName, other: '$days days ago', one: '1 day ago');
    return '$_temp0';
  }

  @override
  String fmtOnDate(String date) {
    return 'on $date';
  }

  @override
  String get bookUntitled => 'Untitled';

  @override
  String get collectionUnnamed => 'Collection';

  @override
  String get progressOtherDevice => 'another device';

  @override
  String get formatArticle => 'Article';

  @override
  String get formatText => 'Text';

  @override
  String get formatComic => 'Comic';

  @override
  String get navFeed => 'Feed';

  @override
  String get navLibrary => 'Library';

  @override
  String get navStats => 'Stats';

  @override
  String get navProfile => 'Profile';

  @override
  String get importTitle => 'Add books & documents';

  @override
  String importProgress(int current, int total) {
    return 'Importing $current of $total…';
  }

  @override
  String importAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles added',
      one: '1 title added',
    );
    return '$_temp0';
  }

  @override
  String importDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count already in your library',
      one: '1 already in your library',
    );
    return '$_temp0';
  }

  @override
  String importFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count failed', one: '1 failed');
    return '$_temp0';
  }

  @override
  String get feedTabReading => 'Continue reading';

  @override
  String get feedEmptyTitle => 'Your shelf is empty';

  @override
  String get feedEmptyMessage => 'Add PDFs, EPUBs, comics or text files, or save articles with the browser extension.';

  @override
  String get feedEmptyAction => 'Add files';

  @override
  String get feedCollectionEmptyTitle => 'Nothing here yet';

  @override
  String get feedCollectionEmptyMessage => 'Add titles to this collection. Long-press a book to open its details.';

  @override
  String feedCardSource(String site) {
    return 'Source: $site';
  }

  @override
  String feedCardAuthor(String author) {
    return 'Author: $author';
  }

  @override
  String get feedCardAuthorUnknown => 'Author: unknown';

  @override
  String feedCardSavedOn(String date) {
    return 'Saved: $date';
  }

  @override
  String feedCardPublished(String date) {
    return 'Published: $date';
  }

  @override
  String feedCardPages(int count) {
    return 'Pages: $count';
  }

  @override
  String feedCardPagesApprox(int count) {
    return 'Pages: about $count';
  }

  @override
  String feedCardProgress(String percent) {
    return 'Progress: $percent';
  }

  @override
  String get feedCardFinished => 'Progress: finished ✓';

  @override
  String feedCardReadingTime(String duration) {
    return 'Reading time: $duration';
  }

  @override
  String feedCardEstimate(String duration) {
    return 'Length: about $duration';
  }

  @override
  String get feedCardOffline => 'Available offline';

  @override
  String get feedCardDownload => 'Download';

  @override
  String feedCardDownloading(String title) {
    return 'Downloading “$title”';
  }

  @override
  String feedCardOpen(String title) {
    return 'Open $title';
  }

  @override
  String feedCardOpenByAuthor(String title, String author) {
    return 'Open $title by $author';
  }

  @override
  String get libraryTitle => 'Library';

  @override
  String get libraryFilterReading => 'Reading';

  @override
  String get libraryFilterUnread => 'Unread';

  @override
  String get libraryFilterFinished => 'Finished';

  @override
  String get libraryFilterEbooks => 'E-books';

  @override
  String get libraryFilterComics => 'Comics';

  @override
  String get libraryFilterText => 'Text';

  @override
  String get libraryManageCollections => 'Manage collections';

  @override
  String get librarySort => 'Sort';

  @override
  String get librarySortRecent => 'Recently read';

  @override
  String get librarySortAdded => 'Recently added';

  @override
  String get librarySortTitle => 'Title';

  @override
  String get librarySortAuthor => 'Author';

  @override
  String get libraryListView => 'List view';

  @override
  String get libraryGridView => 'Grid view';

  @override
  String get librarySearchHint => 'Search titles or authors';

  @override
  String get libraryEmptyTitle => 'No titles yet';

  @override
  String get libraryEmptyMessage => 'Tap + to add files.';

  @override
  String librarySuggestion(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Create a “$name” collection with $count titles?',
      one: 'Create a “$name” collection with 1 title?',
    );
    return '$_temp0';
  }

  @override
  String libraryCollectionCreated(String name) {
    return 'Collection “$name” created';
  }

  @override
  String get collectionsTitle => 'Collections';

  @override
  String get collectionsHint => 'Collections show up as tabs in the feed.';

  @override
  String get collectionsRename => 'Rename';

  @override
  String get collectionsDeleteTitle => 'Delete collection?';

  @override
  String get collectionsDeleteMessage => 'The titles stay in your library.';

  @override
  String get collectionsNew => 'New collection';

  @override
  String get collectionsNewHint => 'e.g. Fantasy';

  @override
  String get bookContinue => 'Continue reading';

  @override
  String get bookRead => 'Read';

  @override
  String get bookSave => 'Save';

  @override
  String get bookUnsave => 'Remove from saved';

  @override
  String bookAheadElsewhere(String device, String percent, String time) {
    return 'On “$device” you\'re at $percent ($time).';
  }

  @override
  String get bookStatProgress => 'Progress';

  @override
  String get bookStatPages => 'Pages';

  @override
  String get bookStatPagesApprox => 'Pages (approx.)';

  @override
  String get bookStatReadingTime => 'Reading time';

  @override
  String get bookMarkFinished => 'Mark as finished';

  @override
  String get bookMarkUnread => 'Mark as unread';

  @override
  String get bookFile => 'File';

  @override
  String get bookRemove => 'Remove from library';

  @override
  String get bookRemoveTitle => 'Remove from library?';

  @override
  String bookRemoveMessage(String title) {
    return '“$title” will be removed from the library on all your devices.';
  }

  @override
  String get bookRemoveAction => 'Remove';

  @override
  String get statsTitle => 'Stats';

  @override
  String get statsMinutesUnit => 'min';

  @override
  String get statsToday => 'Today';

  @override
  String get statsGoalReached => 'Daily goal reached!';

  @override
  String statsGoalRemaining(String duration) {
    return '$duration left to reach your daily goal';
  }

  @override
  String statsStreak(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days in a row',
      one: '1 day in a row',
    );
    return '$_temp0';
  }

  @override
  String get statsLast7Days => 'Last 7 days';

  @override
  String get statsGoal => 'Goal';

  @override
  String statsYearGoal(String year) {
    return '$year goal';
  }

  @override
  String statsOfTitles(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'of $count titles', one: 'of 1 title');
    return '$_temp0';
  }

  @override
  String get statsMonthly => 'Reading time per month';

  @override
  String get statsTotalTime => 'Total reading time';

  @override
  String get statsFinished => 'Titles finished';

  @override
  String get statsPagesTurned => 'Pages turned';

  @override
  String get statsLongestStreak => 'Longest streak';

  @override
  String get statsDailyAverage => 'Daily average (30 days)';

  @override
  String get statsSessions => 'Reading sessions';

  @override
  String get searchHint => 'Titles or authors';

  @override
  String get searchHintFullText => 'Titles, authors or passages';

  @override
  String get searchIntro => 'Finds titles and authors. With a connected server, also passages in the full text.';

  @override
  String get searchIntroFullText =>
      'Finds titles and, through your server, passages in all your books and scanned PDFs.';

  @override
  String get searchTitles => 'Titles';

  @override
  String get searchInText => 'In the text';

  @override
  String get searchOffline => 'Full-text search is unavailable right now.';

  @override
  String searchSection(int number) {
    return 'Section $number';
  }

  @override
  String get profileTitle => 'Profile';

  @override
  String get profileLocalOnly => 'Only on this device';

  @override
  String get profileSyncing => 'Syncing…';

  @override
  String get profileOffline => 'Offline – changes will sync later';

  @override
  String get profileSyncFailed => 'Sync failed';

  @override
  String get profileReady => 'Ready';

  @override
  String profileSynced(String time) {
    return 'Synced $time';
  }

  @override
  String get profileSyncGroup => 'Sync';

  @override
  String get profileSyncFooter => 'Everything works offline too. Changes sync as soon as the server is reachable.';

  @override
  String get profileSyncFooterSignedOut =>
      'Connect to your readr server to have your books, progress and highlights on all your devices.';

  @override
  String get profileNotConnected => 'Not connected';

  @override
  String get profileSyncNow => 'Sync now';

  @override
  String get profileConnect => 'Connect to server';

  @override
  String get profileDevices => 'Devices';

  @override
  String get profileDevicesSubtitle => 'Manage signed-in devices';

  @override
  String get profileSaveWebPage => 'Save web page';

  @override
  String get profileSaveWebPageSubtitle => 'Add an article from a link';

  @override
  String get profileChangePassword => 'Change password';

  @override
  String get profileManageUsers => 'Manage users';

  @override
  String get profileManageUsersSubtitle => 'Accounts on this server';

  @override
  String get profileSignOut => 'Sign out';

  @override
  String get profileSignOutTitle => 'Sign out?';

  @override
  String get profileSignOutMessage => 'Your library stays on this device. Changes will no longer sync.';

  @override
  String get profileStorage => 'Storage';

  @override
  String profileStorageLocal(int total, int local) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$local of $total titles on this device',
      one: '$local of 1 title on this device',
    );
    return '$_temp0';
  }

  @override
  String get profileDownloadAll => 'Keep all titles offline';

  @override
  String get profileDownloadAllSubtitle => 'Otherwise only saved and opened titles';

  @override
  String get profileThisDevice => 'This device';

  @override
  String profileDeviceId(String id) {
    return 'Device ID $id';
  }

  @override
  String get syncSessionExpired => 'Your sign-in has expired. Please sign in again.';

  @override
  String get syncSessionRevoked => 'This device was signed out. Please sign in again.';

  @override
  String get syncSessionInvalid => 'This sign-in is no longer valid. Please sign in again.';

  @override
  String syncUploading(int current, int total, String title) {
    return 'Uploading ($current/$total): $title';
  }

  @override
  String syncConverting(String title) {
    return 'Converting: $title';
  }

  @override
  String syncDownloading(String title) {
    return 'Downloading: $title';
  }

  @override
  String get articleSaved => 'Article saved';

  @override
  String get articleDuplicate => 'You\'ve already saved this article.';

  @override
  String get errorServerUnreachable => 'Can\'t reach the server.';

  @override
  String get errorServerUnreachableCheckAddress => 'Can\'t reach the server. Is the address right?';

  @override
  String errorServer(int status) {
    return 'Something went wrong on the server ($status).';
  }

  @override
  String get errorRateLimited => 'Too many attempts. Please wait a while and try again.';

  @override
  String get errorSignedOut => 'You\'re not signed in.';

  @override
  String get errorNotReadr => 'There\'s no readr server at this address.';

  @override
  String get errorInvalidServerAddress => 'The server address is invalid.';

  @override
  String get errorInvalidCredentials => 'Wrong username or password.';

  @override
  String get errorRegistrationClosed => 'This server doesn\'t allow new accounts.';

  @override
  String get errorUsernameTaken => 'That username is already taken.';

  @override
  String get errorBlockedAddress =>
      'This address is on an internal network and blocked by the server. Save the page with the browser extension instead.';

  @override
  String get errorInvalidUrl => 'That\'s not a valid web address.';

  @override
  String get errorFetchFailed => 'The page couldn\'t be loaded.';

  @override
  String get errorNoArticle => 'No readable article was found on this page.';

  @override
  String get accountErrorWrongPassword => 'The current password is wrong.';

  @override
  String get accountErrorInvalid =>
      'Username: 3–32 characters (letters, digits, . _ -). Password: at least 8 characters.';

  @override
  String get accountErrorLastAdmin => 'At least one administrator has to remain.';

  @override
  String get accountErrorDeleteSelf => 'You can\'t delete your own account here.';

  @override
  String get accountErrorForbidden => 'You need administrator rights for this.';

  @override
  String get accountErrorUserGone => 'This user no longer exists.';

  @override
  String get signInTitle => 'Sign in';

  @override
  String get signInRegisterTitle => 'Create account';

  @override
  String get signInServer => 'Server';

  @override
  String get signInServerHint => 'e.g. 192.168.1.10:8787';

  @override
  String get signInUsername => 'Username';

  @override
  String get signInPassword => 'Password';

  @override
  String get signInPasswordHelper => 'At least 8 characters';

  @override
  String get signInHaveAccount => 'I already have an account';

  @override
  String get signInCreateAccount => 'Create a new account';

  @override
  String get devicesUnavailable => 'Device list unavailable (offline?).';

  @override
  String get devicesUnknown => 'Device';

  @override
  String devicesCurrent(String name) {
    return '$name (this device)';
  }

  @override
  String devicesLastActive(String time) {
    return 'Last active $time';
  }

  @override
  String get devicesSignOut => 'Sign out device';

  @override
  String get passwordNewTooShort => 'The new password needs at least 8 characters.';

  @override
  String get passwordTooShort => 'The password needs at least 8 characters.';

  @override
  String get passwordMismatch => 'The new passwords don\'t match.';

  @override
  String get passwordChanged => 'Password changed. Your other devices were signed out.';

  @override
  String get passwordChangeNote => 'All your other devices will be signed out.';

  @override
  String get passwordCurrent => 'Current password';

  @override
  String get passwordNew => 'New password';

  @override
  String get passwordRepeat => 'Repeat new password';

  @override
  String get usersTitle => 'Users';

  @override
  String get usersAdd => 'Add user';

  @override
  String usersYou(String name) {
    return '$name (you)';
  }

  @override
  String get usersAdmin => 'Administrator';

  @override
  String usersDeviceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count devices', one: '1 device');
    return '$_temp0';
  }

  @override
  String usersActive(String time) {
    return 'active $time';
  }

  @override
  String get usersUsernameHelper => '3–32 characters: letters, digits, . _ -';

  @override
  String get usersDisplayName => 'Display name (optional)';

  @override
  String get usersAdminHint => 'Can add, edit and delete users';

  @override
  String get usersAdminHintShort => 'Can manage users';

  @override
  String get usersAdminSelf => 'You can\'t change your own rights here';

  @override
  String usersCreated(String name) {
    return '“$name” created';
  }

  @override
  String usersNewPasswordFor(String name) {
    return 'New password for “$name”';
  }

  @override
  String usersPasswordReset(String name) {
    return 'Password changed. All devices of “$name” were signed out.';
  }

  @override
  String usersDeleteTitle(String name) {
    return 'Delete “$name”?';
  }

  @override
  String get usersDeleteMessage =>
      'The account and all its books, highlights, reading progress and files will be permanently deleted from the server. This can\'t be undone.';

  @override
  String get usersDeleteAction => 'Delete permanently';

  @override
  String usersDeleted(String name) {
    return '“$name” deleted';
  }

  @override
  String usersSince(String date) {
    return 'since $date';
  }

  @override
  String get usersSelfFooter => 'Manage your own account with “Change password” in your profile.';

  @override
  String get usersResetPassword => 'Reset password';

  @override
  String get usersResetPasswordHint => 'Signs out all devices of this account';

  @override
  String get usersDelete => 'Delete user';

  @override
  String get settingsTheme => 'Theme';

  @override
  String settingsThemeOption(String name) {
    return '$name theme';
  }

  @override
  String settingsThemeOptionSelected(String name) {
    return '$name theme, selected';
  }

  @override
  String get settingsThemePreviewTitle => 'The title';

  @override
  String get settingsAutoDark => 'Automatic dark mode';

  @override
  String get settingsAutoDarkHint => 'Follows the system setting';

  @override
  String get settingsCardColor => 'Feed card color';

  @override
  String get settingsCardColorTheme => 'Theme';

  @override
  String get settingsCardColorCover => 'Cover';

  @override
  String get settingsReading => 'Reading';

  @override
  String get settingsReadingFooter => 'Set the font, size and paper right in the reader with “Aa”.';

  @override
  String get settingsPdfReflow => 'Reflow multi-column PDFs';

  @override
  String get settingsPdfReflowHint => 'Automatically on narrow screens';

  @override
  String get settingsReaderMode => 'Reading mode';

  @override
  String get settingsReaderModePaged => 'Pages';

  @override
  String get settingsReaderModeScroll => 'Scroll';

  @override
  String get settingsGoals => 'Goals';

  @override
  String get settingsDailyGoal => 'Daily reading goal';

  @override
  String get settingsYearlyGoal => 'Titles per year';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsHaptics => 'Haptic feedback';

  @override
  String get settingsGallery => 'Design gallery';

  @override
  String get settingsGalleryHint => 'Every component in every theme';

  @override
  String get settingsLicenses => 'Licenses';

  @override
  String get settingsFontLicense => 'Fonts (SIL Open Font License)';

  @override
  String get readerErrorTitle => 'Can\'t open this title';

  @override
  String get readerErrorGone => 'This book no longer exists.';

  @override
  String readerErrorNeedsConversion(String format) {
    return 'The readr server converts $format files into a readable format. Connect to your server under Profile → Sync.';
  }

  @override
  String get readerErrorNoFile => 'There\'s no file for this title.';

  @override
  String get readerErrorNotLocal => 'The file isn\'t on this device. Connect to your server under Profile.';

  @override
  String get readerErrorDownload => 'Download failed. Are you online?';

  @override
  String get readerErrorUnsupported => 'This format can\'t be opened (yet).';

  @override
  String get readerErrorFailed => 'The file couldn\'t be opened.';

  @override
  String get readerDownloading => 'Downloading…';

  @override
  String get readerPreparing => 'Preparing book…';

  @override
  String readerOtherDevice(String percent, String device) {
    return 'You were at $percent on “$device”';
  }

  @override
  String get readerJump => 'Go there';

  @override
  String get readerContents => 'Contents & bookmarks';

  @override
  String get readerAppearance => 'Appearance';

  @override
  String get readerBookmark => 'Bookmark';

  @override
  String get readerBookmarkAdd => 'Add bookmark';

  @override
  String get readerBookmarkRemove => 'Remove bookmark';

  @override
  String readerBookmarkAt(String section, int page) {
    return '$section · p. $page';
  }

  @override
  String readerFinished(String title) {
    return 'Done! “$title” is now marked as finished.';
  }

  @override
  String get readerHighlight => 'Highlight';

  @override
  String get readerCopy => 'Copy';

  @override
  String get readerAddNote => 'Add note';

  @override
  String get readerSearch => 'Search in this book';

  @override
  String get readerSearchNone => 'No matches';

  @override
  String readerSearchCount(int current, int total) {
    return '$current of $total';
  }

  @override
  String get readerSearchPrevious => 'Previous match';

  @override
  String get readerSearchNext => 'Next match';

  @override
  String get readerSearchClose => 'Close search';

  @override
  String get readerMoreActions => 'More';

  @override
  String get readerReflowedNotice => 'Multi-column PDF opened as reflowed text';

  @override
  String get readerOriginal => 'Original';

  @override
  String get readerOriginalLayout => 'Original layout';

  @override
  String get readerAnnotate => 'Highlight & draw';

  @override
  String get readerReflow => 'Reflow text';

  @override
  String get readerNoTextLayer => 'This PDF has no text yet. Reflow works after text recognition (OCR).';

  @override
  String get readerPaper => 'Paper';

  @override
  String readerPageMarker(int page) {
    return 'Page $page · Original';
  }

  @override
  String get readerDirectionRtl => 'Reading direction: right to left';

  @override
  String get readerDirectionLtr => 'Reading direction: left to right';

  @override
  String get readerTocContents => 'Contents';

  @override
  String readerTocBookmarks(int count) {
    return 'Bookmarks ($count)';
  }

  @override
  String get readerTocEmptyTitle => 'No table of contents';

  @override
  String get readerTocEmptyMessage => 'This document doesn\'t include one.';

  @override
  String get readerBookmarksEmptyTitle => 'No bookmarks yet';

  @override
  String get readerBookmarksEmptyMessage => 'Tap the bookmark icon at the top to save a page.';

  @override
  String get readerFont => 'Font';

  @override
  String get readerFontTheme => 'Theme';

  @override
  String get readerFontSize => 'Font size';

  @override
  String get readerLineHeight => 'Line spacing';

  @override
  String get readerMargins => 'Margins';

  @override
  String get readerJustify => 'Justify text';

  @override
  String get readerPageTurn => 'Page turn';

  @override
  String get readerPageTurnSlide => 'Slide';

  @override
  String get readerPageTurnDepth => 'Stack';

  @override
  String get readerPageTurnFade => 'Fade';

  @override
  String get readerPaperTheme => 'Theme paper';

  @override
  String get readerPaperWhite => 'White';

  @override
  String get readerPaperSepia => 'Sepia';

  @override
  String get readerPaperGray => 'Gray';

  @override
  String get readerPaperNight => 'Night';

  @override
  String get annotPen => 'Pen';

  @override
  String get annotMarker => 'Highlighter';

  @override
  String get annotTextbox => 'Text box';

  @override
  String get annotEraser => 'Eraser';

  @override
  String get annotColor => 'Color';

  @override
  String get annotChangeColor => 'Change color';

  @override
  String get annotUndo => 'Undo';

  @override
  String get annotRedo => 'Redo';

  @override
  String get annotTextHint => 'Enter text';

  @override
  String get annotCopyText => 'Copy text';

  @override
  String get annotEditNote => 'Edit note';

  @override
  String get annotDeleteHighlight => 'Delete highlight';

  @override
  String librarySearchFullText(String query) {
    return 'Search the full text for “$query”';
  }

  @override
  String get statsInLibrary => 'Titles in library';

  @override
  String get statsReadingNow => 'Reading now';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsVersionDev => 'Development build';

  @override
  String get settingsServerVersion => 'Server version';

  @override
  String get settingsOnlineCovers => 'Find missing covers online';

  @override
  String get settingsOnlineCoversHint =>
      'Asks Open Library for books that come without a cover. Sends their title, author and ISBN.';

  @override
  String get bookFindCover => 'Find cover';

  @override
  String get bookFindCoverHint => 'On Open Library';

  @override
  String get bookCoverFound => 'Cover added';

  @override
  String get bookCoverNotFound => 'No cover found';

  @override
  String get usersRegistrationOpen => 'Open registration';

  @override
  String get usersRegistrationOpenHint => 'Anyone who can reach this server can create an account.';

  @override
  String get usersRegistrationClosedHint => 'Only administrators create new accounts.';

  @override
  String get signInOtherServer => 'Other server';

  @override
  String get loginWebHint => 'Sign in to read your library in the browser.';

  @override
  String get addFiles => 'Import files';

  @override
  String get addFilesHint => 'Books, PDFs, comics and documents from this device';

  @override
  String get addLink => 'Paste a link';

  @override
  String get addLinkHint => 'Save a web page as an article';

  @override
  String get addLinkTitle => 'Save web page';

  @override
  String get addLinkNeedsServer => 'Saving web pages needs a server: it fetches the page.';

  @override
  String get addLinkSaving => 'Saving the page…';

  @override
  String get shareNoLink => 'There\'s no link in what was shared.';

  @override
  String get shareConfirmTitle => 'Save this page to readr?';

  @override
  String get shareConfirmSave => 'Save';
}
