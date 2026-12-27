import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';

import 'chat_api.dart';
import 'chat_files.dart';
import 'chat_store.dart';

/// Where chat stands with the server.
enum ChatState {
  /// Not asked yet.
  starting,
  open,

  /// The club turned chat off, or this member can't use it right now. The chats on the phone can still be read.
  shut,

  /// Two other phones use chat. [ChatSync.phones] has them.
  twoPhones,

  /// Logged out from the other phone.
  loggedOut,
}

/// Carries messages between the phone's store and the server: one round at a time, everything new in one call, and after a lost
/// connection a longer and longer wait. The screens listen to it.
class ChatSync extends ChangeNotifier {
  ChatSync(this.store, this.api, {this.phoneName = 'Phone', this.reopen, Random? random}) : _random = random ?? Random() {
    files = ChatFiles(api, () => _gone ? null : store, onChange: _tell, onUp: _go);
  }

  /// Photos and documents, beside the words.
  late final ChatFiles files;

  ChatStore store;
  final ChatApi api;
  final String phoneName;

  /// Opens the store again after damage. Null in tests that don't need it.
  final ChatStore Function()? reopen;
  final Random _random;

  ChatState state = ChatState.starting;
  bool offline = false;

  /// The member's phones with chat: id, name, this, added, seen.
  List<Map<String, dynamic>> phones = [];

  /// Why the phone can't keep new messages, or null. Nothing is lost then: the server keeps them until it can.
  String? problem;

  static const look = Duration(seconds: 60);
  StreamSubscription<void>? _rings;
  Timer? _timer;
  bool _awake = false;
  bool _busy = false;
  bool _again = false;
  bool _gone = false;
  bool _added = false;
  int _fails = 0;
  Completer<void>? _round;
  final _stumbles = <String, int>{};

  /// The app is in front: listen, and look at once.
  void wake() {
    if (_awake || _gone) return;
    _awake = true;
    _rings = api.rings(store.me).listen((_) => _go(), onError: (_) {});
    _go();
  }

  /// The app went to the back. Android and iPhone may stop it at any moment, and nothing is left half done.
  void sleep() {
    _awake = false;
    _timer?.cancel();
    unawaited(_rings?.cancel());
    _rings = null;
  }

  @override
  void dispose() {
    _gone = true;
    files.stop();
    sleep();
    super.dispose();
  }

  /// One round now. Called while one runs, that one goes round once more.
  Future<void> sync() {
    if (_busy) {
      _again = true;
      return _round!.future;
    }
    _busy = true;
    final done = _round = Completer<void>();
    _timer?.cancel();
    unawaited(_rounds().then<Object?>((_) => null, onError: (Object e) => e).then((unexpected) {
      _busy = false;
      if (unexpected != null) _fails++;
      if (_awake && !_gone) {
        // 1, 2, 4 ... 30 seconds and a random part, so that a whole club doesn't come back at the same moment.
        final wait = _fails == 0 ? look : Duration(milliseconds: min(30, 1 << (_fails - 1).clamp(0, 5)) * 1000 + _random.nextInt(1000));
        _timer = Timer(wait, _go);
      }
      _tell();
      unexpected == null ? done.complete() : done.completeError(unexpected);
    }));
    return done.future;
  }

