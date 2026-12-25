import 'sara_calendar.dart';
import 'sara_habits.dart';
import 'sara_insight_engine.dart';
import 'sara_notice_composer.dart';
import 'sara_urgent.dart';

// ─────────────────────────────────────────────────────────────
// SaraVoice — how Sara says it (owner 25-12b): simple everyday Arabic, as a
// friend talks, never the same line twice in a row. WHAT is said is decided
// by the composer from the user's own figures; here a title, a sentence and,
// at times, a small closing are put together. The choice follows the user
// and the day, so two people — or one person on two days — read different
// words, and re-planning the same day changes nothing.
//
// English keeps its own texts in the ARB files and gets short ones here for
// the new topics.
// ─────────────────────────────────────────────────────────────

class SaraVoice {
  const SaraVoice({required this.lang, required this.uid, this.name = '', this.southern = false});
  final String lang, uid;

  /// First name, used now and then.
  final String name;
  final bool southern;

  bool get ar => lang == 'ar';

  static int _hash(String s) {
    var h = 5381;
    for (final c in s.codeUnits) {
      h = ((h * 33) ^ c) & 0x3fffffff;
    }
    return h;
  }

  /// «3 يوم» → «3 أيام», «12 أيام» → «12 يوم».
  static final _counted = RegExp(r'(?<![\d.,])(\d+) (يوم|أيام|مرات|مرة)(?![\u0621-\u064A])');

  static String _fill(String text, Map<String, dynamic>? params) {
    var out = text;
    params?.forEach((k, v) => out = out.replaceAll('{$k}', '$v'));
    return out.replaceAllMapped(_counted, (m) {
      final n = int.parse(m[1]!);
      final day = m[2] == 'يوم' || m[2] == 'أيام';
      if (n == 1) return day ? 'يوم واحد' : 'مرة وحدة';
      if (n == 2) return day ? 'يومين' : 'مرتين';
      return '$n ${n <= 10 ? (day ? 'أيام' : 'مرات') : (day ? 'يوم' : 'مرة')}';
    });
  }

  /// [pool] item for this user, topic and day: the next day is the next one.
  T _pick<T>(List<T> pool, String topic, DateTime day, [int slow = 1]) {
    final n = DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 86400000;
    return pool[(_hash('$uid|$topic') + n ~/ slow) % pool.length];
  }

  /// The composer's own texts, spoken. Keys without a spoken form keep the
  /// text they had.
  SaraTr speak(DateTime day, SaraTr plain) => (key, [params]) {
        if (!ar) return plain(key, params);
        final pool = kSaraSpoken[key];
        if (pool == null) return plain(key, params);
        if (key.endsWith('Title')) return 'سارة · ${_pick(pool, key, day)}';
        var out = _fill(_pick(pool, key, day), params);
        final n = DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 86400000;
        final turn = (_hash('$uid|$key|turn') + n) % 3;
        if (turn == 0 && name.isNotEmpty && !out.startsWith('يا ')) out = 'يا $name، $out';
        final tails = kSaraTails[_tailOf[key]];
        if (turn != 0 && tails != null) out = '$out ${_pick(tails, '$key|tail', day, pool.length)}';
        return out;
      };

  /// «بعد 3 أيام», «بكرة», «اليوم».
  String when(int days) => ar
      ? (days <= 0 ? 'اليوم' : days == 1 ? 'بكرة' : days == 2 ? 'بعد يومين' : 'بعد $days أيام')
      : (days <= 0 ? 'today' : days == 1 ? 'tomorrow' : 'in $days days');

  /// What cannot wait for the daily time (owner 25-12c).
  SaraNotice urgent(String topic, DateTime day, {required String route, String? cooldownKey, Map<String, dynamic>? params}) =>
      _new(topic, day, route: route, cooldownKey: cooldownKey, params: params, book: ar ? kSaraUrgent : kSaraUrgentEn);

  SaraNotice _new(String topic, DateTime day, {required String route, String? cooldownKey, Map<String, dynamic>? params,
      Map<String, List<(String, String)>>? book}) {
    final texts = (book ?? (ar ? kSaraNew : kSaraNewEn))[topic]!;
    final t = _pick(texts, topic, day);
    var body = _fill(t.$2, params);
    if (ar && name.isNotEmpty && (_hash('$uid|$topic|turn') + day.day) % 3 == 0) body = 'يا $name، $body';
    return SaraNotice(kind: topic, title: '${ar ? 'سارة' : 'Sara'} · ${t.$1}', body: body, route: route, cooldownKey: cooldownKey);
  }

  /// The occasion or the season of the day, once each; null when there is none.
  SaraNotice? occasion(DateTime day, bool Function(String key) allowed) {
    final o = SaraCalendar.occasion(day, southern: southern);
    if (o == null || !allowed(o.id)) return null;
    return _new(o.key, day, route: _routes[o.key] ?? SaraRoutes.transactions, cooldownKey: o.id);
  }

  /// The first habit worth telling that was not told lately.
  SaraNotice? habit(SaraInsightInput input, bool Function(String key) allowed, SaraMoney money) {
    for (final h in SaraHabits.of(input)) {
      if (!allowed(h.cooldownKey)) continue;
      return _new(h.kind, input.now, route: _habitRoutes[h.kind] ?? SaraRoutes.spendingReport, cooldownKey: h.cooldownKey, params: {
        ...h.text,
        if (h.amount != null) 'amount': money(_round(h.amount!), input.baseCurrency),
        if (h.amount2 != null) 'amount2': money(_round(h.amount2!), input.baseCurrency),
      });
    }
    return null;
  }

  /// A quiet day: a word that fits the day of the week or of the month.
  SaraNotice ordinary(DateTime day) => _new(SaraCalendar.ordinary(day), day, route: SaraRoutes.transactions);

  static double _round(double x) => x >= 100 ? x.roundToDouble() : (x * 10).roundToDouble() / 10;

