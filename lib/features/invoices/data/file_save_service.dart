import 'dart:typed_data';

import '../../../core/utils/device_files.dart';

/// Saves files (PDF invoices) on the device with no extra step where the
/// system allows it — see [DeviceFiles] for what each system does. The map
/// keeps the shape its callers read: `success`, `message`, `path`, and
/// `cancelled` when the user closed the iPhone's save window himself.
class FileSaveService {
  static Future<Map<String, dynamic>> savePdf(
      Uint8List bytes, String fileName) async {
    final r = await DeviceFiles.saveBytes(bytes, fileName);
    if (r.ok) return {'success': true, 'path': r.path};
    if (r.cancelled) return {'success': false, 'cancelled': true, 'message': ''};
    return {'success': false, 'message': r.error ?? 'تعذّر الحفظ'};
  }
}
