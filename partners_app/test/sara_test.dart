// «سارة» and «الفيديوهات التعليمية» (owner 22-12c): the welcome with advice
// on his own figures, an answer with each kind of drawing, a failed answer
// and its retry, one talk per marketer, the videos list — Arabic and
// English, dark and light, from a 320-wide phone to a 430-wide one.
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
import 'package:fyona_partners/screens/sara.dart';
import 'package:fyona_partners/screens/settings.dart';
import 'package:fyona_partners/screens/training.dart';
import 'package:fyona_partners/widgets/switchers.dart';
import 'package:fyona_partners/widgets/sara_shots.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sizes = [Size(320, 568), Size(360, 760), Size(430, 932)];

final _brief = {
  'hello': 'هلا أحمد 👋 أنا سارة، مدرّبتك في التسويق. اسألني أي شي.',
  'advice': [
    {'icon': 'bell', 'title': 'معك 2 طلب تفعيل جديد', 'sub': 'افتح «طلبات التفعيل» واضغط «قبول الطلب» قبل ما يتأخر التاجر.'},
    {'icon': 'pc', 'title': 'جرّب تبيع نسخة الكمبيوتر', 'sub': 'نسبتك فيها 20% — أعلى من الجوال.'},
    {'icon': 'team', 'title': 'باقي 3 أعضاء لمستوى 5', 'sub': 'من «الفريق» اضغط «إضافة عضو للفريق» وشارك رقمك.'},
  ],
  'ask': ['كيف أقنع التاجر يشترك؟', 'وين يكتب التاجر كودي؟', 'كيف أزيد عمولتي؟', 'ايش أقول لتاجر يقول غالي؟', 'كيف أكبّر فريقي؟', 'كيف أطلب الصرف؟'],
};

final _steps = {
  'kind': 'steps', 'title': 'وين يكتب التاجر كودك',
  'items': [
    {'icon': 'phone', 'title': 'يفتح صفحة «طرق الدفع»', 'sub': 'من تطبيق التاجر في الجوال'},
    {'icon': 'doc', 'title': 'يرفع سند الدفع', 'sub': 'من «اضغط هنا لرفع سند الدفع»'},
    {'icon': 'code', 'title': 'يفتح بطاقة «كود المسوق» ويكتب كودك', 'sub': 'خلّيك جنبه وتأكد إنه كتبه صح حرف حرف'},
    {'icon': 'check', 'title': '«إرسال طلب الاشتراك»', 'sub': ''},
  ],
};
final _flow = {
  'kind': 'flow', 'title': 'من الزيارة للعمولة',
  'items': [
    {'icon': 'walk', 'title': 'تزور التاجر', 'sub': 'وتسأله عن مشكلته في الديون والجرد'},
    {'icon': 'store', 'title': 'يشترك ويكتب كودك'},
    {'icon': 'time', 'title': 'العملية «قيد المراجعة»', 'sub': 'تشوفها في «العمليات»'},
    {'icon': 'money', 'title': 'العمولة تدخل رصيدك', 'sub': 'بعد قبول الإدارة'},
  ],
};
final _compare = {
  'kind': 'compare', 'title': 'كيف تكلّم التاجر',
  'columns': [
    {'title': 'لا تسوي كذا', 'good': false, 'items': ['تبدأ بالسعر على طول', 'تتكلم كثير وما تسمع', 'توعده بشي مش موجود في النظام']},
    {'title': 'سوّي كذا', 'good': true, 'items': ['اسأله عن ديونه الضايعة', 'ورّيه النظام على جوالك', 'خلّيه يجرّب بنفسه']},
  ],
};
final _stats = {
  'kind': 'stats', 'title': 'وضعك دحين',
  'items': [
    {'icon': 'check', 'title': 'عمليات مقبولة', 'value': '12', 'sub': 'هذا الشهر'},
    {'icon': 'team', 'title': 'أعضاء فريقك', 'value': '2'},
    {'icon': 'wallet', 'title': 'الرصيد المتاح', 'value': '1,234,567.50 USD', 'sub': 'جاهز للصرف من «طلب الصرف»'},
  ],
};

