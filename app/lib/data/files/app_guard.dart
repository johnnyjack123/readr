import 'package:fsguard/fsguard.dart';
import 'package:path/path.dart' as p;

/// The native app's file guard (fsguard). Every file access of the app goes
/// through a guard built here, so a bug in path handling cannot read, change
/// or delete anything outside the library:
///
/// - `data` (the data folder): read, create, modify. SQLite changes
///   `readr.db` in place; nothing directly in the folder is deleted or moved.
/// - `files` (`<data>/files`): read, create, rename, delete. Blobs are
///   written under a temporary name and renamed into place once complete,
///   and deleted with their book; they are never changed in place.
///
/// A file the user picks for import is added for the copy only, read-only
/// (`Guard.grant`). Guards cannot cross isolates: work moved into an isolate
/// builds its own with [buildAppGuard].
Guard buildAppGuard(String dataDir) => Guard(markerId: 'app.readr.readr', deny: _deny)
  ..addRoot(dataDir, perms: Perms.read | Perms.create | Perms.modify, name: 'data', create: true)
  ..addRoot(
    p.join(dataDir, filesFolder),
    perms: Perms.read | Perms.create | Perms.rename | Perms.delete,
    name: 'files',
    create: true,
  );

/// Folder of the blob store inside the data folder.
const filesFolder = 'files';

/// Names the app never touches, wherever they turn up below its roots.
const _deny = ['.git', '.env', '.env.*', '*.key', '*.pem'];
