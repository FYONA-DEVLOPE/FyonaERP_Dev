// Owner 21-12, invoice customisation:
//  * any colour — a wheel to drag over or the colour's code — not a few
//    fixed ones; the colours listed are the parts this design really has,
//    and tapping a bar or a box on the live preview opens its colour;
//  * A4: the signature and the stamp are sized and moved INSIDE their box,
//    the box keeps its size;
//  * small receipts: one text only, the notes, with a limit.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fyona_flutter/features/invoices/presentation/pages/invoice_design_editor_page.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/invoices/data/invoice_design_models.dart';
import 'package:fyona_flutter/features/invoices/presentation/pdf/invoice_pdf.dart';
import 'package:fyona_flutter/features/invoices/presentation/widgets/invoice_preview_card.dart';
import 'package:fyona_flutter/shared/widgets/color_wheel_dialog.dart';

Map<String, dynamic> _invoice({String notes = ''}) => {
      'invoice_number': 'INV-2026-0001',
      'invoice_type': 'sale',
      'customer_name': 'عميل تجريبي',
      'invoice_date': '2026/12/21',
      'branch_name': 'الفرع الرئيسي',
      'currency': 'SAR',
      'subtotal': 1500.0,
      'total': 1500.0,
      'paid_amount': 1500.0,
      'balance': 0,
      'notes': notes,
      'items': [
        {'description': 'حليب', 'quantity': 3, 'unit_name': 'قطعة', 'unit_price': 500.0, 'discount': 0, 'total': 1500.0},
      ],
    };

