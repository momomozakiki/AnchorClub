import 'dart:async';

import 'package:anchorclub_mobile/src/format.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/qr_payload.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  group('parsePointsQr', () {
    final good = 'ACPT1.${'a' * 16}${'Z' * 14}-_';
    test('accepts an AnchorClub code', () => expect(parsePointsQr(good), good));
    test('trims spaces', () => expect(parsePointsQr('  $good\n'), good));
    test('refuses other QR codes', () {
      for (final raw in [
        null,
        '',
        'https://example.com/ACPT1.aaaa',
        '00020101021126580014A000000615000101065887270215', // a DuitNow-style payload
        'ACPT1.short',
        'ACPT1.${'a' * 33}',
        'ACPT1.${'a' * 31}!',
        'acpt1.${'a' * 32}',
        'ACPT2.${'a' * 32}',
      ]) {
        expect(parsePointsQr(raw), isNull, reason: '$raw');
      }
    });
  });

  group('points format', () {
    test('formatPoints', () {
      expect(formatPoints(0), '0');
      expect(formatPoints(1234567), '1,234,567');
      expect(formatPoints(-1500), '-1,500');
    });
    test('parsePoints', () {
      expect(parsePoints('1,000'), 1000);
      expect(parsePoints('2 500'), 2500);
      expect(parsePoints('10.000'), 10000);
      expect(parsePoints(''), isNull);
      expect(parsePoints('-5'), isNull);
      expect(parsePoints('1e6'), isNull);
      expect(parsePoints('1' * 16), isNull);
      expect(parsePoints('1.5'), isNull);
      expect(parsePoints('1,00'), isNull);
      expect(parsePoints('1,000.000'), isNull);
      expect(parsePoints(' 250 '), 250);
    });
    test('formatDay', () {
      final now = DateTime(2027, 1, 1, 0, 5);
      expect(formatDay(DateTime(2027, 1, 1), now: now), 'Today');
      expect(formatDay(DateTime(2026, 12, 31, 23, 59), now: now), 'Yesterday');
      expect(formatDay(DateTime(2026, 12, 30, 23, 59), now: now), '30 Dec 2026');
    });
    test('formatMemberNo and countdown', () {
      expect(formatMemberNo(7), '00000007');
      expect(formatCountdown(const Duration(minutes: 9, seconds: 5)), '9:05');
      expect(formatCountdown(const Duration(seconds: -3)), '0:00');
    });
  });

  group('RequestKey', () {
    test('keys are UUID v4 and unique', () {
      final a = newRequestKey(), b = newRequestKey();
      expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
      expect(a, isNot(b));
    });
    test('kept after a network failure, renewed after any server answer', () {
      final k = RequestKey();
      final first = k.value;
      k.after('network');
      expect(k.value, first);
      k.after('wrong_pin');
      expect(k.value, isNot(first));
      final second = k.value;
      k.after(null);
      expect(k.value, isNot(second));
    });
    test('kept after an answer the server doesn\'t save, because an earlier try may have worked', () {
      final k = RequestKey();
      final first = k.value;
      k.after('server');
      expect(k.unsure, isFalse);
      k.after('network');
      for (final e in ['server', 'too_fast', 'not_signed_in', 'transfers_off', 'not_allowed', 'in_progress']) {
        k.after(e);
        expect(k.value, first, reason: e);
        expect(k.unsure, isTrue, reason: e);
      }
      k.after('not_enough');
      expect(k.unsure, isFalse);
      expect(k.value, isNot(first));
    });
    test('losing permission after an unclear try keeps the key; otherwise it is renewed', () {
      for (final e in ['not_admin', 'super_admin_only']) {
        final k = RequestKey();
        final first = k.value;
        k.after('network');
        k.after(e);
        expect((k.value, k.unsure), (first, true), reason: e);
        k.after(null);
        final second = k.value;
        k.after(e);
        expect(k.value, isNot(second), reason: e);
      }
    });
  });

  group('failed points calls', () {
    test('running out of time counts as network, so the key is kept', () {
      expect(failedCall(TimeoutException('slow')).error, 'network');
    });
    test('the database\'s words are never shown', () {
      final r = failedCall(const PostgrestException(message: 'null value in column "x"', code: '23502'));
      expect((r.error, r.message), ('server', 'Something went wrong. Please try again.'));
      expect(failedCall(const PostgrestException(message: 'permission denied for function', code: '42501')).message,
          'This isn\'t available to you right now.');
    });
    test('a gateway that gave up is a lost connection: the points may have moved', () {
      for (final e in [
        const PostgrestException(message: '<html>', code: '504'),
        const PostgrestException(message: '', code: '200'),
        Exception('socket'),
      ]) {
        expect(failedCall(e).error, 'network');
      }
      expect(failedCall(const PostgrestException(message: '', code: '401')).error, 'server');
    });
  });
}
