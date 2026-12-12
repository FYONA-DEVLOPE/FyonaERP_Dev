import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:url_launcher/url_launcher.dart';

import 'social_sign_in.dart';

/// «Continue with Google» on the computer.
///
/// Google's sign-in plugin has no Windows side, so the computer signs in the
/// way Google documents for a program on a computer: in the person's own
/// browser. FYONA opens a page it serves itself on this computer only
/// (`http://localhost:<port>`), the page runs Google's own sign-in window
/// through the project's Firebase sign-in address — the only address the
/// project's Google key accepts — and hands the Google ID token back to
/// FYONA. The token is the same kind the phones send (same Google key), so
/// the server checks it exactly as it checks a phone's.
///
/// Nothing is kept: the page removes the temporary Firebase entry it made,
/// the little server closes after one answer, and it only listens on this
/// computer with a one-time secret in the address.
class DesktopGoogleSignIn {
  DesktopGoogleSignIn({
    Future<bool> Function(Uri uri)? open,
    this.wait = const Duration(minutes: 4),
    this.arabic = true,
  }) : _open = open ?? _launch;

  /// Public web values of project `fyonaerp` (the same ones every phone
  /// build carries in google-services.json — not secrets).
  static const String apiKey = String.fromEnvironment(
    'FYONA_FIREBASE_WEB_KEY',
    defaultValue: 'AIzaSyDhNHwaUCXdc-hKVmlQdVEzqrSYn21nbfM',
  );
  static const String authDomain = 'fyonaerp.firebaseapp.com';
  static const String _sdk = 'https://www.gstatic.com/firebasejs/10.14.1';

  final Future<bool> Function(Uri uri) _open;
  final Duration wait;
  final bool arabic;

