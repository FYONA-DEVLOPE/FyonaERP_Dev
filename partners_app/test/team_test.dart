// «الفريق» (owner 21-12): the team page (levels, network, what a member
// keeps), the member's operations seen by his leader, and the «رقم المسوق»
// field of the sign-up — Arabic and English, dark and light, small phone.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_partners/core/api.dart';
import 'package:fyona_partners/core/l10n.dart';
import 'package:fyona_partners/core/prefs.dart';
import 'package:fyona_partners/core/session.dart';
import 'package:fyona_partners/core/settings_state.dart';
import 'package:fyona_partners/core/theme.dart';
import 'package:fyona_partners/screens/operations.dart';
import 'package:fyona_partners/screens/team.dart';
import 'package:fyona_partners/widgets/sponsor_field.dart';
import 'package:fyona_partners/widgets/switchers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _member(int i, {String keepM = '100', String keepD = '100', int team = 0}) => {
      'id': 'm$i', 'full_name': ['سالم العمري', 'ليلى حسن', 'خالد الحميري للتسويق', 'منى صالح', 'يوسف أحمد', 'هدى علي', 'عمر ناصر'][i % 7],
      'phone': '+96777000000$i', 'code': 'FYMEM0$i', 'joined_at': '2026-12-1${i}T10:00:00Z',
      'keep_mobile': keepM, 'keep_desktop': keepD, 'team_size': team, 'operations': i * 2,
      'earned': i == 1 ? [{'currency': 'USD', 'amount': '12.40'}, {'currency': 'YER_OLD', 'amount': '3000'}] : [],
    };

final _team = <String, dynamic>{
  'size': 7, 'waiting': 2,
  'tiers': [
    {'members': 5, 'rate_mobile': '12', 'rate_desktop': '21', 'reached': true},
    {'members': 10, 'rate_mobile': '14', 'rate_desktop': '28', 'reached': false},
    {'members': 18, 'rate_mobile': '16.5', 'rate_desktop': '32', 'reached': false},
  ],
  'current_tier': 5, 'next_tier': 10, 'to_next': 3,
  'base_rates': {'mobile': '10', 'desktop': '10'},
  'rates': {'mobile': '12', 'desktop': '21'},
  'invite': {'code': 'FY7K2Q', 'phone': '+967771234567'},
  'leader': {'full_name': 'ماجد القائد', 'code': 'FYLEAD01', 'keep_mobile': '96', 'keep_desktop': '100'},
  'members': [
    _member(0), _member(1, keepM: '96', keepD: '90', team: 3), _member(2), _member(3, keepM: '97.5'),
    _member(4), _member(5, team: 12), _member(6),
  ],
};

final _me = {
  'partner': {'id': 'p1', 'full_name': 'أحمد المسوق', 'phone': '+967771234567', 'status': 'approved', 'code': 'FY7K2Q'},
  'team': {'size': 7, 'levels': 3},
};

class _FakeApi extends Api {
  _FakeApi() : super(() => 'ar');
  final calls = <(String, String, Object?)>[];
  Map<String, dynamic>? sponsor;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/partners/team') return _team;
    if (path == '/partners/me') return {'partner': {..._me['partner'] as Map, 'status': 'pending'}, 'documents': 0, 'sponsor': sponsor};
    return {'items': []};
  }

  @override
  Future<dynamic> put(String path, [Object? body]) async {
    calls.add(('PUT', path, body));
    if (path == '/partners/me/sponsor') {
      if ((body as Map)['ref'] == 'WRONG') throw ApiError('رقم المسوق غير صحيح أو غير معتمد', status: 404, code: 'sponsor_not_found');
      sponsor = body['ref'] == '' ? null : {'full_name': 'ماجد القائد', 'code': 'FYLEAD01'};
      return {'sponsor': sponsor};
    }
    return _team;
  }
}

