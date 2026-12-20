// Owner 20-12: every country and every currency of the world is offered —
// never Israel or its currency — and Syria has exactly two pounds (new, old).
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/services/currency/enabled_currencies_service.dart';
import 'package:fyona_flutter/core/utils/country_names.dart';
import 'package:fyona_flutter/core/utils/country_phone_data.dart';
import 'package:fyona_flutter/core/utils/currency_formatter.dart';
import 'package:fyona_flutter/core/utils/mobile_numbering.dart';
import 'package:fyona_flutter/features/auth/auth2/widgets/phone_field.dart';
import 'package:fyona_flutter/shared/widgets/currency_selector.dart';

void main() {
  test('Syria: two pounds only; a held plain SYP stays and reads as the new pound', () {
    final syrian = worldCurrencies.keys.where((c) => c.startsWith('SYP')).toList();
    expect(syrian, ['SYP_NEW', 'SYP_OLD']);
    expect(offeredCurrencyCodes(const {'USD'}).where((c) => c.startsWith('SYP')), ['SYP_NEW', 'SYP_OLD']);
    expect(offeredCurrencyCodes(const {'SYP'}), contains('SYP'), reason: 'a user who holds it can still untick it');
    expect(currencyName('SYP', locale: 'ar'), 'ليرة سورية جديدة');
    expect(currencyName('SYP_OLD', locale: 'ar'), 'ليرة سورية قديمة');
    expect(defaultCurrenciesForCountry('SY'), ['USD', 'SYP_NEW', 'SYP_OLD']);
    for (final c in ['SYP_NEW', 'SYP_OLD']) {
      expect(currencyFlagEmoji(c), currencyFlagEmoji('SYP'), reason: 'the Syrian flag, not the code');
      expect(currencyFlagEmoji(c), isNotEmpty);
    }
  });

  test('every currency of the world, each with an Arabic name, an English name and a flag', () {
    const mustHave = [
      'USD', 'EUR', 'SAR', 'YER', 'YER_OLD', 'NZD', 'LKR', 'NPR', 'MRU', 'DJF', 'SOS', 'KMF', 'MVR', 'BND',
      'BYN', 'BAM', 'MKD', 'MDL', 'KGS', 'TJS', 'TMT', 'MNT', 'MMK', 'KHR', 'LAK', 'BTN', 'MOP', 'KPW', 'FJD',
      'PGK', 'XPF', 'XCD', 'XCG', 'JMD', 'TTD', 'DOP', 'CUP', 'HTG', 'GTQ', 'HNL', 'NIO', 'CRC', 'PAB', 'BOB',
      'PYG', 'UYU', 'SRD', 'GYD', 'AOA', 'BWP', 'NAD', 'ZMW', 'ZWG', 'MWK', 'MZN', 'MGA', 'RWF', 'BIF', 'CDF',
      'SSP', 'ERN', 'GMD', 'GNF', 'SLE', 'LRD', 'CVE', 'STN', 'SCR', 'LSL', 'SZL',
    ];
    for (final c in mustHave) {
      expect(worldCurrencies.containsKey(c), isTrue, reason: c);
    }
    expect(worldCurrencies.length, greaterThanOrEqualTo(155));
    expect(worldCurrencies.containsKey('ILS'), isFalse);
    for (final c in worldCurrencies.keys) {
      final ar = localizedCurrencyName(c, locale: 'ar');
      final en = localizedCurrencyName(c, locale: 'en');
      expect(ar, isNotNull, reason: 'Arabic name of $c');
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ar!), isTrue, reason: 'Arabic name of $c');
      expect(ar, worldCurrencies[c], reason: 'one Arabic name for $c everywhere');
      expect(en, isNotNull, reason: 'English name of $c');
      expect(currencyFlagEmoji(c), isNotEmpty, reason: 'flag of $c');
    }
    final names = worldCurrencies.values.toList();
    expect(names.toSet().length, names.length, reason: 'no currency listed twice under one name');
  });

  test('every country with a dialling code is in the verification list; Israel is not', () {
    final isos = kPhoneCountries.map((c) => c.iso).toList();
    expect(isos.toSet().length, isos.length, reason: 'no country twice');
    expect(isos, isNot(contains('IL')));
    expect(kPhoneCountries.any((c) => c.cc == '+972'), isFalse);
    expect(isos, contains('PS'));
    expect(kPhoneCountries.length, greaterThanOrEqualTo(235));
    // the same world as the sign-up screen (country_picker), less a few
    // uninhabited territories
    final signUp = kAllCountries.map((c) => c.countryCode).toSet();
    expect(signUp, isNot(contains('IL')));
    expect(signUp.difference(isos.toSet()).length, lessThanOrEqualTo(3));
    for (final c in kPhoneCountries) {
      expect(RegExp(r'^\+\d{1,4}$').hasMatch(c.cc), isTrue, reason: c.iso);
      expect(countryName(c.iso), isNot(c.iso), reason: 'Arabic name of ${c.iso}');
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(countryName(c.iso)), isTrue, reason: c.iso);
      expect(countryName(c.iso, isAr: false), isNot(c.iso), reason: 'English name of ${c.iso}');
      final own = defaultCurrenciesForCountry(c.iso);
      expect(own.first, anyOf('USD', 'YER_OLD'), reason: c.iso);
      for (final cur in own) {
        expect(isKnownCurrency(cur), isTrue, reason: '$cur of ${c.iso}');
        expect(cur, isNot('ILS'));
        expect(cur, isNot('SYP'));
      }
    }
    expect(countryName('IL'), 'IL', reason: 'no name is kept for it');
  });

  test('a number of a newly listed country passes by a plausible length; known countries stay strict', () {
    PhoneCountry of(String iso) => kPhoneCountries.firstWhere((c) => c.iso == iso);
    expect(mobileNumberProblem(of('MV'), '7712345'), isNull);
    expect(mobileNumberProblem(of('UZ'), '901234567'), isNull);
    expect(mobileNumberProblem(of('MV'), '123'), contains('عدد الأرقام'));
    expect(mobileNumberProblem(of('YE'), '771234567'), isNull);
    expect(mobileNumberProblem(of('YE'), '7712345'), isNotNull);
    expect(mobileNumberProblem(of('SA'), '412345678'), isNotNull);
    // the first, longest-standing entry of a shared code still wins
    expect(kPhoneCountries.firstWhere((c) => c.cc == '+1').iso, 'US');
    expect(kPhoneCountries.firstWhere((c) => c.cc == '+7').iso, 'RU');
    expect(kPhoneCountries.firstWhere((c) => c.cc == '+44').iso, 'GB');
  });
}
