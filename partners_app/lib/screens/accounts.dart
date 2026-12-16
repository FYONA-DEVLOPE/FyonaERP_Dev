import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/currencies.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/bank.dart';
import '../widgets/ui.dart';

/// {bank: {method, account_no, holder_name}, currencies: [USD, SAR…]}
final accountsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return map(await ref.watch(apiProvider).get('/partners/accounts'));
});

/// Adds a currency to his bank (any world currency, like the users app).
Future<bool> addCurrency(BuildContext context, WidgetRef ref, List<String> have) async {
  final ar = ref.read(localeProvider) != 'en';
  final picked = await sheet<String>(context, title: ref.tr('addCurrency'), builder: (c) => _CurrencyPicker(have: have, ar: ar));
  if (picked == null) return false;
  try {
    await ref.read(apiProvider).post('/partners/wallets', {'currency': picked});
    HapticFeedback.mediumImpact();
    ref.invalidate(accountsProvider);
    await ref.read(sessionProvider.notifier).reload();
    return true;
  } on ApiError catch (e) {
    if (context.mounted) toast(context, e.message, error: true);
    return false;
  }
}

class _CurrencyPicker extends StatefulWidget {
  const _CurrencyPicker({required this.have, required this.ar});
  final List<String> have;
  final bool ar;
  @override
  State<_CurrencyPicker> createState() => _CurrencyPickerState();
}

class _CurrencyPickerState extends State<_CurrencyPicker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final names = widget.ar ? kCurrencyAr : kCurrencyEn;
    final q = _q.trim().toLowerCase();
    final list = [
      for (final e in names.entries)
        if (e.key != 'YER_NEW' &&
            !widget.have.contains(e.key) &&
            (q.isEmpty || e.key.toLowerCase().contains(q) || e.value.toLowerCase().contains(q)))
          e,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .62,
      child: Column(children: [
        TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: widget.ar ? 'ابحث عن عملة' : 'Search a currency'),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) => ListTile(
              dense: true,
              leading: CurBadge(list[i].key),
              title: Text(list[i].value, style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => Navigator.of(c).pop(list[i].key),
            ),
          ),
        ),
      ]),
    );
  }
}

class CurBadge extends StatelessWidget {
  const CurBadge(this.code, {super.key});
  final String code;
  @override
  Widget build(BuildContext context) => Container(
        width: 60,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: Fy.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
        child: Text(curLabel(code), textAlign: TextAlign.center, maxLines: 1,
            style: const TextStyle(fontWeight: FontWeight.w900, color: Fy.primary, fontSize: 11.5)),
      );
}

/// «بنكي»: his ONE bank (chosen on the sign-up form, changed only by the
/// administration) and the currencies inside it.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(accountsProvider);
    final ar = ref.watch(localeProvider) != 'en';
    final bal = map(ref.watch(sessionProvider).me['balances']);
    final byCur = {for (final c in maps(bal['currencies'])) str(c['currency']): c};
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('myBank'))),
      body: v.when(
        loading: () => const Loading(),
        error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(accountsProvider), retryLabel: ref.tr('retry')),
        data: (d) {
          final bank = map(d['bank']);
          final curs = [for (final c in (d['currencies'] as List? ?? const [])) c.toString()];
          return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 30), children: [
            if (bank.isEmpty)
              Empty(ref.tr('noBank'), icon: HugeIcons.strokeRoundedBank)
            else
              Box(
                child: Row(children: [
                  BankLogo(str(bank['method']), size: 54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(bankName(str(bank['method']), ar), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text(str(bank['account_no']), textDirection: TextDirection.ltr,
                          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                      Text(str(bank['holder_name']), style: TextStyle(color: context.fy.text2, fontSize: 12.5)),
                    ]),
                  ),
                ]),
              ),
            const SizedBox(height: 6),
            Text(ref.tr('bankByAdmin'), style: TextStyle(color: context.fy.text3, fontSize: 11.5)),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Text(ref.tr('currencies'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
              TextButton.icon(
                key: const ValueKey('add-currency'),
                onPressed: () => addCurrency(context, ref, curs),
                icon: const Icon(Icons.add),
                label: Text(ref.tr('addCurrency')),
              ),
            ]),
            if (curs.isEmpty) Empty(ref.tr('noCurrencies'), icon: HugeIcons.strokeRoundedMoney03),
            for (final c in curs)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Box(
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  child: Row(children: [
                    CurBadge(c),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(currencyName(c, ar), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(fmtMoney(num0(byCur[c]?['available']), c), style: TextStyle(color: context.fy.text2, fontSize: 12.5)),
                      ]),
                    ),
                    IconButton(
                      tooltip: ref.tr('delete'),
                      icon: Ic(HugeIcons.strokeRoundedDelete02, color: context.fy.text3, size: 20),
                      onPressed: () async {
                        if (!await ask(context, ref.tr('removeCurrency'), currencyName(c, ar), ok: ref.tr('delete'), cancel: ref.tr('cancel'))) {
                          return;
                        }
                        try {
                          await ref.read(apiProvider).delete('/partners/wallets/$c');
                          ref.invalidate(accountsProvider);
                          await ref.read(sessionProvider.notifier).reload();
                        } on ApiError catch (e) {
                          if (context.mounted) toast(context, e.message, error: true);
                        }
                      },
                    ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