  static Future<bool> _launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static String _secret() {
    final rnd = Random.secure();
    return base64Url
        .encode(List<int>.generate(24, (_) => rnd.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<SocialCredential> signIn() async {
    final secret = _secret();
    final first = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = first.port;
    final servers = <HttpServer>[first];
    try {
      // A browser may look for «localhost» on the IPv6 side first.
      servers.add(await HttpServer.bind(InternetAddress.loopbackIPv6, port));
    } catch (_) {}
    final done = Completer<SocialCredential>();
    // An answer can arrive while the browser is still being opened.
    done.future.then<void>((_) {}, onError: (_) {});
    final origin = 'http://localhost:$port';

    void fail(Object e) {
      if (!done.isCompleted) done.completeError(e);
    }

    Future<void> handle(HttpRequest req) async {
      final res = req.response;
      res.headers.set('Cache-Control', 'no-store');
      res.headers.set('X-Content-Type-Options', 'nosniff');
      res.headers.set('Referrer-Policy', 'no-referrer');
      try {
        final path = req.uri.path;
        if (req.method == 'GET' && path == '/') {
          if (req.uri.queryParameters['s'] != secret) {
            res.statusCode = HttpStatus.forbidden;
            return;
          }
          res.headers.contentType = ContentType.html;
          res.headers.set(
            'Content-Security-Policy',
            "default-src 'none'; script-src 'self' https://www.gstatic.com "
                "https://apis.google.com; connect-src 'self' "
                "https://*.googleapis.com; frame-src https://$authDomain; "
                "style-src 'unsafe-inline'; img-src data:",
          );
          res.write(_page());
        } else if (req.method == 'GET' && path == '/app.js') {
          res.headers.contentType =
              ContentType('text', 'javascript', charset: 'utf-8');
          res.write(_script(secret));
        } else if (req.method == 'POST' && path == '/done') {
          final from = req.headers.value('origin');
          if (from != origin || req.contentLength > 16384) {
            res.statusCode = HttpStatus.forbidden;
            return;
          }
          final body = await utf8.decoder.bind(req).join();
          final map = jsonDecode(body);
          if (map is! Map || map['s'] != secret) {
            res.statusCode = HttpStatus.forbidden;
            return;
          }
          res.statusCode = HttpStatus.noContent;
          if (map['cancel'] == true) {
            fail(const SocialSignInCancelled());
          } else if (map['error'] != null) {
            fail(SocialSignInFailed('${map['error']}'));
          } else {
            final token = '${map['id_token'] ?? ''}';
            if (token.isEmpty) {
              fail(const SocialSignInFailed('no_id_token'));
            } else if (!done.isCompleted) {
              final name = '${map['name'] ?? ''}'.trim();
              done.complete(SocialCredential(
                provider: 'google',
                idToken: token,
                fullName: name.isEmpty ? null : name,
              ));
            }
          }
        } else {
          res.statusCode = HttpStatus.notFound;
        }
      } catch (_) {
        res.statusCode = HttpStatus.badRequest;
      } finally {
        await res.close();
      }
    }

    for (final s in servers) {
      s.listen(handle, onError: (_) {});
    }
    try {
      final opened = await _open(Uri.parse('$origin/?s=$secret'));
      if (!opened) throw const SocialSignInFailed('browser_not_opened');
      return await done.future.timeout(
        wait,
        onTimeout: () => throw const SocialSignInCancelled(),
      );
    } finally {
      // The answer page has been delivered; nothing else is served.
      Future<void>.delayed(const Duration(seconds: 1), () {
        for (final s in servers) {
          s.close(force: true);
        }
      });
    }
  }

  String _page() {
    final t = arabic
        ? const [
            'ar',
            'rtl',
            'FYONA — الدخول بحساب Google',
            'الدخول إلى FYONA',
            'اختر حساب Google لتكمل الدخول في برنامج FYONA على هذا الكمبيوتر.',
            'المتابعة باستخدام Google',
            'إلغاء',
          ]
        : const [
            'en',
            'ltr',
            'FYONA — Sign in with Google',
            'Sign in to FYONA',
            'Choose a Google account to finish signing in to FYONA on this computer.',
            'Continue with Google',
            'Cancel',
          ];
    return '''<!doctype html>
<html lang="${t[0]}" dir="${t[1]}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${t[2]}</title>
<style>
html,body{height:100%;margin:0}
body{background:#0f1115;color:#f3f4f6;font-family:"Segoe UI",Tahoma,Arial,sans-serif;display:flex;align-items:center;justify-content:center}
.card{width:min(420px,88vw);background:#171a21;border:1px solid #2a2e38;border-radius:20px;padding:36px 30px;text-align:center}
.mark{width:56px;height:56px;border-radius:16px;background:#b3122d;margin:0 auto 18px;display:flex;align-items:center;justify-content:center;font-weight:800;font-size:30px;color:#fff}
h1{font-size:21px;margin:0 0 10px}
p{color:#a7adba;font-size:14.5px;line-height:1.7;margin:0 0 24px}
button{width:100%;height:50px;border-radius:14px;font-size:15.5px;font-weight:700;cursor:pointer;font-family:inherit}
#go{background:#b3122d;color:#fff;border:0}
#go:disabled{opacity:.55;cursor:default}
#no{background:transparent;color:#a7adba;border:1px solid #2a2e38;margin-top:12px}
#msg{min-height:22px;margin-top:16px;font-size:14px;color:#a7adba}
#msg.bad{color:#ff8a98}#msg.ok{color:#6ee7a8}
</style></head><body>
<div class="card">
<div class="mark">F</div>
<h1>${t[3]}</h1>
<p>${t[4]}</p>
<button id="go" type="button">${t[5]}</button>
<button id="no" type="button">${t[6]}</button>
<div id="msg" role="status"></div>
</div>
<script type="module" src="/app.js"></script>
</body></html>''';
  }

  String _script(String secret) {
    final m = arabic
        ? const {
            'wait': 'جارٍ فتح نافذة Google…',
            'ok': 'تم. عُد إلى برنامج FYONA — يمكنك إغلاق هذه الصفحة.',
            'bad': 'تعذّر الدخول بحساب Google. حاول مرة أخرى.',
            'popup': 'المتصفح منع النافذة. اسمح بالنوافذ المنبثقة ثم اضغط الزر مرة أخرى.',
            'gone': 'انتهت هذه الصفحة. ابدأ الدخول من برنامج FYONA من جديد.',
            'no': 'أُلغي الدخول. يمكنك إغلاق هذه الصفحة.',
          }
        : const {
            'wait': 'Opening the Google window…',
            'ok': 'Done. Go back to FYONA — you can close this page.',
            'bad': 'Google sign-in did not complete. Try again.',
            'popup': 'The browser blocked the window. Allow pop-ups, then press the button again.',
            'gone': 'This page has expired. Start again from FYONA.',
            'no': 'Sign-in cancelled. You can close this page.',
          };
    return '''
import { initializeApp } from "$_sdk/firebase-app.js";
import { getAuth, GoogleAuthProvider, signInWithPopup, inMemoryPersistence, setPersistence } from "$_sdk/firebase-auth.js";
const S = ${jsonEncode(secret)};
const T = ${jsonEncode(m)};
const go = document.getElementById("go"), no = document.getElementById("no"), msg = document.getElementById("msg");
const say = (k, c) => { msg.textContent = T[k]; msg.className = c || ""; };
const send = async (o) => {
  const r = await fetch("/done", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ s: S, ...o }) });
  if (!r.ok) throw new Error("gone");
};
const auth = getAuth(initializeApp({ apiKey: ${jsonEncode(apiKey)}, authDomain: ${jsonEncode(authDomain)} }));
let busy = false;
go.addEventListener("click", async () => {
  if (busy) return;
  busy = true; go.disabled = true; say("wait");
  try {
    await setPersistence(auth, inMemoryPersistence);
    const p = new GoogleAuthProvider();
    p.addScope("email"); p.addScope("profile");
    p.setCustomParameters({ prompt: "select_account" });
    const res = await signInWithPopup(auth, p);
    const cred = GoogleAuthProvider.credentialFromResult(res);
    const token = cred && cred.idToken;
    const name = (res.user && res.user.displayName) || "";
    try { await res.user.delete(); } catch (e) {}
    if (!token) throw new Error("no_id_token");
    try { await send({ id_token: token, name }); } catch (e) { say("gone", "bad"); return; }
    say("ok", "ok"); no.hidden = true;
  } catch (e) {
    const code = (e && e.code) || "";
    if (code === "auth/popup-blocked") say("popup", "bad");
    else if (code === "auth/popup-closed-by-user" || code === "auth/cancelled-popup-request") msg.textContent = "";
    else say("bad", "bad");
    busy = false; go.disabled = false;
  }
});
no.addEventListener("click", async () => {
  try { await send({ cancel: true }); } catch (e) {}
  go.disabled = true; no.hidden = true; say("no");
});
''';
  }
}