  static const _routes = {
    'ramadanSoon': '/personal/budget', 'eidFitrSoon': '/personal/budget', 'eidAdhaSoon': '/personal/budget', 'school': '/personal/budget',
    'yearEnd': SaraRoutes.monthReport, 'yearStart': SaraRoutes.goals, 'hijriYear': SaraRoutes.goals, 'afterEid': SaraRoutes.spendingReport,
  };
  static const _habitRoutes = {
    'twice': SaraRoutes.transactions, 'unnamed': SaraRoutes.transactions, 'quiet': SaraRoutes.quickAddExpense,
    'runway': SaraRoutes.banks, 'monthUp': SaraRoutes.monthReport, 'monthDown': SaraRoutes.monthReport,
  };
  static const _tailOf = {
    'saraNotifPlanOne': 'save', 'saraNotifPlanTwo': 'save', 'saraNotifPlanThree': 'save', 'saraNotifPaydayGoals': 'save', 'saraNotifPaydayNoGoal': 'save',
    'saraNotifGoalDue': 'save', 'saraNotifTightBody': 'calm', 'saraNotifBudgetOver': 'calm', 'saraNotifBudgetNearing': 'calm', 'saraNotifBudgetPacing': 'calm',
    'saraNotifBudgetCatOver': 'calm', 'saraNotifSpendHigh': 'calm', 'saraNotifSpendHighCat': 'calm', 'saraNotifProjShort': 'calm',
    'saraNotifSpendLow': 'cheer', 'saraNotifEncourageSaved': 'cheer', 'saraNotifEncourageStreak': 'cheer', 'saraNotifNoSpendBody': 'cheer', 'saraNotifProjGood': 'cheer',
    'saraNotifLogBody': 'log', 'saraNotifCheckInBody': 'log',
  };
}

/// Small closings, by mood.
const kSaraTails = <String, List<String>>{
  'save': [
    'القليل المستمر يغلب الكثير المقطوع.', 'ولو بنصه، المهم ما توقف.', 'بكرة بتشكر نفسك.', 'حوّله الحين قبل ما يروح.', 'خطوة صغيرة وتقرّبك.',
    'ابدأ به قبل المصاريف مو بعدها.', 'كل مبلغ له مكانه.', 'وإذا ظروفك ضيقة اليوم، عوّضها بكرة.', 'هدفك يستاهل.', 'أنت قريب أكثر مما تتوقع.',
  ],
  'calm': [
    'مو لازم تقطع كل شي، بس خفّف.', 'أجّل اللي يقدر ينتظر.', 'شوف وين راح أكثرها.', 'يومين هادين ويرجع الوضع زين.', 'اسأل نفسك قبل كل شراء: أحتاجه الحين؟',
    'الأساسي أول والباقي بعدين.', 'لو شي مو ضروري خلّه للشهر الجاي.', 'أنا معك خطوة بخطوة.', 'عادي تصير، المهم ننتبه من بدري.', 'خذ لك نظرة سريعة وقرّر.',
  ],
  'cheer': [
    'كمّل على كذا.', 'والله شي يفرّح.', 'استمر والباقي سهل.', 'عادة تستاهل تحافظ عليها.', 'هذا الشغل الصح.', 'كفو عليك.',
    'شفت؟ تقدر.', 'لو تحوّل جزء منها لهدف يكون أحلى.', 'يعطيك العافية.', 'خلّها قاعدة لك.',
  ],
  'log': [
    'ما تاخذ منك دقيقة.', 'اكتبها قبل ما تنساها.', 'حتى القهوة الصغيرة تنحسب.', 'كل ما كانت أرقامك كاملة صار كلامي معك أدق.', 'وأنا أرتّبها لك.',
    'أو قلها لي بالصوت وأسجّلها.', 'اليوم أسهل من بكرة.', 'حتى لو يومك كان بلا مصاريف، خلّنا نتأكد.', 'رقم واحد أحسن من ولا شي.', 'وبعدها ارتاح.',
  ],
};

