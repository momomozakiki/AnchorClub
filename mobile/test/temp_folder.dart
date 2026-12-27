import 'dart:io';

import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

// For tests with real files. Windows neither deletes nor renames a file that is open, so what a test opens has to be closed before its
// folder goes. Linux doesn't mind, so there [deleteFolder] looks for itself: a forgotten one fails everywhere, not only on Windows.

final _open = <void Function()>[];

/// [store] is closed at the end of the test, if the test hasn't done it. Closing twice does nothing.
ChatStore closeLater(ChatStore store) {
  _open.add(store.close);
  return store;
}

/// The same for a database that a test opens itself.
Database closeDbLater(Database db) {
  _open.add(db.close);
  return db;
}

/// For tearDown: closes what [closeLater] was told of, then deletes the test's folder.
void deleteFolder(Directory dir) {
  for (final close in _open.reversed) {
    close();
  }
  _open.clear();
  final left = openIn(dir);
  dir.deleteSync(recursive: true);
  expect(left, isEmpty, reason: 'still open at the end of the test; on Windows the folder can\'t be deleted then');
}

/// The files in [dir] that this process has open. Only Linux can tell; elsewhere the list is empty, and on Windows deleting them fails.
List<String> openIn(Directory dir) {
  if (!Platform.isLinux) return const [];
  final open = <String>[];
  for (final fd in Directory('/proc/self/fd').listSync(followLinks: false).whereType<Link>()) {
    try {
      final to = fd.targetSync();
      if (to.startsWith('${dir.path}/')) open.add(to.substring(dir.path.length + 1));
    } on FileSystemException {
      // The one that listed this folder is closed by now.
    }
  }
  return open..sort();
}

/// What lies on the disk when the app is killed at this moment: the databases stay open, and nothing is closed or tidied first.
/// Without the -shm files. They are no data, only SQLite's index of the -wal file, shared by the connections that are open. After a kill
/// there is none, and the first connection throws the old index away and reads the -wal file itself (sqlite.org/walformat.html, "WAL-Index
/// File Format"; the test "a kill leaves an old -shm" shows it). And while SQLite writes, Windows lets nobody else read them.
void copyAsKilled(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final f in from.listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('-shm')) continue;
    final t = File('${to.path}${f.path.substring(from.path.length)}');
    t.parent.createSync(recursive: true);
    f.copySync(t.path);
  }
}
