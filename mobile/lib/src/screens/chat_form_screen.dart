import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../chat/chat_api.dart';
import '../chat/chat_hub.dart';
import '../chat/chat_store.dart';
import '../element.dart';
import '../server_message.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_info_screen.dart';
import 'chat_parts.dart';
import 'chat_screen.dart';

const groupMax = 50;

/// Opens a group, or changes the name, colour and writers of [group].
class ChatFormScreen extends StatefulWidget {
  const ChatFormScreen({super.key, this.group});

  final ChatGroup? group;

  @override
  State<ChatFormScreen> createState() => _ChatFormScreenState();
}

class _ChatFormScreenState extends State<ChatFormScreen> {
  late final _name = TextEditingController(text: widget.group?.name);
  late int _colour = widget.group?.colour ?? 0;
  late String _who = widget.group?.who ?? 'all';
  final _people = <String, ChatPerson>{};

  /// Made once, so that a second try after a lost answer opens no second group.
  final _id = ChatStore.newId();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(ChatHub hub) async {
    final name = _name.text.trim(), old = widget.group;
    if (name.length < 2) return showMessage(context, 'Give the group a name (2 to 40 characters).');
    if (old == null && _people.isEmpty) return showMessage(context, 'Choose at least one person.');
    setState(() => _busy = true);
    final ok = await tell(
        context,
        old == null
            ? hub.sync!.act('chat_open', {'chat': _id, 'name': name, 'colour': _colour, 'who': _who, 'people': _people.keys.toList()})
            : hub.sync!.act('chat_edit', {'chat': old.id, 'name': name, 'colour': _colour, 'who': _who}),
        done: old == null ? 'Group opened.' : 'Saved.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) => Scaffold(
          appBar: AppBar(title: Text(widget.group == null ? 'Open a group' : 'Change this group')),
          body: PeoplePicker(
            hub: hub,
            chosen: _people,
            off: widget.group != null,
            top: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                  key: const Key('group-name'),
                  controller: _name,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Group name', hintText: 'For example, Tea circle', counterText: '')),
              const CardHeading('Picture colour'),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final (i, c) in AppColors.groups.indexed)
                  Semantics(
                    button: true,
                    selected: _colour == i,
                    label: AppColors.groupNames[i],
                    child: InkResponse(
                      key: Key('colour-$i'),
                      onTap: () => setState(() => _colour = i),
                      child: CircleAvatar(radius: 24, backgroundColor: c, child: _colour == i ? const Icon(Icons.check, color: Colors.white) : null),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
              const CardHeading('Who may write'),
              SegmentedButton<String>(
                key: const Key('group-who'),
                segments: const [ButtonSegment(value: 'all', label: Text('Everyone')), ButtonSegment(value: 'staff', label: Text('Staff only'))],
                selected: {_who},
                onSelectionChanged: (v) => setState(() => _who = v.first),
              ),
              const SizedBox(height: 14),
            ]),
            onChanged: () => setState(() {}),
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton(
                key: const Key('group-save'), onPressed: _busy ? null : () => _save(hub), child: Text(widget.group == null ? 'Open group' : 'Save')),
          ),
        ),
      );
}

/// Adds people to a group that is open already.
class ChatAddScreen extends StatefulWidget {
  const ChatAddScreen(this.chat, {super.key});

  final String chat;

  @override
  State<ChatAddScreen> createState() => _ChatAddScreenState();
}

class _ChatAddScreenState extends State<ChatAddScreen> {
  final _people = <String, ChatPerson>{};
  bool _busy = false;

  Future<void> _add(ChatHub hub) async {
    setState(() => _busy = true);
    final ok = await tell(context, hub.sync!.act('chat_add', {'chat': widget.chat, 'people': _people.keys.toList()}), done: 'Added ${peopleOf(_people.length)}.');
    // The server keeps no pictures, so the new people get it from here. If this fails they see the group's letter.
    final picture = ok && hub.filesOn ? hub.store?.group(widget.chat)?.picture : null;
    if (picture != null) await sendPicture(hub, widget.chat, picture, quiet: true);
    // The same for the pinned message.
    final pin = ok && hub.pinOn ? hub.store?.pinned(widget.chat) : null;
    if (pin != null) await hub.sync!.pin(widget.chat, pin.id, quiet: true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) => Scaffold(
          appBar: AppBar(title: const Text('Add people')),
          body: PeoplePicker(
            hub: hub,
            chosen: _people,
            inside: {for (final p in hub.store!.people(widget.chat)) p.id},
            top: const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('They see messages from now on.')),
            onChanged: () => setState(() {}),
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton(
                key: const Key('people-add'), onPressed: _busy || _people.isEmpty ? null : () => _add(hub), child: const Text('Add')),
          ),
        ),
      );
}

/// Staff choose one person to write to.
class ChatOneScreen extends StatefulWidget {
  const ChatOneScreen({super.key});

  @override
  State<ChatOneScreen> createState() => _ChatOneScreenState();
}

class _ChatOneScreenState extends State<ChatOneScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => ChatGuard(
        builder: (context, hub) => Scaffold(
          appBar: AppBar(title: const Text('Write to one person')),
          body: PeoplePicker(
            hub: hub,
            chosen: const {},
            onChanged: () {},
            top: const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Only the two of you read what you write. They see your name.')),
            onPick: (p) async {
              if (_busy) return;
              _busy = true;
              final nav = Navigator.of(context), r = await hub.sync!.openChat('chat_direct', {'person': p.id});
              _busy = false;
              if (!context.mounted) return;
              if (r.id == null) return showMessage(context, r.problem!);
              await nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => ChatScreen(r.id!)));
            },
          ),
        ),
      );
}

