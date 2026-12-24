import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/switchers.dart';
import '../widgets/ui.dart';
import 'bank_change.dart';
import 'shell.dart';
import 'location.dart';
import 'sara.dart';
import 'training.dart';
import 'team.dart';

class SettingsTab extends ConsumerWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final p = s.partner;
    final lang = ref.watch(localeProvider);
    Widget item(HIcon icon, String label, VoidCallback onTap, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Box(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: onTap,
            child: Row(children: [
              Ic(icon, color: color ?? context.fy.text),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: color))),
              Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: context.fy.text3),
            ]),
          ),
        );
    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.only(bottom: 110), children: [
        TabHeader(ref.tr('account')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Box(
              child: Row(children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: Fy.primary,
                  child: Text(str(p['full_name'], '?').characters.first,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(p['full_name']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    Text(str(p['phone']), textDirection: TextDirection.ltr, style: TextStyle(color: context.fy.text2)),
                    Text('${ref.tr('yourCode')}: ${str(p['code'])} · ${ref.tr('memberSince')} ${fmtDate(date(p['approved_at']), lang)}',
                        style: TextStyle(color: context.fy.text3, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            Box(padding: const EdgeInsets.all(12), child: const LanguageThemeRow()),
            const SizedBox(height: 14),
            // Owner 22-12c: Sara (his own trainer) and the training videos.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Box(
                key: const ValueKey('open-sara'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaraScreen())),
                child: Row(children: [
                  const SaraFace(size: 46, online: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ref.tr('sara'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      Text(ref.tr('saraEntrySub'), style: TextStyle(color: context.fy.text2, fontSize: 12)),
                    ]),
                  ),
                  Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: context.fy.text3),
                ]),
              ),
            ),
            if (s.me['tutorials'] == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Box(
                key: const ValueKey('open-training'),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TrainingScreen())),
                child: Row(children: [
                  const Ic(HugeIcons.strokeRoundedPlayCircle, color: Fy.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ref.tr('training'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(ref.tr('trainingEntrySub'), style: TextStyle(color: context.fy.text2, fontSize: 12)),
                    ]),
                  ),
                  Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: context.fy.text3),
                ]),
              ),
            ),
            // Owner 21-12: his team, its levels and what each member keeps.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Box(
                key: const ValueKey('open-team'),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TeamScreen())),
                child: Row(children: [
                  const Ic(HugeIcons.strokeRoundedUserGroup, color: Fy.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ref.tr('team'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(ref.tr('teamCount', {'n': '${num0(map(s.me['team'])['size']).toInt()}'}), style: TextStyle(color: context.fy.text2, fontSize: 12)),
                    ]),
                  ),
                  Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: context.fy.text3),
                ]),
              ),
            ),
            // Owner 21-12b: where he works (country, governorate, areas).
            if (map(s.me['location']).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LocationSummary(
                  key: const ValueKey('open-location'),
                  location: map(s.me['location']),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LocationScreen())),
                ),
              )
            else
              item(HugeIcons.strokeRoundedLocation05, ref.tr('geoMine'), () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LocationScreen()))),
            // Owner 24-12c: his bank changes only by a request the administration approves.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Box(
                key: const ValueKey('open-bank-change'),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankChangeScreen())),
                child: Row(children: [
                  const Ic(HugeIcons.strokeRoundedBank, color: Fy.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ref.tr('bankChange'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        ref.tr(switch (str(map(s.me['bank_request'])['status'])) {
                          'pending' => 'bankPending',
                          'rejected' => 'bankRefused',
                          _ => 'bankChangeSub',
                        }),
                        style: TextStyle(
                            fontSize: 12,
                            color: switch (str(map(s.me['bank_request'])['status'])) {
                              'pending' => Fy.warning,
                              'rejected' => Fy.danger,
                              _ => context.fy.text2,
                            }),
                      ),
                    ]),
                  ),
                  Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: context.fy.text3),
                ]),
              ),
            ),
            item(HugeIcons.strokeRoundedLogout03, ref.tr('logout'), () async {
              if (await ask(context, ref.tr('logout'), ref.tr('logoutQ'), ok: ref.tr('logout'), cancel: ref.tr('cancel'), danger: true)) {
                ref.read(tabProvider.notifier).state = 0;
                await ref.read(sessionProvider.notifier).signOut();
              }
            }, color: Fy.danger),
            const SizedBox(height: 8),
            Center(child: Text('FYONA Partners', style: TextStyle(color: context.fy.text3, fontSize: 12))),
          ]),
        ),
      ]),
    );
  }
}
