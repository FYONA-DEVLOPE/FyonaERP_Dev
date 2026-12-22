// Owner 22-12b: «داخل المرتجعات المسح الضوئي يكون للفواتير وليس للمنتجات —
// إما يظهر الفاتورة المقصودة أو يقول الفاتورة غير موجودة … يبدأ المسح بمجرد
// الدخول إلى المرتجعات … سواء فاتورة مرتجع أو عميل، ليس شرطاً أن يحدد نوع
// المرتجع». A scan inside returns is an invoice, on either side; a product's
// barcode there is «الفاتورة غير موجودة», never «المنتج غير متوفر».
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_barcode.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/core/utils/document_number.dart';
import 'package:fyona_flutter/features/returns/data/returns_api.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/returns_page.dart';
import 'package:fyona_flutter/features/returns/presentation/providers/returns_providers.dart';
import 'package:fyona_flutter/features/returns/presentation/return_scan.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sale = 'INV-20261222-0123456789abcdef0123456789abcdef';
const _purchase = 'PUR-20261222-fedcba9876543210fedcba9876543210';
const _made = 'RET-20261222-00aa11bb22cc33dd44ee55ff66778899';

class _Returns extends ReturnsApi {
  _Returns() : super(ApiClient(dio: Dio()));
  final asked = <(String, String)>[];
  bool down = false;

  @override
  Future<List<dynamic>> searchInvoices(String type, String q) async {
    asked.add((type, q));
    if (down) throw Exception('offline');
    final all = [
      {'id': 's1', 'invoice_number': _sale, 'invoice_type': 'sale'},
      {'id': 's2', 'invoice_number': 'INV-20261222-9999999999abcdef0123456789abcdef', 'invoice_type': 'sale'},
      {'id': 'p1', 'invoice_number': _purchase}, // an older server: no type on the row
    ];
    // Like the server: a loose «contains» search, by type.
    return [
      for (final m in all)
        if ((m['invoice_number']!.startsWith('PUR') ? 'purchase' : 'sale') == type &&
            (m['invoice_number']!.toUpperCase().contains(q.toUpperCase()) || q == '2026' || q.length <= 2))
          m,
    ];
  }

  @override
  Future<List<dynamic>> list({String? kind, String? search, String? invoiceId, int page = 1}) async => [
        {'id': 'r1', 'return_number': _made, 'kind': 'purchase_return', 'invoice_number': _purchase, 'party': 'مورد', 'total': 10},
      ];
}

void main() {
  test('a scan names an invoice on either side, or a return already made — the exact one, never a guess', () async {
    final api = _Returns();
    // the full number, the barcode printed on the invoice, and its QR
    for (final code in [_sale, documentBarcode(_sale), 'FYONA:INV:$_sale']) {
      final hit = await findScannedReturnDocument(api, code);
      expect(hit, isNotNull, reason: code);
      expect(hit!.id, 's1', reason: code);
      expect(hit.kind, 'sale_return');
      expect(hit.madeReturn, isNull);
    }
    // a supplier's invoice is found without choosing «مرتجع مورد» first
    final p = await findScannedReturnDocument(api, documentBarcode(_purchase));
    expect(p!.id, 'p1');
    expect(p.kind, 'purchase_return');
    expect(p.invoice!['invoice_type'], 'purchase');
    // the side the person is on is asked first
    api.asked.clear();
    await findScannedReturnDocument(api, _purchase, preferType: 'purchase');
    expect(api.asked.first.$1, 'purchase');
    expect(api.asked, hasLength(1));
    // a return already made opens as itself
    final r = await findScannedReturnDocument(api, documentBarcode(_made));
    expect(r!.madeReturn, isNotNull);
    expect(r.id, 'r1');
    expect(r.kind, 'purchase_return');
    // a product's barcode, a number that only looks alike, noise: no invoice
    for (final code in ['6281000000014', '2026', '12', 'INV-20261222-0123', '']) {
      expect(await findScannedReturnDocument(api, code), isNull, reason: '«$code» is not an invoice');
    }
    // no answer from the store: «not found», never a crash
    api.down = true;
    expect(await findScannedReturnDocument(api, 'nothing-like-it'), isNull);
  });

  testWidgets('the returns screen listens from the moment it opens; a product code there says «الفاتورة غير موجودة»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    DeskBarcode.resetAll();
    DeskBarcode.debugPhone = true; // the owner's phone, a scanner paired to it
    addTearDown(() {
      DeskBarcode.debugPhone = null;
      DeskBarcode.resetAll();
    });
    final api = _Returns();
    await tester.pumpWidget(ProviderScope(
      overrides: [returnsApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const ReturnsPage(),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('returns-scan')), findsOneWidget);
    api.asked.clear();
    // No field is tapped, no kind is chosen: the scanner is simply used.
    expect(DeskBarcode.submit('6281000000014', source: 'COM3'), isTrue, reason: 'the screen takes the scan');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(api.asked.map((e) => e.$1).toSet(), {'sale', 'purchase'}, reason: 'looked for as an invoice, on both sides');
    expect(find.text('الفاتورة غير موجودة'), findsOneWidget);
    expect(find.textContaining('غير متوفر'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 6));
  });
}
