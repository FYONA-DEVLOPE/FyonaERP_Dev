import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/di/providers.dart';
import 'package:fyona_flutter/core/services/connectivity_service.dart';
import 'package:fyona_flutter/core/storage/secure_storage.dart' show SecureStorageService;
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_cloud_join.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_relay_http_provider.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_sync_provider.dart';
import 'package:fyona_flutter/shared/providers/current_user_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

class _Vault extends Fake implements SecureStorageService {
  _Vault(this.account, this.sid);
  final String account, sid;
  @override
  Future<String?> getToken() async {
    final encoded = base64Url.encode(utf8.encode(jsonEncode({'type': 'access', 'sub': account, 'sid': sid})));
    return 'fixture.$encoded.signature';
  }
}

/// Owner 22-12: «a new session or a new employee enters a merchant's store
/// while the merchant has no internet — do not make it wait: bring the
/// store's last copy from FYONA cloud, open it, and when the merchant is
/// online again bring it up to date by itself». The real sync runtime
/// against a relay that behaves like the server; only the storage download
/// is replaced (the copy is a real one, made by a real merchant ledger).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the newcomer opens the store from the server copy, then the live copy takes over', () async {
    SharedPreferences.setMockInitialValues({});
    final workspace = DirectoryWorkspace(
        server: DirectoryPilotBuild.baseUrl, organizationId: _id(), accountId: _id());
    final scope = DirectoryAccess(
        workspace: workspace,
        branchId: _id(),
        readable: {DirectoryPartyKind.customer},
        writable: {DirectoryPartyKind.customer},
        financialCutover: true);
    final grant = BusinessLedgerAccess(scope, BusinessLedgerAction.values.toSet());
    Future<DirectoryPilotStore> open(String name) async {
      final root = await Directory.systemTemp.createTemp('fyona-cloud-join-$name-');
      final store = DirectoryPilotStore(root: () async => root, keys: FixtureDirectoryKeys());
      addTearDown(() async {
        await store.close();
        if (await root.exists()) await root.delete(recursive: true);
      });
      await store.remember(scope, {
        'status': 'active',
        'business_setup_completed': true,
        'sections': {
          'business': {'active': true, 'end_date': DateTime.now().add(const Duration(days: 1)).toIso8601String()},
        },
      });
      return store;
    }

    // The merchant's phone: a store with money in it, then one more movement
    // made with no internet. The copy on the server is the phone as it is.
    final merchant = await open('merchant');
    final cash = _id();
    await merchant.withLedger(grant, () => scope, (ledger) async {
      await ledger.createAccount(grant,
          commandId: cash, bankName: 'الصندوق', accountName: 'كاش', accountNumber: '1',
          currency: 'SAR', openingMinor: 100000);
      await ledger.move(grant, commandId: _id(), accountId: cash, amountMinor: 2500, withdraw: true);
    });
    final cloud = Map<String, Object?>.from(jsonDecode(jsonEncode(
        await merchant.withSync(scope, (db) => db.syncSnapshot(ofBackupCopy: true)))) as Map);
    final madeAt = DateTime.utc(2026, 12, 22, 9, 30);

    // The newcomer: nothing on it.
    final fresh = await open('newcomer');
    Future<int?> balance(DirectoryPilotStore s) => s.withLedger(grant, () => scope, (ledger) async {
          final rows = await ledger.accounts(grant);
          return rows.isEmpty ? null : rows.single['balance_minor'] as int;
        });
    expect(await balance(fresh), isNull);

    // The server: this device must take a full copy; nobody online serves it.
    final asked = <String>[];
    Map<String, Object?>? live; // the merchant's live copy, once he is online
    var served = false;
    var head = 100;
    final relay = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) async {
        final path = request.uri.path.split('/api/v1').last;
        asked.add(path);
        Object data = const <String, Object?>{};
        switch (path) {
          case '/business-relay/register':
            data = {'replica_id': (request.data as Map)['replica_id'], 'resync_required': true};
          case '/business-relay/snapshot/request':
            data = {'requested': true, 'resync_required': true};
          case '/business-relay/push':
            data = {
              'items': [
                for (final item in (request.data as Map)['items'] as List)
                  {'id': (item as Map)['id'], 'seq': ++head},
              ],
            };
          case '/business-relay/pull':
            await Future<void>.delayed(const Duration(milliseconds: 40));
            final copy = live;
            if (copy != null && !served) {
              served = true;
              data = {
                'items': [
                  {
                    'id': _id(), 'seq': null, 'kind': 'snapshot', 'branch_id': null,
                    'replica_id': _id(), 'actor_user_id': workspace.accountId,
                    'payload': base64Encode(utf8.encode(jsonEncode(copy))),
                  },
                ],
                'drained': true, 'head': 0, 'resync_required': true,
              };
            } else {
              data = {'items': const [], 'drained': true, 'head': 0, 'resync_required': !served};
            }
          case '/local-migration/status':
            data = {'needed': false};
        }
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'success': true, 'data': data}));
      }));
    addTearDown(() => relay.close(force: true));

    var loads = 0;
    final keptLoader = businessCloudCopyLoader, keptGrace = businessCloudJoinGrace;
    businessCloudCopyLoader = (read, s) async {
      loads++;
      expect(sameDirectoryScope(s, scope), isTrue);
      return (snapshot: cloud, at: madeAt);
    };
    businessCloudJoinGrace = const Duration(milliseconds: 150);
    addTearDown(() {
      businessCloudCopyLoader = keptLoader;
      businessCloudJoinGrace = keptGrace;
    });

    addTearDown(BranchScope.clear);
    await BranchScope.save(
        token: 'fixture-branch-token', branchId: scope.branchId, branchName: 'الرئيسي',
        organizationId: workspace.organizationId, allMode: false);
    final connectivity = ConnectivityService(debugOnline: true);
    addTearDown(connectivity.dispose);
    final box = ProviderContainer(overrides: [
      businessLocalLedgerScopeProvider.overrideWithValue(scope),
      directoryPilotStoreProvider.overrideWithValue(fresh),
      connectivityServiceProvider.overrideWithValue(connectivity),
      secureStorageProvider.overrideWithValue(_Vault(workspace.accountId, _id())),
      businessRelayHttpProvider.overrideWithValue(relay),
      currentUserProvider.overrideWithValue(null),
    ]);
    addTearDown(box.dispose);
    final keep = box.listen(businessSyncBackgroundRuntime, (_, __) {});
    addTearDown(keep.close);

    Future<void> until(bool Function() done, String what) async {
      for (var i = 0; i < 400 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(done(), isTrue, reason: what);
    }

    // 1) Waiting is said at once; within moments the store is open from the
    //    server copy — the merchant is still offline.
    await until(() => box.read(businessSyncWaitingCopyProvider), 'the device knows it waits for the store');
    await until(() => box.read(businessSyncCloudCopyProvider) != null, 'the server copy was opened');
    expect(box.read(businessSyncCloudCopyProvider), madeAt);
    expect(loads, 1);
    expect(asked, contains('/business-relay/snapshot/request'));
    expect(await balance(fresh), 100000 - 2500, reason: 'the store as of its last copy, the offline movement included');
    expect(await fresh.withSync(scope, (db) => db.syncResyncPending()), isTrue,
        reason: 'the live copy is still asked for');
    expect(box.read(businessSyncWaitingCopyProvider), isTrue);

    // 2) It works on that copy: the movement is kept and leaves the device.
    await fresh.withLedger(grant, () => scope,
        (ledger) => ledger.move(grant, commandId: _id(), accountId: cash, amountMinor: 500, withdraw: true));
    expect(await balance(fresh), 100000 - 3000);
    expect(loads, 1, reason: 'the server copy is taken once');

    // 3) The merchant is back online with newer work; his device serves the
    //    live copy. The newcomer is brought up to date by itself.
    await merchant.withLedger(grant, () => scope,
        (ledger) => ledger.move(grant, commandId: _id(), accountId: cash, amountMinor: 7000, withdraw: false));
    await merchant.withSync(scope, (db) async {
      final out = await db.syncOutbox();
      await db.syncPushed({for (var i = 0; i < out.length; i++) out[i].id: i + 1});
    });
    live = Map<String, Object?>.from(
        jsonDecode(jsonEncode(await merchant.withSync(scope, (db) => db.syncSnapshot()))) as Map);
    await until(() => !box.read(businessSyncWaitingCopyProvider), 'the live copy arrived');
    expect(box.read(businessSyncCloudCopyProvider), isNull);
    expect(asked, contains('/business-relay/snapshot/applied'));
    expect(await fresh.withSync(scope, (db) => db.syncResyncPending()), isFalse);
    expect(await fresh.withSync(scope, (db) => db.syncProvisionalCopy()), isNull);
    // The merchant's newer deposit is here, and the newcomer's own movement
    // (not in the merchant's copy yet) is still on top of it.
    expect(await balance(fresh), 100000 - 2500 + 7000 - 500);
    expect(loads, 1);
  }, skip: !DirectoryPilotBuild.enabled, timeout: const Timeout(Duration(minutes: 2)));

  test('a device that already holds the store never swaps it for the server copy', () async {
    // (engine rule the runtime relies on)
    final workspace = DirectoryWorkspace(server: 'http://localhost:18083/api/v1', organizationId: _id(), accountId: _id());
    final root = await Directory.systemTemp.createTemp('fyona-cloud-join-held-');
    addTearDown(() => root.delete(recursive: true));
    final db = await DirectoryDatabase.open(root: root, workspace: workspace, keys: FixtureDirectoryKeys());
    addTearDown(db.close);
    expect(await db.syncProvisionalCopy(), isNull);
    await db.syncMarkResync(true);
    await db.syncApplySnapshot({'v': 2, 'confirmed_through': 0, 'tables': const {}, 'operations': const []},
        provisional: DateTime.utc(2026, 12, 22));
    expect(await db.syncResyncPending(), isTrue);
    expect(await db.syncProvisionalCopy(), DateTime.utc(2026, 12, 22));
    // Nobody else holds the store after all: the copy it works on is the account's.
    await db.syncMarkResync(false);
    expect(await db.syncProvisionalCopy(), isNull);
  });
}
