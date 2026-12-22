// Owner 22-12b: «رسالة التنبيه غير مرتبة نهائياً». The refusal «the account
// is on three devices» ran the Arabic sentence and the devices' Latin names
// into one tangled paragraph. It is now a short sentence, then one device a
// line — each name whole, on its own row.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/auth/auth2/auth2_models.dart';
import 'package:fyona_flutter/features/auth/auth2/auth2_strings.dart';
import 'package:fyona_flutter/features/auth/auth2/widgets/auth2_widgets.dart';

// Exactly what the server answers (backend/app/api/v1/auth2.py `_device_limit`).
const _names = ['S22 Ultra - AL-Qershi', 'DESKTOP-0S358GE', 'DESKTOP-USPRN2R'];
final _body = {
  'detail': {
    'code': 'device_limit',
    'limit': 3,
    'devices': _names,
    'message_ar': 'وصلت للحد الأقصى من الأجهزة. الأجهزة المسجّلة الآن (3 من 3): «S22 Ultra - AL-Qershi»، «DESKTOP-0S358GE»، «DESKTOP-USPRN2R»',
    'message_en': 'Device limit reached. Signed in now (3 of 3): “S22 Ultra - AL-Qershi”, “DESKTOP-0S358GE”, “DESKTOP-USPRN2R”',
  },
};

void main() {
  test('the message is a sentence, then one device a line', () {
    final e = Auth2Exception.fromBody(_body, 409);
    expect(e.code, 'device_limit');
    expect(e.devices, _names);
    expect(e.limit, 3);
    final ar = auth2ErrorText(e, lang: 'ar').split('\n');
    expect(ar, [
      'هذا الحساب مسجّل على 3 أجهزة بالفعل.',
      'سجّل الخروج من أحدها ثم ادخل من هنا:',
      '• S22 Ultra - AL-Qershi',
      '• DESKTOP-0S358GE',
      '• DESKTOP-USPRN2R',
    ]);
    final en = auth2ErrorText(e, lang: 'en').split('\n');
    expect(en.first, 'This account is already on 3 devices.');
    expect(en.skip(2), [for (final n in _names) '• $n']);
    // An older server (no list): its own sentence is shown as it is.
    final old = Auth2Exception.fromBody({'detail': {'code': 'device_limit', 'message_ar': 'وصلت للحد الأقصى من الأجهزة'}}, 409);
    expect(auth2ErrorText(old, lang: 'ar'), 'وصلت للحد الأقصى من الأجهزة');
  });

  for (final w in [320.0, 390.0]) {
    testWidgets('drawn tidy on a ${w.toInt()} phone: every device on its own row, its name whole', (t) async {
      t.view.physicalSize = Size(w * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final msg = auth2ErrorText(Auth2Exception.fromBody(_body, 409), lang: 'ar');
      await t.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: Padding(padding: const EdgeInsets.all(24), child: Column(children: [Auth2ErrorBox(msg)]))),
        ),
      ));
      await t.pump();
      expect(t.takeException(), isNull, reason: 'nothing overflows');
      final box = t.getRect(find.byKey(const Key('auth2_error')));
      double? last;
      for (var i = 0; i < _names.length; i++) {
        final row = find.byKey(Key('auth2_error_item_$i'));
        expect(row, findsOneWidget);
        final r = t.getRect(row);
        expect(r.left >= box.left && r.right <= box.right, isTrue);
        if (last != null) expect(r.top, greaterThan(last), reason: 'one under the other');
        last = r.bottom - 1;
        // the name is alone in its row, whole and on one line
        final name = find.descendant(of: row, matching: find.textContaining(_names[i]));
        expect(name, findsOneWidget);
        final p = t.renderObject<RenderParagraph>(name);
        expect(p.didExceedMaxLines, isFalse);
        expect(p.text.toPlainText().replaceAll(RegExp('[\u2066-\u2069]'), ''), _names[i]);
      }
      // the sentences never carry a device's name
      for (final s in ['هذا الحساب مسجّل على 3 أجهزة بالفعل.', 'سجّل الخروج من أحدها ثم ادخل من هنا:']) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.textContaining('3 من 3'), findsNothing);
      expect(find.textContaining('«'), findsNothing);
    });
  }

  testWidgets('an ordinary error is still one calm line', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Auth2ErrorBox('رقم الجوال أو كلمة المرور غير صحيحة'))));
    expect(find.text('رقم الجوال أو كلمة المرور غير صحيحة'), findsOneWidget);
    expect(find.byKey(const Key('auth2_error_item_0')), findsNothing);
    expect(t.takeException(), isNull);
  });
}
