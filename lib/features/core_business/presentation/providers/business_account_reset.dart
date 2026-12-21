import 'dart:io';

import 'package:dio/dio.dart';

import '../../../../core/backup/backup_providers.dart';
import '../../../../core/update/pre_migration_copy.dart';
import '../../../../core/utils/document_number.dart';
import '../../../branches/data/branch_api.dart';
import '../../data/local_directory/directory_database.dart';
import '../../data/local_directory/directory_pilot.dart';
import '../../data/local_directory/directory_secure_storage.dart';
import 'remote_business_reset.dart';

/// What a reset of the whole Business account did.
typedef BusinessResetResult = ({int otherDevices, bool backupKept});

/// Factory reset of the owner's Business account, on a device ledger
/// (owner, 28-11): every branch's records, banks, balances, products,
/// invoices and the Business Sara conversation are emptied — on this phone,
/// on the owner's other phones and in every employee's copy of this
/// workspace (their personal data is never touched).
///
/// 1. A last backup copy is written to the phone first and kept (the
///    automatic refresh never replaces it), so the data can come back.
/// 2. The server drops what is still on its way and tells every other
///    device of the account to empty its copy.
/// 3. This phone empties its own copy (its import history too); the next
///    backup starts a new set.
///
/// The caller clears the screens' state afterwards.
Future<BusinessResetResult> resetBusinessAccount(BackupRead read, {String? grant}) async {
  final scope = read(businessLocalLedgerScopeProvider);
  final store = read(directoryPilotStoreProvider);
  final owner = scope != null && !scope.member;
  String? replica;
  var kept = false;
  final coordinator = read(backupCoordinatorProvider);
  final space = owner ? await resolveBackupSpace(read, BackupKind.business) : null;
  if (owner) {
    if (space != null) {
      try {
        await coordinator.runNow(space, force: true);
        // The one copy on this device takes the very last data, then it is
        // left as it is for good (see accountWasReset).
        kept = await coordinator.saveToDevice(space, replaceNewest: true) != null;
      } catch (_) {
        // No room / no folder: the reset still goes on (the cloud copy stays).
      }
    }
    replica = await store.withSync(scope, (db) => db.syncReplicaId());
  }
  final server = await _askServer(
      () => read(branchApiProvider).resetAllBusiness(replicaId: replica, grant: grant));
  // This device finished this reset itself: the server's later word about
  // it (the old branch context refused, the push) is not news to it.
  final event = server['reset'];
  if (event is Map) await RemoteBusinessReset.markDone('${event['reset_id'] ?? ''}');
  // The branches as the server has them now (the deleted ones gone here too).
  await BranchApi.forgetLocalBranches();
  if (owner) {
    // Before the copy is emptied AND after: the emptying is never written
    // into a backup made so far (the schedule may tick in between).
    await businessBackupAccountReset(read, scope);
    await store.withSync(scope, (db) => db.syncWipe());
    try {
      final root = await businessDirectoryRoot();
      final registry = File('${root.path}/imports/${scope.workspace.storageId}.sqlite');
      if (await registry.exists()) await registry.delete();
      // The copy kept before the last schema upgrade holds pre-reset data.
      await PreMigrationCopy.discard(DirectoryDatabase.filePath(root, scope.workspace));
    } catch (_) {}
    await businessBackupAccountReset(read, scope);
  }
  DocumentSerials.put(const {});
  return (otherDevices: (server['devices_told'] as num?)?.toInt() ?? 0, backupKept: kept);
}

/// How long to wait before asking again (tests shorten it).
Duration businessResetRetryPause = const Duration(seconds: 4);

/// The reset request, asked again when the server gave no real answer
/// (owner 15-12: «الخادم ما رد الحين» although the account had been reset
/// — the answer was lost while the server restarted). Resetting an account
/// that is already reset is harmless, so the same request is safe to
/// repeat; a real refusal (not allowed, not verified) is never repeated.
Future<Map<String, dynamic>> _askServer(
    Future<Map<String, dynamic>> Function() ask) async {
  for (var attempt = 0;; attempt++) {
    try {
      return await ask();
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final noAnswer = status == null || status >= 500;
      if (!noAnswer || attempt >= 2) rethrow;
      await Future<void>.delayed(businessResetRetryPause);
    }
  }
}
