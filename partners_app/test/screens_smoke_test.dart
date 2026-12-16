// Renders every screen of FYONA Partners with sample data, in Arabic and
// English, dark and light, on a small phone: no layout or build errors.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_partners/core/l10n.dart';
import 'package:fyona_partners/core/prefs.dart';
import 'package:fyona_partners/core/session.dart';
import 'package:fyona_partners/core/settings_state.dart';
import 'package:fyona_partners/core/theme.dart';
import 'package:fyona_partners/screens/accounts.dart';
import 'package:fyona_partners/screens/auth.dart';
import 'package:fyona_partners/screens/customers.dart';
import 'package:fyona_partners/screens/notifications.dart';
import 'package:fyona_partners/screens/operations.dart';
import 'package:fyona_partners/screens/payouts.dart';
import 'package:fyona_partners/screens/reports.dart';
import 'package:fyona_partners/screens/shell.dart';
import 'package:fyona_partners/screens/status.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _op = {
  'id': 'o1', 'ref_no': 'MK-20261216-0001', 'status': 'approved', 'product': 'mobile', 'plan': 'business',
  'period': 'monthly', 'source': 'bank_transfer', 'amount': '30000', 'currency': 'YER_OLD', 'rate_percent': '10',
  'commission': '3000', 'customer_name': 'محمد عبدالله الحميري للتجارة العامة', 'customer_phone': '+967770000001',
  'reject_reason': null, 'created_at': '2026-12-16T10:00:00Z', 'decided_at': '2026-12-16T11:00:00Z',
};
final _rej = {..._op, 'id': 'o2', 'ref_no': 'MK-20261216-0002', 'status': 'rejected', 'reject_reason': 'الإيصال غير واضح', 'product': 'desktop', 'plan': 'desktop', 'currency': 'USD', 'amount': '25', 'commission': '2.5'};
final _me = {
  'partner': {'id': 'p1', 'full_name': 'أحمد المسوق', 'phone': '+967771234567', 'status': 'approved', 'code': 'FY7K2Q', 'approved_at': '2026-12-01T00:00:00Z', 'reject_reason': 'سبب', 'suspend_reason': 'سبب', 'bank': {'method': 'kuraimi', 'account_no': '3001234567', 'holder_name': 'أحمد المسوق'}, 'display_currency': 'YER_OLD'},
  'rates': {'mobile': '12.5', 'desktop': '8'},
  'unread': 3,
  'balances': {
    'currencies': [
      {'currency': 'YER_OLD', 'available': '120000', 'pending': '3000', 'held': '0', 'earned': '150000', 'paid': '30000'},
      {'currency': 'USD', 'available': '42.5', 'pending': '2.5', 'held': '10', 'earned': '80', 'paid': '27.5'},
      {'currency': 'SAR', 'available': '0', 'pending': '0', 'held': '0', 'earned': '0', 'paid': '0'},
    ],
    'usd': {'available': '268.75', 'pending': '8.10', 'held': '10.00', 'earned': '362.00', 'paid': '83.15'},
    'display': {'available': '143331', 'pending': '4320', 'held': '5333', 'earned': '193066', 'paid': '44346', 'currency': 'YER_OLD'},
    'min_payout_usd': '50.00', 'can_request_payout': true,
  },
};
final _acc = {'id': 'a1', 'method': 'jaib', 'method_ar': 'جيب', 'method_en': 'Jaib', 'method_enabled': true, 'provider_name': 'جيب', 'holder_name': 'أحمد المسوق', 'account_no': '771234567', 'is_default': true};
final _payout = {'id': 'x1', 'ref_no': 'PO-20261216-0001', 'status': 'rejected', 'amount_usd': '60.00', 'lines': [{'currency': 'USD', 'amount': '42.5'}], 'account': _acc, 'reject_reason': 'رقم الحساب خطأ', 'has_receipt': true, 'admin_note': 'ملاحظة', 'created_at': '2026-12-16T10:00:00Z'};

