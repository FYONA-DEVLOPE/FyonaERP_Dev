import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';

/// «سارة» (owner 22-12c): the marketer's own trainer. She answers from his
/// own figures and the system's real rules, in a few words and a drawing
/// the app renders here (steps, a flow, two columns, figures). The talk is
/// kept on the phone's memory only, per marketer, and never on the server.

const kSaraPhoto = 'assets/images/sara_avatar.jpg';

class SaraMsg {
  const SaraMsg({required this.mine, required this.text, this.diagram, this.tips = const [], this.failed = false});
  final bool mine, failed;
  final String text;
  final Map<String, dynamic>? diagram;
  final List<String> tips;
}

/// One talk per marketer id: another account on the same phone starts empty.
final saraTalkProvider = StateProvider.family<List<SaraMsg>, String>((ref, id) => const []);

/// Where each marketer was in his talk, so coming back opens there and not
/// at the first message (owner 25-12b).
final _places = <String, double>{};

final saraBriefProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return map(await ref.watch(apiProvider).get('/partners/sara/brief'));
});

/// Sara is always her photo (never an «AI» icon).
class SaraFace extends StatelessWidget {
  const SaraFace({super.key, this.size = 40, this.online = false});
  final double size;
  final bool online;
  @override
  Widget build(BuildContext context) {
    final face = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Fy.primary, width: size > 60 ? 2.5 : 1.5)),
      child: ClipOval(child: Image.asset(kSaraPhoto, fit: BoxFit.cover, gaplessPlayback: true)),
    );
    if (!online) return face;
    return Stack(clipBehavior: Clip.none, children: [
      face,
      PositionedDirectional(
        bottom: 0,
        end: 0,
        child: Container(
          width: size * .26,
          height: size * .26,
          decoration: BoxDecoration(color: Fy.success, shape: BoxShape.circle, border: Border.all(color: context.fy.bg, width: 2)),
        ),
      ),
    ]);
  }
}

const _icons = <String, HIcon>{
  'store': HugeIcons.strokeRoundedStore01,
  'phone': HugeIcons.strokeRoundedSmartPhone01,
  'pc': HugeIcons.strokeRoundedComputer,
  'code': HugeIcons.strokeRoundedCoupon01,
  'money': HugeIcons.strokeRoundedMoney03,
  'pin': HugeIcons.strokeRoundedLocation05,
  'user': HugeIcons.strokeRoundedUser,
  'team': HugeIcons.strokeRoundedUserGroup,
  'bank': HugeIcons.strokeRoundedBank,
  'check': HugeIcons.strokeRoundedTick02,
  'close': HugeIcons.strokeRoundedCancel01,
  'swap': HugeIcons.strokeRoundedExchange01,
  'bell': HugeIcons.strokeRoundedNotification03,
  'doc': HugeIcons.strokeRoundedInvoice01,
  'wallet': HugeIcons.strokeRoundedWallet01,
  'walk': HugeIcons.strokeRoundedWalking,
  'star': HugeIcons.strokeRoundedStar,
  'chart': HugeIcons.strokeRoundedChartHistogram,
  'chat': HugeIcons.strokeRoundedBubbleChat,
  'play': HugeIcons.strokeRoundedPlayCircle,
  'time': HugeIcons.strokeRoundedClock01,
  'gift': HugeIcons.strokeRoundedGift,
  'search': HugeIcons.strokeRoundedSearch01,
  'up': HugeIcons.strokeRoundedChartIncrease,
};

HIcon saraIcon(dynamic name) => _icons[str(name)] ?? HugeIcons.strokeRoundedTick02;

List<Map<String, dynamic>> _rows(dynamic v) => v is List ? [for (final x in v) if (x is Map) map(x)] : const [];

/// Each part of a drawing comes in softly, one after the other.
class _Rise extends StatelessWidget {
  const _Rise({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 320 + 110 * index.clamp(0, 6)),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: c)),
        child: child,
      );
}

class _IconDisc extends StatelessWidget {
  const _IconDisc(this.name, {this.size = 40, this.filled = false});
  final dynamic name;
  final double size;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? Fy.primary : Fy.primary.withValues(alpha: context.fy.dark ? .22 : .10),
          borderRadius: BorderRadius.circular(size * .32),
        ),
        alignment: Alignment.center,
        child: Ic(saraIcon(name), size: size * .52, color: filled ? Colors.white : (context.fy.dark ? const Color(0xFFF2A3B3) : Fy.primary)),
      );
}

