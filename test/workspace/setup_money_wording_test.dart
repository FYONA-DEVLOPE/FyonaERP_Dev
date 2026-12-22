// Owner 22-12b, the setup question «كيف تتعامل مع الفلوس والديون؟»:
// «دخل ومصروف من غير فاتورة» → «مدخول/ومصروف», «المطابقة (مراجعة رصيد
// البنك)» → «(المطابقة) مراجعة البنوك والمخزون», each on ONE line in a
// size that fits — on the phone and on the computer.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/core_business/data/project_settings_api.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/business_setup_page.dart';
import 'package:fyona_flutter/features/workspace/presentation/workspace_providers.dart';
import 'package:fyona_flutter/features/workspace/presentation/workspace_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends ProjectSettingsApi {
  _Api() : super(ApiClient(dio: Dio()));
  @override
  Future<Map<String, dynamic>> load() async => {};
  @override
  Future<void> save(Map<String, dynamic> patch) async {}
}

void main() {
  setUp(() => BranchScope.organizationId = 'org-test');
  tearDown(() {
    BranchScope.organizationId = null;
    DesktopEdition.debugOverride = null;
  });

  test('the wording the owner asked for', () {
    expect(wsText('o_incomeExpense', arabic: true), 'مدخول/ومصروف');
    expect(wsText('o_reconciliation', arabic: true), '(المطابقة) مراجعة البنوك والمخزون');
    expect(wsText('q_money', arabic: true), 'كيف تتعامل مع الفلوس والديون؟');
    expect(wsText('q_money_help', arabic: true), contains('مراجعة البنوك والمخزون'));
  });

  for (final (name, size, desk) in const [
    ('phone 360', Size(360, 760), false),
    ('phone 320', Size(320, 640), false),
    ('computer', Size(1366, 768), true),
  ]) {
    testWidgets('$name: both choices on one line, whole', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.runAsync(() => AppLocalizations.preload('ar'));
      DesktopEdition.debugOverride = desk;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = ProviderContainer(overrides: [
        projectSettingsApiProvider.overrideWithValue(_Api()),
        projectSettingsProvider.overrideWith((ref) async => <String, dynamic>{}),
        canCustomizeWorkspaceProvider.overrideWithValue(true),
      ]);
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: BusinessSetupPage(redo: true)),
        ),
      ));
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 120));
        }
      }

      await settle();
      await t.ensureVisible(find.byKey(const Key('ws-act-grocery')));
      await t.tap(find.byKey(const Key('ws-act-grocery')));
      await settle();
      await t.ensureVisible(find.byKey(const Key('ws-opt-sales')));
      await t.tap(find.byKey(const Key('ws-opt-sales')));
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('ws-next')));
      await t.tap(find.byKey(const Key('ws-next')));
      await settle();
      expect(find.text('كيف تتعامل مع الفلوس والديون؟'), findsOneWidget);
      for (final (k, text) in const [('incomeExpense', 'مدخول/ومصروف'), ('reconciliation', '(المطابقة) مراجعة البنوك والمخزون')]) {
        final label = find.byKey(Key('ws-opt-label-$k'));
        await t.ensureVisible(label);
        expect(t.widget<Text>(label).data, text);
        final p = t.renderObject<RenderParagraph>(label);
        expect(p.didExceedMaxLines, isFalse, reason: '$text is whole');
        expect(p.getMaxIntrinsicWidth(double.infinity) <= p.size.width + .5, isTrue, reason: 'one line, at its full width');
        // drawn inside its own choice (shrunk a little when it has to)
        final card = t.getRect(find.byKey(Key('ws-opt-$k')));
        final drawn = t.getRect(label);
        expect(drawn.left >= card.left - .5 && drawn.right <= card.right + .5, isTrue, reason: '$text: $drawn in $card');
        expect(drawn.height, lessThan(30), reason: 'one line');
      }
      expect(t.takeException(), isNull);
    });
  }
}