String peopleOf(int n) => n == 1 ? '1 person' : '$n people';

/// Finds members by name, Earth Card ID No. or element, 50 at a time, and ticks them.
class PeoplePicker extends StatefulWidget {
  const PeoplePicker({super.key, required this.hub, required this.chosen, required this.onChanged, this.inside = const {}, this.top, this.off = false, this.onPick});

  /// Only one person: a tap picks them.
  final void Function(ChatPerson person)? onPick;

  final ChatHub hub;
  final Map<String, ChatPerson> chosen;
  final VoidCallback onChanged;

  /// People who are in the group already. They aren't shown.
  final Set<String> inside;
  final Widget? top;

  /// Only [top], no people.
  final bool off;

  @override
  State<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<PeoplePicker> {
  final _words = TextEditingController();
  Timer? _wait;
  int _run = 0;
  List<ChatPerson>? _found;
  bool _more = false;
  String? _problem;

  /// The opener counts too, so one place less for a new group.
  int get _room => groupMax - (widget.inside.isEmpty ? 1 : widget.inside.length) - widget.chosen.length;

  @override
  void initState() {
    super.initState();
    if (!widget.off) _find();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _words.dispose();
    super.dispose();
  }

  Future<List<ChatPerson>?> _ask({String? words, String? element, String? after}) async {
    try {
      final r = await widget.hub.api.call('chat_people_find', {'words': words, 'element': element, 'after': after});
      if (r['ok'] != true) {
        _problem = '${r['message']}';
        return null;
      }
      _problem = null;
      return [for (final p in (r['people'] as List).cast<Map<String, dynamic>>()) ChatPerson.fromJson(p)];
    } on ChatOffline {
      _problem = noConnection;
      return null;
    }
  }

  static String _after(ChatPerson p) => p.name.toLowerCase() + p.id;

  Future<void> _find({bool next = false}) async {
    final run = ++_run, words = _words.text.trim();
    final r = await _ask(words: words.isEmpty ? null : words, after: next && _found!.isNotEmpty ? _after(_found!.last) : null);
    if (run != _run || !mounted) return;
    setState(() {
      if (r == null) return;
      _found = [if (next) ..._found!, ...r];
      _more = r.length == groupMax;
    });
  }

  Future<void> _addElement(ClubElement e) async {
    var added = 0;
    String? after;
    while (true) {
      final r = await _ask(element: e.name, after: after);
      if (!mounted) return;
      if (r == null) return showMessage(context, _problem!);
      for (final p in r) {
        if (widget.inside.contains(p.id) || widget.chosen.containsKey(p.id)) continue;
        if (_room <= 0) {
          widget.onChanged();
          return showMessage(context, 'A group has $groupMax people at most. Added $added, and there are more.');
        }
        widget.chosen[p.id] = p;
        added++;
      }
      if (r.length < groupMax) break;
      after = _after(r.last);
    }
    widget.onChanged();
    showMessage(context, added == 0 ? 'Nobody new of ${e.label}.' : 'Chose ${peopleOf(added)} of ${e.label}. This happens once: later members aren\'t added by themselves.');
  }

  void _toggle(ChatPerson p) {
    if (widget.chosen.remove(p.id) == null) {
      if (_room <= 0) return showMessage(context, 'A group has $groupMax people at most.');
      widget.chosen[p.id] = p;
    }
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    // Whoever was chosen and isn't in this search stays in sight, on top.
    final found = [...?_found?.where((p) => !widget.inside.contains(p.id))], ids = {for (final p in found) p.id};
    final rows = [...widget.chosen.values.where((p) => !ids.contains(p.id)), ...found];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: widget.off ? 1 : rows.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) return widget.off ? widget.top! : _head();
        if (i <= rows.length) {
          final p = rows[i - 1], on = widget.chosen.containsKey(p.id);
          return Material(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: MergeSemantics(
                child: PersonRow(p,
                    key: Key('pick-${p.id}'),
                    note: p.registered == null || p.registered == p.name ? null : 'Registered: ${p.registered}',
                    onTap: () => widget.onPick == null ? _toggle(p) : widget.onPick!(p),
                    right: widget.onPick != null ? const Icon(Icons.chevron_right, color: AppColors.mute) : Checkbox(value: on, onChanged: (_) => _toggle(p))),
              ),
            ),
          );
        }
        if (_problem != null) return NoticeCard(_problem!, icon: Icons.cloud_off_outlined, action: 'Try again', onAction: _find);
        if (_found == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
        if (_more) return TextButton(onPressed: () => _find(next: true), child: const Text('Show more'));
        return rows.isEmpty ? const Padding(padding: EdgeInsets.all(16), child: Text('Nobody found.', textAlign: TextAlign.center)) : const SizedBox();
      },
    );
  }

  Widget _head() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ?widget.top,
        if (widget.onPick == null) ...[
          const CardHeading('Choose everyone of an element (once)'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in ClubElement.values)
              ActionChip(
                  key: Key('element-${e.name}'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  avatar: ExcludeSemantics(child: ElementCoin(e, size: 22)),
                  label: Text(e.label),
                  onPressed: () => _addElement(e)),
          ]),
          CardHeading('People: ${widget.chosen.length} chosen, $groupMax at most'),
        ],
        TextField(
          key: const Key('people-words'),
          controller: _words,
          decoration: const InputDecoration(labelText: 'Name or Earth Card ID No.', prefixIcon: Icon(Icons.search)),
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 400), _find);
          },
        ),
        const SizedBox(height: 8),
      ]);
}
