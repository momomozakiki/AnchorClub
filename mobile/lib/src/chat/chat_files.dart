import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'chat_api.dart';
import 'chat_store.dart';
import 'file_kinds.dart';
import 'file_make.dart';

/// Carries files between the folder on this phone and the club's storage, one at a time, beside the words: a large photo never holds up a message.
/// It knows nothing by itself. What has to go up, come down or be answered stands in the store and in the server's answer, so it can stop anywhere.
class ChatFiles {
  ChatFiles(this._api, this._store, {required this.onChange, required this.onUp});

  final ChatApi _api;
  final ChatStore? Function() _store;

  /// Something on the screen changed.
  final void Function() onChange;

  /// A file is up: its message can go now.
  final void Function() onUp;

  /// Large documents the member tapped, by message.
  final wanted = <String>{};

  /// What moves right now, by message, for the little wheel.
  final moving = <String>{};

  /// No room on the phone. Words still come in.
  bool full = false;

  /// Done when nothing moves any more.
  Future<void> idle = Future.value();
  bool _busy = false, _again = false, _gone = false;
  final _stumbles = <String, int>{};
  Map<String, dynamic> _care = const {};

  void stop() => _gone = true;

  /// Looks what there is to do. [care]: what the last pull said about files.
  Future<void> look([Map<String, dynamic>? care]) async {
    if (care != null) _care = care;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    final done = Completer<void>();
    idle = done.future;
    try {
      do {
        _again = false;
        await _up();
        await _downAndAnswers();
      } while (_again && !_gone);
    } on ChatOffline {
      // the next round looks again
    } on FileSystemException {
      full = true; // most likely; what waits stays on the server
    } on SqliteException {
      full = true;
    } finally {
      _busy = false;
      done.complete();
      moving.clear();
      if (!_gone) onChange();
    }
  }

  ChatStore get _s => _store() ?? (throw const ChatOffline());

  Future<T> _move<T>(String id, Future<T> Function() act) async {
    moving.add(id);
    onChange();
    try {
      return await act();
    } finally {
      moving.remove(id);
    }
  }

  /// Read in one go, so that a removal by the club never finds the file open. Null when it went since the last look: the server was asked in between.
  Uint8List? _bytesOf(ChatFile f) => f.file.existsSync() ? f.file.readAsBytesSync() : null;

  bool _tooOften(String id) => (_stumbles[id] = (_stumbles[id] ?? 0) + 1) >= 3;

  Future<void> _up() async {
    for (final u in _s.uploads) {
      final m = u.message, f = _s.file(m.id);
      if (_gone || !_s.waits(m.id)) continue;
      if (f == null || !f.file.existsSync()) {
        _s.refused(m.id, 'The file isn\'t on this phone any more.');
        continue;
      }
      // True when the message can go now, or its file should be tried again at once.
      final go = await _move(m.id, () async {
        final Map<String, dynamic> r;
        try {
          r = await _api.call('chat_file_start', {'chat': m.chat, 'id': m.id, 'kind': m.kind, 'type': f.type, 'size': f.size, 'print': f.print});
          if (_gone) return false;
          if (r['ok'] != true) {
            // Nobody can write right now: it waits for the next round, as words do.
            if (!const {'paused', 'stopped', 'rules', 'too_fast'}.contains(r['error'])) _s.refused(m.id, '${r['message']}');
            return false;
          }
          if (r['sent'] != true) {
            final bytes = _bytesOf(f);
            if (bytes == null) return false; // removed meanwhile; the store knows
            await _api.putFile(r['path'] as String, await sealFile(bytes, u.key));
          }
        } on ChatTrouble {
          if (!_tooOften(m.id)) rethrow;
          _s.refused(m.id, 'Something went wrong. Please try again.');
          return false;
        } on ChatNoFile {
          // Its place on the server went meanwhile. The next look asks for a new one.
          if (!_tooOften(m.id)) return true;
          _s.refused(m.id, 'The file couldn\'t be sent. Please try again.');
          return false;
        }
        if (_gone) return false;
        _s.uploaded(m.id);
        return true;
      });
      if (go && !_gone) onUp();
    }
  }

  Future<void> _downAndAnswers() async {
    final wait = (_care['wait'] as Map?)?[_s.phoneId] as num? ?? 0;
    if (_gone || _care.isEmpty) return;
    if (wait == 0) _s.onlyWaiting(const []);
    if (wait == 0 && (_care['asks'] as num? ?? 0) == 0 && (_care['trash'] as num? ?? 0) == 0) return;
    _care = const {}; // told again by the next pull
    final r = await _api.call('chat_files', {'phone': _s.phoneId});
    if (_gone || r['ok'] != true) return;
    final files = (r['files'] as List).cast<Map<String, dynamic>>();
    if (files.length < 200) _s.onlyWaiting([for (final x in files) x['message'] as String]);
    for (final x in files) {
      if (_gone) return;
      await _down(x);
    }
    for (final a in (r['asks'] as List).cast<Map<String, dynamic>>()) {
      if (_gone) return;
      await _give(a['message'] as String);
    }
    final trash = (r['trash'] as List).cast<String>();
    if (trash.isNotEmpty) await _api.binFiles(trash);
  }

