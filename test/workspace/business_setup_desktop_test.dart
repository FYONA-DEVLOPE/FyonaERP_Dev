import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/core_business/data/project_settings_api.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/business_setup_page.dart';
import 'package:fyona_flutter/features/workspace/domain/workspace_features.dart';
import 'package:fyona_flutter/features/workspace/presentation/workspace_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «تخصيص قسم الأعمال» on the computer (owner 12-12): the same questions and
/// buttons as the phone, as square cards in a centred column — not rows as
/// wide as the window.
class _Api extends ProjectSettingsApi {
  _Api() : super(ApiClient(dio: Dio()));
  final saved = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> load() async => {};
  @override
  Future<void> save(Map<String, dynamic> patch) async => saved.add(patch);
}

void main() {
  setUp(() {
    BranchScope.organizationId = 'org-test';
    DesktopEdition.debugOverride = true;
  });
  tearDown(() {
    BranchScope.organizationId = null;
    DesktopEdition.debugOverride = null;
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  for (final size in const [Size(1280, 720), Size(1920, 1080), Size(1024, 600)]) {
    testWidgets('computer $size: cards, centred, every button works', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.runAsync(() => AppLocalizations.preload('ar'));
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      final api = _Api();
      final c = ProviderContainer(overrides: [
        projectSettingsApiProvider.overrideWithValue(api),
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
      await settle(t);
      expect(find.byKey(const Key('ws-exit')), findsOneWidget);
      expect(find.byKey(const Key('ws-skip')), findsOneWidget);
      // Activities: tiles, none wider than a card.
      final act = t.getRect(find.byKey(const Key('ws-act-grocery')));
      expect(act.width, lessThanOrEqualTo(180));
      await t.tap(find.byKey(const Key('ws-act-grocery')));
      await settle(t);

      // Options: square cards side by side inside the centred column.
      final sales = t.getRect(find.byKey(const Key('ws-opt-sales')));
      final purchases = t.getRect(find.byKey(const Key('ws-opt-purchases')));
      expect(sales.width, 200);
      expect(sales.height, 156);
      expect(sales.top, purchases.top, reason: 'side by side, not one under the other');
      final middle = size.width / 2;
      expect(sales.right, lessThanOrEqualTo(middle + 430.5));
      expect(purchases.left, greaterThanOrEqualTo(middle - 430.5));
      expect(t.getRect(find.byKey(const Key('ws-trade-all'))).width, 300);
      expect(t.widget<FilledButton>(find.byKey(const Key('ws-next'))).onPressed, isNull);
      await t.tap(find.byKey(const Key('ws-opt-sales')));
      await t.pump();
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      final next = t.getRect(find.byKey(const Key('ws-next')));
      final back = t.getRect(find.byKey(const Key('ws-back')));
      expect(next.width, 300);
      expect(back.width, 170);
      expect(next.height, greaterThanOrEqualTo(52));
      expect(next.bottom, lessThanOrEqualTo(size.height));
      await t.tap(find.byKey(const Key('ws-next')));
      await settle(t);
      await t.tap(find.byKey(const Key('ws-money-all')));
      await t.pump();
      await t.tap(find.byKey(const Key('ws-back')));
      await settle(t);
      expect(find.byKey(const Key('ws-opt-sales')), findsOneWidget);
      await t.tap(find.byKey(const Key('ws-next')));
      await settle(t);
      await t.tap(find.byKey(const Key('ws-next')));
      await settle(t);
      // Last question: «تخطي» ends the questions and saves.
      expect(find.byKey(const Key('ws-opt-employees')), findsOneWidget);
      await t.tap(find.byKey(const Key('ws-skip')));
      await settle(t);
      final p = c.read(workspaceProfileProvider);
      expect(p.activity, 'grocery');
      expect(p.enabled, containsAll([WorkspaceFeature.sales, WorkspaceFeature.debts,
          WorkspaceFeature.employees, WorkspaceFeature.branches]));
      expect(p.enabled, isNot(contains(WorkspaceFeature.purchases)));
      expect(api.saved, hasLength(1));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('computer: ✕ leaves the questions with every feature', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() => AppLocalizations.preload('ar'));
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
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
    await settle(t);
    await t.tap(find.byKey(const Key('ws-exit')));
    await settle(t);
    await t.tap(find.byKey(const Key('ws-exit-ok')));
    await settle(t);
    expect(c.read(workspaceProfileProvider).showsEverything, isTrue);
    expect(t.takeException(), isNull);
  });
}
