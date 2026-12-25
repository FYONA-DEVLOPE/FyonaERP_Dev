import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/help/help_content.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/router/route_names.dart';
import 'package:fyona_flutter/features/ai/domain/agent/sara_link_fallback.dart';
import 'package:fyona_flutter/features/ai/domain/agent/sara_operation.dart';
import 'package:fyona_flutter/features/ai/domain/agent/sara_screen_catalog.dart';
import 'package:fyona_flutter/features/ai/domain/agent/tool_registry.dart';
import 'package:fyona_flutter/features/workspace/presentation/workspace_customize_page.dart';
import 'package:fyona_flutter/shared/providers/current_user_provider.dart';
import 'package:fyona_flutter/shared/widgets/sara_action_dispatcher.dart';
import 'package:go_router/go_router.dart';

/// Owner 25-12: «تخصيص العملات» opened by Sara was the empty «العملات» page of
/// the first app. Sara never offers or opens a page today's app does not lead
/// to, in either section; an old button goes to the page doing that job now.
const _old = [
  '/settings', '/settings/currencies', '/settings/company', '/settings/taxes', '/settings/customization',
  '/settings/custom-fields', '/settings/files', '/settings/email-logs', '/settings/email-templates',
  '/design/invoice', '/design/report', '/design/brand', '/design/print', '/design-studio',
  '/email/compose', '/email/settings', '/ai-suggestions', '/reminders', '/sales', '/purchases', '/products',
  '/personal/account-tree', '/personal/executive', '/personal/finance-overview', '/personal/all-banks-report',
  '/personal/analytics', '/personal/bank-statement', '/personal/transfer', '/personal/recurring',
  '/personal/categories', '/personal/categories/add', '/personal/categories/edit', '/personal/reports-center',
  '/personal/account-detail/x1',
];

bool _isOld(String route) => _old.contains(route.split('?').first) || route.startsWith('/personal/account-detail');

