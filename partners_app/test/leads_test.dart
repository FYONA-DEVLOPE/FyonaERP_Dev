// Owner 21-12b: the location step (country → governorate → MANY areas) and
// «طلبات التفعيل» (accept, pass to a marketer of the same area, failure with
// its reason), in both languages and themes.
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
import 'package:fyona_partners/screens/leads.dart';
import 'package:fyona_partners/screens/location.dart';
import 'package:fyona_partners/screens/status.dart';
import 'package:fyona_partners/widgets/glass.dart';
import 'package:fyona_partners/widgets/switchers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _countries = [
  {'code': 'YE', 'ar': 'اليمن', 'en': 'Yemen'},
  {'code': 'SY', 'ar': 'سوريا', 'en': 'Syria'},
  {'code': 'PS', 'ar': 'فلسطين', 'en': 'Palestine'},
  {'code': 'SA', 'ar': 'السعودية', 'en': 'Saudi Arabia'},
  {'code': 'FR', 'ar': 'فرنسا', 'en': 'France'},
];
const _regions = [
  {'id': 'YE.25', 'ar': 'تعز', 'en': 'Taiz', 'areas': [
    {'id': '1', 'ar': 'القاهرة', 'en': 'Al Qahirah'}, {'id': '2', 'ar': 'المظفر', 'en': 'Al Mudhaffar'},
    {'id': '3', 'ar': 'صالة', 'en': 'Salh'}, {'id': '4', 'ar': 'التعزية', 'en': 'At Taiziyah'},
  ]},
  {'id': 'YE.02', 'ar': 'عدن', 'en': 'Aden', 'areas': [{'id': '9', 'ar': 'المنصورة', 'en': 'Al Mansura'}]},
];
Map<String, dynamic> _lead(String status, {bool moved = false}) => {
      'id': 'l1', 'ref_no': 'AR-20261221-0001', 'status': status, 'merchant_name': 'محل النور للمواد الغذائية', 'merchant_phone': '+967771234567',
      'country': _countries[0], 'region': {'id': 'YE.25', 'ar': 'تعز', 'en': 'Taiz'}, 'area': {'id': '1', 'ar': 'القاهرة', 'en': 'Al Qahirah'},
      'address_note': 'جوار الجامع الكبير', 'address_ar': 'اليمن، تعز، القاهرة — جوار الجامع الكبير', 'address_en': 'Yemen, Taiz, Al Qahirah',
      'system': 'both', 'system_ar': 'جوال وكمبيوتر', 'system_en': 'Phone and computer', 'fail_reason': status == 'failed' ? 'التاجر لا يرد' : null,
      'transfers': moved ? 1 : 0, 'created_at': '2026-12-21T10:00:00Z', 'updated_at': '2026-12-21T10:00:00Z',
      if (moved) 'transferred_to_me': true,
      if (moved) 'from_partner': {'id': 'p9', 'full_name': 'خالد الناقل', 'phone': '+967770009999', 'code': 'FYKH0001'},
    };

class _FakeApi extends Api {
  _FakeApi() : super(() => 'ar');
  final calls = <(String, String, Object?)>[];
  final gets = <(String, Map<String, dynamic>?)>[];
  bool pending = false;
  String status = 'new';
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/partners/geo/countries') return {'items': _countries};
    if (path.startsWith('/partners/geo/countries/')) return {'regions': _regions};
    if (path.startsWith('/partners/geo/regions/')) {
      // The governorate's places come a page at a time and are searched on the server.
      gets.add((path, query));
      final all = <Map<String, dynamic>>[
        ...((_regions[0]['areas']) as List).cast<Map<String, dynamic>>(),
        for (var i = 0; i < 300; i++) {'id': 'q$i', 'ar': 'حي $i', 'en': 'Quarter $i'},
        {'id': 'hd', 'ar': 'حدة', 'en': 'Haddah'},
      ];
      final q = '${query?['q'] ?? ''}'.replaceAll('ه', 'ة');
      final hit = [for (final a in all) if (q.isEmpty || '${a['ar']}'.replaceAll('ه', 'ة').contains(q)) a];
      final off = (query?['offset'] ?? 0) as int;
      return {'items': hit.skip(off).take((query?['limit'] ?? 200) as int).toList(), 'total': hit.length};
    }
    if (path == '/partners/leads') return {'items': [_lead('new', moved: true), {..._lead('in_progress'), 'id': 'l2', 'ref_no': 'AR-2'}, {..._lead('transferred'), 'id': 'l3', 'ref_no': 'AR-3', 'to_partner': {'full_name': 'سعيد'}}, {..._lead('failed'), 'id': 'l4', 'ref_no': 'AR-4'}, {..._lead('done'), 'id': 'l5', 'ref_no': 'AR-5'}]};
    if (path.endsWith('/candidates')) {
      return {'items': [
        {'id': 'p2', 'full_name': 'سعيد القريب', 'phone': '+967770001111', 'code': 'FYSA0001', 'same_area': true, 'location': {'areas': [{'ar': 'القاهرة', 'en': 'Al Qahirah'}]}},
        {'id': 'p3', 'full_name': 'ماجد من المحافظة', 'phone': '+967770002222', 'code': 'FYMA0001', 'same_area': false, 'location': {'areas': [{'ar': 'صالة', 'en': 'Salh'}]}},
      ]};
    }
    return {'items': []};
  }

  @override
  Future<dynamic> put(String path, [Object? body]) async {
    calls.add(('PUT', path, body));
    return {'location': {}, 'pending': pending};
  }

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    calls.add(('POST', path, body));
    if (path.endsWith('/accept')) status = 'in_progress';
    if (path.endsWith('/status')) status = '${(body as Map)['status']}';
    if (path.endsWith('/transfer')) return {..._lead('transferred'), 'to_partner': {'full_name': 'سعيد القريب'}};
    return _lead(status);
  }
}

