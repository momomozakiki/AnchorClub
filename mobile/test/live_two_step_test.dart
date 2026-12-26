import 'dart:io';

import 'package:anchorclub_mobile/main.dart';
import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The app's own code against a throwaway project with Supabase's real login service.
/// Skipped unless supabase/tests/run_two_step_tests.sh starts it (it sets GATE_PORT).
void main() {
  final port = Platform.environment['GATE_PORT'];
  final skip = port == null ? 'needs supabase/tests/run_two_step_tests.sh' : null;
  const mail = 'dev@demo.test', pw = 'Test-pass-1234', next = 'Another-pass-77';
  SupabaseClient client() =>
      SupabaseClient('http://127.0.0.1:$port', 'public', authOptions: const AuthClientOptions(autoRefreshToken: false));
  // What an authenticator app shows. 30 seconds ahead is still accepted, and each code only once.
  String totp(String secret, [int ahead = 0]) => (Process.runSync('python3', [
        '-c',
        'import base64,hashlib,hmac,struct,sys,time\n'
            'n=int(time.time()//30)+int(sys.argv[2]); h=hmac.new(base64.b32decode(sys.argv[1]),struct.pack(">Q",n),hashlib.sha1).digest(); o=h[-1]&15\n'
            'print(f"{(struct.unpack(">I",h[o:o+4])[0]&0x7fffffff)%1000000:06d}",end="")',
        secret,
        '$ahead',
      ]).stdout as String);

  test('the code, a new password, a lost phone', () async {
    // Set up as on the website.
    final site = client();
    await site.auth.signInWithPassword(email: mail, password: pw);
    final f = await site.auth.mfa.enroll(friendlyName: 'Phone', issuer: 'AnchorClub');
    await site.auth.mfa.challengeAndVerify(factorId: f.id, code: totp(f.totp!.secret));
    final codes = ((await site.rpc('two_step_codes_new')) as Map)['codes'] as List;

    final phone = client();
    final auth = SupabaseAuthGate(phone, checker: client);
    final club = SupabaseClubApi(phone);
    expect(await auth.signIn(mail, pw), isNull);
    var me = await club.myProfile();
    expect(me.twoStep!.due, 'code');
    expect(await phone.rpc('my_role'), 'member');
    expect(await auth.verifyCode('000000'), startsWith('Wrong code'));
    expect(await auth.verifyCode(totp(f.totp!.secret, 1)), isNull);
    expect((await club.myProfile()).twoStep!.done, isTrue);
    expect(await phone.rpc('my_role'), 'developer');

    // Changing the password keeps the login with the code.
    expect(await auth.changePassword('wrong-wrong', next), contains('wrong'));
    expect(await auth.changePassword(pw, next), isNull);
    expect(await phone.rpc('my_role'), 'developer');
    expect(await auth.changePassword(next, pw), isNull);

    // The phone with the codes is lost.
    final second = client();
    final again = SupabaseAuthGate(second, checker: client);
    final clubAgain = SupabaseClubApi(second);
    expect(await again.signIn(mail, pw), isNull);
    await expectLater(clubAgain.recoverTwoStep('AAAA-2222'), throwsA(isA<ClubError>()));
    await clubAgain.recoverTwoStep('${codes.first}');
    me = await clubAgain.myProfile();
    expect([me.twoStep!.due, me.twoStep!.setUp], ['set_up', false]);
  }, skip: skip);
}
