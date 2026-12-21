// Owner 21-12b: on iPhone the user met the login screen after leaving the
// app and coming back. The saved sign-in was readable only while the phone
// is unlocked; a start in the background (phone locked) read nothing and
// took it for "signed out". These tests model the keychain's rules.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/storage/secure_storage.dart';

/// The iPhone keychain as it behaves: an item has ONE protection class; a
/// read asks for a class and finds only items of it; an "unlocked" item
/// cannot be read while the phone is locked; adding a second item under the
/// same name is refused.
class _Keychain implements FlutterSecureStorage {
  final items = <String, (String value, String cls)>{};
  bool locked = false;
  int failWrites = 0;

  String _cls(AppleOptions? o) => (o?.toMap()['accessibility'] ?? 'unlocked').toString();

  @override
  Future<String?> read({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    final it = items[key];
    if (it == null || it.$2 != _cls(iOptions)) return null;
    if (locked && it.$2 == 'unlocked') throw Exception('errSecInteractionNotAllowed');
    return it.$1;
  }

  @override
  Future<void> write({required String key, required String? value, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    if (failWrites > 0) {
      failWrites--;
      throw Exception('write failed');
    }
    final it = items[key];
    if (it != null && it.$2 != _cls(iOptions)) throw Exception('errSecDuplicateItem');
    items[key] = (value!, _cls(iOptions));
  }

  @override
  Future<void> delete({required String key, AppleOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) async {
    items.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('a sign-in saved by the old version is found, and moved to «after first unlock»', () async {
    final k = _Keychain()
      ..items['auth_token'] = ('T1', 'unlocked')
      ..items['refresh_token'] = ('R1', 'unlocked')
      ..items['user_data'] = ('{"id":"u"}', 'unlocked');
    final s = SecureStorageService(storage: k, apple: true);
    expect(await s.getToken(), 'T1');
    expect(await s.getRefreshToken(), 'R1');
    expect(await s.getUserData(), '{"id":"u"}');
    expect(k.items.values.map((e) => e.$2).toSet(), {'first_unlock'});
    // the phone is locked and the app is started in the background: still read
    k.locked = true;
    final again = SecureStorageService(storage: k, apple: true);
    expect(await again.getToken(), 'T1');
    expect(await again.getRefreshToken(), 'R1');
  });

  test('before the move, a locked phone THROWS — never "no sign-in"', () async {
    final k = _Keychain()
      ..items['auth_token'] = ('T1', 'unlocked')
      ..locked = true;
    final s = SecureStorageService(storage: k, apple: true);
    await expectLater(s.getToken(), throwsException);
    expect(k.items['auth_token']!.$1, 'T1', reason: 'nothing erased');
    k.locked = false;
    expect(await s.getToken(), 'T1');
  });

  test('a new sign-in over an old copy is saved (no duplicate refusal), and a renewed token too', () async {
    final k = _Keychain()..items['auth_token'] = ('OLD', 'unlocked');
    final s = SecureStorageService(storage: k, apple: true);
    await s.saveToken('NEW');
    expect(k.items['auth_token'], ('NEW', 'first_unlock'));
    await s.saveToken('NEWER');
    expect(await s.getToken(), 'NEWER');
    await s.deleteToken();
    expect(await s.getToken(), isNull);
  });

  test('a move that fails half-way keeps the value', () async {
    final k = _Keychain()
      ..items['refresh_token'] = ('R1', 'unlocked')
      ..failWrites = 1;
    final s = SecureStorageService(storage: k, apple: true);
    expect(await s.getRefreshToken(), 'R1');
    expect(k.items['refresh_token']!.$1, 'R1');
    expect(await s.getRefreshToken(), 'R1');
    expect(k.items['refresh_token'], ('R1', 'first_unlock'));
  });

  test('other platforms are untouched', () async {
    final k = _Keychain();
    final s = SecureStorageService(storage: k, apple: false);
    await s.saveToken('A');
    expect(k.items['auth_token'], ('A', 'unlocked'));
    expect(await s.getToken(), 'A');
  });
}
