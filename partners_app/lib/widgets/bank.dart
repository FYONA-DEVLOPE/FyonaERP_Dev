import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// The two banks a marketer can receive his money in (owner 16-12b).
const kBanks = ['jaib', 'kuraimi'];

String bankName(String id, bool ar) => switch (id) {
      'jaib' => ar ? 'جيب' : 'Jaib',
      'kuraimi' => ar ? 'الكريمي' : 'Al-Kuraimi',
      _ => id,
    };

String bankLogo(String id) => 'assets/images/banks/${id == 'kuraimi' ? 'kuraimi' : 'jaib'}.jpg';

class BankLogo extends StatelessWidget {
  const BankLogo(this.id, {super.key, this.size = 40});
  final String id;
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * .28),
        child: Image.asset(bankLogo(id), width: size, height: size, fit: BoxFit.cover),
      );
}

/// Sign-up: choose ONE bank — two tiles side by side.
class BankChoice extends StatelessWidget {
  const BankChoice({super.key, required this.value, required this.onChanged, required this.ar});
  final String? value;
  final ValueChanged<String> onChanged;
  final bool ar;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Row(children: [
      for (final b in kBanks) ...[
        if (b != kBanks.first) const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            key: ValueKey('bank-$b'),
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(b);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              decoration: BoxDecoration(
                color: value == b ? Fy.primary.withValues(alpha: p.dark ? .22 : .08) : p.surface2,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: value == b ? Fy.primary : p.border, width: value == b ? 1.6 : 1),
              ),
              child: Row(children: [
                BankLogo(b, size: 34),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(bankName(b, ar), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, color: value == b ? Fy.primary : p.text)),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: value == b ? 1 : 0,
                  child: const Icon(Icons.check_circle, color: Fy.primary, size: 18),
                ),
              ]),
            ),
          ),
        ),
      ],
    ]);
  }
}
