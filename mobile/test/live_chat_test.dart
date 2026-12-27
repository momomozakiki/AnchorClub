import 'dart:convert';
import 'dart:io';

import 'package:anchorclub_mobile/src/chat/chat_api.dart';
import 'package:anchorclub_mobile/src/chat/chat_store.dart';
import 'package:anchorclub_mobile/src/chat/chat_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The app's own chat code against a throwaway project with Supabase's real programs, live signals included.
/// Skipped unless supabase/tests/run_chat_app_tests.sh starts it (it sets GATE_PORT and ANON).
void main() {
  final port = Platform.environment['GATE_PORT'], anon = Platform.environment['ANON'];
  final skip = port == null || anon == null ? 'needs supabase/tests/run_chat_app_tests.sh' : null;

  test('two phones and an admin, over the real server', () async {
    final base = Directory.systemTemp.createTempSync('livechat');
    Future<(SupabaseClient, ChatSync)> phone(String mail, String name) async {
      final c = SupabaseClient('http://127.0.0.1:$port', anon!, authOptions: const AuthClientOptions(autoRefreshToken: false));
      await c.auth.signInWithPassword(email: mail, password: 'Test-pass-1234');
      final dir = Directory('${base.path}/$name'), key = ChatStore.newKey(), me = c.auth.currentUser!.id;
      ChatStore open() => ChatStore.open(dir, key, me);
      return (c, ChatSync(open(), SupabaseChatApi(c), phoneName: name, reopen: open));
    }

    List<String?> words(ChatSync s, String chat) => [for (final m in s.store.messages(chat, limit: 999)) if (m.kind == 'text') m.body];
    Future<void> until(bool Function() done, String what) async {
      final end = DateTime.now().add(const Duration(seconds: 10));
      while (!done()) {
        if (DateTime.now().isAfter(end)) fail('Waited 10 seconds for: $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    final (_, admin) = await phone('gallen@demo.test', 'Gallen');
    final (amyClient, amy) = await phone('amy@demo.test', 'Amy');
    final (_, bob) = await phone('bob@demo.test', 'Bob');
    for (final p in [admin, amy, bob]) {
      p.wake();
    }
    await until(() => [admin, amy, bob].every((p) => p.state == ChatState.open), 'three phones');
    // The chat rules (step 024) come with the first pull, and nobody writes before they said yes.
    final rules = (jsonDecode(amy.store.note('care')!) as Map)['rules'] as Map;
    expect(rules['text'], contains('Be kind'));
    for (final p in [admin, amy, bob]) {
      expect(await p.act('chat_agree', {'rev': rules['rev']}), isNull);
    }

    final club = ChatStore.newId();
    expect(await admin.act('chat_open', {'chat': club, 'name': 'Live club', 'colour': 1, 'who': 'all', 'people': [amy.store.me, bob.store.me]}), isNull);
    await until(() => amy.store.group(club) != null && bob.store.group(club) != null, 'the group on both phones, by signal alone');
    expect(amy.store.people(club).map((p) => p.name), containsAll(['Gallen Tan', 'Amy Four', 'Bob Five']));

    final watch = Stopwatch()..start();
    final id = amy.send(club, 'Hello from Amy 👋');
    await until(() => words(bob, club).contains('Hello from Amy 👋'), 'the message on the other phone');
    // ignore: avoid_print
    print('From one phone to the other: ${watch.elapsedMilliseconds} ms');
    expect(amy.store.message(id)!.state, 'sent');

    bob.send(club, 'Hello Amy', replyTo: id);
    await until(() => words(amy, club).length == 2, 'the answer');
    expect(amy.store.messages(club).last.replyTo, id);
    bob.read(club);
    await until(() => bob.store.readToTell.isEmpty, 'read');
    // Alerts: the address is kept, and nothing is offered while the club has no sender (supabase/tests/run_chat_alert_tests.sh has the rest).
    expect(await SupabaseChatApi(amyClient).call('chat_alert_set', {'phone': amy.store.phoneId, 'address': 'a-number-at-google'}), {'ok': true, 'on': false});
    final seen = await SupabaseChatApi(amyClient).call('chat_seen', {'chat': club});
    expect((seen['people'] as List).cast<Map>().firstWhere((p) => p['id'] == bob.store.me)['read'], amy.store.group(club)!.lastNo);

    expect(await amy.deleteForAll(id), isNull);
    await until(() => bob.store.message(id)!.body == null, 'the delete');

    // In the back nothing comes in; back in front it catches up.
    bob.sleep();
    for (var i = 0; i < 10; i++) {
      amy.send(club, 'While you were away $i');
    }
    await until(() => amy.store.outbox.isEmpty, '10 sent');
    bob.wake();
    await until(() => words(bob, club).where((w) => w != null && w.startsWith('While')).length == 10, '10 received');
    expect(words(bob, club).whereType<String>().skip(1).toList(), [for (var i = 0; i < 10; i++) 'While you were away $i']);

    // Photos and documents, through the real storage: they arrive, and nothing stays behind.
    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, ...List.generate(200000, (i) => i * 7 % 251), 0xff, 0xd9]), sum = ChatStore.printOf(photo);
    final about = {'print': sum, 'type': 'image/jpeg', 'size': photo.length, 'w': 40, 'h': 30, 'preview': 'QUJD'};
    amy.store.keepFile(sum, 'image/jpeg', photo);
    watch.reset();
    final pic = amy.sendFile(club, about, body: 'A photo');
    await until(() => bob.store.file(pic)?.here == true && admin.store.file(pic)?.here == true, 'the photo on both other phones');
    debugPrint('A photo of 200 KB on both phones: ${watch.elapsedMilliseconds} ms');
    expect(bob.store.file(pic)!.file.readAsBytesSync(), photo);
    final api = SupabaseChatApi(amyClient);
    await until(() => bob.store.filesToTell.isEmpty && admin.store.filesToTell.isEmpty, 'both have said so');
    // Fetched and thrown away: the storage is empty after the next look.
    final pdf = Uint8List.fromList([...'%PDF-1.7 '.codeUnits, ...List.filled(3000000, 65)]), paper = ChatStore.printOf(pdf);
    bob.store.keepFile(paper, 'application/pdf', pdf);
    final doc = bob.sendFile(club, {'print': paper, 'type': 'application/pdf', 'size': pdf.length, 'name': 'Rules.pdf'});
    await until(() => amy.store.file(doc) != null, 'the document\'s message');
    expect([amy.store.file(doc)!.state, amy.store.message(doc)!.fileName], ['waiting', 'Rules.pdf']);
    expect(await amy.files.fetch(doc), isNull);
    expect(amy.store.file(doc)!.here, isTrue);
    // Erased, and asked for again: Amy's phone brings the photo once more.
    expect(bob.store.eraseFile(sum), isTrue);
    expect(await bob.files.fetch(pic), isNull);
    await until(() => bob.store.file(pic)!.here, 'the photo, asked for again');
    // A voice message: noise with the headers of real sound.
    final spoken = Uint8List.fromList([for (var i = 0; i < 100; i++) ...[0xff, 0xf1, 0x58, 0x40, 16, 0x1f, 0xfc, ...List.filled(121, i)]]);
    final draft = amy.store.startDraft(club);
    draft.file.writeAsBytesSync(spoken);
    amy.store.endDraft(draft.id);
    expect(amy.sendDraft(draft.id), isTrue);
    await until(() => bob.store.file(draft.id)?.here == true, 'the voice message');
    expect([bob.store.message(draft.id)!.isVoice, bob.store.file(draft.id)!.file.readAsBytesSync()], [true, spoken]);
    // Staff remove it: it goes from every phone.
    expect(await admin.act('chat_file_remove', {'message': pic, 'reason': 'A test', 'never': true}), isNull);
    await until(() => [admin, amy, bob].every((p) => p.store.file(pic)!.state == 'removed' && !p.store.fileAt(sum, 'image/jpeg').existsSync()), 'the removal on all phones');
    amy.store.keepFile(sum, 'image/jpeg', photo);
    final never = amy.sendFile(club, about);
    await until(() => amy.store.message(never)!.state == 'refused', 'the club says no');
    // A reported document goes along, and staff see that one.
    final report = ChatStore.newId();
    expect(await amy.act('chat_report', {'id': report, 'chat': club, 'message': doc, 'reason': 'spam', 'note': '', 'items': amy.store.evidence(doc)}), isNull);
    expect(await amy.files.report(report, doc), isNull);
    final looked = await admin.files.reported(report);
    expect([looked.problem, looked.bytes?.length], [null, pdf.length]);
    expect(await admin.act('chat_report_close', {'id': report, 'outcome': 'Fine'}), isNull);
    // What nobody needs any more is thrown away by the phones.
    for (var i = 0; i < 6; i++) {
      for (final p in [admin, amy, bob]) {
        await p.sync();
        await p.files.idle;
      }
    }
    expect(((await api.call('chat_pull', {'phone': amy.store.phoneId, 'have': amy.store.numbers}))['care'] as Map)['files'], containsPair('trash', 0));

    // Stage 21: an edit, a name and a pin.
    final friday = amy.send(club, 'Friday, @Bob Five?', mentions: [amy.store.person(bob.store.me)!]);
    await until(() => bob.store.message(friday) != null && admin.store.message(friday) != null, 'the message with a name');
    expect([bob.store.message(friday)!.mentions.single.name, bob.store.group(club)!.named, admin.store.group(club)!.named], ['Bob Five', true, false]);
    expect(await amy.edit(friday, 'Saturday, @Bob Five?', id: ChatStore.newId(), salt: ChatStore.newSalt()), isNull);
    await until(() => [admin, bob].every((p) => p.store.message(friday)!.body == 'Saturday, @Bob Five?'), 'the edit');
    expect(await admin.pin(club, friday), isNull);
    await until(() => [admin, amy, bob].every((p) => p.store.pinned(club)?.words == 'Saturday, @Bob Five?'), 'the pin');
    expect(await amy.pin(club, friday), isNotNull);
    expect(await admin.unpin(club), isNull);
    await until(() => bob.store.pinned(club) == null, 'no pin');
    // Stage 20: the chat with the club, and one to one.
    final desk = (await bob.openChat('chat_club', const {})).id!;
    final asked = bob.send(desk, 'When do you open?');
    await until(() => bob.store.message(asked)!.state != 'waiting', 'the question goes out');
    expect(bob.store.message(asked)!.why, isNull);
    await until(() => words(admin, desk).contains('When do you open?'), 'the question to the club');
    expect([bob.store.group(desk)!.name, admin.store.group(desk)!.sort, amy.store.group(desk)], ['The club', 'club', null]);
    final one = (await admin.openChat('chat_direct', {'person': bob.store.me})).id!;
    admin.send(one, 'Your card is ready');
    await until(() => words(bob, one).contains('Your card is ready'), 'one to one');
    // Step 033: two members. Staff have nothing of it.
    final list = (await SupabaseChatApi(amyClient).call('chat_people_find', const {}))['people'] as List;
    expect({for (final p in list.cast<Map>()) p['name']: p['chat']}, {'Bob Five': true, 'Gallen Tan': true, 'Boss Two': false});
    final pair = (await amy.openChat('chat_direct', {'person': bob.store.me})).id!;
    final lunch = amy.send(pair, 'Lunch?');
    await until(() => amy.store.message(lunch)!.state != 'waiting', 'it goes out');
    expect(amy.store.message(lunch)!.why, isNull);
    await until(() => words(bob, pair).contains('Lunch?'), 'from member to member');
    bob.send(pair, 'At one');
    await until(() => words(amy, pair).contains('At one'), 'the answer');
    expect([bob.store.group(pair)!.name, amy.store.group(pair)!.name, admin.store.group(pair)], ['Amy Four', 'Bob Five', null]);
    expect((await amy.openChat('chat_direct', {'person': list.cast<Map>().firstWhere((p) => p['name'] == 'Boss Two')['id']})).problem, contains('isn\'t on chat right now'));

    // A report from the app: every word it sends along is proven to be the one that was sent. The website's test handles it.
    bob.send(club, 'Something ruder');
    await until(() => words(amy, club).contains('Something ruder'), 'the rude words');
    final rude = amy.store.messages(club).lastWhere((m) => m.body == 'Something ruder');
    expect(await bob.edit(rude.id, 'Something rude', id: ChatStore.newId(), salt: ChatStore.newSalt()), isNull);
    await until(() => words(amy, club).contains('Something rude'), 'the edit of the rude words');
    expect(await amy.act('chat_report', {'id': ChatStore.newId(), 'chat': club, 'message': rude.id, 'reason': 'rude', 'note': '', 'items': amy.store.evidence(rude.id)}), isNull);
    expect(await amy.act('chat_block', {'person': bob.store.me, 'hide': true}), isNull);
    expect(((jsonDecode(amy.store.note('care')!) as Map)['blocked'] as List).single['name'], 'Bob Five');

    expect(await amy.act('chat_leave', {'chat': club}), isNull);
    expect(amy.store.group(club)!.state, 'left');
    final late = amy.send(club, 'Too late');
    await until(() => amy.store.message(late)!.state == 'refused', 'the refusal');
    expect(amy.store.message(late)!.why, 'You are not in this group any more.');
    for (final p in [admin, amy, bob]) {
      p.dispose();
      p.store.close();
    }
    base.deleteSync(recursive: true);
  }, skip: skip);
}