Future<Uint8List> _png(int w, int h) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFF102030));
  final img = await rec.endRecording().toImage(w, h);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a design saved before keeps printing the same; each part takes its own colour and is kept', () {
    final old = InvoiceDesignPreset.fromJson({'templateId': 'paper', 'primaryColor': 0xFF004D40});
    for (final p in [InvoiceColorPart.bars, InvoiceColorPart.titles, InvoiceColorPart.tableHead, InvoiceColorPart.total]) {
      expect(old.colorOf(p), 0xFF004D40, reason: p.name);
    }
    expect(old.colorOf(InvoiceColorPart.tableHeadText), 0xFFFFFFFF);
    expect(old.colorOf(InvoiceColorPart.totalText), 0xFFFFFFFF);
    var d = old;
    var c = 0xFF112233;
    for (final p in InvoiceColorPart.values) {
      d = d.withColor(p, c);
      c += 0x010101;
    }
    final back = InvoiceDesignPreset.fromJson(d.toJson());
    c = 0xFF112233;
    for (final p in InvoiceColorPart.values) {
      expect(back.colorOf(p), c, reason: p.name);
      c += 0x010101;
    }
    // A see-through colour never reaches the paper.
    expect(old.withColor(InvoiceColorPart.total, 0x00ABCDEF).colorOf(InvoiceColorPart.total), 0xFFABCDEF);
    final reset = back.withDefaultColors();
    final first = InvoiceDesignPreset(templateId: 'paper');
    for (final p in InvoiceColorPart.values) {
      expect(reset.colorOf(p), first.colorOf(p), reason: p.name);
    }
    // The small receipts have no filled boxes: that colour is not offered.
    expect(InvoiceColorPart.boxes.on('thermal'), isFalse);
    expect(InvoiceColorPart.boxes.on('return_thermal58'), isFalse);
    expect(InvoiceColorPart.boxes.on('paper'), isTrue);
  });

  test('a colour code is read as typed', () {
    expect(colorFromCode('#8E102F'), const Color(0xFF8E102F));
    expect(colorFromCode('8e102f'), const Color(0xFF8E102F));
    expect(colorFromCode('#abc'), const Color(0xFFAABBCC));
    expect(colorFromCode('FF8E102F'), const Color(0xFF8E102F));
    expect(colorFromCode('#12'), isNull);
    expect(colorFromCode('zzzzzz'), isNull);
    expect(colorCode(const Color(0xFF0A0B0C)), '#0A0B0C');
  });

  testWidgets('the wheel: any colour by dragging, by brightness, or by its code', (tester) async {
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    Color? chosen;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async =>
                chosen = await showColorWheel(context, initial: const Color(0xFF8E102F), label: 'مربع الإجمالي'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Color now() => (tester.widget<Container>(find.byKey(const Key('color-now'))).decoration as BoxDecoration).color!;
    String code() => tester.widget<TextField>(find.descendant(of: find.byKey(const Key('color-code')), matching: find.byType(TextField))).controller!.text;

    await open();
    expect(find.text('مربع الإجمالي'), findsOneWidget);
    expect(code(), '#8E102F');
    // Dragging over the wheel: each place is another colour.
    final wheel = tester.getRect(find.byKey(const Key('color-wheel')));
    final seen = <int>{};
    for (final at in [const Offset(.9, .5), const Offset(.5, .9), const Offset(.1, .5), const Offset(.5, .1), const Offset(.7, .7)]) {
      await tester.tapAt(wheel.topLeft + Offset(wheel.width * at.dx, wheel.height * at.dy));
      await tester.pump();
      seen.add(now().toARGB32());
      expect(code(), colorCode(now()), reason: 'the code follows the wheel');
    }
    expect(seen.length, 5, reason: 'not a fixed list');
    // Right edge of the wheel: pure red.
    await tester.tapAt(wheel.centerRight - const Offset(1, 0));
    await tester.pump();
    final red = HSVColor.fromColor(now());
    expect(red.hue < 3 || red.hue > 357, isTrue, reason: 'hue ${red.hue}');
    expect(red.saturation, greaterThan(.95));
    expect(now().g, lessThan(.1));
    // Brightness down: darker.
    final before = now();
    await tester.drag(find.byKey(const Key('color-brightness')), const Offset(-80, 0));
    await tester.pump();
    expect(now().r, lessThan(before.r));
    // The code, typed.
    await tester.enterText(find.byKey(const Key('color-code')), '#1565c0');
    await tester.pump();
    expect(now(), const Color(0xFF1565C0));
    await tester.tap(find.byKey(const Key('color-done')));
    await tester.pumpAndSettle();
    expect(chosen, const Color(0xFF1565C0));
    // A wrong code is said, and changes nothing.
    await open();
    await tester.enterText(find.byKey(const Key('color-code')), '#12345');
    await tester.pump();
    expect(now(), const Color(0xFF8E102F));
    await tester.tap(find.text(AppLocalizations.of(tester.element(find.byKey(const Key('color-done')))).translate('cancel')));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
  });

  for (final template in ['paper', 'thermal', 'thermal58']) {
    testWidgets('$template: tapping a bar or a box on the preview names that part; each part shows its colour',
        (tester) async {
      final small = template != 'paper';
      tester.view.physicalSize = Size(small ? 340 : 700, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tapped = <InvoiceColorPart>[];
      var design = InvoiceDesignPreset.defaults(template);
      Future<void> show() => tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: InvoicePreviewCard(
                    invoice: _invoice(), design: design, isPurchase: false, interactive: true, onColorPart: tapped.add),
              ),
            ),
          ));
      await show();
      Finder marked(InvoiceColorPart p) =>
          find.byWidgetPredicate((w) => w is MetaData && w.metaData == p, description: p.name);
      for (final p in [
        InvoiceColorPart.bars,
        InvoiceColorPart.tableHead,
        InvoiceColorPart.total,
        InvoiceColorPart.titles,
        if (!small) InvoiceColorPart.boxes,
      ]) {
        expect(marked(p), findsWidgets, reason: p.name);
        tapped.clear();
        await tester.tapAt(tester.getCenter(marked(p).first));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tapped, [p], reason: p.name);
      }
      // A thin bar: a tap just beside it still takes it.
      tapped.clear();
      final bar = tester.getRect(marked(InvoiceColorPart.bars).first);
      await tester.tapAt(bar.bottomCenter + const Offset(0, 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tapped, [InvoiceColorPart.bars]);
      // The colours chosen are the ones painted.
      design = design
          .withColor(InvoiceColorPart.tableHead, 0xFF1565C0)
          .withColor(InvoiceColorPart.total, 0xFF2E7D32)
          .withColor(InvoiceColorPart.bars, 0xFFE65100);
      await show();
      bool painted(InvoiceColorPart p, int argb) => tester
          .widgetList<Container>(find.descendant(of: marked(p), matching: find.byType(Container)))
          .any((c) => c.color?.toARGB32() == argb || (c.decoration is BoxDecoration && (c.decoration as BoxDecoration).color?.toARGB32() == argb));
      expect(painted(InvoiceColorPart.total, 0xFF2E7D32), isTrue);
      expect(painted(InvoiceColorPart.bars, 0xFFE65100), isTrue);
      if (!small) expect(painted(InvoiceColorPart.tableHead, 0xFF1565C0), isTrue);
      // …and print without error in every template.
      final pdf = await tester.runAsync(
          () => buildInvoicePdf(_invoice(), design, templateId: template, isPurchase: false, onSheet: false));
      expect(pdf!.length, greaterThan(1000));
      final out = Platform.environment['INV_SHOTS'];
      if (out != null) File('$out/colors-$template.pdf').writeAsBytesSync(pdf);
    });
  }

  test('the signature and the stamp stay inside a box that keeps its size', () {
    const w = 288.0, h = 62.0;
    for (final rw in [0.15, 0.5, 1.0, 1.6, 2.2, 5.0]) {
      for (final (rx, ry) in [(0.0, 0.0), (0.3, 0.25), (1.0, 1.0), (-1.0, 2.0)]) {
        final r = invoiceSignatureRect(w, h, rx, ry, rw);
        expect(r.left, greaterThanOrEqualTo(0), reason: '$rw $rx');
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.left + r.width, lessThanOrEqualTo(w));
        expect(r.top + r.height, lessThanOrEqualTo(h), reason: 'rw $rw at $ry');
      }
    }
    // Larger is larger, up to the whole box.
    expect(invoiceSignatureRect(w, h, .1, .1, 1.5).height, greaterThan(invoiceSignatureRect(w, h, .1, .1, 1.0).height));
    expect(invoiceSignatureRect(w, h, 0, 0, 2.2).height, h - 4);
    expect(InvoiceDesignPreset(templateId: 'paper', sigW: 2.2, stampW: 2.2).signatureBoxScale, 1.0);
  });

  testWidgets('A4: enlarging the signature and the stamp does not make the sheet any longer', (tester) async {
    tester.view.physicalSize = const Size(700, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final png = (await tester.runAsync(() => _png(300, 100)))!;
    Future<double> heightWith(double size) async {
      final design = InvoiceDesignPreset.defaults('paper')
          .copyWith(signatureBytes: png, stampBytes: png, sigW: size, stampW: size);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InvoicePreviewCard(
                key: const Key('card'),
                invoice: _invoice(),
                design: design,
                isPurchase: false,
                interactive: true,
                onSignatureChange: (_, _, _) {},
                onStampChange: (_, _, _) {}),
          ),
        ),
      ));
      await tester.pump();
      // The pictures are inside their boxes.
      for (final key in const [ValueKey('signature'), ValueKey('stamp')]) {
        final pic = tester.getRect(find.byKey(key));
        final box = tester.getRect(find.ancestor(of: find.byKey(key), matching: find.byType(Stack)).first);
        expect(box.contains(pic.topLeft) && box.contains(pic.bottomRight - const Offset(.5, .5)), isTrue,
            reason: '$key at size $size: $pic in $box');
      }
      return tester.getSize(find.byKey(const Key('card'))).height;
    }

    final usual = await heightWith(1.0);
    expect(await heightWith(2.2), usual);
    expect(await heightWith(0.2), usual);
    // The same on paper: one page, whatever the size.
    for (final size in [1.0, 2.2]) {
      final design = InvoiceDesignPreset.defaults('paper')
          .copyWith(signatureBytes: png, stampBytes: png, sigW: size, stampW: size);
      final pdf = await tester.runAsync(
          () => buildInvoicePdf(_invoice(), design, templateId: 'paper', isPurchase: false, onSheet: false));
      expect(RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf!)).length, 1, reason: 'size $size');
      final out = Platform.environment['INV_SHOTS'];
      if (out != null) File('$out/signature-$size.pdf').writeAsBytesSync(pdf);
    }
  });

  test('small receipts: the note is short — a longer one written before is cut, never spilled', () {
    final long = 'شكراً لتعاملكم معنا ' * 20;
    final d = InvoiceDesignPreset.defaults('thermal').copyWith(notesText: long);
    final shown = d.receiptNote('');
    expect(shown.runes.length, InvoiceDesignPreset.receiptNoteMax);
    expect(shown.endsWith('…'), isTrue);
    expect(d.receiptNote('ملاحظة\nعلى سطرين'), 'ملاحظة على سطرين');
    expect(d.receiptNote(long).runes.length, InvoiceDesignPreset.receiptNoteMax);
    expect(InvoiceDesignPreset.defaults('thermal').receiptNote(''), '', reason: 'the sample text is never printed');
    expect(d.copyWith(showNotes: false).receiptNote('x'), '');
    expect(InvoiceDesignPreset.clampReceiptNote('قصيرة'), 'قصيرة');
  });

  for (final template in ['thermal', 'paper', 'return_thermal58']) {
    testWidgets('the design page of $template: its colours are its parts, any colour by the wheel or by a tap on the preview',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      // The page's switches sit on a tinted card: a debug-only note about
      // ink splashes, the same before this change.
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('ink splashes may be invisible')) return;
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      await tester.runAsync(() => AppLocalizations.preload('ar'));
      final small = template.contains('thermal');
      tester.view.physicalSize = const Size(520, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: InvoiceDesignEditorPage(templateId: template),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final l10n = AppLocalizations.of(tester.element(find.byType(InvoiceDesignEditorPage)));
      // «خلفية الأقسام» is gone; the parts of this design are listed.
      expect(find.text(l10n.translate('colorSectionsBackground')), findsNothing);
      for (final part in InvoiceColorPart.values) {
        expect(find.byKey(Key('color-part-${part.name}')), part.on(template) ? findsOneWidget : findsNothing,
            reason: part.name);
      }
      // Small receipts: no footer text and no footer switch; the notes have a limit.
      expect(find.text(l10n.translate('footerText')), small ? findsNothing : findsOneWidget);
      expect(find.text(l10n.translate('footer')), small ? findsNothing : findsOneWidget);
      final notes = tester.widget<TextField>(
          find.descendant(of: find.byKey(const Key('design-notes-field')), matching: find.byType(TextField)));
      expect(notes.maxLength, small ? InvoiceDesignPreset.receiptNoteMax : null);
      if (small) {
        await tester.enterText(find.byKey(const Key('design-notes-field')), 'ش' * 400);
        await tester.pump();
        expect(notes.controller!.text.runes.length, InvoiceDesignPreset.receiptNoteMax);
      }
      // From the list: the wheel, any colour.
      Color chip(InvoiceColorPart p) => (tester
              .widgetList<Container>(find.descendant(of: find.byKey(Key('color-part-${p.name}')), matching: find.byType(Container)))
              .map((c) => c.decoration)
              .whereType<BoxDecoration>()
              .first)
          .color!;
      await tester.ensureVisible(find.byKey(const Key('color-part-total')));
      await tester.tap(find.byKey(const Key('color-part-total')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('color-wheel')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('color-code')), '#2E7D32');
      await tester.pump();
      await tester.tap(find.byKey(const Key('color-done')));
      await tester.pumpAndSettle();
      expect(chip(InvoiceColorPart.total), const Color(0xFF2E7D32));
      expect(chip(InvoiceColorPart.bars), const Color(0xFF8E102F), reason: 'only that part changed');
      // From the preview: tapping the table header opens ITS colour.
      final head = find.byWidgetPredicate((w) => w is MetaData && w.metaData == InvoiceColorPart.tableHead);
      await tester.ensureVisible(head.first);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(head.first));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('color-wheel')), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(l10n.translate('invColorTableHead'))),
          findsOneWidget);
      await tester.enterText(find.byKey(const Key('color-code')), '1565C0');
      await tester.pump();
      await tester.tap(find.byKey(const Key('color-done')));
      await tester.pumpAndSettle();
      expect(chip(InvoiceColorPart.tableHead), const Color(0xFF1565C0));
      // «إرجاع الألوان الأصلية».
      await tester.ensureVisible(find.byKey(const Key('invColorReset')));
      await tester.tap(find.byKey(const Key('invColorReset')));
      await tester.pumpAndSettle();
      expect(chip(InvoiceColorPart.total), const Color(0xFF8E102F));
      expect(chip(InvoiceColorPart.tableHead), const Color(0xFF8E102F));
      // Let the autosave timer end.
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
