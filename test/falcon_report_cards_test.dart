import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_drawings.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/inventory/data/inventory_api.dart';
import 'package:fyona_flutter/features/inventory/domain/services/falcon_memory_store.dart';
import 'package:fyona_flutter/features/inventory/presentation/pages/falcon_page.dart';
import 'package:fyona_flutter/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:fyona_flutter/features/inventory/presentation/widgets/falcon_report_cards.dart';
import 'package:fyona_flutter/shared/providers/current_user_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The page on real answers of the server's engine (fixtures written by it):
/// every card is drawn, nothing overflows, no mark reaches the eye raw.
class _Api extends InventoryApi {
  _Api(this.report, this.answer) : super(ApiClient(dio: Dio()));
  final Map<String, dynamic> report;
  final Object answer;
  final asked = <String>[];

  @override
  Future<Map<String, dynamic>> falconAnalyze(String scope, String? refId,
      {String? reportCurrency}) async => {
        ...report,
        'stats': {
          'report_currency': 'SAR', 'total_sales': 1200.0, 'total_profit': 300.0,
          'inventory_value': 80.0, 'total_cogs': 900.0, 'products_count': 10,
        },
      };

  @override
  Future<Map<String, dynamic>> falconChat(String scope, String? refId,
      String question, List<Map<String, dynamic>> history,
      {String? reportCurrency}) async {
    asked.add(question);
    if (answer is String) return {'answer': answer, 'rich': true};
    throw answer;
  }
}

Map<String, dynamic> _report(String name) =>
    jsonDecode(File('test/fixtures/falcon_report_$name.json').readAsStringSync())
        as Map<String, dynamic>;

const _answer = 'اطلب 40 حبة اليوم، فالباقي يكفي يومين.\n\n'
    ':::bars كمية الطلب\n| بطانية مورا | 40 حبة |\n| شاي الكبوس | 217 حبة |\n:::';

void main() {
  setUp(() {
    FalconMemoryStore.instance.clearAll();
    BranchScope.token = 'falcon-cards-test';
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() {
    FalconMemoryStore.instance.clearAll();
    BranchScope.token = null;
  });

  Future<void> settle(WidgetTester tester, [int n = 30]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<_Api> open(WidgetTester tester, String fixture,
      {String lang = 'ar', Size size = const Size(360, 740), bool dark = false,
      Object answer = _answer}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => AppLocalizations.preload(lang));
    final api = _Api(_report(fixture), answer);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        inventoryApiProvider.overrideWithValue(api),
        currentUserIdProvider.overrideWithValue('tester'),
      ],
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        home: FalconPage(
            scope: fixture.startsWith('product') ? 'product' : 'inventory',
            refId: fixture.startsWith('product') ? 'p1' : null,
            title: 'اختبار'),
      ),
    ));
    await settle(tester);
    return api;
  }

  void noRawMarks() {
    for (final t in find.byType(RichText).evaluate()) {
      final text = (t.widget as RichText).text.toPlainText();
      expect(text, isNot(contains(':::')));
      expect(text, isNot(contains('null')));
      expect(RegExp(r'^\s*\|').hasMatch(text), isFalse, reason: text);
    }
  }

  for (final (fixture, lang, size, dark) in [
    ('ar', 'ar', const Size(360, 740), false),
    ('ar', 'ar', const Size(320, 600), true),
    ('en', 'en', const Size(360, 740), true),
    ('product_ar', 'ar', const Size(360, 740), false),
    ('ar', 'ar', const Size(1366, 768), false),
  ]) {
    testWidgets('$fixture $size dark:$dark: every card drawn, no overflow',
        (tester) async {
      await open(tester, fixture, lang: lang, size: size, dark: dark);
      final cards = (_report(fixture)['cards'] as List).length;
      expect(find.byType(FalconReportCard, skipOffstage: false), findsNWidgets(cards));
      expect(find.byType(SaraDrawing, skipOffstage: false), findsAtLeastNWidgets(2));
      noRawMarks();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('touching a decision asks about its product; the answer is drawn',
      (tester) async {
    final api = await open(tester, 'ar');
    final card = find.text('بطانية مورا').first;
    await tester.ensureVisible(card);
    await settle(tester, 2);
    await tester.tap(card);
    await settle(tester, 40);
    expect(api.asked, ['ماذا أفعل مع «بطانية مورا»؟']);
    expect(find.textContaining('اطلب 40 حبة اليوم', findRichText: true), findsWidgets);
    expect(find.text('كمية الطلب', findRichText: true), findsWidgets);
    noRawMarks();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed answer says so and frees the composer', (tester) async {
    final api = await open(tester, 'ar',
        answer: DioException(requestOptions: RequestOptions()));
    final card = find.text('شاي الكبوس').first;
    await tester.ensureVisible(card);
    await settle(tester, 2);
    await tester.tap(card);
    await settle(tester, 40);
    expect(find.textContaining('تعذّر الرد الآن', findRichText: true), findsOneWidget);
    final again = find.text('شاي الكبوس').first;
    await tester.ensureVisible(again);
    await settle(tester, 2);
    await tester.tap(again);
    await settle(tester, 40);
    expect(api.asked, hasLength(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
