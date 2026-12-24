// Owner 24-12c: «مركز الإدارة والمراقبة» (posts with files and a discussion),
// the request to change the bank, in both languages and themes and on small
// and wide screens.
import 'dart:convert';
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
import 'package:fyona_partners/screens/bank_change.dart';
import 'package:fyona_partners/screens/centre.dart';
import 'package:fyona_partners/screens/online_agreement.dart';
import 'package:fyona_partners/widgets/switchers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A 1×1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

const _long = 'نبدأ خطة يناير بثلاث مراحل واضحة. المرحلة الأولى زيارة المحلات في منطقتك وتعريفهم بالنظام. '
    'المرحلة الثانية متابعة كل تاجر خلال ثلاثة أيام. المرحلة الثالثة تفعيل الاشتراك ومساعدته في أول فاتورة.';

Map<String, dynamic> _post(String id, String kind, String ar, String en, {bool fresh = false, bool files = false, int comments = 0, bool open = true, String? title, String? body}) => {
      'id': id, 'kind': kind, 'kind_ar': ar, 'kind_en': en, 'mark': '📋',
      'title': title ?? 'خطة التسويق لشهر يناير', 'body': body ?? _long, 'link': files ? 'https://youtu.be/abc' : null,
      'files': files
          ? [
              {'id': 'f1', 'kind': 'image', 'name': 'الغلاف.png', 'mime': 'image/png', 'size': 2048},
              {'id': 'f2', 'kind': 'pdf', 'name': 'خطة يناير كاملة.pdf', 'mime': 'application/pdf', 'size': 3 * 1024 * 1024},
              {'id': 'f3', 'kind': 'video', 'name': 'شرح الخطة.mp4', 'mime': 'video/mp4', 'size': 12 * 1024 * 1024},
            ]
          : [],
      'comments_on': open, 'pinned': id == 'n1', 'comments': comments, 'new': fresh,
      'published_at': '2026-12-24T09:00:00Z', 'created_at': '2026-12-24T08:00:00Z',
    };

const _kinds = [
  {'id': 'plan', 'ar': 'خطة تسويقية', 'en': 'Marketing plan'}, {'id': 'promotion', 'ar': 'عرض ترويجي', 'en': 'Promotion'},
  {'id': 'event', 'ar': 'فعالية', 'en': 'Event'}, {'id': 'news', 'ar': 'خبر', 'en': 'News'},
  {'id': 'workshop', 'ar': 'ورشة عمل', 'en': 'Workshop'}, {'id': 'announcement', 'ar': 'إعلان', 'en': 'Announcement'},
];

