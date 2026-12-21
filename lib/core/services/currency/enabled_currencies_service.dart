import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/providers/current_user_provider.dart';

/// Currencies shown in the app by default on first launch.
const List<String> defaultEnabledCurrencies = ['YER_OLD', 'YER_NEW', 'SAR', 'USD'];

/// Default currency sets per country ISO code (USD first as the universal
/// reference, then the country's home currency/currencies). Used once, right
/// after the user confirms their phone country — never overrides a set the
/// user already customized in profile preferences.
const Map<String, List<String>> countryDefaultCurrencies = {
  'YE': ['USD', 'SAR', 'YER_OLD', 'YER_NEW'],
  'SA': ['USD', 'SAR'],
  'AE': ['USD', 'AED'],
  'KW': ['USD', 'KWD'],
  'QA': ['USD', 'QAR'],
  'BH': ['USD', 'BHD'],
  'OM': ['USD', 'OMR'],
  'JO': ['USD', 'JOD'],
  'LB': ['USD', 'LBP'],
  'IQ': ['USD', 'IQD'],
  'SY': ['USD', 'SYP_NEW', 'SYP_OLD'],
  'PS': ['USD', 'JOD', 'PSS'],
  'EG': ['USD', 'EGP'],
  'TR': ['USD', 'TRY'],
  'MA': ['USD', 'MAD'],
  'TN': ['USD', 'TND'],
  'DZ': ['USD', 'DZD'],
  'LY': ['USD', 'LYD'],
  'SD': ['USD', 'SDG'],
  'DJ': ['USD', 'DJF'],
  'SO': ['USD', 'SOS'],
  'KM': ['USD', 'KMF'],
  'MR': ['USD', 'MRU'],
  'CM': ['USD', 'XAF'],
  'NG': ['USD', 'NGN'],
  'GH': ['USD', 'GHS'],
  'KE': ['USD', 'KES'],
  'ET': ['USD', 'ETB'],
  'TZ': ['USD', 'TZS'],
  'ZA': ['USD', 'ZAR'],
  'IN': ['USD', 'INR'],
  'PK': ['USD', 'PKR'],
  'BD': ['USD', 'BDT'],
  'LK': ['USD', 'LKR'],
  'NP': ['USD', 'NPR'],
  'AF': ['USD', 'AFN'],
  'IR': ['USD', 'IRR'],
  'TH': ['USD', 'THB'],
  'ID': ['USD', 'IDR'],
  'MY': ['USD', 'MYR'],
  'PH': ['USD', 'PHP'],
  'VN': ['USD', 'VND'],
  'KR': ['USD', 'KRW'],
  'JP': ['USD', 'JPY'],
  'CN': ['USD', 'CNY'],
  'SG': ['USD', 'SGD'],
  'HK': ['USD', 'HKD'],
  'TW': ['USD', 'TWD'],
  'AU': ['USD', 'AUD'],
  'NZ': ['USD', 'NZD'],
  'US': ['USD'],
  'CA': ['USD', 'CAD'],
  'GB': ['USD', 'GBP'],
  'FR': ['USD', 'EUR'],
  'DE': ['USD', 'EUR'],
  'IT': ['USD', 'EUR'],
  'ES': ['USD', 'EUR'],
  'NL': ['USD', 'EUR'],
  'BE': ['USD', 'EUR'],
  'CH': ['USD', 'CHF'],
  'AT': ['USD', 'EUR'],
  'SE': ['USD', 'SEK'],
  'NO': ['USD', 'NOK'],
  'DK': ['USD', 'DKK'],
  'FI': ['USD', 'EUR'],
  'PL': ['USD', 'PLN'],
  'CZ': ['USD', 'CZK'],
  'RO': ['USD', 'RON'],
  'GR': ['USD', 'EUR'],
  'PT': ['USD', 'EUR'],
  'IE': ['USD', 'EUR'],
  'RU': ['USD', 'RUB'],
  'UA': ['USD', 'UAH'],
  'BR': ['USD', 'BRL'],
  'MX': ['USD', 'MXN'],
  'AR': ['USD', 'ARS'],
  'CO': ['USD', 'COP'],
  'CL': ['USD', 'CLP'],
  'PE': ['USD', 'PEN'],  'AL': ['USD', 'ALL'],
  'AS': ['USD'],
  'AD': ['USD', 'EUR'],
  'AO': ['USD', 'AOA'],
  'AI': ['USD', 'XCD'],
  'AG': ['USD', 'XCD'],
  'AM': ['USD', 'AMD'],
  'AW': ['USD', 'AWG'],
  'AC': ['USD', 'SHP'],
  'AZ': ['USD', 'AZN'],
  'BS': ['USD', 'BSD'],
  'BB': ['USD', 'BBD'],
  'BY': ['USD', 'BYN'],
  'BZ': ['USD', 'BZD'],
  'BJ': ['USD', 'XOF'],
  'BM': ['USD', 'BMD'],
  'BT': ['USD', 'BTN'],
  'BO': ['USD', 'BOB'],
  'BA': ['USD', 'BAM'],
  'BW': ['USD', 'BWP'],
  'IO': ['USD'],
  'VG': ['USD'],
  'BN': ['USD', 'BND'],
  'BG': ['USD', 'EUR'],
  'BF': ['USD', 'XOF'],
  'BI': ['USD', 'BIF'],
  'KH': ['USD', 'KHR'],
  'CV': ['USD', 'CVE'],
  'BQ': ['USD'],
  'KY': ['USD', 'KYD'],
  'CF': ['USD', 'XAF'],
  'TD': ['USD', 'XAF'],
  'CX': ['USD', 'AUD'],
  'CC': ['USD', 'AUD'],
  'CK': ['USD', 'NZD'],
  'CR': ['USD', 'CRC'],
  'HR': ['USD', 'EUR'],
  'CU': ['USD', 'CUP'],
  'CW': ['USD', 'XCG'],
  'CY': ['USD', 'EUR'],
  'CI': ['USD', 'XOF'],
  'CD': ['USD', 'CDF'],
  'DM': ['USD', 'XCD'],
  'DO': ['USD', 'DOP'],
  'TL': ['USD'],
  'EC': ['USD'],
  'SV': ['USD'],
  'GQ': ['USD', 'XAF'],
  'ER': ['USD', 'ERN'],
  'EE': ['USD', 'EUR'],
  'SZ': ['USD', 'SZL'],
  'FK': ['USD', 'FKP'],
  'FO': ['USD', 'DKK'],
  'FJ': ['USD', 'FJD'],
  'GF': ['USD', 'EUR'],
  'PF': ['USD', 'XPF'],
  'GA': ['USD', 'XAF'],
  'GM': ['USD', 'GMD'],
  'GE': ['USD', 'GEL'],
  'GI': ['USD', 'GIP'],
  'GL': ['USD', 'DKK'],
  'GD': ['USD', 'XCD'],
  'GP': ['USD', 'EUR'],
  'GU': ['USD'],
  'GT': ['USD', 'GTQ'],
  'GG': ['USD', 'GBP'],
  'GN': ['USD', 'GNF'],
  'GW': ['USD', 'XOF'],
  'GY': ['USD', 'GYD'],
  'HT': ['USD', 'HTG'],
  'HN': ['USD', 'HNL'],
  'HU': ['USD', 'HUF'],
  'IS': ['USD', 'ISK'],
  'IM': ['USD', 'GBP'],
  'JM': ['USD', 'JMD'],
  'JE': ['USD', 'GBP'],
  'KZ': ['USD', 'KZT'],
  'KI': ['USD', 'AUD'],
  'XK': ['USD', 'EUR'],
  'KG': ['USD', 'KGS'],
  'LA': ['USD', 'LAK'],
  'LV': ['USD', 'EUR'],
  'LS': ['USD', 'LSL'],
  'LR': ['USD', 'LRD'],
  'LI': ['USD', 'CHF'],
  'LT': ['USD', 'EUR'],
  'LU': ['USD', 'EUR'],
  'MO': ['USD', 'MOP'],
  'MG': ['USD', 'MGA'],
  'MW': ['USD', 'MWK'],
  'MV': ['USD', 'MVR'],
  'ML': ['USD', 'XOF'],
  'MT': ['USD', 'EUR'],
  'MH': ['USD'],
  'MQ': ['USD', 'EUR'],
  'MU': ['USD', 'MUR'],
  'YT': ['USD', 'EUR'],
  'FM': ['USD'],
  'MD': ['USD', 'MDL'],
  'MC': ['USD', 'EUR'],
  'MN': ['USD', 'MNT'],
  'ME': ['USD', 'EUR'],
  'MS': ['USD', 'XCD'],
  'MZ': ['USD', 'MZN'],
  'MM': ['USD', 'MMK'],
  'NA': ['USD', 'NAD'],
  'NR': ['USD', 'AUD'],
  'NC': ['USD', 'XPF'],
  'NI': ['USD', 'NIO'],
  'NE': ['USD', 'XOF'],
  'NU': ['USD', 'NZD'],
  'NF': ['USD', 'AUD'],
  'KP': ['USD', 'KPW'],
  'MK': ['USD', 'MKD'],
  'MP': ['USD'],
  'PW': ['USD'],
  'PA': ['USD', 'PAB'],
  'PG': ['USD', 'PGK'],
  'PY': ['USD', 'PYG'],
  'PR': ['USD'],
  'CG': ['USD', 'XAF'],
  'RW': ['USD', 'RWF'],
  'RE': ['USD', 'EUR'],
  'BL': ['USD', 'EUR'],
  'SH': ['USD', 'SHP'],
  'MF': ['USD', 'EUR'],
  'PM': ['USD', 'EUR'],
  'WS': ['USD', 'WST'],
  'SM': ['USD', 'EUR'],
  'SN': ['USD', 'XOF'],
  'RS': ['USD', 'RSD'],
  'SC': ['USD', 'SCR'],
  'SL': ['USD', 'SLE'],
  'SX': ['USD', 'XCG'],
  'SK': ['USD', 'EUR'],
  'SI': ['USD', 'EUR'],
  'SB': ['USD', 'SBD'],
  'SS': ['USD', 'SSP'],
  'KN': ['USD', 'XCD'],
  'LC': ['USD', 'XCD'],
  'VC': ['USD', 'XCD'],
  'SR': ['USD', 'SRD'],
  'SJ': ['USD', 'NOK'],
  'ST': ['USD', 'STN'],
  'TJ': ['USD', 'TJS'],
  'TG': ['USD', 'XOF'],
  'TK': ['USD', 'NZD'],
  'TO': ['USD', 'TOP'],
  'TT': ['USD', 'TTD'],
  'TM': ['USD', 'TMT'],
  'TC': ['USD'],
  'TV': ['USD', 'AUD'],
  'VI': ['USD'],
  'UG': ['USD', 'UGX'],
  'UY': ['USD', 'UYU'],
  'UZ': ['USD', 'UZS'],
  'VU': ['USD', 'VUV'],
  'VA': ['USD', 'EUR'],
  'VE': ['USD', 'VES'],
  'WF': ['USD', 'XPF'],
  'ZM': ['USD', 'ZMW'],
  'ZW': ['USD', 'ZWG'],
  'AX': ['USD', 'EUR'],
};

