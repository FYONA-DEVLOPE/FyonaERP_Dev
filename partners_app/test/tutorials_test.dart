// «الشروحات التعليمية» in the marketers' app (owner 22-12c): the three doors
// (phone → personal / business, computer, this app), the sections and their
// videos, the player with its parts, speed, quality, full screen, the game
// while the video loads, and a video that cannot play — 320 → 430, ar / en.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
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
import 'package:fyona_partners/screens/training.dart';
import 'package:fyona_partners/widgets/switchers.dart';
import 'package:fyona_partners/widgets/tutorial_player.dart';
import 'package:fyona_partners/widgets/tutorial_reels.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sizes = [Size(320, 568), Size(360, 760), Size(430, 932)];

Map<String, dynamic> _v(String id, String ar, String en, {String about = '', int dur = 0, List<Map<String, dynamic>> parts = const []}) =>
    {'id': id, 'title_ar': ar, 'title_en': en, 'about_ar': about, 'about_en': '', 'youtube_id': 'dQw4w9WgXcQ', 'chapters': parts, 'duration_sec': dur, 'thumb': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'};

final _invoices = _v('v1', 'شرح فواتير البيع والشراء من أول فاتورة إلى الطباعة والمشاركة مع العميل', 'Sales and purchase invoices', about: 'كل ما تحتاجه لتشرح الفواتير للتاجر في زيارة واحدة', dur: 270, parts: [
  {'t': 0, 'title_ar': 'فواتير البيع', 'title_en': 'Sales invoices'},
  {'t': 130, 'title_ar': 'فواتير الشراء', 'title_en': 'Purchase invoices'},
  {'t': 240, 'title_ar': 'العملاء', 'title_en': 'Customers'},
]);

final _lists = [
  {'track': 'personal', 'sections': [
    {'id': 's0', 'title_ar': 'شرح الديون', 'title_en': 'Debts', 'videos': [_v('v0', 'تسجيل دين جديد', 'A new debt', dur: 95)]},
  ]},
  {'track': 'business_mobile', 'sections': [
    {'id': 's1', 'title_ar': 'شرح الفواتير', 'title_en': 'Invoices', 'videos': [_invoices, _v('v2', 'طباعة الفاتورة', 'Printing')]},
    {'id': 's2', 'title_ar': 'شرح المرتجعات', 'title_en': 'Returns', 'videos': [_v('v3', 'مرتجع البيع', 'Sales return', dur: 61)]},
  ]},
  {'track': 'business_desktop', 'sections': [
    {'id': 's3', 'title_ar': 'شرح المطابقة', 'title_en': 'Reconciliation', 'videos': [_v('v4', 'المطابقة على الكمبيوتر', 'Reconciliation on the computer')]},
  ]},
  {'track': 'partners_app', 'sections': [
    {'id': 's4', 'title_ar': 'شرح طلبات التفعيل', 'title_en': 'Activation requests', 'videos': [_v('v5', 'كيف تقبل طلب التفعيل', 'Accepting a request')]},
  ]},
];

class _Api extends Api {
  _Api(this.lists) : super(() => 'ar');
  final List<Map<String, dynamic>> lists;
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/partners/tutorials') return {'lists': lists};
    if (path == '/partners/sara/brief') return {'hello': 'هلا', 'advice': [], 'ask': []};
    return {'items': []};
  }
}

class _Engine implements TutorialEngine {
  final c = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <(String, Object?)>[];
  @override
  Stream<Map<String, dynamic>> get events => c.stream;
  @override
  Widget view() => const ColoredBox(color: Colors.black);
  @override
  void send(String command, [Object? arg]) => sent.add((command, arg));
  @override
  void dispose() {}
}

Map<String, dynamic> _me() => {'id': 'p1', 'full_name': 'أحمد المسوق', 'phone': '+967771234567', 'code': 'FYAHMED1', 'status': 'approved', 'tutorials': true};

