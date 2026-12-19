import 'dart:async';

import 'package:anchorclub_mobile/main.dart';
import 'package:anchorclub_mobile/src/app_scope.dart';
import 'package:anchorclub_mobile/src/code_view.dart';
import 'package:anchorclub_mobile/src/points_api.dart';
import 'package:anchorclub_mobile/src/screens/admin_screen.dart';
import 'package:anchorclub_mobile/src/screens/confirm_screen.dart';
import 'package:anchorclub_mobile/src/screens/history_screen.dart';
import 'package:anchorclub_mobile/src/screens/receive_screen.dart';
import 'package:anchorclub_mobile/src/screens/scan_screen.dart';
import 'package:anchorclub_mobile/src/screens/send_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api.dart';

class FakeAuth implements AuthGate {
  final _ctrl = StreamController<bool>.broadcast();
  bool _in = false;

  @override
  bool get signedIn => _in;

  @override
  Stream<bool> get changes => _ctrl.stream;

  @override
  Future<String?> signIn(String email, String password) async {
    if (password != 'secret') return 'Invalid login credentials';
    _in = true;
    _ctrl.add(true);
    return null;
  }

  @override
  Future<void> signOut() async {
    _in = false;
    _ctrl.add(false);
  }
}

Widget wrap(PointsApi api, Widget child) =>
    AppScope(api: api, child: MaterialApp(home: child));

const code = 'ACPT1.abcdefghijklmnopqrstuvwxyz012345';

