import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/agent/sara_operation.dart';

bool _light(BuildContext c) => Theme.of(c).brightness == Brightness.light;
Color _ink(BuildContext c) => _light(c) ? const Color(0xFF17181C) : const Color(0xFFECECEF);
Color _soft(BuildContext c) => _light(c) ? const Color(0xFF5F6470) : const Color(0xFFA3A6B0);
Color _brand(BuildContext c) => _light(c) ? AppColors.primary : const Color(0xFFF0A7B5);
bool _still(BuildContext c) => MediaQuery.maybeOf(c)?.disableAnimations ?? false;

/// The colour and sign of each state: crimson while she works, green when
/// done, amber when a rule said no, red when it broke, grey when cancelled.
(Color, IconData) saraOpLook(BuildContext c, SaraOperation op) {
  final light = _light(c);
  return switch (op.state) {
    SaraOpState.review => op.critical
        ? (light ? const Color(0xFFC62828) : const Color(0xFFFF8A80), Icons.warning_amber_rounded)
        : (_brand(c), Icons.fact_check_outlined),
    SaraOpState.running => (_brand(c), Icons.bolt_rounded),
    SaraOpState.done || SaraOpState.saved => (light ? const Color(0xFF1B8A5A) : const Color(0xFF6FD6A5), Icons.check_rounded),
    SaraOpState.refused || SaraOpState.unknown => (light ? const Color(0xFFA15C00) : const Color(0xFFF3BE6B), Icons.priority_high_rounded),
    SaraOpState.failed => (light ? const Color(0xFFC62828) : const Color(0xFFFF8A80), Icons.close_rounded),
    SaraOpState.cancelled => (_soft(c), Icons.block_rounded),
  };
}

/// One operation as one message: it is asked, runs and ends in the same
/// place (owner 25-12c). Only its colour, sign and words change.
class SaraOperationCard extends StatelessWidget {
  const SaraOperationCard({super.key, required this.op, required this.arabic, this.onConfirm, this.onCancel, this.actions = const [], this.stamp});
  final SaraOperation op;
  final bool arabic;
  final VoidCallback? onConfirm, onCancel;

  /// Label and what it does: the screen that shows the result, or the one
  /// that solves the refusal.
  final List<(String, VoidCallback)> actions;
  final String? stamp;

