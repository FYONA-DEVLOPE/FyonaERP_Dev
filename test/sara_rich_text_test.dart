import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/ai/domain/agent/sara_display.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_premium.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_rich_text.dart';

/// Owner 23-12-2026: Sara's replies are drawn (titles, points, tables) —
/// never a wall of text, never raw marks on the screen.
void main() {
  const reply = '## تقسيم المبلغ\n'
      'يكفي لبداية صغيرة: **1,000 ريال سعودي**.\n\n'
      '| البند | المبلغ |\n'
      '|---|---|\n'
      '| أدوات التخمير | 180 ريال سعودي |\n'
      '| احتياطي طوارئ | 200 ريال سعودي |\n'
      '| **الإجمالي** | **1,000 ريال سعودي** |\n\n'
      '- اشترِ حبوباً كل أسبوعين\n'
      '1. ابدأ بالطلب المسبق\n'
      'هل أنشئها لك؟';

  test('the reply is read as title, paragraph, table, points', () {
    final b = saraBlocks(reply);
    expect(b[0], isA<SaraTitle>().having((t) => t.text, 'text', 'تقسيم المبلغ'));
    expect(b[1], isA<SaraParagraph>());
    final table = b[2] as SaraTable;
    expect(table.head, ['البند', 'المبلغ']);
    expect(table.rows.length, 3);
    expect(table.rows.first, ['أدوات التخمير', '180 ريال سعودي']);
    expect(b[3], isA<SaraPoint>().having((p) => p.number, 'number', isNull));
    expect(b[4], isA<SaraPoint>().having((p) => p.number, 'number', '1'));
    expect(b[5], isA<SaraParagraph>().having((p) => p.text, 'text', 'هل أنشئها لك؟'));
  });

  test('a table without a ruled heading: figures in the first row mean no heading', () {
    final t = saraBlocks('| الراجحي | 4,200 |\n| الكاش | 650 |').single as SaraTable;
    expect(t.head, isNull);
    expect(t.rows.length, 2);
    final h = saraBlocks('| الحساب | الرصيد |\n| الكاش | 650 |').single as SaraTable;
    expect(h.head, ['الحساب', 'الرصيد']);
  });

  test('copied and spoken text carries no layout marks', () {
    final plain = saraPlainText(reply);
    expect(plain, isNot(contains('#')));
    expect(plain, isNot(contains('**')));
    expect(plain, isNot(contains('|')));
    expect(plain, contains('• أدوات التخمير: 180 ريال سعودي'));
    expect(plain, contains('• الإجمالي: 1,000 ريال سعودي'));
    expect(plain, contains('1. ابدأ بالطلب المسبق'));
    expect(saraPlainText('رصيدك 500 ريال.'), 'رصيدك 500 ريال.');
    expect(saraHasLayout('رصيدك 500 ريال.'), isFalse);
    expect(saraHasLayout(reply), isTrue);
  });

  testWidgets('drawn in the bubble: a table card, a title, no raw marks, nothing overflowing at 320', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(12),
      child: SaraWordReveal(text: reply, animate: false, direction: TextDirection.rtl,
          style: const TextStyle(fontSize: 14.5, height: 1.75, color: Colors.black)),
    )))));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SaraRichText), findsOneWidget);
    expect(find.text('تقسيم المبلغ'), findsOneWidget);
    expect(find.textContaining('##'), findsNothing);
    expect(find.textContaining('|'), findsNothing);
    final all = tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');
    expect(all, isNot(contains('**')));
    expect(all, contains('أدوات التخمير'));
    expect(all, contains('180 ريال سعودي'));
  });

  testWidgets('a plain reply is drawn exactly as before', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SaraWordReveal(
        text: 'ما اسم البنك؟', animate: false, direction: TextDirection.rtl, style: TextStyle(fontSize: 14)))));
    await tester.pump();
    expect(find.byType(SaraRichText), findsNothing);
    expect(find.text('ما اسم البنك؟', findRichText: true), findsOneWidget);
  });

  test('the confirmation card names choices as the screens do, and a budget\'s sections one by one', () {
    final rows = saraDetailRows({
      'name': 'مشروع قهوة', 'amount': 1000, 'currency': 'SAR', 'period': 'monthly',
      'categories': '[{"name": "أدوات", "amount": 180}, {"name": "احتياطي", "amount": 200}]',
    }, arabic: true);
    final map = {for (final r in rows) r.key: r.value};
    expect(map['المدة'], 'شهرية');
    expect(map['أدوات'], '180 ريال سعودي');
    expect(map['احتياطي'], '200 ريال سعودي');
    expect(rows.any((r) => r.value.contains('{')), isFalse);
    final bank = {for (final r in saraDetailRows({'bank_name': 'الإنماء', 'currency': 'SAR', 'opening_balance': 1500, 'account_type': 'savings'}, arabic: true)) r.key: r.value};
    expect(bank['نوع الحساب'], 'توفير');
    expect(bank['رصيد البداية'], '1500');
  });
}
