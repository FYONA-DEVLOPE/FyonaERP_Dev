import 'sara_daily_planner.dart';
import 'sara_insight_engine.dart';
import 'sara_notice_composer.dart';
import 'sara_voice.dart';

// ─────────────────────────────────────────────────────────────
// SaraUrgent — what cannot wait for the user's daily time (owner 25-12c:
// «تنبيه اضطراري أو مهم جدًا في أي وقت… ولا تكون مزعجة»).
//
//  - scheduled: the morning a payment falls due, when the money does not
//    cover it or the user set no reminder for it — at most one a day and
//    two in a planned week, never when the daily message is about to say it;
//  - at once, right after what the user wrote: an expense that eats a bill's
//    money, a budget that is about to end, a salary that just arrived.
//
// At once ones share the scheduler's cap of two a day. No model, no network.
// ─────────────────────────────────────────────────────────────
abstract final class SaraUrgent {
  static const int hour = 10;
  static const int maxInWeek = 2;

  static DateTime _d(DateTime d) => DateTime(d.year, d.month, d.day);

  static List<SaraSlot> plan({
    required SaraInsightInput input,
    required DateTime now,
    required int minutesOfDay,
    required SaraVoice voice,
    required SaraMoney money,
    int days = SaraDailyPlanner.daysAhead,
  }) {
    // The daily message of a morning person already opens with the bills.
    if (minutesOfDay >= (hour - 3) * 60 && minutesOfDay <= (hour + 2) * 60) return const [];
    final out = <SaraSlot>[];
    for (var i = 0; i < days && out.length < maxInWeek; i++) {
      final at = DateTime(now.year, now.month, now.day + i, hour);
      if (!at.isAfter(now.add(const Duration(minutes: 1)))) continue;
      final due = [
        for (final o in input.obligations)
          if (o.isOutflow && o.amountBase > 0 && _d(o.due) == _d(at)) o
      ]..sort((a, b) => b.amountBase.compareTo(a.amountBase));
      if (due.isEmpty) continue;
      final liquid = input.liquidBalance;
      final total = due.fold<double>(0, (s, o) => s + o.amountBase);
      final short = liquid == null ? 0.0 : total - liquid;
      final o = due.first;
      final SaraNotice? n;
      if (short > 1 && short > total * .02) {
        n = voice.urgent('dueTodayShort', at, route: _route(o), cooldownKey: 'now:${o.kind}:${o.id}:${SaraDailyPlanner.dayKey(at)}', params: {
          'name': o.name, 'amount': money(o.amountNative, o.currency), 'short': money(short.ceilToDouble(), input.baseCurrency),
        });
      } else {
        final quiet = due.where((x) => x.kind == 'debt' && !x.reminded).firstOrNull;
        n = quiet == null
            ? null
            : voice.urgent('dueToday', at, route: _route(quiet), cooldownKey: 'now:${quiet.kind}:${quiet.id}:${SaraDailyPlanner.dayKey(at)}', params: {
                'name': quiet.name, 'amount': money(quiet.amountNative, quiet.currency),
              });
      }
      if (n != null) out.add(SaraSlot(fireAt: at, dayKey: SaraDailyPlanner.dayKey(at), notice: n));
    }
    return out;
  }

  static String _route(InsightObligation o) => o.kind == 'recurring' ? SaraRoutes.recurring(o.id) : SaraRoutes.debt(o.id);

  /// What an entry just written calls for, the most important first; null
  /// when it can wait for the daily message.
  static SaraNotice? now({
    required SaraInsightInput input,
    required SaraAnalysis analysis,
    required InsightTx tx,
    required bool riskIsNew,
    required List<BudgetAlert> newlyNear,
    required SaraVoice voice,
    required SaraMoney money,
  }) {
    final cur = input.baseCurrency;
    String own(InsightTx t) => t.originalAmount != null && t.originalCurrency != null
        ? money(t.originalAmount!, t.originalCurrency!)
        : money(t.amount, cur);
    if (tx.isSpending) {
      final risk = analysis.billRisk;
      if (risk != null && riskIsNew) {
        final o = risk.obligation;
        final n = _d(o.due).difference(_d(input.now)).inHours ~/ 24;
        return voice.urgent('spentBeforeBill', input.now, route: _route(o),
            cooldownKey: 'bill:${o.kind}:${o.id}:${SaraDailyPlanner.dayKey(o.due)}', params: {
          'amount': own(tx), 'name': o.name, 'short': money(risk.shortBy.ceilToDouble(), cur), 'when': voice.when(n),
        });
      }
      final b = newlyNear.where((a) => a.category == null).firstOrNull;
      final left = b == null ? 0.0 : b.budget.total - b.budget.spent;
      if (b != null && left > 0) {
        return voice.urgent('budgetNear', input.now, route: SaraRoutes.budget(b.budget.id), cooldownKey: b.key, params: {
          'budget': b.budget.name, 'left': money(left, b.budget.currency), 'pct': (b.usage * 100).round(),
        });
      }
      return null;
    }
    // A real income (a salary, not a small refund): his share first.
    final month = analysis.avgDailyIncome * 30;
    if (tx.isIncome && tx.amount >= month * .4 && tx.amount >= analysis.avgDailyExpense * 5) {
      final save = analysis.paydaySave > 0 ? analysis.paydaySave : tx.amount * .1;
      if (save < 1 || save > tx.amount * .5) return null;
      return voice.urgent('moneyIn', input.now, route: SaraRoutes.goals, cooldownKey: 'payday:${SaraDailyPlanner.dayKey(input.now)}', params: {
        'amount': own(tx), 'save': money(save.floorToDouble(), cur),
      });
    }
    return null;
  }
}

