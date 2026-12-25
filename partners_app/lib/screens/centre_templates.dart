import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'centre.dart';

/// The templates of the centre (owner 25-12c): the administration chooses how
/// a post looks — an offer is a ticket, an event a page of the calendar, a
/// plan its steps, an alert its colour, a poll its bars. The list shows the
/// same face as the post itself; inside the post it can be touched.

Map<String, dynamic> optionsOf(Map<String, dynamic> post) => map(post['options']);

String templateOf(Map<String, dynamic> post) => str(optionsOf(post)['template'], 'classic');

/// A power the administration gave here. A server that says nothing about
/// powers is an older one: only what always existed.
bool may(Map<String, dynamic> post, String feature) => map(optionsOf(post)['features'])[feature] == true;

(Color, HIcon) levelLook(String level) => switch (level) {
      'success' => (Fy.success, HugeIcons.strokeRoundedCheckmarkCircle02),
      'warning' => (Fy.warning, HugeIcons.strokeRoundedAlert02),
      'urgent' => (Fy.danger, HugeIcons.strokeRoundedAlert02),
      _ => (Fy.info, HugeIcons.strokeRoundedInformationCircle),
    };

/// A text reads in its own direction, whatever the app's language.
TextDirection? dirOf(String text) =>
    text.trim().isEmpty ? null : (Bidi.detectRtlDirectionality(text) ? TextDirection.rtl : TextDirection.ltr);

Color deep(Color c, [double by = .22]) => Color.lerp(c, Colors.black, by)!;

String leftUntil(WidgetRef ref, DateTime end) {
  final d = end.difference(DateTime.now());
  if (d.isNegative) return ref.tr('centreEnded');
  if (d.inDays >= 1) return ref.tr('centreLeftDays', {'n': '${d.inDays}'});
  if (d.inHours >= 1) return ref.tr('centreLeftHours', {'n': '${d.inHours}'});
  return ref.tr('centreLeftMinutes', {'n': '${d.inMinutes + 1}'});
}

/// Sends one tap (vote, step, «سأحضر»…); null in the list, where a tap opens
/// the post.
typedef CentreTap = void Function(String kind, [String value]);

/// The face of a post: what makes its template its own.
class PostFace extends ConsumerWidget {
  const PostFace({super.key, required this.post, this.onTap, this.full = false});
  final Map<String, dynamic> post;
  final CentreTap? onTap;
  final bool full;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opt = optionsOf(post);
    final title = str(post['title']), body = str(post['body']);
    final p = context.fy;
    final titleStyle = TextStyle(
        fontWeight: FontWeight.w900, height: 1.45, fontSize: fitText(title, full ? 20 : 17, min: full ? 16 : 14, from: 30, to: 170));
    // In its own direction, on the side the page reads from.
    final side = Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left;
    Widget titleText({Color? color, TextAlign? align}) => Text(title,
        textDirection: dirOf(title),
        key: const ValueKey('post-title'),
        textAlign: align ?? side,
        maxLines: full ? null : 3,
        overflow: full ? null : TextOverflow.ellipsis,
        style: titleStyle.copyWith(color: color));
    Widget? bodyText({Color? color}) => body.isEmpty
        ? null
        : full
            ? SelectableText(body,
                textDirection: dirOf(body),
                textAlign: side,
                key: const ValueKey('post-body'),
                style: TextStyle(color: color ?? p.text, height: 1.85, fontSize: fitText(body, 15.5, min: 13.5, from: 400, to: 3000)))
            : Text(body, textDirection: dirOf(body), textAlign: side, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: color ?? p.text2, fontSize: 13.5, height: 1.7));
    List<Widget> gap(Widget? w, [double h = 8]) => w == null ? const [] : [SizedBox(height: h), w];

    final (kindColor, kindIcon) = centreLook(str(post['kind']));
    final face = switch (templateOf(post)) {
      'offer' => _Offer(post: post, title: titleText(color: Colors.white), full: full),
      'event' => _Event(post: post, title: titleText(), onTap: onTap),
      'alert' => () {
          final (color, icon) = levelLook(str(opt['level']));
          return Container(
            key: const ValueKey('face-alert'),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: color.withValues(alpha: p.dark ? .16 : .09),
              border: Border.all(color: color.withValues(alpha: .4)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Pulse(on: full && str(opt['level']) == 'urgent', child: Ic(icon, color: color, size: 30)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titleText(), ...gap(bodyText())])),
            ]),
          );
        }(),
      'question' => Container(
          key: const ValueKey('face-question'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [const Color(0xFF6D28D9), deep(const Color(0xFF6D28D9), .35)]),
          ),
          child: Column(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), shape: BoxShape.circle),
              child: const Center(child: Ic(HugeIcons.strokeRoundedHelpCircle, color: Colors.white, size: 27)),
            ),
            const SizedBox(height: 10),
            titleText(color: Colors.white, align: TextAlign.center),
          ]),
        ),
      // A picture with the title on it; without a picture, the kind's colour.
      'banner' => _Banner(post: post, title: titleText(color: Colors.white), color: kindColor, icon: kindIcon),
      _ => titleText(),
    };
    final inside = templateOf(post) == 'alert';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      face,
      if (!inside) ...gap(bodyText(), 10),
      if (_texts(opt['steps']).isNotEmpty) ...gap(_Steps(post: post, onTap: onTap, full: full), 12),
      if (map(opt['poll']).isNotEmpty) ...gap(_Poll(post: post, onTap: onTap), 12),
      if (opt['ack'] == true && onTap != null) ...gap(_Ack(post: post, onTap: onTap!), 14),
    ]);
  }
}