/// The composer's messages in everyday words. Same figures, same meaning.
const kSaraSpoken = <String, List<String>>{
  'saraNotifPlanTitle': ['خطة اليوم', 'نصيب أهدافك اليوم', 'خطوة لهدفك', 'توفير اليوم', 'حصة اليوم'],
  'saraNotifPlanOne': [
    'لو تحط اليوم {amount} في «{goal}» تكون ماشي صح.', 'أقدر أقول لك إن {amount} لـ«{goal}» اليوم ما بتأثر على مصروفك.', '«{goal}» ينتظر منك {amount} اليوم.',
    'وضعك اليوم يسمح بـ{amount} لـ«{goal}».', 'حسبتها لك: {amount} اليوم تكفي عشان «{goal}» يجي بوقته.', 'خل {amount} تروح لـ«{goal}» قبل ما تروح في غيره.',
    'اليوم مناسب تزيد «{goal}» بـ{amount}.', 'نصيب «{goal}» من يومك: {amount}.',
  ],
  'saraNotifPlanTwo': [
    'اليوم: {a1} لـ«{g1}» و{a2} لـ«{g2}».', 'قسّمتها لك: {a1} على «{g1}»، و{a2} على «{g2}».', 'لو تقدر اليوم: «{g1}» {a1}، و«{g2}» {a2}.',
    'هدفين بضربة وحدة: {a1} لـ«{g1}» و{a2} لـ«{g2}».', '«{g1}» أهم، عطه {a1}، وخل {a2} لـ«{g2}».', 'وضعك يسمح اليوم بـ{a1} لـ«{g1}» و{a2} لـ«{g2}».',
  ],
  'saraNotifPlanThree': [
    'اليوم: {a1} لـ«{g1}»، {a2} لـ«{g2}»، و{a3} لـ«{g3}».', 'رتّبتها بالأهمية: «{g1}» {a1}، «{g2}» {a2}، «{g3}» {a3}.', 'لكل هدف نصيبه: {a1} لـ«{g1}» و{a2} لـ«{g2}» و{a3} لـ«{g3}».',
    'لو تمشي على هذا التقسيم توصل كلها: «{g1}» {a1}، «{g2}» {a2}، «{g3}» {a3}.',
  ],
  'saraNotifTightTitle': ['خلّنا نفضّي مكان', 'الوضع ضيّق شوي', 'نرتّبها سوا', 'هدّي اللعب شوي'],
  'saraNotifTightBody': [
    'مصاريفك هالأيام قريبة من دخلك. خفّف شوي ونبدأ بـ«{goal}».', 'ما بقي شي يتوفر اليوم. لو نقصنا مصروف واحد يتحرك «{goal}».', 'دخلك ومصروفك راس براس، و«{goal}» واقف ينتظر.',
    'اختر شي واحد تستغني عنه هالأسبوع، ويصير لـ«{goal}» نصيب.', 'ما أبي أضغط عليك، بس «{goal}» محتاج مساحة صغيرة من مصروفك.', 'الشهر ضيّق شوي. نأجّل اللي مو ضروري ونرجع لـ«{goal}».',
  ],
  'saraNotifBudgetTitle': ['انتبه للميزانية', 'ميزانيتك تناديك', 'وقفة مع الميزانية', 'خبر عن الميزانية', 'شوف ميزانيتك'],
  'saraNotifBudgetOver': [
    'ميزانية «{budget}» خلصت وزدت عليها {amount}.', 'عدّيت حد «{budget}» بـ{amount}.', '«{budget}» راحت وفوقها {amount}.', 'زاد الصرف على «{budget}» بـ{amount}. نهدّي شوي؟',
    'اللي حددته لـ«{budget}» انتهى، والزيادة {amount}.', 'خبر مو حلو: «{budget}» تعدّت بـ{amount}، وملحوقة.', '«{budget}» فوق الحد بـ{amount}. الباقي من الفترة نمشي على الضروري.',
  ],
  'saraNotifBudgetNearing': [
    'راح {pct}% من «{budget}»، وباقي لك {left}.', 'باقي في «{budget}» {left} بس، وزّعها على باقي الأيام.', '«{budget}» وصلت {pct}%. خل {left} الباقية للضروري.',
    'قرّبت من حد «{budget}»: صرفت {pct}% منها وباقي {left}.', 'لو تمشي بهدوء، {left} تكفيك لآخر «{budget}».', 'انتبه، ما بقي من «{budget}» إلا {left}.',
  ],
  'saraNotifBudgetPacing': [
    '«{budget}» تنصرف أسرع من الأيام: راح {pct}% منها.', 'صرفت {pct}% من «{budget}» وباقي وقت طويل.', 'على هالسرعة «{budget}» بتخلص قبل وقتها، راح منها {pct}%.',
    'هدّي شوي في «{budget}»، {pct}% منها راحت بدري.', 'لو تقسم الباقي من «{budget}» على الأيام يكفيك. صرفت للحين {pct}%.',
  ],
  'saraNotifBudgetCatOver': [
    '«{category}» في «{budget}» زاد عن حده بـ{amount}.', 'أخذ «{category}» {amount} فوق نصيبه في «{budget}».', 'اللي خصصته لـ«{category}» خلص وزاد {amount}.',
    'بند «{category}» هو اللي ضغط على «{budget}»، زيادة {amount}.', 'زدت على «{category}» بـ{amount}. عوّضها من بند ثاني أو خفّف عليه.',
  ],
  'saraNotifSpendHighTitle': ['صرفك زاد', 'أسبوع مصاريفه كثيرة', 'لاحظت شي', 'خلّنا نشوف المصاريف', 'المصروف طلع فوق'],
  'saraNotifSpendHigh': [
    'هالأسبوع صرفت {amount}، يعني أكثر من عادتك بـ{pct}%.', 'أسبوعك هذا أغلى من المعتاد بـ{pct}%، المجموع {amount}.', 'المصروف وصل {amount} هالأسبوع، زايد {pct}% عن طبعك.',
    'زاد صرفك {pct}% عن العادة: {amount} في سبعة أيام.', '{amount} في أسبوع؟ هذا فوق معدلك بـ{pct}%.',
  ],
  'saraNotifSpendHighCat': [
    'صرفت هالأسبوع {amount}، زايد {pct}% عن عادتك، وأكثرها راح على «{category}».', '«{category}» رفع مصروفك هالأسبوع: {amount}، فوق المعتاد بـ{pct}%.', 'أسبوعك أغلى بـ{pct}% والسبب الأكبر «{category}». المجموع {amount}.',
    'لو نخفّف على «{category}» يرجع أسبوعك طبيعي. للحين {amount}، زيادة {pct}%.', 'لاحظت إن «{category}» كبر هالأسبوع. مصروفك صار {amount}، أعلى بـ{pct}%.', '{amount} هالأسبوع، {pct}% فوق معدلك. ابدأ بمراجعة «{category}».',
  ],
  'saraNotifSpendLowTitle': ['أسبوع مرتب', 'خبر حلو', 'شغل نظيف', 'عجبتني'],
  'saraNotifSpendLow': [
    'صرفت هالأسبوع أقل من عادتك بـ{pct}%.', 'مصروفك نزل {pct}% هالأسبوع.', 'وفّرت على نفسك: أقل بـ{pct}% عن المعتاد.', 'أسبوع هادي، {pct}% أقل من طبعك.', 'ضبطتها هالأسبوع، نزل صرفك {pct}%.',
  ],
  'saraNotifLogTitle': ['وش صار اليوم؟', 'دقيقة وحدة', 'نكتب اليوم؟', 'باقي يومك', 'لا تنسى', 'قبل ما تنام'],
  'saraNotifLogBody': [
    'ما شفت لك شي مسجّل اليوم. صرفت شي؟', 'كيف كان يومك؟ اكتب اللي صرفته واللي دخل عليك.', 'مرّ اليوم وما كتبنا شي.', 'تذكّر آخر شي دفعته اليوم، واكتبه.', 'دخل عليك شي اليوم؟ صرفت شي؟ سجّله.',
    'خلّنا نقفل اليوم وحسابه مكتوب.', 'لو دفعت كاش اليوم، هو أكثر شي ينتسى.', 'افتح جيبك وشوف وش نقص اليوم، وسجّله.', 'يومك ناقص في الدفتر، كمّله.', 'مشوار، غداء، فاتورة؟ اكتبها كلها.',
    'اللي ما ينكتب ينتسى.', 'عطني مصاريف اليوم وأقول لك وين واقف.',
  ],
  'saraNotifLogSuffix': [
    'ولا تنسى تكتب مصاريف اليوم.', 'وباقي نسجّل مصاريف اليوم.', 'وإذا صرفت شي اليوم اكتبه.', 'وسجّل يومك إذا فاضي.', 'وما شفت لك شي مسجّل اليوم.', 'ومصاريف اليوم على بالك؟',
  ],
  'saraNotifEncourageTitle': ['فخورة فيك', 'استمر', 'كفو', 'شي حلو', 'ما شاء الله'],
  'saraNotifEncourageSaved': [
    'حطيت {amount} لأهدافك هالأسبوع.', '{amount} راحت لأهدافك في سبعة أيام.', 'أهدافك زادت {amount} هالأسبوع.', 'وفّرت {amount} هالأسبوع بدون ما تحس.', 'هالأسبوع كسبت على نفسك {amount}.',
  ],
  'saraNotifEncourageStreak': [
    '{n} يوم ورا بعض وأنت تسجّل.', 'صار لك {n} يوم ما فوّت يوم.', '{n} يوم متواصلة، دفترك صار كامل.', 'من {n} يوم وأنت مضبّط حساباتك.', 'التزام {n} يوم مو سهل.',
  ],
  'saraNotifLowBalanceTitle': ['الرصيد خلص', 'انتبه للرصيد', 'رصيدك وصل للصفر'],
  'saraNotifLowBalanceBody': [
    'رصيد «{account}» صار {amount}. انتبه قبل العملية الجاية.', '«{account}» ما بقي فيه شي، رصيده {amount}.', 'خلص اللي في «{account}»: {amount}. تحوّل له من حساب ثاني؟', 'صار «{account}» على {amount}. إذا الرقم غلط راجع آخر عملية.',
  ],
  'saraNotifBigTitle': ['مصروف كبير', 'مبلغ مو عادي', 'وقفة سريعة', 'تأكيد بس'],
  'saraNotifBigBody': [
    '{amount} على «{category}»، تقريباً {x} أضعاف عادتك. صح الرقم؟', 'كتبت {amount} على «{category}»، أكبر من المعتاد {x} مرات تقريباً. تأكد منه.', '«{category}» أخذ {amount} مرة وحدة، حول {x}× من معدلك.',
    'مبلغ {amount} على «{category}» كبير بالنسبة لك ({x}×). إذا فيه صفر زايد عدّله.', '{amount} دفعة وحدة على «{category}»! معدلك أقل بـ{x} مرات تقريباً.',
  ],
  'saraNotifWhenDays': ['بعد {n} أيام'],
  'saraNotifBillTitle': ['فاتورة قرّبت', 'جهّز الفاتورة', 'موعد قريب', 'لا تفاجئك'],
  'saraNotifBillShortDebt': [
    'دين «{name}» ({amount}) موعده {when}، ورصيدك ما يغطيه. ناقصك حول {short}.', 'عليك {amount} لـ«{name}» {when}، ويبي لك {short} زيادة تقريباً.', 'موعد «{name}» {when} بمبلغ {amount}، والناقص {short} تقريباً. كلّمه من بدري أو دبّرها.',
    'نحسبها: عليك {amount} لـ«{name}» {when}، وينقصك {short}.', 'دين «{name}» {when}، وقيمته {amount}. اللي عندك أقل منه بـ{short} تقريباً.',
  ],
  'saraNotifBillShortRecurring': [
    'فاتورة «{name}» ({amount}) {when}، ورصيدك ما يغطيها. ناقصك حول {short}.', '«{name}» {when} بـ{amount}، ويبي لك {short} زيادة.', 'جهّز {amount} لـ«{name}» {when}. الناقص تقريباً {short}.',
    'قبل ما تصرف: «{name}» {when} وقيمتها {amount}، وناقصك {short}.', 'باقي على «{name}» القليل ({when})، وينقصها {short} من أصل {amount}.',
  ],
  'saraNotifDebtTitle': ['موعد سداد', 'وعد سداد قرّب', 'دين عليك', 'حق الناس'],
  'saraNotifDebtDue': [
    'عليك {amount} لـ«{name}» وموعدها {when}.', '«{name}» له عندك {amount}، والموعد {when}.', 'جهّز {amount} لـ«{name}»، الموعد {when}.', 'سداد «{name}» {when}: {amount}. حطها على جنب من الحين.', 'لا يفوتك: {amount} لـ«{name}» {when}.',
  ],
  'saraNotifDebtOverdue': [
    'دين «{name}» ({amount}) تأخر {n} يوم. سدّده أو اتفق معه على موعد جديد.', 'صار لـ«{name}» عندك {amount} من {n} يوم بعد الموعد.', '«{name}» ينتظر {amount} من {n} يوم. لو سددت خلاص، علّمه في التطبيق.', 'مرّ {n} يوم على موعد «{name}». المبلغ {amount}، ولو تدفع جزء منه أحسن من ولا شي.',
  ],
  'saraNotifCollectTitle': ['لك فلوس', 'حقك عند الناس', 'وقت التحصيل', 'لا تنسى حقك'],
  'saraNotifCollectDue': [
    '«{name}» عليه لك {amount}، والموعد {when}.', 'لك {amount} عند «{name}» {when}. ذكّره بكلمة طيبة.', 'موعد «{name}» {when} ومعه لك {amount}.', 'رسالة لطيفة لـ«{name}» تكفي: لك عنده {amount}، والموعد {when}.', '{amount} حقك عند «{name}»، وموعدها {when}.',
  ],
  'saraNotifProjTitle': ['نظرة لآخر الشهر', 'وين رايحين؟', 'حسبة الشهر', 'قبل آخر الشهر'],
  'saraNotifProjShort': [
    'لو تكمّل على نفس الصرف بينقصك حول {amount} آخر الشهر. نقّص {daily} في اليوم وتنحل.', 'آخر الشهر بيكون ضيّق بـ{amount} تقريباً. {daily} توفير كل يوم يعدّلها.', 'حسبت الشهر: ناقص {amount} تقريباً. خفّف {daily} باليوم من الحين.', 'للحين نقدر نلحقها: {daily} أقل كل يوم، وما بينقصك {amount} آخر الشهر.',
  ],
  'saraNotifProjGood': [
    'ماشي صح، بيبقى لك تقريباً {amount} آخر الشهر.', 'لو تكمّل كذا، {amount} زيادة في جيبك آخر الشهر.', 'الشهر بيقفل وعندك حول {amount}.', 'توقعي لك: {amount} فايضة آخر الشهر.',
  ],
  'saraNotifGoalDueTitle': ['هدفك قرّب', 'باقي القليل', 'العد التنازلي', 'آخر الطريق'],
  'saraNotifGoalDue': [
    'باقي {n} أيام على «{goal}» وناقصه {amount}، يعني {daily} كل يوم.', '«{goal}» على بعد {n} أيام. لو تحط {daily} يومياً تكمّل {amount}.', 'ناقص «{goal}» {amount} بس، وعندك {n} أيام. {daily} في اليوم تكفي.', '{n} أيام و«{goal}» يوصل موعده. الباقي {amount}، قسّمها {daily} كل يوم.',
  ],
  'saraNotifGoalDueToday': [
    'اليوم موعد «{goal}» وناقصه {amount}. كمّله أو مدّد له.', '«{goal}» موعده اليوم، باقي {amount}. تأجيل الموعد مو عيب.', 'وصلنا يوم «{goal}»، والناقص {amount}. تكمّله اليوم أو نغيّر الموعد؟',
  ],
  'saraNotifPaydayTitle': ['نزل الراتب؟', 'يوم الراتب', 'خير ورزق', 'أول شي أنت'],
  'saraNotifPaydayGoals': [
    'قبل أي صرف، حوّل {amount} لأهدافك، وابدأ بـ«{goal}».', 'خذ نصيبك أول: {amount} لـ«{goal}»، وبعدها اصرف مرتاح.', 'أول ما ينزل الراتب خل {amount} تروح لـ«{goal}».', 'الراتب يطير بسرعة، احجز منه {amount} لـ«{goal}» الحين.',
  ],
  'saraNotifPaydayNoGoal': [
    'قبل أي صرف، حط {amount} على جنب.', 'خذ نصيبك أول: {amount} من الراتب لك، والباقي للمصاريف.', 'احجز {amount} من راتبك قبل ما يبدأ الشهر ياكل منه.', 'لو تجنّب {amount} الحين، آخر الشهر بيكون أريح.',
  ],
  'saraNotifSubsTitle': ['تدفع هذا كل شهر', 'اشتراك منسي؟', 'لسه تستخدمه؟'],
  'saraNotifSubsBody': [
    '«{name}» يسحب منك {amount} كل شهر. لسه تستفيد منه؟', 'كل شهر {amount} على «{name}». لو ما تستخدمه وقّفه.', 'لاحظت «{name}» يتكرر شهرياً بـ{amount}. تبي نسجّله كعملية متكررة؟', '{amount} شهرياً لـ«{name}»، يعني في السنة ١٢ مرة. يستاهل؟',
  ],
  'saraNotifNoSpendTitle': ['أيام هادية', 'بلا مصاريف', 'ممتاز'],
  'saraNotifNoSpendBody': ['{n} أيام ما صرفت فيها شي.', 'صار لك {n} أيام وجيبك مرتاح.', '{n} أيام بلا مصاريف، أو باقي شي ما كتبته؟', 'محفظتك مرتاحة من {n} أيام.'],
  'saraNotifCheckInTitle': ['نظرة سريعة', 'كيف وضعك؟', 'وقت محفظتك', 'لحظة معك'],
  'saraNotifCheckInBody': [
    'افتح محفظتك وشوف وين واقف اليوم.', 'نظرة وحدة على أرصدتك وتكون مطمّن.', 'مرّ على مصاريفك، يمكن فيه شي ناقص.', 'شوف كم صرفت هالأسبوع، يمكن تتفاجأ.', 'تأكد إن أرصدة البنوك عندك مثل الحقيقة.', 'راجع اللي لك واللي عليك.', 'اسألني أي شي عن مصاريفك.',
  ],
};

