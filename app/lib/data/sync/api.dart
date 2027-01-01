import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Error answered by the readr server (`{ error, message }`) or a transport
/// failure ([offline] = the server could not be reached at all). [message]
/// is English detail; the UI words errors by [code].
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, {this.offline = false});

  final int status;
  final String code;
  final String message;
  final bool offline;

  bool get unauthorized => status == 401;

  @override
  String toString() => 'ApiException($status $code: $message)';
}

class AuthResult {
  AuthResult(this.token, this.user, this.sessionId);

  final String token;
  final Map<String, Object?> user;
  final String? sessionId;
}

/// An account as the admin API reports it.
class ServerUser {
  ServerUser.fromJson(Map<String, Object?> j)
    : id = j['id']! as String,
      username = j['username']! as String,
      displayName = j['displayName'] as String? ?? j['username']! as String,
      isAdmin = j['isAdmin'] == true,
      createdAt = (j['createdAt'] as num?)?.toInt(),
      lastSeenAt = (j['lastSeenAt'] as num?)?.toInt(),
      sessionCount = (j['sessionCount'] as num?)?.toInt() ?? 0,
      storageBytes = (j['storageBytes'] as num?)?.toInt() ?? 0;

  final String id;
  final String username;
  final String displayName;
  final bool isAdmin;
  final int? createdAt;
  final int? lastSeenAt;
  final int sessionCount;
  final int storageBytes;
}

class SearchHit {
  SearchHit({required this.bookId, this.page, this.section, required this.snippet, required this.rank});

  final String bookId;
  final int? page;
  final int? section;

  /// Matches are wrapped in `[[` and `]]`.
  final String snippet;

  /// bm25: lower is better.
  final double rank;
}

/// Thin typed client for the readr HTTP API (docs/SYNC.md §7).
class ReadrApi {
  ReadrApi(String server, {this.token, http.Client? client})
    : base = normalizeServer(server),
      _http = client ?? http.Client();

