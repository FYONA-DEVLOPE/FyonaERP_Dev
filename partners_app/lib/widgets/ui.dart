import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/sfx.dart';
import '../core/theme.dart';

typedef HIcon = List<List<dynamic>>;

class Ic extends StatelessWidget {
  const Ic(this.icon, {super.key, this.size = 20, this.color});
  final HIcon icon;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) =>
      HugeIcon(icon: icon, size: size, color: color ?? IconTheme.of(context).color ?? context.fy.text, strokeWidth: 1.7);
}

/// Soft card on the page (same look as the FYONA summary cards).
class Box extends StatelessWidget {
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final r = BorderRadius.circular(20);
    return Container(
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: r,
        border: Border.all(color: p.border.withValues(alpha: p.dark ? .8 : 1)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: p.dark ? .18 : .05), blurRadius: 14, offset: const Offset(0, 5))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: r,
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Round icon button of the header (profile, bell…), with an optional badge.
class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon, {super.key, this.onTap, this.badge = 0, this.ring = false, this.tooltip});
  final HIcon icon;
  final VoidCallback? onTap;
  final int badge;
  final bool ring;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final btn = Material(
      color: p.surface2,
      shape: CircleBorder(side: BorderSide(color: ring ? Fy.primary : p.border, width: ring ? 2 : 1)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap == null
            ? null
            : () {
                Sfx.play('tap');
                onTap!();
              },
        child: SizedBox(width: 46, height: 46, child: Center(child: Ic(icon, size: 22, color: p.text))),
      ),
    );
    return Tooltip(
      message: tooltip ?? '',
      child: Stack(clipBehavior: Clip.none, children: [
        btn,
        if (badge > 0)
          PositionedDirectional(
            top: -4,
            end: -4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 20),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: Fy.danger, borderRadius: BorderRadius.circular(99), border: Border.all(color: p.bg, width: 2)),
              child: Text(badge > 99 ? '99+' : '$badge', textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, height: 1.3)),
            ),
          ),
      ]),
    );
  }
}

enum BtnKind { primary, ghost, danger }

class Btn extends StatelessWidget {
  const Btn(this.label, {super.key, this.onPressed, this.icon, this.kind = BtnKind.primary, this.busy = false, this.expand = true});
  final String label;
  final VoidCallback? onPressed;
  final HIcon? icon;
  final BtnKind kind;
  final bool busy, expand;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final (Color? bg, Gradient? grad, Color fg, Color? border) = switch (kind) {
      BtnKind.primary => (null, const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Fy.primaryLight, Fy.primary]), Colors.white, null),
      BtnKind.ghost => (p.surface2, null, p.text, p.border),
      BtnKind.danger => (Fy.danger.withValues(alpha: .12), null, Fy.danger, Fy.danger.withValues(alpha: .4)),
    };
    final enabled = onPressed != null && !busy;
    final b = AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled || busy ? 1 : .45,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: bg,
          gradient: grad,
          borderRadius: BorderRadius.circular(16),
          border: border == null ? null : Border.all(color: border),
          boxShadow: kind == BtnKind.primary ? [BoxShadow(color: Fy.primary.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 5))] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled
                ? () {
                    HapticFeedback.lightImpact();
                    onPressed!();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                widthFactor: 1,
                child: busy
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (icon != null) ...[Ic(icon!, size: 19, color: fg), const SizedBox(width: 8)],
                          Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 15)),
                        ]),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: b) : b;
  }
}

class Chip2 extends StatelessWidget {
  const Chip2(this.label, {super.key, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800, height: 1.4)),
      );
}

/// Selectable pill (filters).
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: on ? Fy.primary : p.surface,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: on ? Fy.primary : p.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Text(label, style: TextStyle(color: on ? Colors.white : p.text2, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ),
      ),
    );
  }
}

class PillRow extends StatelessWidget {
  const PillRow({super.key, required this.items, required this.value, required this.onChanged});
  final Map<String, String> items;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final e in items.entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Center(child: Pill(e.value, on: value == e.key, onTap: () => onChanged(e.key))),
            ),
        ]),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key, this.icon = HugeIcons.strokeRoundedInbox});
  final String text;
  final HIcon icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(children: [
          Ic(icon, size: 42, color: context.fy.text3),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.fy.text2, fontWeight: FontWeight.w700)),
        ]),
      );
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6, color: Fy.primary))),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView(this.message, {super.key, this.onRetry, this.retryLabel = 'إعادة المحاولة'});
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(children: [
          const Ic(HugeIcons.strokeRoundedWifiError01, size: 36, color: Fy.warning),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.fy.text2, fontWeight: FontWeight.w700)),
          if (onRetry != null) ...[const SizedBox(height: 14), Btn(retryLabel, kind: BtnKind.ghost, expand: false, onPressed: onRetry)],
        ]),
      );
}

void toast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: error ? Fy.danger : const Color(0xFF1F7A43),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      content: Text(msg, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, color: Colors.white)),
    ));
}

Future<bool> ask(BuildContext context, String title, String body, {String ok = 'OK', String cancel = 'Cancel', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: c.fy.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
      content: Text(body, style: TextStyle(color: c.fy.text2, height: 1.6)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger ? Fy.danger : Fy.primary),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Key / value line of a details sheet.
class KV extends StatelessWidget {
  const KV(this.k, this.v, {super.key, this.ltr = false, this.strong = false, this.color});
  final String k, v;
  final bool ltr, strong;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: TextStyle(color: context.fy.text2, fontSize: 13.5))),
          Expanded(
            child: Text(v,
                textDirection: ltr ? TextDirection.ltr : null,
                textAlign: TextAlign.start,
                style: TextStyle(fontWeight: strong ? FontWeight.w900 : FontWeight.w700, fontSize: strong ? 15.5 : 14, color: color)),
          ),
        ]),
      );
}

/// Bottom sheet frame (handle + title).
Future<T?> sheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.fy.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 14),
            builder(c),
          ]),
        ),
      ),
    ),
  );
}


/// The partners logo cut out of its black square. On a light page its white
/// parts get a soft shadow so they stay visible (the logo itself unchanged).
class FrameLessLogo extends StatelessWidget {
  const FrameLessLogo({super.key, required this.size, required this.dark});
  final double size;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final img = Image.asset('assets/images/partners_logo.png', width: size, height: size, filterQuality: FilterQuality.high);
    if (dark) return img;
    return Stack(alignment: Alignment.center, children: [
      Transform.translate(
        offset: const Offset(0, 2),
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 2.2, sigmaY: 2.2),
          child: ColorFiltered(
            colorFilter: const ColorFilter.mode(Color(0x8C3A0A14), BlendMode.srcIn),
            child: img,
          ),
        ),
      ),
      img,
    ]);
  }
}