/// The figure of a stats card. A number stays big on one line (scaled down
/// if the card is narrow); words — «مبيعات وأرباح وديون» — get a smaller
/// size and wrap, so the whole text always shows (owner 23-12: never cut).
class _StatValue extends StatelessWidget {
  const _StatValue(this.value);
  final String value;

  static bool isFigure(String v) => v.length <= 10 && !v.trim().contains(' ');

  @override
  Widget build(BuildContext context) {
    if (isFigure(value)) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(value, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Fy.primaryLight, height: 1.1)),
      );
    }
    final size = value.length <= 16 ? 16.0 : (value.length <= 28 ? 14.0 : 12.5);
    return Text(value, key: const ValueKey('stat-words'), softWrap: true, style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: Fy.primaryLight, height: 1.3));
  }
}

class _TitleSub extends StatelessWidget {
  const _TitleSub(this.row);
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final sub = str(row['sub']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(str(row['title']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, height: 1.35)),
      if (sub.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(sub, style: TextStyle(color: context.fy.text2, fontSize: 12, height: 1.4)),
        ),
    ]);
  }
}

/// The drawing of one answer. Unknown kinds draw nothing.
class SaraDiagram extends StatelessWidget {
  const SaraDiagram(this.d, {super.key});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final kind = str(d['kind']);
    final Widget? body = switch (kind) {
      'steps' => _steps(context),
      'flow' => _flow(context),
      'compare' => _compare(context),
      'stats' => _stats(context),
      'screen' => SaraAppScreen(d),
      _ => null,
    };
    if (body == null) return const SizedBox.shrink();
    final title = str(d['title']);
    return Container(
      key: ValueKey('sara-diagram-$kind'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Container(width: 4, height: 18, decoration: BoxDecoration(color: Fy.primary, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
            ]),
          ),
        body,
      ]),
    );
  }

  Widget _steps(BuildContext context) {
    final rows = _rows(d['items']);
    return Column(children: [
      for (var i = 0; i < rows.length; i++)
        _Rise(
          index: i,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Fy.primary, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13, height: 1.1)),
                ),
                if (i < rows.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: Fy.primary.withValues(alpha: .35))),
              ]),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 12 : 0),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: context.fy.surface2, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      _IconDisc(rows[i]['icon'], size: 36),
                      const SizedBox(width: 10),
                      Expanded(child: _TitleSub(rows[i])),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }

  Widget _flow(BuildContext context) {
    final rows = _rows(d['items']);
    return Column(children: [
      for (var i = 0; i < rows.length; i++) ...[
        _Rise(
          index: i,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: context.fy.surface2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: i == rows.length - 1 ? Fy.primary : Colors.transparent, width: 1.5),
            ),
            child: Row(children: [
              _IconDisc(rows[i]['icon'], size: 42, filled: i == rows.length - 1),
              const SizedBox(width: 12),
              Expanded(child: _TitleSub(rows[i])),
            ]),
          ),
        ),
        if (i < rows.length - 1)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 3),
            child: Icon(Icons.arrow_downward_rounded, color: Fy.primary, size: 22),
          ),
      ],
    ]);
  }

  Widget _compare(BuildContext context) {
    final cols = _rows(d['columns']);
    Widget col(Map<String, dynamic> c, int i) {
      final good = c['good'] == true;
      final color = good ? Fy.success : Fy.danger;
      final items = c['items'] is List ? [for (final x in c['items'] as List) str(x)] : const <String>[];
      return Expanded(
        child: _Rise(
          index: i,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: context.fy.dark ? .14 : .08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: .45)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Icon(good ? Icons.check_rounded : Icons.close_rounded, color: Colors.white, size: 16),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(str(c['title']), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: color, height: 1.3))),
              ]),
              const SizedBox(height: 8),
              for (final t in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Container(width: 5, height: 5, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(t, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.45))),
                  ]),
                ),
            ]),
          ),
        ),
      );
    }

    if (cols.length != 2) return const SizedBox.shrink();
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [col(cols[0], 0), const SizedBox(width: 8), col(cols[1], 1)]),
    );
  }

  Widget _stats(BuildContext context) {
    final rows = _rows(d['items']);
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 8) / 2;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < rows.length; i++)
          _Rise(
            index: i,
            child: Container(
              width: rows.length.isOdd && i == rows.length - 1 ? box.maxWidth : w,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: context.fy.surface2, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  _IconDisc(rows[i]['icon'], size: 32),
                  const SizedBox(width: 8),
                  Expanded(child: _StatValue(str(rows[i]['value']))),
                ]),
                const SizedBox(height: 8),
                _TitleSub(rows[i]),
              ]),
            ),
          ),
      ]);
    });
  }
}

