// Owner 19-12: a whole other accounting system (thousands of customers and
// suppliers, products, banks holding several currencies each) is imported
// on one device; the merchant's other devices must end with exactly the
// same data even on a weak connection (small batches, batches delivered
// twice, rounds that bring nothing).
//
// The file is built here in the shape of the owner's own test file: names
// of currencies instead of codes, a balances table beside the accounts
// table (one row per bank and currency), a notes table that is nobody's
// data.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/import/business_import.dart';
import 'package:fyona_flutter/core/import/import_plan.dart';
import 'package:fyona_flutter/core/import/import_session.dart';
import 'package:fyona_flutter/core/import/import_source.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/core_business/data/local_commerce/local_commerce_api.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../support/directory_test_keys.dart';

String _id() => const Uuid().v4();

const _customers = 320, _suppliers = 420, _products = 120;
const _currencies = {
  'YER_OLD': 'ريال يمني قديم',
  'YER_NEW': 'ريال يمني جديد',
  'USD': 'دولار أمريكي',
  'SAR': 'ريال سعودي',
};
const _banks = ['بنك التضامن', 'مصرف الراجحي', 'كاش'];

Map<String, dynamic> _entitlement() => {
      'status': 'active', 'business_setup_completed': true,
      'sections': {'business': {'active': true, 'end_date': DateTime.now().add(const Duration(days: 2)).toIso8601String()}},
    };

Future<File> _otherSystem(String path) async {
  final db = await databaseFactoryFfi.openDatabase(path);
  await db.execute('CREATE TABLE currencies(code text primary key,name text unique)');
  await db.execute('CREATE TABLE categories(id text primary key,name text unique)');
  await db.execute('CREATE TABLE customers(id text primary key,name text unique,phone text unique,balance integer,currency text references currencies(name))');
  await db.execute('CREATE TABLE suppliers(id text primary key,name text unique,phone text unique,balance integer,currency text references currencies(name))');
  await db.execute('CREATE TABLE products(id text primary key,name text unique,category text references categories(name),barcode text unique,unit text,quantity integer,purchase_price integer,sale_price integer,currency text references currencies(name))');
  await db.execute('CREATE TABLE accounts(id text primary key,name text unique,country text,kind text)');
  await db.execute('CREATE TABLE balances(account_id text references accounts,account_name text,currency text references currencies(name),opening_balance integer,current_balance integer,primary key(account_id,currency))');
  await db.execute('CREATE TABLE notes(note text)');
  final b = db.batch();
  for (final e in _currencies.entries) {
    b.insert('currencies', {'code': e.key, 'name': e.value});
  }
  b.insert('categories', {'id': 'G1', 'name': 'خضروات'});
  b.insert('categories', {'id': 'G2', 'name': 'معلبات'});
  for (var i = 1; i <= _customers; i++) {
    b.insert('customers', {'id': 'C$i', 'name': 'عميل رقم $i', 'phone': '0001${'$i'.padLeft(5, '0')}',
      'balance': i % 3 == 0 ? i * 100 : 0, 'currency': 'ريال يمني جديد'});
  }
  for (var i = 1; i <= _suppliers; i++) {
    b.insert('suppliers', {'id': 'S$i', 'name': 'مورد رقم $i', 'phone': '0002${'$i'.padLeft(5, '0')}',
      'balance': i % 2 == 0 ? i * 1000 : 0, 'currency': 'ريال يمني جديد'});
  }
  for (var i = 1; i <= _products; i++) {
    b.insert('products', {'id': 'P$i', 'name': 'منتج رقم $i', 'category': i.isEven ? 'خضروات' : 'معلبات',
      'barcode': '20000000${'$i'.padLeft(5, '0')}', 'unit': 'حبة', 'quantity': 5 + i % 7,
      'purchase_price': 100 + i, 'sale_price': 150 + i, 'currency': 'ريال يمني جديد'});
  }
  for (final (n, bank) in _banks.indexed) {
    b.insert('accounts', {'id': 'A$n', 'name': bank, 'country': 'اليمن', 'kind': bank == 'كاش' ? 'صندوق' : 'بنك'});
    for (final (c, cur) in _currencies.values.indexed) {
      final amount = (n + 1) * 1000 + c * 10;
      b.insert('balances', {'account_id': 'A$n', 'account_name': bank, 'currency': cur,
        'opening_balance': amount, 'current_balance': amount});
    }
  }
  b.insert('notes', {'note': 'بيانات افتراضية للاختبار.'});
  await b.commit(noResult: true);
  await db.close();
  return File(path);
}