final _screen = {
  'kind': 'screen', 'title': 'وين تضغط عشان تقبل الطلب', 'name': 'الرئيسية', 'app': 'partners', 'tab': 0, 'nav_hl': -1, 'nav': <String>[],
  'rows': [
    {'type': 'card', 'label': 'صف للنسخ القديمة', 'sub': '', 'hl': true},
  ],
  'shots': [
    {'shot': 'home_m', 'spot': 'طلبات التفعيل', 'text': 'افتح «طلبات التفعيل» من الرئيسية'},
    {'shot': 'lead_new', 'spot': 'قبول الطلب', 'text': 'اضغط «قبول الطلب»'},
  ],
};
final _payScreen = {
  'kind': 'screen', 'title': 'وين يكتب التاجر كودك', 'name': 'تفعيل', 'app': 'users', 'tab': -1, 'nav_hl': -1, 'nav': <String>[], 'rows': <Map>[],
  'shots': [
    {'shot': 'pay_pc', 'spot': 'كود المسوق', 'text': 'هنا يكتب كودك'},
  ],
};

Map<String, dynamic> _me(String id) => {
      'partner': {'id': id, 'full_name': 'أحمد المسوق', 'phone': '+967771234567', 'status': 'approved', 'code': 'FY7K2Q', 'approved_at': '2026-12-01T10:00:00Z'},
      'team': {'size': 2},
      'tutorials': true,
    };

class _FakeApi extends Api {
  _FakeApi() : super(() => 'ar');
  final posts = <Map<String, dynamic>>[];
  Object? next;      // the next answer, or an ApiError to throw
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path.startsWith('/partners/sara/brief')) return _brief;
    return {'items': []};
  }

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    posts.add({'path': path, ...(body as Map).cast<String, dynamic>()});
    final n = next;
    if (n is ApiError) throw n;
    return n ?? {'text': 'تمام', 'diagram': null, 'tips': []};
  }
}

Widget _app(Widget home, _FakeApi api, String lang, bool dark, {String id = 'p1'}) => ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(Stage.approved, me: _me(id)))),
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

