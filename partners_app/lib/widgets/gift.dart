import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/currencies.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/prefs.dart';
import '../core/theme.dart';
import 'ui.dart';

/// Owner 17-12: a reward from the administration opens as a gift — the box
/// lid lifts, light and confetti spread, the amount rises out of it.
/// Owner 17-12b: tapping the gift's notification opens it as a full page
/// that celebrates the marketer: amount, currency, date, number and the
/// administration's message, in the liver-red and gold of FYONA.
Future<void> showGift(
  BuildContext context, {
  required double amount,
  required String currency,
  String message = '',
  DateTime? at,
  String giftId = '',
}) {
  HapticFeedback.heavyImpact();
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (_, a, _, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c),
    ),
    pageBuilder: (_, _, _) => GiftScreen(amount: amount, currency: currency, message: message, at: at, giftId: giftId),
  ));
}

/// Opens a gift from a tapped notification (push data or a row of the
/// notification centre). The push carries the amount and the gift's number;
/// the date (and anything missing) comes from the notification centre.
Future<void> openGiftNotice(BuildContext context, WidgetRef ref, Map<String, dynamic> e) async {
  var data = <String, dynamic>{...map(e['data']), ...e};
  DateTime? at = date(e['created_at']);
  final giftId = str(data['gift_id']);
  final noticeId = str(data['notification_id'], str(e['id']));
  if (at == null || data['amount'] == null) {
    try {
      final d = map(await ref.read(apiProvider).get('/partners/notifications', query: {'limit': 50}));
      final gifts = maps(d['items']).where((n) => str(n['kind']) == 'gift').toList();
      final n = gifts.where((n) => str(n['id']) == noticeId || (giftId.isNotEmpty && str(map(n['data'])['gift_id']) == giftId)).firstOrNull ??
          (data['amount'] == null ? gifts.firstOrNull : null);
      if (n != null) {
        data = {...map(n['data']), ...data};
        at ??= date(n['created_at']);
      }
    } catch (_) {}
  }
  if (data['amount'] == null || !context.mounted) return;
  final id = str(data['gift_id']);
  if (id.isNotEmpty) Prefs.seeGift(id);
  await showGift(context,
      amount: num0(data['amount']), currency: str(data['currency'], 'USD'), message: str(data['message']), at: at, giftId: id);
}

const _gold = Color(0xFFF6D27A);
const _goldDeep = Color(0xFFD9A93E);

class GiftScreen extends ConsumerStatefulWidget {
  const GiftScreen({super.key, required this.amount, required this.currency, this.message = '', this.at, this.giftId = ''});
  final double amount;
  final String currency, message, giftId;
  final DateTime? at;
  @override
  ConsumerState<GiftScreen> createState() => _GiftScreenState();
}

