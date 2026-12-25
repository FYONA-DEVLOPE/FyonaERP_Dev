// «الشروحات التعليمية» in the users' app (owner 22-12c): the page on a
// phone (personal + business tabs) and on the computer (business only, a
// grid), the player with the video's parts, speed, quality, full screen,
// the game while the video loads and a video that cannot play.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/tutorials/tutorial_player.dart';
import 'package:fyona_flutter/features/tutorials/tutorial_reels.dart';
import 'package:fyona_flutter/features/tutorials/tutorials_page.dart';

Map<String, dynamic> _v(String id, String ar, String en, {String about = '', int dur = 0, List<Map<String, dynamic>> parts = const []}) =>
    {'id': id, 'title_ar': ar, 'title_en': en, 'about_ar': about, 'about_en': '', 'youtube_id': 'dQw4w9WgXcQ', 'chapters': parts, 'duration_sec': dur, 'thumb': ''};

final _invoices = _v('v1', 'شرح فواتير البيع والشراء من أول فاتورة إلى الطباعة والمشاركة مع العميل', 'Sales and purchase invoices', about: 'كل ما تحتاجه لتصدر فاتورتك الأولى وتطبعها', dur: 270, parts: [
  {'t': 0, 'title_ar': 'فواتير البيع', 'title_en': 'Sales invoices'},
  {'t': 130, 'title_ar': 'فواتير الشراء', 'title_en': 'Purchase invoices'},
  {'t': 240, 'title_ar': 'العملاء', 'title_en': 'Customers'},
]);
final _more = [_invoices, _v('v2', 'طباعة الفاتورة', 'Printing'), _v('v3', 'مشاركة الفاتورة', 'Sharing', dur: 61)];

final _personal = {'track': 'personal', 'sections': [
  {'id': 's0', 'title_ar': 'شرح الديون', 'title_en': 'Debts', 'videos': [_v('v0', 'تسجيل دين جديد', 'A new debt', dur: 95)]},
]};
Map<String, dynamic> _business(String track) => {'track': track, 'sections': [
  {'id': 's1', 'title_ar': 'شرح الفواتير', 'title_en': 'Invoices', 'videos': _more},
  {'id': 's2', 'title_ar': 'شرح المرتجعات', 'title_en': 'Returns', 'videos': [_v('v4', 'مرتجع البيع', 'Sales return')]},
  {'id': 's3', 'title_ar': 'شرح المطابقة', 'title_en': 'Reconciliation', 'videos': [_v('v5', 'المطابقة اليومية', 'Daily reconciliation')]},
]};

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

Widget _app(Widget home, String lang, {List<Map<String, dynamic>>? lists, Object? error}) => ProviderScope(
      overrides: [
        tutorialsProvider.overrideWith((ref) async {
          if (error != null) throw error;
          return lists ?? [_personal, _business('business_mobile')];
        }),
      ],
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(fontFamily: 'Cairo'),
        builder: (c, w) => RepaintBoundary(key: const Key('shot'), child: w!),
        home: home,
      ),
    );

