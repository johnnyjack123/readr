import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readr/data/files/fs_guard.dart';

void main() {
  late Directory data;
  late Directory outside;
  late File precious;

  setUp(() async {
    data = Directory.systemTemp.createTempSync('readr-guard-data-');
    outside = Directory.systemTemp.createTempSync('readr-guard-outside-');
    precious = File(p.join(outside.path, 'precious.txt'))..writeAsStringSync('keep me');
    FsGuard.allow(data.path);
  });

  test('changes inside the data folder go through, everything else is refused', () async {
    final dir = p.join(data.path, 'files', 'ab');
    await FsGuard.createDir(dir);
    await FsGuard.writeBytes(p.join(dir, 'a.part'), [1, 2, 3]);
    await FsGuard.rename(p.join(dir, 'a.part'), p.join(dir, 'a'));
    await FsGuard.copy(precious.path, p.join(dir, 'imported'));
    await FsGuard.delete(p.join(dir, 'a'));
    expect(File(p.join(dir, 'imported')).readAsStringSync(), 'keep me');

    Future<void> refused(Future<void> Function() action) => expectLater(action(), throwsA(isA<FsGuardViolation>()));
    await refused(() => FsGuard.delete(precious.path));
    await refused(() => FsGuard.writeBytes(precious.path, [0]));
    // Climbing out with "..", from a path that starts inside.
    await refused(
      () => FsGuard.delete(p.join(data.path, 'files', '..', '..', p.basename(outside.path)), recursive: true),
    );
    await refused(() => FsGuard.rename(p.join(dir, 'imported'), p.join(outside.path, 'moved')));
    await refused(() => FsGuard.copy(p.join(dir, 'imported'), p.join(outside.path, 'copy')));
    // The data folder itself is never deleted through here.
    await refused(() => FsGuard.delete(data.path, recursive: true));
    expect(precious.readAsStringSync(), 'keep me');
    expect(data.existsSync(), isTrue);
  });

  test('a link inside the data folder that leads outside is judged by its target', () async {
    final link = Link(p.join(data.path, 'link'));
    try {
      link.createSync(outside.path);
    } on FileSystemException {
      markTestSkipped('links not allowed here');
      return;
    }
    await expectLater(FsGuard.writeBytes(p.join(link.path, 'x.txt'), [1]), throwsA(isA<FsGuardViolation>()));
    expect(File(p.join(outside.path, 'x.txt')).existsSync(), isFalse);
  });

  test('code that uses dart:io changes files only through the guard', () {
    final mutating = RegExp(
      r'\.(writeAsBytes|writeAsString|writeAsBytesSync|writeAsStringSync|openWrite|rename|renameSync|'
      r'delete|deleteSync|copy|copySync|create|createSync|setLastModified)\(',
    );
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || p.basename(f.path) == 'fs_guard.dart') continue;
      final source = f.readAsStringSync();
      if (!source.contains("import 'dart:io'")) continue;
      for (final (i, line) in source.split('\n').indexed) {
        if (mutating.hasMatch(line) && !line.contains('FsGuard.')) offenders.add('${f.path}:${i + 1}: ${line.trim()}');
      }
    }
    expect(offenders, isEmpty);
  });
}