Widget _app(Widget home, String lang, bool dark, {List<Map<String, dynamic>>? lists}) => ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => _Api(lists ?? _lists)),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, SessionState(Stage.approved, me: _me()))),
        localeProvider.overrideWith((_) => lang),
        darkProvider.overrideWith((_) => dark),
      ],
      child: MaterialApp(
        theme: fyTheme(dark),
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        builder: (context, child) => RepaintBoundary(key: const Key('shot'), child: SwitchFxHost(child: child!)),
        home: home,
      ),
    );

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SARA_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// How much a lesson's name was shrunk to stay whole on its line.
double _scale(WidgetTester t, String tile) {
  final box = find.descendant(of: find.byKey(ValueKey(tile)), matching: find.byType(OneLineTitle));
  return t.widget<Text>(find.descendant(of: box, matching: find.byType(Text))).style!.fontSize! / 17;
}

void main() {
  setUpAll(() async {
    final cairo = FontLoader('Cairo');
    for (final w in ['400', '700', '800', '900']) {
      final f = File('assets/fonts/Cairo-$w.ttf');
      if (f.existsSync()) cairo.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await cairo.load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
  });
  tearDown(() => tutorialEngine = null);

  test('the clock and the part that is playing', () {
    expect(clock(0), '0:00');
    expect(clock(130), '2:10');
    expect(clock(3723), '1:02:03');
    final parts = (_invoices['chapters'] as List).cast<Map<String, dynamic>>();
    expect(partAt(parts, 0), 0);
    expect(partAt(parts, 129), 0);
    expect(partAt(parts, 130), 1);
    expect(partAt(parts, 260), 2);
    expect(partAt(const [], 10), -1);
  });

  for (final s in _sizes) {
    for (final lang in ['ar', 'en']) {
      final tag = '${s.width.toInt()}-$lang';
      testWidgets('the page: three doors, the phone in two sections, the videos ($tag)', (t) async {
        _size(t, Size(s.width, 1600));
        await t.pumpWidget(_app(const TrainingScreen(), lang, lang == 'ar'));
        await _settle(t);
        expect(t.takeException(), isNull);
        final ar = lang == 'ar';
        expect(find.text(ar ? 'تطبيق المستخدمين' : "Users' app"), findsOneWidget);
        expect(find.text(ar ? 'تطبيق المسوقين' : 'Partners app'), findsOneWidget);
        // His own app first; the users' lessons are behind their filter.
        expect(find.text(ar ? 'كيف تقبل طلب التفعيل' : 'Accepting a request'), findsOneWidget);
        expect(find.byKey(const ValueKey('track-personal')), findsNothing);
        await t.tap(find.byKey(const ValueKey('group-users')));
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('track-personal')));
        await _settle(t);
        expect(find.text(ar ? 'شرح الديون' : 'Debts'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('track-business_mobile')));
        await _settle(t);
        expect(find.text(ar ? 'شرح الفواتير' : 'Invoices'), findsOneWidget);
        expect(find.text(ar ? 'شرح المرتجعات' : 'Returns'), findsOneWidget);
        expect(find.text(ar ? '3 أجزاء' : '3 parts'), findsOneWidget);
        expect(find.text('4:30'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'tutorials-$tag');
        // Owner 25-12: a lesson in the list is its name only, on one line; a
        // tap opens it the reels way — upright, full screen, a swipe to the next.
        expect(find.text('كل ما تحتاجه لتشرح الفواتير للتاجر في زيارة واحدة'), findsNothing);
        final name = find.descendant(of: find.byKey(const ValueKey('video-v1')), matching: find.byType(OneLineTitle));
        expect(t.widget<Text>(find.descendant(of: name, matching: find.byType(Text))).maxLines, 1);
        expect(t.getRect(name).right, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('video-v1'))).right));
        final made = <_Engine>[];
        tutorialEngine = (id, l) {
          made.add(_Engine());
          return made.last;
        };
        ReelPrefs.reset();
        _size(t, Size(s.width, 1000));
        await _settle(t);
        await t.ensureVisible(find.byKey(const ValueKey('video-v1')));
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('video-v1')));
        await _settle(t);
        expect(find.byType(TutorialReelsScreen), findsOneWidget);
        expect(t.getSize(find.byKey(const ValueKey('reel-touch'))), Size(s.width, 1000));
        made.last.c.add({'t': 'ready', 'dur': 270});
        made.last.c.add({'t': 'state', 's': 1, 'levels': ['hd720']});
        await _settle(t);
        expect(made.last.sent.where((x) => x.$1 == 'cc').map((x) => x.$2), everyElement(''), reason: 'off until he turns them on');
        await _shot(t, 'tutorials-reel-$tag');
        await t.tap(find.byKey(const ValueKey('reel-more')));
        await _settle(t);
        expect(find.byKey(const ValueKey('cc-off')), findsNothing);
        await t.tap(find.byKey(const ValueKey('set-captions')));
        await _settle(t);
        expect(find.byKey(const ValueKey('cc-off')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('set-speed')));
        await _settle(t);
        expect(find.byKey(const ValueKey('speed-1.5')), findsOneWidget);
        expect(find.byKey(const ValueKey('cc-off')), findsNothing);
        expect(t.takeException(), isNull);
        await t.tapAt(const Offset(10, 10));
        await _settle(t);
        final count = made.length;
        await t.drag(find.byKey(const ValueKey('reels')), const Offset(0, -700));
        await _settle(t);
        expect(made.length, count + 1, reason: 'the next lesson of the section');
        await t.tap(find.byKey(const ValueKey('reel-back')));
        await _settle(t);
        expect(find.byType(TutorialReelsScreen), findsNothing);
        // A name is never smaller than it can be read (owner 25-12c).
        final whole = _scale(t, 'video-v1');
        expect(whole, greaterThanOrEqualTo(.79));
        await t.scrollUntilVisible(find.byKey(const ValueKey('track-business_desktop')), -200, scrollable: find.byType(Scrollable).first);
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('track-business_desktop')));
        await _settle(t);
        expect(find.text(ar ? 'شرح المطابقة' : 'Reconciliation'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('group-app')));
        await _settle(t);
        expect(find.text(ar ? 'كيف تقبل طلب التفعيل' : 'Accepting a request'), findsOneWidget);
        await t.ensureVisible(find.byKey(const ValueKey('training-ask-sara')));
        await t.tap(find.byKey(const ValueKey('training-ask-sara')));
        await _settle(t);
        expect(find.byType(SaraScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('the player: the game while it loads, parts, speed, quality, full screen ($tag)', (t) async {
        _size(t, s);
        final e = _Engine();
        await t.pumpWidget(_app(TutorialPlayerScreen(video: _invoices, lang: lang, engine: (id, l) => e, more: [_invoices, _v('v2', 'طباعة الفاتورة', 'Printing')]), lang, lang == 'ar'));
        await t.pump(const Duration(milliseconds: 200));
        final ar = lang == 'ar';
        expect(t.takeException(), isNull);
        // Loading: the circles are there to pop.
        expect(find.byType(WaitPlay), findsOneWidget);
        expect(find.text(ar ? 'فرقع الدوائر لين يبدأ' : 'Pop the circles meanwhile'), findsOneWidget);
        final box = t.getRect(find.byKey(const ValueKey('wait-play')));
        for (var x = .05; x < 1; x += .06) {
          for (var y = .1; y < .7; y += .1) {                      // above the bar of the player
            await t.tapAt(Offset(box.left + box.width * x, box.top + box.height * y));
          }
        }
        await t.pump(const Duration(milliseconds: 60));
        expect(find.text(ar ? 'فرقع الدوائر لين يبدأ' : 'Pop the circles meanwhile'), findsNothing);
        await _shot(t, 'player-wait-$tag');
        // It plays.
        e.c.add({'t': 'ready', 'dur': 270});
        e.c.add({'t': 'state', 's': 1, 'levels': ['hd720', 'large', 'medium', 'auto']});
        e.c.add({'t': 'time', 'pos': 12, 'dur': 270, 'buf': .3, 'rate': 1, 'q': 'large'});
        await t.pump(const Duration(milliseconds: 100));
        expect(find.byType(WaitPlay), findsNothing);
        expect(find.text('0:12'), findsOneWidget);
        expect(find.text('4:30'), findsOneWidget);
        expect(find.text(ar ? 'الجودة: تلقائية · 480p' : 'Quality: auto · 480p'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'player-$tag');
        // A part of the video.
        await t.ensureVisible(find.byKey(const ValueKey('part-1')));
        await t.tap(find.byKey(const ValueKey('part-1')));
        await t.pump(const Duration(milliseconds: 100));
        expect(e.sent.where((x) => x.$1 == 'seek').last.$2, 130.0);
        expect(find.byType(WaitPlay), findsOneWidget);               // it loads again: the game is back
        e.c.add({'t': 'state', 's': 1});
        e.c.add({'t': 'time', 'pos': 131, 'dur': 270, 'buf': .6, 'rate': 1, 'q': 'large'});
        await t.pump(const Duration(milliseconds: 100));
        // Speed.
        await t.ensureVisible(find.byKey(const ValueKey('open-speed')));
        await t.tap(find.byKey(const ValueKey('open-speed')));
        await _settle(t);
        expect(find.text('1.5×'), findsOneWidget);
        expect(find.text('2.0×'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('menu-2.0')));
        await _settle(t);
        expect(e.sent.last, ('rate', 2.0));
        expect(find.text('2×'), findsOneWidget);
        // Quality.
        await t.tap(find.byKey(const ValueKey('open-quality')));
        await _settle(t);
        expect(find.text('720p'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('menu-hd720')));
        await _settle(t);
        expect(e.sent.last, ('quality', 'hd720'));
        expect(find.text(ar ? 'الجودة: 720p' : 'Quality: 720p'), findsOneWidget);
        // Pause from the middle of the picture.
        await t.tap(find.byKey(const ValueKey('player-tap')));
        await t.pump(const Duration(milliseconds: 100));
        if (find.byKey(const ValueKey('player-play')).evaluate().isEmpty) {
          await t.tap(find.byKey(const ValueKey('player-tap')));
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(find.byKey(const ValueKey('player-play')));
        expect(e.sent.last.$1, 'pause');
        // Another video of the section.
        await t.ensureVisible(find.text(ar ? 'طباعة الفاتورة' : 'Printing'));
        await t.tap(find.text(ar ? 'طباعة الفاتورة' : 'Printing'));
        await t.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('part-0')), findsNothing);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 4));
      });
    }
  }

  testWidgets('full screen fills the phone and comes back', (t) async {
    _size(t, const Size(360, 760));
    final e = _Engine();
    await t.pumpWidget(_app(TutorialPlayerScreen(video: _invoices, lang: 'ar', engine: (id, l) => e), 'ar', true));
    e.c.add({'t': 'ready', 'dur': 270});
    e.c.add({'t': 'state', 's': 2});
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('open-full')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('part-0')), findsNothing);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('player-full')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('part-0')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a video that cannot play says so, with a retry', (t) async {
    _size(t, const Size(320, 568));
    var made = 0;
    final e = _Engine();
    await t.pumpWidget(_app(TutorialPlayerScreen(video: _invoices, lang: 'ar', engine: (id, l) {
      made++;
      return e;
    }), 'ar', false));
    e.c.add({'t': 'error', 'code': -1});
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('تعذر تشغيل الفيديو. تحقق من الإنترنت.'), findsOneWidget);
    expect(find.byType(WaitPlay), findsNothing);
    expect(t.takeException(), isNull);
    await _shot(t, 'player-error-320');
    await t.tap(find.byKey(const ValueKey('player-retry')));
    await t.pump(const Duration(milliseconds: 100));
    expect(made, 2);
    expect(find.byType(WaitPlay), findsOneWidget);
    // The device refused to start with sound: one tap turns it on.
    e.c.add({'t': 'ready', 'dur': 270});
    e.c.add({'t': 'state', 's': 1});
    e.c.add({'t': 'muted'});
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('player-unmute')));
    await t.pump(const Duration(milliseconds: 100));
    expect(e.sent.last.$1, 'unmute');
    expect(find.byKey(const ValueKey('player-unmute')), findsNothing);
    e.c.add({'t': 'error', 'code': 100});
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('هذا الفيديو غير متاح الآن.'), findsOneWidget);
    expect(find.byKey(const ValueKey('player-retry')), findsNothing);
  });

  testWidgets('no videos yet: said plainly, Sara still one tap away', (t) async {
    _size(t, const Size(320, 568));
    await t.pumpWidget(_app(const TrainingScreen(), 'ar', false, lists: const []));
    await _settle(t);
    expect(find.textContaining('الفيديوهات تنزل هنا قريب'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-ask-sara')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('only the lists the administration switched on have a door', (t) async {
    _size(t, const Size(360, 760));
    await t.pumpWidget(_app(const TrainingScreen(), 'ar', true, lists: [_lists[3]]));
    await _settle(t);
    expect(find.byKey(const ValueKey('group-users')), findsNothing);
    expect(find.byKey(const ValueKey('group-app')), findsNothing);
    expect(find.text('كيف تقبل طلب التفعيل'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
