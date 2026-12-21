import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/ui.dart';

/// «الفريق» (owner 21-12). Every marketer can build a team: a new marketer
/// types this marketer's number when he signs up and joins once the
/// administration approves him. The page shows the team levels the
/// administration opened (members → the leader's percent), the team as a
/// tidy network, and lets the leader decide what each member keeps of his
/// own commission (the rest moves to the leader with every operation).
final teamProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return map(await ref.watch(apiProvider).get('/partners/team'));
});

String pct(dynamic v) {
  final d = num0(v);
  return d == d.roundToDouble() ? '${d.round()}%' : '${d.toStringAsFixed(d * 10 == (d * 10).roundToDouble() ? 1 : 2)}%';
}

/// Percent typed by hand (Arabic digits and a comma accepted); null = not a
/// percent between 0 and 100.
double? parsePercent(String raw) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in raw.trim().characters) {
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? '$i' : (ch == ',' || ch == '٫' ? '.' : ch));
  }
  final v = double.tryParse(b.toString().replaceAll('%', '').trim());
  return v == null || v < 0 || v > 100 ? null : v;
}

String _initial(String name) => name.trim().isEmpty ? '?' : name.trim().characters.first;

class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(teamProvider);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('team'), style: const TextStyle(fontWeight: FontWeight.w900))),
      body: SafeArea(
        top: false,
        child: FyonaRefresh(
          color: Fy.primary,
          onRefresh: () async => ref.invalidate(teamProvider),
          child: v.when(
            skipLoadingOnRefresh: true,
            loading: () => ListView(children: const [Loading()]),
            error: (e, _) => ListView(children: [ErrorView('$e', onRetry: () => ref.invalidate(teamProvider), retryLabel: ref.tr('retry'))]),
            data: (t) => _TeamBody(t: t),
          ),
        ),
      ),
    );
  }
}

class _TeamBody extends ConsumerWidget {
  const _TeamBody({required this.t});
  final Map<String, dynamic> t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final members = maps(t['members']);
    final tiers = maps(t['tiers']);
    final leader = map(t['leader']);
    final waiting = num0(t['waiting']).toInt();
    final me = ref.watch(sessionProvider).partner;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 6, 18, 30), children: [
      _Hero(t: t),
      if (leader.isNotEmpty) ...[
        const SizedBox(height: 12),
        Box(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Ic(HugeIcons.strokeRoundedUserStar01, color: Fy.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ref.tr('teamYourLeader', {'name': str(leader['full_name'])}), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(ref.tr('teamYouKeep', {'m': pct(leader['keep_mobile']), 'd': pct(leader['keep_desktop'])}),
                    style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.5)),
              ]),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 20),
      _Title(ref.tr('teamLevels'), HugeIcons.strokeRoundedChartIncrease),
      const SizedBox(height: 4),
      Text(ref.tr('teamLevelsHint'), style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.6)),
      const SizedBox(height: 12),
      if (tiers.isEmpty)
        Box(child: Text(ref.tr('teamNoLevels'), textAlign: TextAlign.center, style: TextStyle(color: p.text2, fontWeight: FontWeight.w700)))
      else
        _Levels(tiers: tiers, size: num0(t['size']).toInt(), base: map(t['base_rates'])),
      const SizedBox(height: 22),
      Row(children: [
        Expanded(child: _Title('${ref.tr('teamMembers')} (${members.length})', HugeIcons.strokeRoundedUserGroup)),
        if (members.isNotEmpty)
          TextButton.icon(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), visualDensity: VisualDensity.compact),
            key: const ValueKey('team-share-all'),
            onPressed: () => _editKeep(context, ref, null, members),
            icon: const Ic(HugeIcons.strokeRoundedPercentCircle, size: 17, color: Fy.primary),
            label: Text(ref.tr('teamOneForAll'), style: const TextStyle(fontWeight: FontWeight.w800, color: Fy.primary, fontSize: 12.5)),
          ),
      ]),
      if (waiting > 0) ...[
        const SizedBox(height: 4),
        Row(children: [
          const Ic(HugeIcons.strokeRoundedHourglass, size: 16, color: Fy.warning),
          const SizedBox(width: 6),
          Expanded(child: Text(ref.tr('teamWaiting', {'n': '$waiting'}), style: const TextStyle(color: Fy.warning, fontWeight: FontWeight.w700, fontSize: 12.5))),
        ]),
      ],
      const SizedBox(height: 10),
      if (members.isEmpty)
        Box(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
          child: Column(children: [
            Ic(HugeIcons.strokeRoundedUserGroup, size: 40, color: p.text3),
            const SizedBox(height: 10),
            Text(ref.tr('teamEmpty'), textAlign: TextAlign.center, style: TextStyle(color: p.text2, fontWeight: FontWeight.w700, height: 1.7)),
          ]),
        )
      else
        TeamNetwork(
          leaderName: str(me['full_name']),
          members: members,
          onMember: (m) => _editKeep(context, ref, m, members),
        ),
      const SizedBox(height: 18),
      Btn(ref.tr('teamAdd'), key: const ValueKey('team-add'), icon: HugeIcons.strokeRoundedUserAdd01, onPressed: () => _invite(context, ref, map(t['invite']))),
    ]);
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, this.icon);
  final String text;
  final HIcon icon;
  @override
  Widget build(BuildContext context) => Row(children: [
        Ic(icon, size: 19, color: Fy.primary),
        const SizedBox(width: 8),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
      ]);
}

