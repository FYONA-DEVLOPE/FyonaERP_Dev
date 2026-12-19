import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// Phone entry like the FYONA users app (owner 17-12): the country's flag and
/// dialling code on the left, then the number. Offline country data.

final List<Country> kAllCountries = CountryService()
    .getAll()
    // Owner 19-12: Israel is not listed anywhere in FYONA (Palestine is).
    .where((c) => c.phoneCode.isNotEmpty && c.countryCode != 'WW' && c.countryCode != 'IL')
    .toList(growable: false);

Country countryByCode(String? code) => (code?.toUpperCase() == 'IL' ? null : CountryService().findByCode(code)) ?? CountryService().findByCode('YE') ?? kAllCountries.first;

/// The phone's region when known, else Yemen.
Country defaultCountry() {
  String? region;
  try {
    region = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
  } catch (_) {}
  return countryByCode(region);
}

/// country_picker's Arabic table has a rotated block (same fixes as the users app).
const Map<String, String> _arFixes = {
  'AT': 'النمسا',
  'AU': 'أستراليا',
  'CA': 'كندا',
  'CM': 'الكاميرون',
  'KH': 'كمبوديا',
  'CV': 'الرأس الأخضر',
  'SX': 'سينت مارتن (هولندا)',
};

String countryName(Country c, String lang) {
  if (lang == 'ar' && _arFixes[c.countryCode] != null) return _arFixes[c.countryCode]!;
  try {
    final n = CountryLocalizations(Locale(lang)).countryName(countryCode: c.countryCode);
    if (n != null && n.isNotEmpty) return n;
  } catch (_) {}
  return c.name;
}

String digitsOnly(String raw) {
  final b = StringBuffer();
  for (final r in raw.runes) {
    if (r >= 0x30 && r <= 0x39) {
      b.writeCharCode(r);
    } else if (r >= 0x660 && r <= 0x669) {
      b.writeCharCode(0x30 + r - 0x660);
    } else if (r >= 0x6F0 && r <= 0x6F9) {
      b.writeCharCode(0x30 + r - 0x6F0);
    }
  }
  return b.toString();
}

class PhoneController extends ChangeNotifier {
  PhoneController({Country? country}) : _country = country ?? defaultCountry() {
    text.addListener(_onText);
  }

  final text = TextEditingController();
  Country _country;
  bool _adjusting = false;

  Country get country => _country;
  set country(Country c) {
    _country = c;
    notifyListeners();
  }

  void _onText() {
    if (_adjusting) return;
    // A pasted international number (+967… / 00967…) picks its country.
    final t = text.text.trim();
    String? d;
    if (t.startsWith('+')) {
      d = digitsOnly(t);
    } else if (digitsOnly(t).startsWith('00')) {
      d = digitsOnly(t).substring(2);
    }
    if (d != null && d.length >= 8) {
      Country? best;
      for (final c in kAllCountries) {
        if (d.startsWith(c.phoneCode) && (best == null || c.phoneCode.length > best.phoneCode.length)) best = c;
      }
      if (best != null) {
        _adjusting = true;
        _country = best;
        final rest = d.substring(best.phoneCode.length);
        text.value = TextEditingValue(text: rest, selection: TextSelection.collapsed(offset: rest.length));
        _adjusting = false;
      }
    }
    notifyListeners();
  }

  String get national {
    var d = digitsOnly(text.text);
    if (d.startsWith('0') && !const {'IT', 'SM', 'VA'}.contains(_country.countryCode)) d = d.replaceFirst(RegExp(r'^0+'), '');
    return d;
  }

  String get e164 => '+${_country.phoneCode}$national';
  bool get valid => national.length >= 6 && national.length <= 13 && _country.phoneCode.length + national.length <= 15;

  @override
  void dispose() {
    text.removeListener(_onText);
    text.dispose();
    super.dispose();
  }
}

class PhoneField extends StatelessWidget {
  const PhoneField({super.key, required this.controller, required this.label, required this.lang, this.onSubmitted, this.action = TextInputAction.next});
  final PhoneController controller;
  final String label, lang;
  final VoidCallback? onSubmitted;
  final TextInputAction action;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller.country;
        return Directionality(
          // numbers read left to right, also in Arabic: the country sits on the left
          textDirection: TextDirection.ltr,
          child: TextField(
            key: const ValueKey('phone-input'),
            controller: controller.text,
            keyboardType: TextInputType.phone,
            textInputAction: action,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+٠-٩۰-۹ \-]')), LengthLimitingTextInputFormatter(20)],
            onSubmitted: (_) => onSubmitted?.call(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: .6),
            decoration: InputDecoration(
              labelText: label,
              hintText: c.example.isNotEmpty ? c.example : null,
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 6, right: 4),
                child: TextButton(
                  key: const ValueKey('country-button'),
                  onPressed: () async {
                    FocusScope.of(context).unfocus();
                    final picked = await showCountrySheet(context, selected: c, lang: lang);
                    if (picked != null) controller.country = picked;
                  },
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 40), foregroundColor: p.text),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(c.flagEmoji, style: const TextStyle(fontSize: 22, height: 1.15)),
                    const SizedBox(width: 6),
                    Text('+${c.phoneCode}', key: const ValueKey('dial-code'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    Icon(Icons.arrow_drop_down, size: 20, color: p.text2),
                    Container(width: 1, height: 24, color: p.border, margin: const EdgeInsets.only(left: 4)),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<Country?> showCountrySheet(BuildContext context, {Country? selected, required String lang}) => showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.fy.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _CountrySheet(selected: selected, lang: lang),
    );

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({this.selected, required this.lang});
  final Country? selected;
  final String lang;
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final q = _q.trim().toLowerCase();
    final qd = digitsOnly(q);
    final items = kAllCountries.where((c) {
      if (q.isEmpty) return true;
      if (qd.isNotEmpty && c.phoneCode.startsWith(qd)) return true;
      return countryName(c, widget.lang).toLowerCase().contains(q) || c.name.toLowerCase().contains(q) || c.countryCode.toLowerCase() == q;
    }).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(children: [
          const SizedBox(height: 10),
          Container(width: 42, height: 4, decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(9))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              key: const ValueKey('country-search'),
              autofocus: false,
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: widget.lang == 'en' ? 'Country or code' : 'ابحث عن الدولة أو الرمز'),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final c = items[i];
                final sel = c.countryCode == widget.selected?.countryCode;
                return ListTile(
                  key: ValueKey('country-${c.countryCode}'),
                  leading: Text(c.flagEmoji, style: const TextStyle(fontSize: 26)),
                  title: Text(countryName(c, widget.lang), style: TextStyle(fontWeight: sel ? FontWeight.w900 : FontWeight.w600, color: sel ? Fy.primary : p.text)),
                  trailing: Text('+${c.phoneCode}', textDirection: TextDirection.ltr,
                      style: TextStyle(fontWeight: FontWeight.w800, color: sel ? Fy.primary : p.text2)),
                  onTap: () => Navigator.of(context).pop(c),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