/// (title, body), as a friend says it.
const kSaraUrgent = <String, List<(String, String)>>{
  'dueToday': [
    ('اليوم موعد السداد', 'اليوم موعد «{name}»، وعليك له {amount}. سدّده الصبح وارتاح باقي يومك.'),
    ('لا يفوتك اليوم', '{amount} لـ«{name}» موعدها اليوم. لو سددت خلاص، علّمها عندي عشان ما أذكّرك.'),
    ('وعدك اليوم', 'وعدت «{name}» بـ{amount} اليوم. ولو ما تقدر عليها كلها، ادفع جزء وكلّمه.'),
    ('حق الناس', '«{name}» ينتظر {amount} اليوم. كلمة طيبة وسداد بوقته يكبّرونك في عينه.'),
  ],
  'dueTodayShort': [
    ('مهم: موعد اليوم', 'اليوم موعد «{name}» ({amount})، وناقصك {short}. كلّمه من الحين أحسن من آخر اليوم.'),
    ('انتبه اليوم', '{amount} لـ«{name}» مستحقة اليوم، واللي عندك ينقص {short}. لا تصرف على شي ثاني لين تنحل.'),
    ('خلّنا ندبّرها', 'باقي لك {short} عشان تغطي «{name}» اليوم. شوف لو أحد عليه لك فلوس، أو اطلب مهلة يومين.'),
    ('موعد ورصيد ناقص', '«{name}» اليوم بـ{amount}، والناقص {short}. حوّل من حساب ثاني لو تقدر.'),
  ],
  'spentBeforeBill': [
    ('لحظة قبل ما تكمّل', 'بعد {amount} هذي، «{name}» {when} صار ناقصها {short}. نوقف المصاريف الثانية لين تسددها؟'),
    ('انتبه للي جاي', 'صرفت {amount}، بس «{name}» موعدها {when} والناقص لها {short}. اللي يقدر ينتظر خلّه ينتظر.'),
    ('حسبتها لك', 'هالمصروف قرّب من فلوس «{name}». موعدها {when} ويبي لك {short}. خفّف يومين وتنحل.'),
    ('نصيحة صديقة', 'لا تفتح باب مصروف جديد: «{name}» {when} وناقصك {short} عشانها.'),
  ],
  'budgetNear': [
    ('قرّبت تخلص', 'راح {pct}% من «{budget}» وباقي {left} بس. خلّها للضروري.'),
    ('شوي شوي', 'باقي في «{budget}» {left}. لو تمشي بهدوء تكفيك، ولو كمّلت كذا تخلص بدري.'),
    ('قبل ما تزيد', '«{budget}» وصلت {pct}%. من الحين اسأل نفسك قبل كل شراء: أحتاجه اليوم؟'),
    ('خبر سريع', 'ما بقي لك في «{budget}» إلا {left}. أنا معك، نقفلها بدون زيادة.'),
  ],
  'moneyIn': [
    ('الله يبارك لك', 'نزل لك {amount}. قبل لا تطير، حط {save} على جنب، وباقيها لك.'),
    ('أول شي أنت', 'دخل عليك {amount} 👏 خذ نصيبك أول: {save} لأهدافك، وبعدها اصرف مرتاح.'),
    ('الخير وصل', '{amount} وصلت. اللي يوفّر أول يوم ما يتعب آخر الشهر، وش رأيك بـ{save}؟'),
    ('وقتها الحين', 'أحسن وقت توفّر فيه هو الحين. من {amount} حوّل {save} لهدفك.'),
  ],
};

const kSaraUrgentEn = <String, List<(String, String)>>{
  'dueToday': [
    ('Due today', 'You owe “{name}” {amount} and it is due today. Pay it this morning and relax.'),
    ('Don’t miss it', '{amount} to “{name}” is due today. Already paid? Mark it so I stop reminding you.'),
  ],
  'dueTodayShort': [
    ('Important: due today', '“{name}” ({amount}) is due today and you are {short} short. Better to call now than tonight.'),
    ('Heads-up for today', '{amount} for “{name}” is due today, {short} is missing. Hold other spending until it is settled.'),
  ],
  'spentBeforeBill': [
    ('One moment', 'After this {amount}, “{name}” {when} is {short} short. Pause other spending until it is paid?'),
    ('Look ahead', 'You spent {amount}, but “{name}” is due {when} and needs {short} more. Let the rest wait.'),
  ],
  'budgetNear': [
    ('Almost used up', '{pct}% of “{budget}” is gone and only {left} is left. Keep it for what you need.'),
    ('Easy does it', '{left} is left in “{budget}”. Take it slowly and it will last.'),
  ],
  'moneyIn': [
    ('Good news', '{amount} just came in. Put {save} aside first, the rest is yours.'),
    ('You come first', '{amount} arrived. Save {save} for your goals now, then spend with ease.'),
  ],
};
