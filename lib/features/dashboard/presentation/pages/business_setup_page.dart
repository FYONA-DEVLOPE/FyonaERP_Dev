import 'package:fyona_flutter/core/desktop/desk_popups.dart';
import '../../../branches/data/branch_api.dart' show branchApiProvider;
import '../../../branches/data/branch_epoch.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/desktop/desktop_edition.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/services/currency/business_currency_scope.dart'
    show bizEnabledCurrenciesProvider, ensureBizCountryDefaults, loadBizEnabledCurrencies;
import '../../../../core/services/currency/enabled_currencies_service.dart'
    show defaultCurrenciesForCountry;
import '../../../../shared/providers/current_user_provider.dart';
import '../../../business_banks/presentation/providers/local_business_banking.dart';
import '../../../business_banks/presentation/providers/business_banks_providers.dart'
    show bizCashServiceProvider, localCashWarmupProvider;
import '../../../personal/domain/services/personal_country_cash.dart' show countryOfPhone;
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../reports/data/business_report_rates.dart';
import '../../../subscription/presentation/providers/subscription_providers.dart';
import '../../../workspace/domain/workspace_features.dart';
import '../../../workspace/presentation/workspace_customize_page.dart'
    show showWorkspaceExplanation;
import '../../../workspace/presentation/workspace_providers.dart';
import '../../../workspace/presentation/workspace_strings.dart';

/// «تخصيص قسم الأعمال» — the questions (owner, 01-12).
///
/// Starts with the questions: the activity, then three short questions with
/// several choices each and «كل ما سبق». «تخطي» skips only the current
/// question (it keeps all its features); ✕ leaves the questions. Only what is
/// answered customizes the section: nothing answered → every feature.
/// Long-press any choice for an explanation.
class BusinessSetupPage extends ConsumerStatefulWidget {
  const BusinessSetupPage({super.key, this.redo = false});

  /// Opened again from «تخصيص الأعمال»: back on finish.
  final bool redo;

  @override
  ConsumerState<BusinessSetupPage> createState() => _BusinessSetupPageState();
}

class _BusinessSetupPageState extends ConsumerState<BusinessSetupPage> {
  int _step = 0;
  bool _forward = true;
  bool _saving = false;
  String? _activity;
  bool _activityAnswered = false;

  /// Answered questions: id → picks. Skipped questions are absent.
  final Map<String, Set<WorkspaceFeature>> _answers = {};

  /// Current picks shown on screen (not yet an answer until «التالي»).
  final Map<String, Set<WorkspaceFeature>> _picks = {};

  List<String> get _steps => [
        'activity',
        for (final q in kWorkspaceQuestions) 'q:${q.id}',
      ];

  String get _current => _steps[_step.clamp(0, _steps.length - 1)];

  WorkspaceQuestion? get _question {
    final c = _current;
    if (!c.startsWith('q:')) return null;
    return kWorkspaceQuestions.firstWhere((q) => q.id == c.substring(2));
  }

  /// Nothing comes pre-picked (owner, 02-12): the merchant turns on what
  /// they need, or «كل ما سبق»; a skipped question keeps all its features.
  /// Opened again, the saved answers show.
  Set<WorkspaceFeature> _picksOf(WorkspaceQuestion q) => _picks[q.id] ??= _savedPicks(q);

  Set<WorkspaceFeature> _savedPicks(WorkspaceQuestion q) {
    if (!widget.redo) return <WorkspaceFeature>{};
    final saved = ref.read(workspaceProfileProvider).answers;
    return {for (final f in q.options) if (saved['${q.id}.${f.name}'] == true) f};
  }

