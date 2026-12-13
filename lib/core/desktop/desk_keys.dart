import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'desktop_edition.dart';

/// A computer control the keyboard reaches like the mouse does (owner
/// 13-12: «the whole system without the mouse, and the whole system without
/// the keyboard»): Tab / the arrows land on it, Enter or Space press it, and
/// [builder] draws it lit while the keyboard is on it.
class DeskFocusable extends StatefulWidget {
  const DeskFocusable({
    super.key,
    required this.onActivate,
    required this.builder,
    this.focusNode,
    this.enabled = true,
  });

  final VoidCallback? onActivate;
  final Widget Function(BuildContext context, bool focused) builder;
  final FocusNode? focusNode;
  final bool enabled;

  @override
  State<DeskFocusable> createState() => _DeskFocusableState();
}

class _DeskFocusableState extends State<DeskFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    enabled: widget.enabled && widget.onActivate != null,
    focusNode: widget.focusNode,
    mouseCursor: SystemMouseCursors.click,
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          widget.onActivate?.call();
          return null;
        },
      ),
    },
    onShowFocusHighlight: (on) {
      if (mounted && on != _focused) setState(() => _focused = on);
    },
    child: widget.builder(context, _focused),
  );
}

/// A tap target of a shared page (the phone's own `GestureDetector(onTap:)`)
/// that the computer's keyboard reaches too. On phones it is exactly the
/// GestureDetector it replaces.
class DeskTap extends StatelessWidget {
  const DeskTap({
    super.key,
    required this.onTap,
    required this.child,
    this.behavior,
    this.radius = 12,
  });

  final VoidCallback? onTap;
  final Widget child;
  final HitTestBehavior? behavior;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tap = GestureDetector(onTap: onTap, behavior: behavior, child: child);
    if (!DesktopEdition.enabled || onTap == null) return tap;
    return DeskFocusable(
      onActivate: onTap,
      builder: (context, focused) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: focused
              ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
              : null,
        ),
        child: tap,
      ),
    );
  }
}

/// A window smaller than the layout needs (owner 13-12: «shrinking the
/// window hides most buttons»): the whole app is laid out at the smallest
/// size that shows everything and drawn smaller to fit the window, so no
/// button ever leaves the screen. At or above that size nothing changes.
class DeskFit extends StatelessWidget {
  const DeskFit({super.key, required this.child});
  final Widget child;

  /// The smallest layout in which every screen keeps all its buttons.
  static const minWidth = 1000.0;
  static const minHeight = 600.0;

  /// Layout scale for a window of [size] (1 = drawn as laid out).
  static double scaleFor(Size size) => math.min(
    1.0,
    math.min(size.width / minWidth, size.height / minHeight),
  );

  @override
  Widget build(BuildContext context) {
    if (!DesktopEdition.enabled) return child;
    final media = MediaQuery.of(context);
    final window = media.size;
    if (window.isEmpty) return child;
    final scale = scaleFor(window);
    if (scale >= 1) return child;
    final layout = Size(window.width / scale, window.height / scale);
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: layout,
        child: MediaQuery(
          data: media.copyWith(
            size: layout,
            padding: media.padding / scale,
            viewPadding: media.viewPadding / scale,
            viewInsets: media.viewInsets / scale,
          ),
          child: child,
        ),
      ),
    );
  }
}