  @override
  Widget build(BuildContext context) {
    final light = _light(context);
    final (tone, sign) = saraOpLook(context, op);
    final quick = _still(context) ? Duration.zero : const Duration(milliseconds: 320);
    TextStyle t(double size, FontWeight w, Color c, [double h = 1.5]) =>
        TextStyle(fontFamily: 'Cairo', fontSize: size, fontWeight: w, color: c, height: h);
    final running = op.state == SaraOpState.running;
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: AnimatedContainer(
          duration: quick,
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(maxWidth: 440),
          decoration: BoxDecoration(
            color: light ? Colors.white : const Color(0xFF17181D),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tone.withAlpha(light ? 90 : 120), width: 1),
            boxShadow: [BoxShadow(color: tone.withAlpha(light ? 22 : 34), blurRadius: 18, offset: const Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: AnimatedSize(
              duration: quick,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(height: 3, child: running ? _Sweep(color: tone) : ColoredBox(color: tone.withAlpha(light ? 200 : 170))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: Row(children: [
                    _Sign(key: const ValueKey('sara-op-sign'), tone: tone, sign: sign, running: running),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: quick,
                        layoutBuilder: (now, old) => Stack(alignment: AlignmentDirectional.centerStart, children: [...old, ?now]),
                        transitionBuilder: (child, a) => FadeTransition(opacity: a,
                            child: SlideTransition(position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(a), child: child)),
                        child: Text(SaraOperation.label(op.state, arabic: arabic), key: ValueKey(op.state), style: t(14, FontWeight.w800, tone)),
                      ),
                    ),
                    if (stamp != null) Text(stamp!, style: t(10, FontWeight.w400, _soft(context))),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Text(op.title, style: t(14.5, FontWeight.w700, _ink(context), 1.6)),
                ),
                if (op.rows.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: light ? const Color(0xFFF6F4F2) : const Color(0xFF1E1F26), borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      for (var i = 0; i < op.rows.length; i++)
                        DecoratedBox(
                          decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: _soft(context).withAlpha(40), width: .7))),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Flexible(flex: 4, fit: FlexFit.tight, child: Text(op.rows[i].key, style: t(12.5, FontWeight.w500, _soft(context)))),
                              const SizedBox(width: 10),
                              Flexible(flex: 6, fit: FlexFit.tight, child: Text(op.rows[i].value, textAlign: TextAlign.end, style: t(13, FontWeight.w700, _ink(context)))),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                if (op.critical && op.state == SaraOpState.review)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                    child: Text(arabic ? 'لا يمكن التراجع عن هذه العملية بعد تنفيذها.' : 'This cannot be undone.', style: t(12.5, FontWeight.w700, tone)),
                  ),
                if (op.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                    child: Text(op.note, key: const ValueKey('sara-op-note'), style: t(13, FontWeight.w500, op.state == SaraOpState.refused || op.state == SaraOpState.failed ? _ink(context) : _soft(context), 1.7)),
                  ),
                if (op.state == SaraOpState.review && onConfirm != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                    child: Row(children: [
                      Expanded(
                        flex: 3,
                        child: FilledButton(
                          key: const ValueKey('sara-op-confirm'),
                          onPressed: onConfirm,
                          style: FilledButton.styleFrom(
                            backgroundColor: op.critical ? const Color(0xFFC62828) : AppColors.primary, foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                          child: FittedBox(child: Text(arabic ? 'تأكيد التنفيذ' : 'Confirm', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 14))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton(
                          key: const ValueKey('sara-op-cancel'),
                          onPressed: onCancel,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _soft(context), side: BorderSide(color: _soft(context).withAlpha(90)),
                            minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                          child: FittedBox(child: Text(arabic ? 'إلغاء' : 'Cancel', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 14))),
                        ),
                      ),
                    ]),
                  ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final (label, run) in actions)
                        OutlinedButton(
                          onPressed: run,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: tone, side: BorderSide(color: tone.withAlpha(110)), backgroundColor: tone.withAlpha(light ? 14 : 24),
                            minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                          child: Text(label, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 13)),
                        ),
                    ]),
                  ),
                const SizedBox(height: 14),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round sign: a turning ring while she works, then the result's sign
/// springs in once.
class _Sign extends StatelessWidget {
  const _Sign({super.key, required this.tone, required this.sign, required this.running});
  final Color tone;
  final IconData sign;
  final bool running;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 32,
        height: 32,
        child: AnimatedSwitcher(
          duration: _still(context) ? Duration.zero : const Duration(milliseconds: 380),
          transitionBuilder: (child, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: FadeTransition(opacity: CurvedAnimation(parent: a, curve: const Interval(0, .6)), child: child)),
          child: DecoratedBox(
            key: ValueKey(running ? 'run' : sign.codePoint),
            decoration: BoxDecoration(shape: BoxShape.circle, color: tone.withAlpha(28)),
            child: Center(
              child: running
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: tone, value: _still(context) ? .7 : null))
                  : Icon(sign, size: 19, color: tone),
            ),
          ),
        ),
      );
}

/// A soft light running along the top edge while the operation runs.
class _Sweep extends StatefulWidget {
  const _Sweep({required this.color});
  final Color color;
  @override
  State<_Sweep> createState() => _SweepState();
}

class _SweepState extends State<_Sweep> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still(context) ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(3 - _c.value * 6, 0),
              end: Alignment(1 - _c.value * 6, 0),
              colors: [widget.color.withAlpha(40), widget.color, widget.color.withAlpha(40)],
            ),
          ),
        ),
      );
}

/// What Sara is doing while she prepares her reply: the finished steps with
/// a tick, the present one alive. The steps are her real reads.
class SaraLiveSteps extends StatelessWidget {
  const SaraLiveSteps({super.key, required this.steps, required this.arabic});
  final List<String> steps;
  final bool arabic;
  static const shown = 3;

  @override
  Widget build(BuildContext context) {
    final from = math.max(0, steps.length - shown);
    final quick = _still(context) ? Duration.zero : const Duration(milliseconds: 260);
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: AnimatedSize(
        duration: quick,
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.topStart,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = from; i < steps.length; i++)
            TweenAnimationBuilder<double>(
              key: ValueKey(steps[i]),
              tween: Tween(begin: 0, end: 1),
              duration: quick,
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 6 * (1 - v)), child: child)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: AnimatedSwitcher(
                      duration: quick,
                      child: i < steps.length - 1
                          ? Icon(Icons.check_circle_rounded, key: const ValueKey('ok'), size: 16, color: _light(context) ? const Color(0xFF1B8A5A) : const Color(0xFF6FD6A5))
                          : Padding(key: const ValueKey('now'), padding: const EdgeInsets.all(2),
                              child: CircularProgressIndicator(strokeWidth: 2, color: _brand(context), value: _still(context) ? .7 : null)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: quick,
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 13, height: 1.5,
                          fontWeight: i == steps.length - 1 ? FontWeight.w700 : FontWeight.w500,
                          color: i == steps.length - 1 ? _ink(context) : _soft(context)),
                      child: Text(i == steps.length - 1 ? '${steps[i]}…' : steps[i]),
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