List<Override> _overrides(Stage stage) => [
      sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(stage, me: stage == Stage.approved ? _me : {'partner': {..._me['partner'] as Map, 'status': stage.name}}))),
      opsProvider.overrideWith((ref) async => [_op, _rej]),
      recentOpsProvider.overrideWith((ref) async => [_op, _rej]),
      customersProvider.overrideWith((ref) async => [
            {'key': 'k', 'name': 'محمد عبدالله الحميري للتجارة العامة والمقاولات', 'phone': '+967770000001', 'last_plan': 'business', 'last_status': 'approved', 'last_at': '2026-12-16T10:00:00Z', 'operations': 3, 'commission': [{'currency': 'YER_OLD', 'amount': '9000'}, {'currency': 'USD', 'amount': '2.5'}]},
          ]),
      reportProvider.overrideWith((ref) async => {
            'totals': {
              'approved': {'count': 4, 'by_currency': [{'currency': 'YER_OLD', 'amount': '12000'}, {'currency': 'USD', 'amount': '10'}]},
              'rejected': {'count': 1, 'by_currency': [{'currency': 'USD', 'amount': '2.5'}]},
            },
            'items': [_op, _rej],
            'partner': {'name': 'أحمد المسوق', 'code': 'FY7K2Q'},
          }),
      payoutsProvider.overrideWith((ref) async => [_payout, {..._payout, 'id': 'x2', 'status': 'paid', 'reject_reason': null}]),
      accountsProvider.overrideWith((ref) async => {'bank': {'method': 'kuraimi', 'account_no': '3001234567', 'holder_name': 'أحمد المسوق'}, 'currencies': ['YER_OLD', 'USD', 'SAR']}),
      notificationsProvider.overrideWith((ref) async => [
            {'id': 'n1', 'kind': 'referral_approved', 'sound': 'money', 'title': 'عمولة جديدة', 'body': 'أضيفت 3000 ريال إلى رصيدك', 'read': false, 'created_at': '2026-12-16T10:00:00Z'},
            {'id': 'n2', 'kind': 'payout_rejected', 'sound': 'reject', 'title': 'رُفض طلب الصرف', 'body': 'رقم الحساب خطأ', 'read': true, 'created_at': '2026-12-16T09:00:00Z'},
          ]),
    ];

Widget _app(Widget home, Stage stage, String lang, bool dark) => ProviderScope(
      overrides: [..._overrides(stage), localeProvider.overrideWith((_) => lang), darkProvider.overrideWith((_) => dark)],
      child: MaterialApp(
        theme: fyTheme(dark),
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: home,
      ),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    // Real Cairo glyphs (the test font draws every letter as a wide square).
    final cairo = FontLoader('Cairo');
    for (final w in ['800']) {
      final f = File('assets/fonts/Cairo-$w.ttf');
      if (f.existsSync()) cairo.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await cairo.load();
  });

  final screens = <String, (Widget, Stage)>{
    'auth': (const AuthScreen(), Stage.signedOut),
    'pending': (const StatusScreen(), Stage.pending),
    'rejected': (const StatusScreen(), Stage.rejected),
    'shell': (const Shell(), Stage.approved),
    'payoutRequest': (const PayoutRequestScreen(), Stage.approved),
    'payouts': (const PayoutsScreen(), Stage.approved),
    'accounts': (const AccountsScreen(), Stage.approved),
    'notifications': (const NotificationsScreen(), Stage.approved),
  };

  testWidgets('home: payout buttons same size and colour, theme toggle, earnings panel', (t) async {
    t.view.physicalSize = const Size(360 * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const Shell(), Stage.approved, 'ar', false));
    await t.pump(const Duration(milliseconds: 600));
    final a = t.getSize(find.byKey(const ValueKey('qa-request')));
    final b = t.getSize(find.byKey(const ValueKey('qa-payouts')));
    expect(a, b);
    expect(find.byKey(const ValueKey('earnings-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('display-YER_OLD')), findsOneWidget);
    expect(find.text('طلب الصرف'), findsOneWidget);
    expect(find.text('طلبات الصرف'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('home-theme')));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.container().read(darkProvider), isTrue);
  });

  testWidgets('register: choose ONE bank (Jaib or Al-Kuraimi) and an account number', (t) async {
    t.view.physicalSize = const Size(360 * 3, 1400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const AuthScreen(), Stage.signedOut, 'ar', false));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('إنشاء حساب مسوق').last);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('bank-jaib')), findsOneWidget);
    expect(find.byKey(const ValueKey('bank-kuraimi')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-no')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('bank-kuraimi')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('الكريمي'), findsWidgets);
  });

  for (final lang in ['ar', 'en']) {
    for (final dark in [true, false]) {
      for (final e in screens.entries) {
        testWidgets('${e.key} $lang ${dark ? 'dark' : 'light'}', (t) async {
          t.view.physicalSize = const Size(360 * 3, 720 * 3);
          t.view.devicePixelRatio = 3;
          addTearDown(t.view.reset);
          await t.pumpWidget(_app(e.value.$1, e.value.$2, lang, dark));
          await t.pump(const Duration(milliseconds: 400));
          if (e.key == 'shell') {
            for (var i = 0; i < 5; i++) {
              t.container().read(tabProvider.notifier).state = i;
              await t.pump(const Duration(milliseconds: 400));
              expect(t.takeException(), isNull, reason: 'tab $i');
            }
          }
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}

extension on WidgetTester {
  ProviderContainer container() => ProviderScope.containerOf(element(find.byType(Shell)));
}
