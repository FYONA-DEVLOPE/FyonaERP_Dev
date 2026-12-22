// Owner 22-12b: «عندما أقوم بالدخول إلى إضافة أي منتج، إذا مسحت بالماسح
// الضوئي ما يتفعّل وما يمسح الباركود». The add-product form takes the scan
// like every other screen: the code lands in the barcode field, with no tap.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_barcode.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/inventory/data/inventory_api.dart';
import 'package:fyona_flutter/features/inventory/presentation/pages/product_form_page.dart';
import 'package:fyona_flutter/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Inventory extends InventoryApi {
  _Inventory() : super(ApiClient(dio: Dio()));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  for (final where in ['phone', 'computer']) {
    testWidgets('add product on the $where: a scan fills the barcode, the next scan replaces it', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() => AppLocalizations.preload('ar'));
      DeskBarcode.resetAll();
      if (where == 'phone') {
        DeskBarcode.debugPhone = true;
      } else {
        DesktopEdition.debugOverride = true;
      }
      var now = 0;
      DeskBarcode.clockMs = () => now += 1000;
      addTearDown(() {
        DeskBarcode.debugPhone = null;
        DesktopEdition.debugOverride = null;
        DeskBarcode.clockMs = DeskBarcode.realMs;
        DeskBarcode.resetAll();
      });
      tester.view.physicalSize = where == 'phone' ? const Size(390 * 2, 844 * 2) : const Size(1366, 768);
      tester.view.devicePixelRatio = where == 'phone' ? 2 : 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [inventoryApiProvider.overrideWithValue(_Inventory())],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProductFormPage(),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      Finder field(String code) => find.byWidgetPredicate((w) => w is EditableText && w.controller.text == code);
      expect(field('6281000000014'), findsNothing);
      // No field is tapped: the scanner is simply used.
      expect(DeskBarcode.submit('6281000000014', source: 'COM3'), isTrue, reason: 'the form takes the scan');
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(field('6281000000014'), findsOneWidget, reason: 'the code is in the barcode field');
      // A wrong label was read first: the right one replaces it, never appended.
      expect(DeskBarcode.submit('6291041500213', source: 'COM3'), isTrue);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(field('6291041500213'), findsOneWidget);
      expect(field('6281000000014'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 6));
    });
  }
}
