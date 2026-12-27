import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import 'adts.dart';
import 'chat_alerts.dart';
import 'chat_api.dart';
import 'chat_box.dart';
import 'chat_store.dart';
import 'chat_sync.dart';
import 'phone_alerts.dart';
import 'phone_files.dart';
import 'phone_lock.dart';
import 'phone_sound.dart';
import 'voice.dart';

/// [names]: may see who sent a report.
typedef ChatRights = ({bool staff, bool openGroups, bool moderate, bool settings, bool names});
const ChatRights noChatRights = (staff: false, openGroups: false, moderate: false, settings: false, names: false);

/// Chat for the whole app: opens the member's store, talks to the server while the app is in front, and knows whether the chats are
/// locked. The screens listen to it and never touch the files themselves.
class ChatHub extends ChangeNotifier with WidgetsBindingObserver {
  ChatHub(this.api, {required this._member, this.box = const ChatBox(), this.lock = const PhoneLock(), this.phoneFiles = const PhoneFiles(), PhoneMic? mic, PhoneSpeaker? speaker, PhoneAlerts phoneAlerts = const PhoneAlerts(), this._now = DateTime.now}) {
    WidgetsBinding.instance.addObserver(this);
    alerts = ChatAlerts(phoneAlerts, api, _changed);
    recorder = VoiceRecorder(mic ?? PhoneMic());
    player = VoicePlayer(speaker ?? PhoneSpeaker());
  }

  final ChatApi api;
  final ChatBox box;
  final PhoneLock lock;
  final PhoneFiles phoneFiles;
  late final ChatAlerts alerts;

  /// Voice messages: one recording and one sound at a time, in the whole app.
  late final VoiceRecorder recorder;
  late final VoicePlayer player;
  final _lengths = <String, Duration>{};

  /// How long a voice message on this phone really is, counted in its frames.
  Duration lengthOf(ChatFile f) => _lengths[f.print] ??= f.file.existsSync() ? soundOf(f.file.readAsBytesSync()).length : f.said;
  final String? Function() _member;
  final DateTime Function() _now;

  /// What the member may do here, from the server. Nothing while it hasn't answered; the server checks again anyway.
  ChatRights rights = noChatRights;

  /// Null until the store is open.
  ChatSync? sync;
  ChatStore? get store => sync?.store;
  String get me => sync!.store.me;

  /// Why chat can't open on this phone, or null.
  String? problem;

  /// The phone lost the key to older chats. They are set aside, and chat starts empty.
  bool lost = false;

  /// Phones that were added since the member last looked here (F14).
  List<Map<String, dynamic>> newPhones = [];

  /// True until the member shows that the phone is theirs, when they turned the lock on.
  bool locked = false;

  List<ChatGroup> groups = [];
  /// What the club set for this member: a pause, a stop, rules to say yes to (database step 024). Kept on the phone, so it also counts offline.
  Map<String, dynamic> care = {};
  bool get paused => care['paused'] == true;

  /// Why nobody, or this member, can write anywhere right now.
  String? get halt => care['halt'] as String?;

  /// The chat rules this member hasn't said yes to: rev and text.
  Map<String, dynamic>? get rules => (care['rules'] as Map?)?.cast<String, dynamic>();
  String? get contact => care['contact'] as String?;
  /// The club has photos and documents turned on (database step 028).
  bool get filesOn => (care['files'] as Map?)?['on'] == true;
  bool get voiceOn => (care['files'] as Map?)?['voice'] == true;
  /// The club chat and one to one are on (database step 030), and whether I may write to one person.
  bool get talkOn => (care['talk'] as Map?)?['on'] == true;
  bool get mayWriteToOne => (care['talk'] as Map?)?['may'] == true;

  /// Members write to each other (database step 033). A chat with somebody of the staff in it goes by [talkOn].
  bool get membersOn => (care['talk'] as Map?)?['members'] == true;
  bool mayWriteTo(ChatPerson p) => mayWriteToOne && (p.staff || rights.staff ? talkOn : membersOn);

  /// The chat with one person that both can write in, or null.
  String? talkWith(String person) => groups.where((g) => g.sort == 'direct' && g.state == 'open' && store!.people(g.id).any((p) => p.id == person)).firstOrNull?.id;

  /// Members have a chat with the club; staff answer it.
  bool get mayWriteToClub => talkOn && !rights.staff;

  /// Editing, names with @ and the pinned message (database step 031), each with its own switch.
  bool _more(String k) => (care['more'] as Map?)?[k] == true;
  bool get editOn => _more('edit');
  bool get mentionOn => _more('mention');
  bool get pinOn => _more('pin');
  int get reports => (care['reports'] as num?)?.toInt() ?? 0;

  /// The server sends the number of open reports only to who may handle them.
  bool get handlesReports => care['reports'] != null;
  List<Map<String, dynamic>> get blocked => ((care['blocked'] as List?) ?? const []).cast<Map<String, dynamic>>();
  bool isBlocked(String? id) => id != null && blocked.any((b) => b['id'] == id);

  int get unread => groups.fold(0, (n, g) => n + (g.isIn ? g.unread : 0));

  /// The groups whose chats are open on the screen.
  final showing = <String>{};

  /// What was typed and not sent, by group. Only until the app closes.
  final drafts = <String, String>{};

  int _run = 0;
  bool _front = true;
  bool _asking = false;
  DateTime? _left;

  /// Going away for a moment, to copy something, doesn't lock.
  static const lockAfter = Duration(minutes: 1);

