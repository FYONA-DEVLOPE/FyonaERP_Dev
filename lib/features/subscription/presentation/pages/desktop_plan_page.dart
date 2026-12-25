import 'package:fyona_flutter/core/desktop/desk_keys.dart';
import '../widgets/desk_account_box.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/desktop/desk_glass.dart';
import '../../../../core/desktop/desktop_edition.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/dio_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/providers/platform_controls_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../employees/presentation/pages/job_requests_page.dart';
import '../../../employees/presentation/providers/employee_providers.dart';
import '../providers/subscription_providers.dart';
import 'desktop_subscribe_page.dart';
import '../../domain/section_access.dart';
import '../../../tutorials/tutorials_page.dart';

/// The computer's subscription page (owner 11-12): one plan only, the
/// «Merchant subscription», priced by the administration; the separate
/// computer trial when the administration opens it; and «التوظيف» for an
/// employee invited by a merchant to work on a computer.
///
/// Design (owner 11-12, second round): the liver of the side menu with
/// frosted glass — no gold. «تفعيل الاشتراك» opens its own payment page
/// ([DesktopSubscribePage]: bank transfer or international card).
class DesktopPlanPage extends ConsumerStatefulWidget {
  const DesktopPlanPage({super.key});

  @override
  ConsumerState<DesktopPlanPage> createState() => _DesktopPlanPageState();
}

