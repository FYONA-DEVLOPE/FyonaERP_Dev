import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/features/ai/domain/services/ai_service.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_rich_text.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_shots.dart';

/// Owner 25-12b: Sara explains with real pictures of the app, only the part
/// needed, each in its own message with its own line — never an invented one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const reply = 'سهلة، خطوتين:\n:::screen فاتورة بيع\n| home | فاتورة بيع | من الرئيسية اضغط «فاتورة بيع» |\n'
      '| sale | إصدار الفاتورة | بعد إضافة المنتجات اضغط «إصدار الفاتورة» |\n:::\nوإذا احتجت شيء قل لي.';

  setUpAll(() async {
    await SaraShots.load();
    final f = FontLoader('Cairo');
    for (final w in ['400', '600', '800']) {
      f.addFont(rootBundle.load('assets/fonts/Cairo-$w.ttf'));
    }
    await f.load();
  });

  test('words, then every picture alone, then the rest', () {
    final p = saraMessageParts(reply);
    expect(p.length, 4);
    expect(p.first, 'سهلة، خطوتين:');
    expect(p[1], contains('| home |'));
    expect(p[2], contains('| sale |'));
    expect(p.last, 'وإذا احتجت شيء قل لي.');
    expect(saraMessageParts('كلام عادي'), ['كلام عادي']);
    expect(saraMessageParts(':::donut أ\n| ب | 1 |\n| ج | 2 |\n:::'), hasLength(1));
    // Read aloud and copied: words only, never a picture's name.
    final plain = saraPlainText(reply);
    expect(plain, contains('اضغط «إصدار الفاتورة»'));
    expect(plain, isNot(contains('home')));
    expect(plain, isNot(contains('|')));
  });

  test('every picture exists and the button is whole inside its part', () async {
    final all = await SaraShots.load();
    expect(all.length, greaterThan(55));
    for (final x in all.values) {
      for (final english in [false, true]) {
        final file = Uri.parse(x.url(english: english)).pathSegments.last;
        expect(File('backend/app/domain/data/sara_shots/$file').existsSync(), isTrue, reason: file);
        expect(file.contains('_en_'), english, reason: file);
      }
      expect(x.wide, x.id.startsWith('d_'), reason: x.id);
      for (final e in x.spots.entries) {
        final c = saraShotCrop(x, e.value);
        expect(c.inflate(1.5).intersect(e.value).height, closeTo(e.value.height, 1), reason: '${x.id} ${e.key}');
        expect(c.inflate(1.5).intersect(e.value).width, closeTo(e.value.width, 1), reason: '${x.id} ${e.key}');
      }
    }
  });

  test('the server is told which pictures this app holds', () {
    addTearDown(() => DesktopEdition.debugOverride = null);
    DesktopEdition.debugOverride = false;
    expect(AiService.richHeader.values.single, '5');
    DesktopEdition.debugOverride = true;
    expect(AiService.richHeader.values.single, '6');
  });

  for (final (name, width, dark, text) in [
    ('phone', 290.0, false, reply),
    ('phone-dark', 250.0, true, reply),
    ('computer', 620.0, false, 'هنا:\n:::screen\n| d_home | العملاء | من القائمة اضغط «العملاء» |\n| d_customers | إضافة عميل | اضغط علامة الزائد |\n| d_sale | إصدار الفاتورة | اضغط الزر الأحمر |\n:::'),
    ('unknown', 290.0, false, ':::screen\n| nothing | زر | كلام الخطوة فقط |\n| - | - | خطوة ثانية |\n:::'),
  ]) {
    testWidgets('drawn on $name', (t) async {
      t.view.physicalSize = Size(width + 20, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: Scaffold(body: RepaintBoundary(key: key, child: ColoredBox(color: dark ? const Color(0xFF15171C) : Colors.white,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final part in saraMessageParts(text))
              Padding(padding: const EdgeInsets.all(8), child: SizedBox(width: width, child: SaraRichText(text: part,
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 14.5, color: dark ? Colors.white : Colors.black), direction: TextDirection.rtl))),
          ])))),
      ));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byType(CustomPaint).evaluate().where((e) => '${(e.widget as CustomPaint).painter}'.contains('_RingPainter')).length,
          {'phone': 2, 'phone-dark': 2, 'computer': 3, 'unknown': 0}[name]);
      if (name == 'unknown') expect(find.text('كلام الخطوة فقط'), findsOneWidget);
      final dir = Platform.environment['SARA_SHOTS'];
      if (dir == null) return;
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await t.pump();
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        File('$dir/shots-$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    });
  }
}
