import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/auth/auth2/desktop_google_sign_in.dart';
import 'package:fyona_flutter/features/auth/auth2/social_sign_in.dart';

/// The computer's «Continue with Google»: Google's own window straight away,
/// and the answer Windows hands back to FYONA.
void main() {
  late Directory dir;
  late File back;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('fyona-google');
    back = File('${dir.path}/return.txt');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String jwt(Map<String, Object?> claims) =>
      'h.${base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '')}.s';

  DesktopGoogleSignIn make({
    required Future<bool> Function(Uri) open,
    Future<Map<String, dynamic>> Function(Map<String, String>)? exchange,
    Duration wait = const Duration(seconds: 5),
    bool Function()? inFront,
  }) =>
      DesktopGoogleSignIn(
        inFront: inFront ?? () => false,
        grace: const Duration(milliseconds: 200),
        open: open,
        register: () async {},
        exchange: exchange ?? (_) async => {'id_token': jwt({'name': 'Sara Ali'})},
        returned: back,
        wait: wait,
        every: const Duration(milliseconds: 20),
      );

  test('the browser goes straight to Google: no page of FYONA in between', () async {
    late Uri opened;
    late Map<String, String> sent;
    final g = make(
      open: (u) async {
        opened = u;
        // What Windows starts FYONA with when Google comes back.
        back.writeAsStringSync(
            '"C:\\Program Files\\FYONA\\fyona_flutter.exe" "${DesktopGoogleSignIn.redirect}?state=${u.queryParameters['state']}&code=4%2F0Acode&scope=email"');
        return true;
      },
      exchange: (form) async {
        sent = form;
        return {'id_token': jwt({'name': 'Sara Ali', 'email': 'a@b.c'})};
      },
    );
    final cred = await g.signIn();
    expect(opened.host, 'accounts.google.com');
    expect(opened.scheme, 'https');
    expect(opened.queryParameters['client_id'], kGoogleIosClientId);
    expect(opened.queryParameters['redirect_uri'], DesktopGoogleSignIn.redirect);
    expect(opened.queryParameters['response_type'], 'code');
    expect(opened.queryParameters['prompt'], 'select_account');
    expect(opened.queryParameters['code_challenge_method'], 'S256');
    // Only this FYONA can finish: the code goes with the half it kept.
    expect(sent['code'], '4/0Acode');
    expect(sent['client_id'], kGoogleIosClientId);
    expect(sent.containsKey('client_secret'), false);
    expect(
        base64Url.encode(sha256.convert(ascii.encode(sent['code_verifier']!)).bytes).replaceAll('=', ''),
        opened.queryParameters['code_challenge']);
    expect(cred.provider, 'google');
    expect(cred.idToken, startsWith('h.'));
    expect(cred.fullName, 'Sara Ali');
    expect(back.existsSync(), false, reason: 'read once and removed');
  });

  test('an answer to another attempt is not taken; the right one is', () async {
    final g = make(open: (u) async {
      back.writeAsStringSync('${DesktopGoogleSignIn.redirect}?state=someone-else&code=stolen');
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        back.writeAsStringSync(
            '${DesktopGoogleSignIn.redirect}?state=${u.queryParameters['state']}&code=mine');
      });
      return true;
    }, exchange: (form) async {
      expect(form['code'], 'mine');
      return {'id_token': jwt({})};
    });
    final cred = await g.signIn();
    expect(cred.fullName, isNull);
  });

  test('a leftover answer from before is removed before Google opens', () async {
    back.writeAsStringSync('${DesktopGoogleSignIn.redirect}?state=old&code=old');
    final g = make(
      open: (u) async {
        expect(back.existsSync(), false);
        return true;
      },
      wait: const Duration(milliseconds: 200),
    );
    await expectLater(g.signIn(), throwsA(isA<SocialSignInCancelled>()));
  });

  test('the person refuses at Google, or closes the window: cancelled', () async {
    final refused = make(open: (u) async {
      back.writeAsStringSync(
          '${DesktopGoogleSignIn.redirect}?error=access_denied&state=${u.queryParameters['state']}');
      return true;
    });
    await expectLater(refused.signIn(), throwsA(isA<SocialSignInCancelled>()));
    final closed = make(open: (_) async => true, wait: const Duration(milliseconds: 200));
    await expectLater(closed.signIn(), throwsA(isA<SocialSignInCancelled>()));
  });

  test('no browser, Google refusing the code, no network: a clear failure', () async {
    await expectLater(make(open: (_) async => false).signIn(),
        throwsA(isA<SocialSignInFailed>().having((e) => e.code, 'code', 'browser_not_opened')));
    Future<bool> ok(Uri u) async {
      back.writeAsStringSync('${DesktopGoogleSignIn.redirect}?state=${u.queryParameters['state']}&code=c');
      return true;
    }

    await expectLater(make(open: ok, exchange: (_) async => {'error': 'invalid_grant'}).signIn(),
        throwsA(isA<SocialSignInFailed>().having((e) => e.code, 'code', 'invalid_grant')));
    await expectLater(make(open: ok, exchange: (_) async => throw const SocketException('x')).signIn(),
        throwsA(isA<SocialSignInFailed>().having((e) => e.code, 'code', 'network')));
  });

  test('the address is FYONA\'s own Google address, read out of the command line', () {
    expect(DesktopGoogleSignIn.scheme,
        'com.googleusercontent.apps.1008683392214-3gpvabn5vv0sfe2ubtbknth59n12j7fs');
    final u = DesktopGoogleSignIn.returnedUri('"C:\\a b\\fyona_flutter.exe" "${DesktopGoogleSignIn.redirect}?code=1&state=2" --x');
    expect(u!.queryParameters, {'code': '1', 'state': '2'});
    expect(DesktopGoogleSignIn.returnedUri('fyona_flutter.exe --background'), isNull);
  });

  // Owner 13-12: Google's window closed without choosing an account, back in
  // FYONA: the sign-in screen stayed busy.
  test('back in FYONA with no answer from Google: the wait ends as cancelled', () async {
    var front = true;
    final g = make(
      open: (_) async {
        front = false; // the browser comes to the front
        Future<void>.delayed(const Duration(milliseconds: 150), () => front = true);
        return true;
      },
      wait: const Duration(seconds: 30),
      inFront: () => front,
    );
    final sw = Stopwatch()..start();
    await expectLater(g.signIn(), throwsA(isA<SocialSignInCancelled>()));
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('FYONA comes to the front with Google\'s answer: signed in, not cancelled', () async {
    var front = true;
    final g = make(
      open: (u) async {
        front = false;
        Future<void>.delayed(const Duration(milliseconds: 150), () {
          back.writeAsStringSync(
              '"fyona_flutter.exe" "${DesktopGoogleSignIn.redirect}?state=${u.queryParameters['state']}&code=c"');
          front = true;
        });
        return true;
      },
      wait: const Duration(seconds: 30),
      inFront: () => front,
    );
    expect((await g.signIn()).provider, 'google');
  });

  test('FYONA never left the front (the browser still loading): it keeps waiting', () async {
    final g = make(
      open: (_) async => true,
      wait: const Duration(milliseconds: 900),
      inFront: () => true,
    );
    final sw = Stopwatch()..start();
    await expectLater(g.signIn(), throwsA(isA<SocialSignInCancelled>()));
    expect(sw.elapsed, greaterThan(const Duration(milliseconds: 800)));
  });
}
