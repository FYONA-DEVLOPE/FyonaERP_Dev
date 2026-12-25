import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/sfx.dart';
import '../core/theme.dart';
import '../core/prefs.dart';
import '../widgets/gift.dart';
import '../widgets/ui.dart';
import 'centre.dart';
import 'customers.dart';
import 'home.dart';
import 'leads.dart';
import 'notifications.dart';
import 'operations.dart';
import 'payouts.dart';
import 'reports.dart';
import 'sara.dart';
import 'settings.dart';

final tabProvider = StateProvider<int>((ref) => 0);

/// Approved marketer: five tabs and the floating bar of the FYONA app.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // The computer has no push service, and a phone may lack it (no Google
    // services, permission refused): while the app is open it then looks for
    // new notices itself and rings their sound (money / reject / review).
    // Owner 17-12c («some arrive and some do not»): the look-up now always
    // runs while the app is open, so a push that the phone's system delayed
    // or dropped still shows within seconds; it stays quiet right after a
    // push that did arrive (nothing rings twice).
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      final last = Push.instance.lastArrival;
      final pushed = last != null && DateTime.now().difference(last) < const Duration(seconds: 40);
      if (!(Platform.isAndroid || Platform.isIOS) || !Push.instance.ready || !pushed) _check();
    });
    // Back from the background: refresh quietly (the system already rang).
    _life = AppLifecycleListener(onResume: () => _check(quiet: true));
    _giftTimer = Timer(const Duration(seconds: 2), _gifts);
  }

  bool _giftOpen = false;
  Timer? _giftTimer;
  AppLifecycleListener? _life;
  bool _checking = false;

  /// A reward from the administration is shown once, full-screen.
  Future<void> _gifts() async {
    if (_giftOpen || !mounted) return;
    try {
      final d = map(await ref.read(apiProvider).get('/partners/notifications', query: {'limit': 10}));
      final seen = Prefs.seenGifts;
      final g = maps(d['items']).where((n) => str(n['kind']) == 'gift' && !seen.contains(str(map(n['data'])['gift_id'], str(n['id'])))).firstOrNull;
      if (g == null || !mounted) return;
      final data = map(g['data']);
      Prefs.seeGift(str(data['gift_id'], str(g['id'])));
      _giftOpen = true;
      await showGift(context, amount: num0(data['amount']), currency: str(data['currency'], 'USD'), message: str(data['message']),
          at: date(g['created_at']), giftId: str(data['gift_id']));
      _giftOpen = false;
      _gifts();
    } catch (_) {
      _giftOpen = false;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _giftTimer?.cancel();
    _life?.dispose();
    super.dispose();
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking || !mounted) return;
    _checking = true;
    try {
      await _checkOnce(quiet);
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkOnce(bool quiet) async {
    final before = (ref.read(sessionProvider).me['unread'] as num?)?.toInt() ?? 0;
    final centreBefore = (ref.read(sessionProvider).me['centre_unread'] as num?)?.toInt() ?? 0;
    await ref.read(sessionProvider.notifier).reload();
    if (!mounted) return;
    final after = (ref.read(sessionProvider).me['unread'] as num?)?.toInt() ?? 0;
    // A post of «مركز الإدارة» whose push did not reach this phone.
    final centreAfter = (ref.read(sessionProvider).me['centre_unread'] as num?)?.toInt() ?? 0;
    if (centreAfter > centreBefore) {
      ref.invalidate(centreProvider);
      if (!quiet) {
        Sfx.play('c_news');
        toast(context, trIn(ref.read(localeProvider), 'centreArrived'));
      }
    }
    if (after <= before) return;
    if (!quiet) {
      try {
        final d = map(await ref.read(apiProvider).get('/partners/notifications', query: {'limit': 1}));
        final n = maps(d['items']).firstOrNull;
        Sfx.play(str(n?['sound'], 'general'));
        if (n != null && mounted && str(n['kind']) != 'gift') toast(context, '${str(n['title'])} — ${str(n['body'])}');
      } catch (_) {}
    }
    _gifts();
    ref.invalidate(opsProvider);
    ref.invalidate(payoutsProvider);
    ref.invalidate(notificationsProvider);
  }

  @override
  Widget build(BuildContext context) {
    // Every notification refreshes balances; a tapped one opens its place.
    ref.listen(pushTickProvider, (_, next) {
      final e = next.valueOrNull;
      if (e == null) return;
      ref.read(sessionProvider.notifier).reload();
      ref.invalidate(opsProvider);
      ref.invalidate(payoutsProvider);
      ref.invalidate(notificationsProvider);
      ref.invalidate(leadsProvider);
      ref.invalidate(centreProvider);
      if ('${e['kind'] ?? e['payload'] ?? ''}' == 'gift') {
        // A tapped gift opens its own page (even if already seen); one that
        // just arrived opens once by itself.
        e['tap'] == true ? openGiftNotice(context, ref, e) : _gifts();
        return;
      }
      if (e['tap'] == true) _open(e);
    });
    final tab = ref.watch(tabProvider);
    const pages = [HomeTab(), OperationsTab(), CustomersTab(), ReportsTab(), SettingsTab()];
    return Scaffold(
      extendBody: true,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(position: Tween(begin: const Offset(0, .015), end: Offset.zero).animate(a), child: c),
        ),
        child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]),
      ),
      bottomNavigationBar: const _NavBar(),
    );
  }

  /// A tapped notification opens its details (owner 17-12c): an operation
  /// under review shows its full card, a message from the administration its
  /// whole text.
  void _open(Map<String, dynamic> e) {
    final kind = '${e['kind'] ?? e['payload'] ?? ''}';
    if (kind.startsWith('referral')) ref.read(tabProvider.notifier).state = 1;
    openNotice(context, ref, e);
  }
}

