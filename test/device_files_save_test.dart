// Owner 21-12b: saving a report / a debt statement said «تعذر الحفظ» on
// iPhone and Windows (the save went to an Android-only channel).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/utils/device_files.dart';
import 'package:fyona_flutter/features/invoices/data/file_save_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = Uint8List.fromList('%PDF-1.7 test'.codeUnits);
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('fy-save-'));
  tearDown(() {
    DeviceFiles.platformOverride = null;
    DeviceFiles.downloadsOverride = null;
    DeviceFiles.documentsOverride = null;
    DeviceFiles.pickerOverride = null;
    DeviceFiles.shareOverride = null;
    tmp.deleteSync(recursive: true);
  });

  test('Windows: straight into Downloads\\FYONA ERP — no Android channel', () async {
    DeviceFiles.platformOverride = TargetPlatform.windows;
    DeviceFiles.downloadsOverride = () async => tmp;
    final r = await DeviceFiles.saveBytes(bytes, 'كشف دين: محمد/علي?.pdf');
    expect(r.ok, true, reason: r.error);
    final f = File(r.path!);
    expect(f.parent.path, '${tmp.path}${Platform.pathSeparator}FYONA ERP');
    expect(f.readAsBytesSync(), bytes);
    expect(RegExp(r'[\\/:*?"<>|]').hasMatch(f.uri.pathSegments.last), false, reason: 'a name Windows accepts');
    expect(f.path.endsWith('.pdf'), true);
    expect(Directory(f.parent.path).listSync().length, 1, reason: 'no half-written file left');
    // the same report again replaces the old copy
    final again = await DeviceFiles.saveBytes(Uint8List.fromList([1, 2, 3]), 'كشف دين: محمد/علي?.pdf');
    expect(again.path, r.path);
    expect(File(again.path!).readAsBytesSync(), [1, 2, 3]);
  });

  test('Windows: no Downloads folder → Documents; nothing writable → a clear failure', () async {
    DeviceFiles.platformOverride = TargetPlatform.windows;
    DeviceFiles.downloadsOverride = () async => null;
    DeviceFiles.documentsOverride = () async => tmp;
    final r = await DeviceFiles.saveBytes(bytes, 'report.pdf');
    expect(r.ok, true);
    expect(File(r.path!).existsSync(), true);
    final blocked = File('${tmp.path}/a-file')..writeAsStringSync('x');
    DeviceFiles.documentsOverride = () async => Directory(blocked.path);
    final bad = await DeviceFiles.saveBytes(bytes, 'report.pdf');
    expect(bad.ok, false);
    expect(bad.cancelled, false);
    expect(bad.error, isNotNull);
  });

  test('iPhone: the system save window; closing it is not an error; share sheet as fallback', () async {
    DeviceFiles.platformOverride = TargetPlatform.iOS;
    String? asked;
    DeviceFiles.pickerOverride = (n, b) async {
      asked = n;
      return '/private/var/mobile/Documents/$n';
    };
    final r = await FileSaveService.savePdf(bytes, 'invoice-12.pdf');
    expect(asked, 'invoice-12.pdf');
    expect(r['success'], true);
    DeviceFiles.pickerOverride = (n, b) async => null;
    final c = await FileSaveService.savePdf(bytes, 'invoice-12.pdf');
    expect(c['success'], false);
    expect(c['cancelled'], true);
    var shared = false;
    DeviceFiles.pickerOverride = (n, b) async => throw PlatformException(code: 'x');
    DeviceFiles.shareOverride = (n, b, m) async => shared = true;
    final s = await DeviceFiles.saveBytes(bytes, 'invoice-12.pdf');
    expect(shared, true);
    expect(s.ok, true);
  });

  test('Android keeps its own channel', () async {
    DeviceFiles.platformOverride = TargetPlatform.android;
    const ch = MethodChannel('com.fyona.erp/backup_storage');
    MethodCall? got;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      got = c;
      return {'success': true, 'path': 'Download/FYONA ERP/r.pdf'};
    });
    final r = await DeviceFiles.saveBytes(bytes, 'r.pdf');
    expect(got!.method, 'saveFileBytes');
    expect(r.ok, true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
  });
}
