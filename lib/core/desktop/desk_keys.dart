import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'desk_barcode.dart';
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


/// Computer (owner 14-12: «Enter must save, the keyboard alone must be
/// enough»): Enter presses the main button of the window in use.
///
/// * In a one-line field that has no Enter behaviour of its own (no «next
///   field», no search): the main button of that dialog / sheet / page.
/// * In a dialog or sheet with the keyboard on nothing: its main button —
///   never a delete / danger button, which always needs its own press.
/// * On a button, Enter presses that button, as before. A field of several
///   lines keeps Enter for a new line. A scanner's Enter is never the form's.
///
/// The main button is the last enabled filled button of the window (the
/// «حفظ» of a form); a full page is answered only when it has exactly one,
/// so Enter never guesses between two actions.
class DeskEnterSubmit extends StatefulWidget {
  const DeskEnterSubmit({super.key, required this.child});
  final Widget child;

  @override
  State<DeskEnterSubmit> createState() => _DeskEnterSubmitState();

  /// The button Enter would press now, or null (pure lookup, for tests).
  @visibleForTesting
  static VoidCallback? debugTarget() => _DeskEnterSubmitState._target();
}

class _DeskEnterSubmitState extends State<DeskEnterSubmit> {
  @override
  void initState() {
    super.initState();
    if (DesktopEdition.enabled) HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return false;
    }
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed || hw.isShiftPressed) {
      return false;
    }
    final press = _target();
    if (press == null) return false;
    // After every keyboard handler has seen the key: a scanner's Enter
    // (claimed by the barcode reader) is not the form's.
    scheduleMicrotask(() {
      if (identical(DeskBarcode.scanEnter, event)) return;
      press();
    });
    return true;
  }

  static VoidCallback? _target() {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    var inField = false;
    if (context != null && focus is! FocusScopeNode) {
      final field = context.widget is EditableText
          ? context.widget as EditableText
          : context.findAncestorWidgetOfExactType<EditableText>();
      if (field == null) return null; // on a control: Enter is its own
      if (field.maxLines != 1) return null;
      if (field.onSubmitted != null) return null;
      // A search / send field keeps its own Enter; «next» and «done» are
      // phone-keyboard hints: on the computer Enter saves.
      final action = field.textInputAction;
      if (action == TextInputAction.search ||
          action == TextInputAction.send ||
          action == TextInputAction.go ||
          action == TextInputAction.newline) {
        return null;
      }
      inField = true;
    }
    final route = context == null ? null : ModalRoute.of(context);
    if (route == null) return null;
    final popup = route is PopupRoute;
    final root = route.subtreeContext;
    if (root is! Element) return null;

    final found = <ButtonStyleButton>[];
    final bottoms = <double>[];
    var hasField = inField;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if (widget is Navigator) return;
      if (widget is EditableText) hasField = true;
      if ((widget is ElevatedButton || widget is FilledButton) &&
          (widget as ButtonStyleButton).enabled) {
        final box = element.renderObject;
        if (box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty) {
          if (_isDanger(widget)) return;
          // Only a button the merchant can see now.
          final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
          final view = WidgetsBinding.instance.platformDispatcher.views.first;
          final screenH = view.physicalSize.height / view.devicePixelRatio;
          if (bottom < 0 || bottom - box.size.height > screenH) return;
          found.add(widget);
          bottoms.add(bottom);
        }
        return;
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    if (found.isEmpty) return null;
    if (popup) return found.last.onPressed;
    // A page: only a page where something is typed (a count, a rate, a
    // name…), and its main button is the lowest one — save / start sits
    // under the fields (owner 14-12: reconciliation, saving a rate).
    if (!hasField) return null;
    var best = 0;
    for (var i = 1; i < found.length; i++) {
      if (bottoms[i] > bottoms[best]) best = i;
    }
    return found[best].onPressed;
  }

  static bool _isDanger(ButtonStyleButton button) {
    final color = button.style?.backgroundColor?.resolve(const {});
    return color != null &&
        (color == AppColors.danger || color == Colors.red);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