/// The new topics: (title, body).
const kSaraNew = <String, List<(String, String)>>{
  // ── occasions ──
  'ramadanSoon': [
    ('رمضان على الأبواب', 'قرّب رمضان، بلّغنا الله وإياك. حط ميزانية للمقاضي من الحين وترتاح.'),
    ('استعد لرمضان', 'مقاضي رمضان لو تشتريها على دفعات تكون أخف عليك من مرة وحدة.'),
    ('قبل الزحمة', 'الأسعار والزحمة تزيد قبل رمضان بأيام. اكتب قائمتك وخذ الأساسي بدري.'),
    ('باقي القليل على رمضان', 'رمضان له مصاريفه: مقاضي، عزايم، صدقة. خل لكل وحدة مبلغ معروف.'),
    ('الله يبلغنا رمضان', 'وش رأيك نسوي ميزانية اسمها «رمضان»؟ تعرف كم صرفت أول بأول.'),
  ],
  'ramadanStart': [
    ('مبارك عليك الشهر', 'كل عام وأنت بخير. خل مصروف الفطور والسحور مكتوب، وأنا أتابع معك.'),
    ('رمضان كريم', 'تقبّل الله منا ومنك. نبدأ الشهر بحساب مرتب؟'),
    ('شهر الخير', 'مبارك عليكم الشهر. لو ناوي صدقة يومية، سجّلها كعملية متكررة وما تنساها.'),
  ],
  'ramadan': [
    ('كيف رمضانك؟', 'شوف كم راح على الأكل للحين. أغلب الزيادة تكون من اللي ينرمي.'),
    ('قبل السوق', 'لا تروح السوق وأنت صايم، تشتري ضعف اللي تحتاجه.'),
    ('عزايم رمضان', 'إذا عندك عزيمة هالأسبوع خل لها مبلغ من الحين.'),
    ('صدقتك', 'لو تصدّقت هالأيام اكتبها، تفرح لما تشوف مجموعها آخر الشهر.'),
    ('نص الطريق', 'قارن مصروف الأكل هالأسبوع بالأسبوع اللي قبله، وعدّل على راحتك.'),
  ],
  'lastTen': [
    ('العشر الأواخر', 'تقبّل الله. خلّص مشاوير العيد بدري وتفرّغ لليالي هذي.'),
    ('أيام مباركة', 'زكاتك وصدقتك على بالك؟ احسبها واكتبها قبل زحمة العيد.'),
    ('قبل العيد', 'ملابس العيد والعيديات: حدّد لها مبلغ واحد وامشِ عليه.'),
  ],
  'eidFitrSoon': [
    ('العيد قرّب', 'جهّز العيديات من الحين واعرف كم بتطلع عليك.'),
    ('زكاة الفطر', 'لا تنسى زكاة الفطر قبل صلاة العيد، وسجّلها مع مصاريفك.'),
    ('آخر المشاوير', 'باقي أيام على العيد. اللي ما اشتريته الحين اسأل نفسك: ضروري؟'),
  ],
  'eidFitr': [
    ('عيدك مبارك', 'كل عام وأنت بخير، وتقبّل الله منا ومنك. افرح، والحسابات تلحق.'),
    ('عساك من عوّاده', 'عيد سعيد عليك وعلى أهلك. العيديات اللي عطيتها واللي جتك، اكتبها وقت ما تفضى.'),
    ('أيام فرح', 'من العايدين. اليوم للأهل، ومصاريفك أرتّبها معك بعدين.'),
  ],
  'afterEid': [
    ('بعد العيد', 'خلّنا نشوف كم كلّفنا رمضان والعيد، ونرجع لمصروفنا العادي.'),
    ('رجعنا للروتين', 'أسبوع هادي بعد العيد يعوّض كثير من اللي انصرف.'),
    ('حسبة العيد', 'جمعت كم عيدية؟ لو تحط جزء منها في هدف تبقى لك.'),
  ],
  'hajjDays': [
    ('عشر ذي الحجة', 'أيام مباركة. لو ناوي أضحية، اعرف سعرها من الحين وحطها على جنب.'),
    ('الأضحية', 'أسعار الأضاحي ترتفع آخر الأيام. لو تحجز بدري أوفر لك.'),
    ('خير أيام', 'صدقة بسيطة كل يوم في هالعشر، وسجّلها كعملية متكررة.'),
  ],
  'eidAdhaSoon': [
    ('عرفة والعيد', 'صيام عرفة على بالك؟ وتأكد إن مبلغ الأضحية جاهز.'),
    ('عيد الأضحى قرّب', 'أضحية، عيديات، ملابس: اجمعها في رقم واحد وتعرف وين واقف.'),
    ('باقي يوم أو يومين', 'خلّص مشاوير العيد الحين، والزحمة خلها لغيرك.'),
  ],
  'eidAdha': [
    ('عيد أضحى مبارك', 'كل عام وأنت بخير، وتقبّل الله طاعتك. لا تنسى تكتب مبلغ الأضحية.'),
    ('عساك من عوّاده', 'عيد سعيد. اليوم للفرح واللمّة، ومصاريفك محفوظة.'),
    ('أيام العيد', 'من العايدين الفايزين. ارتاح، وأنا أذكّرك بالحسابات بعدين.'),
  ],
  'hijriYear': [
    ('سنة هجرية جديدة', 'كل عام وأنت بخير. وش الهدف اللي تبي توصل له هالسنة؟'),
    ('بداية جديدة', 'سنة هجرية جديدة، والله يجعلها سنة خير. نبدأها بهدف توفير صغير؟'),
    ('عام جديد', 'لو عليك زكاة وحولها مع بداية السنة، راجع أرصدتك الحين.'),
  ],
  'ashura': [
    ('عاشوراء', 'أيام عاشوراء، تقبّل الله صيامك. وصدقتك لا تنسى تسجّلها.'),
    ('أيام مباركة', 'صيام مقبول إن شاء الله. ومصاريفك اليوم أكيد أخف.'),
  ],
  // ── seasons ──
  'winter': [
    ('دخل الشتاء', 'ملابس، تدفئة، وفواتير أعلى. حط لها مبلغ قبل ما تتفرق عليك.'),
    ('الجو برد', 'مصاريف الشتاء تجي مع بعض. اشترِ الضروري أول وانتظر التخفيضات للباقي.'),
    ('موسم البرد', 'راقب فاتورة الكهرباء والوقود هالفترة، هي أكثر شي يزيد.'),
  ],
  'summer': [
    ('بدأ الصيف', 'مكيفات وسفر وإجازات. من بدري احسب كم تقدر تصرف على الصيف.'),
    ('الحر جاء', 'فاتورة الكهرباء بتطلع. زيد مبلغها في ميزانيتك هالشهر.'),
    ('ناوي تسافر؟', 'لو فيه سفرة هالصيف، سوّ لها هدف وحط فيه كل أسبوع.'),
  ],
  'spring': [
    ('الجو حلو', 'طلعات الربيع كثيرة. خل لها مبلغ في الأسبوع واستمتع بدون قلق.'),
    ('ربيع جديد', 'وقت مناسب نرتّب المصاريف قبل الصيف ومصاريفه.'),
  ],
  'autumn': [
    ('تغيّر الجو', 'الخريف هادي في المصاريف. فرصة تجمع شي قبل الشتاء.'),
    ('آخر السنة تقرب', 'باقي ثلاث شهور تقريباً على آخر السنة. وين وصل هدفك؟'),
  ],
  'school': [
    ('رجعة المدارس', 'قرطاسية، ملابس، رسوم. اكتب القائمة قبل السوق وتوفّر كثير.'),
    ('موسم المدارس', 'لو عندك أولاد في المدارس، قسّم مصاريفهم على شهرين أخف من مرة.'),
    ('قبل الدراسة', 'شوف وش باقي من السنة اللي راحت قبل ما تشتري جديد.'),
  ],
  'yearEnd': [
    ('آخر السنة', 'سنة كاملة مرّت. افتح التقارير وشوف وين راحت فلوسك فيها.'),
    ('نقفل السنة', 'وش أكثر شي صرفت عليه هالسنة؟ الجواب في تقاريرك.'),
    ('قبل السنة الجديدة', 'اشتراكات ما تستخدمها؟ وقّفها قبل ما تتجدد سنة ثانية.'),
  ],
  'yearStart': [
    ('سنة جديدة', 'هدف واحد واضح أحسن من عشرة. وش هدفك هالسنة؟'),
    ('بداية نظيفة', 'أول السنة أسهل وقت تبدأ فيه ميزانية. نجرّب شهر واحد؟'),
    ('نبدأ صح', 'لو توفر كل شهر مبلغ صغير ثابت، آخر السنة بتشوف الفرق.'),
  ],
  // ── the week and the month ──
  'thursday': [
    ('خميس الونيس', 'الويكند جاء. حدّد كم بتصرف فيه وبعدها انبسط.'),
    ('آخر الأسبوع', 'أكثر الصرف يصير نهاية الأسبوع. خذ معك مبلغ معروف.'),
    ('كيف كان أسبوعك؟', 'شوف مصروف الأسبوع قبل ما تبدأ الطلعات.'),
    ('طلعة الليلة؟', 'الطلعة الحلوة مو لازم تكون غالية.'),
  ],
  'friday': [
    ('جمعة مباركة', 'لا تنسى الكهف والصلاة على النبي ﷺ. وصدقة الجمعة ولو بالقليل.'),
    ('جمعة طيبة', 'يوم للأهل والراحة. مصاريف غداء الجمعة اكتبها قبل ما تنساها.'),
    ('يوم الجمعة', 'الله يجعلها جمعة خير ورزق عليك.'),
    ('جمعتك مباركة', 'لو جمعتوا على الغداء وتقاسمتوا، سجّل نصيبك بس.'),
  ],
  'saturday': [
    ('مشاوير السبت', 'رايح السوق؟ القائمة في يدك توفّر عليك.'),
    ('سبت هادي', 'وقت مناسب تراجع مصاريف الأسبوع اللي راح.'),
    ('رتّبها اليوم', 'خمس دقايق اليوم على حساباتك تريّحك الأسبوع كله.'),
  ],
  'weekStart': [
    ('أسبوع جديد', 'وش عندك هالأسبوع من فواتير ومواعيد؟ شوفها قبل ما تبدأ.'),
    ('بداية الأسبوع', 'حدّد لنفسك مبلغ لهالأسبوع وحاول ما تعدّيه.'),
    ('نبدأ الأسبوع', 'أسبوع جديد وصفحة جديدة. وش تبي توفّر فيه؟'),
    ('صباحك خير', 'لو تجهّز أكلك يومين هالأسبوع بتلاحظ الفرق.'),
  ],
  'midweek': [
    ('نظرة سريعة', 'قارن رصيدك في التطبيق باللي في البنك، لو فيه فرق نعرف سببه.'),
    ('فكرة اليوم', 'قبل أي شي مو ضروري انتظر يوم كامل. أغلب الأشياء تروح رغبتها.'),
    ('سؤال اليوم', 'وش آخر شي اشتريته وندمت عليه؟ خلّه درس.'),
    ('من صديقتك سارة', 'لو أحد عليه لك فلوس، اكتبها في الديون وما تضيع.'),
    ('نص الأسبوع', 'كم صرفت من أول الأسبوع؟ نظرة وحدة تكفي.'),
    ('عادة حلوة', 'كل ما تدفع افتح التطبيق واكتبها، خمس ثواني بس.'),
    ('جرّب هذي', 'حط الفكة أو الباقي من مصروف اليوم في هدف. تتجمع بسرعة.'),
    ('لحظة', 'فيه فاتورة تجيك كل شهر؟ سجّلها متكررة وأذكّرك قبلها.'),
    ('خلّها أسهل', 'قل لي بالصوت «صرفت كذا على كذا» وأنا أسجّلها.'),
    ('على فكرة', 'شراء الجملة يوفّر في اللي تستخدمه كل يوم بس، مو في كل شي.'),
  ],
  'monthEnd': [
    ('آخر الشهر', 'الشهر بيقفل. شوف كم بقي وكم راح.'),
    ('نقفل الشهر', 'افتح تقرير الشهر: وش زاد ووش نقص عن اللي قبله؟'),
    ('باقي أيام', 'آخر أيام الشهر، خلها على الضروري بس.'),
  ],
  'monthStart': [
    ('شهر جديد', 'اكتب ميزانية الشهر الحين وهو في أوله، أسهل بكثير.'),
    ('أول الشهر', 'الإيجار والفواتير والديون أول، والباقي لك.'),
    ('بداية الشهر', 'لو تجنّب مبلغ التوفير اليوم ما بتحس فيه آخر الشهر.'),
  ],
  // ── what she noticed ──
  'twice': [
    ('مكتوب مرتين؟', 'لقيت {amount} على «{category}» مكررة ورا بعض. لو وحدة بالغلط احذفها.'),
    ('تأكد من هذي', 'سجّلت «{category}» بـ{amount} مرتين في نفس الوقت. مقصودة؟'),
    ('شكلها مكررة', 'عمليتين متشابهتين: {amount} على «{category}». راجعها عشان رصيدك يكون صح.'),
  ],
  'peakDay': [
    ('يومك الغالي', 'لاحظت إن مثل هذا اليوم من كل أسبوع هو أكثر يوم تصرف فيه، حول {amount}. انتبه له اليوم.'),
    ('اليوم بالذات', 'عادةً تصرف {amount} تقريباً في هذا اليوم من الأسبوع، أكثر من أي يوم. نخفّف اليوم؟'),
    ('عرفت طبعك', 'هذا اليوم ياخذ من جيبك أكثر من غيره، تقريباً {amount} كل مرة.'),
  ],
  'small': [
    ('الصغيرة تكبر', '{n} مرات على «{category}» في شهر، مجموعها {amount}. كنت تتوقعها كذا؟'),
    ('تجمّعت', 'مبالغ «{category}» صغيرة، بس صارت {amount} في {n} مرات خلال ثلاثين يوم.'),
    ('لو نصها بس', '«{category}» كلّفتك {amount} هالشهر على {n} مرات. لو تنزل للنص توفّر كثير.'),
  ],
  'unnamed': [
    ('وش هي هذي؟', '{pct}% من مصروفك مكتوب «أخرى»، يعني {amount} ما نعرف وين راحت. صنّفها وأفهمك أكثر.'),
    ('بدون اسم', '{amount} هالشهر تحت «أخرى». لو تختار لها تصنيف يطلع تقريرك أوضح.'),
  ],
  'share': [
    ('أكثر شي ياخذ', '«{category}» أخذ {pct}% من مصروفك في ثلاثين يوم، يعني {amount}.'),
    ('وين تروح؟', 'من كل ١٠٠ تصرفها، {pct} تروح على «{category}». المجموع {amount}.'),
    ('الرقم الأكبر', 'لو تبي توفّر ابدأ من «{category}»: {amount} في شهر، {pct}% من صرفك.'),
  ],
  'monthUp': [
    ('أعلى من الشهر اللي راح', 'لنفس اليوم من الشهر الماضي، أنت الحين زايد {amount} ({pct}%).'),
    ('الشهر هذا أغلى', 'مصروفك أعلى بـ{pct}% من نفس الوقت في الشهر اللي قبله. الفرق {amount}.'),
    ('ننتبه من الحين', 'سبقت الشهر الماضي بـ{amount}. باقي وقت نعدّلها.'),
  ],
  'monthDown': [
    ('أحسن من الشهر اللي راح', 'صرفت أقل بـ{amount} ({pct}%) من نفس الوقت في الشهر الماضي.'),
    ('فرق واضح', 'هالشهر أخف بـ{pct}%. يعني {amount} بقيت عندك.'),
    ('ماشي صح', 'وفّرت {amount} مقارنة بالشهر اللي قبله. لو تحطها في هدف؟'),
  ],
  'runway': [
    ('كم تكفيك؟', 'اللي عندك {amount}، وعلى مصروفك العادي ({amount2} في اليوم) يكفيك تقريباً {n} يوم.'),
    ('حسبة سريعة', 'بنفس صرفك الحالي، فلوسك تمشي معك حول {n} يوم.'),
    ('نظرة قدّام', 'رصيدك يغطي {n} يوم تقريباً. لو تنزل عن {amount2} في اليوم يطوّل أكثر.'),
  ],
  'quiet': [
    ('اشتقنا', 'من {n} أيام ما كتبت شي. نبدأ من اليوم، واللي فات اكتب الكبير منه بس.'),
    ('وين غبت؟', 'مرّت {n} أيام بلا تسجيل. حتى لو مبلغ واحد، المهم نرجع.'),
    ('نرجع سوا', '{n} أيام فاضية في دفترك. عادي تصير، عدّل رصيد البنك وكمّل من اليوم.'),
  ],
};

