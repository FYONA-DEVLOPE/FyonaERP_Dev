// Owner 25-12: «الشروحات التعليمية للتطبيق» on the phone's subscription
// screen — under the last plan, or right under the paid-users counter when it
// shows — opening the tutorials with the personal and business sections
// apart; and a tutorials button on the computer's plan screen that opens the
// computer's business tutorials only.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/dio_provider.dart';
import 'package:fyona_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:fyona_flutter/features/employees/presentation/providers/employee_providers.dart';
import 'package:fyona_flutter/features/subscription/data/models/subscription_models.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/desktop_plan_page.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/plans_page.dart';
import 'package:fyona_flutter/features/subscription/presentation/providers/subscription_providers.dart';
import 'package:fyona_flutter/features/tutorials/tutorials_page.dart';
import 'package:fyona_flutter/shared/providers/platform_controls_provider.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth() : super(const AuthState());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controls extends PlatformControlsNotifier {
  _Controls(this.counter);
  final bool counter;
  @override
  Future<PlatformControls> build() async => PlatformControls(subscriberCounter: counter ? {'enabled': true, 'base': 4200, 'step': 1, 'interval_seconds': 30} : const {});
  // The page refreshes the controls when it opens; the answer stays the same.
  @override
  Future<void> refresh() async {}
}

Map<String, dynamic> _list(String track, String ar) => {'track': track, 'sections': [
  {'id': 's-$track', 'title_ar': ar, 'title_en': ar, 'videos': [
    {'id': 'v-$track', 'title_ar': 'درس $ar', 'title_en': 'Lesson', 'about_ar': '', 'about_en': '', 'youtube_id': 'x', 'chapters': const [], 'duration_sec': 60, 'thumb': ''},
  ]},
]};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppLocalizations.preload('ar');
    await AppLocalizations.preload('en');
    // The real font: the test font is far wider than what a phone draws.
    final loader = FontLoader('Cairo');
    for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.contains('Cairo') && f.path.endsWith('.ttf'))) {
      loader.addFont(f.readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await loader.load();
  });
  tearDown(() => DesktopEdition.debugOverride = null);

  for (final counter in [false, true]) {
    for (final (lang, w) in [('ar', 320.0), ('ar', 412.0), ('en', 360.0)]) {
      testWidgets('phone $lang ${w.toInt()} counter=$counter: the button, its place, the two sections', (t) async {
        t.view.physicalSize = Size(w, 5000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({});
        final dio = Dio();
        addTearDown(dio.close);
        dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) => h.resolve(Response(requestOptions: o, statusCode: 200, data: {'data': {}}))));
        String? asked;
        await t.pumpWidget(ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _Auth()),
            apiClientProvider.overrideWithValue(ApiClient(dio: dio)),
            platformControlsProvider.overrideWith(() => _Controls(counter)),
            subscriptionStatusProvider.overrideWith((ref) async => {'status': 'expired'}),
            subscriptionPlansProvider.overrideWith((ref) async => [
                  for (final key in ['personal', 'business', 'premium']) SubscriptionPlan(id: key, name: 'paid-$key', packageType: key, priceYearly: 10),
                ]),
            tutorialsProvider.overrideWith((ref) async {
              asked = DesktopEdition.enabled ? 'desktop' : 'mobile';
              return [_list('personal', 'شرح الديون'), _list('business_mobile', 'شرح الفواتير')];
            }),
          ],
          child: MaterialApp(
            locale: Locale(lang),
            theme: ThemeData(fontFamily: 'Cairo'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('ar'), Locale('en')],
            home: PlansPage(),
          ),
        ));
        await t.pump();
        for (var i = 0; i < 12 && find.text('paid-premium').evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 250));
        }
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        final button = find.byKey(const ValueKey('plans-tutorials'));
        expect(button, findsOneWidget);
        final label = lang == 'ar' ? 'الشروحات التعليمية للتطبيق' : 'App tutorials';
        expect(find.descendant(of: button, matching: find.text(label)), findsOneWidget);
        // nothing but the name on it
        expect(t.widgetList<Text>(find.descendant(of: button, matching: find.byType(Text))).length, 1);
        final r = t.getRect(button);
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(w));
        expect(r.height, inInclusiveRange(48, 56));
        final name = t.getRect(find.descendant(of: button, matching: find.text(label)));
        expect(name.left, greaterThanOrEqualTo(r.left));
        expect(name.right, lessThanOrEqualTo(r.right));
        // under the last plan; with the counter showing, right under it
        final lastPlan = t.getRect(find.text('paid-premium'));
        expect(r.top, greaterThan(lastPlan.bottom));
        final sub = find.text(lang == 'ar' ? 'مستخدم في الباقات المدفوعة' : 'users on paid plans');
        if (counter) {
          final c = t.getRect(sub);
          expect(r.top, greaterThan(c.bottom));
          expect(r.top - c.bottom, lessThan(40), reason: 'directly under the counter');
        } else {
          expect(sub, findsNothing);
        }
        // above the «another account» line, never mixed with it
        expect(r.bottom, lessThan(t.getRect(find.text(AppLocalizations.of(t.element(button)).translate('plansUseAnother'))).top));

        await t.tap(button);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(find.byType(TutorialsPage), findsOneWidget);
        expect(asked, 'mobile');
        expect(find.byKey(const ValueKey('track-personal')), findsOneWidget);
        expect(find.byKey(const ValueKey('track-business_mobile')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('track-business_mobile')));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('شرح الفواتير'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  }

  for (final size in [const Size(1093, 614), const Size(1600, 1000)]) {
    testWidgets('computer ${size.width.toInt()}: the tutorials button opens the computer business tutorials only', (t) async {
      DesktopEdition.debugOverride = true;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      String? asked;
      await t.pumpWidget(ProviderScope(
        overrides: [
          subscriptionStatusProvider.overrideWith((ref) async => {
                'edition': 'desktop',
                'desktop': {
                  'active': false,
                  'trial_available': true,
                  'plan': {'price': 120, 'currency': 'USD', 'duration_days': 365, 'name_ar': 'اشتراك التاجر', 'features_ar': ['قسم الأعمال كاملاً على الكمبيوتر'], 'trial': {'days': 7}},
                },
              }),
          myInvitationsProvider.overrideWith((ref) async => <Map<String, dynamic>>[]),
          tutorialsProvider.overrideWith((ref) async {
            asked = DesktopEdition.enabled ? 'desktop' : 'mobile';
            return [_list('business_desktop', 'شرح فواتير الكمبيوتر')];
          }),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const DesktopPlanPage(),
        ),
      ));
      for (var i = 0; i < 12 && find.byKey(const ValueKey('desk-plan-tutorials')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      if (find.byKey(const ValueKey('desk-plan-tutorials')).evaluate().isEmpty) {
        debugPrint('TEXTS: ${t.widgetList<Text>(find.byType(Text)).map((x) => x.data).join(' | ')}');
      }
      expect(t.takeException(), isNull);
      final button = find.byKey(const ValueKey('desk-plan-tutorials'));
      expect(button, findsOneWidget);
      expect(find.descendant(of: button, matching: find.text('الشروحات التعليمية')), findsOneWidget);
      final r = t.getRect(button);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(size.width));
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(TutorialsPage), findsOneWidget);
      expect(t.widget<TutorialsPage>(find.byType(TutorialsPage)).section, 'business');
      expect(asked, 'desktop', reason: 'the computer asks for its own tutorials, never the phone ones');
      expect(find.text('شرح فواتير الكمبيوتر'), findsOneWidget);
      expect(find.byKey(const ValueKey('track-personal')), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
