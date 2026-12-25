// The tutorials shown like reels (owner 25-12): upright and full screen on a
// phone, one lesson a swipe; «⋮» holds captions, speed, quality and steps; a
// hold on the right side plays at 1.5×; the caption opens over a paused,
// dimmed picture; English app = English captions, Arabic app = none; on a
// computer the picture is on the left and the controls and text on the right.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/tutorials/tutorial_player.dart';
import 'package:fyona_flutter/features/tutorials/tutorial_reels.dart';

Map<String, dynamic> _v(String id, String ar, {String about = ''}) =>
    {'id': id, 'title_ar': ar, 'title_en': 'Lesson $id', 'about_ar': about, 'about_en': about.isEmpty ? '' : 'Everything you need to issue your first invoice and print it for the customer', 'youtube_id': 'yt-$id', 'thumb': ''};

final _videos = [
  _v('1', 'شرح فواتير البيع والشراء من أول فاتورة إلى الطباعة والمشاركة مع العميل', about: 'كل ما تحتاجه لتصدر فاتورتك الأولى وتطبعها وتشاركها مع عميلك خطوة بخطوة'),
  _v('2', 'طباعة الفاتورة', about: 'ثلاث كلمات فقط'),
  _v('3', 'مشاركة الفاتورة'),
];

class _Engine implements TutorialEngine {
  _Engine(this.id);
  final String id;
  final c = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <(String, Object?)>[];
  bool gone = false;
  @override
  Stream<Map<String, dynamic>> get events => c.stream;
  @override
  Widget view() => const ColoredBox(color: Color(0xFF101010));
  @override
  void send(String command, [Object? arg]) => sent.add((command, arg));
  @override
  void dispose() => gone = true;

  void play({double dur = 120}) {
    c.add({'t': 'ready', 'dur': dur});
    c.add({'t': 'state', 's': 1, 'levels': ['hd720', 'large', 'medium', 'auto']});
    c.add({'t': 'time', 'pos': 20.0, 'dur': dur, 'rate': 1, 'q': 'large'});
  }
}

final _made = <_Engine>[];
_Engine get _now => _made.lastWhere((e) => !e.gone);