/// SARA_SHOTS=folder saves pictures of the screens for a human to look at.
Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SARA_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    await precacheImage(const AssetImage(kSaraPhoto), t.element(find.byKey(const ValueKey('shot'))));
    for (final id in ['home_m', 'lead_new', 'pay_pc']) {
      await precacheImage(AssetImage('assets/sara_shots/$id.webp'), t.element(find.byKey(const ValueKey('shot'))));
    }
  });
  await t.pump(const Duration(milliseconds: 50));
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  // The typing dots never settle: a few fixed frames instead.
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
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
    await SaraShots.load();
  });

  for (final s in _sizes) {
    for (final lang in ['ar', 'en']) {
      for (final dark in [true, false]) {
        final tag = '${s.width.toInt()}-$lang-${dark ? 'dark' : 'light'}';
        testWidgets('welcome: her photo, advice on his figures, questions ($tag)', (t) async {
          _size(t, s);
          await t.pumpWidget(_app(const SaraScreen(), _FakeApi(), lang, dark));
          await _settle(t);
          expect(t.takeException(), isNull);
          expect(find.byType(SaraFace), findsNWidgets(2));                 // the bar and the welcome
          for (var i = 0; i < 3; i++) {
            expect(find.byKey(ValueKey('sara-advice-$i')), findsOneWidget);
          }
          expect(find.text('معك 2 طلب تفعيل جديد'), findsOneWidget);
          expect(find.text('كيف أطلب الصرف؟'), findsOneWidget);
          expect(find.text(trIn(lang, 'saraHint')), findsOneWidget);
          await _shot(t, 'welcome-$tag');
        });
      }
    }
  }

  for (final s in _sizes) {
    for (final dark in [true, false]) {
      final tag = '${s.width.toInt()}-${dark ? 'dark' : 'light'}';
      testWidgets('an answer draws each kind of drawing ($tag)', (t) async {
        _size(t, Size(s.width, 3600));
        final api = _FakeApi();
        await t.pumpWidget(_app(const SaraScreen(), api, 'ar', dark));
        await _settle(t);
        var n = 0;
        for (final d in [_steps, _flow, _compare, _stats, _screen, _payScreen]) {
          api.next = {'text': 'شوف الرسمة، كذا أوضح لك 👇', 'diagram': d, 'tips': ['كيف أطلب الصرف؟', 'كيف أكبّر فريقي؟']};
          await t.enterText(find.byKey(const ValueKey('sara-input')), 'سؤال ${++n}');
          await t.tap(find.byKey(const ValueKey('sara-send')));
          await _settle(t);
          expect(t.takeException(), isNull, reason: '${d['kind']}');
          if (d['kind'] != 'screen') expect(find.byKey(ValueKey('sara-diagram-${d['kind']}')), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('sara-typing')), findsNothing);
        expect(find.text('يفتح بطاقة «كود المسوق» ويكتب كودك'), findsOneWidget);
        expect(find.text('1,234,567.50 USD'), findsOneWidget);
        expect(find.text('كيف أكبّر فريقي؟'), findsOneWidget);                // only the last answer offers questions
        // The talk goes with every question, the oldest dropped after eight turns.
        expect(api.posts.first['history'], isEmpty);
        expect((api.posts.last['history'] as List).length, 8);
        // Real pictures, one message each with its own line, nothing drawn.
        for (final id in ['home_m', 'lead_new', 'pay_pc']) {
          expect(find.byKey(ValueKey('sara-shot-$id')), findsOneWidget);
        }
        expect(find.text('اضغط «قبول الطلب»'), findsOneWidget);
        expect(find.text('صف للنسخ القديمة'), findsNothing);
        expect((api.posts.last['history'] as List).first, {'role': 'user', 'text': 'سؤال 2'});
        await _shot(t, 'answers-$tag');
      });
    }
  }

  testWidgets('a question from the chips, a failed answer and its retry, a new talk', (t) async {
    _size(t, const Size(360, 1400));
    final api = _FakeApi()..next = ApiError('سارة مش متاحة دحين، جرّب بعد شوي.', status: 503, code: 'sara_unavailable');
    await t.pumpWidget(_app(const SaraScreen(), api, 'ar', true));
    await _settle(t);
    await t.tap(find.text('كيف أطلب الصرف؟'));
    await _settle(t);
    expect(api.posts.single['message'], 'كيف أطلب الصرف؟');
    expect(find.text('سارة مش متاحة دحين، جرّب بعد شوي.'), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-advice-0')), findsNothing);       // the welcome gave way to the talk
    api.next = {'text': 'من «الرئيسية» اضغط «طلب الصرف».', 'diagram': _flow, 'tips': []};
    await t.tap(find.byKey(const ValueKey('sara-retry')));
    await _settle(t);
    expect(api.posts.length, 2);
    expect(api.posts.last['message'], 'كيف أطلب الصرف؟');
    expect(api.posts.last['history'], isEmpty);                              // the failure is not history
    expect(find.text('سارة مش متاحة دحين، جرّب بعد شوي.'), findsNothing);
    expect(find.text('كيف أطلب الصرف؟'), findsOneWidget);                    // asked once, not twice
    expect(find.byKey(const ValueKey('sara-diagram-flow')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sara-new')));
    await _settle(t);
    expect(find.byKey(const ValueKey('sara-advice-0')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('each marketer has his own talk on the same phone', (t) async {
    _size(t, const Size(360, 900));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(saraTalkProvider('p1').notifier).state = const [SaraMsg(mine: true, text: 'سؤالي'), SaraMsg(mine: false, text: 'جوابي')];
    expect(c.read(saraTalkProvider('p2')), isEmpty);
    expect(c.read(saraTalkProvider('p1')).length, 2);
  });

  // Owner 25-12b: leaving the talk and coming back opened at its first message.
  testWidgets('coming back to the talk opens where he was', (t) async {
    _size(t, const Size(360, 700));
    final open = ValueNotifier(true);
    final api = _FakeApi();
    await t.pumpWidget(_app(ValueListenableBuilder(valueListenable: open, builder: (_, on, _) => on ? const SaraScreen() : const SizedBox()), api, 'ar', true));
    await _settle(t);
    for (var n = 1; n <= 8; n++) {
      api.next = {'text': 'الجواب رقم $n', 'diagram': n.isEven ? _flow : _steps, 'tips': []};
      await t.enterText(find.byKey(const ValueKey('sara-input')), 'سؤال $n');
      await t.tap(find.byKey(const ValueKey('sara-send')));
      await _settle(t);
      await _settle(t);
    }
    expect(find.text('سؤال 1'), findsNothing);
    double at() => t.state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first).position.pixels;
    Future<void> leaveAndReturn() async {
      open.value = false;
      await _settle(t);
      open.value = true;
      await _settle(t);
    }

    final end = at();
    expect(end, greaterThan(1000));
    await leaveAndReturn();
    expect(at(), closeTo(end, 1));
    expect(find.text('سؤال 1'), findsNothing);
    await t.drag(find.byType(ListView), const Offset(0, 600));
    await _settle(t);
    final middle = at();
    expect(middle, lessThan(end - 300));
    await leaveAndReturn();
    expect(at(), closeTo(middle, 1));
  });

  // Owner 23-12: «مبيعات وأرباح ود..» — words in a figures card were cut.
  for (final w in [320.0, 360.0, 430.0]) {
    testWidgets('long words in a figures card show whole, never cut (${w.toInt()})', (t) async {
      t.view.physicalSize = Size(w, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const long = 'مبيعات وأرباح وديون ومخزون';
      await t.pumpWidget(_app(
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: SaraDiagram({
                'kind': 'stats',
                'title': 'ايش يكسب التاجر',
                'items': [
                  {'icon': 'chart', 'title': 'تقارير', 'value': long, 'sub': 'كل شي قدام عينه'},
                  {'icon': 'money', 'title': 'السعر', 'value': r'$13', 'sub': 'في السنة'},
                  {'icon': 'store', 'title': 'المخزن', 'value': 'جرد سريع ومطابقة المخزن مع الفعلي', 'sub': ''},
                ],
              }),
            ),
          ),
          _FakeApi(),
          'ar',
          true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);                       // nothing overflows
      for (final text in [long, 'جرد سريع ومطابقة المخزن مع الفعلي']) {
        final words = t.widget<Text>(find.text(text));
        expect(words.overflow, isNull);
        expect(words.maxLines, isNull);
        final r = t.getRect(find.text(text));
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(w));
        final para = t.renderObject<RenderParagraph>(find.text(text));
        expect(para.didExceedMaxLines, isFalse);
      }
      expect(find.text(r'$13'), findsOneWidget);               // a number stays a big figure
      expect(find.byKey(const ValueKey('stat-words')), findsNWidgets(2));
    });
  }

  testWidgets('a drawing the app does not know draws nothing', (t) async {
    _size(t, const Size(320, 600));
    await t.pumpWidget(_app(const Scaffold(body: SaraDiagram({'kind': 'video', 'items': []})), _FakeApi(), 'ar', true));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('sara-diagram-video')), findsNothing);
  });

  for (final s in _sizes) {
    testWidgets('«الحساب» opens Sara and the videos (${s.width.toInt()})', (t) async {
      _size(t, Size(s.width, 1100));
      await t.pumpWidget(_app(const Scaffold(body: SettingsTab()), _FakeApi(), 'ar', true));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.text('سارة'), findsOneWidget);
      expect(find.text('الشروحات التعليمية'), findsOneWidget);
      await _shot(t, 'account-${s.width.toInt()}');
      await t.tap(find.byKey(const ValueKey('open-training')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(TrainingScreen), findsOneWidget);
      Navigator.of(t.element(find.byType(TrainingScreen))).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.byKey(const ValueKey('open-sara')));
      await _settle(t);
      expect(find.byType(SaraScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('pictures come as their own messages and she is told them as one answer', () {
    final parts = saraReply({'text': 'سهلة:', 'diagram': _screen, 'tips': ['س']});
    expect([for (final m in parts) m.text], ['سهلة:', 'افتح «طلبات التفعيل» من الرئيسية', 'اضغط «قبول الطلب»']);
    expect(parts.last.tips, ['س']);
    expect(parts.first.tips, isEmpty);
    final h = saraHistory([const SaraMsg(mine: true, text: 'كيف؟'), ...parts]);
    expect(h.length, 2);
    expect(h.last['text'], contains('اضغط «قبول الطلب»'));
  });

  test('every picture is there and the button stays inside its part', () async {
    final all = await SaraShots.load();
    expect(all.length, 15);
    for (final x in all.values) {
      expect(File('assets/sara_shots/${x.id}.webp').existsSync(), isTrue, reason: x.id);
      for (final e in x.spots.entries) {
        final c = saraShotCrop(x, e.value);
        expect(c.inflate(1).contains(e.value.center), isTrue, reason: '${x.id} ${e.key}');
        expect(c.inflate(1.5).intersect(e.value).height, closeTo(e.value.height, 1), reason: '${x.id} ${e.key}');
      }
    }
    expect(all['home_m']!.spot('زر مخترع'), isNull);
  });
}
