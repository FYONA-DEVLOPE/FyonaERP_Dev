import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/backup/backup_bridges.dart';
import 'package:fyona_flutter/core/backup/backup_crypto.dart';
import 'package:fyona_flutter/core/backup/backup_worker.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/core_business/data/local_commerce/local_commerce_api.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

/// Owner 21-12: «on the computer, when I open the products to choose from
/// (with or without categories), or the suppliers or the customers, and
/// they are very many, they appear after a while. Everything is stored on
/// the device: they must be there the moment I open.»
///
/// A real ledger on disk with thousands of products, customers and
/// suppliers; every list a picker opens is timed.
void main() {
  final workspace = DirectoryWorkspace(server: DirectoryPilotBuild.baseUrl, accountId: _id(), organizationId: _id());
  late Directory root;
  late DirectoryPilotStore store;
  late FixtureDirectoryKeys keys;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fyona-picker-speed-');
    keys = FixtureDirectoryKeys();
    store = DirectoryPilotStore(root: () async => root, keys: keys);
  });

  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  if (!DirectoryPilotBuild.signupEnabled) return;

  test('thousands of products, customers and suppliers: every picker list answers at once', () async {
    const products = 6000, parties = 4000;
    final access = DirectoryAccess(
      workspace: workspace,
      branchId: _id(),
      readable: DirectoryPartyKind.values.toSet(),
      writable: DirectoryPartyKind.values.toSet(),
      financialCutover: true,
    );
    await store.remember(access, {
      'status': 'active',
      'business_setup_completed': true,
      'sections': {
        'business': {'active': true, 'end_date': DateTime.now().add(const Duration(days: 1)).toIso8601String()},
      },
    });
    final bridge = LocalCommerceBridge(store, () => access, (_) => true);
    final client = ApiClient(dio: Dio());
    final inventory = LocalInventoryApi(client, bridge);
    final sales = LocalSalesApi(client, bridge);
    final purchases = LocalPurchaseApi(client, bridge);

    final fill = Stopwatch()..start();
    final cats = [for (var i = 0; i < 12; i++) '${(await inventory.createCategory('تصنيف $i'))['id']}'];
    final ids = <String>[];
    for (var i = 0; i < products; i++) {
      final p = await inventory.createProduct({
        'name': 'منتج رقم $i ${i.isEven ? 'حليب' : 'Juice'}',
        'unit': 'قطعة',
        'price': 5.0 + i % 40,
        'cost_price': 3.0,
        'cost_currency': 'SAR',
        'stock': 10 + i % 7,
        'barcode': '${6281000000000 + i}',
        'description': 'وصف المنتج رقم $i ' * 4,
      });
      ids.add('${p['id']}');
    }
    // Half of them in categories.
    for (var c = 0; c < cats.length; c++) {
      await inventory.classifyProducts(
        [for (var i = c; i < products ~/ 2; i += cats.length) ids[i]],
        commandId: _id(),
        categoryId: cats[c],
      );
    }
    for (var i = 0; i < parties; i++) {
      await sales.createCustomer(name: 'عميل رقم $i', phone: '05${10000000 + i}', commandId: _id());
      await purchases.createSupplier(name: 'مورد رقم $i', phone: '05${50000000 + i}', commandId: _id());
    }
    // ignore: avoid_print
    print('filled in ${fill.elapsed.inSeconds}s');

    final times = <String, int>{};
    Future<T> timed<T>(String what, Future<T> Function() run) async {
      // The slowest of three: what the merchant can meet.
      var worst = 0;
      late T out;
      for (var i = 0; i < 3; i++) {
        final w = Stopwatch()..start();
        out = await run();
        if (w.elapsedMilliseconds > worst) worst = w.elapsedMilliseconds;
      }
      times[what] = worst;
      return out;
    }

    // What the product picker asks for when it opens and at each pill.
    expect(await timed('all products', () => inventory.listProducts(search: '', perPage: 30)), hasLength(30));
    expect(await timed('without category', () => inventory.listProducts(search: '', perPage: 30, uncategorized: true)),
        hasLength(30));
    expect(await timed('categories', () => inventory.categories()), hasLength(12));
    expect(
        await timed('one category', () => inventory.listProducts(search: '', perPage: 30, categoryId: cats[3])),
        hasLength(30));
    expect(await timed('search name', () => inventory.listProducts(search: 'رقم 4321', perPage: 30)), hasLength(1));
    expect(await timed('search latin', () => inventory.listProducts(search: 'JUICE', perPage: 30)), hasLength(30));
    expect(await timed('search barcode', () => inventory.listProducts(search: '6281000005999', perPage: 30)),
        hasLength(1));
    expect(await timed('invoice quick search', () => sales.searchProducts('حليب')), hasLength(20));
    expect(await timed('next page', () => inventory.listProducts(search: '', perPage: 30, page: 100)), hasLength(30));
    expect(await timed('customers', () => sales.searchCustomers('')), hasLength(20));
    expect(await timed('customers search', () => sales.searchCustomers('رقم 3999')), hasLength(1));
    expect(await timed('suppliers', () => purchases.searchSuppliers('')), hasLength(20));
    expect(await timed('suppliers search', () => purchases.searchSuppliers('0550003999')), hasLength(1));
    // ignore: avoid_print
    print('picker lists (ms, slowest of 3): $times');
    // This machine is far quicker than a weak computer: the budget leaves
    // room for a device ten times slower to still answer within a blink.
    for (final e in times.entries) {
      // A shared CI runner (other jobs on the same cores) gets room; the
      // measured figures are printed either way.
      expect(e.value, lessThan(Platform.environment.containsKey('CI') ? 250 : 40),
          reason: '${e.key} took ${e.value} ms');
    }

    // Owner 21-12: «the restore is very slow although the records are about
    // 8200 — all of them must come back, quickly, none missing.» The same
    // account (more than 14 000 records): backed up, reset, restored.
    final path = DirectoryDatabase.filePath(root, workspace);
    final dbKey = keys.memory[workspace.storageId]!;
    final keyBytes = await BackupKeys.keyBytes(await BackupKeys.newKey());
    final local = '${root.path}/backups';
    final w = Stopwatch()..start();
    final job = await runBackupJob(BackupJob(dbPath: path, dbKeyHex: dbKey, backupKey: keyBytes, wrappedKey: const {},
        scope: 'business:test', localRoot: local, state: const {}));
    expect(job.error, isNull);
    final backupMs = w.elapsedMilliseconds;
    await store.withSync(access, (db) => db.syncWipe());
    expect(await inventory.listProducts(perPage: 5), isEmpty);
    expect(await sales.searchCustomers(''), isEmpty);
    w..reset()..start();
    final copy = '${root.path}/copy.sqlite';
    expect((await runRestoreJob(setRoot: local, backupId: job.state['id'] as String, backupKey: keyBytes,
        targetPath: copy, dbKeyHex: dbKey)).problems, isEmpty);
    final rebuildMs = w.elapsedMilliseconds;
    w..reset()..start();
    await BackupBridges.applyBusiness(copyPath: copy, dbKeyHex: dbKey, access: access, live: store, allowed: () => true);
    final applyMs = w.elapsedMilliseconds;
    // ignore: avoid_print
    print('backup ${backupMs}ms, rebuild ${rebuildMs}ms, apply ${applyMs}ms');
    // Everything is back: every product with its stock, barcode and
    // category, every customer and supplier.
    var seen = 0, inCats = 0;
    for (var page = 1;; page++) {
      final rows = await inventory.listProducts(perPage: 200, page: page);
      if (rows.isEmpty) break;
      for (final r in rows) {
        seen++;
        if (r['category_id'] != null) inCats++;
        expect(r['stock'], greaterThanOrEqualTo(10));
        expect('${r['barcode']}', startsWith('62810'));
      }
    }
    expect(seen, products);
    expect(inCats, products ~/ 2);
    expect(await sales.searchCustomers('رقم 3999'), hasLength(1));
    expect(await sales.searchCustomers('رقم 0'), isNotEmpty);
    expect(await purchases.searchSuppliers('0550003999'), hasLength(1));
    for (final kind in DirectoryPartyKind.values) {
      expect(await store.search(access, kind, '', limit: 100000), hasLength(parties), reason: kind.name);
    }
    expect(rebuildMs + applyMs, lessThan(Platform.environment.containsKey('CI') ? 90000 : 20000), reason: 'restore of 14 000 records');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
