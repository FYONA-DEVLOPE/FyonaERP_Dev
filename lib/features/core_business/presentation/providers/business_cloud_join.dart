import 'dart:async';
import 'dart:io';

import '../../../../core/backup/backup_coordinator.dart';
import '../../../../core/backup/backup_providers.dart';
import '../../../../core/media/media_store.dart';
import '../../data/local_directory/directory_database.dart';
import '../../data/local_directory/directory_scope.dart';
import '../../data/local_directory/directory_secure_storage.dart';

/// The store's last copy on FYONA SERVER, as a full copy a new device can
/// start from (owner 22-12).
///
/// A device that joins a store — the merchant's own new device, or a new
/// employee — used to wait for one of the merchant's devices to come online
/// and hand its copy over: with the merchant's phone off, the newcomer sat
/// in front of an empty store. The merchant's devices keep one copy of the
/// account up to date on FYONA SERVER; the newcomer now opens the store from
/// that copy at once and works on it. It still asks for the live copy: the
/// moment one of the merchant's devices is online, what changed since the
/// server copy arrives and the device is brought up to date by itself.
typedef BusinessCloudCopy = ({Map<String, Object?> snapshot, DateTime at});

/// Tests replace it (no storage server there); null: never tried.
Future<BusinessCloudCopy?> Function(BackupRead read, DirectoryAccess scope)?
    businessCloudCopyLoader =
    Platform.environment.containsKey('FLUTTER_TEST') ? null : loadBusinessCloudCopy;

/// How long the live copy is given to arrive before the server copy is used
/// (the merchant's device online answers within a few seconds).
Duration businessCloudJoinGrace = const Duration(seconds: 8);

/// Null: there is no copy to start from (none on the server, or this
/// account may not read it — an employee of some branches only). Throws
/// when the server could not be reached, so it is tried again.
Future<BusinessCloudCopy?> loadBusinessCloudCopy(BackupRead read, DirectoryAccess scope) async {
  final key = await const SecureDirectoryKeys().read(scope.workspace.storageId);
  if (key == null) return null;
  final root = await businessDirectoryRoot();
  final space = BackupSpace(
    id: businessBackupSpaceId(scope),
    section: MediaSection.business,
    dbPath: DirectoryDatabase.filePath(root, scope.workspace),
    dbKeyHex: key,
    accountKey: () => read(accountBackupKeysProvider).business(scope.workspace.organizationId),
  );
  final coordinator = read(backupCoordinatorProvider);
  final listed = await coordinator.listSetsChecked(space);
  if (listed.cloudFailed) {
    final status = BackupCoordinator.httpStatusOf(listed.cloudError!);
    // Refused: not this account's to read. Anything else: try again later.
    if (status == 401 || status == 403 || status == 404) return null;
    throw listed.cloudError!;
  }
  // The copy the account's devices keep up to date — never one kept from
  // before a reset, nor an old «new copy» nobody updates any more.
  BackupSetInfo? newest;
  for (final s in listed.sets) {
    if (!s.cloud || s.frozen) continue;
    final a = s.updated ?? s.startedAt, b = newest?.updated ?? newest?.startedAt;
    if (newest == null || (a != null && (b == null || a.isAfter(b)))) newest = s;
  }
  if (newest == null) return null;
  final at = newest.updated ?? newest.startedAt ?? DateTime.now().toUtc();
  final copy = await coordinator.rebuild(space, newest);
  final snapshot = await snapshotOfBusinessCopy(
    copyPath: copy.path,
    dbKeyHex: key,
    workspace: scope.workspace,
  );
  if (snapshot == null) return null;
  // The products' pictures follow in the background, as after any restore.
  unawaited(coordinator.downloadMedia(space).catchError((_) {}));
  return (snapshot: snapshot, at: at);
}

/// Reads a rebuilt backup copy as a full copy (the file is removed after).
Future<Map<String, Object?>?> snapshotOfBusinessCopy({
  required String copyPath,
  required String dbKeyHex,
  required DirectoryWorkspace workspace,
}) async {
  final file = File(copyPath);
  final work = Directory('${file.parent.path}/cloud-join-${DateTime.now().microsecondsSinceEpoch}');
  await work.create(recursive: true);
  DirectoryDatabase? db;
  try {
    await file.rename(DirectoryDatabase.filePath(work, workspace));
    db = await DirectoryDatabase.open(
      root: work,
      workspace: workspace,
      keys: _OneKey(workspace.storageId, dbKeyHex),
    );
    return await db.syncSnapshot(ofBackupCopy: true);
  } finally {
    try {
      await db?.close();
    } catch (_) {}
    if (await work.exists()) await work.delete(recursive: true);
    if (await file.exists()) await file.delete();
  }
}

final class _OneKey implements DirectoryKeyStore {
  _OneKey(this._id, this._key);
  final String _id;
  final String _key;
  @override
  Future<String?> read(String workspaceId) async => workspaceId == _id ? _key : null;
  @override
  Future<void> write(String workspaceId, String key) async {}
}
