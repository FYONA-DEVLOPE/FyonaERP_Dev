import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';

/// Waiting for approval · not accepted · suspended (with the admin's reason).
class StatusScreen extends ConsumerStatefulWidget {
  const StatusScreen({super.key});
  @override
  ConsumerState<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends ConsumerState<StatusScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);
  bool _busy = false;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).reload();
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    // An approval notification refreshes this screen by itself.
    ref.listen(pushTickProvider, (_, _) => _refresh());
    final s = ref.watch(sessionProvider);
    final p = s.partner;
    final (HIcon icon, Color color, String title, String body) = switch (s.stage) {
      Stage.rejected => (HugeIcons.strokeRoundedCancelCircle, Fy.danger, ref.tr('rejectedTitle'), str(p['reject_reason'])),
      Stage.suspended => (HugeIcons.strokeRoundedUserBlock01, Fy.danger, ref.tr('suspendedTitle'), str(p['suspend_reason'])),
      _ => (HugeIcons.strokeRoundedHourglass, Fy.warning, ref.tr('pendingTitle'), ref.tr('pendingBody')),
    };
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: Fy.primary,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 24), children: [
            Center(
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, _) => Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: .1 + .08 * _pulse.value),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: .25 * _pulse.value), blurRadius: 30, spreadRadius: 4 * _pulse.value)],
                  ),
                  child: Center(child: Ic(icon, size: 54, color: color)),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            if (s.stage == Stage.pending)
              Text(body, textAlign: TextAlign.center, style: TextStyle(color: context.fy.text2, height: 1.7))
            else if (body.isNotEmpty)
              Box(child: KV(ref.tr('reason'), body)),
            const SizedBox(height: 18),
            Box(
              child: Column(children: [
                KV(ref.tr('fullName'), str(p['full_name'])),
                KV(ref.tr('phone'), str(p['phone']), ltr: true),
              ]),
            ),
            const SizedBox(height: 22),
            Btn(ref.tr('checkAgain'), icon: HugeIcons.strokeRoundedRefresh, busy: _busy, onPressed: _refresh),
            const SizedBox(height: 10),
            Btn(ref.tr('logout'), kind: BtnKind.ghost, onPressed: () => ref.read(sessionProvider.notifier).signOut()),
          ]),
        ),
      ),
    );
  }
}
