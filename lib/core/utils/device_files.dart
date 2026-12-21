import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What happened to a file the user asked to keep on his device.
class DeviceSaveResult {
  const DeviceSaveResult.saved([this.path])
      : ok = true,
        cancelled = false,
        error = null;
  const DeviceSaveResult.cancelled()
      : ok = false,
        cancelled = true,
        path = null,
        error = null;
  const DeviceSaveResult.failed(this.error)
      : ok = false,
        cancelled = false,
        path = null;

  final bool ok;

  /// The user closed the system's save window himself: no error is shown.
  final bool cancelled;

  /// Where it was written (computer), when the system tells.
  final String? path;
  final String? error;
}

/// Keeps a file (a report, an invoice, a statement) on the device, the way
/// each system does it (owner 21-12b: «تعذر الحفظ» on iPhone and Windows —
/// every save went to an Android-only channel, so the two other systems
/// answered "no such method"):
///
/// * Android — straight into Downloads/FYONA ERP (MediaStore on 10+, the
///   in-app permission on 9 and older), as before.
/// * iPhone / iPad — the system's own «حفظ في الملفات» window (every iOS
///   version the app supports); the share sheet if that window cannot open.
/// * Windows, macOS, Linux — straight into Downloads\FYONA ERP of the
///   signed-in user (Documents\FYONA ERP when the computer has no Downloads
///   folder); a file of the same name that is open elsewhere is kept and
///   the new one gets a number.
class DeviceFiles {
  DeviceFiles._();

  static const folder = 'FYONA ERP';
  static const MethodChannel _android = MethodChannel('com.fyona.erp/backup_storage');

  // Replaced in tests.
  @visibleForTesting
  static TargetPlatform? platformOverride;
  @visibleForTesting
  static Future<Directory?> Function()? downloadsOverride;
  @visibleForTesting
  static Future<Directory> Function()? documentsOverride;
  @visibleForTesting
  static Future<String?> Function(String fileName, Uint8List bytes)? pickerOverride;
  @visibleForTesting
  static Future<bool> Function(String fileName, Uint8List bytes, String mime)? shareOverride;

  static TargetPlatform get _platform => platformOverride ?? defaultTargetPlatform;

  /// A name every file system accepts (Windows refuses \ / : * ? " < > |).
  static String safeName(String name) {
    var n = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-').trim();
    n = n.replaceAll(RegExp(r'[. ]+$'), '');
    if (n.isEmpty) n = 'file';
    if (n.length > 120) {
      final dot = n.lastIndexOf('.');
      final ext = dot > 0 && n.length - dot <= 8 ? n.substring(dot) : '';
      n = n.substring(0, 120 - ext.length) + ext;
    }
    return n;
  }

  static Future<DeviceSaveResult> saveBytes(Uint8List bytes, String fileName, {String mimeType = 'application/pdf'}) async {
    final name = safeName(fileName);
    try {
      switch (_platform) {
        case TargetPlatform.android:
          final res = await _android.invokeMethod<dynamic>('saveFileBytes', {'fileName': name, 'bytes': bytes, 'mimeType': mimeType});
          if (res is Map && res['success'] == true) return DeviceSaveResult.saved(res['path']?.toString());
          return DeviceSaveResult.failed(res is Map ? res['message']?.toString() : null);
        case TargetPlatform.iOS:
          return await _saveIos(bytes, name, mimeType);
        default:
          return DeviceSaveResult.saved(await _saveDesktop(bytes, name));
      }
    } catch (e) {
      return DeviceSaveResult.failed('$e');
    }
  }

  static Future<DeviceSaveResult> saveFile(File source, String fileName, {String mimeType = 'application/pdf'}) async {
    final Uint8List bytes;
    try {
      bytes = await source.readAsBytes();
    } catch (e) {
      return DeviceSaveResult.failed('$e');
    }
    return saveBytes(bytes, fileName, mimeType: mimeType);
  }

  static Future<DeviceSaveResult> _saveIos(Uint8List bytes, String name, String mime) async {
    try {
      final picker = pickerOverride ?? (n, b) => FilePicker.saveFile(fileName: n, bytes: b);
      final path = await picker(name, bytes);
      return path == null ? const DeviceSaveResult.cancelled() : DeviceSaveResult.saved(path);
    } catch (_) {
      // The save window could not open: the share sheet has «حفظ في الملفات» too.
      final share = shareOverride ??
          (n, b, m) async {
            final tmp = File('${(await getTemporaryDirectory()).path}/$n');
            await tmp.writeAsBytes(b, flush: true);
            final r = await Share.shareXFiles([XFile(tmp.path, name: n, mimeType: m)], fileNameOverrides: [n]);
            return r.status == ShareResultStatus.success;
          };
      return await share(name, bytes, mime) ? const DeviceSaveResult.saved() : const DeviceSaveResult.cancelled();
    }
  }

  static Future<String> _saveDesktop(Uint8List bytes, String name) async {
    Object? last;
    for (final base in [
      () async => await (downloadsOverride ?? getDownloadsDirectory)(),
      () async => await (documentsOverride ?? getApplicationDocumentsDirectory)(),
    ]) {
      try {
        final root = await base();
        if (root == null) continue;
        final dir = Directory('${root.path}${Platform.pathSeparator}$folder');
        await dir.create(recursive: true);
        return await _write(dir, name, bytes);
      } catch (e) {
        last = e;
      }
    }
    throw last ?? const FileSystemException('no folder to save in');
  }

  /// Written beside its final name first, so a half-written file is never
  /// left under the real name. A file of that name held open by another
  /// program (a PDF reader) is not replaced: the new one is numbered.
  static Future<String> _write(Directory dir, String name, Uint8List bytes) async {
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    Object? last;
    for (var i = 1; i <= 50; i++) {
      final target = File('${dir.path}${Platform.pathSeparator}${i == 1 ? name : '$stem ($i)$ext'}');
      final part = File('${target.path}.part');
      try {
        await part.writeAsBytes(bytes, flush: true);
        if (await target.exists()) await target.delete();
        await part.rename(target.path);
        return target.path;
      } catch (e) {
        last = e;
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
      }
    }
    throw last ?? const FileSystemException('save failed');
  }
}
