// Sara as a friend in the Personal section (owner 25-12b): everyday Arabic,
// the calendar of the user's days, what she notices in his own figures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/personal/services/smart_insights/sara_calendar.dart';
import 'package:fyona_flutter/features/personal/services/smart_insights/sara_daily_planner.dart';
import 'package:fyona_flutter/features/personal/services/smart_insights/sara_habits.dart';
import 'package:fyona_flutter/features/personal/services/smart_insights/sara_insight_engine.dart';
import 'package:fyona_flutter/features/personal/services/smart_insights/sara_voice.dart';

final _table = jsonDecode(File('assets/l10n/app_ar.arb').readAsStringSync()) as Map<String, dynamic>;
String _tr(String key, [Map<String, dynamic>? p]) {
  var s = '${_table[key]}';
  p?.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

String _money(double a, String c) => '${a.toStringAsFixed(a % 1 == 0 ? 0 : 1)} $c';
var _seq = 0;
InsightTx _tx(double amount, DateTime at, {String cat = 'أكل', String? note}) =>
    InsightTx(id: 't${_seq++}', type: 'expense', amount: amount, category: cat, date: at, createdAt: at, note: note);

List<SaraSlot> _plan(SaraInsightInput input, {String uid = 'u1', String lang = 'ar', String name = ''}) => SaraDailyPlanner.plan(
      input: input, now: input.now, minutesOfDay: 20 * 60, lastFiredDay: null, cooldown: const {}, tr: _tr, money: _money,
      voice: SaraVoice(lang: lang, uid: uid, name: name),
    );

void main() {
  test('the Hijri calendar and the feasts fall on their days', () {
    expect('${SaraCalendar.hijri(DateTime(2026, 12, 25))}', '16 رجب 1448');
    expect('${SaraCalendar.hijri(DateTime(2027, 2, 8))}', '1 رمضان 1448');
    expect('${SaraCalendar.hijri(DateTime(2027, 5, 16))}', '10 ذو الحجة 1448');
    expect(SaraCalendar.hijri(DateTime(2026, 6, 15)), isNull);
    expect(SaraCalendar.occasion(DateTime(2027, 2, 8))!.key, 'ramadanStart');
    expect(SaraCalendar.occasion(DateTime(2027, 3, 9))!.key, 'eidFitr');
    expect(SaraCalendar.occasion(DateTime(2027, 5, 16))!.key, 'eidAdha');
    expect(SaraCalendar.occasion(DateTime(2026, 12, 30))!.key, 'yearEnd');
    expect(SaraCalendar.occasion(DateTime(2026, 7, 10), southern: true)?.key, isNot('summer'));
    expect(SaraCalendar.ordinary(DateTime(2027, 1, 15)), 'friday');
    expect(SaraCalendar.ordinary(DateTime(2027, 1, 30)), 'monthEnd');
  });

  test('every topic has its words in both languages, plain and short', () {
    final topics = <String>{};
    for (var d = DateTime(2026, 6, 17); d.isBefore(DateTime(2043)); d = DateTime(d.year, d.month, d.day + 1)) {
      for (final s in [false, true]) {
        topics.add(SaraCalendar.occasion(d, southern: s)?.key ?? SaraCalendar.ordinary(d));
      }
      topics.add(SaraCalendar.ordinary(d));
    }
    topics.addAll(['twice', 'peakDay', 'small', 'unnamed', 'share', 'monthUp', 'monthDown', 'runway', 'quiet']);
    expect(kSaraNew.keys.toSet(), topics);
    expect(kSaraNewEn.keys.toSet(), topics);
    for (final e in [...kSaraNew.entries, ...kSaraNewEn.entries]) {
      for (final t in e.value) {
        expect(t.$1.length, lessThanOrEqualTo(32), reason: t.$1);
        expect(t.$2.length, lessThanOrEqualTo(150), reason: t.$2);
      }
    }
    // A spoken line fills exactly what the text it replaces was given.
    final holes = RegExp(r'\{(\w+)\}');
    for (final e in kSaraSpoken.entries) {
      final known = {for (final m in holes.allMatches('${_table[e.key]}')) m.group(1)};
      expect(_table[e.key], isNotNull, reason: e.key);
      for (final line in e.value) {
        expect(known.containsAll({for (final m in holes.allMatches(line)) m.group(1)}), isTrue, reason: line);
      }
    }
  });

  test('she notices the user\'s own habits, and stays quiet without data', () {
    final now = DateTime(2027, 1, 13, 20); // a Wednesday
    List<String> kinds(List<InsightTx> txs, {double? cash}) => [
          for (final h in SaraHabits.of(SaraInsightInput(now: now, baseCurrency: 'SAR', transactions: txs, liquidBalance: cash))) h.kind
        ];
    expect(kinds([]), isEmpty);
    expect(kinds([_tx(40, now.subtract(const Duration(minutes: 9))), _tx(40, now.subtract(const Duration(minutes: 5)))]), contains('twice'));
    expect(kinds([_tx(40, now.subtract(const Duration(hours: 9))), _tx(40, now.subtract(const Duration(minutes: 5)))]), isNot(contains('twice')));
    final daily = [for (var i = 1; i <= 56; i++) _tx((now.subtract(Duration(days: i))).weekday == 3 ? 200 : 40, now.subtract(Duration(days: i)))];
    expect(kinds(daily), contains('peakDay'));
    expect(kinds([for (var i = 0; i < 12; i++) _tx(10, now.subtract(Duration(days: i)), cat: 'قهوة'), _tx(700, now.subtract(const Duration(days: 3)), cat: 'إيجار')]), contains('small'));
    expect(kinds([for (var i = 0; i < 6; i++) _tx(100, now.subtract(Duration(days: i)), cat: 'أخرى')]), contains('unnamed'));
    expect(kinds(daily, cash: 900), contains('runway'));
    expect(kinds([for (var i = 6; i < 40; i++) _tx(20, now.subtract(Duration(days: i)))]), contains('quiet'));
  });

  test('a week planned ahead: one a day, never the same words twice, urgent money first', () {
    final now = DateTime(2027, 1, 12, 9);
    final input = SaraInsightInput(now: now, baseCurrency: 'SAR', transactions: [for (var i = 1; i <= 50; i++) _tx(60, now.subtract(Duration(days: i)))]);
    final slots = _plan(input);
    expect(slots.map((s) => s.dayKey).toSet(), hasLength(slots.length));
    expect(slots.map((s) => s.notice.body).toSet(), hasLength(slots.length));
    expect([for (final s in slots) s.notice.body], [for (final s in _plan(input)) s.notice.body], reason: 'the same day keeps its words');
    // On Eid itself a late debt still comes first.
    final eid = DateTime(2027, 3, 9, 9);
    final late = SaraInsightInput(now: eid, baseCurrency: 'SAR', obligations: [
      InsightObligation(id: 'd', kind: 'debt', name: 'يحيى', amountBase: 50, amountNative: 50, currency: 'SAR', due: DateTime(2027, 3, 7)),
    ]);
    expect(_plan(late).first.notice.kind, 'debt');
    final plain = SaraInsightInput(now: eid, baseCurrency: 'SAR');
    expect(_plan(plain).first.notice.kind, 'eidFitr');
    expect(_plan(plain).where((s) => s.notice.kind == 'eidFitr'), hasLength(1));
  });

  test('different people read different notices, and no text is left with a hole', () {
    final seen = <String>{};
    for (var u = 0; u < 16; u++) {
      final cats = ['أكل', 'مواصلات', 'قهوة', 'أخرى', 'ملابس', 'فواتير'];
      for (var w = 0; w < 12; w++) {
        final now = DateTime(2027, 1, 1 + w * 28 + u % 7, 9);
        final input = SaraInsightInput(
          now: now, baseCurrency: u.isEven ? 'SAR' : 'YER', liquidBalance: 400.0 + u * 37 + w * 11,
          transactions: [for (var i = u % 5; i < 60; i += 1 + u % 3) _tx(12.0 + (i * 7 + u * 13 + w * 5) % 90, now.subtract(Duration(days: i, hours: i % 5)), cat: cats[(i + u) % cats.length])],
          goals: [if (u % 3 == 0) InsightGoal(id: 'g', name: 'سيارة $u', currency: 'SAR', remainingBase: 9000, remainingNative: 9000, targetNative: 9999)],
        );
        for (final s in _plan(input, uid: 'user-$u', name: u % 2 == 0 ? 'سالم' : '')) {
          expect(s.notice.body, isNot(contains('{')), reason: s.notice.body);
          expect(s.notice.title, startsWith('سارة · '));
          seen.add('${s.notice.title}|${s.notice.body}');
        }
      }
    }
    expect(seen.length, greaterThan(16 * 25));
  });
}
