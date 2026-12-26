import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'adts.dart';
import 'chat_store.dart';
import 'phone_sound.dart';

/// Records one voice message at a time (docs/chat.md section 8). The sound goes straight into a file of the chat's own folder. Whatever stops it, what was
/// said so far stays there until the member sends or deletes it.
class VoiceRecorder extends ChangeNotifier {
  VoiceRecorder(this._mic);
  final PhoneMic _mic;

  static const longest = Duration(minutes: 2), shortest = Duration(seconds: 1), warnAt = Duration(minutes: 1, seconds: 50);

  /// The chat that is being spoken to, or null.
  String? chat;
  Duration length = Duration.zero;

  /// How loud it is now, 0 to 1.
  double level = 0;

  /// Why it stopped by itself, for the screen to say once.
  String? note;

  ChatStore? Function()? _store;
  VoiceDraft? _draft;
  RandomAccessFile? _file;
  FrameCounter _count = FrameCounter();
  final _listening = <StreamSubscription<Object?>>[];
  Completer<void>? _drained;
  double _loudest = 0;
  bool _busy = false, _gone = false;

  /// Returns why it can't, or null.
  Future<String?> start(ChatStore? Function() openStore, String to) async {
    if (chat != null || _busy) return null;
    _busy = true;
    try {
      if (!await _mic.allowed()) return 'AnchorClub can\'t use the microphone. Allow it in the phone\'s settings, under Apps.';
      final store = openStore();
      if (_gone || store == null) return null;
      final d = store.startDraft(to);
      final Stream<Uint8List> sound;
      try {
        _file = d.file.openSync(mode: FileMode.write);
        sound = await _mic.start();
      } on FileSystemException {
        store.dropDraft(d.id);
        return 'This phone is full. Make some room, and try again.';
      } catch (_) {
        _file?.closeSync();
        store.dropDraft(d.id);
        return 'The microphone is busy. End your call or close the other app, and try again.';
      }
      _store = openStore;
      _draft = d;
      chat = to;
      length = Duration.zero;
      level = _loudest = 0;
      note = null;
      _count = FrameCounter();
      final drained = _drained = Completer<void>();
      _listening
        ..add(sound.listen(_piece, onError: (Object _) => _byItself(null), onDone: () {
          if (!drained.isCompleted) drained.complete();
        }))
        ..add(_mic.taken.listen((_) => _byItself('The recording stopped. What you said is kept.')))
        ..add(_mic.level.listen((x) {
          level = x;
          _loudest = max(_loudest, x);
          notifyListeners();
        }, onError: (Object _) {}));
      return null;
    } finally {
      _busy = false;
      if (!_gone) notifyListeners();
    }
  }

  void _piece(Uint8List b) {
    final f = _file;
    if (f == null) return;
    final whole = _count.add(b, until: longest);
    try {
      if (whole.isNotEmpty) f.writeFromSync(whole);
    } on FileSystemException {
      return _byItself('This phone is full. What you said so far is kept.');
    }
    length = _count.length;
    // Counted in frames, not by a clock: another frame wouldn't fit.
    if (longest - length < const Duration(milliseconds: 130)) return _byItself('Two minutes is the longest. Send it or delete it.');
    if (!_gone) notifyListeners();
  }

  void _byItself(String? why) {
    if (chat == null || _stopping != null) return;
    note = why ?? 'The recording stopped. What you said is kept.';
    unawaited(stop());
  }

  Future<VoiceDraft?>? _stopping;

  /// Stops, and keeps it as unsent. Null when there was nothing to keep: shorter than a second.
  Future<VoiceDraft?> stop() => _stopping ??= _stop().whenComplete(() => _stopping = null);

  Future<VoiceDraft?> _stop() async {
    final d = _draft;
    if (d == null) return null;
    try {
      await _mic.stop();
      // The last pieces come after the stop.
      await _drained?.future.timeout(const Duration(milliseconds: 700), onTimeout: () {});
    } catch (_) {
      // The phone has taken the microphone already.
    }
    if (_draft?.id != d.id) return null; // ended meanwhile, at a log out
    _end();
    final kept = _store?.call()?.endDraft(d.id, shortest: shortest);
    if (kept == null) {
      note = 'Tap, speak, and tap Send.';
    } else if (_loudest == 0) {
      note = 'No sound was heard. Listen to it before you send it.';
    }
    if (!_gone) notifyListeners();
    return kept;
  }