/// Team size, the level reached, the leader's percents now and the way to
/// the next level.
class _Hero extends ConsumerWidget {
  const _Hero({required this.t});
  final Map<String, dynamic> t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = num0(t['size']).toInt();
    final cur = t['current_tier'] == null ? 0 : num0(t['current_tier']).toInt();
    final next = t['next_tier'] == null ? 0 : num0(t['next_tier']).toInt();
    final rates = map(t['rates']);
    final progress = next > 0 ? ((size - cur) / math.max(1, next - cur)).clamp(0.0, 1.0) : 1.0;
    Widget rate(HIcon icon, String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Ic(icon, size: 20, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19, height: 1.1))),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 11.5)),
                ]),
              ),
            ]),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: Fy.red),
        boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .35), blurRadius: 22, offset: const Offset(0, 10))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$size', key: const ValueKey('team-size'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 44, height: 1)),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(ref.tr('teamMembersCount'), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: .85), fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(20)),
            child: Text(cur > 0 ? ref.tr('teamLevelOf', {'n': '$cur'}) : ref.tr('teamNoLevelYet'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ),
        ]),
        const SizedBox(height: 14),
        Text(ref.tr('teamYourRates'), style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12.5, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(children: [
          rate(HugeIcons.strokeRoundedSmartPhone01, ref.tr('mobile'), pct(rates['mobile'])),
          const SizedBox(width: 10),
          rate(HugeIcons.strokeRoundedComputer, ref.tr('desktop'), pct(rates['desktop'])),
        ]),
        if (next > 0) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: Colors.white.withValues(alpha: .2), color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(ref.tr('teamToNext', {'n': '${next - size}', 'level': '$next'}), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
        ],
      ]),
    );
  }
}