Widget _app(String lang, {int index = 0}) => MaterialApp(
      locale: Locale(lang),
      theme: ThemeData(fontFamily: 'Cairo'),
      builder: (c, w) => Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: RepaintBoundary(key: const Key('shot'), child: w!)),
      home: TutorialReelsScreen(
        videos: _videos,
        index: index,
        lang: lang,
        engine: (id, l) {
          final e = _Engine(id);
          _made.add(e);
          return e;
        },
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

void main() {
  setUpAll(() async {
    final loader = FontLoader('Cairo');
    for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.contains('Cairo') && f.path.endsWith('.ttf'))) {
      loader.addFont(f.readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await loader.load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });
  setUp(() {
    _made.clear();
    ReelPrefs.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  });

  test('the first four words of a caption; who gets captions by himself', () {
    expect(reelFirstWords('كل ما تحتاجه لتصدر فاتورتك الأولى'), 'كل ما تحتاجه لتصدر');
    expect(reelFirstWords('ثلاث كلمات فقط'), 'ثلاث كلمات فقط');
    expect(ReelPrefs.captions, '', reason: 'off in every language until he turns them on');
    expect(kCaptionLanguages.map((l) => l.$1).toSet().length, kCaptionLanguages.length);
    expect(kCaptionLanguages.any((l) => l.$1 == 'he' || l.$1 == 'iw'), isFalse);
  });

  for (final (w, h, tag) in [(320.0, 640.0, 'small'), (412.0, 915.0, 'phone')]) {
    testWidgets('phone $tag: upright and full, the caption, «⋮», the hold, the swipe', (t) async {
      _size(t, w, h);
      await t.pumpWidget(_app('ar'));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(_made.single.id, 'yt-1', reason: 'only the lesson on screen has a player');
      _now.play();
      await _settle(t);
      // it fills the screen; the corners hold one back button and one «⋮»
      expect(t.getSize(find.byKey(const ValueKey('reel-touch'))), Size(w, h));
      expect(find.byKey(const ValueKey('reel-back')), findsOneWidget);
      expect(find.byKey(const ValueKey('reel-more')), findsOneWidget);
      expect(_now.sent.where((s) => s.$1 == 'cc').map((s) => s.$2), everyElement(''), reason: 'off until he turns them on');
      // the long name is whole on one line; the caption shows four words
      final title = t.getSize(find.ancestor(of: find.text(_videos[0]['title_ar'] as String), matching: find.byType(OneLineTitle)));
      expect(title.width, lessThanOrEqualTo(w - 32 + .5));
      expect(find.textContaining('كل ما تحتاجه لتصدر … المزيد', findRichText: true), findsOneWidget);
      // Owner 25-12b: YouTube writes the captions along the picture's bottom and
      // the channel's name along its top: nothing of ours is over either.
      final picture = t.getRect(find.byKey(const ValueKey('reel-frame')));
      expect(t.getRect(find.byKey(const ValueKey('reel-caption'))).top, greaterThanOrEqualTo(picture.bottom));
      expect(t.getRect(find.byKey(const ValueKey('reel-seek'))).top, greaterThanOrEqualTo(picture.bottom));
      expect(t.getRect(find.byKey(const ValueKey('reel-back'))).bottom, lessThanOrEqualTo(picture.top));
      expect(t.getRect(find.byKey(const ValueKey('reel-more'))).bottom, lessThanOrEqualTo(picture.top));
      expect(picture.height, greaterThan(h * .7));
      await _shot(t, 'reel_${tag}_playing');

      // a tap on the caption: the lesson waits, the picture dims, all the text
      await t.tap(find.byKey(const ValueKey('reel-caption')));
      await _settle(t);
      expect(_now.sent.last.$1, 'pause');
      expect(find.byKey(const ValueKey('reel-caption-full')), findsOneWidget);
      expect(find.text(_videos[0]['about_ar'] as String), findsOneWidget);
      expect(find.byKey(const ValueKey('reel-more')), findsNothing);
      expect(t.takeException(), isNull);
      await _shot(t, 'reel_${tag}_caption');
      await t.tap(find.byKey(const ValueKey('reel-caption-full')));
      await _settle(t);
      expect(_now.sent.last.$1, 'play', reason: 'it goes on from where it waited');
      expect(find.byKey(const ValueKey('reel-caption-full')), findsNothing);

      // held on the right side: 1.5× until released; on the left: nothing
      final box = t.getRect(find.byKey(const ValueKey('reel-touch')));
      var g = await t.startGesture(Offset(box.right - 40, box.center.dy));
      await t.pump(const Duration(milliseconds: 700));
      expect(_now.sent.last, ('rate', 1.5));
      expect(find.byKey(const ValueKey('reel-boost')), findsOneWidget);
      await g.up();
      await _settle(t);
      expect(_now.sent.last, ('rate', 1.0));
      expect(find.byKey(const ValueKey('reel-boost')), findsNothing);
      final before = _now.sent.length;
      g = await t.startGesture(Offset(box.left + 40, box.center.dy));
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await _settle(t);
      expect(_now.sent.length, before);

      // «⋮»: captions in any language or off, faster or slower, quality or auto, steps
      await t.tap(find.byKey(const ValueKey('reel-more')));
      await _settle(t);
      expect(t.takeException(), isNull);
      await _shot(t, 'reel_${tag}_more');
      // Owner 25-12c: names first; a tap opens one list and closes the other.
      for (final key in ['cc-off', 'speed-1.5', 'quality-auto']) {
        expect(find.byKey(ValueKey(key)), findsNothing);
      }
      await t.tap(find.byKey(const ValueKey('set-captions')));
      await _settle(t);
      await _shot(t, 'reel_${tag}_more_captions');
      await t.tap(find.byKey(const ValueKey('cc-en')));
      await t.pump();
      expect(_now.sent.last, ('cc', 'en'));
      await t.ensureVisible(find.byKey(const ValueKey('cc-tr')));
      await t.tap(find.byKey(const ValueKey('cc-tr')));
      await t.pump();
      expect(_now.sent.last, ('cc', 'tr'));
      await t.ensureVisible(find.byKey(const ValueKey('cc-off')));
      await t.tap(find.byKey(const ValueKey('cc-off')));
      await t.pump();
      expect(_now.sent.last, ('cc', ''));
      for (final (key, want) in [('speed-0.5', ('rate', 0.5)), ('speed-2.0', ('rate', 2.0)), ('quality-hd720', ('quality', 'hd720')), ('quality-auto', ('quality', 'auto'))]) {
        final group = ValueKey('set-${key.split('-').first}');
        if (find.byKey(ValueKey(key)).evaluate().isEmpty) {
          await t.ensureVisible(find.byKey(group));
          await t.tap(find.byKey(group));
          await _settle(t);
          expect(find.byKey(const ValueKey('cc-off')), findsNothing, reason: 'one list at a time');
        }
        await t.ensureVisible(find.byKey(ValueKey(key)));
        await t.tap(find.byKey(ValueKey(key)));
        await t.pump();
        expect(_now.sent.last, want, reason: key);
      }
      await t.ensureVisible(find.byKey(const ValueKey('seek-fwd')));
      await t.tap(find.byKey(const ValueKey('seek-fwd')));
      await t.pump();
      expect(_now.sent.last, ('seek', 30.0));
      await t.tap(find.byKey(const ValueKey('seek-back')));
      await t.pump(const Duration(seconds: 1));
      expect(_now.sent.last, ('seek', 20.0));
      await t.tapAt(const Offset(10, 10));
      await _settle(t);

      // the next lesson is a swipe up; it starts the way the last one was left
      final first = _now;
      await t.drag(find.byKey(const ValueKey('reels')), Offset(0, -h * .7));
      await _settle(t);
      expect(first.gone, isTrue, reason: 'the lesson left behind stops');
      expect(_now.id, 'yt-2');
      _now.play();
      await _settle(t);
      expect(_now.sent, containsAll([('rate', 2.0)]));
      expect(_now.sent.where((s) => s.$1 == 'cc').map((s) => s.$2), everyElement(''), reason: 'he turned the captions off');
      expect(find.text('طباعة الفاتورة'), findsOneWidget);
      expect(find.textContaining('المزيد', findRichText: true), findsNothing, reason: 'three words: nothing more to open');
      await t.drag(find.byKey(const ValueKey('reels')), Offset(0, h * .7));
      await _settle(t);
      expect(_now.id, 'yt-1');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('an English app starts without captions too; a lesson that ends opens the next', (t) async {
    _size(t, 412, 915);
    await t.pumpWidget(_app('en'));
    await _settle(t);
    _now.play();
    await _settle(t);
    expect(_now.sent.where((s) => s.$1 == 'cc').map((s) => s.$2), everyElement(''));
    expect(find.text('Lesson 1'), findsOneWidget);
    expect(find.textContaining('Everything you need to … more', findRichText: true), findsOneWidget);
    // two taps on the right step forward, on the left back
    final box = t.getRect(find.byKey(const ValueKey('reel-touch')));
    await t.tapAt(Offset(box.right - 50, box.center.dy));
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(Offset(box.right - 50, box.center.dy));
    await _settle(t);
    expect(_now.sent.last, ('seek', 30.0));
    _now.c.add({'t': 'state', 's': 0});
    await _settle(t);
    await _settle(t);
    expect(_now.id, 'yt-2');
    // the player could not start with sound, or not at all
    _now.c.add({'t': 'muted'});
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('reel-unmute')));
    await _settle(t);
    expect(_now.sent.last.$1, 'unmute');
    _now.c.add({'t': 'error', 'code': -1});
    await _settle(t);
    expect(find.byKey(const ValueKey('reel-error')), findsOneWidget);
    final broken = _now;
    await t.tap(find.byKey(const ValueKey('reel-retry')));
    await _settle(t);
    expect(broken.gone, isTrue);
    expect(_now.id, 'yt-2');
    // the back button is always there
    await t.tap(find.byKey(const ValueKey('reel-back')));
    await _settle(t);
    expect(t.takeException(), isNull);
  });

  for (final (w, h) in [(320.0, 640.0), (412.0, 915.0), (1366.0, 768.0)]) {
    testWidgets('waiting for a lesson: the circles to pop, inside the upright picture (${w.toInt()})', (t) async {
      _size(t, w, h);
      await t.pumpWidget(_app('ar'));
      await _settle(t);
      final play = find.byKey(const ValueKey('wait-play'));
      expect(play, findsOneWidget);
      expect(t.getRect(play), t.getRect(find.byKey(const ValueKey('reel-frame'))));
      expect(t.getSize(play).height, greaterThan(t.getSize(play).width));
      await _shot(t, 'reel_wait_${w.toInt()}');
      // tapping across the picture pops some
      final r = t.getRect(play);
      for (var y = .1; y < 1; y += .1) {
        for (var x = .08; x < 1; x += .14) {
          await t.tapAt(Offset(r.left + r.width * x, r.top + r.height * y));
        }
      }
      await t.pump(const Duration(milliseconds: 60));
      expect(t.widget<Text>(find.byKey(const ValueKey('wait-score'))).data, contains('فرقعت'));
      if (w < 900) {
        await t.drag(play, Offset(0, -h * .7)); // a swipe still goes on
        await _settle(t);
        expect(_now.id, 'yt-2');
      }
      _now.play();
      await _settle(t);
      expect(find.byKey(const ValueKey('wait-play')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  for (final lang in ['ar', 'en']) {
    testWidgets('computer $lang: the upright picture on the left, the name, the text and the controls on the right', (t) async {
      _size(t, 1366, 768);
      await t.pumpWidget(_app(lang));
      await _settle(t);
      _now.play();
      await _settle(t);
      expect(t.takeException(), isNull);
      final video = t.getRect(find.byKey(const ValueKey('reel-touch')));
      expect(video.height, greaterThan(video.width), reason: 'upright');
      expect(video.left, lessThan(40), reason: 'on the left side of the screen');
      for (final key in ['reel-title', 'reel-about', 'set-captions', 'set-speed', 'set-quality', 'seek-fwd', 'reel-back']) {
        expect(t.getRect(find.byKey(ValueKey(key))).left, greaterThan(video.right), reason: '$key is on the right');
      }
      expect(find.byKey(const ValueKey('reel-more')), findsNothing, reason: 'the controls are beside the picture');
      await _shot(t, 'reel_computer_$lang');
      await t.tap(find.byKey(const ValueKey('set-speed')));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('speed-1.5')));
      await t.pump();
      expect(_now.sent.last, ('rate', 1.5));
      await t.tap(find.byKey(const ValueKey('set-captions')));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('cc-en')));
      await t.pump();
      expect(_now.sent.last, ('cc', 'en'));
      final first = _now;
      await t.tap(find.byKey(const ValueKey('reel-next')));
      await _settle(t);
      expect(first.gone, isTrue);
      expect(_now.id, 'yt-2');
      expect(find.text(lang == 'ar' ? 'طباعة الفاتورة' : 'Lesson 2'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
