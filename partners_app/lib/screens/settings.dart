import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/prefs.dart';
import '../core/session.dart';
import '../core/settings_state.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'accounts.dart';
import 'notifications.dart';
import 'payouts.dart';
import 'shell.dart';

/// Language (AR/EN) + light/dark, used on the sign-in page and in the account.
class LanguageThemeRow extends ConsumerWidget {
  const LanguageThemeRow({super.key, this.compact = false});
  final bool compact;

  Future<void> _lang(WidgetRef ref, String l) async {
    if (ref.read(localeProvider) == l) return;
    HapticFeedback.selectionClick();
    Prefs.language = l;
    ref.read(localeProvider.notifier).state = l;
    if (ref.read(sessionProvider).stage != Stage.signedOut) {
      try {
        await ref.read(apiProvider).put('/partners/me/locale', {'locale': l}); // notifications in this language
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final dark = ref.watch(darkProvider);
    final toggle = SegmentedButton<String>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(selectedBackgroundColor: Fy.primary, selectedForegroundColor: Colors.white, visualDensity: VisualDensity.compact),
      segments: const [ButtonSegment(value: 'ar', label: Text('العربية')), ButtonSegment(value: 'en', label: Text('English'))],
      selected: {lang},
      onSelectionChanged: (s) => _lang(ref, s.first),
    );
    final theme = IconButton.filledTonal(
      tooltip: ref.tr(dark ? 'light' : 'dark'),
      onPressed: () {
        HapticFeedback.selectionClick();
        Prefs.dark = !dark;
        ref.read(darkProvider.notifier).state = !dark;
      },
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: .6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
        child: Ic(dark ? HugeIcons.strokeRoundedSun03 : HugeIcons.strokeRoundedMoon02, key: ValueKey(dark), color: context.fy.text),
      ),
    );
    return Row(mainAxisAlignment: compact ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start, children: [
      toggle,
      if (!compact) const Spacer(),
      theme,
    ]);
  }
}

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
            Box(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: const LanguageThemeRow()),
            const SizedBox(height: 14),
            item(HugeIcons.strokeRoundedMoneySend02, ref.tr('payouts'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutsScreen()))),
            item(HugeIcons.strokeRoundedBank, ref.tr('payoutAccounts'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountsScreen()))),
            item(HugeIcons.strokeRoundedNotification03, ref.tr('notifications'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()))),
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
