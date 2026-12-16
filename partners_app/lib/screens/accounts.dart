import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';

/// Receiving accounts + the payout methods the administration enabled.
final accountsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return map(await ref.watch(apiProvider).get('/partners/accounts'));
});

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(accountsProvider);
    final lang = ref.watch(localeProvider);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('payoutAccounts'))),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Fy.primary,
        foregroundColor: Colors.white,
        onPressed: () async {
          await editAccount(context, ref);
          ref.invalidate(accountsProvider);
        },
        icon: const Icon(Icons.add),
        label: Text(ref.tr('addAccount'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: v.when(
        loading: () => const Loading(),
        error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(accountsProvider), retryLabel: ref.tr('retry')),
        data: (d) {
          final items = maps(d['items']);
          if (items.isEmpty) return Empty(ref.tr('noAccounts'), icon: HugeIcons.strokeRoundedBank);
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 100),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final a = items[i];
              final off = a['method_enabled'] != true;
              return Opacity(
                opacity: off ? .6 : 1,
                child: Box(
                  onTap: () async {
                    await editAccount(context, ref, current: a);
                    ref.invalidate(accountsProvider);
                  },
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: Fy.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
                      child: const Center(child: Ic(HugeIcons.strokeRoundedBank, color: Fy.primary)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(
                            child: Text('${str(a[lang == 'en' ? 'method_en' : 'method_ar'])} · ${str(a['provider_name'])}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          if (a['is_default'] == true) ...[const SizedBox(width: 6), Chip2(ref.tr('default'), color: Fy.success)],
                          if (off) ...[const SizedBox(width: 6), Chip2(ref.tr('methodOff'), color: Fy.warning)],
                        ]),
                        Text(str(a['holder_name']), style: TextStyle(color: context.fy.text2)),
                        Text(str(a['account_no']), textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    Ic(HugeIcons.strokeRoundedEdit02, size: 18, color: context.fy.text3),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Add or edit a receiving account (method, bank/wallet, recipient, number).
Future<void> editAccount(BuildContext context, WidgetRef ref, {Map<String, dynamic>? current}) async {
  Map<String, dynamic> data;
  try {
    data = await ref.read(accountsProvider.future);
  } catch (e) {
    if (context.mounted) toast(context, '$e', error: true);
    return;
  }
  if (!context.mounted) return;
  final methods = maps(data['methods']);
  final lang = ref.read(localeProvider);
  final provider = TextEditingController(text: str(current?['provider_name']));
  final holder = TextEditingController(text: str(current?['holder_name']));
  final number = TextEditingController(text: str(current?['account_no']));
  String? method = current != null && methods.any((m) => m['id'] == current['method'])
      ? str(current['method'])
      : (methods.isEmpty ? null : str(methods.first['id']));
  var isDefault = current?['is_default'] == true;
  var busy = false;
  await sheet(context, title: ref.tr(current == null ? 'addAccount' : 'edit'), builder: (c) {
    return StatefulBuilder(builder: (c, set) {
      Future<void> save() async {
        if (method == null || provider.text.trim().isEmpty || holder.text.trim().length < 2 || number.text.trim().length < 3) {
          toast(c, ref.tr('fillAll'), error: true);
          return;
        }
        set(() => busy = true);
        final body = {
          'method': method,
          'provider_name': provider.text.trim(),
          'holder_name': holder.text.trim(),
          'account_no': number.text.trim(),
          'is_default': isDefault,
        };
        try {
          final api = ref.read(apiProvider);
          if (current == null) {
            await api.post('/partners/accounts', body);
          } else {
            await api.put('/partners/accounts/${current['id']}', body);
          }
          if (c.mounted) Navigator.pop(c);
        } on ApiError catch (e) {
          if (c.mounted) toast(c, e.message, error: true);
        } finally {
          if (c.mounted) set(() => busy = false);
        }
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ref.tr('method'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in methods)
            Pill(str(m[lang == 'en' ? 'en' : 'ar']), on: method == m['id'], onTap: () => set(() {
                  method = str(m['id']);
                  if (provider.text.trim().isEmpty) provider.text = str(m[lang == 'en' ? 'en' : 'ar']);
                })),
        ]),
        const SizedBox(height: 14),
        TextField(controller: provider, decoration: InputDecoration(labelText: ref.tr('providerName'))),
        const SizedBox(height: 12),
        TextField(controller: holder, decoration: InputDecoration(labelText: ref.tr('holderName'))),
        const SizedBox(height: 12),
        TextField(controller: number, textDirection: TextDirection.ltr, keyboardType: TextInputType.text,
            decoration: InputDecoration(labelText: ref.tr('accountNo'))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeTrackColor: Fy.primary,
          value: isDefault,
          onChanged: (v) => set(() => isDefault = v),
          title: Text(ref.tr('makeDefault')),
        ),
        const SizedBox(height: 6),
        Btn(ref.tr('save'), busy: busy, onPressed: save),
        if (current != null) ...[
          const SizedBox(height: 8),
          Btn(ref.tr('delete'), kind: BtnKind.danger, onPressed: busy
              ? null
              : () async {
                  if (!await ask(c, ref.tr('delete'), ref.tr('deleteAccountQ'), ok: ref.tr('delete'), cancel: ref.tr('cancel'), danger: true)) return;
                  try {
                    await ref.read(apiProvider).delete('/partners/accounts/${current['id']}');
                    if (c.mounted) Navigator.pop(c);
                  } on ApiError catch (e) {
                    if (c.mounted) toast(c, e.message, error: true);
                  }
                }),
        ],
      ]);
    });
  });
  provider.dispose();
  holder.dispose();
  number.dispose();
}