void main() {
  // The paths the router really has, read from its own source.
  final names = {
    for (final m in RegExp(r"static const (?:String )?(\w+)\s*=\s*'([^']+)'")
        .allMatches(File('lib/core/router/route_names.dart').readAsStringSync()))
      m[1]!: m[2]!,
  };
  final router = File('lib/core/router/app_router.dart').readAsStringSync();
  final paths = {
    for (final m in RegExp(r'path: RouteNames\.(\w+)').allMatches(router)) names[m[1]]!,
    for (final m in RegExp(r"path: '(/[^']+)'").allMatches(router)) m[1]!,
    if (router.contains('path: WorkspaceCustomizePage.route')) WorkspaceCustomizePage.route,
  };
  // Every word both tables know, so a new line there is checked too.
  final words = [
    for (final m in RegExp(r"MapEntry\('([^']+)'").allMatches(
        File('lib/features/ai/domain/agent/sara_link_fallback.dart').readAsStringSync())) m[1]!,
  ];
  bool exists(String route) {
    final path = route.split('?').first;
    return paths.any((p) => RegExp('^${p.replaceAll(RegExp(r':\w+'), '[^/]*')}\$').hasMatch(path));
  }

  void live(String? route, String why) {
    expect(route, isNotNull, reason: why);
    expect(_isOld(route!), isFalse, reason: '$why → $route');
    expect(SaraScreenCatalog.isRetired(route), isFalse, reason: '$why → $route');
    expect(exists(route), isTrue, reason: '$why → $route is not in the router');
  }

  test('what Sara is told the app has: only pages of today, both sections and languages', () {
    for (final arabic in [true, false]) {
      for (final business in [true, false]) {
        for (final e in SaraScreenCatalog.entries(arabic: arabic, business: business)) {
          live(e['route'], e['title'] ?? '');
          if (business) expect(e['route'], isNot(startsWith(RouteNames.profile)), reason: 'the profile of the other section');
        }
      }
    }
  });

  test('every old route is replaced by a page of today or refused', () {
    for (final route in _old) {
      for (final business in [true, false]) {
        final now = SaraScreenCatalog.liveRoute(route, business: business);
        if (SaraScreenCatalog.isRetired(now)) continue;
        live(now, route);
        // Replacing is final: no replacement is itself replaced.
        expect(SaraScreenCatalog.liveRoute(now, business: business), now, reason: route);
      }
    }
  });

  test('every name, record, word and result button gives a page of today', () {
    for (final s in AgentToolRegistry.findByName('open_screen')!.params.first.allowedValues!) {
      live(SaraActionDispatcher.resolveRoute(s), s);
    }
    for (final s in ['الإعدادات', 'Settings', 'العملات', 'المتكررة', 'التصنيفات', 'التحويلات', 'كشف حساب', 'executive', 'all_banks_report']) {
      live(SaraActionDispatcher.resolveRoute(s), s);
    }
    for (final t in ['bank', 'goal', 'debt', 'account', 'transaction', 'budget', 'recurring', 'category', 'financial_tree',
        'merchant', 'report', 'customer', 'supplier', 'invoice', 'sale', 'product', 'expense', 'income']) {
      for (final id in ['', 'x1']) {
        live(saraEntityRoute({'entity_type': t, 'id': id}), '$t $id');
      }
    }
    for (final q in ['افتح تخصيص العملات', 'افتح الإعدادات', 'افتح المتكررة', 'افتح التصنيفات', 'افتح التحويل', 'افتح كشف حساب', 'open settings', 'open currencies']) {
      for (final business in [true, false]) {
        final r = saraScreenRouteFromText(q, arabic: !q.startsWith('open'), business: business);
        if (r != null) live(r, q);
      }
    }
    expect(words.length, greaterThan(100));
    for (final w in words) {
      for (final business in [true, false]) {
        final r = saraScreenRouteFromText(w, arabic: true, business: business);
        if (r != null) live(r, w);
      }
    }
    expect(saraScreenRouteFromText('افتح تخصيص العملات', arabic: true), '/profile?open=currencies');
    expect(saraScreenRouteFromText('افتح تخصيص العملات', arabic: true, business: true), '/business/profile?open=currencies');
    for (final p in ['/banking/a', '/customers', '/suppliers', '/products', '/returns', '/purchases', '/invoices', '/sales', '/employees', '/debts', '/expenses']) {
      final r = saraResultScreen(p, arabic: true);
      if (r != null) live(r.$1, p);
    }
    // The old names people still say, by the title the help page had.
    for (final arabic in [true, false]) {
      for (final e in HelpContent.catalog(arabic: arabic)) {
        final r = SaraScreenCatalog.routeForTitle(e['title'] ?? '', arabic: arabic);
        if (r != null) live(r, e['title']!);
      }
    }
  });

  testWidgets('an old button in an old conversation opens today\'s page, a dead one says so', (t) async {
    for (final (section, link, want) in [
      ('business', '/settings/currencies', '/business/profile?open=currencies'),
      ('personal', '/settings/currencies', '/profile?open=currencies'),
      ('business', '/profile', '/business/profile'),
      ('personal', '/settings', '/profile'),
      ('personal', '/personal/recurring', '/personal/transactions?tab=recurring'),
      ('personal', '/personal/transfer', '/personal/banks?transfer=1'),
      ('business', '/sales', '/invoices'),
      ('business', '/settings/taxes', null),
    ]) {
      late BuildContext ctx;
      await t.runAsync(() => AppLocalizations.preload('ar'));
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (c, _) {
          ctx = c;
          return const Scaffold(body: SizedBox());
        }),
      ], errorBuilder: (_, s) => Scaffold(body: Text('at ${s.uri}')));
      await t.pumpWidget(ProviderScope(key: UniqueKey(), overrides: [currentBusinessTypeProvider.overrideWithValue(section)],
          child: MaterialApp.router(routerConfig: router, locale: const Locale('ar'), supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate])));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');
      openSaraRoute(ctx, link);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      if (want == null) {
        expect(find.textContaining('at /'), findsNothing, reason: link);
        expect(find.textContaining('لم تعد موجودة'), findsOneWidget);
      } else {
        expect(find.text('at $want'), findsOneWidget, reason: '$section $link');
      }
      await t.pumpAndSettle(const Duration(seconds: 5));
    }
  });
}
