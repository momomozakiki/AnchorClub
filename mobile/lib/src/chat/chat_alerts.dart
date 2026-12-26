import 'dart:async';

import 'chat_api.dart';
import 'chat_store.dart';
import 'chat_words.dart' show alertsBlocked;
import 'phone_alerts.dart';

/// The member's choice about alerts, and what the server and the phone say to it (database step 025).
class ChatAlerts {
  ChatAlerts(this.phone, this._api, this._changed);

  final PhoneAlerts phone;
  final ChatApi _api;
  final void Function() _changed;

  ChatStore? _store;
  final _subs = <StreamSubscription<String>>[];
  bool _asked = false;
  int _run = 0;
  Future<void> _forgetting = Future.value();

  /// The club has alerts, and this app can show them.
  bool here = false;

  /// The member wants them, but the phone doesn't let the app show any.
  bool blocked = false;

  /// The group whose alert was tapped, until its chat is on the screen.
  String? tapped;
  DateTime _tappedAt = DateTime(0);

  String? get _note => _store?.note('alerts');
  bool get on => _note == 'on';

  /// The member hasn't said yes or no yet.
  bool get undecided => here && _note == null;

  /// The chats are open on this phone, perhaps without a connection.
  Future<void> start(ChatStore store) async {
    _store = store;
    final run = ++_run;
    if (!await phone.possible || run != _run) return;
    unawaited(phone.clear());
    void open(String? group) {
      if (group == null || run != _run) return;
      tapped = group;
      _tappedAt = DateTime.now();
      _changed();
    }

    _subs
      ..add(phone.taps.listen(open))
      ..add(phone.newAddress.listen((a) => on && here ? _tell(a) : null));
    open(await phone.openedWith);
  }

  /// The server knows this phone by now. Called at every change; it asks once, and again after a lost connection.
  Future<void> connected() async {
    if (_asked || _store == null) return;
    _asked = true;
    final run = _run;
    if (!await phone.possible || run != _run) return;
    await _forgetting; // of the member before: else this one's number would go with it
    if (run != _run) return;
    blocked = on && !await phone.allowed;
    if (run != _run) return;
    await _tell(on && !blocked ? await phone.address() : null);
  }

  /// The member's app at Google, or null for no alerts. False when the server didn't take it.
  Future<bool> _tell(String? address) async {
    final store = _store, run = _run;
    if (store == null) return false;
    try {
      final r = await _api.call('chat_alert_set', {'phone': store.phoneId, 'address': address});
      if (run != _run) return false;
      final ok = r['ok'] == true;
      if (here != (ok && r['on'] == true)) {
        here = !here;
        _changed();
      }
      return ok;
    } on ChatOffline {
      if (run == _run) _asked = false;
      return false;
    }
  }

  /// Turns alerts on or off. Returns what stands in the way, or null.
  Future<String?> set(bool on) async {
    final store = _store;
    if (store == null) return null;
    if (on) {
      if (!await phone.ask()) {
        blocked = this.on;
        return alertsBlocked;
      }
      final address = await phone.address();
      if (address == null || !await _tell(address)) return 'Alerts can\'t be turned on right now. Check your connection and try again.';
    }
    if (store != _store) return null;
    store.setNote('alerts', on ? 'on' : 'off');
    blocked = false;
    _changed();
    if (!on) {
      await _tell(null);
      await phone.forget();
    }
    return null;
  }

  /// The app is in front again.
  void back() {
    if (_store == null) return;
    unawaited(phone.possible.then((yes) => yes ? phone.clear() : null));
    if (blocked) _asked = false; // perhaps the member was in the phone's settings
  }

  /// The tapped group, once it is on this phone. A new group may take a moment; after a minute nobody waits for it any more.
  String? take(bool Function(String group) known) {
    final t = tapped;
    if (t == null) return null;
    if (DateTime.now().difference(_tappedAt) > const Duration(minutes: 1)) tapped = null;
    if (!known(t)) return null;
    tapped = null;
    return t;
  }

  /// Logged out, or chat was turned off: whoever uses the phone next gets no alerts of this member.
  void stop({bool forget = true}) {
    _run++;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    try {
      if (forget && on) _forgetting = phone.forget();
    } catch (_) {
      // Its database is damaged in this very moment. The server doesn't tell a phone whose login ended.
    }
    _store = null;
    _asked = here = blocked = false;
    tapped = null;
  }
}
