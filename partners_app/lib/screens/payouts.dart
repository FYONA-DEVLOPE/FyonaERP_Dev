import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'accounts.dart';

final payoutsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final d = map(await ref.watch(apiProvider).get('/partners/payouts', query: {'limit': 100}));
  return maps(d['items']);
});

Color payoutColor(String s) => switch (s) {
      'paid' => Fy.success,
      'approved' => Fy.info,
      'rejected' => Fy.danger,
      _ => Fy.warning,
    };

/// «طلب صرف المستحقات»: all or part of the available balance (in USD),
/// to one of the marketer's receiving accounts. The amount is held at once.
class PayoutRequestScreen extends ConsumerStatefulWidget {
  const PayoutRequestScreen({super.key});
  @override
  ConsumerState<PayoutRequestScreen> createState() => _PayoutRequestScreenState();
}

class _PayoutRequestScreenState extends ConsumerState<PayoutRequestScreen> {
  final _amount = TextEditingController();
  String? _account;
  bool _busy = false;
  // One key per screen: a double tap or a retry after a lost answer never
  // makes a second request.
  final _idem = 'po-${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _send(double available, double min) async {
    final v = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (v == null || v <= 0 || _account == null) {
      toast(context, ref.tr('fillAll'), error: true);
      return;
    }
    if (!await ask(context, ref.tr('payoutTitle'), ref.tr('payoutConfirm', {'v': fmtUsd(v)}),
        ok: ref.tr('send'), cancel: ref.tr('cancel'))) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).post('/partners/payouts', {'amount_usd': v.toStringAsFixed(2), 'account_id': _account, 'idem_key': _idem});
      HapticFeedback.heavyImpact();
      ref.invalidate(payoutsProvider);
      await ref.read(sessionProvider.notifier).reload();
      if (!mounted) return;
      toast(context, ref.tr('payoutSent'));
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PayoutsScreen()));
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).me;
    final bal = map(me['balances']);
    final available = num0(map(bal['usd'])['available']);
    final min = num0(bal['min_payout_usd']);
    final can = bal['can_request_payout'] == true;
    final accounts = ref.watch(accountsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('payoutTitle'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 30), children: [
        Box(
          color: Fy.primary,
          child: Column(children: [
            Text(ref.tr('available'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(fmtUsd(available), style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
              maps(bal['currencies']).where((c) => num0(c['available']) > 0).map((c) => fmtMoney(num0(c['available']), str(c['currency']))).join('  ·  '),
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Text(ref.tr('minPayout', {'v': fmtUsd(min)}), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(height: 16),
        if (!can)
          Box(child: Text(ref.tr('belowMin', {'v': fmtUsd(min)}), style: const TextStyle(color: Fy.warning, fontWeight: FontWeight.w800)))
        else ...[
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            decoration: InputDecoration(
              labelText: ref.tr('amountUsd'),
              prefixText: '\$ ',
              suffixIcon: TextButton(
                onPressed: () => _amount.text = available.toStringAsFixed(2),
                child: Text(ref.tr('allBalance')),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Text(ref.tr('receiveTo'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            TextButton.icon(
              onPressed: () async {
                await editAccount(context, ref);
                ref.invalidate(accountsProvider);
              },
              icon: const Icon(Icons.add),
              label: Text(ref.tr('addAccount')),
            ),
          ]),
          accounts.when(
            loading: () => const Loading(),
            error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(accountsProvider), retryLabel: ref.tr('retry')),
            data: (d) {
              final items = maps(d['items']).where((a) => a['method_enabled'] == true).toList();
              if (items.isEmpty) return Empty(ref.tr('noAccounts'), icon: HugeIcons.strokeRoundedBank);
              _account ??= str((items.firstWhere((a) => a['is_default'] == true, orElse: () => items.first))['id']);
              final lang = ref.watch(localeProvider);
              return RadioGroup<String>(
                groupValue: _account,
                onChanged: (v) => setState(() => _account = v),
                child: Column(children: [
                  for (final a in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Box(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        onTap: () => setState(() => _account = str(a['id'])),
                        child: RadioListTile<String>(
                          value: str(a['id']),
                          activeColor: Fy.primary,
                          title: Text('${str(a[lang == 'en' ? 'method_en' : 'method_ar'])} · ${str(a['provider_name'])}',
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${str(a['holder_name'])} · ${str(a['account_no'])}'),
                        ),
                      ),
                    ),
                ]),
              );
            },
          ),
          const SizedBox(height: 16),
          Btn(ref.tr('send'), icon: HugeIcons.strokeRoundedMoneySend02, busy: _busy, onPressed: () => _send(available, min)),
        ],
      ]),
    );
  }
}

/// The marketer's payout requests with status, reason and the receipt.
class PayoutsScreen extends ConsumerWidget {
  const PayoutsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(payoutsProvider);
    final lang = ref.watch(localeProvider);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('payouts'))),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Fy.primary,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutRequestScreen())),
        icon: const Ic(HugeIcons.strokeRoundedMoneySend02, color: Colors.white),
        label: Text(ref.tr('requestPayout'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: RefreshIndicator(
        color: Fy.primary,
        onRefresh: () async => ref.invalidate(payoutsProvider),
        child: v.when(
          skipLoadingOnRefresh: true,
          loading: () => ListView(children: const [Loading()]),
          error: (e, _) => ListView(children: [ErrorView('$e', onRetry: () => ref.invalidate(payoutsProvider), retryLabel: ref.tr('retry'))]),
          data: (items) => items.isEmpty
              ? ListView(children: [Empty(ref.tr('noPayouts'), icon: HugeIcons.strokeRoundedMoneySend02)])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 100),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final x = items[i];
                    final st = str(x['status']);
                    final acc = map(x['account']);
                    return Box(
                      onTap: () => _details(context, ref, x),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text(fmtUsd(num0(x['amount_usd'])), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(str(x['ref_no']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr,
                                textAlign: TextAlign.start, style: TextStyle(color: context.fy.text3, fontWeight: FontWeight.w700, fontSize: 12)),
                          ),
                          Chip2(ref.tr('po_$st'), color: payoutColor(st)),
                        ]),
                        const SizedBox(height: 4),
                        Text('${str(acc[lang == 'en' ? 'method_en' : 'method_ar'], str(acc['method']))} · ${str(acc['holder_name'])} · ${str(acc['account_no'])}',
                            style: TextStyle(color: context.fy.text2, fontSize: 12.5)),
                        Text(fmtDateTime(date(x['created_at']), lang), style: TextStyle(color: context.fy.text3, fontSize: 12)),
                        if (str(x['reject_reason']).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('${ref.tr('reason')}: ${x['reject_reason']}', style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700, fontSize: 12.5)),
                          ),
                      ]),
                    );
                  },
                ),
        ),
      ),
    );
  }

  void _details(BuildContext context, WidgetRef ref, Map<String, dynamic> x) {
    final lang = ref.read(localeProvider);
    final st = str(x['status']);
    final acc = map(x['account']);
    sheet(context, title: str(x['ref_no']), builder: (c) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Chip2(ref.tr('po_$st'), color: payoutColor(st))),
        const SizedBox(height: 10),
        Box(
          child: Column(children: [
            KV(ref.tr('amountUsd'), fmtUsd(num0(x['amount_usd'])), strong: true),
            for (final l in maps(x['lines'])) KV(curLabel(str(l['currency'])), fmtMoney(num0(l['amount']), str(l['currency']))),
            KV(ref.tr('method'), str(acc[lang == 'en' ? 'method_en' : 'method_ar'], str(acc['method']))),
            KV(ref.tr('providerName'), str(acc['provider_name'])),
            KV(ref.tr('holderName'), str(acc['holder_name'])),
            KV(ref.tr('accountNo'), str(acc['account_no']), ltr: true),
            KV(ref.tr('date'), fmtDateTime(date(x['created_at']), lang)),
            if (x['paid_at'] != null) KV(ref.tr('po_paid'), fmtDateTime(date(x['paid_at']), lang)),
            if (str(x['admin_note']).isNotEmpty) KV(ref.tr('note'), str(x['admin_note'])),
            if (str(x['reject_reason']).isNotEmpty) KV(ref.tr('reason'), str(x['reject_reason']), color: Fy.danger),
          ]),
        ),
        if (x['has_receipt'] == true) ...[
          const SizedBox(height: 14),
          _Receipt(id: str(x['id'])),
        ],
      ]);
    });
  }
}

class _Receipt extends ConsumerStatefulWidget {
  const _Receipt({required this.id});
  final String id;
  @override
  ConsumerState<_Receipt> createState() => _ReceiptState();
}

class _ReceiptState extends ConsumerState<_Receipt> {
  Uint8List? _bytes;
  bool _busy = false;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final b = await ref.read(apiProvider).bytes('/partners/payouts/${widget.id}/receipt');
      if (mounted) setState(() => _bytes = Uint8List.fromList(b));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes == null) {
      return Column(children: [
        Btn(ref.tr('viewReceipt'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedImage02, busy: _busy, onPressed: _load),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: Fy.danger))),
      ]);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: InteractiveViewer(
        maxScale: 5,
        child: Image.memory(_bytes!, fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Padding(padding: const EdgeInsets.all(16), child: Text('PDF', style: TextStyle(color: context.fy.text2)))),
      ),
    );
  }
}