/// A picture of one of the app's own screens, with the button she means
/// pointed at. Every label comes from the server's list of real screens.
class SaraAppScreen extends StatelessWidget {
  const SaraAppScreen(this.d, {super.key});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final rows = _rows(d['rows']);
    final nav = d['nav'] is List ? [for (final x in d['nav'] as List) str(x)] : const <String>[];
    final tab = num0(d['tab'] ?? -1).toInt();
    final navHl = num0(d['nav_hl'] ?? -1).toInt();
    final users = str(d['app']) == 'users';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Container(
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: p.text3.withValues(alpha: .7), width: 2.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              color: users ? Fy.primary : p.surface,
              child: Column(children: [
                Container(width: 38, height: 4, decoration: BoxDecoration(color: (users ? Colors.white : p.text3).withValues(alpha: .5), borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 8),
                Text(str(d['name']), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, height: 1.35, color: users ? Colors.white : p.text)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < rows.length; i++) Padding(padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 7 : 0), child: _row(context, rows[i])),
              ]),
            ),
            if (nav.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.border))),
                child: Row(children: [
                  for (var i = 0; i < nav.length; i++)
                    Expanded(
                      child: _Point(
                        on: i == navHl,
                        radius: 10,
                        badge: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(nav[i], style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: i == tab || i == navHl ? Fy.primaryLight : p.text3)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic> r) {
    final p = context.fy;
    final type = str(r['type']);
    final on = r['hl'] == true;
    final label = str(r['label']);
    final sub = str(r['sub']);
    switch (type) {
      case 'chips':
        final items = r['items'] is List ? [for (final x in r['items'] as List) str(x)] : const <String>[];
        final hit = num0(r['hl'] is num ? r['hl'] : -1).toInt();
        return Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
          for (var i = 0; i < items.length; i++)
            _Point(
              on: i == hit,
              radius: 20,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border)),
                child: Text(items[i], style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, height: 1.3)),
              ),
            ),
        ]);
      case 'button':
      case 'ghost':
        final solid = type == 'button';
        return _Point(
          on: on,
          radius: 12,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: solid ? Fy.primary : p.surface2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: solid ? Fy.primary : p.border),
            ),
            child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, height: 1.35, color: solid ? Colors.white : p.text)),
          ),
        );
      case 'field':
        return _Point(
          on: on,
          radius: 12,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.text3.withValues(alpha: .6))),
            child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.35, color: p.text2)),
          ),
        );
      default:
        return _Point(
          on: on,
          radius: 14,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, height: 1.35)),
              if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11, color: p.text2, height: 1.45)),
            ]),
          ),
        );
    }
  }
}

/// The part she points at: a ring that beats a few times and then rests,
/// with a small «هنا» mark.
class _Point extends StatefulWidget {
  const _Point({required this.on, required this.child, this.radius = 12, this.badge = true});
  final bool on, badge;
  final double radius;
  final Widget child;
  @override
  State<_Point> createState() => _PointState();
}

class _PointState extends State<_Point> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  @override
  void initState() {
    super.initState();
    if (widget.on) _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true, count: 8);
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (!widget.on || c == null) return widget.child;
    return AnimatedBuilder(
      animation: c,
      builder: (context, child) => Stack(clipBehavior: Clip.none, children: [
        Container(
          key: const ValueKey('sara-point'),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: Fy.primaryLight, width: 2.5),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [BoxShadow(color: Fy.primaryLight.withValues(alpha: .25 + .45 * c.value), blurRadius: 6 + 10 * c.value, spreadRadius: 1 + 2 * c.value)],
          ),
          child: child,
        ),
        if (widget.badge)
          PositionedDirectional(
            top: -9,
            end: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: Fy.primaryLight, borderRadius: BorderRadius.circular(10)),
              child: Text(Directionality.of(context) == TextDirection.rtl ? 'هنا' : 'here', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, height: 1.3)),
            ),
          ),
      ]),
      child: widget.child,
    );
  }
}

/// Sara's round button of the header: her photo inside a ring of light that
/// makes one calm turn and rests (the same look as in the users' app).
class SaraButton extends StatefulWidget {
  const SaraButton({super.key, this.size = 42});
  final double size;
  @override
  State<SaraButton> createState() => _SaraButtonState();
}

