import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../data/sync/api.dart';
import '../data/sync/record_store.dart';
import 'providers.dart';
import 'services.dart';

/// Server login of this device; device-local, never synced.
class SyncAccount {
  const SyncAccount({
    required this.server,
    required this.token,
    required this.username,
    this.sessionId,
    this.isAdmin = false,
  });

  factory SyncAccount.fromJson(Map<String, Object?> j) => SyncAccount(
    server: j['server']! as String,
    token: j['token']! as String,
    username: j['username']! as String,
    sessionId: j['sessionId'] as String?,
    isAdmin: j['isAdmin'] == true,
  );

  final String server;
  final String token;
  final String username;
  final String? sessionId;

  /// Mirrors the server's flag; only decides whether user management is offered.
  final bool isAdmin;

  SyncAccount copyWith({bool? isAdmin}) => SyncAccount(
    server: server,
    token: token,
    username: username,
    sessionId: sessionId,
    isAdmin: isAdmin ?? this.isAdmin,
  );

  Map<String, Object?> toJson() => {
    'server': server,
    'token': token,
    'username': username,
    'sessionId': sessionId,
    'isAdmin': isAdmin,
  };
}

enum SyncPhase { signedOut, idle, syncing, offline, error }

/// Why this device was signed out by the server.
enum SignOutReason { sessionExpired, sessionRevoked, sessionInvalid }

enum TransferKind { upload, convert, download }

/// A running upload, conversion or download; the UI words it.
class SyncTransfer {
  const SyncTransfer(this.kind, this.title, {this.index = 0, this.total = 0});

  final TransferKind kind;
  final String title;

  /// Position in the current batch (uploads only).
  final int index;
  final int total;
}

class SyncStatus {
  const SyncStatus({
    required this.phase,
    this.account,
    this.lastSync,
    this.error,
    this.signOutReason,
    this.transfer,
    this.converters = const {},
  });

  final SyncPhase phase;
  final SyncAccount? account;
  final int? lastSync;

  /// Cause of the last failed run ([ApiException] or any other error).
  final Object? error;
  final SignOutReason? signOutReason;
  final SyncTransfer? transfer;
  final Map<String, bool> converters;

  bool get signedIn => account != null;

  SyncStatus copyWith({
    SyncPhase? phase,
    SyncAccount? account,
    int? lastSync,
    Object? error,
    bool clearError = false,
    SyncTransfer? transfer,
    bool clearTransfer = false,
    Map<String, bool>? converters,
  }) => SyncStatus(
    phase: phase ?? this.phase,
    account: account ?? this.account,
    lastSync: lastSync ?? this.lastSync,
    error: clearError ? null : error ?? this.error,
    signOutReason: signOutReason,
    transfer: clearTransfer ? null : transfer ?? this.transfer,
    converters: converters ?? this.converters,
  );
}

final syncProvider = NotifierProvider<SyncEngine, SyncStatus>(SyncEngine.new);

/// What the signed-in server says about itself (`/api/health`): release,
/// whether registration is open. Null when signed out or unreachable.
final serverInfoProvider = FutureProvider<Map<String, Object?>?>((ref) async {
  final server = ref.watch(syncProvider.select((s) => s.account?.server));
  if (server == null) return null;
  final api = ReadrApi(server);
  try {
    return await api.health();
  } on ApiException {
    return null;
  } finally {
    api.close();
  }
});

/// Offline-first sync loop (docs/SYNC.md §8): upload missing files, push
/// pending field changes, pull everything newer than the cursor, download
/// files that should be available offline.
class SyncEngine extends Notifier<SyncStatus> {
  static const _accountKey = 'sync.account';
  static const _lastLoginKey = 'sync.lastLogin';
  static const _cursorKey = 'sync.cursor';
  static const _uploadedKey = 'sync.uploaded';
  static const _pinsKey = 'sync.pins';

  late AppServices _s;
  ReadrApi? _api;
  Timer? _debounce;
  Timer? _periodic;
  StreamSubscription<void>? _localSub;
  AppLifecycleListener? _lifecycle;
  bool _running = false;
  bool _again = false;
  final _noConvert = <String>{};
  final _downloads = <String, Future<bool>>{};

