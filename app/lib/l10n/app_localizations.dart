import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('de'), Locale('en')];

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get commonOk;

  /// Tooltip of every back button.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commonRetry;

  /// Toast after copying text to the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get commonCopied;

  /// No description provided for @commonCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get commonCreate;

  /// No description provided for @commonAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get commonAdd;

  /// No description provided for @commonDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get commonDetails;

  /// No description provided for @commonSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get commonSettings;

  /// No description provided for @commonSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get commonSearch;

  /// No description provided for @commonNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get commonNoResults;

  /// Filter or tab showing every title.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get commonAll;

  /// Filter or tab for saved web articles.
  ///
  /// In en, this message translates to:
  /// **'Articles'**
  String get commonArticles;

  /// Filter or tab for titles the user marked to remember.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get commonSaved;

  /// Wraps a quote from a book in the language's quotation marks.
  ///
  /// In en, this message translates to:
  /// **'“{text}”'**
  String commonQuoted(String text);

  /// No description provided for @commonPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String commonPage(int page);

  /// No description provided for @commonPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String commonPageOf(int page, int total);

  /// Number of books or documents.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 title} other{{count} titles}}'**
  String commonTitleCount(int count);

  /// No description provided for @commonDayCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String commonDayCount(int count);

  /// Date pattern for package:intl DateFormat (not shown literally). en: "Jan 5, 2026", de: "05.01.2026".
  ///
  /// In en, this message translates to:
  /// **'MMM d, y'**
  String get fmtDatePattern;

  /// Short duration.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String fmtMinutes(int minutes);

  /// Duration shorter than a minute.
  ///
  /// In en, this message translates to:
  /// **'< 1 min'**
  String get fmtUnderAMinute;

  /// Short duration in whole hours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String fmtHours(int hours);

  /// Short duration.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String fmtHoursMinutes(int hours, int minutes);

  /// Relative time, used after words like "Synced".
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get fmtJustNow;

  /// Relative time.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String fmtMinutesAgo(int minutes);

  /// Relative time.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String fmtHoursAgo(int hours);

  /// Relative time.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get fmtYesterday;

  /// Relative time.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day ago} other{{days} days ago}}'**
  String fmtDaysAgo(int days);

  /// Relative time for older dates.
  ///
  /// In en, this message translates to:
  /// **'on {date}'**
  String fmtOnDate(String date);

  /// Fallback for a book without a title.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get bookUntitled;

  /// Fallback for a collection without a name.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get collectionUnnamed;

  /// Fallback name of a device that synced reading progress.
  ///
  /// In en, this message translates to:
  /// **'another device'**
  String get progressOtherDevice;

  /// Format label of a saved web article.
  ///
  /// In en, this message translates to:
  /// **'Article'**
  String get formatArticle;

  /// Format label of a plain text file.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get formatText;

  /// Format label of CBZ/CBR files.
  ///
  /// In en, this message translates to:
  /// **'Comic'**
  String get formatComic;

  /// Bottom navigation; keep short.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get navFeed;

  /// Bottom navigation; keep short.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibrary;

  /// Bottom navigation; keep short.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get navStats;

  /// Bottom navigation; keep short.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get navProfile;

  /// Tooltip of the add button and title of the file picker.
  ///
  /// In en, this message translates to:
  /// **'Add books & documents'**
  String get importTitle;

  /// No description provided for @importProgress.
  ///
  /// In en, this message translates to:
  /// **'Importing {current} of {total}…'**
  String importProgress(int current, int total);

  /// Part of the import summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 title added} other{{count} titles added}}'**
  String importAdded(int count);

  /// Part of the import summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 already in your library} other{{count} already in your library}}'**
  String importDuplicates(int count);

  /// Part of the import summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 failed} other{{count} failed}}'**
  String importFailed(int count);

  /// Feed tab with started, unfinished titles.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get feedTabReading;

  /// No description provided for @feedEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your shelf is empty'**
  String get feedEmptyTitle;

  /// No description provided for @feedEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Add PDFs, EPUBs, comics or text files, or save articles with the browser extension.'**
  String get feedEmptyMessage;

  /// No description provided for @feedEmptyAction.
  ///
  /// In en, this message translates to:
  /// **'Add files'**
  String get feedEmptyAction;

  /// No description provided for @feedCollectionEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get feedCollectionEmptyTitle;

  /// No description provided for @feedCollectionEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Add titles to this collection. Long-press a book to open its details.'**
  String get feedCollectionEmptyMessage;

  /// No description provided for @feedCardSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {site}'**
  String feedCardSource(String site);

  /// No description provided for @feedCardAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author: {author}'**
  String feedCardAuthor(String author);

  /// No description provided for @feedCardAuthorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Author: unknown'**
  String get feedCardAuthorUnknown;

  /// When an article was saved.
  ///
  /// In en, this message translates to:
  /// **'Saved: {date}'**
  String feedCardSavedOn(String date);

  /// No description provided for @feedCardPublished.
  ///
  /// In en, this message translates to:
  /// **'Published: {date}'**
  String feedCardPublished(String date);

  /// No description provided for @feedCardPages.
  ///
  /// In en, this message translates to:
  /// **'Pages: {count}'**
  String feedCardPages(int count);

  /// Estimated page count of reflowable text.
  ///
  /// In en, this message translates to:
  /// **'Pages: about {count}'**
  String feedCardPagesApprox(int count);

  /// No description provided for @feedCardProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress: {percent}'**
  String feedCardProgress(String percent);

  /// No description provided for @feedCardFinished.
  ///
  /// In en, this message translates to:
  /// **'Progress: finished ✓'**
  String get feedCardFinished;

  /// Time already spent reading.
  ///
  /// In en, this message translates to:
  /// **'Reading time: {duration}'**
  String feedCardReadingTime(String duration);

  /// Estimated time to read.
  ///
  /// In en, this message translates to:
  /// **'Length: about {duration}'**
  String feedCardEstimate(String duration);

  /// No description provided for @feedCardOffline.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get feedCardOffline;

  /// No description provided for @feedCardDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get feedCardDownload;

  /// No description provided for @feedCardDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading “{title}”'**
  String feedCardDownloading(String title);

  /// Screen reader label of a feed card.
  ///
  /// In en, this message translates to:
  /// **'Open {title}'**
  String feedCardOpen(String title);

  /// Screen reader label of a feed card.
  ///
  /// In en, this message translates to:
  /// **'Open {title} by {author}'**
  String feedCardOpenByAuthor(String title, String author);

  /// No description provided for @libraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// Filter: started, unfinished titles.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get libraryFilterReading;

  /// No description provided for @libraryFilterUnread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get libraryFilterUnread;

  /// No description provided for @libraryFilterFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get libraryFilterFinished;

  /// No description provided for @libraryFilterEbooks.
  ///
  /// In en, this message translates to:
  /// **'E-books'**
  String get libraryFilterEbooks;

  /// No description provided for @libraryFilterComics.
  ///
  /// In en, this message translates to:
  /// **'Comics'**
  String get libraryFilterComics;

  /// Filter for plain text and Markdown files.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get libraryFilterText;

  /// No description provided for @libraryManageCollections.
  ///
  /// In en, this message translates to:
  /// **'Manage collections'**
  String get libraryManageCollections;

  /// No description provided for @librarySort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get librarySort;

  /// No description provided for @librarySortRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently read'**
  String get librarySortRecent;

  /// No description provided for @librarySortAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get librarySortAdded;

  /// No description provided for @librarySortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get librarySortTitle;

  /// No description provided for @librarySortAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get librarySortAuthor;

  /// No description provided for @libraryListView.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get libraryListView;

  /// No description provided for @libraryGridView.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get libraryGridView;

  /// No description provided for @librarySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search titles or authors'**
  String get librarySearchHint;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No titles yet'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap + to add files.'**
  String get libraryEmptyMessage;

  /// Suggests a collection built from book subjects.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Create a “{name}” collection with 1 title?} other{Create a “{name}” collection with {count} titles?}}'**
  String librarySuggestion(int count, String name);

  /// No description provided for @libraryCollectionCreated.
  ///
  /// In en, this message translates to:
  /// **'Collection “{name}” created'**
  String libraryCollectionCreated(String name);

  /// No description provided for @collectionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get collectionsTitle;

  /// No description provided for @collectionsHint.
  ///
  /// In en, this message translates to:
  /// **'Collections show up as tabs in the feed.'**
  String get collectionsHint;

  /// No description provided for @collectionsRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get collectionsRename;

  /// No description provided for @collectionsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete collection?'**
  String get collectionsDeleteTitle;

  /// No description provided for @collectionsDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'The titles stay in your library.'**
  String get collectionsDeleteMessage;

  /// No description provided for @collectionsNew.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get collectionsNew;

  /// Example name in the new collection field.
  ///
  /// In en, this message translates to:
  /// **'e.g. Fantasy'**
  String get collectionsNewHint;

  /// Button for a started title.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get bookContinue;

  /// Button for a title that was not started yet.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get bookRead;

  /// Marks a title to remember it (bookmark icon).
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get bookSave;

  /// No description provided for @bookUnsave.
  ///
  /// In en, this message translates to:
  /// **'Remove from saved'**
  String get bookUnsave;

  /// Progress on another device.
  ///
  /// In en, this message translates to:
  /// **'On “{device}” you\'re at {percent} ({time}).'**
  String bookAheadElsewhere(String device, String percent, String time);

  /// No description provided for @bookStatProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get bookStatProgress;

  /// No description provided for @bookStatPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get bookStatPages;

  /// No description provided for @bookStatPagesApprox.
  ///
  /// In en, this message translates to:
  /// **'Pages (approx.)'**
  String get bookStatPagesApprox;

  /// No description provided for @bookStatReadingTime.
  ///
  /// In en, this message translates to:
  /// **'Reading time'**
  String get bookStatReadingTime;

  /// No description provided for @bookMarkFinished.
  ///
  /// In en, this message translates to:
  /// **'Mark as finished'**
  String get bookMarkFinished;

  /// No description provided for @bookMarkUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get bookMarkUnread;

  /// No description provided for @bookFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get bookFile;

  /// No description provided for @bookRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get bookRemove;

  /// No description provided for @bookRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove from library?'**
  String get bookRemoveTitle;

  /// No description provided for @bookRemoveMessage.
  ///
  /// In en, this message translates to:
  /// **'“{title}” will be removed from the library on all your devices.'**
  String bookRemoveMessage(String title);

  /// No description provided for @bookRemoveAction.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get bookRemoveAction;

  /// No description provided for @statsTitle.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get statsTitle;

  /// Unit below the minutes read today.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get statsMinutesUnit;

  /// No description provided for @statsToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get statsToday;

  /// No description provided for @statsGoalReached.
  ///
  /// In en, this message translates to:
  /// **'Daily goal reached!'**
  String get statsGoalReached;

  /// No description provided for @statsGoalRemaining.
  ///
  /// In en, this message translates to:
  /// **'{duration} left to reach your daily goal'**
  String statsGoalRemaining(String duration);

  /// Current reading streak.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day in a row} other{{count} days in a row}}'**
  String statsStreak(int count);

  /// No description provided for @statsLast7Days.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get statsLast7Days;

  /// Label of the daily goal line in the chart.
  ///
  /// In en, this message translates to:
  /// **'Goal'**
  String get statsGoal;

  /// No description provided for @statsYearGoal.
  ///
  /// In en, this message translates to:
  /// **'{year} goal'**
  String statsYearGoal(String year);

  /// Follows the number of finished titles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{of 1 title} other{of {count} titles}}'**
  String statsOfTitles(int count);

  /// No description provided for @statsMonthly.
  ///
  /// In en, this message translates to:
  /// **'Reading time per month'**
  String get statsMonthly;

  /// No description provided for @statsTotalTime.
  ///
  /// In en, this message translates to:
  /// **'Total reading time'**
  String get statsTotalTime;

  /// No description provided for @statsFinished.
  ///
  /// In en, this message translates to:
  /// **'Titles finished'**
  String get statsFinished;

  /// No description provided for @statsPagesTurned.
  ///
  /// In en, this message translates to:
  /// **'Pages turned'**
  String get statsPagesTurned;

  /// No description provided for @statsLongestStreak.
  ///
  /// In en, this message translates to:
  /// **'Longest streak'**
  String get statsLongestStreak;

  /// No description provided for @statsDailyAverage.
  ///
  /// In en, this message translates to:
  /// **'Daily average (30 days)'**
  String get statsDailyAverage;

  /// No description provided for @statsSessions.
  ///
  /// In en, this message translates to:
  /// **'Reading sessions'**
  String get statsSessions;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Titles or authors'**
  String get searchHint;

  /// Search hint when a server provides full-text search.
  ///
  /// In en, this message translates to:
  /// **'Titles, authors or passages'**
  String get searchHintFullText;

  /// No description provided for @searchIntro.
  ///
  /// In en, this message translates to:
  /// **'Finds titles and authors. With a connected server, also passages in the full text.'**
  String get searchIntro;

  /// No description provided for @searchIntroFullText.
  ///
  /// In en, this message translates to:
  /// **'Finds titles and, through your server, passages in all your books and scanned PDFs.'**
  String get searchIntroFullText;

  /// Section header for title matches.
  ///
  /// In en, this message translates to:
  /// **'Titles'**
  String get searchTitles;

  /// Section header for full-text matches.
  ///
  /// In en, this message translates to:
  /// **'In the text'**
  String get searchInText;

  /// No description provided for @searchOffline.
  ///
  /// In en, this message translates to:
  /// **'Full-text search is unavailable right now.'**
  String get searchOffline;

  /// Location of a full-text match.
  ///
  /// In en, this message translates to:
  /// **'Section {number}'**
  String searchSection(int number);

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// Sync status when signed out.
  ///
  /// In en, this message translates to:
  /// **'Only on this device'**
  String get profileLocalOnly;

  /// No description provided for @profileSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get profileSyncing;

  /// No description provided for @profileOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline – changes will sync later'**
  String get profileOffline;

  /// No description provided for @profileSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed'**
  String get profileSyncFailed;

  /// Sync status before the first sync.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get profileReady;

  /// No description provided for @profileSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced {time}'**
  String profileSynced(String time);

  /// No description provided for @profileSyncGroup.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get profileSyncGroup;

  /// No description provided for @profileSyncFooter.
  ///
  /// In en, this message translates to:
  /// **'Everything works offline too. Changes sync as soon as the server is reachable.'**
  String get profileSyncFooter;

  /// No description provided for @profileSyncFooterSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Connect to your readr server to have your books, progress and highlights on all your devices.'**
  String get profileSyncFooterSignedOut;

  /// No description provided for @profileNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get profileNotConnected;

  /// No description provided for @profileSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get profileSyncNow;

  /// No description provided for @profileConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to server'**
  String get profileConnect;

  /// No description provided for @profileDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get profileDevices;

  /// No description provided for @profileDevicesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage signed-in devices'**
  String get profileDevicesSubtitle;

  /// No description provided for @profileSaveWebPage.
  ///
  /// In en, this message translates to:
  /// **'Save web page'**
  String get profileSaveWebPage;

  /// No description provided for @profileSaveWebPageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add an article from a link'**
  String get profileSaveWebPageSubtitle;

  /// No description provided for @profileChangePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get profileChangePassword;

  /// No description provided for @profileManageUsers.
  ///
  /// In en, this message translates to:
  /// **'Manage users'**
  String get profileManageUsers;

  /// No description provided for @profileManageUsersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Accounts on this server'**
  String get profileManageUsersSubtitle;

  /// No description provided for @profileSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get profileSignOut;

  /// No description provided for @profileSignOutTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get profileSignOutTitle;

  /// No description provided for @profileSignOutMessage.
  ///
  /// In en, this message translates to:
  /// **'Your library stays on this device. Changes will no longer sync.'**
  String get profileSignOutMessage;

  /// No description provided for @profileStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get profileStorage;

  /// No description provided for @profileStorageLocal.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{{local} of 1 title on this device} other{{local} of {total} titles on this device}}'**
  String profileStorageLocal(int total, int local);

  /// No description provided for @profileDownloadAll.
  ///
  /// In en, this message translates to:
  /// **'Keep all titles offline'**
  String get profileDownloadAll;

  /// No description provided for @profileDownloadAllSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Otherwise only saved and opened titles'**
  String get profileDownloadAllSubtitle;

  /// No description provided for @profileThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get profileThisDevice;

  /// No description provided for @profileDeviceId.
  ///
  /// In en, this message translates to:
  /// **'Device ID {id}'**
  String profileDeviceId(String id);

  /// No description provided for @syncSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired. Please sign in again.'**
  String get syncSessionExpired;

  /// No description provided for @syncSessionRevoked.
  ///
  /// In en, this message translates to:
  /// **'This device was signed out. Please sign in again.'**
  String get syncSessionRevoked;

  /// No description provided for @syncSessionInvalid.
  ///
  /// In en, this message translates to:
  /// **'This sign-in is no longer valid. Please sign in again.'**
  String get syncSessionInvalid;

  /// No description provided for @syncUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading ({current}/{total}): {title}'**
  String syncUploading(int current, int total, String title);

  /// Server converts MOBI/AZW3/CBR files.
  ///
  /// In en, this message translates to:
  /// **'Converting: {title}'**
  String syncConverting(String title);

  /// No description provided for @syncDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading: {title}'**
  String syncDownloading(String title);

  /// No description provided for @articleSaved.
  ///
  /// In en, this message translates to:
  /// **'Article saved'**
  String get articleSaved;

  /// No description provided for @articleDuplicate.
  ///
  /// In en, this message translates to:
  /// **'You\'ve already saved this article.'**
  String get articleDuplicate;

  /// No description provided for @errorServerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server.'**
  String get errorServerUnreachable;

  /// No description provided for @errorServerUnreachableCheckAddress.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server. Is the address right?'**
  String get errorServerUnreachableCheckAddress;

  /// No description provided for @errorServer.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on the server ({status}).'**
  String errorServer(int status);

  /// No description provided for @errorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please wait a while and try again.'**
  String get errorRateLimited;

  /// No description provided for @errorSignedOut.
  ///
  /// In en, this message translates to:
  /// **'You\'re not signed in.'**
  String get errorSignedOut;

  /// No description provided for @errorNotReadr.
  ///
  /// In en, this message translates to:
  /// **'There\'s no readr server at this address.'**
  String get errorNotReadr;

  /// No description provided for @errorInvalidServerAddress.
  ///
  /// In en, this message translates to:
  /// **'The server address is invalid.'**
  String get errorInvalidServerAddress;

  /// No description provided for @errorInvalidCredentials.
  ///
  /// In en, this message translates to:
  /// **'Wrong username or password.'**
  String get errorInvalidCredentials;

  /// No description provided for @errorRegistrationClosed.
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t allow new accounts.'**
  String get errorRegistrationClosed;

  /// No description provided for @errorUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'That username is already taken.'**
  String get errorUsernameTaken;

  /// No description provided for @errorBlockedAddress.
  ///
  /// In en, this message translates to:
  /// **'This address is on an internal network and blocked by the server. Save the page with the browser extension instead.'**
  String get errorBlockedAddress;

  /// No description provided for @errorInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'That\'s not a valid web address.'**
  String get errorInvalidUrl;

  /// No description provided for @errorFetchFailed.
  ///
  /// In en, this message translates to:
  /// **'The page couldn\'t be loaded.'**
  String get errorFetchFailed;

  /// No description provided for @errorNoArticle.
  ///
  /// In en, this message translates to:
  /// **'No readable article was found on this page.'**
  String get errorNoArticle;

  /// No description provided for @accountErrorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'The current password is wrong.'**
  String get accountErrorWrongPassword;

  /// No description provided for @accountErrorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Username: 3–32 characters (letters, digits, . _ -). Password: at least 8 characters.'**
  String get accountErrorInvalid;

  /// No description provided for @accountErrorLastAdmin.
  ///
  /// In en, this message translates to:
  /// **'At least one administrator has to remain.'**
  String get accountErrorLastAdmin;

  /// No description provided for @accountErrorDeleteSelf.
  ///
  /// In en, this message translates to:
  /// **'You can\'t delete your own account here.'**
  String get accountErrorDeleteSelf;

  /// No description provided for @accountErrorForbidden.
  ///
  /// In en, this message translates to:
  /// **'You need administrator rights for this.'**
  String get accountErrorForbidden;

  /// No description provided for @accountErrorUserGone.
  ///
  /// In en, this message translates to:
  /// **'This user no longer exists.'**
  String get accountErrorUserGone;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInTitle;

  /// No description provided for @signInRegisterTitle.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get signInRegisterTitle;

  /// No description provided for @signInServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get signInServer;

  /// No description provided for @signInServerHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 192.168.1.10:8787'**
  String get signInServerHint;

  /// No description provided for @signInUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get signInUsername;

  /// No description provided for @signInPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get signInPassword;

  /// No description provided for @signInPasswordHelper.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get signInPasswordHelper;

  /// No description provided for @signInHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get signInHaveAccount;

  /// No description provided for @signInCreateAccount.
  ///
  /// In en, this message translates to:
  /// **'Create a new account'**
  String get signInCreateAccount;

  /// No description provided for @devicesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Device list unavailable (offline?).'**
  String get devicesUnavailable;

  /// Fallback name of a signed-in device.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get devicesUnknown;

  /// No description provided for @devicesCurrent.
  ///
  /// In en, this message translates to:
  /// **'{name} (this device)'**
  String devicesCurrent(String name);

  /// No description provided for @devicesLastActive.
  ///
  /// In en, this message translates to:
  /// **'Last active {time}'**
  String devicesLastActive(String time);

  /// No description provided for @devicesSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out device'**
  String get devicesSignOut;

  /// No description provided for @passwordNewTooShort.
  ///
  /// In en, this message translates to:
  /// **'The new password needs at least 8 characters.'**
  String get passwordNewTooShort;

  /// No description provided for @passwordTooShort.
  ///
  /// In en, this message translates to:
  /// **'The password needs at least 8 characters.'**
  String get passwordTooShort;

  /// No description provided for @passwordMismatch.
  ///
  /// In en, this message translates to:
  /// **'The new passwords don\'t match.'**
  String get passwordMismatch;

  /// No description provided for @passwordChanged.
  ///
  /// In en, this message translates to:
  /// **'Password changed. Your other devices were signed out.'**
  String get passwordChanged;

  /// No description provided for @passwordChangeNote.
  ///
  /// In en, this message translates to:
  /// **'All your other devices will be signed out.'**
  String get passwordChangeNote;

  /// No description provided for @passwordCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get passwordCurrent;

  /// No description provided for @passwordNew.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get passwordNew;

  /// No description provided for @passwordRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat new password'**
  String get passwordRepeat;

  /// No description provided for @usersTitle.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get usersTitle;

  /// No description provided for @usersAdd.
  ///
  /// In en, this message translates to:
  /// **'Add user'**
  String get usersAdd;

  /// Marks the signed-in user in the list.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String usersYou(String name);

  /// No description provided for @usersAdmin.
  ///
  /// In en, this message translates to:
  /// **'Administrator'**
  String get usersAdmin;

  /// No description provided for @usersDeviceCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 device} other{{count} devices}}'**
  String usersDeviceCount(int count);

  /// Last activity of a user.
  ///
  /// In en, this message translates to:
  /// **'active {time}'**
  String usersActive(String time);

  /// No description provided for @usersUsernameHelper.
  ///
  /// In en, this message translates to:
  /// **'3–32 characters: letters, digits, . _ -'**
  String get usersUsernameHelper;

  /// No description provided for @usersDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display name (optional)'**
  String get usersDisplayName;

  /// No description provided for @usersAdminHint.
  ///
  /// In en, this message translates to:
  /// **'Can add, edit and delete users'**
  String get usersAdminHint;

  /// No description provided for @usersAdminHintShort.
  ///
  /// In en, this message translates to:
  /// **'Can manage users'**
  String get usersAdminHintShort;

  /// No description provided for @usersAdminSelf.
  ///
  /// In en, this message translates to:
  /// **'You can\'t change your own rights here'**
  String get usersAdminSelf;

  /// No description provided for @usersCreated.
  ///
  /// In en, this message translates to:
  /// **'“{name}” created'**
  String usersCreated(String name);

  /// No description provided for @usersNewPasswordFor.
  ///
  /// In en, this message translates to:
  /// **'New password for “{name}”'**
  String usersNewPasswordFor(String name);

  /// No description provided for @usersPasswordReset.
  ///
  /// In en, this message translates to:
  /// **'Password changed. All devices of “{name}” were signed out.'**
  String usersPasswordReset(String name);

  /// No description provided for @usersDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”?'**
  String usersDeleteTitle(String name);

  /// No description provided for @usersDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'The account and all its books, highlights, reading progress and files will be permanently deleted from the server. This can\'t be undone.'**
  String get usersDeleteMessage;

  /// No description provided for @usersDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get usersDeleteAction;

  /// No description provided for @usersDeleted.
  ///
  /// In en, this message translates to:
  /// **'“{name}” deleted'**
  String usersDeleted(String name);

  /// When the account was created.
  ///
  /// In en, this message translates to:
  /// **'since {date}'**
  String usersSince(String date);

  /// No description provided for @usersSelfFooter.
  ///
  /// In en, this message translates to:
  /// **'Manage your own account with “Change password” in your profile.'**
  String get usersSelfFooter;

  /// No description provided for @usersResetPassword.
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get usersResetPassword;

  /// No description provided for @usersResetPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Signs out all devices of this account'**
  String get usersResetPasswordHint;

  /// No description provided for @usersDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete user'**
  String get usersDelete;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// Screen reader label of a theme preview.
  ///
  /// In en, this message translates to:
  /// **'{name} theme'**
  String settingsThemeOption(String name);

  /// Screen reader label of the selected theme preview.
  ///
  /// In en, this message translates to:
  /// **'{name} theme, selected'**
  String settingsThemeOptionSelected(String name);

  /// Sample book title in the theme previews.
  ///
  /// In en, this message translates to:
  /// **'The title'**
  String get settingsThemePreviewTitle;

  /// No description provided for @settingsAutoDark.
  ///
  /// In en, this message translates to:
  /// **'Automatic dark mode'**
  String get settingsAutoDark;

  /// No description provided for @settingsAutoDarkHint.
  ///
  /// In en, this message translates to:
  /// **'Follows the system setting'**
  String get settingsAutoDarkHint;

  /// No description provided for @settingsCardColor.
  ///
  /// In en, this message translates to:
  /// **'Feed card color'**
  String get settingsCardColor;

  /// Feed cards use the theme color.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsCardColorTheme;

  /// Feed cards take their color from the cover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get settingsCardColorCover;

  /// No description provided for @settingsReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get settingsReading;

  /// No description provided for @settingsReadingFooter.
  ///
  /// In en, this message translates to:
  /// **'Set the font, size and paper right in the reader with “Aa”.'**
  String get settingsReadingFooter;

  /// No description provided for @settingsPdfReflow.
  ///
  /// In en, this message translates to:
  /// **'Reflow multi-column PDFs'**
  String get settingsPdfReflow;

  /// No description provided for @settingsPdfReflowHint.
  ///
  /// In en, this message translates to:
  /// **'Automatically on narrow screens'**
  String get settingsPdfReflowHint;

  /// No description provided for @settingsReaderMode.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get settingsReaderMode;

  /// Reading mode: turn pages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get settingsReaderModePaged;

  /// Reading mode: continuous scrolling.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get settingsReaderModeScroll;

  /// No description provided for @settingsGoals.
  ///
  /// In en, this message translates to:
  /// **'Goals'**
  String get settingsGoals;

  /// No description provided for @settingsDailyGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily reading goal'**
  String get settingsDailyGoal;

  /// No description provided for @settingsYearlyGoal.
  ///
  /// In en, this message translates to:
  /// **'Titles per year'**
  String get settingsYearlyGoal;

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// Follow the device language.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsHaptics.
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback'**
  String get settingsHaptics;

  /// No description provided for @settingsGallery.
  ///
  /// In en, this message translates to:
  /// **'Design gallery'**
  String get settingsGallery;

  /// No description provided for @settingsGalleryHint.
  ///
  /// In en, this message translates to:
  /// **'Every component in every theme'**
  String get settingsGalleryHint;

  /// No description provided for @settingsLicenses.
  ///
  /// In en, this message translates to:
  /// **'Licenses'**
  String get settingsLicenses;

  /// Package name of the bundled fonts on the licenses page.
  ///
  /// In en, this message translates to:
  /// **'Fonts (SIL Open Font License)'**
  String get settingsFontLicense;

  /// No description provided for @readerErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t open this title'**
  String get readerErrorTitle;

  /// No description provided for @readerErrorGone.
  ///
  /// In en, this message translates to:
  /// **'This book no longer exists.'**
  String get readerErrorGone;

  /// No description provided for @readerErrorNeedsConversion.
  ///
  /// In en, this message translates to:
  /// **'The readr server converts {format} files into a readable format. Connect to your server under Profile → Sync.'**
  String readerErrorNeedsConversion(String format);

  /// No description provided for @readerErrorNoFile.
  ///
  /// In en, this message translates to:
  /// **'There\'s no file for this title.'**
  String get readerErrorNoFile;

  /// No description provided for @readerErrorNotLocal.
  ///
  /// In en, this message translates to:
  /// **'The file isn\'t on this device. Connect to your server under Profile.'**
  String get readerErrorNotLocal;

  /// No description provided for @readerErrorDownload.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Are you online?'**
  String get readerErrorDownload;

  /// No description provided for @readerErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This format can\'t be opened (yet).'**
  String get readerErrorUnsupported;

  /// No description provided for @readerErrorFailed.
  ///
  /// In en, this message translates to:
  /// **'The file couldn\'t be opened.'**
  String get readerErrorFailed;

  /// No description provided for @readerDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get readerDownloading;

  /// No description provided for @readerPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing book…'**
  String get readerPreparing;

  /// No description provided for @readerOtherDevice.
  ///
  /// In en, this message translates to:
  /// **'You were at {percent} on “{device}”'**
  String readerOtherDevice(String percent, String device);

  /// Jumps to the position from another device.
  ///
  /// In en, this message translates to:
  /// **'Go there'**
  String get readerJump;

  /// No description provided for @readerContents.
  ///
  /// In en, this message translates to:
  /// **'Contents & bookmarks'**
  String get readerContents;

  /// No description provided for @readerAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get readerAppearance;

  /// No description provided for @readerBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark'**
  String get readerBookmark;

  /// No description provided for @readerBookmarkAdd.
  ///
  /// In en, this message translates to:
  /// **'Add bookmark'**
  String get readerBookmarkAdd;

  /// No description provided for @readerBookmarkRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get readerBookmarkRemove;

  /// Bookmark title: chapter and page.
  ///
  /// In en, this message translates to:
  /// **'{section} · p. {page}'**
  String readerBookmarkAt(String section, int page);

  /// No description provided for @readerFinished.
  ///
  /// In en, this message translates to:
  /// **'Done! “{title}” is now marked as finished.'**
  String readerFinished(String title);

  /// No description provided for @readerHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight'**
  String get readerHighlight;

  /// No description provided for @readerCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get readerCopy;

  /// No description provided for @readerAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add note'**
  String get readerAddNote;

  /// No description provided for @readerSearch.
  ///
  /// In en, this message translates to:
  /// **'Search in this book'**
  String get readerSearch;

  /// No description provided for @readerSearchNone.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get readerSearchNone;

  /// Position in the list of search matches.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String readerSearchCount(int current, int total);

  /// No description provided for @readerSearchPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous match'**
  String get readerSearchPrevious;

  /// No description provided for @readerSearchNext.
  ///
  /// In en, this message translates to:
  /// **'Next match'**
  String get readerSearchNext;

  /// No description provided for @readerSearchClose.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get readerSearchClose;

  /// No description provided for @readerMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get readerMoreActions;

  /// No description provided for @readerReflowedNotice.
  ///
  /// In en, this message translates to:
  /// **'Multi-column PDF opened as reflowed text'**
  String get readerReflowedNotice;

  /// Switches back to the original PDF layout.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get readerOriginal;

  /// No description provided for @readerOriginalLayout.
  ///
  /// In en, this message translates to:
  /// **'Original layout'**
  String get readerOriginalLayout;

  /// No description provided for @readerAnnotate.
  ///
  /// In en, this message translates to:
  /// **'Highlight & draw'**
  String get readerAnnotate;

  /// Shows a PDF as flowing text.
  ///
  /// In en, this message translates to:
  /// **'Reflow text'**
  String get readerReflow;

  /// No description provided for @readerNoTextLayer.
  ///
  /// In en, this message translates to:
  /// **'This PDF has no text yet. Reflow works after text recognition (OCR).'**
  String get readerNoTextLayer;

  /// No description provided for @readerPaper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get readerPaper;

  /// Marker in reflowed PDFs that opens the original page.
  ///
  /// In en, this message translates to:
  /// **'Page {page} · Original'**
  String readerPageMarker(int page);

  /// No description provided for @readerDirectionRtl.
  ///
  /// In en, this message translates to:
  /// **'Reading direction: right to left'**
  String get readerDirectionRtl;

  /// No description provided for @readerDirectionLtr.
  ///
  /// In en, this message translates to:
  /// **'Reading direction: left to right'**
  String get readerDirectionLtr;

  /// No description provided for @readerTocContents.
  ///
  /// In en, this message translates to:
  /// **'Contents'**
  String get readerTocContents;

  /// No description provided for @readerTocBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks ({count})'**
  String readerTocBookmarks(int count);

  /// No description provided for @readerTocEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No table of contents'**
  String get readerTocEmptyTitle;

  /// No description provided for @readerTocEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'This document doesn\'t include one.'**
  String get readerTocEmptyMessage;

  /// No description provided for @readerBookmarksEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks yet'**
  String get readerBookmarksEmptyTitle;

  /// No description provided for @readerBookmarksEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap the bookmark icon at the top to save a page.'**
  String get readerBookmarksEmptyMessage;

  /// No description provided for @readerFont.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get readerFont;

  /// Reading font option: the theme's UI font.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get readerFontTheme;

  /// No description provided for @readerFontSize.
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get readerFontSize;

  /// No description provided for @readerLineHeight.
  ///
  /// In en, this message translates to:
  /// **'Line spacing'**
  String get readerLineHeight;

  /// No description provided for @readerMargins.
  ///
  /// In en, this message translates to:
  /// **'Margins'**
  String get readerMargins;

  /// No description provided for @readerJustify.
  ///
  /// In en, this message translates to:
  /// **'Justify text'**
  String get readerJustify;

  /// Section title for the page-turn animation.
  ///
  /// In en, this message translates to:
  /// **'Page turn'**
  String get readerPageTurn;

  /// No description provided for @readerPageTurnSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get readerPageTurnSlide;

  /// No description provided for @readerPageTurnDepth.
  ///
  /// In en, this message translates to:
  /// **'Stack'**
  String get readerPageTurnDepth;

  /// No description provided for @readerPageTurnFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get readerPageTurnFade;

  /// No description provided for @readerPaperTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme paper'**
  String get readerPaperTheme;

  /// No description provided for @readerPaperWhite.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get readerPaperWhite;

  /// No description provided for @readerPaperSepia.
  ///
  /// In en, this message translates to:
  /// **'Sepia'**
  String get readerPaperSepia;

  /// No description provided for @readerPaperGray.
  ///
  /// In en, this message translates to:
  /// **'Gray'**
  String get readerPaperGray;

  /// No description provided for @readerPaperNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get readerPaperNight;

  /// No description provided for @annotPen.
  ///
  /// In en, this message translates to:
  /// **'Pen'**
  String get annotPen;

  /// No description provided for @annotMarker.
  ///
  /// In en, this message translates to:
  /// **'Highlighter'**
  String get annotMarker;

  /// No description provided for @annotTextbox.
  ///
  /// In en, this message translates to:
  /// **'Text box'**
  String get annotTextbox;

  /// No description provided for @annotEraser.
  ///
  /// In en, this message translates to:
  /// **'Eraser'**
  String get annotEraser;

  /// No description provided for @annotColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get annotColor;

  /// No description provided for @annotChangeColor.
  ///
  /// In en, this message translates to:
  /// **'Change color'**
  String get annotChangeColor;

  /// No description provided for @annotUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get annotUndo;

  /// No description provided for @annotRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get annotRedo;

  /// No description provided for @annotTextHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text'**
  String get annotTextHint;

  /// No description provided for @annotCopyText.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get annotCopyText;

  /// No description provided for @annotEditNote.
  ///
  /// In en, this message translates to:
  /// **'Edit note'**
  String get annotEditNote;

  /// No description provided for @annotDeleteHighlight.
  ///
  /// In en, this message translates to:
  /// **'Delete highlight'**
  String get annotDeleteHighlight;

  /// Button under the library search field that opens the server full-text search.
  ///
  /// In en, this message translates to:
  /// **'Search the full text for “{query}”'**
  String librarySearchFullText(String query);

  /// No description provided for @statsInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Titles in library'**
  String get statsInLibrary;

  /// No description provided for @statsReadingNow.
  ///
  /// In en, this message translates to:
  /// **'Reading now'**
  String get statsReadingNow;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersion;

  /// No description provided for @settingsVersionDev.
  ///
  /// In en, this message translates to:
  /// **'Development build'**
  String get settingsVersionDev;

  /// No description provided for @settingsServerVersion.
  ///
  /// In en, this message translates to:
  /// **'Server version'**
  String get settingsServerVersion;

  /// No description provided for @settingsOnlineCovers.
  ///
  /// In en, this message translates to:
  /// **'Find missing covers online'**
  String get settingsOnlineCovers;

  /// No description provided for @settingsOnlineCoversHint.
  ///
  /// In en, this message translates to:
  /// **'Asks Open Library for books that come without a cover. Sends their title, author and ISBN.'**
  String get settingsOnlineCoversHint;

  /// No description provided for @bookFindCover.
  ///
  /// In en, this message translates to:
  /// **'Find cover'**
  String get bookFindCover;

  /// No description provided for @bookFindCoverHint.
  ///
  /// In en, this message translates to:
  /// **'On Open Library'**
  String get bookFindCoverHint;

  /// No description provided for @bookCoverFound.
  ///
  /// In en, this message translates to:
  /// **'Cover added'**
  String get bookCoverFound;

  /// No description provided for @bookCoverNotFound.
  ///
  /// In en, this message translates to:
  /// **'No cover found'**
  String get bookCoverNotFound;

  /// No description provided for @usersRegistrationOpen.
  ///
  /// In en, this message translates to:
  /// **'Open registration'**
  String get usersRegistrationOpen;

  /// No description provided for @usersRegistrationOpenHint.
  ///
  /// In en, this message translates to:
  /// **'Anyone who can reach this server can create an account.'**
  String get usersRegistrationOpenHint;

  /// No description provided for @usersRegistrationClosedHint.
  ///
  /// In en, this message translates to:
  /// **'Only administrators create new accounts.'**
  String get usersRegistrationClosedHint;

  /// No description provided for @signInOtherServer.
  ///
  /// In en, this message translates to:
  /// **'Other server'**
  String get signInOtherServer;

  /// No description provided for @loginWebHint.
  ///
  /// In en, this message translates to:
  /// **'Sign in to read your library in the browser.'**
  String get loginWebHint;

  /// No description provided for @addFiles.
  ///
  /// In en, this message translates to:
  /// **'Import files'**
  String get addFiles;

  /// No description provided for @addFilesHint.
  ///
  /// In en, this message translates to:
  /// **'Books, PDFs, comics and documents from this device'**
  String get addFilesHint;

  /// No description provided for @addLink.
  ///
  /// In en, this message translates to:
  /// **'Paste a link'**
  String get addLink;

  /// No description provided for @addLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Save a web page as an article'**
  String get addLinkHint;

  /// No description provided for @addLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Save web page'**
  String get addLinkTitle;

  /// No description provided for @addLinkNeedsServer.
  ///
  /// In en, this message translates to:
  /// **'Saving web pages needs a server: it fetches the page.'**
  String get addLinkNeedsServer;

  /// No description provided for @addLinkSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving the page…'**
  String get addLinkSaving;

  /// No description provided for @shareNoLink.
  ///
  /// In en, this message translates to:
  /// **'There\'s no link in what was shared.'**
  String get shareNoLink;

  /// No description provided for @shareConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Save this page to readr?'**
  String get shareConfirmTitle;

  /// No description provided for @shareConfirmSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get shareConfirmSave;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
