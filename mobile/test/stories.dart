import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

/// Random stories, [each] seeds to a test, so that a slow disk doesn't use up the 30 seconds of one test and a story that hangs is found.
/// A story tells [StoryLog.at] where it is, and stops when that says no: the test is over then. What stops a test names the seed and the step.
void stories(String what, {required int seeds, required int each, required int kills, required int lost, required Future<void> Function(int seed, StoryLog log) story}) {
  for (var first = 0; first < seeds; first += each) {
    final last = min(first + each, seeds) - 1;
    test('$what (seeds $first to $last)', () async {
      final log = StoryLog();
      addTearDown(() {
        log._over = true;
        if (!log._told) fail('It stopped at ${log._at}.');
      });
      for (var seed = first; seed <= last; seed++) {
        log._seed = seed;
        if (!log.at('the start')) return;
        await story(seed, log);
        await Future<void>.delayed(Duration.zero); // a story without any wait would keep the time limit from working
      }
      log._told = true;
      expect(log._wrong, isEmpty);
      expect(log.kills, greaterThan(kills), reason: 'too few kills to prove anything');
      expect(log.lost, greaterThan(lost), reason: 'too few lost answers to prove anything');
    });
  }
}

class StoryLog {
  int kills = 0, lost = 0;
  final _wrong = <String>{};
  int _seed = 0;
  String _at = '';
  bool _over = false, _told = false;

  /// False when the test is over, because it took too long: its files are gone.
  bool at(String where) {
    if (!_over) _at = 'seed $_seed, $where';
    return !_over;
  }

  void wrong(String what) => _wrong.add('$_at: $what');
}
