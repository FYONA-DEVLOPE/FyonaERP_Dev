import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/bank.dart';
import '../widgets/ui.dart';

/// «طلب تغيير البنك» (owner 24-12c): the marketer writes the recipient's
/// name, the bank account's name, its number and why; the administration
/// decides. Approved → his bank changes by itself on both sides. Refused →
/// nothing changes and he reads the reason, if one was written.
class BankChangeScreen extends ConsumerStatefulWidget {
  const BankChangeScreen({super.key});
  @override
  ConsumerState<BankChangeScreen> createState() => _BankChangeScreenState();
}

class _BankChangeScreenState extends ConsumerState<BankChangeScreen> {
  final _holder = TextEditingController(), _bank = TextEditingController(), _no = TextEditingController(), _why = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The latest state (a decision may have come while the app was closed).
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(sessionProvider.notifier).reload());
  }

  @override
  void dispose() {
    for (final c in [_holder, _bank, _no, _why]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final holder = _holder.text.trim(), bank = _bank.text.trim(), no = _no.text.replaceAll(RegExp(r'\s'), ''), why = _why.text.trim();
    String? bad;
    if (holder.length < 3) {
      bad = 'bankNeedHolder';
    } else if (bank.length < 2) {
      bad = 'bankNeedName';
    } else if (!RegExp(r'^[0-9A-Za-z+\-]{3,64}$').hasMatch(no)) {
      bad = 'bankNeedNo';
    } else if (why.length < 3) {
      bad = 'bankNeedWhy';
    }
    if (bad != null) return setState(() => _error = ref.tr(bad!));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).post('/partners/me/bank-request', {'holder_name': holder, 'bank_name': bank, 'account_no': no, 'reason': why});
      await ref.read(sessionProvider.notifier).reload();
      if (!mounted) return;
      for (final c in [_holder, _bank, _no, _why]) {
        c.clear();
      }
      toast(context, ref.tr('bankSent'));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final p = context.fy;
    final ar = ref.watch(localeProvider) != 'en';
    final lang = ref.watch(localeProvider);
    final bank = map(s.partner['bank']);
    final req = map(s.me['bank_request']);
    final waiting = str(req['status']) == 'pending', refused = str(req['status']) == 'rejected';
    return Scaffold(
      appBar: AppBar(title: FittedBox(fit: BoxFit.scaleDown, child: Text(ref.tr('bankChange')))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 30), children: [
              Box(
                child: Row(children: [
                  BankLogo(bank, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ref.tr('bankCurrent'), style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
                      Text(bank.isEmpty ? ref.tr('noBank') : bankTitle(bank, ar), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      if (bank.isNotEmpty)
                        Text('${str(bank['holder_name'])} · ${str(bank['account_no'], '—')}',
                            style: TextStyle(color: p.text2, fontSize: 12.5)),
                    ]),
                  ),
                ]),
              ),
              if (waiting || refused) ...[
                const SizedBox(height: 12),
                Box(
                  key: ValueKey('bank-request-${str(req['status'])}'),
                  color: (waiting ? Fy.warning : Fy.danger).withValues(alpha: .1),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Ic(waiting ? HugeIcons.strokeRoundedClock01 : HugeIcons.strokeRoundedCancelCircle, color: waiting ? Fy.warning : Fy.danger, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(ref.tr(waiting ? 'bankWaiting' : 'bankRefused'),
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: waiting ? Fy.warning : Fy.danger)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    KV(ref.tr('bankHolder'), str(req['holder_name'])),
                    KV(ref.tr('bankName'), str(req['bank_name'])),
                    KV(ref.tr('bankNo'), str(req['account_no']), ltr: true),
                    KV(ref.tr('bankSentAt'), fmtDateTime(date(req['created_at']), lang)),
                    if (refused) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(ref.tr('bankRefuseReason'), style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(str(req['note']).isEmpty ? ref.tr('bankNoReason') : str(req['note']), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.7)),
                        ]),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(ref.tr('bankWaitingHint'), style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.6)),
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: 18),
              Text(ref.tr(waiting ? 'bankReplace' : 'bankNew'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const SizedBox(height: 4),
              Text(ref.tr('bankHint'), style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.6)),
              const SizedBox(height: 14),
              TextField(key: const ValueKey('bank-holder'), controller: _holder, maxLength: 120, textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: ref.tr('bankHolder'), counterText: '')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('bank-name'), controller: _bank, maxLength: 120, textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: ref.tr('bankName'), counterText: '')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('bank-no'), controller: _no, maxLength: 64, textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.visiblePassword, textInputAction: TextInputAction.next,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z+\- ]'))],
                  decoration: InputDecoration(labelText: ref.tr('bankNo'), counterText: '')),
              const SizedBox(height: 12),
              TextField(key: const ValueKey('bank-why'), controller: _why, maxLength: 600, minLines: 3, maxLines: 6,
                  decoration: InputDecoration(labelText: ref.tr('bankWhy'), alignLabelWithHint: true)),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(_error!, key: const ValueKey('bank-error'), style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w800)),
                ),
              const SizedBox(height: 12),
              Btn(ref.tr('bankSend'), key: const ValueKey('bank-send'), busy: _busy, icon: HugeIcons.strokeRoundedSent, onPressed: _send),
            ]),
          ),
        ),
      ),
    );
  }
}