class _GiftScreenState extends ConsumerState<GiftScreen> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..forward();
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();
  final _bits = List.generate(54, (i) {
    final r = math.Random(i * 7919);
    return (r.nextDouble() * 2 * math.pi, .5 + r.nextDouble() * .6, r.nextInt(5), r.nextDouble());
  });

  @override
  void dispose() {
    _open.dispose();
    _loop.dispose();
    super.dispose();
  }

  double _seg(double t, double a, double b, [Curve c = Curves.easeOutCubic]) => c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final ar = lang != 'en';
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Fy.primaryDark,
        body: AnimatedBuilder(
          animation: Listenable.merge([_open, _loop]),
          builder: (context, _) {
            final t = _open.value;
            final lid = _seg(t, .08, .42, Curves.easeOutBack);
            final burst = _seg(t, .28, 1);
            final rise = _seg(t, .4, .8);
            final card = _seg(t, .55, 1);
            return Stack(children: [
              // liver-red depth with a soft golden light at the top
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -.62),
                      radius: 1.15,
                      colors: [Color.lerp(Fy.primaryLight, _gold, .12)!, Fy.primary, Fy.primaryDark, const Color(0xFF3E0710)],
                      stops: const [0, .35, .7, 1],
                    ),
                  ),
                ),
              ),
              // drifting sparkles across the page
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Sparkles(_loop.value, burst)))),
              SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, pad.top + 8, 20, pad.bottom + 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                      ),
                      _hero(lid, burst, rise),
                      const SizedBox(height: 6),
                      Opacity(
                        opacity: rise,
                        child: Transform.translate(
                          offset: Offset(0, 16 * (1 - rise)),
                          child: Column(children: [
                            _badge(ref.tr('giftEliteBadge')),
                            const SizedBox(height: 12),
                            Text(ref.tr('giftHeadline'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, height: 1.3)),
                            const SizedBox(height: 6),
                            Text(ref.tr('giftFromAdmin'),
                                style: TextStyle(color: _gold.withValues(alpha: .95), fontWeight: FontWeight.w800, fontSize: 14)),
                            const SizedBox(height: 14),
                            _amount(rise),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Opacity(
                        opacity: card,
                        child: Transform.translate(
                          offset: Offset(0, 28 * (1 - card)),
                          child: _details(context, lang, ar),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _badge(String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_gold, _goldDeep]),
          borderRadius: BorderRadius.circular(99),
          boxShadow: [BoxShadow(color: _gold.withValues(alpha: .45), blurRadius: 16)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Ic(HugeIcons.strokeRoundedCrown, size: 16, color: Fy.primaryDark),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Fy.primaryDark, fontWeight: FontWeight.w900, fontSize: 12.5)),
        ]),
      );

  Widget _amount(double rise) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: _gold, width: 2),
          boxShadow: [BoxShadow(color: _gold.withValues(alpha: .55), blurRadius: 34)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(flagOf(widget.currency), style: const TextStyle(fontSize: 28)),
          const SizedBox(width: 10),
          Text(fmtMoney(widget.amount * rise, widget.currency),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Fy.primary)),
        ]),
      );

  /// The box opening, rays turning behind and confetti flying.
  Widget _hero(double lid, double burst, double rise) => SizedBox(
        height: 210,
        width: 330,
        child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
          Transform.rotate(
            angle: _loop.value * 2 * math.pi,
            child: Opacity(opacity: burst * .95, child: CustomPaint(size: const Size.square(330), painter: _Rays())),
          ),
          for (final (a, sp, c, d) in _bits)
            Transform.translate(
              offset: Offset(math.cos(a), math.sin(a)) * (160 * sp * burst) + Offset(0, 70 * burst * burst * d),
              child: Opacity(
                opacity: (1 - burst * .55).clamp(0.0, 1.0) * (burst > 0 ? 1 : 0),
                child: Transform.rotate(
                  angle: a + burst * 6,
                  child: Container(width: 7, height: 12, decoration: BoxDecoration(color: _colors[c], borderRadius: BorderRadius.circular(2))),
                ),
              ),
            ),
          // box
          Positioned(
            bottom: 14,
            child: Container(
              width: 124,
              height: 94,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD0254A), Fy.primaryDark]),
                border: Border.all(color: _gold.withValues(alpha: .6)),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 24, offset: const Offset(0, 12))],
              ),
              child: Center(child: Container(width: 22, color: _gold)),
            ),
          ),
          // lid, lifting and tilting away
          Positioned(
            bottom: 102 + 74 * lid,
            child: Transform.rotate(
              angle: -.5 * lid,
              child: Opacity(
                opacity: (1 - (lid - .6).clamp(0.0, 1.0) * 2.5).clamp(0.0, 1.0),
                child: Container(
                  width: 140,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: const LinearGradient(colors: [Color(0xFFE0365A), Fy.primary]),
                    border: Border.all(color: _gold.withValues(alpha: .6)),
                  ),
                  child: Center(child: Container(width: 22, color: _gold)),
                ),
              ),
            ),
          ),
          // a golden medal rising out of the box
          Positioned(
            bottom: 50 + 86 * rise,
            child: Opacity(
              opacity: rise,
              child: Transform.scale(
                scale: .6 + .4 * rise,
                child: Container(
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE9A8), _gold, _goldDeep]),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: [BoxShadow(color: _gold.withValues(alpha: .8), blurRadius: 30)],
                  ),
                  child: const Center(child: Ic(HugeIcons.strokeRoundedGift, size: 34, color: Fy.primaryDark)),
                ),
              ),
            ),
          ),
        ]),
      );

  Widget _details(BuildContext context, String lang, bool ar) {
    final p = context.fy;
    final rows = <(HIcon, String, String)>[
      (HugeIcons.strokeRoundedMoney03, ref.tr('giftAmount'), fmtMoney(widget.amount, widget.currency)),
      (HugeIcons.strokeRoundedCoins01, ref.tr('giftCurrency'), '${flagOf(widget.currency)}  ${currencyName(widget.currency, ar)}'),
      (HugeIcons.strokeRoundedCalendar03, ref.tr('giftDate'), fmtDateTime(widget.at ?? DateTime.now(), lang)),
      if (widget.giftId.isNotEmpty) (HugeIcons.strokeRoundedTicket01, ref.tr('giftNumber'), 'GF-${widget.giftId.replaceAll('-', '').substring(0, math.min(8, widget.giftId.replaceAll('-', '').length)).toUpperCase()}'),
      (HugeIcons.strokeRoundedCheckmarkCircle02, ref.tr('giftStatus'), ref.tr('giftAdded')),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: _gold.withValues(alpha: .55), width: 1.2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 30, offset: const Offset(0, 14))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ref.tr('giftProud'), textAlign: TextAlign.center, style: TextStyle(color: p.text, fontSize: 14.5, height: 1.7, fontWeight: FontWeight.w700)),
        if (widget.message.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: Fy.primary.withValues(alpha: p.dark ? .18 : .06),
              borderRadius: BorderRadius.circular(16),
              border: BorderDirectional(start: const BorderSide(color: Fy.primary, width: 4)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Ic(HugeIcons.strokeRoundedQuoteDown, size: 18, color: Fy.primary),
                const SizedBox(width: 6),
                Text(ref.tr('giftMessage'), style: const TextStyle(color: Fy.primary, fontWeight: FontWeight.w900, fontSize: 12.5)),
              ]),
              const SizedBox(height: 6),
              Text(widget.message, style: TextStyle(color: p.text, fontSize: 15.5, height: 1.7, fontWeight: FontWeight.w800)),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: _gold.withValues(alpha: .2), borderRadius: BorderRadius.circular(10)),
                child: Center(child: Ic(rows[i].$1, size: 18, color: _goldDeep)),
              ),
              const SizedBox(width: 10),
              Text(rows[i].$2, style: TextStyle(color: p.text2, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(rows[i].$3,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        color: i == rows.length - 1 ? Fy.success : p.text,
                        fontWeight: FontWeight.w900,
                        fontSize: i == 0 ? 16 : 14)),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: Fy.red),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .45), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).pop(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: Center(
                  child: Text(ref.tr('giftClose'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

const _colors = [_gold, Fy.primaryLight, Colors.white, Color(0xFF34D399), Color(0xFFFFB4C2)];

class _Rays extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()..color = _gold.withValues(alpha: .16);
    for (var i = 0; i < 14; i++) {
      final a = i * math.pi / 7;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - .09) * size.width / 2, c.dy + math.sin(a - .09) * size.width / 2)
        ..lineTo(c.dx + math.cos(a + .09) * size.width / 2, c.dy + math.sin(a + .09) * size.width / 2)
        ..close();
      canvas.drawPath(path, p);
    }
    canvas.drawCircle(c, 80, Paint()..shader = RadialGradient(colors: [_gold.withValues(alpha: .5), Colors.transparent]).createShader(Rect.fromCircle(center: c, radius: 80)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small golden sparkles slowly rising over the whole page.
class _Sparkles extends CustomPainter {
  _Sparkles(this.t, this.show);
  final double t, show;
  static final _pts = List.generate(28, (i) {
    final r = math.Random(i * 104729);
    return (r.nextDouble(), r.nextDouble(), 1.0 + r.nextDouble() * 2.2, r.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (show <= 0) return;
    final paint = Paint();
    for (final (x, y, s, ph) in _pts) {
      final yy = ((y - t * (.3 + ph * .4)) % 1.0) * size.height;
      final tw = .35 + .65 * (.5 + .5 * math.sin((t * 6 + ph) * 2 * math.pi));
      paint.color = _gold.withValues(alpha: .55 * tw * show);
      canvas.drawCircle(Offset(x * size.width, yy), s, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Sparkles old) => old.t != t || old.show != show;
}