/// The steps come as plain texts, not maps.
List<String> _texts(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];

class _Banner extends StatelessWidget {
  const _Banner({required this.post, required this.title, required this.color, required this.icon});
  final Map<String, dynamic> post;
  final Widget title;
  final Color color;
  final HIcon icon;
  @override
  Widget build(BuildContext context) {
    final cover = coverOf(post);
    return ClipRRect(
      key: const ValueKey('face-banner'),
      borderRadius: BorderRadius.circular(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 150),
        child: Stack(alignment: AlignmentDirectional.bottomStart, children: [
          Positioned.fill(
            child: cover == null
                ? DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [color, deep(color, .4)])),
                    child: Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: Padding(padding: const EdgeInsets.all(12), child: Ic(icon, size: 74, color: Colors.white.withValues(alpha: .22))),
                    ),
                  )
                : CentrePicture(postId: str(post['id']), fileId: str(cover['id'])),
          ),
          if (cover != null)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xD9000000)], stops: [.25, 1])),
              ),
            ),
          Padding(padding: const EdgeInsets.fromLTRB(14, 76, 14, 14), child: title),
        ]),
      ),
    );
  }
}

class _Offer extends ConsumerWidget {
  const _Offer({required this.post, required this.title, required this.full});
  final Map<String, dynamic> post;
  final Widget title;
  final bool full;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = map(optionsOf(post)['offer']);
    final price = str(offer['price']), old = str(offer['old']), code = str(offer['code']);
    final ends = date(offer['ends_at']);
    const color = Color(0xFFDB2777);
    return ClipPath(
      key: const ValueKey('face-offer'),
      clipper: const _Ticket(),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [color, deep(color, .45)])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          title,
          if (price.isNotEmpty || old.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 10, children: [
              if (price.isNotEmpty) Text(price, textDirection: dirOf(price), style: const TextStyle(color: Colors.white, fontSize: 30, height: 1.25, fontWeight: FontWeight.w900)),
              if (old.isNotEmpty)
                Text(old,
                    textDirection: dirOf(old),
                    style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 16, fontWeight: FontWeight.w700, decoration: TextDecoration.lineThrough, decorationColor: Colors.white)),
            ]),
          ],
          if (code.isNotEmpty || ends != null) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (code.isNotEmpty)
                _White(
                  key: const ValueKey('offer-code'),
                  icon: HugeIcons.strokeRoundedCopy01,
                  text: code,
                  color: color,
                  solid: true,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    HapticFeedback.selectionClick();
                    toast(context, ref.tr('centreCodeCopied'));
                  },
                ),
              if (ends != null) _White(icon: HugeIcons.strokeRoundedClock01, text: leftUntil(ref, ends), color: color),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _White extends StatelessWidget {
  const _White({super.key, required this.icon, required this.text, required this.color, this.solid = false, this.onTap});
  final HIcon icon;
  final String text;
  final Color color;
  final bool solid;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final fg = solid ? color : Colors.white;
    return Material(
      color: solid ? Colors.white : Colors.white.withValues(alpha: .18),
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Ic(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 13))),
          ]),
        ),
      ),
    );
  }
}

