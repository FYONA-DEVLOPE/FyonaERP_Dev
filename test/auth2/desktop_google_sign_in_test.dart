import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/auth/auth2/desktop_google_sign_in.dart';
import 'package:fyona_flutter/features/auth/auth2/social_sign_in.dart';

/// The computer's «Continue with Google»: the page FYONA serves to the
/// person's browser on this computer, and what it accepts back.
void main() {
  Future<HttpClientResponse> post(Uri base, Map<String, Object?> body,
      {String? origin}) async {
    final c = HttpClient();
    final r = await c.postUrl(base.replace(path: '/done', query: ''));
    r.headers.set('Origin', origin ?? 'http://localhost:${base.port}');
    r.headers.contentType = ContentType.json;
    r.write(jsonEncode(body));
    final res = await r.close();
    await res.drain<void>();
    c.close(force: true);
    return res;
  }

  Future<String> get(Uri u) async {
    final c = HttpClient();
    final res = await (await c.getUrl(u)).close();
    final text = await utf8.decoder.bind(res).join();
    c.close(force: true);
    return '${res.statusCode}\n$text';
  }

  test('the browser page gives the Google token back to FYONA', () async {
    late Uri opened;
    final g = DesktopGoogleSignIn(open: (u) async {
      opened = u;
      final secret = u.queryParameters['s']!;
      final page = await get(u);
      expect(page, startsWith('200'));
      expect(page, contains('/app.js'));
      final js = await get(u.replace(path: '/app.js', query: ''));
      expect(js, contains('fyonaerp.firebaseapp.com'));
      expect(js, contains('signInWithPopup'));
      // Someone else on this computer, without the secret or from another
      // page, is refused and does not end the sign-in.
      expect((await get(u.replace(query: 's=wrong'))).startsWith('403'), true);
      expect((await post(u, {'s': 'wrong', 'id_token': 'x'})).statusCode, 403);
      expect(
          (await post(u, {'s': secret, 'id_token': 'x'},
                  origin: 'http://evil.example'))
              .statusCode,
          403);
      expect(
          (await post(u, {'s': secret, 'id_token': 'tok.en.value', 'name': 'Sara'}))
              .statusCode,
          204);
      return true;
    });
    final cred = await g.signIn();
    expect(opened.host, 'localhost');
    expect(cred.provider, 'google');
    expect(cred.idToken, 'tok.en.value');
    expect(cred.fullName, 'Sara');
  });

  test('cancel on the page ends quietly; no answer ends quietly too', () async {
    final a = DesktopGoogleSignIn(open: (u) async {
      await post(u, {'s': u.queryParameters['s'], 'cancel': true});
      return true;
    });
    await expectLater(a.signIn(), throwsA(isA<SocialSignInCancelled>()));
    final b = DesktopGoogleSignIn(
        open: (_) async => true, wait: const Duration(milliseconds: 200));
    await expectLater(b.signIn(), throwsA(isA<SocialSignInCancelled>()));
  });

  test('a browser that cannot be opened is an error, not a silent wait',
      () async {
    final g = DesktopGoogleSignIn(open: (_) async => false);
    await expectLater(g.signIn(), throwsA(isA<SocialSignInFailed>()));
  });

  test('the page speaks the app language', () async {
    for (final ar in [true, false]) {
      final g = DesktopGoogleSignIn(
          arabic: ar,
          open: (u) async {
            final page = await get(u);
            expect(page.contains('dir="rtl"'), ar);
            await post(u, {'s': u.queryParameters['s'], 'cancel': true});
            return true;
          });
      await expectLater(g.signIn(), throwsA(isA<SocialSignInCancelled>()));
    }
  });
}
