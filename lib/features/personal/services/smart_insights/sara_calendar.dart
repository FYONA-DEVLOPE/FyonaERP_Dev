// ─────────────────────────────────────────────────────────────
// SaraCalendar — what day it is for the user (owner 25-12b): the Hijri date
// and the Muslim occasions, the seasons, the week and the month. Pure Dart,
// offline. The Hijri months are the Umm al-Qura calendar's; a country that
// sights the moon may be a day apart, so greetings cover a few days and no
// text promises an exact day.
// ─────────────────────────────────────────────────────────────

class HijriDate {
  const HijriDate(this.year, this.month, this.day);
  final int year, month, day;

  static const months = [
    'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
    'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
  ];
  String get monthName => months[month - 1];

  @override
  String toString() => '$day $monthName $year';
}

class SaraCalendar {
  SaraCalendar._();

  /// 1 Muharram 1448, then each year's months: 1 = thirty days, 0 = twenty-nine.
  static final _start = DateTime.utc(2026, 6, 16);
  static const _firstYear = 1448;
  static const _years = [
    '010110110101', '001010110110', '101001010110', '111001001101', '101100100101', '101101010010',
    '101101101010', '010110101101', '001010101110', '100100101111', '010010010111', '011001001011',
    '011010100101', '011010101100', '101011010110', '010101011101', '010010011101',
  ];

  /// The Hijri date of a local day; null outside 1448–1464.
  static HijriDate? hijri(DateTime day) {
    var left = DateTime.utc(day.year, day.month, day.day).difference(_start).inDays;
    if (left < 0) return null;
    for (var y = 0; y < _years.length; y++) {
      for (var m = 0; m < 12; m++) {
        final len = 29 + (_years[y].codeUnitAt(m) - 48);
        if (left < len) return HijriDate(_firstYear + y, m + 1, left + 1);
        left -= len;
      }
    }
    return null;
  }

  /// The occasion of [day], or null. [key] names the texts; [id] is said once
  /// (once per year for a feast, once a week for the long ones).
  static ({String key, String id})? occasion(DateTime day, {bool southern = false}) {
    final h = hijri(day);
    if (h != null) {
      ({String key, String id}) o(String key, [String part = '']) => (key: key, id: 'occ:$key:${h.year}$part');
      final d = h.day;
      switch (h.month) {
        case 1:
          if (d <= 3) return o('hijriYear');
          if (d >= 8 && d <= 10) return o('ashura');
        case 8:
          if (d >= 14) return o('ramadanSoon', ':${d >= 23 ? 2 : 1}');
        case 9:
          if (d <= 2) return o('ramadanStart');
          if (d <= 19) return o('ramadan', ':${d ~/ 6}');
          if (d <= 26) return o('lastTen');
          return o('eidFitrSoon');
        case 10:
          if (d <= 3) return o('eidFitr');
          if (d >= 5 && d <= 9) return o('afterEid');
        case 12:
          if (d <= 6) return o('hajjDays');
          if (d <= 9) return o('eidAdhaSoon');
          if (d <= 13) return o('eidAdha');
      }
    }
    ({String key, String id}) s(String key) => (key: key, id: 'occ:$key:${day.year}');
    final m = day.month, d = day.day;
    if (m == 12 && d >= 28) return s('yearEnd');
    if (m == 1 && d <= 4) return s('yearStart');
    if ((m == 8 && d >= 20) || (m == 9 && d <= 10)) return s('school');
    if (m == (southern ? 6 : 12) && d <= 24 && d >= 5) return s('winter');
    if (m == (southern ? 12 : 6) && d >= 5 && d <= 27) return s('summer');
    if (m == (southern ? 9 : 3) && d >= 21) return s('spring');
    if (m == (southern ? 3 : 9) && d >= 22) return s('autumn');
    return null;
  }

  /// What is special in an ordinary day: the end or start of a month, then
  /// the day of the week.
  static String ordinary(DateTime day) {
    final last = DateTime(day.year, day.month + 1, 0).day;
    if (day.day >= last - 2) return 'monthEnd';
    if (day.day <= 2) return 'monthStart';
    return switch (day.weekday) {
      DateTime.thursday => 'thursday',
      DateTime.friday => 'friday',
      DateTime.saturday => 'saturday',
      DateTime.sunday => 'weekStart',
      _ => 'midweek',
    };
  }
}
