import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import 'social_sign_in.dart';

/// «Continue with Google» on the computer (owner 12-12: Google's own window
/// straight away, no page of FYONA's in between).
///
/// Google's sign-in plugin has no Windows side, so the computer signs in the
/// way Google documents for an installed program: FYONA opens Google's
/// account window in the person's own browser, and Google hands the answer
/// back to the program through the program's own address
/// (`com.googleusercontent.apps.<key>:/oauth2redirect`), which Windows gives
/// to FYONA. The answer is a one-time code that only this FYONA can turn into
/// the Google ID token (PKCE: the second half never leaves this program).
/// The token is the same kind the phones send, so the server checks it
/// exactly as it checks a phone's.
///
/// Nothing is kept: the returned address is read once and removed.
class DesktopGoogleSignIn {
  DesktopGoogleSignIn({
    Future<bool> Function(Uri uri)? open,
    Future<void> Function()? register,
    Future<Map<String, dynamic>> Function(Map<String, String> form)? exchange,
    File? returned,
    this.wait = const Duration(minutes: 4),
    this.every = const Duration(milliseconds: 300),
    this.grace = const Duration(seconds: 3),
    bool Function()? inFront,
    this.arabic = true,
  })  : _open = open ?? _launch,
        _inFront = inFront ?? _fyonaInFront,
        _register = register ?? registerReturnAddress,
        _exchange = exchange ?? _token,
        _returned = returned ?? returnFile();

  /// The project's public installed-program Google key (the one the iPhone
  /// build carries; the server already accepts its tokens). Not a secret.
  static const String clientId = kGoogleIosClientId;
  static String get scheme =>
      'com.googleusercontent.apps.${clientId.split('.apps.googleusercontent.com').first}';
  static String get redirect => '$scheme:/oauth2redirect';

  /// Where the program started by Windows for the returned address leaves it
  /// (windows/runner/main.cpp writes the same file).
  static File returnFile() => File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}fyona-google-return.txt');

  final Future<bool> Function(Uri uri) _open;
  final Future<void> Function() _register;
  final Future<Map<String, dynamic>> Function(Map<String, String> form) _exchange;
  final File _returned;
  final Duration wait;
  final Duration every;

  /// Owner 13-12: the person closed Google's window and came back, and the
  /// sign-in screen stayed busy for minutes. Google's answer reaches FYONA
  /// before Windows brings FYONA to the front, so a FYONA that is in front
  /// again for this long with no answer means the person gave up.
  final Duration grace;
  final bool Function() _inFront;
  final bool arabic;

  static bool _fyonaInFront() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static Future<bool> _launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static String _random(int bytes) {
    final rnd = Random.secure();
    return base64Url
        .encode(List<int>.generate(bytes, (_) => rnd.nextInt(256)))
        .replaceAll('=', '');
  }

  /// Windows opens this FYONA for Google's return address (this person's own
  /// account only; nothing needs administrator rights).
  static Future<void> registerReturnAddress() async {
    final key = 'HKCU\\Software\\Classes\\$scheme';
    final exe = Platform.resolvedExecutable;
    Future<void> add(List<String> a) async {
      final r = await Process.run('reg', ['add', ...a, '/f']);
      if (r.exitCode != 0) throw const SocialSignInFailed('return_address');
    }

    await add([key, '/ve', '/d', 'URL:FYONA']);
    await add([key, '/v', 'URL Protocol', '/d', '']);
    await add(['$key\\shell\\open\\command', '/ve', '/d', '"$exe" "%1"']);
  }

  static Future<Map<String, dynamic>> _token(Map<String, String> form) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client
          .postUrl(Uri.parse('https://oauth2.googleapis.com/token'))
          .timeout(const Duration(seconds: 25));
      req.headers.contentType =
          ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write(Uri(queryParameters: form).query);
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await utf8.decoder.bind(res).join();
      final map = jsonDecode(body);
      return map is Map<String, dynamic> ? map : <String, dynamic>{};
    } finally {
      client.close(force: true);
    }
  }

  /// The address Google is opened with.
  static Uri authUri({
    required String state,
    required String challenge,
    bool arabic = true,
  }) =>
      Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': clientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': 'openid email profile',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': state,
        // Always the account chooser, as on the phones.
        'prompt': 'select_account',
        'hl': arabic ? 'ar' : 'en',
      });

  /// The returned address inside what Windows started FYONA with (the whole
  /// command line: the address may be quoted, after the program's path).
  static Uri? returnedUri(String text) {
    final at = text.indexOf('$scheme:');
    if (at < 0) return null;
    var s = text.substring(at);
    final end = s.indexOf(RegExp(r'["\s]'));
    if (end > 0) s = s.substring(0, end);
    return Uri.tryParse(s);
  }

  Future<SocialCredential> signIn() async {
    final verifier = _random(48);
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _random(24);
    try {
      if (await _returned.exists()) await _returned.delete();
    } catch (_) {}
    await _register();
    final opened = await _open(authUri(state: state, challenge: challenge, arabic: arabic));
    if (!opened) throw const SocialSignInFailed('browser_not_opened');

    final until = DateTime.now().add(wait);
    Uri? back;
    var left = false; // the browser took the front
    DateTime? returnedAt; // FYONA in front again since
    while (back == null) {
      if (DateTime.now().isAfter(until)) throw const SocialSignInCancelled();
      await Future<void>.delayed(every);
      if (!_inFront()) {
        left = true;
        returnedAt = null;
      } else if (left) {
        returnedAt ??= DateTime.now();
      }
      if (returnedAt != null &&
          DateTime.now().difference(returnedAt) >= grace &&
          !_returned.existsSync()) {
        throw const SocialSignInCancelled();
      }
      try {
        if (!await _returned.exists()) continue;
        final uri = returnedUri(await _returned.readAsString());
        await _returned.delete();
        // An answer to another (older) attempt is not this one's.
        if (uri != null && uri.queryParameters['state'] == state) back = uri;
      } catch (_) {}
    }
    final q = back.queryParameters;
    if (q['error'] == 'access_denied') throw const SocialSignInCancelled();
    final code = q['code'] ?? '';
    if (code.isEmpty) throw SocialSignInFailed(q['error'] ?? 'no_code');

    Map<String, dynamic> got;
    try {
      got = await _exchange({
        'grant_type': 'authorization_code',
        'code': code,
        'client_id': clientId,
        'redirect_uri': redirect,
        'code_verifier': verifier,
      });
    } catch (_) {
      throw const SocialSignInFailed('network');
    }
    final token = '${got['id_token'] ?? ''}';
    if (token.isEmpty) throw SocialSignInFailed('${got['error'] ?? 'no_id_token'}');
    return SocialCredential(provider: 'google', idToken: token, fullName: _name(token));
  }

  /// The person's name as Google wrote it in the token (shown on a first
  /// sign-up, as on the phones); the server reads the token itself.
  static String? _name(String token) {
    try {
      final part = token.split('.')[1];
      final map = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part))));
      final name = '${(map as Map)['name'] ?? ''}'.trim();
      return name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }
}