  /// "Cancel": nothing of it stays.
  Future<void> cancel() async {
    final d = _draft;
    if (d == null) return;
    final off = _mic.stop().catchError((Object _) {});
    _end();
    _store?.call()?.dropDraft(d.id);
    if (!_gone) notifyListeners();
    await off;
  }

  /// At once, because the chats are being closed. What was said is offered the next time.
  void stopNow() {
    final d = _draft;
    if (d == null) return;
    unawaited(_mic.stop().catchError((Object _) {}));
    _end();
    _store?.call()?.endDraft(d.id, shortest: shortest);
  }

  void _end() {
    for (final l in _listening) {
      unawaited(l.cancel());
    }
    _listening.clear();
    try {
      _file
        ?..flushSync()
        ..closeSync();
    } on FileSystemException {
      // What is in the file is trimmed to its last whole frame anyway.
    }
    _file = null;
    _draft = null;
    chat = null;
    level = 0;
  }

  /// The words for the screen, once.
  String? takeNote() {
    final n = note;
    note = null;
    return n;
  }

  @override
  void dispose() {
    _gone = true;
    if (_draft != null) unawaited(_mic.stop().catchError((Object _) {}));
    _end();
    _mic.dispose();
    super.dispose();
  }
}

/// Plays voice messages, one at a time. It remembers the place in each one, and the speed.
class VoicePlayer extends ChangeNotifier {
  VoicePlayer(this._speaker) {
    _on = _speaker.state.listen(_heard);
  }
  final PhoneSpeaker _speaker;
  late final StreamSubscription<Playing> _on;

  static const speeds = [1.0, 1.5, 2.0];

  /// What plays or was paused: a message's id, a recording's, or a report's.
  String? id;
  bool playing = false;
  Duration _at = Duration.zero, _length = Duration.zero;
  double speed = 1;
  final _places = <String, Duration>{};

  Duration at(String what) => what == id ? _at : _places[what] ?? Duration.zero;
  bool isPlaying(String what) => what == id && playing;

  /// Play, pause, go on. Returns why it can't, or null.
  Future<String?> toggle(String what, File file, Duration length) async {
    if (what == id) {
      playing ? await _speaker.pause() : await _speaker.resume();
      return null;
    }
    _keepPlace();
    id = what;
    _length = length;
    _at = _places[what] ?? Duration.zero;
    playing = true;
    notifyListeners();
    try {
      await _speaker.play(file, from: _at, speed: speed);
      return null;
    } catch (_) {
      if (id == what) {
        id = null;
        playing = false;
        notifyListeners();
      }
      return 'This voice message can\'t be played on this phone.';
    }
  }

  void _keepPlace() {
    final old = id;
    if (old != null) _places[old] = _at;
  }

  void _heard(Playing p) {
    if (id == null) return;
    if (p.done) {
      _places.remove(id);
      id = null;
      _at = Duration.zero;
      playing = false;
      unawaited(_speaker.stop());
    } else {
      _at = p.at > _length ? _length : p.at;
      playing = p.on;
    }
    notifyListeners();
  }

  Future<void> seek(String what, Duration to) async {
    if (what != id) {
      _places[what] = to;
    } else {
      _at = to;
      await _speaker.seek(to);
    }
    notifyListeners();
  }

  Future<void> nextSpeed() async {
    speed = speeds[(speeds.indexOf(speed) + 1) % speeds.length];
    notifyListeners();
    await _speaker.speed(speed);
  }

  /// Leaving the app, recording, a file that goes.
  Future<void> pause() async {
    if (id == null || !playing) return;
    playing = false;
    notifyListeners();
    await _speaker.pause();
  }

  Future<void> stop() async {
    if (id == null) return;
    _keepPlace();
    id = null;
    playing = false;
    notifyListeners();
    await _speaker.stop();
  }

  @override
  void dispose() {
    unawaited(_on.cancel());
    _speaker.dispose();
    super.dispose();
  }
}
