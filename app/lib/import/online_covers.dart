import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../app/providers.dart';
import '../app/repositories.dart';
import '../app/services.dart';
import '../data/models/models.dart';
import 'importer.dart';

/// Looks up book covers on Open Library (openlibrary.org). Only the title,
/// the author and the ISBN leave the device. Both endpoints answer browsers
/// too (CORS), so the web app asks them directly.
class OpenLibraryCovers {
  OpenLibraryCovers({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  static const _timeout = Duration(seconds: 15);

  // Browsers refuse to set a User-Agent; elsewhere a generic one identifies
  // the client without saying anything about the user.
  static const _headers = kIsWeb ? <String, String>{} : {'User-Agent': 'readr'};

  /// JPEG bytes of the cover of the best match, or null.
  Future<Uint8List?> find({String? title, String? author, String? isbn}) async {
    final id = await _coverId(title: title, author: author, isbn: isbn);
    if (id == null) return null;
    final r = await _http
        .get(Uri.https('covers.openlibrary.org', '/b/id/$id-L.jpg'), headers: _headers)
        .timeout(_timeout);
    // A missing cover comes back as a tiny placeholder.
    if (r.statusCode != 200 || r.bodyBytes.length < 2000) return null;
    return r.bodyBytes;
  }

  Future<int?> _coverId({String? title, String? author, String? isbn}) async {
    if (isbn != null) {
      final id = await _search({'isbn': isbn});
      if (id != null) return id;
    }
    // A title alone matches too many books.
    if (title == null || author == null) return null;
    return _search({'title': title, 'author': author}, title: title);
  }

  Future<int?> _search(Map<String, String> query, {String? title}) async {
    final uri = Uri.https('openlibrary.org', '/search.json', {...query, 'limit': '5', 'fields': 'cover_i,title'});
    final r = await _http.get(uri, headers: _headers).timeout(_timeout);
    if (r.statusCode != 200) return null;
    final docs = (jsonDecode(r.body) as Map)['docs'];
    if (docs is! List) return null;
    for (final d in docs.whereType<Map<String, dynamic>>()) {
      final id = d['cover_i'];
      if (id is! int) continue;
      if (title != null && !sameTitle(title, d['title'] as String? ?? '')) continue;
      return id;
    }
    return null;
  }

  void close() => _http.close();
}

/// Whether two titles name the same book: equal once case, punctuation and a
/// subtitle are ignored ("Dune: Der Wüstenplanet" is "Dune").
bool sameTitle(String a, String b) {
  String norm(String s) =>
      s.split(RegExp(r'[:–—(]')).first.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
  final x = norm(a), y = norm(b);
  return x.isNotEmpty && y.isNotEmpty && (x.startsWith(y) || y.startsWith(x));
}

/// Gives books without a cover one from Open Library while the setting is
/// on. Each book is asked for once; a manual search asks again.
class CoverFiller {
  CoverFiller(this.s, this.library, {OpenLibraryCovers? source}) : _source = source ?? OpenLibraryCovers();

  final AppServices s;
  final LibraryRepo library;
  final OpenLibraryCovers _source;

  static const _triedKey = 'covers.tried';
  bool _running = false;

  /// Formats whose books have real metadata; PDFs and comics use a page.
  static bool eligible(Book b) =>
      b.coverHash == null &&
      (b.format == BookFormat.epub || b.format == BookFormat.mobi || b.format == BookFormat.azw3) &&
      (b.isbn != null || (b.author != null && b.title.trim().isNotEmpty));

  Set<String> get _tried => {...((jsonDecode(s.db.kvGet(_triedKey) ?? '[]') as List).cast<String>())};

  void _markTried(String id) {
    final tried = _tried..add(id);
    s.db.kvSet(_triedKey, jsonEncode(tried.toList()));
  }

  /// Looks up every eligible book that was not asked for yet, one at a time.
  Future<void> fillMissing(List<Book> books) async {
    if (_running) return;
    _running = true;
    try {
      final tried = _tried;
      for (final b in books) {
        if (!eligible(b) || tried.contains(b.id)) continue;
        await find(b);
      }
    } finally {
      _running = false;
    }
  }

  /// Looks up a cover for [book] and stores it; true when one was found.
  Future<bool> find(Book book) async {
    try {
      final jpeg = await _source.find(title: book.title, author: book.author, isbn: book.isbn);
      _markTried(book.id);
      if (jpeg == null) return false;
      final small = await compute(shrinkCover, jpeg);
      if (small == null) return false;
      library.update(book.id, {'coverHash': await s.blobs.putBytes(small)});
      return true;
    } on Object catch (e) {
      // Offline or Open Library is down: try again another time.
      debugPrint('Cover lookup for ${book.id} failed: $e');
      return false;
    }
  }
}

final coverFillerProvider = Provider<CoverFiller>(
  (ref) => CoverFiller(ref.watch(servicesProvider), ref.watch(libraryRepoProvider)),
);