class _FakeApi extends Api {
  _FakeApi() : super(() => 'ar');
  final calls = <(String, String, Object?)>[];
  final gets = <(String, Map<String, dynamic>?)>[];
  Map<String, dynamic> me = {};
  final comments = <Map<String, dynamic>>[
    {'id': 'c1', 'author': 'سالم المسوق', 'admin': false, 'mine': false, 'body': 'متى تبدأ المرحلة الثانية؟', 'created_at': '2026-12-24T09:30:00Z'},
    {'id': 'c2', 'author': 'إدارة FYONA', 'admin': true, 'mine': false, 'body': 'بعد ثلاثة أيام من أول زيارة.', 'created_at': '2026-12-24T09:40:00Z'},
  ];
  String? fail;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    gets.add((path, query));
    if (path == '/partners/me') return me;
    if (path == '/partners/centre') {
      final all = [
        _post('n1', 'plan', 'خطة تسويقية', 'Marketing plan', fresh: true, files: true, comments: comments.length),
        _post('n2', 'promotion', 'عرض ترويجي', 'Promotion', title: 'خصم ٢٠٪ على باقة الأعمال حتى نهاية الشهر', body: 'أخبر تجارك.'),
        _post('n3', 'workshop', 'ورشة عمل', 'Workshop', open: false, title: 'ورشة: كيف تقنع التاجر في خمس دقائق', body: ''),
      ];
      final k = query?['kind'];
      return {'items': [for (final p in all) if (k == null || p['kind'] == k) p], 'kinds': _kinds};
    }
    if (path.startsWith('/partners/centre/posts/')) {
      return {'post': _post('n1', 'plan', 'خطة تسويقية', 'Marketing plan', files: true, comments: comments.length), 'comments': comments};
    }
    return {'items': []};
  }

  @override
  Future<List<int>> bytes(String path) async => _png;

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    calls.add(('POST', path, body));
    if (fail != null) throw ApiError(fail!, status: 409);
    if (path.endsWith('/comments')) {
      comments.add({'id': 'c9', 'author': 'أحمد', 'admin': false, 'mine': true, 'body': '${(body as Map)['body']}', 'created_at': '2026-12-24T10:00:00Z'});
      return comments.last;
    }
    if (path == '/partners/me/bank-request') {
      final b = body as Map;
      me = {...me, 'bank_request': {'id': 'b1', 'status': 'pending', ...b, 'created_at': '2026-12-24T10:00:00Z'}};
      return {'request': me['bank_request']};
    }
    return {};
  }

  @override
  Future<dynamic> delete(String path) async {
    calls.add(('DELETE', path, null));
    comments.removeWhere((c) => path.endsWith('/${c['id']}'));
    return {'deleted': true};
  }
}

const _partner = {
  'id': 'p1', 'full_name': 'أحمد', 'status': 'approved',
  'bank': {'method': 'bank', 'name': 'جيب', 'account_no': '111222', 'holder_name': 'أحمد علي'},
};

