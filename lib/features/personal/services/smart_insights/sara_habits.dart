import 'sara_insight_engine.dart';

// ─────────────────────────────────────────────────────────────
// SaraHabits — what a friend who sees the user's days would notice (owner
// 25-12b): the day he spends most, small buys that add up, an entry written
// twice, too much under «other», this month against the last, how long his
// money lasts. Pure and on the phone only; every number is his own.
// ─────────────────────────────────────────────────────────────

class SaraHabit {
  const SaraHabit(this.kind, this.cooldownKey, {this.amount, this.amount2, this.text = const {}, this.txId});
  final String kind, cooldownKey;

  /// Base-currency amounts, written by the caller as {amount} and {amount2}.
  final double? amount, amount2;
  final Map<String, Object> text;
  final String? txId;
}

class SaraHabits {
  SaraHabits._();

  static const _other = {'أخرى', 'اخرى', 'أخري', 'other', 'others', 'misc'};
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Everything noticed on the day of [input].now, most useful first. The
  /// planner takes the first one it has not said lately.
  static List<SaraHabit> of(SaraInsightInput input) {
    final now = _day(input.now);
    final out = <SaraHabit>[];
    final spend = [for (final t in input.transactions) if (t.isSpending && !_day(t.date).isAfter(now)) t];
    if (spend.isEmpty) return out;
    int ago(InsightTx t) => now.difference(_day(t.date)).inHours ~/ 24;

    // The same thing written twice minutes apart: a slip worth a look.
    final recent = [for (final t in spend) if (ago(t) <= 2 && t.createdAt != null) t]
      ..sort((a, b) => a.createdAt!.compareTo(b.createdAt!));
    for (var i = 1; i < recent.length; i++) {
      final a = recent[i - 1], b = recent[i];
      if (a.category == b.category &&
          a.amount == b.amount &&
          (a.note ?? '').trim() == (b.note ?? '').trim() &&
          _day(a.date) == _day(b.date) &&
          b.createdAt!.difference(a.createdAt!).inMinutes <= 10) {
        out.add(SaraHabit('twice', 'hab:twice:${b.id}', amount: b.amount, text: {'category': b.category}, txId: b.id));
        break;
      }
    }

    final month = [for (final t in spend) if (ago(t) < 30) t];
    final total = month.fold<double>(0, (s, t) => s + t.amount);
    final oldest = spend.map(ago).reduce((a, b) => a > b ? a : b);

    // Which day of the week takes the most (told on that same day).
    if (oldest >= 27) {
      final sums = List<double>.filled(8, 0);
      final weeks = List.generate(8, (_) => <int>{});
      for (final t in spend) {
        final a = ago(t);
        if (a >= 1 && a <= 56) {
          sums[t.date.weekday] += t.amount;
          weeks[t.date.weekday].add(a ~/ 7);
        }
      }
      final w = input.now.weekday;
      final n = ((oldest < 56 ? oldest : 56) / 7).clamp(4, 8);
      final others = [for (var d = 1; d <= 7; d++) if (d != w) sums[d]].fold<double>(0, (s, x) => s + x) / 6;
      if (weeks[w].length >= 3 && others > 0 && sums[w] >= others * 1.6) {
        out.add(SaraHabit('peakDay', 'hab:peakDay:$w', amount: sums[w] / n, text: {'weekday': w}));
      }
    }

    // Small buys of one kind that add up to something.
    if (total > 0) {
      final by = <String, List<InsightTx>>{};
      for (final t in month) {
        (by[t.category] ??= []).add(t);
      }
      for (final e in (by.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length))).take(3)) {
        final sum = e.value.fold<double>(0, (s, t) => s + t.amount);
        if (e.value.length >= 8 && sum / e.value.length <= total * .03 && sum >= total * .08) {
          out.add(SaraHabit('small', 'hab:small:${e.key}', amount: sum, text: {'category': e.key, 'n': e.value.length}));
          break;
        }
      }
      // Too much without a name.
      final unnamed = [for (final t in month) if (_other.contains(t.category.trim().toLowerCase())) t];
      final un = unnamed.fold<double>(0, (s, t) => s + t.amount);
      if (unnamed.length >= 4 && un >= total * .25) {
        out.add(SaraHabit('unnamed', 'hab:unnamed', amount: un, text: {'pct': (un / total * 100).round()}));
      }
      // Where most of it goes.
      if (month.length >= 10 && input.now.day >= 8) {
        final top = by.entries.map((e) => (e.key, e.value.fold<double>(0, (s, t) => s + t.amount))).reduce((a, b) => a.$2 >= b.$2 ? a : b);
        if (top.$2 >= total * .35 && !_other.contains(top.$1.trim().toLowerCase())) {
          out.add(SaraHabit('share', 'hab:share:${top.$1}', amount: top.$2, text: {'category': top.$1, 'pct': (top.$2 / total * 100).round()}));
        }
      }
    }

    // This month until today against the same days of the last one.
    final d = input.now.day;
    if (d >= 8 && oldest >= 45) {
      final prev = DateTime(input.now.year, input.now.month - 1);
      double upTo(DateTime m) => spend.where((t) => t.date.year == m.year && t.date.month == m.month && t.date.day <= d).fold(0, (s, t) => s + t.amount);
      final a = upTo(input.now), b = upTo(prev);
      if (a > 0 && b > 0) {
        final diff = (a - b) / b;
        if (diff.abs() >= .15 && diff.abs() <= 4) {
          out.add(SaraHabit(diff > 0 ? 'monthUp' : 'monthDown', 'hab:month', amount: (a - b).abs(), text: {'pct': (diff.abs() * 100).round()}));
        }
      }
    }

    // How long the money at hand lasts at his own pace.
    final cash = input.liquidBalance;
    if (cash != null && cash > 0 && oldest >= 21 && month.length >= 8) {
      final perDay = total / 30;
      final days = perDay > 0 ? (cash / perDay).floor() : 999;
      if (days >= 1 && days <= 45) out.add(SaraHabit('runway', 'hab:runway', amount: cash, amount2: perDay, text: {'n': days}));
    }

    // Used to write every few days, then went quiet.
    final last = spend.map(ago).reduce((a, b) => a < b ? a : b);
    if (last >= 4 && last <= 40 && oldest - last >= 14) {
      out.add(SaraHabit('quiet', 'hab:quiet', text: {'n': last}));
    }
    return out;
  }

  static int cooldown(String key) => switch (key.split(':')[1]) {
        'twice' => 30,
        'peakDay' => 13,
        'small' => 20,
        'unnamed' => 20,
        'share' => 16,
        'month' => 9,
        'runway' => 9,
        'quiet' => 4,
        _ => 10,
      };
}