  /// One file comes down. P7: every message that brought it has its own copy on the server, so when one is gone the next one is tried.
  Future<void> _down(Map<String, dynamic> x) async {
    final id = x['message'] as String, f = _s.file(id), m = _s.message(id);
    if (f == null || m == null) return; // its message comes with the next pull
    if (f.here || f.state == 'removed') return; // R8: another chat has brought it
    if (_s.isBlocked(m.sender) || !f.isPhoto && f.size > byItself && !wanted.contains(id) && f.state != 'asked') return;
    await _move(id, () async {
      final Uint8List? sealed;
      try {
        sealed = await _api.getFile(x['path'] as String);
      } on ChatNoFile {
        return;
      }
      final bytes = await openFile(sealed, x['key'] as String);
      if (_gone) return;
      // R9: it must be the file that was sent, and of a kind that chat takes.
      if (bytes == null || ChatStore.printOf(bytes) != f.print || typeOf(bytes) != f.type) {
        if (!_tooOften(id)) return;
        await _api.call('chat_file_ack', {'phone': _s.phoneId, 'messages': [id]});
        return _s.fileState(f.print, 'missing');
      }
      _s.keepFile(f.print, f.type, bytes);
      full = false;
      wanted.remove(id);
      await tellServer();
    });
  }

  /// "Here", or "not needed", for everything the store knows of (P3).
  Future<void> tellServer() async {
    final ids = _s.filesToTell;
    if (ids.isEmpty) return;
    final r = await _api.call('chat_file_ack', {'phone': _s.phoneId, 'messages': ids});
    if (r['ok'] == true && !_gone) _s.filesTold(ids);
  }

  /// Somebody hasn't got a file of mine any more.
  Future<void> _give(String id) async {
    final f = _s.file(id), has = f != null && f.here && f.file.existsSync();
    final r = await _api.call('chat_file_give', {'phone': _s.phoneId, 'message': id, 'size': has ? f.size : null});
    if (!has || r['ok'] != true || _gone) return;
    final bytes = _bytesOf(f);
    if (bytes == null) return; // asked again with the next look, and then the answer is no
    final key = ChatStore.newKey();
    try {
      await _api.putFile(r['path'] as String, await sealFile(bytes, key), again: false);
    } on ChatNoFile {
      return; // asked again with the next look
    }
    await _api.call('chat_file_given', {'message': id, 'key': key});
  }

  /// "Ask again", or a tap on a document that waits. Returns what went wrong, or null.
  Future<String?> fetch(String id) async {
    var f = _s.file(id);
    if (f == null || f.here) return null;
    wanted.add(id);
    if (f.state == 'waiting') {
      await _lookNow();
      f = _gone ? null : _s.file(id);
      if (f == null || f.state != 'missing') return _whyFull;
    }
    try {
      final r = await _api.call('chat_file_ask', {'phone': _s.phoneId, 'message': id});
      if (_gone) return null;
      if (r['ok'] != true) return '${r['message']}';
      _s.fileState(f.print, r['there'] == true ? 'waiting' : 'asked');
      onChange();
      if (r['there'] == true) await _lookNow();
    } on ChatOffline {
      return 'Couldn\'t reach AnchorClub. Check your connection and try again.';
    }
    return _whyFull;
  }

  /// The file of a message goes with its report, locked, for the staff who handle it. A lost answer may bring this here again.
  Future<String?> report(String report, String message) async {
    final f = _s.file(message);
    if (f == null || !f.here || !f.file.existsSync()) return null;
    try {
      for (var tries = 0; tries < 2; tries++) {
        final r = await _api.call('chat_report_file_start', {'report': report, 'size': f.size});
        if (r['ok'] != true) return '${r['message']}';
        if (r['done'] == true) return null;
        final bytes = _bytesOf(f);
        if (bytes == null) return null; // removed meanwhile: as above
        final key = ChatStore.newKey();
        try {
          await _api.putFile(r['path'] as String, await sealFile(bytes, key), again: false);
        } on ChatNoFile {
          continue; // half done before, with a key that is lost: the server makes a new place
        }
        final done = await _api.call('chat_report_file_done', {'report': report, 'key': key});
        return done['ok'] == true ? null : '${done['message']}';
      }
      return 'The file couldn\'t be sent.';
    } on ChatOffline {
      return 'Couldn\'t reach AnchorClub. Check your connection and try again.';
    }
  }

  /// Staff: the file of a report. It is shown and not kept.
  Future<({Uint8List? bytes, String? problem})> reported(String report) async {
    try {
      final r = await _api.call('chat_report_file', {'report': report});
      if (r['ok'] != true) return (bytes: null, problem: '${r['message']}');
      final bytes = await openFile(await _api.getFile(r['path'] as String), r['key'] as String);
      if (bytes == null || ChatStore.printOf(bytes) != r['print']) return (bytes: null, problem: 'This is NOT the file that was sent with the message.');
      return (bytes: bytes, problem: null);
    } on ChatNoFile {
      return (bytes: null, problem: 'The file isn\'t there any more.');
    } on ChatOffline {
      return (bytes: null, problem: 'Couldn\'t reach AnchorClub. Check your connection and try again.');
    }
  }

  String? get _whyFull => full ? 'This phone is full. Make some room, and try again.' : null;

  Future<void> _lookNow() async {
    await look({'wait': {_s.phoneId: 1}});
    await idle;
  }
}