void main() {
  testWidgets('login, then home shows balance and ID', (tester) async {
    final api = FakePointsApi();
    final auth = FakeAuth();
    await tester.pumpWidget(AnchorClubApp(api: api, auth: auth));
    await tester.enterText(find.byKey(const Key('email')), 'alice@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'wrong');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid login credentials'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('password')), 'secret');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('1,000 points'), findsOneWidget);
    expect(find.text('[ Earth Card ID No. 00000007 ]'), findsOneWidget);
    expect(find.byKey(const Key('admin')), findsNothing);

    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log in'), findsOneWidget);
  });

  testWidgets('Send is off until a PIN is set; admin link only for admins', (tester) async {
    final api = FakePointsApi()
      ..pinSet = false
      ..isAdmin = true;
    final auth = FakeAuth();
    await auth.signIn('a', 'secret');
    await tester.pumpWidget(AnchorClubApp(api: api, auth: auth));
    await tester.pumpAndSettle();
    final send = tester.widget<OutlinedButton>(
        find.ancestor(of: find.text('Send: make a code to give'), matching: find.byType(OutlinedButton)));
    expect(send.onPressed, isNull);
    expect(find.byKey(const Key('admin')), findsOneWidget);
  });

  testWidgets('Receive shows a one-time QR, then "Done" once paid', (tester) async {
    final api = FakePointsApi();
    await tester.pumpWidget(wrap(api, const ReceiveScreen()));
    await tester.enterText(find.byKey(const Key('amount')), '1.5');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pump();
    expect(find.text('Enter the number of points to receive.'), findsOneWidget);
    expect(api.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('amount')), '2,500');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Receive 2,500 points'), findsOneWidget);
    expect(find.byKey(const Key('countdown')), findsOneWidget);

    api.codes['code-1']!['status'] = 'used';
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Done. The other member has used this code.'), findsOneWidget);
  });

  testWidgets('Receive: a code made on a dropped try is cancelled, not shown', (tester) async {
    final api = FakePointsApi()..dropNextCreate = true;
    await tester.pumpWidget(wrap(api, const ReceiveScreen()));
    await tester.enterText(find.byKey(const Key('amount')), '100');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('cancel:code-1'));
    expect(find.byType(CodeView), findsNothing);
  });

  testWidgets('Send: wrong PIN shows the server message and the next try uses a new key', (tester) async {
    final api = FakePointsApi();
    await tester.pumpWidget(wrap(api, SendScreen(me: await api.my())));
    await tester.enterText(find.byKey(const Key('amount')), '300');
    await tester.enterText(find.byKey(const Key('pin')), '000000');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
    expect(api.balance, 1000);

    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(api.keys.length, 2);
    expect(api.keys[0], isNot(api.keys[1]));
    expect(api.balance, 700);
    expect(find.text('Send 300 points'), findsOneWidget);
    expect(find.textContaining('Anyone who scans this first'), findsOneWidget);

    await tester.tap(find.text('Cancel code'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Cancelled. Nothing was moved by this code.'), findsOneWidget);
  });

  testWidgets('Scan ignores codes that are not AnchorClub points codes', (tester) async {
    final api = FakePointsApi()
      ..scanned = {'ok': true, 'action': 'collect', 'amount': 50, 'other': 'Bob', 'needs_pin': false};
    late void Function(String) feed;
    await tester.pumpWidget(wrap(api, ScanScreen(scanner: (onCode) {
      feed = onCode;
      return const SizedBox.expand();
    })));
    feed('https://phishing.example/login');
    await tester.pump();
    expect(find.text('That isn\'t an AnchorClub points code.'), findsOneWidget);
    expect(api.calls, isEmpty);

    feed(code);
    await tester.pumpAndSettle();
    expect(find.text('Collect 50 points'), findsWidgets);
  });

  testWidgets('Confirm pay needs the PIN and shows the result', (tester) async {
    final api = FakePointsApi()
      ..scanned = {'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob (Earth Card ID No. 00000002)', 'needs_pin': true};
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-title')), findsOneWidget);
    expect(find.text('To Bob (Earth Card ID No. 00000002)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pump();
    expect(find.text('Enter your 6-digit points PIN.'), findsOneWidget);
    expect(api.calls, ['preview']);

    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Paid 400 points to Bob (Earth Card ID No. 00000002).'), findsOneWidget);
    expect(api.balance, 600);
  });

  testWidgets('Confirm shows the server refusal for a used code', (tester) async {
    final api = FakePointsApi()..scanned = {'ok': false, 'error': 'used', 'message': 'This code has already been used.'};
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
    await tester.pumpAndSettle();
    expect(find.text('This code has already been used.'), findsOneWidget);
    expect(find.byKey(const Key('confirm')), findsNothing);
  });

  testWidgets('History lists movements', (tester) async {
    await tester.pumpWidget(wrap(FakePointsApi(), const HistoryScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Paid Bob (Earth Card ID No. 00000002)'), findsOneWidget);
    expect(find.text('-200'), findsOneWidget);
  });

  testWidgets('Admin: add points with a reason, then change a setting', (tester) async {
    final api = FakePointsApi()..isAdmin = true;
    await tester.pumpWidget(wrap(api, const AdminScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice (00000007)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Top up from my stock, or take back'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Give or take back top-up stock'), findsNothing, reason: 'Super Admin only');
    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(fields.at(0), '5,000');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(api.calls, isEmpty, reason: 'a reason is required');
    await tester.enterText(fields.at(1), 'Welcome gift');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(api.calls, isEmpty, reason: 'the PIN is required');
    await tester.enterText(find.byKey(const Key('adjust-pin')), '135790');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.calls, ['adjust:5000:Welcome gift']);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Most points in one transfer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '200,000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.settingsMap['max_per_transfer'], 200000);

    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('All points add up.'), findsOneWidget);
  });

  testWidgets('Admin tops up a scanned Receive code from stock, or pays from own points', (tester) async {
    final api = FakePointsApi()
      ..isAdmin = true
      ..stock = 1000
      ..scanned = {
        'ok': true, 'action': 'pay', 'amount': 400, 'other': 'Bob (Earth Card ID No. 00000002)',
        'needs_pin': true, 'can_top_up': true, 'stock': 1000, 'is_super_admin': false,
      };
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
    await tester.pumpAndSettle();
    expect(find.text('Top up 400 points'), findsWidgets);
    expect(find.textContaining('from your top-up stock (1,000 points)'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Topped up 400 points to Bob (Earth Card ID No. 00000002).'), findsOneWidget);
    expect(find.text('Your top-up stock now: 600 points'), findsOneWidget);
    expect(api.calls, ['preview', 'topupPay']);
    expect(api.balance, 1000, reason: 'own points untouched');

    final api2 = FakePointsApi()
      ..isAdmin = true
      ..scanned = Map.of(api.scanned!);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(wrap(api2, const ConfirmScreen(code: code)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay from my points'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(api2.calls, ['preview', 'pay']);
    expect(api2.balance, 600);
  });

  testWidgets('Super Admin gives stock to an admin by QR', (tester) async {
    final api = FakePointsApi()
      ..isAdmin = true
      ..isSuperAdmin = true
      ..scanned = {
        'ok': true, 'action': 'give_stock', 'amount': 50000, 'other': 'Gallen (Earth Card ID No. 00000004)',
        'needs_pin': true, 'can_top_up': false, 'stock': 0, 'is_super_admin': true,
      };
    await tester.pumpWidget(wrap(api, const ConfirmScreen(code: code)));
    await tester.pumpAndSettle();
    expect(find.text('Give 50,000 points of top-up stock'), findsWidgets);
    expect(find.byKey(const Key('topup-or-pay')), findsNothing);
    await tester.enterText(find.byKey(const Key('pin')), '135790');
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Gave 50,000 points of top-up stock to Gallen (Earth Card ID No. 00000004).'), findsOneWidget);
  });

  testWidgets('Admin asks for top-up stock with a code', (tester) async {
    final api = FakePointsApi()..isAdmin = true;
    await tester.pumpWidget(wrap(api, const ReceiveScreen(stock: true)));
    await tester.enterText(find.byKey(const Key('amount')), '50,000');
    await tester.tap(find.byKey(const Key('make')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(api.calls, ['createStockRequest']);
    expect(find.text('Top-up stock: 50,000 points'), findsOneWidget);
  });

  testWidgets('Home shows an admin their stock and the stock button', (tester) async {
    final api = FakePointsApi()
      ..isAdmin = true
      ..stock = 2500;
    final auth = FakeAuth();
    await auth.signIn('a', 'secret');
    await tester.pumpWidget(AnchorClubApp(api: api, auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('Top-up stock: 2,500 points'), findsOneWidget);
    expect(find.byKey(const Key('ask-stock')), findsOneWidget);
  });
}