class _NavBar extends ConsumerWidget {
  const _NavBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final tab = ref.watch(tabProvider);
    final items = <(HIcon, String)>[
      (HugeIcons.strokeRoundedHome01, ref.tr('home')),
      (HugeIcons.strokeRoundedInvoice01, ref.tr('operations')),
      (HugeIcons.strokeRoundedUserGroup, ref.tr('customers')),
      (HugeIcons.strokeRoundedChartHistogram, ref.tr('reports')),
      (HugeIcons.strokeRoundedUserCircle, ref.tr('account')),
    ];
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        height: 74,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          gradient: LinearGradient(colors: p.dark
              ? const [Color(0xFF26222A), Color(0xFF1D1B20)]
              : const [Color(0xFFF7EEF0), Color(0xFFEFE7EA)]),
          border: Border.all(color: Fy.primary.withValues(alpha: p.dark ? .25 : .15)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: p.dark ? .35 : .1), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (i == tab) return;
                  HapticFeedback.selectionClick();
                  ref.read(tabProvider.notifier).state = i;
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: i == tab ? (p.dark ? const Color(0xFF34303A) : Colors.white) : Colors.transparent,
                    borderRadius: BorderRadius.circular(34),
                    boxShadow: i == tab ? [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 10)] : null,
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Ic(items[i].$1, size: 23, color: i == tab ? Fy.primary : p.text2),
                    const SizedBox(height: 3),
                    FittedBox(
                      child: Text(items[i].$2,
                          style: TextStyle(fontSize: 11.5, fontWeight: i == tab ? FontWeight.w900 : FontWeight.w600, color: i == tab ? Fy.primary : p.text2)),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Page header of each tab: title on the start side, round buttons on the end.
class TabHeader extends ConsumerWidget {
  const TabHeader(this.title, {super.key, this.actions = const [], this.lead});
  final String title;

  /// A button in the title's place, at the very start of the page.
  final Widget? lead;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = (ref.watch(sessionProvider).me['unread'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: Row(children: [
        Expanded(child: lead != null ? Align(alignment: AlignmentDirectional.centerStart, child: lead) : FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(title, maxLines: 1, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)))),
        ...actions,
        const SizedBox(width: 8),
        // Owner 22-12c: Sara is one tap away on every page.
        const SaraButton(),
        const SizedBox(width: 10),
        RoundIcon(HugeIcons.strokeRoundedNotification03, badge: unread, tooltip: ref.tr('notifications'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()))),
      ]),
    );
  }
}
