import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fsguard/fsguard.dart';
import 'package:fsguard/testing.dart';
import 'package:path/path.dart' as p;
import 'package:readr/data/files/app_guard.dart';
import 'package:readr/data/files/file_store.dart';
import 'package:readr/data/files/file_store_native.dart';

Matcher failsWith(String code) => throwsA(isA<FsGuardError>().having((e) => e.code, 'code', code));

void main() {
  late Directory data;
  late Directory outside;
  late File precious;

  setUp(() {
    data = Directory.systemTemp.createTempSync('readr-guard-data-');
    outside = Directory.systemTemp.createTempSync('readr-guard-outside-');
    precious = File(p.join(outside.path, 'precious.txt'))..writeAsStringSync('keep me');
  });

  tearDown(() {
    for (final dir in [data, outside]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  test("the app's guard is confined to its roots", () {
    assertConfined(buildAppGuard(data.path));
  });

  test('nothing outside the data folder can be read, written or deleted', () {
    final guard = buildAppGuard(data.path);
    expect(() => guard.read(precious.path), failsWith('outside-roots'));
    expect(() => guard.write(precious.path, 'overwritten'), failsWith('outside-roots'));
    expect(() => guard.deleteFile(precious.path), failsWith('outside-roots'));
    // Climbing out with "..", from a path that starts inside.
    expect(
      () => guard.deleteFile(p.join(data.path, filesFolder, '..', '..', p.basename(outside.path), 'precious.txt')),
      failsWith('outside-roots'),
    );
    // The folders themselves are roots: never deleted or moved.
    expect(() => guard.deleteTree(p.join(data.path, filesFolder)), failsWith('root-protected'));

    final link = Link(p.join(data.path, filesFolder, 'link'));
    try {
      link.createSync(outside.path);
    } on FileSystemException {
      markTestSkipped('links cannot be created here; assertConfined covers them');
      return;
    }
    expect(
      () => guard.write(p.join(link.path, 'x.txt'), 'escaped'),
      throwsA(isA<FsGuardError>().having((e) => e.code, 'code', anyOf('outside-roots', 'link-in-path'))),
    );
    expect(File(p.join(outside.path, 'x.txt')).existsSync(), isFalse);
    expect(precious.readAsStringSync(), 'keep me');
  });

  test('blobs are never changed in place and nothing in the data folder is deleted', () {
    final guard = buildAppGuard(data.path);
    final blob = p.join(data.path, filesFolder, 'ab', 'abc');
    guard.write(blob, 'content', createParents: true);
    expect(() => guard.write(blob, 'changed'), failsWith('permission-missing'));
    final db = p.join(data.path, 'readr.db');
    guard.write(db, 'database');
    expect(() => guard.deleteFile(db), failsWith('permission-missing'));
    expect(File(blob).readAsStringSync(), 'content');
  });

  test('the store keeps imports, downloads and deletes inside its folder', () async {
    final guard = buildAppGuard(data.path);
    final store = openFileStoreIn(guard, data.path);

    // An import copies the picked file; the store's guard never gets to read it.
    final hash = await store.putPath(precious.path);
    expect(hash, FileStore.hashBytes('keep me'.codeUnits));
    expect(String.fromCharCodes((await store.read(hash))!), 'keep me');
    expect(() => guard.read(precious.path), failsWith('outside-roots'));

    final bytes = Uint8List.fromList(List.generate(600 * 1024, (i) => i % 251));
    final downloaded = FileStore.hashBytes(bytes);
    expect(await store.putStream(Stream.value(bytes), FileStore.hashBytes([1, 2, 3])), isFalse);
    expect(
      await store.putStream(Stream.fromIterable([bytes.sublist(0, 1000), bytes.sublist(1000)]), downloaded),
      isTrue,
    );
    expect((await (await store.openRead(downloaded))!.expand((c) => c).toList()).length, bytes.length);
    expect(await store.totalBytes(), bytes.length + 7);
    // No partial file is left behind.
    expect(guard.listDir(p.join(data.path, filesFolder)).where((e) => e.kind == EntryKind.file), isEmpty);

    // A hash is the only name the store accepts.
    expect(() => store.delete('../../precious.txt'), throwsArgumentError);
    await store.delete(hash);
    expect(await store.has(hash), isFalse);
    await store.clear();
    expect(await store.totalBytes(), 0);
    expect(precious.readAsStringSync(), 'keep me');
  });
}