/// The levels as a ladder: each step shows the member count and two bars
/// (phone / computer percent); steps already reached are filled.
class _Levels extends ConsumerWidget {
  const _Levels({required this.tiers, required this.size, required this.base});
  final List<Map<String, dynamic>> tiers;
  final int size;
  final Map<String, dynamic> base;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    var top = math.max(num0(base['mobile']), num0(base['desktop']));
    for (final t in tiers) {
      top = math.max(top, math.max(num0(t['rate_mobile']), num0(t['rate_desktop'])));
    }
    if (top <= 0) top = 100;
    Widget bar(String label, dynamic value, Color color) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            SizedBox(
              width: 66,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(label, style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: (num0(value) / top).clamp(0.02, 1.0), minHeight: 9, backgroundColor: p.border.withValues(alpha: .6), color: color),
              ),
            ),
            SizedBox(width: 52, child: Text(pct(value), textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w900, color: color, fontSize: 13.5))),
          ]),
        );
    Widget step({required Widget dot, required bool on, required bool last, required String title, String? note, required dynamic m, required dynamic d}) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 44,
              child: Column(children: [
                dot,
                if (!last) Expanded(child: Container(width: 3, margin: const EdgeInsets.symmetric(vertical: 2), decoration: BoxDecoration(color: on ? Fy.primary : p.border, borderRadius: BorderRadius.circular(2)))),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                margin: EdgeInsets.only(bottom: last ? 0 : 12),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: on ? Fy.primary.withValues(alpha: .55) : p.border, width: on ? 1.4 : 1),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5))),
                    if (note != null) Chip2(note, color: on ? Fy.success : p.text3),
                  ]),
                  bar(ref.tr('mobile'), m, Fy.primary),
                  bar(ref.tr('desktop'), d, const Color(0xFFB8860B)),
                ]),
              ),
            ),
          ]),
        );
    Widget dot(String text, bool on) => Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: on ? const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: Fy.red) : null,
            color: on ? null : p.surface2,
            border: on ? null : Border.all(color: p.border),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Text(text, style: TextStyle(color: on ? Colors.white : p.text2, fontWeight: FontWeight.w900, fontSize: 15)),
            ),
          ),
        );
    return Column(children: [
      step(
        dot: dot('0', true),
        on: true,
        last: false,
        title: ref.tr('teamBaseLevel'),
        m: base['mobile'],
        d: base['desktop'],
      ),
      for (var i = 0; i < tiers.length; i++)
        step(
          dot: dot('${num0(tiers[i]['members']).toInt()}', tiers[i]['reached'] == true),
          on: tiers[i]['reached'] == true,
          last: i == tiers.length - 1,
          title: ref.tr('teamLevelOf', {'n': '${num0(tiers[i]['members']).toInt()}'}),
          note: tiers[i]['reached'] == true
              ? ref.tr('teamReached')
              : ref.tr('teamLeft', {'n': '${math.max(0, num0(tiers[i]['members']).toInt() - size)}'}),
          m: tiers[i]['rate_mobile'],
          d: tiers[i]['rate_desktop'],
        ),
    ]);
  }
}

/// The team drawn as a network: the leader on top, a trunk, and the members
/// in tidy rows joined to it.
class TeamNetwork extends StatelessWidget {
  const TeamNetwork({super.key, required this.leaderName, required this.members, required this.onMember});
  final String leaderName;
  final List<Map<String, dynamic>> members;
  final void Function(Map<String, dynamic> m) onMember;

  static const double _top = 96, _rowH = 128, _gap = 26;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 640 ? 5 : (box.maxWidth >= 430 ? 4 : 3);
      final rows = (members.length / cols).ceil();
      final cellW = box.maxWidth / cols;
      final height = _top + rows * (_rowH + _gap);
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return SizedBox(
        height: height,
        child: Stack(children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _NetPainter(count: members.length, cols: cols, cellW: cellW, top: _top, rowH: _rowH, gap: _gap, color: p.border, strong: Fy.primary.withValues(alpha: .55), rtl: rtl),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 62,
                  height: 62,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: Fy.red),
                    border: Border.all(color: p.bg, width: 3),
                    boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .4), blurRadius: 14, offset: const Offset(0, 5))],
                  ),
                  child: Text(_initial(leaderName), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24)),
                ),
              ]),
            ),
          ),
          for (var i = 0; i < members.length; i++)
            PositionedDirectional(
              start: (i % cols) * cellW,
              top: _top + (i ~/ cols) * (_rowH + _gap) + _gap,
              width: cellW,
              height: _rowH,
              child: _MemberNode(m: members[i], onTap: () => onMember(members[i])),
            ),
        ]),
      );
    });
  }
}

class _NetPainter extends CustomPainter {
  _NetPainter({required this.count, required this.cols, required this.cellW, required this.top, required this.rowH, required this.gap, required this.color, required this.strong, required this.rtl});
  final int count, cols;
  final double cellW, top, rowH, gap;
  final Color color, strong;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final trunk = Paint()
      ..color = strong
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final line = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final cx = size.width / 2;
    final rows = (count / cols).ceil();
    if (rows == 0) return;
    double xOf(int col) {
      final x = col * cellW + cellW / 2;
      return rtl ? size.width - x : x;
    }