Widget _app(Widget home, _FakeApi api, String lang, bool dark, {Map<String, dynamic> me = const {}}) {
  api.me = {'partner': _partner, ...me};
  return ProviderScope(
    overrides: [
      apiProvider.overrideWith((ref) => api),
      sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(Stage.approved, me: api.me))),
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
}

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['CENTRE_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void _screen(WidgetTester t, double w, double h) {
  t.view.physicalSize = Size(w * 2, h * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 120));
  }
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

  test('long texts shrink by themselves, never below a size that reads well', () {
    expect(fitText('قصير', 17, min: 14), 17);
    final mid = fitText('ن' * 200, 17, min: 14, from: 30, to: 400);
    expect(mid, lessThan(17));
    expect(mid, greaterThan(14));
    expect(fitText('ن' * 5000, 17, min: 14), 14);
  });

  test('the four documents asked for by the owner are offered', () {
    expect(idTypes.map((e) => e.$1), containsAll(['رخصة قيادة', 'ضمانة تجارية', 'إقامة', 'رقم جلوس ثالث ثانوي']));
    expect([idSides('رخصة قيادة'), idSides('إقامة'), idSides('ضمانة تجارية'), idSides('رقم جلوس ثالث ثانوي')], [2, 2, 1, 1]);
  });

  for (final (w, h, tag) in [(320.0, 640.0, 'small'), (390.0, 844.0, 'phone'), (900.0, 1200.0, 'tablet')]) {
    for (final lang in ['ar', 'en']) {
      for (final dark in [false, true]) {
        testWidgets('the centre lists the posts without overflow — $tag $lang ${dark ? 'dark' : 'light'}', (t) async {
          _screen(t, w, h);
          final api = _FakeApi();
          await t.pumpWidget(_app(const CentreScreen(), api, lang, dark, me: {'centre_unread': 1}));
          await _settle(t);
          expect(t.takeException(), isNull);
          expect(find.byType(PostCard), findsWidgets);
          expect(find.text(lang == 'ar' ? 'مركز الإدارة والمراقبة' : 'Management & follow-up centre'), findsOneWidget);
          expect(find.text(lang == 'ar' ? 'جديد' : 'New'), findsOneWidget);
          expect(find.text(lang == 'ar' ? 'خطة تسويقية' : 'Marketing plan'), findsWidgets);
          await _shot(t, 'centre_${tag}_${lang}_${dark ? 'dark' : 'light'}');
          await t.tap(find.byKey(const ValueKey('post-n1')));
          await _settle(t);
          expect(t.takeException(), isNull);
          expect(find.byKey(const ValueKey('post-body')), findsOneWidget);
          await _shot(t, 'post_${tag}_${lang}_${dark ? 'dark' : 'light'}');
          final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
          await t.scrollUntilVisible(find.text('خطة يناير كاملة.pdf'), 200, scrollable: list);
          await t.scrollUntilVisible(find.text('شرح الخطة.mp4'), 200, scrollable: list);
          await t.scrollUntilVisible(find.text('إدارة FYONA'), 200, scrollable: list);
          await _settle(t);
          expect(t.takeException(), isNull);
          await _shot(t, 'discussion_${tag}_${lang}_${dark ? 'dark' : 'light'}');
        });
      }
    }
  }

  testWidgets('a kind filter asks the server for that kind only; opening the list tells the server it was seen', (t) async {
    _screen(t, 390, 844);
    final api = _FakeApi();
    await t.pumpWidget(_app(const CentreScreen(), api, 'ar', false, me: {'centre_unread': 2}));
    await _settle(t);
    expect(api.gets.where((g) => g.$1 == '/partners/me'), isNotEmpty, reason: 'the home badge follows the visit');
    expect(find.byType(PostCard), findsNWidgets(3));
    await t.tap(find.byKey(const ValueKey('centre-kind-promotion')));
    await _settle(t);
    expect(api.gets.any((g) => g.$1 == '/partners/centre' && g.$2?['kind'] == 'promotion'), isTrue);
    expect(find.byType(PostCard), findsOneWidget);
  });

  testWidgets('the discussion: he writes a comment, it shows; his own comment can be deleted', (t) async {
    _screen(t, 390, 844);
    final api = _FakeApi();
    await t.pumpWidget(_app(const PostScreen(id: 'n1'), api, 'ar', false));
    await _settle(t);
    await t.enterText(find.byKey(const ValueKey('comment-field')), '  سأبدأ غداً  ');
    await t.tap(find.byKey(const ValueKey('comment-send')));
    await _settle(t);
    expect((api.calls.single.$1, api.calls.single.$2), ('POST', '/partners/centre/posts/n1/comments'));
    expect(api.calls.single.$3, {'body': 'سأبدأ غداً'});
    await t.scrollUntilVisible(find.text('سأبدأ غداً'), 200, scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    await _settle(t);
    expect(find.text('سأبدأ غداً'), findsOneWidget);
    // an empty comment is never sent
    await t.tap(find.byKey(const ValueKey('comment-send')));
    await _settle(t);
    expect(api.calls.length, 1);
    await t.longPress(find.text('سأبدأ غداً'));
    await _settle(t);
    await t.tap(find.text('حذف'));
    await _settle(t);
    expect((api.calls.last.$1, api.calls.last.$2), ('DELETE', '/partners/centre/comments/c9'));
    expect(find.text('سأبدأ غداً'), findsNothing);
    // another marketer's comment cannot be deleted
    await t.longPress(find.text('متى تبدأ المرحلة الثانية؟'));
    await _settle(t);
    expect(find.text('حذف'), findsNothing);
  });

  testWidgets('the home button shows what is new', (t) async {
    _screen(t, 390, 300);
    await t.pumpWidget(_app(const Scaffold(body: Padding(padding: EdgeInsets.all(18), child: CentreButton())), _FakeApi(), 'ar', false, me: {'centre_unread': 3}));
    await t.pump();
    expect(find.text('3 جديد من الإدارة'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  for (final lang in ['ar', 'en']) {
    for (final dark in [false, true]) {
      testWidgets('bank change: the four fields are checked, sent, then «قيد المراجعة» — $lang ${dark ? 'dark' : 'light'}', (t) async {
        _screen(t, 360, 780);
        final api = _FakeApi();
        await t.pumpWidget(_app(const BankChangeScreen(), api, lang, dark));
        await _settle(t);
        expect(find.text('جيب'), findsOneWidget);
        expect(find.text('أحمد علي · 111222'), findsOneWidget);
        await _shot(t, 'bank_form_${lang}_${dark ? 'dark' : 'light'}');
        final send = find.byKey(const ValueKey('bank-send'));
        await t.ensureVisible(send);
        await t.tap(send);
        await t.pump();
        expect(find.byKey(const ValueKey('bank-error')), findsOneWidget);
        expect(api.calls, isEmpty);
        await t.enterText(find.byKey(const ValueKey('bank-holder')), 'أحمد علي محمد');
        await t.enterText(find.byKey(const ValueKey('bank-name')), 'الكريمي');
        await t.enterText(find.byKey(const ValueKey('bank-no')), '3000 555');
        await t.enterText(find.byKey(const ValueKey('bank-why')), 'أغلقت حسابي القديم');
        await t.ensureVisible(send);
        await t.tap(send);
        await _settle(t);
        expect((api.calls.single.$1, api.calls.single.$2), ('POST', '/partners/me/bank-request'));
        expect(api.calls.single.$3, {'holder_name': 'أحمد علي محمد', 'bank_name': 'الكريمي', 'account_no': '3000555', 'reason': 'أغلقت حسابي القديم'});
        expect(find.byKey(const ValueKey('bank-request-pending')), findsOneWidget);
        expect(find.text('3000555'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.drag(find.byType(ListView), const Offset(0, 600));
        await _settle(t);
        await _shot(t, 'bank_waiting_${lang}_${dark ? 'dark' : 'light'}');
      });
    }
  }

  testWidgets('bank change refused: the reason is shown; without a reason a plain line', (t) async {
    _screen(t, 360, 780);
    final api = _FakeApi();
    final req = {'id': 'b1', 'status': 'rejected', 'holder_name': 'أحمد علي محمد', 'bank_name': 'الكريمي', 'account_no': '3000555',
      'note': 'الاسم لا يطابق الهوية', 'created_at': '2026-12-24T10:00:00Z'};
    await t.pumpWidget(_app(const BankChangeScreen(), api, 'ar', false, me: {'bank_request': req}));
    await _settle(t);
    expect(find.byKey(const ValueKey('bank-request-rejected')), findsOneWidget);
    expect(find.text('الاسم لا يطابق الهوية'), findsOneWidget);
    expect(find.text('سبب الرفض'), findsOneWidget);
    await _shot(t, 'bank_refused_ar_light');
    api.me = {'partner': _partner, 'bank_request': {...req, 'note': null}};
    await t.pumpWidget(_app(const BankChangeScreen(key: ValueKey('again')), api, 'ar', false, me: {'bank_request': {...req, 'note': null}}));
    await _settle(t);
    expect(find.text('لم تذكر الإدارة سبباً. بنكك الحالي باقٍ كما هو.'), findsOneWidget);
    // a server refusal (same details as now) is read where he typed
    api.fail = 'هذه هي بيانات بنكك الحالية';
    final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    for (final (key, text) in [('bank-holder', 'أحمد علي'), ('bank-name', 'جيب'), ('bank-no', '111222'), ('bank-why', 'تجربة')]) {
      await t.scrollUntilVisible(find.byKey(ValueKey(key)), 120, scrollable: list);
      await t.enterText(find.byKey(ValueKey(key)), text);
    }
    await t.scrollUntilVisible(find.byKey(const ValueKey('bank-send')), 120, scrollable: list);
    await t.tap(find.byKey(const ValueKey('bank-send')));
    await _settle(t);
    expect(find.text('هذه هي بيانات بنكك الحالية'), findsOneWidget);
  });
}