class _SaraButtonState extends State<SaraButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'سارة',
        child: GestureDetector(
          key: const ValueKey('sara-button'),
          onTap: () {
            _c.forward(from: 0);
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaraScreen()));
          },
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) => CustomPaint(foregroundPainter: _Halo(_c.value), child: child),
            child: Container(
              width: widget.size,
              height: widget.size,
              padding: EdgeInsets.all(widget.size * .06),
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .28), blurRadius: widget.size * .3, offset: Offset(0, widget.size * .08))]),
              child: ClipOval(child: Image.asset(kSaraPhoto, fit: BoxFit.cover, gaplessPlayback: true)),
            ),
          ),
        ),
      );
}

class _Halo extends CustomPainter {
  _Halo(this.phase);
  final double phase;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .49;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = SweepGradient(
          transform: GradientRotation(phase * 6.283185307),
          colors: [Fy.primary.withAlpha(30), Fy.primary.withAlpha(220), Colors.white.withAlpha(170), Fy.primary.withAlpha(30)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(_Halo old) => old.phase != phase;
}

class SaraScreen extends ConsumerStatefulWidget {
  const SaraScreen({super.key});
  @override
  ConsumerState<SaraScreen> createState() => _SaraScreenState();
}

class _SaraScreenState extends ConsumerState<SaraScreen> {
  final _input = TextEditingController();
  bool _busy = false;

  late final String _me = str(ref.read(sessionProvider).partner['id'], '-');
  late final _scroll = ScrollController(initialScrollOffset: ref.read(saraTalkProvider(_me)).isEmpty ? 0 : (_places[_me] ?? 0));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _places[_me] = _scroll.offset);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The end is only a guess until the last messages are drawn.
      for (var i = 0; i < 4 && mounted && _scroll.hasClients && _scroll.position.extentAfter > 1; i++) {
        await _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Duration(milliseconds: i == 0 ? 280 : 90), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _busy) return;
    final talk = ref.read(saraTalkProvider(_me).notifier);
    final before = talk.state.where((m) => !m.failed).toList();
    final api = ref.read(apiProvider);
    talk.state = [...before, SaraMsg(mine: true, text: text)];
    _input.clear();
    setState(() => _busy = true);
    _toEnd();
    try {
      final history = [
        for (final m in before.length > 8 ? before.sublist(before.length - 8) : before) {'role': m.mine ? 'user' : 'assistant', 'text': m.text.length > 1900 ? m.text.substring(0, 1900) : m.text},
      ];
      final r = map(await api.post('/partners/sara/chat', {'message': text, 'history': history}));
      final d = map(r['diagram']);
      talk.state = [
        ...talk.state,
        SaraMsg(mine: false, text: str(r['text']), diagram: d.isEmpty ? null : d, tips: [if (r['tips'] is List) for (final t in r['tips'] as List) str(t)]),
      ];
    } on ApiError catch (e) {
      talk.state = [...talk.state, SaraMsg(mine: false, text: e.message, failed: true)];
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _toEnd();
      }
    }
  }

  void _retry() {
    final talk = ref.read(saraTalkProvider(_me).notifier);
    final list = talk.state.where((m) => !m.failed).toList();
    if (list.isEmpty || !list.last.mine) return;
    final q = list.removeLast().text;
    talk.state = list;
    _send(q);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final talk = ref.watch(saraTalkProvider(_me));
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 0,
        title: Row(children: [
          const SaraFace(size: 40, online: true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ref.tr('sara'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, height: 1.2)),
              Text(ref.tr('saraRole'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3)),
            ]),
          ),
        ]),
        actions: [
          if (talk.isNotEmpty)
            IconButton(
              key: const ValueKey('sara-new'),
              tooltip: ref.tr('saraNew'),
              onPressed: _busy ? null : () => ref.read(saraTalkProvider(_me).notifier).state = const [],
              icon: const Ic(HugeIcons.strokeRoundedRefresh, size: 22),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
              children: [
                if (talk.isEmpty) _Welcome(onAsk: _send),
                for (var i = 0; i < talk.length; i++) _bubble(context, talk[i], last: i == talk.length - 1),
                if (_busy) const _Typing(),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(color: p.bg, border: Border(top: BorderSide(color: p.border))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('sara-input'),
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1200,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: InputDecoration(
                    hintText: ref.tr('saraHint'),
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: p.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: p.border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: Fy.primary, width: 1.5)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: Fy.primary,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const ValueKey('sara-send'),
                  customBorder: const CircleBorder(),
                  onTap: _busy ? null : () => _send(_input.text),
                  child: Tooltip(
                    message: ref.tr('saraSend'),
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: Center(
                        child: Transform.flip(
                          flipX: Directionality.of(context) == TextDirection.rtl,
                          child: Ic(HugeIcons.strokeRoundedSent, size: 22, color: Colors.white.withValues(alpha: _busy ? .5 : 1)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(BuildContext context, SaraMsg m, {required bool last}) {
    final p = context.fy;
    if (m.mine) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsetsDirectional.only(top: 10, start: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            color: Fy.primary,
            borderRadius: BorderRadiusDirectional.only(topStart: Radius.circular(18), topEnd: Radius.circular(18), bottomStart: Radius.circular(18), bottomEnd: Radius.circular(4)),
          ),
          child: Text(m.text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.5)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SaraFace(size: 30),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: m.failed ? Fy.warning.withValues(alpha: .12) : p.surface,
                border: Border.all(color: m.failed ? Fy.warning.withValues(alpha: .5) : p.border),
                borderRadius: const BorderRadiusDirectional.only(topStart: Radius.circular(4), topEnd: Radius.circular(18), bottomStart: Radius.circular(18), bottomEnd: Radius.circular(18)),
              ),
              child: Text(m.text, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.6, fontSize: 14.5)),
            ),
          ),
        ]),
        if (m.failed && last)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 38, top: 8),
              child: Btn(ref.tr('retry'), key: const ValueKey('sara-retry'), kind: BtnKind.ghost, expand: false, onPressed: _retry),
            ),
          ),
        if (m.diagram != null) Padding(padding: const EdgeInsets.only(top: 10), child: SaraDiagram(m.diagram!)),
        if (m.tips.isNotEmpty && last && !_busy)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [for (final t in m.tips) _AskChip(t, onTap: () => _send(t))]),
          ),
      ]),
    );
  }
}

