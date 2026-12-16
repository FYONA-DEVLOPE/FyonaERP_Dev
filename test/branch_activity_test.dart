import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/core_business/data/local_commerce/local_commerce_api.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/inventory/data/inventory_api.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

/// Owner 16-12: a restore after a reset brought nothing back — the reset
/// had made a new, empty main branch. That branch (only its starting cash
/// accounts in it) is told apart from a branch something was done in.
void main() {
  final workspace = DirectoryWorkspace(server: DirectoryPilotBuild.baseUrl, accountId: _id(), organizationId: _id());
  DirectoryAccess scope() => DirectoryAccess(
        workspace: workspace,
        branchId: _id(),
        readable: DirectoryPartyKind.values.toSet(),
        writable: DirectoryPartyKind.values.toSet(),
        financialCutover: true,
      );
  late Directory root;
  late DirectoryPilotStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fyona-branch-activity-');
    store = DirectoryPilotStore(root: () async => root, keys: FixtureDirectoryKeys());
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  Future<void> prepare(DirectoryAccess selected) => store.remember(selected, {
        'status': 'active',
        'business_setup_completed': true,
        'sections': {
          'business': {'active': true, 'end_date': DateTime.now().add(const Duration(days: 1)).toIso8601String()},
        },
      });

  test('a branch with only its starting cash accounts has no activity; one with a product has', () async {
    final fresh = scope(), used = scope();
    for (final access in [fresh, used]) {
      await prepare(access);
      final grant = BusinessLedgerAccess(access, BusinessLedgerAction.values.toSet());
      await store.withLedger(grant, () => access,
          (l) => l.initializeBankCash(grant, commandId: _id(), currencies: const ['SAR', 'USD']));
    }
    final bridge = LocalCommerceBridge(store, () => used, (_) => true);
    await LocalInventoryApi(ApiClient(dio: Dio()), bridge)
        .createProduct({'name': 'Shelf item', 'unit': 'قطعة', 'price': 20.0, 'stock': 5});
    final data = await store.withSync(used, (db) => db.branchesWithData());
    final active = await store.withSync(used, (db) => db.branchesWithActivity());
    expect(data, containsAll([fresh.branchId, used.branchId]));
    expect(active, {used.branchId});
  });
}
