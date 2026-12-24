import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_drawings.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_rich_text.dart';

/// Owner 24-12-2026: Sara draws what explains the idea, and every text fits
/// its box — nothing cut, whatever its length.
void main() {
  const long = 'بند طويل جداً يشرح تفاصيل كثيرة عن المصروف ولا يجوز أن يُقص منه أي حرف مهما كان عرض الشاشة صغيراً';
  const reply = 'يكفي لبداية صغيرة.\n'
      ':::donut توزيع المبلغ\n'
      '| أدوات التخمير | 180 ريال سعودي |\n'
      '| $long | 620 ريال سعودي |\n'
      '| احتياطي طوارئ | 200 ريال سعودي |\n'
      ':::\n'
      'ابدأ بالطلب المسبق.';

  test('a drawing block is read with its kind, title and rows', () {
    final b = saraBlocks(reply);
    expect(b.length, 3);
    final d = b[1] as SaraDraw;
    expect(d.kind, 'donut');
    expect(d.title, 'توزيع المبلغ');
    expect(d.rows.length, 3);
    expect(b[2], isA<SaraParagraph>());
    expect(saraHasLayout(reply), isTrue);
  });

  test('no closing mark, an unknown kind, a stray mark: never raw marks', () {
    final open = saraBlocks(':::bars مقارنة\n| أ | 5 |\n| ب | 9 |\nكلام بعده');
    expect(open[0], isA<SaraDraw>());
    expect(open[1], isA<SaraParagraph>());
    final unknown = saraBlocks(':::radar شيء\n| أ | 5 |\n:::');
    expect(unknown[0], isA<SaraTitle>());
    expect(unknown[1], isA<SaraTable>());
    expect(saraBlocks(':::\nنص'), hasLength(1));
    expect(saraPlainText(reply), isNot(contains(':::')));
    expect(saraPlainText(reply), contains('• أدوات التخمير: 180 ريال سعودي'));
  });

  test('figures are read with separators and Arabic digits', () {
    expect(saraFigure('**1,200** ريال'), 1200);
    expect(saraFigure('٣٥٠ ريال'), 350);
    expect(saraFigure('لا رقم'), isNull);
  });

  Future<void> pump(WidgetTester tester, String text, {double width = 250, bool dark = false, TextDirection dir = TextDirection.rtl}) async {
    await tester.pumpWidget(MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: width,
          child: SaraRichText(text: text, style: const TextStyle(fontSize: 14.5), direction: dir)))),
    ));
    await tester.pump();
  }

  const kinds = {
    'donut': '| $long | 620 ريال سعودي |\n| احتياطي | 380 ريال سعودي |',
    'bars': '| $long | 1,234,567.50 ريال سعودي |\n| مطاعم | 1,650 ريال |\n| سالب | -40 |',
    'line': '| يناير | 4200 |\n| فبراير الطويل جداً | 3900 |\n| مارس | 5100000 |',
    'steps': '| $long | $long |\n| افتح البنوك | اضغط إضافة |',
    'cards': '| الدخل | 9,999,999,999.99 ريال سعودي | $long |\n| المصروف | 6,150 ريال | |\n| الصافي | 2,350 ريال | |',
    'progress': '| $long | 1,500 ريال | 5,000 ريال |\n| تجاوز | 900 | 600 |',
  };

  for (final kind in kinds.keys) {
    testWidgets('$kind: drawn at any width, both themes, nothing overflows or is cut', (tester) async {
      for (final width in [170.0, 250.0, 640.0]) {
        for (final dark in [false, true]) {
          await pump(tester, ':::$kind $long\n${kinds[kind]}\n:::', width: width, dark: dark);
          expect(tester.takeException(), isNull, reason: '$kind at $width');
          expect(find.byType(SaraDrawing), findsOneWidget);
          // The long text is on screen whole, with no ellipsis and no line cap.
          for (final t in tester.widgetList<Text>(find.textContaining('بند طويل جداً'))) {
            expect(t.maxLines, isNull);
            expect(t.overflow, isNull);
          }
          expect(find.textContaining('بند طويل جداً'), findsWidgets);
        }
      }
    });
  }

  testWidgets('left-to-right replies and rows without figures are drawn too', (tester) async {
    await pump(tester, ':::donut Split\n| Rent | 300 SAR |\n| Stock | 700 SAR |\n:::', dir: TextDirection.ltr);
    expect(tester.takeException(), isNull);
    expect(find.text('1,000'), findsOneWidget);
    await pump(tester, ':::bars بلا أرقام\n| أ | ب |\n:::');
    expect(tester.takeException(), isNull);
    await pump(tester, ':::line نقطة واحدة\n| يناير | 5 |\n:::');
    expect(tester.takeException(), isNull);
  });
}
