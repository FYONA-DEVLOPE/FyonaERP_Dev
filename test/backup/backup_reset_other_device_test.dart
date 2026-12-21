// Owner 21-12: «a copy of about 4.5 MB on the computer and on FYONA SERVER;
// the restore finished and nothing came back — only the empty branches».
//
// The account had been reset from ANOTHER of its devices. This device
// emptied its copy when told, and its automatic backup then wrote the
// emptiness over the very copies that held the data: the set on FYONA
// SERVER went on with the deletions and the file in the FYONA folder was
// replaced. A reset must never touch a copy made before it.
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/backup/backup_coordinator.dart';
import 'package:fyona_flutter/core/backup/backup_crypto.dart';
import 'package:fyona_flutter/core/backup/backup_worker.dart';
import 'package:fyona_flutter/core/backup/device_backup_folder.dart';
import 'package:fyona_flutter/core/media/media_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'backup_coordinator_test.dart' show FakeCloud;

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late FakeCloud cloud;
  late SecretKey account;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('fyona-bkr-');
    cloud = await FakeCloud.start();
    account = await BackupKeys.newKey();
    DeviceBackupFolder.folderOverride = () async => Directory('${dir.path}/Download/FYONA ERP');
  });
  tearDown(() async {
    await BackupCoordinator.settled();
    DeviceBackupFolder.folderOverride = null;
    await cloud.close();
    await dir.delete(recursive: true);
  });

  Future<BackupSpace> space() async {
    final path = '${dir.path}/ledger.sqlite';
    final db = await openLedgerFile(path, '', create: true);
    await db.execute('CREATE TABLE IF NOT EXISTS t (id INTEGER PRIMARY KEY, v TEXT, amount INTEGER)');
    await db.close();
    return BackupSpace(id: 'b-test', section: MediaSection.business, dbPath: path, dbKeyHex: '',
        accountKey: () async => account, extras: () async => {'branches': [{'id': 'main', 'name': 'الرئيسي'}]});
  }

  Future<void> write(String path, String sql) async {
    final db = await openLedgerFile(path, '');
    await db.execute(sql);
    await db.close();
  }

  /// What the sync engine does when the account was reset (syncWipe): every
  /// table of the copy is emptied.
  Future<void> wipe(String path) async {
    final db = await openLedgerFile(path, '');
    final tables = [
      for (final r in await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'"))
        r['name'] as String,
    ];
    await db.transaction((txn) async {
      for (final t in tables) {
        await txn.delete(t);
      }
    });
    await db.close();
  }

  Future<int> rowsIn(String path) async {
    final db = await openLedgerFile(path, '');
    try {
      return (await db.rawQuery('SELECT COUNT(*) AS n FROM t')).single['n']! as int;
    } finally {
      await db.close();
    }
  }

  test('a reset told by another device never empties the copies made before it', () async {
    final s = await space();
    final c = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/pc'), deviceEvery: Duration.zero);
    await c.ensureEnabled(s);
    for (var i = 0; i < 400; i++) {
      await write(s.dbPath, "INSERT INTO t VALUES ($i, '${'x' * 120}', $i)");
    }
    expect((await c.runNow(s)).cloudError, isNull);
    final file = await c.refreshDeviceFile(s);
    expect(file, isNotNull);
    final before = (await c.listSets(s)).single;

    // The reset arrives from the other device; the schedule ticks after it.
    await c.accountWasReset(s.id);
    await wipe(s.dbPath);
    await c.accountWasReset(s.id);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect((await c.runNow(s)).lastError, isNull);
    await c.refreshDeviceFile(s);
    // …and the merchant works a little on the fresh account.
    await write(s.dbPath, "INSERT INTO t VALUES (9001, 'بعد التصفير', 1)");
    await c.runNow(s);
    await c.refreshDeviceFile(s);

    // The copy on FYONA SERVER from before the reset still holds everything.
    final sets = await c.listSets(s);
    expect(sets.map((e) => e.id), contains(before.id));
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final fresh = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/new-device'));
    final old = (await fresh.listSets(s)).firstWhere((e) => e.id == before.id);
    final copy = await fresh.rebuild(s, old);
    expect(await rowsIn(copy.path), 400, reason: 'the server copy made before the reset');
    expect(copy.extras?['branches'], isNotEmpty);

    // The file in the FYONA folder from before the reset is still there, whole.
    final files = await fresh.deviceFiles(s);
    final kept = files.where((f) => f.name == file!.name).toList();
    expect(kept, hasLength(1), reason: 'the device copy made before the reset is never replaced');
    expect(kept.single.size, file!.size);
    final back = await fresh.restoreDeviceFile(s, kept.single);
    expect(await rowsIn(back.path), 400, reason: 'the device copy made before the reset');
  }, timeout: const Timeout(Duration(minutes: 3)));

  // Owner 21-12: «one copy only on the device and on FYONA SERVER; it is
  // updated by itself — only its data and size change, its name stays. A
  // new numbered copy only when the merchant makes one himself.»
  test('one copy: updated in place for hundreds of runs; a new one only by «create a new copy»', () async {
    final s = await space();
    final c = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/pc'), deviceEvery: Duration.zero);
    await c.ensureEnabled(s);
    await write(s.dbPath, "INSERT INTO t VALUES (1, 'أول', 1)");
    await c.runNow(s);
    final file = (await c.refreshDeviceFile(s))!;
    final set = (await c.listSets(s)).single;
    expect(set.updating, isTrue, reason: 'this device keeps it up to date');
    // A working day: far more runs than one set held before (200 parts).
    for (var i = 0; i < 230; i++) {
      await write(s.dbPath, "INSERT INTO t VALUES (${100 + i}, 'x', $i)");
      expect((await c.runNow(s)).lastError, isNull);
    }
    await c.refreshDeviceFile(s);
    final sets = await c.listSets(s);
    expect(sets.map((e) => e.id), [set.id], reason: 'the same copy on the device and on FYONA SERVER');
    expect((await c.deviceFiles(s)).map((f) => f.name), [file.name], reason: 'the same file, the same name');
    expect(cloud.partsDeleted, isNotEmpty, reason: 'the parts a fresh snapshot replaced leave FYONA SERVER too');
    final parts = cloud.objects.keys.where((k) => k.startsWith('b/${set.id}/d-')).length;
    expect(parts, lessThan(200), reason: 'the server copy holds one snapshot and the parts after it');
    // It restores whole, on a new device, from the server and from the file.
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final other = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/phone'));
    expect(await rowsIn((await other.rebuild(s, (await other.listSets(s)).single)).path), 231);
    expect(await rowsIn((await other.restoreDeviceFile(s, (await other.deviceFiles(s)).single)).path), 231);
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('«create a new copy»: a new number; the one before stays as it was; updates go into the new one', () async {
    final s = await space();
    final c = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/pc'), deviceEvery: Duration.zero);
    await c.ensureEnabled(s);
    await write(s.dbPath, "INSERT INTO t VALUES (1, 'أول', 1)");
    await c.runNow(s);
    await c.refreshDeviceFile(s);
    final first = (await c.listSets(s)).single.id;
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await write(s.dbPath, "INSERT INTO t VALUES (2, 'ثاني', 2)");
    expect((await c.newServerCopy(s)).cloudError, isNull);
    await c.newDeviceCopy(s);
    await write(s.dbPath, "INSERT INTO t VALUES (3, 'ثالث', 3)");
    await c.runNow(s);
    await c.refreshDeviceFile(s);
    final sets = await c.listSets(s);
    expect(sets, hasLength(2));
    final old = sets.firstWhere((e) => e.id == first), now = sets.firstWhere((e) => e.id != first);
    expect((old.frozen, old.updating, now.updating), (true, false, true));
    expect(oneUpdatingCopy(sets), hasLength(2), reason: 'both are the merchant\'s copies: both listed');
    expect(await rowsIn((await c.rebuild(s, old)).path), 1, reason: 'the copy before stays as it was');
    expect(await rowsIn((await c.rebuild(s, now)).path), 3, reason: 'updates go into the new copy');
    final files = await c.deviceFiles(s);
    expect(files, hasLength(2));
    expect(await rowsIn((await c.restoreDeviceFile(s, files.first)).path), 3);
    expect(await rowsIn((await c.restoreDeviceFile(s, files.last)).path), 1);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('several devices of one account: FYONA SERVER lists ONE updating copy, the freshest; nothing is deleted', () async {
    final s = await space();
    final pc = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/pc'));
    await pc.ensureEnabled(s);
    await write(s.dbPath, "INSERT INTO t VALUES (1, 'أول', 1)");
    await pc.runNow(s);
    final pcSet = (await pc.listSets(s)).single.id;
    // The phone of the same account (its own storage, the same account key).
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final phone = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/phone'));
    await phone.ensureEnabled(s);
    await write(s.dbPath, "INSERT INTO t VALUES (2, 'ثاني', 2)");
    await phone.runNow(s);
    final all = await phone.listSets(s);
    expect(all.where((e) => e.cloud), hasLength(2), reason: 'each device keeps its copy; none is deleted');
    expect(all.where((e) => e.cloud).map((e) => e.live).toSet(), hasLength(2));
    final shown = oneUpdatingCopy(all).where((e) => e.cloud).toList();
    expect(shown, hasLength(1));
    expect(shown.single.id, isNot(pcSet), reason: 'the freshest one');
    expect(cloud.deleted, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('after a reset nothing is written until the account holds something again', () async {
    final s0 = await space();
    var has = true;
    final s = BackupSpace(id: s0.id, section: s0.section, dbPath: s0.dbPath, dbKeyHex: '',
        accountKey: () async => account, hasData: () async => has);
    final c = BackupCoordinator(remoteFor: (_) => cloud, root: () async => Directory('${dir.path}/pc'), deviceEvery: Duration.zero);
    await c.ensureEnabled(s);
    await write(s.dbPath, "INSERT INTO t VALUES (1, 'أول', 1)");
    await c.runNow(s);
    await c.refreshDeviceFile(s);
    final before = (await c.listSets(s)).single.id;
    await c.accountWasReset(s.id);
    await wipe(s.dbPath);
    await c.accountWasReset(s.id);
    has = false;
    for (var i = 0; i < 3; i++) {
      await c.runNow(s);
      await c.refreshDeviceFile(s);
    }
    expect((await c.listSets(s)).map((e) => e.id), [before], reason: 'the emptied account is not a new copy');
    expect(await c.deviceFiles(s), hasLength(1));
    // The merchant enters data (or restores): a new copy starts by itself.
    has = true;
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await write(s.dbPath, "INSERT INTO t VALUES (5, 'جديد', 5)");
    await c.runNow(s);
    await c.refreshDeviceFile(s);
    final sets = await c.listSets(s);
    expect(sets, hasLength(2));
    expect(sets.firstWhere((e) => e.id == before).frozen, isTrue);
    expect(await c.deviceFiles(s), hasLength(2));
    // «Back up now» right after a reset is the merchant's own word: it runs.
    await c.accountWasReset(s.id);
    has = false;
    expect((await c.runNow(s, force: true)).lastError, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