  /// Opens the member's chats. Does nothing when they are open already.
  Future<void> start() async {
    final member = _member();
    if (member == null || sync != null && me == member) return;
    if (_opening == member) return;
    _close();
    final run = _run;
    _opening = member;
    problem = null;
    try {
      final o = await box.open(member);
      if (run != _run) return o.store.close(); // logged out meanwhile
      lost = o.lost;
      sync = ChatSync(o.store, api, phoneName: Platform.isIOS ? 'iPhone' : 'Android phone', reopen: o.reopen)..addListener(_changed);
      locked = store!.note('lock') == 'on';
      unawaited(alerts.start(store!));
      _changed();
      if (_front) sync!.wake();
    } on ChatStoreTooNew {
      problem = 'Your chats were saved by a newer version of the app. Update the app to read them.';
    } on ChatNoKeyStore {
      problem = 'This phone can\'t keep your chats safely right now. Restart the phone and try again.';
    } catch (e, s) {
      problem = 'Your chats can\'t be opened right now. Close the app and open it again.';
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'chat'));
    } finally {
      if (run == _run) {
        _opening = null;
        notifyListeners();
      }
    }
  }

  String? _opening;

  /// Without a connection the app can't ask whether chat is on. What is on this phone can still be read.
  Future<void> startOld() async {
    final member = _member();
    if (member != null && sync == null && await box.has(member)) await start();
  }

  void _close({bool forget = true}) {
    _run++;
    _opening = null;
    alerts.stop(forget: forget);
    recorder.stopNow();
    unawaited(player.stop());
    _lengths.clear();
    final s = sync;
    sync = null;
    s?.removeListener(_changed);
    s?.dispose();
    try {
      s?.store.close();
    } catch (_) {
      // Damaged in this very moment: it is put right at the next start.
    }
    groups = [];
    newPhones = [];
    drafts.clear();
    care = {};
    locked = lost = false;
    problem = null;
  }

  /// At log out, or when the club turned chat off. The chats stay on the phone, and only this account can open them again.
  void stop() {
    if (sync == null && _opening == null && problem == null) return;
    _close();
    notifyListeners();
  }

  /// "Remove them" at log out. Tells the server too, so that no message waits for this phone.
  Future<void> removeAll() async {
    final member = _member();
    final phone = store?.phoneId;
    if (phone != null) {
      sync!.sleep();
      try {
        await api.call('chat_phone_out', {'phone': phone});
      } on ChatOffline {
        // The server forgets the phone by itself after 90 days, or the member logs it out from the next one.
      }
    }
    _close();
    if (member != null) await box.remove(member);
    notifyListeners();
  }

  void _changed() {
    final s = sync;
    if (s == null) return;
    try {
      final saved = s.store.note('care');
      care = saved == null ? {} : jsonDecode(saved) as Map<String, dynamic>;
      groups = s.store.groups;
      _lookAtPhones(s);
      if (s.state == ChatState.open) unawaited(alerts.connected());
    } catch (_) {
      // The database is being put back; the next change draws it.
    }
    notifyListeners();
  }

  void _lookAtPhones(ChatSync s) {
    if (s.state != ChatState.open && s.state != ChatState.shut || s.phones.isEmpty) return;
    final saved = s.store.note('phones');
    if (saved == null) {
      second = s.phones.length > 1;
      return s.store.setNote('phones', jsonEncode([for (final p in s.phones) p['id']]));
    }
    final known = (jsonDecode(saved) as List).toSet();
    newPhones = [for (final p in s.phones) if (p['this'] != true && !known.contains(p['id'])) p];
  }

  /// This is the member's second phone: their older chats stay on the first.
  bool second = false;

  /// "OK" under "A new phone was added".
  void phonesSeen() {
    store?.setNote('phones', jsonEncode([for (final p in sync!.phones) p['id']]));
    newPhones = [];
    notifyListeners();
  }

  bool get understood => store?.note('notice') == 'read';
  void understand() {
    store?.setNote('notice', 'read');
    lost = false;
    notifyListeners();
  }

  // ---------- the lock

  bool get lockOn => store?.note('lock') == 'on';

  /// Turns the lock on or off. Returns what stands in the way, or null.
  Future<String?> setLock(bool on) async {
    if (on && await lock.ready != true) return 'Set a screen lock in your phone\'s own settings first.';
    if (!await _ask(on ? 'Turn on the chat lock' : 'Turn off the chat lock')) return 'Nothing was changed.';
    store?.setNote('lock', on ? 'on' : 'off');
    notifyListeners();
    return null;
  }

  /// Asks the phone's owner to show that it is them.
  Future<void> unlock() async {
    // The member took the phone's own lock off: then there is nothing to ask for, and the chats must not stay shut for ever.
    if (await _ask('Open your chats') || await lock.ready == false) {
      locked = false;
      notifyListeners();
    }
  }

  Future<bool> _ask(String why) async {
    if (_asking) return false;
    _asking = true;
    try {
      return await lock.open(why);
    } finally {
      _asking = false;
      _left = null; // the phone's own window may count as leaving the app
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _front = true;
        final left = _left;
        _left = null;
        if (left != null && !_asking && lockOn && _now().difference(left) >= lockAfter) locked = true;
        alerts.back();
        sync?.wake();
        notifyListeners();
      case AppLifecycleState.paused || AppLifecycleState.hidden || AppLifecycleState.detached:
        _front = false;
        _left ??= _now();
        // Never on in the back: iPhones can lose what was said before, and Android gives silence. What was said is kept.
        unawaited(recorder.stop());
        unawaited(player.pause());
        sync?.sleep();
      case AppLifecycleState.inactive:
        break; // still on the screen, for example under the notification shade
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close(forget: false);
    recorder.dispose();
    player.dispose();
    super.dispose();
  }
}
