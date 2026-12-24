// Online agreement: the contract page is filled and signed, the signature
// steps work, and the whole flow sends the picture to the administration.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyona_partners/core/api.dart';
import 'package:fyona_partners/core/l10n.dart';
import 'package:fyona_partners/core/prefs.dart';
import 'package:fyona_partners/core/session.dart';
import 'package:fyona_partners/core/settings_state.dart';
import 'package:fyona_partners/core/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_partners/screens/online_agreement.dart';
import 'package:fyona_partners/screens/status.dart';

Future<void> _cairo() async {
  final l = FontLoader('Cairo');
  for (final w in ['400', '600', '700', '800', '900']) {
    l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Cairo-$w.ttf').readAsBytesSync())));
  }
  await l.load();
}

/// Records what the screen sends: the terms first, then the signed page.
class _FakeApi extends Api {
  _FakeApi() : super(() => 'ar');
  final calls = <String>[];
  Map<String, dynamic>? terms;
  List<int>? picture, page2, identity;
  @override
  Future<dynamic> post(String path, [Object? body]) async {
    calls.add(path);
    terms = Map<String, dynamic>.from(body as Map);
    return {...terms!, 'number': 'ON-4F2A91C7', 'date': '2026-12-18', 'expires_on': '2027-12-18', 'min_payout_usd': '70', 'phone': '+967771234567'};
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => {'items': []};

  @override
  Future<dynamic> upload(String path, Map<String, String> f, List<int> bytes, String fileName) async {
    calls.add('$path#${f['slot']}');
    if (f['slot'] == '1') picture = bytes;
    if (f['slot'] == '2') page2 = bytes;
    if (f['slot'] == '3') identity = bytes;
    return {'items': []};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('form → signature → the signed contract is sent as the agreement picture', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await _cairo();
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _FakeApi();
    bool? result;
    // two sides of an identity card, as the camera gives them (PNG here)
    late final List<Uint8List> ids;
    List<Uint8List> idsFor() => ids;
    await t.runAsync(() async {
      Future<Uint8List> card(Color c) async {
        final r = ui.PictureRecorder();
        Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 320, 200), Paint()..color = c);
        final i = await r.endRecording().toImage(320, 200);
        return (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      }

      ids = [await card(Colors.teal), await card(Colors.orange)];
    });
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, const SessionState(Stage.pending, me: {'partner': {'full_name': 'سالم علي', 'phone': '+967771234567', 'status': 'pending'}, 'documents': 0}))),
        localeProvider.overrideWith((_) => 'ar'),
        darkProvider.overrideWith((_) => false),
      ],
      child: MaterialApp(
        theme: fyTheme(false),
        home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () async => result = await openOnlineAgreement(c, idPictures: idsFor()), child: const Text('open'))))),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // his registered name is already there; the fixed terms are shown
    expect(find.text('سالم علي'), findsOneWidget);
    expect(find.text('70 \$'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('online-next')));
    await t.pump();
    expect(find.byKey(const ValueKey('signature-pad')), findsNothing, reason: 'no bank yet');
    await t.enterText(find.byKey(const ValueKey('online-bank')), 'بنك الكريمي');
    await t.enterText(find.byKey(const ValueKey('online-account')), '300 123 4567');
    await t.ensureVisible(find.byKey(const ValueKey('online-holder')));
    await t.enterText(find.byKey(const ValueKey('online-holder')), 'سالم علي حسن');
    await t.ensureVisible(find.byKey(const ValueKey('online-next')));
    await t.tap(find.byKey(const ValueKey('online-next')));
    await t.pump();
    expect(find.byKey(const ValueKey('online-id-pic-1')), findsNothing, reason: 'document type and number are asked first');
    await t.ensureVisible(find.byKey(const ValueKey('online-id-type')));
    await t.tap(find.byKey(const ValueKey('online-id-type')));
    await t.pumpAndSettle();
    await t.tap(find.text('بطاقة شخصية').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('online-id-no')), 'A0 1234567');
    await t.ensureVisible(find.byKey(const ValueKey('online-next')));
    await t.tap(find.byKey(const ValueKey('online-next')));
    await t.pumpAndSettle();
    // step 2: the identity pictures
    expect(find.byKey(const ValueKey('online-id-pic-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('online-id-pic-2')), findsOneWidget, reason: 'a card has two sides');
    expect(find.text('الوجه الأمامي'), findsNothing, reason: 'both pictures are already there');
    await t.tap(find.byKey(const ValueKey('online-to-sign')));
    await t.pumpAndSettle();
    final pad = find.byKey(const ValueKey('signature-pad'));
    expect(pad, findsOneWidget);
    // nothing is sent without a signature
    await t.tap(find.byKey(const ValueKey('online-send')));
    await t.pump();
    expect(api.calls, isEmpty);
    final o = t.getTopLeft(pad);
    final g = await t.startGesture(o + const Offset(40, 60));
    for (var i = 1; i <= 12; i++) {
      await g.moveBy(Offset(14, i.isEven ? 16 : -16));
    }
    await g.up();
    await t.pump();
    await t.tap(find.byKey(const ValueKey('sign-enhance')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('sign-undo')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('sign-redo')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('online-send')));
      for (var i = 0; i < 200 && result == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    // identity (3), then the two signed pages (2, 1)
    expect(api.calls, ['/partners/me/agreement-online', '/partners/me/documents#3', '/partners/me/documents#2', '/partners/me/documents#1']);
    expect(api.terms, {'full_name': 'سالم علي', 'bank_name': 'بنك الكريمي', 'account_no': '3001234567', 'id_type': 'بطاقة شخصية', 'id_number': 'A01234567', 'holder_name': 'سالم علي حسن'});
    expect(api.page2!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'the second page too');
    expect(api.identity!.sublist(0, 3), [0xFF, 0xD8, 0xFF], reason: 'two pictures joined into one JPEG');
    expect(api.picture!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'a PNG the server accepts');
    expect(result, true);
  });

  // Owner 24-12b: the number of pictures follows the document's faces.
  testWidgets('a passport asks for one picture, a card for its front and its back', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await _cairo();
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    expect(idSides('جواز سفر'), 1);
    // Owner 24-12c: two more documents, one sheet each.
    expect(idSides('ضمانة تجارية'), 1);
    expect(idSides('رقم جلوس ثالث ثانوي'), 1);
    expect(idTypes.map((t) => t.$1), containsAll(['رخصة قيادة', 'ضمانة تجارية', 'إقامة', 'رقم جلوس ثالث ثانوي']));
    for (final other in ['بطاقة شخصية', 'رخصة قيادة', 'إقامة']) {
      expect(idSides(other), 2);
    }
    final api = _FakeApi();
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, const SessionState(Stage.pending, me: {'partner': {'full_name': 'سالم علي', 'phone': '+967771234567', 'status': 'pending'}, 'documents': 0}))),
        localeProvider.overrideWith((_) => 'ar'),
        darkProvider.overrideWith((_) => false),
      ],
      child: MaterialApp(theme: fyTheme(false), home: const OnlineAgreementScreen()),
    ));
    await t.pumpAndSettle();
    Future<void> fill(String type) async {
      await t.enterText(find.byKey(const ValueKey('online-bank')), 'بنك الكريمي');
      await t.enterText(find.byKey(const ValueKey('online-account')), '3001234567');
      await t.ensureVisible(find.byKey(const ValueKey('online-id-type')));
      await t.tap(find.byKey(const ValueKey('online-id-type')));
      await t.pumpAndSettle();
      await t.tap(find.text(type).last);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('online-id-no')), 'A01234567');
      await t.ensureVisible(find.byKey(const ValueKey('online-next')));
      await t.tap(find.byKey(const ValueKey('online-next')));
      await t.pumpAndSettle();
    }

    await fill('جواز سفر');
    expect(find.byKey(const ValueKey('online-id-pic-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('online-id-pic-2')), findsNothing, reason: 'a passport has one face');
    expect(find.text('صفحة بيانات الجواز'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('online-to-sign')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('signature-pad')), findsNothing, reason: 'no picture, no signature step');
    expect(find.text('ارفع صورة الهوية أولاً'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await fill('بطاقة شخصية');
    expect(find.byKey(const ValueKey('online-id-pic-2')), findsOneWidget);
    expect(find.text('الوجه الأمامي'), findsOneWidget);
    expect(find.text('الوجه الخلفي'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('online-to-sign')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('signature-pad')), findsNothing);
    expect(find.text('ارفع صورة الوجه الأمامي وصورة الوجه الخلفي'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('the paper agreement asks for the identity document first', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.init();
    await _cairo();
    t.view.physicalSize = const Size(390, 1500);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _FakeApi();
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiProvider.overrideWith((ref) => api),
        sessionProvider.overrideWith((ref) => Session.fixed(ref, const SessionState(Stage.pending, me: {'partner': {'full_name': 'سالم علي', 'phone': '+967771234567', 'status': 'pending'}, 'documents': 0}))),
        localeProvider.overrideWith((_) => 'ar'),
        darkProvider.overrideWith((_) => false),
      ],
      child: MaterialApp(theme: fyTheme(false), home: AgreementUploadScreen(onDone: () async {})),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('identity-type')), findsOneWidget);
    expect(find.byKey(const ValueKey('identity-1')), findsNothing, reason: 'the type is chosen first');
    // an agreement page before the identity: refused, with the reason
    await t.tap(find.byKey(const ValueKey('agreement-1')));
    await t.pumpAndSettle();
    expect(find.text('ارفع صورة الهوية أولاً ثم صور الاتفاقية'), findsOneWidget);
    expect(find.text('التقاط صورة'), findsNothing, reason: 'the camera sheet did not open');
    Future<void> choose(String type) async {
      await t.tap(find.byKey(const ValueKey('identity-type')));
      await t.pumpAndSettle();
      await t.tap(find.text(type).last);
      await t.pumpAndSettle();
    }

    await choose('جواز سفر');
    expect(find.byKey(const ValueKey('identity-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('identity-2')), findsNothing);
    await choose('بطاقة شخصية');
    expect(find.byKey(const ValueKey('identity-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('identity-2')), findsOneWidget);
    expect(find.text('الوجه الأمامي'), findsOneWidget);
    expect(find.text('الوجه الخلفي'), findsOneWidget);
    expect(api.calls.where((c) => c.contains('#')), isEmpty, reason: 'nothing is sent without its pictures');
  });

  test('steps: draw, back, forward, tidy, clear', () {
    final c = SignatureController();
    expect(c.isEmpty, true);
    c.start(const Offset(10, 10));
    for (var i = 1; i < 30; i++) {
      c.extend(Offset(10 + i * 4.0, 10 + (i.isEven ? 6 : 0)));
    }
    c.end();
    c.start(const Offset(20, 40));
    c.extend(const Offset(90, 44));
    c.end();
    expect(c.ink.strokes.length, 2);
    c.undo();
    expect(c.ink.strokes.length, 1);
    c.redo();
    expect(c.ink.strokes.length, 2);
    expect(c.canEnhance, true);
    final raw = c.ink.strokes.first;
    c.enhance();
    final tidy = c.ink.strokes.first;
    expect(c.ink.smooth, true);
    expect(c.canEnhance, false);
    expect(tidy.first, raw.first);
    expect(tidy.last, raw.last);
    // the tremble (6 px zig-zag) is flattened
    double swing(List<Offset> s) => s.map((p) => p.dy).reduce((a, b) => a > b ? a : b) - s.map((p) => p.dy).reduce((a, b) => a < b ? a : b);
    expect(swing(tidy) < swing(raw), true);
    c.undo();
    expect(c.ink.smooth, false);
    c.redo();
    c.clear();
    expect(c.isEmpty, true);
    c.undo();
    expect(c.ink.strokes.length, 2);
  });

  testWidgets('both contract pages are filled in their own font and the second is signed', (t) async {
    await _cairo();
    final out = Platform.environment['AGREEMENT_OUT'];
    await t.runAsync(() async {
      final c = SignatureController();
      c.start(const Offset(30, 70));
      for (var i = 1; i < 60; i++) {
        c.extend(Offset(30 + i * 4.0, 70 - 35 * (i % 12 < 6 ? (i % 6) / 6 : 1 - (i % 6) / 6)));
      }
      c.end();
      c.start(const Offset(60, 95));
      c.extend(const Offset(250, 88));
      c.end();
      c.enhance();
      for (final index in [0, 1]) {
        final codec = await ui.instantiateImageCodec(File('assets/images/agreement_p${index + 1}.png').readAsBytesSync());
        final page = (await codec.getNextFrame()).image;
        final png = await composeAgreement(
          page: page,
          ink: c.ink,
          padSize: const Size(300, 300 / signatureAspect),
          index: index,
          d: const AgreementData(
              number: 'ON-4F2A91C7', date: '18/12/2026', name: 'عبد الرحمن محمد القرشي', phone: '+967771234567', bank: 'بنك الكريمي للتمويل الأصغر', account: '3001234567',
              idType: 'بطاقة شخصية', idNumber: '01010203040', holder: 'عبد الرحمن محمد القرشي', companyRep: 'محمد أحمد صالح', rateMobile: '10', rateDesktop: '20'),
        );
        if (out != null) File('$out-${index + 1}.png').writeAsBytesSync(png);
        final back = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
        expect(back.width, page.width);
        expect(back.height, page.height);
        final a = (await page.toByteData())!, b = (await back.toByteData())!;
        var changed = 0;
        for (var i = 0; i < a.lengthInBytes; i += 4) {
          // a real change, not a rounding of one shade
          if ((a.getUint8(i) - b.getUint8(i)).abs() > 40 || (a.getUint8(i + 1) - b.getUint8(i + 1)).abs() > 40 || (a.getUint8(i + 2) - b.getUint8(i + 2)).abs() > 40) changed++;
        }
        final share = changed / (a.lengthInBytes / 4);
        expect(share > .0005, true, reason: 'values were written on page ${index + 1}');
        expect(share < .04, true, reason: 'only the blanks changed on page ${index + 1}: $share');
      }
    });
  });
}