  void _go(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _forward = delta > 0;
      _step = (_step + delta).clamp(0, _steps.length - 1);
    });
  }

  bool get _last => _step >= _steps.length - 1;

  /// «التالي»: the current screen counts as answered.
  void _next() {
    final q = _question;
    if (q != null) _answers[q.id] = {..._picksOf(q)};
    if (_current == 'activity') _activityAnswered = _activity != null;
    if (_last) {
      _finish();
    } else {
      _go(1);
    }
  }

  /// «تخطي»: only this question; its features all stay.
  void _skip() {
    final q = _question;
    if (q != null) _answers.remove(q.id);
    if (_current == 'activity') {
      _activity = null;
      _activityAnswered = false;
      _picks.clear();
    }
    if (_last) {
      _finish();
    } else {
      _go(1);
    }
  }

  /// ✕: leave the questions → every feature.
  Future<void> _exit() async {
    final ok = await showFyDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(ws(ctx, 'exitTitle'),
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
        content: Text(ws(ctx, 'exitBody'), style: const TextStyle(fontFamily: 'Cairo', height: 1.5)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ws(ctx, 'stay'), style: const TextStyle(fontFamily: 'Cairo')),
          ),
          FilledButton(
            key: const Key('ws-exit-ok'),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary, minimumSize: const Size(88, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ws(ctx, 'exitYes'), style: const TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
    if (ok == true) {
      _answers.clear();
      _activityAnswered = false;
      await _finish();
    }
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final features = WorkspaceQuestionnaire.featuresFor(_answers);
      await ref.read(workspaceProfileProvider.notifier).save(WorkspaceProfile(
            features: features,
            activity: _activityAnswered ? _activity : null,
            answers: WorkspaceQuestionnaire.encode(_answers),
          ));
      if (widget.redo) {
        if (mounted) context.pop();
        return;
      }
      try {
        final sp = await SharedPreferences.getInstance();
        if (_activity != null) await sp.setString('biz_setup_activity', _activity!);
      } catch (_) {}
      // The questions are done on the server FIRST, and the fresh status is
      // awaited (not just invalidated): the router reads it — or the saved
      // copy, still «not done» — and sent the first tap back here (owner,
      // 04-12: «الدخول إلى الأعمال» needed two taps).
      await ref.read(dioProvider).post('/subscription/business-setup/complete');
      try {
        ref.invalidate(subscriptionStatusProvider);
        await ref.read(subscriptionStatusProvider.future);
      } catch (_) {}
      // The cash goes to the branch's device ledger, never the old server path.
      if (await ref.read(branchApiProvider).ensureSelected()) {
        ref.read(branchEpochProvider.notifier).state++;
      }
      await _seedCountryCurrencies();
      await ref.read(authProvider.notifier).setUsageMode('business');
      if (mounted) context.go(RouteNames.dashboard);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).translate('coreNetworkError'),
              style: const TextStyle(fontFamily: 'Cairo')),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The business currencies come from the country of the phone the
  /// account registered with (no question; owner, 02-12). They can be
  /// changed later from the profile's preferences. Never overrides a set the
  /// user already saved, and never resurrects a removed currency.
  Future<void> _seedCountryCurrencies() async {
    try {
      final user = ref.read(currentUserProvider);
      final uid = ref.read(currentUserIdProvider).trim();
      final iso = countryOfPhone(user?.phone);
      if (iso == null || uid.isEmpty) return;
      await ensureBizCountryDefaults(iso, uid);
      if (ref.read(localBusinessBankingProvider) != null) {
        // Device ledger: its own cash (one per currency, never twice) is
        // made on the phone by the branch warm-up.
        ref.invalidate(localCashWarmupProvider);
      } else {
        final enabled = await loadBizEnabledCurrencies(uid);
        await ref
            .read(bizCashServiceProvider)
            .ensureCashAccounts(defaultCurrenciesForCountry(iso), enabled: enabled);
      }
      ref.invalidate(bizEnabledCurrenciesProvider);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(businessReportRateWarmupProvider);
    final steps = _steps;
    final current = _current;

    return PopScope(
      canPop: widget.redo,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          automaticallyImplyLeading: false,
          leading: IconButton(
            key: const Key('ws-exit'),
            tooltip: ws(context, 'exitYes'),
            icon: const Icon(Icons.close_rounded),
            onPressed: _saving ? null : _exit,
          ),
          // «تخطي» at the top corner, opposite ✕ (owner, 04-12): it skips
          // only this question and keeps all its features.
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: TextButton(
                key: const Key('ws-skip'),
                style: TextButton.styleFrom(
                    minimumSize: const Size(64, 44),
                    foregroundColor: AppColors.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 10)),
                onPressed: _saving ? null : _skip,
                child: Text(ws(context, 'skip'),
                    style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
              ),
            ),
          ],
          title: Text(ws(context, 'title'),
              style: TextStyle(
                  fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
              child: Row(
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: 5,
                        decoration: BoxDecoration(
                          color: i <= _step ? AppColors.primary : AppColors.border.withAlpha(140),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) {
                  final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
                  final begin = Offset((_forward ? 0.16 : -0.16) * dir, 0);
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                        position: Tween(begin: begin, end: Offset.zero).animate(anim), child: child),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(current),
                  child: SingleChildScrollView(
                    padding: _wide
                        ? const EdgeInsets.fromLTRB(32, 36, 32, 28)
                        : const EdgeInsets.fromLTRB(18, 20, 18, 18),
                    child: _framed(switch (current) {
                      'activity' => _activityStep(context),
                      _ => _questionStep(context, _question!),
                    }),
                  ),
                ),
              ),
            ),
            _bar(context, current),
          ],
        ),
      ),
    );
  }

  // ── steps ──

  /// The computer (owner 12-12): the same questions and the same buttons,
  /// laid out as square cards in a centred column instead of rows as wide
  /// as the window. The phone keeps its layout exactly.
  bool get _wide => DesktopEdition.enabled;
  static const double _wideWidth = 860;

  Widget _framed(Widget child) => _wide
      ? Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: _wideWidth), child: child),
        )
      : child;

  Widget _title(String text, {String? hint}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text,
              style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: _wide ? 26 : 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary)),
          if (hint != null)
            Padding(
              padding: EdgeInsets.only(top: _wide ? 6 : 2),
              child: Text(hint,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: _wide ? 14.5 : 12,
                      color: _wide ? AppColors.textSecondary : AppColors.textTertiary)),
            ),
          SizedBox(height: _wide ? 24 : 16),
        ],
      );

  Widget _activityStep(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(ws(context, 'activityQ'), hint: ws(context, 'activityHint')),
          LayoutBuilder(builder: (context, c) {
            final cols = _wide ? (c.maxWidth > 700 ? 5 : 4) : (c.maxWidth > 560 ? 4 : 3);
            final gap = _wide ? 14.0 : 10.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final a in kWorkspaceActivities)
                  SizedBox(width: w, child: _activityTile(context, a.id)),
              ],
            );
          }),
        ],
      );

  Widget _activityTile(BuildContext context, String id) {
    final selected = _activity == id;
    return AnimatedScale(
      scale: selected ? 1.03 : 1,
      duration: const Duration(milliseconds: 180),
      child: Material(
        color: selected ? AppColors.primary.withAlpha(22) : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: Key('ws-act-$id'),
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (_activity != id) _picks.clear();
              _activity = id;
            });
            Future.delayed(const Duration(milliseconds: 200), () {
              if (mounted && _current == 'activity') _next();
            });
          },
          onLongPress: () => showWorkspaceExplanation(context,
              icon: wsActivityIcon(id), title: ws(context, 'act_$id'), body: ws(context, 'act_${id}_help')),
          child: Container(
            height: _wide ? 132 : 96,
            padding: EdgeInsets.all(_wide ? 12 : 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: selected ? AppColors.primary : AppColors.border.withAlpha(120),
                  width: selected ? 1.6 : 1),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(wsActivityIcon(id),
                    color: selected ? AppColors.primary : AppColors.textSecondary, size: _wide ? 36 : 28),
                SizedBox(height: _wide ? 10 : 6),
                Text(ws(context, 'act_$id'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: _wide ? 14 : 11.5,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: selected ? AppColors.primary : AppColors.textPrimary)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _questionStep(BuildContext context, WorkspaceQuestion q) {
    final picks = _picksOf(q);
    final all = picks.length == q.options.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onLongPress: () => showWorkspaceExplanation(context,
              icon: Icons.help_outline_rounded, title: ws(context, 'q_${q.id}'), body: ws(context, 'q_${q.id}_help')),
          child: _title(ws(context, 'q_${q.id}'), hint: ws(context, 'pickHint')),
        ),
        if (_wide)
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [for (final f in q.options) _optionCard(context, q, f, picks.contains(f))],
          )
        else
          for (final f in q.options) ...[
            _option(context, q, f, picks.contains(f)),
            const SizedBox(height: 8),
          ],
        SizedBox(height: _wide ? 22 : 4),
        if (_wide)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(width: 300, child: _allButton(context, q, all)),
          )
        else
          _allButton(context, q, all),
      ],
    );
  }

  Widget _allButton(BuildContext context, WorkspaceQuestion q, bool all) => OutlinedButton.icon(
          key: Key('ws-${q.id}-all'),
          onPressed: () => setState(() => _picks[q.id] = all ? <WorkspaceFeature>{} : q.options.toSet()),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            foregroundColor: AppColors.primary,
            side: BorderSide(color: all ? AppColors.primary : AppColors.primary.withAlpha(90), width: all ? 1.6 : 1),
            backgroundColor: all ? AppColors.primary.withAlpha(18) : null,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: Icon(all ? Icons.check_circle_rounded : Icons.done_all_rounded),
          label: Text(ws(context, 'allAbove'),
              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
        );

  void _toggle(WorkspaceQuestion q, WorkspaceFeature f, bool on) {
    HapticFeedback.selectionClick();
    setState(() {
      final next = {..._picksOf(q)};
      on ? next.remove(f) : next.add(f);
      _picks[q.id] = next;
    });
  }

  void _explain(BuildContext context, WorkspaceFeature f) => showWorkspaceExplanation(context,
      icon: wsFeatureIcon(f),
      title: wsFeatureName(f, arabic: wsArabic(context)),
      body: ws(context, 'f_${f.name}_help'));

  /// The computer's option: the same button as a square card.
  Widget _optionCard(BuildContext context, WorkspaceQuestion q, WorkspaceFeature f, bool on) {
    return SizedBox(
      width: 200,
      height: 156,
      child: Material(
        color: on ? AppColors.primary.withAlpha(22) : AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: Key('ws-opt-${f.name}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => _toggle(q, f, on),
          onLongPress: () => _explain(context, f),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: on ? AppColors.primary : AppColors.border, width: on ? 2 : 1),
            ),
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: Icon(
                    on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: on ? AppColors.primary : AppColors.textTertiary,
                  ),
                ),
                Icon(wsFeatureIcon(f),
                    size: 38, color: on ? AppColors.primary : AppColors.textSecondary),
                const SizedBox(height: 12),
                // One line on the computer too (owner 22-12b): a long choice
                // shrinks a little, it never wraps and is never cut.
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(ws(context, 'o_${f.name}'),
                          key: Key('ws-opt-label-${f.name}'),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 15,
                              height: 1.3,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(BuildContext context, WorkspaceQuestion q, WorkspaceFeature f, bool on) {
    return Material(
      color: on ? AppColors.primary.withAlpha(16) : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('ws-opt-${f.name}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _toggle(q, f, on),
        onLongPress: () => _explain(context, f),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? AppColors.primary : AppColors.border.withAlpha(140), width: on ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Icon(wsFeatureIcon(f), color: on ? AppColors.primary : AppColors.textTertiary, size: 22),
              const SizedBox(width: 12),
              Expanded(
                // Always one line (owner 22-12): a long choice shrinks a
                // little instead of wrapping to a second line.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(ws(context, 'o_${f.name}'),
                      key: Key('ws-opt-label-${f.name}'),
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: on ? AppColors.textPrimary : AppColors.textSecondary)),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: Icon(
                  on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  key: ValueKey(on),
                  color: on ? AppColors.primary : AppColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Back · Skip · Next — each button at its full size (the app theme's
  /// buttons are 52 high and full width: explicit sizes keep them whole).
  Widget _bar(BuildContext context, String current) {
    // «التالي» needs a choice. «تخطي» is at the top corner (owner, 04-12):
    // the bar is «رجوع» + «التالي / الدخول إلى الأعمال».
    final q = _question;
    final canNext = q != null ? _picksOf(q).isNotEmpty : _activity != null;
    const h = 52.0;
    final text = (String k) => Text(ws(context, k),
        maxLines: 1, softWrap: false, overflow: TextOverflow.visible,
        style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800));
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: _framed(Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (_step > 0) ...[
            _barSlot(
              flex: 1,
              width: 170,
              child: OutlinedButton(
                key: const Key('ws-back'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, h), padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: _saving ? null : () => _go(-1),
                child: FittedBox(fit: BoxFit.scaleDown, child: text('back')),
              ),
            ),
            const SizedBox(width: 8),
          ],
          _barSlot(
            flex: 2,
            width: 300,
            child: FilledButton(
              key: const Key('ws-next'),
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size(0, h),
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: _saving || !canNext ? null : _next,
              child: _saving
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: text(_last ? (widget.redo ? 'save' : 'finish') : 'next')),
            ),
          ),
        ],
      )),
    );
  }

  Widget _barSlot({required int flex, required double width, required Widget child}) =>
      _wide ? SizedBox(width: width, child: child) : Expanded(flex: flex, child: child);
}