Widget _app(Widget home, _FakeApi api, String lang, bool dark, {Stage stage = Stage.approved}) => ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(stage, me: stage == Stage.approved ? _me : {'partner': {..._me['partner'] as Map, 'status': 'pending'}}))),
        localeProvider.overrideWith((_) => lang),
        darkProvider.overrideWith((_) => dark),
      ],
      child: MaterialApp(
        theme: fyTheme(dark),
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        builder: (context, child) => RepaintBoundary(key: const ValueKey('shot'), child: SwitchFxHost(child: child!)),
        home: home,
      ),
    );

/// TEAM_SHOTS=folder saves pictures of the screens for a human to look at.
Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['TEAM_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    final cairo = FontLoader('Cairo');
    for (final w in ['400', '700', '800']) {
      final f = File('assets/fonts/Cairo-$w.ttf');
      if (f.existsSync()) cairo.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await cairo.load();
  });

  test('a typed percent: Arabic digits, comma, bounds', () {
    expect(parsePercent('96'), 96);
    expect(parsePercent(' ٩٧٫٥ '), 97.5);
    expect(parsePercent('97,5%'), 97.5);
    expect(parsePercent('0'), 0);
    expect(parsePercent('100'), 100);
    expect(parsePercent('101'), isNull);
    expect(parsePercent('-1'), isNull);
    expect(parsePercent('abc'), isNull);
    expect(pct('12'), '12%');
    expect(pct('16.5'), '16.5%');
    expect(pct('97.25'), '97.25%');
  });

  for (final lang in ['ar', 'en']) {
    for (final dark in [true, false]) {
      testWidgets('team page renders ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        t.view.physicalSize = const Size(360 * 3, 2300 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(_app(const TeamScreen(), _FakeApi(), lang, dark));
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        expect((t.widget<Text>(find.byKey(const ValueKey('team-size')))).data, '7');
        expect(find.byType(TeamNetwork), findsOneWidget);
        for (var i = 0; i < 7; i++) {
          expect(find.byKey(ValueKey('team-member-m$i')), findsOneWidget);
        }
        expect(find.text('16.5%'), findsOneWidget);        // the third level's phone percent
        expect(find.byKey(const ValueKey('team-add')), findsOneWidget);
        await _shot(t, 'team-$lang-${dark ? 'dark' : 'light'}');
      });
    }
  }

  testWidgets('the leader sets what one member keeps, and one figure for all', (t) async {
    t.view.physicalSize = const Size(360 * 3, 2300 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final api = _FakeApi();
    await t.pumpWidget(_app(const TeamScreen(), api, 'ar', false));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('team-member-m1')));
    await t.pumpAndSettle();
    expect((t.widget<TextField>(find.byKey(const ValueKey('team-keep-mobile')))).controller!.text, '96');
    expect(find.text('حصتك أنت: 4% من عمولته'), findsOneWidget);
    expect(find.text('حصتك أنت: 10% من عمولته'), findsOneWidget);
    await _shot(t, 'team-member-sheet');
    await t.enterText(find.byKey(const ValueKey('team-keep-mobile')), '150');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('team-keep-save')));
    await t.pump();
    expect(api.calls, isEmpty);                              // refused before any call
    expect(find.text('النسبة رقم بين 0 و 100'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('team-keep-mobile')), '٩٥');
    await t.pump();
    expect(find.text('حصتك أنت: 5% من عمولته'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('team-keep-save')));
    await t.pumpAndSettle();
    expect(api.calls.single.$2, '/partners/team/members/m1');
    expect(api.calls.single.$3, {'keep_mobile': 95.0, 'keep_desktop': 90.0});
    // One figure for the whole team.
    api.calls.clear();
    await t.tap(find.byKey(const ValueKey('team-share-all')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('team-keep-mobile')), '97');
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('team-keep-desktop')), '98');
    await t.pump();
    expect((t.widget<TextField>(find.byKey(const ValueKey('team-keep-desktop')))).controller!.text, '98');
    await t.tap(find.byKey(const ValueKey('team-keep-save')));
    await t.pumpAndSettle();
    expect(api.calls.single.$2, '/partners/team/share');
    expect(api.calls.single.$3, {'keep_mobile': 97.0, 'keep_desktop': 98.0});
    // «إضافة عضو»: his code and number, ready to copy.
    await t.tap(find.byKey(const ValueKey('team-add')));
    await t.pumpAndSettle();
    expect((t.widget<Text>(find.byKey(const ValueKey('team-invite-code')))).data, 'FY7K2Q');
    expect((t.widget<Text>(find.byKey(const ValueKey('team-invite-phone')))).data, '+967771234567');
    await _shot(t, 'team-invite-sheet');
  });

  testWidgets('a team member\'s operation reads «عمولة من … في فريقك» with its details', (t) async {
    t.view.physicalSize = const Size(360 * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final teamOp = {
      'id': 'o9', 'kind': 'team', 'member_name': 'ليلى حسن', 'ref_no': 'MK-12345678', 'status': 'approved', 'product': 'mobile',
      'plan': 'business', 'period': 'yearly', 'source': 'bank_transfer', 'amount': '100', 'currency': 'USD', 'rate_percent': '10',
      'commission': '0.40', 'gross_commission': '10.00', 'team_cut': '0.40', 'team_percent': '4', 'customer_name': 'شركة العميل',
      'created_at': '2026-12-21T10:00:00Z', 'decided_at': '2026-12-21T11:00:00Z',
    };
    final ownOp = {...teamOp, 'id': 'o8', 'kind': 'own', 'commission': '9.60'}..remove('member_name');
    await t.pumpWidget(_app(Scaffold(body: ListView(children: [OpTile(o: teamOp), OpTile(o: ownOp)])), _FakeApi(), 'ar', false));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('عمولة من ليلى حسن في فريقك'), findsOneWidget);
    await t.tap(find.text('عمولة من ليلى حسن في فريقك'));
    await t.pumpAndSettle();
    expect(find.text('عمولة العضو'), findsOneWidget);
    expect(find.text('نسبتك منها'), findsOneWidget);
    expect(find.text('عمولتك'), findsOneWidget);
    await _shot(t, 'team-operation');
    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();
    // The member's own view of the same operation: gross, leader's share, net.
    await t.tap(find.text('شركة العميل'));
    await t.pumpAndSettle();
    expect(find.text('حصة رئيس فريقك'), findsOneWidget);
    expect(find.text('صافي عمولتك'), findsOneWidget);
  });

  testWidgets('sign-up: the marketer number is checked by the server and can be changed', (t) async {
    t.view.physicalSize = const Size(360 * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final api = _FakeApi();
    final key = GlobalKey<SponsorFieldState>();
    await t.pumpWidget(_app(Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: SponsorField(key: key))), api, 'ar', false, stage: Stage.pending));
    await t.pump(const Duration(milliseconds: 300));
    // Nothing typed: «send for review» goes on without a call.
    late bool ok;
    await t.runAsync(() async => ok = await key.currentState!.flush());
    expect(ok, isTrue);
    expect(api.calls, isEmpty);
    await t.enterText(find.byKey(const ValueKey('sponsor-input')), 'WRONG');
    await t.runAsync(() async => ok = await key.currentState!.flush());
    await t.pump();
    expect(ok, isFalse);                                     // typed but wrong: it does not go on
    expect(find.text('رقم المسوق غير صحيح أو غير معتمد'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('sponsor-input')), '771234567');
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('sponsor-check')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump(const Duration(milliseconds: 300));
    expect(api.calls.last.$2, '/partners/me/sponsor');
    expect(api.calls.last.$3, {'ref': '771234567'});
    expect(find.byKey(const ValueKey('sponsor-set')), findsOneWidget);
    expect(find.text('ستنضم إلى فريق: ماجد القائد'), findsOneWidget);
    await _shot(t, 'sponsor-set');
  });
}