  final String base;
  final String? token;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);

  /// Accepts `host:port`, with or without scheme and trailing slash. Without a scheme, a
  /// host in the home network gets http (it rarely has a certificate) and any other host
  /// https, so a password never crosses the internet unencrypted because a scheme was left
  /// out. The extension applies the same rule.
  static String normalizeServer(String input) {
    var s = input.trim();
    if (!s.startsWith('http://') && !s.startsWith('https://')) s = '${_looksLocal(s) ? 'http' : 'https'}://$s';
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  // localhost, LAN suffixes, IPv6 literals and private or Tailscale (100.64/10) IPv4.
  static bool _looksLocal(String hostAndRest) {
    if (hostAndRest.startsWith('[')) return true;
    final host = hostAndRest.split(RegExp('[/:?#]')).first.toLowerCase();
    if (host == 'localhost' || RegExp(r'\.(local|lan|home|internal|home\.arpa)$').hasMatch(host)) return true;
    final octets = host.split('.').map(int.tryParse).toList();
    if (octets.length != 4 || octets.any((o) => o == null || o < 0 || o > 255)) return false;
    final [a!, b!, _, _] = octets;
    return a == 10 ||
        a == 127 ||
        (a == 192 && b == 168) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 100 && b >= 64 && b <= 127);
  }

  Uri _uri(String path, [Map<String, String>? query]) => Uri.parse('$base/api$path').replace(queryParameters: query);

  Map<String, String> get _auth => {if (token != null) 'Authorization': 'Bearer $token'};

  Future<Map<String, Object?>> _json(Future<http.Response> request) async {
    final http.Response res;
    try {
      res = await request.timeout(_timeout);
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The server is not responding', offline: true);
    } on http.ClientException catch (e) {
      throw ApiException(0, 'offline', e.message, offline: true);
    } on Exception catch (e) {
      // SocketException etc. (dart:io types are not visible on the web).
      throw ApiException(0, 'offline', '$e', offline: true);
    }
    Map<String, Object?> body = const {};
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, Object?>) body = decoded;
      } on FormatException {
        // Not JSON (e.g. a proxy error page); handled by the status check.
      }
    }
    if (res.statusCode >= 400) {
      throw ApiException(
        res.statusCode,
        body['error'] as String? ?? 'http_${res.statusCode}',
        body['message'] as String? ?? 'Server error ${res.statusCode}',
      );
    }
    return body;
  }

  Future<Map<String, Object?>> _post(String path, Object body) =>
      _json(_http.post(_uri(path), headers: {..._auth, 'Content-Type': 'application/json'}, body: jsonEncode(body)));

  Future<Map<String, Object?>> _patch(String path, Object body) =>
      _json(_http.patch(_uri(path), headers: {..._auth, 'Content-Type': 'application/json'}, body: jsonEncode(body)));

  Future<Map<String, Object?>> health() => _json(_http.get(_uri('/health')));

  Future<Map<String, Object?>> me() async =>
      ((await _json(_http.get(_uri('/auth/me'), headers: _auth)))['user'] as Map? ?? const {}).cast();

  /// Signs out every other device of this account on success.
  Future<void> changePassword(String current, String next) =>
      _post('/auth/password', {'currentPassword': current, 'newPassword': next});

  Future<List<ServerUser>> adminUsers() async {
    final r = await _json(_http.get(_uri('/admin/users'), headers: _auth));
    return [for (final u in (r['users'] as List? ?? const [])) ServerUser.fromJson((u as Map).cast())];
  }

  Future<ServerUser> adminCreateUser({
    required String username,
    required String password,
    String? displayName,
    bool isAdmin = false,
  }) async {
    final r = await _post('/admin/users', {
      'username': username,
      'password': password,
      'displayName': ?displayName,
      'isAdmin': isAdmin,
    });
    return ServerUser.fromJson((r['user'] as Map).cast());
  }

  /// A new [password] signs the user out everywhere.
  Future<ServerUser> adminUpdateUser(String id, {String? displayName, bool? isAdmin, String? password}) async {
    final r = await _patch('/admin/users/$id', {
      'displayName': ?displayName,
      'isAdmin': ?isAdmin,
      'password': ?password,
    });
    return ServerUser.fromJson((r['user'] as Map).cast());
  }

  Future<void> adminDeleteUser(String id) => _json(_http.delete(_uri('/admin/users/$id'), headers: _auth));

  /// Whether anyone may create an account on this server.
  Future<bool> adminRegistrationOpen() async =>
      (await _json(_http.get(_uri('/admin/settings'), headers: _auth)))['registrationOpen'] == true;

  Future<bool> adminSetRegistrationOpen(bool open) async =>
      (await _patch('/admin/settings', {'registrationOpen': open}))['registrationOpen'] == true;

  Future<AuthResult> login(String username, String password, String deviceName) async {
    final r = await _post('/auth/login', {'username': username, 'password': password, 'deviceName': deviceName});
    return AuthResult(r['token']! as String, (r['user']! as Map).cast(), r['sessionId'] as String?);
  }

  Future<AuthResult> register(String username, String password, String deviceName) async {
    final r = await _post('/auth/register', {'username': username, 'password': password, 'deviceName': deviceName});
    return AuthResult(r['token']! as String, (r['user']! as Map).cast(), r['sessionId'] as String?);
  }

  Future<List<Map<String, Object?>>> sessions() async {
    final r = await _json(_http.get(_uri('/auth/sessions'), headers: _auth));
    return [for (final s in r['sessions']! as List) (s as Map).cast<String, Object?>()];
  }

  Future<void> revokeSession(String id) => _json(_http.delete(_uri('/auth/sessions/$id'), headers: _auth));

  Future<Map<String, Object?>> sync(Map<String, Object?> body) => _post('/sync', body);

  Future<List<String>> missingFiles(List<String> hashes) async {
    final r = await _post('/files/check', {'hashes': hashes});
    return [for (final h in r['missing']! as List) h as String];
  }

  /// Streams a file to the server (content addressed, idempotent).
  Future<void> putFile(
    String hash,
    Stream<List<int>> data,
    int size, {
    String? mime,
    String? fileName,
    void Function(int sent)? onProgress,
  }) async {
    final req = http.StreamedRequest('PUT', _uri('/files/$hash'))
      ..contentLength = size
      ..headers.addAll({
        ..._auth,
        'Content-Type': 'application/octet-stream',
        'X-Content-Type': ?mime,
        if (fileName != null) 'X-File-Name': Uri.encodeComponent(fileName),
      });
    var sent = 0;
    unawaited(
      data
          .map((chunk) {
            sent += chunk.length;
            onProgress?.call(sent);
            return chunk;
          })
          .pipe(req.sink),
    );
    await _json(_http.send(req).then(http.Response.fromStream));
  }

  /// Downloads a file as a stream plus its length (if the server sent one).
  Future<(Stream<List<int>>, int?)> getFile(String hash) async {
    final req = http.Request('GET', _uri('/files/$hash'))..headers.addAll(_auth);
    final http.StreamedResponse res;
    try {
      res = await _http.send(req).timeout(_timeout);
    } on Exception catch (e) {
      throw ApiException(0, 'offline', '$e', offline: true);
    }
    if (res.statusCode != 200) {
      await res.stream.drain<void>();
      throw ApiException(res.statusCode, 'download_failed', 'Download failed (${res.statusCode})');
    }
    return (res.stream, res.contentLength);
  }

  Future<Map<String, Object?>> convert(String hash, String fileName) =>
      _post('/convert', {'hash': hash, 'fileName': fileName});

  Future<Map<String, Object?>> requestOcr(String hash, {bool force = false}) =>
      _post('/ocr', {'hash': hash, 'force': force});

  Future<Map<String, Object?>> saveArticle(String url) => _post('/articles', {'url': url});

  Future<List<SearchHit>> search(String query, {int limit = 50}) async {
    final r = await _json(_http.get(_uri('/search', {'q': query, 'limit': '$limit'}), headers: _auth));
    return [
      for (final h in r['results']! as List)
        () {
          final m = (h as Map).cast<String, Object?>();
          return SearchHit(
            bookId: m['bookId']! as String,
            page: (m['page'] as num?)?.toInt(),
            section: (m['section'] as num?)?.toInt(),
            snippet: m['snippet'] as String? ?? '',
            rank: (m['rank'] as num?)?.toDouble() ?? 0,
          );
        }(),
    ];
  }

  void close() => _http.close();
}
