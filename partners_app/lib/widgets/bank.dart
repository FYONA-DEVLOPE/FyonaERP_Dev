import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

/// The marketer's bank: typed by the administration when it approves him
/// (owner 17-12). A known bank shows its logo, any other one its initial.

String bankName(String id, bool ar) => switch (id) {
      'jaib' => ar ? 'جيب' : 'Jaib',
      'kuraimi' => ar ? 'الكريمي' : 'Al-Kuraimi',
      _ => id,
    };

/// Display name of a bank map {method, name, …}.
String bankTitle(Map<String, dynamic> bank, bool ar) {
  final name = str(bank['name']);
  return name.isNotEmpty ? name : bankName(str(bank['method']), ar);
}

/// A logo we have for this bank, else null.
String? bankLogoOf(Map<String, dynamic> bank) {
  final key = '${str(bank['method'])} ${str(bank['name'])}'.toLowerCase();
  if (key.contains('jaib') || key.contains('جيب')) return 'assets/images/banks/jaib.jpg';
  if (key.contains('kuraimi') || key.contains('كريمي')) return 'assets/images/banks/kuraimi.jpg';
  return null;
}

class BankLogo extends StatelessWidget {
  const BankLogo(this.bank, {super.key, this.size = 40});
  final Map<String, dynamic> bank;
  final double size;
  @override
  Widget build(BuildContext context) {
    final logo = bankLogoOf(bank);
    final r = BorderRadius.circular(size * .28);
    if (logo != null) {
      return ClipRRect(borderRadius: r, child: Image.asset(logo, width: size, height: size, fit: BoxFit.cover));
    }
    final name = bankTitle(bank, true).trim();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Colors.white, Color(0xFFF2E6E9)]),
      ),
      alignment: Alignment.center,
      child: name.isEmpty
          ? Icon(Icons.account_balance, color: Fy.primary, size: size * .55)
          : Text(name.characters.first,
              style: TextStyle(color: Fy.primary, fontWeight: FontWeight.w900, fontSize: size * .5, height: 1.1)),
    );
  }
}