const kSaraNewEn = <String, List<(String, String)>>{
  'ramadanSoon': [('Ramadan is near', 'Set a budget for the groceries now and buy in small rounds.')],
  'ramadanStart': [('Ramadan Mubarak', 'A blessed month to you. Write down iftar and suhoor costs and I will follow them with you.')],
  'ramadan': [('How is your Ramadan?', 'See how much has gone on food so far; most of the extra is what gets thrown away.'), ('Before the market', 'Shopping while fasting means buying double. Take a list.')],
  'lastTen': [('The last ten nights', 'Finish the Eid errands early, and note your zakat and charity.')],
  'eidFitrSoon': [('Eid is close', 'Set the Eid gifts aside now, and do not forget Zakat al-Fitr before the prayer.')],
  'eidFitr': [('Eid Mubarak', 'Enjoy the days with your family. The figures can wait.')],
  'afterEid': [('After Eid', 'Let us see what Ramadan and Eid cost, and go back to the usual pace.')],
  'hajjDays': [('The first ten days', 'Planning a sacrifice? Check the price now and set it aside.')],
  'eidAdhaSoon': [('Arafah and Eid', 'Make sure the sacrifice money is ready.')],
  'eidAdha': [('Eid Mubarak', 'A happy Eid al-Adha to you and your family.')],
  'hijriYear': [('A new Hijri year', 'A good time to pick one saving goal.')],
  'ashura': [('Ashura', 'May your fast be accepted.')],
  'winter': [('Winter is here', 'Clothes, heating and higher bills come together. Give them an amount.')],
  'summer': [('Summer has begun', 'Electricity and travel go up. Plan the amount early.')],
  'spring': [('Spring', 'Give the outings a weekly amount and enjoy them.')],
  'autumn': [('Autumn', 'A quieter season: a chance to save before winter.')],
  'school': [('Back to school', 'Write the list before the shop and check what is left from last year.')],
  'yearEnd': [('The year is ending', 'Open the reports and see where the money went this year.')],
  'yearStart': [('A new year', 'One clear goal beats ten. What is yours?')],
  'thursday': [('The weekend is near', 'Decide what you will spend, then enjoy it.')],
  'friday': [('Have a good Friday', 'Write the lunch down before you forget it.')],
  'saturday': [('Errands today?', 'A list in your hand saves money.')],
  'weekStart': [('A new week', 'Look at this week\'s bills before it starts.'), ('This week', 'Set one amount for the week and try to stay under it.')],
  'midweek': [
    ('A quick look', 'Compare your balance here with the bank; if they differ we will find out why.'), ('Today\'s idea', 'Wait one full day before buying what is not needed.'),
    ('An easy habit', 'Write each payment when you make it. Five seconds.'), ('Make it easier', 'Tell me what you spent by voice and I will record it.'),
  ],
  'monthEnd': [('The month is closing', 'Open the month report: what went up and what went down?')],
  'monthStart': [('A new month', 'Write the budget now, while the month is young.')],
  'twice': [('Written twice?', 'I found {amount} on “{category}” twice in a row. If one is a slip, delete it.')],
  'peakDay': [('Your busiest day', 'This weekday is the one you spend most on, about {amount}. Take it easy today.')],
  'small': [('Small things add up', '{n} times on “{category}” in a month: {amount} altogether.')],
  'unnamed': [('What was it?', '{pct}% of your spending is under “other”: {amount}. Name it and the report gets clearer.')],
  'share': [('The biggest share', '“{category}” took {pct}% of your spending in 30 days: {amount}.')],
  'monthUp': [('Above last month', 'You are {amount} ({pct}%) above the same day last month.')],
  'monthDown': [('Better than last month', 'You spent {amount} ({pct}%) less than at this point last month.')],
  'runway': [('How long will it last?', 'You have {amount}; at your usual {amount2} a day that is about {n} days.')],
  'quiet': [('It has been a while', '{n} days without an entry. Start again today, and add only the big ones you remember.')],
};