/// The relay over a weak connection: [chunk] records a round, some rounds
/// bring nothing, some bring a batch the device already has.
final class _WeakRelay {
  int head = 0;
  final ops = <String, ({int seq, Map<String, Object?> payload, String? branch})>{};
  final inbox = <String, Set<String>>{};
  final delivered = <String, List<String>>{};
  var rounds = 0, repeats = 0, empties = 0;

  Future<void> push(DirectoryDatabase db, String replica, {int chunk = 45}) async {
    final sequenced = <String, int>{};
    for (final op in (await db.syncOutbox()).take(chunk)) {
      final seen = ops[op.id];
      final seq = seen?.seq ?? ++head;
      if (seen == null) {
        ops[op.id] = (seq: seq, payload: op.payload, branch: op.branchId);
        for (final other in inbox.keys) {
          if (other != replica) inbox[other]!.add(op.id);
        }
      }
      sequenced[op.id] = seq;
    }
    if (sequenced.isNotEmpty) await db.syncPushed(sequenced);
  }

  /// One pull round. True when the inbox is empty.
  Future<bool> pull(DirectoryDatabase db, String replica, {int chunk = 60}) async {
    rounds++;
    final waiting = inbox[replica]!.toList()..sort((a, b) => ops[a]!.seq.compareTo(ops[b]!.seq));
    if (rounds % 4 == 0) {
      empties++; // the request died on the way
      return waiting.isEmpty;
    }
    var ids = waiting.take(chunk).toList();
    final before = delivered[replica] ??= [];
    if (rounds % 3 == 0 && before.isNotEmpty) {
      repeats++; // an earlier batch arrives again
      ids = [...before.take(chunk ~/ 2), ...ids];
    }
    final drained = waiting.length <= chunk;
    final stored = await db.syncApply([
      for (final id in ids) (id: id, seq: ops[id]!.seq, kind: 'ops', branchId: ops[id]!.branch, payload: ops[id]!.payload),
    ], drained: drained, head: head);
    for (final id in stored) {
      if (inbox[replica]!.remove(id)) before.add(id);
    }
    return inbox[replica]!.isEmpty;
  }
}