/// A ticket: rounded, with a bite on each side.
class _Ticket extends CustomClipper<Path> {
  const _Ticket();
  @override
  Path getClip(Size s) {
    final body = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(18)));
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, s.height / 2), radius: 9))
      ..addOval(Rect.fromCircle(center: Offset(s.width, s.height / 2), radius: 9));
    return Path.combine(PathOperation.difference, body, bites);
  }

  @override
  bool shouldReclip(_Ticket old) => false;
}

class _Event extends ConsumerWidget {
  const _Event({required this.post, required this.title, this.onTap});
  final Map<String, dynamic> post;
  final Widget title;
  final CentreTap? onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final lang = ref.watch(localeProvider) == 'en' ? 'en' : 'ar';
    final event = map(optionsOf(post)['event']);
    final at = date(event['starts_at']);
    final place = str(event['place']);
    final mine = str(map(post['my'])['rsvp']);
    const color = Color(0xFF7C3AED);
    Widget line(HIcon icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(children: [
            Ic(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: TextStyle(color: p.text2, fontSize: 13, fontWeight: FontWeight.w700))),
          ]),
        );
    return Container(
      key: const ValueKey('face-event'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: color.withValues(alpha: p.dark ? .16 : .07),
        border: Border.all(color: color.withValues(alpha: .3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (at != null) ...[
            Container(
              width: 58,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .35))),
              child: Column(children: [
                Container(
                  width: double.infinity,
                  color: color,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(DateFormat('MMM', lang).format(at), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
                Text('${at.day}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 25, height: 1.5, color: p.text)),
              ]),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              if (at != null) line(HugeIcons.strokeRoundedClock01, '${DateFormat('EEEE · h:mm a', lang).format(at)}${at.isAfter(DateTime.now()) ? ' · ${leftUntil(ref, at)}' : ''}'),
              if (place.isNotEmpty) line(HugeIcons.strokeRoundedLocation01, place),
            ]),
          ),
        ]),
        if (onTap != null && event['rsvp'] == true) ...[
          const SizedBox(height: 12),
          Row(children: [
            for (final (v, key) in const [('yes', 'centreComing'), ('maybe', 'centreMaybe'), ('no', 'centreNotComing')])
              Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: v == 'no' ? 0 : 8),
                  child: _Choice(ref.tr(key), key: ValueKey('rsvp-$v'), on: mine == v, color: color, onTap: () => onTap!('rsvp', v)),
                ),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.label, {super.key, required this.on, required this.color, required this.onTap});
  final String label;
  final bool on;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      height: 42,
      decoration: BoxDecoration(color: on ? color : p.surface, borderRadius: BorderRadius.circular(13), border: Border.all(color: on ? color : p.border)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(color: on ? Colors.white : p.text, fontWeight: FontWeight.w800, fontSize: 13.5))),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plan: its steps, each ticked by the marketer himself.
class _Steps extends ConsumerWidget {
  const _Steps({required this.post, this.onTap, required this.full});
  final Map<String, dynamic> post;
  final CentreTap? onTap;
  final bool full;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final steps = _texts(optionsOf(post)['steps']);
    final done = {for (final x in (map(post['my'])['steps'] as List? ?? const [])) num0(x).toInt()};
    final shown = full ? steps.length : steps.length.clamp(0, 3);
    return Column(key: const ValueKey('face-plan'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: steps.isEmpty ? 0 : done.length / steps.length),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 7, color: Fy.success, backgroundColor: p.surface2),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(ref.tr('centreStepsDone', {'a': '${done.length}', 'b': '${steps.length}'}),
            style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 6),
      for (var i = 0; i < shown; i++)
        InkWell(
          key: ValueKey('step-$i'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap == null ? null : () => onTap!('step', '$i'),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: onTap == null ? 4 : 7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                    color: done.contains(i) ? Fy.success : Fy.primary.withValues(alpha: .1), shape: BoxShape.circle, border: Border.all(color: done.contains(i) ? Fy.success : Fy.primary.withValues(alpha: .4))),
                child: Center(
                  child: done.contains(i)
                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 17)
                      : Text('${i + 1}', style: const TextStyle(color: Fy.primary, fontWeight: FontWeight.w900, fontSize: 12.5, height: 1.2)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(steps[i],
                      maxLines: full ? null : 1,
                      overflow: full ? null : TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          fontWeight: FontWeight.w700,
                          color: done.contains(i) ? p.text3 : p.text,
                          decoration: done.contains(i) ? TextDecoration.lineThrough : null)),
                ),
              ),
            ]),
          ),
        ),
      if (steps.length > shown)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 36, top: 2),
          child: Text(ref.tr('centreMoreSteps', {'n': '${steps.length - shown}'}), style: TextStyle(color: p.text3, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
    ]);
  }
}