Widget _app(Widget home, _FakeApi api, String lang, bool dark, {Map<String, dynamic> me = const {}}) => ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(Stage.approved, me: {'partner': {'id': 'p1', 'full_name': 'أحمد', 'status': 'approved'}, ...me}))),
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

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['LEAD_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(390 * 2, 844 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    final cairo = FontLoader('Cairo');
    for (final w in ['400', '700', '800', '900']) {
      final f = File('assets/fonts/Cairo-$w.ttf');
      if (f.existsSync()) cairo.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await cairo.load();
  });

  testWidgets('Syria is drawn with its own flag (green, white, black, three red stars), never a code', (t) async {
    await t.pumpWidget(const MaterialApp(home: Center(child: RepaintBoundary(key: ValueKey('f'), child: FlagBox('SY', size: 60)))));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('SY'), findsNothing);
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('f')));
      final img = await b.toImage();
      final d = (await img.toByteData())!;
      Color at(double fx, double fy) {
        final i = ((img.height * fy).floor() * img.width + (img.width * fx).floor()) * 4;
        return Color.fromARGB(255, d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2));
      }

      final top = at(.5, .15), mid = at(.1, .5), bottom = at(.5, .88), star = at(.5, .5);
      expect(top.g > top.r && top.g > top.b, true, reason: 'green on top, not red');
      expect(mid.r > .9 && mid.g > .9 && mid.b > .9, true, reason: 'white in the middle');
      expect(bottom.r < .1 && bottom.g < .1 && bottom.b < .1, true, reason: 'black below');
      expect(star.r > .6 && star.g < .3, true, reason: 'a red star in the centre');
    });
  });

  // Owner 22-12b: «مناطق التسويق» was cut under step 2 on his phone.
  for (final w in [320.0, 360.0, 412.0]) {
    testWidgets('joining steps: every step shows its whole name on a ${w.toInt()} phone', (t) async {
      t.view.physicalSize = Size(w * 3, 800 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(
          Consumer(builder: (c, ref, _) => Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: JoinSteps(active: 1, labels: joinStepLabels(ref))))),
          _FakeApi(), 'ar', false));
      await t.pumpAndSettle();
      final texts = ['الحساب', 'مناطق التسويق', 'الاتفاقية', 'مراجعة الإدارة'];
      for (var i = 0; i < 4; i++) {
        final f = find.byKey(Key('join-step-$i'));
        expect(t.widget<Text>(f).data, texts[i]);
        final para = t.renderObject<RenderParagraph>(f);
        expect(para.didExceedMaxLines, isFalse, reason: texts[i]);
        // drawn inside its own step, whole (scaled down when the phone is narrow)
        final step = t.getRect(find.ancestor(of: f, matching: find.byType(FittedBox)).first);
        final drawn = t.getRect(f);
        expect(drawn.left >= step.left - .5 && drawn.right <= step.right + .5, isTrue, reason: '${texts[i]} $drawn in $step');
        expect(para.getMaxIntrinsicWidth(double.infinity) <= para.size.width + .5, isTrue, reason: 'laid out at its full width');
      }
      expect(t.takeException(), isNull);
    });
  }

  for (final lang in ['ar', 'en']) {
    for (final dark in [true, false]) {
      testWidgets('location: country → governorate → several areas ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        _phone(t);
        final api = _FakeApi();
        var saved = false;
        await t.pumpWidget(_app(LocationScreen(onboarding: true, onSaved: () async => saved = true), api, lang, dark));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byKey(const ValueKey('geo-country-YE')), findsOneWidget);
        expect(find.byKey(const ValueKey('geo-country-IL')), findsNothing);
        expect(find.byType(FlagBox), findsWidgets);
        await _shot(t, 'location-1-$lang-${dark ? 'dark' : 'light'}');
        await t.enterText(find.byKey(const ValueKey('geo-search')), lang == 'ar' ? 'يمن' : 'yem');
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('geo-country-FR')), findsNothing);
        await t.tap(find.byKey(const ValueKey('geo-country-YE')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('geo-region-YE.25')));
        await t.pumpAndSettle();
        // he is told he may choose more than one
        expect(find.byKey(const ValueKey('geo-multi-hint')), findsOneWidget);
        for (final id in ['1', '2', '4']) {
          await t.tap(find.byKey(ValueKey('geo-area-$id')));
          await t.pump(const Duration(milliseconds: 250));
        }
        await t.pumpAndSettle();
        expect(t.widget<Text>(find.byKey(const ValueKey('geo-count'))).data, contains('3'));
        await _shot(t, 'location-3-$lang-${dark ? 'dark' : 'light'}');
        await t.tap(find.byKey(const ValueKey('geo-save')));
        await t.pumpAndSettle();
        expect(api.calls.single.$2, '/partners/me/location');
        expect(api.calls.single.$3, {'country': 'YE', 'region': 'YE.25', 'areas': ['1', '2', '4']});
        expect(saved, true);
        expect(t.takeException(), isNull);
      });

      testWidgets('every quarter is listed: paged, searched from the first letters ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        _phone(t);
        final api = _FakeApi();
        await t.pumpWidget(_app(LocationScreen(onboarding: true, onSaved: () async {}), api, lang, dark));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('geo-country-YE')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('geo-region-YE.25')));
        await t.pumpAndSettle();
        expect(api.gets.last.$2!['limit'], 200);
        await t.tap(find.byKey(const ValueKey('geo-area-1')));
        await t.pumpAndSettle();
        // «حده» without the ة finds «حدة»; the chosen one stays in sight
        await t.enterText(find.byKey(const ValueKey('geo-search')), 'حده');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(api.gets.last.$2!['q'], 'حده');
        expect(find.byKey(const ValueKey('geo-area-hd')), findsOneWidget);
        expect(find.byKey(const ValueKey('geo-area-2')), findsNothing);
        await t.tap(find.byKey(const ValueKey('geo-area-hd')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('geo-picked')), findsOneWidget);
        expect(t.widget<Text>(find.byKey(const ValueKey('geo-count'))).data, contains('2'));
        await _shot(t, 'location-search-$lang-${dark ? 'dark' : 'light'}');
        // the next page comes when he scrolls down the whole list
        await t.enterText(find.byKey(const ValueKey('geo-search')), '');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        final before = api.gets.length;
        await t.drag(find.byKey(const ValueKey('geo-area-2')), const Offset(0, -12000));
        await t.pumpAndSettle();
        expect(api.gets.length, greaterThan(before));
        expect(api.gets.last.$2!['offset'], 200);
        await t.tap(find.byKey(const ValueKey('geo-save')));
        await t.pumpAndSettle();
        expect((api.calls.single.$3 as Map)['areas'], ['1', 'hd']);
        expect(t.takeException(), isNull);
      });

      testWidgets('changing the area later is only a request to the administration ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        _phone(t);
        final api = _FakeApi()..pending = true;
        const loc = {
          'country': {'code': 'YE', 'ar': 'اليمن', 'en': 'Yemen'},
          'region': {'id': 'YE.25', 'ar': 'تعز', 'en': 'Taiz'},
          'areas': [{'id': '1', 'ar': 'القاهرة', 'en': 'Al Qahirah'}],
        };
        await t.pumpWidget(_app(const LocationScreen(), api, lang, dark, me: {'location': loc}));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('geo-change-note')), findsOneWidget);
        if (lang == 'ar') expect(find.text('إرسال طلب التغيير للإدارة'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('geo-area-2')));
        await t.pumpAndSettle();
        await _shot(t, 'location-change-$lang-${dark ? 'dark' : 'light'}');
        await t.tap(find.byKey(const ValueKey('geo-save')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect((api.calls.single.$3 as Map)['areas'], ['1', '2']);
        if (lang == 'ar') expect(find.textContaining('أُرسل طلبك للإدارة'), findsOneWidget);
        await t.pumpAndSettle(const Duration(seconds: 4));
        expect(t.takeException(), isNull);
      });

      testWidgets('his waiting or refused request shows under his area ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        _phone(t);
        const loc = {
          'country': {'code': 'YE', 'ar': 'اليمن', 'en': 'Yemen'},
          'region': {'id': 'YE.25', 'ar': 'تعز', 'en': 'Taiz'},
          'areas': [{'id': '1', 'ar': 'القاهرة', 'en': 'Al Qahirah'}],
        };
        for (final (status, note) in [('pending', null), ('rejected', 'المنطقة مغطاة')]) {
          await t.pumpWidget(const SizedBox());      // a fresh session for each state
          final move = {'id': 'r1', 'status': status, 'note': note, 'country': loc['country'], 'region': {'id': 'YE.02', 'ar': 'عدن', 'en': 'Aden'}, 'areas': const []};
          await t.pumpWidget(_app(Scaffold(key: ValueKey(status), body: const Padding(padding: EdgeInsets.all(20), child: LocationSummary(location: loc))), _FakeApi(), lang, dark, me: {'location': loc, 'location_request': move}));
          await t.pumpAndSettle();
          expect(find.byKey(const ValueKey('geo-request-state')), findsOneWidget);
          expect(find.textContaining(lang == 'ar' ? 'عدن' : 'Aden'), findsOneWidget);
          if (status == 'rejected') expect(find.textContaining('المنطقة مغطاة'), findsOneWidget);
          if (lang == 'ar') expect(find.textContaining(status == 'pending' ? 'بانتظار موافقة الإدارة' : 'لم توافق الإدارة'), findsOneWidget);
          await _shot(t, 'location-request-$status-$lang-${dark ? 'dark' : 'light'}');
        }
        expect(t.takeException(), isNull);
      });

      testWidgets('activation requests list ($lang, ${dark ? 'dark' : 'light'})', (t) async {
        _phone(t);
        await t.pumpWidget(_app(const LeadsScreen(), _FakeApi(), lang, dark));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byKey(const ValueKey('lead-AR-20261221-0001')), findsOneWidget);
        if (lang == 'ar') {
          expect(find.text('منقول إليك'), findsWidgets);
          expect(find.text('منقول'), findsWidgets);
          expect(find.text('قيد التنفيذ'), findsWidgets);
        }
        await _shot(t, 'leads-$lang-${dark ? 'dark' : 'light'}');
      });
    }
  }

  testWidgets('a passed request: details, who passed it at the end; accept → failed needs a reason', (t) async {
    _phone(t);
    final api = _FakeApi();
    await t.pumpWidget(_app(LeadScreen(lead: _lead('new', moved: true)), api, 'ar', false));
    await t.pumpAndSettle();
    expect(find.text('محل النور للمواد الغذائية'), findsWidgets);
    expect(find.byKey(const ValueKey('lead-from')), findsOneWidget);
    expect(find.text('خالد الناقل'), findsOneWidget);
    await _shot(t, 'lead-new');
    await t.tap(find.byKey(const ValueKey('lead-accept')));
    await t.pumpAndSettle();
    expect(api.calls.last.$2, '/partners/leads/l1/accept');
    expect(find.byKey(const ValueKey('lead-done')), findsOneWidget);
    await _shot(t, 'lead-running');
    await t.ensureVisible(find.byKey(const ValueKey('lead-fail')));
    await t.tap(find.byKey(const ValueKey('lead-fail')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('lead-reason-send')));       // empty: refused
    await t.pumpAndSettle();
    expect(api.calls.length, 1);
    await t.enterText(find.byKey(const ValueKey('lead-reason')), 'التاجر لا يرد على الهاتف');
    await t.tap(find.byKey(const ValueKey('lead-reason-send')));
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(api.calls.last.$2, '/partners/leads/l1/status');
    expect(api.calls.last.$3, {'status': 'failed', 'reason': 'التاجر لا يرد على الهاتف'});
    expect(t.widget<Text>(find.byKey(const ValueKey('lead-status'))).data, 'فشل في التنفيذ');
    expect(t.takeException(), isNull);
  });

  testWidgets('reject → the marketers of the same area appear → the request becomes «منقول»', (t) async {
    _phone(t);
    final api = _FakeApi();
    await t.pumpWidget(_app(LeadScreen(lead: _lead('new')), api, 'ar', true));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('lead-reject')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('lead-to-p2')), findsOneWidget);
    expect(find.byKey(const ValueKey('lead-to-p3')), findsOneWidget);
    await _shot(t, 'lead-pick');
    await t.tap(find.byKey(const ValueKey('lead-to-p2')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'نقل'));
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(api.calls.last.$2, '/partners/leads/l1/transfer');
    expect(api.calls.last.$3, {'to': 'p2'});
    expect(t.widget<Text>(find.byKey(const ValueKey('lead-status'))).data, 'منقول');
    expect(find.byKey(const ValueKey('lead-accept')), findsNothing);
    expect(t.takeException(), isNull);
  });
}
