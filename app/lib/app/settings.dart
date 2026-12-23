import 'package:flutter/widgets.dart';

enum ReaderMode { paged, scroll }

/// Reading surface. `theme` uses the active theme's paper colours.
enum PaperMode { theme, white, sepia, gray, night }

enum PageTurn { slide, depth, fade }

enum CardColorMode { theme, cover }

/// User preferences stored locally (not synced: they are per device).
@immutable
class AppSettings {
  const AppSettings({
    this.themeId = 'blush',
    this.autoDark = false,
    this.darkThemeId = 'nocturne',
    this.cardColor = CardColorMode.theme,
    this.readerFont = 'Literata',
    this.fontSize = 19,
    this.lineHeight = 1.55,
    this.margin = 1,
    this.justify = true,
    this.readerMode = ReaderMode.paged,
    this.paper = PaperMode.theme,
    this.pageTurn = PageTurn.depth,
    this.pdfAutoReflow = true,
    this.dailyGoalMinutes = 20,
    this.yearlyGoalBooks = 12,
    this.haptics = true,
    this.downloadAll = true,
    this.onlineCovers = false,
    this.language = system,
  });

  factory AppSettings.fromJson(Map<String, Object?> j) {
    const d = AppSettings();
    T e<T extends Enum>(List<T> values, Object? v, T fallback) =>
        values.where((x) => x.name == v).firstOrNull ?? fallback;
    double n(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    return AppSettings(
      themeId: j['themeId'] as String? ?? d.themeId,
      autoDark: j['autoDark'] as bool? ?? d.autoDark,
      darkThemeId: j['darkThemeId'] as String? ?? d.darkThemeId,
      cardColor: e(CardColorMode.values, j['cardColor'], d.cardColor),
      readerFont: j['readerFont'] as String? ?? d.readerFont,
      fontSize: n(j['fontSize'], d.fontSize),
      lineHeight: n(j['lineHeight'], d.lineHeight),
      margin: n(j['margin'], d.margin),
      justify: j['justify'] as bool? ?? d.justify,
      readerMode: e(ReaderMode.values, j['readerMode'], d.readerMode),
      paper: e(PaperMode.values, j['paper'], d.paper),
      pageTurn: e(PageTurn.values, j['pageTurn'], d.pageTurn),
      pdfAutoReflow: j['pdfAutoReflow'] as bool? ?? d.pdfAutoReflow,
      dailyGoalMinutes: (j['dailyGoalMinutes'] as num?)?.toInt() ?? d.dailyGoalMinutes,
      yearlyGoalBooks: (j['yearlyGoalBooks'] as num?)?.toInt() ?? d.yearlyGoalBooks,
      haptics: j['haptics'] as bool? ?? d.haptics,
      downloadAll: j['downloadAll'] as bool? ?? d.downloadAll,
      onlineCovers: j['onlineCovers'] as bool? ?? d.onlineCovers,
      language: j['language'] as String? ?? d.language,
    );
  }

  final String themeId;

  /// Switch to [darkThemeId] while the system is in dark mode.
  final bool autoDark;
  final String darkThemeId;
  final CardColorMode cardColor;

  /// `theme` = the theme's UI font, otherwise a bundled reading font family.
  final String readerFont;
  final double fontSize;
  final double lineHeight;

  /// Page margin multiplier (0.5 – 2).
  final double margin;
  final bool justify;
  final ReaderMode readerMode;
  final PaperMode paper;
  final PageTurn pageTurn;

  /// Open multi-column PDFs in reflow mode on narrow screens automatically.
  final bool pdfAutoReflow;
  final int dailyGoalMinutes;
  final int yearlyGoalBooks;
  final bool haptics;

  /// Download every synced book automatically (otherwise only pinned ones
  /// and books when they are opened). Covers are always downloaded.
  final bool downloadAll;

  /// Look up covers on Open Library for books that bring none. Off by
  /// default: it sends titles and authors to a third party.
  final bool onlineCovers;

  /// UI language code, or [system] to follow the device.
  final String language;

  static const system = 'system';

  /// Explicit app locale; null follows the device languages.
  Locale? get locale => language == system ? null : Locale(language);

  Map<String, Object?> toJson() => {
    'themeId': themeId,
    'autoDark': autoDark,
    'darkThemeId': darkThemeId,
    'cardColor': cardColor.name,
    'readerFont': readerFont,
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'margin': margin,
    'justify': justify,
    'readerMode': readerMode.name,
    'paper': paper.name,
    'pageTurn': pageTurn.name,
    'pdfAutoReflow': pdfAutoReflow,
    'dailyGoalMinutes': dailyGoalMinutes,
    'yearlyGoalBooks': yearlyGoalBooks,
    'haptics': haptics,
    'downloadAll': downloadAll,
    'onlineCovers': onlineCovers,
    'language': language,
  };

  AppSettings copyWith({
    String? themeId,
    bool? autoDark,
    String? darkThemeId,
    CardColorMode? cardColor,
    String? readerFont,
    double? fontSize,
    double? lineHeight,
    double? margin,
    bool? justify,
    ReaderMode? readerMode,
    PaperMode? paper,
    PageTurn? pageTurn,
    bool? pdfAutoReflow,
    int? dailyGoalMinutes,
    int? yearlyGoalBooks,
    bool? haptics,
    bool? downloadAll,
    bool? onlineCovers,
    String? language,
  }) => AppSettings(
    themeId: themeId ?? this.themeId,
    autoDark: autoDark ?? this.autoDark,
    darkThemeId: darkThemeId ?? this.darkThemeId,
    cardColor: cardColor ?? this.cardColor,
    readerFont: readerFont ?? this.readerFont,
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    margin: margin ?? this.margin,
    justify: justify ?? this.justify,
    readerMode: readerMode ?? this.readerMode,
    paper: paper ?? this.paper,
    pageTurn: pageTurn ?? this.pageTurn,
    pdfAutoReflow: pdfAutoReflow ?? this.pdfAutoReflow,
    dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
    yearlyGoalBooks: yearlyGoalBooks ?? this.yearlyGoalBooks,
    haptics: haptics ?? this.haptics,
    downloadAll: downloadAll ?? this.downloadAll,
    onlineCovers: onlineCovers ?? this.onlineCovers,
    language: language ?? this.language,
  );
}
