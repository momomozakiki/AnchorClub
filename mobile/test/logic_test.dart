import 'package:anchorclub_mobile/src/format.dart';
import 'package:anchorclub_mobile/src/qr_payload.dart';
import 'package:flutter_test/flutter_test.dart';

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
  });
}