/// Default currencies for a country (falls back to the global defaults for
/// unknown ISO codes).
List<String> defaultCurrenciesForCountry(String iso) =>
    countryDefaultCurrencies[iso.trim().toUpperCase()] ?? defaultEnabledCurrencies;

/// Saves the country's defaults for [userId] ONLY when they never customized
/// their set (no saved value). Safe to call on every phone save.
Future<void> ensureCountryDefaults(String iso, [String userId = '']) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getStringList(_currencyKey(userId)) != null) return;
    await saveEnabledCurrencies(defaultCurrenciesForCountry(iso).toSet(), userId);
  } catch (_) {}
}

/// Returns the per-user SharedPreferences key used to store the enabled set.
///
/// The key is scoped by the current user's id so that currency preferences
/// stay private to each account. When no user is signed in the global key is
/// used as a fallback (e.g. pre-login screens).
String _currencyKey(String userId) {
  final scope = userId.trim().isEmpty ? 'global' : userId;
  return 'enabled_currencies_$scope';
}

/// Preferred default currency for forms and displays: USD whenever it is
/// among the user's enabled set, otherwise the first enabled code (sorted
/// for stability), else USD as a last resort. Never throws.
Future<String> resolveDefaultCurrency([String userId = '']) async {
  try {
    final enabled = await loadEnabledCurrencies(userId);
    if (enabled.contains('USD')) return 'USD';
    if (enabled.isNotEmpty) {
      final sorted = enabled.toList()..sort();
      return sorted.first;
    }
  } catch (_) {}
  return 'USD';
}

/// Reads the user's enabled currencies from preferences.
/// Falls back to the default four when nothing was saved yet.
Future<Set<String>> loadEnabledCurrencies([String userId = '']) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getStringList(_currencyKey(userId));
  if (saved != null && saved.isNotEmpty) return saved.toSet();
  return defaultEnabledCurrencies.toSet();
}

/// Persists the enabled currencies for the given user.
Future<void> saveEnabledCurrencies(Set<String> currencies, [String userId = '']) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(_currencyKey(userId), currencies.toList());
}

/// Returns the enabled subset of a list of currency codes for the user.
Future<List<String>> filterEnabled(List<String> codes, [String userId = '']) async {
  final enabled = await loadEnabledCurrencies(userId);
  return codes.where(enabled.contains).toList();
}

Future<bool> isCurrencyEnabled(String code, [String userId = '']) async {
  final enabled = await loadEnabledCurrencies(userId);
  return enabled.contains(code);
}

/// Riverpod provider that resolves to the enabled currency set for the
/// currently signed-in user. It re-evaluates when the user changes.
final enabledCurrenciesProvider = FutureProvider.autoDispose<Set<String>>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  return loadEnabledCurrencies(userId);
});
