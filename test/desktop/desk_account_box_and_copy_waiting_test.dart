// Owner 21-12:
// * computer, the Merchant-plan screen: a small box with the merchant's name,
//   mobile number and «الرقم المميز», each copied with a click;
// * phone: an employee who entered the store while the merchant's phone was
//   offline saw «لا توجد حسابات بنكية» — the home now says the store's data
//   is on its way, and the notice leaves by itself when the copy lands.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/services/connectivity_service.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_sync_provider.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/store_copy_waiting.dart';
import 'package:fyona_flutter/features/employees/presentation/providers/employee_providers.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/desktop_plan_page.dart';
import 'package:fyona_flutter/features/subscription/presentation/providers/subscription_providers.dart';
import 'package:fyona_flutter/features/subscription/presentation/widgets/desk_account_box.dart';
import 'package:fyona_flutter/shared/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedIn extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedIn(UserModel user) : super(AuthState(status: AuthStatus.authenticated, user: user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(Widget home, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the plan screen shows the merchant\'s name, number and «الرقم المميز»; a click copies each',
      (tester) async {
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add('${(call.arguments as Map)['text']}');
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final connectivity = ConnectivityService(debugOnline: true);
    addTearDown(connectivity.dispose);
    for (final size in const [Size(1600, 1000), Size(1024, 700)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      copied.clear();
      await tester.pumpWidget(_app(const DesktopPlanPage(key: ValueKey('page')), [
        connectivityServiceProvider.overrideWithValue(connectivity),
        authProvider.overrideWith((_) => _SignedIn(
            const UserModel(id: 'u1', fullName: 'عبدالرحمن القرشي', phone: '+967771234567', role: 'owner', isActive: true))),
        deskAccountCodeProvider.overrideWith((ref) => Stream.value('F-482913')),
        subscriptionStatusProvider.overrideWith((ref) async => {
              'edition': 'desktop',
              'desktop': {
                'active': false,
                'trial_available': true,
                'plan': {'price': 1, 'currency': 'USD', 'duration_days': 365, 'name_ar': 'اشتراك التاجر', 'features_ar': ['قسم الأعمال']},
              },
            }),
        myInvitationsProvider.overrideWith((ref) async => <Map<String, dynamic>>[]),
      ]));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 8 && find.text('F-482913').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: '$size');
      final box = find.byKey(const ValueKey('desk-account-box'));
      expect(box, findsOneWidget);
      expect(find.descendant(of: box, matching: find.text('بيانات حسابك')), findsOneWidget);
      expect(find.descendant(of: box, matching: find.text('عبدالرحمن القرشي')), findsOneWidget);
      expect(find.descendant(of: box, matching: find.text('+967771234567')), findsOneWidget);
      expect(find.descendant(of: box, matching: find.text('F-482913')), findsOneWidget);
      // A small box: it stays above the hiring card and inside the screen.
      final rect = tester.getRect(box);
      expect(rect.height, lessThan(190), reason: '$size');
      expect(rect.left >= 0 && rect.right <= size.width, isTrue);
      for (final id in ['name', 'phone', 'code']) {
        await tester.ensureVisible(find.byKey(ValueKey('desk-account-copy-$id')));
        await tester.tap(find.byKey(ValueKey('desk-account-copy-$id')), warnIfMissed: false);
        await tester.pump();
      }
      expect(copied, ['عبدالرحمن القرشي', '+967771234567', 'F-482913']);
      expect(find.byIcon(Icons.check_circle_rounded), findsWidgets, reason: 'the click is answered');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.descendant(of: box, matching: find.byIcon(Icons.check_circle_rounded)), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('the number kept on the computer shows with no internet', (tester) async {
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    SharedPreferences.setMockInitialValues({'desk_account_code_u1': 'F-111222'});
    await tester.pumpWidget(_app(
        const Scaffold(backgroundColor: Colors.black, body: DeskAccountBox()),
        [
          authProvider.overrideWith(
              (_) => _SignedIn(const UserModel(id: 'u1', fullName: 'سالم', phone: '', role: 'owner', isActive: true))),
        ]));
    // No answer from the server: the kept number is already shown.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('F-111222'), findsOneWidget);
    expect(find.text('سالم'), findsOneWidget);
    expect(find.byKey(const ValueKey('desk-account-copy-phone')), findsNothing, reason: 'no empty line');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets('phone: while the store\'s copy is on its way the home says so, and stops by itself', (tester) async {
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    late ProviderContainer box;
    Map<String, dynamic>? company = {'organization_id': 'o1', 'role': 'member'};
    await tester.pumpWidget(_app(
        Scaffold(
          body: Consumer(builder: (context, ref, _) {
            box = ProviderScope.containerOf(context);
            return const Column(children: [StoreCopyWaiting(), Text('home')]);
          }),
        ),
        [employeeWorkspaceCompanyProvider.overrideWith((ref) => company)]));
    await tester.pump();
    expect(find.byKey(const ValueKey('store-copy-waiting')), findsNothing, reason: 'nothing while all is here');
    box.read(businessSyncWaitingCopyProvider.notifier).state = true;
    await tester.pump();
    expect(find.byKey(const ValueKey('store-copy-waiting')), findsOneWidget);
    expect(find.text('بيانات المتجر في طريقها إليك'), findsOneWidget);
    expect(find.textContaining('فور اتصال جهاز التاجر بالإنترنت'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Owner 22-12b: «كبير جداً» — it is a slim card now, with a faint moving
    // line on its top edge instead of a large box.
    final card = tester.getSize(find.byKey(const ValueKey('store-copy-waiting')));
    expect(card.height, lessThan(96), reason: 'slim (one title line, two small lines at most, margin included): $card');
    final line = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('store-copy-line')));
    expect(line.value, isNull, reason: 'it moves while waiting');
    expect(tester.getSize(find.byKey(const ValueKey('store-copy-line'))).height, lessThanOrEqualTo(2));
    expect(line.color!.a, lessThan(.35), reason: 'barely seen');
    expect(tester.getTopLeft(find.byKey(const ValueKey('store-copy-line'))).dy,
        closeTo(tester.getTopLeft(find.byKey(const ValueKey('store-copy-waiting'))).dy, 1.5), reason: 'on the top edge');
    // The store was opened from its last copy on FYONA SERVER: the card says
    // so, with the copy's date — work goes on, the live copy is still awaited.
    box.read(businessSyncCloudCopyProvider.notifier).state = DateTime(2026, 12, 22, 9, 30);
    await tester.pump();
    expect(find.text('تعمل على آخر نسخة محفوظة للمتجر'), findsOneWidget);
    expect(find.textContaining('22/12/2026'), findsOneWidget);
    expect(find.textContaining('9:30'), findsOneWidget);
    expect(find.text('بيانات المتجر في طريقها إليك'), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('store-copy-waiting'))).height, lessThan(96));
    expect(tester.takeException(), isNull);
    box.read(businessSyncCloudCopyProvider.notifier).state = null;
    await tester.pump();
    // The copy landed (the sync engine clears the flag).
    box.read(businessSyncWaitingCopyProvider.notifier).state = false;
    await tester.pump();
    expect(find.byKey(const ValueKey('store-copy-waiting')), findsNothing);
    // The merchant's own second phone is told where his data is.
    company = null;
    box.invalidate(employeeWorkspaceCompanyProvider);
    box.read(businessSyncWaitingCopyProvider.notifier).state = true;
    await tester.pump();
    expect(find.text('بيانات المتجر في طريقها إلى هذا الجهاز'), findsOneWidget);
  });
}