class _AskChip extends StatelessWidget {
  const _AskChip(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Material(
      color: Fy.primary.withValues(alpha: p.dark ? .18 : .08),
      shape: StadiumBorder(side: BorderSide(color: Fy.primary.withValues(alpha: .45))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(text, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: p.dark ? const Color(0xFFF2A3B3) : Fy.primary, height: 1.35)),
        ),
      ),
    );
  }
}

/// What the page opens with: her photo, a hello, advice on his own figures
/// and questions to tap.
class _Welcome extends ConsumerWidget {
  const _Welcome({required this.onAsk});
  final void Function(String) onAsk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final brief = ref.watch(saraBriefProvider);
    final b = brief.valueOrNull ?? const <String, dynamic>{};
    final advice = _rows(b['advice']);
    final ask = b['ask'] is List ? [for (final x in b['ask'] as List) str(x)] : <String>[ref.tr('saraAsk1'), ref.tr('saraAsk2'), ref.tr('saraAsk3')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 10),
      const Center(child: SaraFace(size: 92)),
      const SizedBox(height: 12),
      Text(str(b['hello'], ref.tr('saraHello')), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, height: 1.5)),
      const SizedBox(height: 4),
      Text(ref.tr('saraPrivate'), textAlign: TextAlign.center, style: TextStyle(color: p.text3, fontSize: 12, height: 1.5)),
      if (brief.isLoading && advice.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Loading()),
      if (advice.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(ref.tr('saraAdvice'), style: TextStyle(fontWeight: FontWeight.w900, color: p.text2, fontSize: 13)),
        const SizedBox(height: 8),
        for (var i = 0; i < advice.length; i++)
          _Rise(
            index: i,
            child: Container(
              key: ValueKey('sara-advice-$i'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
              child: Row(children: [
                _IconDisc(advice[i]['icon'], size: 42, filled: i == 0),
                const SizedBox(width: 12),
                Expanded(child: _TitleSub(advice[i])),
              ]),
            ),
          ),
      ],
      const SizedBox(height: 14),
      Text(ref.tr('saraAskMe'), style: TextStyle(fontWeight: FontWeight.w900, color: p.text2, fontSize: 13)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final q in ask) _AskChip(q, onTap: () => onAsk(q))]),
    ]);
  }
}

class _Typing extends StatefulWidget {
  const _Typing();
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Padding(
      key: const ValueKey('sara-typing'),
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        const SaraFace(size: 30),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: p.surface, border: Border.all(color: p.border), borderRadius: BorderRadius.circular(18)),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Fy.primary.withValues(alpha: .3 + .7 * (1 - ((_c.value * 3 - i).abs().clamp(0, 1)))),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