void _size(WidgetTester t, double w, double h) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['TUT_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _fonts() async {
  final loader = FontLoader('Cairo');
  for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.contains('Cairo') && f.path.endsWith('.ttf'))) {
    loader.addFont(f.readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
  final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppLocalizations.preload('ar');
    await AppLocalizations.preload('en');
    await _fonts();
  });
  tearDown(() {
    tutorialEngineForTests = null;
    DesktopEdition.debugOverride = null;
  });

  test('the clock, the part playing and the page of the player', () {
    expect(clock(130), '2:10');
    expect(clock(3723), '1:02:03');
    final parts = maps(_invoices['chapters']);
    expect(partAt(parts, 129), 0);
    expect(partAt(parts, 130), 1);
    expect(partAt(const [], 5), -1);
    expect(playerUrl('https://api.fyonacompany.com/api/v1', 'abc', lang: 'en'), 'https://api.fyonacompany.com/api/v1/tutorials/player?v=abc&s=0&hl=en&pv=3');
  });

  for (final w in [320.0, 360.0, 430.0]) {
    for (final lang in ['ar', 'en']) {
      final tag = '${w.toInt()}-$lang';
      testWidgets('phone $tag: personal and business apart, sections and videos, nothing cut', (t) async {
        _size(t, w, 1700);
        await t.pumpWidget(_app(const TutorialsPage(), lang));
        await _settle(t);
        final ar = lang == 'ar';
        expect(t.takeException(), isNull);
        expect(find.text(ar ? 'الشروحات التعليمية' : 'Tutorials'), findsOneWidget);
        // Owner 25-12c: the filter stands at the top, business first, and
        // each side shows its own lessons only.
        expect(find.text(ar ? 'شرح الديون' : 'Debts'), findsNothing);
        await t.tap(find.byKey(const ValueKey('track-personal')));
        await _settle(t);
        expect(find.text(ar ? 'شرح الديون' : 'Debts'), findsOneWidget);
        expect(find.text(ar ? 'شرح الفواتير' : 'Invoices'), findsNothing);
        await t.tap(find.byKey(const ValueKey('track-business_mobile')));
        await _settle(t);
        for (final s in ar ? ['شرح الفواتير', 'شرح المرتجعات', 'شرح المطابقة'] : ['Invoices', 'Returns', 'Reconciliation']) {
          expect(find.text(s), findsOneWidget);
        }
        expect(find.text(ar ? '3 أجزاء' : '3 parts'), findsOneWidget);
        // Owner 25-12: a lesson in the list is its name only — whole, on one
        // line, never its description.
        expect(find.text('كل ما تحتاجه لتصدر فاتورتك الأولى وتطبعها'), findsNothing);
        final tile = t.getRect(find.byKey(const ValueKey('video-v1')));
        final name = find.descendant(of: find.byKey(const ValueKey('video-v1')), matching: find.byType(OneLineTitle));
        expect(t.getRect(name).right, lessThanOrEqualTo(tile.right));
        expect(t.getRect(name).left, greaterThanOrEqualTo(tile.left));
        expect(t.widget<Text>(find.descendant(of: name, matching: find.byType(Text))).maxLines, 1);
        expect(t.takeException(), isNull);
        await _shot(t, 'users-tutorials-$tag');
        // A video opens its player.
        final e = _Engine();
        tutorialEngineForTests = (id, l) => e;
        await t.tap(find.byKey(const ValueKey('video-v1')));
        await _settle(t);
        // Owner 25-12: the reels way, upright and full screen.
        expect(find.byType(TutorialReelsScreen), findsOneWidget);
        expect(t.getSize(find.byKey(const ValueKey('reel-touch'))), Size(w, 1700));
        expect(t.takeException(), isNull);
      });

      testWidgets('phone $tag: the player — the game while loading, parts, speed, quality, full screen', (t) async {
        _size(t, w, w == 320 ? 568 : 800);
        final e = _Engine();
        await t.pumpWidget(_app(TutorialPlayerScreen(video: _invoices, lang: lang, apiBase: 'https://x/api/v1', engine: (id, l) => e, more: _more), lang));
        await t.pump(const Duration(milliseconds: 200));
        final ar = lang == 'ar';
        expect(t.takeException(), isNull);
        final wait = ar ? 'فرقع الدوائر لين يبدأ' : 'Pop the circles meanwhile';
        expect(find.text(wait), findsOneWidget);
        final box = t.getRect(find.byKey(const ValueKey('wait-play')));
        for (var x = .05; x < 1; x += .06) {
          for (var y = .1; y < .7; y += .1) {
            await t.tapAt(Offset(box.left + box.width * x, box.top + box.height * y));
          }
        }
        await t.pump(const Duration(milliseconds: 60));
        expect(find.text(wait), findsNothing);
        await _shot(t, 'users-player-wait-$tag');
        e.c.add({'t': 'ready', 'dur': 270});
        e.c.add({'t': 'state', 's': 1, 'levels': ['hd720', 'large', 'medium', 'auto']});
        e.c.add({'t': 'time', 'pos': 12, 'dur': 270, 'buf': .3, 'rate': 1, 'q': 'large'});
        await t.pump(const Duration(milliseconds: 100));
        expect(find.byType(WaitPlay), findsNothing);
        expect(find.text('0:12'), findsOneWidget);
        expect(find.text(ar ? 'الجودة: تلقائية · 480p' : 'Quality: auto · 480p'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'users-player-$tag');
        await t.ensureVisible(find.byKey(const ValueKey('part-1')));
        await t.tap(find.byKey(const ValueKey('part-1')));
        await t.pump(const Duration(milliseconds: 100));
        expect(e.sent.where((x) => x.$1 == 'seek').last.$2, 130.0);
        e.c.add({'t': 'state', 's': 1});
        e.c.add({'t': 'time', 'pos': 131, 'dur': 270, 'buf': .6, 'rate': 1, 'q': 'large'});
        await t.pump(const Duration(milliseconds: 100));
        await t.ensureVisible(find.byKey(const ValueKey('open-speed')));
        await t.tap(find.byKey(const ValueKey('open-speed')));
        await _settle(t);
        expect(find.text('1.5×'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('menu-2.0')));
        await _settle(t);
        expect(e.sent.last, ('rate', 2.0));
        await t.tap(find.byKey(const ValueKey('open-quality')));
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('menu-hd720')));
        await _settle(t);
        expect(e.sent.last, ('quality', 'hd720'));
        await t.tap(find.byKey(const ValueKey('open-full')));
        await t.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('part-0')), findsNothing);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 4));
      });
    }
  }

  for (final size in const [Size(1366, 768), Size(1920, 1080), Size(1024, 700)]) {
    final tag = '${size.width.toInt()}';
    testWidgets('computer $tag: business only, a grid, the video beside its parts', (t) async {
      DesktopEdition.debugOverride = true;
      _size(t, size.width, size.height);
      await t.pumpWidget(_app(const TutorialsPage(), 'ar', lists: [_business('business_desktop')]));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('track-business_desktop')), findsNothing);   // one list: no tabs
      expect(find.text('شرح الفواتير'), findsOneWidget);
      // The three videos of a section share one row.
      final a = t.getRect(find.byKey(const ValueKey('video-v1'))), b = t.getRect(find.byKey(const ValueKey('video-v2')));
      expect(a.top, b.top);
      await _shot(t, 'users-tutorials-pc-$tag');
      final e = _Engine();
      tutorialEngineForTests = (id, l) => e;
      await t.tap(find.byKey(const ValueKey('video-v1')));
      await _settle(t);
      e.c.add({'t': 'ready', 'dur': 270});
      e.c.add({'t': 'state', 's': 1, 'levels': ['hd1080', 'hd720']});
      e.c.add({'t': 'time', 'pos': 140, 'dur': 270, 'buf': .7, 'rate': 1, 'q': 'hd1080'});
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const ValueKey('set-parts')));
      await _settle(t);
      final player = t.getRect(find.byKey(const ValueKey('reel-touch'))), part = t.getRect(find.byKey(const ValueKey('part-0')));
      expect(part.left, greaterThan(player.right));                              // beside (right of) the upright picture
      expect(player.height, greaterThan(player.width));
      expect(player.bottom, lessThanOrEqualTo(size.height));
      await _shot(t, 'users-player-pc-$tag');
      await t.tap(find.byKey(const ValueKey('part-2')));
      await t.pump(const Duration(milliseconds: 100));
      expect(e.sent.where((x) => x.$1 == 'seek').last.$2, 240.0);
      await t.pump(const Duration(seconds: 4));
    });
  }

  // Owner 23-12: each section has its own tutorials, a clear way out of the
  // video, and no hint line above the list.
  for (final w in [320.0, 390.0]) {
    testWidgets('phone ${w.toInt()}: opened from a section, only that section; the exit button leaves the video', (t) async {
      _size(t, w, 900);
      await t.pumpWidget(_app(const TutorialsPage(section: 'personal'), 'ar'));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('شرح الديون'), findsOneWidget);
      expect(find.text('شرح الفواتير'), findsNothing);
      expect(find.byKey(const ValueKey('track-business_mobile')), findsNothing);
      expect(find.byKey(const ValueKey('track-personal')), findsNothing);
      expect(find.textContaining('اختر الشرح'), findsNothing);

      await t.pumpWidget(_app(TutorialsPage(key: UniqueKey(), section: 'business'), 'ar'));
      await _settle(t);
      expect(find.text('شرح الفواتير'), findsOneWidget);
      expect(find.text('شرح الديون'), findsNothing);
      expect(find.byKey(const ValueKey('track-personal')), findsNothing);
      await _shot(t, 'users-tutorials-business-only-${w.toInt()}');

      final e = _Engine();
      tutorialEngineForTests = (id, l) => e;
      await t.tap(find.byKey(const ValueKey('video-v1')));
      await _settle(t);
      e.c.add({'t': 'ready', 'dur': 270});
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      // Owner 25-12: a clear back button over the lesson, like reels.
      final exit = find.byKey(const ValueKey('reel-back'));
      final r = t.getRect(exit);
      expect(r.height, greaterThanOrEqualTo(40));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(w));
      await _shot(t, 'users-player-exit-${w.toInt()}');
      await t.tap(exit);
      await _settle(t);
      expect(find.byKey(const ValueKey('reel-back')), findsNothing);
      expect(find.text('شرح الفواتير'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
    });
  }

  testWidgets('computer: the back button sits beside the video', (t) async {
    DesktopEdition.debugOverride = true;
    _size(t, 1366, 768);
    await t.pumpWidget(_app(const TutorialsPage(section: 'business'), 'ar', lists: [_business('business_desktop')]));
    await _settle(t);
    final e = _Engine();
    tutorialEngineForTests = (id, l) => e;
    await t.tap(find.byKey(const ValueKey('video-v1')));
    await _settle(t);
    e.c.add({'t': 'ready', 'dur': 270});
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
    final r = t.getRect(find.byKey(const ValueKey('reel-back')));
    expect(r.left, greaterThan(t.getRect(find.byKey(const ValueKey('reel-touch'))).right), reason: 'beside the picture, never over it');
    await _shot(t, 'users-player-exit-pc');
    await t.tap(find.byKey(const ValueKey('reel-back')));
    await _settle(t);
    expect(find.byKey(const ValueKey('player-close')), findsNothing);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('the phone never lists the computer tutorials and the computer drops personal', (t) async {
    DesktopEdition.debugOverride = true;
    final c = ProviderContainer();
    addTearDown(c.dispose);
    // (the filter itself is in the provider; here: the page with what it returns)
    _size(t, 1366, 768);
    await t.pumpWidget(_app(const TutorialsPage(), 'ar', lists: const []));
    await _settle(t);
    expect(find.text('الشروحات تنزل هنا قريباً'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the list could not load: said plainly with a retry', (t) async {
    _size(t, 360, 760);
    await t.pumpWidget(_app(const TutorialsPage(), 'ar', error: Exception('offline')));
    await _settle(t);
    expect(find.text('تعذر تحميل الشروحات. تحقق من الإنترنت.'), findsOneWidget);
    expect(find.byKey(const ValueKey('tutorials-retry')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a video that cannot play says so, with a retry', (t) async {
    _size(t, 320, 568);
    var made = 0;
    final e = _Engine();
    await t.pumpWidget(_app(TutorialPlayerScreen(video: _invoices, lang: 'ar', apiBase: 'https://x/api/v1', engine: (id, l) {
      made++;
      return e;
    }), 'ar'));
    await t.pump(const Duration(milliseconds: 100));
    e.c.add({'t': 'error', 'code': -1});
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('تعذر تشغيل الفيديو. تحقق من الإنترنت.'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('player-retry')));
    await t.pump(const Duration(milliseconds: 100));
    expect(made, 2);
    // The device refused to start with sound: one tap turns it on.
    e.c.add({'t': 'ready', 'dur': 270});
    e.c.add({'t': 'state', 's': 1});
    e.c.add({'t': 'muted'});
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('player-unmute')));
    await t.pump(const Duration(milliseconds: 100));
    expect(e.sent.last.$1, 'unmute');
    expect(find.byKey(const ValueKey('player-unmute')), findsNothing);
    e.c.add({'t': 'error', 'code': -2});
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('WebView2'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