void main() {
  if (!DirectoryPilotBuild.signupEnabled) {
    test('other system full sync', () {}, skip: 'needs the QA directory defines');
    return;
  }
  sqfliteFfiInit();

  test('a whole other system imported on device A is exactly the same on device B over a weak connection', () async {
    final tmp = await Directory.systemTemp.createTemp('fyona-other-system-');
    addTearDown(() => tmp.delete(recursive: true));
    final w = DirectoryWorkspace(server: DirectoryPilotBuild.baseUrl, accountId: _id(), organizationId: _id());
    final scope = DirectoryAccess(workspace: w, branchId: _id(), readable: DirectoryPartyKind.values.toSet(),
        writable: DirectoryPartyKind.values.toSet(), financialCutover: true);
    final grant = BusinessLedgerAccess(scope, BusinessLedgerAction.values.toSet());
    final relay = _WeakRelay();
    final file = await _otherSystem('${tmp.path}/Accounting.db');

    Future<(DirectoryDatabase, String)> open(Directory root) async {
      final db = await DirectoryDatabase.open(root: root, workspace: w, keys: FixtureDirectoryKeys(root));
      final replica = await db.syncReplicaId();
      await db.syncSetAuthor(userId: w.accountId, name: 'owner');
      relay.inbox.putIfAbsent(replica, () => {});
      return (db, replica);
    }

    /// What a device holds, read the way the screens read it.
    Future<Map<String, Object?>> facts(Directory root) async {
      final store = DirectoryPilotStore(root: () async => root, keys: FixtureDirectoryKeys(root));
      await store.remember(scope, _entitlement());
      final inv = LocalInventoryApi(ApiClient(dio: Dio()), LocalCommerceBridge(store, () => scope, (_) => true));
      final accounts = await store.withLedger(grant, () => scope, (l) => l.accounts(grant));
      final products = <String>[];
      for (var page = 1;; page++) {
        final p = await inv.listProducts(page: page, perPage: 500);
        products.addAll([for (final x in p) '${x['name']}|${x['barcode']}|${x['quantity'] ?? x['stock']}']);
        if (p.length < 500) break;
      }
      final customers = await store.search(scope, DirectoryPartyKind.customer, '', limit: 100000);
      final suppliers = await store.search(scope, DirectoryPartyKind.supplier, '', limit: 100000);
      final debts = <String, Object?>{};
      for (final cur in _currencies.keys) {
        final rep = await store.withLedger(grant, () => scope, (l) => l.debtReport(grant, currency: cur));
        debts[cur] = '${(rep['customers'] as Map)['total']}/${(rep['suppliers'] as Map)['total']}';
      }
      final out = {
        'accounts': [for (final a in accounts) '${a['bank_name']}|${a['currency']}|${a['balance_minor']}']..sort(),
        'products': products..sort(),
        'categories': [for (final c in await inv.categories()) '${c['name']}']..sort(),
        'customers': [for (final p in customers) '${p.name}|${p.phone}']..sort(),
        'suppliers': [for (final p in suppliers) '${p.name}|${p.phone}']..sort(),
        'debts': debts,
      };
      await store.close();
      return out;
    }

    final rootA = Directory('${tmp.path}/a')..createSync();
    final rootB = Directory('${tmp.path}/b')..createSync();
    var (dbA, repA) = await open(rootA);
    var (dbB, repB) = await open(rootB);
    await dbA.close();

    // Device A: the smart import, in the order the page applies it.
    final store = DirectoryPilotStore(root: () async => rootA, keys: FixtureDirectoryKeys(rootA));
    await store.remember(scope, _entitlement());
    final registry = await ImportRegistry.open('${tmp.path}/reg-a.sqlite', '');
    final inv = LocalInventoryApi(ApiClient(dio: Dio()), LocalCommerceBridge(store, () => scope, (_) => true));
    final imp = BusinessImporter(store: store, access: scope, registry: registry,
        createProduct: inv.createProduct, deleteProduct: inv.deleteProduct,
        categories: inv.categories, createCategory: inv.createCategory,
        createUnit: inv.createUnit, addBarcode: inv.addBarcode);
    final s = await ImportSession.analyze(await readImportFile(file), currency: 'YER_NEW', enabled: _currencies.keys.toSet());
    s.existing = await imp.existingNames();
    await s.buildReviews();
    final sha = '${sha256.convert(file.readAsBytesSync())}';
    int order(ImportTarget t) => t == ImportTarget.accounts ? 0 : t == ImportTarget.products ? 1 : 2;
    final ready = [for (final e in s.reviews.entries) if (e.value.acceptedCount > 0) e]
      ..sort((a, b) => order(a.value.target).compareTo(order(b.value.target)));
    for (final e in ready) {
      await imp.apply(e.value.toPreview(), fileSha: '$sha|${e.key.table.name}', fileName: 'Accounting.db');
    }
    expect(imp.skippedRows, isEmpty);
    await registry.close();
    await store.close();

    final onA = await facts(rootA);
    // The file itself, record for record.
    expect((onA['customers'] as List).length, _customers);
    expect((onA['suppliers'] as List).length, _suppliers);
    expect((onA['products'] as List).length, _products);
    expect(onA['categories'], containsAll(['خضروات', 'معلبات']));
    expect(onA['accounts'], [
      for (final (n, bank) in _banks.indexed)
        for (final (c, cur) in _currencies.keys.indexed) '$bank|$cur|${((n + 1) * 1000 + c * 10) * 100}',
    ]..sort(), reason: 'each bank holds its four currencies with their own balances');
    var customersDebt = 0, suppliersDebt = 0;
    for (var i = 1; i <= _customers; i++) {
      if (i % 3 == 0) customersDebt += i * 100;
    }
    for (var i = 1; i <= _suppliers; i++) {
      if (i.isEven) suppliersDebt += i * 1000;
    }
    expect((onA['debts'] as Map)['YER_NEW'], '$customersDebt.00/$suppliersDebt.00');

    // Device B over the weak connection.
    (dbA, repA) = await open(rootA);
    var done = false;
    for (var round = 0; round < 4000 && !done; round++) {
      await relay.push(dbA, repA);
      final empty = await relay.pull(dbB, repB);
      done = empty && (await dbA.syncOutbox()).isEmpty;
    }
    expect(done, isTrue, reason: 'everything left A and reached B');
    expect(relay.repeats, greaterThan(0), reason: 'batches really arrived twice');
    expect(relay.empties, greaterThan(0), reason: 'rounds really failed');
    await dbA.close();
    await dbB.close();

    final onB = await facts(rootB);
    for (final k in onA.keys) {
      expect(onB[k], onA[k], reason: '$k on device B is exactly what device A holds');
    }
    // And A itself was not changed by the sync.
    expect(await facts(rootA), onA);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