  @override
  SyncStatus build() {
    _s = ref.watch(servicesProvider);
    ref.onDispose(_disarm);
    final raw = _s.db.kvGet(_accountKey);
    if (raw == null) return const SyncStatus(phase: SyncPhase.signedOut);
    final account = SyncAccount.fromJson((jsonDecode(raw) as Map).cast());
    _api = ReadrApi(account.server, token: account.token);
    // Start after build so state is initialised.
    unawaited(
      Future.microtask(() {
        _arm();
        unawaited(syncNow());
      }),
    );
    return SyncStatus(phase: SyncPhase.idle, account: account, lastSync: int.tryParse(_s.db.kvGet('sync.last') ?? ''));
  }

  void _arm() {
    _disarm();
    _localSub = _s.records.localWrites.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 5), syncNow);
    });
    _periodic = Timer.periodic(const Duration(minutes: 2), (_) => syncNow());
    _lifecycle = AppLifecycleListener(onResume: syncNow);
  }

  void _disarm() {
    _debounce?.cancel();
    _periodic?.cancel();
    unawaited(_localSub?.cancel());
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  // ------------------------------------------------------------- account

  /// Logs in (or registers the first account) and starts syncing. Throws
  /// [ApiException] on failure; the UI words it by its code.
  Future<void> signIn(String server, String username, String password, {bool register = false}) async {
    final api = ReadrApi(server);
    final health = await api.health();
    if (health['name'] != 'readr') {
      throw ApiException(0, 'not_readr', 'No readr server at this address');
    }
    final auth = register
        ? await api.register(username, password, _s.deviceName)
        : await api.login(username, password, _s.deviceName);
    api.close();
    final account = SyncAccount(
      server: api.base,
      token: auth.token,
      username: username,
      sessionId: auth.sessionId,
      isAdmin: auth.user['isAdmin'] == true,
    );
    _s.db.kvSet(_accountKey, jsonEncode(account.toJson()));
    _s.db.kvSet(_lastLoginKey, jsonEncode({'server': api.base, 'username': username}));
    // A new account (or server) starts from scratch; local data is pushed
    // because every local record is still pending or gets re-sent below.
    _s.db.kvSet(_cursorKey, '0');
    _s.db.kvDelete(_uploadedKey);
    _markAllPending();
    _api = ReadrApi(account.server, token: account.token);
    state = SyncStatus(phase: SyncPhase.idle, account: account);
    _arm();
    await syncNow();
  }

  /// Server and user name of the last sign-in, to prefill the form.
  ({String server, String username})? get lastLogin {
    final raw = _s.db.kvGet(_lastLoginKey);
    if (raw == null) return null;
    final j = (jsonDecode(raw) as Map).cast<String, Object?>();
    return (server: j['server'] as String? ?? '', username: j['username'] as String? ?? '');
  }

  /// The server no longer accepts this device's token (expired, revoked or
  /// account deleted): forget it locally. The library stays on the device,
  /// except in the browser (see [_forgetLibrary]).
  void _expire(ApiException e) {
    _disarm();
    _api?.close();
    _api = null;
    _s.db.kvDelete(_accountKey);
    if (kIsWeb) unawaited(_forgetLibrary());
    state = SyncStatus(
      phase: SyncPhase.signedOut,
      signOutReason: switch (e.code) {
        'session_expired' => SignOutReason.sessionExpired,
        'session_revoked' => SignOutReason.sessionRevoked,
        _ => SignOutReason.sessionInvalid,
      },
    );
  }

  /// Runs an account call; a rejected token signs this device out.
  Future<T> withApi<T>(Future<T> Function(ReadrApi api) call) async {
    final api = _api;
    if (api == null) throw ApiException(401, 'signed_out', 'Not signed in');
    try {
      return await call(api);
    } on ApiException catch (e) {
      if (e.unauthorized && e.code != 'invalid_credentials') _expire(e);
      rethrow;
    }
  }

  Future<void> signOut() async {
    final api = _api;
    final id = state.account?.sessionId;
    if (kIsWeb && api != null && !_running) {
      // The browser keeps nothing after this, so its last edits go up first.
      try {
        await _uploadFiles(api);
        await _exchange(api);
      } on Object catch (e) {
        debugPrint('Last sync before signing out failed: $e');
      }
    }
    if (api != null && id != null) {
      try {
        await api.revokeSession(id);
      } on ApiException {
        // Offline: the session simply stays listed on the server.
      }
    }
    _disarm();
    api?.close();
    _api = null;
    _s.db.kvDelete(_accountKey);
    if (kIsWeb) await _forgetLibrary();
    state = const SyncStatus(phase: SyncPhase.signedOut);
  }

  /// In the browser the library is only a copy of the account on the server.
  /// It goes when the account does: the next person to sign in on this
  /// browser must neither see it nor have it synced into their account.
  Future<void> _forgetLibrary() async {
    _s.records.clear();
    await _s.blobs.clear();
    for (final key in [_cursorKey, _uploadedKey, _pinsKey, 'sync.last']) {
      _s.db.kvDelete(key);
    }
  }

  /// Records that were acknowledged by a previous server must reach a new
  /// one, so every field becomes pending against a null base.
  void _markAllPending() {
    _s.db.raw.execute(
      "UPDATE records SET pending = (SELECT json_group_object(key, NULL) FROM json_each(records.clocks)) WHERE pending = '{}'",
    );
  }

  // ----------------------------------------------------------------- pins

  Set<String> get pins => {...(jsonDecode(_s.db.kvGet(_pinsKey) ?? '[]') as List).cast<String>()};

  bool isPinned(String bookId) => pins.contains(bookId);

  void setPinned(String bookId, bool pinned) {
    final p = pins;
    pinned ? p.add(bookId) : p.remove(bookId);
    _s.db.kvSet(_pinsKey, jsonEncode(p.toList()));
    if (pinned) unawaited(syncNow());
  }

  /// Frees local space; the book stays in the library and on the server.
  Future<void> removeDownload(Book book) async {
    setPinned(book.id, false);
    for (final h in {book.fileHash, book.convertedHash}) {
      if (h != null) await _s.blobs.delete(h);
    }
  }

  // ----------------------------------------------------------------- loop

  Future<void> syncNow() async {
    final api = _api;
    if (api == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    state = state.copyWith(phase: SyncPhase.syncing, clearError: true);
    try {
      if (state.converters.isEmpty) {
        final h = await api.health();
        state = state.copyWith(converters: (h['converters'] as Map? ?? const {}).cast<String, bool>());
        // Once per run: admin rights may have changed on another device.
        final admin = (await api.me())['isAdmin'] == true;
        final account = state.account;
        if (account != null && account.isAdmin != admin) {
          final updated = account.copyWith(isAdmin: admin);
          _s.db.kvSet(_accountKey, jsonEncode(updated.toJson()));
          state = state.copyWith(account: updated);
        }
      }
      do {
        _again = false;
        await _uploadFiles(api);
        await _exchange(api);
        await _convert(api);
        await _downloadFiles(api);
      } while (_again);
      final now = DateTime.now().millisecondsSinceEpoch;
      _s.db.kvSet('sync.last', '$now');
      state = state.copyWith(phase: SyncPhase.idle, lastSync: now, clearTransfer: true);
    } on ApiException catch (e) {
      debugPrint('Sync failed: $e');
      if (e.unauthorized) {
        _expire(e);
      } else {
        state = state.copyWith(phase: e.offline ? SyncPhase.offline : SyncPhase.error, error: e, clearTransfer: true);
      }
    } on Object catch (e) {
      debugPrint('Sync failed: $e');
      state = state.copyWith(phase: SyncPhase.error, error: e, clearTransfer: true);
    } finally {
      _running = false;
    }
  }

  Set<String> get _uploaded => {...(jsonDecode(_s.db.kvGet(_uploadedKey) ?? '[]') as List).cast<String>()};

  Future<void> _uploadFiles(ReadrApi api) async {
    final known = _uploaded;
    final local = _s.blobs.localHashes();
    final wanted = <String, Book>{};
    for (final r in _s.records.list(RecordTypes.book)) {
      final b = Book(r);
      for (final h in [b.fileHash, b.coverHash, b.convertedHash, b.textLayerHash]) {
        if (h != null && local.contains(h) && !known.contains(h)) wanted[h] = b;
      }
    }
    if (wanted.isEmpty) return;
    final hashes = wanted.keys.toList();
    final missing = <String>{};
    for (var i = 0; i < hashes.length; i += 500) {
      missing.addAll(await api.missingFiles(hashes.sublist(i, (i + 500).clamp(0, hashes.length))));
    }
    var n = 0;
    for (final h in hashes) {
      if (missing.contains(h)) {
        final b = wanted[h]!;
        final isBook = h == b.fileHash;
        final size = _s.blobs.sizeOf(h) ?? 0;
        n++;
        state = state.copyWith(
          transfer: SyncTransfer(TransferKind.upload, b.title, index: n, total: missing.length),
        );
        // fsguard: allow(BlobStore.openRead, which reads through the app's guard)
        final data = await _s.blobs.openRead(h);
        if (data == null) continue;
        await api.putFile(
          h,
          data,
          size,
          mime: isBook ? b.r.str('mime') : (h == b.coverHash ? 'image/jpeg' : null),
          fileName: isBook ? b.fileName : null,
        );
      }
      known.add(h);
    }
    _s.db.kvSet(_uploadedKey, jsonEncode(known.toList()));
  }

  Future<void> _exchange(ReadrApi api) async {
    var cursor = int.tryParse(_s.db.kvGet(_cursorKey) ?? '') ?? 0;
    while (true) {
      final pending = _s.records.pendingChanges(limit: 500);
      final res = await api.sync({
        'device': _s.device,
        'cursor': cursor,
        'changes': [for (final p in pending) p.toWire()],
        'limit': 1000,
      });
      _s.records.acknowledge(pending);
      final remote = [for (final c in res['changes']! as List) SyncRecord.fromWire((c as Map).cast())];
      if (remote.isNotEmpty) _s.records.mergeRemote(remote);
      cursor = (res['cursor']! as num).toInt();
      _s.db.kvSet(_cursorKey, '$cursor');
      if (res['hasMore'] != true && pending.length < 500) break;
    }
  }

  /// Asks the server to convert MOBI/AZW3/CBR into readable formats.
  Future<void> _convert(ReadrApi api) async {
    for (final r in _s.records.list(RecordTypes.book)) {
      final b = Book(r);
      final hash = b.fileHash;
      if (!b.format.needsConversion || b.convertedHash != null || hash == null || _noConvert.contains(hash)) continue;
      try {
        state = state.copyWith(transfer: SyncTransfer(TransferKind.convert, b.title));
        final res = await api.convert(hash, b.fileName);
        ref.read(libraryRepoProvider).update(b.id, {'convertedHash': res['hash'], 'convertedFormat': res['format']});
        _again = true;
      } on ApiException catch (e) {
        if (e.offline) rethrow;
        _noConvert.add(hash);
      }
    }
  }

  Future<void> _downloadFiles(ReadrApi api) async {
    final all = ref.read(settingsProvider).downloadAll && !kIsWeb;
    final pinned = pins;
    for (final r in _s.records.list(RecordTypes.book)) {
      final b = Book(r);
      final cover = b.coverHash;
      if (cover != null && !_s.blobs.isLocal(cover)) await _fetch(api, cover, null);
      final readable = b.readableHash;
      if (readable == null || b.readableFormat.needsConversion) continue;
      final want = all || pinned.contains(b.id);
      if (want && !_s.blobs.isLocal(readable)) {
        state = state.copyWith(transfer: SyncTransfer(TransferKind.download, b.title));
        await _fetch(api, readable, null);
      }
      final layer = b.textLayerHash;
      if (layer != null && _s.blobs.isLocal(readable) && !_s.blobs.isLocal(layer)) await _fetch(api, layer, null);
    }
  }

  Future<bool> _fetch(ReadrApi api, String hash, void Function(double)? onProgress) => _downloads[hash] ??= () async {
    try {
      final (stream, length) = await api.getFile(hash);
      var got = 0;
      final counted = stream.map((chunk) {
        got += chunk.length;
        if (length != null && length > 0) onProgress?.call(got / length);
        return chunk;
      });
      return await _s.blobs.putStream(counted, hash);
    } finally {
      unawaited(_downloads.remove(hash));
    }
  }();

  /// Downloads one book file now (opening a book that is not on this device).
  Future<bool> download(String hash, {void Function(double)? onProgress}) async {
    final api = _api;
    if (api == null) return false;
    return _fetch(api, hash, onProgress);
  }

  Future<List<SearchHit>> search(String query) async {
    final api = _api;
    if (api == null) return const [];
    return api.search(query);
  }

  Future<Map<String, Object?>?> saveArticle(String url) async {
    final api = _api;
    if (api == null) return null;
    final r = await api.saveArticle(url);
    unawaited(syncNow());
    return r;
  }

  Future<List<Map<String, Object?>>> sessions() async => await _api?.sessions() ?? const [];

  Future<void> revoke(String id) async => _api?.revokeSession(id);
}