class _Poll extends ConsumerWidget {
  const _Poll({required this.post, this.onTap});
  final Map<String, dynamic> post;
  final CentreTap? onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final poll = map(optionsOf(post)['poll']);
    final votes = map(post['votes']);
    final mine = {for (final x in (map(post['my'])['vote'] as List? ?? const [])) '$x'};
    final voters = num0(post['voters']).toInt();
    final open = post['open'] != false;
    final question = str(poll['question']);
    return Container(
      key: const ValueKey('face-poll'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(color: p.surface2.withValues(alpha: .6), borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (question.isNotEmpty) ...[
          Text(question, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, height: 1.5)),
          const SizedBox(height: 8),
        ],
        for (final c in maps(poll['choices']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Bar(
              key: ValueKey('vote-${str(c['id'])}'),
              text: str(c['text']),
              on: mine.contains(str(c['id'])),
              share: votes.isEmpty || voters == 0 ? null : num0(votes[c['id']]) / voters,
              onTap: onTap == null || !open ? null : () => onTap!('vote', str(c['id'])),
            ),
          ),
        Text(
          [
            ref.tr('centreVotes', {'n': '$voters'}),
            if (!open) ref.tr('centreEnded') else if (mine.isEmpty) ref.tr(poll['multi'] == true ? 'centreVoteMany' : 'centreVoteOne'),
          ].join(' · '),
          style: TextStyle(color: p.text3, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.text, required this.on, this.share, this.onTap});
  final String text;
  final bool on;
  final double? share;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: Material(
        color: p.surface,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), border: Border.all(color: on ? Fy.primary : p.border, width: on ? 1.6 : 1)),
            child: Stack(alignment: AlignmentDirectional.centerStart, children: [
              if (share != null)
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: share!.clamp(0, 1).toDouble()),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: v,
                      child: ColoredBox(color: (on ? Fy.primary : p.text3).withValues(alpha: .18)),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(children: [
                  if (on) ...[const Icon(Icons.check_circle_rounded, color: Fy.primary, size: 19), const SizedBox(width: 8)],
                  Expanded(child: Text(text, style: TextStyle(fontWeight: on ? FontWeight.w900 : FontWeight.w700, fontSize: 14, color: p.text))),
                  if (share != null) Text('${(share! * 100).round()}%', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: p.text2)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// «قرأت وفهمت»: once, and the administration sees who did.
class _Ack extends ConsumerWidget {
  const _Ack({required this.post, required this.onTap});
  final Map<String, dynamic> post;
  final CentreTap onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = map(post['my'])['ack'] == true;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: done
          ? Container(
              key: const ValueKey('ack-done'),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              decoration: BoxDecoration(color: Fy.success.withValues(alpha: .13), borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.verified_rounded, color: Fy.success, size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text(ref.tr('centreAcked'), style: const TextStyle(color: Fy.success, fontWeight: FontWeight.w900))),
              ]),
            )
          : Btn(ref.tr('centreAck'), key: const ValueKey('ack'), icon: HugeIcons.strokeRoundedTick02, onPressed: () => onTap('ack')),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    // Three beats, then calm.
    if (widget.on) _c.repeat(reverse: true, count: 6);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: Tween(begin: 1.0, end: 1.18).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)), child: widget.child);
}
