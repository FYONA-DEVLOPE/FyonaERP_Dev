// Personal section offline audit (owner 25-12): the access token lives one
// hour, so nearly every cold start finds it expired. With a saved profile on
// the device the app must open AT ONCE from the device — never wait for the
// server's profile answer (a hung or very weak link held the splash screen
// for up to eight seconds before the local data showed).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/services/audit_service.dart';
import 'package:fyona_flutter/core/storage/secure_storage.dart';
import 'package:fyona_flutter/features/auth/data/datasources/auth_local_data_source.dart';
import 'package:fyona_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:fyona_flutter/features/auth/domain/services/auth_service.dart' show AuthService;
import 'package:fyona_flutter/features/auth/domain/services/firebase_auth_service.dart';
import 'package:fyona_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:fyona_flutter/shared/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Audit implements AuditService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Local extends AuthLocalDataSource {
  _Local(this.user) : super(storage: SecureStorageService());
  UserModel? user;
  final saved = <UserModel>[];
  bool cleared = false;

  @override
  Future<String?> getAccessToken() async => 'expired-token';
  @override
  Future<String?> getUsageMode() async => 'personal';
  @override
  Future<UserModel?> getUser() async => user;
  @override
  Future<void> saveUser(UserModel u) async => saved.add(u);
}

class _Service extends AuthService {
  _Service(this.profile) : super(repository: _Repo(), auditService: _Audit());
  final Future<UserModel?> Function() profile;
  int asked = 0;
  bool cleared = false;

  @override
  Future<bool> hasSession() async => true;
  @override
  bool isTokenExpired(String token) => true;
  @override
  Future<UserModel?> getProfile() {
    asked++;
    return profile();
  }

  @override
  Future<void> clearSession() async => cleared = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  ({ProviderContainer box, _Service service, _Local local}) start(Future<UserModel?> Function() profile, {UserModel? saved}) {
    final service = _Service(profile);
    final local = _Local(saved);
    final box = ProviderContainer(overrides: [
      authProvider.overrideWith((ref) => AuthNotifier(service, local, FirebaseAuthService(), ref)),
    ]);
    addTearDown(box.dispose);
    return (box: box, service: service, local: local);
  }

  const me = UserModel(id: 'u1', fullName: 'أحمد', phone: '+967771234567');

  test('expired token, saved profile, the server never answers: the app opens at once from the device', () async {
    final never = Completer<UserModel?>();
    final s = start(() => never.future, saved: me);
    s.box.read(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final st = s.box.read(authProvider);
    expect(st.status, AuthStatus.authenticated, reason: 'no waiting for the server to show what is on the device');
    expect(st.user?.id, 'u1');
    expect(st.preferredUsageMode, 'personal');
    expect(s.service.cleared, isFalse);
  });

  test('…and when the server answers later, the fresh profile replaces the saved one quietly', () async {
    final later = Completer<UserModel?>();
    final s = start(() => later.future, saved: me);
    s.box.read(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(s.box.read(authProvider).status, AuthStatus.authenticated);
    later.complete(const UserModel(id: 'u1', fullName: 'أحمد علي'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final st = s.box.read(authProvider);
    expect(st.user?.fullName, 'أحمد علي');
    expect(st.user?.phone, '+967771234567', reason: 'what the server leaves out is kept from the device');
    expect(st.preferredUsageMode, 'personal');
    expect(s.local.saved.last.fullName, 'أحمد علي');
  });

  test('…and when the link fails, the saved account stays open — nothing is erased', () async {
    final s = start(() async => throw Exception('no route to host'), saved: me);
    s.box.read(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final st = s.box.read(authProvider);
    expect(st.status, AuthStatus.authenticated);
    expect(st.user?.id, 'u1');
    expect(s.service.cleared, isFalse);
  });

  test('no saved profile: the server is asked first, as before', () async {
    final s = start(() async => const UserModel(id: 'u2', fullName: 'سالم'));
    s.box.read(authProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final st = s.box.read(authProvider);
    expect(st.status, AuthStatus.authenticated);
    expect(st.user?.id, 'u2');
    expect(s.service.asked, 1);
  });
}