class _DesktopPlanPageState extends ConsumerState<DesktopPlanPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.invalidate(subscriptionStatusProvider);
      ref.read(platformControlsProvider.notifier).refresh();
    });
  }

  ApiClient get _api => ref.read(apiClientProvider);

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? AppColors.danger : null,
        content: Text(text, style: const TextStyle(fontFamily: 'Cairo')),
      ));
  }

  String _error(Object e) {
    if (e is ApiException) return e.message;
    return AppLocalizations.of(context).translate('deskPlanFailed');
  }

  Future<void> _startTrial() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _api.postSafe<Map<String, dynamic>>('/desktop/trial', data: const {});
      ref.invalidate(subscriptionStatusProvider);
      await ref.read(subscriptionStatusProvider.future);
      if (mounted) context.go('/account-entry');
    } catch (e) {
      if (mounted) _snack(_error(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _subscribe(Map<String, dynamic> plan) async {
    final status = ref.read(subscriptionStatusProvider).valueOrNull;
    final renew = hasPaidPlan(status, 'business') || hasPaidPlan(status, 'premium');
    final done = await Navigator.of(context).push<bool>(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 380),
        pageBuilder: (_, _, _) => DesktopSubscribePage(plan: plan, renew: renew),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.03), end: Offset.zero)
                .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
      ),
    );
    ref.invalidate(subscriptionStatusProvider);
    if (done == true && mounted) context.go('/account-entry');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ar = l10n.locale.languageCode == 'ar';
    final statusAsync = ref.watch(subscriptionStatusProvider);
    final status = statusAsync.valueOrNull;
    final desk = DesktopEdition.desktopPart(status);
    final plan = desk['plan'] is Map ? Map<String, dynamic>.from(desk['plan'] as Map) : const <String, dynamic>{};
    final invites = ref.watch(myInvitationsProvider).valueOrNull ?? const [];
    final pendingInvites = invites.where((i) => i['status'] == 'pending').length;
    final user = ref.watch(authProvider).user;

    return Scaffold(
      backgroundColor: DeskGlass.background.colors.last,
      body: DeskGlassBackground(
        child: SafeArea(
          child: Column(
            children: [
              DeskGlassTopBar(
                name: user?.fullName ?? '',
                // Opened from the side menu (owner 13-12): back to the work.
                leading: Navigator.of(context).canPop()
                    ? DeskGlassBack(onTap: () => Navigator.of(context).maybePop())
                    : null,
                trailing: GlassButton(
                  label: l10n.translate('logout'),
                  icon: Icons.logout_rounded,
                  minWidth: 0,
                  height: 42,
                  onTap: () => ref.read(authProvider.notifier).logout(),
                ),
              ),
              Expanded(
                child: statusAsync.isLoading && status == null
                    ? const Center(child: CircularProgressIndicator(color: Colors.white))
                    : LayoutBuilder(
                        builder: (context, box) {
                          final wide = box.maxWidth >= 980;
                          final card = _PlanCard(
                            plan: plan,
                            desk: desk,
                            ar: ar,
                            busy: _busy,
                            onSubscribe: () => _subscribe(plan),
                            onTrial: _startTrial,
                            onEnter: () => context.go('/account-entry'),
                            trial: status?['is_trial'] == true,
                          );
                          // Owner 25-12: the computer's own tutorials (the
                          // business ones made for it), one click from the plan.
                          final lessons = GlassButton(
                            key: const ValueKey('desk-plan-tutorials'),
                            label: l10n.translate('deskPlanTutorials'),
                            icon: Icons.smart_display_rounded,
                            height: 50,
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(builder: (_) => const TutorialsPage(section: 'business')),
                            ),
                          );
                          final main = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [card, const SizedBox(height: 16), lessons],
                          );
                          final side = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Owner 21-12: the merchant's own details,
                              // each copied with a click.
                              const DeskAccountBox(),
                              const SizedBox(height: 18),
                              _EmploymentCard(
                                pending: pendingInvites,
                                // Owner 13-12: hiring has its own screen,
                                // outside the workspace and its buttons.
                                onTap: () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(builder: (_) => const DeskHiringPage()),
                                ),
                              ),
                              const SizedBox(height: 18),
                              _InfoPanel(desk: desk),
                            ],
                          );
                          return SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(36, 4, 36, 28),
                            child: Center(
                              child: ConstrainedBox(
                                // Owner 13-12: the plan card was too large for
                                // a laptop screen.
                                constraints: const BoxConstraints(maxWidth: 980),
                                child: wide
                                    ? Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(flex: 10, child: main),
                                          const SizedBox(width: 20),
                                          Expanded(flex: 9, child: side),
                                        ],
                                      )
                                    : Column(children: [main, const SizedBox(height: 22), side]),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top bar of the glass pages: brand, user name, one action.
class DeskGlassTopBar extends StatelessWidget {
  const DeskGlassTopBar({super.key, required this.name, this.trailing, this.leading});
  final String name;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 14, 36, 10),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          DeskGlassBrand(subtitle: l10n.translate('deskEditionLabel')),
          const Spacer(),
          if (name.isNotEmpty) ...[
            Icon(Icons.person_rounded, size: 18, color: Colors.white.withAlpha(190)),
            const SizedBox(width: 6),
            Text(name, style: DeskGlass.text(13.5, weight: FontWeight.w700, alpha: 0.85)),
            const SizedBox(width: 16),
          ],
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Whole days left until [end] (a period that ends later today: 0).
int deskDaysLeft(DateTime end, DateTime now) {
  final d = end.difference(now);
  return d.isNegative ? 0 : d.inDays;
}

/// Back button of the glass pages.
class DeskGlassBack extends StatelessWidget {
  const DeskGlassBack({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: AppLocalizations.of(context).translate('back'),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: DeskTap(
            key: const ValueKey('desk-glass-back'),
            onTap: onTap,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withAlpha(26),
                border: Border.all(color: Colors.white.withAlpha(70)),
              ),
              child: Icon(
                Directionality.of(context) == TextDirection.rtl
                    ? Icons.arrow_forward_rounded
                    : Icons.arrow_back_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
}

/// «التوظيف» on the computer (owner 13-12): its own screen — the merchants'
/// requests only, without the workspace, its menu or its buttons.
class DeskHiringPage extends StatelessWidget {
  const DeskHiringPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: DeskGlass.background.colors.last,
      body: DeskGlassBackground(
        child: SafeArea(
          child: Column(
            children: [
              DeskGlassTopBar(
                name: '',
                leading: DeskGlassBack(onTap: () => Navigator.of(context).maybePop()),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(l10n.translate('deskEmploymentTitle'),
                              style: DeskGlass.text(22, weight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          Text(l10n.translate('deskEmploymentBody'),
                              style: DeskGlass.text(12.5, alpha: 0.78, height: 1.5)),
                          const SizedBox(height: 14),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: const JobRequestsPage(embedded: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String deskAmount(Object? price) {
  final v = price is num ? price : num.tryParse('$price') ?? 0;
  return v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);
}

/// While the administration's discount runs (owner 23-12): the price
/// before it, crossed, and the percent — beside the price being charged.
List<Widget> deskDiscountMark(Map plan) {
  final was = plan['base_price'], now = plan['price'];
  if (was is! num || now is! num || was <= now) return const [];
  final pct = plan['discount_percent'];
  return [
    const SizedBox(width: 12),
    Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        deskAmount(was),
        key: const ValueKey('desk-plan-was'),
        style: DeskGlass.text(16, weight: FontWeight.w700, alpha: 0.6).copyWith(
          decoration: TextDecoration.lineThrough,
          decorationColor: Colors.white70,
        ),
      ),
    ),
    if (pct is num && pct > 0) ...[
      const SizedBox(width: 8),
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: DeskGlass.rose, borderRadius: BorderRadius.circular(999)),
          child: Text('-${pct.toInt()}%', style: DeskGlass.text(12.5, weight: FontWeight.w900)),
        ),
      ),
    ],
  ];
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.desk,
    required this.ar,
    required this.busy,
    required this.onSubscribe,
    required this.onTrial,
    required this.onEnter,
    required this.trial,
  });

  final bool trial;
  final Map<String, dynamic> plan;
  final Map<String, dynamic> desk;
  final bool ar;
  final bool busy;
  final VoidCallback onSubscribe;
  final VoidCallback onTrial;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = '${plan[ar ? 'name_ar' : 'name_en'] ?? l10n.translate('deskPlanName')}';
    final features = [
      for (final f in (plan[ar ? 'features_ar' : 'features_en'] as List? ?? const [])) '$f',
    ];
    final active = desk['active'] == true;
    // desktop.plan carries the price; the trial flag is the status's.
    final isTrial = trial;
    final pending = desk['pending_request'] != null;
    final trialOpen = desk['trial_available'] == true;
    final selling = plan['enabled'] != false;
    final end = DateTime.tryParse('${desk['end_date'] ?? ''}');
    final days = '${plan['duration_days'] ?? 365}';
    final trialDays = '${(plan['trial'] is Map ? (plan['trial'] as Map)['days'] : null) ?? 7}';
    final left = end == null ? null : deskDaysLeft(end, DateTime.now());

    return GlassPanel(
      strong: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlassChip(icon: Icons.workspace_premium_rounded, text: l10n.translate('deskPlanBadge')),
              const Spacer(),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Colors.white.withAlpha(24),
                  border: Border.all(color: Colors.white.withAlpha(60)),
                ),
                child: const Icon(Icons.desktop_windows_rounded, color: Colors.white, size: 21),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(name, style: DeskGlass.text(25, weight: FontWeight.w900, height: 1.15)),
          const SizedBox(height: 2),
          Text(l10n.translate('deskPlanTagline'), style: DeskGlass.text(12.5, alpha: 0.78)),
          const SizedBox(height: 12),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: ar ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: [
                Text(deskAmount(plan['price']), style: DeskGlass.text(38, weight: FontWeight.w900, height: 1)),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text('${plan['currency'] ?? 'USD'}',
                      style: DeskGlass.text(14, weight: FontWeight.w800).copyWith(color: DeskGlass.rose)),
                ),
                ...deskDiscountMark(plan),
              ],
            ),
          ),
          Text(l10n.translate('deskPlanPeriod', params: {'days': days}), style: DeskGlass.text(12, alpha: 0.7)),
          const SizedBox(height: 12),
          Container(height: 1, color: Colors.white.withAlpha(40)),
          const SizedBox(height: 10),
          for (final f in features)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5),
              child: Row(
                children: [
                  Container(
                    width: 21,
                    height: 21,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withAlpha(30),
                      border: Border.all(color: Colors.white.withAlpha(80)),
                    ),
                    child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(f, style: DeskGlass.text(13))),
                ],
              ),
            ),
          const SizedBox(height: 14),
          if (active) ...[
            // Owner 13-12: how much of the subscription is left, here.
            if (left != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.translate(left == 0 ? 'deskPlanEndsToday' : 'deskPlanDaysLeft', params: {'days': '$left'}),
                  key: const ValueKey('desk-plan-days-left'),
                  style: DeskGlass.text(15, weight: FontWeight.w900),
                ),
              ),
            GlassChip(
              icon: isTrial ? Icons.hourglass_top_rounded : Icons.verified_rounded,
              color: isTrial ? null : DeskGlass.ok,
              text: l10n.translate(isTrial ? 'deskPlanTrialUntil' : 'deskPlanActiveUntil', params: {
                'date': end == null ? '' : '${end.year}/${end.month}/${end.day}',
              }),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GlassButton(
                  filled: true,
                  height: 44,
                  label: l10n.translate('deskPlanEnter'),
                  icon: Icons.login_rounded,
                  onTap: onEnter,
                ),
                if (isTrial && selling)
                  GlassButton(
                    height: 44,
                    label: l10n.translate('deskPlanActivate'),
                    icon: Icons.workspace_premium_rounded,
                    onTap: onSubscribe,
                  ),
                // Owner 13-12: renewing from the same place (the paid period
                // is extended from its own end).
                if (!isTrial && selling && !pending)
                  GlassButton(
                    key: const ValueKey('desk-plan-renew'),
                    height: 44,
                    label: l10n.translate('deskPlanRenew'),
                    icon: Icons.autorenew_rounded,
                    onTap: busy ? null : onSubscribe,
                  ),
                if (!isTrial && pending)
                  GlassChip(icon: Icons.hourglass_top_rounded, text: l10n.translate('deskPlanPending')),
              ],
            ),
          ] else if (pending) ...[
            GlassChip(icon: Icons.hourglass_top_rounded, text: l10n.translate('deskPlanPending')),
          ] else if (!selling) ...[
            GlassChip(icon: Icons.pause_circle_outline_rounded, text: l10n.translate('deskPlanPaused')),
          ] else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                GlassButton(
                  filled: true,
                  height: 46,
                  minWidth: 190,
                  label: l10n.translate('deskPlanActivate'),
                  icon: Icons.workspace_premium_rounded,
                  onTap: busy ? null : onSubscribe,
                ),
                if (trialOpen)
                  GlassButton(
                    height: 46,
                    label: l10n.translate('deskPlanTrial', params: {'days': trialDays}),
                    icon: Icons.timer_outlined,
                    busy: busy,
                    onTap: busy ? null : onTrial,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// «التوظيف»: invitations of merchants to work on this computer.
class _EmploymentCard extends StatefulWidget {
  const _EmploymentCard({required this.pending, required this.onTap});
  final int pending;
  final VoidCallback onTap;

  @override
  State<_EmploymentCard> createState() => _EmploymentCardState();
}

class _EmploymentCardState extends State<_EmploymentCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 180),
          scale: _hover ? 1.015 : 1,
          child: GlassPanel(
            strong: _hover,
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: Colors.white.withAlpha(30),
                    border: Border.all(color: Colors.white.withAlpha(80)),
                  ),
                  child: const Icon(Icons.badge_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.translate('deskEmploymentTitle'), style: DeskGlass.text(17, weight: FontWeight.w900)),
                      Text(l10n.translate('deskEmploymentBody'), style: DeskGlass.text(12.5, alpha: 0.75, height: 1.5)),
                    ],
                  ),
                ),
                if (widget.pending > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                    child: Text('${widget.pending}',
                        style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w900, color: Color(0xFF6E0B1C))),
                  ),
                const SizedBox(width: 8),
                AnimatedSlide(
                  duration: const Duration(milliseconds: 180),
                  offset: Offset(_hover ? -0.15 : 0, 0),
                  child: Icon(
                    Directionality.of(context) == TextDirection.rtl
                        ? Icons.arrow_back_ios_new_rounded
                        : Icons.arrow_forward_ios_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.desk});
  final Map<String, dynamic> desk;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rejected = desk['last_rejected'] is Map ? desk['last_rejected'] as Map : null;
    Widget line(IconData icon, String key) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: DeskGlass.rose),
              const SizedBox(width: 12),
              Expanded(child: Text(l10n.translate(key), style: DeskGlass.text(13, alpha: 0.82, height: 1.6))),
            ],
          ),
        );
    return GlassPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.translate('deskInfoTitle'), style: DeskGlass.text(15, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          line(Icons.desktop_windows_outlined, 'deskInfoBusinessOnly'),
          line(Icons.phone_iphone_rounded, 'deskInfoPhonePlan'),
          line(Icons.groups_2_outlined, 'deskInfoEmployees'),
          line(Icons.verified_user_outlined, 'deskInfoVerify'),
          if (rejected != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(50),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFF9AA8).withAlpha(120)),
              ),
              child: Text(
                l10n.translate('deskPlanRejected', params: {'reason': '${rejected['reason'] ?? ''}'}),
                style: DeskGlass.text(12.5).copyWith(color: const Color(0xFFFFC2CB)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