    // The trunk comes down from the leader to the first row only; lower rows
    // hang from a rail along the edge, so no line crosses a member.
    final firstBus = top + gap / 2;
    final lastBus = top + (rows - 1) * (rowH + gap) + gap / 2;
    final rail = rtl ? size.width - 3 : 3.0;
    canvas.drawLine(Offset(cx, 62), Offset(cx, firstBus), trunk);
    if (rows > 1) canvas.drawLine(Offset(rail, firstBus), Offset(rail, lastBus), line);
    for (var r = 0; r < rows; r++) {
      final busY = top + r * (rowH + gap) + gap / 2;
      final n = math.min(cols, count - r * cols);
      final xs = [for (var c = 0; c < n; c++) xOf(c)];
      final ends = [...xs, if (r == 0) cx, if (rows > 1) rail];
      final left = ends.reduce(math.min);
      final right = ends.reduce(math.max);
      canvas.drawLine(Offset(left, busY), Offset(right, busY), line);
      for (final x in xs) {
        canvas.drawLine(Offset(x, busY), Offset(x, busY + gap / 2 + 4), line);
        canvas.drawCircle(Offset(x, busY), 3, Paint()..color = strong);
      }
    }
  }

  @override
  bool shouldRepaint(_NetPainter old) => old.count != count || old.cols != cols || old.cellW != cellW || old.color != color || old.rtl != rtl;
}

class _MemberNode extends ConsumerWidget {
  const _MemberNode({required this.m, required this.onTap});
  final Map<String, dynamic> m;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final own = num0(m['team_size']).toInt();
    final full = num0(m['keep_mobile']) >= 100 && num0(m['keep_desktop']) >= 100;
    return InkWell(
      key: ValueKey('team-member-${m['id']}'),
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: Fy.graphite),
                border: Border.all(color: full ? p.border : Fy.primary, width: 2.2),
              ),
              child: Text(_initial(str(m['full_name'])), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
            ),
            if (own > 0)
              PositionedDirectional(
                end: -6,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Fy.info, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.bg, width: 1.5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Ic(HugeIcons.strokeRoundedUserGroup, size: 10, color: Colors.white),
                    const SizedBox(width: 2),
                    Text('$own', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 10.5)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(str(m['full_name']), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.25)),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: (full ? Fy.success : Fy.primary).withValues(alpha: .13), borderRadius: BorderRadius.circular(9)),
            child: Text('${pct(m['keep_mobile'])} · ${pct(m['keep_desktop'])}',
                textDirection: TextDirection.ltr, style: TextStyle(color: full ? Fy.success : Fy.primary, fontWeight: FontWeight.w900, fontSize: 11)),
          ),
        ]),
      ),
    );
  }
}