  /// A round nobody waits for. What goes wrong in a way nobody thought of is reported, and the next round tries again.
  void _go() => sync().catchError((Object e, StackTrace s) => FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'chat')));

  Future<void> _rounds() async {
    try {
      do {
        _again = false;
        await _oneRound();
      } while (_again && !_gone);
      _fails = 0;
      offline = false;
      problem = null;
    } on ChatOffline {
      _fails++;
      offline = true;
    } on SqliteException catch (e) {
      _fails++;
      if (reopen != null && const {11, 26}.contains(e.resultCode)) {
        try {
          store.close();
        } catch (_) {}
        store = reopen!(); // puts it back from the safety copy and the journal
        _again = true;
      } else {
        problem = e.resultCode == 13 ? 'This phone is full. New messages wait until there is space again.' : 'This phone can\'t save new messages right now.';
      }
    }
  }

  Future<void> _oneRound() async {
    if (!_added && !await _add()) return;
    // My own messages first, one after another, so that they arrive in the order they were written.
    if (state != ChatState.shut) {
      for (final m in store.outbox) {
        if (!store.waits(m.id)) continue; // "Do not send" was pressed meanwhile
        final key = m.kind == 'text' ? null : store.uploadKey(m.id);
        if (m.kind != 'text' && key == null) continue; // its file is still on the way; the words behind it don't wait
        final Map<String, dynamic> r;
        try {
          r = key == null
              ? await api.call('chat_push', {'chat': m.chat, 'id': m.id, 'body': m.words, 'salt': m.salt, 'reply_to': m.replyTo, if (m.mentions.isNotEmpty) 'mentions': [for (final p in m.mentions) p.id]})
              : await api.call('chat_push_file',
                  {'phone': store.phoneId, 'chat': m.chat, 'id': m.id, 'kind': m.kind, 'body': m.words ?? '', 'salt': m.salt, 'reply_to': m.replyTo, 'key': key, 'more': m.data});
        } on ChatTrouble {
          // One message that the server stumbles over must not hold up all the others for ever.
          if ((_stumbles[m.id] = (_stumbles[m.id] ?? 0) + 1) < 3) rethrow;
          store.refused(m.id, 'Something went wrong. Please try again.');
          continue;
        }
        if (_gone) return;
        if (r['ok'] == true) {
          store.sent(m.id, r['no'] as int, r['at'] as int, rn: r['rn'] as int?);
        } else if (r['error'] == 'no_file' && (_stumbles[m.id] = (_stumbles[m.id] ?? 0) + 1) < 3) {
          store.uploadAgain(m.id);
        } else if (const {'paused', 'stopped', 'rules'}.contains(r['error'])) {
          break; // nobody can write right now: it waits, and the screen says why
        } else {
          // An answer from the server, so trying again by itself would only give the same one. The words stay, with the reason.
          store.refused(m.id, '${r['message']}');
        }
        _tell();
      }
      for (final id in store.toDelete) {
        final r = await api.call('chat_delete', {'id': id});
        if (r['ok'] == true || r['error'] == 'not_found') store.goneForAll(id);
      }
    }
    var more = true;
    while (more && !_gone) {
      final page = await api.call('chat_pull', {'phone': store.phoneId, 'have': store.numbers});
      if (_gone) return;
      if (page['ok'] != true) {
        _added = false;
        if (page['error'] == 'phone_new') _again = true; // away for 90 days: add this phone again, then go on from its own numbers
        if (page['error'] == 'phone_out') await _add();
        return;
      }
      final about = ((page['care'] as Map?)?['files'] as Map?)?.cast<String, dynamic>();
      // What the club removed comes first (P6), also for somebody who left or can't use chat right now.
      if (about == null ? page['open'] != true : (about['rn'] as num? ?? 0) > store.removedUpTo) await _removals();
      if (_gone) return;
      store.savePage(page); // may throw when the phone is full: then the server isn't told, and keeps the words
      state = page['open'] == true ? ChatState.open : ChatState.shut;
      phones = (page['phones'] as List).cast<Map<String, dynamic>>();
      if (page['care'] is Map) store.setCare((page['care'] as Map).cast<String, dynamic>());
      _wipe(((page['care'] as Map?)?['talk'] as Map?)?['wipe']);
      more = page['more'] == true;
      if ((page['events'] as List).isNotEmpty) await _ack();
      await files.tellServer();
      _files = about ?? const {};
      _tell();
    }
    if (state == ChatState.open) await _tellRead();
    if (state == ChatState.open) _look(_files);
    store.copyIfDue();
  }

  Map<String, dynamic> _files = const {};

  void _look([Map<String, dynamic>? care]) =>
      unawaited(files.look(care).catchError((Object e, StackTrace s) => FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'chat'))));

  void _wipe(Object? chats) {
    if (chats is List && chats.isNotEmpty) store.wipeChats(chats.cast<String>());
  }

  Future<void> _removals() async {
    while (true) {
      final r = await api.call('chat_removals', {'phone': store.phoneId, 'after': store.removedUpTo});
      if (r['ok'] != true || _gone) return; // before step 028 there are none
      final list = (r['removals'] as List).cast<Map<String, dynamic>>();
      store.applyRemovals(list);
      _wipe(r['wipe']);
      if (list.length < 500) return;
    }
  }

  Future<bool> _add() async {
    final r = await api.call('chat_phone_add', {'phone': store.phoneId, 'phone_name': phoneName});
    if (_gone) return false;
    if (r['ok'] == true) {
      _added = true;
      phones = (r['phones'] as List).cast<Map<String, dynamic>>();
      return true;
    }
    if (r['error'] == 'two_phones') phones = (r['phones'] as List).cast<Map<String, dynamic>>();
    state = switch (r['error']) { 'two_phones' => ChatState.twoPhones, 'phone_out' => ChatState.loggedOut, _ => ChatState.shut };
    _tell();
    return false;
  }

  /// "Saved": only for what is in the database by now (P3).
  Future<void> _ack() async {
    final got = [for (final n in store.numbers) {'chat': n['chat'], 'stay': n['stay'], 'no': n['no']}];
    await api.call('chat_ack', {'phone': store.phoneId, 'got': got});
  }

  Future<void> _tellRead() async {
    for (final e in store.readToTell.entries) {
      final r = await api.call('chat_read', {'chat': e.key, 'no': e.value});
      if (r['ok'] == true) store.readTold(e.key, e.value);
    }
  }

  // ---------- what the screens do

  String send(String chat, String body, {String? replyTo, List<ChatPerson> mentions = const []}) {
    final id = store.send(chat, body, replyTo: replyTo, mentions: mentions);
    _tell();
    _go();
    return id;
  }

  /// Sends a file that is in the folder already.
  String sendFile(String chat, Map<String, dynamic> file, {String body = '', String? replyTo, String kind = 'file'}) {
    final id = store.sendFile(chat, file, body: body, replyTo: replyTo, kind: kind);
    _tell();
    _look();
    return id;
  }

  /// Sends what was recorded. False when it isn't there any more.
  bool sendDraft(String draft, {String? replyTo}) {
    final sent = store.sendDraft(draft, replyTo: replyTo) != null;
    _tell();
    if (sent) _look();
    return sent;
  }

  /// The store was changed by a screen.
  void changed() => _tell();

  void again(String id) {
    store.again(id);
    _tell();
    _go();
  }

  void hide(String id) {
    store.hide(id);
    _tell();
    _go();
  }

  void read(String chat) {
    store.read(chat);
    _tell();
    _go();
  }

  /// Marks every chat as read, as if each had been opened.
  void readAll() {
    for (final g in store.groups.where((g) => g.isIn && g.unread > 0)) {
      store.read(g.id);
    }
    _tell();
    _go();
  }

  /// New words for a message of mine. [id] stays the same while the member tries again, so a lost answer doesn't make two edits.
  Future<String?> edit(String message, String body, {required String id, required String salt}) => act('chat_change', {'id': id, 'message': message, 'body': body, 'salt': salt});

  /// Pins [message] on top of its group, for everyone. [quiet]: once more, for people who were just added.
  Future<String?> pin(String chat, String message, {bool quiet = false}) {
    final m = store.message(message), kept = store.pinned(chat);
    return act('chat_pin', {'chat': chat, 'id': ChatStore.newId(), 'message': message, 'body': m?.body ?? kept?.words, 'salt': m?.body == null ? kept?.salt : m!.salt, 'quiet': quiet});
  }

  Future<String?> unpin(String chat) => act('chat_pin', {'chat': chat, 'id': ChatStore.newId()});

  /// "Delete for everyone". Returns what went wrong, or null.
  Future<String?> deleteForAll(String id) => act('chat_delete', {'id': id}, then: () => store.goneForAll(id));

  /// Anything else that the server does. Afterwards the phone looks at once, so the change shows.
  Future<String?> act(String function, Map<String, dynamic> args, {void Function()? then}) async {
    try {
      final r = await api.call(function, args);
      if (r['ok'] != true) return '${r['message']}';
      then?.call();
      if (!_gone) await sync();
      return null;
    } on ChatOffline {
      return 'Couldn\'t reach AnchorClub. Check your connection and try again.';
    }
  }

  /// Opens a chat that the server may have already, like the one with the club. Its id, or what went wrong.
  Future<({String? id, String? problem})> openChat(String function, Map<String, dynamic> args) async {
    try {
      final r = await api.call(function, {'chat': ChatStore.newId(), ...args});
      if (r['ok'] != true) return (id: null, problem: '${r['message']}');
      if (!_gone) await sync();
      final id = r['id'] as String;
      return _gone || store.group(id) == null ? (id: null, problem: 'Couldn\'t reach AnchorClub. Check your connection and try again.') : (id: id, problem: null);
    } on ChatOffline {
      return (id: null, problem: 'Couldn\'t reach AnchorClub. Check your connection and try again.');
    }
  }

  /// Logs one of my phones out. For another one, its login ends at once.
  Future<String?> dropPhone(String id) => act('chat_phone_out', {'phone': id});

  void _tell() {
    if (!_gone) notifyListeners();
  }
}