/// One member (or, with [m] null, the whole team at once): what he keeps of
/// his own commission from a phone / a computer subscription.
Future<void> _editKeep(BuildContext context, WidgetRef ref, Map<String, dynamic>? m, List<Map<String, dynamic>> all) async {
  final lang = ref.read(localeProvider);
  final km = TextEditingController(text: m == null ? '100' : pct(m['keep_mobile']).replaceAll('%', ''));
  final kd = TextEditingController(text: m == null ? '100' : pct(m['keep_desktop']).replaceAll('%', ''));
  var busy = false;
  String? error;
  await sheet<void>(context, title: m == null ? ref.tr('teamOneForAll') : str(m['full_name']), builder: (c) {
    return StatefulBuilder(builder: (c, set) {
      final p = c.fy;
      final vm = parsePercent(km.text), vd = parsePercent(kd.text);
      String yours(double? v) => v == null ? '—' : pct(100 - v);
      Widget field(TextEditingController ctl, String label, HIcon icon, double? v, Key key) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                key: key,
                controller: ctl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textDirection: TextDirection.ltr,
                onChanged: (_) => set(() => error = null),
                decoration: InputDecoration(labelText: label, suffixText: '%', prefixIcon: Padding(padding: const EdgeInsets.all(12), child: Ic(icon, size: 20, color: Fy.primary))),
              ),
              const SizedBox(height: 4),
              Text(trIn(lang, 'teamYourShare', {'x': yours(v)}), style: TextStyle(color: v != null && v < 100 ? Fy.primary : p.text3, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ]),
          );
      Future<void> save() async {
        if (vm == null || vd == null) {
          set(() => error = trIn(lang, 'teamBadPercent'));
          return;
        }
        set(() => busy = true);
        try {
          await ref.read(apiProvider).put(m == null ? '/partners/team/share' : '/partners/team/members/${m['id']}', {'keep_mobile': vm, 'keep_desktop': vd});
          ref.invalidate(teamProvider);
          HapticFeedback.lightImpact();
          if (c.mounted) {
            Navigator.of(c).pop();
            toast(context, trIn(lang, m == null ? 'teamSavedAll' : 'teamSaved'));
          }
        } on ApiError catch (e) {
          if (c.mounted) {
            set(() {
              busy = false;
              error = e.message;
            });
          }
        }
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (m != null) ...[
          Box(
            child: Column(children: [
              KV(trIn(lang, 'phone'), str(m['phone']), ltr: true),
              if (str(m['code']).isNotEmpty) KV(trIn(lang, 'teamMemberCode'), str(m['code']), ltr: true),
              KV(trIn(lang, 'teamJoined'), fmtDate(date(m['joined_at']), lang)),
              KV(trIn(lang, 'teamMemberOps'), '${num0(m['operations']).toInt()}'),
              if (num0(m['team_size']) > 0) KV(trIn(lang, 'teamMemberTeam'), '${num0(m['team_size']).toInt()}'),
              KV(
                trIn(lang, 'teamEarnedFrom'),
                maps(m['earned']).isEmpty ? '—' : maps(m['earned']).map((e) => fmtMoneyF(num0(e['amount']), str(e['currency']))).join(' + '),
                strong: true,
                color: maps(m['earned']).isEmpty ? null : Fy.success,
              ),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        Text(trIn(lang, m == null ? 'teamKeepHintAll' : 'teamKeepHint'), style: TextStyle(color: p.text2, height: 1.7, fontSize: 13)),
        const SizedBox(height: 14),
        field(km, trIn(lang, 'teamKeepMobile'), HugeIcons.strokeRoundedSmartPhone01, vm, const ValueKey('team-keep-mobile')),
        field(kd, trIn(lang, 'teamKeepDesktop'), HugeIcons.strokeRoundedComputer, vd, const ValueKey('team-keep-desktop')),
        if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700))),
        Row(children: [
          Expanded(
            child: Btn(trIn(lang, 'teamFull'), kind: BtnKind.ghost, onPressed: busy
                ? null
                : () => set(() {
                      km.text = '100';
                      kd.text = '100';
                      error = null;
                    })),
          ),
          const SizedBox(width: 10),
          Expanded(child: Btn(trIn(lang, 'save'), key: const ValueKey('team-keep-save'), busy: busy, onPressed: save)),
        ]),
      ]);
    });
  });
}

/// «إضافة عضو»: a new marketer joins by typing this marketer's number while
/// he signs up; here the leader copies or shares it.
void _invite(BuildContext context, WidgetRef ref, Map<String, dynamic> invite) {
  final lang = ref.read(localeProvider);
  final code = str(invite['code']);
  final phone = str(invite['phone']);
  sheet<void>(context, title: trIn(lang, 'teamAdd'), builder: (c) {
    final p = c.fy;
    Widget line(String label, String value, Key key) => Box(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 6, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: p.text2, fontSize: 12)),
                Text(value, key: key, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: 1)),
              ]),
            ),
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 19),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                toast(c, trIn(lang, 'copied'));
              },
            ),
          ]),
        );
    Widget stepLine(String n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Fy.primary),
              child: Text(n, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: TextStyle(color: p.text, height: 1.6, fontSize: 13.5, fontWeight: FontWeight.w600))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      stepLine('1', trIn(lang, 'teamAddStep1')),
      stepLine('2', trIn(lang, 'teamAddStep2')),
      stepLine('3', trIn(lang, 'teamAddStep3')),
      const SizedBox(height: 6),
      if (code.isNotEmpty) line(trIn(lang, 'yourCode'), code, const ValueKey('team-invite-code')),
      const SizedBox(height: 10),
      if (phone.isNotEmpty) line(trIn(lang, 'teamYourNumber'), phone, const ValueKey('team-invite-phone')),
      const SizedBox(height: 14),
      Btn(trIn(lang, 'teamShare'), icon: HugeIcons.strokeRoundedShare08, onPressed: () {
        Share.share(trIn(lang, 'teamShareText', {'code': code.isNotEmpty ? code : phone}));
      }),
    ]);
  });
}
